import Foundation
import Testing
@testable import KajoVM

// The product's configuration on real code, part 2, step 0 (docs/modules/
// product-config.md; decision 92's open item "no test steps a Process
// through primitive 158 against the token"). A Process steps itself into
// (primitive 158) from native code: `primStep:frame:` is a primitive method
// with native code, so its activation is one tail call of the shared
// `k_prim` and the VM runs it in the primitive helper (VT_PRIM,
// `nativePrimitiveSend`). The helper may answer "go on" (native code goes
// on at the caller's resume point with no `nativeContinue`) only while the
// worker's token `Worker.goOn` says no stop and no step came since the
// frame was checked. Primitive 158 bumps `goOn.stops`, so the helper takes
// `nativeContinue`, which finds the Process stepping and hands its frame
// to the interpreter at once (rule 11: a stepped Process runs
// interpreted). With the broken variant `goOnIgnoresStops` (primitive 158
// does not bump the token) the helper answers "go on" and the stepped
// frame goes on natively until its next poll.

private let stepTokenSrc = """
method Process primStep:frame: temps=0 prim=158
  push_nil
  return_top
end
method Process stopForDebugger temps=0
  push_self
  push_int 0
  push_nil
  send primStep:frame: 2
  return_top
end
method UndefinedObject plus: temps=0
  push_temp 0
  push_int 1
  add
  return_top
end
method UndefinedObject stepped temps=0
  push_nil
  send activeProcess 0
  push_int 1
  push_this_context
  send primStep:frame: 2
  pop
  push_nil
  push_int 40
  send plus: 1
  push_nil
  push_int 0
  send plus: 1
  add
  return_top
end
"""

struct StepTokenResult {
    var answer: Int64 = 0
    var stepStops: UInt64 = 0
    var stepping: UInt64 = 0
    var goOn = NativeGoOn()
    var line: String {
        "step-token: answer=\(answer) stepStops=\(stepStops) toInterpreterStepping=\(stepping) primCalls=\(goOn.primCalls) "
            + "primGoOn=\(goOn.primGoOn) primAfterStop=\(goOn.primAfterStop) primOther=\(goOn.primOther)"
    }
}

func stepTokenRound(broken: Bool) throws -> StepTokenResult {
    let rt = try Runtime(stepTokenSrc, background: 1, configure: { c in
        c.nativeTestSwitches.goOnIgnoresStops = broken
    }, native: true)
    let p = rt.spawn("stepped")
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "stepToken.end.\(broken ? "broken" : "head")")
    var r = StepTokenResult()
    r.answer = rt.result(p)
    r.stepStops = rt.vm.counters[.stepStops]
    r.stepping = rt.vm.nativeCounters.toInterpreterStepping
    r.goOn = rt.vm.goOnCounters
    rt.stop()
    return r
}

@Suite(.serialized)
struct StepTokenTests {
    @Test
    func aStepThroughPrimitive158FromNativeCodeLeavesTheHelperForTheInterpreter() throws {
        try check(stepTokenRound(broken: false))
    }

    /// The broken variant `goOnIgnoresStops`, by hand
    /// (`KAJO_STEP_TOKEN_BROKEN=1`): the same checks, which fail on the
    /// helper's answer (it answers go on after the step: `primAfterStop=0`).
    /// The answer and the step's stop are the same as the head's in this
    /// program: the frame runs natively only until its next poll, where the
    /// countdown of 1 that primitive 158 set stops it as it would have.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_STEP_TOKEN_BROKEN"] != nil))
    func theBrokenVariantFailsTheChecksByHand() throws {
        try check(stepTokenRound(broken: true))
    }

    /// The step through primitive 158 from native code: the helper takes
    /// `nativeContinue` after the step (counted as after a stop), which
    /// hands the stepped frame to the interpreter; the step stops the
    /// Process at its next poll and the answer is the plain run's.
    private func check(_ r: StepTokenResult) throws {
        print(r.line)
        #expect(r.answer == 42, "\(r.line)")
        #expect(r.stepStops >= 1, "\(r.line)")
        #expect(r.goOn.primCalls >= 2, "primStep:frame: never went through the helper: \(r.line)")
        #expect(r.goOn.primAfterStop >= 1, "the helper answered go on after the step: \(r.line)")
        #expect(r.stepping >= 1, "the stepped frame was not handed to the interpreter: \(r.line)")
    }
}
