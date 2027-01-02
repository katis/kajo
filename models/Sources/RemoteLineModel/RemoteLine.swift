// The line of an object (docs/modules/line-per-object.md, part 2;
// docs/models/remote-line.md): calls to one object run one at a time,
// whichever connection brought them, and while one waits only a call that
// its answer needs comes in. All of it is Smalltalk above the primitives,
// and every shared word is under one of three kinds of lock (a connection's,
// the table's, a line's), so the model is one of interleavings and uses no
// memory model.
//
// A step is what one lock makes whole: one critical section of the table or
// of a line, one piece of a connection's critical section between two of
// those, one ask, or one turn of a method's code. A connection's lock is held
// over several steps, and who wants it waits. Taking it is one step with the
// first thing done under it: nobody can see the time between.
//
// An ask lands before the asked Process's next step, except in an exit
// block that has begun (`beginWhole` to `endWhole`). The task group's own
// rules are given (docs/models/task-group.md): a spawn into a group that has
// stopped starts nothing, a task's end is told once, a task that died is
// found by who waits for it.
//
// Claims:
//  1. no two calls inside one object, but one that a waiting call's answer
//     needs beside that call;
//  2. no lost turn: a line with somebody waiting has somebody inside who will
//     leave it;
//  3. calls begin in the order they entered the line, and each connection's
//     in the order they arrived (one to an answer, when that is known), but
//     for those the innermost wait needs, which keep their order too;
//  4. a line is in the table exactly while a call uses it: never two for one
//     object, none left behind, and no call in one after its end;
//  5. nothing stands: when nothing can move, every call that arrived is over;
//  6. a call begins once at the most and ends once, and never begins after
//     its end, nor when the call to whose answer it was sent gave none;
//  7. a call of a connection that has ended stands behind nobody;
//  8. a call that nobody cancelled, and whose connection goes on, begins and
//     is answered; and none is answered whose method did not come to its end.

import ModelKit

public enum Claim: Int, Hashable, Sendable, CaseIterable, CustomStringConvertible {
    case oneInside, noLostTurn, inOrder, oneLine, nothingStands, onceEach, endedStandsBehindNobody, runs
    /// Not claimed: see the switches of these names in `Configuration`.
    case exitBlocksAlone, noneBeginsAfterTheEnd
    public var description: String {
        switch self {
        case .oneInside: "1 no two calls inside one object"
        case .noLostTurn: "2 no turn is lost"
        case .inOrder: "3 calls begin in order"
        case .oneLine: "4 a line is in the table exactly while a call uses it"
        case .nothingStands: "5 nothing stands for ever"
        case .onceEach: "6 a call begins once and ends once"
        case .endedStandsBehindNobody: "7 a call of an ended connection stands behind nobody"
        case .runs: "8 a call that nobody ended is answered"
        case .noneBeginsAfterTheEnd: "(not claimed) no call begins after the end of its connection"
        case .exitBlocksAlone: "(not claimed) exit blocks run with nobody else in the object"
        }
    }
}

/// A step of a Process's code to come. `k` is a call, `c` a connection, `l` a
/// line, `i` a place in a method's program.
enum Act: Hashable {
    /// The reader: its next message.
    case next
    /// Under the connection's lock, which this takes.
    case arrive(Int8), cancel(Int8), settle(Int8), shut(Int8)
    case lock(Int8), unlock(Int8)
    /// Under the table's lock.
    case find(Int8), uncount(Int8), drop(Int8)
    /// Under a line's lock.
    case admit(Int8), leave(Int8, Int8), passTurn(Int8), takeOut(Int8), evict(Int8)
    case aside(Int8, Int8), noteWait(Int8, Int8), back(Int8)
    /// A rule off: the line's lock is held while another lock is asked for.
    case peek(Int8, Int8)
    case mark(Int8)
    /// `start:`, in the Process that gave the turn.
    case start(Int8), spawn(Int8), noteTask(Int8), askTask(Int8), seeOut(Int8)
    case stopGroup(Int8), seeTheDead(Int8)
    /// A task: its first turn, its method, its end.
    case begin(Int8), awaitAnswer(Int8, Int8), awaitTurn(Int8), stand, die(Int8)
    case giveUp(Int8), awaitValue(Int8, Int8), endBody(Int8), exitBlocks(Int8)
    /// A Process that waits for a cancelled task, which may be dead.
    case lookDead(Int8)
    /// Somebody outside asks a Process.
    case ask(Int8)
    /// Or ends the Process of a call where it stands.
    case kill(Int8)
    /// No steps: the end of a procedure, where the calls it gave the turn to
    /// are started, and the ends of an exit block.
    case endFrame, beginWhole, endWhole
}

enum Code: UInt8, Hashable { case none, inside, waiting, exiting, over }

struct Call: Hashable {
    /// Its place among the messages of its connection, as it arrived; the
    /// same, but from when its answer was known for one sent to an answer; and
    /// its place among those that entered a line. 0 before.
    var arrival: Int8 = 0
    var order: Int8 = 0
    var entry: Int8 = 0
    /// The line it uses, as its connection knows it (`export` today).
    var place: Int8 = -1
    /// Sent to an answer that is not known yet.
    var pending = false
    var cancelled = false
    /// Its cancel has come: what is so, where `cancelled` is what the protocol
    /// has written. The claims read this.
    var unwanted = false
    var failed = false
    var settled = false
    var answered = false
    /// It never arrives: its connection has ended, or its reader.
    var gone = false
    /// `start:` has written its task down.
    var taskKnown = false
    var spawned = false
    var died = false
    var group: Int8 = -1
    var started: UInt8 = 0
    var ended: UInt8 = 0
    /// Its method came to its end with an answer, by itself (`finished` today).
    var finished = false
    /// Where its method is, and in which wait.
    var code = Code.none
    var wait: Int8 = -1
    /// What the line knows it to wait for (`waitsOn`).
    var asks: Int8 = -1
    /// It was given its turn beside a call whose answer needs it.
    var letIn = false
    /// And it was given before one that entered earlier and that the same wait
    /// needs.
    var letInTooSoon = false
}

struct Line: Hashable {
    var object: Int8 = -1
    var active: Int8 = -1
    var aside: [Int8] = []
    var returning: [Int8] = []
    var waiting: [Int8] = []
    var users: Int8 = 0
    var lock: Int8 = -1
    var isEmpty: Bool { active < 0 && aside.isEmpty && waiting.isEmpty }
    func holds(_ k: Int8) -> Bool { active == k || aside.contains(k) || waiting.contains(k) }
}

struct Connection: Hashable {
    var owner: Int8 = -1
    var depth: Int8 = 0
    var closed = false
    var stopped = false
    /// A rule off: turns that its reader is to take.
    var inbox: [Int8] = []
}

struct Proc: Hashable {
    var todo: [Act] = []
    var whole: UInt8 = 0
    var asked = false
    /// The reader: messages taken. Who sees a dead task out: 1 once begun.
    var at: Int8 = 0
}

public struct State: Hashable {
    var calls: [Call]
    var connections: [Connection]
    var lines: [Line] = []
    /// Object -> line, -1 for none.
    var table: [Int8]
    var tableLock: Int8 = -1
    /// The readers, the calls' tasks, who sees each out, and those outside.
    var procs: [Proc]
    var arrivals: Int8 = 0
    var entries: Int8 = 0
}

struct Model: FairModel {
    typealias Claim = RemoteLineModel.Claim
    let c: Configuration
    let nc: Int, nk: Int
    let connectionOf: [Int8], objectOf: [Int8]
    let dies: [Bool]
    /// Whose connection a Process works for.
    let home: [Int8]

    init(_ c: Configuration) {
        self.c = c
        nk = c.calls.count
        nc = c.messages.count
        connectionOf = c.calls.map { Int8($0.connection) }
        objectOf = c.calls.map { Int8($0.object) }
        dies = c.calls.indices.map { c.calls[$0].program.contains(.die) || c.outside.contains(.kill($0)) }
        home = (0..<c.messages.count).map { Int8($0) } + connectionOf + connectionOf + c.outside.map {
            switch $0 {
            case .close(let x), .askReader(let x): Int8(x)
            case .askOutside, .kill: 0
            }
        }
    }

    var fairThreads: Int { nc + 2 * nk + c.outside.count }
    func task(_ k: Int8) -> Int { nc + Int(k) }
    func seer(_ k: Int8) -> Int { nc + nk + Int(k) }

    func initialState() -> State {
        var s = State(calls: Array(repeating: Call(), count: nk), connections: Array(repeating: Connection(), count: nc),
                      table: Array(repeating: -1, count: (c.calls.map(\.object).max() ?? 0) + 1),
                      procs: Array(repeating: Proc(), count: fairThreads))
        for r in 0..<nc { s.procs[r].todo = [.next] }
        for (i, o) in c.outside.enumerated() {
            let p = nc + 2 * nk + i
            switch o {
            case .close(let x): s.procs[p].todo = whole(c.shutIsWhole, [.shut(Int8(x)), .endFrame])
            case .askReader(let x): s.procs[p].todo = [.ask(Int8(x))]
            case .kill(let k): s.procs[p].todo = [.kill(Int8(k))]
            case .askOutside(let j): s.procs[p].todo = [.ask(Int8(nc + 2 * nk + j))]
            }
        }
        return s
    }

    func fingerprint(_ s: State) -> UInt64 { UInt64(bitPattern: Int64(s.hashValue)) }

    func whole(_ rule: Bool, _ acts: [Act]) -> [Act] { rule ? [.beginWhole] + acts + [.endWhole] : acts }

    /// What call `k`'s task does once it has begun.
    func body(_ k: Int8) -> [Act] {
        let x = connectionOf[Int(k)]
        func step(_ rule: Bool, _ act: Act) -> [Act] {
            whole(rule, c.stepsHoldTheConnection ? [.lock(x), act, .unlock(x), .endFrame] : [act, .endFrame])
        }
        var acts: [Act] = []
        for (n, op) in c.calls[Int(k)].program.enumerated() {
            let i = Int8(n)
            switch op {
            case .wait:
                acts += step(c.stepAsideIsWhole, .aside(k, i)) + [.awaitAnswer(k, i)] + step(c.stepBackIsWhole, .back(k)) + [.awaitTurn(k)]
            case .promise: acts += whole(c.leaveLineIsWhole, [.giveUp(k), .unlock(x), .endFrame]) + [.awaitValue(k, i)]
            case .stand: acts.append(.stand)
            case .promiseNobodySettles: acts += whole(c.leaveLineIsWhole, [.giveUp(k), .unlock(x), .endFrame]) + [.stand]
            case .die: acts.append(.die(k))
            case .fail: acts.append(.exitBlocks(k))
            case .close(let y): acts += whole(c.shutIsWhole, [.shut(Int8(y)), .endFrame])
            }
        }
        return acts + [.endBody(k)]
    }

    func needs(_ k: Int8, _ wait: Int8) -> [Int] {
        if wait >= 0, case .wait(let needs, _) = c.calls[Int(k)].program[Int(wait)] { needs } else { [] }
    }

    /// Those of them that the line can tell: the numbers, where `needs` is
    /// what is so. The claims read `needs` and the protocol reads this.
    func known(_ k: Int8, _ wait: Int8) -> [Int] { wait >= 0 ? c.numbersOf[Int(k)] ?? needs(k, wait) : [] }

    func isOver(_ s: State, _ calls: [Int]) -> Bool { calls.allSatisfy { s.calls[$0].settled || s.calls[$0].gone } }

    // MARK: the line, inside its lock

    /// Whether `k` may run beside the calls that stand aside.
    func lets(_ s: State, _ l: Int, _ k: Int8) -> Bool {
        guard let last = s.lines[l].aside.last else { return true }
        if !c.waitedForComesIn { return false }
        if !c.onlyTheWaitedForComesIn { return true }
        if !c.onlyTheInnermostLetsIn { return s.lines[l].aside.contains { known($0, s.calls[Int($0)].asks).contains(Int(k)) } }
        return known(last, s.calls[Int(last)].asks).contains(Int(k))
    }

    /// The call whose turn it is now, which has the line from here on; or nil,
    /// also when one that waited has its place back.
    func takeNext(_ m: inout State, _ l: Int) -> Int8? {
        guard m.lines[l].active < 0 else { return nil }
        if let last = m.lines[l].aside.last, m.lines[l].returning.contains(last) {
            m.lines[l].aside.removeLast()
            m.lines[l].returning.removeAll { $0 == last }
            m.lines[l].active = last
            return nil
        }
        let first = m.lines[l].waiting.firstIndex { lets(m, l, $0) }
        guard let at = c.theFirstNeededComesFirst || m.lines[l].aside.isEmpty ? first : m.lines[l].waiting.lastIndex(where: { lets(m, l, $0) })
        else { return nil }
        let next = m.lines[l].waiting.remove(at: at)
        m.lines[l].active = next
        isLetIn(&m, l, next)
        return next
    }

    // MARK: steps

    /// `acts` for Process `p` when what it is in has given its locks back (a
    /// rule off: before).
    func schedule(_ m: inout State, _ p: Int, _ acts: [Act]) {
        let end = m.procs[p].todo.firstIndex {
            if case .unlock = $0 { return !c.startsAfterTheLocks }
            return $0 == .endFrame
        }!
        m.procs[p].todo.insert(contentsOf: acts, at: end)
    }

    /// The turn of `next` has been given: who starts it.
    func give(_ m: inout State, _ p: Int, _ next: Int8?) {
        guard let next else { return }
        let x = Int(connectionOf[Int(next)])
        if c.theGiverStarts || x == Int(home[p]) { schedule(&m, p, [.start(next)]) } else { m.connections[x].inbox.append(next) }
    }

    func settling(_ k: Int8) -> [Act] { [.settle(k), .unlock(connectionOf[Int(k)]), .endFrame] }

    func acquire(_ m: inout State, _ p: Int, _ x: Int8) -> Bool {
        let o = m.connections[Int(x)].owner
        guard o < 0 || o == Int8(p) else { return false }
        m.connections[Int(x)].owner = Int8(p)
        m.connections[Int(x)].depth += 1
        return true
    }

    func letGoOfEverything(_ m: inout State, _ p: Int) {
        for x in 0..<nc where m.connections[x].owner == Int8(p) { m.connections[x].owner = -1; m.connections[x].depth = 0 }
        for l in m.lines.indices where m.lines[l].lock == Int8(p) { m.lines[l].lock = -1 }
        if m.tableLock == Int8(p) { m.tableLock = -1 }
    }

    func inACancel(_ s: State, _ r: Int) -> Bool {
        let at = Int(s.procs[r].at)
        if at > 0, case .cancel = c.messages[r][at - 1] { return true }
        return false
    }

    func name(_ p: Int) -> String {
        if p < nc { return "the reader of \(c.connectionName(p))" }
        if p < nc + nk { return "call \(p - nc)'s Process" }
        if p < nc + 2 * nk { return "who waits for the dead task of call \(p - nc - nk)" }
        return "somebody outside (\(p - nc - 2 * nk))"
    }

    /// Process `p`'s next step, or nil when it has none. The label is built
    /// only when `labels` is true.
    func step(_ s: State, _ p: Int, labels: Bool) -> Transition<State, Claim>? {
        guard let first = s.procs[p].todo.first else { return nil }
        var m = s
        var text = ""
        var broken: Violation<Claim>?
        func say(_ l: @autoclosure () -> String) { if labels { text = "\(name(p)): \(l())" } }
        func done() -> Transition<State, Claim> {
            tidy(&m, p)
            return Transition(label: text, next: m, violation: broken ?? check(m))
        }

        // An ask lands.
        if s.procs[p].asked && s.procs[p].whole == 0 && first != .next && !(p < nc && c.asksOnlyInACancel && !inACancel(s, p)) {
            if p < nc || p >= nc + nk {
                letGoOfEverything(&m, p)
                m.procs[p].todo = []
                if p < nc { losesTheRest(&m, p) }
                say("takes the ask and ends where it is")
                return done()
            }
            let k = p - nc
            if first != .begin(Int8(k)) {
                letGoOfEverything(&m, p)
                if m.calls[k].code != .over { m.calls[k].code = .exiting }
                m.procs[p].whole = 1
                m.procs[p].todo = [.exitBlocks(Int8(k))]
                say("takes the ask and unwinds")
                return done()
            }
        }

        var act = m.procs[p].todo.removeFirst()
        if act == .beginWhole {
            m.procs[p].whole += 1
            act = m.procs[p].todo.removeFirst()
        }
        func now(_ acts: [Act]) { m.procs[p].todo.insert(contentsOf: acts, at: 0) }
        /// Whether `p` may be in line `l`'s lock.
        func free(_ l: Int) -> Bool { s.lines[l].lock < 0 || s.lines[l].lock == Int8(p) }
        /// A rule off: the next call is looked at inside the line's lock.
        func afterTheTurn(_ next: Int8?, _ l: Int) {
            give(&m, p, next)
            if let next, !c.theLinesLockIsTheLast {
                m.lines[l].lock = Int8(p)
                now([.peek(next, Int8(l))])
            }
        }
        func lineOf(_ k: Int8) -> Int { Int(s.calls[Int(k)].place) }

        switch act {
        // The reader.
        case .next:
            if s.procs[p].asked {
                m.procs[p].todo = []
                losesTheRest(&m, p)
                say("takes the ask between two messages and ends")
                break
            }
            if let turn = s.connections[p].inbox.first {
                m.connections[p].inbox.removeFirst()
                m.procs[p].todo = [.next]
                if s.connections[p].closed { say("the connection has ended: drops the turn of call \(turn)") } else {
                    now(whole(c.takingIsWhole, [.start(turn), .endFrame]))
                    say("takes the turn of call \(turn)")
                }
                break
            }
            guard Int(s.procs[p].at) < c.messages[p].count else { return nil }
            let message = c.messages[p][Int(s.procs[p].at)]
            if case .callAfterAnswer(_, let a) = message, !s.calls[a].answered && !isOver(s, [a]) { return nil }
            if case .callSentFor(let k, let a) = message, s.calls[a].started == 0 {
                guard isOver(s, [a]) else { return nil }
                m.procs[p].at += 1
                m.procs[p].todo = [.next]
                m.calls[k].gone = true
                say("call \(k) is never sent")
                break
            }
            m.procs[p].at += 1
            m.procs[p].todo = [.next]
            let x = Int8(p)
            switch message {
            case .call(let k), .callAfterAnswer(let k, _), .callSentFor(let k, _):
                if s.connections[p].closed { m.calls[k].gone = true } else {
                    now(whole(c.takingIsWhole, [.arrive(Int8(k)), .unlock(x), .endFrame]))
                }
                say("takes call \(k)\(s.connections[p].closed ? " and drops it: the connection has ended" : "")")
            case .cancel(let k):
                if !s.connections[p].closed {
                    now(whole(c.takingIsWhole, [.cancel(Int8(k)), .unlock(x), .endFrame]))
                }
                say("takes the cancel of call \(k)\(s.connections[p].closed ? " and drops it: the connection has ended" : "")")
            }

        case .arrive(let k):
            guard acquire(&m, p, connectionOf[Int(k)]) else { return nil }
            let closed = s.connections[Int(connectionOf[Int(k)])].closed
            if closed && c.enteringLooksAtTheEnd {
                m.calls[Int(k)].gone = true
                say("the connection has ended meanwhile: call \(k) does not enter")
                break
            }
            m.arrivals += 1
            m.calls[Int(k)].arrival = m.arrivals
            m.calls[Int(k)].order = m.arrivals
            // Without the look, as today: the end has emptied the tables, and
            // only a message that names its object itself, at home, finds one.
            if closed && !(c.hasHome && Int(connectionOf[Int(k)]) == nc - 1 && c.calls[Int(k)].answerOf == nil) {
                m.calls[Int(k)].failed = true
                schedule(&m, p, [.start(k)])
                say("the connection has ended meanwhile: no such object for call \(k)")
                break
            }
            if let a = c.calls[Int(k)].answerOf, !s.calls[a].settled {
                m.calls[Int(k)].pending = true
                say("call \(k) waits for what call \(a) answers")
            } else if let a = c.calls[Int(k)].answerOf, s.calls[a].failed, c.anErrorEndsWhatWasSentToIt {
                m.calls[Int(k)].failed = true
                schedule(&m, p, [.start(k)])
                say("call \(k) was sent to an answer that is an error")
            } else {
                if c.entersUnderTheLock { now([.find(k), .admit(k)]) } else { schedule(&m, p, [.find(k), .admit(k)]) }
                say("call \(k) arrives, inside the lock of \(c.connectionName(Int(connectionOf[Int(k)])))")
            }

        case .cancel(let k):
            guard acquire(&m, p, connectionOf[Int(k)]) else { return nil }
            let call = s.calls[Int(k)]
            guard call.arrival > 0 && !call.settled else { say("the cancel of call \(k) finds it over"); break }
            m.calls[Int(k)].unwanted = true
            if c.marksBeforeItLooks { m.calls[Int(k)].cancelled = true } else { now([.mark(k)]) }
            if call.pending {
                m.calls[Int(k)].pending = false
                m.calls[Int(k)].failed = true
                schedule(&m, p, settling(k))
            }
            if call.place >= 0 { now([.takeOut(k)]) }
            if call.taskKnown { schedule(&m, p, [.askTask(k), .seeOut(k)]) }
            say("the cancel of call \(k)\(c.marksBeforeItLooks ? " marks it" : "")")
        case .mark(let k):
            m.calls[Int(k)].cancelled = true
            say("marks call \(k) cancelled")

        case .shut(let x):
            guard acquire(&m, p, x) else { return nil }
            now([.unlock(x)])
            if s.connections[Int(x)].closed { say("\(c.connectionName(Int(x))) has ended already"); break }
            m.connections[Int(x)].closed = true
            var outs: [Act] = []
            for k in 0..<Int8(nk) where (connectionOf[Int(k)] == x || !c.anEndTakesItsOwnOnly) && s.calls[Int(k)].arrival > 0 && !s.calls[Int(k)].settled {
                // One that waits for an answer stays with the call that makes
                // it, and is over with that one. One that is cancelled is
                // its cancel's.
                if s.calls[Int(k)].place >= 0 && !(s.calls[Int(k)].cancelled && c.anEndLeavesTheCancelled) {
                    if !c.leavesWhenItsTaskHasEnded { outs.append(.evict(k)) } else if c.theEndTakesOutWhoWaits { outs.append(.takeOut(k)) }
                }
            }
            now(outs)
            schedule(&m, p, [.stopGroup(x)] + (c.theEndSeesTheDead ? [.seeTheDead(x)] : []))
            say("\(c.connectionName(Int(x))) ends")
        case .stopGroup(let x):
            m.connections[Int(x)].stopped = true
            for k in 0..<Int8(nk) where s.calls[Int(k)].group == x && !s.procs[task(k)].todo.isEmpty { m.procs[task(k)].asked = true }
            say("stops the tasks of \(c.connectionName(Int(x)))")
        case .seeTheDead(let x):
            for k in 0..<Int8(nk) where s.calls[Int(k)].group == x { sees(&m, k) }
            say("has somebody wait for the tasks of \(c.connectionName(Int(x)))")

        case .lock(let x):
            guard acquire(&m, p, x) else { return nil }
            say("takes the lock of \(c.connectionName(Int(x)))")
        case .unlock(let x):
            m.connections[Int(x)].depth -= 1
            if m.connections[Int(x)].depth == 0 { m.connections[Int(x)].owner = -1 }
            say("gives the lock of \(c.connectionName(Int(x))) back")

        // The table.
        case .find(let k):
            guard s.tableLock < 0 || s.tableLock == Int8(p) else { return nil }
            let o = Int(objectOf[Int(k)])
            var l = Int(s.table[o])
            if l < 0 {
                if let old = s.lines.firstIndex(where: { $0.object < 0 }) { l = old } else { l = s.lines.count; m.lines.append(Line()) }
                m.lines[l].object = Int8(o)
                m.table[o] = Int8(l)
            }
            if c.findingCounts { m.lines[l].users += 1 }
            m.calls[Int(k)].place = Int8(l)
            if !c.tableAndLineAreApart { m.tableLock = Int8(p) }
            say("\(s.table[o] < 0 ? "makes a line for object \(o)" : "finds the line of object \(o)") for call \(k)")
        case .uncount(let l):
            guard s.tableLock < 0 || s.tableLock == Int8(p) else { return nil }
            m.lines[Int(l)].users -= 1
            if m.lines[Int(l)].lock == Int8(p) { m.lines[Int(l)].lock = -1 }
            if m.lines[Int(l)].users == 0 { drops(&m, Int(l)) }
            say("counts itself out of the line of object \(s.lines[Int(l)].object)\(m.lines[Int(l)].users == 0 ? ", and drops it" : "")")
        case .drop(let l):
            guard s.tableLock < 0 || s.tableLock == Int8(p) else { return nil }
            drops(&m, Int(l))
            say("drops the line of object \(s.lines[Int(l)].object), which was idle when it looked")

        // A line.
        case .admit(let k):
            let l = lineOf(k)
            // Two rules off: another connection's end took it out meanwhile.
            if l < 0 { say("call \(k) was taken out before it entered"); break }
            guard free(l) else { return nil }
            if s.tableLock == Int8(p) { m.tableLock = -1 }
            if !c.findingCounts { m.lines[l].users += 1 }
            m.entries += 1
            m.calls[Int(k)].entry = m.entries
            let line = s.lines[l]
            if line.active < 0 && lets(s, l, k) && (line.waiting.isEmpty || !line.aside.isEmpty || !c.newcomersStandBehind)
                && (c.comesInBesideOneThatReturns || line.returning.isEmpty) {
                m.lines[l].active = k
                isLetIn(&m, l, k)
                schedule(&m, p, [.start(k)])
                say("call \(k) enters the line of object \(line.object) and has the turn")
            } else {
                m.lines[l].waiting.append(k)
                say("call \(k) enters the line of object \(line.object) and waits")
            }
        case .leave(let k, let l):
            guard free(Int(l)) else { return nil }
            m.lines[Int(l)].waiting.removeAll { $0 == k }
            m.lines[Int(l)].returning.removeAll { $0 == k }
            m.lines[Int(l)].aside.removeAll { $0 == k }
            if s.lines[Int(l)].active == k { m.lines[Int(l)].active = -1 }
            if !c.leavingGivesTheTurn {
                now([.passTurn(l)])
                say("call \(k) leaves the line of object \(s.lines[Int(l)].object)")
                break
            }
            let next = takeNext(&m, Int(l))
            if !c.tableAndLineAreApart { m.lines[Int(l)].lock = Int8(p) }
            if !c.theCountDropsTheLine && m.lines[Int(l)].isEmpty { now([.drop(l)]) }
            afterTheTurn(next, Int(l))
            say("call \(k) leaves the line of object \(s.lines[Int(l)].object)\(next.map { "; call \($0) has the turn" } ?? "")")
        case .passTurn(let l):
            guard free(Int(l)) else { return nil }
            let next = takeNext(&m, Int(l))
            afterTheTurn(next, Int(l))
            say(next.map { "gives the turn to call \($0)" } ?? "gives the turn to nobody")
        case .peek(let k, let l):
            let o = s.connections[Int(connectionOf[Int(k)])].owner
            guard o < 0 || o == Int8(p) else { return nil }
            m.lines[Int(l)].lock = -1
            say("looks at call \(k) under the lock of \(c.connectionName(Int(connectionOf[Int(k)]))), the line's lock in hand")
        case .takeOut(let k):
            let l = lineOf(k)
            if l < 0 { say("call \(k) is in no line"); break }
            guard free(l) else { return nil }
            guard s.lines[l].waiting.contains(k) else { say("call \(k) does not wait in the line"); break }
            if c.takesOutAndDoesNotLook { m.lines[l].waiting.removeAll { $0 == k } }
            schedule(&m, p, settling(k))
            say(c.takesOutAndDoesNotLook ? "takes call \(k) out of the line" : "sees call \(k) wait in the line")
        case .evict(let k):
            let l = s.calls[Int(k)].place
            if l < 0 { say("call \(k) is in no line"); break }
            if s.lines[Int(l)].waiting.contains(k) { schedule(&m, p, settling(k)) }
            m.calls[Int(k)].place = -1
            now([.leave(k, l), .uncount(l)])
            say("takes call \(k) out, wherever it is")
        case .aside(let k, let i):
            let l = lineOf(k)
            if l < 0 {
                m.calls[Int(k)].code = .waiting
                m.calls[Int(k)].wait = i
                say("call \(k) waits, and is in no line")
                break
            }
            guard free(l) else { return nil }
            m.lines[l].active = -1
            m.lines[l].aside.append(k)
            m.calls[Int(k)].code = .waiting
            m.calls[Int(k)].wait = i
            if c.saysWhatItWaitsForInTheStep { m.calls[Int(k)].asks = i } else { now([.noteWait(k, i)]) }
            let next = takeNext(&m, l)
            afterTheTurn(next, l)
            say("call \(k) steps aside\(next.map { "; call \($0) has the turn" } ?? "")")
        case .noteWait(let k, let i):
            m.calls[Int(k)].asks = i
            say("says what call \(k) waits for")
        case .back(let k):
            let l = lineOf(k)
            if l < 0 {
                goesOn(&m, k)
                say("call \(k) goes on, and is in no line")
                break
            }
            guard free(l) else { return nil }
            m.calls[Int(k)].asks = -1
            if s.lines[l].active < 0 && s.lines[l].aside.last == k {
                m.lines[l].aside.removeLast()
                m.lines[l].active = k
                goesOn(&m, k)
                say("call \(k) has its place back")
            } else {
                m.lines[l].returning.append(k)
                say("call \(k) wants its place back and waits for it")
            }

        // `start:`.
        case .start(let k):
            let x = Int(c.startsAtItsOwnConnection ? connectionOf[Int(k)] : home[p])
            let call = s.calls[Int(k)]
            let giversHasEnded = !c.onlyItsOwnEndStopsAStart && s.connections[Int(home[p])].closed
            if c.startLooksBeforeItSpawns && (s.connections[x].closed || call.cancelled) || call.failed || giversHasEnded {
                if s.connections[x].closed && !c.aTurnAtAnEndedConnectionGoesOn {
                    say("call \(k) is not started: its connection has ended")
                } else {
                    m.calls[Int(k)].failed = true
                    now(settling(k))
                    say("call \(k) is not to run: it is over without a beginning")
                }
            } else {
                now([.spawn(k)])
                say("call \(k) is to run")
            }
        case .spawn(let k):
            let x = c.startsAtItsOwnConnection ? connectionOf[Int(k)] : home[p]
            if s.connections[Int(x)].stopped {
                m.calls[Int(k)].failed = true
                now(settling(k))
                say("the tasks have been stopped: call \(k) is over without a beginning")
            } else {
                m.calls[Int(k)].spawned = true
                m.calls[Int(k)].group = x
                m.procs[task(k)].todo = [.begin(k)]
                now([.noteTask(k)])
                say("starts the task of call \(k)")
            }
        case .noteTask(let k):
            let o = s.connections[Int(connectionOf[Int(k)])].owner
            guard o < 0 || o == Int8(p) else { return nil }
            m.calls[Int(k)].taskKnown = true
            if s.calls[Int(k)].cancelled && c.startLooksAgain { now([.askTask(k)] + (c.startSeesTheDead ? [.seeOut(k)] : [])) }
            say("writes the task of call \(k) down\(s.calls[Int(k)].cancelled ? ": it was cancelled meanwhile" : "")")
        case .askTask(let k):
            if !s.procs[task(k)].todo.isEmpty { m.procs[task(k)].asked = true }
            say("asks the task of call \(k) to stop")
        case .seeOut(let k):
            sees(&m, k)
            say("has somebody wait for the task of call \(k)")
        case .lookDead(let k):
            guard s.calls[Int(k)].spawned && s.procs[task(k)].todo.isEmpty else { return nil }
            if s.calls[Int(k)].died && !s.calls[Int(k)].settled { now(settling(k)) }
            say("call \(k)'s task \(s.calls[Int(k)].died ? "is dead" : "has ended")")

        // A call is over, however it ended.
        case .settle(let k):
            guard acquire(&m, p, connectionOf[Int(k)]) else { return nil }
            let call = s.calls[Int(k)]
            let closed = s.connections[Int(connectionOf[Int(k)])].closed
            var enter: [Act] = []
            // As `outcome` today: a call that did not finish is an error.
            let isError = call.failed || !call.finished && c.anUnfinishedCallIsAnError
            if !call.settled || !c.settlesOnce {
                m.calls[Int(k)].settled = true
                m.calls[Int(k)].ended += 1
                m.calls[Int(k)].failed = isError
                m.calls[Int(k)].answered = !isError && !call.cancelled && !closed
                let sent = (0..<Int8(nk)).filter { s.calls[Int($0)].pending && c.calls[Int($0)].answerOf == Int(k) }
                for j in sent.sorted(by: { (s.calls[Int($0)].arrival < s.calls[Int($1)].arrival) == c.callsToAnAnswerKeepTheirOrder }) {
                    m.calls[Int(j)].pending = false
                    // Its place among its connection's calls is this.
                    m.arrivals += 1
                    m.calls[Int(j)].order = m.arrivals
                    if isError && c.anErrorEndsWhatWasSentToIt || closed && c.settlingLooksAtTheEnd {
                        m.calls[Int(j)].failed = true
                        schedule(&m, p, [.start(j)])
                    } else {
                        enter += [.find(j), .admit(j)]
                    }
                }
            }
            var leave: [Act] = []
            if call.place >= 0 {
                m.calls[Int(k)].place = -1
                if c.whoIsOverAlwaysLeaves || !s.lines[Int(call.place)].waiting.isEmpty { leave = leaving(k, call.place) }
            }
            if c.leavesUnderItsConnectionsLock { now(leave) } else { schedule(&m, p, leave) }
            if c.entersUnderTheLock { now(enter) } else { schedule(&m, p, enter) }
            say("call \(k) is over\(m.calls[Int(k)].answered ? ", its answer leaves" : "")")

        // A call's method.
        case .begin(let k):
            if s.procs[p].asked {
                m.calls[Int(k)].failed = true
                m.procs[p].whole = 1
                m.procs[p].todo = settling(k)
                say("reads at its first turn that it was cancelled")
                break
            }
            m.calls[Int(k)].started += 1
            m.calls[Int(k)].code = .inside
            m.procs[p].todo = body(k)
            broken = begins(m, k)
            say("the method of call \(k) begins")
        case .awaitAnswer(let k, let i):
            if case .wait(_, let until) = c.calls[Int(k)].program[Int(i)], !isOver(s, until) { return nil }
            say("the answer that call \(k) waits for is there")
        case .awaitTurn(let k):
            guard lineOf(k) < 0 || s.lines[lineOf(k)].active == k else { return nil }
            goesOn(&m, k)
            say("call \(k) goes on")
        case .giveUp(let k):
            guard acquire(&m, p, connectionOf[Int(k)]) else { return nil }
            m.calls[Int(k)].code = .over
            m.calls[Int(k)].place = -1
            if s.calls[Int(k)].place >= 0 {
                let leave = leaving(k, s.calls[Int(k)].place)
                if c.leavesUnderItsConnectionsLock { now(leave) } else { schedule(&m, p, leave) }
            }
            say("call \(k) answers with a promise, and gives the line up")
        case .awaitValue(let k, let i):
            if case .promise(let until) = c.calls[Int(k)].program[Int(i)], !isOver(s, until) { return nil }
            say("the promise that call \(k) answered has its value")
        case .stand: return nil
        case .die(let k):
            m.calls[Int(k)].died = true
            m.calls[Int(k)].failed = true
            m.calls[Int(k)].code = .over
            m.procs[p].todo = []
            say("dies of a VM error, and no exit block runs")
        case .endBody(let k):
            m.calls[Int(k)].code = .over
            m.calls[Int(k)].finished = true
            m.procs[p].whole = 1
            m.procs[p].todo = settling(k)
            say("the method of call \(k) has ended")
        case .exitBlocks(let k):
            m.calls[Int(k)].code = .over
            m.calls[Int(k)].failed = true
            m.procs[p].whole = 1
            m.procs[p].todo = settling(k)
            say("the exit blocks of call \(k) have run")

        case .ask(let q):
            if !s.procs[Int(q)].todo.isEmpty { m.procs[Int(q)].asked = true }
            say("asks \(name(Int(q))) to end")
        case .kill(let k):
            guard s.calls[Int(k)].spawned else { return nil }
            if !s.procs[task(k)].todo.isEmpty {
                m.procs[task(k)] = Proc()
                m.calls[Int(k)].died = true
                m.calls[Int(k)].failed = true
                m.calls[Int(k)].code = .over
            }
            say("ends call \(k)'s Process where it stands\(s.procs[task(k)].todo.isEmpty ? ", which has ended" : "")")
        case .endFrame, .beginWhole, .endWhole: fatalError("no step")
        }
        return done()
    }

    func leaving(_ k: Int8, _ l: Int8) -> [Act] { [.leave(k, l)] + (c.theCountDropsTheLine ? [.uncount(l)] : []) }

    func goesOn(_ m: inout State, _ k: Int8) {
        m.calls[Int(k)].code = .inside
        m.calls[Int(k)].wait = -1
    }

    /// Somebody waits for the task of `k`. Only a task that can die is worth
    /// the Process: for any other it finds the end told.
    func sees(_ m: inout State, _ k: Int8) {
        guard dies[Int(k)] && m.procs[seer(k)].at == 0 && m.calls[Int(k)].spawned else { return }
        m.procs[seer(k)].at = 1
        m.procs[seer(k)].todo = [.lookDead(k), .endFrame]
    }

    func drops(_ m: inout State, _ l: Int) {
        let o = Int(m.lines[l].object)
        // A rule off: counted out twice.
        if o < 0 { return }
        if m.table[o] == Int8(l) { m.table[o] = -1 }
        // Its place is used again, unless a rule is off and a call may still
        // mean it.
        if c.findingCounts && c.theCountDropsTheLine && m.lines[l].isEmpty { m.lines[l] = Line() }
    }

    func losesTheRest(_ m: inout State, _ r: Int) {
        // The message in hand, when nothing of it was done yet.
        if m.procs[r].at > 0 {
            switch c.messages[r][Int(m.procs[r].at) - 1] {
            case .call(let k), .callAfterAnswer(let k, _), .callSentFor(let k, _): if m.calls[k].arrival == 0 { m.calls[k].gone = true }
            case .cancel: break
            }
        }
        for x in c.messages[r][Int(m.procs[r].at)...] {
            switch x {
            case .call(let k), .callAfterAnswer(let k, _), .callSentFor(let k, _): m.calls[k].gone = true
            case .cancel: break
            }
        }
        m.procs[r].at = Int8(c.messages[r].count)
    }

    /// What takes no step is passed by.
    func tidy(_ m: inout State, _ p: Int) {
        while let a = m.procs[p].todo.first {
            switch a {
            case .endFrame: m.procs[p].todo.removeFirst()
            case .endWhole:
                m.procs[p].todo.removeFirst()
                m.procs[p].whole -= 1
            case .awaitTurn(let k) where m.calls[Int(k)].code == .inside: m.procs[p].todo.removeFirst()
            default: return
            }
        }
        m.procs[p].whole = 0
        m.procs[p].asked = false
    }

    func threadSteps(_ s: State) -> [(thread: Int, step: Transition<State, Claim>)] {
        (0..<fairThreads).compactMap { p in step(s, p, labels: false).map { (p, $0) } }
    }

    func successors(_ s: State, labels: Bool) -> [Transition<State, Claim>] {
        (0..<fairThreads).compactMap { step(s, $0, labels: labels) }
    }

    // MARK: the claims

    func isInside(_ s: State, _ k: Int) -> Bool {
        switch s.calls[k].code {
        case .inside, .waiting, .exiting: true
        case .none, .over: false
        }
    }

    /// Whether `b` is in the object because `a` waits for what needs it.
    func waited(_ s: State, _ a: Int, _ b: Int) -> Bool {
        guard s.calls[a].code == .waiting || s.calls[a].code == .exiting else { return false }
        let n = needs(Int8(a), s.calls[a].wait)
        if n.contains(b) { return true }
        return n.contains { $0 != a && $0 != b && objectOf[$0] == objectOf[a] && isInside(s, $0) && waited(s, $0, b) }
    }

    /// `k` has its turn: whether it may be out of turn, since a call that
    /// stands aside needs it. Until that one has left the line, also when it was
    /// asked and its exit blocks have run.
    func isLetIn(_ m: inout State, _ l: Int, _ k: Int8) {
        m.calls[Int(k)].letIn = m.lines[l].aside.contains { needs($0, m.calls[Int($0)].wait).contains(Int(k)) }
        guard let last = m.lines[l].aside.last else { return }
        let needed = needs(last, m.calls[Int(last)].wait)
        m.calls[Int(k)].letInTooSoon = needed.contains(Int(k)) && needed.contains { j in
            j != Int(k) && objectOf[j] == objectOf[Int(k)]
                && (m.lines[l].waiting.contains(Int8(j)) && m.calls[j].entry < m.calls[Int(k)].entry || isPassed(m, j, Int(k)))
        }
    }

    /// In every state.
    func check(_ s: State) -> Violation<Claim>? {
        for a in 0..<nk where isInside(s, a) {
            for b in (a + 1)..<max(nk, a + 1) where objectOf[a] == objectOf[b] && isInside(s, b) {
                if !waited(s, a, b) && !waited(s, b, a) {
                    return Violation(claim: .oneInside, message: "calls \(a) and \(b) are inside object \(objectOf[a])")
                }
                if c.exitBlocksAlone && (s.calls[a].code == .exiting || s.calls[b].code == .exiting) {
                    return Violation(claim: .exitBlocksAlone, message: "the exit blocks of one of calls \(a) and \(b) run beside the other")
                }
            }
        }
        for l in s.lines.indices where s.lines[l].object >= 0 && !s.lines[l].isEmpty && s.table[Int(s.lines[l].object)] != Int8(l) {
            return Violation(claim: .oneLine, message: "a call is in a line of object \(s.lines[l].object) that the table does not have")
        }
        for k in 0..<nk {
            let call = s.calls[k]
            if call.started > 1 { return Violation(claim: .onceEach, message: "call \(k) has begun twice") }
            if call.answered && !call.finished { return Violation(claim: .runs, message: "call \(k) is answered, and did not come to its end") }
            if call.ended > 1 { return Violation(claim: .onceEach, message: "call \(k) has ended twice") }
        }
        for l in s.lines.indices where s.lines[l].object >= 0 {
            if let v = turn(s, l) { return v }
            for k in s.lines[l].waiting where s.connections[Int(connectionOf[Int(k)])].closed && !isInHand(s, k) {
                return Violation(claim: .endedStandsBehindNobody, message: "call \(k) waits in a line, and its connection has ended")
            }
        }
        return nil
    }

    /// Claim 2 in every state: nobody who may have the turn of line `l` is
    /// without it, unless the step that gives it is still to come (a rule off).
    func turn(_ s: State, _ l: Int) -> Violation<Claim>? {
        let line = s.lines[l]
        func lost(_ m: String) -> Violation<Claim> { Violation(claim: .noLostTurn, message: m) }
        if line.active >= 0 {
            let call = s.calls[Int(line.active)]
            if call.spawned || call.settled || isInHand(s, line.active) { return nil }
            return lost("call \(line.active) has the turn, and nobody is to start it")
        }
        if line.waiting.isEmpty && line.returning.isEmpty || s.procs.contains(where: { $0.todo.contains(.passTurn(Int8(l))) }) { return nil }
        guard let last = line.aside.last else { return lost("a call waits for object \(line.object), and nobody is inside") }
        if line.returning.contains(last) { return lost("call \(last) wants its place back, and nobody has it") }
        // What the line can tell; what is so is asked at the end, since a call
        // needed for one that was cancelled is so no more.
        let needed = known(last, s.calls[Int(last)].wait)
        if line.waiting.contains(where: { needed.contains(Int($0)) }) { return lost("a call waits that call \(last) needs, and nobody lets it in") }
        return nil
    }

    /// Whether somebody is to start call `k`, to take it out or to end it.
    func isInHand(_ s: State, _ k: Int8) -> Bool {
        s.connections[Int(connectionOf[Int(k)])].inbox.contains(k) || s.procs.contains {
            $0.todo.contains {
                switch $0 {
                case .start(k), .spawn(k), .takeOut(k), .evict(k), .settle(k), .leave(k, _): true
                default: false
                }
            }
        }
    }

    /// Whether `j` came before `k` by the same connection, still wants its
    /// turn, and could have had it.
    func isPassed(_ s: State, _ j: Int, _ k: Int) -> Bool {
        let a = s.calls[j], b = s.calls[k]
        guard connectionOf[j] == connectionOf[k], a.arrival > 0, a.code == .none, !a.spawned, !a.pending else { return false }
        if a.settled || a.unwanted || a.failed || a.gone || s.connections[Int(connectionOf[j])].closed { return false }
        if let x = c.calls[j].answerOf, x == c.calls[k].answerOf { return a.arrival < b.arrival }
        return a.order < b.order
    }

    /// As the method of `k` begins.
    func begins(_ s: State, _ k: Int8) -> Violation<Claim>? {
        let k = Int(k)
        if s.calls[k].settled { return Violation(claim: .onceEach, message: "call \(k) begins after its end") }
        // Asked of the method and not of `failed`, which the protocol sets.
        if let a = c.calls[k].answerOf, !s.calls[a].finished {
            return Violation(claim: .onceEach, message: "call \(k) begins, and call \(a), to whose answer it was sent, gave none")
        }
        if c.noneBeginsAfterTheEnd && s.connections[Int(connectionOf[k])].closed {
            return Violation(claim: .noneBeginsAfterTheEnd, message: "call \(k) begins, and its connection has ended")
        }
        if s.calls[k].letInTooSoon {
            return Violation(claim: .inOrder, message: "call \(k) is let in before one that entered earlier and is needed as much")
        }
        if s.calls[k].letIn { return nil }
        for j in 0..<nk where j != k && objectOf[j] == objectOf[k] {
            let other = s.calls[j]
            if other.code != .none || other.arrival == 0 || other.settled || other.unwanted || other.failed || other.gone { continue }
            if s.connections[Int(connectionOf[j])].closed { continue }
            if other.entry > 0 && other.entry < s.calls[k].entry {
                return Violation(claim: .inOrder, message: "call \(k) begins before call \(j), which entered the line before it")
            }
            if isPassed(s, j, k) {
                return Violation(claim: .inOrder, message: "call \(k) begins before call \(j), which arrived before it by the same connection")
            }
        }
        return nil
    }

    func terminalViolation(_ s: State) -> Violation<Claim>? {
        for p in s.procs.indices {
            switch s.procs[p].todo.first {
            case nil, .next, .awaitAnswer, .awaitValue, .awaitTurn, .stand, .lookDead: continue
            default: return Violation(claim: .nothingStands, message: "\(name(p)) waits for a lock that never comes free")
            }
        }
        // Only a call that has begun, and stands where its program says.
        let standing = (0..<nk).filter {
            s.calls[$0].arrival > 0 && !s.calls[$0].settled && !s.calls[$0].gone
                && !(c.mayStand.contains($0) && s.procs[nc + $0].todo.first == .stand)
        }
        for line in s.lines where line.object >= 0 && !line.waiting.isEmpty && line.active >= 0 && s.procs[task(line.active)].todo.isEmpty {
            return Violation(claim: .noLostTurn, message: "a call waits for object \(line.object), and nobody is inside")
        }
        for line in s.lines where line.object >= 0 && line.active < 0 {
            guard let last = line.aside.last else { continue }
            let needed = needs(last, s.calls[Int(last)].wait)
            if line.waiting.contains(where: { needed.contains(Int($0)) }) {
                return Violation(claim: .noLostTurn, message: "a call waits that call \(last) needs, and nobody lets it in")
            }
        }
        for k in 0..<nk where s.calls[k].settled && s.lines.contains(where: { $0.holds(Int8(k)) }) {
            return Violation(claim: .oneLine, message: "call \(k) is over and is still in the line of object \(objectOf[k])")
        }
        if let k = standing.first { return Violation(claim: .nothingStands, message: "call \(k) is never over") }
        for o in s.table.indices where s.table[o] >= 0 {
            let line = s.lines[Int(s.table[o])]
            if line.isEmpty { return Violation(claim: .oneLine, message: "the line of object \(o) is left behind") }
        }
        for k in 0..<nk where s.calls[k].settled && !isEndedByAnother(s, k) {
            if s.calls[k].started == 0 { return Violation(claim: .runs, message: "call \(k) never began, and nobody ended it") }
            if !s.calls[k].answered && !c.calls[k].program.contains(.fail) {
                return Violation(claim: .runs, message: "call \(k) is not answered, and nobody ended it")
            }
        }
        return nil
    }

    /// Whether a call need not run and be answered: its sender's doing, a
    /// death, or an error for the answer it was sent to (then it must not run:
    /// `begins`). One that fails by itself has to begin.
    func isEndedByAnother(_ s: State, _ k: Int) -> Bool {
        let call = s.calls[k]
        return call.arrival == 0 || call.gone || call.unwanted || call.died || s.connections[Int(connectionOf[k])].closed
            || (c.calls[k].answerOf.map { !s.calls[$0].finished } ?? false)
    }

    func isWitness(_ s: State) -> Bool {
        switch c.window {
        case nil: return false
        case .aTurnIsGivenAndItsConnectionEnds:
            return s.lines.contains { $0.active >= 0 && !s.calls[Int($0.active)].spawned && s.connections[Int(connectionOf[Int($0.active)])].closed }
        case .aTurnIsGivenAndItsCallIsCancelled:
            return s.lines.contains { $0.active >= 0 && !s.calls[Int($0.active)].spawned && s.calls[Int($0.active)].cancelled }
        case .whoGaveTheTurnIsAsked:
            return s.procs.contains { p in p.asked && p.todo.contains { if case .start(let k) = $0 { !s.calls[Int(k)].failed } else { false } } }
        case .foundAsItsLastCallLeaves:
            return s.lines.contains { $0.object >= 0 && $0.isEmpty && $0.users > 1 }
        case .theNeededCallIsThereFirst:
            return s.lines.contains { l in l.active >= 0 && l.waiting.contains { w in
                c.calls[Int(l.active)].program.contains { if case .wait(let n, _) = $0 { n.contains(Int(w)) } else { false } } } }
        case .aNeededCallEntersAsOneGoesBack:
            return (0..<nk).contains { a in
                guard s.calls[a].code == .waiting, s.calls[a].place >= 0,
                      !s.procs[nc + a].todo.contains(.awaitAnswer(Int8(a), s.calls[a].wait)) else { return false }
                let aside = s.lines[Int(s.calls[a].place)].aside
                return (needs(Int8(a), s.calls[a].wait) + (aside.last.map { needs($0, s.calls[Int($0)].wait) } ?? [])).contains {
                    s.calls[$0].arrival > 0 && s.calls[$0].entry == 0 && !s.calls[$0].settled
                }
            }
        case .askedAsItStepsBack:
            return s.procs.contains { p in p.asked && { if case .back? = p.todo.first { true } else { false } }() }
        case .aCallToAnAnswerIsPassed:
            return (0..<nk).contains { j in s.calls[j].pending && (0..<nk).contains { k in
                objectOf[k] == objectOf[j] && connectionOf[k] == connectionOf[j] && s.calls[k].arrival > s.calls[j].arrival && s.calls[k].started > 0
            } }
        case .itsConnectionEndsWhileItIsInside:
            return (0..<nk).contains { isInside(s, $0) && s.connections[Int(connectionOf[$0])].closed }
        }
    }
}

public typealias Report = ModelKit.Report<Claim>

public func explore(_ c: Configuration) -> Report { exploreModel(Model(c)) }
/// Whether a run can go on for ever (`FairCycles.swift`).
public func cycles(_ c: Configuration) -> FairCycleReport { fairCycles(Model(c)) }
