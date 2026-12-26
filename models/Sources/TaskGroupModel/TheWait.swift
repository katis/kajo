// The wait on a group's one Semaphore (docs/models/task-group.md, "The
// wait"): `SharedSignal` in the kernel. The other model of this directory
// takes "a waiter sees any end" as one step; this one is that step.
//
// The Semaphore gets one signal for every Process of the group that ends,
// however it ends. A task's last act says so beforehand; a Process that died
// of a VM error said nothing. So nobody looks at every task at every wait:
// `owed` is the signals somebody has told of less the signals taken, and
// below zero one came that nobody told of. Then, and only then, a waiter
// looks at every task.
//
// A step is one critical section or one Semaphore operation, but for the
// leader's leaving, which is cut at each send, as an ask cuts it.
//
// Claims:
//  1. nobody sleeps for ever: when nothing can move, every waiter has
//     answered or was asked;
//  2. a wait answers when what it waits for is so;
//  3. looks are for the dead: no more looks at every task than there are
//     deaths, clocks and asks.

import ModelKit

public enum WaitClaim: Int, Hashable, Sendable, CaseIterable, CustomStringConvertible {
    case nobodySleepsForEver, answersWhenItIsSo, looksAreForTheDead
    public var description: String {
        switch self {
        case .nobodySleepsForEver: "1 nobody sleeps for ever"
        case .answersWhenItIsSo: "2 a wait answers when what it waits for is so"
        case .looksAreForTheDead: "3 looks are for the dead"
        }
    }
}

public struct WaitConfiguration: Sendable {
    public enum Task: Hashable, Sendable {
        /// Ends by itself, with its last act; dies of a VM error; ends once
        /// it was asked, which a death makes the finder do.
        case ends, dies, onlyAnAskEnds
    }
    public enum Waiter: Hashable, Sendable {
        /// `value` of one task's promise; `wait`; `value` of the promise
        /// with no task, which somebody resolves.
        case value(Int), all, promise
    }
    public var tasks: [Task]
    public var waiters: [Waiter]
    /// Waiters that are asked to end, at any step.
    public var asked: Set<Int> = []
    /// A clock (`valueWithin:`) signals the Semaphore at some step and tells
    /// nobody.
    public var clock = false

    /// A task's last act tells of the signal of its end.
    public var lastActsTell = true
    /// Who resolves a promise tells of its own signal.
    public var othersTell = true
    /// A leader counts a signal before it takes it, so that an ask between
    /// the two leaves the count too low and never too high.
    public var countsBeforeItTakes = true
    /// The signals a leader takes with it as it leaves are counted.
    public var countsWhatItDrains = true
    /// What a leader took and was asked before it had left is counted.
    public var askedLeaderCounts = true
    /// The first look of a waiter reads the count too.
    public var firstLookReadsTheCount = true
    /// A waiter that is to look at every task reads the count again: another
    /// may have looked meanwhile.
    public var asksAgainBeforeItLooks = true
    /// After a look at every task the count is not left below zero.
    public var aLookSettlesTheCount = true
    /// A leader that leaves wakes the others.
    public var leaderWakesTheOthers = true

    public init(tasks: [Task], waiters: [Waiter], asked: Set<Int> = [], clock: Bool = false) {
        self.tasks = tasks
        self.waiters = waiters
        self.asked = asked
        self.clock = clock
    }
}

public struct WaitState: Hashable {
    enum Task: UInt8, Hashable { case runs, acted, ended, deadUnseen, deadSeen }
    enum Phase: UInt8, Hashable {
        /// Before its first look; asleep, or about to be, on its turn; about
        /// to count the signal that woke it; taking what else came, one at a
        /// time (counted and not taken yet, or the other way round); the
        /// rest of the leaving and the next look; a look at every task.
        case first, sleeps, woke, drains, halfDrained, leaves, looks
        case answered, unwound
    }
    struct Waiter: Hashable {
        var phase = Phase.first
        var own: UInt8 = 0
        var took = false
        var toAsk = false
    }
    var tasks: [Task]
    var waiters: [Waiter]
    var signals: Int8 = 0
    var owed: Int8 = 0
    var leader: Int8 = -1
    var followers: [Int8] = []
    var tasksAsked = false
    var resolved = false
    var clockRan = false
    var looks: UInt8 = 0
}

struct WaitModel: ExplorableModel {
    typealias Claim = WaitClaim
    typealias State = WaitState
    let c: WaitConfiguration
    let resolves: Bool
    let looksAllowed: Int

    init(_ c: WaitConfiguration) {
        self.c = c
        resolves = c.waiters.contains(.promise)
        looksAllowed = c.tasks.count { $0 == .dies } + (c.clock ? 1 : 0) + c.asked.count
    }

    func initialState() -> State {
        var s = State(tasks: Array(repeating: .runs, count: c.tasks.count), waiters: Array(repeating: .init(), count: c.waiters.count))
        for i in c.asked { s.waiters[i].toAsk = true }
        return s
    }

    func fingerprint(_ s: State) -> UInt64 { UInt64(bitPattern: Int64(s.hashValue)) }

    func isSo(_ s: State, _ i: Int) -> Bool {
        switch c.waiters[i] {
        case .value(let k): s.tasks[k] == .ended || s.tasks[k] == .deadSeen
        case .all: s.tasks.allSatisfy { $0 == .ended || $0 == .deadSeen }
        case .promise: s.resolved
        }
    }

    /// The rest of a leaving, in one step: the lead and the others' wake.
    func leave(_ s: inout State, _ i: Int) {
        guard s.leader == Int8(i) else {
            s.followers.removeAll { $0 == Int8(i) }
            return
        }
        s.leader = -1
        if c.leaderWakesTheOthers { for f in s.followers { s.waiters[Int(f)].own += 1 } }
        s.followers = []
    }

    /// A look under the lock: to every task, the answer, or to sleep.
    func look(_ s: inout State, _ i: Int, first: Bool) -> String {
        if s.owed < 0 && (!first || c.firstLookReadsTheCount) {
            s.waiters[i].phase = .looks
            return "finds a signal nobody told of"
        }
        if isSo(s, i) {
            s.waiters[i].phase = .answered
            return "answers"
        }
        s.waiters[i].phase = .sleeps
        s.waiters[i].took = false
        if s.leader == -1 { s.leader = Int8(i); return "leads" }
        s.followers.append(Int8(i))
        return "follows"
    }

    func successors(_ s: State, labels: Bool) -> [Transition<State, Claim>] {
        var out: [Transition<State, Claim>] = []
        func add(_ l: @autoclosure () -> String, _ next: State) {
            var v: Violation<Claim>?
            if Int(next.looks) > looksAllowed {
                v = Violation(claim: .looksAreForTheDead, message: "look \(next.looks) at every task, \(looksAllowed) allowed")
            }
            for i in c.waiters.indices where next.waiters[i].phase == .answered && s.waiters[i].phase != .answered && !isSo(next, i) {
                v = Violation(claim: .answersWhenItIsSo, message: "W\(i) answers too early")
            }
            out.append(Transition(label: labels ? l() : "", next: next, violation: v))
        }
        for k in c.tasks.indices {
            var m = s
            switch s.tasks[k] {
            case .runs:
                if c.tasks[k] == .dies {
                    m.tasks[k] = .deadUnseen
                    m.signals += 1
                    add("T\(k) dies, and the VM signals", m)
                } else if c.tasks[k] == .ends || s.tasksAsked {
                    m.tasks[k] = .acted
                    if c.lastActsTell { m.owed += 1 }
                    add("T\(k)'s last act", m)
                }
            case .acted:
                m.tasks[k] = .ended
                m.signals += 1
                add("T\(k) ends, and the VM signals", m)
            case .ended, .deadUnseen, .deadSeen: break
            }
        }
        if resolves && !s.resolved {
            var m = s
            m.resolved = true
            m.signals += 1
            if c.othersTell { m.owed += 1 }
            add("the promise is resolved", m)
        }
        if c.clock && !s.clockRan {
            var m = s
            m.clockRan = true
            m.signals += 1
            add("the clock signals", m)
        }
        for i in c.waiters.indices {
            let me = s.waiters[i]
            // An ask: not in the look at every task (an exit block), and what
            // it makes the waiter run is an exit block.
            if me.toAsk, me.phase != .looks, me.phase != .answered, me.phase != .unwound {
                var m = s
                m.waiters[i].toAsk = false
                m.waiters[i].phase = .unwound
                if s.leader == Int8(i) {
                    if me.took && c.askedLeaderCounts { m.owed -= 1 }
                    // The rest of what came goes with it, whole.
                    if c.countsWhatItDrains { m.owed -= m.signals }
                    m.signals = 0
                }
                leave(&m, i)
                add("W\(i) is asked, and leaves", m)
            }
            var m = s
            switch me.phase {
            case .first:
                let what = look(&m, i, first: true)
                add("W\(i) looks first: \(what)", m)
            case .sleeps:
                if s.leader == Int8(i) {
                    guard s.signals > 0 else { break }
                    m.signals -= 1
                    m.waiters[i].took = true
                } else {
                    guard me.own > 0 else { break }
                    m.waiters[i].own -= 1
                }
                m.waiters[i].phase = .woke
                add("W\(i) wakes", m)
            case .woke:
                if s.leader == Int8(i) {
                    m.owed -= 1
                    m.waiters[i].took = false
                    m.waiters[i].phase = .drains
                } else {
                    m.waiters[i].phase = .leaves
                }
                add("W\(i) counts what woke it", m)
            case .drains:
                if s.signals > 0 {
                    if !c.countsWhatItDrains {
                        m.signals -= 1
                    } else {
                        if c.countsBeforeItTakes { m.owed -= 1 } else { m.signals -= 1 }
                        m.waiters[i].phase = .halfDrained
                    }
                    add("W\(i) \(c.countsBeforeItTakes ? "counts" : "takes") another signal", m)
                } else {
                    m.waiters[i].phase = .leaves
                    add("W\(i) finds no other signal", m)
                }
            case .halfDrained:
                if c.countsBeforeItTakes { m.signals -= 1 } else { m.owed -= 1 }
                m.waiters[i].phase = .drains
                add("W\(i) \(c.countsBeforeItTakes ? "takes" : "counts") it", m)
            case .leaves:
                leave(&m, i)
                let what = look(&m, i, first: false)
                add("W\(i) lets the lead go and looks: \(what)", m)
            case .looks:
                if s.owed >= 0 && c.asksAgainBeforeItLooks {
                    m.waiters[i].phase = .first
                    add("W\(i) finds that another has looked", m)
                    break
                }
                m.looks += 1
                for k in c.tasks.indices where s.tasks[k] == .deadUnseen {
                    m.tasks[k] = .deadSeen
                    m.owed += 1
                    m.tasksAsked = true
                }
                if m.owed < 0 && c.aLookSettlesTheCount { m.owed = 0 }
                m.waiters[i].phase = .first
                // Who sees to a death asks the others and signals, as the
                // stop of a group does.
                if m.tasksAsked && !s.tasksAsked {
                    m.signals += 1
                    m.owed += 1
                }
                add("W\(i) looks at every task", m)
            case .answered, .unwound: break
            }
        }
        return out
    }

    func terminalViolation(_ s: State) -> Violation<Claim>? {
        guard let i = s.waiters.firstIndex(where: { $0.phase != .answered && $0.phase != .unwound }) else { return nil }
        return Violation(claim: .nobodySleepsForEver, message: "W\(i) never answers (\(s.waiters[i].phase)); the tasks \(s.tasks), owed \(s.owed)")
    }
}

public typealias WaitReport = ModelKit.Report<WaitClaim>

public func explore(_ c: WaitConfiguration) -> WaitReport { exploreModel(WaitModel(c)) }

extension WaitConfiguration {
    public static var all: [(String, WaitConfiguration)] {
        [("oneAfterAnother", oneAfterAnother), ("aDeathBesideTwo", aDeathBesideTwo), ("aDeathNobodyAsksFor", aDeathNobodyAsksFor),
         ("twoDeaths", twoDeaths), ("aLeaderIsAsked", aLeaderIsAsked), ("aFollowerIsAsked", aFollowerIsAsked),
         ("aClock", aClock), ("aClockAndADeath", aClockAndADeath), ("aPromiseAndADeath", aPromiseAndADeath)]
    }

    /// Three tasks that end, each asked for, and a `wait`.
    public static let oneAfterAnother = WaitConfiguration(tasks: [.ends, .ends, .ends], waiters: [.value(0), .value(1), .all])
    /// A death behind a task that only an ask ends, waited for with another.
    public static let aDeathBesideTwo = WaitConfiguration(tasks: [.ends, .dies, .onlyAnAskEnds], waiters: [.value(0), .value(2), .all])
    /// The value of the task that only an ask ends: nobody asks for the dead.
    public static let aDeathNobodyAsksFor = WaitConfiguration(tasks: [.ends, .dies, .onlyAnAskEnds], waiters: [.value(0), .value(2)])
    public static let twoDeaths = WaitConfiguration(tasks: [.dies, .dies, .ends], waiters: [.value(0), .all])
    /// A waiter is asked at any step, the death's signal in its hands.
    public static let aLeaderIsAsked = WaitConfiguration(tasks: [.ends, .dies, .onlyAnAskEnds], waiters: [.value(2), .value(2)], asked: [0])
    public static let aFollowerIsAsked = WaitConfiguration(tasks: [.ends, .ends], waiters: [.all, .value(1), .value(0)], asked: [1])
    public static let aClock = WaitConfiguration(tasks: [.ends, .ends], waiters: [.value(0), .all], clock: true)
    public static let aClockAndADeath = WaitConfiguration(tasks: [.ends, .dies, .onlyAnAskEnds], waiters: [.value(0), .value(2)], clock: true)
    public static let aPromiseAndADeath = WaitConfiguration(tasks: [.ends, .dies, .onlyAnAskEnds], waiters: [.promise, .value(2)])
}
