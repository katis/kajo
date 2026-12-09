import Foundation
import Testing
@testable import KajoVM

// The iPhone's speed on `walk`, part 2, step 0 (docs/modules/iphone-walk.md;
// decision 90's first table and decision 89's finding): the test seam
// `VM.forwardMethods` forwards methods in a host stop as the redefine
// primitive does, but (1) it gave `becomeForward` an empty array of extra
// roots, so the promote-all scavenge that `becomeForward` begins with ran
// from no roots at all (a young object held only by a Process's stack is
// lost), and (2) it forwarded a method whose frame is live, which the
// redefine primitive refuses ("try again when it has left"). The seam now
// gives the stop's roots and refuses as the primitive does.
//
// On 4e14405 (the tests alone) each test trapped in the load of a freed
// entry (ObjectMemory.swift:206), alone and together, 3 of 3.

private let forwardSeamSrc = """
method UndefinedObject holder temps=1
  push_lit @Array
  push_int 1
  send new: 1
  store_temp 0
  push_temp 0
  push_int 1
  push_int 42
  send at:put: 2
  pop
  push_nil
  push_int 12
  push_int 1
  send globalAt:put: 2
  pop
again:
  push_nil
  push_int 11
  send globalAt: 1
  push_nil
  identical
  jump_if_true again
  push_temp 0
  push_int 1
  send at: 1
  return_top
end
method UndefinedObject fa temps=0
  push_int 1
  return_top
end
method UndefinedObject fb temps=0
  push_int 2
  return_top
end
"""

/// A Process holds a young Array only on its stack while the seam forwards
/// two methods it does not run (`which` 0), or the method it runs
/// (`which` 1). Answers the forward's answer, the Process's answer and the
/// heap verifier's failures.
func forwardSeamRound(which: Int) throws -> (forwarded: Bool, answer: Oop, failures: UInt64, line: String) {
    let rt = try Runtime(forwardSeamSrc, background: 1, native: false)
    let p = rt.spawn("holder")
    let held = eventually(120, margin: "forwardSeam.held.\(which)") { rt.global(12) == Oop(smallInteger: 1) }
    let young = rt.vm.inspect { om in om.config.nurseryRegionBytes }
    let forwarded = which == 0 ? rt.vm.forwardMethods([rt.method("fa")], to: [rt.method("fb")])
        : rt.vm.forwardMethods([rt.method("holder")], to: [rt.method("fb")])
    rt.vm.setGlobalNow(11, Oop(smallInteger: 1))
    rt.waitAllTerminated(120, margin: "forwardSeam.end.\(which)")
    let v = rt.vm.result(of: p)
    let failures = rt.image.om.counters.verifierFailures
    let line = "forward-seam: which=\(which) held=\(held) nurseryBytes=\(young) forwarded=\(forwarded) "
        + "refusal=\(rt.vm.lastForwardRefusal ?? "none") answer=\(v) "
        + "error=\(String(describing: rt.vm.error(of: p))) verifierFailures=\(failures) reports=\(rt.image.om.verifierReports.prefix(2))"
    print(line)
    rt.stop(verifyHeap: false)
    return (forwarded, v, failures, line)
}

@Suite(.serialized)
struct ForwardSeamTests {
    /// The promote-all scavenge the forward begins with has the stop's
    /// roots: the Array held only by the holder's stack survives.
    @Test func anObjectHeldOnlyByAStackSurvivesTheSeamsForward() throws {
        let r = try forwardSeamRound(which: 0)
        #expect(r.forwarded)
        #expect(r.answer == Oop(smallInteger: 42) && r.failures == 0, "the Array held only by the stack was lost: \(r.line)")
    }

    /// A method whose frame is live is refused, as the redefine primitive
    /// refuses it; the Process goes on in it and answers.
    @Test func theSeamRefusesAMethodWhoseFrameIsLive() throws {
        let r = try forwardSeamRound(which: 1)
        #expect(!r.forwarded, "the seam forwarded a running method: \(r.line)")
        #expect(r.answer == Oop(smallInteger: 42) && r.failures == 0, "\(r.line)")
    }
}
