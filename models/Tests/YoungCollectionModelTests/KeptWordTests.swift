// What a worker keeps while it waits for another worker's stop
// (docs/modules/kept-across-stops.md; docs/models/young-collection.md, "what
// a worker keeps"). An allocation that finds no room keeps one object that
// only a local of the VM names; the worker's kept word holds it while the
// worker parks for a stop or acknowledges a round. Each rule turned off
// loses the object (the shortest trace is printed).

import Testing
@testable import YoungCollectionModel

@Suite struct WhatAWorkerKeeps {
    /// Each stop that frees or snapshots, K young or old, and the rounds of
    /// M's own nursery with and without a stop beside them.
    static let configurations: [Configuration] = [
        .keptAcrossStops([.scavenge]),
        .keptAcrossStops([.promoteAll, .fullCollection]),
        .keptAcrossStops([.snapshot, .sweep], old: true),
        .keptAcrossStops([.forward(from: 0, to: 1), .fullCollection], old: true),
        .keptAcrossRounds(),
        .keptAcrossRounds([.scavenge]),
    ]

    @Test func theClaimsHold() {
        for var c in Self.configurations {
            holds(check(c.name, c))
            c.sequentiallyConsistent = true
            holds(check(c.name + ", sequentially consistent", c))
        }
    }

    private func loses(_ c: Configuration, _ rule: String) {
        let r = expectViolation("\(c.name), \(rule)", c, .noLostObject)
        if let t = r.violations[.noLostObject] { print(t) }
    }

    /// The code at 70faa291: the stop reads the stack and the registers of a
    /// parked worker, not what its allocation keeps.
    @Test func claim1WhenAStopDoesNotReadTheKeptWord() {
        for var c in [Configuration.keptAcrossStops([.scavenge]), .keptAcrossStops([.promoteAll, .fullCollection]),
                      .keptAcrossStops([.snapshot, .sweep], old: true)] {
            c.stopReadsKept = false
            loses(c, "the stop does not read the word")
        }
    }

    /// The stop reads the word and the round does not: M waits for its own
    /// nursery's collection before its own stop.
    @Test func claim1WhenARoundDoesNotReadTheKeptWord() {
        var c = Configuration.keptAcrossRounds()
        c.roundReadsKept = false
        c.terminationCheck = false
        loses(c, "the round does not read the word")
    }

    /// A forward that leaves the word: the next stop takes a freed root, or
    /// M goes on with the freed entry.
    @Test func claim1WhenAForwardLeavesTheKeptWord() {
        var c = Configuration.keptAcrossStops([.forward(from: 0, to: 1), .fullCollection], old: true)
        c.forwardRewritesKept = false
        loses(c, "the forward leaves the word")
    }

    /// The word is rewritten, and M goes on with its local.
    @Test func claim1WhenTheWorkerDoesNotReadTheWordBack() {
        var c = Configuration.keptAcrossStops([.forward(from: 0, to: 1), .fullCollection], old: true)
        c.keptReadBack = false
        loses(c, "the word is not read back")
    }

    /// With no forward the local is as good as the word: an oop names an
    /// entry, and a kept entry is not reused.
    @Test func withNoForwardTheLocalIsEnough() {
        for var c in Self.configurations where !c.oldSpace.contains(.forward(from: 0, to: 1)) {
            c.keptReadBack = false
            holds(check(c.name + ", the word not read back", c))
        }
    }

    /// The configurations before this part are unchanged by it.
    @Test func theEarlierConfigurationsKeepTheirStateCounts() {
        #expect(check("epochs", .epochs).states == 9_120)
        #expect(check("away across stops", .awayAcrossStops).states == 304)
        #expect(check("ownership", .ownership([.snapshot, .sweep])).states == 171_691)
    }
}
