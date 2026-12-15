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
    switch name {
    case "publishOnly": .publishOnly
    case "publishAndForward": .publishAndForward
    case "compileOnly": .compileOnly
    case "compileAndForward": .compileAndForward
    case "compileAndDie": .compileAndDie
    case "hotAndForward": .hotAndForward
    case "hotAndDie": .hotAndDie
    case "twoGroupsAndForward": .twoGroupsAndForward
    case "blockAddedAndForward": .blockAddedAndForward
    case "depAndForward": .depAndForward
    case "depAndDie": .depAndDie
    case "depCompileAndForward": .depCompileAndForward
    case "depCompileAndDie": .depCompileAndDie
    case "depWrapperAndForward": .depWrapperAndForward
    case "depWrapperAndDie": .depWrapperAndDie
    case "depCompileWrapperAndForward": .depCompileWrapperAndForward
    case "depCompileWrapperAndDie": .depCompileWrapperAndDie
    default: .publishAndDie
    }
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

    /// The old form (part 2b keeps it as the control): with neither the
    /// pending root nor the weak entry the method can die under the
    /// request: the comparison reads a freed entry, and in the epoch form
    /// (a death moves no epoch) the dead method's code lands on the
    /// entry's next method.
    @Test func theRequestHoldsARoot() {
        var c = Configuration.publishAndDie
        c.weakRequest = false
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

    /// Part 2b: the weak request's death rule. A dead method's request
    /// entry left as it was: the publisher reads the freed entry.
    @Test func theDeathStopClearsTheRequest() {
        var c = Configuration.publishAndDie
        c.deathClearsRequest = false
        let r = check("a dead method's request left", c)
        #expect(r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// Part 2b: the forward's rule. A forwarded method's request entry
    /// left as it was names the forwarded method's own entry, which the
    /// forward freed (the brief expected claim 3; the model says which).
    @Test func theForwardRewritesTheRequest() {
        var c = Configuration.publishAndForward
        c.forwardRewritesRequest = false
        let r = check("a forwarded method's request left", c)
        #expect(r.violations[.codeMatchesMethod] != nil || r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// Part 2b: the publisher reads the request's entry before it becomes
    /// a participant: a death or a forward between the read and the
    /// participation leaves it holding a freed entry.
    @Test(arguments: ["publishAndDie", "publishAndForward"])
    func thePublisherReadsTheRequestInside(_ name: String) {
        var c = configuration(name)
        c.readRequestInside = false
        let r = check("the request read outside participation (\(name))", c)
        #expect(r.violations[.codeMatchesMethod] != nil || r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }
}

@Suite struct TheOldRequestFormStillHolds {
    /// Part 2b's control: the old form (a pending root from the request to
    /// the publication, no weak entry) holds every claim in every
    /// configuration, as it did.
    @Test(arguments: ["publishOnly", "publishAndForward", "publishAndDie"])
    func withItsRoot(_ name: String) {
        var c = configuration(name)
        c.weakRequest = false
        let r = check(name + " (the old form: a root)", c)
        #expect(r.violations.isEmpty && r.finishedRuns > 0 && r.witnesses > 0, "\(name)")
    }
}

/// Part 2c of docs/modules/native-tier-compile.md: the compile thread. A
/// request names a method only, the facts are read in a participation, a
/// unit is made at run time in a span an allocator gave it, and a retired
/// unit's span goes back after the code epoch and may go to the next unit.
@Suite struct TheCompileThreadsClaimsHold {
    @Test(arguments: ["compileOnly", "compileAndForward", "compileAndDie"])
    func inEveryConfiguration(_ name: String) {
        let c = configuration(name)
        let r = check(name, c)
        #expect(r.violations.isEmpty && r.finishedRuns > 0 && r.witnesses > 0, "\(name)")
        var sc = c
        sc.sequentiallyConsistent = true
        let r2 = check(name + " (sequentially consistent)", sc)
        #expect(r2.violations.isEmpty && r2.finishedRuns > 0, "\(name) sc")
    }

    /// The allocator's reuse is reached with every rule on: a later unit
    /// takes a span a retired (or never published) unit gave back, in each
    /// configuration with a second unit, and the claims hold there (the
    /// probe counts such states as its witnesses).
    @Test(arguments: ["compileAndForward", "compileAndDie"])
    func aSpanIsGivenToALaterUnit(_ name: String) {
        var c = configuration(name)
        c.witnessSpanReuse = true
        let r = check(name + " (witnesses: a span given to a later unit)", c)
        #expect(r.violations.isEmpty && r.witnesses > 0, "\(name): \(r.witnesses) states with a span reused")
    }
}

@Suite struct EachCompileThreadRuleIsNeeded {
    /// The unit's words before the line, a unit made at run time.
    @Test func theUnitIsWrittenBeforeTheLine() {
        var c = Configuration.compileOnly
        c.unitBeforeLine = false
        let r = check("compile: the line before the unit", c)
        #expect(r.violations[.wholeBeforeFindable] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// The span given out before the code epoch: a worker parked inside
    /// the retired unit's shared function returns into it, or resumes
    /// through a span a later unit wrote.
    @Test func theSpanWaitsForTheCodeEpoch() {
        var c = Configuration.compileAndForward
        c.epochBeforeReuse = false
        let r = check("compile: a span given out before the code epoch", c)
        #expect(r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// The request read before the publisher's participation.
    @Test(arguments: ["compileAndDie", "compileAndForward"])
    func thePublisherReadsTheRequestInside(_ name: String) {
        var c = configuration(name)
        c.readRequestInside = false
        let r = check("compile: the request read outside participation (\(name))", c)
        #expect(r.violations[.codeMatchesMethod] != nil || r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// The facts read outside a participation: a death and the entry's
    /// reuse between the slot's read and the bytes' read.
    @Test(arguments: ["compileAndDie", "compileAndForward"])
    func theFactsAreReadInside(_ name: String) {
        var c = configuration(name)
        c.factsInside = false
        let r = check("compile: the facts read outside participation (\(name))", c)
        #expect(r.violations[.nothingFreedIsUsed] != nil || r.violations[.codeMatchesMethod] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// The hash compared again at the publication, the facts read long
    /// before it.
    @Test func theHashIsComparedAgain() {
        var c = Configuration.compileAndForward
        c.recheck = false
        let r = check("compile: no comparison", c)
        #expect(r.violations[.codeMatchesMethod] != nil)
    }
}

/// Part 3a of docs/modules/native-tier-compile.md: requests made by workers
/// while they run (the method asked for twice), the interpreter's entry at a
/// send through the driver, and (step 0d) a unit of two groups with a
/// forward between their publications.
@Suite struct TheHotClaimsHold {
    @Test(arguments: ["hotAndForward", "hotAndDie", "twoGroupsAndForward"])
    func inEveryConfiguration(_ name: String) {
        let c = configuration(name)
        let r = check(name, c)
        #expect(r.violations.isEmpty && r.finishedRuns > 0 && r.witnesses > 0, "\(name)")
        var sc = c
        sc.sequentiallyConsistent = true
        let r2 = check(name + " (sequentially consistent)", sc)
        #expect(r2.violations.isEmpty && r2.finishedRuns > 0, "\(name) sc")
    }

    /// The method asked for twice is reached and the second request is
    /// dropped as bound (hot configurations); N's group shares the method's
    /// unit (two groups).
    @Test(arguments: ["hotAndForward", "hotAndDie", "twoGroupsAndForward"])
    func theNewStatesAreReached(_ name: String) {
        var c = configuration(name)
        c.witnessAskedTwice = true
        let r = check(name + " (witnesses: asked twice, or two groups in one unit)", c)
        #expect(r.violations.isEmpty && r.witnesses > 0, "\(name): \(r.witnesses) witnesses")
    }
}

@Suite struct EachHotRuleIsNeeded {
    /// A worker's request made with no slot (a raw method id the stops
    /// neither clear nor rewrite): the compile thread reads a freed entry.
    @Test(arguments: ["hotAndDie", "hotAndForward"])
    func aWorkersRequestIsASlot(_ name: String) {
        var c = configuration(name)
        c.requestHasSlot = false
        let r = check("hot: a raw request (\(name))", c)
        #expect(r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// A stop between the entry's read of the line and the entry: the
    /// worker enters a unit the stop retired (its method forwarded).
    @Test func theEntryHasNoStopAfterItsRead() {
        var c = Configuration.hotAndForward
        c.entryWithoutStop = false
        let r = check("hot: a stop between the entry's read and the entry", c)
        #expect(r.violations[.codeMatchesMethod] != nil || r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// N published into the unit a forward retired between the two
    /// publications (part 2c's `jitPublishIntoRetired`): its span is given
    /// out and N's worker enters it.
    @Test func thePublicationReadsTheUnitsState() {
        var c = Configuration.twoGroupsAndForward
        c.publishReadsUnitState = false
        let r = check("two groups: N published into a retired unit", c)
        #expect(r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// The method asked for twice and the second request not dropped: it is
    /// published over the bound line into a second unit. Printed, not
    /// asserted: the model says which claim, if any, it breaks.
    @Test(arguments: ["hotAndForward", "hotAndDie"])
    func aRequestForABoundMethodIsDropped(_ name: String) {
        var c = configuration(name)
        c.dropAlreadyBound = false
        let r = check("hot: a bound method asked for twice, published again (\(name))", c)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }
}

/// Part 1a of docs/modules/inlined-sends.md: a unit's code names a second
/// method D, whose body it runs inlined; D is forwarded, or dies and its
/// entry is taken by another method, while M's group is bound and a worker
/// has a frame in it.
@Suite struct TheDependencyClaimsHold {
    @Test(arguments: ["depAndForward", "depAndDie", "depCompileAndForward", "depCompileAndDie"])
    func inEveryConfiguration(_ name: String) {
        let c = configuration(name)
        let r = check(name, c)
        #expect(r.violations.isEmpty && r.finishedRuns > 0 && r.witnesses > 0, "\(name)")
        var sc = c
        sc.sequentiallyConsistent = true
        let r2 = check(name + " (sequentially consistent)", sc)
        #expect(r2.violations.isEmpty && r2.finishedRuns > 0, "\(name) sc")
    }

    /// A group is unbound for D while a worker's frame had entered it (the
    /// state the rules are for is reached).
    @Test(arguments: ["depAndForward", "depAndDie", "depCompileAndForward", "depCompileAndDie"])
    func theNewStatesAreReached(_ name: String) {
        var c = configuration(name)
        c.witnessDepUnbind = true
        let r = check(name + " (witnesses: unbound for D under an entered frame)", c)
        #expect(r.violations.isEmpty && r.witnesses > 0, "\(name): \(r.witnesses) witnesses")
    }
}

@Suite struct EachDependencyRuleIsNeeded {
    /// A poll's "go on" that reads no line after a stop (the code before
    /// part 1a): the worker runs D's body inlined after D was forwarded or
    /// died and M's group was unbound.
    @Test(arguments: ["depAndForward", "depAndDie", "depCompileAndForward", "depCompileAndDie"])
    func aPollReadsTheLineAfterAStop(_ name: String) {
        var c = configuration(name)
        c.pollRechecksAfterStop = false
        let r = check("dep: a poll goes on with no read after a stop (\(name))", c)
        #expect(r.violations[.codeMatchesMethod] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// D's forward leaves M's group bound: a worker enters or resumes in
    /// code compiled with D's old content.
    @Test(arguments: ["depAndForward", "depCompileAndForward"])
    func aForwardOfDUnbinds(_ name: String) {
        var c = configuration(name)
        c.depForwardUnbinds = false
        let r = check("dep: D's forward unbinds nothing (\(name))", c)
        #expect(r.violations[.codeMatchesMethod] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// D's death leaves M's group bound: a worker runs D's body for a dead
    /// D, and another method takes D's entry while a bound group names D.
    @Test(arguments: ["depAndDie", "depCompileAndDie"])
    func aDeathOfDUnbinds(_ name: String) {
        var c = configuration(name)
        c.depDeathUnbinds = false
        let r = check("dep: D's death unbinds nothing (\(name))", c)
        #expect(r.violations[.codeMatchesMethod] != nil)
        #expect(r.violations[.cleanEntry] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// The publication does not read D's slot again: a group compiled with
    /// D before its forward or death is bound after it.
    @Test(arguments: ["depAndForward", "depAndDie", "depCompileAndForward", "depCompileAndDie"])
    func thePublicationChecksTheDependencies(_ name: String) {
        var c = configuration(name)
        c.publishChecksDeps = false
        let r = check("dep: the publication reads no dependency (\(name))", c)
        #expect(r.violations[.codeMatchesMethod] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }
}

/// Part 1b of docs/modules/inlined-sends.md, step 0: every wrapper returns
/// as `nativeContinue` does (after a stop, a line that names any group keeps
/// the worker in the unit it is in), and M is published again after its
/// group was unbound for D.
@Suite struct TheWrapperRuleHolds {
    static let names = ["depWrapperAndForward", "depWrapperAndDie", "depCompileWrapperAndForward", "depCompileWrapperAndDie"]

    @Test(arguments: names)
    func inEveryConfiguration(_ name: String) {
        let c = configuration(name)
        let r = check(name, c)
        #expect(r.violations.isEmpty && r.finishedRuns > 0 && r.witnesses > 0, "\(name)")
        var sc = c
        sc.sequentiallyConsistent = true
        let r2 = check(name + " (sequentially consistent)", sc)
        #expect(r2.violations.isEmpty && r2.finishedRuns > 0, "\(name) sc")
    }

    /// The rule off: M is published again while a worker that was inside a
    /// wrapper at the unbinding stop is still in the old unit; it goes on
    /// there and runs D's body inlined for D's old content.
    @Test(arguments: names)
    func aRepublicationWaitsForTheCodeEpoch(_ name: String) {
        var c = configuration(name)
        c.republishAfterCodeEpoch = false
        let r = check("wrapper: M published again before the code epoch (\(name))", c)
        #expect(r.violations[.codeMatchesMethod] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }

    /// With the rule, the poll's read of the line after a stop is still
    /// needed: a poll that goes on with no read stays in the unbound unit.
    @Test(arguments: names)
    func aPollStillReadsTheLineAfterAStop(_ name: String) {
        var c = configuration(name)
        c.pollRechecksAfterStop = false
        let r = check("wrapper: a poll goes on with no read after a stop (\(name))", c)
        #expect(r.violations[.codeMatchesMethod] != nil)
    }
}

/// Inlined sends, part 3, step 4 (docs/modules/inlined-sends.md, "Part 3"):
/// N is a block the compile thread added to the method's batch at the
/// method's facts' read (no worker asked for it); it may die before its
/// publication. With its slot of the weak list (cleared at its death, read
/// inside N's participation) every claim holds; held by a raw id the
/// publisher publishes a freed entry.
@Suite struct TheAddedBlockClaimsHold {
    @Test func inItsConfiguration() {
        let c = Configuration.blockAddedAndForward
        let r = check("blockAddedAndForward", c)
        #expect(r.violations.isEmpty && r.finishedRuns > 0 && r.witnesses > 0, "\(r)")
        var sc = c
        sc.sequentiallyConsistent = true
        let r2 = check("blockAddedAndForward (sequentially consistent)", sc)
        #expect(r2.violations.isEmpty && r2.finishedRuns > 0, "sc")
    }

    @Test func anAddedBlockHasASlot() {
        var c = Configuration.blockAddedAndForward
        c.addedHasSlot = false
        let r = check("block added: a raw id", c)
        #expect(r.violations[.nothingFreedIsUsed] != nil)
        print("found: \(r.violations.keys.sorted { $0.rawValue < $1.rawValue })")
    }
}
