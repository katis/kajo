// The lookup cache's lines of two entries (docs/modules/lookup-step.md):
// which pairs a line keeps, and that emptying it empties both.

import Testing
@testable import KajoVM

/// 16 classes that inherit 64 methods, `s0` to `s63`, which answer their
/// number: pairs enough that lines have three of them.
private let cacheClasses = 16, cacheSelectors = 64
private let cacheSource: String = {
    var s = "class Top Object 0\n"
    for k in 0..<cacheSelectors { s += "method Top s\(k) temps=0\n  push_int \(k)\n  return_top\nend\n" }
    for c in 0..<cacheClasses {
        s += "class C\(c) Top 0\nmethod UndefinedObject make\(c) temps=0\n  push_lit @C\(c)\n  send basicNew 0\n  return_top\nend\n"
        s += "method C\(c) perform\(c): temps=0 prim=86\n  push_int -1\n  return_top\nend\n"
    }
    return s
}()

/// A class's number and a selector's.
private struct CachePair: Hashable {
    let cls: Int
    let sel: Int
}

enum BrokenEmptying { case none, secondKept, unnoted }

private struct CacheRig {
    let h: Harness
    let objects: [Oop]

    init(_ broken: BrokenEmptying = .none) throws {
        var sw = TestSwitches()
        sw.flushKeepsSecondEntries = broken == .secondKept
        sw.fillsNotNoted = broken == .unnoted
        h = try Harness(cacheSource, switches: sw)
        objects = try (0..<cacheClasses).map { [h] in try h.run("make\($0)", []).get() }
    }

    func words(_ p: CachePair) -> (cls: UInt64, sel: UInt64) { (h.image.classIndex(named: "C\(p.cls)")!, h.image.symbol("s\(p.sel)")!.raw) }
    func line(_ p: CachePair) -> Int { let w = words(p); return cacheIndex(w.cls, w.sel) }

    /// The lines of the other pairs these tests send: `make0`... to nil,
    /// `basicNew` to each class and each class's `perform`.
    private func otherLines() throws -> Set<Int> {
        let om = h.om
        func sel(_ n: String) throws -> UInt64 { try #require(h.image.symbol(n), "no Symbol \(n)").raw }
        var out: Set<Int> = []
        for c in 0..<cacheClasses {
            let ci = words(CachePair(cls: c, sel: 0)).cls
            out.insert(cacheIndex(om.classIndex(of: h.image.nilObject), try sel("make\(c)")))
            out.insert(cacheIndex(om.classIndex(of: om.classOop(ci)), try sel("basicNew")))
            out.insert(cacheIndex(ci, try sel("perform\(c):")))
        }
        return out
    }

    /// Three pairs that share a line (three classes, by the hash), a line no
    /// other pair the tests send lies on. The precondition: there is such a
    /// line, and nothing stands on it. It fails with its own words when the
    /// image's layout has moved, so that is not read as the cache's fault.
    func three() throws -> [CachePair] {
        let others = try otherLines()
        var lines: [Int: [CachePair]] = [:]
        for c in 0..<cacheClasses { for s in 0..<cacheSelectors { lines[line(CachePair(cls: c, sel: s)), default: []].append(CachePair(cls: c, sel: s)) } }
        let shared = lines.filter { $0.value.count >= 3 }.keys.sorted()
        let free = shared.filter { !others.contains($0) }
        print("lookup cache: precondition: \(shared.count) lines with three pairs, \(free.count) of them with no other pair the tests send")
        let at = try #require(free.first, "precondition: every line with three pairs has another pair the tests send: the image's layout, not the cache")
        let p = Array(lines[at]!.prefix(3))
        for half in [0, InterpreterState.cacheLines] {
            let e = unsafe h.interpreter.state[0].cache[at + half]
            try #require(e.selector == 0, "precondition: line \(at) holds class \(e.classIndex) selector \(e.selector) before the test: the image's layout, not the cache")
        }
        return p
    }

    /// The send, its answer and whether the full lookup ran for it.
    func send(_ p: CachePair) throws -> (answer: Int64, missed: Bool) {
        let before = h.interpreter.counters.cacheMisses
        let v = try h.interpreter.run(on: h.stack, receiver: objects[p.cls], selector: "s\(p.sel)", arguments: []).get()
        return (v.smallIntegerValue, h.interpreter.counters.cacheMisses != before)
    }

    /// Which of `ps` the line's first and second entry hold (nil: another or none).
    func entries(_ ps: [CachePair]) -> [Int?] {
        [0, InterpreterState.cacheLines].map { half in
            let e = unsafe h.interpreter.state[0].cache[line(ps[0]) + half]
            return ps.firstIndex { let w = words($0); return e.classIndex == w.cls && e.selector == w.sel }
        }
    }
}

/// A fill by hand and an emptying (the exit test's process).
private func leaveAnEntry(unnoted: Bool) throws {
    let t = try CacheRig()
    let cache = unsafe t.h.interpreter.state[0].cache
    cacheFill(cache, InterpreterState.cacheEntries, 5, 1, 16, 16, unnoted: unnoted)
    t.h.interpreter.machine.flushCache()
    t.h.destroy()
}

@Suite struct LookupCacheTests {
    /// Two pairs of one line both stay, and of three the one asked for
    /// longest ago leaves.
    @Test func aLineKeepsTheTwoPairsAskedForLast() throws {
        let t = try CacheRig()
        defer { t.h.destroy() }
        let p = try t.three()
        var said: [String] = []
        // Pair, whether it misses, and the line after it.
        let steps: [(Int, Bool, [Int?])] = [
            (0, true, [0, nil]), (1, true, [1, 0]), (0, false, [0, 1]), (1, false, [1, 0]), (0, false, [0, 1]),
            (2, true, [2, 0]), (0, false, [0, 2]), (2, false, [2, 0]), (1, true, [1, 2]), (0, true, [0, 1]),
        ]
        for (i, missed, after) in steps {
            let r = try t.send(p[i]), e = t.entries(p)
            said.append("\(i):\(r.missed ? "miss" : "hit")")
            #expect(r.answer == Int64(p[i].sel))
            #expect(r.missed == missed && e == after, "step \(said.count): \(r) \(e), not \(missed) \(after)")
        }
        print("lookup cache: line \(t.line(p[0])) of \(InterpreterState.cacheLines), pairs \(p.map { "C\($0.cls)>>s\($0.sel)" }): \(said)")
    }

    /// `perform:` asks with no probe before it sends (its arity check): a
    /// pair the line holds stays there once.
    @Test func anAskWithNoProbeDoesNotDoubleAPair() throws {
        let t = try CacheRig()
        defer { t.h.destroy() }
        let p = try t.three()
        for i in [1, 0] { _ = try t.send(p[i]) }
        #expect(t.entries(p) == [0, 1])
        for i in [0, 1, 1, 0] {
            let before = t.h.interpreter.counters.cacheMisses
            let v = try t.h.interpreter.run(on: t.h.stack, receiver: t.objects[p[i].cls], selector: "perform\(p[i].cls):",
                                            arguments: [t.h.image.symbol("s\(p[i].sel)")!]).get()
            // The perform's own selector may miss; the performed pair does not.
            print("lookup cache: perform of \(i): answer \(v.smallIntegerValue), misses \(t.h.interpreter.counters.cacheMisses - before), line \(t.entries(p))")
            #expect(v.smallIntegerValue == Int64(p[i].sel))
            #expect(t.entries(p) == [i, 1 - i])
        }
    }

    /// An override loaded while the inherited method's pair stands in the
    /// line's second entry. Broken: the second entries are kept, or the
    /// fills were not noted.
    @Test(arguments: [BrokenEmptying.none, .secondKept, .unnoted])
    func emptyingALineEmptiesBothEntries(broken: BrokenEmptying) throws {
        let t = try CacheRig(broken)
        defer { t.h.destroy() }
        let p = try t.three()
        for i in [0, 1] { _ = try t.send(p[i]) }
        #expect(t.entries(p) == [1, 0])
        try t.h.image.load([(file: "over.kasm", text: "method C\(p[0].cls) s\(p[0].sel) temps=0\n  push_int 100\n  return_top\nend\n")])
        let r = try t.send(p[0])
        print("lookup cache: broken=\(broken) after the override: answer \(r.answer), missed \(r.missed)")
        #expect(r.answer == (broken != .none ? Int64(p[0].sel) : 100))
        let cache = unsafe t.h.interpreter.state[0].cache
        t.h.interpreter.machine.flushCache()
        #expect(cacheIsEmpty(cache, InterpreterState.cacheEntries) == (broken == .none))
    }

    /// Both forms of a cache, filled in k lines (and in the last, whose bit
    /// is a word's highest), then emptied: nothing is left, either side of
    /// the count at which the whole is emptied at once. Not noted: all of it
    /// is left.
    @Test(arguments: [InterpreterState.cacheEntries, InterpreterState.cacheLines], [false, true])
    func anEmptyingLeavesNoEntry(entries: Int, unnoted: Bool) {
        let lines = InterpreterState.cacheLines, cache = makeCache(entries)
        defer { destroyCache(cache) }
        #expect(cacheIsEmpty(cache, entries))
        var said: [String] = []
        for k in [0, 1, 2, 64, lines / 2 - 1, lines / 2, lines / 2 + 1, lines] {
            for i in 0..<k {
                let line = (lines - 1 + i * 1009) & (lines - 1)
                for sel in 1...2 { cacheFill(cache, entries, line, UInt64(line) + 1, UInt64(sel) << 4, 16, unnoted: unnoted) }
            }
            let left = { (0..<entries).filter { cache[$0].selector != 0 }.count }
            let before = left()
            #expect(before == (entries == lines ? k : 2 * k) || unnoted && before > 0)
            cacheEmpty(cache, entries)
            said.append("\(k):\(before)->\(left())")
            #expect(left() == (unnoted ? before : 0))
            #expect(cacheIsEmpty(cache, entries) == (left() == 0))
        }
        print("lookup cache: \(entries) entries unnoted=\(unnoted) lines filled:entries->left \(said)")
    }

    #if DEBUG
    /// A write that went round the note, with no switch on: the look after
    /// the next emptying ends the process, with its own words. Not under the
    /// thread sanitizer: the child of an exit test is started without the
    /// sanitizer's library inserted, and its runtime ends it with SIGABRT
    /// ("Interceptors are not working") before the body, an empty one's too.
    @Test(.disabled(if: underThreadSanitizer, "the sanitizer ends an exit test's child before its body"))
    func aDebugBuildTrapsOnAnEntryLeft() async throws {
        await #expect(processExitsWith: .success) { try leaveAnEntry(unnoted: false) }
        let r = try #require(await #expect(processExitsWith: .failure, observing: [\.standardErrorContent]) { try leaveAnEntry(unnoted: true) })
        let said = String(decoding: r.standardErrorContent, as: UTF8.self)
        #expect(said.contains("an entry of the lookup cache is left after an emptying"), "\(said.suffix(300))")
    }
    #endif

    /// Rule 4 of the brief: at most 128 KiB in one interpreter's state.
    @Test func theCacheIsAtMost128KiB() {
        let bytes = InterpreterState.cacheEntries * MemoryLayout<CacheEntry>.stride
        print("lookup cache: \(bytes) bytes")
        #expect(bytes <= 128 * 1024)
        #expect(InterpreterState.cacheLines.nonzeroBitCount == 1)
    }
}
