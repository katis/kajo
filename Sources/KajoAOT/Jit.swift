import Foundation
import KajoVM

// Serving under the JIT, step 1 (docs/modules/jit-serving.md): the one
// place a JIT's set-up is made. What `kajo`'s `jitBeforeStart` did after its
// option checks (the image's facts, the memory front's symbols and its
// interface, the region, unit 0, the compile thread's configuration) is here,
// as a value or a refusal with its word and its lines, and nothing here
// exits: `kajo run`, `kajo test`, their defaults, a serving `kajo` and the
// tests call it, and a host in an app will.
//
// What it reads of the environment (the caller hands it in, so a test sets
// its thresholds without touching the process's): KAJO_COMPILE_REGION_MIB
// and KAJO_COMPILE_REFUSE=1 (a region of its own, or one the system
// refuses), KAJO_JIT_BATCH (32), KAJO_JIT_HOLD_US (0), KAJO_JIT_TICKS (64),
// KAJO_JIT_CALLS (256), KAJO_JIT_GATHER_US (2000) and KAJO_JIT_ENTRY=0 (the
// interpreter's entry off), as part 3a has them.

/// Why a JIT's set-up gave no compile thread. A default falls back to the
/// interpreter with `word` on its summary and `line` in its sentence; an
/// explicit `--jit` prints `message` and stops with `exitCode`, or, when
/// `goesOn` (a region the system refused or that is full), prints it and
/// runs interpreted.
package struct JitRefusal: Error, Sendable, Equatable {
    /// One word (`no-lowering`, `refused`, `full`, `release-image`, ...).
    package var word: String
    /// A clause for the default's line ("no lowering was found (...)").
    package var line: String
    /// The explicit option's line, after `kajo: --jit: `.
    package var message: String
    /// The explicit option's exit status (1 or 2) when it stops.
    package var exitCode: Int32
    /// The explicit option runs interpreted after its line.
    package var goesOn: Bool = false
}

/// A JIT's set-up: the compile thread's configuration, unit 0 (a batch of no
/// method compiled into memory) with its owner unless a module file was
/// given as unit 0, and the region a test or a setting asked for.
package struct JitSetup {
    package var config: NativeJitConfig
    package var unit0: NativeModule?
    package var owner: NativeCodeOwner?
    package var region: CodeRegion?

    /// Hands it to a VM's options: the configuration, and unit 0 with its
    /// owner when one was made here.
    package func apply(to options: inout Headless.Options) {
        if let unit0 {
            options.native = unit0
            options.nativeCode = owner
        }
        options.jit = config
    }
}

package enum JitSetups {
    /// The modes `--jit` takes besides `off`.
    package static let modes = ["all", "product", "hot"]

    /// The JIT's set-up for `mode` (`all`, `product` or `hot`) over the image
    /// `bytes` (or the kasm `files`). `hasUnit0`: a module file given with
    /// `--native` is unit 0 (none is made here). `seam` (KAJO_JIT_DEFAULT_SEAM,
    /// read by a default only): `interface` or `full`, the two causes no
    /// environment of a real run makes. `library`: the lowering's library to
    /// use (nil: where `AOTLowering.entry` finds it).
    package static func make(mode name: String, image bytes: [UInt8]?, files: [(path: String, text: String)] = [],
                             hasUnit0: Bool = false, environment env: [String: String] = ProcessInfo.processInfo.environment,
                             seam: String? = nil, library: String? = nil) -> Result<JitSetup, JitRefusal> {
        let mode: CompileMode
        switch name {
        case "hot": mode = .all
        case "all": mode = .all
        case "product": mode = .product
        default:
            return .failure(JitRefusal(word: "mode", line: "--jit takes all, product or hot, not \(name)",
                                       message: "takes all, product or hot, not \(name)", exitCode: 2))
        }
        if bytes.map({ Headless.isReleaseImage($0) == true }) ?? false {
            return .failure(JitRefusal(word: "release-image", line: "the image is a release image",
                                       message: "a release image is not compiled in the process (the tier serves development images)", exitCode: 1))
        }
        // The settings first: a bad one is the option's fault, before any
        // work (a default falls back on it with its line).
        func setting(_ key: String, _ preset: Int, _ range: ClosedRange<Int>) -> Result<Int, JitRefusal> {
            guard let v = env[key] else { return .success(preset) }
            guard let n = Int(v), range.contains(n) else {
                let why = "\(key): a number from \(range.lowerBound) to \(range.upperBound), not \(v)"
                return .failure(JitRefusal(word: "setting", line: why, message: why, exitCode: 2))
            }
            return .success(n)
        }
        let ticks: Int, calls: Int, gather: Int
        switch (setting("KAJO_JIT_TICKS", 64, 1...1_000_000), setting("KAJO_JIT_CALLS", 256, 1...65535),
                setting("KAJO_JIT_GATHER_US", 2000, 0...1_000_000)) {
        case (.success(let a), .success(let b), .success(let c)): (ticks, calls, gather) = (a, b, c)
        case (.failure(let e), _, _), (_, .failure(let e), _), (_, _, .failure(let e)): return .failure(e)
        }
        let image: Image
        switch Headless.imageForNative(files: files, image: bytes) {
        case .success(let im): image = im
        case .failure(let f):
            return .failure(JitRefusal(word: "image", line: "the image cannot be read for compiling (\(f))", message: "\(f)", exitCode: 1))
        }
        let infos = image.nativeMethodInfos()
        let (n, t, f, specials) = (image.nilOop, image.trueOop, image.falseOop, image.nativeSpecialSelectors)
        image.close()
        var chosen: Set<NativeHashKey>? = nil
        if mode == .product, let subset = mode.options.subset {
            chosen = Set(subset.select(infos, specialSelectors: specials).map { NativeHashKey($0.hash) })
        }
        var region: CodeRegion? = nil
        let refuse = env["KAJO_COMPILE_REFUSE"] == "1"
        if let mib = env["KAJO_COMPILE_REGION_MIB"].flatMap({ Int($0) }) ?? (refuse ? 1024 : nil) {
            guard let r = CodeRegion.make(bytes: mib << 20, refuse: refuse, library: library) else {
                return .failure(JitRefusal(word: "region", line: "KAJO_COMPILE_REGION_MIB=\(mib) asks for no region it can have",
                                           message: "KAJO_COMPILE_REGION_MIB: a region of 1 to 2048 MiB (and the lowering built), not \(mib)",
                                           exitCode: 2))
            }
            region = r
        }
        guard let lower = unsafe AOTLowering.memorySymbol("kajo_lower_memory", library: library),
              let release = unsafe AOTLowering.memorySymbol("kajo_lower_memory_release", library: library),
              let abiAt = unsafe AOTLowering.memorySymbol("kajo_lower_memory_abi", library: library) else {
            let found = (library.map { LoweringEntry.library($0) } ?? AOTLowering.entry()) != nil
            if found {
                return .failure(JitRefusal(word: "no-memory-front", line: "the lowering found has no memory front (kajo_lower_memory)",
                                           message: "the lowering has no memory front (kajo_lower_memory)", exitCode: 1))
            }
            let why = library.map { "the lowering's library \($0) cannot be loaded" } ?? AOTLowering.notFound(environment: env)
            return .failure(JitRefusal(word: "no-lowering", line: "no lowering was found (\(why))", message: why, exitCode: 1))
        }
        typealias AbiFn = @convention(c) () -> UInt32
        guard unsafe unsafeBitCast(abiAt, to: AbiFn.self)() == AOTLowering.memoryABI, seam != "interface" else {
            let why = "the lowering's memory front speaks another interface than this kajo's"
            return .failure(JitRefusal(word: "interface", line: why, message: why, exitCode: 1))
        }
        // Unit 0: a module file given with --native, else a batch of no method.
        var unit0: NativeModule? = nil, owner: NativeCodeOwner? = nil
        if !hasUnit0 {
            let (module, o, report) = AOTLowering.memory([], nilOop: n, trueOop: t, falseOop: f, specialSelectors: specials,
                                                         options: mode.options, region: region, library: library)
            if seam == "full" {
                o?.end()
                return .failure(JitRefusal(word: MemoryCause.full.rawValue, line: "its first unit was not made: the code region is full (KAJO_JIT_DEFAULT_SEAM)",
                                           message: "the code region is full (KAJO_JIT_DEFAULT_SEAM)", exitCode: 1, goesOn: true))
            }
            if let cause = report.cause {
                return .failure(JitRefusal(word: cause.rawValue, line: "its first unit was not made: \(report.message)",
                                           message: report.message, exitCode: 1, goesOn: cause.goesOn))
            }
            unit0 = module
            owner = o
        }
        let config = unsafe NativeJitConfig(mode: name, chosen: chosen, flags: AOTLowering.flags(mode.options) & ~UInt64(1),
                                            batch: env["KAJO_JIT_BATCH"].flatMap { Int($0) } ?? 32, lower: lower, release: release,
                                            region: region?.pointer, holdUs: env["KAJO_JIT_HOLD_US"].flatMap { Int($0) } ?? 0,
                                            ticks: ticks, calls: calls, entry: env["KAJO_JIT_ENTRY"] != "0", gatherUs: gather)
        // The seam's region lives as long as the process (the VM's units lie
        // in it until the VM's end).
        if let region { _ = unsafe Unmanaged.passRetained(region) }
        return .success(JitSetup(config: config, unit0: unit0, owner: owner, region: region))
    }
}
