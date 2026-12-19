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
