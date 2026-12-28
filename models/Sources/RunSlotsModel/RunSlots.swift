// The run slots' count of runners away in C and the watcher's wakes
// (calling C, part 4b: docs/modules/ffi-parallel-calls.md, docs/models/
// run-slots.md). Part 3's follow-up (F2) made each wake a store-then-load
// pair with seq_cst on both sides: a runner that goes away stores the count
// and then loads the ready hint and the watcher's "awake"; a producer of
// work (`makeReadyLocked`) stores the hint and then loads the count; the
// watcher, before it sleeps, stores "asleep" and then evaluates again. Part
// 4b takes the count's read-modify-write off the fast way: there the
// runner's own word (`WorkerShared.away`, stored "away" seq_cst before the
// flag's load) is the store of the pair, and every reader of the count
// reads the count (the calls made the mutex way still keep it, under the
// safepoint mutex) plus the runners' words.
//
// Threads: runners (each makes one call that goes away and, in some
// configurations, comes back), a producer that makes one Process ready
// under the scheduler lock, and the watcher. A call that lasts is the case
// of interest: work waits beside it and only the watcher can give it a
// runner. The scheduler lock is a mutex (a full fence, sequentially
// consistent state under it); the words are the memory model's.
//
// Claim:
//  1. no lost wake: when nothing can move, if a runner is away in C and
//     work is ready, the watcher has seen it (it is awake and has looked).
//
// Calling C, part 4e (docs/modules/ffi-call-slices.md): a runner may make
// calls back to back (`calls`: it comes back and goes away again), the
// watcher keeps looking after its first look (`looks`), and W's rule
// (`waitedLooks`): at a look that finds work ready and every runner away,
// a count goes up (a look with no work ready sets it back to 0; one that
// finds a runner inside only does not count); at `waitedLooks` such looks,
// at a look that finds every runner away, the watcher acts as for a call
// seen twice: a spare takes the work (the ready hint is cleared under the
// lock). The probe `witnessWaitedAct`
// counts the states in which the watcher acted for waited work while a
// runner still had a call to make: reachable with the rule, never without
// it (the start's watcher acts only for one call seen at two looks, which
// calls back to back never are).
//
// The watcher's count across its sleep (docs/modules/
// watcher-count-across-sleep.md): between two looks the watcher evaluates
// again, as the code does at the top of each pass, and sleeps when no runner
// is away at that moment, whatever waits. When W's count ends is a rule of
// its own (`CountEnds`), and the work may be taken by a runner between two
// calls and made anew (`takes`, `works`). Two claims more, read only with
// W's rule on, each against a count the model keeps beside the watcher's
// own (`trueLooks`):
//  2. waited work gets a runner: at a look that is at least the
//     `waitedLooks`th, since the queue was last empty or the watcher last
//     acted, to find work ready and every runner away, the watcher acts;
//  3. no runner early: when the watcher acts for waited work, that many
//     looks found this work ready (since the queue was last empty). Read
//     with `claimNotEarly`: the code does not hold it, by choice.
//
// Not modelled: the cap (`holders - away < cap`: who may dequeue is
// throughput, not a wake), the outside signals' head (the same pair as the
// ready hint, with `pushExternal` in place of `makeReadyLocked`), the
// watcher's second look at one call, a runner's own budget check (it never
// takes the work itself here), and the stop's side of the worker's word
// (the young-collection model's fast way).

import ModelKit

public enum Claim: Int, Hashable, Sendable, CaseIterable, CustomStringConvertible {
    case noLostWake, waitedWorkGetsARunner, notEarly
    public var description: String {
        switch self {
        case .noLostWake: "1 no lost wake"
        case .waitedWorkGetsARunner: "2 waited work gets a runner"
        case .notEarly: "3 no runner early"
        }
    }
}

/// How a runner's call goes away.
public enum Way: UInt8, Hashable, Sendable {
    /// Part 4a's fast way: the worker's word "away" (seq_cst); part 4b:
    /// no count.
    case fastWord
    /// Part 4a's fast way as the start had it: the word and the count's
    /// read-modify-write.
    case fastCount
    /// The mutex way: the count's read-modify-write (under the safepoint
    /// mutex, a full fence).
    case mutexCount
}

/// When W's count of looks ends (beside an act, which always ends it).
public enum CountEnds: UInt8, Hashable, Sendable, CaseIterable {
    /// At every sleep of the watcher, and at a look that finds no work: the
    /// code from 3784c358 until the count was kept (the broken variant).
    case atEverySleep
    /// At a sleep with no work waiting, and at a look that finds none: the
    /// code.
    case whenNoWorkIsSeen
    /// At a look that finds no work only: a sleep never ends it.
    case atALookOnly
    /// No count: the time since the watcher first saw the work wait, read
    /// at a look, forgotten when the watcher sees none (at a look or at its
    /// sleep).
    case timeSinceSeen
    /// As `whenNoWorkIsSeen`, and when the queue was emptied since the last
    /// look: a word more, which every dequeue that empties the queue
    /// writes under the scheduler lock. Not in the code.
    case whenTheQueueWasEmptied
}

public struct Configuration: Sendable {
    /// Each runner's way; one runner a call.
    public var ways: [Way]
    /// Runners whose call comes back (after it went away), by index.
    public var returns: Set<Int> = []
    /// The rules, each on by default and off in one negative test.
    /// The runner's store of its word is seq_cst (off: release).
    public var wordSeqCst = true
    /// Every reader of the count also reads the runners' words (off: the
    /// count alone, part 4a's readers with part 4b's runner).
    public var readersReadWords = true
    /// The runner loads the hint and "awake" after its store (off: it
    /// never wakes the watcher itself).
    public var runnerLoads = true
    /// The watcher evaluates again after storing "asleep" (F2).
    public var watcherRechecks = true
    /// The watcher's store of "asleep" is seq_cst (off: relaxed).
    public var asleepSeqCst = true
    public var sequentiallyConsistent = false
    /// Part 4e: calls each runner makes (each after the last came back,
    /// for a runner in `returns`).
    public var calls = 1
    /// Part 4e: looks the watcher takes after its first (0: it stops at
    /// its first look, as before).
    public var looks = 0
    /// Part 4e, W's rule: the watcher acts after this many looks, since
    /// work was last seen not ready, that found work ready and every runner
    /// away (0: the rule off, the start's watcher).
    public var waitedLooks = 0
    /// The probe (not a rule): witnesses are the states in which the
    /// watcher acted for waited work while a runner had a call to make.
    public var witnessWaitedAct = false
    /// Part 4e: the last of a runner's calls stays in C (claim 1 is read
    /// beside it: a call that stands at the end).
    public var lastStands = false
    /// When W's count ends.
    public var countEnds = CountEnds.whenNoWorkIsSeen
    /// Times a runner takes the work itself between two calls (its own
    /// Process waits, or another runner's budget check; the queue is empty
    /// after it).
    public var takes = 0
    /// Processes the producer makes ready, one after another.
    public var works = 1
    /// Claim 3 is read.
    public var claimNotEarly = false
    /// `timeSinceSeen`: time may pass this many times beside the watcher's
    /// own waits.
    public var freeTicks = 0

    public init(ways: [Way]) { self.ways = ways }

    /// Part 4e: one runner on the fast way makes three calls back to back
    /// (each comes back), work is made ready, and the watcher keeps looking
    /// (four looks after its first) with W's rule at two looks.
    public static var loopingCalls: Configuration {
        var c = Configuration(ways: [.fastWord])
        c.returns = [0]
        c.calls = 3
        c.looks = 4
        c.waitedLooks = 2
        c.witnessWaitedAct = true
        c.lastStands = true
        return c
    }

    /// The watcher's count across its sleep: the same with the work taken
    /// once between two calls and made ready a second time.
    public static var workTakenAndMadeAgain: Configuration {
        var c = loopingCalls
        c.takes = 1
        c.works = 2
        return c
    }

    /// Part 4b: two runners on the fast way, no count.
    public static let fastTwo = Configuration(ways: [.fastWord, .fastWord])
    /// One fast and one mutex way, the mutex one comes back.
    public static var mixed: Configuration {
        var c = Configuration(ways: [.fastWord, .mutexCount])
        c.returns = [1]
        return c
    }
    /// The start's fast way (the word and the count).
    public static let fastCountTwo = Configuration(ways: [.fastCount, .fastCount])
    /// Two fast runners, one comes back.
    public static var fastOneReturns: Configuration {
        var c = Configuration(ways: [.fastWord, .fastWord])
        c.returns = [1]
        return c
    }
}

/// Addresses: the ready hint, the watcher's "awake", the count, then one
/// word per runner.
enum A {
    static let ready = 0
    static let awake = 1
    static let count = 2
    static func word(_ r: Int) -> Int { 3 + r }
}

public struct State: Hashable {
    var memory: Memory
    /// Runner program counters: 0 leave (the word, or the mutex way's
    /// count), 8 the start's fast way's count, 1 load the hint, 2 load
    /// awake, 3 take the lock, 4 evaluate and wake under it, 6 unlock, 5 in
    /// C, 7 back, 9 took the work under the lock (it unlocks).
    var runner: [UInt8]
    /// What the runner loaded (the hint, then awake).
    var seenReady: [Bool]
    /// Producer: 0 take the lock, 1 store the hint, 2 read the count, 3
    /// wake, 4 unlock, 5 done.
    var producer: UInt8 = 0
    var producerSaw = false
    /// Watcher: 0 take the lock, 1 evaluate, 2 store asleep, 3 evaluate
    /// again, 4 wait (unlock), 5 asleep, 6 woken (take the lock), 7 looked,
    /// 8 a look of part 4e under the lock, 9 awake with the lock let go
    /// (the code reads the calls there) before such a look. With no later
    /// looks (`looks` 0) the first look ends the watcher's run at 7.
    var watcher: UInt8 = 0
    /// Part 4e: calls each runner has still to make after the one it is
    /// in; the watcher's later looks taken; its count of looks that found
    /// work ready and every runner away; whether it acted for
    /// waited work (a spare took it).
    var callsLeft: [UInt8] = []
    var looksTaken: UInt8 = 0
    var waited: UInt8 = 0
    var acted = false
    /// The model's own count (claims 2 and 3): looks that found work ready
    /// and every runner away since the queue was last empty or the watcher
    /// last acted.
    var trueLooks: UInt8 = 0
    /// Works the producer has still to make after this one; takes left.
    var worksLeft: UInt8 = 0
    var takesLeft: UInt8 = 0
    /// `whenTheQueueWasEmptied`: the word.
    var emptied = false
    /// `timeSinceSeen`: the clock, when the watcher first saw the work
    /// (-1: it sees none), when the queue last became not empty.
    var clock: Int8 = 0
    var seenAt: Int8 = -1
    var readyAt: Int8 = 0
    var ticksLeft: UInt8 = 0
    /// The scheduler lock's holder (-1 free; runners 0..., the producer
    /// R, the watcher R + 1).
    var lock: Int8 = -1
}

struct Model: ExplorableModel {
    typealias Claim = RunSlotsModel.Claim
    let c: Configuration
    var runners: Int { c.ways.count }
    var producerThread: Int { runners }
    var watcherThread: Int { runners + 1 }

    init(_ c: Configuration) { self.c = c }

    /// The watcher starts awake (it was woken, or has just looked): the
    /// state F2's lost wake starts from (a runner that reads it awake does
    /// not wake it).
    func initialState() -> State {
        var words = Array(repeating: 0, count: 3 + runners)
        words[A.awake] = 1
        var s = State(memory: Memory(words: words, threads: runners + 2, sequentiallyConsistent: c.sequentiallyConsistent),
                      runner: Array(repeating: 0, count: runners), seenReady: Array(repeating: false, count: runners))
        s.callsLeft = Array(repeating: UInt8(max(c.calls - 1, 0)), count: runners)
        s.worksLeft = UInt8(max(c.works - 1, 0))
        s.takesLeft = UInt8(c.takes)
        s.ticksLeft = c.countEnds == .timeSinceSeen ? UInt8(c.freeTicks) : 0
        return s
    }

    func fingerprint(_ s: State) -> UInt64 { UInt64(bitPattern: Int64(s.hashValue)) }

    /// The count of runners away as a reader under the scheduler lock reads
    /// it (seq_cst loads); nil when a load is not enabled yet.
    func awayRead(_ s: State, _ t: Int) -> Int? {
        guard let n = s.memory.load(t, A.count, .seqCst) else { return nil }
        var total = n
        if c.readersReadWords {
            for r in 0..<runners {
                guard let w = s.memory.load(t, A.word(r), .seqCst) else { return nil }
                total += w
            }
        }
        return total
    }

    /// What the watcher would do now (under the lock): a runner is away and
    /// work is ready.
    func want(_ s: State, _ t: Int) -> Bool? {
        guard let away = awayRead(s, t), let ready = s.memory.load(t, A.ready, .seqCst) else { return nil }
        return away > 0 && ready != 0
    }

    func successors(_ s: State, labels: Bool) -> [Transition<State, Claim>] {
        var out: [Transition<State, Claim>] = []
        func add(_ l: @autoclosure () -> String, _ n: State) {
            out.append(Transition(label: labels ? l() : "", next: n, violation: nil))
        }
        // Drains of buffered stores.
        for t in 0..<(runners + 2) {
            for i in s.memory.drainable(t) {
                var n = s
                let e = n.memory.drain(t, i)
                add("T\(t) drains [\(e.address)]=\(e.value)", n)
            }
        }
        /// Wake the watcher under the lock: if it is not awake, store awake
        /// (seq_cst) and signal (an asleep watcher becomes runnable).
        func wake(_ n: inout State, _ t: Int) {
            n.memory.store(t, A.awake, 1, .seqCst)
            if n.watcher == 5 { n.watcher = 6 }
        }
        // Runners.
        for r in 0..<runners {
            let way = c.ways[r]
            switch s.runner[r] {
            case 0:
                // Leaving: the fast ways store the word; the mutex way's
                // count is a read-modify-write under the safepoint mutex.
                var n = s
                if way == .mutexCount {
                    guard n.memory.readModifyWrite(r, A.count, { $0 + 1 }) != nil else { break }
                    n.runner[r] = c.runnerLoads ? 1 : 5
                } else {
                    n.memory.store(r, A.word(r), 1, c.wordSeqCst ? .seqCst : .release)
                    n.runner[r] = way == .fastCount ? 8 : (c.runnerLoads ? 1 : 5)
                }
                add("R\(r) goes away (\(way))", n)
            case 8:
                // The start's fast way: then the count (seq_cst RMW).
                var n = s
                if n.memory.readModifyWrite(r, A.count, { $0 + 1 }) != nil {
                    n.runner[r] = c.runnerLoads ? 1 : 5
                    add("R\(r) adds to the count", n)
                }
            case 1:
                if let v = s.memory.load(r, A.ready, .seqCst) {
                    var n = s
                    n.seenReady[r] = v != 0
                    n.runner[r] = v != 0 ? 2 : 5
                    add("R\(r) loads the hint: \(v)", n)
                }
            case 2:
                if let v = s.memory.load(r, A.awake, .seqCst) {
                    var n = s
                    n.runner[r] = v != 0 ? 5 : 3
                    add("R\(r) loads awake: \(v)", n)
                }
            case 3:
                if s.lock == -1 && s.memory.isDrained(r) {
                    var n = s
                    n.lock = Int8(r)
                    n.runner[r] = 4
                    add("R\(r) takes the lock", n)
                }
            case 4:
                if let w = want(s, r), let awake = s.memory.load(r, A.awake, .seqCst), s.memory.isDrained(r) {
                    var n = s
                    if w && awake == 0 { wake(&n, r) }
                    n.runner[r] = 6
                    add("R\(r) evaluates (want \(w)), wakes if wanted", n)
                }
            case 6:
                // The unlock waits for the store of "awake" (it was one step
                // with it: the store could then land after a later holder's
                // "asleep", which no mutex allows, and a second sleep read
                // as a lost wake).
                if s.memory.isDrained(r) {
                    var n = s
                    n.lock = -1
                    n.runner[r] = 5
                    add("R\(r) unlocks", n)
                }
            case 5:
                if c.returns.contains(r) && (!c.lastStands || s.callsLeft[r] > 0) {
                    var n = s
                    if way != .fastWord {
                        guard n.memory.readModifyWrite(r, A.count, { $0 - 1 }) != nil else { break }
                    }
                    if way != .mutexCount { n.memory.store(r, A.word(r), 0, .release) }
                    n.runner[r] = 7
                    add("R\(r)'s call comes back", n)
                }
            case 7:
                // Part 4e: the next call, back to back.
                if s.callsLeft[r] > 0 {
                    var n = s
                    n.callsLeft[r] -= 1
                    n.runner[r] = 0
                    add("R\(r) makes its next call", n)
                }
                // The work is taken while this runner is in Kajo code
                // (`dequeueLocked`: the hint cleared, relaxed, under the
                // lock); the queue is empty after it.
                if s.takesLeft > 0 && s.lock == -1 && s.memory.isDrained(r) && s.memory.words[A.ready] != 0 {
                    var n = s
                    n.lock = Int8(r)
                    n.takesLeft -= 1
                    n.memory.store(r, A.ready, 0, .relaxed)
                    n.trueLooks = 0
                    n.emptied = c.countEnds == .whenTheQueueWasEmptied
                    n.runner[r] = 9
                    add("R\(r) takes the lock and the work: the queue is empty", n)
                }
            case 9:
                if s.memory.isDrained(r) {
                    var n = s
                    n.lock = -1
                    n.runner[r] = 7
                    add("R\(r) unlocks", n)
                }
            default:
                break
            }
        }
        // The producer (makeReadyLocked).
        let p = producerThread
        switch s.producer {
        case 0:
            if s.lock == -1 && s.memory.isDrained(p) {
                var n = s
                n.lock = Int8(p)
                n.producer = 1
                add("P takes the lock", n)
            }
        case 1:
            var n = s
            if n.memory.words[A.ready] == 0 { n.readyAt = n.clock }
            n.memory.store(p, A.ready, 1, .seqCst)
            n.producer = 2
            add("P stores the hint", n)
        case 2:
            if let away = awayRead(s, p) {
                var n = s
                n.producerSaw = away > 0
                n.producer = away > 0 ? 3 : 4
                add("P reads the count: \(away)", n)
            }
        case 3:
            if let awake = s.memory.load(p, A.awake, .seqCst) {
                var n = s
                if awake == 0 { wake(&n, p) }
                n.producer = 4
                add("P loads awake \(awake), wakes if asleep", n)
            }
        case 4:
            if s.memory.isDrained(p) {
                var n = s
                n.lock = -1
                n.producer = s.worksLeft > 0 ? 0 : 5
                n.worksLeft = s.worksLeft > 0 ? s.worksLeft - 1 : 0
                add("P unlocks", n)
            }
        default:
            break
        }
        // The watcher.
        let w = watcherThread
        switch s.watcher {
        case 0, 6:
            if s.lock == -1 && s.memory.isDrained(w) {
                var n = s
                n.lock = Int8(w)
                n.watcher = 1
                add("W takes the lock", n)
            }
        case 1:
            if let want = want(s, w) {
                var n = s
                if want {
                    n.memory.store(w, A.awake, 1, .seqCst)
                    n.watcher = c.looks == 0 ? 7 : 9
                    if c.looks > 0 && n.seenAt < 0 { n.seenAt = n.clock }
                    add("W evaluates: a call beside work, it looks", n)
                } else {
                    n.watcher = 2
                    add("W evaluates: nothing", n)
                }
            }
        case 2:
            var n = s
            n.memory.store(w, A.awake, 0, c.asleepSeqCst ? .seqCst : .relaxed)
            n.watcher = c.watcherRechecks ? 3 : 4
            add("W stores asleep", n)
        case 3:
            if let want = want(s, w) {
                var n = s
                if want {
                    n.memory.store(w, A.awake, 1, .seqCst)
                    n.watcher = c.looks == 0 ? 7 : 9
                    if c.looks > 0 && n.seenAt < 0 { n.seenAt = n.clock }
                    add("W evaluates again: a call beside work, it looks", n)
                } else {
                    n.watcher = 4
                    add("W evaluates again: nothing", n)
                }
            }
        case 4:
            // The condition's wait releases the lock (a full fence).
            // W's count goes by `countEnds` (the lock is held: the hint is
            // the queue's own state).
            if s.memory.isDrained(w) {
                var n = s
                let ready = s.memory.words[A.ready] != 0
                n.lock = -1
                n.watcher = 5
                if c.countEnds == .atEverySleep || (!ready && c.countEnds != .atALookOnly) { n.waited = 0 }
                if !ready { n.seenAt = -1 }
                add("W waits untimed (unlocks): work \(ready ? "waits" : "none"), waited \(s.waited) to \(n.waited)", n)
            }
        case 7:
            // Part 4e: half a millisecond after the last look, the top of
            // the loop: it evaluates, and may sleep, before the next look.
            // (Until the watcher's count across its sleep the model went
            // from here to its next look at once.)
            if Int(s.looksTaken) < c.looks && s.lock == -1 && s.memory.isDrained(w) {
                var n = s
                n.lock = Int8(w)
                n.watcher = 1
                if c.countEnds == .timeSinceSeen { n.clock += 1 }
                add("W's timed wait ends, it takes the lock", n)
            }
        case 9:
            // The evaluation let the lock go (a full fence) to read the
            // calls; it takes it again for the look. Two steps.
            if s.lock == Int8(w) {
                if s.memory.isDrained(w) {
                    var n = s
                    n.lock = -1
                    add("W unlocks to read the calls", n)
                }
            } else if s.lock == -1 {
                var n = s
                n.lock = Int8(w)
                n.watcher = 8
                add("W takes the lock for its look", n)
            }
        case 8:
            // W's count: work ready and every runner away (the words and
            // the count, as `runnersAway` reads them against `holders`;
            // here every runner holds a slot).
            if let away = awayRead(s, w), let ready = s.memory.load(w, A.ready, .seqCst) {
                var n = s
                let allAway = away >= runners, work = ready != 0
                n.looksTaken += 1
                if c.countEnds == .whenTheQueueWasEmptied && s.emptied {
                    n.waited = 0
                    n.emptied = false
                }
                n.waited = !work ? 0 : (allAway ? n.waited + 1 : n.waited)
                if !work { n.seenAt = -1 } else if n.seenAt < 0 { n.seenAt = n.clock }
                if work && allAway { n.trueLooks += 1 }
                // `waitedLooks` looks span one wait less than their number.
                let timed = c.countEnds == .timeSinceSeen
                let due = timed ? n.seenAt >= 0 && Int(n.clock - n.seenAt) >= c.waitedLooks - 1 : Int(n.waited) >= c.waitedLooks
                let acts = c.waitedLooks > 0 && work && allAway && due
                var violation: Violation<Claim>?
                if c.waitedLooks > 0 && work && allAway && !acts && Int(n.trueLooks) >= c.waitedLooks {
                    violation = Violation(claim: .waitedWorkGetsARunner, message: "\(n.trueLooks) looks found this work ready and every runner away, and the watcher's count is \(n.waited): it does not act")
                }
                if acts && c.claimNotEarly {
                    let early = timed ? Int(n.clock - n.readyAt) < c.waitedLooks - 1 : Int(n.trueLooks) < c.waitedLooks
                    if early { violation = Violation(claim: .notEarly, message: timed ? "the work has waited \(n.clock - n.readyAt) of \(c.waitedLooks - 1) waits and gets a runner" : "\(n.trueLooks) looks of \(c.waitedLooks) found this work and it gets a runner") }
                }
                if acts {
                    // A spare takes the work (under the lock).
                    n.memory.store(w, A.ready, 0, .seqCst)
                    n.acted = true
                    n.waited = 0
                    n.trueLooks = 0
                    n.seenAt = -1
                }
                n.watcher = 10
                out.append(Transition(label: labels ? "W looks (ready \(ready), away \(away)): waited \(n.waited)\(acts ? ", acts" : "")" : "", next: n, violation: violation))
            }
        case 10:
            // Its timed wait releases the lock (a full fence).
            if s.memory.isDrained(w) {
                var n = s
                n.lock = -1
                n.watcher = 7
                add("W waits half a millisecond (unlocks)", n)
            }
        default:
            break
        }
        if s.ticksLeft > 0 {
            var n = s
            n.ticksLeft -= 1
            n.clock += 1
            add("time passes", n)
        }
        return out
    }

    func isWitness(_ s: State) -> Bool {
        guard c.witnessWaitedAct, s.acted else { return false }
        return (0..<runners).contains { s.callsLeft[$0] > 0 || s.runner[$0] <= 6 }
    }

    func terminalViolation(_ s: State) -> Violation<Claim>? {
        let callStands = (0..<runners).contains { s.runner[$0] == 5 }
        let ready = s.memory.words[A.ready] != 0
        if callStands && ready && s.watcher != 7 {
            return Violation(claim: .noLostWake, message: "a call stands beside ready work and the watcher sleeps (watcher \(s.watcher))")
        }
        return nil
    }
}

public typealias Report = ModelKit.Report<Claim>

public func explore(_ c: Configuration) -> Report { exploreModel(Model(c)) }
