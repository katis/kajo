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
    /// task that waits and one in C.
    public static let independent = Configuration(
        programs: [[.spawn(1), .spawn(2), .spawn(3), .cancel(0)], [.fail], [.waitForever], [.callC, .waitForever]],
        groupOf: [-1, 0, 0, 0], kinds: [.independent])

    /// The Process that cancels is terminated from outside once its cancel
    /// has begun (before it, nobody would cancel the group).
    public static let cancellerTerminated = Configuration(
        programs: [[.spawn(1), .spawn(2), .cancel(0)], [.waitForever], [.waitForever], [.awaitCancelling(0), .terminate(0)]],
        groupOf: [-1, 0, 0, -1], kinds: [.independent])

    /// Two tasks fail in an independent group whose handler cancels it.
    public static var handlerCancels: Configuration {
        var c = Configuration(
            programs: [[.spawn(1), .spawn(2), .spawn(3)], [.fail], [.fail], [.waitForever]],
            groupOf: [-1, 0, 0, 0], kinds: [.independent])
        c.handlerCancels = true
        c.witnessHandlersStopped = true
        return c
    }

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
         ("cancellerTerminated", cancellerTerminated), ("handlerCancels", handlerCancels)]
    }
}
