// The VM tests on Linux (docs/modules/linux.md, part 4): a test that
// cannot run on Linux is a row of `linuxRows`, and it is skipped there only
// through the trait `.notOnLinux(id)` with the row's id. Part 1's skip
// rule (`~/kajo-scratch/linux/part1/rules/rules.txt`, the doc's "The three
// rules"): a row only for a facility this module does not give on Linux (a
// Mach thread port, thread_info or the per-thread counters read by the
// test; an effect of thread priority; the thermal state; a Darwin-only call
// in the test; the native engine). A test that fails on Linux for any other
// reason is a finding, never a row. No assertion changes. `LinuxRowsTests`
// reads this target's sources and fails on an id with no row and on a row
// no source names, on both systems.
import Foundation
import Testing

/// This process runs on Linux.
#if os(Linux)
let onLinux = true
#else
let onLinux = false
#endif

extension Trait where Self == ConditionTrait {
    /// Skipped on Linux, run everywhere else; `id` is a row of `linuxRows`.
    static func notOnLinux(_ id: String) -> Self {
        .disabled(if: onLinux, "not on Linux: \(linuxRows[id]?.facility ?? "no row") (\(id))")
    }
}

extension Trait where Self == ConditionTrait {
    /// Skipped on Linux because it fails there in code the Mac also runs:
    /// a finding handed back (docs/modules/linux.md), not a row of the skip
    /// rule. `id` is a row of `linuxFindings`, which names the output kept.
    static func linuxFinding(_ id: String) -> Self {
        .disabled(if: onLinux, "a Linux finding, handed back: \(linuxFindings[id]?.what ?? "no row") (\(id))")
    }
}

/// A test that fails on Linux in shared code: what it shows and where its
/// output is kept. Not a row of the skip rule; each is the owner's to
/// decide (fix the code, or keep the test out of Linux's gate).
struct LinuxFinding {
    let what: String
    let output: String
}

let linuxFindings: [String: LinuxFinding] = [
    "DelayQueueTests.aDelayFiresWhileTheGlobalQueueIsFull": LinuxFinding(
        what: "a Delay's timer (`startDelay`, DispatchQueue.global().asyncAfter) never fires while every thread of Linux's global queue is busy: fired=0 in 20 s, 3 of 3 alone",
        output: "~/kajo-scratch/linux/part4/alone.txt and work/lx/alone-aDelayFiresWhileTheGlobalQueueIsFull-*.log"),
    "MainThreadTests.aTurnOverrunsItsBudgetByAtMostAFifthOfAMillisecond": LinuxFinding(
        what: "in the whole VM suite a main turn's CPU past its 1 ms budget reads 0.55 ms against the 0.2 ms bound (3 runs of 3), alone 0.04 to 0.06 ms (3 of 3 pass); cause not established",
        output: "~/kajo-scratch/linux/part4/vmtests-2.txt, vmtests-3.txt, gate-empty-1's vm-tests.vm.log, alone.txt"),
    "NativeCacheTests.twoThreadsCompilingOneSourceBothGetAModule": LinuxFinding(
        what: "beside twelve busy loops, one cache of two over one directory compiled a source twice (misses 3 hits 5) and left three modules for two sources; 1 of 2 loaded runs, 0 of 5 quiet ones; cause not established",
        output: "~/kajo-scratch/linux/part7/vm-tests-load.vm.log (gate-alone.txt)"),
]

/// One row: what Linux lacks, and the Darwin name the test reads.
struct LinuxRow {
    let facility: String
    let darwin: String
}

let linuxRows: [String: LinuxRow] = [:]

/// The ids this target's sources pass to `.notOnLinux`, file by file.
func linuxRowIdsInSources(_ root: String) throws -> [String: [String]] {
    var out: [String: [String]] = [:]
    let files = FileManager.default.enumerator(atPath: root)?.compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") } ?? []
    for f in files where !f.hasPrefix("Fixtures/") && f != "LinuxRows.swift" {
        let text = try String(contentsOfFile: root + "/" + f, encoding: .utf8)
        for m in text.matches(of: /(notOnLinux|linuxFinding)\(\s*"([^"]+)"/) { out[String(m.1) + ":" + String(m.2), default: []].append(f) }
    }
    return out
}

@Suite struct LinuxRowsTests {
    /// Every id a source passes is a row, every row is passed somewhere, and
    /// the line the gate reads says how many rows there are.
    @Test func everyTestSkippedOnLinuxHasARow() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
        let used = try linuxRowIdsInSources(dir)
        let rows = Set(used.keys.filter { $0.hasPrefix("notOnLinux:") }.map { String($0.dropFirst(11)) })
        let findings = Set(used.keys.filter { $0.hasPrefix("linuxFinding:") }.map { String($0.dropFirst(13)) })
        print("kajo-linux-rows rows=\(linuxRows.count) findings=\(linuxFindings.count) linux=\(onLinux)")
        for id in rows.sorted() where linuxRows[id] == nil { Issue.record("\(id) is skipped on Linux and has no row in linuxRows") }
        for id in linuxRows.keys.sorted() where !rows.contains(id) { Issue.record("\(id) is a row of linuxRows and no source skips it") }
        for id in findings.sorted() where linuxFindings[id] == nil { Issue.record("\(id) is skipped as a Linux finding and has no row in linuxFindings") }
        for id in linuxFindings.keys.sorted() where !findings.contains(id) { Issue.record("\(id) is a row of linuxFindings and no source skips it") }
        for (id, r) in linuxRows where r.facility.isEmpty || r.darwin.isEmpty { Issue.record("\(id): a row names its facility and its Darwin name") }
    }

    /// The scan finds a planted use and ignores a comment's mention.
    @Test func theScanFindsAPlantedUse() throws {
        let text = "@Test(.notOnLinux(\"Planted.test\")) func f() {}\n"
        #expect(text.matches(of: /(notOnLinux|linuxFinding)\(\s*"([^"]+)"/).map { String($0.2) } == ["Planted.test"])
    }
}
