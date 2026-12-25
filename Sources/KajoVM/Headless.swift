import Foundation

/// The VM's public surface for headless runs (`kajo run`): load kasm files
/// into a fresh image and send `run:of:` to nil, as the experiments' bench
/// drivers did. Everything behind it is internal.
public enum Headless {
    public struct Options: Sendable {
        /// Heap reservation; the object memory commits what it touches.
        public var heapMiB = 1024
        public var entries = 1 << 24
        /// `KAJO_STRESS` syntax: `every`, `oneblock`, `tiny`, `all`.
        public var stress = ""
        /// The verifiers (`VerificationLevel`): nil is the build's level,
        /// `all` in a checked (debug) build and `off` in a release build, as
        /// docs/VERIFICATION.md layer 1 says; `--verify` is `all`,
        /// `--no-verify` the build's level without the heap verifiers
        /// (`VerificationLevel.withoutHeap`), `--verify-level` names one.
        /// The third review's small fixes, item 1: `configs` wrote false
        /// over the checked build's default; part 2, item 6: one level.
        public var verify: VerificationLevel? = nil
        /// The level these options run at: what the run line and `kajo
        /// test` print (`verify=off|stops|all`).
        public var level: VerificationLevel { verify ?? .build }
        /// Background workers; one Process per worker runs `run: i of: n`.
        public var workers = 1
        public var stackWords = 1 << 16
        /// Module 3's stress flags: `preempt`, `stop`.
        public var vmStress = ""
        /// 0: no background time slice (kernel cost isolation).
        public var sliceMs = 5.0
        /// Module 4: nursery per worker in KiB (0: none, every object old),
        /// one survivor half in KiB (0: an eighth), the age N.
        public var nurseryKB = 4096
        public var survivorKB = 0
        public var age = 2
        /// Module 4's stress flags: `tinynursery`, `promoteall`, `scavenge`.
        public var nurseryStress = ""
        /// Module 5: `cm` (concurrent marking, the default with a nursery)
        /// or `stw` (module 1's full collections only: the oracle).
        public var gc = "cm"
        /// Module 5's stress flags: `cycle`, `alwayson`, `neverapply`.
        public var markingStress = ""
        /// Cycle trigger: occupancy floor (fraction of the soft limit) and
        /// the predictor's safety factor (0: off).
        public var floor = 0.6
        public var safetyFactor = 2.0
        /// The marker is raised to user-initiated below this headroom (0:
        /// always utility, above 1: always user-initiated).
        public var escalateBelow = 0.25
        /// The sweep stop (docs/modules/sweep-stop.md): the words a sweep
        /// stop may sweep (nil: `MarkingConfig`'s; -1: unbounded, the
        /// large-bytes follow-up's stop) and the entry-rate rule (part 3).
        public var sweepStopWords: Int? = nil
        public var entryRateRule = true
        /// Allocation stalls, part 5 (a test switch): the marker's
        /// concurrent work this many times slower (1: off).
        public var markerSlowdown = 1
        /// Allocation stalls, part 4: relocation in a cycle a stall waits
        /// on (0 as always, 1 to-space from the reserve, 2 none).
        public var stallRelocation = 1
        /// Allocation stalls: background workers never stall (`noStalls`;
        /// the A/B and the before rows).
        public var stalls = true
        /// Module 6: concurrent relocation (`on`, `off`), its stress flags
        /// (`everyblock`, `everycycle`), the sparse-block threshold and the
        /// to-space cap (fractions).
        public var relocation = "on"
        public var relocationStress = ""
        public var relocationThreshold = 0.5
        public var relocationCap = 0.5
        /// Sample old space in use every this many ms (0: never); the
        /// samples are in the report (`oldSamples`).
        public var sampleMs = 0
        /// Module 7: how nurseries are collected (`stw`, the oracle, or
        /// `offload`, the policy) and its stress flags (`everyhalf`,
        /// `everypoll`).
        public var young = "offload"
        public var youngStress = ""
        /// Module 7's headless scenarios: for this many ms (0: none; -1:
        /// while the background Processes run) the
        /// calling thread acts as the shell's main thread, one frame every
        /// `frameMs`: a main-affine `nil mainTick: mainAlloc work: mainWork`
        /// (mainload.kasm) run in turns of at most a frame.
        public var mainMs = 0
        public var mainAlloc = 0
        public var mainWork = 0
        public var frameMs = 1000.0 / 120.0
        /// Records each collector log keeps (`VMConfig.logCapacity`): the
        /// default holds every record of a measurement run; an app that
        /// runs for days takes `appLogCapacity` (the shells' demo and
        /// developer modes; `logs=` overrides).
        public var logCapacity = 1 << 16
        public static let appLogCapacity = 4096
        /// Module 8b: where the kernel's events go (NDJSON objects, on the
        /// emitting VM thread); nil drops them.
        public var events: (@Sendable ([UInt8]) -> Void)? = nil
        /// Module 8c: save the image with every Process in it at this slow
        /// poll of the run (0: never), to `snapshotTo`.
        public var snapshotAt = 0
        public var snapshotTo: String? = nil
        /// Where an image may be saved (docs/modules/image-save-path.md): the
        /// host's saver for a name a program gives `Smalltalk snapshot:`
        /// (nil: the host gives no place, and a name is refused), and how
        /// many `snapshot: nil` images the VM keeps for its host (nil: 8 for
        /// `run` and `test`, 0 for a `ShellVM`, which drops them unless its
        /// host takes them).
        public var saves: ImageSaver? = nil
        public var keepSavedImages: Int? = nil
        /// Module 8e: the directory Smalltalk's file primitives may read
        /// and write under (`--sources`); nil, they fail.
        public var sourcesDirectory: String? = nil
        /// The development answers (docs/modules/development-answers.md):
        /// whether an unhandled error in a development image stops its
        /// Process for a debugger that can still come (primitive 165,
        /// `Debugger hostStopsErrors`), or is reported and ends it. Only a
        /// `ShellVM` reads it, set by its host before the image resumes:
        /// hosts that serve the development protocol, or will (a
        /// development app, the shells' developer modes, `kajo run
        /// --protocol`). False, the batch hosts' answer, is the default;
        /// `kajo run`, `kajo test` and the image build have no shell and
        /// always answer false.
        public var stopsForDebugger = false
        /// AOT 1: the compiled module to bind (`kajo run --native`).
        public var native: NativeModule? = nil
        /// The native tier's core, part 2: more units (`--native` given
        /// again), and their groups bound one at a time while workers run
        /// (`--bind-late`), `bindLateUs` microseconds apart (`--bind-late-us`).
        public var nativeUnits: [NativeModule] = []
        public var bindLate = false
        public var bindLateUs = 0
        /// The native tier, compiling in the process, part 2a
        /// (docs/modules/native-tier-compile.md): the owner of code compiled
        /// into memory before the start (`kajo run --compile`), whose module
        /// is `native`; the VM ends it at its end. And the compile's fields
        /// for the run line and the native event (`compile=` and the rest),
        /// there whether or not anything was compiled.
        public var nativeCode: NativeCodeOwner? = nil
        public var nativeCompileReport: [(name: String, value: String)] = []
        /// A strict timer for a Delay (docs/modules/strict-delay-timer.md):
        /// `now`, `strict` or `percent` (`--delay-timer`, the shells'
        /// `delaytimer=`), the name of a `DelayTimerForm`.
        public var delayTimer = "now"
        /// The native tier, compiling in the process, part 2b: the native
        /// tier's test switches, for the tests that run an image through
        /// `test` (the forcing test of a request held in the queue). No
        /// option of `kajo` sets them.
        var nativeSwitches = NativeCompileTestSwitches()
        /// Serving under the JIT (docs/modules/jit-serving.md): the native
        /// tier's core switches (`nativeDeathKeepsLine` and the rest), for
        /// the tests of a serving target under the JIT. No option of `kajo`
        /// sets them.
        var nativeTierSwitches = NativeTierTestSwitches()
        /// Stage 0 (docs/modules/kernel-primitives.md): the object memory's
        /// test switches, for the tests that run an image through `test` with
        /// a rule off. No option of `kajo` sets them.
        var objectSwitches = TestSwitches()
        /// Calling C, part 1 (docs/modules/ffi-call.md): the engine and the
        /// permission a host hands the VM; nil: the VM calls no C.
        public var foreign: ForeignConfig? = nil
        /// The native tier, compiling in the process, part 2c: the compile
        /// thread (`kajo run|test --jit all|product`); `native` is then its
        /// trampoline unit (a batch of no method compiled before the start)
        /// or a module file bound at start beside it.
        package var jit: NativeJitConfig? = nil
        /// The hot JIT's set-up, step 1 (docs/modules/jit-setup.md): the
        /// second half of a JIT's set-up, which the host runs on its own
        /// loaded image after the load and before the VM is made
        /// (`ShellVM.init`, `run`, `test`): unit 0 from the image's nil, true
        /// and false, and the compile thread's configuration. Nil when no
        /// JIT was asked for, or when the set-up was given whole (`jit`).
        package var jitAfterLoad: NativeAfterLoad? = nil

        /// What runs a program with these options (step 3 of
        /// docs/modules/loop-pin-hot-default.md; since serving under the JIT
        /// also a serving target's `engine`): `jit-<mode>` under a compile
        /// thread, `compiled` (`--compile`), `module` (`--native`), else
        /// `interpreter`.
        public var engine: String {
            if let jit { return "jit-\(jit.mode)" }
            // A second half still to run (or run by a host on its own copy
            // of these options) is the JIT's until it refused.
            if let a = jitAfterLoad, !a.refused { return "jit-\(a.mode)" }
            if nativeCode != nil { return "compiled" }
            if native != nil { return "module" }
            return "interpreter"
        }

        public init() {}
    }

    public struct Outcome: Sendable {
        /// The SmallInteger `run:of:` answered, or the failure.
        public let checksum: Result<Int64, Failure>
        /// Wall time of the run, load excluded.
        public let milliseconds: Double
        /// Interpreter, object memory and scheduler counters, in a stable order.
        public let counters: [(name: String, value: UInt64)]
        /// Per-worker QoS, stop percentiles with the slowest participant.
        public let report: [(name: String, value: String)]
    }

    public enum Failure: Error, CustomStringConvertible, Sendable {
        case load(String)
        case vm(VMError)
        case notAnInteger(String)
        case unsupported(String)

        public var description: String {
            switch self {
            case .load(let s): "load error: \(s)"
            case .vm(let e): "error: \(e)"
            case .notAnInteger(let s): "run:of: answered \(s), not a SmallInteger"
            case .unsupported(let s): s
            }
        }
    }

    /// Load `files` (path, text) in order and run `nil run: 0 of: workers`.
    public static func run(_ files: [(path: String, text: String)], options: Options = Options()) -> Outcome {
        func failed(_ f: Failure) -> Outcome { Outcome(checksum: .failure(f), milliseconds: 0, counters: [], report: []) }
        let vc: VMConfig, config: ObjectMemoryConfig
        switch configs(options) {
        case .success(let c): (vc, config) = c
        case .failure(let f): return failed(f)
        }
        let image: Image
        do {
            image = try Image(memory: ObjectMemory(config))
        } catch let e as LoadError {
            return failed(.load("\(e)"))
        } catch {
            return failed(.load("\(error)"))
        }
        defer { image.destroy() }
        do {
            try image.load(files.map { (file: $0.path, text: $0.text) })
        } catch {
            return failed(.load("\(error)"))
        }
        ImageLoadTally.load()
        return run(image, vc, options)
    }

    /// Module 8b: load an image and run its entry point the same way: the
    /// object the image names (special object 7, `Smalltalk` in the kernel)
    /// is sent `setup: workers`, then `run: i of: workers` on each worker.
    public static func run(image bytes: [UInt8], options: Options = Options()) -> Outcome {
        func failed(_ f: Failure) -> Outcome { Outcome(checksum: .failure(f), milliseconds: 0, counters: [], report: []) }
        let vc: VMConfig, config: ObjectMemoryConfig
        switch configs(options) {
        case .success(let c): (vc, config) = c
        case .failure(let f): return failed(f)
        }
        let image: Image
        do { image = try Image.load(image: bytes, config: config) } catch { return failed(.load("\(error)")) }
        defer { image.destroy() }
        ImageLoadTally.load()
        let o = run(image, vc, options)
        // Module 8d: the loader's report of the image's kind.
        return Outcome(checksum: o.checksum, milliseconds: o.milliseconds, counters: o.counters,
                       report: o.report + [("image", image.isRelease ? "release" : "development")])
    }

    /// Module 8d: whether an image's header marks it a release image (nil
    /// when the bytes are not an image of this version). The loader reads
    /// the same word; nothing in Smalltalk can change it.
    public static func isReleaseImage(_ bytes: [UInt8]) -> Bool? {
        guard isImage(bytes), bytes.count >= 8 * ImageFile.headerWords else { return nil }
        func word(_ i: Int) -> UInt64 { (0..<8).reduce(UInt64(0)) { $0 | UInt64(bytes[8 * i + $1]) << (8 * UInt64($1)) } }
        guard word(1) == ImageFile.version else { return nil }
        return word(5) & ImageFile.releaseFlag != 0
    }

    /// Module 8d: `kajo seal`. Load the image (all of the loader's checks),
    /// mark it a release image and save it: Smalltalk can no longer make,
    /// install or remove methods in it. Nothing clears the mark; a release
    /// image is rebuilt from its sources, not unsealed.
    public static func seal(image bytes: [UInt8], options: Options = Options()) -> Result<[UInt8], Failure> {
        let config: ObjectMemoryConfig
        switch configs(options) {
        case .success(let c): config = c.1
        case .failure(let f): return .failure(f)
        }
        let image: Image
        do { image = try Image.load(image: bytes, config: config) } catch { return .failure(.load("\(error)")) }
        defer { image.destroy() }
        image.seal()
        do { return .success(try image.saveImage()) } catch { return .failure(.load("\(error)")) }
    }

    /// Module 8b: `kajo test`. Load an image, send its entry point `test:`
    /// with the arguments (Strings), and hand every event the kernel emits
    /// (NDJSON objects, primitive 140) to `events` as it happens, on the
    /// emitting VM thread; then one `gc` event per collection pause, stamped
    /// with when it began, and a `gc` summary. Answers what `test:`
    /// answered (the number of failed and errored tests).
    public static func test(image bytes: [UInt8], arguments: [String], options: Options = Options(),
                            events: @escaping @Sendable ([UInt8]) -> Void) -> Result<Int64, Failure> {
        let vc: VMConfig, config: ObjectMemoryConfig
        switch configs(options) {
        case .success(let c): (vc, config) = c
        case .failure(let f): return .failure(f)
        }
        let image: Image
        do { image = try Image.load(image: bytes, config: config) } catch { return .failure(.load("\(error)")) }
        defer { image.destroy() }
        ImageLoadTally.load()
        guard image.entryPoint != image.nilObject else { return .failure(.unsupported("the image names no entry point")) }
        // Module 8c (provisional, the owner's question 2): a test run starts
        // from the entry point alone.
        guard !image.hasSavedProcesses else {
            return .failure(.unsupported("the image holds saved Processes; kajo test needs an image without (kajo run resumes them)"))
        }
        var made = vc, options = options
        if let f = afterLoad(image, &options, &made) { return .failure(f) }
        let sink = EventSink(events)
        let vm = VM(image: image, config: made)
        vm.setImageHost(saver: options.saves, keep: options.keepSavedImages)
        var hooks = unsafe vm.hooks
        unsafe hooks.context = Unmanaged.passUnretained(sink).toOpaque()
        unsafe hooks.event = eventHook
        unsafe vm.hooks = hooks
        defer {
            vm.shutdown()
            vm.destroy()
            withExtendedLifetime(sink) {}
        }
        vm.start()
        let args = vm.newStringArray(arguments)
        guard let p = vm.spawn(receiver: image.entryPoint, selector: "test:", arguments: [args]) else {
            return .failure(.unsupported("the entry point does not understand test:"))
        }
        vm.waitUntilTerminated(p)
        let error = vm.error(of: p)
        let answer = vm.result(of: p)
        // Gate reliability: rounds of termination with a quiet bound, not
        // one snapshot and an untimed wait (docs/modules/gate-reliability.md).
        vm.endAllProcesses("kajo test")
        // gc events: the pauses, stamped with their start on the wall clock.
        let offsetNs = Int64(Clock.wallNs()) - Int64(nanoseconds())
        var scavenges = 0, full = 0, other = 0
        for st in vm.stops where st.kind != .other {
            switch st.kind {
            case .scavenge: scavenges += 1
            case .full: full += 1
            default: other += 1
            }
            let ts = (Int64(st.atNs) + offsetNs) / 1000
            events(Array("{\"v\":1,\"kind\":\"gc\",\"ts\":\(ts),\"collection\":\"\(st.kind)\",\"pauseUs\":\(st.pauseNs / 1000),\"ttspUs\":\(st.timeToSafepointNs / 1000),\"slowestWorker\":\(st.slowest)\(st.words > 0 ? ",\"words\":\(st.words)" : "")}".utf8))
        }
        // AOT 1: the native engine's summary, when a module was given (the
        // native tier's core, part 2: after the publisher thread ended).
        vm.endNativePublication()
        let nr = nativeRunReport(vm) + options.nativeCompileReport.map { ($0.name, $0.value) }
        if !nr.isEmpty {
            events(Array(("{\"v\":1,\"kind\":\"native\"," + nr.map { "\"\($0.0)\":\"\($0.1)\"" }.joined(separator: ",") + "}").utf8))
        }
        let c = image.om.counters
        let ts = Clock.wallNs() / 1000
        events(Array("{\"v\":1,\"kind\":\"gc\",\"ts\":\(ts),\"collection\":\"summary\",\"pauses\":\(scavenges + full + other),\"scavenges\":\(scavenges),\"full\":\(full),\"collections\":\(c.collections),\"allocations\":\(c.allocations),\"verify\":\"\(options.level.name)\",\"verifies\":\(c.verifierRuns),\"weakOnlyCopies\":\(vm.youngCounters.weakOnlyCopies),\"ycPromoted\":\(vm.youngCounters.promotedObjects),\(delayLatenessJSON(vm.delayLateness, form: vm.life.timerForm)),\(foreignJSON(vm))}".utf8))
        if let error { return .failure(.vm(error)) }
        guard answer.isSmallInteger else { return .failure(.notAnInteger("\(answer)")) }
        return .success(answer.smallIntegerValue)
    }

    /// Whether these bytes start like an image file.
    public static func isImage(_ bytes: [UInt8]) -> Bool {
        bytes.count >= 8 && (0..<8).reduce(UInt64(0)) { $0 | UInt64(bytes[$1]) << (8 * UInt64($1)) } == ImageFile.magic
    }

    /// The hot JIT's set-up, step 1 (docs/modules/jit-setup.md): after a
    /// host's own load of `image` and before its VM is made, on the thread
    /// that makes it, the second half of a JIT's set-up (`jitAfterLoad`),
    /// then the VM's configuration again from the options it left. A
    /// refusal of the second half leaves the options interpreted and is
    /// not a failure; a configuration the VM refuses is.
    static func afterLoad(_ image: Image, _ options: inout Options, _ vc: inout VMConfig) -> Failure? {
        guard let a = options.jitAfterLoad else { return nil }
        guard a.run(image, &options) else { return nil }
        switch configs(options) {
        case .success(let c):
            // The one reference the native tier's settings live behind.
            vc.nativeTier = c.0.nativeTier
            return nil
        case .failure(let f): return f
        }
    }

    static func configs(_ options: Options) -> Result<(VMConfig, ObjectMemoryConfig), Failure> {
        if options.workers < 1 || options.workers > 255 { return .failure(.unsupported("--workers: 1 to 255")) }
        var vc = VMConfig()
        vc.backgroundWorkers = options.workers
        vc.stackWords = options.stackWords
        vc.stress = VMStress(parsing: options.vmStress)
        vc.sliceNs = UInt64(options.sliceMs * 1e6)
        vc.nursery.bytes = options.nurseryKB << 10
        vc.nursery.survivorBytes = options.survivorKB << 10
        vc.nursery.age = options.age
        vc.nursery.stress = NurseryStress(parsing: options.nurseryStress)
        guard options.gc == "cm" || options.gc == "stw" else { return .failure(.unsupported("--gc: cm or stw")) }
        vc.marking.enabled = options.gc == "cm"
        vc.marking.stress = MarkingStress(parsing: options.markingStress)
        vc.marking.floor = options.floor
        vc.marking.safetyFactor = options.safetyFactor
        vc.marking.escalateBelow = options.escalateBelow
        if let w = options.sweepStopWords {
            if w < 0 { vc.marking.testSwitches.sweepStopUnbounded = true } else { vc.marking.sweepStopWords = w }
        }
        vc.marking.testSwitches.noEntryRateRule = !options.entryRateRule
        vc.marking.testSwitches.markerSlowdown = Swift.max(1, options.markerSlowdown)
        vc.marking.testSwitches.stallRelocation = options.stallRelocation
        vc.marking.testSwitches.noStalls = !options.stalls
        guard options.relocation == "on" || options.relocation == "off" else { return .failure(.unsupported("--reloc: on or off")) }
        vc.relocation.enabled = options.relocation == "on"
        vc.relocation.stress = RelocationStress(parsing: options.relocationStress)
        vc.relocation.threshold = options.relocationThreshold
        vc.relocation.cap = options.relocationCap
        guard let mode = YoungMode(name: options.young) else { return .failure(.unsupported(YoungMode.refusal(options.young))) }
        vc.young.mode = mode
        vc.young.stress = YoungStress(parsing: options.youngStress)
        vc.sourcesDirectory = options.sourcesDirectory
        vc.native = options.native
        vc.nativeUnits = options.nativeUnits
        vc.nativeBindLate = options.bindLate
        vc.nativePublishIntervalUs = options.bindLateUs
        vc.nativeCodeOwner = options.nativeCode
        if options.native != nil {
            vc.nativeCompileSwitches = options.nativeSwitches
            vc.nativeTestSwitches = options.nativeTierSwitches
        }
        if options.bindLate && options.native == nil { return .failure(.unsupported("--bind-late: needs --native")) }
        if options.jit != nil && (options.native == nil || options.bindLate) {
            return .failure(.unsupported("--jit: needs its trampoline unit, and binds no module late"))
        }
        vc.nativeJit = options.jit
        // Calling C, part 1 (docs/modules/ffi-call.md): what the host hands.
        vc.foreign = options.foreign
        guard let form = DelayTimerForm(name: options.delayTimer) else { return .failure(.unsupported(DelayTimerForm.refusal(options.delayTimer))) }
        vc.delayTimer = form
        guard options.logCapacity >= 1 else { return .failure(.unsupported("log capacity: at least 1")) }
        vc.logCapacity = options.logCapacity

        // Calling C, part 3, part 4: the spare workers have nurseries too.
        if let problem = vc.nursery.validate(workers: vc.workerSlots) { return .failure(.unsupported("nursery: \(problem)")) }
        var config = ObjectMemoryConfig()
        config.heapBytes = options.heapMiB << 20
        config.reserveBytes = vc.nursery.reserveBytes(workers: vc.workerSlots)
        config.nurseryRegionBytes = vc.nursery.regionBytes(workers: vc.workerSlots)
        config.entryCapacity = options.entries
        config.stress = StressFlags(parsing: options.stress)
        config.testSwitches = options.objectSwitches
        options.level.apply(&vc, &config)
        config.onVerifyFailure = .trap
        return .success((vc, config))
    }

    private static func run(_ image: Image, _ vc: VMConfig, _ options: Options) -> Outcome {
        func failed(_ f: Failure) -> Outcome { Outcome(checksum: .failure(f), milliseconds: 0, counters: [], report: []) }
        var vc = vc, options = options
        if let f = afterLoad(image, &options, &vc) { return failed(f) }
        vc.snapshotAtPoll = options.snapshotAt
        if image.hasSavedProcesses { return resume(image, vc, options) }
        let vm = VM(image: image, config: vc)
        vm.setImageHost(saver: options.saves, keep: options.keepSavedImages)
        let sink = options.events.map { EventSink($0) }
        if let sink {
            var hooks = unsafe vm.hooks
            unsafe hooks.context = Unmanaged.passUnretained(sink).toOpaque()
            unsafe hooks.event = eventHook
            unsafe vm.hooks = hooks
        }
        defer { withExtendedLifetime(sink) {} }
        defer {
            vm.shutdown()
            vm.destroy()
        }
        vm.start()
        let n = options.workers
        // A kernel's shared state (`nil setup: workers`, when it has one).
        // An image built from the kernel names its entry point; kasm runs
        // start at nil.
        let entry = image.entryPoint == image.nilObject ? image.nilObject : image.entryPoint
        if let s = vm.spawn(receiver: entry, selector: "setup:", arguments: [Oop(smallInteger: Int64(n))]) {
            vm.waitUntilOnlyFinalizationWaits()
            vm.release(s)
        }
        let counts0 = vm.workerInstructionsAndCycles()
        let start = Clock.uptimeNs()
        var processes: [Oop] = []
        for i in 0..<n {
            guard let p = vm.spawn(receiver: entry, selector: "run:of:",
                                   arguments: [Oop(smallInteger: Int64(i)), Oop(smallInteger: Int64(n))]) else {
                return failed(.unsupported("no method UndefinedObject>>run:of:"))
            }
            processes.append(p)
        }
        var samples: [(ms: Double, mb: Double)] = []
        var main: MainLoad? = nil
        if options.mainMs != 0 {
            main = mainLoad(vm, image, options, workers: processes)
            if main == nil { return failed(.unsupported("--main-ms needs mainload.kasm (UndefinedObject>>mainTick:work:)")) }
        }
        if options.sampleMs > 0 {
            while vm.liveProcessCount > 1 || (vm.liveProcessCount == 1 && !vm.onlyFinalizationWaits) {
                Sleep.microseconds(UInt32(options.sampleMs * 1000))
                let t = Double(Clock.uptimeNs() - start) / 1e6
                samples.append((t, Double(vm.inspect { $0.blocksInUse } * BlockHeap.blockBytes) / 1e6))
            }
        }
        // Calling C's follow-up (item 4): the run ends when its Processes
        // have, the finalization Process waiting on its Semaphore aside.
        vm.waitUntilOnlyFinalizationWaits()
        let ms = Double(Clock.uptimeNs() - start) / 1e6
        let counts1 = vm.workerInstructionsAndCycles()
        if vm.liveProcessCount > 0 { vm.endAllProcesses("the run") }
        vm.shutdown()
        if let path = options.snapshotTo {
            guard let b = vm.takeSavedImages().first else { return failed(.unsupported("--snapshot-at \(options.snapshotAt): the run ended first")) }
            guard FileManager.default.createFile(atPath: path, contents: Data(b)) else { return failed(.unsupported("cannot write \(path)")) }
        }
        var sum: Int64 = 0
        var checksum: Result<Int64, Failure> = .success(0)
        for p in processes {
            if let e = vm.error(of: p) { checksum = .failure(.vm(e)); break }
            let v = vm.result(of: p)
            guard v.isSmallInteger else { checksum = .failure(.notAnInteger("\(v)")); break }
            sum = sum &+ v.smallIntegerValue
            checksum = .success(sum)
        }
        let c = vm.interpreterCounters, m = image.om.counters, v = vm.counters
        let stops = vm.stops
        let pauses = stops.map(\.pauseNs).sorted()
        func pct(_ q: Double) -> String {
            unsafe pauses.isEmpty ? "-" : String(format: "%.3f", Double(pauses[min(pauses.count - 1, Int(Double(pauses.count) * q))]) / 1e6)
        }
        let worst = stops.max { $0.pauseNs < $1.pauseNs }
        let qos = (1...n).map { "\(vm.workerQoS($0).rawValue)" }.joined(separator: ",")
        var report: [(String, String)] = [
            // The third review's small fixes, item 1: what the run checked.
            ("verify", options.level.name),
            ("qos", qos), ("stops", "\(stops.count)"), ("pauseP50ms", pct(0.5)), ("pauseP99ms", pct(0.99)),
            ("pauseMaxMs", pauses.last.map { unsafe String(format: "%.3f", Double($0) / 1e6) } ?? "-"),
            ("slowestParticipant", worst.map { "\($0.slowest)" } ?? "-"),
            // Interpreter speed: the workers' own instructions and cycles
            // over the timed run (per send and per bytecode in the bench).
            ("workerCountersOk", counts0.ok && counts1.ok ? "1" : "0"),
            ("workerInstructions", "\(counts1.instructions &- counts0.instructions)"),
            ("workerCycles", "\(counts1.cycles &- counts0.cycles)"),
        ]
        // Symbol interning without a stop: the intern lock's counters.
        let ic = vm.internCounters
        report += [
            ("internInserted", "\(ic.inserted)"), ("internMadeForNothing", "\(ic.madeForNothing)"),
            ("internBucketFilled", "\(ic.bucketFilled)"), ("internFoundUnderLock", "\(ic.foundUnderLock)"),
            ("internSlowAllocations", "\(ic.slowAllocations)"), ("internGrowths", "\(ic.growths)"),
            ("internGrowthRetries", "\(ic.growthRetries)"), ("internHolds", "\(ic.holds)"),
            ("internHoldMeanUs", ic.holds == 0 ? "-" : unsafe String(format: "%.3f", Double(ic.holdNs) / Double(ic.holds) / 1e3)),
            ("internHoldMaxUs", unsafe String(format: "%.3f", Double(ic.longestHoldNs) / 1e3)),
            ("symbolVerifies", "\(ic.verifies)"), ("symbolVerifyMs", unsafe String(format: "%.3f", Double(ic.verifyNs) / 1e6)),
        ]
        // The known faults, part 1: how late the Delays' timers fired.
        report += delayLatenessFields(vm.delayLateness, form: vm.life.timerForm)
        report += nurseryReport(vm, stops: stops, ms: ms)
        report += markingReport(vm, stops: stops)
        report += relocationReport(vm)
        report += youngReport(vm, ms: ms)
        report += nativeRunReport(vm)
        report += options.nativeCompileReport.map { ($0.name, $0.value) }
        if let main { report += main.report() }
        if !samples.isEmpty {
            report.append(("oldSamples", samples.map { unsafe String(format: "%.0f:%.1f", $0.ms, $0.mb) }.joined(separator: ",")))
        }
        return Outcome(checksum: checksum, milliseconds: ms, counters: [
            ("sends", c.sends), ("cacheMisses", c.cacheMisses), ("cacheFlushes", c.cacheFlushes),
            ("primitiveCalls", c.primitiveCalls), ("primitiveFailures", c.primitiveFailures),
            ("specialSendFallbacks", c.specialSendFallbacks), ("errors", c.errors),
            ("safepointPolls", c.safepointPolls), ("symbolsInterned", c.symbolsInterned), ("collectionsTriggered", c.collectionsTriggered),
            ("collections", m.collections), ("compactions", m.compactions), ("allocations", m.allocations),
            ("allocatedBytes", m.allocatedBytes), ("weakSlotsNiled", m.weakSlotsNiled), ("ephemeronsQueued", m.ephemeronsQueued),
            ("verifies", m.verifierRuns),
            // Where an image may be saved: saves made, written, refused, dropped.
            ("snapshots", v[.snapshots]), ("savesWritten", v[.savesWritten]), ("savesRefused", v[.savesRefused]),
            ("savesDropped", v[.savesDropped]),
            // Calling C, part 1: C functions called, and calls refused for a value.
            ("foreignCalls", v[.foreignCalls]), ("foreignRefused", v[.foreignRefused]),
            ("foreignDirect", v[.foreignDirect]), ("foreignCopied", v[.foreignCopied]), ("foreignFindings", v[.foreignFindings]),
            // Calling C, part 4c: spans passed, calls of bindings marked <errno>.
            ("foreignSpans", v[.foreignSpans]), ("foreignErrnoCalls", v[.foreignErrnoCalls]),
            // Calling C, part 3: the door, the held bodies, the spares and the watcher.
            ("foreignDoorWaits", v[.foreignDoorWaits]), ("foreignDoorWaitNs", v[.foreignDoorWaitNs]),
            ("foreignHeldRefused", v[.foreignHeldRefused]), ("sparesStarted", v[.sparesStarted]),
            ("sparesExhausted", v[.sparesExhausted]), ("watcherWakes", v[.watcherWakes]), ("watcherLooks", v[.watcherLooks]),
            ("overCapLeaves", v[.overCapLeaves]),
            // Calling C, part 4a: the fast way's calls that met the flag set.
            ("foreignAwaySlow", v[.foreignAwaySlow]), ("foreignDoorSlow", v[.foreignDoorSlow]),
            // Calling C, part 4b, step 5: what the watcher saw at a call seen twice.
            ("watcherTwice", v[.watcherTwice]), ("watcherTwiceInStop", v[.watcherTwiceInStop]),
            ("watcherTwiceBack", v[.watcherTwiceBack]), ("watcherActs", v[.watcherActs]),
            ("watcherLooksInStop", v[.watcherLooksInStop]),
            // Calling C, part 4e: looks that gave waited work a runner.
            ("watcherWaited", v[.watcherWaited]),
            // The third review's small fixes, part 2, item 2.
            ("specialSendTier", c.specialSendTier), ("smallFloatAnswers", vm.floatPathCounters.smallFloatAnswers),
            ("largeArithCalls", vm.floatPathCounters.largeArithCalls), ("floatsBoxed", c.floatsBoxed),
            // The size part, step 0: the lowering's inline SmallFloat path.
            ("nativeFloatAnswers", vm.floatPathCounters.nativeFloatAnswers),
        ] + v.named.filter { ["slices", "preemptions", "stops", "schedLocks", "schedContended", "schedWaitNs",
                              "parkNs", "enterWaitNs", "stopNs", "timeToSafepointNs", "processErrors",
                              "stopperQoSRaises", "internStops", "internStopNs", "internTtspNs", "internContended", "internWaitNs",
                              "symbolVerifierFailures", "youngOnMainFailures"].contains($0.name) },
        report: report)
    }
}

extension Headless {
    /// The known faults, part 1 (docs/modules/known-faults.md): the Delay
    /// lateness counter's run-line fields.
    /// Since the strict timer (docs/modules/strict-delay-timer.md) the
    /// first field is the form the Delays' timers were armed in.
    /// Calling C (parts 1 and 2): the calls' counters in the gc summary
    /// event, which `kajo test` prints.
    static func foreignJSON(_ vm: VM) -> String {
        let v = vm.counters
        return "\"foreignCalls\":\(v[.foreignCalls]),\"foreignRefused\":\(v[.foreignRefused]),\"foreignDirect\":\(v[.foreignDirect]),"
            + "\"foreignCopied\":\(v[.foreignCopied]),\"foreignFindings\":\(v[.foreignFindings]),"
            + "\"foreignSpans\":\(v[.foreignSpans]),\"foreignErrnoCalls\":\(v[.foreignErrnoCalls]),\"foreignChecking\":\(vm.life.foreign.config?.checking == true)"
    }

    static func delayLatenessFields(_ d: DelayLateness, form: DelayTimerForm) -> [(String, String)] {
        [("delayTimer", form.name), ("delaysFired", "\(d.fired)"),
         ("delayLateMeanMs", d.fired == 0 ? "-" : unsafe String(format: "%.3f", d.meanMs)),
         ("delayLateMaxMs", unsafe String(format: "%.3f", d.maxMs)),
         ("delaysLate10ms", "\(d.late10ms)"), ("delaysLate100ms", "\(d.late100ms)")]
    }

    /// The same in the gc summary event (`kajo test`'s line, the kernel
    /// test parts' line): the maximum in microseconds.
    static func delayLatenessJSON(_ d: DelayLateness, form: DelayTimerForm) -> String {
        "\"delayTimer\":\"\(form.name)\",\"delaysFired\":\(d.fired),\"delayLateSumUs\":\(d.sumNs / 1000),\"delayLateMaxUs\":\(d.maxNs / 1000),"
            + "\"delaysLate10ms\":\(d.late10ms),\"delaysLate100ms\":\(d.late100ms)"
    }
}

extension Headless {
    /// AOT 1: the native engine's run-line fields (none without a module):
    /// the bind's counts, the generator's, the switches and native sends.
    static func nativeRunReport(_ vm: VM) -> [(String, String)] {
        guard let r = vm.nativeReport, let module = vm.config.native else { return [] }
        var out: [(String, String)] = [
            ("nativeRefused", r.refused.map { $0.replacingOccurrences(of: " ", with: "_") } ?? "-"),
            ("nativeMethods", "\(r.methods)"), ("nativeBound", "\(vm.nativeBoundCount)"), ("nativeGroups", "\(r.groupsUsed)"),
            ("nativeUnboundNoMatch", "\(r.unboundNoMatch)"), ("nativeUnboundUnreadable", "\(r.unboundUnreadable)"),
            ("nativeGenerated", "\(([module] + vm.config.nativeUnits).reduce(0) { $0 + $1.methodsGenerated })"),
            ("nativeDeclined", "\(([module] + vm.config.nativeUnits).reduce(0) { $0 + $1.methodsDeclined })"),
            ("nativeBindMs", unsafe String(format: "%.3f", Double(r.bindNs) / 1e6)),
        ]
        let c = vm.nativeCounters
        out += c.named.map { ($0.name, "\($0.value)") }
        out.append(("vmSends", "\(vm.interpreterCounters.sends &- c.nativeSends)"))
        // The iPhone's speed on `walk`, part 2: the primitive helper.
        let g = vm.goOnCounters
        out += [("nativePrimCalls", "\(g.primCalls)"), ("nativePrimGoOn", "\(g.primGoOn)"),
                ("nativeSendSlowPrims", "\(g.sendSlowPrims)"), ("nativeSendSlowGoOn", "\(g.sendSlowGoOn)"),
                ("nativePrimAfterStop", "\(g.primAfterStop)"), ("nativePrimOther", "\(g.primOther)")]
        // The native tier's core, part 2: units and late binding.
        let v = vm.counters
        out += [("nativeUnits", "\(vm.nativeUnitCount)"), ("nativeBindLate", vm.config.nativeBindLate ? "1" : "0"),
                ("nativeRequests", "\(r.requests)"),
                ("nativeUnitsRegistered", "\(v[.nativeUnitsRegistered])"), ("nativeGroupsPublished", "\(v[.nativeGroupsPublished])"),
                ("nativeRequestsDropped", "\(v[.nativeRequestsDropped])"), ("nativeHashCompared", "\(v[.nativeHashCompared])"),
                ("nativePublishedWhileRunning", "\(v[.nativePublishedWhileRunning])"),
                ("nativePublicationStops", "\(v[.nativePublicationStops])"), ("nativeCrossUnitReturns", "\(vm.nativeCrossUnitReturns)"),
                ("nativeVerifies", "\(v[.nativeVerifies])"), ("nativeVerifierFailures", "\(v[.nativeVerifierFailures])")]
        // Part 3: unbinding, retirement, the code epoch.
        let retired = vm.nativeRetiredUnits
        out += [("nativeUnboundForward", "\(v[.nativeUnboundForward])"), ("nativeUnboundDeath", "\(v[.nativeUnboundDeath])"),
                ("nativeUnitsRetired", "\(v[.nativeUnitsRetired])"), ("nativeRetiredWhileInNative", "\(v[.nativeRetiredWhileInNative])"),
                ("nativeRangesReused", "\(v[.nativeRangesReused])"), ("nativeRangesReleased", "\(v[.nativeRangesReleased])"),
                ("nativeSpansReused", "\(v[.nativeSpansReused])"),
                ("nativeCodeEpochWaits", "\(v[.nativeCodeEpochWaits])"),
                ("nativeCodeEpochWaitMs", unsafe String(format: "%.3f", Double(v[.nativeCodeEpochWaitNs]) / 1e6)),
                ("nativeCodeEpochWaitMaxMs", unsafe String(format: "%.3f", Double(vm.nativeCodeEpochWaitMaxNs) / 1e6)),
                ("nativeEpochLeaves", "\(vm.nativeEpochLeaves)"),
                ("nativeRequestsAtRunTime", "\(v[.nativeRequestsAtRunTime])"), ("nativeRequestsDeferred", "\(v[.nativeRequestsDeferred])"),
                ("nativeRequestsNoUnit", "\(v[.nativeRequestsNoUnit])"), ("nativeRequestsAlreadyBound", "\(v[.nativeRequestsAlreadyBound])"),
                ("nativeRequestsDead", "\(v[.nativeRequestsDead])"),
                ("nativeVerifyMs", unsafe String(format: "%.3f", Double(v[.nativeVerifyNs]) / 1e6)),
                ("nativeRetiredUnitList", retired.isEmpty ? "-" : retired.map(String.init).joined(separator: ","))]
        // Inlined sends, part 1a: the groups' dependencies and the polls'
        // ways out after a stop.
        let np = vm.nativePollCounters
        out += [("nativeDepGroups", "\(v[.nativeDepGroups])"), ("nativeDepUnboundDeath", "\(v[.nativeDepUnboundDeath])"),
                ("nativeDepUnboundForward", "\(v[.nativeDepUnboundForward])"), ("nativeDepPublishDropped", "\(v[.nativeDepPublishDropped])"),
                ("nativePollsLeftAfterStop", "\(np.leftAfterStop)"), ("nativeColdNoGroup", "\(np.coldNoGroup)"),
                ("nativeRebindDeferred", "\(v[.nativeRebindDeferred])")]
        // Part 2c: the compile thread's fields (none without `--jit`).
        out += vm.nativeJitFields
        return out
    }
}

extension Headless {
    /// Module 8c: `kajo run` of an image with saved Processes resumes them
    /// instead of sending the entry point, and runs until nothing can happen
    /// without the host (every Process ended, or waiting with no timer or
    /// signal outstanding; main-affine ones get turns on this thread). The
    /// checksum is the sum of what the resumed Processes that ended answered.
    static func resume(_ image: Image, _ vc: VMConfig, _ options: Options) -> Outcome {
        let vm = VM(image: image, config: vc)
        vm.setImageHost(saver: options.saves, keep: options.keepSavedImages)
        let sink = options.events.map { EventSink($0) }
        if let sink {
            var hooks = unsafe vm.hooks
            unsafe hooks.context = Unmanaged.passUnretained(sink).toOpaque()
            unsafe hooks.event = eventHook
            unsafe vm.hooks = hooks
        }
        defer { withExtendedLifetime(sink) {} }
        defer { vm.destroy() }
        let start = Clock.uptimeNs()
        vm.start()
        var calm = 0
        while calm < 2 {
            if vm.liveProcessCount == 0 { break }
            if vm.runMain(budgetNs: 2_000_000).slices == 0 { Sleep.microseconds(10_000) }
            calm = vm.isQuiescent ? calm + 1 : 0
        }
        let ms = Double(Clock.uptimeNs() - start) / 1e6
        let waiting = vm.liveProcessCount
        vm.endAllProcesses("the resumed image's run")
        vm.shutdown()
        var sum: Int64 = 0, ended = 0
        var checksum: Result<Int64, Failure> = .success(0)
        for p in vm.resumedProcesses {
            if let e = vm.error(of: p) { checksum = .failure(.vm(e)); break }
            let v = vm.result(of: p)
            if v.isSmallInteger { sum = sum &+ v.smallIntegerValue; ended += 1 }
            checksum = .success(sum)
        }
        if case .success = checksum, ended == 0 { checksum = .success(0) }
        let v = vm.counters
        return Outcome(checksum: checksum, milliseconds: ms, counters: v.named.filter {
            ["processesResumed", "slices", "preemptions", "stops", "snapshots", "savesWritten", "savesRefused", "savesDropped"].contains($0.name)
        }, report: [("verify", options.level.name), ("verifies", "\(image.om.counters.verifierRuns)"),
                    ("resumed", "\(vm.resumedProcesses.count)"), ("answered", "\(ended)"), ("leftWaiting", "\(waiting)")])
    }
}

/// Module 4's line: scavenge pauses (p50, p99, max and the slowest
/// participant of the longest), promotion, survival, overflow, full
/// collections, the copy rate per participant, the barrier's slow path.
func nurseryReport(_ vm: VM, stops: [StopRecord], ms: Double) -> [(String, String)] {
    guard vm.hasNursery else { return [("nursery", "off")] }
    let c = vm.nurseryCounters
    // Percentiles over the records the log kept, sums over every scavenge.
    let log = vm.scavengeLog
    let totals = vm.scavengeTotals
    let scav = stops.filter { $0.kind == .scavenge }
    let fulls = stops.filter { $0.kind == .full }
    let p = scav.map(\.pauseNs).sorted()
    func f(_ v: Double) -> String { unsafe String(format: "%.3f", v) }
    func pct(_ q: Double) -> String { p.isEmpty ? "-" : f(Double(p[min(p.count - 1, Int(Double(p.count) * q))]) / 1e6) }
    let worst = scav.max { $0.pauseNs < $1.pauseNs }
    let mb = { (b: UInt64) in f(Double(b) / 1e6) }
    let copied = totals.copiedBytes, busy = totals.busyNs
    let rate = busy == 0 ? "-" : f(Double(copied) / Double(busy) * 1e3)  // MB/s per participant
    let sweeps = log.map(\.maxSweepNs).sorted()
    let sweepP50 = sweeps.isEmpty ? "-" : f(Double(sweeps[sweeps.count / 2]) / 1e6)
    let ttsp = scav.map(\.timeToSafepointNs).sorted()
    let ttspP50 = ttsp.isEmpty ? "-" : f(Double(ttsp[ttsp.count / 2]) / 1e6)
    let fullMax = fulls.map(\.pauseNs).max().map { f(Double($0) / 1e6) } ?? "-"
    return [
        ("scavenges", "\(c.scavenges)"), ("scavP50ms", pct(0.5)), ("scavP99ms", pct(0.99)),
        ("scavMaxMs", p.last.map { f(Double($0) / 1e6) } ?? "-"), ("scavSlowest", worst.map { "\($0.slowest)" } ?? "-"),
        ("participantsMean", totals.scavenges == 0 ? "-" : f(Double(totals.participants) / Double(totals.scavenges))),
        ("promotedMB", mb(c.promotedBytes)), ("promotedMBs", ms > 0 ? f(Double(c.promotedBytes) / 1e3 / ms) : "-"),
        ("survivedMB", mb(c.survivedBytes)), ("overflowMB", mb(c.overflowBytes)),
        ("fullCollections", "\(fulls.count)"), ("fullMaxMs", fullMax), ("fullRequested", "\(c.fullCollectionsRequested)"),
        ("fullCompactions", "\(c.fullCompactions)"),
        ("reserveExhaustions", "\(vm.image.om.reserveExhaustions)"), ("exhaustedScavenges", "\(c.exhaustedScavenges)"),
        ("keptObjects", "\(c.keptObjects)"), ("keptMB", mb(c.keptBytes)), ("keptAcross", "\(c.keptMovedAcross)"),
        ("keptAcrossHolders", "\(c.keptAcrossHolders)"),
        ("reclaimsAroundYoung", "\(c.reclaimsAroundYoung)"),
        ("copyMBsPerParticipant", rate), ("sweepP50ms", sweepP50), ("ttspP50ms", ttspP50), ("youngAllocations", "\(c.youngAllocations)"), ("youngAllocMain", "\(c.youngAllocationsMain)"),
        ("promotedMainMB", mb(c.promotedMainBytes)),
        ("largeAllocations", "\(c.largeAllocations)"), ("barrierSlow", "\(c.barrierSlowCalls)"),
        ("remHolders", "\(c.rememberedHolders)"), ("entriesFreed", "\(c.entriesFreed)"),
        ("scavLogDropped", "\(totals.dropped)"),
    ]
}

/// Module 5's line: cycles and what started them, fallbacks (a provisioning
/// failure, by the phase they found) and aborts, the final mark's pause
/// (p50, p99, max, its time to safepoint), the initial mark's addition to
/// its scavenge, the apply, marker CPU and wall time per cycle, floating
/// garbage, the SATB volume, the QoS the marker ran at per cycle and its
/// escalations, the promotion rate and predicted time to fill at the last
/// trigger decision, and the verifier.
func markingReport(_ vm: VM, stops: [StopRecord]) -> [(String, String)] {
    guard vm.hasMarking else { return [("gc", "stw")] }
    let c = vm.markingCounters
    // Percentiles and the QoS tally over the records the log kept; sums,
    // means and maxima over every cycle.
    let log = vm.cycleLog
    let totals = vm.cycleTotals
    func f(_ v: Double) -> String { unsafe String(format: "%.3f", v) }
    func ms(_ ns: UInt64) -> String { f(Double(ns) / 1e6) }
    func pct(_ xs: [UInt64], _ q: Double) -> String {
        let s = xs.sorted()
        return s.isEmpty ? "-" : ms(s[min(s.count - 1, Int(Double(s.count) * q))])
    }
    let finals = stops.filter { $0.kind == .finalMark }.map(\.pauseNs)
    let sweepStops = stops.filter { $0.kind == .sweep }.map(\.pauseNs)
    func pctD(_ xs: [Double], _ q: Double) -> String {
        let s = xs.sorted()
        return s.isEmpty ? "-" : f(s[min(s.count - 1, Int(Double(s.count) * q))] / 1e6)
    }
    let ttsp = stops.filter { $0.kind == .finalMark }.map(\.timeToSafepointNs)
    let done = log.filter(\.completed)
    let im = log.map { $0.snapshotNs &+ $0.rootsNs &+ $0.survivorsNs }
    let mean = { (sum: UInt64) -> String in totals.completed == 0 ? "-" : ms(sum / totals.completed) }
    var qos: [UInt32: Int] = [:]
    for r in done { qos[r.markerQoS, default: 0] += 1 }
    let qosList = qos.keys.sorted().map { "\($0)x\(qos[$0]!)" }.joined(separator: ",")
    return [
        ("gc", "cm"), ("cycles", "\(c.cycles)"), ("cyclesDone", "\(c.cyclesCompleted)"),
        ("byFloor", "\(c.cyclesByFloor)"), ("byPredictor", "\(c.cyclesByPredictor)"), ("byEntries", "\(c.cyclesByEntries)"), ("forced", "\(c.cyclesForced)"),
        ("fallbacks", "\(c.fallbacks)"), ("fallbacksIdle", "\(c.fallbacksIdle)"), ("fallbacksMarking", "\(c.fallbacksMarking)"),
        ("fallbacksSweeping", "\(c.fallbacksSweeping)"), ("fallbacksVerifier", "\(c.fallbacksVerifier)"),
        ("aborts", "\(c.aborts)"), ("sweepsInPause", "\(c.sweepsFinishedInPause)"),
        ("finalP50ms", pct(finals, 0.5)), ("finalP99ms", pct(finals, 0.99)), ("finalMaxMs", finals.max().map(ms) ?? "-"),
        ("finalTtspP50ms", pct(ttsp, 0.5)), ("finalDrainP50ms", pct(done.map(\.drainNs), 0.5)),
        ("imAddP50ms", pct(im, 0.5)), ("imAddMaxMs", totals.cycles == 0 ? "-" : ms(totals.imAddMaxNs)),
        ("imSnapshotP50ms", pct(log.map(\.snapshotNs), 0.5)), ("imRootsP50ms", pct(log.map(\.rootsNs), 0.5)),
        ("imSurvivorsP50ms", pct(log.map(\.survivorsNs), 0.5)),
        ("snapshotEntries", log.last.map { "\($0.snapshotEntries)" } ?? "-"),
        ("applyP50ms", pct(done.map(\.applyNs), 0.5)), ("applyStops", "\(stops.filter { $0.kind == .apply }.count)"),
        ("markCpuMsPerCycle", mean(totals.markCpuNs)), ("markWallMsPerCycle", mean(totals.markWallNs)),
        ("sweepMsPerCycle", mean(totals.sweepNs)), ("cycleMsMean", mean(totals.durationNs)),
        ("markedMBPerCycle", totals.completed == 0 ? "-" : f(Double(totals.markedBytes) / Double(totals.completed) / 1e6)),
        ("freedMB", f(Double(totals.bytesFreed) / 1e6)),
        ("floatingMB", f(Double(c.floatingBytes) / 1e6)), ("satbPushed", "\(c.satbPushed)"), ("satbBuffers", "\(c.satbBuffers)"),
        ("markerQoS", qosList.isEmpty ? "-" : qosList), ("qosEscalations", "\(c.qosEscalations)"), ("qosLowerings", "\(c.qosLowerings)"),
        ("promotionMBs", f(c.lastPromotionBytesPerSecond / 1e6)), ("predictedFillMs", ms(c.lastPredictedFillNs)),
        ("markVerifies", "\(c.verifierRuns)"), ("missed", "\(c.missed)"),
        ("cycleLogDropped", "\(totals.dropped)"),
        ("fallbacksEntries", "\(c.fallbacksEntries)"), ("fallbacksReserve", "\(c.fallbacksReserve)"),
        ("fallbacksSoftLimit", "\(c.fallbacksSoftLimit)"),
        ("fallbacksPromotion", "\(c.fallbacksPromotion)"), ("fallbacksByMain", "\(c.fallbacksByMain)"),
        ("fallbacksByStall", "\(c.fallbacksByStall)"), ("fallbacksInStop", "\(c.fallbacksInStop)"),
        ("fallbacksNoMarker", "\(c.fallbacksNoMarker)"), ("unjustifiedFallbacks", "\(c.unjustifiedFallbacks)"),
        ("fallbacksAvoided", "\(c.fallbacksAvoided)"),
        ("fallbacksOld", "\(c.fallbacksOldAllocation)"), ("fallbacksSymbols", "\(c.fallbacksSymbols)"),
        ("fallbackLog", fallbackSummary(vm.fallbackLog)),
        ("sweepsForEntries", "\(c.sweepsFinishedForEntries)"), ("sweepsForOld", "\(c.sweepsFinishedForOld)"),
        ("sweepsInStopMs", ms(c.sweepsFinishedForEntriesNs)),
        ("sweepStops", "\(c.sweepStops)"), ("sweepStopsWhole", "\(c.sweepStopsWhole)"),
        ("sweepStopsPartial", "\(c.sweepStopsPartial)"), ("sweepStopsUnbounded", "\(c.sweepStopsUnbounded)"),
        ("sweepStopP50ms", pct(sweepStops, 0.5)), ("sweepStopMaxMs", sweepStops.max().map(ms) ?? "-"),
        ("sweepStopRelocCutOffs", "\(c.sweepStopRelocCutOffs)"),
        ("byEntryRate", "\(c.cyclesByEntryRate)"), ("entryRateRaises", "\(vm.counters[.entryRateRaises])"),
        ("sweepStopLog", sweepStopSummary(vm.sweepStopLog)),
        // Part 3's two rates, over the cycles the log kept: entries consumed
        // per second at each trigger, and entries a completed sweep visited
        // per second of its wall time (M/s), with the share of the table
        // the old entries held at the trigger.
        ("entryRateP50Ms", pctD(log.map(\.entryRate).filter { $0 > 0 }, 0.5)),
        ("sweepRateP50Ms", pctD(done.filter { $0.sweepNs > 0 }.map { Double($0.snapshotEntries) / (Double($0.sweepNs) / 1e9) }, 0.5)),
        ("sweepRateMinMs", done.filter { $0.sweepNs > 0 }.map { Double($0.snapshotEntries) / (Double($0.sweepNs) / 1e9) }.min().map { f($0 / 1e6) } ?? "-"),
        ("oldEntriesAtTriggerP50", pctD(log.map { Double($0.oldEntriesAtStart) * 1e6 / Double(Swift.max(1, vm.inspect { $0.entryCapacity })) }, 0.5)),
        ("triggersNotStarted", "\(vm.counters[.triggersNotStarted])"), ("largeTriggersUnrooted", "\(vm.counters[.largeTriggersUnrooted])"),
        ("cycleRecs", cycleRecordSummary(log)),
        ("byStall", "\(c.cyclesByStall)"),
        ("markerSlowdown", "\(vm.markerSlowdown)"), ("markerSlowSpins", "\(c.markerSlowSpins)"),
        ("markerSlowSpinMs", ms(c.markerSlowSpinNs)),
        ("qosRaisedCycles", "\(log.filter { $0.completed && $0.markerQoS == ThreadPriority.userInitiated.rawValue }.count)"),
    ] + stallReport(vm) + finalMarkReport(stops: stops, log: log, workerCount: vm.workerCount) + [
        ("finalGiveUps", "\(c.finalGiveUps)"), ("finalOverruns", "\(c.finalOverruns)"),
        ("finalUnitsMax", log.map(\.finalWorkUnitsMax).max().map { "\($0)" } ?? "-"),
    ] + rootScanReport(vm.rootScanStats)
}

/// The final mark on the devices: the young-root scans outside the initial
/// mark's stop, by who did them (the marker, a nursery's collector, a
/// stop), the marker's claims a stop finished, their mean and longest
/// time, the slots read, and the collections that waited for the marker.
func rootScanReport(_ s: [UInt64]) -> [(String, String)] {
    func ms(_ ns: UInt64) -> String { unsafe String(format: "%.3f", Double(ns) / 1e6) }
    let n = s[RootScanStat.byMarker] &+ s[RootScanStat.byCollector] &+ s[RootScanStat.inStop]
    return [
        ("rootScansMarker", "\(s[RootScanStat.byMarker])"), ("rootScansCollector", "\(s[RootScanStat.byCollector])"),
        ("rootScansInStop", "\(s[RootScanStat.inStop])"), ("rootScansVoided", "\(s[RootScanStat.voided])"),
        ("rootScanMeanMs", n == 0 ? "-" : ms(s[RootScanStat.ns] / n)), ("rootScanMaxMs", ms(s[RootScanStat.maxNs])),
        ("rootScanWords", "\(s[RootScanStat.words])"),
        ("rootScanWaits", "\(s[RootScanStat.waits])"), ("rootScanWaitMs", ms(s[RootScanStat.waitNs])),
    ]
}

/// The final mark on the devices (docs/modules/final-mark.md): the
/// stopper's wait before its request (another stop, module 7's open young
/// collections; the world runs), `finalBeforeRequest`, beside module 5's
/// `final` keys, which count from the request since this follow-up; the
/// work to the phase change; the initial mark's stop the same.
/// `finalLog`: per final mark the log kept, the wait before the request/
/// time to safepoint/work/relocation selection/sweep setup (ms),
/// collections open when the wait began, the last parker and how it came
/// (p poll, w wait, s stopper), parkers from waits, the stopper's QoS
/// before the raise, its share of CPU on performance cores and its clock
/// there (GHz) from just before the wait to the end of the work, and the
/// thermal state (0 nominal to 3 critical).
func finalMarkReport(stops: [StopRecord], log: [CycleRecord], workerCount: Int) -> [(String, String)] {
    func f(_ v: Double) -> String { unsafe String(format: "%.3f", v) }
    func ms(_ ns: UInt64) -> String { f(Double(ns) / 1e6) }
    func f2(_ ns: UInt64) -> String { unsafe String(format: "%.2f", Double(ns) / 1e6) }
    func pct(_ xs: [UInt64], _ q: Double) -> String {
        let s = xs.sorted()
        return s.isEmpty ? "-" : ms(s[min(s.count - 1, Int(Double(s.count) * q))])
    }
    func mx(_ xs: [UInt64]) -> String { xs.max().map(ms) ?? "-" }
    let fm = stops.filter { $0.kind == .finalMark }
    let im = stops.filter { $0.kind == .initialMark }
    let done = log.filter { $0.finalWorkNs > 0 }
    let via = ["p", "w", "s"]
    let rows = done.map { r -> String in
        let c = r.finalStopperCore
        let cpu = c.pCpuNs &+ c.eCpuNs
        let pf = c.ok && cpu > 0 ? unsafe String(format: "%.2f", Double(c.pCpuNs) / Double(cpu)) : "-"
        let ghz = c.ok && c.pCpuNs > 0 ? unsafe String(format: "%.2f", Double(c.pCycles) / Double(c.pCpuNs)) : "-"
        return [f2(r.finalBeforeRequestNs), f2(r.finalTtspNs), f2(r.finalWorkNs), f2(r.relocationAtFinalNs), f2(r.sweepSetupNs),
                "\(r.finalCollectionsOpen)", "\(r.finalSlowest)\(via[Int(r.finalSlowestVia.rawValue)])", "\(r.finalParkedFromWaits)",
                "\(r.finalStopperQoS)", pf, ghz, "\(r.finalThermal)"].joined(separator: "/")
    }
    return [
        ("finalBeforeRequestP50ms", pct(fm.map(\.beforeRequestNs), 0.5)), ("finalBeforeRequestMaxMs", mx(fm.map(\.beforeRequestNs))),
        ("finalTtspMaxMs", mx(fm.map(\.timeToSafepointNs))),
        ("finalWorkP50ms", pct(done.map(\.finalWorkNs), 0.5)), ("finalWorkMaxMs", mx(done.map(\.finalWorkNs))),
        ("finalRelocMaxMs", mx(done.map(\.relocationAtFinalNs))), ("finalSweepSetupMaxMs", mx(done.map(\.sweepSetupNs))),
        ("finalCollectionsOpenMax", fm.map(\.collectionsOpen).max().map { "\($0)" } ?? "-"),
        ("initialP50ms", pct(im.map(\.pauseNs), 0.5)), ("initialMaxMs", mx(im.map(\.pauseNs))),
        ("initialTtspMaxMs", mx(im.map(\.timeToSafepointNs))), ("initialBeforeRequestMaxMs", mx(im.map(\.beforeRequestNs))),
        ("finalLog", rows.isEmpty ? "-" : rows.joined(separator: ",")),
        ("stopsByKind", stopsByKind(stops, workerCount: workerCount)),
    ]
}

/// Every stop kind's count, longest stop, longest time to safepoint (from
/// the request) and, for the stop with that longest time to safepoint, the
/// participant that parked last and where the stop found it (`ParkVia`):
/// kind:count/max ms/ttsp max ms/last parker/via, comma separated. A reader
/// that takes only the first fields (scripts/shell-report.py) reads rows
/// written before the last two were added.
func stopsByKind(_ stops: [StopRecord], workerCount: Int) -> String {
    var by: [UInt8: (n: Int, max: UInt64, ttsp: StopRecord)] = [:]
    for s in stops {
        var e = by[s.kind.rawValue] ?? (0, 0, s)
        e.n += 1
        e.max = Swift.max(e.max, s.pauseNs)
        if s.timeToSafepointNs > e.ttsp.timeToSafepointNs { e.ttsp = s }
        by[s.kind.rawValue] = e
    }
    if by.isEmpty { return "-" }
    return by.keys.sorted().map { k in
        let e = by[k]!
        let times = unsafe String(format: "%.2f/%.2f", Double(e.max) / 1e6, Double(e.ttsp.timeToSafepointNs) / 1e6)
        let parker = e.ttsp.slowest < 0 ? "-/-" : "\(participantName(e.ttsp.slowest, workerCount: workerCount))/\(e.ttsp.slowestVia)"
        return "\(StopKind(rawValue: k).map { "\($0)" } ?? "\(k)"):\(e.n)/" + times + "/" + parker
    }.joined(separator: ",")
}

/// A stop participant by its index: the main worker, a background worker,
/// the host worker (the last of the worker table), and past the table the
/// marker and the young collector. The rows' `scavSlowest` and
/// `slowestParticipant` are the same index as a number.
func participantName(_ index: Int, workerCount: Int) -> String {
    if index < 0 { return "-" }
    if index == 0 { return "main" }
    if index < workerCount - 1 { return "w\(index)" }
    if index == workerCount - 1 { return "host" }
    if index == workerCount { return "marker" }
    if index == workerCount + 1 { return "young" }
    if index == workerCount + 2 { return "compiler" }
    return "\(index)"
}

/// The sweep stop (docs/modules/sweep-stop.md): each recorded sweep stop
/// as cause/phase/outcome (w whole, p partial, u unbounded)/requester/
/// swept percent of the snapshot's words when it began/entries visited
/// percent of the snapshot's/entries freed before it (k)/pending runs/ms
/// since the sweep could start/marker QoS/raise wanted/words swept in the
/// stop/entries freed in it (k)/its sweeping ms/its apply or hand-over
/// ms/entries handed over (k)/relocation cut off (1)/old entries percent
/// of the table, separated by commas; "-" when none.
/// Allocation stalls: the stalls (docs/modules/allocation-stalls.md):
/// how many, their total, p50, p99 and longest time over the records kept,
/// by resource (promotion, entries, old) and outcome (justified: followed
/// by a fallback), per background worker (`stallsByWorker`: count/ms for
/// workers 1 to n), the cycles stalls started, the marker's QoS overrides.
func stallReport(_ vm: VM) -> [(String, String)] {
    guard let s = vm.stallLog else { return [] }
    func ms(_ ns: UInt64) -> String { unsafe String(format: "%.3f", Double(ns) / 1e6) }
    let ns = s.records.records.map(\.ns).sorted()
    func pct(_ q: Double) -> String { ns.isEmpty ? "-" : ms(ns[Swift.min(ns.count - 1, Int(Double(ns.count) * q))]) }
    let all = s.all
    let per = (1..<Swift.max(1, s.byWorkerCount.count - 1)).map { "\(s.byWorkerCount[$0])/\(unsafe String(format: "%.1f", Double(s.byWorkerNs[$0]) / 1e6))" }
    return [
        ("stalls", "\(all.count)"), ("stallMs", ms(all.ns)), ("stallP50ms", pct(0.5)), ("stallP99ms", pct(0.99)),
        ("stallMaxMs", ms(all.maxNs)), ("stallsJustified", "\(all.justified)"),
        ("stallsPromotion", "\(s.promotion.count)"), ("stallPromotionMs", ms(s.promotion.ns)),
        ("stallsEntries", "\(s.entries.count)"), ("stallEntriesMs", ms(s.entries.ns)),
        ("stallsOld", "\(s.old.count)"), ("stallOldMs", ms(s.old.ns)),
        ("stallsSymbols", "\(s.symbols.count)"), ("stallSymbolsMs", ms(s.symbols.ns)),
        ("stallsByWorker", per.isEmpty ? "-" : per.joined(separator: ",")),
        ("stallCyclesStarted", "\(s.cyclesStarted)"), ("markerOverrides", "\(s.markerOverrides)"),
        ("stallLogDropped", "\(s.records.dropped)"),
    ]
}

/// Allocation stalls, part 1: one item per cycle the log kept, fields
/// separated by colons: number, trigger, state (c completed, a abandoned, r
/// running), old space at the snapshot and at the end (MB), promoted while
/// it ran (all, the main worker's; MB), marked MB, blocks freed by the
/// sweep and by the relocation, duration ms, marking CPU / wall / parked
/// ms, relocation wall / CPU / parked ms, sweep wall / CPU / parked ms, the
/// marker's QoS at the final mark, allocations that waited, fallbacks.
func cycleRecordSummary(_ log: [CycleRecord]) -> String {
    if log.isEmpty { return "-" }
    func ms(_ ns: UInt64) -> String { unsafe String(format: "%.1f", Double(ns) / 1e6) }
    func mb(_ b: UInt64) -> String { unsafe String(format: "%.1f", Double(b) / 1e6) }
    let block = UInt64(BlockHeap.blockBytes)
    return log.map { r in
        let state = r.completed ? "c" : r.aborted ? "a" : "r"
        return ["\(r.number)", "\(r.trigger)", state, mb(UInt64(r.blocksAtStart) &* block), mb(UInt64(r.blocksAtEnd) &* block),
                mb(r.promotedDuring), mb(r.promotedMainDuring), mb(r.markedBytes), "\(r.blocksFreed)", "\(r.relocBlocksFreed)",
                ms(r.durationNs), ms(r.markCpuNs), ms(r.markWallNs), ms(r.parkMarkNs), ms(r.relocWallNs), ms(r.relocCpuNs),
                ms(r.parkRelocNs), ms(r.sweepNs), ms(r.sweepCpuNs), ms(r.parkSweepNs), "\(r.markerQoS)", "\(r.waits)",
                "\(r.fallbacks)"].joined(separator: ":")
    }.joined(separator: ",")
}

func sweepStopSummary(_ rs: [SweepStopRecord]) -> String {
    if rs.isEmpty { return "-" }
    func pc(_ a: Double, _ b: Double) -> String { b > 0 ? unsafe String(format: "%.0f", 100 * a / b) : "-" }
    func ms(_ ns: UInt64) -> String { unsafe String(format: "%.2f", Double(ns) / 1e6) }
    func k(_ n: UInt64) -> String { unsafe String(format: "%.0f", Double(n) / 1e3) }
    return rs.map { r in
        let cause = ["soft", "entries", "other", "old"][Int(r.cause.rawValue)]
        let phase = ["idle", "marking", "sweeping", "swept"][Int(r.phase.rawValue)]
        let outcome = ["-", "w", "p", "u"][Int(r.outcome.rawValue)]
        return [cause, phase, outcome, "\(r.requester)", pc(Double(r.cursorWords), Double(r.totalWords)),
                pc(Double(r.entriesVisited), Double(r.snapshotEntries)), k(r.entriesFreed), "\(r.pendingRuns)",
                ms(r.sinceSweepStartNs), "\(r.markerQoS)", r.wantUserInitiated ? "1" : "0", "\(r.wordsInStop)",
                k(r.entriesFreedInStop), ms(r.sweepNs), ms(r.applyNs), k(r.entriesHanded), r.relocationCutOff ? "1" : "0",
                pc(Double(r.oldEntries), Double(r.entryCapacity))].joined(separator: "/")
    }.joined(separator: ",")
}

/// Large bytes, part 2: each recorded fallback as
/// cause/phase/trigger/ms since the cycle started/ms since the last
/// apply/cycles started/swept percent/entries
/// used percent (high water)/pool runs/pending runs/old entries percent/
/// blocks percent of the soft limit/marker QoS/raise wanted/large failure,
/// separated by commas; "-" when none.
func fallbackSummary(_ rs: [FallbackRecord]) -> String {
    if rs.isEmpty { return "-" }
    func pc(_ a: Double, _ b: Double) -> String { b > 0 ? unsafe String(format: "%.1f", 100 * a / b) : "-" }
    return rs.map { r in
        let cause = ["reserve", "entries", "other", "old", "promotion", "verifier", "soft"][Int(r.cause.rawValue)]
        let phase = ["idle", "marking", "sweeping", "swept"][Int(r.phase.rawValue)]
        let trig = r.trigger.map { ["floor", "entries", "predictor", "forced", "entryRate", "stall"][Int($0.rawValue)] } ?? "-"
        let who = ["main", "stall", "inStop", "noMarker", "background"][Int(r.requester.rawValue)]
        let live = r.justifyingMarkedBytes == 0 ? "-"
            : pc(Double(r.justifyingMarkedBytes), Double(r.blocksInUse) * Double(BlockHeap.blockBytes))
        let by = ["-", "cycle\(r.justifyingCycle)", "full", "nostart", "start"][Int(r.justifiedBy.rawValue)]
        return [cause, who, "\(r.worker)", by, unsafe String(format: "%.1f", Double(r.stalledNs) / 1e6), live,
                phase, trig, unsafe String(format: "%.1f", Double(r.sinceCycleStartNs) / 1e6),
                unsafe String(format: "%.1f", Double(r.sinceLastApplyNs) / 1e6), "\(r.cyclesStarted)",
                unsafe String(format: "%.0f", r.sweptFraction * 100), pc(Double(r.highWater), Double(r.entryCapacity)),
                "\(r.poolRuns)", "\(r.pendingRuns)", pc(Double(r.oldEntries), Double(r.entryCapacity)),
                pc(Double(r.blocksInUse), Double(r.softLimitBlocks)), "\(r.markerQoS)", r.wantUserInitiated ? "1" : "0",
                "\(r.largeFailure)"].joined(separator: "/")
    }.joined(separator: ",")
}

/// Module 6's line: cycles that planned and selected a relocation, what
/// was selected (candidates, blocks, capped, bytes to move, expected
/// reclaim) and moved (objects, bytes, evacuated blocks), objects skipped
/// (pinned, hazarded), stores redone and spins (all workers and the main
/// worker), hazard slots taken, frame pins, pending blocks and the delay
/// from switch to free, blocks freed by epoch and at pauses, the
/// relocator's CPU and wall time, the verifier, and old space at the end
/// and its peak at a pause.
func relocationReport(_ vm: VM) -> [(String, String)] {
    let blockBytes = UInt64(BlockHeap.blockBytes)
    let endMB = Double(UInt64(vm.inspect { $0.blocksInUse }) &* blockBytes) / 1e6
    guard vm.hasRelocation else { return [("reloc", "off"), ("oldEndMB", unsafe String(format: "%.1f", endMB))] }
    let c = vm.relocationCounters
    // Cycles that selected a block, over every cycle (the log keeps the
    // last ones only).
    let totals = vm.relocationTotals
    func f(_ v: Double) -> String { unsafe String(format: "%.3f", v) }
    func ms(_ ns: UInt64) -> String { f(Double(ns) / 1e6) }
    let freed = c.freedByEpoch &+ c.freedAtPause
    let selecting = totals.selecting
    return [
        ("reloc", "on"), ("relocPlanned", "\(c.cyclesPlanned)"), ("relocCycles", "\(c.cyclesSelected)"),
        ("relocReserveCycles", "\(c.reserveToSpaceCycles)"), ("relocSkippedForStalls", "\(c.skippedForStalls)"),
        ("relocCandidates", "\(c.candidates)"), ("relocSelected", "\(c.blocksSelected)"), ("relocCapped", "\(c.capped)"),
        ("relocToMoveMB", f(Double(c.bytesToMove) / 1e6)), ("relocExpectedMB", f(Double(c.expectedReclaimBytes) / 1e6)),
        ("relocMovedObjects", "\(c.objectsMoved)"), ("relocMovedMB", f(Double(c.bytesMoved) / 1e6)),
        ("relocEvacuated", "\(c.blocksEvacuated)"), ("relocActualMB", f(Double(freed &* blockBytes) / 1e6)),
        ("relocSkipPinned", "\(c.skippedPinned)"), ("relocSkipHazard", "\(c.skippedHazard)"), ("relocNoSpace", "\(c.noSpace)"),
        ("relocAborted", "\(c.passesAborted)"), ("storesRedone", "\(c.storesRedone)"), ("spinEpisodes", "\(c.spinEpisodes)"),
        ("spinMs", ms(c.spinNs)), ("spinMaxMs", ms(c.spinMaxNs)), ("mainSpinEpisodes", "\(c.mainSpinEpisodes)"),
        ("mainSpinMaxMs", ms(c.mainSpinMaxNs)), ("hazardsTaken", "\(c.hazardsTaken)"), ("hazardWaits", "\(c.hazardWaits)"),
        ("framePins", "\(c.framePins)"), ("framePinsPerCycle", selecting == 0 ? "-" : f(Double(c.framePins) / Double(selecting))),
        ("pendingMax", "\(c.pendingMax)"), ("freedByEpoch", "\(c.freedByEpoch)"), ("freedAtPause", "\(c.freedAtPause)"),
        ("freeDelayMeanMs", freed == 0 ? "-" : ms(c.freeDelayNs / freed)), ("freeDelayMaxMs", ms(c.freeDelayMaxNs)),
        ("relocCpuMs", ms(c.passCpuNs)), ("relocWallMs", ms(c.passWallNs)),
        ("relocMovedMBPerCycle", selecting == 0 ? "-" : f(Double(c.bytesMoved) / 1e6 / Double(selecting))),
        ("relocVerifies", "\(c.verifierRuns)"), ("relocVerifyFailures", "\(c.verifierFailures)"),
        ("parksWhileRelocating", "\(c.parksWhileRelocating)"),
        ("oldEndMB", unsafe String(format: "%.1f", endMB)),
        ("oldPeakMB", unsafe String(format: "%.1f", Double(c.peakBlocksInUse &* blockBytes) / 1e6)),
        ("relocLogDropped", "\(totals.dropped)"),
    ]
}

// MARK: - module 7: the main thread's load and the young report

/// What the main thread did in a headless scenario (`--main-ms`).
struct MainLoad {
    var ms = 0.0
    var frames = 0
    var turns = 0
    var late = 0
    var inVMNs: UInt64 = 0
    var cpuNs: UInt64 = 0
    var parkNs: UInt64 = 0
    var stopNs: UInt64 = 0
    var waitNs: UInt64 = 0
    var collectorNs: UInt64 = 0
    var young = YoungWorkerCounters()

    func report() -> [(String, String)] {
        func f(_ v: Double) -> String { unsafe String(format: "%.3f", v) }
        let per10 = ms > 0 ? 10_000 / ms : 0
        func p10(_ ns: UInt64) -> String { f(Double(ns) / 1e6 * per10) }
        let y = young
        // Stopped because another worker allocated: parked in stops (module
        // 4's scavenges and the cycle's pauses), rounds of other nurseries'
        // collections (and the polls that found none owed), waits before a
        // stop and for a pending stop. Its own: flips or own collections,
        // waits for the collector, eden reuse, own rounds.
        let others = parkNs &+ y.acksOtherNs &+ y.serviceNs &+ y.stopWaitNs &+ y.drainWaitNs
        let own = y.flipNs &+ y.ownNs &+ y.collectorWaitNs &+ y.acksOwnNs
        return [
            ("mainMs", f(ms)), ("mainFrames", "\(frames)"), ("mainTurns", "\(turns)"), ("mainLateFrames", "\(late)"),
            ("mainInVMMsPer10s", p10(inVMNs)), ("mainCpuMsPer10s", p10(cpuNs)),
            ("mainStoppedOthersMsPer10s", p10(others)), ("mainStoppedOwnMsPer10s", p10(own)),
            ("mainParkMsPer10s", p10(parkNs)), ("mainCopyInStopsMsPer10s", p10(collectorNs)),
            ("mainStopMsPer10s", p10(stopNs)), ("mainEnterLeaveWaitMsPer10s", p10(waitNs)),
            ("mainAcksOther", "\(y.acksOther)"), ("mainAcksOtherMsPer10s", p10(y.acksOtherNs)),
            ("mainAckOtherMeanUs", y.acksOther == 0 ? "-" : f(Double(y.acksOtherNs) / Double(y.acksOther) / 1e3)),
            ("mainAcksOwn", "\(y.acksOwn)"), ("mainAcksOwnMsPer10s", p10(y.acksOwnNs)),
            ("mainAckMaxMs", f(Double(y.ackMaxNs) / 1e6)), ("mainServiceMsPer10s", p10(y.serviceNs)),
            ("mainFlips", "\(y.flips)"), ("mainFlipMsPer10s", p10(y.flipNs)), ("mainFlipMaxMs", f(Double(y.flipMaxNs) / 1e6)),
            ("mainOwnCollections", "\(y.ownCollections)"), ("mainOwnMsPer10s", p10(y.ownNs)),
            ("mainOwnMaxMs", f(Double(y.ownMaxNs) / 1e6)),
            ("mainCollectorWaits", "\(y.collectorWaits)"), ("mainCollectorWaitMsPer10s", p10(y.collectorWaitNs)),
            ("mainCollectorWaitMaxMs", f(Double(y.collectorWaitMaxNs) / 1e6)),
            ("mainEdenWaits", "\(y.edenWaits)"), ("mainEdenWaitMsPer10s", p10(y.edenWaitNs)),
            ("mainStopWaitMsPer10s", p10(y.stopWaitNs)), ("mainDrainWaitMsPer10s", p10(y.drainWaitNs)),
        ]
    }
}

/// The calling thread acts as the shell's main thread for `--main-ms`: a
/// frame every `frameMs`, each a main-affine `mainTick:work:` run in turns
/// of at most a frame. Then it waits for the background Processes.
private func mainLoad(_ vm: VM, _ image: Image, _ options: Headless.Options, workers: [Oop]) -> MainLoad? {
    var m = MainLoad()
    let frameNs = UInt64(options.frameMs * 1e6)
    let t0 = Clock.uptimeNs()
    // A negative duration: while the background Processes run.
    let end = options.mainMs > 0 ? t0 + UInt64(options.mainMs) * 1_000_000 : UInt64.max
    let y0 = vm.youngWorkerCounters(0)
    var next = t0
    var unfinished: [Oop] = []
    while Clock.uptimeNs() < end && (options.mainMs > 0 || workers.contains { vm.state(of: $0) != .terminated }) {
        guard let p = vm.spawn(receiver: image.nilObject, selector: "mainTick:work:",
                               arguments: [Oop(smallInteger: Int64(options.mainAlloc)), Oop(smallInteger: Int64(options.mainWork))],
                               main: true) else { return nil }
        m.frames += 1
        var spent: UInt64 = 0
        repeat {
            let st = vm.runMain(budgetNs: frameNs)
            m.turns += 1
            m.inVMNs &+= st.ns
            m.cpuNs &+= st.cpuNs
            m.parkNs &+= st.parkNs
            m.stopNs &+= st.stopNs
            m.collectorNs &+= st.collectorNs
            m.waitNs &+= st.enterWaitNs &+ st.leaveWaitNs
            spent &+= st.ns
        } while vm.state(of: p) != .terminated && spent < frameNs * 4
        if vm.state(of: p) == .terminated { vm.release(p) } else { unfinished.append(p) }
        next &+= frameNs
        let now = Clock.uptimeNs()
        if now > next { m.late += 1; next = now } else { Sleep.microseconds(UInt32((next - now) / 1000)) }
    }
    m.ms = Double(Clock.uptimeNs() - t0) / 1e6
    // A tick still running after its four frames is main-affine: only these
    // turns run it, so it is finished here (the main worker always
    // offloads, docs/modules/main-offload.md: under load a tick outlived
    // its frames and `waitUntilAllTerminated` then waited for it forever).
    while unfinished.contains(where: { vm.state(of: $0) != .terminated }) {
        let st = vm.runMain(budgetNs: frameNs)
        m.turns += 1
        m.inVMNs &+= st.ns
        m.cpuNs &+= st.cpuNs
        m.parkNs &+= st.parkNs
        m.stopNs &+= st.stopNs
        m.collectorNs &+= st.collectorNs
        m.waitNs &+= st.enterWaitNs &+ st.leaveWaitNs
    }
    for p in unfinished { vm.release(p) }
    let y1 = vm.youngWorkerCounters(0)
    m.young = YoungWorkerCounters(
        acksOwn: y1.acksOwn &- y0.acksOwn, acksOwnNs: y1.acksOwnNs &- y0.acksOwnNs, acksOther: y1.acksOther &- y0.acksOther,
        acksOtherNs: y1.acksOtherNs &- y0.acksOtherNs, ackMaxNs: y1.ackMaxNs, serviceNs: y1.serviceNs &- y0.serviceNs,
        ownCollections: y1.ownCollections &- y0.ownCollections, ownNs: y1.ownNs &- y0.ownNs, ownMaxNs: y1.ownMaxNs,
        flips: y1.flips &- y0.flips, flipNs: y1.flipNs &- y0.flipNs, flipMaxNs: y1.flipMaxNs,
        collectorWaits: y1.collectorWaits &- y0.collectorWaits, collectorWaitNs: y1.collectorWaitNs &- y0.collectorWaitNs,
        collectorWaitMaxNs: y1.collectorWaitMaxNs, edenWaits: y1.edenWaits &- y0.edenWaits,
        edenWaitNs: y1.edenWaitNs &- y0.edenWaitNs, edenWaitMaxNs: y1.edenWaitMaxNs,
        stopWaitNs: y1.stopWaitNs &- y0.stopWaitNs, drainWaitNs: y1.drainWaitNs &- y0.drainWaitNs)
    _ = workers
    return m
}

/// Module 7's line: collections by mode, rounds per collection and their
/// latency (p50, p99, max, the slowest participant of the worst), each
/// mode's collection time (p50, p99), the copy rate, objects survived and
/// promoted, overflow, eden-reuse waits, carried holders, deletion
/// records, deferred frees pending and released, snapshot exclusions,
/// fallbacks by cause, the young-root scan, the collector's QoS and CPU.
func youngReport(_ vm: VM, ms: Double) -> [(String, String)] {
    guard vm.hasYoungCollection else { return [("young", "stw")] + mainThreadYoungReport(nil, nil) }
    let c = vm.youngCounters
    // Percentiles over the records the logs kept; sums and maxima over
    // every collection and round.
    let log = vm.youngLog
    let rounds = vm.roundLog
    let totals = vm.youngTotals
    func f(_ v: Double) -> String { unsafe String(format: "%.3f", v) }
    func msS(_ ns: UInt64) -> String { f(Double(ns) / 1e6) }
    func pct(_ xs: [UInt64], _ q: Double) -> String {
        let s = xs.sorted()
        return s.isEmpty ? "-" : msS(s[min(s.count - 1, Int(Double(s.count) * q))])
    }
    let local = log.filter { !$0.offloaded }.map(\.totalNs)
    let off = log.filter(\.offloaded).map(\.totalNs)
    let lat = rounds.map(\.latencyNs)
    var edenWaits: UInt64 = 0, edenNs: UInt64 = 0, edenMax: UInt64 = 0, del: UInt64 = 0
    for i in 0..<vm.workerCount {
        let w = vm.youngWorkerCounters(i)
        edenWaits &+= w.edenWaits
        edenNs &+= w.edenWaitNs
        edenMax = max(edenMax, w.edenWaitMaxNs)
        del &+= w.deletionRecords
    }
    let copied = totals.copiedBytes
    let cpu = totals.cpuNs
    let fb = c.fallbacks
    return [
        ("young", c.mode.name), ("ycLocal", "\(c.collectionsLocal)"), ("ycOffloaded", "\(c.collectionsOffloaded)"),
        ("ycInline", "\(c.offloadedInline)"),
        ("ycRoundsPerCollection", totals.collections == 0 ? "-" : f(Double(totals.rounds) / Double(totals.collections))),
        ("ackP50ms", pct(lat, 0.5)), ("ackP99ms", pct(lat, 0.99)), ("ackMaxMs", totals.roundRecords == 0 ? "-" : msS(totals.roundMaxNs)),
        ("ackSlowest", totals.roundRecords == 0 ? "-" : "\(totals.roundMaxSlowest)"),
        ("ycLocalP50ms", pct(local, 0.5)), ("ycLocalP99ms", pct(local, 0.99)),
        ("ycOffP50ms", pct(off, 0.5)), ("ycOffP99ms", pct(off, 0.99)),
        ("ycH0P50ms", pct(log.map(\.h0Ns), 0.5)), ("ycH1P50ms", pct(log.map(\.h1Ns), 0.5)),
        ("ycT1P50ms", pct(log.map(\.t1Ns), 0.5)), ("ycDrainRoundsP50ms", pct(log.map(\.drainRoundsNs), 0.5)),
        ("ycSweepP50ms", pct(log.map(\.sweepNs), 0.5)), ("ycEpochWaitP50ms", pct(log.map(\.epochWaitNs), 0.5)),
        ("ycEpochWaitP99ms", pct(log.map(\.epochWaitNs), 0.99)), ("ycCpuP50ms", pct(log.map(\.cpuNs), 0.5)),
        ("ycCopyMBs", cpu == 0 ? "-" : f(Double(copied) / Double(cpu) * 1e3)),
        ("ycSurvived", "\(totals.survivedObjects)"), ("ycPromoted", "\(c.promotedObjects)"),
        ("ycPromotedMB", f(Double(c.promotedBytes) / 1e6)),
        ("weakOnlyCopies", "\(c.weakOnlyCopies)"),
        ("ycOverflowMB", f(Double(totals.overflowBytes) / 1e6)),
        ("edenWaits", "\(edenWaits)"), ("edenWaitMs", msS(edenNs)), ("edenWaitMaxMs", msS(edenMax)),
        ("ycCarried", "\(log.last?.carried ?? 0)"), ("ycHolders", "\(totals.holders)"),
        ("deletionRecords", "\(del)"), ("ycCrossRemembered", "\(totals.crossRemembered)"),
        ("deferred", "\(totals.deferred)"), ("deferredFreed", "\(totals.deferredFrees)"),
        ("deferredReleasedAtPauses", "\(vm.nurseryCounters.deferredReleased)"),
        ("snapshotExclusions", "\(c.snapshotExclusions)"),
        ("fallbackStopWanted", "\(fb[0])"), ("fallbackEntries", "\(fb[1])"), ("fallbackSoftLimit", "\(fb[2])"),
        ("fallbackReserve", "\(fb[YoungFallback.reserve.rawValue])"),
        ("hazardRetries", "\(totals.hazardRetries)"),
        ("youngRootScans", "\(c.initialMarks)"),
        ("youngRootScanMeanMs", c.initialMarks == 0 ? "-" : msS(c.youngRootScanNs / c.initialMarks)),
        ("youngRootScanMaxMs", msS(c.youngRootScanMaxNs)),
        ("collectorQoS", "\(c.collectorQoS)"), ("collectorCpuMs", msS(c.collectorCpuNs)),
        ("collectorWakeups", "\(c.collectorWakeups)"),
        ("ycVerifies", "\(c.verifierRuns)"),
        ("ycLogDropped", "\(totals.droppedCollections)"), ("roundLogDropped", "\(totals.droppedRounds)"),
    ] + mainThreadYoungReport(c.onMain, vm.youngWorkerCounters(0))
}

/// The main worker always offloads (docs/modules/main-offload.md, part 1):
/// young collections of a nursery that ran on the main thread (by the main
/// worker, or on the process's main thread) by whose nursery, with the
/// longest; every collection of the host's nursery; the main worker's
/// waits for its collector (the price of never collecting itself). Under
/// `young=stw` (no module 7) every value is "-": the main worker copies in
/// the stop-the-world scavenge, which `collectorNs` counts.
func mainThreadYoungReport(_ m: MainThreadCollections?, _ w0: YoungWorkerCounters?) -> [(String, String)] {
    func msS(_ ns: UInt64) -> String { unsafe String(format: "%.3f", Double(ns) / 1e6) }
    guard let m, let w0 else {
        return ["ycOnMain", "ycOnMainMaxMs", "ycOnMainW0", "ycOnMainW0MaxMs", "ycOnMainHost", "ycOnMainHostMaxMs",
                "ycOnMainOther", "ycHost", "ycHostMs", "ycHostMaxMs", "ycMainCollectorWaits", "ycMainCollectorWaitMs",
                "ycMainCollectorWaitMaxMs"].map { ($0, "-") }
    }
    return [
        ("ycOnMain", "\(m.total)"), ("ycOnMainMaxMs", msS(max(m.mainMaxNs, m.hostMaxNs, m.otherMaxNs))),
        ("ycOnMainW0", "\(m.main)"), ("ycOnMainW0MaxMs", msS(m.mainMaxNs)),
        ("ycOnMainHost", "\(m.host)"), ("ycOnMainHostMaxMs", msS(m.hostMaxNs)), ("ycOnMainOther", "\(m.other)"),
        ("ycHost", "\(m.hostAll)"), ("ycHostMs", msS(m.hostAllNs)), ("ycHostMaxMs", msS(m.hostAllMaxNs)),
        ("ycMainCollectorWaits", "\(w0.collectorWaits)"), ("ycMainCollectorWaitMs", msS(w0.collectorWaitNs)),
        ("ycMainCollectorWaitMaxMs", msS(w0.collectorWaitMaxNs)),
    ]
}

// MARK: - module 8b: the event sink

/// Where primitive 140's events go: the host's closure, reached from the C
/// hook through the hooks' context pointer.
final class EventSink: @unchecked Sendable {
    let emit: @Sendable ([UInt8]) -> Void
    init(_ emit: @escaping @Sendable ([UInt8]) -> Void) { self.emit = emit }
}

private let eventHook: @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UInt8>, Int) -> Void = { ctx, bytes, count in
    guard let ctx = unsafe ctx else { return }
    let sink = unsafe Unmanaged<EventSink>.fromOpaque(ctx).takeUnretainedValue()
    sink.emit(unsafe Array(UnsafeBufferPointer(start: bytes, count: count)))
}

/// The hot JIT's set-up, step 1 (docs/modules/jit-setup.md): the second
/// half of a JIT's set-up, made by the compiler (`JitSetup.apply` in
/// KajoAOT) and run by the host that loads the image, on its own load, after
/// the load and before the VM is made (`Headless.afterLoad`). `mode` is what
/// the engine is called until the second half refuses; `refused` says it did
/// (the VM then runs interpreted).
public final class NativeAfterLoad: @unchecked Sendable {
    /// `hot`, `all` or `product`.
    public let mode: String
    package typealias Body = (Image, inout Headless.Options) -> Bool
    private let body: Body
    private let lock = NSLock()
    private var answered: Bool? = nil

    package init(mode: String, _ body: @escaping Body) {
        self.mode = mode
        self.body = body
    }

    /// The second half ran and gave no compile thread.
    public var refused: Bool { lock.withLock { answered == false } }

    /// Where an image may be saved, step 0c: the second half's own state.
    /// `asked` until a host ran it (after the run, a host that made no VM:
    /// it never ran), `had` when it gave the compile thread, `refused`.
    public enum State: String, Sendable { case asked, had, refused }
    public var state: State { lock.withLock { answered.map { $0 ? .had : .refused } ?? .asked } }

    /// Runs the second half on `image`: true when `options` now carry the
    /// compile thread.
    package func run(_ image: Image, _ options: inout Headless.Options) -> Bool {
        let ok = body(image, &options)
        lock.withLock { answered = ok }
        return ok
    }

    /// A host that wraps the second half (an app's launch trace): `before`
    /// and `after` around it, on the host's thread.
    package func wrapped(before: @escaping () -> Void, after: @escaping (Bool) -> Void) -> NativeAfterLoad {
        NativeAfterLoad(mode: mode) { [self] image, o in
            before()
            let ok = run(image, &o)
            after(ok)
            return ok
        }
    }
}

/// The hot JIT's set-up, step 1 (docs/modules/jit-setup.md): the image
/// loads and the walks of every method's facts a launch makes, counted on
/// the thread that makes them while a test counts (`counting`), so that a
/// test reads its own set-up's and not the process's (tests run side by
/// side, each on its own thread). Each host's load counts one, and so does
/// a set-up's own load (`JitSetups.make`'s, before this module); a walk of
/// the facts counts one. Nothing counts on a thread nobody counts on.
public final class ImageLoadTally: @unchecked Sendable {
    public private(set) var loads = 0
    public private(set) var facts = 0
    private static let key = "kajo.imageLoadTally"

    /// Runs `body` on this thread, counting what it loads.
    public static func counting<T>(_ body: () throws -> T) rethrows -> (T, ImageLoadTally) {
        let tally = ImageLoadTally()
        let d = Thread.current.threadDictionary
        let previous = d[key]
        d[key] = tally
        defer { d[key] = previous }
        return (try body(), tally)
    }

    private static var current: ImageLoadTally? { Thread.current.threadDictionary[key] as? ImageLoadTally }
    /// An image was loaded into an object memory on this thread.
    package static func load() { current?.loads += 1 }
    /// Every method's facts were walked on this thread.
    package static func walkedFacts() { current?.facts += 1 }
}
