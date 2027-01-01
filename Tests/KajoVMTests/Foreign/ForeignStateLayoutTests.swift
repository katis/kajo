#if canImport(ObjectiveC)
import ObjectiveC
#endif
import Foundation
import Testing
@testable import KajoVM

// Calling C from apps, part 3, step 0a (docs/modules/ffi-apps.md): a new
// test switch of calling C moves no field a call loads. The switches lie
// inline, so they are the last stored field of the two classes that hold
// them, and a new switch goes after the ones a call reads.

private let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().path

/// The stored fields of class `name` in `source`, in their order: the `let`s
/// and `var`s at the class's own depth but the static ones and those whose
/// line opens a body (computed).
func storedFields(_ source: String, ofClass name: String) -> [String] {
    guard let start = source.range(of: "final class \(name)"), let open = source[start.upperBound...].firstIndex(of: "{") else { return [] }
    var depth = 0, out: [String] = []
    for line in source[open...].split(separator: "\n", omittingEmptySubsequences: false) {
        let code = line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line
        if depth == 1, !code.hasSuffix("{"), !code.trimmingCharacters(in: .whitespaces).hasSuffix("}"),
           let m = code.firstMatch(of: /^\s*(?:(?:public|package|private|nonisolated\(unsafe\)) )*(?:let|var) (\w+)/) {
            out.append(String(m.1))
        }
        for ch in code { if ch == "{" { depth += 1 } else if ch == "}" { depth -= 1 } }
        if depth <= 0 { break }
    }
    return out
}

/// Where each switch lies that `ForeignCall.swift` reads. A number here
/// moves only when a switch was put before others: put it last instead. nil:
/// a closure, whose place `offset(of:)` does not give: such a row names the
/// switch as read and checks nothing of where it lies.
private var switchPlaces: [(name: String, at: Int?, expected: Int?)] {
    typealias S = ForeignTestSwitches
    func at(_ k: PartialKeyPath<S>) -> Int? { MemoryLayout<S>.offset(of: k) }
    return [
        ("answerFails", at(\S.answerFails), 0), ("answerFailsSoftly", at(\S.answerFailsSoftly), 1),
        ("keyNotRooted", at(\S.keyNotRooted), 2), ("heapPointerPassed", at(\S.heapPointerPassed), 3),
        ("directForAny", at(\S.directForAny), 4), ("usesNotCounted", at(\S.usesNotCounted), 5),
        ("cacheIgnoresGeneration", at(\S.cacheIgnoresGeneration), 6), ("lengthsNotChecked", at(\S.lengthsNotChecked), 7),
        ("heldNotRefused", at(\S.heldNotRefused), 14), ("rootOnlyBuffers", at(\S.rootOnlyBuffers), 15),
        ("noDeadlineAfterCall", at(\S.noDeadlineAfterCall), 69), ("mainThreadNotChecked", at(\S.mainThreadNotChecked), 70),
        ("mainThreadThreadNotChecked", at(\S.mainThreadThreadNotChecked), 71), ("spanWholeWords", at(\S.spanWholeWords), 80),
        ("spanNotRooted", at(\S.spanNotRooted), 81), ("spanLengthOfObject", at(\S.spanLengthOfObject), 82),
        ("errnoAfterDoor", at(\S.errnoAfterDoor), 83), ("spanSlotKept", at(\S.spanSlotKept), 85),
        ("spanSlotsUnused", at(\S.spanSlotsUnused), 86),
        // Read when a binding is resolved, not by a call.
        ("releaseFindsByName", at(\S.releaseFindsByName), 112),
        ("resolveRootsLate", at(\S.resolveRootsLate), 118), ("whileOpening", at(\S.whileOpening), nil),
    ]
}

@Suite struct ForeignStateLayoutTests {
    /// Read in the source: the last stored field of each class is `switches`.
    @Test func theSwitchesAreTheLastStoredField() throws {
        for (file, name, atLeast) in [("ForeignCall.swift", "ForeignState", 13), ("ForeignEngine.swift", "ForeignConfig", 8)] {
            let text = try String(contentsOfFile: repoRoot + "/Sources/KajoVM/Foreign/" + file, encoding: .utf8)
            let fields = storedFields(text, ofClass: name)
            print("foreign layout: \(name) \(fields)")
            #expect(fields.count >= atLeast, "\(fields)")
            #expect(fields.last == "switches", "\(name): \(fields) (a field after the switches moves with every new switch)")
        }
    }

    /// The reader itself, on a class with each form it must and must not take.
    @Test func theReaderFindsTheStoredFieldsAlone() {
        let planted = """
        @safe final class Planted: Sendable {
            let first: Int
            private let second = unsafe LockedState.make([Int: Int]())
            static let shared = 1
            let third: (@Sendable (Int,
                                   Int) -> Void)?
            init() {
                let local = 1
            }
            /// var comment: Int
            var computed: Int { unsafe second.withLock { $0.count } }
            var longer: Int {
                1
            }
            let switches: ForeignTestSwitches
            let after = Atomic<Int>(0)  // a field after them
        }
        let outside = 1
        """
        #expect(storedFields(planted, ofClass: "Planted") == ["first", "second", "third", "switches", "after"])
    }

    /// Read in the running build: every other field lies before the switches.
    #if canImport(ObjectiveC)
    @Test func everyOtherFieldLiesBeforeTheSwitches() throws {
        let classes: [(AnyClass, Int)] = [(ForeignState.self, 13), (ForeignConfig.self, 8)]
        for entry in classes {
            let c: AnyClass = entry.0, atLeast = entry.1
            var n: UInt32 = 0
            let list = try #require(unsafe class_copyIvarList(c, &n))
            defer { unsafe free(list) }
            var places: [String: Int] = [:]
            for i in 0..<Int(n) {
                let iv = unsafe list[i]
                if let name = unsafe ivar_getName(iv) { places[unsafe String(cString: name)] = unsafe ivar_getOffset(iv) }
            }
            print("foreign layout: \(c) \(places.sorted { $0.value < $1.value }.map { "\($0.key)@\($0.value)" })")
            #expect(places.count >= atLeast)
            let at = try #require(places["switches"])
            let after = places.filter { $0.value > at }.keys.sorted()
            #expect(after.isEmpty, "\(c): \(after) lie after the switches (at \(at)) and move with every new switch")
        }
    }
    #endif

    /// Inside the switches: each one a call reads lies where it lay, and
    /// every one `ForeignCall.swift` reads has a row.
    @Test func aNewSwitchGoesAfterTheOnesACallReads() throws {
        let text = try String(contentsOfFile: repoRoot + "/Sources/KajoVM/Foreign/ForeignCall.swift", encoding: .utf8)
        let read = Set(text.matches(of: /(?:fs|\$0)\.switches\.(\w+)/).map { String($0.1) })
        let rows = Set(switchPlaces.map(\.name))
        #expect(read == rows, "read and with no row: \(read.subtracting(rows)); a row and not read: \(rows.subtracting(read))")
        for p in switchPlaces { #expect(p.at == p.expected, "\(p.name) lies at \(p.at ?? -1), not \(p.expected ?? -1): a new switch goes last") }
    }
}
