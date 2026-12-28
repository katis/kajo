/// What "checked" means (the third review's small fixes, part 2, item 6;
/// verification.A1): one level, one default per build, and one function
/// (`apply`) that sets every configuration's verifier switch from it.
///
/// - `off`: no verifier.
/// - `stops`: the stop and schedule verifiers at every stop
///   (`VMConfig.verifyStops`: the parked count, the publish order, the
///   barrier word, the intern lock).
/// - `all`: `stops` and the heap verifiers at every pause: the object
///   memory's (`ObjectMemoryConfig.verify`) and the young collector's
///   (`YoungConfig.verify`).
///
/// The symbol-table verifier (`VMConfig.verifySymbols`) is not a level: it
/// is off in every build and turned on by the tests that intern. What a
/// failure does (`ObjectMemoryConfig.onVerifyFailure`) is the host's policy,
/// not a level: `Headless` traps, the test fixtures record.
public enum VerificationLevel: Int, Comparable, Sendable, CaseIterable {
    case off, stops, all

    /// The build's level: `all` in a checked (debug) build, `off` in a
    /// release build (docs/VERIFICATION.md layer 1).
    public static let build: VerificationLevel = checkedBuild ? .all : .off

    /// The build's level without the heap verifiers: `stops` in a checked
    /// build, `off` in a release build. What `--no-verify` and a `ShellVM`
    /// whose host says nothing run.
    public static let withoutHeap: VerificationLevel = Swift.min(build, .stops)

    public var name: String {
        switch self {
        case .off: "off"
        case .stops: "stops"
        case .all: "all"
        }
    }

    public init?(name: String) {
        guard let l = VerificationLevel.allCases.first(where: { $0.name == name }) else { return nil }
        self = l
    }

    public static func < (a: VerificationLevel, b: VerificationLevel) -> Bool { a.rawValue < b.rawValue }

    /// Set every verifier switch of the two configurations from the level.
    func apply(_ vc: inout VMConfig, _ om: inout ObjectMemoryConfig) {
        vc.verifyStops = self >= .stops
        vc.young.verify = self == .all
        om.verify = self == .all
    }
}

/// What a VM is built with. Everything here is fixed once the VM exists.
struct VMConfig: Sendable {
    /// AOT 1: the compiled module to bind at start (docs/modules/aot.md);
    /// nil runs every method in the interpreter. The native tier's core,
    /// part 2 (docs/modules/native-tier-core.md): `native` is unit 0, the
    /// trampoline unit; `nativeUnits` more units, each a module with its own
    /// range of the one resume table; `nativeBindLate` binds their groups
    /// one at a time while workers run (the test vehicle, `kajo run
    /// --bind-late`): every match is a request, published by
    /// `publishNativeNext` or by the publisher thread
    /// (`nativePublisherThread`, started by `VM.start`) every
    /// `nativePublishIntervalUs` microseconds. All of it is held by one
    /// reference (`nativeTier`) in the slot `native` had, so no field of
    /// this struct or of `VMState` after it moves (the hot path's
    /// functions stay the same instruction for instruction).
    var nativeTier: NativeTierConfig? = nil
    var native: NativeModule? {
        get { nativeTier?.module }
        set { nativeTier = NativeTierConfig(nativeTier, module: newValue) }
    }
    var nativeUnits: [NativeModule] {
        get { nativeTier?.units ?? [] }
        set { nativeTier = NativeTierConfig(nativeTier, units: newValue) }
    }
    var nativeBindLate: Bool {
        get { nativeTier?.bindLate ?? false }
        set { nativeTier = NativeTierConfig(nativeTier, bindLate: newValue) }
    }
    var nativePublisherThread: Bool {
        get { nativeTier?.publisherThread ?? true }
        set { nativeTier = NativeTierConfig(nativeTier, publisherThread: newValue) }
    }
    var nativePublishIntervalUs: Int {
        get { nativeTier?.publishIntervalUs ?? 0 }
        set { nativeTier = NativeTierConfig(nativeTier, publishIntervalUs: newValue) }
    }
    var nativeRequestOrder: NativeRequestOrder {
        get { nativeTier?.requestOrder ?? .roundRobin }
        set { nativeTier = NativeTierConfig(nativeTier, requestOrder: newValue) }
    }
    /// The native tier, compiling in the process, part 2a: the owner of
    /// code compiled into memory, ended at the VM's end.
    var nativeCodeOwner: NativeCodeOwner? {
        get { nativeTier?.codeOwner }
        set { nativeTier = NativeTierConfig(nativeTier, codeOwner: .some(newValue)) }
    }
    /// The native tier, compiling in the process, part 2c: the compile
    /// thread's configuration (`--jit`; nil: no compile thread).
    var nativeJit: NativeJitConfig? {
        get { nativeTier?.jit }
        set { nativeTier = NativeTierConfig(nativeTier, jit: .some(newValue)) }
    }
    /// Part 3: the broken variants of unbinding and retirement.
    var nativeTestSwitches: NativeTierTestSwitches {
        get { nativeTier?.testSwitches ?? NativeTierTestSwitches() }
        set { nativeTier = NativeTierConfig(nativeTier, testSwitches: newValue) }
    }
    /// The native tier, compiling in the process, part 2b: the part's test
    /// switches (a struct of their own: `NativeCompileTestSwitches`).
    var nativeCompileSwitches: NativeCompileTestSwitches {
        get { nativeTier?.compileSwitches ?? NativeCompileTestSwitches() }
        set { nativeTier = NativeTierConfig(nativeTier, compileSwitches: newValue) }
    }
    /// Inlined sends, part 1a: the dependencies' test switches.
    var nativeDepSwitches: NativeDepTestSwitches {
        get { nativeTier?.depSwitches ?? NativeDepTestSwitches() }
        set { nativeTier = NativeTierConfig(nativeTier, depSwitches: newValue) }
    }
    /// What a worker keeps across a stop: its broken variants
    /// (Workers/KeptWord.swift).
    var keptSwitches: KeptTestSwitches {
        get { nativeTier?.keptSwitches ?? KeptTestSwitches() }
        set { nativeTier = NativeTierConfig(nativeTier, keptSwitches: newValue) }
    }
    /// A primitive's checks and its own stop: the broken variants
    /// (Workers/OwnStop.swift).
    var ownStopSwitches: OwnStopTestSwitches {
        get { nativeTier?.ownStopSwitches ?? OwnStopTestSwitches() }
        set { nativeTier = NativeTierConfig(nativeTier, ownStopSwitches: newValue) }
    }
    /// A primitive whose allocation parked starts over: the broken variants
    /// (Workers/StartOver.swift).
    var startOverSwitches: StartOverTestSwitches {
        get { nativeTier?.startOverSwitches ?? StartOverTestSwitches() }
        set { nativeTier = NativeTierConfig(nativeTier, startOverSwitches: newValue) }
    }
    /// Background workers (OS threads at user-initiated QoS). The main
    /// worker (index 0) belongs to the shell and runs only in `runMain`.
    var backgroundWorkers = 1
    /// Words per Process stack segment (64 KiB) when the Process is made.
    var stackWords = 8192
    /// Module 8: a stack that runs out is copied into a segment twice its
    /// size, up to this many words (8 MiB); past it a frame that does not
    /// fit is a stack overflow (the Process ends with the VMError).
    var maxStackWords = 1 << 20
    /// Polls between two budget checks (clock reads, external queue,
    /// terminate requests). ADR 0004: 1024.
    var pollEvery = 1024
    /// A background worker's time slice; 0 disables preemption of
    /// background Processes (kernel cost isolation).
    var sliceNs: UInt64 = 5_000_000
    /// Native records: the most Processes alive at once.
    var recordCapacity = 32_768
    /// Pending-root slots: the most outstanding operations (Delays) at once.
    var pendingCapacity = 1 << 16
    /// The collectors' logs (scavenges, young collections, rounds, marking
    /// and relocation cycles, main-thread hops) keep this many records each,
    /// the oldest dropped first and counted; their sums and maxima cover
    /// the whole run (`RecordRing`, docs/modules/collectors-review.md). The
    /// default, the stop log's size, holds every record of the measurement
    /// runs (a 10 s shell scenario, the bench, the soak); an app that runs
    /// for days takes `ShellOptions.appLogCapacity`.
    var logCapacity = 1 << 16
    var stress: VMStress = []
    /// Module 4: the nurseries (`bytes` 0: none, every object old).
    var nursery = NurseryConfig()
    /// Module 5: concurrent marking of old space (needs a nursery; off: the
    /// stop-the-world oracle).
    var marking = MarkingConfig()
    /// Module 6: concurrent relocation of old space (needs marking).
    var relocation = RelocationConfig()
    /// Module 7: young collection without stopping the world (needs a
    /// nursery in a doubly mapped region; `stw`: module 4's scavenge only).
    var young = YoungConfig()
    /// Module 8e: the directory the host opened the VM with (`kajo run
    /// --sources`, `kajo test --sources`): the file primitives (148, 149)
    /// read and write under it and nowhere else; nil, none of them works.
    var sourcesDirectory: String? = nil
    /// Injected yields and sleeps, seeded (docs/VERIFICATION.md layer 5).
    var perturb: Perturbation? = nil
    /// The stop and schedule verifiers at every stop (`VerificationLevel`:
    /// on at `stops` and `all`, so in checked builds by default).
    var verifyStops = VerificationLevel.build >= .stops
    /// Symbol interning without a stop, part 3: the symbol-table verifier
    /// (`ObjectMemory.verifySymbolTable`, O(Symbols)) at every stop that
    /// follows inserts. Off by default; the tests and the random programs
    /// turn it on.
    var verifySymbols = false
    /// Module 8c (tests and `kajo run --snapshot-at`): the n-th slow poll
    /// (VM wide) saves the image with every Process in it for the host
    /// (`VM.takeSavedImages`); 0 never.
    var snapshotAtPoll = 0
    var testSwitches = VMTestSwitches()
    /// A strict timer for a Delay (docs/modules/strict-delay-timer.md): how
    /// a Delay's timer is armed, chosen at the VM's making and copied into
    /// its life cell (the VM reads it nowhere else), so one binary runs
    /// every form. Last, so no other field of the configuration moves.
    var delayTimer = DelayTimerForm.now

    init() {}
}

/// How a Delay's timer is armed on the process's Delay queue
/// (docs/modules/strict-delay-timer.md): `now`, `asyncAfter` (form N, the
/// system may hold the timer back to join it with others); `strict`, a
/// one-shot timer source with the strict flag and no leeway (S0);
/// `percent`, the same with a leeway of a hundredth of the wait (SP).
public enum DelayTimerForm: Int, Sendable, CaseIterable {
    case now, strict, percent

    public var name: String {
        switch self {
        case .now: "now"
        case .strict: "strict"
        case .percent: "percent"
        }
    }

    public init?(name: String) {
        guard let f = DelayTimerForm.allCases.first(where: { $0.name == name }) else { return nil }
        self = f
    }

    /// The one refusal of a name that is no form (`--delay-timer`, the
    /// shells' `delaytimer=`).
    public static func refusal(_ name: String) -> String { "delay timer: now, strict or percent, not \(name)" }

    /// The leeway a timer of `ms` milliseconds is armed with, in
    /// nanoseconds: none for `strict`, a hundredth of the wait for
    /// `percent` (`ms` is 0 to Int32.max, primitive 25's bounds, so the
    /// product fits). `now` has no leeway of its own.
    static func leewayNs(_ form: DelayTimerForm, ms: Int) -> Int {
        form == .percent ? max(ms, 0) * 10_000 : 0
    }
}

/// Stress flags of this module (module 1's are in `StressFlags`).
struct VMStress: OptionSet, Sendable {
    let rawValue: UInt8
    /// Countdown 1 and a deadline that has always passed: every poll but
    /// the first of a slice preempts the running Process.
    static let preemptEveryPoll = VMStress(rawValue: 1)
    /// Countdown 1 and every poll slow path stops the world and collects.
    static let stopEveryPoll = VMStress(rawValue: 2)

    init(rawValue: UInt8) { self.rawValue = rawValue }

    /// `preempt`, `stop`, comma separated (the `--stress` syntax).
    init(parsing s: String) {
        var f: VMStress = []
        for part in s.split(separator: ",") {
            switch part {
            case "preempt": f.insert(.preemptEveryPoll)
            case "stop": f.insert(.stopEveryPoll)
            default: break
            }
        }
        self = f
    }
}

/// Schedule perturbation: at poll slow paths, park points, fork, signal
/// and wait, a worker yields its CPU or sleeps up to `maxSleepUs` with
/// probability `probability`, drawn from a per-worker generator seeded
/// from `seed`. Later modules widen their protocols' windows with it.
struct Perturbation: Sendable {
    var seed: UInt64
    var probability: Double
    var maxSleepUs: UInt32 = 20

    init(seed: UInt64, probability: Double, maxSleepUs: UInt32 = 20) {
        self.seed = seed
        self.probability = probability
        self.maxSleepUs = maxSleepUs
    }
}

/// Switches that turn a rule off so a test can show the rule matters.
/// Never set outside tests.
struct VMTestSwitches: Sendable {
    /// The worker's result register is not cleared when its Process
    /// terminates (concurrent-young amendment 8).
    var keepResultRegister = false
    /// The generational-gc bug: a stop does not zero `parked` when it
    /// releases the world; each parker decrements it when it wakes.
    var countReleasedAsParked = false
    /// The poll flushes the registers after a stop instead of before it, so
    /// the stop scans the stack through a stale sp.
    var flushAfterStop = false
    /// A suspending worker publishes the Process and only then (in a second
    /// critical section) clears `current` and the record's `runningOn`.
    var publishBeforeClearing = false
    /// Delays are not registered in the pending-root table.
    var noPendingRoots = false
    /// Large bytes: the byte primitives' polled loops never poll (the
    /// broken variant of "no primitive over bytes keeps a stop waiting").
    var noBytePolls = false
    /// The review fixes (item 2): a polled primitive building a new object
    /// (a long ByteArray's zeroing, a fresh String's fill) sleeps this many
    /// microseconds after each chunk (0: never), so a test can land a stop
    /// inside it; and the broken variant in which the instance walks answer
    /// objects a polled primitive is still building.
    var buildingPauseUs = 0
    var walksSeeBuilding = false
    /// The review fixes (item 11, interpreter.F3): test primitive 39
    /// (`slowPeek:`) runs only when a test sets this; in every other VM it
    /// fails, so no program reads a slot through it.
    var slowPeek = false
    /// Symbol interning without a stop (docs/modules/symbol-interning.md):
    /// the broken variant in which the second lookup hands its Symbol on
    /// with no keep-alive barrier.
    var internNoKeepAlive = false
    /// Part 2's other broken variants: the insert does not look the bytes
    /// up again under the lock (two Symbols of the same bytes), and it
    /// stores the Symbol into its bucket before filling its bytes, held
    /// between the two by the test's hook, at most `internPauseUs` (a
    /// lock-free lookup can read the Symbol's zero fill).
    var internNoSecondLookup = false
    var internPublishBeforeFill = false
    var internPauseUs = 0
    /// Not a broken variant: the allocation fast path under the intern lock
    /// always fails, so every insert makes its Symbol outside the lock
    /// (`allocateOld`) and takes the lock again, the path a full context
    /// takes; the tests run it too.
    var internSlowAllocation = false
    /// The known faults, item 2 (docs/modules/known-faults.md): not a
    /// broken variant: a symbol-table bucket grows to at most this many
    /// slots (nil: `SymbolTable.maxBucket`), so a test fills the table with
    /// a few thousand Symbols where the real limit takes four million.
    var symbolBucketMax: Int? = nil
    /// Its broken variant: a full bucket fails the primitive at once, as
    /// before the fix (no stall, no fallback).
    var symbolFullFailsAtOnce = false
    /// A Delay does not outlive its VM (docs/modules/delay-outlives-vm.md):
    /// the broken variant in which a signal or a timer that comes after the
    /// VM's end is not refused and touches the freed VM. It crashes (signal
    /// 11, or a ThreadSanitizer SEGV), so it runs by hand only
    /// (`KAJO_BROKEN_DELAY_END=1`), never in the suite.
    var lateSignalsIgnoreEnd = false
    /// The Delay queue (docs/modules/delay-queue.md): the broken variant in
    /// which a Delay's timer is armed on the process's default global queue
    /// again, as before the module; with every global queue full the Delay
    /// does not fire.
    var delaysOnGlobalQueue = false
    /// The native tier's core, part 2 (docs/modules/native-tier-core.md):
    /// the publication's broken variants. With no hash comparison, a
    /// request whose method a forwarding stop replaced binds the old
    /// method's code to the new method (the verifier at the next stop: a
    /// group of another hash). Outside participation, a forwarding stop
    /// between the comparison and the line stores frees the method under
    /// the publisher, which then writes the line of a free entry (the
    /// verifier: an entry that holds no method). The unit's entries
    /// written after the line (not complete when findable): a stop between
    /// the two finds a line whose group belongs to no registered unit.
    var publishWithoutRecheck = false
    var publishOutsideParticipation = false
    var publishLineBeforeUnit = false
}

/// The native tier's core, part 3 (docs/modules/native-tier-core.md):
/// unbinding and retirement's broken variants, held by `NativeTierConfig`
/// (a field more in `VMTestSwitches` moved every later field of `VMConfig`
/// and `VMState`, and with them `pollSlow`, `park`, `enterVM`, `leaveVM`).
/// A bound method kept bound after its death (its line survives the method
/// and names a freed or reused entry: the verifier). A retired range given
/// out with no code epoch, and given out on module 6's rule that every
/// pause frees (a worker parked twice inside one wrapper call returns into
/// a range given out: the verifier's reuse check). The bound methods' death
/// decided at the start of the final mark's stop, before its bound is known
/// to hold (a method then marked was unbound as dead: the check at the
/// commit).
struct NativeTierTestSwitches: Sendable {
    /// What a stop inside a primitive does not see (docs/modules/
    /// primitive-stops.md, item 2): the worker's held primitive method left
    /// out of the stop's roots (`gatherRoots`), as before the word existed:
    /// a method replaced while its primitive runs is freed by a collection
    /// and the worker reads a freed or reused entry (the forcing test's
    /// assertion). Here, behind `NativeTierConfig`'s one reference, so that
    /// no offset of `VMConfig` moves.
    var primitiveMethodNotARoot = false
    var nativeDeathKeepsLine = false
    var nativeReuseWithoutCodeEpoch = false
    var nativeReuseOnStopEpoch = false
    var nativeDeathBeforeBound = false
    /// Part 3's follow-up: the workers' code epoch words read once per
    /// pass of `serviceRetired`, at its first retired unit, and used for
    /// every later unit of the pass (0110a25's code): a unit a stop retired
    /// after the reading is judged by words read before its retirement, and
    /// its range is given out under a worker that entered its code in
    /// between (the verifier's check at the reuse; the forcing test's
    /// product assertion).
    var nativeReuseOneReading = false
    /// Part 3's follow-up: no leave at a native poll (the workers are not
    /// given the wanted epoch at the bind): a worker that never returns to
    /// the driver of its own accord holds a retired range for good (the
    /// native-loop test's quiet bound).
    var nativeNoEpochLeave = false
    /// The iPhone's speed on `walk`, part 2 (docs/modules/iphone-walk.md):
    /// the early answer's token (`NativeGoOn.stops`) is not bumped at a
    /// stop or a step, so a wrapper answers "go on" where a stop unbound
    /// and retired the caller's unit, or a step began (the resume range's
    /// trap, by hand).
    var goOnIgnoresStops = false
    /// The primitive helper (VT_PRIM) runs the primitive with no save of
    /// the registers and no hold of its method, the cheating build H's
    /// arm Hn of part 1: a primitive that stops or fails finds the frame's
    /// saved registers stale (by hand: part 1's kernel tests failed).
    var primitiveHelperNoSave = false
}

/// Inlined sends, part 1a (docs/modules/inlined-sends.md; the model's rules
/// off), a struct of their own behind `NativeTierConfig` (four more fields
/// in `NativeTierTestSwitches` changed 43 functions of the hot path's
/// objects, as part 2b's five did): the stop that finds a dependency dead
/// keeps the groups that name it (counted; the verifier's dependency
/// check), `depDeathUnbinds`; the same for a forward, `depForwardUnbinds`;
/// a publication takes the dependencies compiled in whatever their slots
/// say, `publishChecksDeps`; a native poll after a stop goes on in code
/// whose group a stop unbound (counted), `pollRechecksAfterStop`.
struct NativeDepTestSwitches: Sendable {
    var depDeathKeepsGroup = false
    var depForwardKeepsGroup = false
    var publishIgnoresDeps = false
    var pollIgnoresUnbinding = false
    /// Inlined sends, part 1b, step 0, item 1 (the model's
    /// `republishAfterCodeEpoch` off): a method unbound for a dependency (or
    /// by the seam) is published again with no wait for the code epoch.
    var republishBeforeCodeEpoch = false
}

/// The native tier, compiling in the process, part 2b
/// (docs/modules/native-tier-compile.md): the part's test switches, a
/// struct of their own behind `NativeTierConfig`. Five more fields in
/// `NativeTierTestSwitches` changed 34 functions of the hot path's objects
/// (`stopWorld`, `enterVM`, `parkLocked`, `gatherRoots` read that struct
/// through `VMConfig.nativeTestSwitches`, and the larger struct was no
/// longer read in place: a copy of the config and an outlined call).
struct NativeCompileTestSwitches: Sendable {
    /// The native tier, compiling in the process, part 2b
    /// (docs/modules/native-tier-compile.md): the publisher takes no request
    /// made at run time (an install's): they wait in the queue for the VM's
    /// life, as behind a compile thread seconds long. The forcing test of a
    /// request that kept its method alive (`KnownFaultsTest>>
    /// testARetiredSourceGoesWithItsMethod`, NativeRequestKernelTests).
    var holdRunTimeRequests = false
    /// Part 2b, the broken variants of the weak request (the model's
    /// `deathClearsRequest`, `forwardRewritesRequest`, `readRequestInside`
    /// off): the death pass leaves a dead method's slot; the forwarding stop
    /// leaves a forwarded method's slot; the publisher uses the slot as it
    /// read it before `enterVM`. Each fails the publisher's check that the
    /// slot names a method (a native verifier failure).
    var nativeDeathLeavesRequest = false
    var nativeForwardLeavesRequest = false
    var nativeRequestReadOutside = false
    /// Part 2b, step 3: the native verifier at every stop, as before the
    /// part (the stop verifiers on); without it, only at the stops that
    /// follow an event it checks. A test switch: the product has no such
    /// option.
    var nativeVerifyEveryStop = false
    /// Part 2c, the broken variant of the model's `factsInside`: the
    /// compile thread reads a batch's slots and every method's facts
    /// outside a participation, so a stop (a death, the entry freed) can
    /// fall between the slot and the entry's bytes. A data race by
    /// construction: its test is skipped under the sanitizer; the facts
    /// reader's check that the slot names a method (a native verifier
    /// failure) is what fails.
    var jitFactsReadOutside = false
    /// Part 2c: the compile thread publishes a later group of a batch into
    /// its unit though the unit retired since its first group (a stop
    /// unbound every group published so far): the line names a retired
    /// unit's group, and the native verifier says so.
    var jitPublishIntoRetired = false
    /// Part 3a, the broken variant of the model's `requestHasSlot`: a
    /// worker's request (`jitAsk`) queues the method's raw oop with no slot
    /// of the weak list, so no stop clears or rewrites it while it waits: a
    /// method that dies before its facts are read is read freed, and the
    /// facts reader's check that the request names a method (a native
    /// verifier failure) is what fails.
    var jitRequestNoSlot = false
    /// Inlined sends, part 3, step 4, the broken variant of a block added to
    /// a batch with its method: its raw oop with no slot of the weak list,
    /// so no stop clears it: a block that dies before the publication is
    /// published freed, and the publication's check that the request names
    /// a method (a native verifier failure) is what fails.
    var jitBlocksAddedRaw = false
    /// Part 3a, the broken variant of the flush after a publication: a
    /// worker's budget check never flushes its caches after a publication,
    /// so a bound method it holds in its interpreter's cache from before is
    /// never entered at a send (the counter of entries stays 0; no fault).
    var jitNoFlushAfterPublication = false
    /// Part 3a, the broken variant of the entry's stepping check: the entry
    /// at a send does not ask whether the Process steps, so a stepped
    /// Process's send enters native code (the stepping test fails: the
    /// step does not stop in the callee's frame).
    var jitEntryIgnoresStepping = false
    /// Part 3a, the broken variant of the entry's in-native check: a
    /// lookup's miss inside native code's slow paths answers the entry's 0
    /// and the entry runs inside a wrapper (`switchToNative` set while
    /// native code runs; the check that fails is the entry's own count of
    /// entries made inside native code).
    var jitEntryInsideNative = false
    /// The broken variant of the compile thread's handed-over record
    /// (docs/modules/jit-report-race.md): the reports read the thread's own
    /// record while it lives, as they did. A data race when the thread
    /// writes; its test holds the thread still, and the check of who uses
    /// the state (`NativePublisherOwner`, a native verifier failure) is what
    /// fails.
    var jitReportReadsOwn = false
}

/// C-convention hooks the shell sets before any worker starts, so no
/// closure built in `@MainActor` context ever runs on a VM thread
/// (AGENTS.md). `context` is passed back to every hook.
@unsafe struct VMHooks: @unchecked Sendable {
    var context: UnsafeMutableRawPointer? = nil
    /// A main-affine Process became ready: schedule a turn. Any thread.
    var wakeMain: (@convention(c) (UnsafeMutableRawPointer?) -> Void)? = nil
    /// A main-affine Process has been runnable longer than the limit given
    /// to `checkStuck`: id, selector, milliseconds. Called once per Process.
    var stuck: (@convention(c) (UnsafeMutableRawPointer?, Int64, UnsafePointer<CChar>, Double) -> Void)? = nil
    /// A shell call (primitive 29) on the main worker: kind, value, answer.
    var shell: (@convention(c) (UnsafeMutableRawPointer?, Int64, Int64) -> Int64)? = nil
    /// Module 8b: an NDJSON event from primitive 140 (one JSON object, no
    /// newline). Any VM thread, inside the VM; must not block for long.
    var event: (@convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UInt8>, Int) -> Void)? = nil
    /// Module 9a: the shell's bridge (an unretained `ShellBridge`, kept
    /// alive by its `ShellVM`): the view host, the event queue and the
    /// handle releases of primitives 150 to 154. nil outside a shell, where
    /// those primitives fail (or answer that there is no shell).
    var host: UnsafeMutableRawPointer? = nil

    init(context: UnsafeMutableRawPointer? = nil,
         wakeMain: (@convention(c) (UnsafeMutableRawPointer?) -> Void)? = nil,
         stuck: (@convention(c) (UnsafeMutableRawPointer?, Int64, UnsafePointer<CChar>, Double) -> Void)? = nil,
         shell: (@convention(c) (UnsafeMutableRawPointer?, Int64, Int64) -> Int64)? = nil) {
        unsafe self.context = context
        unsafe self.wakeMain = unsafe wakeMain
        unsafe self.stuck = unsafe stuck
        unsafe self.shell = unsafe shell
    }
}

/// `VMConfig`'s native part (the native tier's core, part 2), immutable: a
/// change makes a new one, so `VMConfig` stays a value.
final class NativeTierConfig: Sendable {
    let module: NativeModule?
    let units: [NativeModule]
    let bindLate: Bool
    let publisherThread: Bool
    let publishIntervalUs: Int
    let requestOrder: NativeRequestOrder
    let testSwitches: NativeTierTestSwitches
    /// Part 2b: the part's test switches.
    let compileSwitches: NativeCompileTestSwitches
    /// The native tier, compiling in the process, part 2a
    /// (docs/modules/native-tier-compile.md): the owner of code compiled
    /// into memory for this VM (`kajo run --compile`), ended by
    /// `VM.destroy` after the workers were joined. nil for a module file's
    /// code, which stays loaded for the process's life.
    let codeOwner: NativeCodeOwner?
    /// Part 2c: the compile thread's configuration (nil: none).
    let jit: NativeJitConfig?
    /// Inlined sends, part 1a: the dependencies' test switches.
    let depSwitches: NativeDepTestSwitches
    /// Calling C, part 1 (docs/modules/ffi-call.md): what the host hands
    /// the VM for calling C (nil: it calls none).
    let foreign: ForeignConfig?
    /// What a worker keeps across a stop (Workers/KeptWord.swift).
    let keptSwitches: KeptTestSwitches
    /// A primitive's checks and its own stop (Workers/OwnStop.swift).
    let ownStopSwitches: OwnStopTestSwitches
    /// A primitive whose allocation parked starts over (Workers/StartOver.swift).
    let startOverSwitches: StartOverTestSwitches

    init(_ o: NativeTierConfig?, module: NativeModule?? = nil, units: [NativeModule]? = nil, bindLate: Bool? = nil,
         publisherThread: Bool? = nil, publishIntervalUs: Int? = nil, requestOrder: NativeRequestOrder? = nil,
         testSwitches: NativeTierTestSwitches? = nil, codeOwner: NativeCodeOwner?? = nil,
         compileSwitches: NativeCompileTestSwitches? = nil, jit: NativeJitConfig?? = nil,
         depSwitches: NativeDepTestSwitches? = nil, foreign: ForeignConfig?? = nil,
         keptSwitches: KeptTestSwitches? = nil, ownStopSwitches: OwnStopTestSwitches? = nil,
         startOverSwitches: StartOverTestSwitches? = nil) {
        self.module = module ?? o?.module
        self.units = units ?? o?.units ?? []
        self.bindLate = bindLate ?? o?.bindLate ?? false
        self.publisherThread = publisherThread ?? o?.publisherThread ?? true
        self.publishIntervalUs = publishIntervalUs ?? o?.publishIntervalUs ?? 0
        self.requestOrder = requestOrder ?? o?.requestOrder ?? .roundRobin
        self.testSwitches = testSwitches ?? o?.testSwitches ?? NativeTierTestSwitches()
        self.compileSwitches = compileSwitches ?? o?.compileSwitches ?? NativeCompileTestSwitches()
        self.codeOwner = codeOwner ?? o?.codeOwner
        self.jit = jit ?? o?.jit
        self.depSwitches = depSwitches ?? o?.depSwitches ?? NativeDepTestSwitches()
        self.foreign = foreign ?? o?.foreign
        self.keptSwitches = keptSwitches ?? o?.keptSwitches ?? KeptTestSwitches()
        self.ownStopSwitches = ownStopSwitches ?? o?.ownStopSwitches ?? OwnStopTestSwitches()
        self.startOverSwitches = startOverSwitches ?? o?.startOverSwitches ?? StartOverTestSwitches()
    }
}
