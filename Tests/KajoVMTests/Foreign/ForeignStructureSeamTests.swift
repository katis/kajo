// Calling C, structures, part 2 (docs/modules/ffi-structures.md): the
// engine's seam told of structures as bytes, from Swift alone: the
// experiment's 33 structures each way against the same function called by C,
// the sizes it refuses, the bytes it refuses, and a seeded loop over random
// bytes. Broken by hand: a kind told wrongly reads wrong
// (`aWrongKindReadsWrong`), so the comparison can fail.

import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoVM

private let shapeNames = ["in", "out", "through", "late", "changes", "pointer"]

@Suite struct ForeignStructureSeamTests {
    let engine = KajoForeign.engine

    /// The corpus, each with its kinds as an Array.
    var cases: [(c: kts_case, name: String, kinds: [UInt8])] {
        var n: Int32 = 0
        let p = kts_cases(&n)!
        return (0..<Int(n)).map { (p[$0], String(cString: p[$0].name), Array(UnsafeBufferPointer(start: p[$0].kinds, count: p[$0].kinds_bytes))) }
    }

    func call(_ fn: UnsafeMutableRawPointer?, _ args: [UInt8], _ result: [UInt8], _ sizes: [Int64],
              _ values: [UnsafeMutableRawPointer?], into out: UnsafeMutableRawPointer) -> Bool {
        guard let sig = engine.prepare(args, result, sizes) else { return false }
        defer { engine.release(sig) }
        var v = values
        engine.call(sig, UnsafeRawPointer(fn!), out, &v)
        return true
    }

    /// One way of passing `c` through the seam, told as `kinds`; nil when it
    /// was refused, or when the caller's bytes or a byte past the result's
    /// room changed.
    func through(_ c: kts_case, _ kinds: [UInt8], _ way: Int, _ seed: UInt64) -> UInt64? {
        let room = c.size + 64, size = Int64(c.size)
        let mem = (0..<3).map { _ in UnsafeMutableRawPointer.allocate(byteCount: room, alignment: 16) }
        defer { mem.forEach { $0.deallocate() } }
        for m in mem { m.initializeMemory(as: UInt8.self, repeating: 0xA7, count: room) }
        let s = mem[0], t = mem[1], out = mem[2]
        c.fill(s, seed)
        c.fill(t, seed &+ 1)
        let before = [UInt8](UnsafeRawBufferPointer(start: s, count: room))
        let f = c.functions, fn = [f.0, f.1, f.2, f.3, f.4, f.5][way]
        // Eight bytes for each scalar, in one block.
        let w = UnsafeMutablePointer<UInt64>.allocate(capacity: 20)
        defer { w.deallocate() }
        func at(_ i: Int) -> UnsafeMutableRawPointer { UnsafeMutableRawPointer(w + i) }
        w[0] = seed
        at(1).storeBytes(of: Int32(truncatingIfNeeded: seed), as: Int32.self)
        at(2).storeBytes(of: Double(seed) / 7, as: Double.self)
        at(3).storeBytes(of: Int8(truncatingIfNeeded: seed), as: Int8.self)
        at(4).storeBytes(of: s, as: UnsafeMutableRawPointer.self)
        for (i, v) in [1, -2, 3, -4, 5, -6, Int64(bitPattern: seed)].enumerated() { at(5 + i).storeBytes(of: v, as: Int64.self) }
        for (i, v) in [0.5, -1.5, 2.5, -3.5, 4.5, -5.5, Double(seed) / 7].enumerated() { at(12 + i).storeBytes(of: v, as: Double.self) }
        let ok: Bool
        switch way {
        case 0, 4: ok = call(fn, kinds, [8], [size], [s], into: out)
        case 1: ok = call(fn, [8], kinds, [size], [at(0)], into: out)
        case 2: ok = call(fn, [5] + kinds + [10] + kinds + [1], kinds, [size, size, size], [at(1), s, at(2), t, at(3)], into: out)
        case 3: ok = call(fn, [UInt8](repeating: 7, count: 7) + [UInt8](repeating: 10, count: 7) + kinds + [5], [8], [size],
                          (5..<19).map { at($0) } + [s, at(1)], into: out)
        default: ok = call(fn, [11], [8], [], [at(4)], into: out)
        }
        guard ok else { return nil }
        let answersIt = way == 1 || way == 2
        let end = answersIt ? max(c.size, 8) : 8
        for i in end..<room where out.load(fromByteOffset: i, as: UInt8.self) != 0xA7 { return nil }
        if way == 5 {
            for i in c.size..<room where s.load(fromByteOffset: i, as: UInt8.self) != 0xA7 { return nil }
            return out.load(as: UInt64.self) ^ c.fold(s) &* 3
        }
        // C had a copy: the caller's is as it was.
        guard before == [UInt8](UnsafeRawBufferPointer(start: s, count: room)) else { return nil }
        return answersIt ? c.fold(out) : out.load(as: UInt64.self)
    }

    @Test func eachStructureEachWayAsC() {
        var right = 0, all = 0, refused: [String] = [], wrong: [String] = []
        for (c, name, kinds) in cases {
            for way in 0..<shapeNames.count {
                // Past the limit by value it is refused; its pointer is not.
                if c.size > ForeignStructureKind.maxByValue && way != 5 {
                    if through(c, kinds, way, 77) == nil { refused.append("\(name) \(shapeNames[way])") }
                    continue
                }
                all += 1
                let bad = (0..<10).map { UInt64($0) &* 0x1234_5678_9ABC_DEF1 &+ 77 }.filter { through(c, kinds, way, $0) != c.direct(Int32(way), $0) }
                if bad.isEmpty { right += 1 } else { wrong.append("\(name) \(shapeNames[way]) seeds \(bad)") }
            }
        }
        print("foreign structures seam: right=\(right) of=\(all) structures=\(cases.count) refused by value past the limit=\(refused)")
        #expect(cases.count == 33)
        #expect(all == 32 * 6 + 1)
        #expect(wrong.isEmpty, "\(wrong)")
        #expect(refused.count == 5, "\(refused)")
    }

    /// The layout the VM computes from the bytes is the compiler's.
    @Test func theLayoutIsTheCompilers() {
        var bad: [String] = []
        for (c, name, kinds) in cases {
            let s = ForeignShape(kinds)
            if s?.size != c.size || s?.alignment != c.alignment { bad.append("\(name): \(s?.size ?? -1)/\(s?.alignment ?? -1), C \(c.size)/\(c.alignment)") }
        }
        print("foreign structures layout: \(cases.count - bad.count) of \(cases.count) as C's")
        #expect(bad.isEmpty, "\(bad)")
    }

    /// Told as other kinds of the same size, a structure reads wrong: the
    /// comparison above can fail.
    @Test func aWrongKindReadsWrong() throws {
        for (name, kinds) in [("f64x2", [12, 7, 7, 13] as [UInt8]), ("i64x2", [12, 10, 10, 13]), ("f32_i32", [12, 9, 9, 13])] {
            let c = try #require(cases.first { $0.name == name }).c
            let wrong = (0..<5).filter { through(c, kinds, $0, 77) != c.direct(Int32($0), 77) }
            #expect(wrong.count == 5, "\(name) told wrongly was right in \(5 - wrong.count) ways")
        }
    }

    /// The size is the VM's word against libffi's: a difference, one too
    /// many and one too few are each refused; so is a structure past 1024.
    @Test func aWrongSizeIsRefused() {
        func prepared(_ k: [UInt8], _ r: [UInt8], _ s: [Int64]) -> Bool {
            guard let sig = engine.prepare(k, r, s) else { return false }
            engine.release(sig)
            return true
        }
        let tail: [UInt8] = [12, 12, 7, 1, 13, 1, 13], two: [UInt8] = [12, 5, 5, 13]
        #expect(prepared(tail, [0], [24]))
        for s: [Int64] in [[16], [23], [25], [0], [-24], [], [24, 24], [Int64.max], [Int64.min]] { #expect(!prepared(tail, [0], s), "\(s)") }
        #expect(prepared([5] + two + tail, two, [8, 24, 8]))
        for s: [Int64] in [[24, 8, 8], [8, 24], [8, 24, 16], [8, 24, 8, 8]] { #expect(!prepared([5] + two + tail, two, s), "\(s)") }
        // An argument that is no structure has no size.
        #expect(prepared([5, 11], [0], []) && !prepared([5, 11], [0], [4]))
        func bytes(_ n: Int) -> [UInt8] { [12, 14, UInt8(n & 255), UInt8(n >> 8), 2, 13] }
        #expect(prepared(bytes(1024), [0], [1024]) && prepared([], bytes(1024), [1024]))
        #expect(!prepared(bytes(1025), [0], [1025]) && !prepared([], bytes(1025), [1025]))
        #expect(!prepared([12, 14, 128, 0, 7, 1, 13], [0], [1032]))
    }

    static let malformed: [(String, [UInt8])] = [
        ("a close with no open", [13]), ("an open never closed", [12, 5]), ("an inner one never closed", [12, 12, 5, 13]),
        ("an array outside a structure", [14, 2, 0, 5]), ("an empty structure", [12, 13]), ("an empty inner one", [12, 5, 12, 13, 13]),
        ("a void field", [12, 0, 13]), ("an array of 0", [12, 14, 0, 0, 5, 13]), ("an array cut", [12, 14, 2]),
        ("an array with no element", [12, 14, 2, 0, 13]), ("no such kind", [16]), ("no such kind inside", [12, 200, 13]),
        ("nine deep", [UInt8](repeating: 12, count: 9) + [5] + [UInt8](repeating: 13, count: 9)),
        ("arrays past the size", [12, 14, 0, 16, 14, 0, 16, 5, 13]), ("a close too many", [12, 5, 13, 13]),
        ("a void argument", [0]), ("seventeen arguments", [UInt8](repeating: 5, count: 17)),
    ]

    @Test func bytesThatAreNotWellFormedAreRefused() {
        for (what, k) in Self.malformed {
            #expect(engine.prepare(k, [0], []) == nil && engine.prepare(k, [0], [4]) == nil, "\(what)")
            // The VM's reader of a class's layout refuses them on its own.
            if what != "arrays past the size" { #expect(ForeignShape(k) == nil, "\(what), read by the VM") }
            if k != [0] { #expect(engine.prepare([], k, [4]) == nil, "\(what), as the result") }
        }
        let eight = [UInt8](repeating: 12, count: 8) + [5] + [UInt8](repeating: 13, count: 8)
        #expect(engine.prepare(eight, [0], [4]).map { engine.release($0) } != nil && ForeignShape(eight)?.size == 4)
        #expect(engine.prepare([], [], []) == nil, "no result's kind")
        // A class's own kind for a boolean is not the engine's.
        #expect(engine.prepare([12, 15, 13], [0], [1]) == nil && ForeignShape([12, 15, 13])?.size == 1)
    }

    /// Random bytes, seeded: the engine prepares a structure exactly when
    /// the VM's reader reads one of that size within the limit (libffi's
    /// size is compared in `prepare`), and neither reads outside the bytes
    /// (the address sanitizer's run says so).
    @Test func randomBytes() {
        var g = SplitMix(seed: 20261226)
        let some: [UInt8] = [1, 2, 3, 5, 7, 9, 10, 11, 12, 12, 13, 13, 13, 14, 0, 16]
        let runs = 200_000
        var prepared = 0, unread = 0, disagree: [[UInt8]] = []
        for _ in 0..<runs {
            let k: [UInt8] = [12] + (0..<g.below(16)).map { _ in some[g.below(some.count)] }
            let s = ForeignShape(k)
            let sig = engine.prepare(k, [0], [Int64(s?.size ?? 8)])
            let want = s.map { $0.size <= ForeignStructureKind.maxByValue } ?? false
            // Bytes that are more than one argument are not one structure.
            if s == nil {
                unread += 1
                if let sig { engine.release(sig); disagree += Self.isSeveral(k) ? [] : [k] }
                continue
            }
            if (sig != nil) != want { disagree.append(k) }
            if let sig { prepared += 1; engine.release(sig) }
        }
        print("foreign structures random: runs=\(runs) prepared=\(prepared) unread=\(unread) disagree=\(disagree.count)")
        #expect(disagree.isEmpty, "\(disagree.prefix(5))")
        #expect(prepared > 1000 && unread > 1000)
    }

    /// Whether a first structure is followed by more arguments.
    static func isSeveral(_ k: [UInt8]) -> Bool {
        (2..<k.count).contains { ForeignShape(Array(k[0..<$0])) != nil }
    }
}

private extension SplitMix {
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}
