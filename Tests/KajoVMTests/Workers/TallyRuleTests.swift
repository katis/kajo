// The native tier, compiling in the process, part 2b, step 0a
// (docs/modules/native-tier-compile.md): every tally global of this test
// target (a top-level `let` whose type's name ends in `Tally`) is taken by
// one function only, or the pair is a row of `tallyRows` with its reason.
// Two tests that ran side by side shared one tally under one key and each
// emptied it at its start and its end (decision 98: the bound-late random
// test read `published=0` under the sanitizer). A rule every global of a
// kind must keep is kept by a test that reads the source (AGENTS.md), with
// a planted case for the form it must find.

import Foundation
import Testing

/// A function (or type) of the target that may name a tally besides the
/// one that takes it: the tally, the declaration's name and the reason.
let tallyRows: [(tally: String, function: String, reason: String)] = [
    ("randomScavenges", "runRandom", "adds each seed's count under its configuration; the interpreted test takes it"),
    ("randomScavengesNative", "runRandom", "adds; the native test takes it"),
    ("randomNative", "runRandom", "adds; the native test takes it"),
    ("randomHelper", "runRandom", "adds under HelperTally.key"),
    ("randomHelper", "nativeRandomPrograms",
     "takes under HelperTally.key, which names the suite (at start, bound late, replacing, with dependencies, and each compile thread's): no two suites that call the helper share a key (everySuiteThatCallsTheHelperHasAKeyOfItsOwn)"),
    ("randomLate", "runRandom", "adds; the bound-late test takes it"),
    ("randomLateNative", "runRandom", "adds; the bound-late test takes it"),
    ("randomScavengesLate", "runRandom", "adds; the bound-late test takes it"),
    ("randomReplacingLate", "runRandom", "adds; the replacing test takes it"),
    ("randomReplacingNative", "runRandom", "adds; the replacing test takes it"),
    ("randomScavengesReplacing", "runRandom", "adds; the replacing test takes it"),
    ("randomReplaced", "RandomReplacer", "adds the replacing step's counts at its finish; the replacing test takes it"),
    // Inlined sends, part 1a: the replacing test with dependencies has
    // tallies of its own.
    ("randomDepsLate", "runRandom", "adds; the dependencies test takes it"),
    ("randomDepsNative", "runRandom", "adds; the dependencies test takes it"),
    ("randomScavengesDeps", "runRandom", "adds; the dependencies test takes it"),
    ("randomDepsCounts", "runRandom", "adds the dependency counters; the dependencies test takes it"),
    ("randomDepsReplaced", "RandomReplacer", "adds at its finish with dependencies; the dependencies test takes it"),
    // Part 2c: the compile thread's two tests have tallies of their own.
    ("randomJit", "runRandom", "adds; the compile thread's test takes it"),
    ("randomJitNative", "runRandom", "adds; the compile thread's test takes it"),
    ("randomScavengesJit", "runRandom", "adds; the compile thread's test takes it"),
    ("randomJitReplacing", "runRandom", "adds; the compile thread's replacing test takes it"),
    ("randomJitReplacingNative", "runRandom", "adds; the compile thread's replacing test takes it"),
    ("randomScavengesJitReplacing", "runRandom", "adds; the compile thread's replacing test takes it"),
    ("randomJitReplaced", "RandomReplacer", "adds at its finish under the compile thread; its replacing test takes it"),
    // Part 3a: the hot compile thread's two tests have tallies of their own.
    ("randomHot", "runRandom", "adds; the hot test takes it"),
    ("randomHotNative", "runRandom", "adds; the hot test takes it"),
    ("randomScavengesHot", "runRandom", "adds; the hot test takes it"),
    ("randomHotCounts", "runRandom", "adds the workers' counters; the hot test takes it"),
    ("randomHotReplacing", "runRandom", "adds; the hot replacing test takes it"),
    ("randomHotReplacingNative", "runRandom", "adds; the hot replacing test takes it"),
    ("randomScavengesHotReplacing", "runRandom", "adds; the hot replacing test takes it"),
    ("randomHotReplacingCounts", "runRandom", "adds the workers' counters; the hot replacing test takes it"),
    ("randomHotReplaced", "RandomReplacer", "adds at its finish under the hot compile thread; its replacing test takes it"),
    // Inlined sends, part 1b: the inlining suites' tallies.
    ("randomInline", "runRandom", "adds; the inlining test takes it"),
    ("randomInlineNative", "runRandom", "adds; the inlining test takes it"),
    ("randomScavengesInline", "runRandom", "adds; the inlining test takes it"),
    ("randomInlineCounts", "runRandom", "adds the workers' counters; the inlining test takes it"),
    ("randomInlineWords", "runRandom", "adds the inlined sends; the inlining test takes it"),
    ("randomInlineReplacing", "runRandom", "adds; the inlining replacing test takes it"),
    ("randomInlineReplacingNative", "runRandom", "adds; the inlining replacing test takes it"),
    ("randomScavengesInlineReplacing", "runRandom", "adds; the inlining replacing test takes it"),
    ("randomInlineReplacingCounts", "runRandom", "adds the workers' counters; the inlining replacing test takes it"),
    ("randomInlineReplacingWords", "runRandom", "adds the inlined sends; the inlining replacing test takes it"),
    ("randomInlineReplaced", "RandomReplacer", "adds at its finish under the inlining compile thread; its replacing test takes it"),
    // Inlined sends, part 2: the special suite's tallies.
    ("randomSpecial", "runRandom", "adds; the special test takes it"),
    ("randomSpecialNative", "runRandom", "adds; the special test takes it"),
    ("randomScavengesSpecial", "runRandom", "adds; the special test takes it"),
    ("randomSpecialCounts", "runRandom", "adds the workers' counters; the special test takes it"),
    ("randomSpecialWords", "runRandom", "adds the inlined sends; the special test takes it"),
    ("randomSpecialForms", "runRandom", "adds the forms' answers and the special sends; the special test takes it"),
    // Inlined sends, part 3: the part 3 suite's tallies.
    ("randomPart3", "runRandom", "adds; the part 3 test takes it"),
    ("randomPart3Native", "runRandom", "adds; the part 3 test takes it"),
    ("randomScavengesPart3", "runRandom", "adds; the part 3 test takes it"),
    ("randomPart3Counts", "runRandom", "adds the workers' counters; the part 3 test takes it"),
    ("randomPart3Words", "runRandom", "adds the part's words and the blocks added; the part 3 test takes it"),
    // Inlined sends, part 4: the part 4 suite's tallies.
    ("randomPart4", "runRandom", "adds; the part 4 test takes it"),
    ("randomPart4Native", "runRandom", "adds; the part 4 test takes it"),
    ("randomScavengesPart4", "runRandom", "adds; the part 4 test takes it"),
    ("randomPart4Counts", "runRandom", "adds the workers' counters; the part 4 test takes it"),
    ("randomPart4Words", "runRandom", "adds the part's words; the part 4 test takes it"),
]

/// What the rule found in `files` (path and text): the tallies, and each
/// problem (a tally named by two functions outside the rows, or a row whose
/// pair the sources do not have).
func tallyRuleProblems(_ files: [(String, String)], rows: [(tally: String, function: String, reason: String)])
    -> (tallies: [String], problems: [String]) {
    let decl = try! Regex(#"^(?:@\w+(?:\([^)]*\))?\s+)*(?:public |private |fileprivate |internal )?(?:final )?(?:func|class|struct|enum|extension|actor)\s+(\w+)"#)
    let global = try! Regex(#"^let (\w+) = (\w+Tally)\(\)"#)
    var tallies: [String] = []
    // Each line without its comment, with the declaration it lies in.
    var lines: [(owner: String, text: String, file: String)] = []
    for (path, text) in files {
        var owner = "(top)"
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var l = String(raw)
            if let r = l.range(of: "//") { l = String(l[..<r.lowerBound]) }
            if let m = l.firstMatch(of: global) { tallies.append(String(m.output[1].substring!)); continue }
            if let m = l.firstMatch(of: decl) { owner = String(m.output[1].substring!) }
            lines.append((owner, l, path))
        }
    }
    var problems: [String] = []
    var used = Set<String>()
    for t in tallies {
        // Simple word boundaries: Swift's default joins `randomHelper.add`
        // into one word (AGENTS.md, the seeded rule test).
        let word = try! Regex("\\b" + t + "\\b").wordBoundaryKind(.simple)
        var owners: [String] = []
        for l in lines where l.text.contains(word) && !owners.contains(l.owner) { owners.append(l.owner) }
        for o in owners where rows.contains(where: { $0.tally == t && $0.function == o }) { used.insert(t + " " + o) }
        let takers = owners.filter { o in !rows.contains { $0.tally == t && $0.function == o } }
        if takers.count > 1 { problems.append("\(t) is named by \(takers.joined(separator: ", ")), and no row says why") }
    }
    for r in rows where !used.contains(r.tally + " " + r.function) {
        problems.append("the row \(r.tally) in \(r.function) names a pair the sources do not have")
    }
    return (tallies, problems)
}

@Suite struct TallyRuleTests {
    @Test func everyTallyIsTakenByOneFunctionOrHasARow() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        var files: [(String, String)] = []
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        while let u = e?.nextObject() as? URL {
            guard u.pathExtension == "swift", u.lastPathComponent != "TallyRuleTests.swift" else { continue }
            files.append((u.path, try String(contentsOf: u, encoding: .utf8)))
        }
        let r = tallyRuleProblems(files, rows: tallyRows)
        print("tally-rule files=\(files.count) tallies=\(r.tallies.count) rows=\(tallyRows.count) problems=\(r.problems.count)")
        #expect(r.tallies.count >= 11, "the scan found \(r.tallies)")
        #expect(r.problems.isEmpty, "\(r.problems)")
    }

    /// Calling C, part 4a, step 0: every suite that calls the primitive
    /// helper's random programs (`nativeRandomPrograms`) takes the helper's
    /// tally under a key of its own (`HelperTally.key`). Decision 123: the
    /// suite with dependencies and the replacing suite both read
    /// `<config>-late-replacing`, and the Linux gate's dependencies suite read
    /// a tally of 0 (the replacing suite, beside it, had taken the count).
    @Test func everySuiteThatCallsTheHelperHasAKeyOfItsOwn() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("RandomPrograms.swift")
        let src = try String(contentsOf: file, encoding: .utf8)
        let calls = src.components(separatedBy: "try nativeRandomPrograms(").count - 1
        var keys: [String: String] = [:]
        var clashes: [String] = []
        for s in helperSuites {
            let k = s.flags.key(.oneWorker)
            if let other = keys[k] { clashes.append("\(s.name) and \(other) share \(k)") }
            keys[k] = s.name
        }
        print("helper-keys suites=\(helperSuites.count) calls=\(calls) distinct=\(keys.count) clashes=\(clashes)")
        // `inlineRandom` is one call site for two suites.
        #expect(calls + 1 == helperSuites.count, "a suite that calls the helper has no row in helperSuites")
        #expect(clashes.isEmpty, "\(clashes)")
    }

    /// The planted cases: a tally two tests take, and a stale row.
    @Test func thePlantedSharedTallyAndStaleRowAreFound() {
        let src = """
        let shared = LateTally()
        @Test(arguments: [1, 2])
        func first(_ x: Int) { _ = shared.take(x) }
        @Test func second() {
            _ = shared.take(1) // a second taker
        }
        """
        let r = tallyRuleProblems([("planted.swift", src)], rows: [("shared", "gone", "a stale row")])
        print("tally-rule planted problems=\(r.problems)")
        #expect(r.tallies == ["shared"])
        #expect(r.problems.contains { $0.contains("named by first, second") })
        #expect(r.problems.contains { $0.contains("the row shared in gone") })
    }
}

/// The suites that call `nativeRandomPrograms`, each with the task-local
/// flags it runs under (calling C, part 4a, step 0).
struct HelperSuiteFlags {
    var late = false, replacing = false, deps = false, jit = false, mode = "all"
    var inline = false, special = false, part3 = false, part4 = false

    func key(_ c: RandomConfig) -> String {
        NativeTest.$lateBinding.withValue(late) {
            NativeTest.$replacing.withValue(replacing) {
                NativeTest.$dependencies.withValue(deps) {
                    NativeTest.$jit.withValue(jit) {
                        NativeTest.$jitMode.withValue(mode) {
                            NativeTest.$jitInline.withValue(inline) {
                                NativeTest.$jitSpecial.withValue(special) {
                                    NativeTest.$jitPart3.withValue(part3) {
                                        NativeTest.$jitPart4.withValue(part4) { HelperTally.key(c) }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

let helperSuites: [(name: String, flags: HelperSuiteFlags)] = [
    ("native", HelperSuiteFlags()),
    ("late", HelperSuiteFlags(late: true)),
    ("replacing", HelperSuiteFlags(late: true, replacing: true)),
    ("dependencies", HelperSuiteFlags(late: true, replacing: true, deps: true)),
    ("jit", HelperSuiteFlags(jit: true)),
    ("jit-replacing", HelperSuiteFlags(replacing: true, jit: true)),
    ("hot", HelperSuiteFlags(jit: true, mode: "hot")),
    ("hot-replacing", HelperSuiteFlags(replacing: true, jit: true, mode: "hot")),
    ("inline", HelperSuiteFlags(jit: true, mode: "hot", inline: true)),
    ("inline-replacing", HelperSuiteFlags(replacing: true, jit: true, mode: "hot", inline: true)),
    ("special", HelperSuiteFlags(jit: true, mode: "hot", inline: true, special: true)),
    ("part3", HelperSuiteFlags(jit: true, mode: "hot", inline: true, special: true, part3: true)),
    ("part4", HelperSuiteFlags(jit: true, mode: "hot", inline: true, special: true, part3: true, part4: true)),
]
