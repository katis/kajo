#if KAJO_SEEDED
// The seeded scheduler alone (docs/modules/seeded-scheduler.md, part 2):
// toy threads with no VM. Each fault has a broken form the scheduler must
// find inside the toys' budget and replay from its seed, and a right form
// that passes the whole budget. Compiled only in the seeded build
// (`just seeded`); in the default build this file is empty.

import Foundation
import Testing
@testable import KajoVM

/// A closure run on a platform thread (the toys' threads).
final class ToyClosure: @unchecked Sendable {
    let body: () -> Void
    init(_ body: @escaping () -> Void) { self.body = body }
}

func toySpawn(_ body: @escaping () -> Void) -> PlatformThread {
    let arg = Unmanaged.passRetained(ToyClosure(body)).toOpaque()
    let (t, rc) = PlatformThread.create(priority: .default, arg: arg) { arg in
        Unmanaged<ToyClosure>.fromOpaque(arg).takeRetainedValue().body()
        return nil
    }
    precondition(rc == 0)
    return t!
}

/// The toys' shared state: plain fields, which only the token's holder
/// touches.
final class ToyState: @unchecked Sendable {
    var counter = 0
    var flag = false
    var seen: [Int] = []
    var returned = false
    var timedOutAt: UInt64 = 0
    let m = makeMutex()
    let m2 = makeMutex()
    let c = makeCond()
}

enum Toy: String, CaseIterable {
    case lostUpdate, lostWakeup, deadlock, timedWaitRunsOut, timedWaitSignalled, createAndJoin

    var isFault: Bool { self == .lostUpdate || self == .lostWakeup || self == .deadlock }

    /// The toy's body; true when its check holds.
    func body(broken: Bool) -> Bool {
        let s = ToyState()
        switch self {
        case .lostUpdate:
            // Two threads, three increments each, without the lock in the
            // broken form: a yield between the read and the write.
            let ts = (0..<2).map { _ in
                toySpawn {
                    for _ in 0..<3 {
                        if !broken { s.m.lock() }
                        let v = s.counter
                        Sleep.yield()
                        s.counter = v + 1
                        if !broken { s.m.unlock() }
                    }
                }
            }
            for t in ts { t.join() }
            return s.counter == 6
        case .lostWakeup:
            // The broken waiter reads the flag outside the lock, so the
            // signal can come between its check and its wait.
            let waiter = toySpawn {
                if broken {
                    if !s.flag { s.m.lock(); s.c.wait(s.m); s.m.unlock() }
                } else {
                    s.m.lock()
                    while !s.flag { s.c.wait(s.m) }
                    s.m.unlock()
                }
                s.returned = true
            }
            let signaller = toySpawn {
                if broken {
                    s.flag = true
                    s.m.lock(); s.c.signal(); s.m.unlock()
                } else {
                    s.m.lock(); s.flag = true; s.c.signal(); s.m.unlock()
                }
            }
            waiter.join(); signaller.join()
            return s.returned
        case .deadlock:
            // Two locks taken in two orders in the broken form.
            let a = toySpawn { s.m.lock(); s.m2.lock(); s.counter += 1; s.m2.unlock(); s.m.unlock() }
            let b = toySpawn {
                if broken { s.m2.lock(); s.m.lock() } else { s.m.lock(); s.m2.lock() }
                s.counter += 1
                s.m.unlock(); s.m2.unlock()
            }
            a.join(); b.join()
            return s.counter == 2
        case .timedWaitRunsOut:
            // Nobody signals: the wait runs out on the virtual clock.
            let t0 = nanoseconds()
            let w = toySpawn {
                s.m.lock(); s.c.wait(s.m, relativeNs: 1_000_000); s.m.unlock()
                s.timedOutAt = nanoseconds()
            }
            w.join()
            return s.timedOutAt >= t0 + 1_000_000
        case .timedWaitSignalled:
            // Signalled long before its ten seconds.
            let t0 = nanoseconds()
            let w = toySpawn {
                s.m.lock()
                while !s.flag { s.c.wait(s.m, relativeNs: 10_000_000_000) }
                s.m.unlock()
                s.timedOutAt = nanoseconds()
            }
            let g = toySpawn { s.m.lock(); s.flag = true; s.c.signal(); s.m.unlock() }
            w.join(); g.join()
            return s.timedOutAt < t0 + 10_000_000_000
        case .createAndJoin:
            let ts = (0..<3).map { i in toySpawn { s.m.lock(); s.seen.append(i); s.m.unlock() } }
            for t in ts { t.join() }
            return s.seen.sorted() == [0, 1, 2]
        }
    }

    func run(seed: UInt64, broken: Bool, strategy: SeededStrategy = Seeded.defaultStrategy,
             watchdog: Double = 30) -> (outcome: SeededOutcome<Bool>, ok: Bool) {
        var o = SeededOptions()
        o.strategy = strategy
        o.watchdogSeconds = watchdog
        let r = Seeded.run(seed: seed, options: o) { self.body(broken: broken) }
        return (r, r.failure == nil && r.value == true)
    }
}

/// The toys' budget (part1/rules/strategy-rule.txt).
let toyBudget: UInt64 = 1000

/// The first seed of 1...budget whose check fails.
func firstFailing(_ toy: Toy, strategy: SeededStrategy = Seeded.defaultStrategy,
                  budget: UInt64 = toyBudget) -> (UInt64, SeededOutcome<Bool>)? {
    for seed in 1...budget {
        let (o, ok) = toy.run(seed: seed, broken: true, strategy: strategy)
        if !ok { return (seed, o) }
    }
    return nil
}

@Suite struct SeededToyTests {
    /// Each fault is found inside the budget and its seed gives the same
    /// run ten times of ten.
    @Test(arguments: [Toy.lostUpdate, .lostWakeup, .deadlock])
    func aToyFaultIsFoundAndReplayed(_ toy: Toy) throws {
        let found = try #require(firstFailing(toy), "\(toy) not found in \(toyBudget) seeds")
        let (seed, o) = found
        print("seeded toy=\(toy) found seed=\(seed) steps=\(o.steps) hash=\(String(o.hash, radix: 16))"
              + " failure=\(o.failure.map { String($0.prefix(40)) } ?? "check")")
        var same = 0
        for _ in 0..<10 {
            let (r, ok) = toy.run(seed: seed, broken: true)
            if !ok && r.steps == o.steps && r.hash == o.hash && (r.failure == nil) == (o.failure == nil) { same += 1 }
        }
        print("seeded toy=\(toy) replays=\(same)/10")
        #expect(same == 10)
    }

    /// The right forms (and the toys with no fault) pass the whole budget.
    @Test(arguments: Toy.allCases)
    func aRightFormPassesTheBudget(_ toy: Toy) {
        var failed: [UInt64] = []
        var steps: UInt64 = 0
        let t0 = Date()
        for seed in 1...toyBudget {
            let (o, ok) = toy.run(seed: seed, broken: false)
            steps += o.steps
            if !ok { failed.append(seed); if failed.count == 1 { print(o.failure ?? "check failed seed=\(seed)") } }
        }
        let dt = Date().timeIntervalSince(t0)
        print("seeded toy=\(toy) right seeds=\(toyBudget) failed=\(failed.count) steps=\(steps)"
              + " steps-per-s=\(Int(Double(steps) / max(dt, 1e-9)))")
        #expect(failed.isEmpty, "seeds \(failed.prefix(5))")
    }

    /// One seed, twenty runs, one hash, for every toy in both forms.
    @Test(arguments: Toy.allCases)
    func theSameSeedGivesTheSameRun(_ toy: Toy) {
        for broken in toy.isFault ? [false, true] : [false] {
            var runs: Set<String> = []
            for _ in 0..<20 {
                let (o, _) = toy.run(seed: 7, broken: broken)
                runs.insert("\(o.steps) \(String(o.hash, radix: 16))")
            }
            print("seeded toy=\(toy) broken=\(broken) seed=7 runs=20 distinct=\(runs.count) \(runs.first ?? "")")
            #expect(runs.count == 1)
        }
    }

    /// A deadlock is a report naming every thread and what it waits for.
    @Test func aDeadlockReportNamesEveryWait() throws {
        let (_, o) = try #require(firstFailing(.deadlock))
        let text = try #require(o.failure)
        print(text)
        #expect(text.contains("deadlock: no thread is runnable"))
        #expect(text.contains("seed=") && text.contains("steps=") && text.contains("hash="))
        #expect(text.contains("thread 0: blocked, joins thread 1"))
        #expect(text.contains("thread 1: blocked, waits for mutex #2 held by thread 2"))
        #expect(text.contains("thread 2: blocked, waits for mutex #1 held by thread 1"))
    }

    /// A loop with no scheduling point is reported by the watchdog, not
    /// left to hang.
    @Test func aLoopWithNoPointIsReported() {
        let release = Flag()
        var o = SeededOptions()
        o.watchdogSeconds = 2
        let r = Seeded.run(seed: 1, options: o) { () -> Bool in
            let s = ToyState()
            let setter = toySpawn { Sleep.microseconds(1000); s.flag = true }
            while !release.isSet && !s.flag {}  // no point: the setter never runs
            setter.join()
            return true
        }
        release.set()
        print(r.failure ?? "no report")
        #expect(r.failure?.contains("watchdog: thread 0 ran 2.0 s of real time with no scheduling point") == true)
    }

    /// The strategy's choice (part 2, part1/rules/strategy-rule.txt): the
    /// first failing seed of each fault under each candidate.
    @Test func theStrategyCandidates() {
        let candidates: [(String, SeededStrategy)] = [("A", .randomWalk(keep: 0.5)), ("B", .randomWalk(keep: 0.9)),
                                                      ("C", .pct(depth: 3, steps: 200))]
        for (name, st) in candidates {
            var sum: UInt64 = 0
            var line = "seeded strategy=\(name) \(st)"
            for toy in [Toy.lostUpdate, .lostWakeup, .deadlock] {
                let n = firstFailing(toy, strategy: st)?.0 ?? toyBudget + 1
                sum += n
                line += " \(toy)=\(n)"
            }
            var rightFailures = 0
            for toy in [Toy.lostUpdate, .lostWakeup, .deadlock] {
                for seed in 1...toyBudget where !toy.run(seed: seed, broken: false, strategy: st).ok { rightFailures += 1 }
            }
            print(line + " sum=\(sum) rightFailures=\(rightFailures)")
        }
    }

    /// By hand only (KAJO_SEEDED_BYHAND=unregistered): a thread outside the
    /// schedule that takes a seeded run's mutex traps with a message.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SEEDED_BYHAND"] == "unregistered"))
    func anUnregisteredThreadOnASeededLockTraps() {
        _ = Seeded.run(seed: 1) { () -> Bool in
            let s = ToyState()
            let outsider = Thread { s.m.lock() }
            outsider.start()
            Sleep.microseconds(1_000_000)
            return true
        }
    }
}
#endif
