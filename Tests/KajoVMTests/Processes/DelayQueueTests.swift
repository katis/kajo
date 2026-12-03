import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Synchronization
import Testing
@testable import KajoVM

// The VM's Delay timers and the process's global queues (docs/modules/known-faults.md,
// item 1, and docs/modules/delay-queue.md). Decision 57 kept a counter of how
// late a Delay fires (`VM.delayLateness`) and no queue; the Delay queue
// module changed the guard test to fill every global queue.

/// Every global queue of the process held full (docs/modules/delay-queue.md,
/// position 3): blocks that spin hold every thread each of the five global
/// queues (`DispatchQueue.global(qos:)` for each quality of service) may
/// have, and a canary queued on each after them is the evidence. A timer
/// moved from one global queue to another is still behind one of these.
/// The canaries are the evidence (part 1's rule): on the Mac the higher
/// queues take every thread the pool gives, so the lower ones may start no
/// spinner at all and are still full (their canary never runs). The
/// spinners on each queue are printed beside it: decision 57's test, which
/// held the default queue only, read `spinning=0 of 48` on every line.
final class FullGlobalQueues: Sendable {
    static let qoses: [(String, DispatchQoS.QoSClass)] = [
        ("background", .background), ("utility", .utility), ("default", .default),
        ("userInitiated", .userInitiated), ("userInteractive", .userInteractive),
    ]
    let release = Atomic<Bool>(false)
    let perQueue = ProcessInfo.processInfo.activeProcessorCount * 4
    private let lanes: [Lane]
    final class Lane: Sendable {
        let name: String
        let spinning = Atomic<Int>(0)
        let ran = Atomic<Bool>(false)
        init(_ name: String) { self.name = name }
    }

    /// Fill every global queue and queue the canaries; answers 400 ms later.
    init() {
        lanes = Self.qoses.map { Lane($0.0) }
        for (lane, (_, q)) in zip(lanes, Self.qoses) {
            for _ in 0..<perQueue {
                DispatchQueue.global(qos: q).async { [self] in
                    lane.spinning.add(1, ordering: .relaxed)
                    while !release.load(ordering: .relaxed) {}
                }
            }
        }
        usleep(200_000)
        for (lane, (_, q)) in zip(lanes, Self.qoses) {
            DispatchQueue.global(qos: q).async { lane.ran.store(true, ordering: .relaxed) }
        }
        usleep(200_000)
    }

    /// The queues whose canary has run ("none": every queue still full).
    var ran: String {
        let r = lanes.filter { $0.ran.load(ordering: .relaxed) }.map(\.name)
        return r.isEmpty ? "none" : r.joined(separator: ",")
    }
    /// The blocks spinning on each queue.
    var spinning: String { lanes.map { "\($0.name):\($0.spinning.load(ordering: .relaxed))" }.joined(separator: ",") }
    var spinningTotal: Int { lanes.reduce(0) { $0 + $1.spinning.load(ordering: .relaxed) } }
    /// No canary has run, and spinners hold threads.
    var full: Bool { ran == "none" && spinningTotal > 0 }
    var total: Int { perQueue * Self.qoses.count }
    func stop() { release.store(true, ordering: .relaxed) }
}

/// The tests that hold every global queue full run one after another: two
/// of them at once in one process each take threads the other's spinners
/// need, and neither holds its queues (the first run of the three side by
/// side read `full=false` with 0 spinners).
@Suite(.serialized) struct GlobalQueuesFull {
    /// A Delay fires while every global queue of the process can start nothing
    /// new: a Process waits on a 50 ms Delay and must end while no canary has
    /// run. Until the Delay queue (docs/modules/delay-queue.md) the test held
    /// the default queue only and passed on the Mac (decision 57) and failed
    /// 3 of 3 on Linux (decision 63's finding). Changed to hold every global
    /// queue, it failed 3 of 3 on the starting commit (d956a23) on both
    /// systems, alone and beside twelve loops: the Delay never fired in 20 s.
    /// Since the strict timer (docs/modules/strict-delay-timer.md) in every
    /// form of the timer: the source forms arm on the same serial queue.
    @Test(arguments: DelayTimerForm.allCases)
    func aDelayFiresWhileTheGlobalQueueIsFull(_ form: DelayTimerForm) throws {
        let rt = try Runtime(sleeperSrc, background: 1, configure: { $0.delayTimer = form })
        defer { rt.stop() }
        let queues = FullGlobalQueues()
        defer { queues.stop() }
        let fullBefore = queues.full
        let p = rt.spawn("sleeper:", [int(50)])
        let armed = now()
        // A hang's bound only: the claim is the order (the Delay before any
        // canary) and the lateness below, not this clock.
        while rt.state(p) != .terminated, now() - armed < 20_000_000_000 { usleep(1000) }
        let ended = rt.state(p) == .terminated
        let ranAtEnd = queues.ran
        let endedWhileFull = ended && ranAtEnd == "none"
        let ms = Double(now() - armed) / 1e6
        let held = queues.spinning
        queues.stop()
        let late = rt.vm.delayLateness
        print("delay-queue form=\(form.name) full=\(fullBefore) ended=\(ended) whileFull=\(endedWhileFull) ms=\(ms) spinning=\(held) of \(queues.perQueue) each "
              + "queues=\(FullGlobalQueues.qoses.count) canariesRan=\(ranAtEnd) fired=\(late.fired) lateMaxMs=\(late.maxMs)")
        // The Delay's lateness against a ceiling: fired minus due, read from
        // the VM's own counter (a timer that never fired reads the 20 s wait).
        let value = late.fired == 1 ? late.maxMs : ms
        printMargin(form == .now ? "delay.globalQueueFull" : "delay.globalQueueFull.\(form.name)", .ceiling, value: value, bound: 1000, unit: "ms")
        #expect(fullBefore, "a global queue ran its canary: not every queue was full (spinning \(held) of \(queues.perQueue) each)")
        #expect(endedWhileFull, "the Delay did not end while every global queue was full (\(ms) ms, spinning \(held) of \(queues.perQueue) each, canaries ran: \(ranAtEnd))")
        #expect(late.fired == 1 && late.maxMs < 1000, "the Delay fired \(late.fired) times, \(late.maxMs) ms late")
    }

    /// The broken variant (`VMTestSwitches.delaysOnGlobalQueue`): the timer
    /// back on the process's default global queue, as before the Delay queue.
    /// With every global queue held full for a second the Delay has not fired
    /// and its Process still waits; let go, the timer fires at least 0.9 s late
    /// (the hold less the Delay's 50 ms). The fault shows on both systems
    /// (part 1: the changed guard test failed 3 of 3 on the starting commit,
    /// on the Mac and on Linux), so the variant is a suite test on both.
    @Test func theBrokenVariantsDelayWaitsForTheGlobalQueue() throws {
        var switches = VMTestSwitches()
        switches.delaysOnGlobalQueue = true
        let rt = try Runtime(sleeperSrc, background: 1, configure: { $0.testSwitches = switches })
        defer { rt.stop() }
        let queues = FullGlobalQueues()
        defer { queues.stop() }
        let fullBefore = queues.full
        let p = rt.spawn("sleeper:", [int(50)])
        // A hold, not a wait: the claim is what has not happened while full.
        usleep(1_000_000)
        let firedWhileFull = rt.vm.delayLateness.fired
        let waitingWhileFull = rt.state(p) != .terminated
        let ranAtRelease = queues.ran
        let held = queues.spinning
        queues.stop()
        let ended = eventually(120, margin: "delay.brokenVariantAfterRelease") { rt.state(p) == .terminated }
        let late = rt.vm.delayLateness
        print("delay-queue broken full=\(fullBefore) firedWhileFull=\(firedWhileFull) waitingWhileFull=\(waitingWhileFull) "
              + "canariesRan=\(ranAtRelease) spinning=\(held) ended=\(ended) fired=\(late.fired) lateMaxMs=\(late.maxMs)")
        #expect(fullBefore && ranAtRelease == "none", "not every global queue stayed full (canaries ran: \(ranAtRelease), spinning \(held))")
        #expect(firedWhileFull == 0 && waitingWhileFull, "the variant's Delay fired while every global queue was full")
        #expect(ended && late.fired == 1 && late.maxMs >= 900, "after the release: ended \(ended), fired \(late.fired), \(late.maxMs) ms late")
    }

    /// Many VMs side by side (23, as many as the suite's kernel-test VMs, decision
    /// 58) each get their Delays while every global queue is full: the process's
    /// one Delay queue serves them all, and every Process ends while no canary
    /// has run.
    @Test func manyVMsEachGetTheirDelaysWhileTheGlobalQueuesAreFull() throws {
        let vms = 23, perVM = 4
        let rts = try (0..<vms).map { _ in try Runtime(sleeperSrc, background: 1, heapBlocks: 512, entries: 1 << 16) }
        defer { for rt in rts { rt.stop() } }
        let queues = FullGlobalQueues()
        defer { queues.stop() }
        let fullBefore = queues.full
        let ps = rts.map { rt in (0..<perVM).map { _ in rt.spawn("sleeper:", [int(50)]) } }
        let armed = now()
        func allEnded() -> Bool { zip(rts, ps).allSatisfy { rt, ps in ps.allSatisfy { rt.state($0) == .terminated } } }
        // A hang's bound only, as the guard test's.
        while !allEnded(), now() - armed < 20_000_000_000 { usleep(1000) }
        let ended = allEnded()
        let ranAtEnd = queues.ran
        let ms = Double(now() - armed) / 1e6
        let held = queues.spinning
        queues.stop()
        let lates = rts.map { $0.vm.delayLateness }
        let fired = lates.reduce(0) { $0 + Int($1.fired) }
        let maxMs = lates.map(\.maxMs).max() ?? 0
        print("delay-queue vms=\(vms) perVM=\(perVM) full=\(fullBefore) ended=\(ended) canariesRan=\(ranAtEnd) ms=\(ms) "
              + "spinning=\(held) fired=\(fired) lateMaxMs=\(maxMs)")
        printMargin("delay.manyVMsGlobalQueuesFull", .ceiling, value: fired == vms * perVM ? maxMs : ms, bound: 1000, unit: "ms")
        #expect(fullBefore, "not every global queue was full (spinning \(held))")
        #expect(ended && ranAtEnd == "none", "the Delays did not all end while every global queue was full (\(ms) ms, canaries ran: \(ranAtEnd))")
        #expect(fired == vms * perVM && maxMs < 1000, "\(fired) of \(vms * perVM) Delays fired, at most \(maxMs) ms late")
    }
}

/// The counter counts what fired: twenty Delays of 30 ms, each noted once,
/// none fired early, the mean no larger than the maximum; in every form of
/// the timer (docs/modules/strict-delay-timer.md).
@Test(arguments: DelayTimerForm.allCases)
func theLatenessCounterNotesEveryDelay(_ form: DelayTimerForm) throws {
    let rt = try Runtime(sleeperSrc, background: 1, configure: { $0.delayTimer = form })
    defer { rt.stop() }
    for _ in 0..<20 { rt.spawn("sleeper:", [int(30)]) }
    rt.waitAllTerminated()
    let late = rt.vm.delayLateness
    print("delay-lateness form=\(form.name) fired=\(late.fired) meanMs=\(late.meanMs) maxMs=\(late.maxMs) late10=\(late.late10ms) late100=\(late.late100ms)")
    #expect(late.fired == 20)
    #expect(late.meanMs <= late.maxMs)
    #expect(late.late100ms <= late.late10ms && late.late10ms <= late.fired)
}
