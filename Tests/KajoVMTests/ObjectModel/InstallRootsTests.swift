import Foundation
import Testing
@testable import KajoVM

// The native tier's core, part 3's follow-up, item 4 (docs/modules/
// native-tier-core.md, "Part 3's follow-up as built"): the install
// primitive (97) builds the new method dictionary inside its stop through
// `ObjectMemory.allocate`, whose fallback collection has only the call's
// extra roots (the class, the selector, the method): no Process's stack and
// no worker's registers. An object held only by a Process's stack is lost
// when that allocation falls back. Shown, not fixed (the fix is a module of
// its own): this test fails, and it runs only by hand
// (KAJO_INSTALL_ROOTS_BY_HAND=1). The make primitive (143) is not exposed:
// its heap passes the stop's roots (`stop.roots()`, LiveMethods.swift).
// The fallback is forced by the object memory's stress flag
// `collectAtEveryAllocation`, which runs the same `collect(extraRoots:)` a
// full heap runs.

private let installRootsSrc = """
method Class addSelector:withMethod: temps=0 prim=97
end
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
method UndefinedObject install temps=0
  push_nil
  push_int 13
  send globalAt: 1
  push_nil
  push_int 14
  send globalAt: 1
  push_nil
  push_int 15
  send globalAt: 1
  send addSelector:withMethod: 2
  pop
  push_int 1
  return_top
end
"""

@Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_INSTALL_ROOTS_BY_HAND"] != nil))
func anObjectHeldOnlyByAStackSurvivesAnInstallWhoseAllocationCollects() throws {
    let rt = try Runtime(installRootsSrc, background: 2, stress: .collectAtEveryAllocation, native: false)
    let holder = rt.method("holder")
    let cls = rt.vm.inspect { om in om.load(holder, MethodLayout.methodClass) }
    rt.vm.setGlobal(13, cls)
    rt.vm.setGlobal(14, rt.image.symbol("holder")!)
    rt.vm.setGlobal(15, holder)
    let p = rt.spawn("holder")
    let held = eventually(120, margin: nil) { rt.global(12) == Oop(smallInteger: 1) }
    let collectionsBefore = rt.image.om.counters.collections
    let q = rt.spawn("install")
    let installed = eventually(120) { rt.vm.state(of: q) == .terminated }
    let collections = rt.image.om.counters.collections &- collectionsBefore
    rt.vm.setGlobalNow(11, Oop(smallInteger: 1))
    rt.waitAllTerminated(120)
    let v = rt.vm.result(of: p)
    let failures = rt.image.om.counters.verifierFailures
    print("install-roots: held=\(held) installed=\(installed) collections=\(collections) answer=\(v) error=\(String(describing: rt.vm.error(of: p))) verifierFailures=\(failures) reports=\(rt.image.om.verifierReports.prefix(2))")
    #expect(held && installed)
    #expect(v == Oop(smallInteger: 42) && failures == 0, "the Array held only by the holder's stack was lost in the install's collection")
    rt.stop(verifyHeap: false)
}
