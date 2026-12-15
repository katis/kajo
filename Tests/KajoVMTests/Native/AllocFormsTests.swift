import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// Inlined sends, part 4 (docs/modules/inlined-sends.md, "Part 4: allocation
// in compiled code"): the allocations compiled code asks the VM for, split
// (step 1), and the forms that make them in compiled code.

let allocSrc = """

class AllocCell Object 2
method Object aNew temps=0 prim=4
  push_nil
  return_top
end
method Object aNew: temps=0 prim=3
  push_nil
  return_top
end
; t0 = n, t1 = i
method UndefinedObject allocs: temps=1
  push_int 0
  store_temp 1
again:
  push_temp 1
  push_temp 0
  lt
  jump_if_false done
  push_closure b0 0
  pop
  push_temp 1
  push_closure b1 1
  pop
  push_new_array 3
  pop
  push_lit @AllocCell
  send aNew 0
  pop
  push_lit @Array
  push_int 5
  send aNew: 1
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump again
done:
  push_temp 1
  return_top
block b0 args=0 copied=0 temps=0
  push_nil
  block_return
block b1 args=0 copied=1 temps=0
  push_temp 0
  block_return
end
"""

/// A runtime over the allocations' source, the compile thread driven by the
/// test, the special sends and inlining off.
func allocRuntime(configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try hotRuntime(retireSrc + formsSrc + allocSrc, ticks: 1 << 30, calls: 65535, thread: false, inline: false,
                   specialSends: false, configure: configure)
}

@Suite(.serialized)
struct AllocSplitTests {
    /// Step 1: the tally's split of the allocations a compiled loop asks
    /// the VM for (`NativeSlowTally.alloc`): two closures with no home (0
    /// and 1 copied values, every value an immediate or old), an Array of 3
    /// nils, `basicNew` of `AllocCell` (a kasm class is of the variable kind) and `basicNew: 5` of Array, each
    /// an iteration, counted by home, copied count, size, kind, body bytes
    /// and class.
    @Test func theTallySplitsEachAllocationByWhatItMakes() throws {
        let rt = try allocRuntime()
        for m in ["allocs:", "aNew", "aNew:"] { rt.compileForms(m) }
        let n: Int64 = 100
        let answer = rt.formAnswer("allocs:", [Oop(smallInteger: n)])
        rt.vm.shutdown()
        typealias T = NativeSlowTally
        func w(_ k: Int) -> UInt64 { rt.vm.nativeSlowWord(k) }
        let cell = try #require(rt.image.classIndex(named: "AllocCell"))
        let line = "alloc-split answer=\(answer) home=\((0..<4).map { w(T.closureHome + $0) }) copied0=\(w(T.closureCopied)) "
            + "copied1=\(w(T.closureCopied + 1)) foreign=\(w(T.closureForeign)) eligible=\(w(T.closureEligible)) "
            + "array3=\(w(T.newArray + 3)) p4kinds=\((0..<8).map { w(T.p4Kind + $0) }) p3variable=\(w(T.p3Kind + 1)) p3bytes1-64=\(w(T.p3Bytes + 1)) "
            + "p3array=\(w(T.p3Class + Int(WellKnown.array))) p4cell=\(w(T.p4Class + Int(cell)))"
        print(line)
        let u = UInt64(n)
        #expect(answer == "\(Oop(smallInteger: n).raw)", "\(line)")
        #expect((0..<4).map { w(T.closureHome + $0) } == [2 * u, 0, 0, 0], "\(line)")
        #expect(w(T.closureCopied) == u && w(T.closureCopied + 1) == u && w(T.closureForeign) == 0 && w(T.closureEligible) == 2 * u, "\(line)")
        #expect(w(T.newArray + 3) == u && w(T.p4Kind + 1) == u && w(T.p3Kind + 1) == u && w(T.p3Bytes + 1) == u, "\(line)")
        #expect(w(T.p3Class + Int(WellKnown.array)) == u && w(T.p4Class + Int(cell)) == u, "\(line)")
        rt.stop()
    }
}
