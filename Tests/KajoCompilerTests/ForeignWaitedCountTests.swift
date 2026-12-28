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

/// The work that waits beside the looper.
enum WaitingWork: String, CaseIterable, Sendable {
    /// A ready Process.
    case ready
    /// A signal from outside that nobody drains: no runner is idle, and the
    /// looper comes to no budget check meanwhile.
    case signal
}

/// Makes the order: each call of the looper goes away only once the watcher
/// sleeps, stays in C until the watcher has done one look, and the watcher
/// ends that look only once C has returned. A wait that runs out is counted
/// and read as a failed test. What the order cannot rule out voids a round:
///  - a worker taken off its core between C's return and its word "inside"
///    for the half millisecond to the next look has its call seen at two
///    looks, and the older rule acts;
///  - a call beside a stop or a round goes away the mutex way, which does
///    not come to `beforeAway`;
///  - a budget check drains the signal, which is a ready Process then.
private final class OneLookACall: Sendable {
    let work: WaitingWork
    let vm = Mutex<ShellVM?>(nil)
    let armed = Atomic<Bool>(false), acted = Atomic<Bool>(false)
    /// Looks done, those of them that found work waiting and every runner
    /// away, and the counted looks up to the act.
    let looks = Atomic<Int>(0), counted = Atomic<Int>(0), countedAtAct = Atomic<Int>(0)
    /// The watcher's decisions to sleep, since the VM's start.
    let sleeps = Atomic<Int>(0)
    /// The looper's calls held before they went away, and waits that ran out.
    let calls = Atomic<Int>(0), ranOut = Atomic<Int>(0)
    /// Of those calls, the ones C has returned from; and calls that went
    /// away without being held.
    let returned = Atomic<Int>(0), notHeld = Atomic<Int>(0)
    /// The looks when the call now in C went away.
    let looksBefore = Atomic<Int>(0)
    /// The VM's `watcherTwice` when the watcher acted, and its drains of
    /// outside signals before the signal was posted and at the last look
    /// before the act.
    let twiceAtAct = Atomic<Int>(0), drainsBefore = Atomic<Int>(0), drainsAtLook = Atomic<Int>(0)

    init(_ work: WaitingWork) { self.work = work }

    private func counter(_ c: Counter) -> Int { Int(vm.withLock { $0 }?.vm.counters[c] ?? 0) }

    private func wait(_ cond: () -> Bool) {
        let t0 = Date()
        while !cond() && !acted.load(ordering: .relaxed) {
            if Date().timeIntervalSince(t0) > awayBound { ranOut.wrappingAdd(1, ordering: .relaxed); return }
            usleep(50)
        }
    }

    /// Whether the watcher sleeps, asked by the looper's worker while it is
    /// inside, with no other runner: nobody is away, so nothing wakes the
    /// watcher meanwhile. Its word is false from the VM's start until its
    /// first look, so one decision to sleep is waited for first; that
    /// decision and each later store of false are made with the scheduler
    /// lock held until the watcher waits. So a word that reads false after
    /// the lock was taken once is a watcher that waits untimed.
    private func watcherSleeps() -> Bool {
        guard sleeps.load(ordering: .sequentiallyConsistent) > 0, let vm = vm.withLock({ $0 })?.vm else { return false }
        _ = vm.idleWorkerCount
        return unsafe !vm.state.pointee.workers[0].pointee.runs!.pointee.watcherAwake.load(ordering: .sequentiallyConsistent)
    }

    /// The watcher, the scheduler lock held.
    func looked(_ allAwayBesideWork: Bool, _ didAct: Bool) {
        guard armed.load(ordering: .relaxed), !acted.load(ordering: .relaxed) else { return }
        if allAwayBesideWork { counted.wrappingAdd(1, ordering: .relaxed) }
        if didAct {
            countedAtAct.store(counted.load(ordering: .relaxed), ordering: .relaxed)
            twiceAtAct.store(counter(.watcherTwice), ordering: .relaxed)
            kt_gate_open()
            acted.store(true, ordering: .relaxed)
        } else {
            drainsAtLook.store(counter(.externalDrains), ordering: .relaxed)
        }
        // The looper takes the scheduler lock on its way out when it finds
        // work waiting and the watcher asleep (`awayRunner`), and does so
        // before it comes to `afterAway`. The watcher slept when the call
        // was let go (`beforeAway`, the first call too), so that lock was
        // what woke it for this look, and it has been let go. From there to
        // `beforeDoor` the looper takes no lock (it waits for `looks` and
        // calls `kt_gate`), so the watcher may wait for it holding the lock.
        let before = returned.load(ordering: .sequentiallyConsistent)
        let inC = calls.load(ordering: .sequentiallyConsistent) > before
        looks.wrappingAdd(1, ordering: .sequentiallyConsistent)
        if inC { wait { returned.load(ordering: .sequentiallyConsistent) > before } }
    }

    /// The looper's worker, inside the VM, just before its word says "away"
    /// (the fast way only): until the watcher sleeps. Before the first call
    /// the signal is posted, once the watcher sleeps: nobody is away, so the
    /// post wakes nobody.
    func beforeAway() {
        guard armed.load(ordering: .relaxed), !acted.load(ordering: .relaxed) else { return }
        wait { watcherSleeps() }
        if work == .signal && calls.load(ordering: .relaxed) == 0 {
            drainsBefore.store(counter(.externalDrains), ordering: .relaxed)
            vm.withLock { $0 }?.post(ShellEvent(kind: .synthetic, value: .int(1), timeNs: ShellVM.now()))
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
        guard calls.load(ordering: .relaxed) > returned.load(ordering: .relaxed) else { return }
        wait { looks.load(ordering: .sequentiallyConsistent) > looksBefore.load(ordering: .relaxed) }
    }

    /// The looper's worker: C has returned, the worker is still away. Only a
    /// call that `beforeAway` counted counts as returned.
    func beforeDoor() {
        guard armed.load(ordering: .relaxed) else { return }
        if calls.load(ordering: .relaxed) > returned.load(ordering: .relaxed) {
            returned.wrappingAdd(1, ordering: .sequentiallyConsistent)
        } else if !acted.load(ordering: .relaxed) {
            notHeld.wrappingAdd(1, ordering: .relaxed)
        }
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
        /// One background worker. A Process makes another's work wait (a
        /// forked Process, or the signal from outside that one waits for),
        /// and then makes up to forty calls; at each the watcher looks once,
        /// finds the work waiting and every runner away, and sleeps before
        /// the next call with the work still waiting. At the slice's worth
        /// of such looks the watcher gives the work a runner. The broken
        /// variant finds the same at all forty and never acts. Up to eight
        /// rounds, until one is not void.
        @Test(arguments: WaitingWork.allCases, [false, true])
        func theCountOutlivesTheWatchersSleep(work: WaitingWork, broken: Bool) throws {
            for round in 1...8 {
                if try !isVoid(work, broken: broken, round: round) { return }
            }
            Issue.record("every one of eight rounds was void")
        }

        /// One round; answers whether it was void, else asserts.
        private func isVoid(_ work: WaitingWork, broken: Bool, round: Int) throws -> Bool {
            let order = OneLookACall(work)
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
            // The other Process waits on the event Semaphore before the
            // looper's first call (slot 3 of a Process is `waitingOn`).
            let other = work == .ready ? "[ran at: 1 put: (n at: 1)] forkAt: 0." : """
                s := Semaphore new. UIEventLoop eventSemaphore: s.
                w := [s wait. ran at: 1 put: (n at: 1)] forkAt: 2.
                [(w slotAt: 3) == s] whileFalse: [ProcessorScheduler yield].
                """
            // `FT gate` answers 1 once the watcher acted: from then on the
            // loop goes on until the other Process has run. Answers the
            // calls made when that Process ran, nil when it had not.
            let p = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("""
                | ran n s w | ran := Array new: 1. n := Array with: 0. \(other)
                [(ran at: 1) isNil and: [FT gate = 1 or: [(n at: 1) < 40]]] whileTrue: [n at: 1 put: (n at: 1) + 1].
                (ran at: 1) printString
                """)], main: false))
            let t0 = Date()
            while vm.state(of: p) != .terminated && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
            printLargestMargin("foreign.waitedCount.end.\(work).\(broken)", .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
            let ended = vm.state(of: p) == .terminated
            let ran = vm.result(of: p)
            vm.release(p)
            let c = vm.vm.counters
            let acted = order.acted.load(ordering: .relaxed), counted = order.counted.load(ordering: .relaxed)
            let atAct = order.countedAtAct.load(ordering: .relaxed), ranOut = order.ranOut.load(ordering: .relaxed)
            let notHeld = order.notHeld.load(ordering: .relaxed)
            // A call seen twice after the act (its calls last) is no matter.
            let twice = acted ? order.twiceAtAct.load(ordering: .relaxed) : Int(c[.watcherTwice])
            let drained = work == .signal ? order.drainsAtLook.load(ordering: .relaxed) - order.drainsBefore.load(ordering: .relaxed) : 0
            let void = twice > 0 || notHeld > 0 || drained > 0
            print("foreign waited count: work=\(work) broken=\(broken) round=\(round) void=\(void) ended=\(ended) ran=\(String(describing: ran)) acted=\(acted) countedAtAct=\(atAct) sliceLooks=\(sliceLooks) counted=\(counted) looks=\(order.looks.load(ordering: .relaxed)) calls=\(order.calls.load(ordering: .relaxed)) returned=\(order.returned.load(ordering: .relaxed)) notHeld=\(notHeld) drained=\(drained) ranOut=\(ranOut) twice=\(twice) twiceAfter=\(Int(c[.watcherTwice]) - twice) watcherWaited=\(c[.watcherWaited]) acts=\(c[.watcherActs]) sparesStarted=\(c[.sparesStarted])")
            #expect(ended && ranOut == 0, "the order was not made")
            if void { return true }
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
