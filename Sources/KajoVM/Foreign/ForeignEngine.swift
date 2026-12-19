// Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017): what a host
// hands the VM so that a Kajo method whose primitive is 173 calls a C
// function, and the VM's own state for it.
//
// The VM core holds no C code (ADR 0017, 6): it checks and copies the
// values, opens libraries through the platform module and keeps the table
// of resolved functions; preparing a signature and making the call are the
// host's (`KajoForeign.engine`, over libffi). A host that hands nothing has
// a VM that calls no C: every app.

/// The two questions the VM asks a host about a call: prepare a signature
/// for argument kinds and a result kind (`ForeignKind`'s raw values),
/// answering an opaque signature or nil; and make a call with a signature,
/// a function, an 8-byte result buffer and one pointer to each argument's
/// value. `release` frees a signature `prepare` made.
@safe public struct ForeignEngine: Sendable {
    public let prepare: @Sendable (_ kinds: [UInt8], _ result: UInt8) -> UnsafeMutableRawPointer?
    public let release: @Sendable (_ signature: UnsafeMutableRawPointer) -> Void
    public let call: @Sendable (_ signature: UnsafeMutableRawPointer, _ function: UnsafeRawPointer,
                                _ result: UnsafeMutableRawPointer, _ arguments: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Void

    public init(prepare: @escaping @Sendable ([UInt8], UInt8) -> UnsafeMutableRawPointer?,
                release: @escaping @Sendable (UnsafeMutableRawPointer) -> Void,
                call: @escaping @Sendable (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer,
                                           UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Void) {
        unsafe self.prepare = prepare
        unsafe self.release = release
        unsafe self.call = call
    }
}

/// The test switches of calling C (each with its row in `SwitchTableTests`).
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
    /// Calling C, part 4b, step 5's broken variant (docs/modules/
    /// ffi-parallel-calls.md): the watcher counts a call seen at two looks
    /// taken while a stop is requested, as before the part (a worker
    /// standing at its door through the stop reads as a call in C, and the
    /// watcher gives runners nobody can use).
    public var watcherActsInStop = false
    public init() {}
    public static func == (a: ForeignTestSwitches, b: ForeignTestSwitches) -> Bool {
        a.answerFails == b.answerFails && a.answerFailsSoftly == b.answerFailsSoftly && a.keyNotRooted == b.keyNotRooted
            && a.heapPointerPassed == b.heapPointerPassed && a.directForAny == b.directForAny && a.usesNotCounted == b.usesNotCounted
            && a.cacheIgnoresGeneration == b.cacheIgnoresGeneration && a.lengthsNotChecked == b.lengthsNotChecked
            && a.awayStillCounted == b.awayStillCounted && a.awayNoDoor == b.awayNoDoor && a.awayNoZero == b.awayNoZero
            && a.awayNoFlush == b.awayNoFlush && a.awayNotScanned == b.awayNotScanned && a.heldNotRefused == b.heldNotRefused
            && a.awayKeepsEpoch == b.awayKeepsEpoch && a.rootOnlyBuffers == b.rootOnlyBuffers
            && (a.afterAway == nil) == (b.afterAway == nil) && (a.beforeDoor == nil) == (b.beforeDoor == nil)
            && (a.watcherBeforeSleep == nil) == (b.watcherBeforeSleep == nil) && a.watcherNoRecheck == b.watcherNoRecheck
            && a.signalsNotWatched == b.signalsNotWatched && a.watcherTimedWhenExhausted == b.watcherTimedWhenExhausted
            && a.shutdownJoinsUntimed == b.shutdownJoinsUntimed && a.watcherActsInStop == b.watcherActsInStop
    }
    /// The away rules these switches turn off.
    var awayRules: AwayRules {
        AwayRules(counted: awayStillCounted, noDoor: awayNoDoor, noZero: awayNoZero, noFlush: awayNoFlush, keepsEpoch: awayKeepsEpoch)
    }
}

/// What a host hands the VM for calling C (one reference in
/// `NativeTierConfig`, the options' class for such things: no struct the
/// hot path reads grows). `engine` nil: the VM calls no C. `refusal`: why
/// this host calls no C though it carries the engine (`--foreign off`, a
/// target serving without `--foreign on`); nil when it may.
public final class ForeignConfig: Sendable {
    public let engine: ForeignEngine?
    public let refusal: String?
    /// The launch's stamp, made by the host when the VM starts (nil: the
    /// VM draws one). An `ExternalAddress` of another stamp is refused.
    public let stamp: Int64?
    /// Libraries the host provides by name, each a table of symbols and
    /// their addresses (the tests' `kajo-test`): looked up before the
    /// system's loader.
    public let libraries: [String: [String: UInt]]
    public let switches: ForeignTestSwitches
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

    public init(engine: ForeignEngine?, refusal: String? = nil, stamp: Int64? = nil,
                libraries: [String: [String: UInt]] = [:], switches: ForeignTestSwitches = ForeignTestSwitches(),
                checking: Bool = false, report: (@Sendable (String) -> Void)? = nil, spareWorkers: Int = 8) {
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
