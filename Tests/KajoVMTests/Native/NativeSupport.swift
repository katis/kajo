import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// AOT 1 (docs/modules/aot.md, Tests): the native engine in the tests. The
// generator reads the very image a test loaded (so the oops it folds are
// the image's), the C is compiled with the clang first on PATH into a
// dylib in a temporary directory (with ThreadSanitizer when the suite runs
// under it) and `dlopen`ed. A test that finds no compiler fails.

enum NativeTest {
    /// Modules by the image's method hashes: two images with the same
    /// methods (and so the same oops folded) share one compiled module.
    private static let cache = Mutex<[String: NativeModule]>([:])

    /// AOT 2: the generator's options every test module is made with:
    /// the product's configuration (`kajo aot`'s defaults) with every
    /// method generated (`--no-subset`: the tests count bound methods; the
    /// subset has tests of its own), or what `KAJO_AOT_OPTIONS` names
    /// applied to that (`--full` for AOT 1's, `--subset callees` for the
    /// product's own).
    static let options: AOTOptions = {
        var base = AOTOptions()
        base.subset = nil
        guard let v = ProcessInfo.processInfo.environment["KAJO_AOT_OPTIONS"] else { return base }
        let args = v.split(separator: " ").map(String.init)
        // Part 3, step 0 (review F5): the lowering refuses what it does not
        // implement, so a run never reads as a configuration it did not run.
        if producer == .cranelift, let why = AOTLowering.refusal(arguments: args) { fatalError("KAJO_AOT_OPTIONS: \(why)") }
        switch AOTOptions.parse(args, base: base) {
        case .success(let (o, rest)) where rest.isEmpty: return o
        default: fatalError("KAJO_AOT_OPTIONS: not kajo aot's options: \(v)")
        }
    }()

    /// The generated C for an image's methods.
    static func source(for image: Image, options: AOTOptions = NativeTest.options) -> AOTOutput {
        AOTGenerator.generate(image.nativeMethodInfos(), nilOop: image.nilObject.raw, trueOop: image.trueObject.raw,
                              falseOop: image.falseObject.raw, options: options)
    }

    /// The Release module's part 2 (docs/modules/cranelift-release.md):
    /// the producer `module(for:)` uses: the lowering (since part 5,
    /// docs/modules/cranelift-release-part-5.md) unless
    /// `KAJO_NATIVE_PRODUCER=c` names the C generator.
    static let producer: NativeProducer = {
        guard let v = ProcessInfo.processInfo.environment["KAJO_NATIVE_PRODUCER"] else { return .cranelift }
        guard let p = NativeProducer(rawValue: v) else { fatalError("KAJO_NATIVE_PRODUCER: c or cranelift, not \(v)") }
        return p
    }()

    /// A test's own choice of producer for the modules made on its task
    /// (the random programs under the lowering, beside the same programs
    /// under the C generator's modules in one process).
    @TaskLocal static var producerOverride: NativeProducer?

    /// Part 3, step 0 (docs/modules/cranelift-release-part-3.md): a test's
    /// own options for the modules `module(for:)` makes on its task (the
    /// random programs under a broken variant of the lowering's store).
    @TaskLocal static var optionsOverride: AOTOptions?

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
        if let v = ProcessInfo.processInfo.environment["KAJO_AOT_OPTIONS"],
           let why = AOTLowering.refusal(arguments: v.split(separator: " ").map(String.init)) {
            throw CompileError(description: "KAJO_AOT_OPTIONS: \(why)")
        }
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
        if case .failure(let e) = AOTLowering.object(infos, nilOop: nilOop, trueOop: trueOop, falseOop: falseOop, options: options,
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

    /// The compiled module for an image's methods.
    static func module(for image: Image, options: AOTOptions = NativeTest.options,
                       producer: NativeProducer = NativeTest.producerOverride ?? NativeTest.producer) throws -> NativeModule {
        let options = optionsOverride ?? options
        if producer == .cranelift { return try lowered(for: image, options: options) }
        let out = source(for: image, options: options)
        let h = nativeDigest(Array(out.source.utf8))
        let key = "\(h.0)-\(h.1)"
        if let m = cache.withLock({ $0[key] }) { return m }
        let m = try compile(out.source, name: "kajo-native-test")
        cache.withLock { $0[key] = m }
        return m
    }

    /// The temporary directory every compiled module goes to.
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

    /// Compile C into a dylib and load it. `flags` add to `-O1 -shared
    /// -fPIC` (and `-fsanitize=thread` under the sanitizer). Gate speed
    /// (docs/modules/gate-speed.md, change 3): a module compiled before
    /// from the same source, by the same clang against the same SDK, with
    /// the same arguments, is loaded from `NativeCache` instead.
    static func compile(_ source: String, name: String, flags: [String] = ["-O1"]) throws -> NativeModule {
        guard let cc = clang else { throw CompileError(description: "no clang on PATH") }
        var args = flags + ["-shared", "-fPIC", "-w"]
        if underThreadSanitizer { args.insert("-fsanitize=thread", at: 0) }
        if let cache = NativeCache.shared {
            return try cache.module(source: source, clang: cc, arguments: args, name: name)
        }
        let n = counter.add(1, ordering: .relaxed).newValue
        let lib = directory.appendingPathComponent("\(name)-\(n).dylib")
        try compileFile(source, clang: cc, arguments: args, into: lib.path, name: "\(name)-\(n)")
        let loaded = NativeModule.load(dylib: lib.path)
        // The mapping stays; the file goes (thousands of seeds per suite).
        try? FileManager.default.removeItem(at: lib)
        switch loaded {
        case .success(let m): return m
        case .failure(let e): throw CompileError(description: "\(e)")
        }
    }

    /// clang over `source` into the dylib at `path` (the C file is
    /// written beside the other temporary files and removed).
    static func compileFile(_ source: String, clang cc: String, arguments: [String], into path: String, name: String) throws {
        let n = counter.add(1, ordering: .relaxed).newValue
        let c = directory.appendingPathComponent("\(name)-\(n).c")
        try source.write(to: c, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: c) }
        let (status, output) = run(cc, arguments + ["-o", path, c.path])
        guard status == 0 else { throw CompileError(description: "clang failed (\(status)): \(output.prefix(2000))") }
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
