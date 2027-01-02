// The model checks of docs/models/remote-line.md (one line per object): the
// claims hold in every interleaving of the configurations, and each rule
// turned off lets the explorer find the claim it protects broken (its
// shortest trace is printed).

import ModelKit
import Testing
@testable import RemoteLineModel

func check(_ name: String, _ c: Configuration) -> RemoteLineModel.Report {
    let r = explore(c)
    print("remote-line \(name): \(r)")
    return r
}

/// `c` with some rules off.
func without(_ rules: WritableKeyPath<Configuration, Bool>..., in c: Configuration) -> Configuration {
    var c = c
    for rule in rules { c[keyPath: rule] = false }
    return c
}

/// Those with more than 300 000 states run once, with every rule on.
let smaller = Configuration.all.filter {
    !["threeClients", "whoStepsAsideIsCancelled", "itsConnectionEndsWhileItWaits", "cancelledAsItEnds",
      "theConnectionOfWhoWasLetInEnds", "whoWasLetInIsCancelled", "threeAside"].contains($0.0)
}

@Suite struct TheLinesClaimsHold {
    @Test(arguments: Configuration.all.map(\.0))
    func inEveryConfiguration(_ name: String) {
        let c = Configuration.all.first { $0.0 == name }!.1
        let r = check(name, c)
        #expect(r.violations.isEmpty, "\(name): \(r)")
        #expect(r.finishedRuns > 0, "\(name): no run ended")
        if let window = c.window { #expect(r.witnesses > 0, "\(name) does not reach \(window)") }
    }

    /// No run goes on for ever: the states have no cycle.
    @Test(arguments: smaller.map(\.0))
    func andEveryRunEnds(_ name: String) {
        let r = cycles(Configuration.all.first { $0.0 == name }!.1)
        print("remote-line \(name), cycles: \(r)")
        #expect(r.states > 1 && r.cycles == 0, "\(name): \(r)")
    }
}

/// What the configurations are given is what is so: whoever needs a call needs
/// what that call waits for, and the call that makes the answer it was sent to.
/// The line is told that by the numbers of the call that arrives (its own, and
/// those of every call it was sent for) and by what the awaited promise leads
/// to. They do not tell it of a maker that this promise does not lead to
/// (`aWaitForACallToAnAnswerThatAnotherMakes`).
@Suite struct WhoNeedsWhom {
    @Test(arguments: Configuration.all.map(\.0))
    func isTransitive(_ name: String) {
        let c = Configuration.all.first { $0.0 == name }!.1
        func needed(_ k: Int) -> [[Int]] {
            c.calls[k].program.compactMap {
                switch $0 {
                case .wait(let needs, let until): needs + until
                case .promise(let until): until
                default: nil
                }
            }
        }
        for (k, call) in c.calls.enumerated() {
            for case .wait(let needs, let until) in call.program {
                let all = Set(needs)
                #expect(all.isSuperset(of: until), "\(name): the answer to call \(k) waits for \(until) and needs \(needs)")
                for b in needs {
                    if let maker = c.calls[b].answerOf {
                        #expect(all.contains(maker), "\(name): call \(k) needs \(b), and not call \(maker), to whose answer that was sent")
                    }
                }
                for b in needs { for n in needed(b) { #expect(all.isSuperset(of: n), "\(name): call \(k) needs \(needs), and call \(b) needs \(n)") } }
            }
        }
    }

    /// The number of the arriving call itself counts. Without it, as the kernel
    /// was until decision 174, a method that waits for a call to its own object
    /// stands.
    @Test func theArrivingCallsOwnNumberCounts() {
        for (name, base) in [("its own send", Configuration.itsOwnSend), ("its own send to an answer", .itsOwnSendToAnAnswer)] {
            var c = base
            #expect(check("with the call's own number, \(name)", c).violations.isEmpty)
            c.numbersOf = [0: []]
            #expect(check("without the call's own number, \(name)", c).violations[.noLostTurn] != nil)
        }
    }

    /// Part 3's numbers must let a wait see all of it, and not only who was
    /// asked first. The call back then stands: through a second object, or when
    /// who was asked has left the line, by its end or with a promise. Nobody is
    /// cancelled. With the middle call still aside at the same object nothing
    /// shows, since that one lets the last in.
    @Test func elseACallBackStands() {
        for (name, base) in [("through a second object", Configuration.calledBackThroughTheOther),
                             ("the middle one answers with a promise", .theMiddleOneAnswersWithAPromise),
                             ("the middle one has ended", .theMiddleOneHasEnded)] {
            var c = base.asSent
            #expect(check("the numbers go on, \(name)", c).violations.isEmpty)
            c.numbersOf = [0: [1]]
            #expect(check("the numbers do not go on, \(name)", c).violations[.noLostTurn] != nil)
        }
        for (name, base) in [("the middle one aside", Configuration.theOuterReturnsFirst),
                             ("the middle one cancelled", .theMiddleOneIsCancelled), ("its connection ends", .theMiddleOnesConnectionEnds)] {
            var c = base.asSent
            c.numbersOf = [0: [1]]
            #expect(check("the numbers do not go on, \(name)", c).violations.isEmpty)
        }
    }
}

/// The five windows of the brief, each with the rule that closes it.
@Suite struct EachWindowNeedsItsRule {
    /// 1. A turn is given, and the connection of its call ends. Today's
    /// `start:` returns there.
    @Test func aTurnAtAnEndedConnectionGoesOn() {
        let r = check("a turn is left at an ended connection", without(\.aTurnAtAnEndedConnectionGoesOn, in: .theNextsConnectionEnds))
        #expect(r.violations[.noLostTurn] != nil)
    }

    /// 1, the second form: who took the turn for another ends before it
    /// starts it. In `step:asideFor:`, `leaveLine:` and the reader.
    @Test func whoGivesTheTurnIsNotCut() {
        #expect(check("an ask cuts a step aside", without(\.stepAsideIsWhole, in: .whoStepsAsideIsCancelled)).violations[.noLostTurn] != nil)
        #expect(check("an ask cuts an answer with a promise", without(\.leaveLineIsWhole, in: .whoAnswersWithAPromiseIsCancelled)).violations[.noLostTurn] != nil)
    }

    /// `arrive:` and `cancel:` today. The shortest run is `arrive:`'s; the
    /// next test has `cancel:`'s.
    @Test func aReaderTakesEachMessageWhole() {
        #expect(check("an ask cuts the reader", without(\.takingIsWhole, in: .aReaderIsAsked)).violations[.noLostTurn] != nil)
    }

    /// The path of `cancel:` alone. As today, the cancelled call is seen in
    /// the line, has the turn by the time it leaves, and the reader is asked
    /// before it gives that on. Taken out at once it never has a turn to give,
    /// but cut it is never over.
    @Test func aCancelIsWhole() {
        var c = without(\.takingIsWhole, in: .aReaderIsAsked)
        c.asksOnlyInACancel = true
        #expect(check("an ask cuts a cancel, taken out", c).violations[.nothingStands] != nil)
        c.takesOutAndDoesNotLook = false
        #expect(check("an ask cuts a cancel", c).violations[.noLostTurn] != nil)
        c.takingIsWhole = true
        #expect(check("a cancel is whole", c).violations.isEmpty)
    }

    /// 2. The last call leaves as another connection finds the line.
    @Test func whoFindsALineIsCounted() {
        #expect(check("found, and counted later", without(\.findingCounts, in: .twoClients)).violations[.oneLine] != nil)
        #expect(check("dropped by who finds it idle", without(\.theCountDropsTheLine, in: .twoClients)).violations[.oneLine] != nil)
    }

    /// 3. The call that is waited for is there before the wait.
    @Test func aCallSaysWhatItWaitsForAsItStepsAside() {
        #expect(check("says it a step later", without(\.saysWhatItWaitsForInTheStep, in: .calledBackPastItsOwn)).violations[.noLostTurn] != nil)
    }

    /// 3, as the outer one wants its place back: `admit:` let nobody in then
    /// until decision 173. Nothing in this is about two connections.
    @Test func aNeededCallComesInThoughAnOuterOneReturns() {
        var c = without(\.comesInBesideOneThatReturns, in: .theOuterReturnsFirst)
        #expect(check("admit: until decision 173", c).violations[.noLostTurn] != nil)
        c.calls[1].connection = 0
        c.window = nil
        c.messages = [[.call(0), .call(1), .call(2)]]
        #expect(check("admit: until decision 173, one connection", c).violations[.noLostTurn] != nil)
        c.comesInBesideOneThatReturns = true
        #expect(check("one connection", c).violations.isEmpty)
    }

    /// 4. A cancel of a call that is being given its turn.
    @Test func aStartLooksAgainForACancel() {
        #expect(check("start: does not look again", without(\.startLooksAgain, in: .theNextStandsAndIsCancelled)).violations[.nothingStands] != nil)
    }

    /// 4. Either it is taken out in the step that finds it, or the mark comes
    /// first: each is enough, and with neither it is ended by one Process and
    /// started by another.
    @Test func aCancelledCallDoesNotBegin() {
        let both = without(\.takesOutAndDoesNotLook, \.marksBeforeItLooks, in: .theNextIsCancelled)
        let r = check("sees it in the line, and marks it later", both)
        #expect(r.violations[.onceEach] != nil)
        #expect(r.violations[.oneInside] != nil)
        #expect(check("sees it in the line, marked", without(\.takesOutAndDoesNotLook, in: .theNextIsCancelled)).violations.isEmpty)
        #expect(check("taken out, and marked later", without(\.marksBeforeItLooks, in: .theNextIsCancelled)).violations.isEmpty)
    }

    /// 5. A connection ends with its call inside, which runs or stands aside.
    @Test func aCallInsideLeavesWhenItsTaskHasEnded() {
        #expect(check("taken out as it runs", without(\.leavesWhenItsTaskHasEnded, in: .itsConnectionEndsWhileItRuns)).violations[.oneInside] != nil)
        #expect(check("taken out as it waits", without(\.leavesWhenItsTaskHasEnded, in: .itEndsWhileItWaitsForNobodyHere)).violations[.oneInside] != nil)
    }
}

/// The other rules: the turn, the locks, who comes in, the end.
@Suite struct EachRuleOfTheLineIsNeeded {
    /// Handed to the reader of its connection, which takes nothing more once
    /// that has ended, or is asked.
    @Test func whoGivesTheTurnStartsTheCall() {
        #expect(check("the connection's reader starts it", without(\.theGiverStarts, in: .theNextsConnectionEnds)).violations[.noLostTurn] != nil)
        #expect(check("a reader that is asked starts it", without(\.theGiverStarts, in: .aReaderIsAsked)).violations[.noLostTurn] != nil)
    }

    /// `self start:`, as today, would put it in the group of the giver's.
    @Test func aCallIsStartedAtItsOwnConnection() {
        #expect(check("started at the giver's", without(\.startsAtItsOwnConnection, in: .itsConnectionEndsWhileItRuns)).violations[.nothingStands] != nil)
    }

    @Test func aCallIsStartedAfterTheLocks() {
        #expect(check("started inside the lock", without(\.startsAfterTheLocks, in: .twoObjects)).violations[.nothingStands] != nil)
    }

    @Test func theLinesLockIsTheLast() {
        #expect(check("the connection's inside the line's", without(\.theLinesLockIsTheLast, in: .whoAnswersWithAPromiseIsCancelled)).violations[.nothingStands] != nil)
    }

    @Test func theTablesLockAndALinesAreApart() {
        #expect(check("the line's inside the table's, and the other way", without(\.tableAndLineAreApart, in: .twoClients)).violations[.nothingStands] != nil)
    }

    @Test func aCallEntersUnderItsConnectionsLock() {
        #expect(check("enters after the lock", without(\.entersUnderTheLock, in: .anAnswerKnownLate)).violations[.inOrder] != nil)
        #expect(check("enters after the lock, and its connection ends", without(\.entersUnderTheLock, in: .itEndsBehindOneThatStands)).violations[.endedStandsBehindNobody] != nil)
    }

    @Test func aCallThatIsWaitedForComesIn() {
        #expect(check("nobody comes in", without(\.waitedForComesIn, in: .calledBackPastItsOwn)).violations[.noLostTurn] != nil)
        #expect(check("anybody comes in", without(\.onlyTheWaitedForComesIn, in: .calledBack)).violations[.oneInside] != nil)
    }

    /// With two aside, what only the outer one needs waits: the inner one is
    /// in the middle of its method.
    @Test func onlyWhatTheInnermostNeedsComesIn() {
        #expect(check("what any of them needs comes in", without(\.onlyTheInnermostLetsIn, in: .onlyTheOuterNeedsIt)).violations[.oneInside] != nil)
    }

    /// A newcomer does not look who waits while somebody stands aside, so the
    /// line must not be seen free with one waiting that may come in.
    @Test func leavingAndTheTurnAreOneStep() {
        #expect(check("the turn a step later, three needed", without(\.leavingGivesTheTurn, in: .aWaitNeedsThree)).violations[.inOrder] != nil)
    }

    /// The rules about who comes in, with no call before the one it is sent for.
    @Test func whoComesInMattersAsTheCallsAreSent() {
        let rules: [(String, WritableKeyPath<Configuration, Bool>, Configuration, Claim)] = [
            ("nobody comes in", \.waitedForComesIn, .calledBackPastItsOwn, .noLostTurn),
            ("anybody comes in", \.onlyTheWaitedForComesIn, .calledBack, .oneInside),
            ("what any of them needs comes in", \.onlyTheInnermostLetsIn, .onlyTheOuterNeedsIt, .oneInside),
            ("the last needed comes in first", \.theFirstNeededComesFirst, .onlyTheOuterNeedsIt, .inOrder),
            ("says it a step later", \.saysWhatItWaitsForInTheStep, .calledBackPastItsOwn, .noLostTurn),
            ("admit: until decision 173", \.comesInBesideOneThatReturns, .theOuterReturnsFirst, .noLostTurn),
            ("the turn a step later, three needed", \.leavingGivesTheTurn, .aWaitNeedsThree, .inOrder),
        ]
        for (name, rule, c, claim) in rules {
            #expect(check("as sent, \(name)", without(rule, in: c.asSent)).violations[claim] != nil)
            #expect(check("as sent, with the rule on which off is: \(name)", c.asSent).violations.isEmpty)
        }
    }

    @Test func callsToOneAnswerKeepTheirOrder() {
        #expect(check("the last to an answer enters first", without(\.callsToAnAnswerKeepTheirOrder, in: .twoToAnAnswer)).violations[.inOrder] != nil)
    }

    /// Known as the call arrives, or later.
    @Test func aCallToAnErrorDoesNotBegin() {
        #expect(check("sent to an error, and runs", without(\.anErrorEndsWhatWasSentToIt, in: .anAnswerThatIsAnError)).violations[.onceEach] != nil)
    }

    /// Cancelled in the line, it never began; and its answer is an error for
    /// what was sent to it.
    @Test func aCallThatDidNotFinishIsAnError() {
        #expect(check("no answer and no error", without(\.anUnfinishedCallIsAnError, in: .anAnswerCancelledInTheLine)).violations[.onceEach] != nil)
    }

    @Test func whatOneWaitNeedsKeepsItsOrder() {
        #expect(check("the last needed comes in first", without(\.theFirstNeededComesFirst, in: .onlyTheOuterNeedsIt)).violations[.inOrder] != nil)
    }

    /// One client's end is no other client's: neither when it takes calls out
    /// of a line that both use, nor when a call of the ended connection gives
    /// the turn to another's.
    @Test func aCallIsEndedForItsOwnConnectionsEndOnly() {
        #expect(check("an end takes everybody's calls out", without(\.anEndTakesItsOwnOnly, in: .itsConnectionEndsWhileItRuns)).violations[.runs] != nil)
        #expect(check("the end of the giver's stops a start", without(\.onlyItsOwnEndStopsAStart, in: .itsConnectionEndsWhileItRuns)).violations[.runs] != nil)
    }

    /// Nobody waits, so nobody would be seen to stand but by who looks.
    @Test func aCallThatIsOverLeaves() {
        let alone = Configuration([CallSpec(0, 0)], [[.call(0)]])
        #expect(check("alone", alone).violations.isEmpty)
        #expect(check("alone, and does not leave", without(\.whoIsOverAlwaysLeaves, in: alone)).violations[.oneLine] != nil)
    }

    /// Also where whoever it stands behind goes on later.
    @Test func theEndTakesOutWhoWaits() {
        #expect(check("left in the line behind one aside", without(\.theEndTakesOutWhoWaits, in: .theOutersConnectionEnds)).violations[.endedStandsBehindNobody] != nil)
        #expect(check("left in the line", without(\.theEndTakesOutWhoWaits, in: .itEndsBehindOneThatStands)).violations[.endedStandsBehindNobody] != nil)
    }

    /// The end is read outside the lock as a message is taken. Today that lets
    /// a call in at home only: elsewhere the object is not found any more. And a call
    /// that arrived before the end, and waited for an answer, would enter when
    /// that comes after it: the second has every message look.
    @Test func noCallEntersForAConnectionThatHasEnded() {
        #expect(check("arrives after the end", without(\.enteringLooksAtTheEnd, in: .homeEndsBehindOneThatStands)).violations[.endedStandsBehindNobody] != nil)
        #expect(check("its answer comes after the end", without(\.settlingLooksAtTheEnd, in: .anAnswerKnownAfterTheEnd)).violations[.endedStandsBehindNobody] != nil)
    }

    /// Nobody waits for the tasks of a connection that has ended, so nobody
    /// finds one that died. While its lines end with it that harms no line; a
    /// call passed on is not in the model. A cancel that `start:` finds is the same, whether
    /// the task has died by then or does so afterwards.
    @Test func theDeadAreLookedFor() {
        #expect(check("nobody looks at the end", without(\.theEndSeesTheDead, in: .diesAndItsConnectionEnds)).violations[.noLostTurn] != nil)
        #expect(check("start: has nobody look", without(\.startSeesTheDead, in: .dies)).violations[.nothingStands] != nil)
    }

    @Test func anAskDoesNotCutTheEndOfAConnection() {
        #expect(check("an ask cuts shut:", without(\.shutIsWhole, in: .whoClosesIsAsked)).violations[.nothingStands] != nil)
    }
}

/// Sentences of the sketch that are not rules by themselves: off, nothing
/// breaks. Two of them hold each other up, and so do two more.
@Suite struct WhatIsNotARule {
    func holds(_ name: String, _ rules: [WritableKeyPath<Configuration, Bool>]) {
        for (n, base) in smaller {
            var c = base
            for rule in rules { c[keyPath: rule] = false }
            let r = check("\(n), \(name)", c)
            #expect(r.violations.isEmpty && r.finishedRuns > 0, "\(n): \(r)")
        }
    }

    /// Only the line's lock is needed there.
    @Test func theConnectionsLockToStepAsideOrToLeave() {
        holds("no connection's lock", [\.stepsHoldTheConnection, \.leavesUnderItsConnectionsLock])
    }

    /// The states are as many as with the rule on: whoever is asked there is
    /// as one asked a step before. So that an ask does come there is counted.
    @Test func thatAStepBackIsWhole() {
        holds("an ask cuts a step back", [\.stepBackIsWhole])
        var c = without(\.stepBackIsWhole, in: .itEndsWhileItWaitsForNobodyHere)
        c.window = .askedAsItStepsBack
        let r = check("asked as it steps back", c)
        #expect(r.witnesses > 0 && r.violations.isEmpty, "\(r)")
    }

    /// While leaving and the turn are one step.
    @Test func thatANewcomerStandsBehind() {
        holds("a newcomer does not look who waits", [\.newcomersStandBehind])
        let both = check("both", without(\.leavingGivesTheTurn, \.newcomersStandBehind, in: .theNextIsCancelled))
        #expect(both.violations[.inOrder] != nil)
    }

    /// The stopped group, and the look under the lock, do without it, where a
    /// call that is ended is out of the line. Where it is only seen there, it
    /// can be given its turn after its end, and this look is what stops it.
    @Test func thatAStartLooksBeforeItSpawns() {
        holds("start: does not look first", [\.startLooksBeforeItSpawns])
        let both = check("seen in the line, and start: does not look first",
                         without(\.startLooksBeforeItSpawns, \.takesOutAndDoesNotLook, in: .theNextIsCancelled))
        #expect(both.violations[.onceEach] != nil)
    }

    /// A cancel takes its call out in the section that marks it.
    @Test func thatAnEndLeavesTheCancelled() { holds("an end takes the cancelled too", [\.anEndLeavesTheCancelled]) }

    /// Who is taken out is ended by nobody else; who is only seen there is.
    @Test func thatACallIsSettledOnce() {
        holds("settles whoever comes", [\.settlesOnce])
        let both = check("seen in the line, settles whoever comes", without(\.settlesOnce, \.takesOutAndDoesNotLook, in: .theNextIsCancelled))
        #expect(both.violations[.onceEach] != nil)
    }
}

/// What the protocol does not hold (docs/models/remote-line.md, "Does not
/// hold"): a test that fails here says that something got better.
@Suite struct WhatTheLineDoesNotHold {
    /// Ended where it stands as it gives the turn on, or with a lock.
    @Test func aProcessThatDiesAsItGivesTheTurn() {
        let r = check("killed where it stands", .killedWhereItStands)
        #expect(r.violations[.noLostTurn] != nil)
        #expect(r.violations[.nothingStands] != nil)
    }

    /// A wait for a call that was sent to an answer, where the call that makes
    /// the answer stands behind the one that waits, and the awaited promise does
    /// not lead to it: another sent it, or its promise came in an answer. Every
    /// rule is on, and nothing tells the line that it needs that one (kernel
    /// programs of both stand, until their limit). It would hold if the line
    /// were told.
    @Test func aWaitForACallToAnAnswerThatAnotherMakes() {
        var c = Configuration.whoMakesTheAnswerStandsBehind
        #expect(check("who makes the answer stands behind", c).violations[.noLostTurn] != nil)
        c.numbersOf = [:]
        #expect(check("who makes the answer stands behind, and the line is told", c).violations.isEmpty)
    }

    /// "Ended" is written, and the tasks are stopped a step later.
    @Test func aCallBeginsAfterTheEndOfItsConnection() {
        var c = Configuration.bothEnd
        c.noneBeginsAfterTheEnd = true
        #expect(check("none begins after the end", c).violations[.noneBeginsAfterTheEnd] != nil)
    }

    /// A call asked to stop in its wait runs its exit blocks beside the call
    /// that it let in.
    @Test func exitBlocksBesideTheCallLetIn() {
        var c = Configuration.whoStepsAsideIsCancelled
        c.exitBlocksAlone = true
        #expect(check("exit blocks alone", c).violations[.exitBlocksAlone] != nil)
    }
}
