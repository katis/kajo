// What a worker offers to the next round of a primitive that starts over
// (docs/modules/start-over-bound.md; docs/models/young-collection.md, "what a
// worker offers"). The worker's offered word is all that names the object,
// and what the object holds, until the next round takes it. Each rule turned
// off fails (the shortest trace is printed).

import Testing
@testable import YoungCollectionModel

@Suite struct WhatAWorkerOffers {
    static let configurations: [Configuration] = [
        .offeredAcrossStops([.scavenge]),
        .offeredAcrossStops([.promoteAll, .fullCollection]),
        .offeredAcrossStops([.snapshot, .sweep], old: true),
        .offeredAcrossStops([.forward(from: 0, to: 2), .fullCollection], old: true),
        .offeredAcrossStops([.walk, .fullCollection], old: true),
        .offeredAcrossStops([.promoteAll, .walk]),
        .offeredAcrossRounds(),
        .offeredAcrossRounds([.scavenge]),
    ]

    @Test func theClaimsHold() {
        for var c in Self.configurations {
            holds(check(c.name, c))
            c.sequentiallyConsistent = true
            holds(check(c.name + ", sequentially consistent", c))
        }
    }

    private func fails(_ c: Configuration, _ rule: String, _ claim: Claim) {
        let r = expectViolation("\(c.name), \(rule)", c, claim)
        if let t = r.violations[claim] { print(t) }
    }

    @Test func claim1WhenAStopDoesNotReadTheOfferedWord() {
        for var c in Self.configurations.prefix(3) {
            c.stopReadsOffered = false
            fails(c, "the stop does not read the word", .noLostObject)
        }
    }

    @Test func claim1WhenARoundDoesNotReadTheOfferedWord() {
        var c = Configuration.offeredAcrossRounds()
        c.roundReadsOffered = false
        c.terminationCheck = false
        fails(c, "the round does not read the word", .noLostObject)
    }

    @Test func claim1WhenAForwardLeavesTheOfferedWord() {
        var c = Configuration.offeredAcrossStops([.forward(from: 0, to: 2), .fullCollection], old: true)
        c.forwardRewritesOffered = false
        fails(c, "the forward leaves the word", .noLostObject)
    }

    @Test func claim11WhenAWalkAnswersTheOffer() {
        for var c in [Configuration.offeredAcrossStops([.walk, .fullCollection], old: true), .offeredAcrossStops([.promoteAll, .walk])] {
            c.walkSkipsOffered = false
            fails(c, "the walk answers what is offered", .nothingBuiltIsAnswered)
        }
    }
}
