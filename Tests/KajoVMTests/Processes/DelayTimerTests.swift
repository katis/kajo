import Dispatch
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Testing
@testable import KajoVM

// A strict timer for a Delay (docs/modules/strict-delay-timer.md). A VM arms
// a Delay's timer in the form its configuration names (`VMConfig.delayTimer`,
// copied into the life cell): `now` with `asyncAfter`, `strict` and
// `percent` with a one-shot timer source on the same queue, which the life
// cell holds from arming until it fired and lets go then, whether the VM
// lives or has ended. These tests run every form; the guard tests of the
// Delay queue run every form in DelayQueueTests.swift.

/// Bounded waits for something that must come: a timer's block can wait
/// long for a thread under the sanitizer and load, so only a hang reaches
/// them.
private let mustCome: Double = 120

/// Twenty Delays of 30 ms fire in each form, the counter notes each once,
/// and no timer source is left held or alive afterwards (the source forms
/// made one each; `now` made none).
@Test(arguments: DelayTimerForm.allCases)
func aDelayFiresInEachForm(_ form: DelayTimerForm) throws {
    let rt = try Runtime(sleeperSrc, background: 1, configure: { $0.delayTimer = form })
    defer { rt.stop() }
    #expect(rt.vm.life.timerForm == form)
    for _ in 0..<20 { rt.spawn("sleeper:", [int(30)]) }
    rt.waitAllTerminated()
    let late = rt.vm.delayLateness
    #expect(eventually(mustCome) { rt.vm.life.sourceCounts.alive == 0 }, "sources still alive: \(rt.vm.life.sourceCounts)")
    let s = rt.vm.life.sourceCounts
    print("delay-timer form=\(form.name) fired=\(late.fired) meanMs=\(late.meanMs) maxMs=\(late.maxMs) held=\(s.held) alive=\(s.alive) made=\(s.made)")
    #expect(late.fired == 20)
    #expect(rt.vm.timersPending == 0)
    #expect(s.held == 0 && s.alive == 0)
    #expect(s.made == (form == .now ? 0 : 20), "\(form.name): made \(s.made)")
}

/// A source is let go after its Delay fired: ten thousand Delays of 1 ms,
/// in rounds of 500 Processes, and then none of their sources is held or
/// alive. The broken variant (never let go after it fired) leaves every one
/// held; it is run by hand from a copy (docs/modules/strict-delay-timer.md).
@Test(arguments: [DelayTimerForm.strict, .percent])
func tenThousandFiredSourcesAreLetGo(_ form: DelayTimerForm) throws {
    let rt = try Runtime(sleeperSrc, background: 2, configure: { $0.delayTimer = form })
    defer { rt.stop() }
    let rounds = 20, perRound = 500
    for _ in 0..<rounds {
        let ps = (0..<perRound).map { _ in rt.spawn("sleeper:", [int(1)]) }
        // The counter of fired timers is the drive: each round waits for its
        // Delays to have fired, with a bound only a hang reaches.
        let ok = rt.waitAllTerminated(mustCome)
        for p in ps { rt.vm.release(p) }
        if !ok { break }
    }
    let fired = rt.vm.delayLateness.fired
    #expect(fired == UInt64(rounds * perRound), "\(fired) of \(rounds * perRound) fired")
    let letGo = eventually(mustCome, margin: "delayTimer.sourcesLetGo.\(form.name)") {
        let s = rt.vm.life.sourceCounts
        return s.held == 0 && s.alive == 0
    }
    let s = rt.vm.life.sourceCounts
    print("delay-timer let-go form=\(form.name) fired=\(fired) held=\(s.held) alive=\(s.alive) made=\(s.made)")
    #expect(letGo, "after \(fired) Delays fired: \(s.held) sources held, \(s.alive) alive")
    #expect(s.made == UInt64(rounds * perRound))
}

/// A VM ended with a Delay pending, in each source form: the end's report
/// counts the timer, the freed VM state is made hostile (as
/// DelayEndTests.swift does), the source stays held past the end until it
/// fires, fires into nothing (counted late) and is let go.
///
/// The test makes its own order, as `delayPendingAtTheEnd` does: what it
/// reads before the Delay fires is read against the Delay's own clock. A
/// timer never fires before its time, so a round whose last such reading was
/// made sooner than the Delay's milliseconds after the spawn read a Delay
/// still pending; a round whose thread was slower (the night of 2026-12-29
/// under the loaded sanitizer: the 2 s had passed by the reading after the
/// end) is void and runs again with a Delay four times longer, at most five
/// rounds. The line says the rounds.
@Test(arguments: [DelayTimerForm.strict, .percent])
func aDelayPendingWhenTheVMEndsInASourceForm(_ form: DelayTimerForm) throws {
    var ms = 2000, rounds = 0
    while true {
        rounds += 1
        let rt = try Runtime(sleeperSrc, background: 1, configure: { $0.delayTimer = form })
        let t0 = DispatchTime.now().uptimeNanoseconds
        let p = rt.spawn("sleeper:", [int(Int64(ms))])
        let waiting = eventually { rt.state(p) == .waiting || rt.state(p) == .terminated } && rt.state(p) == .waiting
        let roots = rt.vm.pendingRootCount, timers = rt.vm.timersPending, heldBefore = rt.vm.life.sourceCounts.held
        // By hand (KAJO_DELAY_END_HOLD_MS): the test's thread held past the
        // first round's Delay before the end, the night's order forced.
        if rounds == 1, let h = ProcessInfo.processInfo.environment["KAJO_DELAY_END_HOLD_MS"].flatMap({ UInt32($0) }) { usleep(h * 1000) }
        let end = rt.stop()
        let scribble = Scribble(bytes: MemoryLayout<VMState>.stride, alignment: 128, count: 4096)
        defer { scribble.free() }
        let heldAfter = rt.vm.life.sourceCounts.held
        // Read last: every reading above was made before this moment.
        let readMs = Double(DispatchTime.now().uptimeNanoseconds &- t0) / 1e6
        let void = readMs >= Double(ms)
        print("delay-timer end form=\(form.name) round=\(rounds) ms=\(ms) readMs=\(String(format: "%.1f", readMs)) waiting=\(waiting) roots=\(roots) timers=\(timers) heldBefore=\(heldBefore) endTimersPending=\(end.timersPending) heldAfter=\(heldAfter) void=\(void)")
        if void && rounds < 5 {
            // The void round's timer fires into nothing and its source is
            // let go, as the round that counts shows below.
            ms *= 4
            continue
        }
        #expect(!void, "five rounds, and the readings were never made before the Delay's time")
        #expect(waiting && roots == 1 && timers == 1 && heldBefore == 1, "round \(rounds)")
        #expect(end.timersPending == 1)
        #expect(end.undeliveredSignals == 0)
        #expect(heldAfter == 1, "the source was let go before it fired")
        let bound = Double(ms) / 1000 + mustCome
        #expect(eventually(bound) { rt.vm.lateSignals == 1 }, "the timer did not fire in \(bound) s")
        #expect(rt.vm.timersPending == 0)
        #expect(eventually(mustCome) { rt.vm.life.sourceCounts.alive == 0 }, "\(rt.vm.life.sourceCounts)")
        #expect(rt.vm.life.sourceCounts.held == 0)
        return
    }
}

/// The delay primitive (25) with the extreme integers and the bounds it
/// checks, in each form: no trap computing a deadline or a leeway. Out of
/// bounds it fails (nothing armed: the fallback answers 1); in bounds it
/// answers its receiver (nil); 0 fires; Int32.max (24.8 days) is armed and
/// still pending when the VM ends.
private let extremeDelaySrc = """
method UndefinedObject tryDelay:signal: temps=0 prim=25
  push_int 1
  return_top
end
method UndefinedObject armFor: temps=0
  push_nil
  push_temp 0
  push_nil
  send newSemaphore 0
  send tryDelay:signal: 2
  return_top
end
"""

@Test(arguments: DelayTimerForm.allCases)
func theDelayPrimitiveTakesExtremeIntegersInEachForm(_ form: DelayTimerForm) throws {
    let rt = try Runtime(extremeDelaySrc, background: 1, configure: { $0.delayTimer = form })
    let values: [Int64] = [Oop.smallIntegerMin, Oop.smallIntegerMax, -1, 0, Int64(Int32.max), Int64(Int32.max) + 1]
    for v in values {
        let p = rt.spawn("armFor:", [int(v)])
        #expect(rt.waitAllTerminated(mustCome))
        #expect(rt.vm.error(of: p) == nil, "\(v): \(String(describing: rt.vm.error(of: p)))")
        let armed = v >= 0 && v <= Int64(Int32.max)
        #expect(rt.vm.result(of: p) == (armed ? rt.image.nilObject : int(1)), "\(v): \(rt.vm.result(of: p))")
        rt.vm.release(p)
    }
    // The 0 ms Delay fires; the Int32.max one is the only timer pending.
    #expect(eventually(mustCome) { rt.vm.delayLateness.fired == 1 }, "fired \(rt.vm.delayLateness.fired)")
    #expect(rt.vm.timersPending == 1)
    #expect(rt.vm.life.sourceCounts.held == (form == .now ? 0 : 1))
    let end = rt.stop()
    #expect(end.timersPending == 1)
    #expect(DelayTimerForm.leewayNs(.percent, ms: Int(Int32.max)) == Int(Int32.max) * 10_000)
    #expect(DelayTimerForm.leewayNs(.strict, ms: Int(Int32.max)) == 0)
    #expect(DelayTimerForm.leewayNs(.now, ms: Int(Int32.max)) == 0)
}

/// The form is named on the configuration's way in: the three names and
/// the one refusal (`--delay-timer`, the shells' `delaytimer=`).
@Test func theDelayTimerOptionTakesTheThreeNamesAndRefusesAnother() throws {
    for form in DelayTimerForm.allCases {
        var o = Headless.Options()
        o.delayTimer = form.name
        let (vc, _) = try Headless.configs(o).get()
        #expect(vc.delayTimer == form)
    }
    #expect(Headless.Options().delayTimer == "now")
    #expect(VMConfig().delayTimer == .now)
    var o = Headless.Options()
    o.delayTimer = "soon"
    switch Headless.configs(o) {
    case .success: Issue.record("delay timer soon was taken")
    case .failure(let f): #expect("\(f)" == "delay timer: now, strict or percent, not soon")
    }
}
