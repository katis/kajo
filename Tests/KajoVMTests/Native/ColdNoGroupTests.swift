import Foundation
import Synchronization
import Testing
@testable import KajoVM

// Inlined sends, part 1a, step 0 (docs/modules/inlined-sends.md): after a
// store's slow half generated code goes on in the cold function of the
// frame's method (`continue_cold`), which it finds through the method's line.
// Before part 1a it read the line's group with no test for 0, so a line
// emptied while the worker was inside the slow half sent it to a load at
// address 24 (the group's cold function). Nothing empties a line there in
// production (the store halves take no stop); part 1a's dependencies unbind
// groups whose frames run, so the path gets its test: a worker held after
// the remember half of `x:y:`'s first store (the hook `storeHalfHookKind`,
// which parks for a requested stop), the line of `x:y:` emptied by the seam
// in a host stop, then the worker released. With the test it leaves for
// the driver, as a failed `nativeResume` does, and the interpreter finishes
// `x:y:`.
//
// On the start (52db182) with the hook alone added the worker's load of the
// empty group's cold function trapped (kept in
// ~/kajo-scratch/inlining/v1/part1a/step0/item1-start.txt).

private let coldNoGroupSrc = pairSrc + """
method UndefinedObject keepHolder temps=0
  push_nil
  push_int 9
  push_lit @Pair
  send basicNew 0
  send g:put: 2
  pop
  push_int 0
  return_top
end
method UndefinedObject fill temps=0
  push_nil
  push_int 9
  send g: 1
  push_lit @Pair
  send basicNew 0
  push_int 5
  send x:y: 2
  send y 0
  return_top
end
"""

/// The hook's side: the worker held after the first store half on `holder`
/// until the test releases it, parking for any stop meanwhile.
final class StoreHalfHold: @unchecked Sendable {
    let vm: VM
    let holder: UInt64
    let inside = Atomic<Bool>(false)
    let release = Atomic<Bool>(false)
    let fired = Atomic<Bool>(false)
    let parks = Atomic<Int>(0)
    init(vm: VM, holder: Oop) { self.vm = vm; self.holder = holder.raw }

    func at(_ k: Int32, _ o: UInt64) {
        guard k == storeHalfHookKind, o == holder, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        inside.store(true, ordering: .releasing)
        let t0 = now()
        let bound: UInt64 = underThreadSanitizer ? 600_000_000_000 : 120_000_000_000
        while !release.load(ordering: .acquiring) && now() &- t0 < bound {
            if vm.parkIfStopRequested(worker: 1) { parks.add(1, ordering: .relaxed) } else { usleep(100) }
        }
    }
}

struct ColdNoGroupResult {
    var fired = false
    var unbound = 0
    var answer = Oop.none
    var error = ""
    var coldNoGroup: UInt64 = 0
    var line: String {
        "cold-no-group: fired=\(fired) unbound=\(unbound) coldNoGroup=\(coldNoGroup) "
            + "answer=\(answer.isSmallInteger ? "\(answer.smallIntegerValue)" : "\(answer)") error=\(error)"
    }
}

func coldNoGroupRound() throws -> ColdNoGroupResult {
    let rt = try Runtime(coldNoGroupSrc, background: 1, configure: { c in
        c.sliceNs = 1_000_000_000
        c.nursery.bytes = 1 << 20
    }, native: true)
    var r = ColdNoGroupResult()
    let k = rt.spawn("keepHolder")
    rt.waitAllTerminated(60)
    rt.vm.release(k)
    rt.vm.collect()  // a promote-all first: the holder is old, a new Pair young
    let holder = rt.global(9)
    guard let sel = rt.image.symbol("x:y:"), let xy = rt.image.lookup(classIndexOf(rt.image.om, holder.raw), sel) else {
        Issue.record("no Pair>>x:y:")
        rt.stop()
        return r
    }
    let box = StoreHalfHold(vm: rt.vm, holder: holder)
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, m in unsafe Unmanaged<StoreHalfHold>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn("fill")
    let bound = underThreadSanitizer ? 600.0 : 120.0
    r.fired = eventually(bound, margin: "coldNoGroup.inside") { box.inside.load(ordering: .acquiring) }
    if r.fired {
        r.unbound = rt.vm.unbindNativeForTest([xy])
        print("cold-no-group before release: unbound=\(r.unbound)")
        fflush(stdout)
    }
    box.release.store(true, ordering: .releasing)
    rt.waitAllTerminated(bound, margin: "coldNoGroup.end")
    r.answer = rt.vm.result(of: p)
    r.error = String(describing: rt.vm.error(of: p))
    r.coldNoGroup = rt.vm.nativePollCounters.coldNoGroup
    rt.vm.setNativeWrapperHook(nil)
    rt.vm.release(p)
    rt.stop()
    return r
}

@Suite(.serialized)
struct ColdNoGroupTests {
    /// The line of `x:y:` emptied while a worker is inside its first
    /// store's remember half: the worker leaves for the driver and the
    /// interpreter finishes the method (`y` reads 5).
    @Test func aStoresSlowHalfWithItsLineEmptiedLeavesForTheInterpreter() throws {
        let r = try coldNoGroupRound()
        print(r.line)
        #expect(r.fired, "the store's slow half was not reached: \(r.line)")
        #expect(r.unbound == 1, "\(r.line)")
        #expect(r.answer == Oop(smallInteger: 5), "\(r.line)")
        #expect(r.coldNoGroup == 1, "\(r.line)")
    }
}
