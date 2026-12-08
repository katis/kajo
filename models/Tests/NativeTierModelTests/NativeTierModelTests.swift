// The model checks of docs/models/native-tier.md: every claim holds in
// every interleaving of the three configurations, under the store-buffer
// model and under sequential consistency, and each rule turned off lets
// the explorer find the claim it protects broken (the shortest trace is
// printed).

import Testing
@testable import NativeTierModel

func check(_ name: String, _ c: Configuration) -> Report {
    let r = explore(c)
    print("\(name): \(r)")
    return r
}

func configuration(_ name: String) -> Configuration {
    name == "publishOnly" ? .publishOnly : name == "publishAndForward" ? .publishAndForward : .publishAndDie
}

@Suite struct TheNativeTierClaimsHold {
    @Test(arguments: ["publishOnly", "publishAndForward", "publishAndDie"])
    func inEveryConfiguration(_ name: String) {
        let c = configuration(name)
        let r = check(name, c)
        #expect(r.violations.isEmpty && r.finishedRuns > 0 && r.witnesses > 0, "\(name)")
        var sc = c
        sc.sequentiallyConsistent = true
        let r2 = check(name + " (sequentially consistent)", sc)
        #expect(r2.violations.isEmpty && r2.finishedRuns > 0, "\(name) sc")
        // The brief's first form: the hash is compared only when the
        // method epoch moved since the request.
        var epoch = c
        epoch.recheckAlways = false
        let r3 = check(name + " (compared only when the epoch moved)", epoch)
        #expect(r3.violations.isEmpty && r3.finishedRuns > 0, "\(name) epoch")
    }
}

@Suite struct EachNativeTierRuleIsNeeded {
    /// `activate` stored first: a worker enters through it and finds
    /// `group` empty at its next return.
    @Test func groupBeforeActivate() {
        var c = Configuration.publishOnly
        c.groupBeforeActivate = false
        let r = check("activate before group", c)
        #expect(r.violations[.noTornLine] != nil)
        // Nothing else breaks: the frame would go on interpreted.
        #expect(r.violations.count == 1)
    }

    /// Relaxed line stores may reach memory before the unit's words.
    /// Under sequential consistency the same rule off finds nothing.
    @Test func orderedPublishingStores() {
        var c = Configuration.publishOnly
        c.orderedPublish = false
        let r = check("relaxed line stores", c)
        #expect(r.violations[.wholeBeforeFindable] != nil)
        c.sequentiallyConsistent = true
        #expect(check("relaxed line stores (sequentially consistent)", c).violations.isEmpty)
    }

    @Test func theUnitIsWrittenBeforeTheLine() {
        var c = Configuration.publishOnly
        c.unitBeforeLine = false
        #expect(check("the line before the unit", c).violations[.wholeBeforeFindable] != nil)
    }

    /// A forwarding stop between the comparison and the line stores.
    @Test func thePublisherParticipates() {
        var c = Configuration.publishAndForward
        c.publisherParticipates = false
        #expect(check("a publisher outside the stops", c).violations[.codeMatchesMethod] != nil)
    }

    /// A forwarding stop between the request and the publication.
    @Test func theHashIsComparedAgain() {
        var c = Configuration.publishAndForward
        c.recheck = false
        #expect(check("no comparison", c).violations[.codeMatchesMethod] != nil)
    }

    /// Without the pending root the method can die under the request: the
    /// comparison reads a freed entry, and in the epoch form (a death
    /// moves no epoch) the dead method's code lands on the entry's next
    /// method.
    @Test func theRequestHoldsARoot() {
        var c = Configuration.publishAndDie
        c.rootUntilBound = false
        #expect(check("no root", c).violations[.nothingFreedIsUsed] != nil)
        c.recheckAlways = false
        let r = check("no root, compared only when the epoch moved", c)
        #expect(r.violations[.codeMatchesMethod] != nil || r.violations[.cleanEntry] != nil)
    }

    @Test func aDeadMethodsLineIsEmptied() {
        var c = Configuration.publishAndDie
        c.weakBoundList = false
        #expect(check("a line that outlives its method", c).violations[.cleanEntry] != nil)
    }

    /// A worker the stop found inside the unit's shared function returns
    /// into a range given out again.
    @Test func theEpochBeforeReuse() {
        var c = Configuration.publishAndForward
        c.epochBeforeReuse = false
        #expect(check("reuse with no epoch", c).violations[.nothingFreedIsUsed] != nil)
    }

    /// Module 6's epoch as it is (stored at every poll and park, wrappers'
    /// included; every pause frees): the stop that retires the unit frees
    /// its range under a worker parked inside a wrapper the unit's shared
    /// function called (part 1 of the module, 2026-12-08).
    @Test func theCodeEpochIsTakenOutsideWrappers() {
        var c = Configuration.publishAndForward
        c.codeEpochOutsideWrappers = false
        #expect(check("module 6's epoch for code", c).violations[.nothingFreedIsUsed] != nil)
    }

    /// The modelling control: the model sees frames.
    @Test func aFramedMethodDoesNotDie() {
        var c = Configuration.publishAndDie
        c.deathNeedsNoFrame = false
        #expect(check("a death under a frame", c).violations[.nothingFreedIsUsed] != nil)
    }

    /// A line store still in the publisher's buffer when it leaves lands
    /// after a stop emptied the line. Under sequential consistency no
    /// store waits, and the rule off finds nothing.
    @Test func leavingIsAFence() {
        var c = Configuration.publishAndForward
        c.leaveIsAFence = false
        #expect(check("leaving with stores buffered", c).violations[.codeMatchesMethod] != nil)
        c.sequentiallyConsistent = true
        #expect(check("leaving with stores buffered (sequentially consistent)", c).violations.isEmpty)
    }
}
