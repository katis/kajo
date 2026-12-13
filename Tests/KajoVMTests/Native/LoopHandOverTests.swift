import Foundation
import Testing
@testable import KajoVM

// Inlined sends, part 1a, step 0 (docs/modules/inlined-sends.md; decision
// 107's leftover): a loop that started interpreted in a method that became
// bound while it ran reaches the method's code by the hand-over at a budget
// check (`interpreterLeavesForNative`, from `pollSlow`) or, after a
// preemption, by the driver's `nativeResume` when the Process is resumed.
// Decision 107 saw a serving target beside twelve busy loops run such a loop
// interpreted for 60 s, twice in three runs. Here the load is replaced by a
// hold: no compile thread runs, so the loop runs interpreted, ticks and asks
// for its method, until the test itself compiles and publishes it
// (`VM.compileNativeNext`); then the loop must reach its code. The three
// cases: no stress; a preemption at every budget check but a slice's first
// (the load's effect on a slice, at every check); a stop at every budget
// check (each Process lives through stops it did not make).
//
// What it found (2026-12-13, ~/kajo-scratch/inlining/v1/part1a/step0/
// item3-run1.txt and item3-loaded.txt): the hold does not reproduce
// decision 107. The loop reached its code in all three cases, alone and
// beside twelve busy loops (6 runs of 6), on the start's engine (this test
// changes no product code). Decision 107's two failing runs read, for the
// whole serving VM, `entered=0 nativeSends=0 toNativeAtPoll=0` with 15 and
// 19 groups bound (`~/kajo-scratch/jit-serving/step1/loaded-3.txt`,
// `loaded-4.txt`): no worker ran any native code at all for 60 s, which no
// rule of the per-frame hand-over explains. The cause is not established;
// the test stays as the guard of the hand-over the brief named.

private let loopHandOverSrc = """
method UndefinedObject modUntil: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
again:
  push_temp 0
  push_int 1
  at
  is_nil
  jump_if_false done
  push_temp 1
  push_temp 2
  push_int 7
  mod
  add
  store_temp 1
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump again
done:
  push_temp 1
  return_top
end
method UndefinedObject raiseFlag: temps=0
  push_temp 0
  push_int 1
  push_int 1
  at_put
  return_top
end
"""

struct LoopHandOverResult {
    var stress = ""
    var asked = false
    var bound = false
    var handedOver = false
    var atPoll: UInt64 = 0
    var entries: UInt64 = 0
    var answer: Int64 = 0
    var line: String {
        "loop-hand-over stress=\(stress) asked=\(asked) bound=\(bound) handedOver=\(handedOver) toNativeAtPoll=\(atPoll) nativeEntries=\(entries) answer=\(answer)"
    }
}

func loopHandOverRound(_ stress: VMStress) throws -> LoopHandOverResult {
    var r = LoopHandOverResult()
    r.stress = stress.contains(.preemptEveryPoll) ? "preempt" : stress.contains(.stopEveryPoll) ? "stop" : "none"
    let rt = try hotRuntime(loopHandOverSrc, ticks: 4, thread: false, configure: { c in
        if !stress.isEmpty { c.stress = stress }
    })
    let flag = rt.vm.newArray(1)
    let p = rt.spawn("modUntil:", [flag])
    let m = rt.method("modUntil:")
    let ceiling: Double = underThreadSanitizer ? 600 : 120
    // The hold: the loop runs interpreted until its worker asked for it.
    r.asked = eventually(ceiling, margin: "loopHandOver.asked.\(r.stress)") { rt.hot.tickRequests > 0 }
    let before = rt.vm.nativeCounters
    r.bound = eventually(ceiling, margin: "loopHandOver.bound.\(r.stress)") {
        _ = rt.vm.compileNativeNext()
        return rt.vm.isNativeBound(m)
    }
    r.handedOver = eventually(ceiling, margin: "loopHandOver.handedOver.\(r.stress)") {
        let c = rt.vm.nativeCounters
        return c.toNativeAtPoll > before.toNativeAtPoll || c.entries > before.entries
    }
    let after = rt.vm.nativeCounters
    r.atPoll = after.toNativeAtPoll &- before.toNativeAtPoll
    r.entries = after.entries &- before.entries
    rt.spawn("raiseFlag:", [flag])
    rt.waitAllTerminated(ceiling, margin: "loopHandOver.end.\(r.stress)")
    rt.vm.shutdown()
    r.answer = rt.result(p)
    rt.stop(shutdown: false)
    return r
}

@Suite(.serialized)
struct LoopHandOverTests {
    @Test(arguments: ["none", "preempt", "stop"])
    func aLoopThatStartedInterpretedReachesItsCodeOnceBound(_ stress: String) throws {
        let flags: VMStress = stress == "preempt" ? [.preemptEveryPoll] : stress == "stop" ? [.stopEveryPoll] : []
        let r = try loopHandOverRound(flags)
        print(r.line)
        #expect(r.asked && r.bound, "\(r.line)")
        #expect(r.handedOver, "the loop stayed interpreted with its method bound: \(r.line)")
        #expect(r.answer >= 0, "\(r.line)")
    }
}
