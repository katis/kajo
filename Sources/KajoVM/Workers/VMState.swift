import Synchronization

/// The VM: one struct reached through a pointer, holding pointers to the
/// object memory, the worker table and one separately allocated sub-state
/// per lock, each lock beside (never inside) what it guards (AGENTS.md).
/// No global mutable state.
@unsafe struct VMState {
    let om: ObjectMemory
    let image: Image
    let config: VMConfig
    let nilObject: Oop
    /// Workers: 0 is the main worker, 1...background the background
    /// workers, the last one the host's (used by host calls under
    /// `hostLock`; it never runs a Process).
    let workers: UnsafeMutablePointer<WorkerPointer>
    let workerCount: Int

    // Safepoints: the flag every poll reads, the state, its mutex and cond.
    let flag: UnsafeMutablePointer<VMWord<UInt32>>
    let safepoint: UnsafeMutablePointer<SafepointState>
    let safepointLock: PlatformMutex
    let safepointCond: PlatformCondition

    // The scheduler: queues, records, Semaphore lists and Process states
    // are guarded by `schedLock`. Idle background workers wait on
    // `schedCond`; the host waits for the last termination on `doneCond`.
    let sched: UnsafeMutablePointer<SchedulerState>
    let queues: UnsafeMutablePointer<UInt64>
    let records: UnsafeMutablePointer<ProcessRecord>
    let schedLock: PlatformMutex
    let schedCond: PlatformCondition
    let doneCond: PlatformCondition

    // External signals: the MPSC stack head (own cache line), the pending
    // roots and their mutex.
    let externalHead: UnsafeMutablePointer<Atomic<UInt>>
    let pending: UnsafeMutablePointer<PendingState>
    let pendingSlots: UnsafeMutablePointer<UInt64>
    let pendingNext: UnsafeMutablePointer<Int>
    /// The review fixes (item 2): 1 where the pending root is an object a
    /// polled primitive is still building (a long ByteArray being zeroed,
    /// a String being filled), which the instance walks skip. Under
    /// `pendingLock`, beside `pendingSlots`.
    let pendingBuilding: UnsafeMutablePointer<UInt8>
    let pendingLock: PlatformMutex

    /// Host calls use the host worker one at a time.
    let hostLock: PlatformMutex
    /// Per-worker words other threads read: terminate requests (the
    /// record index + 1 to terminate), the QoS a thread got, its Mach
    /// thread port. One 128-byte line per worker, then one for module 5's
    /// marker worker and one for module 7's young collector.
    let workerShared: UnsafeMutableRawPointer
    /// Errors that terminated Processes, by Process id, under their own
    /// lock (foundations, part 6: the lock type's trial).
    let errors: LockedState<ErrorLog>

    let counters: UnsafeMutablePointer<Atomic<UInt64>>
    /// The finalization Semaphore (ADR 0009 section 1), rooted in the
    /// pending-root table. Under `pendingLock`.
    let finalization: UnsafeMutablePointer<FinalizationState>
    var hooks = unsafe VMHooks()
    /// Module 4: the nurseries, nil when they are off.
    var nursery: NurseryPointer? = nil
    /// Module 5: concurrent marking, nil when it is off (or no nursery).
    var marking: MarkingPointer? = nil
    /// Module 6: concurrent relocation, nil when it is off (or no marking).
    var relocation: RelocationPointer? = nil
    /// Modules 6 and 7: the global epoch E (incremented with seq_cst when
    /// memory waits for every participant to pass a safepoint), the count
    /// of hazard slots held in every worker, and the tests' enter-window
    /// hook. Each in its own line.
    let epoch: UnsafeMutablePointer<VMWord<UInt64>>
    let hazardsHeld: UnsafeMutablePointer<VMWord<Int>>
    let enterWindow: UnsafeMutablePointer<EnterWindowHook>
    /// Epoch words are kept (relocation or young collection without
    /// stopping the world is installed). Set before any thread starts.
    var epochsOn = false
    /// Module 7: young collection without stopping the world, nil in the
    /// stop-the-world configuration.
    var young: YoungPointer? = nil
    /// Module 8c: a save holds the scheduler (`SchedulerState.saveHold`,
    /// mirrored here for the poll slow path, which reads it without the
    /// lock); the slow polls counted for `VMConfig.snapshotAtPoll`; the
    /// images saved for the host. Each in its own line.
    let saveHold: UnsafeMutablePointer<Atomic<Bool>>
    let slowPolls: UnsafeMutablePointer<Atomic<Int>>
    let savedImages: SavedImages
    /// AOT 1: the bound native module (Native/NativeBinding.swift), nil
    /// when none is.
    var native: UnsafeMutablePointer<NativeBinding>? = nil
    /// Symbol interning without a stop (docs/modules/symbol-interning.md):
    /// the intern lock, beside its counters. Every insert into the symbol
    /// table from a running VM takes it, for a critical section with no
    /// allocation, poll, stall or park in it.
    let intern: UnsafeMutablePointer<InternState>
    let internLock: PlatformMutex
    /// A Delay does not outlive its VM (docs/modules/delay-outlives-vm.md):
    /// the cell every Delay's timer and every `VMRef` holds, a separate
    /// reference-counted object with its own lock that outlives this
    /// struct. Read by `startDelay` (a primitive's out-of-line slow path).
    let life: VMLife
}

/// Symbol interning without a stop: what the inserts did. Under
/// `internLock`.
struct InternState: Sendable {
    /// Symbols stored into the table.
    var inserted: UInt64 = 0
    /// Symbols made for nothing (made outside the lock, then the second
    /// lookup found the bytes or the bucket needed growing): each became a
    /// String. `bucketFilled`: a bucket filled between the lock-free look
    /// and the lock.
    var madeForNothing: UInt64 = 0
    var bucketFilled: UInt64 = 0
    /// Part 4: second lookups that found the bytes (another worker's
    /// insert came after this worker's miss), and inserts whose Symbol the
    /// allocation fast path could not make under the lock (made outside it
    /// through `allocateOld`, a poll).
    var foundUnderLock: UInt64 = 0
    var slowAllocations: UInt64 = 0
    /// Buckets replaced by larger ones, and grown buckets thrown away
    /// because the table no longer named the bucket measured.
    var growths: UInt64 = 0
    var growthRetries: UInt64 = 0
    /// Critical sections, their time in all and the longest.
    var holds: UInt64 = 0
    var holdNs: UInt64 = 0
    var longestHoldNs: UInt64 = 0
    /// The symbol-table verifier: `inserted` when it last ran, its runs
    /// and their time.
    var verifiedAt: UInt64 = 0
    var verifies: UInt64 = 0
    var verifyNs: UInt64 = 0
}

/// Read by other threads: atomics only, one line per worker.
struct WorkerShared: ~Copyable {
    /// Record index + 1 of a Process to terminate at the next budget check.
    let attention = Atomic<Int>(0)
    let qos = Atomic<UInt32>(0)
    let machThread = Atomic<UInt32>(0)
    let started = Atomic<Bool>(false)
    /// Module 6: the two hazard slots (an oop a primitive holds a body
    /// pointer of, 0 when free) and the epoch word (the global epoch as
    /// this worker last saw it at a point where it held no body pointer;
    /// 0 on the way in: entering the VM, back from a blocking region or a
    /// call of C, waking from a wait; `quiescentEpoch` outside the VM and in
    /// each of those three, but for a region that holds a body pointer).
    let hazard0 = VMWord<UInt64>(0)
    let hazard1 = VMWord<UInt64>(0)
    let epoch = VMWord<UInt64>(quiescentEpoch)
    /// Calling C, part 3, the follow-up's F4: the worker's thread has left
    /// its loop (`backgroundLoop`'s end); `VM.shutdown` joins it then.
    let exited = Atomic<Bool>(false)
    /// Calling C, part 4a (docs/modules/ffi-call-price.md): where the
    /// worker stands with respect to C: its call's number times four, plus
    /// `AwayWord.inside`, `.away` or `.back`. Written by the worker only,
    /// but at the door under the safepoint mutex; the stopper and a
    /// round's opener read it after their own store of the flag (seq_cst
    /// on both sides of each pair). In a call made the mutex way (part 3)
    /// it stays inside.
    let away = VMWord<UInt64>(0)
    /// The call's record, written by the worker before its store of
    /// "away" (release): the entry (a `ForeignEntry` unretained) and the
    /// Process's record. Read with no mutex: W, the record, an acquire
    /// fence, W again (`awayCallsNow`).
    let callEntry = Atomic<UInt>(0)
    let callRecord = Atomic<Int>(-1)
    /// The safepoint epoch as the last stop's release left it, stored for
    /// every worker before the flag's bit is cleared: the fast door's
    /// `noteEpoch` reads it after its flag load (no mutex).
    let stopEpoch = Atomic<UInt64>(0)
    /// Calling C, part 4b (docs/modules/ffi-parallel-calls.md): the calls
    /// this worker made, bumped by the worker's own thread (relaxed) on its
    /// own line, which its call writes anyway (the word above); `VM.counters`
    /// adds every worker's to the VM's `foreignCalls`. Part 4a's shared word
    /// was one more line every caller wrote.
    let foreignCalls = Atomic<UInt64>(0)
    /// Calling C, part 4c's follow-up (docs/modules/ffi-views-errno.md):
    /// the worker's own counts of the buffers it passed where they lie and
    /// copied, the spans it passed and its calls of a binding marked
    /// `<errno>`, as `foreignCalls`: bumped relaxed by the worker's own
    /// thread, summed by `VM.counters` into the VM's counters of the same
    /// names. As one word of the VM's shared counters each, every caller
    /// wrote one line, and eight callers of a buffer took 9.5 times one
    /// caller's time for their calls (part 1 of the follow-up). With these
    /// four the line is full (128 bytes; `VM.init` checks it).
    let foreignDirect = Atomic<UInt64>(0)
    let foreignCopied = Atomic<UInt64>(0)
    let foreignSpans = Atomic<UInt64>(0)
    let foreignErrnoCalls = Atomic<UInt64>(0)
}

/// Calling C, part 4a: the states of `WorkerShared.away`.
enum AwayWord {
    static let inside: UInt64 = 0
    static let away: UInt64 = 1
    static let back: UInt64 = 2
    @inline(__always) static func state(_ v: UInt64) -> UInt64 { v & 3 }
    /// A call's identity across workers (the watcher keeps a set of them):
    /// the high bit, the worker's call number, the worker.
    @inline(__always) static func identity(_ v: UInt64, worker: Int) -> UInt64 {
        1 << 63 | (v >> 2) << 6 | UInt64(truncatingIfNeeded: worker) & 63
    }
}

/// Guarded by the safepoint mutex.
@unsafe struct SafepointState {
    /// Workers inside the VM.
    var active = 0
    /// Active workers waiting at a safepoint for the current stop.
    var parked = 0
    var requested = false
    /// Bumped when a stop releases the world.
    var epoch: UInt64 = 0
    /// Allocation stalls: the collector's progress, bumped (with a
    /// broadcast of the safepoint condition) whenever a stop releases the
    /// world and whenever blocks are freed outside a stop (module 6's
    /// epoch frees). A stalled worker waits for it to change.
    var progress: UInt64 = 0
    /// Returns from a park: the stop verifier checks none happens while a
    /// stop's work runs.
    var wakeups: UInt64 = 0
    /// The worker that parked last: the slowest participant of a stop.
    var lastParker = -1
    /// One line per stop.
    var stops: UnsafeMutablePointer<StopRecord>
    var stopCount = 0
    static let stopLog = 1 << 16
    /// Module 4: a parallel phase of the current stop's work (a scavenge).
    /// Parked workers join while it is open: `parts[0..<joined]` are the
    /// participants (the stopper first), `done` counts the ones finished.
    var phaseOpen = false
    var phaseSeq: UInt64 = 0
    var joined = 0
    var done = 0
    var parts: UnsafeMutablePointer<Int>
    /// The worker running the current stop's work (-1 outside a stop).
    var stopper = -1
    /// What the current stop does (`StopKind`), for its record.
    var kind = StopKind.other
    /// Module 7: per participant (the workers, then the marker's and the
    /// young collector's slots): inside the VM, and inside a blocking
    /// region (acknowledged by proxy, its stack scanned by the opener).
    var inside: UnsafeMutablePointer<Bool>
    var blocking: UnsafeMutablePointer<Bool>
    /// Calling C, part 3 (docs/modules/ffi-leave-vm.md): per participant,
    /// in a C call that went away (not counted in `active`, acknowledged by
    /// proxy with its stack scanned, its epoch word quiescent, `inside`
    /// still set); the call each is in; how many are away; the calls made
    /// away so far (each call's number).
    var away: UnsafeMutablePointer<Bool>
    var awayCalls: UnsafeMutablePointer<AwayCall>
    var awayCount = 0
    var awaySeq: UInt64 = 0
    /// The broken variant `awayNotScanned` (`ForeignTestSwitches`): a round
    /// acknowledges an away worker by proxy as if it were outside, with no
    /// scan of its stack. Set before any worker runs.
    var awayNoScan = false
    /// Module 7: stop requesters waiting for every young collection to end
    /// (no collection opens while nonzero), and the collections open.
    var stwWanted = 0
    var ycActive = 0
    /// The final mark on the devices: the main worker opened a collection
    /// while a stop was wanted (it may open one; cleared at the request).
    var mainOpenedWhileWanted = false
    /// The final mark on the devices: how the last parker reached its park
    /// (`ParkVia`), and how many of the current stop's parkers came from a
    /// wait inside the VM rather than a poll.
    var lastParkerVia = ParkVia.poll
    var parkedFromWaits = 0
    /// The `pointersTo:` follow-up: slots the current stop's walk compared
    /// (primitives 169 and 170), for its record.
    var words: UInt64 = 0
    /// Calling C, part 4a: the stopper's and the opener's broken variants
    /// and the tests' seam, set before any worker runs (read under the
    /// mutex). Last, so that no offset of the fields before it moves.
    var fastRules = FastStopRules()
}

/// Calling C, part 3: the call a worker is away in (safepoint mutex). The
/// entry is the `ForeignEntry` unretained (the table keeps every entry it
/// published until the VM's end).
@safe struct AwayCall {
    var entry: UnsafeMutableRawPointer? = nil
    /// The call's number (`awaySeq` when it went away), 0 when none.
    var seq: UInt64 = 0
    /// When it went away, in `ticks()` (mach_absolute_time: a call's own
    /// clock read costs a few nanoseconds where `nanoseconds()` cost 20).
    var sinceTicks: UInt64 = 0
    /// The Process's record.
    var record = -1
}

/// The final mark on the devices: where a parker was when the stop found it.
enum ParkVia: UInt8, Sendable {
    /// At a poll (it was running Smalltalk or a long primitive).
    case poll
    /// In a wait inside the VM (`waitServicing`: an eden wait, an opener's
    /// wait, a round's wait): it had to be woken and scheduled to park.
    case wait
    /// Another stopper that found this stop requested first.
    case stopper
}

/// What a stop did, in its record.
enum StopKind: UInt8, Sendable {
    case other
    case scavenge
    case full
    /// Module 5: a final mark, and a sweep's apply in a stop of its own.
    case finalMark
    case apply
    /// Module 7: an initial mark without a scavenge, the young verifier.
    case initialMark
    case verify
    /// The sweep stop (docs/modules/sweep-stop.md): an allocation found the
    /// entry table empty, or an old allocation found no room, while a
    /// cycle swept; the sweep is bounded or finished and applied here.
    case sweep
    /// The discoverability follow-up: primitives 167 and 168 walk old space
    /// for instances (ObjectModel/InstancePrimitives.swift).
    case instances
    /// Symbol interning without a stop, part 1 (docs/modules/symbol-interning.md):
    /// a new Symbol inserted into the symbol table (`Machine.internSlow`),
    /// counted in `other` before.
    case intern
}

struct StopRecord: Sendable {
    /// From the request to every active worker parked.
    var timeToSafepointNs: UInt64
    /// From the request to the release: what the world stands still for.
    var pauseNs: UInt64
    /// The worker that parked last (-1: none had to).
    var slowest: Int
    var requester: Int
    var kind = StopKind.other
    /// Module 8b: when the stop was requested (uptime ns), for the `gc` events.
    var atNs: UInt64 = 0
    /// The final mark on the devices (docs/modules/final-mark.md): the
    /// stopper's wait before its request (other stops it parked for, and
    /// module 7's wait for every open young collection, during which the
    /// world runs and no collection opens), with the collections open when
    /// it began. Before this follow-up `timeToSafepointNs` and `pauseNs`
    /// counted from the start of that wait.
    var beforeRequestNs: UInt64 = 0
    var collectionsOpen = 0
    /// How the last parker came, and how many came from a wait.
    var slowestVia = ParkVia.poll
    var parkedFromWaits = 0
    /// The `pointersTo:` follow-up: the slots a pointer walk compared in
    /// this stop (0 for every other stop).
    var words: UInt64 = 0
}

/// Guarded by the scheduler lock.
struct SchedulerState {
    var idleWorkers = 0
    var shutdown = false
    var liveProcesses = 0
    var nextId: Int64 = 1
    var recordFree = -1
    var recordHighWater = 0
    /// The last `VMConfig.logCapacity` hops' latencies to the main worker.
    var hopLatencies = RecordRing<UInt64>(capacity: 1 << 16)
    /// Module 8b: the id of the Process the host waits for, and whether it
    /// has terminated.
    var watchedId: Int64 = -1
    var watchedDone = false
    /// Module 8c: a save is in progress: no Process is dequeued, and a
    /// running one leaves its worker at its next poll.
    var saveHold = false
    /// Calling C's follow-up (item 4): bumped at every broadcast of the
    /// done condition, so a host that waits for "nothing but the
    /// finalization Process is left" waits for the next change and not for
    /// a timer.
    var doneGeneration = 0
}

/// A Process's native record (fixed table, free list under the scheduler
/// lock). The Process oop is a root while the record is live.
@unsafe struct ProcessRecord {
    var process = Oop.none
    var base: UnsafeMutablePointer<UInt64>? = nil
    var end: UnsafeMutablePointer<UInt64>? = nil
    /// The worker running it, -1 when none.
    var runningOn = -1
    /// Mach ticks when it became ready from a wait or creation; 0 when it
    /// waits. The stuck check reads it.
    var runnableSince: UInt64 = 0
    /// Mach ticks when it hopped to main; 0 otherwise.
    var hopStart: UInt64 = 0
    var stuckReported = false
    var terminateRequested = false
    /// Calling C, part 4c (docs/modules/ffi-views-errno.md): the C library's
    /// errno that the Process's last call of a binding marked `<errno>`
    /// left (`Foreign errno`, primitive 181), 0 before any. Written and read
    /// by the worker running the Process only. In the padding after the
    /// two flags, so the record keeps its size (`ProcessRecordLayoutTests`);
    /// a record made for a new Process, and every record of a resumed
    /// image, starts at 0.
    var foreignErrno: Int32 = 0
    var nextFree = -1
    /// Module 9b: an interrupt to run when the Process is next resumed
    /// (`InterruptKind`), 0 for none. Written under the scheduler lock; the
    /// dequeue hands it to the worker that resumes the Process.
    var interrupt = 0
    /// Module 9b: stepping (`StepMode`), and the header index of the frame
    /// it steps; read and written only by the worker running the Process
    /// (the Process itself sets it, primitive 158, and its polls read it).
    var stepMode = 0
    var stepFrame = 0
    var stepFresh = false
    /// The Mac apps' module, step 0d: the rewound pc of the poll that
    /// cleared `stepFresh` (the stopped send run again), -1 for none; a
    /// poll at the same pc in the stepped frame is that send run once more
    /// after a preemption rewound it, not a new one. In the padding after
    /// `stepFresh`, so the record keeps its size.
    var stepRewound: Int32 = -1
    /// The review fixes (item 3): the length of the `wait` send a waiting
    /// Process is suspended after (its saved pc ends it), so a debug stop
    /// asked while it waits rewinds to the send and proceeding waits
    /// again. Written under the scheduler lock when it starts waiting.
    var waitSendLength = 0
}

/// Guarded by the pending-root mutex.
struct FinalizationState {
    var semaphore = Oop.none
    var handle = -1
}

/// Guarded by the pending-root mutex.
struct PendingState {
    var free = -1
    var highWater = 0
    var count = 0
}

/// Guarded by its own mutex.
struct ErrorLog {
    var byProcess: [Int64: VMError] = [:]
}

/// VM-wide counters, relaxed atomics (none is on the hot path).
enum Counter: Int, CaseIterable {
    case forks, terminations, yields, waits, signals, preemptions, hops, detaches
    case externalSignals, staleExternalSignals, externalDrains, stackOverflows, processErrors
    case stops, stopNs, timeToSafepointNs, parkNs, enterWaitNs, leaveWaitNs
    /// The final mark on the devices: stoppers' waits before their request
    /// (for another stop, for module 7's open young collections).
    case stopRequestWaitNs
    case schedLocks, schedContended, schedWaitNs, pendingContended, safepointContended
    case idleWaits, idleWakeups, idleNs, slices, stuckReports, terminateRequests
    case stopVerifierFailures, scheduleVerifierFailures, perturbations
    /// Module 7: stops whose stopper (outside the worker table) was raised
    /// to user-initiated for the stop.
    case stopperQoSRaises
    /// Allocation stalls: fallbacks no rule justified (a verifier failure
    /// in checked builds; docs/modules/allocation-stalls.md).
    case unjustifiedFallbacks
    /// Module 8: Process stacks copied into a segment twice the size.
    case stackGrowths
    /// Module 8b: events emitted by primitive 140.
    case events
    /// Module 8c: images saved with their Processes, saves refused (another
    /// in progress, or the heap full), stops that found a Process still
    /// running and tried again, the time of the saves' work in their stops,
    /// Processes that left a worker at a poll because a save held the
    /// scheduler, and Processes resumed from an image.
    case snapshots, snapshotsRefused, snapshotRetries, snapshotNs, holdPreemptions, processesResumed
    /// Module 9a: view primitives that reached the view host on main, that
    /// hopped there, shell events taken by the kernel's event loop, handle
    /// releases.
    case viewCalls, viewHops, shellEvents, viewReleases
    /// Module 9b: interrupts asked (primitive 155) and run, step stops,
    /// sends re-executed (primitive 156), protocol requests taken and
    /// replies emitted.
    case interruptsAsked, interrupts, stepStops, resends, protocolRequests, protocolReplies
    /// Module 9c: calls of the protocol client's transport (primitive 164).
    case clientCalls
    /// Large bytes, part 2: a young collection decided that a marking cycle
    /// starts and no initial mark followed (its stop parked for another,
    /// or the pause found a cycle running or a full collection due); a
    /// large allocation decided it and found the pending table full.
    case triggersNotStarted, largeTriggersUnrooted
    /// The sweep stop, part 3: young collections at which the entry-rate
    /// rule asked for the marker to be raised (the table would empty at
    /// the observed rate before the running cycle ends).
    case entryRateRaises
    /// The review fixes (item 2): a long ByteArray's zeroing that found its
    /// object's length or body changed after a poll and stopped.
    case zeroingCutOff
    /// The review fixes (item 24): saves refused because a Process had an
    /// interrupt or a terminate request still to run.
    case snapshotsRefusedPending
    /// Symbol interning without a stop, part 1: intern stops, their pause
    /// and time to safepoint in all (the stop log is a ring and a run makes
    /// hundreds of thousands).
    case internStops, internStopNs, internTtspNs
    /// Part 2: intern-lock acquisitions that found it held and their
    /// wait, and the symbol-table verifier's failures.
    case internContended, internWaitNs, symbolVerifierFailures
    /// The main worker always offloads (docs/modules/main-offload.md): young
    /// collections the main worker ran itself while the collector thread
    /// runs (the main-thread verifier; 0 but in the broken variant).
    case youngOnMainFailures
    /// The native tier's core, part 2 (docs/modules/native-tier-core.md):
    /// units whose resume entries the publisher wrote, groups published,
    /// requests dropped (the hash compared again did not match),
    /// publications that compared a hash, publications made while another
    /// participant was inside the VM, stops the publisher requested (0: no
    /// publication takes a stop), the native verifier's runs and failures.
    case nativeUnitsRegistered, nativeGroupsPublished, nativeRequestsDropped, nativeHashCompared
    case nativePublishedWhileRunning, nativePublicationStops, nativeVerifies, nativeVerifierFailures
    /// The native tier's core, part 3 (Native/NativeRetirement.swift):
    /// groups unbound by a forward and by death; units retired, and those
    /// retired with a worker inside native code (parked inside a wrapper);
    /// ranges given to a later generation, and ranges left to the trap
    /// (no later generation); the waits for the code epoch (episodes, and
    /// their nanoseconds in all); requests made at run time (an install),
    /// requests deferred to a range's next generation, and requests whose
    /// range retired with no later generation; requests whose method was
    /// bound already.
    case nativeUnboundForward, nativeUnboundDeath, nativeUnitsRetired, nativeRetiredWhileInNative
    case nativeRangesReused, nativeRangesReleased, nativeCodeEpochWaits, nativeCodeEpochWaitNs
    case nativeRequestsAtRunTime, nativeRequestsDeferred, nativeRequestsNoUnit, nativeRequestsAlreadyBound
    /// Part 2b (docs/modules/native-tier-compile.md): requests the publisher
    /// dropped because a death stop had cleared their slot.
    case nativeRequestsDead
    /// Part 2b, step 3: the native verifier's time at stops, nanoseconds.
    case nativeVerifyNs
    /// Part 2c (Native/NativeCompile.swift): the compile thread's batches,
    /// the methods its units hold, its units none of whose groups was
    /// published (never registered), the requests it dropped after it
    /// stopped compiling, and whether it stopped (a full or refused region,
    /// no span, no unit slot).
    case nativeJitBatches, nativeJitMethodsLowered, nativeJitUnitsUnpublished, nativeJitRequestsAfterStop, nativeJitStopped
    /// Part 2c: participations the compile thread ran raised to
    /// user-initiated from its utility QoS.
    case nativeJitRaises
    /// Part 3a, step 0c: spans of the resume table a later unit took over
    /// entries a retired unit made at run time had given back.
    case nativeSpansReused
    /// Part 3a: requests a batch dropped because the same method was asked
    /// for twice in it (lowered once).
    case nativeJitDuplicates
    /// Part 3a: budget checks that found a publication since the worker's
    /// last (each flushes the worker's caches, but in the broken variant
    /// `jitNoFlushAfterPublication`).
    case nativeJitPublicationsSeen
    /// Where an image may be saved (docs/modules/image-save-path.md): named
    /// saves the host wrote, saves refused with a reason (the name rule, no
    /// folder, the host's write), and `snapshot: nil` images dropped by a
    /// host that takes none. `snapshots` counts saves made.
    case savesWritten, savesRefused, savesDropped
    /// Inlined sends, part 1a, step 0 (decision 110's leftover): chunks of
    /// byte work the long byte primitives did (`byteWorkPoll`), a progress
    /// word a test's wait reads while one long primitive runs, with no
    /// slice, stop or collection between.
    case byteChunks
    /// Inlined sends, part 1a (Native/NativeDeps.swift): groups published
    /// with dependencies, groups unbound for a dependency's death or
    /// forward, and publications dropped because a dependency's slot no
    /// longer named what was compiled in.
    case nativeDepGroups, nativeDepUnboundDeath, nativeDepUnboundForward, nativeDepPublishDropped
    /// Native polls after a stop that left for the driver, those the broken
    /// variant `pollIgnoresUnbinding` let go on, and store halves that found
    /// no group (step 0). Slow paths only.
    case nativePollsLeftAfterStop, nativePollsIgnoredUnbinding, nativeColdNoGroup
    /// Inlined sends, part 1b, step 0, item 1: requests of a method unbound
    /// for a dependency deferred until the code epoch passed that stop.
    case nativeRebindDeferred
    /// Inlined sends, part 1b: the ways out of an inlined body by cause
    /// (`nativeInlineOut`): a slot read's guard, a store's guard, the
    /// marking barrier, a relocating receiver, the young barrier, an
    /// arithmetic or a comparison the inline form does not take, a jump on
    /// a non-Boolean.
    case nativeInlineOutRead, nativeInlineOutStore, nativeInlineOutBarriers, nativeInlineOutConflict
    case nativeInlineOutRemember, nativeInlineOutArith, nativeInlineOutJump
    /// Calling C, part 1 (Foreign/ForeignCall.swift): C functions called,
    /// and calls primitive 173 refused for a value (the body then says why).
    case foreignCalls, foreignRefused
    /// Calling C, part 2, part 3: byte arguments passed where they lie (a
    /// run) and copied, in the calls made.
    case foreignDirect, foreignCopied
    /// Calling C, part 2, part 5: what the checking mode found after calls
    /// (a guard byte written, a ByteArray argument written), one each.
    case foreignFindings
    /// Calling C, part 3 (docs/modules/ffi-leave-vm.md): calls that came
    /// back while a stop ran and waited at the door, and how long; a
    /// `become:`, forward or reshape refused because C held a body it
    /// named.
    case foreignDoorWaits, foreignDoorWaitNs, foreignHeldRefused
    /// Calling C, part 3, part 4: spare workers' threads started, times a
    /// spare was wanted and none was left, the watcher's wake-ups and looks,
    /// and slices that left a worker because more than the asked number of
    /// background workers ran Kajo code (a call had come back).
    case sparesStarted, sparesExhausted, watcherWakes, watcherLooks, overCapLeaves
    /// Calling C, part 4a: fast-way calls whose store of "away" met the
    /// flag set (they took the mutex to service rounds and wake a stopper),
    /// and fast-way returns that met it (the door under the mutex).
    case foreignAwaySlow, foreignDoorSlow
    /// Calling C, part 4b, step 5 (docs/modules/ffi-parallel-calls.md):
    /// what the watcher saw when it found a call it had seen at its look
    /// before (the call it would give a runner): such looks, those taken
    /// while a stop was requested, those where every call it saw again
    /// stood with its word "back" or at the door (a worker coming back, not
    /// a call in C), and the looks that then gave a runner (signalled an
    /// idle one or started a spare).
    case watcherTwice, watcherTwiceInStop, watcherTwiceBack, watcherActs
    /// The watcher's looks taken while a stop was requested (the flag's
    /// stop bit set when it read the calls).
    case watcherLooksInStop
    /// Calling C, part 4c (docs/modules/ffi-views-errno.md): arguments that
    /// were a `ByteSpan` in the calls made, and calls made by a binding
    /// marked `<errno>`.
    case foreignSpans, foreignErrnoCalls
    /// Calling C, part 4e (docs/modules/ffi-call-slices.md, W): looks at
    /// which work had waited a slice's worth of looks with every runner
    /// holding a slot away in C, and no call was seen twice (the watcher
    /// then acts as for one; `watcherActs` counts what it did).
    case watcherWaited
    /// What a worker keeps across a stop (Workers/KeptWord.swift): kept words
    /// a stop's roots took, counted each time the roots are gathered.
    case keptRoots
    /// Primitives run again because an allocation of theirs parked
    /// (Workers/StartOver.swift), one for each round after the first.
    case primitivesStartedOver
}

/// A snapshot of the counters.
struct VMCounters: Sendable {
    private let values: [UInt64]
    init(_ values: [UInt64]) { self.values = values }
    subscript(_ c: Counter) -> UInt64 { values[c.rawValue] }

    var forks: UInt64 { self[.forks] }
    var terminations: UInt64 { self[.terminations] }
    var yields: UInt64 { self[.yields] }
    var waits: UInt64 { self[.waits] }
    var signals: UInt64 { self[.signals] }
    var preemptions: UInt64 { self[.preemptions] }
    var hops: UInt64 { self[.hops] }
    var detaches: UInt64 { self[.detaches] }
    var externalSignals: UInt64 { self[.externalSignals] }
    var staleExternalSignals: UInt64 { self[.staleExternalSignals] }
    var stackOverflows: UInt64 { self[.stackOverflows] }
    var stackGrowths: UInt64 { self[.stackGrowths] }
    var processErrors: UInt64 { self[.processErrors] }
    var stops: UInt64 { self[.stops] }
    var idleWakeups: UInt64 { self[.idleWakeups] }
    var stuckReports: UInt64 { self[.stuckReports] }
    var stopVerifierFailures: UInt64 { self[.stopVerifierFailures] }
    var scheduleVerifierFailures: UInt64 { self[.scheduleVerifierFailures] }

    var named: [(name: String, value: UInt64)] {
        Counter.allCases.map { ("\($0)", values[$0.rawValue]) }
    }
}

extension UnsafeMutablePointer where Pointee == VMState {
    @inline(__always)
    func count(_ c: Counter, _ n: UInt64 = 1) {
        unsafe pointee.counters[c.rawValue].wrappingAdd(n, ordering: .relaxed)
    }

    @inline(__always)
    func worker(_ i: Int) -> WorkerPointer { unsafe pointee.workers[i] }

    var hostWorker: WorkerPointer { unsafe pointee.workers[pointee.workerCount - 1] }

    /// Worker `i`'s shared line.
    @inline(__always)
    func shared(_ i: Int) -> UnsafeMutablePointer<WorkerShared> {
        unsafe (pointee.workerShared + i &* 128).assumingMemoryBound(to: WorkerShared.self)
    }
}

// MARK: - locks

/// Every lock acquisition tries first and counts the contended ones and
/// their wait (docs/modules/workers.md: nothing is optimised until a
/// counter says so).
@inline(__always)
func lockCounted(_ m: PlatformMutex, _ vm: UnsafeMutablePointer<VMState>,
                 contended: Counter, waitNs: Counter? = nil) {
    if unsafe !m.tryLock() {
        let t0 = nanoseconds()
        unsafe m.lock()
        unsafe vm.count(contended)
        if let waitNs { unsafe vm.count(waitNs, nanoseconds() &- t0) }
    }
}

/// One value in its own 128-byte aligned allocation, a whole number of
/// lines long, so nothing else shares its lines (AGENTS.md: per-worker and
/// per-lock state on lines of its own). The one pair of such helpers (the
/// collectors review: module 4, 5 and 6 each had a copy, and this one
/// rounded only up to one line, so a larger value shared its last line).
func lined<T: ~Copyable>(_ v: consuming T) -> UnsafeMutablePointer<T> {
    let raw = UnsafeMutableRawPointer.allocate(byteCount: (MemoryLayout<T>.stride + 127) & ~127, alignment: 128)
    let p = unsafe raw.bindMemory(to: T.self, capacity: 1)
    unsafe p.initialize(to: v)
    return unsafe p
}

/// Deinitialize and free what `lined` allocated.
func unlined<T: ~Copyable>(_ p: UnsafeMutablePointer<T>) {
    unsafe p.deinitialize(count: 1)
    unsafe UnsafeMutableRawPointer(p).deallocate()
}

/// Calling C, part 4a: the stopper's and the opener's side of the fast
/// way, as set from `ForeignTestSwitches` (read under the safepoint mutex).
@safe struct FastStopRules {
    /// The stopper reads the workers' words before it stores the flag's
    /// bit (the broken variant `fastStopperLoadsFirst`).
    var stopperLoadsFirst = false
    /// "Coming back" read as "away" by the stopper and the opener (the
    /// broken variant `fastBackReadAsAway`).
    var backReadAsAway = false
    var seam = ForeignAwaySeam()
}
