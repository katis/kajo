// The task group's protocol (docs/modules/task-groups-kernel.md, part 2;
// docs/models/task-group.md): spawn, a task's first turn, its end, its
// failure, the cancel of a group, and `run:`, which answers when everything
// in the group has ended. All of it is Smalltalk above the primitives, and
// all shared state is under the group's lock (a Mutex) or a Semaphore, so
// the model is one of interleavings and uses no memory model.
//
// A step is one critical section, one Semaphore operation or one ask, but
// for spawn, whose critical section is cut at each send: an ask lands at a
// send (`primInterrupt:`, the poll), inside a critical section too, and
// `critical:` then gives the lock back with the work half done. An ask is
// taken before the Process's next step, except in an exit block that has
// begun (`ensure:`), which runs to its end first (`terminateUnwinding`).
//
// Claims:
//  1. nothing outlives: no task of an ended group is alive;
//  2. an error reaches somebody once: raised by `run:`, handled by the
//     group or reported, never lost and never twice;
//  3. no deadlock: when nothing can move, every Process has ended;
//  4. `run:` and `wait` answer last: when one answers, every task of its
//     group has ended;
//  5. a handler that began runs to its end: at the end no block given with
//     `onError:do:` was begun and not finished;
//  6. a block given with `whenOver:` runs once, however its promise ended.
//
// `cancel` waits for nothing, whoever sends it: it marks, asks and answers.
// Waiting is `wait`, and the exit of `run:` is the one and then the other.

import ModelKit

public enum Claim: Int, Hashable, Sendable, CaseIterable, CustomStringConvertible {
    case nothingOutlives, errorOnce, noDeadlock, runAnswersLast, handlerEnds, overRunsOnce
    public var description: String {
        switch self {
        case .nothingOutlives: "1 nothing outlives its group"
        case .errorOnce: "2 an error reaches somebody once"
        case .noDeadlock: "3 no deadlock"
        case .runAnswersLast: "4 run: and wait answer last"
        case .handlerEnds: "5 a handler that began runs to its end"
        case .overRunsOnce: "6 a block of whenOver: runs once"
        }
    }
}

/// What a Process's code does, in order.
public enum Op: Hashable, Sendable {
    /// `TaskGroup run: [` of this group; the block goes on to `endRun`.
    case run(Int)
    case endRun
    /// `group spawn:` of task k, in k's group.
    case spawn(Int)
    /// Waits on a Semaphore nobody signals: only an ask ends it.
    case waitForever
    /// A C function: an ask does nothing until it returns.
    case callC
    /// Signals an Error nobody in the block handles.
    case fail
    /// Dies of a VM error: no `ensure:` runs, only the exit Semaphore tells.
    case die
    /// The promise's `value` of task k.
    case value(Int)
    /// A Semaphore of the program's own, that the group knows nothing of.
    case signal, awaitSignal
    /// Waits until a cancel of the group has begun (its mark is set).
    case awaitCancelling(Int)
    /// `cancel` of a group, by whoever holds it: it does not wait.
    case cancel(Int)
    /// `wait` of a group: answers when every task of it has ended.
    case wait(Int)
    /// The promise's `cancel` of task k (its mark, then the ask).
    case cancelTask(Int)
    /// `TaskGroup>>promise`: free promise j (no task behind it), which its
    /// group owns.
    case promise(Int)
    /// `resolve:` of free promise j, by whoever has it.
    case settle(Int)
    /// `whenOver:` of task k's promise, or of a free one.
    case whenOver(Int), whenPromiseOver(Int)
    /// `whenBroken:` of task k's promise, which counts as asking.
    case whenBroken(Int)
    /// `terminate`'s ask of a Process that is no task.
    case terminate(Int)
    /// `terminate`'s bound (`awaitUnwinding`, about 1000 ms): a Process
    /// still unwinding is ended where it stands.
    case cutOff(Int)
}

public enum Kind: Hashable, Sendable { case run, independent }

public struct Configuration: Sendable {
    /// Each Process's code. A Process of no group (`groupOf` -1) runs from
    /// the start; a task runs when it is spawned.
    public var programs: [[Op]]
    public var groupOf: [Int]
    public var kinds: [Kind]
    /// A task whose exit block waits for another task's end, by index.
    public var cleanupWaitsFor: [Int: Int] = [:]
    /// A task whose exit block sends `cancel` and then `wait` to a group,
    /// however its block is left (but by an error of its own).
    public var exitCancels: [Int: Int] = [:]
    /// An independent group with an `onError:do:`, and the group its block
    /// cancels before it goes on to its end (it runs in the task that
    /// failed). A group that is not here reports its errors.
    public var handlerCancels: [Int: Int] = [:]
    /// The handlers send `wait` to that group too, after the `cancel`.
    public var handlersWait = false
    /// The group of each free promise.
    public var promiseGroups: [Int] = []

    // The brief's rules, each on by default and off in a negative test.
    /// Spawn reads "cancelling" under the lock (off: before it takes it).
    public var spawnReadsUnderLock = true
    /// A cancel asks every task before it waits for any.
    public var askBeforeWait = true
    /// The first failure of a `run:` group asks the others.
    public var failureAsks = true
    /// A task's first turn reads its own "cancelled" mark.
    public var firstTurnReadsMark = true
    /// The end is read from the exit Semaphore (off: from a flag the task
    /// sets as its last act).
    public var endFromExit = true

    // The rules the model added (docs/models/task-group.md, "Found").
    /// The mark is written before the ask.
    public var markBeforeAsk = true
    /// Spawn's register and start are not cut by an ask (an exit block).
    public var spawnIsWhole = true
    /// A failure is carried to the group, and the others asked, whole.
    public var failureIsWhole = true
    /// A cancel's mark and asks are whole.
    public var asksAreWhole = true
    /// However `run:` is left, an error it did not raise is reported.
    public var leavingReports = true
    /// An error the block of `run:` got from `value` is known as the
    /// group's own, though it is a copy.
    public var copyIsKnown = true
    /// `value` in the block of `run:`, of a task whose error is not the
    /// one the group stops for, waits for the group and raises the first
    /// error (off: it raises that task's own, which was reported).
    public var valueGivesTheFirst = true
    /// `value` that finds a task dead of a VM error takes the error over
    /// (off: the group's wait finds the dead task once more).
    public var valueSeesTheDead = true
    /// A group that stops also stops the block of its `run:`.
    public var stopsTheBlock = true
    /// A task's last act is in an exit block that is there before the
    /// Process's first send, where an ask can land (off: the task enters it
    /// a step after its first turn).
    public var lastActComesFirst = true
    /// `run:`'s wait wakes at any task's end (off: it waits in order), so
    /// that it sees one that died of a VM error.
    public var waitSeesAnyEnd = true

    // The rules for `cancel`, `wait` and handlers (part 3).
    /// A `cancel` marks and asks, and waits for nothing (off: it waits for
    /// every task but its sender).
    public var cancelNeverWaits = true
    /// A task that cancels its own group, and is not in its handler, is
    /// asked too, so it ends in its `cancel`.
    public var cancelAsksItsSender = true
    /// A block given with `onError:do:` runs in an exit block: an ask of
    /// its task is taken after it.
    public var handlerIsWhole = true
    /// The exit of `run:` waits after its cancel.
    public var leavingWaits = true
    /// A `wait` sent by a task to its own group is refused with an error.
    public var waitRefusesItsOwn = true
    /// So is one sent in the block of the group's own `run:`.
    public var waitRefusesInTheBlock = true
    /// And one for a group outside the sender's own: the sender runs
    /// inside it.
    public var waitRefusesOuter = true
    /// That is seen however deep the sender is (off: one group out).
    public var waitLooksAllTheWayOut = true
    /// A group remembers the `run:` in whose block it was made (off: only
    /// the group of the task that made it).
    public var groupRemembersTheBlock = true
    /// The wait of a `wait` can be asked (`run:`'s own cannot).
    public var waitCanBeAsked = true

    // The rules for who asks a promise (the calls' needs, decision 153).
    /// Whoever ends a promise tells the blocks of `whenOver:`, a cancelled
    /// task with no turn among them (off: only a value and an error tell).
    public var everyEndTells = true
    /// Telling them is whole: an ask is taken after it.
    public var tellingIsWhole = true
    /// `whenOver:` reads whether the promise is over and gives its block in
    /// one step under the lock.
    public var givesUnderLock = true
    /// An error of an independent group that somebody asked for is told
    /// there and not reported.
    public var askedIsNotReported = true
    /// Whether somebody asked is read in the step that breaks the promise.
    public var askedIsReadWithTheBreak = true

    // Two sentences of the brief that are not rules: off, nothing breaks.
    /// The sender is asked after the others (off: in its turn).
    public var senderIsAskedLast = true
    /// A sender in its handler is not asked.
    public var handlersSenderIsNotAsked = true

    public init(programs: [[Op]], groupOf: [Int], kinds: [Kind] = [.run]) {
        self.programs = programs
        self.groupOf = groupOf
        self.kinds = kinds
    }
}

enum Phase: UInt8, Hashable {
    /// No Process yet; started and never run; in its code.
    case made, ready, block
    /// The rule `lastActComesFirst` off: it runs, and its exit block is
    /// not there yet.
    case entering
    /// Spawn: about to take the lock (the rule off), then under it.
    case spawnLock, spawnRead, spawnRegister, spawnStart, spawnLetGo
    case inC
    /// The task's bottom handler has the error; it asks the others.
    case failing, failAsk
    /// A cancel: the mark, the asks, the answer; the wait for one (rule
    /// off).
    case cancelMark, cancelAsk, cancelAnswers, cancelWaitOne
    /// `wait`, the wait of `run:`'s exit, and a cancel's (rule off).
    case waitAll
    /// What a handler's block does after its `cancel`.
    case handlerRest
    /// `run:`: waits for all, asks for a dead one, reads the first error,
    /// and its last critical section.
    case runWait, runAsk, take, closing
    /// `cancelTask`, after its first half.
    case cancelTaskSecond
    /// The task's own exit block; its last act; the Process's end; ended.
    case cleanup, flag, ending, ended
}

struct Proc: Hashable {
    var phase = Phase.made
    var at: Int8 = 0
    /// The next index of an ask loop, and whether its first half is done.
    var index: Int8 = 0
    var half = false
    /// The group a cancel is about; whether it is `run:`'s `ensure:`.
    var target: Int8 = -1
    var inEnsure = false
    /// The groups whose `run:` this Process is in, the innermost last.
    var runs: [Int8] = []
    var inRun: Int8 { runs.last ?? -1 }
    var asked = false
    var unwinding = false
    var marked = false
    var flagged = false
    var resolved = false
    /// In the block of the group's `onError:do:`: begun and not finished.
    var inHandler = false
    /// In the exit block of `exitCancels`.
    var inExit = false
    /// In a `wait`, not in the wait of a cancel.
    var sentWait = false
    /// The error `run:` is left by, and whether `value` gave it.
    var leaving: Int8 = -1
    var byCopy = false
    /// Died of a VM error, and nobody has seen it yet.
    var deadUnseen = false
    /// Somebody sent `whenBroken:` before it broke.
    var askedFor = false
    /// What it read of that, a step before it broke (rule off).
    var readAskedFor = false
    /// The promises this Process has ended and whose `whenOver:` blocks it
    /// runs before anything else: a task's index, n + j for a free one.
    var tells: [Int8] = []
}

struct Group: Hashable {
    var lock: Int8 = -1
    var tasks: [Int8] = []
    var cancelling = false
    var ended = false
    var first: Int8 = -1
    var blockAsked = false
}

public struct State: Hashable {
    var procs: [Proc]
    var groups: [Group]
    /// Errors: p is Process p's as a task, n + p its error in the block of
    /// a `run:`. How often each reached somebody (255: did not happen).
    var reached: [UInt8]
    var signalled = false
    /// Free promises: 0 not made, 1 open, 2 settled.
    var promises: [UInt8] = []
    /// `whenOver:` blocks, by promise: 0 none, 1 given, then 1 more each
    /// time it ran.
    var over: [UInt8]
}

struct Model: ExplorableModel {
    typealias Claim = TaskGroupModel.Claim
    let c: Configuration
    let n: Int
    /// The Process in each group's `run:` (-1 for an independent group).
    let owner: [Int]
    /// The group in which each group was made (-1: none), as it remembers.
    let outer: [Int]

    init(_ c: Configuration) {
        self.c = c
        n = c.programs.count
        owner = c.kinds.indices.map { g in c.programs.firstIndex { $0.contains(.run(g)) } ?? -1 }
        outer = c.kinds.indices.map { g in Model.whereMade(g, c) }
    }

    /// A `run:` group is made at its `run`; an independent one by the first
    /// Process whose code spawns in it, just before that.
    static func whereMade(_ g: Int, _ c: Configuration) -> Int {
        for (p, ops) in c.programs.enumerated() {
            var open: [Int] = []
            for op in ops {
                switch op {
                case .run(g): return c.groupRemembersTheBlock ? open.last ?? c.groupOf[p] : c.groupOf[p]
                case .spawn(let k) where c.groupOf[k] == g && c.kinds[g] == .independent:
                    return c.groupRemembersTheBlock ? open.last ?? c.groupOf[p] : c.groupOf[p]
                case .run(let other): open.append(other)
                case .endRun: open.removeLast()
                default: break
                }
            }
        }
        return -1
    }

    /// Whether a `wait` of `p` for group `g` is refused.
    func refuses(_ s: State, _ p: Int, _ g: Int) -> Bool {
        if s.procs[p].runs.contains(Int8(g)) { return c.waitRefusesInTheBlock }
        let mine = c.groupOf[p]
        if mine == g { return c.waitRefusesItsOwn }
        guard mine >= 0, c.waitRefusesOuter else { return false }
        var o = outer[mine]
        while o >= 0 {
            if o == g { return true }
            if !c.waitLooksAllTheWayOut { return false }
            o = outer[o]
        }
        return false
    }

    func initialState() -> State {
        var s = State(procs: Array(repeating: Proc(), count: n), groups: Array(repeating: Group(), count: c.kinds.count),
                      reached: Array(repeating: 255, count: 2 * n), promises: Array(repeating: 0, count: c.promiseGroups.count),
                      over: Array(repeating: 0, count: n + c.promiseGroups.count))
        for p in 0..<n where c.groupOf[p] < 0 { s.procs[p].phase = .block }
        return s
    }

    func fingerprint(_ s: State) -> UInt64 { UInt64(bitPattern: Int64(s.hashValue)) }

    func alive(_ s: State, _ p: Int) -> Bool { s.procs[p].phase != .ended && s.procs[p].phase != .made }

    /// Whether a waiter takes task `t` for ended.
    func gone(_ s: State, _ t: Int) -> Bool { s.procs[t].phase == .ended || !c.endFromExit && s.procs[t].flagged }

    /// Whether task `k`'s promise is over: its last act is done, or somebody
    /// has seen it dead. A spawn that was refused made one that is.
    func isOver(_ s: State, _ k: Int) -> Bool {
        s.procs[k].phase == .made || s.procs[k].flagged || s.procs[k].phase == .ended && !s.procs[k].deadUnseen
    }

    func promisesAreOver(_ s: State, _ g: Int) -> Bool {
        !c.promiseGroups.indices.contains { c.promiseGroups[$0] == g && s.promises[$0] == 1 }
    }

    /// Process `p` has ended promise `x`: it has its blocks to run.
    func ends(_ m: inout State, _ p: Int, _ x: Int) {
        if m.over[x] == 1 { m.procs[p].tells.append(Int8(x)) }
    }

    func liveTasks(_ s: State, _ g: Int) -> [Int] { (0..<n).filter { c.groupOf[$0] == g && alive(s, $0) } }

    /// An ask waits for the end of what Process `p` is in.
    func isWhole(_ p: Proc) -> Bool {
        if !p.tells.isEmpty { return c.tellingIsWhole }
        if p.inEnsure || p.unwinding || p.inExit || p.inHandler && c.handlerIsWhole { return true }
        switch p.phase {
        case .made, .ready, .inC, .flag, .ending, .ended, .cleanup, .closing: return true
        case .spawnRegister, .spawnStart, .spawnLetGo: return c.spawnIsWhole
        case .failing, .failAsk, .runAsk: return c.failureIsWhole
        case .cancelMark, .cancelAsk: return c.asksAreWhole
        case .waitAll: return !c.waitCanBeAsked
        default: return false
        }
    }

    /// `primInterrupt: 1`: refused by a task with no turn yet, by an ended
    /// one and by the active Process.
    func ask(_ s: inout State, _ k: Int) -> Bool {
        switch s.procs[k].phase {
        case .made, .ready, .ended: return false
        default: s.procs[k].asked = true; return true
        }
    }

    func successors(_ s: State, labels: Bool) -> [Transition<State, Claim>] {
        var out: [Transition<State, Claim>] = []
        func name(_ p: Int) -> String { c.groupOf[p] < 0 ? "P\(p)" : "T\(p)" }
        func add(_ l: @autoclosure () -> String, _ next: State, answers g: Int = -1) {
            var v: Violation<Claim>?
            if g >= 0, let t = liveTasks(next, g).first {
                v = Violation(claim: .runAnswersLast, message: "group \(g) answers and \(name(t)) is alive")
            }
            if v == nil {
                for g in c.kinds.indices where next.groups[g].ended {
                    if let t = liveTasks(next, g).first {
                        v = Violation(claim: .nothingOutlives, message: "group \(g) has ended and \(name(t)) is alive")
                    }
                }
            }
            if let x = next.over.firstIndex(where: { $0 > 2 }) {
                v = Violation(claim: .overRunsOnce, message: "the whenOver: block of promise \(x) ran twice")
            }
            if let e = next.reached.firstIndex(where: { $0 != 255 && $0 > 1 }) {
                v = Violation(claim: .errorOnce, message: "the error of \(name(e % n)) reached somebody twice")
            }
            out.append(Transition(label: labels ? l() : "", next: next, violation: v))
        }

        /// One half of one ask in a loop over group `g`'s tasks, by `p`,
        /// then `after`. The block of its `run:` is asked last.
        func askLoop(_ p: Int, _ g: Int, then after: Phase) {
            var m = s
            let tasks = s.groups[g].tasks
            var i = Int(s.procs[p].index)
            // A cancel's sender that is a task of the group and is asked.
            let itself = s.procs[p].phase == .cancelAsk && c.groupOf[p] == g && c.cancelAsksItsSender
                && !(s.procs[p].inHandler && c.handlersSenderIsNotAsked)
            func skipped(_ k: Int) -> Bool { k == p ? !itself || c.senderIsAskedLast : s.procs[k].phase == .ended }
            while i < tasks.count, !s.procs[p].half, skipped(Int(tasks[i])) { i += 1 }
            if i >= tasks.count {
                if itself { m.procs[p].asked = true }
                if owner[g] >= 0 && owner[g] != p && c.stopsTheBlock { m.groups[g].blockAsked = true }
                for j in c.promiseGroups.indices where c.promiseGroups[j] == g && s.promises[j] == 1 {
                    m.promises[j] = 2
                    if c.everyEndTells { ends(&m, p, n + j) }
                }
                m.procs[p].index = 0
                m.procs[p].phase = after
                add("\(name(p)) has asked every task of group \(g)\(itself ? ", itself last" : "")", m)
                return
            }
            let k = Int(tasks[i])
            m.procs[p].index = Int8(i)
            if s.procs[p].half == c.markBeforeAsk {
                let took = ask(&m, k)
                finishHalf(&m, p)
                add("\(name(p)) asks \(name(k))\(took ? "" : " (refused)")", m)
            } else {
                m.procs[k].marked = true
                finishHalf(&m, p)
                add("\(name(p)) marks \(name(k)) cancelled", m)
            }
        }
        func finishHalf(_ m: inout State, _ p: Int) {
            if !m.procs[p].half { m.procs[p].half = true; return }
            m.procs[p].half = false
            if !c.askBeforeWait && m.procs[p].phase == .cancelAsk {
                m.procs[p].phase = .cancelWaitOne
            } else {
                m.procs[p].index += 1
            }
        }
        /// Into `run:`'s `ensure:`.
        func leaveRun(_ m: inout State, _ p: Int) {
            m.procs[p].phase = .cancelMark
            m.procs[p].target = m.procs[p].inRun
            m.procs[p].inEnsure = true
            m.procs[p].index = 0
            m.procs[p].half = false
        }
        /// The next instruction of the block, or the block's end.
        func goOn(_ m: inout State, _ p: Int) {
            m.procs[p].at += 1
            m.procs[p].phase = .block
        }
        /// The code that a task's block is left to: its exit block or its
        /// last act.
        func leaveBlock(_ m: inout State, _ p: Int) {
            if let g = c.exitCancels[p] {
                m.procs[p].inExit = true
                m.procs[p].target = Int8(g)
                m.procs[p].index = 0
                m.procs[p].half = false
                m.procs[p].phase = .cancelMark
            } else {
                m.procs[p].phase = m.procs[p].unwinding && c.cleanupWaitsFor[p] != nil ? .cleanup : .flag
            }
        }
        /// Back in the code that sent `cancel` or `wait`.
        func answered(_ m: inout State, _ p: Int, wait: Bool) {
            m.procs[p].sentWait = false
            if !wait && m.procs[p].inHandler && c.handlersWait && refuses(m, p, Int(m.procs[p].target)) {
                // The handler's own error: its task reports it.
                m.reached[n + p] = 1
                m.procs[p].phase = .handlerRest
            } else if !wait && (m.procs[p].inExit || m.procs[p].inHandler && c.handlersWait) {
                m.procs[p].sentWait = true
                m.procs[p].phase = .waitAll
            } else if m.procs[p].inExit {
                m.procs[p].phase = .flag
            } else if m.procs[p].inHandler {
                m.procs[p].phase = .handlerRest
            } else {
                goOn(&m, p)
            }
        }
        /// An error of `p`'s code: out of its `run:`, or to its handler.
        func fails(_ m: inout State, _ p: Int) {
            if m.procs[p].inRun >= 0 {
                m.reached[n + p] = 0
                m.procs[p].leaving = Int8(n + p)
                leaveRun(&m, p)
            } else {
                m.reached[p] = 0
                m.procs[p].phase = .failing
            }
        }
        /// `whenOver:` by `p`: `over` as read under the lock. With the rule
        /// off the block is given a step after the reading.
        func give(_ m: inout State, _ p: Int, _ x: Int, over: Bool) {
            let me = s.procs[p]
            if !me.half && over {
                m.over[x] = 1
                m.procs[p].tells.append(Int8(x))
            } else if !me.half && !c.givesUnderLock {
                m.procs[p].half = true
                add("\(name(p)) reads that promise \(x) is not over", m)
                return
            } else {
                m.over[x] = 1
                m.procs[p].half = false
            }
            goOn(&m, p)
            add("\(name(p)) gives promise \(x) a whenOver: block\(over && !me.half ? ", and is to run it itself" : "")", m)
        }
        /// An error of task `k` in an independent group with no handler:
        /// who asked is told, or it is reported.
        func tellOrReport(_ m: inout State, _ k: Int, read: Bool) -> String {
            let asked = m.procs[k].askedFor
            if asked { m.reached[k] += 1 }
            if !read || !c.askedIsNotReported { m.reached[k] += 1 }
            return asked ? "told to who asked\(!read || !c.askedIsNotReported ? ", and reported" : "")" : "reported"
        }
        /// A task that died of a VM error and that a wait can see.
        func deadOne(_ g: Int) -> Int? {
            for t in s.groups[g].tasks {
                if s.procs[Int(t)].deadUnseen { return Int(t) }
                if !c.waitSeesAnyEnd && !gone(s, Int(t)) { return nil }
            }
            return nil
        }

        for p in 0..<n {
            let me = s.procs[p]
            if me.phase == .ended || me.phase == .made { continue }
            // An ask lands.
            if me.asked && !isWhole(me) {
                var m = s
                if !me.tells.isEmpty {
                    m.procs[p].tells = []
                    add("\(name(p)) takes the ask before it has run the whenOver: blocks", m)
                    continue
                }
                if me.phase == .entering {
                    // Nothing to unwind: it ends as one that died.
                    m.reached[p] = 0
                    m.procs[p].deadUnseen = true
                    m.procs[p].phase = .ended
                    add("\(name(p)) takes the ask before its exit block is there, and ends with no last act", m)
                    continue
                }
                for g in s.groups.indices where s.groups[g].lock == Int8(p) { m.groups[g].lock = -1 }
                m.procs[p].unwinding = true
                if me.inRun >= 0 { leaveRun(&m, p) } else { leaveBlock(&m, p) }
                add("\(name(p)) takes the ask and unwinds", m)
                continue
            }
            // The blocks of the promises it has ended come first.
            if let x = me.tells.first {
                var m = s
                m.procs[p].tells.removeFirst()
                m.over[Int(x)] += 1
                add("\(name(p)) runs the whenOver: block of \(Int(x) < n ? "T\(x)'s promise" : "promise \(Int(x) - n)")", m)
                continue
            }
            // The group stopped: the block of its run: is left for the wait.
            if me.inRun >= 0 && !isWhole(me) && s.groups[Int(me.inRun)].blockAsked && me.phase != .runWait && me.phase != .take {
                var m = s
                for g in s.groups.indices where s.groups[g].lock == Int8(p) { m.groups[g].lock = -1 }
                m.procs[p].phase = .runWait
                add("\(name(p)) leaves the block of run:, its group stopped", m)
                continue
            }
            let mine = c.groupOf[p]
            switch me.phase {
            case .made, .ended:
                break
            case .ready:
                var m = s
                let stopped = me.marked && c.firstTurnReadsMark
                m.procs[p].phase = stopped ? .flag : c.lastActComesFirst ? .block : .entering
                add("\(name(p))'s first turn\(stopped ? ": it is marked, its block does not run" : "")", m)
            case .entering:
                var m = s
                m.procs[p].phase = .block
                add("\(name(p)) enters its exit block's scope", m)
            case .block:
                var m = s
                guard Int(me.at) < c.programs[p].count else {
                    m.procs[p].resolved = true
                    leaveBlock(&m, p)
                    add("\(name(p))'s block ends", m)
                    break
                }
                switch c.programs[p][Int(me.at)] {
                case .run(let g):
                    m.procs[p].runs.append(Int8(g))
                    m.procs[p].at += 1
                    add("\(name(p)) sends run: (group \(g))", m)
                case .endRun:
                    m.procs[p].phase = .runWait
                    add("\(name(p))'s block of run: ends", m)
                case .spawn(let k):
                    let g = c.groupOf[k]
                    if !c.spawnReadsUnderLock {
                        if s.groups[g].cancelling { goOn(&m, p) } else { m.procs[p].phase = .spawnLock }
                        add("\(name(p)) reads \"cancelling\" without the lock: \(s.groups[g].cancelling)", m)
                    } else if s.groups[g].lock == -1 {
                        m.groups[g].lock = Int8(p)
                        m.procs[p].phase = .spawnRead
                        add("\(name(p)) takes the lock to spawn T\(k)", m)
                    }
                case .waitForever:
                    break
                case .callC:
                    m.procs[p].phase = .inC
                    add("\(name(p)) calls C", m)
                case .fail:
                    fails(&m, p)
                    add("\(name(p)) fails", m)
                case .die:
                    m.reached[p] = 0
                    m.procs[p].deadUnseen = true
                    m.procs[p].phase = .ended
                    add("\(name(p)) dies of a VM error", m)
                case .value(let k):
                    // A spawn that was refused answers a cancelled promise.
                    guard !alive(s, k) else { break }
                    let g = c.groupOf[k]
                    if s.procs[k].resolved {
                        goOn(&m, p)
                        add("\(name(p)) has T\(k)'s value", m)
                    } else if s.reached[k] == 255 {
                        // Cancelled: the block goes to run:'s own wait.
                        if me.inRun >= 0 { m.procs[p].phase = .runWait } else { goOn(&m, p) }
                        add("\(name(p))'s value finds T\(k) cancelled", m)
                    } else if Int(me.inRun) == g {
                        guard s.groups[g].lock == -1 else { break }
                        let stoppedForAnother = s.groups[g].cancelling && s.groups[g].first != Int8(k)
                        if stoppedForAnother && c.valueGivesTheFirst {
                            m.procs[p].phase = .runWait
                            add("\(name(p))'s value finds the group stopped for another error", m)
                        } else {
                            if c.valueSeesTheDead {
                                if s.procs[k].deadUnseen { ends(&m, p, k) }
                                m.procs[k].deadUnseen = false
                            }
                            m.procs[p].leaving = Int8(k)
                            m.procs[p].byCopy = true
                            leaveRun(&m, p)
                            add("\(name(p))'s value raises a copy of T\(k)'s error", m)
                        }
                    } else {
                        // Somebody else's: an error of its own, which
                        // counts when it is a task or in a run:.
                        if me.inRun >= 0 || mine >= 0 { fails(&m, p) } else { m.procs[p].phase = .flag }
                        add("\(name(p))'s value raises a copy of T\(k)'s error", m)
                    }
                case .signal:
                    m.signalled = true
                    goOn(&m, p)
                    add("\(name(p)) signals the program's Semaphore", m)
                case .awaitSignal:
                    if s.signalled {
                        goOn(&m, p)
                        add("\(name(p)) has the program's signal", m)
                    }
                case .awaitCancelling(let g):
                    if s.groups[g].cancelling {
                        goOn(&m, p)
                        add("\(name(p)) sees group \(g) cancelling", m)
                    }
                case .cancel(let g):
                    m.procs[p].target = Int8(g)
                    m.procs[p].phase = .cancelMark
                    add("\(name(p)) sends cancel to group \(g)", m)
                case .wait(let g):
                    if refuses(s, p, g) {
                        fails(&m, p)
                        add("\(name(p))'s wait for group \(g), which it runs inside, is refused: an error", m)
                    } else {
                        m.procs[p].target = Int8(g)
                        m.procs[p].sentWait = true
                        m.procs[p].phase = .waitAll
                        add("\(name(p)) sends wait to group \(g)", m)
                    }
                case .cancelTask(let k):
                    if s.procs[k].phase == .made {
                        goOn(&m, p)
                        add("\(name(p)) finds no T\(k) to cancel", m)
                    } else {
                        if c.markBeforeAsk { m.procs[k].marked = true } else { _ = ask(&m, k) }
                        m.procs[p].phase = .cancelTaskSecond
                        add("\(name(p)) cancels T\(k): \(c.markBeforeAsk ? "the mark" : "the ask")", m)
                    }
                case .promise(let j):
                    guard s.groups[c.promiseGroups[j]].lock == -1 else { break }
                    m.promises[j] = s.groups[c.promiseGroups[j]].cancelling ? 2 : 1
                    goOn(&m, p)
                    add("\(name(p)) makes promise \(j)\(m.promises[j] == 2 ? ", cancelled already" : "")", m)
                case .settle(let j):
                    guard s.groups[c.promiseGroups[j]].lock == -1, s.promises[j] > 0 else { break }
                    if s.promises[j] == 1 {
                        m.promises[j] = 2
                        ends(&m, p, n + j)
                    }
                    goOn(&m, p)
                    add("\(name(p)) \(s.promises[j] == 1 ? "resolves" : "is too late to resolve") promise \(j)", m)
                case .whenOver(let k):
                    guard s.groups[c.groupOf[k]].lock == -1 else { break }
                    give(&m, p, k, over: isOver(s, k))
                case .whenPromiseOver(let j):
                    guard s.groups[c.promiseGroups[j]].lock == -1, s.promises[j] > 0 else { break }
                    give(&m, p, n + j, over: s.promises[j] == 2)
                case .whenBroken(let k):
                    guard s.groups[c.groupOf[k]].lock == -1 else { break }
                    // Broken already, its error was reported, and this is a
                    // copy.
                    if s.reached[k] == 255 || s.reached[k] == 0 && (s.procs[k].phase == .failing || s.procs[k].deadUnseen) { m.procs[k].askedFor = true }
                    goOn(&m, p)
                    add("\(name(p)) sends whenBroken: to T\(k)'s promise", m)
                case .cutOff(let k):
                    guard s.procs[k].unwinding || !alive(s, k) else { break }
                    if alive(s, k) {
                        // Its run: is left with it: nobody waits any more.
                        if s.procs[k].inRun >= 0 { m.groups[Int(s.procs[k].inRun)].ended = true }
                        m.procs[k].phase = .ended
                    }
                    goOn(&m, p)
                    add("\(name(p)) \(alive(s, k) ? "cuts \(name(k)) off" : "sees \(name(k)) ended")", m)
                case .terminate(let k):
                    let took = ask(&m, k)
                    goOn(&m, p)
                    add("\(name(p)) terminates \(name(k))\(took ? "" : " (it has ended)")", m)
                }
            case .cancelTaskSecond:
                guard case .cancelTask(let k) = c.programs[p][Int(me.at)] else { break }
                var m = s
                if c.markBeforeAsk { _ = ask(&m, k) } else { m.procs[k].marked = true }
                goOn(&m, p)
                add("\(name(p)) cancels T\(k): \(c.markBeforeAsk ? "the ask" : "the mark")", m)
            case .spawnLock, .spawnRead, .spawnRegister, .spawnStart, .spawnLetGo:
                guard case .spawn(let k) = c.programs[p][Int(me.at)] else { break }
                let g = c.groupOf[k]
                var m = s
                switch me.phase {
                case .spawnLock:
                    guard s.groups[g].lock == -1 else { break }
                    m.groups[g].lock = Int8(p)
                    m.procs[p].phase = .spawnRegister
                    add("\(name(p)) takes the lock to spawn T\(k)", m)
                case .spawnRead:
                    m.procs[p].phase = s.groups[g].cancelling ? .spawnLetGo : .spawnRegister
                    add("\(name(p)) reads \"cancelling\": \(s.groups[g].cancelling)", m)
                case .spawnRegister:
                    m.groups[g].tasks.append(Int8(k))
                    m.procs[p].phase = .spawnStart
                    add("\(name(p)) registers T\(k)", m)
                case .spawnStart:
                    m.procs[k].phase = .ready
                    m.procs[p].phase = .spawnLetGo
                    add("\(name(p)) starts T\(k)", m)
                default:
                    m.groups[g].lock = -1
                    goOn(&m, p)
                    add("\(name(p)) lets the lock go", m)
                }
            case .inC:
                var m = s
                goOn(&m, p)
                add("\(name(p))'s C function returns", m)
            case .failing:
                guard s.groups[mine].lock == -1 else { break }
                var m = s
                if c.kinds[mine] == .independent {
                    if !c.askedIsReadWithTheBreak && !me.half {
                        m.procs[p].half = true
                        m.procs[p].readAskedFor = me.askedFor
                        add("\(name(p)) reads whether somebody asked: \(me.askedFor)", m)
                        break
                    }
                    m.procs[p].half = false
                    if let g = c.handlerCancels[mine] {
                        m.reached[p] += 1
                        m.procs[p].inHandler = true
                        m.procs[p].phase = .cancelMark
                        m.procs[p].target = Int8(g)
                        add("\(name(p))'s error is handled by group \(mine), whose block begins and sends cancel to group \(g)", m)
                    } else {
                        m.procs[p].phase = .flag
                        let how = tellOrReport(&m, p, read: c.askedIsReadWithTheBreak ? me.askedFor : me.readAskedFor)
                        add("\(name(p))'s error is \(how)", m)
                    }
                } else if s.groups[mine].first == -1 && !s.groups[mine].cancelling {
                    m.groups[mine].first = Int8(p)
                    m.groups[mine].cancelling = true
                    m.procs[p].index = 0
                    m.procs[p].phase = c.failureAsks ? .failAsk : .flag
                    add("\(name(p)) records the first error", m)
                } else {
                    m.reached[p] += 1
                    m.procs[p].phase = .flag
                    add("\(name(p))'s error is not the first: reported", m)
                }
            case .failAsk:
                askLoop(p, mine, then: .flag)
            case .cancelMark:
                let g = Int(me.target)
                guard s.groups[g].lock == -1 else { break }
                var m = s
                m.groups[g].cancelling = true
                m.procs[p].index = 0
                m.procs[p].phase = .cancelAsk
                add("\(name(p)) marks group \(g) cancelling", m)
            case .cancelAsk:
                let waits = me.inEnsure ? c.leavingWaits : !c.cancelNeverWaits
                askLoop(p, Int(me.target), then: waits ? .waitAll : me.inEnsure ? .closing : .cancelAnswers)
            case .cancelAnswers:
                var m = s
                answered(&m, p, wait: false)
                add("\(name(p))'s cancel of group \(me.target) answers", m)
            case .handlerRest:
                var m = s
                m.procs[p].inHandler = false
                m.procs[p].phase = .flag
                add("\(name(p))'s handler runs to its end", m)
            case .cancelWaitOne:
                let k = Int(s.groups[Int(me.target)].tasks[Int(me.index)])
                if gone(s, k) {
                    var m = s
                    m.procs[p].index += 1
                    m.procs[p].phase = .cancelAsk
                    add("\(name(p)) has waited for T\(k)", m)
                }
            case .waitAll:
                let g = Int(me.target)
                // run:'s own wait, and one for an independent group, see to
                // a task that died of a VM error.
                if me.inEnsure || c.kinds[g] == .independent, let d = deadOne(g) {
                    guard s.groups[g].lock == -1 else { break }
                    var m = s
                    m.procs[d].deadUnseen = false
                    ends(&m, p, d)
                    if c.kinds[g] == .independent {
                        let how = tellOrReport(&m, d, read: s.procs[d].askedFor)
                        add("\(name(p)) finds T\(d) dead: \(how)", m)
                    } else {
                        m.reached[d] += 1
                        add("\(name(p)) finds T\(d) dead: reported", m)
                    }
                    break
                }
                // Under the lock, so not between a spawn's register and start.
                guard s.groups[g].lock == -1, promisesAreOver(s, g),
                      s.groups[g].tasks.allSatisfy({ gone(s, Int($0)) || !me.sentWait && Int($0) == p }) else { break }
                var m = s
                if me.inEnsure {
                    m.procs[p].phase = .closing
                    add("\(name(p)) has waited for every task of group \(g)", m)
                } else {
                    // A group that was not cancelled can spawn again.
                    if me.sentWait && c.kinds[g] == .independent && s.groups[g].cancelling { m.groups[g].ended = true }
                    answered(&m, p, wait: me.sentWait)
                    add("\(name(p))'s \(me.sentWait ? "wait for" : "cancel of") group \(g) answers", m, answers: me.sentWait ? g : -1)
                }
            case .runWait:
                let g = Int(me.inRun)
                guard s.groups[g].lock == -1 else { break }
                var m = s
                if let d = deadOne(g) {
                    m.procs[d].deadUnseen = false
                    ends(&m, p, d)
                    if s.groups[g].first == -1 && !s.groups[g].cancelling {
                        m.groups[g].first = Int8(d)
                        m.groups[g].cancelling = true
                        m.procs[p].index = 0
                        m.procs[p].phase = .runAsk
                        add("\(name(p)) finds T\(d) dead: the first error", m)
                    } else {
                        m.reached[d] += 1
                        add("\(name(p)) finds T\(d) dead: reported", m)
                    }
                } else if promisesAreOver(s, g), s.groups[g].tasks.allSatisfy({ gone(s, Int($0)) }) {
                    m.procs[p].phase = .take
                    add("\(name(p)) sees every task of group \(g) ended", m)
                }
            case .runAsk:
                askLoop(p, Int(me.inRun), then: .runWait)
            case .take:
                let g = Int(me.inRun)
                guard s.groups[g].lock == -1 else { break }
                var m = s
                m.procs[p].leaving = s.groups[g].first
                leaveRun(&m, p)
                add("\(name(p)) reads the first error: \(s.groups[g].first < 0 ? "none" : "T\(s.groups[g].first)'s, and raises it")", m)
            case .closing:
                let g = Int(me.inRun)
                guard s.groups[g].lock == -1 else { break }
                var m = s
                let first = s.groups[g].first
                if me.leaving >= 0 { m.reached[Int(me.leaving)] += 1 }
                let known = first == me.leaving && (c.copyIsKnown || !me.byCopy)
                if first >= 0 && !known && c.leavingReports { m.reached[Int(first)] += 1 }
                m.groups[g].ended = true
                m.procs[p].runs.removeLast()
                m.procs[p].inEnsure = false
                m.procs[p].target = -1
                m.procs[p].leaving = -1
                m.procs[p].byCopy = false
                if me.unwinding {
                    if m.procs[p].inRun >= 0 { leaveRun(&m, p) } else { m.procs[p].phase = .flag }
                } else if me.leaving >= 0 {
                    if m.procs[p].inRun >= 0 { fails(&m, p) } else if mine >= 0 { m.reached[p] = 0; m.procs[p].phase = .failing } else { m.procs[p].phase = .flag }
                } else {
                    var inner = 0
                    while c.programs[p][Int(m.procs[p].at)] != .endRun || inner > 0 {
                        switch c.programs[p][Int(m.procs[p].at)] {
                        case .run: inner += 1
                        case .endRun: inner -= 1
                        default: break
                        }
                        m.procs[p].at += 1
                    }
                    goOn(&m, p)
                }
                add("\(name(p))'s run: of group \(g) is left \(me.unwinding ? "by the ask" : me.leaving >= 0 ? "by an error" : "with its answer")", m, answers: g)
            case .cleanup:
                if !alive(s, c.cleanupWaitsFor[p]!) {
                    var m = s
                    m.procs[p].phase = .flag
                    add("\(name(p))'s exit block has waited for T\(c.cleanupWaitsFor[p]!)", m)
                }
            case .flag:
                var m = s
                m.procs[p].flagged = true
                m.procs[p].phase = .ending
                if mine >= 0 && (c.everyEndTells || me.resolved || s.reached[p] != 255) { ends(&m, p, p) }
                add("\(name(p))'s last act", m)
            case .ending:
                var m = s
                m.procs[p].phase = .ended
                add("\(name(p)) ends (the VM signals its exit Semaphore)", m)
            }
        }
        return out
    }

    func terminalViolation(_ s: State) -> Violation<Claim>? {
        if let p = (0..<n).first(where: { alive(s, $0) }) {
            return Violation(claim: .noDeadlock, message: "Process \(p) never ends (\(s.procs[p].phase))")
        }
        if let e = s.reached.firstIndex(of: 0) {
            return Violation(claim: .errorOnce, message: "the error of Process \(e % n) reached nobody")
        }
        if let x = s.over.firstIndex(of: 1) {
            return Violation(claim: .overRunsOnce, message: "the whenOver: block of \(x < n ? "T\(x)'s promise" : "promise \(x - n)") never ran")
        }
        if let p = (0..<n).first(where: { s.procs[$0].inHandler }) {
            return Violation(claim: .handlerEnds, message: "the handler that ran in Process \(p) began and never finished")
        }
        return nil
    }
}

public typealias Report = ModelKit.Report<Claim>

public func explore(_ c: Configuration) -> Report { exploreModel(Model(c)) }
