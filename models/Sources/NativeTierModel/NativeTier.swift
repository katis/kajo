// Publishing and unbinding native code under running workers
// (docs/models/native-tier.md, docs/modules/native-tier-core.md part 1).
//
// One entry E of the method-to-native side table (its line: `activate` and
// `group`), the units of code a publisher makes for the method the entry
// holds, two workers that send to the method, return into its frame and
// call the VM from its native code, and a stopper: a forwarding stop
// (`becomeForward`), the method's death in a final mark's stop, the
// entry's reuse by another method, and a retired unit's range given out
// again.
//
// A unit is modelled by two words the publisher writes with plain stores:
// its group record (here: which method's bytes it was compiled from) and a
// resume entry. Readers are plain loads, one step each, so a publication
// interleaves with them; a reader's later load is at an address computed
// from the value just loaded (ModelKit performs loads in program order).
//
// Memory: ModelKit's store-buffer model. Only the publisher stores. A stop
// happens only with every worker at a poll (`idle`, inside a wrapper, or
// done) and with the publisher not participating; what a stop writes
// reaches memory at once.
//
// What the code reading of 2026-12-08 fixed in the model: a frame's
// marker is a flag and names nothing of a unit, so no marker is modelled;
// after a wrapper native code reads the line again before it goes on
// (`nativeContinue`), so a worker a stop found inside a unit's shared
// function runs the rest of that function and then looks again.
//
// Claims:
//  1. no torn line: a frame that entered the method's native code finds
//     `group` non-empty at its next return, unless a stop emptied it;
//  2. whole before findable: a worker that reads a non-empty line reads
//     the unit's words as the publisher left them;
//  3. the code matches the method: a unit a worker enters or resumes in
//     was compiled from the method the entry holds now;
//  4. nothing freed is used: no worker enters, resumes in or is still
//     inside a unit whose range was given out again, no frame runs a
//     method that was freed, and the publisher reads no freed entry;
//  5. an entry is clean when another method takes it;
//  6. every thread finishes.
//
// Part 2b of docs/modules/native-tier-compile.md (2026-12-10): a request
// holds no root. It is an entry of a weak list, as a bound method is: the
// death stop clears the entry of a dead method, a forwarding stop rewrites
// it to the method it forwards to, and the publisher reads the entry only
// inside the participation in which it compares and publishes. The old
// form (a pending root from the request to the publication) stays as a
// configuration (`weakRequest` off), its control.
//
// Part 2c of docs/modules/native-tier-compile.md (2026-12-10): the compile
// thread (`compileThread`). A request names a method only. The publisher is
// the compiler: it reads the method's facts inside a participation of its
// own (the slot, then the entry's bytes, two steps), leaves, makes a unit at
// run time (the next unit slot, in no order fixed at the bind, and a span of
// the resume table from an allocator: the first free span, else the
// high-water mark), writes it and publishes as before. A unit's group
// record and code stay where they were made (code memory is not given out
// again in this part); its span is what goes back to the allocator after
// the code epoch and may go to any later unit, which then writes its own
// resume entry into the same words. A unit none of whose groups was
// published (the comparison dropped its request) gives its span back at
// once: no line ever named it, so no worker can be inside it.

import ModelKit

public enum Claim: Int, Hashable, Sendable, CaseIterable, CustomStringConvertible {
    case noTornLine, wholeBeforeFindable, codeMatchesMethod, nothingFreedIsUsed, cleanEntry, everyoneFinishes
    public var description: String {
        switch self {
        case .noTornLine: "1 no torn line"
        case .wholeBeforeFindable: "2 whole before findable"
        case .codeMatchesMethod: "3 the code matches the method"
        case .nothingFreedIsUsed: "4 nothing freed is used"
        case .cleanEntry: "5 an entry is clean when reused"
        case .everyoneFinishes: "6 every thread finishes"
        }
    }
}

public struct Configuration: Sendable {
    /// Sends each worker makes.
    public var rounds: [Int]
    /// Publications the publisher may ask for (one unit each).
    public var requests: Int
    /// One forwarding stop may happen (the entry then holds other bytes).
    public var forward = false
    /// The program may drop the method; it then dies in a final mark's stop.
    public var mayDie = false
    /// After the death another method takes the entry.
    public var reuseEntry = false
    /// Every store reaches memory at once (ModelKit's extension).
    public var sequentiallyConsistent = false

    // The rules, each on by default and off in one negative test.
    /// `group` is stored before `activate`.
    public var groupBeforeActivate = true
    /// The two line stores are release stores; off: relaxed.
    public var orderedPublish = true
    /// The unit's words are written before the line; off: after it.
    public var unitBeforeLine = true
    /// The publisher is a VM participant from its recheck to its leaving,
    /// so no stop falls in between.
    public var publisherParticipates = true
    /// The publisher compares the method's hash before the line stores.
    public var recheck = true
    /// The comparison is made at every publication. Off: only when the
    /// method epoch moved since the request (the brief's first form).
    public var recheckAlways = true
    /// The request holds a pending root on the method until it is bound
    /// (the old form, with `weakRequest` off; its control).
    public var rootUntilBound = true
    /// Part 2b: the request is an entry of a weak list, not a root. Off:
    /// the old form (`rootUntilBound` decides whether it holds a root).
    public var weakRequest = true
    /// Part 2b: the death stop clears a dead method's request entry, in
    /// the stop that finds it dead.
    public var deathClearsRequest = true
    /// Part 2b: the forwarding stop rewrites a request entry that names a
    /// forwarded method to the method it is forwarded to (as it rewrites a
    /// pending root, `forwardPendingRoots`). Off: the entry still names the
    /// forwarded method, whose entry the forward freed.
    public var forwardRewritesRequest = true
    /// Part 2b: the publisher reads the request's entry inside the
    /// participation in which it compares and publishes. Off: it reads the
    /// entry before it becomes a participant and uses what it read.
    public var readRequestInside = true
    /// The death stop empties the line of a dead bound method.
    public var weakBoundList = true
    /// A retired unit's range is given out only after every worker has
    /// reached a poll once more.
    public var epochBeforeReuse = true
    /// A method a frame names does not die (a modelling control: off, the
    /// model must see the frame).
    public var deathNeedsNoFrame = true
    /// Leaving participation is a full fence: the publisher's buffer is
    /// empty when it leaves.
    public var leaveIsAFence = true
    /// The epoch before a range's reuse counts a worker only at a point
    /// where no unit's code is under it: outside every wrapper (part 1 of
    /// the module, 2026-12-08). Off: module 6's epoch as it is, stored at
    /// every poll slow path and every park, wrappers' polls included, and
    /// every pause frees every pending block; a retirement stop then lets
    /// the range go at once, under a worker parked inside a wrapper that
    /// one of the unit's functions called.
    public var codeEpochOutsideWrappers = true
    /// Part 2c: the compile thread's form (a configuration, not a rule):
    /// a request names a method only; facts read in the publisher's own
    /// participation; units made at run time with spans from an allocator.
    public var compileThread = false
    /// Part 2c: the compile thread reads a method's facts (its request
    /// entry, then the entry's bytes) inside a participation. Off: both
    /// reads outside one, so a stop can fall between them.
    public var factsInside = true
    /// Part 2c's probe (not a rule): the explorer's witnesses are the
    /// states in which a later unit holds a span an earlier unit held.
    public var witnessSpanReuse = false

    public init(rounds: [Int], requests: Int) {
        self.rounds = rounds
        self.requests = requests
    }

    /// Two workers send, return and call the VM while one publication
    /// arrives.
    public static let publishOnly = Configuration(rounds: [2, 1], requests: 1)
    /// The same with one forwarding stop at any point and a second
    /// publication, which may be of the forwarded method.
    public static var publishAndForward: Configuration {
        var c = Configuration(rounds: [2, 1], requests: 2)
        c.forward = true
        return c
    }
    /// The method is dropped at any point, dies, and another method takes
    /// its entry and is published in turn.
    public static var publishAndDie: Configuration {
        var c = Configuration(rounds: [2, 1], requests: 2)
        c.mayDie = true
        c.reuseEntry = true
        return c
    }
    /// Part 2c: the three configurations with the compile thread.
    public static var compileOnly: Configuration {
        var c = publishOnly
        c.compileThread = true
        return c
    }
    public static var compileAndForward: Configuration {
        var c = publishAndForward
        c.compileThread = true
        return c
    }
    public static var compileAndDie: Configuration {
        var c = publishAndDie
        c.compileThread = true
        return c
    }
}

// MARK: - state

enum WorkerPC: UInt8, Hashable { case idle, entering, inFrame, resuming, inWrapper, done }
enum PublisherPC: UInt8, Hashable {
    case request, writeRecord, writeResume, take, enter, recheck, publishFirst, publishSecond, leave, done
    /// Part 2c: the compile thread's facts (enter, the slot, the bytes,
    /// leave) and the unit made at run time.
    case factsEnter, factsSlot, factsRead, factsLeave, lower
}

struct Worker: Hashable {
    var pc = WorkerPC.idle
    var rounds: Int8
    /// The unit a line load named (a register between two loads).
    var reg: Int8 = -1
    var hasFrame = false
    /// The unit whose code the frame runs, -1 when interpreted.
    var inUnit: Int8 = -1
    var enteredNative = false
    /// A stop emptied the line since the frame entered.
    var cleared = false
    var returned = false
    var wrapped = false
    /// The unit whose shared function is on the C stack under a wrapper.
    var onStack: Int8 = -1
}

struct Publisher: Hashable {
    var pc = PublisherPC.request
    var requestsLeft: Int8
    var unit: Int8 = -1
    var hash: Int8 = 0
    var epoch: Int8 = 0
    var participating = false
    /// Part 2b, `readRequestInside` off: the request's entry as read before
    /// the publisher became a participant (a method id, as `State.req`).
    var held: Int8 = 0
}

public struct State: Hashable {
    var mem: Memory
    var workers: [Worker]
    var pub: Publisher
    /// What the entry holds: 0 free, 1 the method, 2 the method it was
    /// forwarded to (other bytes), 3 another method in the reused entry.
    var content: Int8 = 1
    /// The program holds a reference to the method (it can be sent to).
    var reachable = true
    var rootHeld = false
    var bound = false
    var boundUnit: Int8 = -1
    /// 0 not made, 1 live, 2 retired, 3 its range given out again.
    var unitLife: [UInt8]
    /// Workers that have not reached a poll since the last retirement.
    var needs: [Bool]
    var methodEpoch: Int8 = 0
    var forwarded = false
    var dropped = false
    var died = false
    var reused = false
    /// Part 2b: the request's entry of the weak list: the method it names
    /// (1 the method, 2 the method it was forwarded to, 3 the method that
    /// took the entry after the death), 0 none or cleared. Method 1 after a
    /// forward lives in another entry F, which the forward freed.
    var req: Int8 = 0
    /// F, the forwarded method's own entry: 0 never freed, 1 freed, 2 taken
    /// by another object (not a method of the request's bytes).
    var fState: Int8 = 0
    /// Requests dropped because their entry was cleared (a dead method).
    var dead = false
    /// Part 2c: each unit's span of the resume table (-1 none yet), the
    /// unit that holds each span (-1 free), the spans ever used (the
    /// allocator's high-water mark) and the units made.
    var span: [Int8]
    var spanOwner: [Int8]
    var spansUsed: Int8 = 0
    var made: Int8 = 0
}

/// Where a request's entry leads (part 2b).
enum Names { case cleared, live, freed, other }

// MARK: - the model

let garbage = -1

struct Model: ExplorableModel {
    typealias Claim = NativeTierModel.Claim
    let c: Configuration
    let workerCount: Int
    let units: Int
    var publisher: Int { workerCount }

    init(_ c: Configuration) {
        self.c = c
        workerCount = c.rounds.count
        units = c.requests
    }

    // Memory layout: the line, then each unit's record and each span's
    // resume entry (unit u's span is u but with the compile thread).
    let activate = 0, group = 1
    func record(_ u: Int) -> Int { 2 + 2 * u }
    func resumeSlot(_ span: Int) -> Int { 3 + 2 * span }
    func resume(_ u: Int, _ s: State) -> Int { resumeSlot(Int(s.span[u])) }

    func initialState() -> State {
        var words = Array(repeating: garbage, count: 2 + 2 * units)
        words[activate] = 0
        words[group] = 0
        return State(mem: Memory(words: words, threads: workerCount + 1, sequentiallyConsistent: c.sequentiallyConsistent),
                     workers: c.rounds.map { Worker(rounds: Int8($0)) },
                     pub: Publisher(requestsLeft: Int8(c.requests)),
                     unitLife: Array(repeating: 0, count: units),
                     needs: Array(repeating: false, count: workerCount),
                     span: Array(repeating: -1, count: units),
                     spanOwner: Array(repeating: -1, count: units))
    }

    func fingerprint(_ s: State) -> UInt64 {
        var h = Hasher()
        s.hash(into: &h)
        return UInt64(bitPattern: Int64(h.finalize()))
    }

    func isWitness(_ s: State) -> Bool {
        // Part 2c's probe: a state in which a later unit holds a span an
        // earlier one held (the allocator's reuse is reached).
        if c.witnessSpanReuse { return (0..<units).contains { s.span[$0] >= 0 && Int(s.span[$0]) < $0 } }
        return s.workers.contains { $0.inUnit >= 0 }
    }

    var publishOrder: Order { c.orderedPublish ? .release : .relaxed }

    /// The publisher's steps in order, by the configuration.
    func next(_ pc: PublisherPC) -> PublisherPC {
        let enter: PublisherPC = c.weakRequest && !c.readRequestInside ? .take : .enter
        if c.compileThread {
            // The facts first, then the unit made; then as below from the
            // unit's words on.
            switch pc {
            case .request: return .factsEnter
            case .factsEnter: return .factsSlot
            case .factsSlot: return .factsRead
            case .factsRead: return .factsLeave
            case .factsLeave: return .lower
            case .lower: return c.unitBeforeLine ? .writeRecord : enter
            default: break
            }
        }
        if c.unitBeforeLine {
            switch pc {
            case .request: return .writeRecord
            case .writeRecord: return .writeResume
            case .writeResume: return enter
            case .take: return .enter
            case .enter: return .recheck
            case .recheck: return .publishFirst
            case .publishFirst: return .publishSecond
            case .publishSecond: return .leave
            case .leave, .done: return .request
            case .factsEnter, .factsSlot, .factsRead, .factsLeave, .lower: return .request
            }
        }
        switch pc {
        case .request: return enter
        case .take: return .enter
        case .enter: return .recheck
        case .recheck: return .publishFirst
        case .publishFirst: return .publishSecond
        case .publishSecond: return .writeRecord
        case .writeRecord: return .writeResume
        case .writeResume: return .leave
        case .leave, .done: return .request
        case .factsEnter, .factsSlot, .factsRead, .factsLeave, .lower: return .request
        }
    }

    /// Part 2b: where a request entry naming method `id` leads now.
    func names(_ id: Int8, _ s: State) -> Names {
        if id == 0 { return .cleared }
        if id == 1 && s.forwarded { return s.fState == 1 ? .freed : .other }
        if s.content == id { return .live }
        return s.content == 0 ? .freed : .other
    }

    func retire(_ n: inout State, _ u: Int) {
        n.unitLife[u] = 2
        n.needs = n.workers.map { $0.pc != .done && c.codeEpochOutsideWrappers }
    }

    func stopEnabled(_ s: State) -> Bool {
        if s.pub.participating { return false }
        return s.workers.allSatisfy { $0.pc == .idle || $0.pc == .inWrapper || $0.pc == .done }
    }

    /// A stop empties the line in memory and tells every frame so.
    func emptyLine(_ n: inout State) {
        n.mem.words[activate] = 0
        n.mem.words[group] = 0
        for w in 0..<workerCount where n.workers[w].hasFrame { n.workers[w].cleared = true }
    }

    func successors(_ s: State, labels: Bool) -> [Transition<State, Claim>] {
        var out: [Transition<State, Claim>] = []
        func add(_ l: @autoclosure () -> String, _ n: State, _ v: Violation<Claim>? = nil) {
            out.append(Transition(label: labels ? l() : "", next: n, violation: v))
        }
        func bad(_ claim: Claim, _ m: String) -> Violation<Claim> { Violation(claim: claim, message: m) }

        // The publisher's store buffer.
        for i in s.mem.drainable(publisher) {
            var n = s
            let e = n.mem.drain(publisher, i)
            add("P drains [\(e.address)] := \(e.value) (\(e.order))", n)
        }

        // The workers.
        for w in 0..<workerCount {
            let wk = s.workers[w]
            var n = s
            /// The checks of a worker that goes into unit `u`'s code, and
            /// the violation if one fails.
            func into(_ u: Int, _ what: String) -> Violation<Claim>? {
                if s.unitLife[u] == 3 { return bad(.nothingFreedIsUsed, "W\(w) \(what) unit \(u), whose range was given out again") }
                let r = s.mem.load(w, record(u), .relaxed)!
                let q = s.mem.load(w, resume(u, s), .relaxed)!
                if r == garbage || q == garbage { return bad(.wholeBeforeFindable, "W\(w) \(what) unit \(u) before its words were written") }
                // Part 2c: the span names another unit (a later unit took it).
                if q != u + 1 { return bad(.nothingFreedIsUsed, "W\(w) \(what) unit \(u) through a span that names unit \(q - 1)") }
                if s.content == 0 { return bad(.nothingFreedIsUsed, "W\(w) \(what) the code of a method that was freed") }
                if r != Int(s.content) { return bad(.codeMatchesMethod, "W\(w) \(what) unit \(u), compiled from method \(r), for an entry that holds method \(s.content)") }
                return nil
            }
            switch wk.pc {
            case .done:
                break
            case .idle:
                if wk.rounds > 0 && s.reachable {
                    let v = s.mem.load(w, activate, .relaxed)!
                    if v == 0 {
                        n.workers[w].hasFrame = true
                        n.workers[w].inUnit = -1
                        n.workers[w].enteredNative = false
                        n.workers[w].cleared = false
                        n.workers[w].returned = false
                        n.workers[w].wrapped = false
                        n.workers[w].pc = .inFrame
                        add("W\(w) sends: activate is empty, the frame runs interpreted", n)
                    } else {
                        n.workers[w].reg = Int8(v - 1)
                        n.workers[w].pc = .entering
                        add("W\(w) sends: activate names unit \(v - 1)", n)
                    }
                } else {
                    n.workers[w].pc = .done
                    n.needs[w] = false
                    add("W\(w) is done", n)
                }
            case .entering:
                let u = Int(wk.reg)
                if let v = into(u, "enters") { add("W\(w) enters unit \(u)", n, v); continue }
                n.workers[w].hasFrame = true
                n.workers[w].inUnit = Int8(u)
                n.workers[w].enteredNative = true
                n.workers[w].cleared = false
                n.workers[w].returned = false
                n.workers[w].wrapped = false
                n.workers[w].reg = -1
                n.workers[w].pc = .inFrame
                add("W\(w) enters unit \(u)'s activation", n)
            case .inFrame:
                if s.content == 0 {
                    add("W\(w) runs its frame", n, bad(.nothingFreedIsUsed, "W\(w)'s frame runs a method that was freed"))
                    continue
                }
                if !wk.returned {
                    // A callee returns into the frame: the caller's group.
                    var m = s
                    m.workers[w].returned = true
                    let v = s.mem.load(w, group, .relaxed)!
                    if v == 0 {
                        if wk.enteredNative && !wk.cleared && wk.inUnit >= 0 {
                            add("W\(w) returns into its frame: group is empty", m,
                                bad(.noTornLine, "W\(w) entered through activate and found group empty with no stop in between"))
                        } else {
                            m.workers[w].inUnit = -1
                            add("W\(w) returns into its frame: group is empty, it goes on interpreted", m)
                        }
                    } else {
                        m.workers[w].reg = Int8(v - 1)
                        m.workers[w].pc = .resuming
                        add("W\(w) returns into its frame: group names unit \(v - 1)", m)
                    }
                }
                if !wk.wrapped {
                    var m = s
                    m.workers[w].wrapped = true
                    m.workers[w].onStack = wk.inUnit
                    m.workers[w].pc = .inWrapper
                    m.needs[w] = false
                    add("W\(w) calls the VM from its frame (a poll\(wk.inUnit >= 0 ? ", unit \(wk.inUnit)'s shared function on its stack" : ""))", m)
                }
                n.workers[w].hasFrame = false
                n.workers[w].inUnit = -1
                n.workers[w].enteredNative = false
                n.workers[w].rounds -= 1
                n.workers[w].pc = .idle
                n.needs[w] = false
                add("W\(w)'s frame returns", n)
            case .resuming:
                let u = Int(wk.reg)
                if let v = into(u, "resumes in") { add("W\(w) resumes in unit \(u)", n, v); continue }
                n.workers[w].inUnit = Int8(u)
                n.workers[w].reg = -1
                n.workers[w].pc = .inFrame
                add("W\(w) resumes in unit \(u)", n)
            case .inWrapper:
                if wk.onStack >= 0 && s.unitLife[Int(wk.onStack)] == 3 {
                    add("W\(w) returns from the VM", n,
                        bad(.nothingFreedIsUsed, "W\(w) returns from the VM into unit \(wk.onStack)'s shared function, whose range was given out again"))
                    continue
                }
                n.workers[w].onStack = -1
                let v = s.mem.load(w, group, .relaxed)!
                if v == 0 {
                    n.workers[w].inUnit = -1
                    n.workers[w].pc = .inFrame
                    add("W\(w) returns from the VM: group is empty, it goes on interpreted", n)
                } else {
                    n.workers[w].reg = Int8(v - 1)
                    n.workers[w].pc = .resuming
                    add("W\(w) returns from the VM: group names unit \(v - 1)", n)
                }
            }
        }

        // The publisher.
        do {
            let p = s.pub
            var n = s
            switch p.pc {
            case .done:
                break
            case .request:
                // The publisher may stop asking at any time.
                var stop = s
                stop.pub.pc = .done
                add("P asks for nothing more", stop)
                if c.compileThread && p.requestsLeft > 0 && s.reachable && s.content != 0 && !s.bound {
                    // Part 2c: the request names the method only.
                    n.pub.requestsLeft -= 1
                    n.req = s.content
                    n.pub.pc = next(.request)
                    add("P takes a request: a weak entry names method \(s.content)", n)
                } else if p.requestsLeft > 0 && s.reachable && s.content != 0 && !s.bound {
                    let u = units - Int(p.requestsLeft)
                    n.span[u] = Int8(u)
                    n.pub.requestsLeft -= 1
                    n.pub.unit = Int8(u)
                    n.pub.hash = s.content
                    n.pub.epoch = s.methodEpoch
                    n.rootHeld = !c.weakRequest && c.rootUntilBound
                    if c.weakRequest { n.req = s.content }
                    n.unitLife[u] = 1
                    n.pub.pc = next(.request)
                    add("P takes a request for method \(s.content): its bytes read\(c.weakRequest ? ", a weak entry names it" : c.rootUntilBound ? ", a pending root held" : ""), unit \(u) reserved", n)
                }
            case .writeRecord:
                n.mem.store(publisher, record(Int(p.unit)), Int(p.hash), .relaxed)
                n.pub.pc = next(.writeRecord)
                add("P writes unit \(p.unit)'s group record (compiled from method \(p.hash))", n)
            case .writeResume:
                n.mem.store(publisher, resume(Int(p.unit), s), Int(p.unit) + 1, .relaxed)
                n.pub.pc = next(.writeResume)
                add("P writes unit \(p.unit)'s resume entry", n)
            case .factsEnter:
                n.pub.participating = c.factsInside
                n.pub.pc = next(.factsEnter)
                add(c.factsInside ? "P becomes a participant to read the facts" : "P reads the facts without participating", n)
            case .factsSlot:
                n.pub.held = s.req
                n.pub.pc = next(.factsSlot)
                add("P reads the request's entry for the facts (method \(s.req))", n)
            case .factsRead:
                func drop(_ why: String, dead: Bool = false) {
                    n.pub.participating = false
                    n.req = 0
                    if dead { n.dead = true }
                    n.pub.pc = .request
                    add("P \(why): the request is dropped, no unit made", n)
                }
                switch names(p.held, s) {
                case .cleared: drop("finds the request's entry cleared for the facts (its method died)", dead: true)
                case .freed:
                    add("P reads the facts", n, bad(.nothingFreedIsUsed, "the compile thread reads the facts of an entry that was freed (its request named method \(p.held))"))
                case .other: drop("reads the facts of the object the request's entry leads to: not the method")
                case .live:
                    n.pub.hash = s.content
                    n.pub.epoch = s.methodEpoch
                    n.pub.pc = next(.factsRead)
                    add("P reads method \(s.content)'s facts", n)
                }
            case .factsLeave:
                n.pub.participating = false
                n.pub.pc = next(.factsLeave)
                add("P leaves to lower", n)
            case .lower:
                // The next unit slot and a span: the first free one, else
                // the high-water mark.
                let u = Int(s.made)
                var sp = -1
                for k in 0..<Int(s.spansUsed) where s.spanOwner[k] == -1 { sp = k; break }
                if sp < 0 { sp = Int(s.spansUsed); n.spansUsed += 1 }
                n.made += 1
                n.span[u] = Int8(sp)
                n.spanOwner[sp] = Int8(u)
                n.unitLife[u] = 1
                n.pub.unit = Int8(u)
                n.pub.pc = next(.lower)
                add("P lowers method \(p.hash)'s facts into unit \(u), span \(sp)\(sp < Int(s.spansUsed) ? " (given out again)" : "")", n)
            case .take:
                n.pub.held = s.req
                n.pub.pc = next(.take)
                add("P reads the request's entry (method \(s.req)) before it becomes a participant", n)
            case .enter:
                n.pub.participating = c.publisherParticipates
                n.pub.pc = next(.enter)
                add(c.publisherParticipates ? "P becomes a participant" : "P goes on without participating", n)
            case .recheck:
                let compares = c.recheck && (c.recheckAlways || s.methodEpoch != p.epoch)
                func drop(_ why: String, dead: Bool = false) {
                    n.pub.participating = false
                    n.rootHeld = false
                    n.req = 0
                    if dead { n.dead = true }
                    if c.compileThread {
                        // Part 2c: a unit with no group published gives its
                        // span back at once (the trap over it, by the
                        // publisher's own store).
                        let u = Int(p.unit)
                        n.unitLife[u] = 3
                        n.spanOwner[Int(s.span[u])] = -1
                        n.mem.store(publisher, resume(u, s), garbage, .relaxed)
                    } else {
                        n.unitLife[Int(p.unit)] = 2
                    }
                    n.pub.unit = -1
                    n.pub.pc = .request
                    add("P \(why): the request is dropped\(c.compileThread ? ", its unit's span given back at once" : "")", n)
                }
                if c.weakRequest {
                    // Part 2b: the method is the request entry's, read here
                    // (or, with the rule off, what was read before entering).
                    let id = c.readRequestInside ? s.req : p.held
                    switch names(id, s) {
                    case .cleared:
                        drop("finds the request's entry cleared (its method died)", dead: true)
                    case .freed:
                        add("P reads the request's method", n, bad(.nothingFreedIsUsed, "the publisher reads an entry that was freed (its request named method \(id))"))
                    case .other:
                        if compares { drop("compares the hash of the object the request's entry leads to: another") }
                        else { add("P publishes without comparing", n, bad(.codeMatchesMethod, "the publisher publishes method \(p.hash)'s code for an entry that holds another object")) }
                    case .live:
                        if compares && s.content != p.hash {
                            drop("compares the method's hash: it changed")
                        } else {
                            n.pub.pc = next(.recheck)
                            add(compares ? "P reads the request's method and compares its hash: the same" : "P reads the request's method and does not compare its hash", n)
                        }
                    }
                    break
                }
                if compares {
                    if s.content == 0 {
                        add("P compares the method's hash", n, bad(.nothingFreedIsUsed, "the publisher reads the bytes of an entry that was freed"))
                        break
                    }
                    if s.content != p.hash {
                        n.pub.participating = false
                        n.rootHeld = false
                        n.unitLife[Int(p.unit)] = 2
                        n.pub.unit = -1
                        n.pub.pc = .request
                        add("P compares the method's hash: it changed, the request is dropped", n)
                        break
                    }
                }
                n.pub.pc = next(.recheck)
                add(compares ? "P compares the method's hash: the same" : "P does not compare the method's hash", n)
            case .publishFirst, .publishSecond:
                let first = p.pc == .publishFirst
                let word = (first == c.groupBeforeActivate) ? group : activate
                n.mem.store(publisher, word, Int(p.unit) + 1, publishOrder)
                n.pub.pc = next(p.pc)
                add("P stores line.\(word == group ? "group" : "activate") := unit \(p.unit) (\(publishOrder))", n)
            case .leave:
                if c.leaveIsAFence && !s.mem.isDrained(publisher) { break }
                n.bound = true
                n.boundUnit = p.unit
                n.rootHeld = false
                n.req = 0
                n.pub.participating = false
                n.pub.unit = -1
                n.pub.pc = .request
                add("P adds the method to the bound list, lets its root go and leaves", n)
            }
        }

        // The program and the stopper.
        if c.mayDie && !s.dropped && s.reachable && s.content != 0 {
            var n = s
            n.dropped = true
            n.reachable = false
            add("the program drops its last reference to the method", n)
        }
        if stopEnabled(s) {
            if c.forward && !s.forwarded && s.content == 1 {
                var n = s
                n.forwarded = true
                n.content = 2
                n.methodEpoch += 1
                n.fState = 1
                // Part 2b: the request's entry follows the forward (or, with
                // the rule off, still names method 1, now in the freed F).
                if c.weakRequest && c.forwardRewritesRequest && s.req == 1 { n.req = 2 }
                emptyLine(&n)
                if s.bound {
                    n.bound = false
                    n.boundUnit = -1
                    retire(&n, Int(s.boundUnit))
                }
                add("STOP forward: the entry holds other bytes, the line is emptied\(s.bound ? ", unit \(s.boundUnit) retired" : "")", n)
            }
            let framed = s.workers.contains { $0.hasFrame }
            if c.mayDie && s.dropped && !s.died && s.content != 0 && !s.reachable && !s.rootHeld
                && (!framed || !c.deathNeedsNoFrame) {
                var n = s
                n.died = true
                n.content = 0
                // Part 2b: the dead method's request entry is cleared.
                if c.weakRequest && c.deathClearsRequest && s.req != 0 && s.req == s.content { n.req = 0 }
                if s.bound && c.weakBoundList {
                    emptyLine(&n)
                    n.bound = false
                    n.boundUnit = -1
                    retire(&n, Int(s.boundUnit))
                }
                add("STOP final mark: the method is dead\(s.bound && c.weakBoundList ? ", its line is emptied and unit \(s.boundUnit) retired" : "")", n)
            }
        }
        if s.fState == 1 {
            var n = s
            n.fState = 2
            add("another object takes the forwarded method's freed entry", n)
        }
        if c.reuseEntry && s.died && !s.reused && s.content == 0 {
            var n = s
            n.reused = true
            n.content = 3
            n.reachable = true
            if s.mem.words[activate] != 0 || s.mem.words[group] != 0 {
                add("another method takes the entry", n, bad(.cleanEntry, "another method takes an entry whose line is not empty"))
            } else {
                add("another method takes the entry", n)
            }
        }
        for u in 0..<units where s.unitLife[u] == 2 {
            if c.epochBeforeReuse && s.needs.contains(true) { continue }
            var n = s
            n.unitLife[u] = 3
            if c.compileThread {
                // Part 2c: the span goes back to the allocator; the code
                // and the group record stay mapped.
                n.mem.words[resume(u, s)] = garbage
                n.spanOwner[Int(s.span[u])] = -1
                add("unit \(u)'s span \(s.span[u]) goes back to the allocator", n)
            } else {
                n.mem.words[record(u)] = garbage
                n.mem.words[resume(u, s)] = garbage
                add("unit \(u)'s range is given out again", n)
            }
        }
        return out
    }

    func terminalViolation(_ s: State) -> Violation<Claim>? {
        for (w, wk) in s.workers.enumerated() where wk.pc != .done {
            return Violation(claim: .everyoneFinishes, message: "W\(w) never finished (\(wk.pc))")
        }
        if s.pub.pc != .done {
            return Violation(claim: .everyoneFinishes, message: "the publisher never finished (\(s.pub.pc))")
        }
        return nil
    }
}

public typealias Report = ModelKit.Report<Claim>
public typealias Trace = ModelKit.Trace<Claim>

public func explore(_ c: Configuration, stopAtFirstViolation: Bool = false) -> Report {
    exploreModel(Model(c), stopAtFirstViolation: stopAtFirstViolation)
}
