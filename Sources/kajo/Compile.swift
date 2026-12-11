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
// code in one process), not while serving, not for a release image, not
// with --bind-late. KAJO_JIT_BATCH (32) and KAJO_JIT_HOLD_US (0) for runs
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

    mutating func take(_ value: String) {
        if value == "hot" {
            name = value
            mode = .all
            return
        }
        guard let m = CompileMode(rawValue: value) else {
            fail("kajo: --jit takes all (every method), product (kajo aot's subset rule) or hot (what the program spends its time in), not \(value)")
        }
        name = value
        mode = m
    }
}

/// Make the compile thread's configuration and its unit 0, as `request`
/// asks; nothing when no mode was asked for.
func jitBeforeStart(_ request: JitRequest, compile: CompileRequest, files: [(path: String, text: String)], image bytes: [UInt8]?,
                    serving: Bool = false, options: inout Headless.Options) {
    guard let mode = request.mode else { return }
    if compile.mode != nil { fail("kajo: --jit and --compile: the compile thread and code compiled before the start do not share a run", 2) }
    if serving { fail("kajo: --jit does not serve yet: a serving kajo compiles nothing (the native tier's next parts)", 2) }
    if options.bindLate { fail("kajo: --jit binds no module late (--bind-late is the module files' vehicle)", 2) }
    if !options.nativeUnits.isEmpty { fail("kajo: --jit takes one module file at most (its unit 0)", 2) }
    if bytes.map({ Headless.isReleaseImage($0) == true }) ?? false {
        fail("kajo: --jit: a release image is not compiled in the process (the tier serves development images)", 1)
    }
    let image: Image
    switch Headless.imageForNative(files: files, image: bytes) {
    case .success(let im): image = im
    case .failure(let f): fail("kajo: --jit: \(f)", 1)
    }
    let infos = image.nativeMethodInfos()
    let (n, t, f, specials) = (image.nilOop, image.trueOop, image.falseOop, image.nativeSpecialSelectors)
    image.close()
    var chosen: Set<NativeHashKey>? = nil
    if mode == .product, let subset = mode.options.subset {
        chosen = Set(subset.select(infos, specialSelectors: specials).map { NativeHashKey($0.hash) })
    }
    let env = ProcessInfo.processInfo.environment
    var region: CodeRegion? = nil
    let refuse = env["KAJO_COMPILE_REFUSE"] == "1"
    if let mib = env["KAJO_COMPILE_REGION_MIB"].flatMap({ Int($0) }) ?? (refuse ? 1024 : nil) {
        guard let r = CodeRegion.make(bytes: mib << 20, refuse: refuse) else {
            fail("kajo: --jit: KAJO_COMPILE_REGION_MIB: a region of 1 to 2048 MiB (and the lowering built), not \(mib)")
        }
        region = r
    }
    guard let lower = unsafe AOTLowering.memorySymbol("kajo_lower_memory"),
          let release = unsafe AOTLowering.memorySymbol("kajo_lower_memory_release"),
          let abiAt = unsafe AOTLowering.memorySymbol("kajo_lower_memory_abi") else {
        fail("kajo: --jit: \(AOTLowering.entry() == nil ? AOTLowering.notFound() : "the lowering has no memory front (kajo_lower_memory)")", 1)
    }
    typealias AbiFn = @convention(c) () -> UInt32
    guard unsafe unsafeBitCast(abiAt, to: AbiFn.self)() == AOTLowering.memoryABI else {
        fail("kajo: --jit: the lowering's memory front speaks another interface than this kajo's", 1)
    }
    // Unit 0: a module file given with --native, else a batch of no method.
    if options.native == nil {
        let (module, owner, report) = AOTLowering.memory([], nilOop: n, trueOop: t, falseOop: f, specialSelectors: specials,
                                                         options: mode.options, region: region)
        if let cause = report.cause {
            guard cause.goesOn else { fail("kajo: --jit: \(report.message)", 1) }
            FileHandle.standardError.write("kajo: --jit: \(report.message); the run goes on interpreted\n".data(using: .utf8)!)
            return
        }
        options.native = module
        options.nativeCode = owner
    }
    let batch = env["KAJO_JIT_BATCH"].flatMap { Int($0) } ?? 32
    let hold = env["KAJO_JIT_HOLD_US"].flatMap { Int($0) } ?? 0
    func setting(_ name: String, _ preset: Int, _ range: ClosedRange<Int>) -> Int {
        guard let v = env[name] else { return preset }
        guard let n = Int(v), range.contains(n) else { fail("kajo: --jit: \(name): a number from \(range.lowerBound) to \(range.upperBound), not \(v)") }
        return n
    }
    let ticks = setting("KAJO_JIT_TICKS", 64, 1...1_000_000)
    let calls = setting("KAJO_JIT_CALLS", 256, 1...65535)
    let gather = setting("KAJO_JIT_GATHER_US", 2000, 0...1_000_000)
    let entry = env["KAJO_JIT_ENTRY"] != "0"
    options.jit = unsafe NativeJitConfig(mode: request.name ?? mode.rawValue, chosen: chosen,
                                         flags: AOTLowering.flags(mode.options) & ~UInt64(1),
                                         batch: batch, lower: lower, release: release, region: region?.pointer, holdUs: hold,
                                         ticks: ticks, calls: calls, entry: entry, gatherUs: gather)
    // The seam's region lives as long as the process (the VM's units lie
    // in it until the VM's end).
    if let region { _ = unsafe Unmanaged.passRetained(region) }
}

/// The line that says why the compile thread stopped compiling, from the
/// run line's or the native event's `jitStopped`.
func jitStoppedLine(_ cause: String?) {
    guard let cause, cause != "-" else { return }
    let why = ["full": "the code region is full", "refused": "the code region was refused", "spans": "the resume table is full",
               "slots": "every unit slot is used"][cause] ?? cause
    FileHandle.standardError.write("kajo: --jit: \(why); compiling stopped and the program went on\n".data(using: .utf8)!)
}
