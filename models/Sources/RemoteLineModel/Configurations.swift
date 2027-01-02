// What the model of the line runs (docs/models/remote-line.md): calls, the
// connections that bring them, and who ends, cancels or asks what. Each rule
// of the protocol is a switch, on by default and off in a negative test.

/// What a call's method does, in order; then it ends.
public enum Op: Hashable, Sendable {
    /// Waits for an answer, beside which the calls in `needs` may come in.
    /// The answer is there once the calls in `until` are over (none: it may
    /// come at any time).
    case wait(needs: [Int], until: [Int])
    /// Answers with a promise, which is settled once these calls are over:
    /// the line is given up first. The last of a program: what stood after it
    /// would be run as if it were inside the object.
    case promise(until: [Int])
    /// Answers with a promise that nobody settles: only an ask ends it, and it
    /// has given the line up.
    case promiseNobodySettles
    /// Waits for what only an ask ends, and has the line.
    case stand
    /// Dies of a VM error where it stands.
    case die
    /// Signals an error: the call's answer is that.
    case fail
    /// `close` of a connection.
    case close(Int)
}

public struct CallSpec: Hashable, Sendable {
    public var connection: Int
    public var object: Int
    /// Sent to what this call answers, which is `object`.
    public var answerOf: Int?
    public var program: [Op]
    public init(_ connection: Int, _ object: Int, answerOf: Int? = nil, _ program: [Op] = []) {
        self.connection = connection
        self.object = object
        self.answerOf = answerOf
        self.program = program
    }
}

/// What a connection's reader takes.
public enum Message: Hashable, Sendable {
    case call(Int), cancel(Int)
    /// A call that the other side sends when it has the answer of another.
    case callAfterAnswer(Int, of: Int)
    /// A call that is sent for another, so not before that one has begun; never
    /// when it does not begin.
    case callSentFor(Int, Int)
}

public enum Outside: Hashable, Sendable {
    case close(Int)
    /// Terminates the reader of a connection, or another of these.
    case askReader(Int), askOutside(Int)
    /// Ends a call's Process where it stands, its exit blocks with it: the
    /// bound of `Process>>terminate`, or a VM error there.
    case kill(Int)
}

/// The windows of the brief, "Whether the line wants a model": the states
/// that are counted to show that a configuration reaches one.
public enum Window: Hashable, Sendable {
    case aTurnIsGivenAndItsConnectionEnds, whoGaveTheTurnIsAsked
    case foundAsItsLastCallLeaves
    case theNeededCallIsThereFirst
    /// An answer has come, and a call that it, or the innermost, needs is
    /// arriving.
    case aNeededCallEntersAsOneGoesBack
    case aTurnIsGivenAndItsCallIsCancelled
    case itsConnectionEndsWhileItIsInside
    /// Not the brief's: an ask has come as its call takes its place back.
    case askedAsItStepsBack
    /// Nor this: a call waits for an answer, and a later one of its connection
    /// has begun at the object that the answer will be.
    case aCallToAnAnswerIsPassed
}

public struct Configuration: Sendable {
    public var calls: [CallSpec]
    /// By connection; the last may be home, whose messages are the local
    /// loop's. That changes one thing, with `enteringLooksAtTheEnd` off.
    public var messages: [[Message]]
    public var outside: [Outside] = []
    public var hasHome = false
    /// Calls that are not over at the end, by the program's own doing: each
    /// must have begun and be at its `stand`.
    public var mayStand: Set<Int> = []
    public var window: Window?
    /// What a call's waits know of what they need, where that is less: what
    /// the numbers of a call tell as it arrives. Empty means all they need.
    /// That is what part 3 is to build. The kernel since decision 174 tells it
    /// within one connection (or all at home) when the awaited promise leads to
    /// the needed call; over two connections it tells nothing. A needed call
    /// that the awaited promise does not lead to is left out, whoever sent it.
    public var numbersOf: [Int: [Int]] = [:]

    // The turn.
    /// Who leaves the line, or steps aside, gives the turn in the same step.
    public var leavingGivesTheTurn = true
    /// Who gives a turn starts the call, whichever connection's it is (off:
    /// the reader of that connection does).
    public var theGiverStarts = true
    /// It starts it in the group of its own connection, and looks there
    /// whether it has ended (off: at the giver's).
    public var startsAtItsOwnConnection = true
    /// It is not stopped by the end of another connection (off: by the
    /// giver's as well).
    public var onlyItsOwnEndStopsAStart = true
    /// A call is started when every lock has been given back.
    public var startsAfterTheLocks = true
    /// A turn given to a call whose connection has ended goes on (off:
    /// today's `start:`, which returns; for one that is not to run `over:`
    /// does better today).
    public var aTurnAtAnEndedConnectionGoesOn = true
    /// Once the task is written down, the mark of a cancel is read again.
    public var startLooksAgain = true
    /// And a cancel found there has somebody wait for a task that is dead
    /// (off: today's `start:`).
    public var startSeesTheDead = true

    /// Who starts a call looks first, with no lock, whether its connection has
    /// ended or it was cancelled (off: only whether it is an error already).
    public var startLooksBeforeItSpawns = true

    // What no ask cuts.
    public var stepAsideIsWhole = true
    public var stepBackIsWhole = true
    public var leaveLineIsWhole = true
    /// The reader takes each message whole (off: today's `arrive:` and
    /// `cancel:`).
    public var takingIsWhole = true
    public var shutIsWhole = true

    // The locks.
    /// A call enters its line with its connection's lock held.
    public var entersUnderTheLock = true
    /// Inside a line's lock no other lock is asked for.
    public var theLinesLockIsTheLast = true
    /// The table's lock and a line's are never held together.
    public var tableAndLineAreApart = true
    /// A call that is over leaves with its connection's lock held.
    public var leavesUnderItsConnectionsLock = true
    /// To step aside and back takes the connection's lock too.
    public var stepsHoldTheConnection = true

    // The table.
    /// Who finds a line is counted in the same step (off: as it enters).
    public var findingCounts = true
    /// The count drops a line (off: who leaves one that is idle).
    public var theCountDropsTheLine = true

    // Who comes in.
    public var waitedForComesIn = true
    public var onlyTheWaitedForComesIn = true
    /// What the innermost of those aside needs (off: what any of them does).
    public var onlyTheInnermostLetsIn = true
    /// Of those it needs the first (off: the last).
    public var theFirstNeededComesFirst = true
    /// What a call waits for is written in the step in which it steps aside.
    public var saysWhatItWaitsForInTheStep = true
    /// A call that the innermost waits for comes in though one further out
    /// wants its place back (off: `admit:` until decision 173).
    public var comesInBesideOneThatReturns = true
    /// Who comes to a line where somebody waits stands behind them.
    public var newcomersStandBehind = true

    // A cancel, and the end of a connection.
    /// Who ends a waiting call takes it out of the line in one step (off: it
    /// sees it there, and it leaves later, as today).
    public var takesOutAndDoesNotLook = true
    /// A cancel marks the call before it looks for it in the line.
    public var marksBeforeItLooks = true
    /// The answer leaves, and the call ends, for the first who says so.
    public var settlesOnce = true
    public var theEndTakesOutWhoWaits = true
    /// Its own only, of a line that others use too.
    public var anEndTakesItsOwnOnly = true
    /// A call that has begun leaves when its task has ended, and not with its
    /// connection.
    public var leavesWhenItsTaskHasEnded = true
    /// Who ends a connection has somebody wait for its tasks, which finds
    /// those that are dead.
    public var theEndSeesTheDead = true
    /// A message that is taken looks inside the lock whether its connection
    /// has ended.
    public var enteringLooksAtTheEnd = true
    /// And so does a call that is over, for those that waited for its answer.
    public var settlingLooksAtTheEnd = true
    /// Calls sent to one answer enter in the order they arrived (off: the last
    /// first).
    public var callsToAnAnswerKeepTheirOrder = true
    /// A call that did not come to its end is an error for them, whatever
    /// ended it (off: only one that somebody has marked so).
    public var anUnfinishedCallIsAnError = true
    /// They do not enter when the answer is an error.
    public var anErrorEndsWhatWasSentToIt = true
    /// A waiting call that is marked cancelled is its cancel's to take out
    /// (off: the end of its connection takes it too).
    public var anEndLeavesTheCancelled = true
    /// A call that is over leaves also when nobody waits behind it.
    public var whoIsOverAlwaysLeaves = true

    /// For one test: a reader takes an ask only inside a cancel.
    public var asksOnlyInACancel = false

    /// Not claimed: a call asked to stop in its wait runs its exit blocks
    /// with nobody beside it.
    public var exitBlocksAlone = false
    /// Not claimed either.
    public var noneBeginsAfterTheEnd = false

    public init(_ calls: [CallSpec], _ messages: [[Message]]) {
        self.calls = calls
        self.messages = messages
    }

    /// The same with each call that a wait or a promise needs sent for the
    /// innermost of those that need it. `.call` lets it arrive at any time,
    /// which is more than the kernel makes: what holds then holds here, and a
    /// rule is also shown broken here. "Once it has begun" is still a little
    /// more than the kernel's "once it has asked".
    public var asSent: Configuration {
        with {
            for (b, call) in calls.enumerated() where call.answerOf == nil {
                let whom = calls.indices.last { a in
                    a != b && calls[a].program.contains {
                        switch $0 {
                        case .wait(let needs, _): needs.contains(b)
                        case .promise(let until): until.contains(b)
                        default: false
                        }
                    }
                }
                guard let whom else { continue }
                for x in $0.messages.indices { $0.messages[x] = $0.messages[x].map { $0 == .call(b) ? .callSentFor(b, whom) : $0 } }
            }
        }
    }

    func connectionName(_ x: Int) -> String { hasHome && x == messages.count - 1 ? "home" : "connection \(x)" }

    func with(_ change: (inout Configuration) -> Void) -> Configuration {
        var c = self
        change(&c)
        return c
    }
}

extension Configuration {
    /// Two connections, a call each to one object. The last to leave drops
    /// the line as the other finds it.
    public static let twoClients = Configuration(
        [CallSpec(0, 0), CallSpec(1, 0)], [[.call(0)], [.call(1)]]).with { $0.window = .foundAsItsLastCallLeaves }

    /// Two connections and home, and one sends twice.
    public static let threeClients = Configuration(
        [CallSpec(0, 0), CallSpec(1, 0), CallSpec(2, 0), CallSpec(0, 0)],
        [[.call(0), .call(3)], [.call(1)], [.call(2)]]).with { $0.hasHome = true }

    /// Each connection calls both objects, in opposite orders.
    public static let twoObjects = Configuration(
        [CallSpec(0, 0), CallSpec(0, 1), CallSpec(1, 1), CallSpec(1, 0)], [[.call(0), .call(1)], [.call(2), .call(3)]])

    /// A connection ends while its calls are in a line with another's.
    public static let theNextsConnectionEnds = Configuration(
        [CallSpec(0, 0), CallSpec(1, 0), CallSpec(0, 0)], [[.call(0), .call(2)], [.call(1)]]).with {
            $0.outside = [.close(1)]
            $0.window = .aTurnIsGivenAndItsConnectionEnds
        }

    /// A call is cancelled while the line is given on.
    public static let theNextIsCancelled = Configuration(
        [CallSpec(0, 0), CallSpec(1, 0), CallSpec(0, 0)], [[.call(0), .call(2)], [.call(1), .cancel(1)]]).with {
            $0.window = .aTurnIsGivenAndItsCallIsCancelled
        }
    /// The same, and the cancelled one would wait for what only an ask ends.
    public static let theNextStandsAndIsCancelled = theNextIsCancelled.with { $0.calls[1].program = [.stand] }

    /// The reader that cancels a waiting call is itself asked to end. The
    /// third call is another connection's, which needs the turn.
    public static let aReaderIsAsked = Configuration(
        [CallSpec(0, 0), CallSpec(1, 0), CallSpec(0, 0)], [[.call(0), .call(2)], [.call(1), .cancel(1)]]).with {
            $0.outside = [.askReader(1)]
            $0.window = .whoGaveTheTurnIsAsked
        }

    /// A call gives the turn on as it begins to wait, and is cancelled.
    public static let whoStepsAsideIsCancelled = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1], until: [1])]), CallSpec(1, 0), CallSpec(2, 0)],
        [[.call(0), .cancel(0)], [.call(1)], [.call(2)]]).with { $0.window = .whoGaveTheTurnIsAsked }

    /// A call answers with a promise, which gives the turn on, and is
    /// cancelled.
    public static let whoAnswersWithAPromiseIsCancelled = Configuration(
        [CallSpec(0, 0, [.promise(until: [1])]), CallSpec(1, 0)], [[.call(0), .cancel(0)], [.call(1)]]).with {
            $0.window = .whoGaveTheTurnIsAsked
        }

    /// A call has given the line up for a promise that nobody settles, and is
    /// cancelled.
    public static let aPromiseThatStandsIsCancelled = Configuration(
        [CallSpec(0, 0, [.promiseNobodySettles]), CallSpec(1, 0)], [[.call(0), .cancel(0)], [.call(1)]])

    /// Or its connection ends.
    public static let itEndsWithAPromiseThatStands = Configuration(
        [CallSpec(0, 0, [.promiseNobodySettles]), CallSpec(1, 0)], [[.call(0)], [.call(1)]]).with { $0.outside = [.close(0)] }

    /// A method sends to its own object and waits: what it waits for is the call
    /// itself that arrives. At home.
    public static let itsOwnSend = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1], until: [1])]), CallSpec(0, 0)], [[.call(0), .callSentFor(1, 0)]]).with { $0.hasHome = true }

    /// It sends one to the answer of a call to its own object, and waits for
    /// that one. A stranger's call is there.
    public static let itsOwnSendToAnAnswer = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2], until: [2])]), CallSpec(0, 0), CallSpec(0, 1, answerOf: 1), CallSpec(1, 0)],
        [[.call(0), .callSentFor(1, 0), .callSentFor(2, 0)], [.call(3)]])

    /// Called back by another connection, beside a stranger's call at home.
    public static let calledBack = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1], until: [1])]), CallSpec(1, 0), CallSpec(2, 0)],
        [[.call(0)], [.call(1)], [.call(2)]]).with { $0.hasHome = true; $0.window = .theNeededCallIsThereFirst }

    /// Called back by its own connection, with a call of that one before it.
    public static let calledBackPastItsOwn = Configuration(
        [CallSpec(0, 0, [.wait(needs: [2], until: [2])]), CallSpec(0, 0), CallSpec(0, 0)], [[.call(0), .call(1), .call(2)]])

    /// The call let in waits too, and is called back; the first one's answer
    /// does not wait for it. (Three calls of one connection reach this too.)
    /// What the second needs the first needs too: need is transitive.
    public static let theOuterReturnsFirst = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2], until: [])]), CallSpec(1, 0, [.wait(needs: [2], until: [2])]), CallSpec(0, 0)],
        [[.call(0), .call(2)], [.call(1)]]).with { $0.window = .aNeededCallEntersAsOneGoesBack }

    /// The same, and the outer one is cancelled.
    public static let theOuterIsCancelledAsItReturns = theOuterReturnsFirst.with { $0.messages[0].append(.cancel(0)) }

    /// The same, and the connection of the outer one ends.
    public static let theOutersConnectionEnds = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2], until: [])]), CallSpec(1, 0, [.wait(needs: [2], until: [2])]), CallSpec(1, 0)],
        [[.call(0)], [.call(1), .call(2)]]).with { $0.outside = [.close(0)] }

    /// Or the middle one is cancelled, and leaves with the innermost inside.
    public static let theMiddleOneIsCancelled = theOuterReturnsFirst.with { $0.messages[1].append(.cancel(1)) }

    /// Or its connection ends. The first one's answer waits for it.
    public static let theMiddleOnesConnectionEnds = theOuterReturnsFirst.with {
        $0.calls[0].program = [.wait(needs: [1, 2], until: [1])]
        $0.outside = [.close(1)]
        $0.window = nil
    }

    /// Or it dies, its own answer there before the innermost is over.
    public static let theMiddleOneDies = theMiddleOneIsCancelled.with {
        $0.calls[0].program = [.wait(needs: [1, 2], until: [1])]
        $0.calls[1].program = [.wait(needs: [2], until: []), .die]
        $0.window = nil
    }

    /// Or it does not wait, and answers with a promise.
    public static let theMiddleOneAnswersWithAPromise = theOuterReturnsFirst.with {
        $0.calls[0].program = [.wait(needs: [1, 2], until: [1])]
        $0.calls[1].program = [.promise(until: [2])]
        $0.window = nil
    }

    /// A wait needs three calls at once, one of another connection.
    public static let aWaitNeedsThree = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2, 3], until: [1, 2, 3])]), CallSpec(0, 0), CallSpec(0, 0), CallSpec(1, 0)],
        [[.call(0), .call(1), .call(2)], [.call(3)]])

    /// Three stand aside, each let in by the one before.
    public static let threeAside = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2, 3], until: [])]), CallSpec(1, 0, [.wait(needs: [2, 3], until: [])]),
         CallSpec(0, 0, [.wait(needs: [3], until: [])]), CallSpec(1, 0)],
        [[.call(0), .call(2)], [.call(1), .call(3)]])

    /// A wait needs a call that was sent to an answer.
    public static let calledBackThroughAnAnswer = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2], until: [2])]), CallSpec(1, 1), CallSpec(1, 0, answerOf: 1), CallSpec(0, 0)],
        [[.call(0), .call(3)], [.call(1), .call(2)]])

    /// Or it has ended, and what it sent is still waited for, in the same wait:
    /// whoever the first one asked has the middle one's answer, which holds the
    /// promise of that, and waits for it. (A method that takes the promise out
    /// of an answer and waits itself is another program: that wait does not step
    /// aside today.)
    public static let theMiddleOneHasEnded = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2], until: [1, 2])]), CallSpec(1, 0), CallSpec(0, 0)],
        [[.call(0), .callSentFor(2, 1)], [.call(1)]])

    /// Not in `all`: a call waits for one that was sent for it to the answer of
    /// another, and that other one stands behind it in the same line. The
    /// awaited promise does not lead to it: somebody else sent it, or its own
    /// promise came in an answer. So the line cannot tell, and claim 2 does not
    /// hold.
    public static let whoMakesTheAnswerStandsBehind = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2], until: [2])]), CallSpec(0, 0), CallSpec(0, 1, answerOf: 1)],
        [[.call(0), .call(1), .callSentFor(2, 0)]]).with { $0.numbersOf = [0: [2]] }

    /// The outer call needs two calls. The first waits, for nobody here, and
    /// then the second comes: the innermost does not need it.
    public static let onlyTheOuterNeedsIt = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2], until: [])]), CallSpec(1, 0, [.wait(needs: [], until: [])]), CallSpec(0, 0)],
        [[.call(0), .call(2)], [.call(1)]]).with { $0.window = .aNeededCallEntersAsOneGoesBack }

    /// The connection of the call that was let in ends; a stranger is there.
    public static let theConnectionOfWhoWasLetInEnds = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1], until: [1])]), CallSpec(1, 0), CallSpec(2, 0)],
        [[.call(0)], [.call(1)], [.call(2)]]).with { $0.outside = [.close(1)] }

    /// Or that call is cancelled.
    public static let whoWasLetInIsCancelled = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1], until: [1])]), CallSpec(1, 0), CallSpec(2, 0)],
        [[.call(0)], [.call(1), .cancel(1)], [.call(2)]])

    /// A call asks the other object, whose method calls the first one back;
    /// each object has a stranger's call too, or one of the same connection.
    public static let calledBackThroughTheOther = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1, 2], until: [1])]), CallSpec(1, 1, [.wait(needs: [2], until: [2])]), CallSpec(1, 0), CallSpec(0, 1)],
        [[.call(0), .call(3)], [.call(1), .call(2)]])

    /// Two waits, and a call for each.
    public static let asksTwice = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1], until: [1]), .wait(needs: [2], until: [2])]), CallSpec(1, 0), CallSpec(1, 0), CallSpec(0, 0)],
        [[.call(0), .call(3)], [.call(2), .call(1)]])

    /// A call to an answer that is not known, one sent when it is, and one of
    /// another connection, all to one object.
    public static let anAnswerKnownLate = Configuration(
        [CallSpec(0, 0), CallSpec(0, 1, answerOf: 0), CallSpec(0, 1), CallSpec(1, 1)],
        [[.call(0), .call(1), .callAfterAnswer(2, of: 0)], [.call(3)]])

    /// A call is cancelled as it waits in the line, and another was sent to its
    /// answer.
    public static let anAnswerCancelledInTheLine = Configuration(
        [CallSpec(0, 0), CallSpec(1, 0), CallSpec(1, 1, answerOf: 1)], [[.call(0)], [.call(1), .call(2), .cancel(1)]])

    /// Two calls to one answer.
    public static let twoToAnAnswer = Configuration(
        [CallSpec(0, 0), CallSpec(0, 1, answerOf: 0), CallSpec(0, 1, answerOf: 0), CallSpec(1, 1)],
        [[.call(0), .call(1), .call(2)], [.call(3)]])

    /// A call to an answer, and one sent straight to the same object before
    /// the answer is known: that one may begin first.
    public static let anAnswerAndOneBeside = Configuration(
        [CallSpec(0, 0), CallSpec(0, 1, answerOf: 0), CallSpec(0, 1)], [[.call(0), .call(1), .call(2)]]).with {
            $0.window = .aCallToAnAnswerIsPassed
        }

    /// A call to an answer whose call is cancelled.
    public static let anAnswerThatIsCancelled = Configuration(
        [CallSpec(0, 0), CallSpec(0, 1, answerOf: 0), CallSpec(1, 1)], [[.call(0), .call(1), .cancel(0)], [.call(2)]])

    /// The same with a call that fails by itself, before the other arrives or
    /// after.
    public static let anAnswerThatIsAnError = Configuration(
        [CallSpec(0, 0, [.fail]), CallSpec(0, 1, answerOf: 0), CallSpec(1, 1)], [[.call(0), .call(1)], [.call(2)]])

    /// Or whose call's Process dies.
    public static let anAnswerWhoseCallDies = Configuration(
        [CallSpec(0, 0, [.die]), CallSpec(0, 1, answerOf: 0), CallSpec(1, 1)], [[.call(0), .call(1), .cancel(0)], [.call(2)]])

    /// A call to an answer is itself cancelled, known or not.
    public static let aCallToAnAnswerIsCancelled = Configuration(
        [CallSpec(0, 0), CallSpec(0, 1, answerOf: 0), CallSpec(1, 1)], [[.call(0), .call(1), .cancel(1)], [.call(2)]])

    /// As `anAnswerKnownLate`, and the connection ends. The object's other
    /// call stands.
    public static let anAnswerKnownAfterTheEnd = Configuration(
        [CallSpec(0, 0), CallSpec(0, 1, answerOf: 0), CallSpec(1, 1, [.stand])], [[.call(0), .call(1)], [.call(2)]]).with {
            $0.outside = [.close(0)]
            $0.mayStand = [2]
        }

    /// A connection ends with a call at the object and another's behind it.
    public static let itsConnectionEndsWhileItRuns = Configuration(
        [CallSpec(0, 0, [.stand]), CallSpec(1, 0), CallSpec(0, 0)], [[.call(0), .call(2)], [.call(1)]]).with {
            $0.outside = [.close(0)]
            $0.window = .itsConnectionEndsWhileItIsInside
        }

    /// It ends with a call that stands aside, and the call that one let in is
    /// another connection's.
    public static let itsConnectionEndsWhileItWaits = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1], until: [1])]), CallSpec(1, 0), CallSpec(2, 0)],
        [[.call(0)], [.call(1)], [.call(2)]]).with {
            $0.outside = [.close(0)]
            $0.window = .itsConnectionEndsWhileItIsInside
        }

    /// The same with a stranger and nobody let in: the call only waits.
    public static let itEndsWhileItWaitsForNobodyHere = Configuration(
        [CallSpec(0, 0, [.wait(needs: [], until: [])]), CallSpec(1, 0)], [[.call(0)], [.call(1)]]).with {
            $0.outside = [.close(0)]
            $0.window = .itsConnectionEndsWhileItIsInside
        }

    /// A connection ends with a call behind another's that stands.
    public static let itEndsBehindOneThatStands = Configuration(
        [CallSpec(0, 0, [.stand]), CallSpec(1, 0)], [[.call(0)], [.call(1)]]).with {
            $0.outside = [.close(1)]
            $0.mayStand = [0]
        }

    /// The same, and what ends is home.
    public static let homeEndsBehindOneThatStands = itEndsBehindOneThatStands.with { $0.hasHome = true }

    /// A reader is asked with a call in hand that another waits for.
    public static let aReaderLosesACall = Configuration(
        [CallSpec(0, 0, [.wait(needs: [1], until: [1])]), CallSpec(1, 0)], [[.call(0)], [.call(1)]]).with { $0.outside = [.askReader(1)] }

    /// A served call closes its own connection.
    public static let aCallClosesItsConnection = Configuration(
        [CallSpec(0, 0, [.close(0)]), CallSpec(0, 0), CallSpec(1, 0)], [[.call(0), .call(1)], [.call(2)]])

    /// Who closes a connection is asked to end.
    public static let whoClosesIsAsked = Configuration(
        [CallSpec(0, 0, [.stand]), CallSpec(0, 0), CallSpec(1, 0)], [[.call(0), .call(1)], [.call(2)]]).with {
            $0.outside = [.close(0), .askOutside(0), .close(0)]
        }

    /// Two connections end, with a call each at one object.
    public static let bothEnd = Configuration([CallSpec(0, 0), CallSpec(1, 0)], [[.call(0)], [.call(1)]]).with {
        $0.outside = [.close(0), .close(1)]
    }

    /// Two end it at once, and a call is cancelled.
    public static let cancelledAsItEnds = Configuration(
        [CallSpec(0, 0), CallSpec(1, 0), CallSpec(0, 0)], [[.call(0), .call(2)], [.call(1), .cancel(1)]]).with {
            $0.outside = [.close(1), .close(1)]
        }

    /// A call's Process dies, and the call is cancelled, as its limit does.
    public static let dies = Configuration(
        [CallSpec(0, 0, [.die]), CallSpec(1, 0)], [[.call(0), .cancel(0)], [.call(1)]])

    /// A call's Process dies, and its connection ends.
    public static let diesAndItsConnectionEnds = Configuration(
        [CallSpec(0, 0, [.die]), CallSpec(1, 0)], [[.call(0)], [.call(1)]]).with { $0.outside = [.close(0)] }

    /// Not in `all`: a call's Process is ended where it stands, which can be
    /// as it gives the turn on. The call is cancelled too.
    public static let killedWhereItStands = Configuration(
        [CallSpec(0, 0), CallSpec(1, 0)], [[.call(0), .cancel(0)], [.call(1)]]).with { $0.outside = [.kill(0)] }

    public static let all: [(String, Configuration)] = [
        ("twoClients", .twoClients), ("threeClients", .threeClients), ("twoObjects", .twoObjects),
        ("theNextsConnectionEnds", .theNextsConnectionEnds), ("theNextIsCancelled", .theNextIsCancelled),
        ("theNextStandsAndIsCancelled", .theNextStandsAndIsCancelled), ("aReaderIsAsked", .aReaderIsAsked),
        ("whoStepsAsideIsCancelled", .whoStepsAsideIsCancelled),
        ("whoAnswersWithAPromiseIsCancelled", .whoAnswersWithAPromiseIsCancelled),
        ("calledBack", .calledBack), ("calledBackPastItsOwn", .calledBackPastItsOwn),
        ("theOuterReturnsFirst", .theOuterReturnsFirst), ("asksTwice", .asksTwice),
        ("anAnswerKnownLate", .anAnswerKnownLate), ("anAnswerKnownAfterTheEnd", .anAnswerKnownAfterTheEnd),
        ("itsConnectionEndsWhileItRuns", .itsConnectionEndsWhileItRuns),
        ("itsConnectionEndsWhileItWaits", .itsConnectionEndsWhileItWaits),
        ("itEndsWhileItWaitsForNobodyHere", .itEndsWhileItWaitsForNobodyHere),
        ("itEndsBehindOneThatStands", .itEndsBehindOneThatStands), ("aCallClosesItsConnection", .aCallClosesItsConnection),
        ("whoClosesIsAsked", .whoClosesIsAsked), ("cancelledAsItEnds", .cancelledAsItEnds),
        ("theOuterIsCancelledAsItReturns", .theOuterIsCancelledAsItReturns),
        ("theOutersConnectionEnds", .theOutersConnectionEnds), ("onlyTheOuterNeedsIt", .onlyTheOuterNeedsIt),
        ("theConnectionOfWhoWasLetInEnds", .theConnectionOfWhoWasLetInEnds),
        ("whoWasLetInIsCancelled", .whoWasLetInIsCancelled), ("calledBackThroughTheOther", .calledBackThroughTheOther),
        ("anAnswerThatIsCancelled", .anAnswerThatIsCancelled), ("anAnswerThatIsAnError", .anAnswerThatIsAnError),
        ("anAnswerWhoseCallDies", .anAnswerWhoseCallDies),
        ("aCallToAnAnswerIsCancelled", .aCallToAnAnswerIsCancelled),
        ("theMiddleOneIsCancelled", .theMiddleOneIsCancelled), ("theMiddleOnesConnectionEnds", .theMiddleOnesConnectionEnds),
        ("theMiddleOneDies", .theMiddleOneDies), ("theMiddleOneAnswersWithAPromise", .theMiddleOneAnswersWithAPromise),
        ("anAnswerAndOneBeside", .anAnswerAndOneBeside), ("homeEndsBehindOneThatStands", .homeEndsBehindOneThatStands),
        ("aReaderLosesACall", .aReaderLosesACall), ("aWaitNeedsThree", .aWaitNeedsThree), ("threeAside", .threeAside),
        ("calledBackThroughAnAnswer", .calledBackThroughAnAnswer), ("twoToAnAnswer", .twoToAnAnswer), ("bothEnd", .bothEnd),
        ("anAnswerCancelledInTheLine", .anAnswerCancelledInTheLine),
        ("aPromiseThatStandsIsCancelled", .aPromiseThatStandsIsCancelled),
        ("itEndsWithAPromiseThatStands", .itEndsWithAPromiseThatStands), ("theMiddleOneHasEnded", .theMiddleOneHasEnded),
        ("itsOwnSend", .itsOwnSend), ("itsOwnSendToAnAnswer", .itsOwnSendToAnAnswer),
        ("dies", .dies), ("diesAndItsConnectionEnds", .diesAndItsConnectionEnds),
    ]
}
