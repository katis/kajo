// Calling C, part 4d (docs/modules/ffi-main-thread.md, docs/models/
// young-collection.md "Calling C, part 4d: the main worker in C"): the
// worker that flips, the main worker, makes the call. Every claim is run
// in each form (the call after the flip, so C collects the caller's own
// nursery while it is away; before it; returning only after the
// collection), under the store-buffer model and sequential consistency,
// the mutex way and the fast way; and the proxy's scan turned off finds
// its claim broken here too.

import Testing
@testable import YoungCollectionModel

@Suite struct TheMainWorkerInC {
    static let forms: [Configuration] = [
        .mainAway(), .mainAway(flipFirst: false), .mainAway(returnsAfter: .collectionDone(0)),
    ]

    @Test func theClaimsHold() {
        for c in Self.forms { holds(check(c.name, c)) }
    }

    @Test func theClaimsHoldUnderSequentialConsistency() {
        for var c in Self.forms {
            c.sequentiallyConsistent = true
            holds(check(c.name + ", sequentially consistent", c))
        }
    }

    @Test func theClaimsHoldTheFastWay() {
        for c in Self.forms { holds(check(c.fast().name, c.fast())) }
    }

    /// The control: the main worker's stack not scanned by proxy loses Q
    /// (claim 1), as a background worker's does in `away`.
    @Test func withoutTheProxysScanTheMainWorkersStackIsLost() {
        var c = Configuration.mainAway()
        c.awayScannedByProxy = false
        c.terminationCheck = false
        let r = expectViolation("main away, not scanned by proxy", c, .noLostObject)
        if let t = r.violations[.noLostObject] { print(t) }
    }
}
