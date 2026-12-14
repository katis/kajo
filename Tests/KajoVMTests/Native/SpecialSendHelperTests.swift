import Foundation
import Testing
@testable import KajoVM

// Inlined sends, part 2b, step 2 (docs/modules/inlined-sends.md, "Part 2b:
// the special send's block"): under `LOWER_SPECIAL_SENDS` a special site
// with no inlined callee is one tail call of the shared `k_special_send`,
// which tests the receiver and goes on to `k_special` (the VM's fast path
// takes it) or makes the send (the poll, the count, the probe, the native
// activation, `k_poll_send` or `k_send_rest`). Each of its ways out is
// reached here and told by a counter, on `seq:with:` (one special `=`)
// compiled by the test:
//
//   k_special    `3 = #foo`: VT_SPECIAL for `=` once, no special send made.
//   k_send_rest  an SEq with `SEq>>=` not compiled: the send made, and
//                `k_send_rest` takes it to VT_SEND_SLOW (the callee has no
//                code: a slow call, no native activation).
//   activation   `SEq>>=` compiled since, twice: the send made and the
//                callee's native activation (`nativeSends`), no slow call.
//   k_poll_send  `stopEveryPoll`, both compiled: the send's poll is due and
//                stops the world (`stops` one more than the control's), the
//                only poll on that path (no activation, body or return of
//                native code polls); the control, `3 = 3`, is answered
//                inline and polls nothing.
// (Each round's `stops` holds the one stop that reads the counters.)

struct HelperRound {
    var answer = ""
    var slowEq: UInt64 = 0
    var sends: UInt64 = 0
    var misses: UInt64 = 0
    var slowCalls: UInt64 = 0
    var nativeSends: UInt64 = 0
    var stops: UInt64 = 0
    var line: String {
        "answer=\(answer) slowEq=\(slowEq) specialSends=\(sends) cacheMisses=\(misses) slowCalls=\(slowCalls) nativeSends=\(nativeSends) stops=\(stops)"
    }
}

extension Runtime {
    /// One Process of `seq:with:` on `args`; the counters' deltas.
    func helperRound(_ args: [Oop]) -> HelperRound {
        rt_quiesce()
        let s0 = vm.nativeSlowSpecialCalls(7), w0 = vm.nativeSpecialWords.sends, m0 = vm.interpreterCounters.cacheMisses
        let n0 = vm.nativeCounters, st0 = vm.counters[.stops]
        var r = HelperRound()
        r.answer = sendAnswer("seq:with:", args)
        rt_quiesce()
        let n1 = vm.nativeCounters
        r.slowEq = vm.nativeSlowSpecialCalls(7) - s0
        r.sends = vm.nativeSpecialWords.sends - w0
        r.misses = vm.interpreterCounters.cacheMisses - m0
        r.slowCalls = n1.slowCalls - n0.slowCalls
        r.nativeSends = n1.nativeSends - n0.nativeSends
        r.stops = vm.counters[.stops] - st0
        return r
    }
    /// The workers' counters are read in a stop (summed there).
    func rt_quiesce() { vm.withWorldStopped {} }
}

@Suite(.serialized)
struct SpecialSendHelperTests {
    @Test func eachWayOutOfTheSharedSpecialSendIsTaken() throws {
        let rt = try sendsRuntime()
        let foo = rt.made0("symFoo"), seq = rt.made0("mkSEq")
        rt.compileForms("seq:with:")
        let vmWay = rt.helperRound([Oop(smallInteger: 3), foo])
        let unbound = rt.helperRound([seq, foo])
        let eq = try #require(rt.image.symbol("=").flatMap { rt.image.lookup(classIndexOf(rt.image.om, seq.raw), $0) })
        #expect(rt.vm.jitAskForTest(eq))
        rt.compileAll()
        #expect(rt.vm.isNativeBound(eq))
        let first = rt.helperRound([seq, foo])
        let hit = rt.helperRound([seq, foo])
        rt.vm.shutdown()
        for (n, r) in [("k_special", vmWay), ("k_send_rest", unbound), ("activation", first), ("activation-again", hit)] { print("special-helper \(n) \(r.line)") }
        print("special-helper \(rt.sendsLine)")
        #expect(vmWay.slowEq == 1 && vmWay.sends == 0, "vm: \(vmWay.line)")
        #expect(unbound.sends == 1 && unbound.slowCalls == 1 && unbound.nativeSends == 0, "unbound: \(unbound.line)")
        #expect(first.sends == 1 && first.nativeSends == 1 && first.slowCalls == 0, "activation: \(first.line)")
        #expect(hit.sends == 1 && hit.nativeSends == 1 && hit.slowCalls == 0, "activation again: \(hit.line)")
        #expect(unbound.answer == "\(Oop(smallInteger: 77).raw)" && hit.answer == unbound.answer, "\(hit.line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    @Test func theSharedSpecialSendsPollStopsUnderStopEveryPoll() throws {
        let rt = try hotRuntime(retireSrc + inlineSrc + formsSrc + sendsSrc, ticks: 1 << 30, calls: 65535, thread: false,
                                inline: false, specialForms: false, specialSends: true) { c in c.stress = .stopEveryPoll }
        let foo = rt.made0("symFoo"), seq = rt.made0("mkSEq")
        let eq = try #require(rt.image.symbol("=").flatMap { rt.image.lookup(classIndexOf(rt.image.om, seq.raw), $0) })
        #expect(rt.vm.jitAskForTest(rt.method("seq:with:")) && rt.vm.jitAskForTest(eq))
        rt.compileAll()
        let control = rt.helperRound([Oop(smallInteger: 3), Oop(smallInteger: 3)])
        let sent = rt.helperRound([seq, foo])
        rt.vm.shutdown()
        print("special-helper poll control \(control.line)")
        print("special-helper poll sent \(sent.line)")
        #expect(control.sends == 0 && control.slowEq == 0 && control.stops == 1, "control: \(control.line)")
        #expect(sent.sends == 1 && sent.stops == control.stops + 1 && sent.answer == "\(Oop(smallInteger: 77).raw)", "sent: \(sent.line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }
}
