// Check time (docs/modules/check-time.md): a test whose claim holds at a
// smaller size runs that size in the tiers and its full size in the weekly
// run, which exports `KAJO_TEST_SIZE=full` (scripts/weekly.sh). The tiers
// leave it unset. A test reads the size only through `sized(_:tier:full:)`
// or `.weeklyUnderSanitizer(_:)`, with an id that is a row of `sizedTests`:
// `TestSizeTests` reads this target's sources and fails on an id no row
// names and on a row no source names. The VM tests have their own switch and
// table (Tests/KajoVMTests/TestSize.swift).
//
// Part 1's rules (`~/kajo-scratch/check-time/part1/rules.txt`, the doc's
// "The rules"): the assertions are the same at both sizes; a claim over
// every X runs a fixed part of X in a tier only where another gate of the
// tier runs all of it; under that rule a sanitizer gate may leave a test to
// the weekly run when the tier's plain gate runs it whole.
import Foundation
import Testing

enum TestSize: String { case tier, full }

/// The size a value of `KAJO_TEST_SIZE` names: `full`, or `tier` for
/// anything else (unset included).
func parseTestSize(_ value: String?) -> TestSize { value == "full" ? .full : .tier }

/// This process's size.
let testSize: TestSize = parseTestSize(ProcessInfo.processInfo.environment["KAJO_TEST_SIZE"])

/// The value for `size` (this process's by default). `id` is a row of
/// `sizedTests`.
func sized<T>(_ id: String, tier: T, full: T, at size: TestSize = testSize) -> T { size == .full ? full : tier }

extension Trait where Self == ConditionTrait {
    /// Skipped in a tier's sanitizer gate (`tsan-load`), run everywhere else:
    /// the plain gate of every tier runs it, and the weekly run (full size)
    /// runs it under the sanitizer too. `id` is a row of `sizedTests`.
    static func weeklyUnderSanitizer(_ id: String) -> Self {
        .disabled(if: compilerTestsUnderThreadSanitizer && testSize == .tier,
                  "check time: under the sanitizer in the weekly run only (\(id))")
    }

    /// Skipped under the sanitizer at every size: the plain gates of every
    /// tier and of the weekly run run it (the Mac apps under the hot JIT,
    /// step 0b). `id` is a row of `sizedTests`.
    static func plainGatesOnly(_ id: String) -> Self {
        .disabled(if: compilerTestsUnderThreadSanitizer, "in the plain gates only (\(id))")
    }
}

/// One row: what the test claims and what each size runs.
struct SizedTest {
    let claim: String
    let tier: String
    let full: String
}

let sizedTests: [String: SizedTest] = [
    "LookupSelectorTests.wholeImage": SizedTest(
        claim: "lookupSelector: answers what the scan in Smalltalk answers for every class and selector of the image, one Process (theWholeImageAnswersAsTheScan)",
        tier: "skipped under a tier's sanitizer gate (676 s beside twelve loops); whole in the plain gates of every tier",
        full: "in every gate, the weekly run's sanitizer gates included"),
    "ForeignStructureHoldTests.atTheHeapsEnd": SizedTest(
        claim: "a call with a structure that has no room for what it needs is refused before C is called, one Process filling a heap (atTheHeapsEndNoCallIsMadeInVain)",
        tier: "skipped under a tier's sanitizer gate; whole in the plain gates of every tier",
        full: "in every gate, the weekly run's sanitizer gates included"),
    "ForeignStructureStaleTests.changes": SizedTest(
        claim: "each change of a structure's class is met by the next call of a binding resolved before it, one worker at a time by hand (aChangedClassNeverMeetsTheOldLayout)",
        tier: "skipped under a tier's sanitizer gate; whole in the plain gates of every tier",
        full: "in every gate, the weekly run's sanitizer gates included"),
    "ForeignStructureTests.tables": SizedTest(
        claim: "each value a structure's field refuses and takes, one Process, by table (eachRefusalCallsNothing, aFieldTakesWhatAnArgumentTakes)",
        tier: "skipped under a tier's sanitizer gate; whole in the plain gates of every tier",
        full: "in every gate, the weekly run's sanitizer gates included"),
    "ExitTerminationTests.everyPoll": SizedTest(
        claim: "a termination at a poll inside each exit leaves the lock free and the exit block run once and whole, the Process ended (aTerminationAtEveryPollLeavesTheExitWhole, aSecondTerminationWaitsForTheSameExit)",
        tier: "under a tier's sanitizer gate a termination at every second poll (k odd); at every poll in the plain gates of every tier (swift-test, test-release)",
        full: "a termination at every poll, in every gate, the weekly run's sanitizer gates included"),
    "ExitTerminationTests.nestedSecond": SizedTest(
        claim: "an exit inside another, left by a return, keeps its value and its termination, with 0, 1 or 2 slices before a second termination (anExitLeftByAReturnInsideAnotherKeepsItsValueAndItsTermination)",
        tier: "under a tier's sanitizer gate with no second termination (0) only; with 0, 1 and 2 in the plain gates of every tier (swift-test, test-release)",
        full: "0, 1 and 2, in every gate, the weekly run's sanitizer gates included"),
    "KernelTestParts.sanitizerTier": SizedTest(
        claim: "the kernel's SUnit tests pass and their events are the protocol (KernelTestPartsTests)",
        tier: "under the sanitizer, every kernel test but the ones in KernelTestParts.weeklyUnderSanitizer, which swift-test and kernel-test run whole in every tier",
        full: "every kernel test, in every gate"),
    "TypeCheckerTests.theDiagnosticsRequest": SizedTest(
        claim: "the diagnostics request answers its three scopes after a whole-image check and the event follows a change",
        tier: "the plain gate only (47 s); under the sanitizer the whole-image check took 1047 s",
        full: "every gate, the sanitizer's included"),
    "TypeCheckerTests.theTypesPackage": SizedTest(
        claim: "the types package builds without warnings and its 34 SUnit tests pass in the development image",
        tier: "the plain gate only (29 s); under the sanitizer and twelve loops 1132 to 1532 s, the end of the compiler tests' shard",
        full: "every gate, the sanitizer's included"),
    "WholeKernelTestRunTests.testRunOfTheWholeKernelReplies": SizedTest(
        claim: "test.run of the whole kernel through one request replies in a serving target (the Mac apps under the hot JIT, step 0b)",
        tier: "the plain gates only (121 s alone in a debug build); under the sanitizer beside twelve loops one kernel test ran 300 s with no event and the quiet bound ended it 589 s in (~/kajo-scratch/mac-apps-jit/step0/0b/tsan-load.txt)",
        full: "the plain gates only, as in a tier: the sanitizer adds nothing to a claim about the protocol's bookkeeping, and the kernel's own sanitizer runs cover its tests"),
    "ForeignCopyNeededTests.brokenVariants": SizedTest(
        claim: "a body C writes that a collection moves loses C's writes (heapPointerPassed, directForAny: the copies' need, held)",
        tier: "the plain gates only: since calling C, part 3 a young collection runs while the worker is in C, so these broken variants race by construction, and the sanitizer reported it once (check-2 of part 3's follow-up, ~/kajo-scratch/ffi/leave-vm/followup/thin/tsan-report.txt); AGENTS.md: such a variant is skipped under the sanitizer only",
        full: "the plain gates only, as in a tier"),
    "ForeignParallelTests.theWatcherCountsNoCallSeenTwiceInAStop": SizedTest(
        claim: "a look of the watcher taken in a stop counts no call twice, and its broken variant does (calling C, part 4b, step 5)",
        tier: "the plain gates only (about 30 s a case); under the sanitizer beside twelve loops the watcher looks in a stop about once in 1000 of the host's stops, and the two cases took 218 and 211 s (~/kajo-scratch/ffi/parallel/runs/tsan/run-1.txt)",
        full: "every gate, the sanitizer's included"),
]

/// The ids this target's sources name through the switch, file by file.
func sizedIdsInSources(_ root: String) throws -> [String: [String]] {
    var out: [String: [String]] = [:]
    let files = FileManager.default.enumerator(atPath: root)?.compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") } ?? []
    for f in files where !f.hasPrefix("Fixtures/") && f != "TestSize.swift" {
        let text = try String(contentsOfFile: root + "/" + f, encoding: .utf8)
        for m in text.matches(of: /(?:sized|weeklyUnderSanitizer|plainGatesOnly)\(\s*"([^"]+)"/) { out[String(m.1), default: []].append(f) }
    }
    return out
}

@Suite struct TestSizeTests {
    /// Every id a source passes is a row, every row is passed somewhere, and
    /// the line the weekly summary reads says this process's size.
    @Test func everySizedTestHasARow() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
        let used = try sizedIdsInSources(dir)
        print("kajo-test-size size=\(testSize.rawValue) sized=\(sizedTests.count)")
        for id in used.keys.sorted() where sizedTests[id] == nil { Issue.record("\(id) (\(used[id]!)) reads the size and has no row in sizedTests") }
        for id in sizedTests.keys.sorted() where used[id] == nil { Issue.record("\(id) is a row of sizedTests and no source reads it") }
        #expect(!used.isEmpty)
    }

    /// The switch at each size: unset (and any other value) is the tier's,
    /// `full` is the weekly's, and `sized` answers by it.
    @Test func theSwitchReadsItsVariable() {
        #expect(parseTestSize(nil) == .tier && parseTestSize("") == .tier && parseTestSize("tier") == .tier)
        #expect(parseTestSize("Full") == .tier && parseTestSize("full ") == .tier)
        #expect(parseTestSize("full") == .full)
        #expect(sized("KernelTestParts.sanitizerTier", tier: 1, full: 2, at: .tier) == 1)
        #expect(sized("KernelTestParts.sanitizerTier", tier: 1, full: 2, at: .full) == 2)
        #expect(testSize == parseTestSize(ProcessInfo.processInfo.environment["KAJO_TEST_SIZE"]))
    }
}
