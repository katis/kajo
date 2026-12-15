import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// AOT 1 (docs/modules/aot.md, Tests): the native engine in the tests. The
// lowering reads the very image a test loaded (so the oops it folds are
// the image's), its object is linked into a dylib by the clang first on
// PATH (the linker's driver; nothing is compiled) in a temporary directory
// and `dlopen`ed. A test that finds no library or no clang fails. Since the
// Release module's part 5 (docs/modules/cranelift-release-part-5.md) the
// lowering is the one producer; ThreadSanitizer sees none of its code.

enum NativeTest {
    /// Modules by the image's method hashes: two images with the same
    /// methods (and so the same oops folded) share one compiled module.
    private static let cache = Mutex<[String: NativeModule]>([:])

    /// AOT 2: the options every test module is made with: the product's
    /// configuration (`kajo aot`'s defaults) with every method lowered
    /// (`--no-subset`: the tests count bound methods; the subset has tests
    /// of its own), or what `KAJO_AOT_OPTIONS` names applied to that
    /// (`--full`, `--subset callees` for the product's own).
    static let options: AOTOptions = {
        var base = AOTOptions()
        base.subset = nil
        guard let v = ProcessInfo.processInfo.environment["KAJO_AOT_OPTIONS"] else { return base }
        let args = v.split(separator: " ").map(String.init)
        // A refused option is fatal, so a run never reads as a configuration
        // it did not run.
        switch AOTOptions.parse(args, base: base) {
        case .success(let (o, rest)) where rest.isEmpty: return o
        case .failure(let e): fatalError("KAJO_AOT_OPTIONS: \(e)")
        default: fatalError("KAJO_AOT_OPTIONS: not kajo aot's options: \(v)")
        }
    }()

    /// Part 3, step 0 (docs/modules/cranelift-release-part-3.md): a test's
    /// own options for the modules `module(for:)` makes on its task (the
    /// random programs under a broken variant of the lowering's store).
    @TaskLocal static var optionsOverride: AOTOptions?

    /// The native tier's core, part 2: the random programs' runtimes bind
    /// three units late (`randomProgramsAgreeWithTheirModelBoundLate`).
    @TaskLocal static var lateBinding = false

    /// The native tier's core, part 3: the random programs bound late with
    /// the method-replacing step (`randomProgramsAgreeWithTheirModelReplacingMethods`).
    @TaskLocal static var replacing = false

    /// Inlined sends, part 1a: with `replacing`, every program method but
    /// the helpers declares the helpers as dependencies (the seam), so the
    /// replacing step's deaths unbind the tasks' groups while they run.
    @TaskLocal static var dependencies = false

    /// The native tier, compiling in the process, part 2c: the random
    /// programs' runtimes compile with the compile thread
    /// (`randomProgramsAgreeWithTheirModelUnderTheCompileThread`).
    @TaskLocal static var jit = false
    /// Part 3a: the compile thread's mode for the random programs (`hot`:
    /// workers ask for what they spend their time in, at thresholds of one
    /// tick and two calls, since a program lasts milliseconds).
    @TaskLocal static var jitMode = "all"
    static var hot: Bool { jit && jitMode == "hot" }
    /// Inlined sends, part 1b: the random programs' runtimes under the hot
    /// compile thread inline (their suites have tallies of their own).
    @TaskLocal static var jitInline = false
    /// Inlined sends, part 2: the special sends' forms and the special
    /// sends native code makes, on with inlining (the random programs'
    /// special suite), and the generator's special steps with them.
    @TaskLocal static var jitSpecial = false
    /// Inlined sends, part 3: the primitive forms, the exec forms and a
    /// method's blocks compiled with it, on with the special suite's
    /// switches (the random programs' part 3 suite, tallies of its own).
    @TaskLocal static var jitPart3 = false
    /// Inlined sends, part 4: the random programs with the allocation forms on.
    @TaskLocal static var jitPart4 = false

    /// Part 2c: unit 0 for the compile thread (a batch of no method: the
    /// trampoline and the shared functions) for an image's nil, true and
    /// false, compiled once a process into its region and never given back
    /// (the random programs make a VM a seed; one unit 0 serves them all).
    private static let unit0Cache = Mutex<[String: NativeModule]>([:])
    static func jitUnit0(for image: Image) throws -> NativeModule {
        let key = "\(image.nilObject.raw) \(image.trueObject.raw) \(image.falseObject.raw)"
        if let m = unit0Cache.withLock({ $0[key] }) { return m }
        let lib = try #require(lowerLibrary, "scripts/lower-build.sh")
        let (m, _, r) = AOTLowering.memory([], nilOop: image.nilObject.raw, trueOop: image.trueObject.raw, falseOop: image.falseObject.raw,
                                           specialSelectors: [:], options: CompileMode.all.options, library: lib)
        guard let m else { throw CompileError(description: "unit 0: \(r.message)") }
        unit0Cache.withLock { $0[key] = m }
        return m
    }

    /// Part 2c: the compile thread's configuration over the test library.
    static func jitConfig(mode: String = "all", batch: Int = 32, region: CodeRegion? = nil, holdUs: Int = 0,
                          ticks: Int = 64, calls: Int = 256, entry: Bool = true, gatherUs: Int = 2000,
                          inline: Bool = NativeJitConfig.inlineByDefault, inlineFlags: UInt64 = 0,
                          specialForms: Bool = NativeJitConfig.specialFormsByDefault,
                          specialSends: Bool = NativeJitConfig.specialSendsByDefault,
                          primForms: Bool = NativeJitConfig.primFormsByDefault,
                          execForms: Bool = NativeJitConfig.execFormsByDefault,
                          blocksWithMethod: Bool = NativeJitConfig.blocksWithMethodByDefault,
                          allocForms: Bool = NativeJitConfig.allocFormsByDefault,
                          allocPrims: Bool = NativeJitConfig.allocPrimsByDefault) throws -> NativeJitConfig {
        let lib = try #require(lowerLibrary, "scripts/lower-build.sh")
        let lower = try #require(AOTLowering.memorySymbol("kajo_lower_memory", library: lib))
        let release = try #require(AOTLowering.memorySymbol("kajo_lower_memory_release", library: lib))
        return NativeJitConfig(mode: mode, chosen: nil, flags: AOTLowering.flags(CompileMode.all.options) & ~UInt64(1), batch: batch,
                               lower: lower, release: release, region: region?.pointer, holdUs: holdUs,
                               ticks: ticks, calls: calls, entry: entry, gatherUs: gatherUs, inline: inline, inlineFlags: inlineFlags,
                               specialForms: specialForms, specialSends: specialSends, tally: true, primForms: primForms, execForms: execForms, blocksWithMethod: blocksWithMethod,
                               allocForms: allocForms, allocPrims: allocPrims)
    }

    /// The lowering's library: this checkout's `.build/lower/release/`
    /// (scripts/lower-build.sh puts it there), or what `AOTLowering` finds.
    static let lowerLibrary: String? = {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let p = root.appendingPathComponent(".build/lower/release/\(AOTLowering.libraryName)").path
        return FileManager.default.fileExists(atPath: p) ? p : AOTLowering.libraryPath()
    }()

    /// The lowering's module for an image's methods: one object file from
    /// the library, made a dylib by the compiler driver as a linker (no C
    /// is compiled) and loaded. A test that finds no library fails.
    static func lowered(for image: Image, options: AOTOptions = NativeTest.options) throws -> NativeModule {
        let infos = image.nativeMethodInfos()
        let (nilOop, trueOop, falseOop) = (image.nilObject.raw, image.trueObject.raw, image.falseObject.raw)
        let text = AOTLowering.facts(infos, nilOop: nilOop, trueOop: trueOop, falseOop: falseOop)
        let h = nativeDigest(Array(text.utf8) + Array("\(AOTLowering.flags(options)) \(options.loweringArguments.joined(separator: " "))".utf8))
        let key = "lowered-\(h.0)-\(h.1)"
        if let m = cache.withLock({ $0[key] }) { return m }
        guard let library = lowerLibrary else {
            throw CompileError(description: "the lowering's library is not built: scripts/lower-build.sh")
        }
        guard let cc = clang else { throw CompileError(description: "no clang on PATH (the linker's driver)") }
        let n = counter.add(1, ordering: .relaxed).newValue
        let object = directory.appendingPathComponent("kajo-lowered-\(n).o")
        let lib = directory.appendingPathComponent("kajo-lowered-\(n).dylib")
        defer {
            try? FileManager.default.removeItem(at: object)
            try? FileManager.default.removeItem(at: lib)
        }
        if case .failure(let e) = AOTLowering.object(infos, nilOop: nilOop, trueOop: trueOop, falseOop: falseOop,
                                                    specialSelectors: image.nativeSpecialSelectors, options: options,
                                                    to: object.path, library: library) {
            throw CompileError(description: "\(e)")
        }
        let (status, output) = run(cc, ["-shared", "-o", lib.path, object.path])
        guard status == 0 else { throw CompileError(description: "the link failed (\(status)): \(output.prefix(2000))") }
        switch NativeModule.load(dylib: lib.path) {
        case .success(let m):
            cache.withLock { $0[key] = m }
            return m
        case .failure(let e): throw CompileError(description: "\(e)")
        }
    }

    /// The native tier's core, part 2 (docs/modules/native-tier-core.md): an
    /// image's methods lowered into `units` units (`kajo aot --units`), each
    /// linked and loaded, unit 0 first; with `countReturns` the returns that
    /// cross units are counted (`--count-unit-returns`).
    ///
    /// Part 3: `generations` lowers every unit but unit 0 again that many
    /// times over with the same range (`kajo aot --generations`), and
    /// `assign` (named by `assignKey` in the cache's key) chooses a method's
    /// unit by its name, nil for the split by hash.
    static func units(for image: Image, units: Int, countReturns: Bool = true,
                      options: AOTOptions = NativeTest.options, generations: Int = 1,
                      assignKey: String = "", assign: ((String) -> Int?)? = nil) throws -> [NativeModule] {
        var o = optionsOverride ?? options
        o.units = units
        o.lowerCountUnitReturns = countReturns
        o.generations = generations
        let infos = image.nativeMethodInfos()
        let (nilOop, trueOop, falseOop) = (image.nilObject.raw, image.trueObject.raw, image.falseObject.raw)
        let text = AOTLowering.facts(infos, nilOop: nilOop, trueOop: trueOop, falseOop: falseOop)
        let h = nativeDigest(Array(text.utf8) + Array("\(AOTLowering.flags(o)) \(o.loweringArguments.joined(separator: " ")) \(assignKey)".utf8))
        let key = "units-\(h.0)-\(h.1)"
        if let ms = unitCache.withLock({ $0[key] }) { return ms }
        guard let library = lowerLibrary else {
            throw CompileError(description: "the lowering's library is not built: scripts/lower-build.sh")
        }
        guard let cc = clang else { throw CompileError(description: "no clang on PATH (the linker's driver)") }
        let n = counter.add(1, ordering: .relaxed).newValue
        let dir = directory.appendingPathComponent("kajo-units-\(n)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let made: [(path: String, report: LoweringReport)]
        switch AOTLowering.units(infos, nilOop: nilOop, trueOop: trueOop, falseOop: falseOop,
                                 specialSelectors: image.nativeSpecialSelectors, options: o,
                                 directory: dir.path, library: library, assign: assign.map { f in { f($0.name) } }) {
        case .success(let us): made = us
        case .failure(let e): throw CompileError(description: "\(e)")
        }
        var modules: [NativeModule] = []
        for (u, m) in made.enumerated() {
            let lib = dir.appendingPathComponent("unit-\(u).dylib")
            let (status, output) = run(cc, ["-shared", "-o", lib.path, m.path])
            guard status == 0 else { throw CompileError(description: "the link failed (\(status)): \(output.prefix(2000))") }
            switch NativeModule.load(dylib: lib.path) {
            case .success(let mod): modules.append(mod)
            case .failure(let e): throw CompileError(description: "\(e)")
            }
        }
        unitCache.withLock { $0[key] = modules }
        return modules
    }
    private static let unitCache = Mutex<[String: [NativeModule]]>([:])

    /// The module for an image's methods: the lowering's, made with the
    /// options a test set on its task (`optionsOverride`) or `options`.
    static func module(for image: Image, options: AOTOptions = NativeTest.options) throws -> NativeModule {
        try lowered(for: image, options: optionsOverride ?? options)
    }

    /// The temporary directory every linked module goes to.
    static let directory: URL = {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-native-\(getpid())")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static let counter = Atomic<Int>(0)

    /// The clang first on PATH.
    static var clang: String? {
        for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            let p = "\(dir)/clang"
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    struct CompileError: Error, CustomStringConvertible {
        let description: String
    }

    /// Run a tool; its status and its combined output.
    static func run(_ tool: String, _ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
