import Foundation
import KajoVM

// Serving under the JIT, step 1 (docs/modules/jit-serving.md): the one
// place a JIT's set-up is made. What `kajo`'s `jitBeforeStart` did after its
// option checks (the memory front's symbols and its interface, the region,
// unit 0, the compile thread's configuration) is here, as a value or a
// refusal with its word and its lines, and nothing here exits: `kajo run`,
// `kajo test`, their defaults, a serving `kajo`, the apps (`KajoAppJit`) and
// the tests call it.
//
// The hot JIT's set-up (docs/modules/jit-setup.md, step 1): the set-up is
// made in two halves, and the host's own load of the image is the only
// load. `make` is the first half: everything that needs no image (the mode,
// the release flag from the header's bytes, the settings, the region's
// record, the memory front and its interface), each refusal as it was.
// `JitSetup.apply` hands the second half to the options
// (`Headless.Options.jitAfterLoad`), which each host runs on its own loaded
// image after the load and before the VM is made, on the thread that makes
// the VM: unit 0 from the image's nil, true and false, and for `product`
// the methods' facts and the chosen subset. A refusal there (the region
// refused or full, the lowering failing on unit 0) leaves the options
// interpreted; `onRefusal` is told on that thread before the VM is made
// (`kajo` prints its line there, or stops), and `refusal` keeps it.
//
// What it reads of the environment (the caller hands it in, so a test sets
// its thresholds without touching the process's): KAJO_COMPILE_REGION_MIB
// and KAJO_COMPILE_REFUSE=1 (a region of its own, or one the system
// refuses), KAJO_JIT_BATCH (32), KAJO_JIT_HOLD_US (0), KAJO_JIT_TICKS (64),
// KAJO_JIT_CALLS (256), KAJO_JIT_GATHER_US (2000) and KAJO_JIT_ENTRY=0 (the
// interpreter's entry off), as part 3a has them; KAJO_JIT_INLINE (0 or 1:
// inlined sends off or on, inlined sends part 1b); since this module also
// KAJO_JIT_UNIT0_FAIL=1 (a seam: unit 0's lowering fails, the cause
// `lowering`, explicit and default alike) and KAJO_JIT_BROKEN=nosecondhalf
// (the broken variant: the options get the compile thread with no second
// half and so no unit 0, which the VM's configuration refuses with its line).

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

/// A JIT's set-up after its first half: what the second half needs, and,
/// once a host ran it, what it answered.
@safe package final class JitSetup: @unchecked Sendable {
    let name: String
    let mode: CompileMode
    let hasUnit0: Bool
    let seam: String?
    let library: String?
    package let region: CodeRegion?
    let lower: UnsafeRawPointer, release: UnsafeRawPointer
    let ticks: Int, calls: Int, gather: Int, batch: Int, holdUs: Int
    let entry: Bool
    /// Inlined sends, part 1b: KAJO_JIT_INLINE (0 off, 1 on, unset the
    /// default, `NativeJitConfig.inlineByDefault`).
    let inline: Bool
    /// Inlined sends, part 2: KAJO_JIT_SPECIAL_FORMS and
    /// KAJO_JIT_SPECIAL_SENDS (0 off, 1 on, unset the defaults,
    /// `NativeJitConfig.specialFormsByDefault` and `specialSendsByDefault`).
    var specialForms = NativeJitConfig.specialFormsByDefault
    var specialSends = NativeJitConfig.specialSendsByDefault
    /// Inlined sends, part 3: KAJO_JIT_PRIM_FORMS (0 off, 1 on, unset
    /// `NativeJitConfig.primFormsByDefault`).
    var primForms = NativeJitConfig.primFormsByDefault
    /// Step 3: KAJO_JIT_EXEC_FORMS.
    var execForms = NativeJitConfig.execFormsByDefault
    /// Step 4: KAJO_JIT_BLOCKS.
    var blocksWithMethod = NativeJitConfig.blocksWithMethodByDefault
    /// Inlined sends, part 4: KAJO_JIT_ALLOC_FORMS and KAJO_JIT_ALLOC_PRIMS.
    var allocForms = NativeJitConfig.allocFormsByDefault
    var allocPrims = NativeJitConfig.allocPrimsByDefault
    let failUnit0: Bool
    let broken: Bool

    private let lock = NSLock()
    private var _refusal: JitRefusal? = nil
    /// The second half's refusal, once a host ran it (nil before, and when
    /// it gave the options the compile thread).
    package var refusal: JitRefusal? { lock.withLock { _refusal } }
    /// Told of a refusal of the second half, on the host's thread, after the
    /// load and before the VM is made: `kajo` prints the default's line or
    /// the explicit option's there, or stops.
    package var onRefusal: ((JitRefusal) -> Void)?

    init(name: String, mode: CompileMode, hasUnit0: Bool, seam: String?, library: String?, region: CodeRegion?,
         lower: UnsafeRawPointer, release: UnsafeRawPointer, ticks: Int, calls: Int, gather: Int, batch: Int,
         holdUs: Int, entry: Bool, inline: Bool, failUnit0: Bool, broken: Bool) {
        self.name = name
        self.mode = mode
        self.hasUnit0 = hasUnit0
        self.seam = seam
        self.library = library
        self.region = region
        unsafe self.lower = lower
        unsafe self.release = release
        self.ticks = ticks
        self.calls = calls
        self.gather = gather
        self.batch = batch
        self.holdUs = holdUs
        self.entry = entry
        self.inline = inline
        self.failUnit0 = failUnit0
        self.broken = broken
    }

    /// Hands the second half to a VM's options: the host that loads the
    /// image runs it (`Headless.Options.jitAfterLoad`). Under the broken
    /// variant the compile thread's configuration goes in at once, with no
    /// unit 0.
    package func apply(to options: inout Headless.Options) {
        if broken {
            options.jit = config(chosen: nil)
            return
        }
        options.jitAfterLoad = NativeAfterLoad(mode: name) { [self] image, o in secondHalf(image, &o) }
    }

    /// The compile thread's configuration.
    func config(chosen: Set<NativeHashKey>?) -> NativeJitConfig {
        unsafe NativeJitConfig(mode: name, chosen: chosen, flags: AOTLowering.flags(mode.options) & ~UInt64(1),
                               batch: batch, lower: lower, release: release, region: region?.pointer, holdUs: holdUs,
                               ticks: ticks, calls: calls, entry: entry, gatherUs: gather, inline: inline,
                               specialForms: specialForms, specialSends: specialSends,
                               tally: ProcessInfo.processInfo.environment["KAJO_JIT_TALLY"] == "1",
                               primForms: primForms, execForms: execForms, blocksWithMethod: blocksWithMethod,
                               allocForms: allocForms, allocPrims: allocPrims)
    }

    /// The second half, on the host's loaded image: true when the options
    /// now carry the compile thread (and unit 0 when one was made here).
    func secondHalf(_ image: Image, _ o: inout Headless.Options) -> Bool {
        let specials = image.nativeSpecialSelectors
        var chosen: Set<NativeHashKey>? = nil
        if mode == .product, let subset = mode.options.subset {
            let infos = image.nativeMethodInfos()
            ImageLoadTally.walkedFacts()
            chosen = Set(subset.select(infos, specialSelectors: specials).map { NativeHashKey($0.hash) })
        }
        // Unit 0: a module file given with --native, else a batch of no method.
        var unit0: NativeModule? = nil, owner: NativeCodeOwner? = nil
        if !hasUnit0 {
            let (module, made, report) = AOTLowering.memory([], nilOop: image.nilOop, trueOop: image.trueOop, falseOop: image.falseOop,
                                                            specialSelectors: specials, options: mode.options, region: region, library: library)
            if seam == "full" {
                made?.end()
                return refused(JitRefusal(word: MemoryCause.full.rawValue, line: "its first unit was not made: the code region is full (KAJO_JIT_DEFAULT_SEAM)",
                                          message: "the code region is full (KAJO_JIT_DEFAULT_SEAM)", exitCode: 1, goesOn: true))
            }
            if failUnit0 {
                made?.end()
                let why = "the test seam fails its lowering (KAJO_JIT_UNIT0_FAIL)"
                return refused(JitRefusal(word: MemoryCause.lowering.rawValue, line: "its first unit was not made: \(why)",
                                          message: why, exitCode: 1))
            }
            if let cause = report.cause {
                return refused(JitRefusal(word: cause.rawValue, line: "its first unit was not made: \(report.message)",
                                          message: report.message, exitCode: 1, goesOn: cause.goesOn))
            }
            unit0 = module
            owner = made
        }
        if let unit0 {
            o.native = unit0
            o.nativeCode = owner
        }
        o.jit = config(chosen: chosen)
        return true
    }

    private func refused(_ r: JitRefusal) -> Bool {
        lock.withLock { _refusal = r }
        onRefusal?(r)
        return false
    }
}

package enum JitSetups {
    /// The modes `--jit` takes besides `off`.
    package static let modes = ["all", "product", "hot"]

    /// The first half of the JIT's set-up for `mode` (`all`, `product` or
    /// `hot`): `bytes` are the image's (its header is enough: the release
    /// flag is all that is read of them; nil for kasm `files`, which are
    /// not read here). `hasUnit0`: a module file given with `--native` is
    /// unit 0 (none is made). `seam` (KAJO_JIT_DEFAULT_SEAM, read by a
    /// default only): `interface` or `full`, the two causes no environment
    /// of a real run makes. `library`: the lowering's library to use (nil:
    /// where `AOTLowering.entry` finds it).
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
        // Inlined sends, part 1b: KAJO_JIT_INLINE, 0 or 1.
        let inline: Bool
        switch env["KAJO_JIT_INLINE"] {
        case nil: inline = NativeJitConfig.inlineByDefault
        case "0": inline = false
        case "1": inline = true
        case let v?:
            let why = "KAJO_JIT_INLINE: 0 or 1, not \(v)"
            return .failure(JitRefusal(word: "setting", line: why, message: why, exitCode: 2))
        }
        // Inlined sends, part 2: KAJO_JIT_SPECIAL_FORMS and
        // KAJO_JIT_SPECIAL_SENDS, 0 or 1.
        func switchSetting(_ key: String, _ preset: Bool) -> Result<Bool, JitRefusal> {
            switch env[key] {
            case nil: return .success(preset)
            case "0": return .success(false)
            case "1": return .success(true)
            case let v?:
                let why = "\(key): 0 or 1, not \(v)"
                return .failure(JitRefusal(word: "setting", line: why, message: why, exitCode: 2))
            }
        }
        let forms: Bool, sends: Bool
        switch (switchSetting("KAJO_JIT_SPECIAL_FORMS", NativeJitConfig.specialFormsByDefault),
                switchSetting("KAJO_JIT_SPECIAL_SENDS", NativeJitConfig.specialSendsByDefault)) {
        case (.success(let a), .success(let b)): (forms, sends) = (a, b)
        case (.failure(let e), _), (_, .failure(let e)): return .failure(e)
        }
        // Inlined sends, part 3: KAJO_JIT_PRIM_FORMS and KAJO_JIT_EXEC_FORMS,
        // 0 or 1.
        let primForms: Bool, execForms: Bool, blocks: Bool
        switch (switchSetting("KAJO_JIT_PRIM_FORMS", NativeJitConfig.primFormsByDefault),
                switchSetting("KAJO_JIT_EXEC_FORMS", NativeJitConfig.execFormsByDefault),
                switchSetting("KAJO_JIT_BLOCKS", NativeJitConfig.blocksWithMethodByDefault)) {
        case (.success(let a), .success(let b), .success(let c)): (primForms, execForms, blocks) = (a, b, c)
        case (.failure(let e), _, _), (_, .failure(let e), _), (_, _, .failure(let e)): return .failure(e)
        }
        // Inlined sends, part 4: KAJO_JIT_ALLOC_FORMS and KAJO_JIT_ALLOC_PRIMS.
        let allocForms: Bool, allocPrims: Bool
        switch (switchSetting("KAJO_JIT_ALLOC_FORMS", NativeJitConfig.allocFormsByDefault),
                switchSetting("KAJO_JIT_ALLOC_PRIMS", NativeJitConfig.allocPrimsByDefault)) {
        case (.success(let a), .success(let b)): (allocForms, allocPrims) = (a, b)
        case (.failure(let e), _), (_, .failure(let e)): return .failure(e)
        }
        let ticks: Int, calls: Int, gather: Int
        switch (setting("KAJO_JIT_TICKS", 64, 1...1_000_000), setting("KAJO_JIT_CALLS", 256, 1...65535),
                setting("KAJO_JIT_GATHER_US", 2000, 0...1_000_000)) {
        case (.success(let a), .success(let b), .success(let c)): (ticks, calls, gather) = (a, b, c)
        case (.failure(let e), _, _), (_, .failure(let e), _), (_, _, .failure(let e)): return .failure(e)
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
        // The seam's region lives as long as the process (the VM's units lie
        // in it until the VM's end).
        if let region { _ = unsafe Unmanaged.passRetained(region) }
        let setup = unsafe JitSetup(name: name, mode: mode, hasUnit0: hasUnit0, seam: seam, library: library, region: region,
                                    lower: lower, release: release, ticks: ticks, calls: calls, gather: gather,
                                    batch: env["KAJO_JIT_BATCH"].flatMap { Int($0) } ?? 32,
                                    holdUs: env["KAJO_JIT_HOLD_US"].flatMap { Int($0) } ?? 0,
                                    entry: env["KAJO_JIT_ENTRY"] != "0", inline: inline, failUnit0: env["KAJO_JIT_UNIT0_FAIL"] == "1",
                                    broken: env["KAJO_JIT_BROKEN"] == "nosecondhalf")
        setup.specialForms = forms
        setup.specialSends = sends
        setup.primForms = primForms
        setup.execForms = execForms
        setup.blocksWithMethod = blocks
        setup.allocForms = allocForms
        setup.allocPrims = allocPrims
        return .success(setup)
    }
}
