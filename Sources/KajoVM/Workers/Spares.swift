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
// The watcher. One thread, asleep untimed while no runner is away beside
// ready work and a free slot. It is woken when a runner goes to C while work
// is ready (`awayBegin`), or work becomes ready while a runner is away and no
// worker is idle (`makeReadyLocked`), at most once until it sleeps again
// (`watcherAwake`). Awake, it looks every half millisecond: a call it has
// seen at two looks (one that has lasted that long) gets a runner in its
// place: an idle one signalled, else a spare's thread started, else nothing
// and `sparesExhausted` counts it. An idle VM wakes nothing: no runner is
// away, the watcher waits untimed, and a started spare waits untimed as
// every idle worker does.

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
    /// Of the runners, the ones away in C (written under the safepoint
    /// mutex, read anywhere, relaxed).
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

    init(cap: Int, firstSpare: Int, spares: Int) {
        self.cap = cap
        self.firstSpare = firstSpare
        self.spares = spares
        unsafe watchCond = makeCond()
        unsafe locked = lined(RunSlotsLocked())
    }
}

/// The run slots' state under the scheduler lock.
@safe struct RunSlotsLocked {
    var startedSpares = 0
    var watcher: PlatformThread? = nil
    var watcherStop = false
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

/// Scheduler lock held: may runner `w` (holding a slot or not) dequeue? A
/// holder over the cap gives its slot back here (a call came back).
func runSlotTake(_ vm: VMPointer, _ w: WorkerPointer, holding: inout Bool) -> Bool {
    guard let r = unsafe w.pointee.runs else { return true }
    let holders = unsafe r.pointee.holders.load(ordering: .relaxed)
    let away = unsafe r.pointee.away.load(ordering: .relaxed)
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
    return unsafe r.pointee.holders.load(ordering: .relaxed) &- r.pointee.away.load(ordering: .relaxed) < r.pointee.cap
}

/// At a budget check: more runners hold a slot and are not away than the
/// cap (a call came back); `w`, a runner, should leave its Process.
@inline(__always)
func overCap(_ vm: VMPointer, _ w: WorkerPointer) -> Bool {
    guard let r = unsafe w.pointee.runs, unsafe isRunner(vm, w) else { return false }
    return unsafe r.pointee.holders.load(ordering: .relaxed) &- r.pointee.away.load(ordering: .relaxed) > r.pointee.cap
}

/// Scheduler lock held: wake the watcher, once until it sleeps again.
func wakeWatcherLocked(_ vm: VMPointer, _ r: RunSlotsPointer) {
    if unsafe r.pointee.watcherAwake.load(ordering: .relaxed) { return }
    unsafe r.pointee.watcherAwake.store(true, ordering: .relaxed)
    unsafe r.pointee.watchCond.signal()
    unsafe vm.count(.watcherWakes)
}

/// The watcher's thread.
func watcherLoop(_ vm: VMPointer) {
    guard let r = unsafe vm.pointee.workers[0].pointee.runs else { return }
    unsafe r.pointee.watcherQoS.store(ThreadPriority.currentRaw(), ordering: .relaxed)
    var seen = Set<UInt64>()
    // The locked state through its own pointer: a modification reached
    // through `r.pointee` reads to ThreadSanitizer as a write of the run
    // slots themselves (f7331d3's reports stayed until this).
    let l = unsafe r.pointee.locked
    unsafe schedLock(vm)
    while unsafe !l.pointee.watcherStop {
        let want = unsafe r.pointee.away.load(ordering: .relaxed) > 0 && anyReadyLocked(vm, main: false) && runSlotFree(vm)
        if !want {
            unsafe r.pointee.watcherAwake.store(false, ordering: .relaxed)
            seen.removeAll()
            unsafe r.pointee.watchCond.wait(vm.pointee.schedLock)
            continue
        }
        unsafe r.pointee.watcherAwake.store(true, ordering: .relaxed)
        // The calls in C now, read under the safepoint mutex (never taken
        // while holding the scheduler lock: a collection takes the
        // scheduler lock under the safepoint mutex).
        unsafe schedUnlock(vm)
        let calls = unsafe awayCallsNow(vm).filter { unsafe isRunner(vm, vm.worker($0.worker)) }
        unsafe vm.count(.watcherLooks)
        let twice = calls.contains { seen.contains($0.call.seq) }
        seen = Set(calls.map { $0.call.seq })
        unsafe schedLock(vm)
        if unsafe twice && anyReadyLocked(vm, main: false) && runSlotFree(vm) {
            if unsafe vm.pointee.sched.pointee.idleWorkers > 0 {
                unsafe vm.pointee.schedCond.signal()
            } else if unsafe l.pointee.startedSpares < r.pointee.spares {
                let i = unsafe r.pointee.firstSpare &+ l.pointee.startedSpares
                unsafe l.pointee.startedSpares &+= 1
                unsafe startRunnerThread(vm, vm.worker(i))
                unsafe vm.count(.sparesStarted)
            } else {
                unsafe vm.count(.sparesExhausted)
            }
            seen.removeAll()
        }
        unsafe r.pointee.watchCond.wait(vm.pointee.schedLock, relativeNs: 500_000)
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
