// The watcher's count across its sleep (docs/modules/
// watcher-count-across-sleep.md): W counts the looks, since work began to
// wait, that found every runner holding a slot away in C. Between two looks
// the watcher evaluates, and it sleeps when no runner is away at that
// moment. A Process that calls C and then works on the answer is in Kajo
// code at some evaluations; a count that such a sleep ends never reaches a
// slice's worth while the work goes on waiting (the broken variant
// `watcherCountEndsAtSleep`, the watcher until then).

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// Makes the order: each call of the looper stays in C until the watcher
/// has done one look, the watcher ends that look only once C has returned,
/// and the next call goes away only once the watcher sleeps. A wait that
/// runs out is counted and read as a failed test. One gap is left: a worker
/// taken off its core between C's return and its word "inside" for the half
/// millisecond to the next look has its call seen at two looks, and the
/// older rule acts; such a round is void.
private final class OneLookACall: Sendable {
    let vm = Mutex<ShellVM?>(nil)
    let armed = Atomic<Bool>(false), acted = Atomic<Bool>(false)
    /// Looks done, those of them that found work waiting and every runner
    /// away, and the counted looks up to the act.
    let looks = Atomic<Int>(0), counted = Atomic<Int>(0), countedAtAct = Atomic<Int>(0)
    /// The watcher's decisions to sleep.
    let sleeps = Atomic<Int>(0)
    /// The looper's calls held at each of the two places, and waits that ran out.
    let calls = Atomic<Int>(0), heldInside = Atomic<Int>(0), ranOut = Atomic<Int>(0)
    /// The looks and the sleeps when the call now in C went away, and when
    /// the last call's look was done.
    let looksBefore = Atomic<Int>(0), sleepsBefore = Atomic<Int>(0)
    /// The looper's calls that C has returned from.
    let returned = Atomic<Int>(0)

    private func wait(_ cond: () -> Bool) {
        let t0 = Date()
        while !cond() && !acted.load(ordering: .relaxed) {
            if Date().timeIntervalSince(t0) > awayBound { ranOut.wrappingAdd(1, ordering: .relaxed); return }
            usleep(50)
        }
    }

    /// The watcher, the scheduler lock held.
    func looked(_ allAwayBesideWork: Bool, _ didAct: Bool) {
        guard armed.load(ordering: .relaxed), !acted.load(ordering: .relaxed) else { return }
        if allAwayBesideWork { counted.wrappingAdd(1, ordering: .relaxed) }
        if didAct {
            countedAtAct.store(counted.load(ordering: .relaxed), ordering: .relaxed)
            kt_gate_open()
            acted.store(true, ordering: .relaxed)
        }
        // Between the look and C's return the looper's worker takes no lock
        // (it waits for `looks`, calls `kt_gate` and comes to `beforeDoor`),
        // so the watcher may wait for it with the scheduler lock held.
        let before = returned.load(ordering: .sequentiallyConsistent)
        let inC = calls.load(ordering: .sequentiallyConsistent) > before
        looks.wrappingAdd(1, ordering: .sequentiallyConsistent)
        if inC { wait { returned.load(ordering: .sequentiallyConsistent) > before } }
    }

    /// The looper's worker: C has returned, the worker is still away.
    func beforeDoor() {
        if armed.load(ordering: .relaxed) { returned.wrappingAdd(1, ordering: .sequentiallyConsistent) }
    }

    /// The looper's worker, inside the VM, just before its word says "away":
    /// after the first call, wait until the watcher has decided to sleep, and
    /// then take the scheduler lock once: the watcher holds it from that
    /// decision until it waits, so it is asleep (this runner is inside, so
    /// its second evaluation finds nothing either).
    func beforeAway() {
        guard armed.load(ordering: .relaxed), !acted.load(ordering: .relaxed) else { return }
        if calls.load(ordering: .relaxed) > 0 {
            wait { sleeps.load(ordering: .sequentiallyConsistent) > sleepsBefore.load(ordering: .relaxed) }
            _ = vm.withLock { $0 }?.vm.idleWorkerCount
            heldInside.wrappingAdd(1, ordering: .relaxed)
        }
        looksBefore.store(looks.load(ordering: .sequentiallyConsistent), ordering: .relaxed)
        calls.wrappingAdd(1, ordering: .sequentiallyConsistent)
    }

    /// The looper's worker, away, before C is called: until one look is done.
    /// Once the watcher acted each call lasts a while: the runner it gave
    /// takes a slot only at a moment the looper is in C, and with calls of
    /// some nanoseconds it found none for 110 805 calls in one debug run.
    func afterAway() {
        guard armed.load(ordering: .relaxed) else { return }
        if acted.load(ordering: .relaxed) { usleep(200); return }
        wait { looks.load(ordering: .sequentiallyConsistent) > looksBefore.load(ordering: .relaxed) }
        sleepsBefore.store(sleeps.load(ordering: .sequentiallyConsistent), ordering: .relaxed)
    }

    var seam: ForeignAwaySeam {
        ForeignAwaySeam(hook: { ctx, who, point in
            guard let ctx else { return }
            let order = Unmanaged<OneLookACall>.fromOpaque(ctx).takeUnretainedValue()
            if point == AwaySeamPoint.watcherLooked.rawValue { order.looked(who & 1 != 0, who & 2 != 0) }
            if point == AwaySeamPoint.recordWritten.rawValue && who == 1 { order.beforeAway() }
        }, context: UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()))
    }
}

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignWaitedCountTests {
        /// One background worker. A Process forks another, which waits, and
        /// then makes up to forty calls; at each the watcher looks once,
        /// finds the work waiting and every runner away, and sleeps before
        /// the next call with the work still waiting. At the slice's worth
        /// of such looks the watcher gives the work a runner. The broken
        /// variant finds the same at all forty and never acts. Up to eight
        /// rounds, until one is not void.
        @Test(arguments: [false, true])
        func theCountOutlivesTheWatchersSleep(broken: Bool) throws {
            for round in 1...8 {
                if try !isVoid(broken: broken, round: round) { return }
            }
            Issue.record("in every one of eight rounds a call was seen at two looks")
        }

        /// One round; answers whether it was void, else asserts.
        private func isVoid(broken: Bool, round: Int) throws -> Bool {
            let order = OneLookACall()
            var sw = ForeignTestSwitches()
            sw.awaySeam = order.seam
            sw.afterAway = { if $0 == 1 { order.afterAway() } }
            sw.beforeDoor = { if $0 == 1 { order.beforeDoor() } }
            sw.watcherBeforeSleep = { order.sleeps.wrappingAdd(1, ordering: .sequentiallyConsistent) }
            sw.watcherCountEndsAtSleep = broken
            let vm = try foreignShell(sw, workers: 1)
            defer { order.armed.store(false, ordering: .relaxed); order.vm.withLock { $0 = nil }; _ = vm.close(); withExtendedLifetime(order) {} }
            order.vm.withLock { $0 = vm }
            let sliceLooks = Int(vm.vm.config.sliceNs / 500_000)
            kt_gate_reset()
            order.armed.store(true, ordering: .relaxed)
            // `FT gate` answers 1 once the watcher acted: from then on the
            // loop goes on until the forked Process has run. Answers the
            // calls made when that Process ran, nil when it had not.
            let p = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("""
                | ran n | ran := Array new: 1. n := Array with: 0. [ran at: 1 put: (n at: 1)] forkAt: 0.
                [(ran at: 1) isNil and: [FT gate = 1 or: [(n at: 1) < 40]]] whileTrue: [n at: 1 put: (n at: 1) + 1].
                (ran at: 1) printString
                """)], main: false))
            let t0 = Date()
            while vm.state(of: p) != .terminated && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
            printLargestMargin("foreign.waitedCount.end.\(broken)", .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
            let ended = vm.state(of: p) == .terminated
            let ran = vm.result(of: p)
            vm.release(p)
            let c = vm.vm.counters
            let acted = order.acted.load(ordering: .relaxed), counted = order.counted.load(ordering: .relaxed)
            let atAct = order.countedAtAct.load(ordering: .relaxed), ranOut = order.ranOut.load(ordering: .relaxed)
            print("foreign waited count: broken=\(broken) round=\(round) ended=\(ended) ran=\(String(describing: ran)) acted=\(acted) countedAtAct=\(atAct) sliceLooks=\(sliceLooks) counted=\(counted) looks=\(order.looks.load(ordering: .relaxed)) calls=\(order.calls.load(ordering: .relaxed)) sleptBetween=\(order.heldInside.load(ordering: .relaxed)) ranOut=\(ranOut) twice=\(c[.watcherTwice]) watcherWaited=\(c[.watcherWaited]) acts=\(c[.watcherActs]) sparesStarted=\(c[.sparesStarted])")
            #expect(ended && ranOut == 0, "the order was not made")
            if c[.watcherTwice] > 0 { return true }
            #expect(counted >= sliceLooks, "only \(counted) looks found the work waiting and every runner away")
            if broken {
                #expect(!acted && counted >= 4 * sliceLooks, "with the count ended at every sleep the watcher acted: \(acted), after \(atAct) of \(counted)")
            } else {
                #expect(acted && atAct == sliceLooks, "\(counted) looks found the work waiting and every runner away, the watcher acted: \(acted), after \(atAct)")
            }
            return false
        }
    }
}
