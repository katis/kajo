import Foundation
import KajoVM

// The Release module (docs/modules/cranelift-release.md): the producer of
// native code. The lowering is a Rust library over Cranelift (`lower/`),
// built by `scripts/lower-build.sh` and loaded here when `kajo aot` or a
// test asks for it (or linked into the distributed `kajo`, part 4); no
// target of the package links it, so no build of the package needs cargo.
// This file writes what it reads (the facts: the layout constants and
// every method's `NativeMethodInfo`, as text) and calls its one entry.
// Since part 5 (docs/modules/cranelift-release-part-5.md) it is the only
// producer.

package struct LoweringError: Error, CustomStringConvertible, Equatable {
    package let reason: String
    package var description: String { reason }
}

/// What the lowering reports for one module.
package struct LoweringReport: Sendable {
    package var methods = 0
    package var groups = 0
    package var declined = 0
    package var resumePoints = 0
    package var functions = 0
    package var objectBytes = 0
    package var readMs = 0.0
    package var lowerMs = 0.0
    /// Methods a subset rule left out (they run interpreted), and their names.
    package var excluded = 0
    package var excludedNames: [String] = []
    /// Part 3, step 0 (review F3): "name: reason" for each method the
    /// lowering declined.
    package var declinedReasons: [String] = []
    /// The Release module's part 4: where the lowering was found,
    /// `linked` (in this executable) or `library`.
    package var from = ""
    /// The native tier, compiling in the process, part 2a: the facts' text
    /// the library was handed, digested (`factsDigest`), so a test sees
    /// that code in memory and an object file are lowered from one text.
    package var factsDigest = ""
}

/// Where `kajo` finds the lowering (the Release module's part 4).
package enum LoweringEntry: Equatable, Sendable {
    /// Linked into the running executable (the distributed `kajo`).
    case linked
    /// A library at this path.
    case library(String)
}

package enum AOTLowering {
    /// The facts' format version (`lower/src/lib.rs`, `FACTS_VERSION`).
    package static let factsVersion = 2
    /// The interface's version (`LOWER_ABI`): the entry's arguments and the
    /// report's shape. A library of another is refused.
    package static let abi: UInt32 = 1

    /// The library's file name on this system.
    package static var libraryName: String {
        #if os(Linux)
        "libkajo_lower.so"
        #else
        "libkajo_lower.dylib"
        #endif
    }

    /// The target the lowering writes for when none is named: this machine.
    package static var hostTriple: String {
        #if os(Linux)
        "aarch64-unknown-linux-gnu"
        #else
        "aarch64-apple-darwin"
        #endif
    }

    /// The Release module's part 4 (docs/modules/cranelift-release-part-4.md):
    /// the triple the lowering reads for `triple` as clang and Xcode spell it
    /// (`arm64-apple-macos15.0`, `arm64-apple-ios18.0-simulator`). Cranelift
    /// reads target-lexicon's names, which write the object's platform:
    /// `macos<v>` is `macosx<v>` and the environment `-simulator` is `-sim`.
    /// Every other triple is handed on as it is.
    package static func loweringTriple(_ triple: String) -> String {
        var parts = triple.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        if parts.count >= 3, parts[2].hasPrefix("macos"), !parts[2].hasPrefix("macosx") {
            parts[2] = "macosx" + parts[2].dropFirst("macos".count)
        }
        if parts.count >= 4, parts.last == "simulator" { parts[parts.count - 1] = "sim" }
        return parts.joined(separator: "-")
    }

    /// The paths `libraryPath` tries after `KAJO_LOWER_LIB`, in order: beside
    /// the executable's real path, then `.build/lower/release/` of the build
    /// directory it is in. None for an executable that is not an absolute
    /// path.
    package static func libraryCandidates(executable: String? = Bundle.main.executablePath) -> [String] {
        guard let executable, executable.hasPrefix("/") else { return [] }
        var candidates: [String] = []
        let exe = URL(fileURLWithPath: executable).resolvingSymlinksInPath()
        candidates.append(exe.deletingLastPathComponent().appendingPathComponent(libraryName).path)
        var dir = exe.deletingLastPathComponent()
        while dir.path != "/" && !dir.path.isEmpty {
            if dir.lastPathComponent == ".build" {
                candidates.append(dir.appendingPathComponent("lower/release/\(libraryName)").path)
                break
            }
            dir = dir.deletingLastPathComponent()
        }
        return candidates
    }

    /// Whether the lowering's two entries are linked into the running
    /// executable (the distributed `kajo`, scripts/dist.sh).
    package static var isLinkedIn: Bool {
        unsafe nativeMainImageSymbol("kajo_lower_abi") != nil && nativeMainImageSymbol("kajo_lower_object") != nil
    }

    /// Where the lowering is: the library `KAJO_LOWER_LIB` names when it is
    /// set, else the lowering linked into this executable, else the library
    /// `libraryPath` finds; nil when none, with the reason `notFound` gives.
    package static func entry(environment: [String: String] = ProcessInfo.processInfo.environment,
                              executable: String? = Bundle.main.executablePath, linked: Bool = isLinkedIn) -> LoweringEntry? {
        if let p = environment["KAJO_LOWER_LIB"], !p.isEmpty { return FileManager.default.fileExists(atPath: p) ? .library(p) : nil }
        if linked { return .linked }
        return libraryPath(environment: environment, executable: executable).map { .library($0) }
    }

    /// Why `entry` found nothing: every place it looked.
    package static func notFound(environment: [String: String] = ProcessInfo.processInfo.environment,
                                 executable: String? = Bundle.main.executablePath) -> String {
        if let p = environment["KAJO_LOWER_LIB"], !p.isEmpty { return "KAJO_LOWER_LIB names \(p), which does not exist" }
        let looked = libraryCandidates(executable: executable)
        return "the lowering is not linked into this kajo and its library \(libraryName) is not "
            + (looked.isEmpty ? "found (the executable's path is not absolute)" : "at " + looked.joined(separator: " or "))
            + " (scripts/lower-build.sh builds it; KAJO_LOWER_LIB names another)"
    }

    /// Where the library is: `KAJO_LOWER_LIB`, else beside the running
    /// executable, else `.build/lower/release/` of the build directory the
    /// executable is in (where `scripts/lower-build.sh` puts it). nil when
    /// none of them holds it. Part 3, step 0 (review F4): the executable is
    /// the process's own real path, not `argv[0]` (a shell passes `kajo`
    /// run from PATH as a relative name, which resolved against the
    /// current directory), a relative path names nothing, and the current
    /// directory is never a candidate: no directory's contents decide what
    /// code `kajo` runs.
    package static func libraryPath(environment: [String: String] = ProcessInfo.processInfo.environment,
                                    executable: String? = Bundle.main.executablePath) -> String? {
        let fm = FileManager.default
        if let p = environment["KAJO_LOWER_LIB"], !p.isEmpty { return fm.fileExists(atPath: p) ? p : nil }
        return libraryCandidates(executable: executable).first { fm.fileExists(atPath: $0) }
    }

    /// The facts as the lowering reads them: a version line, the layout
    /// constants (so the layout hash stays this side's), the three oops the
    /// code folds, the opcodes it tells apart by number, and every method
    /// with its literals and plain instructions.
    package static func facts(_ infos: [NativeMethodInfo], nilOop: UInt64, trueOop: UInt64, falseOop: UInt64,
                              resumeBase: Int = 0, unit: Int = 0) -> String {
        var d = "kajo-facts \(factsVersion)\n"
        d.reserveCapacity(infos.count * 700)
        for (n, v) in NativeLayout.constants { d += "const \(n) \(v)\n" }
        // The native tier's core, part 2: the unit's first index of the one
        // resume table and its number (not layout: not in the hash).
        d += "const RESUME_BASE \(resumeBase)\nconst UNIT \(unit)\n"
        d += "const LAYOUT_HASH0 \(NativeLayout.hash.0)\nconst LAYOUT_HASH1 \(NativeLayout.hash.1)\n"
        d += "const NILV \(nilOop)\nconst TRUEV \(trueOop)\nconst FALSEV \(falseOop)\n"
        d += "const OP_ADD \(Opcode.add.rawValue)\nconst OP_NOTNIL \(Opcode.notNil.rawValue)\nconst OP_VALUE \(Opcode.value.rawValue)\n"
        d += "const MAGIC \(nativeModuleMagic)\n"
        for m in infos {
            let name = String(m.name.map { $0.isWhitespace ? "_" : $0 })
            d += "method \(m.oop) \(m.argc) \(m.temps) \(m.maxStack) \(m.flags) \(m.primitive) \(m.copied) \(m.codeLength) \(m.hash.0) \(m.hash.1) \(m.isBlock ? 1 : 0) \(m.selector) \(name)\n"
            d += "lits" + m.literals.map { " \($0)" }.joined() + "\n"
            for i in m.instructions {
                d += "ins \(i.op.rawValue) \(i.op.mnemonic) \(i.offset) \(i.length) \(i.a) \(i.b) \(i.extended ? 1 : 0) \(i.depth) \(i.op.isJump ? 1 : 0) \(i.op.specialArgc)\n"
            }
            d += "end\n"
        }
        return d
    }

    /// The lowering's flags for `options` (`LOWER_*` in `lower/src/lib.rs`).
    package static func flags(_ options: AOTOptions) -> UInt64 {
        var f: UInt64 = 0
        if options.lowerVerify { f |= 1 }
        if options.brokenNoSendCount { f |= 2 }
        if options.brokenNoFlushAtPoll { f |= 4 }
        if options.brokenLowerWrongFlush { f |= 8 }
        if options.brokenLowerWrongReload { f |= 16 }
        if options.brokenLowerPlainStore { f |= 32 }
        if options.brokenLowerNoRemember { f |= 64 }
        if options.lowerFloatPath { f |= 128 }
        if options.lowerHotSpecial { f |= 256 }
        if options.lowerFuseCompare { f |= 512 }
        if options.lowerSplitStoreCheck { f |= 1024 }
        if options.brokenLowerFloatNoFit { f |= 2048 }
        if options.brokenLowerFloatNoTag { f |= 4096 }
        if options.lowerColdSendHelper { f |= 8192 }
        if options.brokenLowerHelperNoCount { f |= 16384 }
        if options.lowerStoreTable { f |= 32768 }
        if options.brokenLowerNoConflict { f |= 65536 }
        if options.lowerCountUnitReturns { f |= 131072 }
        return f
    }

    /// The methods of `infos` (the subset rule of `options` applied)
    /// lowered for `triple` into the object file
    /// at `path`, by the library at `library` or the one `libraryPath`
    /// finds. `specialSelectors` is the image's
    /// (`Image.nativeSpecialSelectors`), which the subset rule reads.
    package static func object(_ infos: [NativeMethodInfo], nilOop: UInt64, trueOop: UInt64, falseOop: UInt64,
                               specialSelectors: [String: UInt64],
                               options: AOTOptions = AOTOptions(), triple: String = hostTriple, to path: String,
                               library: String? = nil) -> Result<LoweringReport, LoweringError> {
        let (text, chosen, excludedNames) = chosenFacts(infos, nilOop: nilOop, trueOop: trueOop, falseOop: falseOop,
                                                        specialSelectors: specialSelectors, options: options)
        switch object(facts: Array(text.utf8), flags: flags(options), triple: triple, to: path, library: library) {
        case .success(var r):
            r.excluded = infos.count - chosen
            r.excludedNames = excludedNames
            r.factsDigest = factsDigest(text)
            return .success(r)
        case .failure(let e): return .failure(e)
        }
    }

    /// The facts of the methods of `infos` that the subset rule of `options`
    /// chooses, how many it chose and the names of the rest, sorted: the one
    /// function the object file (`object`) and code in memory (`memory`,
    /// the native tier's part 2a) take their text from.
    package static func chosenFacts(_ infos: [NativeMethodInfo], nilOop: UInt64, trueOop: UInt64, falseOop: UInt64,
                                    specialSelectors: [String: UInt64], options: AOTOptions) -> (text: String, chosen: Int, excludedNames: [String]) {
        let chosen = options.subset.map { $0.select(infos, specialSelectors: specialSelectors) } ?? infos
        var excludedNames: [String] = []
        if chosen.count < infos.count {
            let kept = Set(chosen.map(\.oop))
            excludedNames = infos.filter { !kept.contains($0.oop) }.map(\.name).sorted()
        }
        return (facts(chosen, nilOop: nilOop, trueOop: trueOop, falseOop: falseOop), chosen.count, excludedNames)
    }

    /// A text's digest for the reports (FNV-1a, 64 bits, in hex): equal
    /// texts, equal digests.
    package static func factsDigest(_ text: String) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in text.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 }
        return String(h, radix: 16)
    }

    /// The native tier's core, part 2 (docs/modules/native-tier-core.md):
    /// the methods of `infos` (the subset rule applied) split into
    /// `options.units` units by their hash (equal content in one unit), each
    /// lowered in turn into its own object with the range of the one resume
    /// table that follows the previous unit's: unit 0 at `object0`'s path,
    /// unit u at `<directory>/kajo_native.<u>.o`. Answers each unit's path
    /// and report, unit 0 first.
    ///
    /// The native tier's core, part 3: with `options.generations` g above 1
    /// every unit u from 1 up is lowered again g - 1 times, as units n,
    /// n + 1, ... (generation k of unit u is unit n + (k - 1)(n - 1) + u -
    /// 1): the same methods and the same range of the one table, its own
    /// unit number, so that the VM gives it the range once the unit before
    /// it retired. With `options.unitClasses` only the methods of those
    /// classes (their block methods with them) are split over units 1 and
    /// up by hash; every other method is unit 0's. `assign` (the tests)
    /// chooses a method's unit itself, nil for the split by hash.
    package static func units(_ infos: [NativeMethodInfo], nilOop: UInt64, trueOop: UInt64, falseOop: UInt64,
                              specialSelectors: [String: UInt64],
                              options: AOTOptions, triple: String = hostTriple, directory: String,
                              library: String? = nil,
                              assign: ((NativeMethodInfo) -> Int?)? = nil) -> Result<[(path: String, report: LoweringReport)], LoweringError> {
        let chosen = options.subset.map { $0.select(infos, specialSelectors: specialSelectors) } ?? infos
        let n = max(1, options.units)
        var parts = [[NativeMethodInfo]](repeating: [], count: n)
        func ofClass(_ m: NativeMethodInfo) -> Bool {
            options.unitClasses.contains { m.name.hasPrefix($0 + ">>") || m.name.hasPrefix($0 + " class>>") || m.name == "a block of " + $0 }
        }
        for m in chosen {
            if let u = assign?(m), u >= 0, u < n { parts[u].append(m); continue }
            if !options.unitClasses.isEmpty && n > 1 {
                parts[ofClass(m) ? 1 + Int(m.hash.0 % UInt64(n - 1)) : 0].append(m)
                continue
            }
            parts[Int(m.hash.0 % UInt64(n))].append(m)
        }
        var out: [(String, LoweringReport)] = []
        var base = 0
        var bases: [Int] = []
        for u in 0..<n {
            let path = (directory as NSString).appendingPathComponent(u == 0 ? "kajo_native.o" : "kajo_native.\(u).o")
            let text = facts(parts[u], nilOop: nilOop, trueOop: trueOop, falseOop: falseOop, resumeBase: base, unit: u)
            switch object(facts: Array(text.utf8), flags: flags(options), triple: triple, to: path, library: library) {
            case .failure(let e): return .failure(LoweringError(reason: "unit \(u): \(e)"))
            case .success(var r):
                if u == 0 { r.excluded = infos.count - chosen.count }
                bases.append(base)
                base += r.resumePoints
                out.append((path, r))
            }
        }
        if options.generations > 1 && n > 1 {
            for k in 1..<options.generations {
                for u in 1..<n {
                    let index = n + (k - 1) * (n - 1) + u - 1
                    let path = (directory as NSString).appendingPathComponent("kajo_native.\(index).o")
                    let text = facts(parts[u], nilOop: nilOop, trueOop: trueOop, falseOop: falseOop, resumeBase: bases[u], unit: index)
                    switch object(facts: Array(text.utf8), flags: flags(options), triple: triple, to: path, library: library) {
                    case .failure(let e): return .failure(LoweringError(reason: "unit \(index) (generation \(k) of unit \(u)): \(e)"))
                    case .success(let r):
                        guard r.resumePoints == out[u].1.resumePoints else {
                            return .failure(LoweringError(reason: "unit \(index): \(r.resumePoints) resume points, unit \(u)'s \(out[u].1.resumePoints)"))
                        }
                        out.append((path, r))
                    }
                }
            }
        }
        return .success(out)
    }

    /// The facts' bytes lowered into the object file at `path` (the tests'
    /// seam: a text of another version, a truncated one). `triple` is read
    /// as clang spells it (`loweringTriple`).
    package static func object(facts: [UInt8], flags: UInt64, triple: String = hostTriple, to path: String,
                               library: String? = nil) -> Result<LoweringReport, LoweringError> {
        guard let found = library.map({ LoweringEntry.library($0) }) ?? entry() else {
            return .failure(LoweringError(reason: notFound()))
        }
        typealias AbiFn = @convention(c) () -> UInt32
        typealias ObjectFn = @convention(c) (UnsafePointer<UInt8>, Int, UnsafePointer<CChar>, UInt64, UnsafePointer<CChar>,
                                             UnsafeMutableRawPointer, UnsafeMutablePointer<UInt8>, Int) -> Int32
        let abiAt: UnsafeRawPointer, objectAt: UnsafeRawPointer
        let lib: String
        switch found {
        case .linked:
            lib = "this kajo"
            guard let a = unsafe nativeMainImageSymbol("kajo_lower_abi"), let o = unsafe nativeMainImageSymbol("kajo_lower_object") else {
                return .failure(LoweringError(reason: "the lowering linked into this kajo lacks its entries"))
            }
            unsafe abiAt = a
            unsafe objectAt = o
        case .library(let l):
            lib = l
            switch unsafe (nativeLibrarySymbol(l, "kajo_lower_abi"), nativeLibrarySymbol(l, "kajo_lower_object")) {
            case (.success(let a), .success(let o)):
                unsafe abiAt = a
                unsafe objectAt = o
            case (.failure(let e), _), (_, .failure(let e)):
                return .failure(LoweringError(reason: "the lowering's library does not load: \(e)"))
            }
        }
        let got = unsafe unsafeBitCast(abiAt, to: AbiFn.self)()
        guard got == abi else {
            return .failure(LoweringError(reason: "the lowering \(found == .linked ? "linked into this kajo" : "library " + lib) has interface \(got), this kajo speaks \(abi)"))
        }
        let triple = loweringTriple(triple)
        let lower = unsafe unsafeBitCast(objectAt, to: ObjectFn.self)
        // KajoLowerReport: six 64-bit counts, then two doubles.
        let report = UnsafeMutableRawPointer.allocate(byteCount: 64, alignment: 8)
        let message = UnsafeMutablePointer<UInt8>.allocate(capacity: 8192)
        defer {
            unsafe report.deallocate()
            unsafe message.deallocate()
        }
        unsafe report.initializeMemory(as: UInt8.self, repeating: 0, count: 64)
        unsafe message.initialize(repeating: 0, count: 8192)
        // Review F8: an empty array has no base address; the library gets a
        // pointer that is not null with no bytes, and refuses the text.
        let bytes = facts.isEmpty ? [UInt8(0)] : facts
        let rc = bytes.withUnsafeBufferPointer { text in
            triple.withCString { t in
                path.withCString { p in
                    unsafe lower(text.baseAddress.unsafelyUnwrapped, facts.count, t, flags, p, report, message, 8192)
                }
            }
        }
        guard rc == 0 else {
            let why = unsafe String(cString: message)
            return .failure(LoweringError(reason: why.isEmpty ? "the lowering answered \(rc)" : why))
        }
        func count(_ i: Int) -> Int { Int(unsafe report.load(fromByteOffset: i * 8, as: UInt64.self)) }
        func ms(_ i: Int) -> Double { unsafe report.load(fromByteOffset: i * 8, as: Double.self) }
        // On success the message holds the declines, one a line.
        let declines = unsafe String(cString: message).split(separator: "\n").map(String.init)
        return .success(LoweringReport(methods: count(0), groups: count(1), declined: count(2), resumePoints: count(3),
                                       functions: count(4), objectBytes: count(5), readMs: ms(6), lowerMs: ms(7),
                                       declinedReasons: declines, from: found == .linked ? "linked" : "library"))
    }
}
