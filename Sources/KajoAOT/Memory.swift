import Foundation
import KajoVM

// The native tier, compiling in the process, part 2a
// (docs/modules/native-tier-compile.md, "The machinery in parts"): the
// image's methods compiled into memory of this process before the program
// starts, by the lowering's second front (`lower/src/memory.rs`,
// `kajo_lower_memory`), and handed to the VM as a module file's code is:
// a `NativeModule` over the descriptor, bound at start, its methods roots.
// The code's memory is owned by a `NativeCodeOwner` the VM ends at its
// end, after its workers were joined. The facts are the image file's, the
// text `kajo aot` lowers from (`chosenFacts`, one function for both).
//
// What `kajo run --compile` and `kajo test --compile` take: `all` (every
// method, `kajo aot --full`'s options: the `lowered` configuration of the
// native gates) or `product` (`kajo aot`'s defaults, the subset rule
// `AOTSubset.product`: `lowered-subset`). Cranelift's verifier is off
// unless asked for (`--compile-verify`): it is 39 percent of the
// lowering's time (decision 81, part 1's item 2).

/// What `--compile` takes.
package enum CompileMode: String, Sendable {
    case all
    case product

    /// The option's value, or the line that says what it takes.
    package static func parse(_ value: String) -> Result<CompileMode, LoweringError> {
        guard let m = CompileMode(rawValue: value) else {
            return .failure(LoweringError(reason: "--compile takes all (every method) or product (kajo aot's subset rule), not \(value)"))
        }
        return .success(m)
    }

    /// The lowering's options: `kajo aot --full`'s for `all`, its defaults
    /// for `product`.
    package var options: AOTOptions {
        switch self {
        case .product: return AOTOptions()
        case .all:
            guard case .success(let (o, _)) = AOTOptions.parse(["--full"]) else { preconditionFailure("--full parses") }
            return o
        }
    }

    /// Why `--compile` is refused before anything is compiled, or nil: with
    /// a module file (`--native`; code in memory and a module file share a
    /// process from part 2b), while serving (`--protocol`; part 3's), or
    /// for a release image (the tier serves development images only, the
    /// owner's answer of 2026-12-07).
    package static func refusal(native: Bool, serving: Bool = false, releaseImage: Bool) -> String? {
        if native { return "--compile and --native: code compiled in memory and a module file do not share a process yet (the native tier's part 2b)" }
        if serving { return "--compile does not serve yet: a serving kajo compiles nothing (the native tier's part 3)" }
        if releaseImage { return "--compile: a release image is not compiled in the process (the tier serves development images)" }
        return nil
    }
}

/// Why a compile into memory gave no code (`lower/src/memory.rs`, the
/// `CAUSE_*` constants), as the run line's `compileRefused` says it.
package enum MemoryCause: String, Sendable {
    /// The system refused the region (a hardened `kajo` without the
    /// `allow-jit` entitlement), or the test seam did: the run goes on
    /// interpreted.
    case refused
    /// The region had no room: the run goes on interpreted.
    case full
    /// The facts were refused, or the lowering failed: a fault, not a fallback.
    case facts
    case lowering
    /// No lowering was found, or one of another interface.
    case noLowering = "nolowering"

    /// Whether the run goes on interpreted after it (else `kajo` stops).
    package var goesOn: Bool { self == .refused || self == .full }
}

/// What a compile into memory reports.
package struct MemoryReport: Sendable {
    package var methods = 0
    package var groups = 0
    package var declined = 0
    package var excluded = 0
    package var resumePoints = 0
    package var functions = 0
    package var codeBytes = 0
    package var dataBytes = 0
    /// Write-access toggles of the compiling thread (two a compile on macOS).
    package var toggles = 0
    package var cause: MemoryCause? = nil
    package var message = ""
    /// The region's size, its high-water marks (code, data) and the arenas
    /// live after the compile.
    package var regionBytes = 0
    package var regionCodeHigh = 0
    package var regionDataHigh = 0
    package var regionLive = 0
    /// The facts' text made here (`factsMs`), read by the library
    /// (`readMs`), lowered (`lowerMs`) and into memory, relocations and the
    /// instruction cache (`memoryMs`).
    package var factsMs = 0.0
    package var readMs = 0.0
    package var lowerMs = 0.0
    package var memoryMs = 0.0
    package var declinedReasons: [String] = []
    /// Part 2c, step 0c (docs/modules/native-tier-compile.md): the declined
    /// methods whose lowering failed ("name: the lowering failed: why"),
    /// as against those the lowering's rules declined; each is among
    /// `declined` and `declinedReasons`.
    package var failed: Int { declinedReasons.filter { $0.contains(": the lowering failed:") }.count }
    package var factsDigest = ""
    package var verify = false
}

/// A region of code memory of its own (the tests' seam:
/// `kajo_lower_region_new`): a small one, or one whose mapping is refused
/// as a hardened process's is. nil is the process's own region.
package final class CodeRegion: Sendable {
    /// The lowering's region, as an address (it outlives the process's use).
    let address: UInt
    package var pointer: UnsafeRawPointer { unsafe UnsafeRawPointer(bitPattern: address).unsafelyUnwrapped }

    private init(_ p: UnsafeRawPointer) { address = UInt(bitPattern: p) }

    /// A region of `bytes` (whole runs of 256 KiB a half, 512 KiB to 2 GiB);
    /// nil outside the bounds or without the lowering.
    package static func make(bytes: Int, refuse: Bool = false, library: String? = nil) -> CodeRegion? {
        typealias F = @convention(c) (UInt64, UInt32) -> UnsafeRawPointer?
        guard let f = unsafe AOTLowering.memorySymbol("kajo_lower_region_new", library: library) else { return nil }
        guard let p = unsafe unsafeBitCast(f, to: F.self)(UInt64(bytes), refuse ? 1 : 0) else { return nil }
        return unsafe CodeRegion(p)
    }

    /// The region's numbers (`Region::stats` in the lowering).
    package func stats(library: String? = nil) -> RegionStats { unsafe RegionStats.read(pointer, library: library) }

    /// Unmap the region when no arena of it is live.
    package func free(library: String? = nil) -> Bool {
        typealias F = @convention(c) (UnsafeRawPointer) -> Int32
        guard let f = unsafe AOTLowering.memorySymbol("kajo_lower_region_free", library: library) else { return false }
        return unsafe unsafeBitCast(f, to: F.self)(pointer) == 1
    }
}

/// A region's numbers.
package struct RegionStats: Sendable, Equatable {
    package var bytes = 0, mapped = false, codeBlocks = 0, dataBlocks = 0, codeHigh = 0, dataHigh = 0
    package var live = 0, compiles = 0, givenBack = 0, refused = 0, full = 0
    /// Inlined sends, part 2, step 0, item 3: the bytes of each half
    /// resident when read (`mincore` up to the high-water mark).
    package var codeResident = 0, dataResident = 0

    /// Of `region` (nil: the process's).
    package static func read(_ region: UnsafeRawPointer?, library: String? = nil) -> RegionStats {
        typealias F = @convention(c) (UnsafeRawPointer?, UnsafeMutablePointer<UInt64>, Int) -> Void
        guard let f = unsafe AOTLowering.memorySymbol("kajo_lower_region_stats", library: library) else { return RegionStats() }
        var w = [UInt64](repeating: 0, count: 13)
        w.withUnsafeMutableBufferPointer { unsafe unsafeBitCast(f, to: F.self)(region, $0.baseAddress.unsafelyUnwrapped, 13) }
        let i = w.map { Int(truncatingIfNeeded: $0) }
        return RegionStats(bytes: i[0], mapped: i[1] != 0, codeBlocks: i[2], dataBlocks: i[3], codeHigh: i[4], dataHigh: i[5],
                           live: i[6], compiles: i[7], givenBack: i[8], refused: i[9], full: i[10],
                           codeResident: i[11], dataResident: i[12])
    }

    /// The process's own region.
    package static func process(library: String? = nil) -> RegionStats { unsafe read(nil, library: library) }
}

extension AOTLowering {
    /// The memory front's interface version (`MEMORY_ABI` in
    /// `lower/src/memory.rs`): its entries' arguments and the report's
    /// shape. A library of another is refused.
    package static let memoryABI: UInt32 = 1

    /// The address of one of the memory front's entries: in the library
    /// `library` names, else where `entry()` finds the lowering.
    package static func memorySymbol(_ name: String, library: String? = nil) -> UnsafeRawPointer? {
        guard let found = library.map({ LoweringEntry.library($0) }) ?? entry() else { return nil }
        switch found {
        case .linked: return unsafe nativeMainImageSymbol(name)
        case .library(let l):
            if case .success(let p) = unsafe nativeLibrarySymbol(l, name) { return unsafe p }
            return nil
        }
    }

    /// The methods of `infos` that `options`' subset rule chooses, lowered
    /// into memory of this process (into `region`, or the process's own
    /// when nil), with Cranelift's verifier only when `verify`. Answers the
    /// module and its owner, or nil and the cause in the report. Nothing is
    /// bound here: the VM binds the module at its start and ends the owner
    /// at its end.
    package static func memory(_ infos: [NativeMethodInfo], nilOop: UInt64, trueOop: UInt64, falseOop: UInt64,
                               specialSelectors: [String: UInt64], options: AOTOptions, verify: Bool = false,
                               region: CodeRegion? = nil, library: String? = nil) -> (NativeModule?, NativeCodeOwner?, MemoryReport) {
        var r = MemoryReport()
        r.verify = verify
        let t0 = Date()
        let (text, chosen, _) = chosenFacts(infos, nilOop: nilOop, trueOop: trueOop, falseOop: falseOop,
                                            specialSelectors: specialSelectors, options: options)
        r.excluded = infos.count - chosen
        r.factsDigest = factsDigest(text)
        r.factsMs = Date().timeIntervalSince(t0) * 1000
        guard (library.map({ LoweringEntry.library($0) }) ?? entry()) != nil else {
            r.cause = .noLowering
            r.message = notFound()
            return (nil, nil, r)
        }
        typealias AbiFn = @convention(c) () -> UInt32
        typealias MemoryFn = @convention(c) (UnsafePointer<UInt8>, Int, UInt64, UnsafeRawPointer?, UnsafeMutableRawPointer,
                                             UnsafeMutablePointer<UInt8>, Int) -> UnsafeMutableRawPointer?
        typealias ReleaseFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
        guard let abiAt = unsafe memorySymbol("kajo_lower_memory_abi", library: library),
              let memoryAt = unsafe memorySymbol("kajo_lower_memory", library: library),
              let releaseAt = unsafe memorySymbol("kajo_lower_memory_release", library: library) else {
            r.cause = .noLowering
            r.message = "the lowering has no memory front (kajo_lower_memory): scripts/lower-build.sh builds it"
            return (nil, nil, r)
        }
        let got = unsafe unsafeBitCast(abiAt, to: AbiFn.self)()
        guard got == memoryABI else {
            r.cause = .noLowering
            r.message = "the lowering's memory front has interface \(got), this kajo speaks \(memoryABI)"
            return (nil, nil, r)
        }
        // Cranelift's verifier: off unless asked for.
        let f = (flags(options) & ~UInt64(1)) | (verify ? 1 : 0)
        // KajoMemoryReport: fourteen 64-bit words, then three doubles.
        let report = UnsafeMutableRawPointer.allocate(byteCount: 17 * 8, alignment: 8)
        let message = UnsafeMutablePointer<UInt8>.allocate(capacity: 1 << 16)
        defer {
            unsafe report.deallocate()
            unsafe message.deallocate()
        }
        unsafe report.initializeMemory(as: UInt8.self, repeating: 0, count: 17 * 8)
        unsafe message.initialize(repeating: 0, count: 1 << 16)
        let bytes = Array(text.utf8)
        let lower = unsafe unsafeBitCast(memoryAt, to: MemoryFn.self)
        let handle = bytes.withUnsafeBufferPointer { b in
            unsafe lower(b.baseAddress.unsafelyUnwrapped, b.count, f, region?.pointer, report, message, 1 << 16)
        }
        func word(_ i: Int) -> Int { Int(truncatingIfNeeded: unsafe report.load(fromByteOffset: i * 8, as: UInt64.self)) }
        func ms(_ i: Int) -> Double { unsafe report.load(fromByteOffset: i * 8, as: Double.self) }
        r.methods = word(1); r.groups = word(2); r.declined = word(3); r.resumePoints = word(4); r.functions = word(5)
        r.codeBytes = word(6); r.dataBytes = word(7); r.toggles = word(8)
        r.regionBytes = word(10); r.regionCodeHigh = word(11); r.regionDataHigh = word(12); r.regionLive = word(13)
        r.readMs = ms(14); r.lowerMs = ms(15); r.memoryMs = ms(16)
        let said = unsafe String(cString: message)
        guard let handle = unsafe handle, let descriptor = unsafe UnsafeRawPointer(bitPattern: UInt(truncatingIfNeeded: word(0))) else {
            r.cause = [1: .refused, 2: .full, 3: .facts][word(9)] ?? .lowering
            r.message = said.isEmpty ? "the lowering answered no code" : said
            return (nil, nil, r)
        }
        r.declinedReasons = said.split(separator: "\n").map(String.init)
        let release = unsafe unsafeBitCast(releaseAt, to: ReleaseFn.self)
        let h = UInt(bitPattern: handle)
        let owner = NativeCodeOwner { unsafe release(UnsafeMutableRawPointer(bitPattern: h)) }
        return (unsafe NativeModule(descriptor: descriptor), owner, r)
    }

    /// The run line's fields of a compile (`compile=` and the rest), in the
    /// order `kajo run` prints them.
    package static func compileFields(_ mode: CompileMode, _ r: MemoryReport, imageMs: Double) -> [(name: String, value: String)] {
        func t(_ x: Double) -> String { String(Double(Int((x * 10).rounded())) / 10) }
        return [("compile", mode.rawValue), ("compileRefused", r.cause?.rawValue ?? "-"),
                ("compileMethods", "\(r.methods)"), ("compileDeclined", "\(r.declined)"), ("compileExcluded", "\(r.excluded)"),
                ("compileGroups", "\(r.groups)"), ("compileFunctions", "\(r.functions)"),
                ("compileCodeBytes", "\(r.codeBytes)"), ("compileDataBytes", "\(r.dataBytes)"),
                ("compileImageMs", t(imageMs)), ("compileFactsMs", t(r.factsMs + r.readMs)), ("compileLowerMs", t(r.lowerMs)),
                ("compileMemoryMs", String(Double(Int((r.memoryMs * 1000).rounded())) / 1000)), ("compileVerify", r.verify ? "1" : "0"), ("compileToggles", "\(r.toggles)"),
                ("compileRegionBytes", "\(r.regionBytes)"), ("compileRegionCodeHigh", "\(r.regionCodeHigh)"),
                ("compileRegionDataHigh", "\(r.regionDataHigh)"), ("compileFailed", "\(r.failed)")]
    }
}
