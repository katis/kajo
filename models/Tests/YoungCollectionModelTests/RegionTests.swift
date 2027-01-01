// A blocking region lets the epoch pass (docs/modules/blocking-epoch.md,
// docs/models/young-collection.md "2027-01-01"): a host call that returns
// only after something the collection lets happen.

import Testing
@testable import YoungCollectionModel

@Suite struct AHostCallsRegion {
    /// The collection by its owner and by C; the main worker's own nursery
    /// collected while it stands in the region; each with a call that
    /// returns at any time and one that returns only after the collection.
    static let after = CallReturn.collectionDone(0)
    static let forms: [Configuration] = [
        .region(.local), .region(.local, returnsAfter: after),
        .region(.offload), .region(.offload, returnsAfter: after),
        .mainRegion(), .mainRegion(returnsAfter: after), .mainRegion(returnsAfter: .collectionDone(1)),
    ]

    static func both(_ c: Configuration) -> [Configuration] {
        var sc = c
        sc.sequentiallyConsistent = true
        sc.name += ", sequentially consistent"
        return [c, sc]
    }

    @Test func theClaimsHold() {
        for c in Self.forms.flatMap(Self.both) { holds(check(c.name, c)) }
    }

    /// The code at 58b7f830, the word kept: the collector's epoch wait needs
    /// M's word, M's call returns only after the collection.
    @Test func aRegionThatKeepsItsWordDeadlocksWithTheEpochWait() {
        for var c in Self.forms.filter({ $0.name.contains("returns after") }).flatMap(Self.both) {
            c.regionsLetTheEpochPass = false
            expectViolation("\(c.name), the word kept", c, .noDeadlock)
        }
    }

    /// The control: a quiescent region that holds a pointer into Q's old
    /// body and reads through it after the collection reused the eden.
    @Test func aQuiescentRegionThatHoldsAPointerReadsAReusedEden() {
        for var c in [Mode.local, .offload].flatMap({ [Configuration.region($0, peeks: true), .region($0, returnsAfter: Self.after, peeks: true)] }).flatMap(Self.both) {
            c.regionsPassUnderAPointer = true
            expectViolation("\(c.name), quiescent", c, .noPrematureReuse)
        }
    }

    /// A region that holds a pointer keeps its word, and is safe; it still
    /// holds up the collection, which is the deadlock of a call that waits
    /// for it.
    @Test func aRegionThatHoldsAPointerKeepsItsWord() {
        for c in [Mode.local, .offload].map({ Configuration.region($0, peeks: true) }).flatMap(Self.both) {
            holds(check(c.name, c))
        }
        let c = Configuration.region(.local, returnsAfter: Self.after, peeks: true)
        expectViolation(c.name, c, .noDeadlock)
    }

    /// The control that the configurations reach the proxy's scan: without
    /// it Q, which M's stack alone holds, is freed under the region.
    @Test func withoutTheProxysScanTheRegionsStackIsLost() {
        for var c in Self.forms {
            c.regionScannedByProxy = false
            c.terminationCheck = false
            expectViolation("\(c.name), not scanned", c, .noLostObject)
        }
    }

    /// Probe: with no 0 before E the young protocol still holds, as for the
    /// way back from C (`withoutTheZeroTheRoundsStillOrderTheReturn`). The
    /// rule's violation is the relocator's: `aRegionsReturnNeedsTheZero` in
    /// RelocationModelTests.
    @Test func withoutTheZeroTheRoundsStillOrderTheReturn() {
        for var c in Self.forms.flatMap(Self.both) {
            c.regionZeroBeforeE = false
            holds(check("\(c.name), no 0 before E", c))
        }
    }

    /// A stop waits for a region: the claims hold beside one, and a call
    /// that returns only after a stop waits for ever, as it does in the
    /// code. Not this rule's to cure.
    @Test func aStopWaitsForARegion() {
        for c in Self.both(.regionBesideAStop()) { holds(check(c.name, c)) }
        let c = Configuration.regionBesideAStop(returnsAfter: .stop)
        expectViolation(c.name, c, .noDeadlock)
    }

    /// No run goes round for ever (no program here loops), and the earlier
    /// configurations are untouched by the new step.
    @Test func noCycleAndTheEarlierCountsStand() {
        for c in Self.forms {
            let r = exploreFairCycles(c)
            #expect(r.cycles == 0 && r.states == explore(c).states, "\(c.name)")
        }
        #expect(check("epochs", .epochs).states == 9_120)
        #expect(check("away", .away()).states == 5_887)
    }
}
