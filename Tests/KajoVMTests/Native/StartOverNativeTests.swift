import Foundation
import Synchronization
import Testing
@testable import KajoVM

// A size read before an allocation that waits (docs/modules/
// size-read-before-allocation.md), on compiled code's way: a primitive
// method's activation (`k_prim`, VT_PRIM) runs its primitive in
// `primitiveSend`, as the interpreter's send does, so a primitive whose
// allocation parked starts over there too. The orders the interpreter's
// sends make are in SizeReadBeforeAllocationTests.

private let copySrc = """
method Object soCopy temps=0 prim=96
  push_nil
  return_top
end
method Object soSize temps=0 prim=95
  push_nil
  return_top
end
method Object soBecome: temps=0 prim=8
  push_nil
  return_top
end
; t0 = the object, t1 = n, t2 = i. How many copies had another size than
; the object, asked right after the copy: 0 or 1.
method UndefinedObject copy:times: temps=1
  push_int 0
  store_temp 2
again:
  push_temp 2
  push_temp 1
  lt
  jump_if_false done
  push_temp 0
  send soCopy 0
  send soSize 0
  push_temp 0
  send soSize 0
  eq
  jump_if_false bad
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump again
bad:
  push_int 1
  return_top
done:
  push_int 0
  return_top
end
method UndefinedObject swap:with: temps=0
  push_temp 0
  push_temp 1
  send soBecome: 1
  pop
  push_int 1
  return_top
end
"""

/// Holds the first worker whose allocation of an Array found no room until
/// another worker has asked for a stop. It answers what a young
/// collection asks of it meanwhile (a round, its epoch): no stop is asked for
/// while one is open.
private final class HoldAtAllocation: @unchecked Sendable {
    let vm: VM
    let inside = Atomic<Bool>(false), met = Atomic<Bool>(false)
    init(_ vm: VM) { self.vm = vm }

    func at(_ k: Int32, _ v: UInt64) {
        guard k == allocationWaitHookKind, v & 0xFFFF_FFFF == WellKnown.array, !inside.exchange(true, ordering: .acquiringAndReleasing) else { return }
        met.store(eventually(120, margin: "startOver.native.requested") {
            unsafe vm.state.pointee.safepointLock.lock()
            let requested = unsafe vm.state.pointee.safepoint.pointee.requested
            unsafe vm.state.pointee.safepointLock.unlock()
            if !requested {
                let w = unsafe vm.state.worker(Int(v >> 32))
                unsafe epochAdvance(vm.state, w)
                unsafe serviceRounds(vm.state, w)
            }
            return requested
        }, ordering: .releasing)
    }
}

@Test(arguments: [false, true])
func aPrimitiveCompiledCodeCallsStartsOver(broken: Bool) throws {
    let rt = try hotRuntime(copySrc, atStart: ["copy:times:", "soCopy", "soSize"], background: 2, configure: { c in
        c.nursery.bytes = 65536
        c.startOverSwitches.placesAfterPark = broken
    })
    let small = rt.vm.newArray(2), large = rt.vm.newArray(40)
    rt.vm.setGlobal(1, large)  // held until the swap's Process names it
    let hold = HoldAtAllocation(rt.vm)
    var hook = NativeWrapperHook()
    unsafe hook.context = Unmanaged.passUnretained(hold).toOpaque()
    unsafe hook.at = { ctx, k, v in unsafe Unmanaged<HoldAtAllocation>.fromOpaque(ctx!).takeUnretainedValue().at(k, v) }
    let p = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    unsafe p.initialize(to: hook)
    rt.vm.setNativeWrapperHook(p)
    let copies = rt.spawn("copy:times:", [small, Oop(smallInteger: 20000)])
    try #require(eventually(120, margin: "startOver.native.inside") { hold.inside.load(ordering: .acquiring) })
    let swap = rt.spawn("swap:with:", [small, large])
    rt.waitAllTerminated(120, margin: "startOver.native.end")
    rt.vm.setNativeWrapperHook(nil)
    p.deallocate()
    let rounds = rt.vm.mostStartOverRounds
    let bound = rt.vm.isNativeBound(rt.method("soCopy"))
    let wrong = rt.result(copies), swapped = rt.result(swap)
    rt.vm.shutdown()
    let helper = rt.vm.goOnCounters
    let line = "start-over native broken=\(broken) young=\(rt.vm.hasYoungCollection) met=\(hold.met.load(ordering: .acquiring)) swapped=\(swapped) wrongCopies=\(wrong) rounds=\(rounds) copyBound=\(bound) primCalls=\(helper.primCalls)"
    print(line)
    #expect(hold.met.load(ordering: .acquiring) && swapped == 1 && bound, "the order was not made: \(line)")
    #expect(helper.primCalls >= (broken ? 1000 : 20000), "the copies did not go through compiled code's call: \(line)")
    #expect(broken ? wrong == 1 && rounds == 0 : wrong == 0 && rounds == 1, "\(line)")
    #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
    rt.stop(shutdown: false)
}
