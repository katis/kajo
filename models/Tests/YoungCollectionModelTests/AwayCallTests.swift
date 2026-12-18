// Calling C, part 3 (docs/modules/ffi-leave-vm.md, docs/models/
// young-collection.md "Calling C, part 3: a call that goes away"). A worker
// in a C call is away: not counted by a stop, acknowledged by proxy with
// its stack scanned, its epoch word quiescent; it comes back through a door
// that waits while a stop runs, stores 0 and then E, and flushes its cache
// line when a stop ran. Each rule of that door and of leaving, turned off,
// finds the claim it protects broken (the shortest trace is printed).

import Testing
@testable import YoungCollectionModel

@Suite struct ACallThatGoesAway {
    /// Claims 1 and 4 while M is away during nursery 0's collection and
    /// comes back during it, and claims 1 and 9 across three stops.
    @Test func theClaimsHold() {
        holds(check("away", .away()))
        holds(check("away, returns after the collection", .away(returnsAfter: .collectionDone(0))))
        holds(check("away across stops", .awayAcrossStops))
    }

    /// The same under sequential consistency.
    @Test func theClaimsHoldUnderSequentialConsistency() {
        for var c in [Configuration.away(), .awayAcrossStops] {
            c.sequentiallyConsistent = true
            holds(check(c.name + ", sequentially consistent", c))
        }
    }

    /// The follow-up's F7: leaving with rounds owed and not serviced. What it
    /// finds is printed; the test asserts that some claim breaks in one of the
    /// three configurations.
    @Test func leavingWithoutServicingOwedRounds() {
        var found: [String] = []
        for var c in [Configuration.away(), .away(returnsAfter: .collectionDone(0)), .awayAcrossStops] {
            c.awayServicesOwedRounds = false
            c.terminationCheck = false
            let r = check(c.name + ", owed rounds not serviced", c)
            print("owed-rounds-off \(c.name): violations=\(r.violations.keys.map { "\($0)" }.sorted())")
            for (k, t) in r.violations { found.append("\(c.name): \(k)"); print(t) }
        }
        #expect(!found.isEmpty, "no claim broke with owed rounds not serviced")
    }

    /// Not scanned by proxy: Q is held only by M's stack while M is away;
    /// the proxy acknowledges H1 for M with no scan; nothing copies Q and
    /// the sweep frees it while M's register names it.
    @Test func claim1WithoutTheProxysScanTheStackIsLost() {
        var c = Configuration.away()
        c.awayScannedByProxy = false
        c.terminationCheck = false
        let r = expectViolation("away, not scanned by proxy", c, .noLostObject)
        if let t = r.violations[.noLostObject] { print(t) }
    }

    /// Probe, the model's finding: with no 0 before E the young protocol
    /// still holds. M can take a pointer into Q's old body only before C's
    /// copy at T1, and a drain round follows T1 in which M, back inside, is
    /// counted: C waits for M's acknowledgement (at its leave, after its
    /// read) before it sweeps and reuses. Coming back after the last drain
    /// round opened, M reads the copy (C's switch is visible before that
    /// round opens, a mutex step). The rule's violation is the relocator's:
    /// the relocation model's `enterPublishesZeroFirst` off (its `enterVM`
    /// is the door's epoch steps exactly; `theAwayCallsReturnNeedsTheZero`
    /// in RelocationModelTests).
    @Test func withoutTheZeroTheRoundsStillOrderTheReturn() {
        var c = Configuration.away()
        c.awayZeroBeforeE = false
        holds(check("away, no 0 before E", c))
        var sc = c
        sc.sequentiallyConsistent = true
        holds(check("away, no 0 before E, sequentially consistent", sc))
    }

    /// Keeping the epoch word while away (as a blocking region does): a
    /// call that returns only after the collection deadlocks with C's epoch
    /// wait, which needs M's word past the collection's epoch.
    @Test func aCallThatKeepsItsEpochWordDeadlocksWithTheEpochWait() {
        var c = Configuration.away(returnsAfter: .collectionDone(0))
        c.awayIsQuiescent = false
        let r = expectViolation("away, epoch kept", c, .noDeadlock)
        if let t = r.violations[.noDeadlock] { print(t) }
    }

    /// Still counted as active: O's stop waits for M, and C returns only
    /// after a stop. The two Processes that meet in C, as a deadlock.
    @Test func countedAsActiveAStopWaitsForACallThatWaitsForTheStop() {
        var c = Configuration.awayAcrossStops
        c.awayNotCounted = false
        let r = expectViolation("away across stops, still counted", c, .noDeadlock)
        if let t = r.violations[.noDeadlock] { print(t) }
    }

    /// No wait at the door: M comes back while O's stop runs.
    @Test func claim9WithoutTheDoorAWorkerRunsDuringAStop() {
        var c = Configuration.awayAcrossStops
        c.awayWaitsAtDoor = false
        let r = expectViolation("away across stops, no door", c, .nothingRunsDuringAStop)
        if let t = r.violations[.nothingRunsDuringAStop] { print(t) }
    }

    /// No flush at the door: M's cache line still names K after the full
    /// collection freed it (a cache line is no root).
    @Test func claim1WithoutTheFlushACacheLineNamesAFreedEntry() {
        var c = Configuration.awayAcrossStops
        c.awayFlushesCaches = false
        let r = expectViolation("away across stops, no flush", c, .noLostObject)
        if let t = r.violations[.noLostObject] { print(t) }
    }

    /// The configurations before this part are unchanged by it: the stop is
    /// one step there and no worker calls C.
    @Test func theEarlierConfigurationsKeepTheirStateCounts() {
        #expect(check("epochs", .epochs).states == 9_120)
        #expect(check("local", .local).states == 94_718)
    }
}
