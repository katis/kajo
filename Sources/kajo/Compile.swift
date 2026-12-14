import Foundation
import KajoAOT
import KajoVM

// The native tier, compiling in the process, part 2a
// (docs/modules/native-tier-compile.md): `kajo run --compile all|product`
// and `kajo test --compile all|product` lower the image's methods into
// memory of this process before the program starts (Sources/KajoAOT/
// Memory.swift) and hand the VM the module and its owner, which the VM
// ends at its end. A refused or full region is one line on the standard
// error, `compileRefused=` on the run line, and the run goes on
// interpreted; every other failure stops `kajo` with its line.
//
// Two environment variables reach the region for a run by hand:
// KAJO_COMPILE_REGION_MIB, a region of that many MiB of its own in place
// of the process's 1024 (a small one fills); KAJO_COMPILE_REFUSE=1, the
// test seam's region whose mapping is refused as a hardened process's is.

/// What `--compile` and `--compile-verify` asked for.
struct CompileRequest {
    var mode: CompileMode? = nil
    var verify = false

    /// `--compile <value>`: the mode, or the option's line and exit 2.
    mutating func take(_ value: String) {
        switch CompileMode.parse(value) {
        case .success(let m): mode = m
        case .failure(let e): fail("kajo: \(e.reason)")
        }
    }
}

/// Compile before the start, as `request` asks, the image of `files` or
/// `image`; sets `options.native`, `options.nativeCode` and the run
/// line's fields. Nothing when no mode was asked for.
func compileBeforeStart(_ request: CompileRequest, files: [(path: String, text: String)], image bytes: [UInt8]?,
                        serving: Bool = false, options: inout Headless.Options) {
    guard let mode = request.mode else { return }
    if let why = CompileMode.refusal(native: options.native != nil, serving: serving,
                                     releaseImage: bytes.map { Headless.isReleaseImage($0) == true } ?? false) {
        fail("kajo: \(why)", why.contains("release image") ? 1 : 2)
    }
    let t0 = Date()
    let image: Image
    switch Headless.imageForNative(files: files, image: bytes) {
    case .success(let im): image = im
    case .failure(let f): fail("kajo: --compile: \(f)", 1)
    }
    let infos = image.nativeMethodInfos()
    let (n, t, f, specials) = (image.nilOop, image.trueOop, image.falseOop, image.nativeSpecialSelectors)
    image.close()
    let imageMs = Date().timeIntervalSince(t0) * 1000
    let env = ProcessInfo.processInfo.environment
    var region: CodeRegion? = nil
    let refuse = env["KAJO_COMPILE_REFUSE"] == "1"
    if let mib = env["KAJO_COMPILE_REGION_MIB"].flatMap({ Int($0) }) ?? (refuse ? 1024 : nil) {
        guard let r = CodeRegion.make(bytes: mib << 20, refuse: refuse) else {
            fail("kajo: --compile: KAJO_COMPILE_REGION_MIB: a region of 1 to 2048 MiB (and the lowering built), not \(mib)")
        }
        region = r
    }
    let (module, owner, report) = AOTLowering.memory(infos, nilOop: n, trueOop: t, falseOop: f, specialSelectors: specials,
                                                     options: mode.options, verify: request.verify, region: region)
    options.nativeCompileReport = AOTLowering.compileFields(mode, report, imageMs: imageMs)
    for d in report.declinedReasons { FileHandle.standardError.write("declined: \(d)\n".data(using: .utf8)!) }
    if let cause = report.cause {
        guard cause.goesOn else { fail("kajo: --compile: \(report.message)", 1) }
        FileHandle.standardError.write("kajo: --compile: \(report.message); the run goes on interpreted\n".data(using: .utf8)!)
        return
    }
    options.native = module
    options.nativeCode = owner
}

// The native tier, compiling in the process, part 2c
// (docs/modules/native-tier-compile.md, "Part 2c: the compile thread"):
// `kajo run|test --jit all|product` starts the program interpreted and a
// thread of the VM compiles its methods into memory while it runs. Before
// the start kajo compiles a batch of no method (unit 0: the trampoline and
// the shared functions), or takes a module file given with --native as unit
// 0 (its methods bound at start, the rest compiled), and hands the VM the
// lowering's memory front. `all` asks for every method, `product` for the
// methods `kajo aot`'s subset rule chooses (by content). A refused or full
// region is a line and the run goes on interpreted; a region that fills
// while the program runs stops the compiling with a line at the end, and
// the program goes on. Not beside --compile (refused: two ways to the same
// code in one process), not for a release image, not with --bind-late.
// Since serving under the JIT (docs/modules/jit-serving.md) a serving kajo
// takes it, and the set-up is Sources/KajoAOT/Jit.swift's. KAJO_JIT_BATCH (32) and KAJO_JIT_HOLD_US (0) for runs
// by hand; KAJO_COMPILE_REGION_MIB and KAJO_COMPILE_REFUSE=1 as for
// --compile.
//
// Part 3a (docs/modules/native-tier-compile.md, "Part 3a: what is hot, and
// the interpreter's entry"): `--jit hot` asks for nothing at the start; the
// workers ask for what they spend their time in (Sources/KajoVM/Native/
// NativeHot.swift), lowered with `all`'s options. Under every `--jit` mode
// the interpreter enters compiled code at a send to a bound method. For runs
// by hand and the measurements: KAJO_JIT_TICKS (64) and KAJO_JIT_CALLS
// (256), the thresholds; KAJO_JIT_ENTRY=0, the entry off; KAJO_JIT_GATHER_US
// (2000), how long the compile thread gathers requests for a batch that is
// not full.

/// What `--jit` asked for.
struct JitRequest {
    /// `all`, `product` or `hot`; the lowering's options are `all`'s for
    /// `hot` (a hot method is not a size lever's).
    var name: String? = nil
    var mode: CompileMode? = nil
    /// `--jit off` (docs/modules/loop-pin-hot-default.md, step 3): the
    /// interpreter, named; `kajo test`'s default is not taken.
    var off = false

    mutating func take(_ value: String) {
        if value == "off" {
            name = nil
            mode = nil
            off = true
            return
        }
        off = false
        if value == "hot" {
            name = value
            mode = .all
            return
        }
        guard let m = CompileMode(rawValue: value) else {
            fail("kajo: --jit takes all (every method), product (kajo aot's subset rule), hot (what the program spends its time in) or off (the interpreter), not \(value)")
        }
        name = value
        mode = m
    }
}

// The hot JIT as `kajo test`'s default (docs/modules/loop-pin-hot-default.md,
// step 3; the owner's answer of 2026-12-11, decision 105). `kajo test` with
// no `--jit`, `--compile`, `--native` or `--bind-late` runs as `--jit hot` on
// macOS when the image is a development image and the lowering is found
// with a memory front of this kajo's interface. Otherwise it runs
// interpreted: a release image and another system quietly (the interpreter
// is their default), every other reason with one line on the standard error
// that says why; a default never fails a run that passes interpreted. An
// explicit `--jit` keeps its refusals. `kajo run` stays interpreted by
// default (the kernels, the goldens and the A/B measure the interpreter).

/// `--jit off` beside an option that asks for compiled code: its line and
/// exit 2.
func refuseJitOff(_ jit: JitRequest, compile: CompileRequest, options: Headless.Options) {
    if jit.off, compile.mode != nil || options.native != nil {
        fail("kajo: --jit off names the interpreter: not with --compile or --native", 2)
    }
}

/// What runs a program: the run line's and `kajo test`'s `engine=`
/// (`Headless.Options.engine`, which a serving target says too).
func engineName(_ options: Headless.Options) -> String { options.engine }

/// Why `kajo test`'s default did not run the hot JIT, as one word for the
/// summary line (`fallback=`); nil when it did, or when no default was
/// taken. The hot JIT's set-up (docs/modules/jit-setup.md, step 1): a class,
/// since the set-up's second half runs in the host's load, after
/// `jitByDefault` returned, and can still fall back there; read it after
/// the host made its VM.
final class JitDefault {
    /// The default was taken (no engine option was given).
    var taken = false
    /// The word for the summary line when the default fell back.
    var fallback: String? = nil
    init(taken: Bool = false) { self.taken = taken }
}

/// `kajo test`'s default: `--jit hot` when it can be had, else the
/// interpreter and, for a reason other than a release image or another
/// system, the line that says why. Nothing when an engine option was given.
/// Since serving under the JIT (docs/modules/jit-serving.md, step 2) a
/// serving `kajo run` takes the same default (`serving`), with its own
/// sentence: a default never stops a target that would have served.
func jitByDefault(_ jit: JitRequest, compile: CompileRequest, image bytes: [UInt8], serving: Bool = false,
                  options: inout Headless.Options) -> JitDefault {
    guard jit.mode == nil, !jit.off, compile.mode == nil, options.native == nil, options.nativeUnits.isEmpty, !options.bindLate else {
        return JitDefault()
    }
    let d = JitDefault(taken: true)
    #if os(macOS)
    if Headless.isReleaseImage(bytes) == true { return d }
    var hot = JitRequest()
    hot.take("hot")
    // The same line and word whether the first half refused here or the
    // second half in the host's load (docs/modules/jit-setup.md, step 1).
    let fellBack: (JitFallback) -> Void = { why in
        d.fallback = why.word
        let line = serving
            ? "kajo run: the default engine of a serving kajo is the hot JIT, and \(why.line); it serves interpreted (--jit off names the interpreter)"
            : "kajo test: the default engine is the hot JIT, and \(why.line); the tests run interpreted (--jit off names the interpreter)"
        FileHandle.standardError.write((line + "\n").data(using: .utf8)!)
    }
    if let why = jitBeforeStart(hot, compile: compile, files: [], image: bytes, byDefault: true, onDefaultRefusal: fellBack, options: &options) {
        fellBack(why)
    }
    #endif
    return d
}

/// Why a default `--jit` did not start: a word for the summary line and a
/// clause for the standard error.
struct JitFallback {
    var word: String
    var line: String
}

/// Make the compile thread's configuration and its unit 0, as `request`
/// asks; nothing when no mode was asked for. The set-up itself is
/// `JitSetups.make` (Sources/KajoAOT/Jit.swift, serving under the JIT, step
/// 1); here are the option checks and what a refusal does. `byDefault` (a
/// default: `kajo test`'s, step 3 of docs/modules/loop-pin-hot-default.md,
/// and a serving `kajo run`'s, step 2 of docs/modules/jit-serving.md): every
/// refusal is answered, nothing is set and the run goes on interpreted;
/// otherwise each one stops `kajo` with its line, or (a refused or full
/// region) says it and goes on interpreted.
///
/// The hot JIT's set-up (docs/modules/jit-setup.md, step 1): `JitSetups.make`
/// is the first half; the second (unit 0, and the facts for `product`) runs
/// in the host's own load of the image, before its VM is made, and a refusal
/// there does what a refusal here does: for a default `onDefaultRefusal` is
/// told (its line and word), else the line and an interpreted run when it
/// goes on, else `kajo` stops with its exit status before anything runs or
/// serves.
@discardableResult
func jitBeforeStart(_ request: JitRequest, compile: CompileRequest, files: [(path: String, text: String)], image bytes: [UInt8]?,
                    byDefault: Bool = false, onDefaultRefusal: ((JitFallback) -> Void)? = nil,
                    options: inout Headless.Options) -> JitFallback? {
    guard let name = request.name, request.mode != nil else { return nil }
    if compile.mode != nil { fail("kajo: --jit and --compile: the compile thread and code compiled before the start do not share a run", 2) }
    if options.bindLate { fail("kajo: --jit binds no module late (--bind-late is the module files' vehicle)", 2) }
    if !options.nativeUnits.isEmpty { fail("kajo: --jit takes one module file at most (its unit 0)", 2) }
    let env = ProcessInfo.processInfo.environment
    // KAJO_JIT_DEFAULT_SEAM=interface|full: the two causes no environment
    // of a real run makes for the default (TestEngineTests); read by the
    // default only.
    switch JitSetups.make(mode: name, image: bytes, files: files, hasUnit0: options.native != nil, environment: env,
                          seam: byDefault ? env["KAJO_JIT_DEFAULT_SEAM"] : nil) {
    case .success(let setup):
        setup.onRefusal = { r in
            if byDefault {
                onDefaultRefusal?(JitFallback(word: r.word, line: r.line))
                return
            }
            if r.goesOn {
                FileHandle.standardError.write("kajo: --jit: \(r.message); the run goes on interpreted\n".data(using: .utf8)!)
                return
            }
            fail("kajo: --jit: \(r.message)", r.exitCode)
        }
        setup.apply(to: &options)
        return nil
    case .failure(let r):
        if byDefault { return JitFallback(word: r.word, line: r.line) }
        if r.goesOn {
            FileHandle.standardError.write("kajo: --jit: \(r.message); the run goes on interpreted\n".data(using: .utf8)!)
            return nil
        }
        fail("kajo: --jit: \(r.message)", r.exitCode)
    }
}

/// The line that says why the compile thread stopped compiling, from the
/// run line's or the native event's `jitStopped`.
func jitStoppedLine(_ cause: String?) {
    guard let cause, cause != "-" else { return }
    let why = ["full": "the code region is full", "refused": "the code region was refused", "spans": "the resume table is full",
               "slots": "every unit slot is used"][cause] ?? cause
    FileHandle.standardError.write("kajo: --jit: \(why); compiling stopped and the program went on\n".data(using: .utf8)!)
}

/// Inlined sends, part 2, step 0, item 3 (docs/modules/inlined-sends.md):
/// where a launch's memory is, read at its end when `KAJO_MEMORY_LINE=1`:
/// the process's footprint now and at its peak and its resident size
/// (`proc_pid_rusage`), the allocator's bytes in use and allocated over
/// every zone (`malloc_zone_statistics`), and the process's code region:
/// each half's high-water mark and the bytes of it resident (`mincore`).
/// No system tool. One line on the standard error, or nothing.
func memoryLine(_ prefix: String) {
    guard ProcessInfo.processInfo.environment["KAJO_MEMORY_LINE"] == "1" else { return }
    var f = "footprint=- peakFootprint=- resident=-"
    #if canImport(Darwin)
    var ri = rusage_info_v4()
    let rc = withUnsafeMutablePointer(to: &ri) { p in
        unsafe p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { unsafe proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    if rc == 0 {
        f = "footprint=\(ri.ri_phys_footprint) peakFootprint=\(ri.ri_lifetime_max_phys_footprint) resident=\(ri.ri_resident_size)"
    }
    var ms = malloc_statistics_t()
    unsafe malloc_zone_statistics(nil, &ms)
    f += " mallocInUse=\(ms.size_in_use) mallocAllocated=\(ms.size_allocated) mallocBlocks=\(ms.blocks_in_use)"
    #endif
    let r = RegionStats.process()
    f += " regionCodeHigh=\(r.codeHigh) regionDataHigh=\(r.dataHigh) regionCodeResident=\(r.codeResident)"
        + " regionDataResident=\(r.dataResident) regionCodeBlocks=\(r.codeBlocks) regionDataBlocks=\(r.dataBlocks)"
    FileHandle.standardError.write("\(prefix): memory \(f)\n".data(using: .utf8)!)
}
