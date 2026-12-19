// Calling C, part 4a (docs/modules/ffi-call-price.md, docs/models/
// young-collection.md "Calling C, part 4a: the fast way"). A call leaves and
// comes back with no mutex while no stop is requested and no round is open:
// two store-then-load pairs, each seq_cst on both sides (the worker's W and
// the flag; the stopper's and the opener's flag and W). Every claim of part
// 3 holds with it, under store buffers and under sequential consistency;
// each new rule, turned off, finds the claim it protects (its shortest
// trace is printed), or is said to hold with its reason.

import Testing
@testable import YoungCollectionModel

/// Part 3's away configurations with the fast way.
let fastConfigurations: [Configuration] = [
    Configuration.away().fast(), Configuration.away(returnsAfter: .collectionDone(0)).fast(), Configuration.awayAcrossStops.fast(),
    Configuration.awayBesideStops.fast(),
]

/// Explore `configs` with `change` applied and answer every violation found,
/// each with its trace printed.
func violations(_ label: String, _ configs: [Configuration], _ change: (inout Configuration) -> Void) -> [String: Claim] {
    var found: [String: Claim] = [:]
    for var c in configs {
        change(&c)
        c.terminationCheck = false
        let r = check(c.name + ", " + label, c)
        for (k, t) in r.violations {
            found[c.name] = k
            print("\(label) in \(c.name): \(k)\n\(t)")
        }
    }
    return found
}

@Suite struct ACallTheFastWay {
    @Test func theClaimsHold() {
        for c in fastConfigurations + [.awayRecord] { holds(check(c.name, c)) }
    }

    @Test func theClaimsHoldUnderSequentialConsistency() {
        for var c in fastConfigurations + [.awayRecord] {
            c.sequentiallyConsistent = true
            holds(check(c.name + ", sequentially consistent", c))
        }
    }

    /// The worker's side of the pair, leaving: no load of the flag after
    /// its store of "away". It goes away owing a round the opener counted.
    @Test func withNoLoadAfterAwayARoundIsOwedByNobody() {
        let f = violations("no load after away", fastConfigurations) { $0.fastLeaveLoadsFlag = false }
        #expect(!f.isEmpty, "the leave's load off broke nothing")
    }

    /// The worker's side, coming back: no load after "back". It goes on
    /// while O's stop runs.
    @Test func withNoLoadAfterBackAWorkerRunsDuringAStop() {
        var c = Configuration.awayAcrossStops.fast()
        c.fastBackLoadsFlag = false
        let r = expectViolation("away across stops, the fast way, no load after back", c, .nothingRunsDuringAStop)
        if let t = r.violations[.nothingRunsDuringAStop] { print(t) }
    }

    /// The stopper's side: W read before the flag's bit is stored.
    @Test func withTheStoppersLoadBeforeItsStoreAWorkerRunsDuringAStop() {
        var c = Configuration.awayBesideStops.fast()
        c.fastStopperLoadsAfterStore = false
        let r = expectViolation("away beside stops, the fast way, the stopper reads W first", c, .nothingRunsDuringAStop)
        if let t = r.violations[.nothingRunsDuringAStop] { print(t) }
    }

    /// The opener's side: W read before the flag's count is stored.
    @Test func withTheOpenersLoadBeforeItsStoreAStackIsScannedByNobody() {
        let f = violations("the opener reads W first", fastConfigurations) { $0.fastOpenerLoadsAfterStore = false }
        #expect(!f.isEmpty, "the opener's order off broke nothing")
    }

    /// "Back" read as "away" by the stopper (and the opener).
    @Test func backReadAsAwayLetsAWorkerRunDuringAStop() {
        var c = Configuration.awayAcrossStops.fast()
        c.fastBackIsNotAway = false
        let r = expectViolation("away across stops, the fast way, back read as away", c, .nothingRunsDuringAStop)
        if let t = r.violations[.nothingRunsDuringAStop] { print(t) }
        _ = violations("back read as away", [Configuration.away().fast(), Configuration.away(returnsAfter: .collectionDone(0)).fast()]) {
            $0.fastBackIsNotAway = false
        }
    }

    /// A relaxed store in the worker's pair (both of its stores of W).
    @Test func aRelaxedStoreOfWBreaksAClaim() {
        let f = violations("W stored relaxed", fastConfigurations) { $0.fastWorkerStoreOrder = .relaxed }
        #expect(!f.isEmpty, "a relaxed store of W broke nothing")
    }

    /// A relaxed store of the stopper's bit.
    @Test func aRelaxedStoreOfTheStopBitLetsAWorkerRunDuringAStop() {
        var c = Configuration.awayBesideStops.fast()
        c.fastStopperStoreOrder = .relaxed
        let r = expectViolation("away beside stops, the fast way, the bit stored relaxed", c, .nothingRunsDuringAStop)
        if let t = r.violations[.nothingRunsDuringAStop] { print(t) }
    }

    /// A relaxed store of the opener's count.
    @Test func aRelaxedStoreOfTheRoundCountBreaksAClaim() {
        let f = violations("the count stored relaxed", fastConfigurations) { $0.fastOpenerStoreOrder = .relaxed }
        #expect(!f.isEmpty, "a relaxed store of the count broke nothing")
    }

    /// The record read with no second look at W.
    @Test func withNoSecondLookARecordIsReadForAnotherCall() {
        var c = Configuration.awayRecord
        c.recordSecondLook = false
        let r = expectViolation("away record, no second look", c, .oneCallWhole)
        if let t = r.violations[.oneCallWhole] { print(t) }
    }

    /// The record stored relaxed: it may drain before "back" and "inside".
    @Test func aRelaxedRecordStoreIsReadForAnotherCall() {
        var c = Configuration.awayRecord
        c.recordStoreOrder = .relaxed
        let r = expectViolation("away record, the record stored relaxed", c, .oneCallWhole)
        if let t = r.violations[.oneCallWhole] { print(t) }
    }

    /// Part 3's rules with the fast way: no wait at the door, no flush.
    @Test func part3sDoorAndFlushStillMatter() {
        var d = Configuration.awayAcrossStops.fast()
        d.awayWaitsAtDoor = false
        expectViolation("away across stops, the fast way, no door", d, .nothingRunsDuringAStop)
        var f = Configuration.awayAcrossStops.fast()
        f.awayFlushesCaches = false
        expectViolation("away across stops, the fast way, no flush", f, .noLostObject)
        var p = Configuration.away().fast()
        p.awayScannedByProxy = false
        p.terminationCheck = false
        expectViolation("away, the fast way, not scanned by proxy", p, .noLostObject)
    }
}
