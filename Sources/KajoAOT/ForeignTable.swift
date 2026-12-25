import Foundation
import KajoVM

// Calling C from apps, part 3 (docs/modules/ffi-apps.md): what a Release
// app's table of C functions holds, decided from its image's bindings when
// the app is built (`kajo foreign-table`), and the object that carries it
// to the link (`lower/src/foreign.rs`).

/// The functions of a table, each with the bindings that want it, and what
/// the linker is asked to link.
package struct ForeignTablePlan: Equatable, Sendable {
    package struct Entry: Equatable, Sendable {
        package let library: String
        package let function: String
        package let methods: [String]
        /// The entry's symbol, which the linker names with a function that
        /// does not exist.
        package var name: String { methods.joined(separator: ", ") }
    }

    /// How the linker is asked for a library's file.
    package enum LinkRequest: Equatable, Sendable {
        /// The process itself: nothing to ask.
        case nothing
        case library(String)
        case framework(String)

        /// What asks for `file`, or nil when no request can: a library is
        /// asked for by the name in `lib<name>.dylib`, a framework by the
        /// `<name>.framework` in its path.
        package init?(_ file: String) {
            let parts = file.split(separator: "/").map(String.init)
            if file.isEmpty {
                self = .nothing
            } else if let f = parts.last(where: { $0.hasSuffix(".framework") }), f != ".framework" {
                self = .framework(String(f.dropLast(".framework".count)))
            } else if let l = parts.last, l.hasPrefix("lib"), l.hasSuffix(".dylib"), l.count > "lib.dylib".count {
                self = .library(String(l.dropFirst("lib".count).dropLast(".dylib".count)))
            } else {
                return nil
            }
        }

        var options: [String]? {
            switch self {
            case .nothing: nil
            case .library(let n): ["-l" + n]
            case .framework(let n): ["-framework", n]
            }
        }

        /// Whether one of `directories` holds it, as the linker looks. (The
        /// linker itself ignores a request it cannot meet as long as no
        /// function is missing.)
        func isFound(libraries: [String], frameworks: [String], exists: (String) -> Bool) -> Bool {
            switch self {
            case .nothing: true
            case .library(let n): libraries.contains { d in [".tbd", ".dylib", ".a"].contains { exists("\(d)/lib\(n)\($0)") } }
            case .framework(let n): frameworks.contains { exists("\($0)/\(n).framework") }
            }
        }
    }

    package var entries: [Entry] = []
    package var requests: [LinkRequest] = []
    /// The bindings of test classes, which the table does not take.
    package var leftOut: [ForeignBindingInfo] = []

    package struct Refusal: Error, Equatable {
        /// One line for each thing wrong, naming the bindings.
        package let lines: [String]
    }

    /// The table for `bindings` without those of `testClasses`. Refused: a
    /// binding whose class names no library, a function bound from two
    /// libraries (a link binds a name once), a library the linker cannot be
    /// asked for or would not find in `libraries` and `frameworks`, the
    /// directories it looks in. Whether a function exists is the link's to
    /// say.
    package static func make(_ bindings: [ForeignBindingInfo], testClasses: Set<String>, libraries: [String], frameworks: [String],
                             exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Result<ForeignTablePlan, Refusal> {
        var plan = ForeignTablePlan(), wrong: [String] = []
        plan.leftOut = bindings.filter { testClasses.contains($0.className) }
        let kept = bindings.filter { !testClasses.contains($0.className) }
        func bound(_ bs: [ForeignBindingInfo]) -> String { "bound by " + bs.map(\.method).joined(separator: ", ") }
        for b in kept where b.library == nil {
            wrong.append("the function '\(b.function)' (\(bound([b]))) has no library: the class has no #library method with a library pragma")
        }
        for b in kept where ((b.library ?? "") + b.function).unicodeScalars.contains(where: { $0.value < 32 }) {
            wrong.append("the names of \(b.method) hold a control character")
        }
        guard wrong.isEmpty else { return .failure(Refusal(lines: wrong)) }
        for (function, bs) in Dictionary(grouping: kept, by: \.function).sorted(by: { $0.key < $1.key }) {
            let byLibrary = Dictionary(grouping: bs) { $0.library ?? "" }.sorted { $0.key < $1.key }
            guard byLibrary.count == 1 else {
                wrong.append("the function '\(function)' is bound from two libraries, and a link binds a name once: "
                    + byLibrary.map { "\($0.key.isEmpty ? "the process itself" : "'\($0.key)'") (\(bound($0.value)))" }.joined(separator: ", ")
                    + ". Name one library in all of them")
                continue
            }
            plan.entries.append(Entry(library: byLibrary[0].key, function: function, methods: bs.map(\.method)))
        }
        for (library, bs) in Dictionary(grouping: kept, by: { $0.library ?? "" }).sorted(by: { $0.key < $1.key }) {
            guard let request = LinkRequest(library) else {
                wrong.append("the library '\(library)' (\(bound(bs))) cannot be linked: a library is named lib<name>.dylib, a framework <name>.framework/<name>")
                continue
            }
            guard request.isFound(libraries: libraries, frameworks: frameworks, exists: exists) else {
                wrong.append("no library '\(library)' (\(bound(bs))) where the linker looks: \((request.isFramework ? frameworks : libraries).joined(separator: ", "))")
                continue
            }
            if request != .nothing, !plan.requests.contains(request) { plan.requests.append(request) }
        }
        return wrong.isEmpty ? .success(plan) : .failure(Refusal(lines: wrong))
    }

    /// The plan as the object's writer reads it.
    var text: String {
        (requests.compactMap(\.options).map { (["link"] + $0).joined(separator: "\t") }
            + entries.map { ["entry", $0.library, $0.function, $0.name].joined(separator: "\t") })
            .map { $0 + "\n" }.joined()
    }
}

private extension ForeignTablePlan.LinkRequest {
    var isFramework: Bool { if case .framework = self { true } else { false } }
}

extension AOTLowering {
    /// `plan` as an object file for `triple` at `path`. `used` false leaves
    /// out the mark that keeps the table under `-dead_strip` (the tests'
    /// control).
    package static func foreignTable(_ plan: ForeignTablePlan, triple: String, to path: String, used: Bool = true,
                                     library: String? = nil) -> LoweringError? {
        typealias TableFn = @convention(c) (UnsafePointer<UInt8>, Int, UnsafePointer<CChar>, UInt64, UnsafePointer<CChar>,
                                            UnsafeMutablePointer<UInt8>, Int) -> Int32
        let at: UnsafeRawPointer
        switch unsafe located("kajo_lower_foreign_table", library: library) {
        case .success(let l): unsafe at = l.address
        case .failure(let e): return e
        }
        let write = unsafe unsafeBitCast(at, to: TableFn.self)
        let text = Array(plan.text.utf8), triple = loweringTriple(triple)
        var message = [UInt8](repeating: 0, count: 1024)
        // An empty text still has an address, with no bytes.
        let bytes = text.isEmpty ? [UInt8(0)] : text
        let rc = bytes.withUnsafeBufferPointer { t in
            message.withUnsafeMutableBufferPointer { said in
                triple.withCString { a in
                    path.withCString { p in
                        unsafe write(t.baseAddress.unsafelyUnwrapped, text.count, a, used ? 0 : 1, p, said.baseAddress.unsafelyUnwrapped, said.count)
                    }
                }
            }
        }
        guard rc != 0 else { return nil }
        let why = String(decoding: message.prefix { $0 != 0 }, as: UTF8.self)
        return LoweringError(reason: why.isEmpty ? "the table's writer answered \(rc)" : why)
    }
}
