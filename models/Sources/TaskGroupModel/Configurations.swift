// The configurations of the task group's model (docs/models/task-group.md).
// Process 0 is the one in `run:`, or the one that made the independent
// group; a Process of group -1 after the tasks is somebody outside.

extension Configuration {
    /// A task spawns another while the Process in `run:` is terminated.
    public static let spawnAgainstCancel = Configuration(
        programs: [[.run(0), .spawn(1), .endRun], [.spawn(2)], [.waitForever], [.terminate(0)]],
        groupOf: [-1, 0, 0, -1])

    /// Two failures, a task that only an ask ends, and a terminate of the
    /// Process in `run:`.
    public static let failuresAgainstCancel = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .spawn(3), .endRun], [.fail], [.fail], [.waitForever], [.terminate(0)]],
        groupOf: [-1, 0, 0, 0, -1])

    /// A failure beside a task that only an ask ends, which may have had
    /// no turn yet.
    public static let failure = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.fail], [.waitForever]],
        groupOf: [-1, 0, 0])

    /// A task in C, one that fails, and a terminate of `run:`'s Process.
    public static let inC = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.callC, .waitForever], [.fail], [.terminate(0)]],
        groupOf: [-1, 0, 0, -1])

    /// Somebody outside who holds the group spawns a task that fails.
    public static let handedOver = Configuration(
        programs: [[.run(0), .spawn(1), .endRun], [], [.fail], [.spawn(2)]],
        groupOf: [-1, 0, 0, -1])

    /// A task's own `run:`, whose task fails, beside a failure outside.
    public static let nested = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.run(1), .spawn(3), .spawn(4), .endRun], [.fail], [.fail], [.waitForever]],
        groupOf: [-1, 0, 0, 1, 1], kinds: [.run, .run])

    /// The same with one inner task, and `run:`'s Process terminated.
    public static let nestedCancelled = Configuration(
        programs: [[.run(0), .spawn(1), .endRun], [.run(1), .spawn(2), .endRun], [.waitForever], [.terminate(0)]],
        groupOf: [-1, 0, 1, -1], kinds: [.run, .run])

    /// An inner task cancels the outer group, which it was handed.
    public static let innerCancelsOuter = Configuration(
        programs: [[.run(0), .spawn(1), .endRun], [.run(1), .spawn(2), .endRun], [.cancel(0)]],
        groupOf: [-1, 0, 1], kinds: [.run, .run])

    /// The block of `run:` waits for the value of one task; another fails.
    public static let blockAsksValues = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .value(1), .value(2), .endRun], [.waitForever], [.fail]],
        groupOf: [-1, 0, 0])

    /// The block of `run:` asks the value of the task that fails.
    public static let blockAsksTheFailed = Configuration(
        programs: [[.run(0), .spawn(1), .value(1), .endRun], [.fail]],
        groupOf: [-1, 0])

    /// The block of `run:` waits for a signal that a stopped task owed it.
    public static let blockWaitsForASignal = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .awaitSignal, .endRun], [.fail], [.signal]],
        groupOf: [-1, 0, 0])

    /// The block of `run:` fails, and so does a task.
    public static let blockFails = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .fail, .endRun], [.fail], [.waitForever]],
        groupOf: [-1, 0, 0])

    /// A task whose exit block waits for the end of the task after it.
    public static var cleanupWaits: Configuration {
        var c = Configuration(
            programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.waitForever], [.waitForever], [.terminate(0)]],
            groupOf: [-1, 0, 0, -1])
        c.cleanupWaitsFor = [1: 2]
        return c
    }

    /// A task dies of a VM error behind one that only an ask ends.
    public static let dies = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.waitForever], [.die]],
        groupOf: [-1, 0, 0])

    /// The block asks the value of the one that dies.
    public static let blockAsksTheDead = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .value(1), .endRun], [.die], [.waitForever]],
        groupOf: [-1, 0, 0])

    /// Two tasks fail and the block asks the value of one: its error may be
    /// the second, which its task reports.
    public static let blockAsksOneOfTwoFailed = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .value(2), .endRun], [.fail], [.fail]],
        groupOf: [-1, 0, 0])

    /// Somebody cancels the promise of the task that fails. When the cancel
    /// came first, nothing failed, and they end `run:`'s Process.
    public static let failedIsCancelled = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.fail], [.waitForever], [.cancelTask(1), .value(1), .terminate(0)]],
        groupOf: [-1, 0, 0, -1])

    /// An independent group: a failure is reported, and `cancel` ends a
    /// task that waits and one in C; then `wait`.
    public static let independent = Configuration(
        programs: [[.spawn(1), .spawn(2), .spawn(3), .cancel(0), .wait(0)], [.fail], [.waitForever], [.callC, .waitForever]],
        groupOf: [-1, 0, 0, 0], kinds: [.independent])

    /// The Process that cancels is terminated from outside once its cancel
    /// has begun (before it, nobody would cancel the group).
    public static let cancellerTerminated = Configuration(
        programs: [[.spawn(1), .spawn(2), .cancel(0), .wait(0)], [.waitForever], [.waitForever], [.awaitCancelling(0), .terminate(0)]],
        groupOf: [-1, 0, 0, -1], kinds: [.independent])

    /// Two tasks fail in an independent group whose handler cancels it.
    public static var handlerCancels: Configuration {
        var c = Configuration(
            programs: [[.spawn(1), .spawn(2), .spawn(3)], [.fail], [.fail], [.waitForever]],
            groupOf: [-1, 0, 0, 0], kinds: [.independent])
        c.handlerCancels = [0: 0]
        return c
    }

    /// One task fails and its handler cancels the group.
    public static var oneHandlerCancels: Configuration {
        var c = Configuration(
            programs: [[.spawn(1), .spawn(2), .spawn(3)], [.fail], [.waitForever], [.callC, .waitForever]],
            groupOf: [-1, 0, 0, 0], kinds: [.independent])
        c.handlerCancels = [0: 0]
        return c
    }

    /// The Process that made the group sends `cancel` and then `wait` while
    /// a handler runs, which cancels the group too.
    public static var handlerAgainstCancel: Configuration {
        var c = Configuration(
            programs: [[.spawn(1), .spawn(2), .spawn(3), .cancel(0), .wait(0)], [.fail], [.fail], [.waitForever]],
            groupOf: [-1, 0, 0, 0], kinds: [.independent])
        c.handlerCancels = [0: 0]
        return c
    }

    /// A task of a `run:` makes an independent group, whose handler cancels
    /// it, while `run:`'s Process is terminated.
    public static var handlerUnderRun: Configuration {
        var c = Configuration(
            programs: [[.run(0), .spawn(1), .endRun], [.spawn(2), .spawn(3), .waitForever], [.fail], [.waitForever], [.terminate(0)]],
            groupOf: [-1, 0, 1, 1, -1], kinds: [.run, .independent])
        c.handlerCancels = [1: 1]
        return c
    }

    /// A task of a `run:` makes an independent group, whose handler cancels
    /// the outer group; `run:`'s Process is terminated.
    public static var handlerCancelsOuter: Configuration {
        var c = Configuration(
            programs: [[.run(0), .spawn(1), .endRun], [.spawn(2), .waitForever], [.fail], [.terminate(0)]],
            groupOf: [-1, 0, 1, -1], kinds: [.run, .independent])
        c.handlerCancels = [1: 0]
        return c
    }

    /// The same, and the task that made the inner group has an exit block:
    /// `ensure: [inner cancel. inner wait]`.
    public static var handlerCancelsOuterThatWaits: Configuration {
        var c = handlerCancelsOuter
        c.exitCancels = [1: 1]
        return c
    }

    /// Two independent groups, each with a handler that cancels the other.
    public static var handlersCancelEachOther: Configuration {
        var c = Configuration(
            programs: [[.spawn(1), .spawn(2)], [.fail], [.fail]],
            groupOf: [-1, 0, 1], kinds: [.independent, .independent])
        c.handlerCancels = [0: 1, 1: 0]
        return c
    }

    /// A handler sends `cancel` and `wait` to another group, which owes it
    /// nothing.
    public static var handlerWaitsForAnother: Configuration {
        var c = Configuration(
            programs: [[.spawn(1), .spawn(2), .spawn(3)], [.fail], [.waitForever], [.callC, .waitForever]],
            groupOf: [-1, 0, 1, 1], kinds: [.independent, .independent])
        c.handlerCancels = [0: 1]
        c.handlersWait = true
        return c
    }

    /// A plain task cancels its own group and then would wait for ever.
    public static let taskCancelsItsOwn = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.cancel(0), .waitForever], [.waitForever]],
        groupOf: [-1, 0, 0])

    /// The same from the block of a `run:` inside the task.
    public static let taskInRunCancelsItsOwn = Configuration(
        programs: [[.run(0), .spawn(1), .endRun], [.run(1), .spawn(2), .cancel(0), .waitForever, .endRun], [.waitForever]],
        groupOf: [-1, 0, 1], kinds: [.run, .run])

    /// A task sends `wait` to its own group.
    public static let taskWaitsForItsOwn = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.wait(0)], [.waitForever]],
        groupOf: [-1, 0, 0])

    /// A task waits for a group that nobody has cancelled; only an ask of
    /// the task ends that wait, and its exit block then cancels the group.
    public static var waiterIsAsked: Configuration {
        var c = Configuration(
            programs: [[.run(0), .spawn(1), .endRun], [.spawn(2), .wait(1)], [.waitForever], [.terminate(0)]],
            groupOf: [-1, 0, 1, -1], kinds: [.run, .independent])
        c.exitCancels = [1: 1]
        return c
    }

    /// A task of an independent group dies of a VM error; `wait` finds it.
    public static let independentDies = Configuration(
        programs: [[.spawn(1), .spawn(2), .cancel(0), .wait(0)], [.die], [.waitForever]],
        groupOf: [-1, 0, 0], kinds: [.independent])

    /// Not in `all`: two handlers that `cancel` and `wait` for each other's
    /// group (docs/models/task-group.md, "Does not hold").
    public static var handlersWaitForEachOther: Configuration {
        var c = handlersCancelEachOther
        c.handlersWait = true
        return c
    }

    /// A handler that waits for the outer group, whose task waits for the
    /// handler's: its `wait` is refused.
    public static var handlerWaitsForOuterThatWaits: Configuration {
        var c = handlerCancelsOuterThatWaits
        c.handlersWait = true
        return c
    }

    /// A task of an inner `run:` waits for the outer group, which is not
    /// its own and holds the task that waits for it.
    public static let innerWaitsForOuter = Configuration(
        programs: [[.run(0), .spawn(1), .endRun], [.run(1), .spawn(2), .endRun], [.wait(0)]],
        groupOf: [-1, 0, 1], kinds: [.run, .run])

    /// The same with a group between the two.
    public static let innermostWaitsForOutermost = Configuration(
        programs: [[.run(0), .spawn(1), .endRun], [.run(1), .spawn(2), .endRun], [.run(2), .spawn(3), .endRun], [.wait(0)]],
        groupOf: [-1, 0, 1, 2], kinds: [.run, .run, .run])

    /// A `run:` in the block of another, by a Process that is no task. A
    /// task of the inner one waits for the outer, where a task dies of a VM
    /// error beside one that only an ask ends.
    public static let runInTheBlock = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .run(1), .spawn(3), .endRun, .endRun], [.die], [.waitForever], [.wait(0)]],
        groupOf: [-1, 0, 0, 1], kinds: [.run, .run])

    /// The same two groups with failures in both, and P0 terminated.
    public static let runInTheBlockTerminated = Configuration(
        programs: [[.run(0), .spawn(1), .run(1), .spawn(2), .endRun, .endRun], [.fail], [.fail], [.terminate(0)]],
        groupOf: [-1, 0, 1, -1], kinds: [.run, .run])

    /// The block of `run:` sends `wait` to its own group, and
    /// a task dies of a VM error beside one that only an ask ends.
    public static let blockWaitsForItsOwn = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .wait(0), .endRun], [.die], [.waitForever]],
        groupOf: [-1, 0, 0])

    /// Somebody outside gives `whenOver:` blocks to a task that only an ask
    /// ends and to one that ends by itself, while the group is cancelled.
    public static let overAgainstCancel = Configuration(
        programs: [[.spawn(1), .spawn(2), .signal, .cancel(0), .wait(0)], [.waitForever], [], [.awaitSignal, .whenOver(1), .whenOver(2)]],
        groupOf: [-1, 0, 0, -1], kinds: [.independent])

    /// The blocks of a task that fails and of one the failure stops, given
    /// in the block of `run:`; its Process is terminated.
    public static let overUnderRun = Configuration(
        programs: [[.run(0), .spawn(1), .whenOver(1), .spawn(2), .whenOver(2), .endRun], [.fail], [.waitForever], [.terminate(0)]],
        groupOf: [-1, 0, 0, -1])

    /// The block of a task that dies of a VM error: who finds it runs it.
    public static let overOfTheDead = Configuration(
        programs: [[.spawn(1), .whenOver(1), .spawn(2), .cancel(0), .wait(0)], [.die], [.waitForever]],
        groupOf: [-1, 0, 0], kinds: [.independent])

    /// A promise with no task: resolved by one, given its block by another,
    /// cancelled with its group by a third, each of which can be asked.
    public static var overOfAPromise: Configuration {
        var c = Configuration(
            programs: [[.promise(0), .signal, .cancel(0), .wait(0)], [.awaitSignal, .settle(0)], [.awaitSignal, .whenPromiseOver(0)], [.awaitCancelling(0), .terminate(0)]],
            groupOf: [-1, -1, -1, -1], kinds: [.independent])
        c.promiseGroups = [0]
        return c
    }

    /// The same two in a `run:`, which waits for the promise; a task fails.
    public static var overOfAPromiseUnderRun: Configuration {
        var c = Configuration(
            programs: [[.run(0), .promise(0), .whenPromiseOver(0), .spawn(1), .spawn(2), .endRun], [.fail], [.settle(0)], [.terminate(0)]],
            groupOf: [-1, 0, 0, -1])
        c.promiseGroups = [0]
        return c
    }

    /// Somebody asks the promise of a task that fails alone, and of one that
    /// dies, before or after.
    public static let askedInAnIndependentGroup = Configuration(
        programs: [[.spawn(1), .spawn(2), .signal, .wait(0)], [.fail], [.die], [.awaitSignal, .whenBroken(1), .whenBroken(2)]],
        groupOf: [-1, 0, 0, -1], kinds: [.independent])

    /// Not in `all`: a task dies of a VM error and nobody sends `wait`.
    public static let independentDiesUnseen = Configuration(
        programs: [[.spawn(1), .cancel(0)], [.die]],
        groupOf: [-1, 0], kinds: [.independent])

    /// `run:`'s Process ended by today's `terminate`, whose wait has a
    /// bound, while a task is in C. Not in `all`: claims 1 and 2 do not
    /// hold here (docs/models/task-group.md, "Does not hold").
    public static let cutOff = Configuration(
        programs: [[.run(0), .spawn(1), .spawn(2), .endRun], [.fail], [.callC], [.terminate(0), .cutOff(0)]],
        groupOf: [-1, 0, 0, -1])

    public static var all: [(String, Configuration)] {
        [("spawnAgainstCancel", spawnAgainstCancel), ("failuresAgainstCancel", failuresAgainstCancel), ("failure", failure),
         ("inC", inC), ("handedOver", handedOver), ("nested", nested), ("nestedCancelled", nestedCancelled),
         ("innerCancelsOuter", innerCancelsOuter), ("blockAsksValues", blockAsksValues),
         ("blockAsksTheFailed", blockAsksTheFailed), ("blockWaitsForASignal", blockWaitsForASignal),
         ("blockFails", blockFails), ("cleanupWaits", cleanupWaits), ("dies", dies),
         ("blockAsksTheDead", blockAsksTheDead), ("blockAsksOneOfTwoFailed", blockAsksOneOfTwoFailed),
         ("failedIsCancelled", failedIsCancelled), ("independent", independent),
         ("cancellerTerminated", cancellerTerminated), ("handlerCancels", handlerCancels)] + handlers
    }

    /// `cancel`, `wait` and handlers (part 3).
    public static var handlers: [(String, Configuration)] {
        [("oneHandlerCancels", oneHandlerCancels), ("handlerAgainstCancel", handlerAgainstCancel),
         ("handlerUnderRun", handlerUnderRun), ("handlerCancelsOuter", handlerCancelsOuter),
         ("handlerCancelsOuterThatWaits", handlerCancelsOuterThatWaits), ("handlersCancelEachOther", handlersCancelEachOther),
         ("handlerWaitsForAnother", handlerWaitsForAnother), ("taskCancelsItsOwn", taskCancelsItsOwn),
         ("taskInRunCancelsItsOwn", taskInRunCancelsItsOwn),
         ("taskWaitsForItsOwn", taskWaitsForItsOwn), ("waiterIsAsked", waiterIsAsked), ("independentDies", independentDies),
         ("innerWaitsForOuter", innerWaitsForOuter), ("innermostWaitsForOutermost", innermostWaitsForOutermost),
         ("runInTheBlock", runInTheBlock), ("runInTheBlockTerminated", runInTheBlockTerminated),
         ("blockWaitsForItsOwn", blockWaitsForItsOwn), ("handlerWaitsForOuterThatWaits", handlerWaitsForOuterThatWaits)] + asking
    }

    /// Who asks a promise: `whenOver:`, and an error told once.
    public static var asking: [(String, Configuration)] {
        [("overAgainstCancel", overAgainstCancel), ("overUnderRun", overUnderRun), ("overOfTheDead", overOfTheDead),
         ("overOfAPromise", overOfAPromise), ("overOfAPromiseUnderRun", overOfAPromiseUnderRun),
         ("askedInAnIndependentGroup", askedInAnIndependentGroup)]
    }
}
