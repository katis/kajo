// Process 2, step E (docs/modules/process-2.md): `docs/INVARIANTS.md` and
// `docs/STATUS.md` are read here and compared with the tree. A row of the
// invariants names the check that holds it; a check that was renamed or
// removed, a broken variant that no row names, and a gap that is not
// counted at the file's top each fail. A cell of the status page holds one
// of five words, and the gates it names exist. What this cannot see: whether
// a sentence is true, whether the named check holds it, and whether an id
// was used before by a row that is gone.
//
// By hand, a changed copy is read in place of a file (the copy must fail):
// `KAJO_INVARIANTS_MD=<file>`, `KAJO_STATUS_MD=<file>`.

import Foundation
import Testing

private let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().path

/// The switches of `switchTable` that are not a broken variant of a rule,
/// each with what it is. Every other switch is named by a row.
let switchesThatBreakNoRule: [String: String] = [
    "TestSwitches.noSmallFloatPath": "comparison: the same answers by the slower path",
    "TestSwitches.noFusion": "comparison: the same program without fused instructions",
    "VMTestSwitches.buildingPauseUs": "widens a window",
    "VMTestSwitches.slowPeek": "turns a test's primitive on (TEST-9)",
    "VMTestSwitches.internPauseUs": "widens a window",
    "VMTestSwitches.internSlowAllocation": "forces a path the product has",
    "VMTestSwitches.symbolBucketMax": "a smaller limit",
    "NativeCompileTestSwitches.holdRunTimeRequests": "holds a state for a test",
    "NativeCompileTestSwitches.nativeVerifyEveryStop": "more verifying",
    "StartOverTestSwitches.everySlowWay": "forces a path the product has",
    "ForeignTestSwitches.answerFails": "forces a state the product can reach",
    "ForeignTestSwitches.beforeDoor": "a test's hook",
    "ForeignTestSwitches.afterAway": "a test's hook",
    "ForeignTestSwitches.watcherBeforeSleep": "a test's hook",
    "ForeignTestSwitches.awaySeam": "a test's hook",
    "ForeignTestSwitches.whileOpening": "a test's hook",
    "ForeignTestSwitches.awayMutexWay": "comparison: the way with a lock",
    "ForeignTestSwitches.spanSlotsUnused": "comparison: ordinary pending roots",
    "NurseryTestSwitches.promotionReserveBlocks": "a smaller reserve",
    "NurseryTestSwitches.keptAcrossNurseries": "forces a path the product has",
    "MarkingTestSwitches.literalGrey": "a part of the `literal` protocol",
    "MarkingTestSwitches.noStalls": "comparison: the fallbacks of before",
    "MarkingTestSwitches.stallsWithoutMarker": "lets a test be the marker",
    "MarkingTestSwitches.markerSlowdown": "a slower marker",
    "MarkingTestSwitches.youngRootsInStop": "comparison: the scan in the stop",
    "MarkingTestSwitches.stallRelocation": "a measured option",
    "RelocationTestSwitches.manualRelocation": "lets a test be the relocator",
    "YoungTestSwitches.hook": "a test's hook",
    "YoungTestSwitches.hookContext": "a test's hook",
]

/// The files a check can be in, read once.
struct CheckedTree {
    /// The functions each file's name declares, under Tests/ and under
    /// models/Tests/ (two files of one name count as one).
    var tests: [String: Set<String>] = [:]
    var models: [String: Set<String>] = [:]
    /// The core's sources in one text, and the functions they declare.
    var sources = ""
    var functions: Set<String> = []
    var fields: Set<String> = []
    var gates: Set<String> = []
    var scheduled: Set<String> = []
    var byHand: Set<String> = []

    static func read(_ path: String) throws -> String { try String(contentsOfFile: repoRoot + "/" + path, encoding: .utf8) }
    static func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: repoRoot + "/" + path) }

    private static func swiftFiles(_ dir: String) throws -> [(name: String, text: String)] {
        let all = FileManager.default.enumerator(atPath: repoRoot + "/" + dir)?.compactMap { $0 as? String } ?? []
        return try all.filter { $0.hasSuffix(".swift") && !$0.contains("Fixtures/") }.sorted()
            .map { (String($0.split(separator: "/").last ?? ""), try read(dir + "/" + $0)) }
    }

    /// The names after `func ` in `text`.
    private static func declared(_ text: String) -> Set<String> {
        Set(text.components(separatedBy: "func ").dropFirst().map { String($0.prefix { $0 == "_" || $0.isLetter || $0.isNumber }) })
    }

    init() throws {
        for f in try Self.swiftFiles("Tests") { tests[f.name, default: []].formUnion(Self.declared(f.text)) }
        for f in try Self.swiftFiles("models/Tests") { models[f.name, default: []].formUnion(Self.declared(f.text)) }
        sources = try Self.swiftFiles("Sources/KajoVM").map(\.text).joined(separator: "\n")
        functions = Self.declared(sources)
        fields = Set(try allSwitchFields())
        // The gates are the labels of `gl_spec`'s case; the runs that are
        // scheduled are the two scripts' lists.
        let lib = try Self.read("scripts/gates-lib.sh")
        let spec = lib.components(separatedBy: "\ngl_spec() {").last?.components(separatedBy: "\n}\n").first ?? ""
        for m in spec.matches(of: /(?m)^    ([a-z][a-z-]*\*?)\)/) { gates.insert(String(m.1)) }
        for script in ["nightly.sh", "weekly.sh"] {
            let text = try Self.read("scripts/" + script)
            if let m = text.firstMatch(of: /(?m)^gates=\(([^)]*)\)/) {
                scheduled.formUnion(m.1.split(whereSeparator: \.isWhitespace).map(String.init))
            }
        }
        // The weekly run adds the Mac's matrix and, for each device label, one
        // and a generated app that calls C.
        let weekly = try Self.read("scripts/weekly.sh")
        for m in weekly.matches(of: /label=([a-z]+)/) { scheduled.formUnion(["matrix-" + m.1, "foreign-" + m.1]) }
        if weekly.contains("gl_gate matrix-mac") { scheduled.insert("matrix-mac") }
        let broken = try Self.read("scripts/broken-variants.sh")
        for m in broken.matches(of: /(?m)^  "([A-Za-z-]+)\|/) { byHand.insert(String(m.1)) }
    }

    func isGate(_ g: String) -> Bool {
        gates.contains(g) || gates.contains { $0.hasSuffix("*") && g.hasPrefix($0.dropLast()) && scheduled.contains(g) }
    }

    private func has(_ function: String, in file: String, _ files: [String: Set<String>]) -> String? {
        guard let declared = files[file] else { return "no file \(file)" }
        return declared.contains(function) ? nil : "\(file) has no func \(function)"
    }

    /// What is wrong with one named check, or nil.
    func problem(_ check: String) -> String? {
        let parts = check.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return "`\(check)` is no check" }
        let words = parts[1].split(separator: " ").map(String.init)
        switch parts[0] {
        case "test", "model":
            guard words.count == 2 else { return "`\(check)` names no file and function" }
            return has(words[1], in: words[0], parts[0] == "test" ? tests : models)
        case "variant":
            return fields.contains(parts[1]) ? nil : "no switch \(parts[1])"
        case "by-hand":
            return byHand.contains(parts[1]) ? nil : "scripts/broken-variants.sh has no \(parts[1])"
        case "verifier":
            if parts[1].hasPrefix("\""), parts[1].hasSuffix("\""), parts[1].count > 2 {
                let said = String(parts[1].dropFirst().dropLast())
                return sources.contains(said) ? nil : "no failure in Sources/KajoVM says \(parts[1])"
            }
            return functions.contains(parts[1]) ? nil : "no verifier \(parts[1])"
        case "claim":
            guard words.count == 2, let n = Int(words[1]), let doc = try? Self.read("docs/models/\(words[0]).md") else { return "no model \(parts[1])" }
            // A claim is `<n>. **...` under the heading of the claims.
            var inClaims = false
            for line in doc.split(separator: "\n") {
                if line.hasPrefix("## ") { inClaims = ["## Claim", "## Claims", "## What is modelled"].contains(String(line)) }
                if inClaims && line.hasPrefix("\(n). ") { return nil }
            }
            return "docs/models/\(words[0]).md has no claim \(n)"
        case "kernel":
            let names = parts[1].components(separatedBy: ">>")
            guard names.count == 2, let text = try? Self.read("kernel/Tests/\(names[0]).class.st") else { return "no kernel test class in \(parts[1])" }
            return text.contains("\(names[0]) >> \(names[1]) [") ? nil : "\(names[0]) has no \(names[1])"
        case "gate":
            return isGate(parts[1]) ? nil : "no gate \(parts[1])"
        case "script":
            return !parts[1].contains("/") && Self.exists("scripts/" + parts[1]) ? nil : "no script \(parts[1])"
        default:
            return "`\(check)`: \(parts[0]) is no kind of check"
        }
    }

    /// What is wrong with one place a rule is stated in, or nil.
    func placeProblem(_ place: String) -> String? {
        if place == "AGENTS.md" { return nil }
        if place.hasSuffix(".md") { return Self.exists("docs/modules/" + place) ? nil : "no docs/modules/\(place)" }
        let words = place.split(separator: " ").map(String.init)
        guard words.count == 2 else { return "`\(place)` is no place" }
        func file(_ dir: String, _ prefix: String) -> Bool {
            ((try? FileManager.default.contentsOfDirectory(atPath: repoRoot + "/" + dir)) ?? []).contains { $0.hasPrefix(prefix) }
        }
        switch words[0] {
        case "ADR": return words[1].count == 4 && file("docs/adr", words[1] + "-") ? nil : "no \(place)"
        case "decision": return file("docs/decisions", words[1] + "-") ? nil : "no \(place)"
        case "model": return Self.exists("docs/models/\(words[1]).md") ? nil : "no \(place)"
        default: return "`\(place)` is no place"
        }
    }
}

/// The cells of a Markdown table's line.
private func cells(_ line: Substring) -> [String] {
    var parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    if parts.first == "" { parts.removeFirst() }
    if parts.last == "" { parts.removeLast() }
    return parts
}

/// The names in backticks.
private func quoted(_ cell: String) -> [String] { cell.matches(of: /`([^`]+)`/).map { String($0.1) } }

/// The rows and problems of the invariants' text.
func invariantProblems(_ text: String, _ tree: CheckedTree) -> (rows: Int, none: Int, problems: [String]) {
    var problems: [String] = [], ids: Set<String> = [], area = "", rows = 0, none = 0, variants: Set<String> = []
    for line in text.split(separator: "\n") {
        if line.hasPrefix("## ") { area = String(line.dropFirst(3).prefix { $0 != ":" }); continue }
        guard line.hasPrefix("|"), !line.hasPrefix("|---"), !line.hasPrefix("| Id |") else { continue }
        rows += 1
        let c = cells(line)
        let id = c.first ?? ""
        guard c.count == 4, !c.contains("") else { problems.append("\(id): a row has four cells, none empty"); continue }
        if id.wholeMatch(of: /[A-Z]+-[1-9][0-9]*/) == nil || !id.hasPrefix(area + "-") { problems.append("\(id): not an id of the area \(area)") }
        if !ids.insert(id).inserted { problems.append("\(id): the id is there twice") }
        for place in c[2].components(separatedBy: ", ") {
            if let p = tree.placeProblem(place) { problems.append("\(id): \(p)") }
        }
        if c[3] == "none" { none += 1; continue }
        let checks = quoted(c[3])
        // Nothing but checks and commas, so no check is written as prose.
        if checks.isEmpty || checks.map({ "`\($0)`" }).joined(separator: ", ") != c[3] {
            problems.append("\(id): the last cell is not a list of checks: \(c[3])")
        }
        for check in checks {
            if let p = tree.problem(check) { problems.append("\(id): \(p)") }
            if check.hasPrefix("variant ") { variants.insert(String(check.dropFirst(8))) }
        }
    }
    for s in switchTable.keys.sorted() where !variants.contains(s) && switchesThatBreakNoRule[s] == nil {
        problems.append("\(s): a broken variant that no row names")
    }
    for s in switchesThatBreakNoRule.keys.sorted() {
        if switchTable[s] == nil { problems.append("\(s): in switchesThatBreakNoRule and not in switchTable") }
        if variants.contains(s) { problems.append("\(s): in switchesThatBreakNoRule and named by a row") }
    }
    if let m = text.firstMatch(of: /(?m)^Rows with no check \(`none`\): ([0-9]+)\.$/) {
        if Int(m.1) != none { problems.append("the top says \(m.1) rows with no check, the tables have \(none)") }
    } else {
        problems.append("the top does not say how many rows have no check")
    }
    return (rows, none, problems)
}

private let statusWords = ["solid", "works", "experimental", "not built", "unknown"]

/// The cells and problems of the status page's text.
func statusProblems(_ text: String, _ tree: CheckedTree) -> (cells: [String: Int], problems: [String]) {
    var problems: [String] = [], counts: [String: Int] = [:], platforms: [String] = [], features: Set<String> = []
    for line in text.split(separator: "\n") {
        guard line.hasPrefix("|") else { platforms = []; continue }
        if line.hasPrefix("|---") { continue }
        let c = cells(line)
        if c.first == "Feature" {
            platforms = Array(c.dropFirst())
            if platforms.map({ String($0.prefix { $0 != " " }) }) != ["macOS", "iOS", "Linux"] { problems.append("the columns are \(platforms)") }
            continue
        }
        if platforms.isEmpty { continue }  // the table of the words
        let feature = c.first ?? ""
        guard c.count == 4, !c.contains("") else { problems.append("\(feature): a row has four cells, none empty"); continue }
        if !features.insert(feature).inserted { problems.append("\(feature): the feature is there twice") }
        for (cell, platform) in zip(c.dropFirst(), ["macOS", "iOS", "Linux"]) {
            guard let word = statusWords.first(where: { cell == "**\($0)**" || cell.hasPrefix("**\($0)**: ") || cell.hasPrefix("**\($0)** ") }) else {
                problems.append("\(feature), \(platform): the cell begins with none of the words: \(cell)")
                continue
            }
            counts[word, default: 0] += 1
            let gates = quoted(cell)
            for g in gates where !tree.isGate(g) { problems.append("\(feature), \(platform): no gate \(g)") }
            if ["solid", "works"].contains(word) && !gates.contains(where: tree.scheduled.contains) {
                problems.append("\(feature), \(platform): \(word), and names no gate of the nightly or the weekly run")
            }
        }
    }
    if features.isEmpty { problems.append("no table of features") }
    return (counts, problems)
}

private func document(_ path: String, _ variable: String) throws -> String {
    guard let copy = ProcessInfo.processInfo.environment[variable] else { return try CheckedTree.read(path) }
    print("\(variable)=\(copy) is read in place of \(path)")
    return try String(contentsOfFile: copy, encoding: .utf8)
}

@Suite struct InvariantsTests {
    @Test func everyRowHoldsAgainstTheTree() throws {
        let tree = try CheckedTree()
        let r = invariantProblems(try document("docs/INVARIANTS.md", "KAJO_INVARIANTS_MD"), tree)
        print("invariants: \(r.rows) rows, \(r.none) with no check, \(r.problems.count) problems; read \(tree.tests.count) test files, "
            + "\(tree.models.count) of the models, \(tree.functions.count) functions of the core, \(tree.fields.count) switches, \(tree.gates.count) gates")
        #expect(r.rows > 100 && tree.gates.count > 20 && tree.byHand.count > 3, "too little was read")
        #expect(r.problems.isEmpty, "\(r.problems.joined(separator: "\n"))")
    }

    @Test func everyStatusCellHasAWordAndItsGatesExist() throws {
        let tree = try CheckedTree()
        let r = statusProblems(try document("docs/STATUS.md", "KAJO_STATUS_MD"), tree)
        print("status: " + statusWords.map { "\($0) \(r.cells[$0] ?? 0)" }.joined(separator: ", ") + "; \(r.problems.count) problems")
        #expect(r.problems.isEmpty, "\(r.problems.joined(separator: "\n"))")
    }

    /// The checks themselves: each planted fault is named, in the shipped
    /// text with one thing changed.
    @Test func thePlantedFaultsAreNamed() throws {
        let tree = try CheckedTree()
        let text = try CheckedTree.read("docs/INVARIANTS.md")
        func adding(_ row: String) -> [String] {
            invariantProblems(text.replacingOccurrences(of: "\n## NUR:", with: "\n" + row + "\n\n## NUR:"), tree).problems
        }
        func row(_ held: String, id: String = "MEM-999", stated: String = "AGENTS.md") -> String { "| \(id) | Planted. | \(stated) | \(held) |" }
        #expect(adding(row("`gate golden`")) == [])
        #expect(adding(row("`gate golden`", id: "MEM-1")) == ["MEM-1: the id is there twice"])
        #expect(adding(row("`gate golden`", id: "FFI-999")) == ["FFI-999: not an id of the area MEM"])
        #expect(adding(row("")) == ["MEM-999: a row has four cells, none empty"])
        #expect(adding("| MEM-999 | Planted. | `gate golden` |") == ["MEM-999: a row has four cells, none empty"])
        #expect(adding(row("`gate golden`", stated: "ADR 9999")) == ["MEM-999: no ADR 9999"])
        #expect(adding(row("the golden gate")) == ["MEM-999: the last cell is not a list of checks: the golden gate"])
        let wrong: [(String, String)] = [
            ("test VerifierTests.swift theHeapVerifierCatche", "VerifierTests.swift has no func theHeapVerifierCatche"),
            ("test NoSuchTests.swift f", "no file NoSuchTests.swift"),
            ("variant TestSwitches.noSuchSwitch", "no switch TestSwitches.noSuchSwitch"),
            ("by-hand no-such", "scripts/broken-variants.sh has no no-such"),
            ("verifier verifyNothing", "no verifier verifyNothing"),
            ("verifier \"no failure says this\"", "no failure in Sources/KajoVM says \"no failure says this\""),
            ("model RelocationModelTests.swift noSuchRule", "RelocationModelTests.swift has no func noSuchRule"),
            ("claim relocation 9", "docs/models/relocation.md has no claim 9"),
            ("kernel LiveClassTest>>testNothing", "LiveClassTest has no testNothing"),
            ("gate no-such-gate", "no gate no-such-gate"),
            ("script no-such.sh", "no script no-such.sh"),
            ("guess something", "`guess something`: guess is no kind of check"),
        ]
        for (check, said) in wrong { #expect(adding(row("`\(check)`")) == ["MEM-999: \(said)"]) }
        // A gap that the top does not count, and a variant whose row is gone.
        let none = invariantProblems(text, tree).none
        #expect(adding(row("none")) == ["the top says \(none) rows with no check, the tables have \(none + 1)"])
        #expect(invariantProblems(text.replacingOccurrences(of: "`variant TestSwitches.ignorePins`", with: "`gate golden`"), tree).problems
            == ["TestSwitches.ignorePins: a broken variant that no row names"])

        let head = "| Feature | macOS | iOS | Linux |\n|---|---|---|---|\n"
        #expect(statusProblems(head + "| F | **solid**: `golden` | **not built** | **unknown**: no file |", tree).problems == [])
        #expect(statusProblems(head + "| F | **fine**: `golden` | **works**: by hand | **solid**: `no-such-gate` |", tree).problems == [
            "F, macOS: the cell begins with none of the words: **fine**: `golden`",
            "F, iOS: works, and names no gate of the nightly or the weekly run",
            "F, Linux: no gate no-such-gate",
            "F, Linux: solid, and names no gate of the nightly or the weekly run",
        ])
    }
}
