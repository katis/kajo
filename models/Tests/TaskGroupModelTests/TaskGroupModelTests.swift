// The model checks of docs/models/task-group.md (task groups): the
// claims hold in every interleaving of the configurations, and each rule
// turned off lets the explorer find the claim it protects broken (its
// shortest trace is printed).

import Testing
@testable import TaskGroupModel

func check(_ name: String, _ c: Configuration) -> Report {
    let r = explore(c)
    print("task-group \(name): \(r)")
    return r
}

/// `c` with one rule off.
func without(_ rule: WritableKeyPath<Configuration, Bool>, _ c: Configuration) -> Configuration {
    var c = c
    c[keyPath: rule] = false
    return c
}

@Suite struct TheTaskGroupClaimsHold {
    @Test(arguments: Configuration.all.map(\.0))
    func inEveryConfiguration(_ name: String) {
        let r = check(name, Configuration.all.first { $0.0 == name }!.1)
        #expect(r.violations.isEmpty, "\(name): \(r)")
        #expect(r.finishedRuns > 0, "\(name): no run ended")
    }

    /// The brief's `run:` does not stop its own block. The claims hold so
    /// too, as long as the block waits for its tasks by their promises
    /// only: every configuration but the one that waits for a signal.
    @Test func withABlockThatIsNotStoppedAndAsksPromisesOnly() {
        for (name, base) in Configuration.all where name != "blockWaitsForASignal" {
            let r = check("\(name), the block not stopped", without(\.stopsTheBlock, base))
            #expect(r.violations.isEmpty && r.finishedRuns > 0, "\(name): \(r)")
        }
    }
}

/// The rules the brief names.
@Suite struct EachTaskGroupRuleIsNeeded {
    /// Read before the lock is taken, "cancelling" is old when the task is
    /// registered: it starts in a group that is ending or has ended.
    @Test func spawnReadsCancellingUnderTheLock() {
        let r = check("spawn reads before the lock", without(\.spawnReadsUnderLock, .handedOver))
        #expect(r.violations[.nothingOutlives] != nil)
        #expect(r.violations[.runAnswersLast] != nil)
    }

    /// A task whose exit block waits for one that was not asked yet.
    @Test func aCancelAsksBeforeItWaits() {
        #expect(check("waits before it asks", without(\.askBeforeWait, .cleanupWaits)).violations[.noDeadlock] != nil)
    }

    @Test func aFailureAsksTheOthers() {
        #expect(check("a failure asks nobody", without(\.failureAsks, .failure)).violations[.noDeadlock] != nil)
    }

    /// The ask of a task with no turn yet is refused.
    @Test func aTaskWithNoTurnReadsItsMark() {
        #expect(check("the first turn reads no mark", without(\.firstTurnReadsMark, .failure)).violations[.noDeadlock] != nil)
    }

    @Test func theEndIsReadFromTheExitSemaphore() {
        #expect(check("the end read from a flag", without(\.endFromExit, .failure)).violations[.runAnswersLast] != nil)
    }
}

/// The rules the model added: the brief does not state them, and without
/// each one a claim is broken.
@Suite struct EachRuleTheModelAddedIsNeeded {
    @Test func theMarkComesBeforeTheAsk() {
        #expect(check("the ask before the mark", without(\.markBeforeAsk, .failure)).violations[.noDeadlock] != nil)
    }

    /// A task that was only cancelled ends as one that died: a failure that
    /// did not happen, and with nobody to wait one that nobody hears of.
    @Test func aTasksLastActIsThereBeforeTheFirstAsk() {
        #expect(check("an ask before the last act is there", without(\.lastActComesFirst, .handlerCancels)).violations[.errorOnce] != nil)
    }

    /// An ask between register and start leaves a task that never starts
    /// and that the group waits for.
    @Test func anAskDoesNotCutASpawn() {
        #expect(check("an ask cuts a spawn", without(\.spawnIsWhole, .spawnAgainstCancel)).violations[.noDeadlock] != nil)
    }

    /// Cut before the group knows the error, it is lost; cut before the
    /// others are asked, they run on.
    @Test func anAskDoesNotCutAFailure() {
        #expect(check("an ask cuts a failure", without(\.failureIsWhole, .failuresAgainstCancel)).violations[.errorOnce] != nil)
        #expect(check("a promise's cancel cuts a failure", without(\.failureIsWhole, .failedIsCancelled)).violations[.noDeadlock] != nil)
    }

    @Test func anAskDoesNotCutACancelsAsks() {
        #expect(check("an ask cuts a cancel's asks", without(\.asksAreWhole, .cancellerTerminated)).violations[.noDeadlock] != nil)
    }

    /// The Process in `run:` is terminated after the first error was
    /// recorded, or its block fails on its own: nobody raises that error.
    @Test func anErrorThatRunDoesNotRaiseIsReported() {
        #expect(check("run: terminated, nothing reported", without(\.leavingReports, .failuresAgainstCancel)).violations[.errorOnce] != nil)
        #expect(check("the block fails, nothing reported", without(\.leavingReports, .blockFails)).violations[.errorOnce] != nil)
    }

    /// `value` raises a copy: compared by `==`, it is not the first error.
    /// Reached only where the block is not stopped (else it is left before
    /// the failed task has ended).
    @Test func aCopyIsKnownAsTheFirstError() {
        let base = without(\.stopsTheBlock, .blockAsksTheFailed)
        #expect(check("a copy known", base).violations.isEmpty)
        #expect(check("a copy not known", without(\.copyIsKnown, base)).violations[.errorOnce] != nil)
    }

    @Test func valueInTheBlockGivesTheFirstError() {
        #expect(check("value gives the second error", without(\.valueGivesTheFirst, .blockAsksOneOfTwoFailed)).violations[.errorOnce] != nil)
    }

    @Test func valueTakesTheErrorOfADeadTaskOver() {
        #expect(check("a dead task found twice", without(\.valueSeesTheDead, .blockAsksTheDead)).violations[.errorOnce] != nil)
    }

    /// The block waits for a signal that the stopped task owed it.
    @Test func aStoppedGroupStopsItsBlock() {
        #expect(check("the block is not stopped", without(\.stopsTheBlock, .blockWaitsForASignal)).violations[.noDeadlock] != nil)
    }

    /// A task died of a VM error behind one that only an ask ends.
    @Test func theWaitSeesAnyTasksEnd() {
        #expect(check("run: waits in order", without(\.waitSeesAnyEnd, .dies)).violations[.noDeadlock] != nil)
    }
}

/// The rules for `cancel`, `wait` and handlers (part 3).
@Suite struct EachRuleOfCancelAndWaitIsNeeded {
    /// Two handlers whose cancels wait: for each other's task, or for a
    /// task whose exit block waits for the handler's.
    @Test func aCancelNeverWaits() {
        for (name, base) in [("each other", Configuration.handlersCancelEachOther), ("their own group", .handlerCancels),
                             ("the outer group that waits", .handlerCancelsOuterThatWaits)] {
            #expect(check("cancel waits, handlers cancel \(name)", without(\.cancelNeverWaits, base)).violations[.noDeadlock] != nil)
        }
    }

    @Test func aTaskThatCancelsItsGroupIsAskedToo() {
        #expect(check("a cancel does not ask its sender", without(\.cancelAsksItsSender, .taskCancelsItsOwn)).violations[.noDeadlock] != nil)
    }

    @Test func aHandlerIsNotCutByAnAsk() {
        #expect(check("an ask cuts a handler", without(\.handlerIsWhole, .handlerCancels)).violations[.handlerEnds] != nil)
        #expect(check("an ask from outside cuts a handler", without(\.handlerIsWhole, .handlerAgainstCancel)).violations[.handlerEnds] != nil)
    }

    @Test func theExitOfRunWaitsAfterItsCancel() {
        let r = check("run: leaves without the wait", without(\.leavingWaits, .spawnAgainstCancel))
        #expect(r.violations[.runAnswersLast] != nil)
    }

    @Test func aTasksWaitOnItsOwnGroupIsRefused() {
        #expect(check("a task waits for itself", without(\.waitRefusesItsOwn, .taskWaitsForItsOwn)).violations[.noDeadlock] != nil)
    }

    /// A task of an inner group that waits for the outer one waits for the
    /// task that waits for it; from a handler too.
    @Test func aWaitForAGroupTheSenderRunsInsideIsRefused() {
        for (name, base) in [("a task", Configuration.innerWaitsForOuter), ("a handler", .handlerWaitsForOuterThatWaits)] {
            #expect(check("\(name) waits for the outer group", without(\.waitRefusesOuter, base)).violations[.noDeadlock] != nil)
        }
    }

    @Test func theRefusalLooksAllTheWayOut() {
        #expect(check("two groups out", without(\.waitLooksAllTheWayOut, .innermostWaitsForOutermost)).violations[.noDeadlock] != nil)
    }

    /// Made in the block of a `run:` whose Process is no task, a group that
    /// remembers only the task that made it remembers nothing.
    @Test func aGroupRemembersTheBlockItWasMadeIn() {
        #expect(check("a group forgets the block", without(\.groupRemembersTheBlock, .runInTheBlock)).violations[.noDeadlock] != nil)
    }

    /// A `wait` in the block of `run:` is not `run:`'s own: it does not
    /// take a task that died for a failure, and nobody asks the others.
    @Test func aWaitInTheBlockOfRunIsRefused() {
        #expect(check("the block of run: waits, a task dies", without(\.waitRefusesInTheBlock, .blockWaitsForItsOwn)).violations[.noDeadlock] != nil)
    }

    @Test func aWaitCanBeAsked() {
        #expect(check("a wait cannot be asked", without(\.waitCanBeAsked, .waiterIsAsked)).violations[.noDeadlock] != nil)
    }

    /// Two sentences of the brief follow from other rules: a cancel's asks
    /// are whole, so the sender's place among them does not matter; a
    /// handler is whole, so an ask of its task is taken after it.
    @Test func whomACancelAsksFirstAndAnAskInAHandlerBreakNothing() {
        for (name, base) in Configuration.all {
            let r = check("\(name), the sender in its turn", without(\.senderIsAskedLast, base))
            #expect(r.violations.isEmpty && r.finishedRuns > 0, "\(name): \(r)")
            let h = check("\(name), a handler's sender asked", without(\.handlersSenderIsNotAsked, base))
            #expect(h.violations.isEmpty && h.finishedRuns > 0, "\(name): \(h)")
        }
        let cut = without(\.handlerIsWhole, without(\.handlersSenderIsNotAsked, .oneHandlerCancels))
        #expect(check("a handler's sender asked, and cut", cut).violations[.handlerEnds] != nil)
    }
}

/// The rules for who asks a promise: `whenOver:`, and an error of an
/// independent group told once (decision 153).
@Suite struct EachRuleOfAskingIsNeeded {
    /// A task cancelled before its first turn, and any other that was
    /// cancelled, told nobody.
    @Test func everyEndRunsTheOverBlocks() {
        #expect(check("only a value and an error tell", without(\.everyEndTells, .overAgainstCancel)).violations[.overRunsOnce] != nil)
        #expect(check("a promise's cancel tells nobody", without(\.everyEndTells, .overOfAPromise)).violations[.overRunsOnce] != nil)
    }

    /// Who cancels, or resolves, is asked after the promise is over and
    /// before the block has run.
    @Test func anAskDoesNotCutTheOverBlocks() {
        #expect(check("an ask cuts who tells", without(\.tellingIsWhole, .overOfAPromise)).violations[.overRunsOnce] != nil)
        #expect(check("an ask cuts the task that tells", without(\.tellingIsWhole, .overUnderRun)).violations[.overRunsOnce] != nil)
    }

    @Test func anOverBlockIsGivenUnderTheLock() {
        #expect(check("read, and then given", without(\.givesUnderLock, .overAgainstCancel)).violations[.overRunsOnce] != nil)
    }

    /// The code before: reported, though who asked is told.
    @Test func anErrorSomebodyAskedForIsNotReported() {
        #expect(check("told and reported", without(\.askedIsNotReported, .askedInAnIndependentGroup)).violations[.errorOnce] != nil)
    }

    @Test func whetherSomebodyAskedIsReadAsThePromiseBreaks() {
        #expect(check("read before it breaks", without(\.askedIsReadWithTheBreak, .askedInAnIndependentGroup)).violations[.errorOnce] != nil)
    }
}

func checkWait(_ name: String, _ c: WaitConfiguration) -> WaitReport {
    let r = explore(c)
    print("task-group the wait, \(name): \(r)")
    return r
}

func without(_ rule: WritableKeyPath<WaitConfiguration, Bool>, _ c: WaitConfiguration) -> WaitConfiguration {
    var c = c
    c[keyPath: rule] = false
    return c
}

/// The wait on one Semaphore, which looks at every task only for a signal
/// nobody told of (`TheWait.swift`).
@Suite struct TheWaitOnOneSignal {
    @Test(arguments: WaitConfiguration.all.map(\.0))
    func theClaimsHold(_ name: String) {
        let r = checkWait(name, WaitConfiguration.all.first { $0.0 == name }!.1)
        #expect(r.violations.isEmpty && r.finishedRuns > 0, "\(name): \(r)")
    }

    /// Every end would look like a death.
    @Test func aLastActTellsOfItsEnd() {
        #expect(checkWait("a last act tells nobody", without(\.lastActsTell, .oneAfterAnother)).violations[.looksAreForTheDead] != nil)
        #expect(checkWait("who resolves tells nobody", without(\.othersTell, .aPromiseAndADeath)).violations[.looksAreForTheDead] != nil)
    }

    @Test func aSignalIsCountedBeforeItIsTaken() {
        #expect(checkWait("taken, and then counted", without(\.countsBeforeItTakes, .aLeaderIsAsked)).violations[.nobodySleepsForEver] != nil)
    }

    @Test func whatALeaderTakesWithItIsCounted() {
        #expect(checkWait("the rest not counted", without(\.countsWhatItDrains, .aDeathNobodyAsksFor)).violations[.nobodySleepsForEver] != nil)
        #expect(checkWait("an asked leader does not count", without(\.askedLeaderCounts, .aLeaderIsAsked)).violations[.nobodySleepsForEver] != nil)
    }

    @Test func theFirstLookReadsTheCount() {
        #expect(checkWait("the first look does not read it", without(\.firstLookReadsTheCount, .aLeaderIsAsked)).violations[.nobodySleepsForEver] != nil)
    }

    @Test func aLookSettlesTheCount() {
        #expect(checkWait("the count left below zero", without(\.aLookSettlesTheCount, .aClock)).violations[.looksAreForTheDead] != nil)
    }

    /// Two waiters find the same signal.
    @Test func oneLookIsEnoughForOneSignal() {
        #expect(checkWait("each looks", without(\.asksAgainBeforeItLooks, .aDeathNobodyAsksFor)).violations[.looksAreForTheDead] != nil)
    }

    @Test func aLeaderWakesTheOthers() {
        #expect(checkWait("the others sleep on", without(\.leaderWakesTheOthers, .oneAfterAnother)).violations[.nobodySleepsForEver] != nil)
    }
}

/// What the protocol does not hold, found by the model and written down
/// (docs/models/task-group.md, "Does not hold"): a test that fails here
/// says that something got better.
@Suite struct WhatTheTaskGroupDoesNotHold {
    /// `Process>>terminate` of the Process in `run:` ends it after about
    /// 1000 ms wherever it stands: in the wait of its own cancel too.
    @Test func aRunThatIsCutOffLeavesItsTasksAndAnError() {
        let r = check("cut off", .cutOff)
        #expect(r.violations[.nothingOutlives] != nil)
        #expect(r.violations[.errorOnce] != nil)
    }

    /// `cancel` and then `wait` in a handler: no ask ends a handler, so two
    /// that wait for each other's end never do.
    @Test func handlersThatWaitCanWaitForEachOther() {
        #expect(check("handlers wait for each other", .handlersWaitForEachOther).violations[.noDeadlock] != nil)
    }

    /// Only `wait` finds a task that died of a VM error.
    @Test func aDeadTaskNobodyWaitsForIsNotSeen() {
        #expect(check("a dead task, no wait", .independentDiesUnseen).violations[.errorOnce] != nil)
    }
}
