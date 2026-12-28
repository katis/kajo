// The model checks of docs/models/run-slots.md (calling C, part 4b): the
// claim holds in every interleaving of the configurations, under store
// buffers and under sequential consistency, and each rule turned off lets
// the explorer find the claim broken (its shortest trace is printed).

import Testing
@testable import RunSlotsModel

func check(_ name: String, _ c: Configuration) -> Report {
    let r = explore(c)
    print("run-slots \(name): \(r)")
    return r
}

@Suite struct TheRunSlotsClaimHolds {
    @Test(arguments: [false, true])
    func inEveryConfiguration(sequentiallyConsistent: Bool) {
        for (name, base) in [("fastTwo", Configuration.fastTwo), ("mixed", Configuration.mixed),
                             ("fastCountTwo", Configuration.fastCountTwo), ("fastOneReturns", Configuration.fastOneReturns)] {
            var c = base
            c.sequentiallyConsistent = sequentiallyConsistent
            let r = check("\(name) sc=\(sequentiallyConsistent)", c)
            #expect(r.violations.isEmpty, "\(name): \(r)")
            #expect(r.finishedRuns > 0, "\(name): no run ended")
        }
    }
}

@Suite struct EachRunSlotsRuleIsNeeded {
    /// Part 4b's change alone, with part 4a's readers: the fast way no
    /// longer counts, and a reader of the count alone misses the call.
    @Test func theReadersReadTheWords() {
        var c = Configuration.fastTwo
        c.readersReadWords = false
        #expect(check("readers read the count alone", c).violations[.noLostWake] != nil)
        // Under sequential consistency too: it is not an ordering.
        c.sequentiallyConsistent = true
        #expect(check("readers read the count alone, sc", c).violations[.noLostWake] != nil)
    }

    /// The word stored with release: the runner's load of the hint
    /// overtakes it, and the producer reads the word before it.
    @Test func theWordIsSeqCst() {
        var c = Configuration.fastTwo
        c.wordSeqCst = false
        #expect(check("word release", c).violations[.noLostWake] != nil)
        c.sequentiallyConsistent = true
        let r = check("word release, sc", c)
        #expect(r.violations.isEmpty, "with no store buffer the order is not needed: \(r)")
    }

    /// No load after the store: the runner never wakes the watcher itself.
    @Test func theRunnerLoadsAfterItsStore() {
        var c = Configuration.fastTwo
        c.runnerLoads = false
        #expect(check("no load after the word", c).violations[.noLostWake] != nil)
    }

    /// F2: the watcher sleeps on its first evaluation.
    @Test func theWatcherEvaluatesAgain() {
        var c = Configuration.fastTwo
        c.watcherRechecks = false
        #expect(check("no second evaluation", c).violations[.noLostWake] != nil)
    }

    /// The store of "asleep" relaxed: a runner that read it still awake
    /// does not wake it, and its evaluation again may read the old words.
    @Test func theAsleepStoreIsSeqCst() {
        var c = Configuration.fastTwo
        c.asleepSeqCst = false
        #expect(check("asleep relaxed", c).violations[.noLostWake] != nil)
    }
}

/// Calling C, part 4e (docs/modules/ffi-call-slices.md): calls back to
/// back and W's rule.
@Suite struct TheWaitedWorkRule {
    /// The claim holds with one runner whose calls follow each other and
    /// whose last call stands, under store buffers and under sequential
    /// consistency; and the watcher acts for the waited work while the
    /// runner still had calls to make (the probe's witnesses).
    @Test(arguments: [false, true])
    func callsBackToBackGetTheirWorkARunner(sequentiallyConsistent: Bool) {
        var c = Configuration.loopingCalls
        c.sequentiallyConsistent = sequentiallyConsistent
        let r = check("loopingCalls sc=\(sequentiallyConsistent)", c)
        #expect(r.violations.isEmpty, "\(r)")
        #expect(r.finishedRuns > 0 && r.witnesses > 0, "\(r)")
    }

    /// The rule off (the start's watcher, which acts only for one call
    /// seen at two looks): no state has the watcher act for waited work.
    @Test func withoutTheRuleTheWatcherNeverActs() {
        var c = Configuration.loopingCalls
        c.waitedLooks = 0
        let r = check("loopingCalls, W's rule off", c)
        #expect(r.violations.isEmpty, "\(r)")
        #expect(r.witnesses == 0, "\(r)")
    }

    /// The new configuration with each of part 4b's rules off once. A rule
    /// that this configuration cannot break is said, not asserted: the
    /// line printed names what each found.
    @Test func eachOlderRuleOffInTheNewConfiguration() {
        var found: [String] = []
        for (name, off) in [("readersReadWords", { (c: inout Configuration) in c.readersReadWords = false }),
                            ("wordSeqCst", { c in c.wordSeqCst = false }),
                            ("runnerLoads", { c in c.runnerLoads = false }),
                            ("watcherRechecks", { c in c.watcherRechecks = false }),
                            ("asleepSeqCst", { c in c.asleepSeqCst = false })] as [(String, (inout Configuration) -> Void)] {
            var c = Configuration.loopingCalls
            off(&c)
            let r = check("loopingCalls, \(name) off", c)
            found.append("\(name): \(r.violations[.noLostWake] != nil ? "finds claim 1" : "finds nothing")")
        }
        print("run-slots loopingCalls rules off: \(found.joined(separator: "; "))")
        #expect(found.count == 5)
    }
}

/// The watcher's count across its sleep (docs/modules/
/// watcher-count-across-sleep.md): the watcher evaluates and may sleep
/// between two looks, and when W's count ends is a rule.
@Suite struct TheWaitedWorksCount {
    /// Claims 1 and 2 with the count kept across a sleep while work waits,
    /// under store buffers and under sequential consistency, with the work
    /// taken and made again too; the act is reached.
    @Test(arguments: [false, true])
    func keptWhileWorkWaitsItGivesTheWorkARunner(sequentiallyConsistent: Bool) {
        for (name, base) in [("loopingCalls", Configuration.loopingCalls), ("workTakenAndMadeAgain", Configuration.workTakenAndMadeAgain)] {
            var c = base
            c.sequentiallyConsistent = sequentiallyConsistent
            let r = check("\(name) kept sc=\(sequentiallyConsistent)", c)
            #expect(r.violations.isEmpty, "\(name): \(r)")
            #expect(r.finishedRuns > 0 && r.witnesses > 0, "\(name): \(r)")
        }
    }

    /// The broken variant: the code from 3784c358 until this module, whose
    /// count ends at every sleep. Not an ordering: found under sequential
    /// consistency too.
    @Test(arguments: [false, true])
    func endedAtEverySleepTheWorkGetsNone(sequentiallyConsistent: Bool) {
        var c = Configuration.loopingCalls
        c.sequentiallyConsistent = sequentiallyConsistent
        c.countEnds = .atEverySleep
        let r = check("loopingCalls, the count ends at every sleep, sc=\(sequentiallyConsistent)", c)
        #expect(r.violations[.waitedWorkGetsARunner] != nil, "\(r)")
        #expect(r.violations[.noLostWake] == nil, "\(r)")
    }

    /// Claim 3 for each way to end the count, at two and at three looks:
    /// only the way that takes a word more holds it; the code's way before
    /// this module did not either (the work taken and made again between
    /// two looks).
    @Test(arguments: [false, true])
    func whichWaysNeverGiveARunnerEarly(sequentiallyConsistent: Bool) {
        var holds: [CountEnds: Bool] = [:]
        for looks in [2, 3] {
            for ends in CountEnds.allCases {
                var c = Configuration.workTakenAndMadeAgain
                c.sequentiallyConsistent = sequentiallyConsistent
                c.calls = looks + 1
                c.looks = looks + 2
                c.waitedLooks = looks
                c.freeTicks = 1
                c.countEnds = ends
                c.claimNotEarly = true
                let r = check("taken and made again, \(ends), \(looks) looks, sc=\(sequentiallyConsistent)", c)
                print("run-slots early \(ends) looks=\(looks) sc=\(sequentiallyConsistent): claim 2 \(r.violations[.waitedWorkGetsARunner] == nil ? "holds" : "fails"), claim 3 \(r.violations[.notEarly] == nil ? "holds" : "fails"): \(r.violationsByMessage.keys.sorted())")
                holds[ends] = (holds[ends] ?? true) && r.violations[.notEarly] == nil
                #expect((r.violations[.waitedWorkGetsARunner] == nil) == (ends != .atEverySleep), "\(ends): \(r)")
            }
        }
        #expect(holds == [.atEverySleep: false, .whenNoWorkIsSeen: false, .atALookOnly: false, .timeSinceSeen: false,
                          .whenTheQueueWasEmptied: true])
    }
}
