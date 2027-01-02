import Synchronization

/// Calling C, part 3: no call for `n` participants.
private func awayCalls(_ n: Int) -> UnsafeMutablePointer<AwayCall> {
    let p = UnsafeMutablePointer<AwayCall>.allocate(capacity: n)
    unsafe p.initialize(repeating: AwayCall(), count: n)
    return unsafe p
}

/// False flags for `n` participants.
private func flags(_ n: Int) -> UnsafeMutablePointer<Bool> {
    let p = UnsafeMutablePointer<Bool>.allocate(capacity: n)
    unsafe p.initialize(repeating: false, count: n)
    return unsafe p
}

/// A VM over a loaded image: the main worker, the background workers and
/// the host worker, the scheduler, safepoints and external signals. The
/// host surface (tests, `kajo run`, later the shells). Every method may be
/// called from any thread: each enters the VM like a primitive does
/// (AGENTS.md: host code never reads the heap outside the VM). The image
/// is loaded before the VM is made and not loaded into afterwards.
@safe final class VM: @unchecked Sendable {
    let image: Image
    let state: VMPointer
    /// The VM's end as threads it does not join see it (`VMLife`): held
    /// here too, so the counts stay readable after `destroy`.
    let life: VMLife
    private var hostRoots: [Oop: RootHandle] = [:]  // under hostLock
    private var started = false

    init(image: Image, config: VMConfig = VMConfig()) {
        self.image = image
        var config = config
        if !config.stress.isEmpty { config.pollEvery = 1 }
        let om = image.om
        // Calling C, part 3, part 4: the spare workers sit between the
        // background workers and the host's (always the last).
        let workerCount = config.workerSlots
        // Module 8c: room for every saved Process the image holds.
        if image.hasSavedProcesses { config.recordCapacity = max(config.recordCapacity, savedProcessCount(image) + 1024) }
        // The safepoint flag and (word 2) module 5's barrier word, one line.
        let flag = unsafe makeFlagLine()
        let workers = UnsafeMutablePointer<WorkerPointer>.allocate(capacity: workerCount)
        precondition(MemoryLayout<WorkerShared>.size <= 128, "a worker's shared words fit one line")
        // The participants outside the worker table: module 5's marker
        // (workerCount), module 7's young collector (+ 1) and the native
        // tier's publisher (+ 2, docs/modules/native-tier-core.md part 2).
        let shared = UnsafeMutableRawPointer.allocate(byteCount: 128 * (workerCount + 3), alignment: 128)
        for i in 0..<(workerCount + 3) {
            unsafe (shared + 128 * i).bindMemory(to: WorkerShared.self, capacity: 1).initialize(to: WorkerShared())
        }
        let counters = UnsafeMutablePointer<Atomic<UInt64>>.allocate(capacity: Counter.allCases.count)
        for i in 0..<Counter.allCases.count { unsafe (counters + i).initialize(to: Atomic(0)) }
        let queues = UnsafeMutablePointer<UInt64>.allocate(capacity: 2 * Priority.count * Affinity.count)
        unsafe queues.initialize(repeating: 0, count: 2 * Priority.count * Affinity.count)
        let records = UnsafeMutablePointer<ProcessRecord>.allocate(capacity: config.recordCapacity)
        unsafe records.initialize(repeating: ProcessRecord(), count: config.recordCapacity)
        let pendingSlots = UnsafeMutablePointer<UInt64>.allocate(capacity: config.pendingCapacity)
        unsafe pendingSlots.initialize(repeating: 0, count: config.pendingCapacity)
        let pendingNext = UnsafeMutablePointer<Int>.allocate(capacity: config.pendingCapacity)
        unsafe pendingNext.initialize(repeating: -1, count: config.pendingCapacity)
        let pendingBuilding = UnsafeMutablePointer<UInt8>.allocate(capacity: config.pendingCapacity)
        unsafe pendingBuilding.initialize(repeating: 0, count: config.pendingCapacity)
        let stops = unsafe UnsafeMutablePointer<StopRecord>.allocate(capacity: SafepointState.stopLog)
        let life = VMLife(ignoresEnd: config.testSwitches.lateSignalsIgnoreEnd, delaysOnGlobalQueue: config.testSwitches.delaysOnGlobalQueue, timerForm: config.delayTimer,
                          foreign: config.foreign)
        self.life = life
        let raw = unsafe UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<VMState>.stride, alignment: 128)
        unsafe state = raw.bindMemory(to: VMState.self, capacity: 1)
        unsafe state.initialize(to: VMState(
            om: om, image: image, config: config, nilObject: image.nilObject, workers: workers, workerCount: workerCount,
            flag: flag, safepoint: lined(SafepointState(stops: stops, parts: .allocate(capacity: workerCount + 3),
                                                        inside: flags(workerCount + 3), blocking: flags(workerCount + 3),
                                                        away: flags(workerCount + 3), awayCalls: awayCalls(workerCount + 3))),
            safepointLock: makeMutex(), safepointCond: makeCond(),
            sched: lined(SchedulerState(hopLatencies: RecordRing(capacity: config.logCapacity))), queues: queues, records: records, schedLock: makeMutex(), schedCond: makeCond(),
            doneCond: makeCond(), externalHead: lined(Atomic<UInt>(0)), pending: lined(PendingState()),
            pendingSlots: pendingSlots, pendingNext: pendingNext, pendingBuilding: pendingBuilding, pendingLock: makeMutex(), hostLock: makeMutex(),
            workerShared: shared, errors: LockedState.make(ErrorLog()), counters: counters,
            finalization: lined(FinalizationState()), epoch: lined(VMWord<UInt64>(1)), hazardsHeld: lined(VMWord<Int>(0)),
            enterWindow: lined(EnterWindowHook()), saveHold: lined(Atomic<Bool>(false)), slowPolls: lined(Atomic<Int>(0)),
            savedImages: SavedImages(), intern: lined(InternState()), internLock: makeMutex(), life: life))
        // Calling C, part 3: the broken variant of the proxy's scan.
        unsafe state.pointee.safepoint.pointee.awayNoScan = config.foreign?.switches.awayNotScanned ?? false
        // Calling C, part 4a: the stopper's and the opener's side.
        unsafe state.pointee.safepoint.pointee.fastRules = config.foreign?.switches.fastStopRules ?? FastStopRules()
        let seed = config.perturb?.seed ?? 0x9E37_79B9_7F4A_7C15
        for i in 0..<workerCount {
            unsafe workers[i] = Worker.make(image: image, vm: state, index: i, isMain: i == 0, flag: flag,
                                            pollEvery: config.pollEvery, seed: seed &+ UInt64(i) &* 0x9E37_79B9)
            // Calling C, part 4b: the calling-C state, unretained (its
            // lifetime is written at `Worker.foreign`).
            unsafe workers[i].pointee.foreign = Unmanaged.passUnretained(life.foreign).toOpaque()
        }
        // Calling C, part 4c's follow-up: each worker's own pending-root
        // slots for the objects of its spans, reserved once here (no worker
        // runs yet), below `highWater` from before any reader of the pending
        // roots runs, never on the free list and never in `count`. None when
        // the VM calls no C or the table has no room for them.
        // Each worker's slots on a 128-byte line of their own (the rule's
        // rows on part 3's first form: four workers' slots side by side on
        // one line kept eight callers of a span at 1.85 times one caller's
        // time, the seq_cst stores of eight workers writing two lines;
        // 1.10 on lines of their own); the slots
        // skipped to reach the first line are 0 for ever, below `highWater`
        // and on no free list, which every reader reads as no root.
        if config.foreign != nil {
            let st = unsafe state.pointee.pending
            let line = 128 / MemoryLayout<UInt64>.stride
            var first = unsafe st.pointee.highWater
            let at = unsafe UInt(bitPattern: state.pointee.pendingSlots)
            while (at &+ UInt(first &* MemoryLayout<UInt64>.stride)) % 128 != 0 { first &+= 1 }
            let end = first &+ line &* workerCount
            if end <= config.pendingCapacity {
                for i in 0..<workerCount { unsafe workers[i].pointee.foreignSpanBase = first &+ i &* line }
                unsafe st.pointee.highWater = end
            }
        }
        // Calling C, part 3, part 4: the run slots and the watcher's state.
        if config.spareWorkers > 0 {
            let runs = unsafe lined(RunSlots(cap: config.backgroundWorkers, firstSpare: config.backgroundWorkers + 1,
                                             spares: config.spareWorkers, switches: config.foreign?.switches ?? ForeignTestSwitches()))
            for i in 0..<workerCount { unsafe workers[i].pointee.runs = UnsafePointer(runs) }
        }
        // AOT 1: bind the native module before anything runs or allocates
        // (the image is as loaded: nothing young).
        // The native tier's core, part 2: several units, bound now or one
        // group at a time while workers run (requests held by pending roots).
        if let module = config.native {
            let (b, report) = unsafe bindNative(image, [module] + config.nativeUnits, late: config.nativeBindLate,
                                                vm: state, requestOrder: config.nativeRequestOrder, workers: workerCount, jit: config.nativeJit)
            nativeReport = report
            if let b = unsafe b {
                let p = UnsafeMutablePointer<NativeBinding>.allocate(capacity: 1)
                unsafe p.initialize(to: b)
                unsafe state.pointee.native = p
                for i in 0..<workerCount { unsafe attachNative(workers[i], p) }
                // Part 3's follow-up: the broken variant with no leave at a
                // native poll (the workers do not see a reuse waiting).
                if config.nativeTestSwitches.nativeNoEpochLeave {
                    for i in 0..<workerCount { unsafe workers[i].pointee.nativeTier.codeEpochWanted = nil }
                }
                // Part 3: a forward unbinds through the bound list, and the
                // stop-the-world mark walks it as a weak list.
                let vmState = unsafe state
                unsafe om.gc.pointee.nativeUnbound = { o in unsafe nativeUnbindForward(vmState, o) }
                unsafe om.gc.pointee.nativeDeaths = { dead in _ = unsafe nativeDeathPass(vmState, dead: dead) }
                if let ps = unsafe p.pointee.publisher {
                    unsafe ps.pointee.worker = Worker.make(image: image, vm: state, index: workerCount + 2, isMain: false,
                                                           flag: flag, pollEvery: config.pollEvery, seed: seed)
                    unsafe ps.pointee.intervalUs = config.nativePublishIntervalUs
                }
            }
        }
        unsafe NurseryShared.install(state)
        unsafe MarkingShared.install(state)
        unsafe RelocationShared.install(state)
        unsafe YoungShared.install(state)
        unsafe state.pointee.epochsOn = state.pointee.relocation != nil || state.pointee.young != nil
        // Module 8c: an image with saved Processes resumes them: installed
        // before any worker starts, rooted for the host.
        if image.hasSavedProcesses {
            let (ps, saver) = unsafe host { w in unsafe installSavedProcesses(state, w) }
            unsafe host { _ in for p in ps { keep(p) } }
            resumedProcesses = ps
            resumedSaver = saver == image.nilObject ? nil : saver
        }
    }

    /// AOT 1: what binding the native module did (nil: none was given).
    private(set) var nativeReport: NativeBindReport? = nil

    /// The native tier's core, part 2: publish the next request's group on
    /// this thread, as the publisher (no publisher thread runs: a VM with
    /// late binding and `nativePublisherThread` off, or not started). Never
    /// from a worker or inside `host`.
    @discardableResult
    func publishNativeNext() -> NativePublishOutcome { unsafe publishNext(state) }

    /// End the publisher thread (joined; `shutdown` does it too): a host
    /// that reads the bound list while workers still run (`kajo test`'s
    /// summary) ends the publication first.
    func endNativePublication() { unsafe stopPublisherThread(state) }

    /// The test hook at the publisher's points (set before it publishes).
    func setNativePublishHook(_ hook: NativePublishHook) {
        guard let ps = unsafe state.pointee.native?.pointee.publisher else { return }
        unsafe ps.pointee.hook = hook
    }

    /// Whether a stop is requested now (the safepoint mutex taken): a test's
    /// hook waits on it to know a stop waits for the publisher.
    var stopRequestedNow: Bool {
        unsafe state.pointee.safepointLock.lock()
        let r = unsafe state.pointee.safepoint.pointee.requested
        unsafe state.pointee.safepointLock.unlock()
        return r
    }

    /// Requests made, and the bound list's length (read when nothing
    /// publishes: after `shutdown`, or on the publishing thread). Part 3:
    /// the bind's requests; those made at run time are counted
    /// (`nativeRequestsAtRunTime`).
    var nativeRequests: Int { unsafe state.pointee.native?.pointee.publisher?.pointee.requests.count ?? 0 }

    /// Part 3: each unit's state (`NativeUnitState`) and count of live
    /// groups, the code epoch E, the longest wait for it, the native
    /// verifier's last messages, the workers' leaves at a native poll for
    /// the epoch (read when nothing publishes, or in a stop).
    var nativeUnitStates: [Int] {
        guard let b = unsafe state.pointee.native else { return [] }
        let n = unsafe b.pointee.made.pointee.load(ordering: .acquiring)
        return (0..<n).map { unsafe b.pointee.lives[$0].state.load(ordering: .acquiring) }
    }
    var nativeUnitGroups: [Int] {
        guard let b = unsafe state.pointee.native else { return [] }
        let n = unsafe b.pointee.made.pointee.load(ordering: .acquiring)
        return (0..<n).map { unsafe b.pointee.lives[$0].groups.load(ordering: .relaxed) }
    }
    /// Worker `i`'s code epoch word (`codeQuiescent` while no native code is
    /// on its stack), read atomically: a test sees a worker inside native
    /// code without reading its plain counters.
    func nativeCodeEpochWord(worker i: Int) -> UInt64 {
        guard let b = unsafe state.pointee.native, unsafe i < b.pointee.codeEpochCount else { return codeQuiescent }
        return unsafe b.pointee.codeEpochWords[i].pointee.load(ordering: .acquiring)
    }
    var nativeCodeEpoch: UInt64 { unsafe state.pointee.native?.pointee.codeEpochNow.pointee.load(ordering: .acquiring) ?? 0 }
    var nativeCodeEpochWaitMaxNs: UInt64 { unsafe state.pointee.native?.pointee.shared.pointee.epochWaitMaxNs.load(ordering: .relaxed) ?? 0 }
    var nativeVerifierMessages: [String] {
        guard let b = unsafe state.pointee.native else { return [] }
        var m: [String] = []
        withWorldStopped { m = unsafe b.pointee.bound.pointee.messages }
        // Beside the list: the uses of the publishing thread's own state its
        // check refused, which are kept with no lock (`NativePublisherMisuse`).
        if let ps = unsafe b.pointee.publisher { m += unsafe ps.misuseMessages }
        return m
    }
    var nativeEpochLeaves: UInt64 {
        var n: UInt64 = 0
        for i in unsafe 0..<state.pointee.workerCount { n &+= unsafe state.worker(i).pointee.nativeTier.epochLeaves }
        return n
    }
    /// The units retired (state retired or released), by index.
    var nativeRetiredUnits: [Int] {
        nativeUnitStates.enumerated().filter { $0.element >= NativeUnitState.retired }.map(\.offset)
    }

    /// Part 3: release the retired ranges whose code epoch passed (what the
    /// publisher thread does), on this thread; never from a worker.
    func serviceNativeRetired() {
        guard let b = unsafe state.pointee.native, let ps = unsafe b.pointee.publisher else { return }
        unsafe serviceRetired(state, b, ps)
    }

    /// Part 3: the test hook inside three wrappers, for every worker (set
    /// before any worker runs native code; nil removes it).
    func setNativeWrapperHook(_ hook: UnsafeMutablePointer<NativeWrapperHook>?) {
        for i in unsafe 0..<state.pointee.workerCount { unsafe state.worker(i).pointee.nativeTier.wrapperHook = hook }
    }

    /// Part 3, tests only: on worker `worker`'s own thread, inside a
    /// wrapper's test hook (its registers saved): park if a stop is
    /// requested, as a poll does. Answers whether it parked.
    @discardableResult
    func parkIfStopRequested(worker: Int) -> Bool {
        let w = unsafe state.worker(worker)
        guard unsafe state.pointee.flag.pointee.load(ordering: .relaxed) & 1 != 0 else { return false }
        unsafe park(state, w)
        return true
    }

    /// Part 3, tests only: unbind these methods' groups in a host stop as a
    /// death would (the line emptied, the bound list, the unit's count, a
    /// retirement at 0) without freeing them, so that a wrapper's raw
    /// method oop stays valid while its unit retires. Answers how many
    /// were bound.
    @discardableResult
    func unbindNativeForTest(_ methods: [Oop]) -> Int {
        var n = 0
        withWorldStopped {
            guard let b = unsafe state.pointee.native else { return }
            for m in methods {
                // Inlined sends, part 1a: the seam follows a dependency.
                for d in unsafe b.pointee.bound.pointee.dependents(of: m.raw) {
                    if let i = unsafe b.pointee.bound.pointee.index[d] { unsafe unbindBound(state, b, i, .test) }
                }
                if let i = unsafe b.pointee.bound.pointee.index[m.raw] {
                    unsafe unbindBound(state, b, i, .test)
                    n += 1
                }
            }
        }
        return n
    }

    /// Part 3: replace each method by a copy of it (the same bytecodes
    /// object's bytes copied, the same literal frame, read-only and pinned
    /// for good) installed in its class under its selector, as the install
    /// primitive does, each in a stop of its own; with late binding the copy
    /// becomes a request (`nativeRequestAtInstall`). The old method is
    /// garbage once no frame runs it. Tests only. Answers the copies.
    /// The same for the methods `selectors` name in nil's class, each
    /// looked up in its own stop (no heap read outside the VM): for a test
    /// thread that replaces methods while workers run.
    @discardableResult
    func replaceMethods(selectors: [String]) -> Int {
        var n = 0
        let cls = classIndexOf(image.om, image.nilObject.raw)
        for name in selectors {
            var made = Oop.none
            unsafe host { w in
                _ = unsafe stopWorld(state, w, retry: true) { _ in
                    guard let sel = image.symbol(name) else { return }
                    let old = lookupMethod(image.om, nilObject: image.nilObject, classIndex: cls, selector: sel)
                    if old.isObject { made = unsafe replaceMethodInStop(state, w, old) }
                }
            } as Void
            if made != .none { n += 1 }
        }
        return n
    }

    @discardableResult
    func replaceMethods(_ methods: [Oop]) -> [Oop] {
        var out: [Oop] = []
        for old in methods {
            var made = Oop.none
            unsafe host { w in
                _ = unsafe stopWorld(state, w, retry: true) { _ in made = unsafe replaceMethodInStop(state, w, old) }
            } as Void
            if made != .none { out.append(made) }
        }
        return out
    }
    var nativeBoundCount: Int { unsafe state.pointee.native?.pointee.bound.pointee.entries.count ?? 0 }
    var nativeUnitCount: Int { unsafe state.pointee.native?.pointee.made.pointee.load(ordering: .acquiring) ?? 0 }

    /// Generated returns into a caller of another unit, summed over the
    /// workers (counted by units made with `LOWER_COUNT_UNIT_RETURNS`).
    var nativeCrossUnitReturns: UInt64 {
        var n: UInt64 = 0
        for i in unsafe 0..<state.pointee.workerCount { n &+= unsafe state.worker(i).pointee.nativeTier.crossUnitReturns }
        return n
    }

    /// AOT 1: the native engine's counters, summed over the workers.
    var nativeCounters: NativeCounters {
        var c = NativeCounters()
        for i in unsafe 0..<state.pointee.workerCount { unsafe c.add(state.worker(i).pointee.native.counters) }
        return c
    }

    /// Module 8c: the Processes this VM resumed from its image (rooted for
    /// the host), in the image's order, and the one that saved it.
    private(set) var resumedProcesses: [Oop] = []
    private(set) var resumedSaver: Oop? = nil

    /// Module 8c: the images this VM saved for its host (`Smalltalk
    /// snapshot: nil`, the poll trigger), oldest first; taking clears them.
    func takeSavedImages() -> [[UInt8]] { unsafe state.pointee.savedImages.take() }

    var config: VMConfig { unsafe state.pointee.config }
    /// The worker table's size: main, background, spare and host workers.
    var workerCount: Int { unsafe state.pointee.workerCount }
    var ref: VMRef { unsafe VMRef(vm: state, life: life) }

    /// Signals and roots refused because the VM had ended, a late Delay's
    /// timer included (readable after `destroy`).
    var lateSignals: UInt64 { life.snapshot.lateSignals }

    /// Delay timers armed and not yet fired (tests: open question 3 of
    /// docs/modules/delay-outlives-vm.md; no host surface reads it).
    var timersPending: Int { life.snapshot.timersPending }

    /// How late this VM's Delays fired (the known faults, part 1; readable
    /// after `destroy`).
    var delayLateness: DelayLateness { life.snapshot.lateness }

    /// Set before `start` (no closure built in `@MainActor` context may run
    /// on a VM thread; these are C function pointers).
    var hooks: VMHooks {
        get { unsafe state.pointee.hooks }
        set {
            precondition(!started, "hooks are set before any worker starts")
            unsafe state.pointee.hooks = newValue
        }
    }

    /// Start the background workers' threads at user-initiated QoS, the
    /// marker thread and module 7's young collector thread.
    func start() {
        precondition(!started)
        started = true
        // Allocation stalls: the marker thread first, its Mach port stored
        // before any worker runs, so a background worker that stalls finds
        // the collector it waits for (`stallsEnabled`) from its first slice.
        unsafe startMarkerThread(state)
        for i in 1...max(1, config.backgroundWorkers) where i <= config.backgroundWorkers {
            unsafe startRunnerThread(state, state.worker(i))
        }
        // Calling C, part 3, part 4: the spares start when the watcher wants
        // one.
        unsafe startWatcher(state)
        unsafe startYoungCollector(state)
        if config.nativeBindLate && config.nativePublisherThread { unsafe startPublisherThread(state) } else if config.nativeJit != nil && config.nativePublisherThread { unsafe startCompileThread(state) }
    }

    /// Stop and join the background workers (each finishes its slice).
    /// Processes stay as they are.
    /// Calling C, part 3, part 5: a worker still inside a C call is waited
    /// for at most `awayBoundNs`; one still away then is not joined (its
    /// thread is detached) and its call is named in the answer and in
    /// `abandonedCalls`: the VM must then not be destroyed, since that
    /// thread comes back to it when C returns (`ShellVM.close` keeps it).
    @discardableResult
    func shutdown(awayBoundNs: UInt64 = 5_000_000_000) -> [String] {
        unsafe stopPublisherThread(state)
        unsafe stopWatcher(state)
        unsafe state.pointee.schedLock.lock()
        unsafe state.pointee.sched.pointee.shutdown = true
        unsafe state.pointee.schedCond.broadcast()
        unsafe state.pointee.schedLock.unlock()
        var abandoned: [String] = []
        let deadline = awayBoundNs == .max ? .max : nanoseconds() &+ awayBoundNs
        // Calling C, part 4d (docs/modules/ffi-main-thread.md, step 1): the
        // main worker has no thread of its own to join; its host's thread
        // turns it. A close made on that thread finds it outside the VM; one
        // made from another thread may find it inside a turn, or in C: it is
        // waited for while it is inside, and given up on when it is in C past
        // the bound, as a background worker's call is (the VM is then kept:
        // the host's thread comes back into it when C returns).
        if unsafe !state.pointee.life.foreign.switches.shutdownIgnoresMain, let name = mainWorkerLeft(deadline: deadline) {
            abandoned.append(name)
        }
        for i in unsafe 0..<state.pointee.workerCount {
            if let t = unsafe state.worker(i).pointee.thread {
                if unsafe state.pointee.life.foreign.switches.shutdownJoinsUntimed {
                    // The broken variant (the follow-up's F4): 8fca07b's
                    // check, once, and an untimed join.
                    while let _ = awayCall(i), nanoseconds() < deadline { Sleep.microseconds(1_000) }
                    if let name = awayCall(i) {
                        abandoned.append(name)
                        unsafe t.detach()
                    } else {
                        unsafe t.join()
                    }
                    unsafe state.worker(i).pointee.thread = nil
                    continue
                }
                // The follow-up's F4: a worker that runs Kajo code when it
                // is looked at may enter C afterwards (its slice goes on
                // past `shutdown`); it is joined once its thread has left
                // its loop, and given up on when it is in C past the bound.
                // A worker in Kajo code is waited for as before (it ends at
                // its next dequeue).
                let line = unsafe state.shared(i)
                while true {
                    if unsafe line.pointee.exited.load(ordering: .acquiring) {
                        unsafe t.join()
                        break
                    }
                    if nanoseconds() >= deadline, let name = awayCall(i) {
                        abandoned.append(name)
                        unsafe t.detach()
                        break
                    }
                    Sleep.microseconds(1_000)
                }
                unsafe state.worker(i).pointee.thread = nil
            }
        }
        unsafe stopYoungCollector(state)
        unsafe stopMarkerThread(state)
        abandonedCalls = abandoned
        return abandoned
    }

    /// Part 4d, step 1: wait while the main worker is inside the VM (a turn
    /// on its host's thread); the C function it is in when it is still in a
    /// call at `deadline`, nil once it is outside. Calling C, part 4e, step
    /// 0e: still inside at `deadline` and not in C (a host callback that
    /// holds the turn, a close made from inside the turn itself), it is
    /// given up on by name as a call in C is (`mainTurnName`; the VM is
    /// kept: the host's thread is still in it).
    private func mainWorkerLeft(deadline: UInt64) -> String? {
        while true {
            unsafe state.pointee.safepointLock.lock()
            let inside = unsafe state.pointee.safepoint.pointee.inside[0]
            unsafe state.pointee.safepointLock.unlock()
            if !inside { return nil }
            if nanoseconds() >= deadline {
                if let name = awayCall(0) { return name }
                if unsafe !state.pointee.life.foreign.switches.mainTurnUnbounded { return VM.mainTurnName }
            }
            Sleep.microseconds(1_000)
        }
    }

    /// What a close names when it gave up on the main worker inside a turn
    /// and not in C (part 4e, step 0e).
    static let mainTurnName = "(the main worker's turn)"

    /// Calling C, part 3, part 5: the C function worker `i` is in a call of
    /// now, nil when it is not away.
    func awayCall(_ i: Int) -> String? {
        for (k, c) in unsafe awayCallsNow(state) where k == i {
            guard let e = unsafe c.entry else { return "?" }
            return unsafe Unmanaged<ForeignEntry>.fromOpaque(e).takeUnretainedValue().name
        }
        return nil
    }

    /// Calling C, part 4a, tests: worker `i`'s word (its call's number
    /// times four, plus 0 inside, 1 away, 2 back), read relaxed.
    func awayWordForTest(_ i: Int) -> UInt64 { unsafe state.shared(i).pointee.away.load(ordering: .relaxed) }

    /// Calling C, part 4a, tests: the function worker `i`'s call record
    /// names, read relaxed (nil when none was written).
    func callEntryNameForTest(_ i: Int) -> String? {
        let e = unsafe state.shared(i).pointee.callEntry.load(ordering: .relaxed)
        guard let p = unsafe UnsafeMutableRawPointer(bitPattern: e) else { return nil }
        return unsafe Unmanaged<ForeignEntry>.fromOpaque(p).takeUnretainedValue().name
    }

    /// Calling C, part 4a, tests: the call worker `i` is in as a reader
    /// with no mutex reads it: its function's name and the call's number
    /// (0 for a call made the mutex way), nil when it is in none.
    func awayCallForTest(_ i: Int) -> (name: String, number: UInt64)? {
        for (k, c) in unsafe awayCallsNow(state) where k == i {
            let name = unsafe c.entry.map { unsafe Unmanaged<ForeignEntry>.fromOpaque($0).takeUnretainedValue().name } ?? "?"
            return (name, c.seq >> 63 == 1 ? (c.seq & ~(1 << 63)) >> 6 : 0)
        }
        return nil
    }

    /// The calls `shutdown` left in C (their threads detached).
    private(set) var abandonedCalls: [String] = []

    /// Calling C, part 3, part 4: the run slots now (relaxed reads; nil in a
    /// VM with no spares): runners holding a slot, those away in C, the
    /// most that ran at one dequeue, spares started, the watcher awake and
    /// its QoS.
    var runSlotsNow: (holders: Int, away: Int, maxRunning: Int, startedSpares: Int, spares: Int, watcherAwake: Bool, watcherQoS: UInt32)? {
        guard let r = unsafe state.pointee.workers[0].pointee.runs else { return nil }
        unsafe schedLock(state)
        let started = unsafe r.pointee.locked.pointee.startedSpares
        unsafe schedUnlock(state)
        return unsafe (r.pointee.holders.load(ordering: .relaxed), runnersAway(state, r, seqCst: false),
                       r.pointee.maxRunning.load(ordering: .relaxed), started, r.pointee.spares,
                       r.pointee.watcherAwake.load(ordering: .relaxed), r.pointee.watcherQoS.load(ordering: .relaxed))
    }

    /// Calling C, part 3, tests: worker `i` (inside the VM, driven by the
    /// test's thread) goes away as a C call does, and comes back through
    /// the door, with `rules` (the broken variants).
    func awayForTest(worker i: Int, rules: AwayRules = AwayRules()) { unsafe awayBegin(state, state.worker(i), nil, rules) }
    @discardableResult
    func backForTest(worker i: Int, rules: AwayRules = AwayRules()) -> UInt64 { unsafe awayEnd(state, state.worker(i), rules) }

    /// Calling C, part 3, part 5: the VMs a close left alive because a
    /// worker was still inside a C call (never freed).
    static let kept = Mutex<[VM]>([])

    /// Release the VM (after `shutdown`). Stacks of live Processes are
    /// freed; the image is the caller's. Delays may still be pending: after
    /// the final collection the VM ends under `VMLife`'s lock, so a late
    /// timer (or `VMRef` call) does nothing and is counted (`lateSignals`);
    /// the report says how many timers were pending and how many queued
    /// signals were never delivered (docs/modules/delay-outlives-vm.md).
    /// First the final collection (docs/modules/vm-teardown.md): the image
    /// is whole after it, nothing young, every entry the VM did not use in
    /// a free list, so `Image.saveImage` and another VM over it work.
    @discardableResult
    func destroy() -> VMEndReport {
        // Calling C, part 3, part 5: a worker still in C comes back to this
        // VM when C returns; nothing it may touch is freed. The VM is kept
        // for the process's life (and its image, which it holds).
        if !abandonedCalls.isEmpty {
            VM.kept.withLock { $0.append(self) }
            return VMEndReport(callsLeftInC: abandonedCalls)
        }
        var end = unsafe host { w in unsafe endYoungGeneration(state, w) }
        // The end: from here no thread the VM does not join touches it. A
        // signal that holds the lock now finishes first; its node is freed
        // below with the others.
        end.timersPending = life.end()
        let s = unsafe state.pointee
        for i in unsafe 0..<s.sched.pointee.recordHighWater {
            unsafe s.records[i].base?.deallocate()
        }
        var node = unsafe s.externalHead.pointee.exchange(0, ordering: .acquiring)
        while node != 0 {
            let n = unsafe UnsafeMutablePointer<ExternalNode>(bitPattern: node).unsafelyUnwrapped
            node = unsafe n.pointee.next
            unsafe n.deallocate()
            end.undeliveredSignals += 1
        }
        if let b = unsafe s.native {
            if let w = unsafe b.pointee.publisher?.pointee.worker { unsafe Worker.destroy(w) }
            unsafe unbindNative(image, b.pointee)
            unsafe b.deinitialize(count: 1)
            unsafe b.deallocate()
        }
        // Part 2a (docs/modules/native-tier-compile.md): code compiled into memory goes back.
        config.nativeCodeOwner?.end()
        unsafe YoungShared.uninstall(state)
        unsafe RelocationShared.uninstall(state)
        unsafe MarkingShared.uninstall(state)
        unsafe NurseryShared.uninstall(state)
        if let runs = unsafe s.workers[0].pointee.runs {
            unsafe freeCond(runs.pointee.watchCond)
            unsafe unlined(runs.pointee.locked)
            unsafe unlined(UnsafeMutablePointer(mutating: runs))
        }
        for i in unsafe 0..<s.workerCount { unsafe Worker.destroy(s.workers[i]) }
        unsafe s.workers.deallocate()
        for i in unsafe 0..<(s.workerCount + 3) {
            unsafe (s.workerShared + 128 * i).assumingMemoryBound(to: WorkerShared.self).deinitialize(count: 1)
        }
        unsafe s.workerShared.deallocate()
        unsafe freeFlagLine(s.flag)
        unsafe s.safepoint.pointee.stops.deallocate()
        unsafe s.safepoint.pointee.parts.deallocate()
        unsafe s.safepoint.pointee.inside.deallocate()
        unsafe s.safepoint.pointee.blocking.deallocate()
        unsafe s.safepoint.pointee.away.deallocate()
        unsafe s.safepoint.pointee.awayCalls.deallocate()
        unsafe unlined(s.epoch)
        unsafe unlined(s.saveHold)
        unsafe unlined(s.slowPolls)
        unsafe unlined(s.hazardsHeld)
        unsafe unlined(s.enterWindow)
        unsafe unlined(s.safepoint)
        unsafe unlined(s.sched)
        unsafe unlined(s.externalHead)
        unsafe unlined(s.pending)
        unsafe s.errors.free()
        unsafe unlined(s.finalization)
        unsafe unlined(s.intern)
        unsafe s.queues.deallocate()
        unsafe s.records.deallocate()
        unsafe s.pendingSlots.deallocate()
        unsafe s.pendingNext.deallocate()
        unsafe s.pendingBuilding.deallocate()
        unsafe s.counters.deinitialize(count: Counter.allCases.count)
        unsafe s.counters.deallocate()
        for unsafe m in unsafe [s.safepointLock, s.schedLock, s.pendingLock, s.hostLock, s.internLock] { unsafe freeMutex(m) }
        for unsafe c in unsafe [s.safepointCond, s.schedCond, s.doneCond] { unsafe freeCond(c) }
        unsafe state.deinitialize(count: 1)
        unsafe UnsafeMutableRawPointer(state).deallocate()
        return end
    }

    // MARK: - host calls

    /// Run `body` on the host worker, inside the VM, one host thread at a
    /// time.
    func host<T>(_ body: (WorkerPointer) -> T) -> T {
        unsafe state.pointee.hostLock.lock()
        let w = unsafe state.hostWorker
        unsafe enterVM(state, w)
        let r = unsafe body(w)
        unsafe leaveVM(state, w)
        unsafe state.pointee.hostLock.unlock()
        return r
    }

    func machine(_ w: WorkerPointer) -> Machine { unsafe Machine(state: w.pointer(to: \Worker.interp)!) }

    /// Root `o` for the host (host lock held, inside the VM).
    private func keep(_ o: Oop) {
        if o.isObject && hostRoots[o] == nil { hostRoots[o] = image.om.addRoot(o) }
    }

    /// Module 9a: `keep` for the host surface's own allocations (inside
    /// `host`).
    func keepForHost(_ o: Oop) { keep(o) }

    /// The host no longer needs `o` (a Process, Semaphore or Array it got).
    func release(_ o: Oop) {
        unsafe host { _ in
            if let h = hostRoots.removeValue(forKey: o) { image.om.removeRoot(h) }
        }
    }

    /// `receiver selector arguments...` (up to 16 arguments) as a new
    /// ready Process; rooted for the host unless `keep` is false. nil when
    /// no method takes the selector or the record table is full.
    func spawn(receiver: Oop, selector: String, arguments: [Oop] = [], priority: Int = Priority.normal,
               main: Bool = false, exit: Oop = .none, keep keepIt: Bool = true) -> Oop? {
        guard arguments.count <= 16 else { return nil }
        return unsafe host { w in
            // Module 8: the selector is found in the heap's symbol table, so
            // the lookups run inside the VM (host code reads no heap object
            // outside it).
            guard let sel = image.symbol(selector) else { return nil }
            let cls = classIndexOf(image.om, receiver.raw)
            guard let method = image.lookup(cls, sel),
                  image.om.load(method, MethodLayout.argc).smallIntegerValue == Int64(arguments.count) else { return nil }
            let temp = ([receiver, exit] + arguments).filter(\.isObject).map { image.om.addRoot($0) }
            let p = unsafe createProcess(state, w, receiver: receiver, method: method, args: arguments,
                                         priority: priority, main: main, exit: exit)
            for h in temp { image.om.removeRoot(h) }
            if p == .none { return nil }
            if keepIt { keep(p) }
            return p
        }
    }

    /// The id of Process `p`, read inside the VM and with no stop: it is
    /// stored once, when the Process is made. A host's spawn reads it after
    /// the Process is ready, when a worker may already run it, so the read
    /// must not wait for that worker. The broken variant
    /// (`ForeignTestSwitches.spawnStopsForItsId`) reads it with the world
    /// stopped, which waits for a worker in a blocking region.
    func id(of p: Oop) -> Int64 {
        if unsafe state.pointee.life.foreign.switches.spawnStopsForItsId {
            return inspect { $0.load(p, ProcessLayout.id).smallIntegerValue }
        }
        return unsafe host { _ in image.om.load(p, ProcessLayout.id).smallIntegerValue }
    }

    func state(of p: Oop) -> ProcessState {
        unsafe host { _ in
            unsafe schedLock(state)
            let v = image.om.load(p, ProcessLayout.state).smallIntegerValue
            unsafe schedUnlock(state)
            return ProcessState(rawValue: v)!
        }
    }

    /// What a terminated Process answered (nil if it failed or was
    /// terminated; then `error(of:)` may say why).
    func result(of p: Oop) -> Oop {
        unsafe host { _ in
            unsafe schedLock(state)
            let v = image.om.load(p, ProcessLayout.result)
            unsafe schedUnlock(state)
            return v
        }
    }

    /// The VMError that terminated `p`, if one did.
    func error(of p: Oop) -> VMError? {
        let id = unsafe host { _ in image.om.load(p, ProcessLayout.id).smallIntegerValue }
        return unsafe state.pointee.errors.withLock { log in
            log.byProcess[id]
        }
    }

    var liveProcessCount: Int { schedRead { $0.liveProcesses } }

    var liveRecordCount: Int {
        schedRead { s in
            (0..<s.recordHighWater).filter { unsafe state.pointee.records[$0].process != .none }.count
        }
    }

    var idleWorkerCount: Int { schedRead { $0.idleWorkers } }

    /// Module 8c: nothing can happen without the host: no Process ready or
    /// running, no external signal queued, no Delay outstanding (no pending
    /// root but the finalization Semaphore's). A snapshot of a moving state:
    /// the host asks twice, apart, before believing it (`kajo run` of a
    /// resumed image ends there). The resume list's follow-up: the roots the
    /// calling-C table holds for its resolved bindings are not counted
    /// (`ForeignState.tableRoots`, read under the pending lock, never more
    /// than the table's roots in the count); they keep a method alive and
    /// wait for nothing, and a resumed run that called C never ended on
    /// them. `pendingRootCount` still counts every root.
    var isQuiescent: Bool {
        if unsafe externalPending(state) { return false }
        unsafe state.pointee.pendingLock.lock()
        let table = unsafe state.pointee.life.foreign.tableRoots.load(ordering: .sequentiallyConsistent)
        let pending = unsafe state.pointee.pending.pointee.count + foreignSpanSlotsHeld(state) - table
        let fin = unsafe state.pointee.finalization.pointee.handle >= 0 ? 1 : 0
        unsafe state.pointee.pendingLock.unlock()
        if pending > fin { return false }
        return schedRead { s in
            if s.saveHold { return false }
            for q in 0..<(Priority.count * Affinity.count) where unsafe state.pointee.queues[q] != 0 { return false }
            for i in 0..<s.recordHighWater where unsafe state.pointee.records[i].process != .none
                && state.pointee.records[i].runningOn >= 0 { return false }
            return true
        }
    }
    /// The last hops' latencies (`VMConfig.logCapacity` of them), oldest first.
    var hopLatencies: [UInt64] { schedRead { $0.hopLatencies.records } }

    private func schedRead<T>(_ body: (SchedulerState) -> T) -> T {
        unsafe state.pointee.schedLock.lock()
        defer { unsafe state.pointee.schedLock.unlock() }
        return unsafe body(state.pointee.sched.pointee)
    }

    /// Calling C, part 4c's follow-up: the workers' own span slots that
    /// hold an object now (tests).
    var foreignSpanSlotsHeldNow: Int { unsafe foreignSpanSlotsHeld(state) }

    var pendingRootCount: Int {
        unsafe state.pointee.pendingLock.lock()
        defer { unsafe state.pointee.pendingLock.unlock() }
        // Part 4c's follow-up: a span held in a call counts as its pending
        // root did, so the close reads what it read.
        return unsafe state.pointee.pending.pointee.count + foreignSpanSlotsHeld(state)
    }

    /// Block until no Process is alive (an untimed wait on a condition the
    /// last termination broadcasts).
    func waitUntilAllTerminated() {
        unsafe state.pointee.schedLock.lock()
        while unsafe state.pointee.sched.pointee.liveProcesses > 0 {
            unsafe state.pointee.doneCond.wait(state.pointee.schedLock)
        }
        unsafe state.pointee.schedLock.unlock()
    }

    /// Calling C's follow-up (item 4): block until no Process is alive, or the
    /// one left waits on the finalization Semaphore the VM knows (primitive
    /// 36): a run whose program made an Ephemeron ends when its program
    /// does. Untimed: the done condition is broadcast when a Process ends
    /// with at most one left and when the one left waits; each time the
    /// host looks once in a stop.
    func waitUntilOnlyFinalizationWaits() {
        var seen = -1
        while true {
            unsafe state.pointee.schedLock.lock()
            while unsafe state.pointee.sched.pointee.liveProcesses > 1
                    || (state.pointee.sched.pointee.liveProcesses == 1 && state.pointee.sched.pointee.doneGeneration == seen) {
                unsafe state.pointee.doneCond.wait(state.pointee.schedLock)
            }
            let live = unsafe state.pointee.sched.pointee.liveProcesses
            seen = unsafe state.pointee.sched.pointee.doneGeneration
            unsafe state.pointee.schedLock.unlock()
            if live == 0 || onlyFinalizationWaits { return }
        }
    }

    /// Whether the one Process alive is the finalization Process, waiting on
    /// its Semaphore (read in a stop).
    var onlyFinalizationWaits: Bool {
        unsafe state.pointee.pendingLock.lock()
        let h = unsafe state.pointee.finalization.pointee.handle
        unsafe state.pointee.pendingLock.unlock()
        guard h >= 0 else { return false }
        let oneWaiter = inspect { om -> Bool in
            let sem = Oop(raw: unsafe state.pointee.pendingSlots[h])
            guard sem.isObject else { return false }
            let first = om.load(sem, SemaphoreLayout.firstWaiter)
            return first != image.nilObject && first == om.load(sem, SemaphoreLayout.lastWaiter)
        }
        // A waiter is alive; with one alive, it is the one.
        return oneWaiter && liveProcessCount == 1
    }

    /// Block until Process `p` has terminated (an untimed wait on the
    /// condition its termination broadcasts). One watcher at a time.
    func waitUntilTerminated(_ p: Oop) {
        let id = unsafe host { _ in image.om.load(p, ProcessLayout.id).smallIntegerValue }
        unsafe state.pointee.schedLock.lock()
        unsafe state.pointee.sched.pointee.watchedId = id
        unsafe state.pointee.sched.pointee.watchedDone = false
        unsafe state.pointee.schedLock.unlock()
        if self.state(of: p) != .terminated {
            unsafe state.pointee.schedLock.lock()
            while unsafe !state.pointee.sched.pointee.watchedDone {
                unsafe state.pointee.doneCond.wait(state.pointee.schedLock)
            }
            unsafe state.pointee.schedLock.unlock()
        }
        unsafe state.pointee.schedLock.lock()
        unsafe state.pointee.sched.pointee.watchedId = -1
        unsafe state.pointee.schedLock.unlock()
    }

    /// An Array of new Strings, rooted for the host (arguments for an entry
    /// point).
    func newStringArray(_ strings: [String]) -> Oop {
        unsafe host { w in
            let m = unsafe machine(w)
            let a = m.allocateAny(WellKnown.array, count: strings.count, bytes: false)
            precondition(a != .none, "heap full")
            let h = image.om.addRoot(a)
            for (i, s) in strings.enumerated() {
                let o = m.newString(Array(s.utf8))
                precondition(o != .none, "heap full")
                m.store(a, i, o, .instVarAtPut)
            }
            image.om.removeRoot(h)
            keep(a)
            return a
        }
    }

    /// A new Semaphore with no signals, rooted for the host.
    func newSemaphore() -> Oop {
        unsafe host { w in
            let s = unsafe machine(w).allocate(WellKnown.semaphore, slots: SemaphoreLayout.size)
            precondition(s != .none, "heap full")
            image.om.store(s, SemaphoreLayout.excessSignals, Oop(smallInteger: 0))
            keep(s)
            return s
        }
    }

    /// A new Array of nils, rooted for the host.
    func newArray(_ n: Int) -> Oop {
        unsafe host { w in
            let a = unsafe machine(w).allocateAny(WellKnown.array, count: n, bytes: false)
            precondition(a != .none, "heap full")
            keep(a)
            return a
        }
    }

    /// The length of the `wait` send a waiting Process's record says it
    /// stands after (0: none), for tests (the review fixes, part 2, item 19).
    func waitSendLength(of p: Oop) -> Int {
        unsafe host { _ in
            unsafe schedLock(state)
            defer { unsafe schedUnlock(state) }
            let ri = intSlot(image.om, p, ProcessLayout.record)
            return ri >= 0 ? unsafe records(state, ri).pointee.waitSendLength : -1
        }
    }

    func excessSignals(_ sem: Oop) -> Int64 {
        unsafe host { _ in
            unsafe schedLock(state)
            defer { unsafe schedUnlock(state) }
            return image.om.load(sem, SemaphoreLayout.excessSignals).smallIntegerValue
        }
    }

    func waiterCount(_ sem: Oop) -> Int {
        unsafe host { _ in
            let om = image.om
            unsafe schedLock(state)
            defer { unsafe schedUnlock(state) }
            var n = 0
            var p = om.load(sem, SemaphoreLayout.firstWaiter)
            while p != image.nilObject {
                n += 1
                p = om.load(p, ProcessLayout.next)
            }
            return n
        }
    }

    func signal(_ sem: Oop) { unsafe host { w in unsafe signalSemaphore(state, w, sem) } }

    func terminate(_ p: Oop) { unsafe host { w in unsafe terminateProcess(state, w, p) } }

    /// Primitive 155's work from the host (tests): ask `p` to run the
    /// interrupt `kind` when next resumed.
    func interruptProcess(_ p: Oop, kind: Int) -> Bool { unsafe host { w in unsafe interrupt(state, w, p, kind: kind) } }

    /// Terminate every live Process (running ones at their next budget check).
    func terminateAll() {
        let live: [Oop] = schedRead { s in
            (0..<s.recordHighWater).map { unsafe state.pointee.records[$0].process }.filter { $0 != .none }
        }
        for p in live { terminate(p) }
    }

    // MARK: - world-stopped operations

    /// Run `body` with the world stopped.
    func withWorldStopped(_ body: () -> Void) {
        unsafe host { w in _ = unsafe stopWorld(state, w, retry: true) { _ in body() } }
    }

    /// Run `body` with the world stopped, given the object memory and (if
    /// asked) every root outside it.
    func withWorldStopped(roots: Bool, _ body: (ObjectMemory, [Oop]) -> Void) {
        unsafe host { w in _ = unsafe stopWorld(state, w, retry: true) { stop in body(image.om, roots ? stop.roots() : []) } }
    }

    /// The native tier's core, part 2: forward methods as the redefine
    /// primitive does (its `becomeForward` with the stop's roots, then the
    /// pending roots), in a host stop. For the tests of a publication that a
    /// forward overtakes. Since the iPhone's speed on `walk`, part 2, step 0
    /// (docs/modules/iphone-walk.md), the seam keeps the primitive's two
    /// rules it lacked: the promote-all scavenge `becomeForward` begins with
    /// gets the stop's roots (it got none), and a method a frame runs is
    /// refused (`processRunning`, the primitive's `runningMethod`). Answers
    /// whether it forwarded; `lastForwardRefusal` says why not.
    @discardableResult
    func forwardMethods(_ from: [Oop], to: [Oop]) -> Bool {
        var ok = false
        var refusal: String? = nil
        unsafe host { w in
            _ = unsafe stopWorld(state, w, retry: true) { stop in
                if let (process, meth) = unsafe processRunning(machine(w), from) {
                    refusal = "\(process) runs \(image.methodName(meth) ?? "a method"): try again when it has left"
                    return
                }
                if let why = unsafe foreignHeldRefusal(state, image.om, objects: from + to) {
                    refusal = why
                    return
                }
                do {
                    var roots = stop.roots()
                    try image.om.becomeForward(from, to: to, extraRoots: &roots)
                    unsafe forwardPendingRoots(state, from: from, to: to)
                    ok = true
                } catch { refusal = "\(error)" }
            }
        } as Void
        lastForwardRefusal = refusal
        return ok
    }

    /// Why the last `forwardMethods` did not forward (nil when it did).
    private(set) var lastForwardRefusal: String? = nil

    /// Read the heap from the host: with the world stopped.
    func inspect<T>(_ body: (ObjectMemory) -> T) -> T {
        var r: T? = nil
        withWorldStopped { r = body(image.om) }
        return r!
    }

    func collect() { unsafe host { w in unsafe machine(w).collect() } }
    func compact() { unsafe host { w in unsafe machine(w).compact() } }
    func become(_ a: Oop, _ b: Oop) -> Bool { unsafe host { w in unsafe machine(w).become(a, b) } }

    func global(_ i: Int) -> Oop { inspect { $0.load(image.globals, i - 1) } }
    func setGlobal(_ i: Int, _ v: Oop) {
        unsafe host { w in
            _ = unsafe stopWorld(state, w, retry: true) { _ in unsafe barrierStore(w, image.globals, i - 1, v, .hostGlobal) }
        }
    }

    // MARK: - turns and steps

    /// One main-thread turn on the calling thread (the shell's main thread).
    func runMain(budgetNs: UInt64, minPriority: Int = 0) -> TurnStats {
        unsafe runMainTurn(state, budgetNs: budgetNs, minPriority: minPriority)
    }

    /// Report main-affine Processes runnable for longer than `limitNs`.
    func checkStuck(limitNs: UInt64) { unsafe checkStuckProcesses(state, limitNs: limitNs) }

    /// Test hook: run one ready Process on worker `worker` from this thread.
    func runOneSlice(worker: Int, budgetNs: UInt64 = .max) -> Bool {
        precondition(unsafe state.worker(worker).pointee.thread == nil, "worker \(worker) has a thread")
        return unsafe runOneSliceOn(state, state.worker(worker), budgetNs: budgetNs)
    }

    // MARK: - telemetry

    var counters: VMCounters {
        var v = (0..<Counter.allCases.count).map { unsafe state.pointee.counters[$0].load(ordering: .relaxed) }
        // Calling C, part 4b: a worker counts its own calls in its shared
        // line (`WorkerShared.foreignCalls`), never in a word every worker
        // writes; the VM's count is their sum.
        // Part 4c's follow-up: so do its buffers, spans and errno calls.
        // The broken variant `countersOneWorker` reads worker 0's only.
        let n = unsafe life.foreign.switches.countersOneWorker ? min(1, state.pointee.workerCount) : state.pointee.workerCount
        for i in 0..<n {
            let s = unsafe state.shared(i)
            v[Counter.foreignCalls.rawValue] &+= unsafe s.pointee.foreignCalls.load(ordering: .relaxed)
            v[Counter.foreignDirect.rawValue] &+= unsafe s.pointee.foreignDirect.load(ordering: .relaxed)
            v[Counter.foreignCopied.rawValue] &+= unsafe s.pointee.foreignCopied.load(ordering: .relaxed)
            v[Counter.foreignSpans.rawValue] &+= unsafe s.pointee.foreignSpans.load(ordering: .relaxed)
            v[Counter.foreignErrnoCalls.rawValue] &+= unsafe s.pointee.foreignErrnoCalls.load(ordering: .relaxed)
        }
        return VMCounters(v)
    }

    /// The QoS class worker `i`'s thread got (0 before it started).
    func workerQoS(_ i: Int) -> ThreadPriority {
        ThreadPriority(rawValue: unsafe state.shared(i).pointee.qos.load(ordering: .relaxed))
    }

    /// CPU time of each worker's thread so far (0 for a worker without one).
    func workerCPUNanoseconds() -> [UInt64] {
        (unsafe 0..<state.pointee.workerCount).map { i in
            let port = unsafe state.shared(i).pointee.machThread.load(ordering: .relaxed)
            if port == 0 { return 0 }
            return ThreadTelemetry.sample(port: port)?.cpuNs ?? 0
        }
    }

    /// Interpreter speed: instructions and cycles the background workers'
    /// threads have retired so far, summed over the workers and over both
    /// core types, from the per-thread counters
    /// (proc_pidinfo(PROC_PIDTHREADCOUNTS = 34), the flavor the shells'
    /// telemetry reads; zero where it does not read). `ok` is false when a
    /// worker's record could not be read.
    func workerInstructionsAndCycles() -> (ok: Bool, instructions: UInt64, cycles: UInt64) {
        var ok = true, ins: UInt64 = 0, cyc: UInt64 = 0
        let levels = 2, recWords = 5, bytes = 8 + levels * recWords * 8
        let buf = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 8)
        defer { unsafe buf.deallocate() }
        for i in 1...max(1, config.backgroundWorkers) where i <= config.backgroundWorkers {
            let port = unsafe state.shared(i).pointee.machThread.load(ordering: .relaxed)
            let id = ThreadTelemetry.threadID(port: port)
            guard port != 0, let id else { ok = false; continue }
            let r = unsafe ThreadTelemetry.counts(threadID: id, into: buf, bytes: bytes)
            guard r > 8 else { ok = false; continue }
            for k in 0..<min(levels, (Int(r) - 8) / (recWords * 8)) {
                let w = unsafe buf.advanced(by: 8 + k * recWords * 8).assumingMemoryBound(to: UInt64.self)
                ins &+= unsafe w[0]
                cyc &+= unsafe w[1]
            }
        }
        return (ok, ins, cyc)
    }

    /// Every stop so far (the last 65 536): time to safepoint, pause, the
    /// slowest participant.
    var stops: [StopRecord] {
        unsafe state.pointee.safepointLock.lock()
        defer { unsafe state.pointee.safepointLock.unlock() }
        let n = unsafe min(state.pointee.safepoint.pointee.stopCount, SafepointState.stopLog)
        return (0..<n).map { unsafe state.pointee.safepoint.pointee.stops[$0] }
    }

    /// Per-worker wait and work counters, read after the workers stopped.
    func workerWaits(_ i: Int) -> (parkNs: UInt64, stopNs: UInt64, enterWaitNs: UInt64, leaveWaitNs: UInt64) {
        let w = unsafe state.worker(i)
        return unsafe (w.pointee.parkNs, w.pointee.stopNs, w.pointee.enterWaitNs, w.pointee.leaveWaitNs)
    }

    /// Module 2's counters summed over the workers, read after they stopped.
    /// Large bytes: the byte primitives' polled work over every worker:
    /// chunks, polls, parks and bytes summed, the longest stretch between
    /// two polls the maximum. Read in a stop.
    var byteWorkCounters: ByteWorkCounters {
        inspect { _ in
            var c = ByteWorkCounters()
            for i in unsafe 0..<state.pointee.workerCount {
                let x = unsafe state.worker(i).pointee.interp.byteWork
                c.chunks &+= x.chunks; c.polls &+= x.polls; c.parks &+= x.parks; c.bytes &+= x.bytes
                c.longestStretch = Swift.max(c.longestStretch, x.longestStretch)
            }
            return c
        }
    }

    /// Symbol interning without a stop: the intern lock's counters, read
    /// under it.
    var internCounters: InternState {
        unsafe state.pointee.internLock.lock()
        defer { unsafe state.pointee.internLock.unlock() }
        return unsafe state.pointee.intern.pointee
    }

    /// The iPhone's speed on `walk`, part 2: the primitive helper's
    /// counters, every worker's (`NativeGoOn`; the token words are each
    /// worker's own and are not summed).
    var goOnCounters: NativeGoOn {
        var c = NativeGoOn()
        for i in unsafe 0..<state.pointee.workerCount {
            let x = unsafe state.worker(i).pointee.goOn
            c.primCalls &+= x.primCalls; c.primGoOn &+= x.primGoOn
            c.sendSlowPrims &+= x.sendSlowPrims; c.sendSlowGoOn &+= x.sendSlowGoOn
            c.primAfterStop &+= x.primAfterStop; c.primOther &+= x.primOther
        }
        return c
    }

    /// Inlined sends, part 1a: every worker's.
    var nativePollCounters: NativePollCounters {
        let v = counters
        return NativePollCounters(coldNoGroup: v[.nativeColdNoGroup], leftAfterStop: v[.nativePollsLeftAfterStop],
                                  ignored: v[.nativePollsIgnoredUnbinding])
    }

    /// The third review's small fixes, part 2, item 2: every worker's.
    var floatPathCounters: FloatPathCounters {
        var c = FloatPathCounters()
        for i in unsafe 0..<state.pointee.workerCount {
            let x = unsafe state.worker(i).pointee.floatPath
            c.smallFloatAnswers &+= x.smallFloatAnswers
            c.largeArithCalls &+= x.largeArithCalls
            c.nativeFloatAnswers &+= x.nativeFloatAnswers
        }
        return c
    }

    var interpreterCounters: InterpreterCounters {
        var c = InterpreterCounters()
        for i in unsafe 0..<state.pointee.workerCount {
            let x = unsafe state.worker(i).pointee.interp.counters
            c.sends &+= x.sends; c.cacheMisses &+= x.cacheMisses; c.cacheFlushes &+= x.cacheFlushes
            c.primitiveCalls &+= x.primitiveCalls; c.primitiveFailures &+= x.primitiveFailures
            c.specialSendFallbacks &+= x.specialSendFallbacks; c.errors &+= x.errors
            c.safepointPolls &+= x.safepointPolls; c.collectionsTriggered &+= x.collectionsTriggered
            c.symbolsInterned &+= x.symbolsInterned
            c.specialSendTier &+= x.specialSendTier; c.floatsBoxed &+= x.floatsBoxed
        }
        return c
    }
}

