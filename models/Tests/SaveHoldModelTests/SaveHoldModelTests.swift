// The model checks of docs/models/save-hold.md: both claims hold in every
// interleaving of the standard configurations, and each rule turned off
// lets the explorer find the claim it protects broken (its shortest trace
// is printed).

import Testing
@testable import SaveHoldModel

func check(_ name: String, _ c: Configuration) -> Report {
    let r = explore(c)
    print("\(name): \(r)")
    return r
}

@Suite struct TheSaveHoldClaimsHold {
    @Test func withTwoWorkersAndTwoProcesses() {
        let r = check("standard", .standard)
        #expect(r.violations.isEmpty && r.finishedRuns > 0)
    }

    @Test func withThreeWorkersAndThreeProcesses() {
        let r = check("three", .three)
        #expect(r.violations.isEmpty && r.finishedRuns > 0)
    }

    /// Calling C, part 3: a worker away in C with its Process; the save
    /// waits for the call, the stop does not.
    @Test func withAWorkerAwayInACall() {
        let r = check("with a call", .withACall)
        #expect(r.violations.isEmpty && r.finishedRuns > 0)
    }
}

@Suite struct EachSaveHoldRuleIsNeeded {
    /// Without the stop's check, a worker that dequeued before the hold
    /// (or past it) is caught mid-slice when dequeue ignores the hold.
    @Test func theCheckInTheStop() {
        var c = Configuration.standard
        c.checkInStop = false
        c.dequeueRespectsHold = false
        #expect(check("no check, dequeue ignores the hold", c).violations[.cleanSave] != nil)
    }

    /// Without the poll that puts a held Process back, the stop alone sees
    /// Processes mid-slice.
    @Test func thePollThatLeaves() {
        var c = Configuration.standard
        c.leaveAtPoll = false
        c.waitOutside = false
        c.checkInStop = false
        #expect(check("no leave at the poll", c).violations[.cleanSave] != nil)
    }

    /// Without the broadcast, a worker asleep while the scheduler was held
    /// never runs the Processes put back.
    @Test func theBroadcastOnRelease() {
        var c = Configuration.standard
        c.broadcastOnRelease = false
        #expect(check("no broadcast", c).violations[.everyoneFinishes] != nil)
    }

    /// Calling C, part 3: a save whose wait does not see an away worker,
    /// with no check in the stop, saves while a Process is in C (its
    /// registers on its worker, not in its object).
    @Test func theSavesWaitForACall() {
        var c = Configuration.withACall
        c.saveWaitsForCalls = false
        c.checkInStop = false
        #expect(check("a save that does not wait for a call", c).violations[.cleanSave] != nil)
        var held = Configuration.withACall
        held.checkInStop = false
        let r = check("a save that waits for a call, no check in the stop", held)
        #expect(r.violations.isEmpty && r.finishedRuns > 0)
    }
}
