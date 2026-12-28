import Synchronization

// Calling C, part 3, part 4 (docs/modules/ffi-leave-vm.md): the spare
// workers and the watcher. Only a VM that may call C has them
// (`VMConfig.spareWorkers`).
//
// Run slots. The background and spare workers ("runners") hold a slot while
// they run a slice, a C call of the slice included; at most `cap` (the asked
// number of background workers) hold one and are not away in C. A runner
// takes a slot at dequeue when `holders - away < cap` (scheduler lock) and
// gives it back when it goes idle. A call that comes back keeps its slot:
// for that moment more than `cap` run Kajo code, and the first runner whose
// budget check sees it (`overCap`) leaves its Process at that poll, as a
// preemption, and goes idle at its dequeue (`overCapLeaves`).
//
// The watcher. One thread, asleep untimed while it has nothing to do (no
// runner away beside waiting work, a free slot and someone to take it;
// `watcherWantLocked`). It is woken when a runner goes to C while work waits
// (`awayBegin`), work becomes ready (`makeReadyLocked`) or an outside signal
// is pushed (`pushExternal`, the follow-up's F1) while a runner is away and
// no worker is idle, or a save's hold ends (`savePrimitive`), at most once
// until it sleeps again (`watcherAwake`). Awake, it looks every half
// millisecond: a call it has seen at two looks (one that has lasted that
// long) gets a runner in its place: an idle one signalled, else a spare's
// thread started. With the spares used up it sleeps untimed, and
// `sparesExhausted` counts each such sleep (F3). An idle VM wakes nothing:
// no runner is away, the watcher waits untimed, and a started spare waits
// untimed as every idle worker does.

/// The run slots and the watcher's state, one per VM that has spares;
/// every worker's `runs` points here.
@safe struct RunSlots: ~Copyable {
    /// At most this many runners hold a slot and are not away.
    let cap: Int
    /// The first spare's index and the number of spares.
    let firstSpare: Int
    let spares: Int
    /// Runners holding a slot (written under the scheduler lock, read
    /// anywhere, relaxed).
    let holders = Atomic<Int>(0)
    /// Of the runners, the ones away in C the mutex way (written under the
    /// safepoint mutex, read anywhere). Calling C, part 4b: a call that goes
    /// the fast way does not count here (one line every caller wrote twice
    /// a call); its runner's own word (`WorkerShared.away`) says it is away,
    /// and every reader reads both (`runnersAway`). docs/models/run-slots.md.
    let away = Atomic<Int>(0)
    /// An "any" Process was made ready since a dequeue found none left: a
    /// hint (a stale 1 costs one look of the watcher; it is never 0 while
    /// one is ready, `makeReadyLocked` sets it under the scheduler lock).
    let readyAny = Atomic<Int>(0)
    /// The watcher is awake (looking), or was asked to wake.
    let watcherAwake = Atomic<Bool>(false)
    /// The watcher thread's QoS as it read it at its start.
    let watcherQoS = Atomic<UInt32>(0)
    /// The most runners that held a slot and were not away at one dequeue
    /// (scheduler lock).
    let maxRunning = Atomic<Int>(0)
    let watchCond: PlatformCondition
    /// What is written under the scheduler lock, in an allocation of its
    /// own: a field of this struct written under a lock while another
    /// thread reads a field beside it with none is a Swift exclusivity race
    /// to ThreadSanitizer (AGENTS.md: one sub-state per lock).
    let locked: UnsafeMutablePointer<RunSlotsLocked>
    /// The follow-up's broken variants (`ForeignTestSwitches`), read once.
    let noRecheck: Bool
    let signalsWatched: Bool
    let timedWhenExhausted: Bool
    /// Calling C, part 4b's broken variant (`awayCountOnly`): the readers
    /// read the count alone, part 4a's readers beside part 4b's runner.
    let countOnly: Bool
    /// Calling C, part 4b, step 5's broken variant (`watcherActsInStop`):
    /// the watcher counts a call seen twice across looks taken in a stop.
    let actsInStop: Bool

    init(cap: Int, firstSpare: Int, spares: Int, switches: ForeignTestSwitches = ForeignTestSwitches()) {
        self.cap = cap
        self.firstSpare = firstSpare
        self.spares = spares
        noRecheck = switches.watcherNoRecheck
        signalsWatched = !switches.signalsNotWatched
        timedWhenExhausted = switches.watcherTimedWhenExhausted
        countOnly = switches.awayCountOnly
        actsInStop = switches.watcherActsInStop
        unsafe watchCond = makeCond()
        unsafe locked = lined(RunSlotsLocked())
    }
}

/// The run slots' state under the scheduler lock.
@safe struct RunSlotsLocked {
    var startedSpares = 0
    var watcher: PlatformThread? = nil
    var watcherStop = false
    /// The follow-up's F3: this episode of "exhausted" (work waits beside a
    /// call, a slot is free, no runner can take it) is counted; cleared when
    /// an evaluation finds anything else.
    var exhaustedNoted = false
}

/// Every access to the run slots is through a read-only pointer: its
/// fields are atomics, `let`s and the pointer to the locked state, so no
/// access is a modification of the struct (through a mutable pointer the
/// watcher's atomic stores read to ThreadSanitizer as modifying accesses of
/// the whole struct, racing with a budget check's reads; f7331d3 moved the
/// vars and the reports stayed).
typealias RunSlotsPointer = UnsafePointer<RunSlots>

/// A worker that runs "any" Processes and holds slots: a background or a
/// spare worker (not the main worker, not the host's).
@inline(__always)
func isRunner(_ vm: VMPointer, _ w: WorkerPointer) -> Bool {
    let i = unsafe w.pointee.index
    return unsafe i >= 1 && i < vm.pointee.workerCount &- 1
}

/// Calling C, part 4b (docs/models/run-slots.md): the runners away in C:
/// the count (the calls made the mutex way) and every runner whose word
/// says "away" or "back" (the calls made the fast way, counted until the
/// worker is inside again, as the count counted them until after the door).
/// Each load seq_cst where the reading is one half of a store-then-load
/// pair (`seqCst`: the runner stores its word seq_cst and then loads the
/// ready hint and `watcherAwake`), else relaxed.
@inline(__always)
func runnersAway(_ vm: VMPointer, _ r: RunSlotsPointer, seqCst: Bool) -> Int {
    var n = unsafe seqCst ? r.pointee.away.load(ordering: .sequentiallyConsistent) : r.pointee.away.load(ordering: .relaxed)
    if unsafe r.pointee.countOnly { return n }
    var i = 1
    let end = unsafe vm.pointee.workerCount &- 1
    while i < end {
        let line = unsafe vm.shared(i)
        let s = unsafe AwayWord.state(seqCst ? line.pointee.away.load(ordering: .sequentiallyConsistent) : line.pointee.away.load(ordering: .relaxed))
        if s == AwayWord.away || s == AwayWord.back { n &+= 1 }
        i &+= 1
    }
    return n
}

/// Scheduler lock held: may runner `w` (holding a slot or not) dequeue? A
/// holder over the cap gives its slot back here (a call came back).
func runSlotTake(_ vm: VMPointer, _ w: WorkerPointer, holding: inout Bool) -> Bool {
    guard let r = unsafe w.pointee.runs else { return true }
    let holders = unsafe r.pointee.holders.load(ordering: .relaxed)
    // seq_cst: a runner that goes idle here reads `away` after the
    // watcher's last look in the scheduler lock's order (the follow-up's F2).
    let away = unsafe runnersAway(vm, r, seqCst: true)
    if holding {
        if unsafe holders &- away > r.pointee.cap {
            unsafe r.pointee.holders.store(holders &- 1, ordering: .relaxed)
            holding = false
            return false
        }
        return true
    }
    guard unsafe holders &- away < r.pointee.cap else { return false }
    unsafe r.pointee.holders.store(holders &+ 1, ordering: .relaxed)
    let running = holders &+ 1 &- away
    if unsafe running > r.pointee.maxRunning.load(ordering: .relaxed) { unsafe r.pointee.maxRunning.store(running, ordering: .relaxed) }
    holding = true
    return true
}

/// Scheduler lock held: runner `w` gives its slot back (it goes idle).
func runSlotRelease(_ vm: VMPointer, _ w: WorkerPointer, holding: inout Bool) {
    guard holding, let r = unsafe w.pointee.runs else { return }
    unsafe r.pointee.holders.store(r.pointee.holders.load(ordering: .relaxed) &- 1, ordering: .relaxed)
    holding = false
}

/// Scheduler lock held: a runner could take a slot now.
func runSlotFree(_ vm: VMPointer) -> Bool {
    guard let r = unsafe vm.pointee.workers[0].pointee.runs else { return true }
    return unsafe r.pointee.holders.load(ordering: .relaxed) &- runnersAway(vm, r, seqCst: true) < r.pointee.cap
}

/// At a budget check: more runners hold a slot and are not away than the
/// cap (a call came back); `w`, a runner, should leave its Process.
@inline(__always)
func overCap(_ vm: VMPointer, _ w: WorkerPointer) -> Bool {
    guard let r = unsafe w.pointee.runs, unsafe isRunner(vm, w) else { return false }
    return unsafe r.pointee.holders.load(ordering: .relaxed) &- runnersAway(vm, r, seqCst: false) > r.pointee.cap
}

/// Scheduler lock held: wake the watcher, once until it sleeps again. A
/// watcher that is awake looks again before it sleeps (`watcherLoop`).
func wakeWatcherLocked(_ vm: VMPointer, _ r: RunSlotsPointer) {
    if unsafe r.pointee.watcherAwake.load(ordering: .sequentiallyConsistent) { return }
    unsafe r.pointee.watcherAwake.store(true, ordering: .sequentiallyConsistent)
    unsafe r.pointee.watchCond.signal()
    unsafe vm.count(.watcherWakes)
}

/// Scheduler lock held: what the watcher would do now. `want`: a runner
/// is away, a slot is free, work is waiting (a ready "any" Process, or an
/// outside signal nobody drains), and someone can take it (an idle runner,
/// or a spare not yet started). `exhausted`: all of that but the last.
/// The loads of `away` and of the outside signals' head are seq_cst, each
/// one half of a pair with the store on the other side (`awayBegin`,
/// `makeReadyLocked`, `pushExternal`). Whoever evaluates notes an episode of
/// "exhausted": `sparesExhausted` counts each episode once, whether the
/// watcher or a waker saw it (the follow-up's F3; a count made only by the
/// watcher read 0 when the last call went away after its last look).
func watcherWantLocked(_ vm: VMPointer, _ r: RunSlotsPointer) -> (want: Bool, exhausted: Bool) {
    let w = unsafe watcherState(vm, r)
    let l = unsafe r.pointee.locked
    if w.exhausted {
        if unsafe !l.pointee.exhaustedNoted {
            unsafe l.pointee.exhaustedNoted = true
            unsafe vm.count(.sparesExhausted)
        }
    } else {
        unsafe l.pointee.exhaustedNoted = false
    }
    return w
}

/// `watcherWantLocked`'s reading, with nothing noted.
func watcherState(_ vm: VMPointer, _ r: RunSlotsPointer) -> (want: Bool, exhausted: Bool) {
    let away = unsafe runnersAway(vm, r, seqCst: true)
    guard away > 0, unsafe r.pointee.holders.load(ordering: .relaxed) &- away < r.pointee.cap else { return (false, false) }
    let signals = unsafe r.pointee.signalsWatched
        && vm.pointee.externalHead.pointee.load(ordering: .sequentiallyConsistent) != 0
    guard unsafe signals || anyReadyLocked(vm, main: false) else { return (false, false) }
    if unsafe vm.pointee.sched.pointee.idleWorkers > 0 || r.pointee.locked.pointee.startedSpares < r.pointee.spares {
        return (true, false)
    }
    return (false, true)
}

/// Scheduler lock held: wake the watcher when it has something to do.
func wakeWatcherIfWantedLocked(_ vm: VMPointer) {
    guard let r = unsafe vm.pointee.workers[0].pointee.runs else { return }
    if unsafe watcherWantLocked(vm, r).want { unsafe wakeWatcherLocked(vm, r) }
}

/// The watcher's thread (the follow-up's table of its states and wake
/// paths is in docs/modules/ffi-leave-vm.md, "The follow-up"). Calling C,
/// part 4e (docs/modules/ffi-call-slices.md, W): work that has waited a
/// slice's worth of looks, each of which found every runner holding a slot
/// away in C, gets a runner as a call seen twice does (calls back to back
/// are never seen at two looks); W adds no state, no wait and no wake. Its
/// count is kept while the watcher sleeps beside waiting work.
///
/// Asleep (`watcherAwake` false, waiting untimed on `watchCond`), or awake
/// (true, looking every half millisecond). It goes to sleep only after it
/// stored false (seq_cst) and found, looking again, nothing to do: a call
/// that goes away between its first look and its sleep either is seen by
/// the second look or sees the watcher asleep and wakes it (`away` and
/// `watcherAwake`, each stored and then the other loaded, seq_cst). With
/// the spares used up and no idle runner it sleeps untimed as well
/// (`sparesExhausted` counts each such sleep): nothing it could do then;
/// a runner that comes back takes the work itself, and a runner that goes
/// idle looks at the work before it waits.
func watcherLoop(_ vm: VMPointer) {
    guard let r = unsafe vm.pointee.workers[0].pointee.runs else { return }
    unsafe r.pointee.watcherQoS.store(ThreadPriority.currentRaw(), ordering: .relaxed)
    let hook = unsafe vm.pointee.life.foreign.switches.watcherBeforeSleep
    var seen = Set<UInt64>()
    // Calling C, part 4e (docs/modules/ffi-call-slices.md, W): the looks,
    // since work began to wait, at which every runner holding a slot was
    // away in C; at a slice's worth of them (`sliceNs` over the half
    // millisecond between looks), at a look that finds them away, the
    // watcher acts as for a call seen twice. A look with no work waiting
    // sets the count back (a look in a stop or one that finds a holder in
    // Kajo code only does not count). Its own count: nothing else reads
    // it. The broken variant (`watcherIgnoresWaitedWork`) is the start's
    // watcher.
    //
    // The count outlives a sleep while work waits (docs/modules/
    // watcher-count-across-sleep.md): the watcher sleeps whenever its
    // evaluation finds no runner away, which a Process that calls C and
    // then works on the answer makes happen again and again, and a count
    // that ended there never came to a slice's worth (the broken variant
    // `watcherCountEndsAtSleep`). The price, by choice: work taken while
    // the watcher sleeps, and other work made ready, look the same to it,
    // so the new work may get its runner up to a slice's worth of looks
    // early (at its first look that finds every runner away in place of
    // its tenth, at the default slice), as it could before when both came
    // between two looks. Never with no work waiting: the act asks for work
    // at its own look (docs/models/run-slots.md, claim 3).
    var waitedLooks = 0
    let countEndsAtSleep = unsafe vm.pointee.life.foreign.switches.watcherCountEndsAtSleep
    let seam = unsafe vm.pointee.life.foreign.switches.awaySeam
    let slice = unsafe vm.pointee.config.sliceNs
    let sliceLooks = unsafe slice == 0 || vm.pointee.life.foreign.switches.watcherIgnoresWaitedWork
        ? Int.max : max(1, Int(slice / 500_000))
    // The locked state through its own pointer: a modification reached
    // through `r.pointee` reads to ThreadSanitizer as a write of the run
    // slots themselves (f7331d3's reports stayed until this).
    let l = unsafe r.pointee.locked
    unsafe schedLock(vm)
    while unsafe !l.pointee.watcherStop {
        if unsafe r.pointee.noRecheck {
            // The broken variant (F2): 8fca07b's watcher, which sleeps on
            // its first reading with relaxed words.
            let want = unsafe runnersAway(vm, r, seqCst: false) > 0 && anyReadyLocked(vm, main: false) && runSlotFree(vm)
            if !want {
                if let hook { hook() }
                unsafe r.pointee.watcherAwake.store(false, ordering: .relaxed)
                seen.removeAll()
                waitedLooks = 0
                unsafe r.pointee.watchCond.wait(vm.pointee.schedLock)
                continue
            }
        } else {
            var w = unsafe watcherWantLocked(vm, r)
            if unsafe w.exhausted && r.pointee.timedWhenExhausted { w.want = true }
            if !w.want {
                if let hook { hook() }
                unsafe r.pointee.watcherAwake.store(false, ordering: .sequentiallyConsistent)
                let again = unsafe watcherWantLocked(vm, r)
                if !again.want {
                    seen.removeAll()
                    // W's count ends here only when no work waits.
                    let waits = unsafe anyReadyLocked(vm, main: false) || (r.pointee.signalsWatched && externalPending(vm))
                    if countEndsAtSleep || !waits { waitedLooks = 0 }
                    unsafe r.pointee.watchCond.wait(vm.pointee.schedLock)
                    continue
                }
            }
        }
        unsafe r.pointee.watcherAwake.store(true, ordering: .sequentiallyConsistent)
        // The calls in C now, read under the safepoint mutex (never taken
        // while holding the scheduler lock: a collection takes the
        // scheduler lock under the safepoint mutex).
        unsafe schedUnlock(vm)
        let calls = unsafe awayCallsNow(vm).filter { unsafe isRunner(vm, vm.worker($0.worker)) }
        unsafe vm.count(.watcherLooks)
        let inStop = unsafe vm.pointee.flag.pointee.load(ordering: .relaxed) & 1 != 0
        if inStop { unsafe vm.count(.watcherLooksInStop) }
        // Calling C, part 4b, step 5 (docs/modules/ffi-parallel-calls.md):
        // while a stop is requested no runner runs Kajo code, and a worker
        // whose call came back during the stop stands at its door, its word
        // "away" (the lock-free way) or still listed as away (the mutex
        // way), for the stop's length: a call seen at two looks then is most
        // often no call in C at all, and a runner given in its place could
        // do nothing before the stop ends. So no call counts as seen twice
        // across a look taken in a stop, and the next look comes after 5 ms
        // in place of half a millisecond (a look takes the safepoint mutex);
        // a call still in C after the stop is seen at the two looks after
        // it. Beside stops with every verifier on, every call the watcher
        // saw twice was seen in a stop (`watcherTwiceInStop` was every one
        // of the lock-free way's 1197 to 1223 such looks in zero8, and their
        // spares used up 149 to 150 times; ~/kajo-scratch/ffi/parallel/
        // step5/zero8-2.txt).
        let stopped = unsafe inStop && !r.pointee.actsInStop
        let twice = !stopped && calls.contains { seen.contains($0.call.seq) }
        if twice {
            // Part 4b, step 5: what a call seen again was (a counter each).
            unsafe vm.count(.watcherTwice)
            if inStop { unsafe vm.count(.watcherTwiceInStop) }
            let again = calls.filter { seen.contains($0.call.seq) }
            if again.allSatisfy({ c in unsafe c.call.seq &>> 63 == 1
                    && AwayWord.state(vm.shared(c.worker).pointee.away.load(ordering: .relaxed)) == AwayWord.back }) {
                unsafe vm.count(.watcherTwiceBack)
            }
        }
        seen = stopped ? [] : Set(calls.map { $0.call.seq })
        unsafe schedLock(vm)
        let work = unsafe anyReadyLocked(vm, main: false)
            || (r.pointee.signalsWatched && !r.pointee.noRecheck && externalPending(vm))
        // Part 4e (W): a look with no work sets the count back; a look in
        // a stop, or one that finds a runner holding a slot in Kajo code,
        // does not count. A count of looks in a row was first: under the
        // sanitizer and load a loop's own Kajo code (its share of each
        // iteration grows) broke the row too often for the act to come
        // (docs/modules/ffi-call-slices.md, "As built").
        let holders = unsafe r.pointee.holders.load(ordering: .relaxed)
        let allAway = unsafe !stopped && holders > 0 && runnersAway(vm, r, seqCst: false) >= holders
        if !work { waitedLooks = 0 } else if allAway { waitedLooks &+= 1 }
        let waited = allAway && waitedLooks >= sliceLooks
        var acted = false
        if waited && !twice { unsafe vm.count(.watcherWaited) }
        if unsafe (twice || waited) && work && runSlotFree(vm) {
            waitedLooks = 0
            if unsafe vm.pointee.sched.pointee.idleWorkers > 0 {
                unsafe vm.pointee.schedCond.signal()
                unsafe vm.count(.watcherActs)
                acted = true
            } else if unsafe l.pointee.startedSpares < r.pointee.spares {
                unsafe vm.count(.watcherActs)
                acted = true
                let i = unsafe r.pointee.firstSpare &+ l.pointee.startedSpares
                unsafe l.pointee.startedSpares &+= 1
                unsafe startRunnerThread(vm, vm.worker(i))
                unsafe vm.count(.sparesStarted)
            } else if unsafe r.pointee.timedWhenExhausted || r.pointee.noRecheck {
                // The broken variants count at every look, as 8fca07b did;
                // otherwise the evaluation above counted the episode.
                unsafe vm.count(.sparesExhausted)
            }
            seen.removeAll()
        }
        seam.at(.watcherLooked, (work && allAway ? 1 : 0) + (acted ? 2 : 0))
        unsafe r.pointee.watchCond.wait(vm.pointee.schedLock, relativeNs: stopped ? 5_000_000 : 500_000)
    }
    unsafe schedUnlock(vm)
}

/// Start a background or spare worker's thread at user-initiated QoS.
func startRunnerThread(_ vm: VMPointer, _ w: WorkerPointer) {
    let (t, rc) = unsafe PlatformThread.create(priority: .userInitiated, arg: UnsafeMutableRawPointer(w)) { arg in
        let w = unsafe arg.assumingMemoryBound(to: Worker.self)
        unsafe backgroundLoop(w.pointee.vm.unsafelyUnwrapped, w)
        return nil
    }
    precondition(rc == 0, "pthread_create failed: \(rc)")
    unsafe w.pointee.thread = t
}

/// Start the watcher (`VM.start`, a VM with spares).
func startWatcher(_ vm: VMPointer) {
    guard let r = unsafe vm.pointee.workers[0].pointee.runs else { return }
    let (t, rc) = unsafe PlatformThread.create(priority: .userInitiated, arg: UnsafeMutableRawPointer(vm)) { arg in
        unsafe watcherLoop(arg.assumingMemoryBound(to: VMState.self))
        return nil
    }
    precondition(rc == 0, "pthread_create failed: \(rc)")
    let l = unsafe r.pointee.locked
    unsafe schedLock(vm)
    unsafe l.pointee.watcher = t
    unsafe schedUnlock(vm)
}

/// End and join the watcher (`VM.shutdown`).
func stopWatcher(_ vm: VMPointer) {
    guard let r = unsafe vm.pointee.workers[0].pointee.runs else { return }
    let l = unsafe r.pointee.locked
    unsafe schedLock(vm)
    unsafe l.pointee.watcherStop = true
    unsafe r.pointee.watchCond.signal()
    let t = unsafe l.pointee.watcher
    unsafe l.pointee.watcher = nil
    unsafe schedUnlock(vm)
    unsafe t?.join()
}
