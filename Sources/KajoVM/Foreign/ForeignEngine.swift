// Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017): what a host
// hands the VM so that a Kajo method whose primitive is 173 calls a C
// function, and the VM's own state for it.
//
// The VM core holds no C code (ADR 0017, 6): it checks and copies the
// values, opens libraries through the platform module and keeps the table
// of resolved functions; preparing a signature and making the call are the
// host's (`KajoForeign.engine`, over libffi). A host that hands no engine
// has a VM that calls no C: the shells, and an app whose project
// says KAJO_FOREIGN: NO, which hands its refusal alone.

/// The two questions the VM asks a host about a call: prepare a signature
/// for the arguments' kinds, one after another, and the result's (bytes:
/// `ForeignKind`'s raw values, and a structure's, `ForeignStructureKind`),
/// told the VM's size of each structure by value (the arguments' in order,
/// then the result's), answering an opaque signature, or nil, also when a
/// size is not the engine's own; and make a call with a signature,
/// a function, a result buffer (8 bytes, or a structure's size when that is
/// more) and one pointer to each argument's value. `release` frees a
/// signature `prepare` made.
@safe public struct ForeignEngine: Sendable {
    public let prepare: @Sendable (_ kinds: [UInt8], _ result: [UInt8], _ sizes: [Int64]) -> UnsafeMutableRawPointer?
    public let release: @Sendable (_ signature: UnsafeMutableRawPointer) -> Void
    public let call: @Sendable (_ signature: UnsafeMutableRawPointer, _ function: UnsafeRawPointer,
                                _ result: UnsafeMutableRawPointer, _ arguments: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Void
    /// Calling C, part 4c (docs/modules/ffi-views-errno.md): a call of a
    /// binding marked `<errno>`, as `call`, that sets the C library's errno
    /// to 0 before the function and writes its value right after the
    /// function into the last argument, on the calling thread, before it
    /// returns (nothing of the VM runs between the function and the read).
    /// nil: this engine reads no errno, and a binding marked `<errno>` is
    /// refused when it is resolved.
    public let callErrno: (@Sendable (_ signature: UnsafeMutableRawPointer, _ function: UnsafeRawPointer,
                                      _ result: UnsafeMutableRawPointer, _ arguments: UnsafeMutablePointer<UnsafeMutableRawPointer?>,
                                      _ number: UnsafeMutablePointer<Int32>) -> Void)?

    public init(prepare: @escaping @Sendable ([UInt8], [UInt8], [Int64]) -> UnsafeMutableRawPointer?,
                release: @escaping @Sendable (UnsafeMutableRawPointer) -> Void,
                call: @escaping @Sendable (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer,
                                           UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Void,
                callErrno: (@Sendable (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer,
                                       UnsafeMutablePointer<UnsafeMutableRawPointer?>, UnsafeMutablePointer<Int32>) -> Void)? = nil) {
        unsafe self.prepare = prepare
        unsafe self.release = release
        unsafe self.call = call
        unsafe self.callErrno = callErrno
    }
}

/// The test switches of calling C (each with its row in `SwitchTableTests`).
/// A new switch goes last, after `structureComparedOnce`: the ones before it are read by
/// a call where they lie (`ForeignStateLayoutTests`).
public struct ForeignTestSwitches: Sendable, Equatable {
    /// Every answer of a call is made as if the heap had no room for it
    /// (the exactly-once test holds the state rather than filling a heap).
    public var answerFails = false
    /// The broken variant of "nothing after the call fails the primitive":
    /// an answer the heap has no room for fails the primitive with no
    /// error, so the method's body runs and calls again.
    public var answerFailsSoftly = false
    /// The broken variant of the table's key: a resolved function's method
    /// is not kept alive by the table, so an entry freed and taken by
    /// another method finds the old function.
    public var keyNotRooted = false
    /// The broken variant of the copies: a byte argument is passed as the
    /// address of its body in the heap (no copy), which a young collection
    /// or a relocation can move during the call.
    public var heapPointerPassed = false
    /// The broken variant of part 3's rule (calling C, part 2): every byte
    /// object that is not read-only is passed where it lies, a short one
    /// too, which the relocator and the young collectors can move.
    public var directForAny = false
    /// The broken variant of part 6's rule: a call on an `ExternalBytes`'
    /// memory is not counted as a use, so a free does not wait for it.
    public var usesNotCounted = false
    /// The broken variant of part 7's line: a worker uses its line whenever
    /// the method matches, at any generation.
    public var cacheIgnoresGeneration = false
    /// The broken variant of part 4's rule: a declared length is not
    /// checked before the call.
    public var lengthsNotChecked = false
    /// Calling C, part 3 (docs/modules/ffi-leave-vm.md): the broken
    /// variants of the away protocol, each one rule of the door or of
    /// leaving off (the young model's switches of the same names). Still
    /// counted in `active`: every stop waits for the call (the start's
    /// behaviour).
    public var awayStillCounted = false
    /// No wait at the door while a stop runs.
    public var awayNoDoor = false
    /// No 0 before E at the door.
    public var awayNoZero = false
    /// No flush of the lookup caches and the go-on token at the door.
    public var awayNoFlush = false
    /// The epoch word kept while away (the start's blocking region): with
    /// `awayStillCounted` the start's rule whole.
    public var awayKeepsEpoch = false
    /// A round acknowledges an away worker by proxy with no scan of its
    /// stack.
    public var awayNotScanned = false
    /// The held bodies are not refused to `become:`, forward and reshape.
    public var heldNotRefused = false
    /// Part 2's rule for 176: only an `InOutBytes` and a byte object passed
    /// where it lies are held by a pending root for the call, an address
    /// not (a stop during the call may then free it and what it names).
    public var rootOnlyBuffers = false
    /// Tests: called on the worker's own thread right after it went away
    /// and before C is called, with the worker's index (a test holds the
    /// state there).
    public var afterAway: (@Sendable (Int) -> Void)? = nil
    /// Tests: called on the worker's own thread after C returned and
    /// before the door.
    public var beforeDoor: (@Sendable (Int) -> Void)? = nil
    /// Tests (the follow-up's F2): called on the watcher's thread, the
    /// scheduler lock held, after it decided that it has nothing to look at
    /// and before it sleeps.
    public var watcherBeforeSleep: (@Sendable () -> Void)? = nil
    /// The follow-up's broken variants. The watcher sleeps on its first
    /// reading (no store of its sleep before a second look): a call that
    /// goes away between the two finds it awake and does not wake it (F2).
    /// The whole of 8fca07b's watcher: an outside signal does not wake it
    /// either (F1's wake would otherwise wake it during the test's hold).
    public var watcherNoRecheck = false
    /// An outside signal pushed while no worker is idle wakes nobody, the
    /// watcher included (F1).
    public var signalsNotWatched = false
    /// With the spares used up the watcher looks every half millisecond as
    /// long as the calls last (F3).
    public var watcherTimedWhenExhausted = false
    /// `VM.shutdown` joins a worker that was not away when it looked with
    /// no bound (F4).
    public var shutdownJoinsUntimed = false
    /// Calling C, part 4d (docs/modules/ffi-main-thread.md, step 1): the
    /// start's `VM.shutdown`, which looks only at workers with a thread of
    /// their own and so never at the main worker: a close from another
    /// thread frees the VM under a main worker in C.
    public var shutdownIgnoresMain = false
    /// Part 4d, step 1: no deadline check after a C call on the main
    /// worker (the start's): a turn of calls runs to the next budget check.
    public var noDeadlineAfterCall = false
    /// Part 4d, step 2 (revision 1): a binding marked `<mainThread>` is not
    /// checked: sent off the main worker it is called there.
    public var mainThreadNotChecked = false
    /// Part 4d: the thread that turns the main worker is not checked
    /// (starting position 5).
    public var mainThreadThreadNotChecked = false
    /// Calling C, part 4a (docs/modules/ffi-call-price.md): every call goes
    /// away and comes back the mutex way, part 3's code whole (the slow
    /// way). The default is `!ForeignTestSwitches.fastWayByDefault`;
    /// `KAJO_AWAY_MUTEX=1` in the environment sets it and `=0` clears it in
    /// every switches made (the suites run both ways). A test switch and an
    /// environment knob, not an option of `kajo`.
    public var awayMutexWay = ForeignTestSwitches.mutexWayFromEnvironment
    /// Calling C, part 4b's follow-up (docs/modules/ffi-parallel-calls.md,
    /// "The follow-up as built"): the fast way, the lock-free way out of the
    /// VM and back, is the default, by the follow-up's rule. Part 4a had left
    /// it off by default and part 4b had taken it out of the tree; the mutex
    /// way stays as the test switch above, and `KAJO_AWAY_MUTEX=1` chooses
    /// it for a row (read when a VM's switches are made, at its start).
    public static let fastWayByDefault = true
    static var mutexWayFromEnvironment: Bool {
        switch Environment.value("KAJO_AWAY_MUTEX") {
        case "1": return true
        case "0": return false
        default: return !fastWayByDefault
        }
    }
    /// The fast way's broken variants (the young model's switches of the
    /// same names). The worker does not load the flag after its store of
    /// "away" (`fastLeaveLoadsFlag` off): it goes away unseen by a stopper
    /// that read it inside.
    public var fastNoLoadAfterAway = false
    /// No load after "back" (`fastBackLoadsFlag` off): it goes on while a
    /// stop that counted it away runs.
    public var fastNoLoadAfterBack = false
    /// The stopper reads the workers' words before its store of the bit
    /// (`fastStopperLoadsAfterStore` off).
    public var fastStopperLoadsFirst = false
    /// "Back" read as "away" by the stopper and the opener
    /// (`fastBackIsNotAway` off).
    public var fastBackReadAsAway = false
    /// A reading of a call's record takes it with no second look at the
    /// worker's word (`recordSecondLook` off).
    public var recordNoSecondLook = false
    /// Calling C, part 4b (docs/models/run-slots.md): the broken variant of
    /// the run slots' readers. A call made the fast way no longer adds to
    /// the run slots' count; with this switch the readers (the watcher,
    /// `makeReadyLocked`, a dequeue's slot, the budget check's cap) read the
    /// count alone, so work made ready beside a fast call is not seen.
    public var awayCountOnly = false
    /// Calling C, part 4b, step 5's broken variant: the watcher counts a
    /// call seen at two looks taken while a stop is requested, as before
    /// the part (a worker standing at its door through the stop reads as a
    /// call in C, and the watcher gives runners nobody can use).
    public var watcherActsInStop = false
    /// Calling C, part 4c (docs/modules/ffi-views-errno.md): the broken
    /// variants of a `ByteSpan`. The copy is made and given back by whole
    /// words from the first word the span touches to the last (the bytes
    /// around the span inside those words go back as they were read before
    /// the call).
    public var spanWholeWords = false
    /// The object a span names is not held by a pending root for the call:
    /// the copy back goes to the oop read before the call, which another
    /// Process may have let go of meanwhile (damages memory: by hand).
    public var spanNotRooted = false
    /// A declared length is checked against the whole object a span names,
    /// not against the span's size.
    public var spanLengthOfObject = false
    /// The broken variant of `<errno>`: the number is read by the VM after
    /// the door, the checking mode's report, the copies back and the answer
    /// (with the plain call), where any of them may have set it.
    public var errnoAfterDoor = false
    /// Part 4c's follow-up: the broken variant of the workers' own counts:
    /// `VM.counters` reads worker 0's line only (its calls, buffers, spans
    /// and errno calls), so the VM's counts read less than were made.
    public var countersOneWorker = false
    /// Part 4c's follow-up: the broken variant of a worker's own span
    /// slots: the release leaves the slot holding its object (the stop
    /// verifier fails at the next stop; the object stays alive meanwhile).
    public var spanSlotKept = false
    /// Every span takes an ordinary pending root under the lock, as before
    /// the follow-up (the rows' arm, and the tests' control).
    public var spanSlotsUnused = false
    /// Calling C, part 4e, step 0e: part 4d's `VM.shutdown`, which waits
    /// with no bound while the main worker is inside a turn and not in C.
    public var mainTurnUnbounded = false
    /// Calling C, part 4e (W): the start's watcher, which gives a runner
    /// only to a call it saw at two looks, never to work waiting beside
    /// calls back to back.
    public var watcherIgnoresWaitedWork = false
    /// Tests: a function called at the fast way's points (`AwaySeamPoint`)
    /// with its context, the worker's index (or the stopper's) and the
    /// point; a test holds a thread there.
    public var awaySeam = ForeignAwaySeam()
    /// Calling C from apps, part 3 (docs/modules/ffi-apps.md): the broken
    /// variant of the release image's rule: a binding that is not in the
    /// app's table is looked up by name, as in a development image.
    public var releaseFindsByName = false
    /// Calling C, structures (docs/modules/ffi-structures.md): the broken
    /// variant of the layout's staleness: a resolved binding keeps the
    /// layout its structures had when it was resolved.
    public var structureNeverStale = false
    /// The broken variant of "what a call answers is made before C is
    /// called": it is made after (with `answerFails`, as if the heap had no
    /// room by then).
    public var structureMadeAfter = false
    /// The broken variant of "what is made ahead is held from the moment it
    /// is made": its root is taken when all of it is made, so another
    /// worker's stop frees it while this worker allocates (under a stress
    /// it damages memory: by hand, `ForeignStructureTests`).
    public var structureHeldLate = false
    /// The broken variant of the second comparison: the layouts are compared
    /// before what a call needs is made and not after, though the making may
    /// stop, and a class change meanwhile.
    public var structureComparedOnce = false
    /// The watcher's count across its sleep (docs/modules/
    /// watcher-count-across-sleep.md): the broken variant, the watcher until
    /// then: W's count of looks ends at every sleep, with the work still
    /// waiting.
    public var watcherCountEndsAtSleep = false
    /// The broken variant of "what a binding is resolved from is rooted
    /// before its library is opened" (docs/modules/blocking-epoch.md): the
    /// method, the structures' classes and their layouts are rooted after
    /// the opening, where a layout let go of meanwhile is another object.
    public var resolveRootsLate = false
    /// The broken variant of "a host's spawn takes no stop" (`VM.id(of:)`):
    /// `ShellVM.spawn` until 2027-01-02, which read the new Process's id
    /// with the world stopped, after the Process was ready. A stop waits
    /// for a worker in a blocking region, so a spawn beside a view call
    /// lasted as long as the call, and one whose Process made a view call
    /// that waited for the spawner never returned.
    public var spawnStopsForItsId = false
    /// Tests (docs/modules/blocking-epoch.md): called on the resolving
    /// worker's own thread inside the blocking region in which a library is
    /// opened, before it is (a test holds the opening there). (Last: no
    /// field behind the switches moves.)
    public var whileOpening: (@Sendable () -> Void)? = nil
    public init() {}
    public static func == (a: ForeignTestSwitches, b: ForeignTestSwitches) -> Bool {
        unsafe a.answerFails == b.answerFails && a.answerFailsSoftly == b.answerFailsSoftly && a.keyNotRooted == b.keyNotRooted
            && a.heapPointerPassed == b.heapPointerPassed && a.directForAny == b.directForAny && a.usesNotCounted == b.usesNotCounted
            && a.cacheIgnoresGeneration == b.cacheIgnoresGeneration && a.lengthsNotChecked == b.lengthsNotChecked
            && a.awayStillCounted == b.awayStillCounted && a.awayNoDoor == b.awayNoDoor && a.awayNoZero == b.awayNoZero
            && a.awayNoFlush == b.awayNoFlush && a.awayNotScanned == b.awayNotScanned && a.heldNotRefused == b.heldNotRefused
            && a.awayKeepsEpoch == b.awayKeepsEpoch && a.rootOnlyBuffers == b.rootOnlyBuffers
            && (a.afterAway == nil) == (b.afterAway == nil) && (a.beforeDoor == nil) == (b.beforeDoor == nil)
            && (a.watcherBeforeSleep == nil) == (b.watcherBeforeSleep == nil) && a.watcherNoRecheck == b.watcherNoRecheck
            && a.signalsNotWatched == b.signalsNotWatched && a.watcherTimedWhenExhausted == b.watcherTimedWhenExhausted
            && a.shutdownJoinsUntimed == b.shutdownJoinsUntimed
            && a.awayMutexWay == b.awayMutexWay && a.fastNoLoadAfterAway == b.fastNoLoadAfterAway
            && a.fastNoLoadAfterBack == b.fastNoLoadAfterBack && a.fastStopperLoadsFirst == b.fastStopperLoadsFirst
            && a.fastBackReadAsAway == b.fastBackReadAsAway && a.recordNoSecondLook == b.recordNoSecondLook
            && a.awayCountOnly == b.awayCountOnly && a.watcherActsInStop == b.watcherActsInStop
            && a.spanWholeWords == b.spanWholeWords && a.spanNotRooted == b.spanNotRooted
            && a.spanLengthOfObject == b.spanLengthOfObject && a.errnoAfterDoor == b.errnoAfterDoor
            && a.countersOneWorker == b.countersOneWorker && a.spanSlotKept == b.spanSlotKept && a.spanSlotsUnused == b.spanSlotsUnused
            && a.mainTurnUnbounded == b.mainTurnUnbounded && a.watcherIgnoresWaitedWork == b.watcherIgnoresWaitedWork
            && (a.awaySeam.hook == nil) == (b.awaySeam.hook == nil) && a.releaseFindsByName == b.releaseFindsByName
            && a.structureNeverStale == b.structureNeverStale && a.structureMadeAfter == b.structureMadeAfter
            && a.structureHeldLate == b.structureHeldLate && a.structureComparedOnce == b.structureComparedOnce
            && a.watcherCountEndsAtSleep == b.watcherCountEndsAtSleep
            && a.resolveRootsLate == b.resolveRootsLate && a.spawnStopsForItsId == b.spawnStopsForItsId
            && (a.whileOpening == nil) == (b.whileOpening == nil)
    }
    /// The away rules these switches turn off.
    var awayRules: AwayRules {
        AwayRules(counted: awayStillCounted, noDoor: awayNoDoor, noZero: awayNoZero, noFlush: awayNoFlush, keepsEpoch: awayKeepsEpoch,
                  mutexWay: awayMutexWay || awayStillCounted || awayKeepsEpoch, noLoadAfterAway: fastNoLoadAfterAway,
                  noLoadAfterBack: fastNoLoadAfterBack, seam: awaySeam)
    }
    /// The stopper's and the opener's side (`SafepointState.fastRules`).
    var fastStopRules: FastStopRules {
        FastStopRules(stopperLoadsFirst: fastStopperLoadsFirst, backReadAsAway: fastBackReadAsAway, seam: awaySeam)
    }
}

/// Calling C, part 4a: where a test may hold a thread on the fast way.
public enum AwaySeamPoint: Int32, Sendable {
    /// A worker: after its store of "away", before its flag load.
    case awayStored = 1
    /// A worker: after its store of "back", before its flag load.
    case backStored = 2
    /// A worker: after the flag load on the way back read 0 (the fast door),
    /// before its store of "inside".
    case fastDoor = 3
    /// A worker: after it wrote its call's record, before "away".
    case recordWritten = 4
    /// The stopper (mutex held): between its store of the bit and its read
    /// of the words (in that order, or the other under
    /// `fastStopperLoadsFirst`).
    case stopperBetween = 5
    /// The stopper (mutex held): before it waits on the safepoint
    /// condition for the workers it counted.
    case stopperWaits = 6
    /// A round's opener (mutex held): after its store of the count, before
    /// its read of the words.
    case openerStored = 7
    /// A reader of the calls in C: after its first look at a worker's
    /// word, before the record.
    case readerFirstLook = 8
    /// Calling C, structures: a worker inside the VM that has made the Array
    /// of what its call needs, before it makes the first object of it.
    case structureMaking = 9
    /// The watcher (the scheduler lock held): one look is read and acted
    /// on, before its timed wait. In place of a worker's index `who` is 0,
    /// plus 1 when the look found work waiting and every runner holding a
    /// slot away, plus 2 when the watcher acted.
    case watcherLooked = 10
}

/// A tests' hook with no ARC (a C function and its context): set before
/// any worker runs, never changed.
@safe public struct ForeignAwaySeam: Sendable {
    public var hook: (@convention(c) (UnsafeRawPointer?, Int, Int32) -> Void)? = nil
    public nonisolated(unsafe) var context: UnsafeRawPointer? = nil
    public init() {}
    public init(hook: @convention(c) (UnsafeRawPointer?, Int, Int32) -> Void, context: UnsafeRawPointer?) {
        unsafe self.hook = hook
        unsafe self.context = context
    }
    @inline(__always) func at(_ point: AwaySeamPoint, _ who: Int) {
        if let h = unsafe hook { unsafe h(context, who, point.rawValue) }
    }
}

/// What a host hands the VM for calling C (one reference in
/// `NativeTierConfig`, the options' class for such things: no struct the
/// hot path reads grows). `engine` nil: the VM calls no C. `refusal`: why
/// this host calls no C, said by every binding and `Foreign whyNot`, with
/// an engine (`--foreign off`, a target serving without `--foreign on`) or
/// without one (an app whose build left it out); nil when it may.
public final class ForeignConfig: Sendable {
    public let engine: ForeignEngine?
    public let refusal: String?
    /// The launch's stamp, made by the host when the VM starts (nil: the
    /// VM draws one). An `ExternalAddress` of another stamp is refused.
    public let stamp: Int64?
    /// Libraries the host provides by name, each a table of symbols and
    /// their addresses (the tests' `kajo-test`): looked up before the
    /// system's loader. In a release image it is all there is (calling C
    /// from apps, part 3): the table the app's build made
    /// (`ForeignLinkTable`), each library by the file name its pragma gives
    /// for this system (`foreignLibraryFile`), and nothing is looked up by
    /// name. Empty: a release image calls no C.
    public let libraries: [String: [String: UInt]]
    /// Calling C, part 2, part 5: the checking mode (`--foreign check`).
    /// Every byte argument is copied whatever its size, between guards of
    /// known bytes, and a `ByteArray` or `CString` argument's copy is
    /// compared after the call with what went in; each finding is a line
    /// handed to `report` and counted (`foreignFindings`), and never fails
    /// the call, which has run.
    public let checking: Bool
    public let report: (@Sendable (String) -> Void)?

    /// Calling C, part 3, part 4 (docs/modules/ffi-leave-vm.md): spare
    /// workers made with the VM, their tables reserved and no thread or
    /// nursery memory used until one is wanted: when every background
    /// worker that could run Kajo code is in C and Processes are ready, a
    /// spare runs them. At most `Header.maxNurseries` workers in all have a
    /// nursery, so fewer when the background workers are many
    /// (`VMConfig.spareWorkers`).
    public let spareWorkers: Int
    /// Calling C, part 4d (docs/modules/ffi-main-thread.md, starting
    /// position 5): a binding marked `<mainThread>` is called only on the
    /// process's main thread (`ThisThread.isMain`, checked at each such
    /// call); a host whose turning thread stands in for it says so here
    /// (the tests, whose turns run on a thread of their own).
    public let mainThreadStandsIn: Bool
    /// The last stored field, as in `ForeignState`: a new switch moves
    /// nothing before it.
    public let switches: ForeignTestSwitches

    public init(engine: ForeignEngine?, refusal: String? = nil, stamp: Int64? = nil,
                libraries: [String: [String: UInt]] = [:], switches: ForeignTestSwitches = ForeignTestSwitches(),
                checking: Bool = false, report: (@Sendable (String) -> Void)? = nil, spareWorkers: Int = 8,
                mainThreadStandsIn: Bool = false) {
        self.mainThreadStandsIn = mainThreadStandsIn
        self.spareWorkers = max(0, spareWorkers)
        self.engine = engine
        self.refusal = refusal
        self.stamp = stamp
        self.libraries = libraries
        self.switches = switches
        self.checking = checking
        self.report = report
    }
}

extension VMConfig {
    /// Calling C, part 3, part 4: the spare workers this VM is made with:
    /// none unless it may call C (a host handed it the engine and allows
    /// it); with a nursery, no more than `Header.maxNurseries` workers in
    /// all (the main, background, spare and host workers).
    var spareWorkers: Int {
        guard let f = foreign, f.engine != nil, f.refusal == nil else { return 0 }
        if nursery.enabled { return Swift.max(0, Swift.min(f.spareWorkers, Header.maxNurseries - (backgroundWorkers + 2))) }
        return f.spareWorkers
    }

    /// The worker table's size: the main worker, the background workers,
    /// the spare workers and the host's.
    var workerSlots: Int { backgroundWorkers + spareWorkers + 2 }

    /// Calling C (`ForeignConfig`), behind `nativeTier`'s one reference.
    var foreign: ForeignConfig? {
        get { nativeTier?.foreign }
        set { nativeTier = NativeTierConfig(nativeTier, foreign: newValue) }
    }
}
