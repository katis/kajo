// A worker's epoch word moves while it runs (docs/modules/epoch-progress.md,
// docs/models/young-collection.md "2026-12-31"): workers whose slices end
// before a slow poll, with a next Process always there.

import Testing
@testable import YoungCollectionModel

@Suite struct WorkersWithShortSlices {
    /// Every form: the collection by its owner and by C, one worker looping
    /// and two, with store buffers and without.
    static let forms: [Configuration] = [Mode.local, .offload].flatMap { mode in
        [1, 2].flatMap { loopers in
            [false, true].map { sc in
                var c = Configuration.shortSlices(mode, loopers: loopers)
                c.sequentiallyConsistent = sc
                if sc { c.name += ", sequentially consistent" }
                return c
            }
        }
    }

    @Test func theClaimsHold() {
        for c in Self.forms { holds(check(c.name, c)) }
    }

    @Test func everyCollectionEnds() {
        for c in Self.forms {
            let r = exploreFairCycles(c)
            print("\(c.name), fair cycles: \(r)")
            #expect(r.cycles > 0, "\(c.name): no worker loops, so nothing was checked")
            #expect(r.fairCycles == 0, "\(c.name)")
        }
    }

    /// The code as it was at 27fd6159: the word stays across slices. No
    /// claim breaks and nothing deadlocks; the explorer alone says nothing.
    @Test func withoutTheMoveAtASlicesStartACollectionNeverEnds() {
        for var c in Self.forms {
            c.sliceMovesEpoch = false
            let safety = check("\(c.name), the word stays", c)
            #expect(safety.violations.isEmpty)
            let r = exploreFairCycles(c)
            print("\(c.name), the word stays, fair cycles: \(r)")
            #expect(r.fairCycles > 0, "\(c.name)")
        }
    }

    /// The control for where the word moves: under a body pointer it is
    /// claim 4's violation.
    @Test func aWordMovedUnderABodyPointerLetsTheEdenBeReused() {
        for var c in Self.forms {
            c.epochMovesUnderAPointer = true
            expectViolation("\(c.name), the word moves under a pointer", c, .noPrematureReuse)
        }
    }

    /// The check says nothing of a protocol whose waits end: configurations
    /// from before it, with no loop, have no cycle.
    @Test func theEarlierConfigurationsHaveNoCycle() {
        for c in [Configuration.epochs, .away(), .mainAway()] {
            let r = exploreFairCycles(c)
            print("\(c.name), fair cycles: \(r)")
            #expect(r.cycles == 0 && r.states == explore(c).states)
        }
    }
}
