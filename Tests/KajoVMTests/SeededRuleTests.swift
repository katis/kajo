// The seeded scheduler's rule (docs/modules/seeded-scheduler.md, part 7):
// its code is compiled only with -DKAJO_SEEDED. This test reads every
// file of Sources/KajoVM and of Tests/KajoVMTests/Seeded/: outside a
// `#if KAJO_SEEDED` block (or inside the `#else` of one, or inside an
// `#if !KAJO_SEEDED` block) no code names the scheduler (`Seeded...`,
// `seeded...`). Comments and string literals are removed first. A planted
// violation is found.

import Foundation
import Testing

private let seededRepo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().path

/// The lines of `text` that the default build compiles and that name the
/// seeded scheduler, as "line: text".
func seededNamesInDefaultBuild(_ text: String) -> [String] {
    var found: [String] = []
    // Each frame: does the default build skip this branch?
    var frames: [(cond: String, inElse: Bool)] = []
    func skipped() -> Bool {
        frames.contains { ($0.cond == "KAJO_SEEDED" && !$0.inElse) || ($0.cond == "!KAJO_SEEDED" && $0.inElse) }
    }
    var inBlockComment = false
    for (i, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        var line = String(raw)
        if inBlockComment {
            guard let e = line.range(of: "*/") else { continue }
            line = String(line[e.upperBound...])
            inBlockComment = false
        }
        while let s = line.range(of: "/*") {
            if let e = line.range(of: "*/", range: s.upperBound..<line.endIndex) {
                line.removeSubrange(s.lowerBound..<e.upperBound)
            } else {
                line = String(line[..<s.lowerBound])
                inBlockComment = true
            }
        }
        if let c = line.range(of: "//") { line = String(line[..<c.lowerBound]) }
        line = line.replacing(/"(?:\\.|[^"\\])*"/, with: "\"\"")
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#if ") {
            frames.append((String(t.dropFirst(4)).trimmingCharacters(in: .whitespaces), false))
            continue
        }
        if t.hasPrefix("#elseif") || t == "#else" {
            if !frames.isEmpty { frames[frames.count - 1].inElse = true }
            continue
        }
        if t == "#endif" {
            if !frames.isEmpty { frames.removeLast() }
            continue
        }
        if skipped() { continue }
        // No `\b` after the name: Swift's default word boundaries (UAX 29)
        // join `Seeded.isScheduled` into one word, so a trailing `\b`
        // matched nothing.
        if line.firstMatch(of: /\b(?:Seeded|seeded[A-Z])\w*/) != nil { found.append("\(i + 1): \(t)") }
    }
    return found
}

@Suite struct SeededRuleTests {
    @Test func theSeededSchedulerIsCompiledOnlyUnderItsFlag() throws {
        var files = 0, findings: [String] = []
        for dir in ["Sources/KajoVM", "Tests/KajoVMTests/Seeded"] {
            let base = seededRepo + "/" + dir
            for rel in FileManager.default.enumerator(atPath: base)?.compactMap({ $0 as? String }) ?? [] where rel.hasSuffix(".swift") {
                files += 1
                let text = try String(contentsOfFile: base + "/" + rel, encoding: .utf8)
                for f in seededNamesInDefaultBuild(text) { findings.append("\(dir)/\(rel):\(f)") }
            }
        }
        print("seeded-rule files=\(files) findings=\(findings.count)")
        #expect(files > 120)
        for f in findings { Issue.record("\(f): the seeded scheduler named outside #if KAJO_SEEDED") }
    }

    @Test func aPlantedNameIsFound() {
        let src = """
        #if KAJO_SEEDED
        let a = Seeded.isScheduled
        #else
        let b = Seeded.isScheduled
        #endif
        #if !KAJO_SEEDED
        let c = seededRefuses("x")
        #else
        let d = SeededThread.current()
        #endif
        // Seeded in a comment, "Seeded" in a string
        let e = "Seeded"
        func f() { seededWait() }
        """
        #expect(seededNamesInDefaultBuild(src) == ["4: let b = Seeded.isScheduled", "7: let c = seededRefuses(\"\")",
                                                  "13: func f() { seededWait() }"])
    }
}
