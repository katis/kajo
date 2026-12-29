import Dispatch
import Synchronization

// External signals (docs/modules/workers.md "External signals and pending
// roots"): an MPSC Treiber stack of malloc'ed nodes that any thread pushes
// to without a lock and without touching the heap; a worker inside the VM
// takes the whole list with one exchange, reverses it to FIFO and signals
// each Semaphore. The pending-root table keeps a Semaphore alive while an
// operation that will signal it is outstanding.

/// The VM's end as the threads it does not join see it
/// (docs/modules/delay-outlives-vm.md): a small reference-counted cell with
/// its own lock, allocated apart from the VM state, so that a holder can
/// still consult it after `VM.destroy` has freed that state. Every way into
/// the VM from such a thread (`VMRef`, each Delay's timer) holds it and
/// touches the VM only inside `whileLive`, under the lock; `end` sets
/// `ended` under the same lock before `destroy` frees anything, so a signal
/// either finished before the end or does nothing and is counted. Lock
/// order: this lock, then the scheduler and pending-root mutexes (never the
/// other way: no VM thread takes it while holding those). The host's
/// `wakeMain` hook runs under it, so a hook may not signal the VM
/// synchronously (the shells' hooks only schedule a turn).
@safe final class VMLife: Sendable {
    struct State: Sendable {
        var ended = false
        /// Delay timers armed and not yet fired.
        var timersPending = 0
        /// Signals and roots refused because the VM had ended (a timer's
        /// included).
        var lateSignals: UInt64 = 0
        /// The known faults, part 1 (docs/modules/known-faults.md): how late
        /// each Delay's timer fired, fired minus due, both on the uptime
        /// clock, taken where the timer's block began (not where the lock
        /// was got). Kept under the cell's lock, which the timer takes
        /// anyway; read after `destroy` too.
        var lateness = DelayLateness()
        /// A strict timer for a Delay (docs/modules/strict-delay-timer.md):
        /// the timer sources of the pending Delays (forms `strict` and
        /// `percent`), held here from arming until they fired, whether the
        /// VM lives or has ended (a source nobody holds never fires,
        /// decision 69), and let go when they fired.
        var sources: [UInt64: DelayTimerSource] = [:]
        var nextSource: UInt64 = 0
        /// Sources made and not yet freed (`DelayTimerSource`'s deinit):
        /// what a test reads to see that a fired source was let go.
        var sourcesAlive = 0
        var sourcesMade: UInt64 = 0
    }
    private let state = Mutex(State())
    /// The broken variant (`TestSwitches.lateSignalsIgnoreEnd`), copied at
    /// the VM's making because the VM's config dies with it: the check is
    /// skipped and a late signal touches the freed VM. Run by hand only.
    let ignoresEnd: Bool
    /// The Delay queue (docs/modules/delay-queue.md): the serial queue every
    /// VM's Delay timers are armed on, at user-initiated, one for the
    /// process. A global queue (`DispatchQueue.global()`, the form before
    /// it) runs a timer's block only when one of its threads is free, so a
    /// process that filled every global queue held every Delay: on Linux
    /// and on the Mac a Delay never fired in 20 s. A serial queue's block
    /// got a thread in 5 of 5 probe runs on both systems with every global
    /// queue full. One for the process, not one per VM, by part 1's rule:
    /// 23 queues each with timers firing at once held 25 threads on Linux
    /// where one queue held 3. The queue holds no thread while nothing is
    /// queued on it; a global constant, made at the first Delay.
    static let processDelays = DispatchQueue(label: "kajo-delays", qos: .userInitiated)
    /// The broken variant (`VMTestSwitches.delaysOnGlobalQueue`), copied at
    /// the VM's making as `ignoresEnd` is: the timers go on the default
    /// global queue again.
    let delaysOnGlobalQueue: Bool
    /// The queue this VM's Delay timers are armed on.
    var delays: DispatchQueue { delaysOnGlobalQueue ? DispatchQueue.global() : Self.processDelays }

    /// How this VM's Delay timers are armed (`VMConfig.delayTimer`), copied
    /// at the VM's making as `delaysOnGlobalQueue` is.
    let timerForm: DelayTimerForm

    /// Calling C, part 1 (Foreign/ForeignCall.swift): the VM's table of
    /// resolved functions and the launch's stamp, one per VM.
    let foreign: ForeignState

    init(ignoresEnd: Bool = false, delaysOnGlobalQueue: Bool = false, timerForm: DelayTimerForm = .now,
         foreign: ForeignConfig? = nil) {
        self.foreign = ForeignState(foreign)
        self.ignoresEnd = ignoresEnd
        self.delaysOnGlobalQueue = delaysOnGlobalQueue
        self.timerForm = timerForm
    }

    /// Run `body` (which touches the VM) if the VM has not ended, holding
    /// the lock so the end waits for it. False, counted, when it had ended.
    @discardableResult
    func whileLive(_ body: () -> Void) -> Bool {
        state.withLock { s in
            if s.ended && !ignoresEnd {
                s.lateSignals &+= 1
                return false
            }
            body()
            return true
        }
    }

    /// A Delay's timer was armed (on a VM thread: the VM lives).
    func armTimer() { state.withLock { $0.timersPending += 1 } }

    /// A Delay's timer fired at `firedNs` and was due at `dueNs` (uptime
    /// nanoseconds): `body` signals, if the VM still lives. `source` names
    /// the timer source the cell held for it (forms `strict` and
    /// `percent`): it is let go here, under the lock, and cancelled and
    /// freed after it (its deinit takes the lock).
    func timerFired(firedNs: UInt64, dueNs: UInt64, source: UInt64? = nil, _ body: () -> Void) {
        let held: DelayTimerSource? = state.withLock { s in
            s.timersPending -= 1
            s.lateness.note(firedNs > dueNs ? firedNs - dueNs : 0)
            let held = source.flatMap { s.sources.removeValue(forKey: $0) }
            if s.ended && !ignoresEnd {
                s.lateSignals &+= 1
                return held
            }
            body()
            return held
        }
        held?.cancel()
    }

    /// Hold a Delay's timer source until it fires: answers its key, which
    /// the source's handler hands to `timerFired`. Before the source is
    /// resumed, so the handler cannot run first.
    func hold(_ source: DelayTimerSource) -> UInt64 {
        state.withLock { s in
            let key = s.nextSource
            s.nextSource &+= 1
            s.sources[key] = source
            return key
        }
    }

    /// A source was made (`DelayTimerSource.init`) or freed (its deinit).
    func noteSource(made: Bool) {
        state.withLock { s in
            if made {
                s.sourcesAlive += 1
                s.sourcesMade &+= 1
            } else {
                s.sourcesAlive -= 1
            }
        }
    }

    /// The timer sources: held (pending) and alive (not yet freed), and how
    /// many were made.
    var sourceCounts: (held: Int, alive: Int, made: UInt64) {
        state.withLock { s in (s.sources.count, s.sourcesAlive, s.sourcesMade) }
    }

    /// The VM ends: from here every signal is refused. Answers the timers
    /// still pending, each of which will fire into nothing.
    func end() -> Int {
        state.withLock { s in
            s.ended = true
            return s.timersPending
        }
    }

    var snapshot: State { state.withLock { $0 } }
}

/// A handle to a VM that any thread may hold: for `signalFromOutside`
/// from completion handlers and the shell. It may outlive the VM: after
/// `VM.destroy` its calls do nothing but count (`VM.lateSignals`), decided
/// under `VMLife`'s lock, which the end takes before freeing the VM.
@safe struct VMRef: @unchecked Sendable {
    let vm: VMPointer
    let life: VMLife

    /// Root `sem` in the pending-root table from any thread, for a signal
    /// whose drain frees it (`signalFromOutside`'s handle); -1 when the
    /// table is full or the VM has ended. The caller must know `sem` rooted
    /// while it asks.
    func rootPending(_ sem: Oop) -> Int {
        var h = -1
        life.whileLive { h = unsafe registerPending(vm, sem) }
        return h
    }

    /// Signal `sem` from any thread, VM or not. `handle` is the pending-root
    /// slot to free when the signal is drained (nil: `sem` is rooted some
    /// other way). Nothing when the VM has ended.
    func signalFromOutside(_ sem: Oop, handle: Int?) {
        life.whileLive { unsafe pushExternal(vm, sem, handle: handle) }
    }

    /// A Delay's timer fired (`startDelay`) at `firedNs`, due at `dueNs`;
    /// `source` is the key of the timer source the life cell held for it.
    func timerFired(_ sem: Oop, handle: Int?, firedNs: UInt64, dueNs: UInt64, source: UInt64? = nil) {
        life.timerFired(firedNs: firedNs, dueNs: dueNs, source: source) { unsafe pushExternal(vm, sem, handle: handle) }
    }
}

/// A Delay's one-shot timer source (forms `strict` and `percent`,
/// docs/modules/strict-delay-timer.md). The life cell holds it from arming
/// until it fired; its deinit cancels it, so a source nobody holds never
/// fires late, and counts it freed. Unchecked: Linux's Dispatch does not
/// mark `DispatchSourceTimer` `Sendable` (the Mac's does); the source is set
/// once at the making and libdispatch's `cancel` is safe from any thread.
@safe final class DelayTimerSource: @unchecked Sendable {
    let source: DispatchSourceTimer
    let life: VMLife

    init(_ source: DispatchSourceTimer, life: VMLife) {
        self.source = source
        self.life = life
        life.noteSource(made: true)
    }

    func cancel() { source.cancel() }

    deinit {
        source.cancel()
        life.noteSource(made: false)
    }
}

/// How late the Delays' timers fired (the known faults, part 1: the
/// owner's counter before the Delay queue): a sum and a maximum of fired
/// minus due, and how many were at least 10 ms and 100 ms late.
struct DelayLateness: Sendable, Equatable {
    var fired: UInt64 = 0
    var sumNs: UInt64 = 0
    var maxNs: UInt64 = 0
    var late10ms: UInt64 = 0
    var late100ms: UInt64 = 0

    mutating func note(_ ns: UInt64) {
        fired &+= 1
        sumNs &+= ns
        if ns > maxNs { maxNs = ns }
        if ns >= 10_000_000 { late10ms &+= 1 }
        if ns >= 100_000_000 { late100ms &+= 1 }
    }

    var meanMs: Double { fired == 0 ? 0 : Double(sumNs) / Double(fired) / 1e6 }
    var maxMs: Double { Double(maxNs) / 1e6 }
}

/// Push a signal of `sem` onto the external queue and wake a worker to
/// drain it. Any thread while the VM lives: its own threads call it
/// directly, any other through `VMRef`. `handle` as `signalFromOutside`'s.
/// Takes no lock for the push; waking an idle worker takes the scheduler
/// mutex, so the untimed idle wait cannot miss it.
func pushExternal(_ vm: VMPointer, _ sem: Oop, handle: Int?) {
    let node = UnsafeMutablePointer<ExternalNode>.allocate(capacity: 1)
    unsafe node.initialize(to: ExternalNode(sem: sem, handle: handle ?? -1, next: 0))
    let head = unsafe vm.pointee.externalHead
    var old = unsafe head.pointee.load(ordering: .relaxed)
    while true {
        unsafe node.pointee.next = old
        let (done, cur) = unsafe head.pointee.compareExchange(
            expected: old, desired: UInt(bitPattern: node), successOrdering: .sequentiallyConsistent, failureOrdering: .relaxed)
        if done { break }
        old = cur
    }
    unsafe vm.pointee.schedLock.lock()
    let idle = unsafe vm.pointee.sched.pointee.idleWorkers > 0
    if idle { unsafe vm.pointee.schedCond.signal() }
    // Calling C, part 3, the follow-up's F1: with no idle worker and a
    // runner away in C, the signal is work for the watcher (a spare drains
    // it at the top of its loop). The push above is seq_cst and so is the
    // load of `away` in `watcherWantLocked`: one half of the pair whose
    // other half is `awayBegin`'s store of `away` and load of the head.
    if !idle, let r = unsafe vm.pointee.workers[0].pointee.runs, unsafe r.pointee.signalsWatched && !r.pointee.noRecheck {
        unsafe wakeWatcherIfWantedLocked(vm)
    }
    unsafe vm.pointee.schedLock.unlock()
    // With no background worker to drain it, the main worker must.
    if unsafe !idle && vm.pointee.config.backgroundWorkers == 0, let h = unsafe vm.pointee.hooks.wakeMain {
        unsafe h(vm.pointee.hooks.context)
    }
}

struct ExternalNode {
    var sem: Oop
    var handle: Int
    var next: UInt
}

// MARK: - pending roots

/// Root `sem` until its operation completes. -1 when the table is full.
/// `building`: `sem` is an object a polled primitive is still building
/// (nothing else may name it until it is whole), which the instance walks
/// of primitives 167 to 170 skip (the review fixes, item 2).
func registerPending(_ vm: VMPointer, _ sem: Oop, building: Bool = false) -> Int {
    unsafe lockCounted(vm.pointee.pendingLock, vm, contended: .pendingContended)
    defer { unsafe vm.pointee.pendingLock.unlock() }
    let st = unsafe vm.pointee.pending
    var h = unsafe st.pointee.free
    if h >= 0 {
        unsafe st.pointee.free = vm.pointee.pendingNext[h]
    } else if unsafe st.pointee.highWater < vm.pointee.config.pendingCapacity {
        h = unsafe st.pointee.highWater
        unsafe st.pointee.highWater += 1
    } else {
        return -1
    }
    unsafe vm.pointee.pendingSlots[h] = sem.raw
    unsafe vm.pointee.pendingBuilding[h] = building ? 1 : 0
    unsafe st.pointee.count += 1
    return h
}

func unregisterPending(_ vm: VMPointer, _ h: Int) {
    if h < 0 { return }
    unsafe lockCounted(vm.pointee.pendingLock, vm, contended: .pendingContended)
    unsafe vm.pointee.pendingSlots[h] = 0
    unsafe vm.pointee.pendingBuilding[h] = 0
    unsafe vm.pointee.pendingNext[h] = vm.pointee.pending.pointee.free
    unsafe vm.pointee.pending.pointee.free = h
    unsafe vm.pointee.pending.pointee.count -= 1
    unsafe vm.pointee.pendingLock.unlock()
}

/// The native tier's core, part 2 (docs/modules/native-tier-core.md): a
/// forwarding stop (`becomeForward`, which rewrites the root registry, the
/// class table and the heap) rewrites the pending roots that name a
/// forwarded object too, or a root would name a freed entry. Part 2b of
/// docs/modules/native-tier-compile.md: no pending root names a method any
/// more; the requests' weak list does, and is rewritten here
/// (`nativeForwardRequests`); the publisher then hashes the new method and
/// publishes or drops the request. World stopped. Answers the roots and
/// slots rewritten.
@discardableResult
func forwardPendingRoots(_ vm: VMPointer, from: [Oop], to: [Oop]) -> Int {
    var map: [UInt64: UInt64] = [:]
    for (f, t) in zip(from, to) { map[f.raw] = t.raw }
    var n = 0
    unsafe vm.pointee.pendingLock.lock()
    for i in unsafe 0..<vm.pointee.pending.pointee.highWater {
        if let t = unsafe map[vm.pointee.pendingSlots[i]] {
            unsafe vm.pointee.pendingSlots[i] = t
            n += 1
        }
    }
    unsafe vm.pointee.pendingLock.unlock()
    // Part 2b of docs/modules/native-tier-compile.md: the requests' weak
    // list is a place that names an entry too (the model's
    // `forwardRewritesRequest`).
    n += unsafe nativeForwardRequests(vm, map)
    // Calling C, part 2, part 7: a forwarded method's oop may be given to
    // another method after this stop, so every worker's line of the last
    // binding it called is stale from now on.
    unsafe vm.pointee.life.foreign.generation.wrappingAdd(1, ordering: .relaxed)
    // What a stop inside a primitive does not see (docs/modules/
    // primitive-stops.md, item 2): a worker's held primitive method follows
    // the forward too (the worker is parked in this stop; it reads the word
    // back after its primitive).
    for k in unsafe 0..<vm.pointee.workerCount {
        if let t = unsafe map[vm.worker(k).pointee.primitiveMethod] {
            unsafe vm.worker(k).pointee.primitiveMethod = t
            n += 1
        }
    }
    n += unsafe forwardKept(vm, map)
    return n
}

/// The objects no walk may answer: the pending roots that polled primitives
/// are still building, what the workers' primitives offer their next round,
/// and the Array of what a structure's call has made ahead, from its making
/// to the call's end (the worker's own slot, `foreignHoldRoot`). World
/// stopped (the workers' words are their own).
func pendingBuildingObjects(_ vm: VMPointer) -> Set<UInt64> {
    var out = Set<UInt64>()
    unsafe vm.pointee.pendingLock.lock()
    for i in unsafe 0..<vm.pointee.pending.pointee.highWater where unsafe vm.pointee.pendingBuilding[i] != 0 {
        unsafe out.insert(vm.pointee.pendingSlots[i])
    }
    unsafe vm.pointee.pendingLock.unlock()
    let sw = unsafe vm.pointee.config.startOverSwitches
    for k in unsafe 0..<vm.pointee.workerCount {
        let o = unsafe vm.worker(k).pointee.startOver.offered
        if o != 0 && !sw.walkSeesOffered { out.insert(o) }
        let base = unsafe vm.worker(k).pointee.foreignSpanBase
        if base >= 0 && !sw.walkSeesAhead {
            let hold = unsafe foreignRootPeek(vm, base &+ foreignSpanSlots)
            if hold != 0 { out.insert(hold) }
        }
    }
    return out
}

// MARK: - draining

@inline(__always)
func externalPending(_ vm: VMPointer) -> Bool {
    unsafe vm.pointee.externalHead.pointee.load(ordering: .relaxed) != 0
}

/// Take every pending signal and signal its Semaphore, in the order they
/// were pushed. A worker inside the VM.
@inline(never)
func drainExternal(_ vm: VMPointer, _ w: WorkerPointer) {
    var list = unsafe vm.pointee.externalHead.pointee.exchange(0, ordering: .acquiring)
    if list == 0 { return }
    var fifo: UInt = 0
    while list != 0 {
        let n = unsafe UnsafeMutablePointer<ExternalNode>(bitPattern: list).unsafelyUnwrapped
        list = unsafe n.pointee.next
        unsafe n.pointee.next = fifo
        fifo = UInt(bitPattern: n)
    }
    let om = unsafe vm.pointee.om
    var count: UInt64 = 0
    while fifo != 0 {
        let n = unsafe UnsafeMutablePointer<ExternalNode>(bitPattern: fifo).unsafelyUnwrapped
        fifo = unsafe n.pointee.next
        let sem = unsafe n.pointee.sem
        // Defensive: a Semaphore whose root was lost is counted, not
        // signalled (it would write into whatever reused the entry).
        if om.isUsedReference(sem) && om.classIndex(of: sem) == WellKnown.semaphore {
            unsafe signalSemaphore(vm, w, sem)
        } else {
            unsafe vm.count(.staleExternalSignals)
        }
        unsafe unregisterPending(vm, n.pointee.handle)
        unsafe n.deallocate()
        count &+= 1
    }
    unsafe vm.count(.externalSignals, count)
    unsafe vm.count(.externalDrains)
}

/// `nil delay: ms signal: sem`: a one-shot GCD timer on the process's Delay queue (`VMLife.delays`) signals `sem` from outside after `ms`. Not a VM wakeup: no VM thread waits on a timer.
/// The timer holds the VM's life cell, not only its pointer: if the VM has ended when it fires, it does nothing (docs/modules/delay-outlives-vm.md;
/// `VMEndReport.timersPending` counts the timers pending at the end). Out of line: the closure and the cell's retain stay off the primitive path.
@inline(never)
func startDelay(_ vm: VMPointer, ms: Int, sem: Oop) -> Bool {
#if KAJO_SEEDED
    if Seeded.isScheduled { seededRefuses("a Delay (\(ms) ms): its timer would fire on a GCD queue outside the schedule") }
#endif
    let h = unsafe vm.pointee.config.testSwitches.noPendingRoots ? -1 : registerPending(vm, sem)
    let unrooted = unsafe vm.pointee.config.testSwitches.noPendingRoots
    if h < 0 && !unrooted { return false }
    let ref = unsafe VMRef(vm: vm, life: vm.pointee.life)
    let life = ref.life
    life.armTimer()
    let armed = DispatchTime.now()
    let due = armed.uptimeNanoseconds &+ UInt64(max(ms, 0)) &* 1_000_000
    let handle = h < 0 ? nil : h
    switch life.timerForm {
    case .now:
        life.delays.asyncAfter(deadline: armed + .milliseconds(ms)) {
            let fired = DispatchTime.now().uptimeNanoseconds
            ref.timerFired(sem, handle: handle, firedNs: fired, dueNs: due)
        }
    case .strict, .percent:
        // A strict timer for a Delay (docs/modules/strict-delay-timer.md):
        // a one-shot source the system may not hold back past its leeway,
        // held by the life cell until it fires.
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: life.delays)
        let key = life.hold(DelayTimerSource(t, life: life))
        t.schedule(deadline: armed + .milliseconds(ms), repeating: .never,
                   leeway: .nanoseconds(DelayTimerForm.leewayNs(life.timerForm, ms: ms)))
        t.setEventHandler {
            let fired = DispatchTime.now().uptimeNanoseconds
            ref.timerFired(sem, handle: handle, firedNs: fired, dueNs: due, source: key)
        }
        t.resume()
    }
    return true
}
