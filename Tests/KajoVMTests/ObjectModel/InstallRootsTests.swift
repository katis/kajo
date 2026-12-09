import Foundation
import Testing
@testable import KajoVM

// The native tier's core, part 3's follow-up, item 4 (docs/modules/
// native-tier-core.md, "Part 3's follow-up as built"): the install
// primitive (97) builds the new method dictionary inside its stop through
// `ObjectMemory.allocate`, whose fallback collection has only the call's
// extra roots (the class, the selector, the method): no Process's stack and
// no worker's registers. An object held only by a Process's stack is lost
// when that allocation falls back. Shown there; fixed in docs/modules/
// primitive-stops.md, item 1 (the allocation gets the stop's roots, as the
// make primitive's heap does with `stop.roots()`, LiveMethods.swift). On
// 4499e31 both cases read answer=@1 with the holder's Process stopped on
// `primitiveFailed #at: (receiver MethodDictionary)`: the Array's entry had
// gone to the new dictionary. The fallback is forced by the object
// memory's stress flag `collectAtEveryAllocation`, which runs the same
// `collect(extraRoots:)` a full heap runs.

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
method Class removeSelector: temps=0 prim=98
end
method UndefinedObject remove temps=0
  push_nil
  push_int 13
  send globalAt: 1
  push_nil
  push_int 14
  send globalAt: 1
  send removeSelector: 1
  pop
  push_int 1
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

// What a stop inside a primitive does not see (docs/modules/
// primitive-stops.md, item 1): the same for primitive 98, a removal (the
// holder's own selector removed while the holder runs; its frame keeps the
// method).
@Test(arguments: [97, 98])
func anObjectHeldOnlyByAStackSurvivesAnInstallWhoseAllocationCollects(_ prim: Int) throws {
    let rt = try Runtime(installRootsSrc, background: 2, stress: .collectAtEveryAllocation, native: false)
    let holder = rt.method("holder")
    let cls = rt.vm.inspect { om in om.load(holder, MethodLayout.methodClass) }
    rt.vm.setGlobal(13, cls)
    rt.vm.setGlobal(14, rt.image.symbol("holder")!)
    rt.vm.setGlobal(15, holder)
    let p = rt.spawn("holder")
    let held = eventually(120, margin: "installRoots.held.\(prim)") { rt.global(12) == Oop(smallInteger: 1) }
    let collectionsBefore = rt.image.om.counters.collections
    let q = rt.spawn(prim == 97 ? "install" : "remove")
    let installed = eventually(120, margin: "installRoots.installed.\(prim)") { rt.vm.state(of: q) == .terminated }
    let collections = rt.image.om.counters.collections &- collectionsBefore
    rt.vm.setGlobalNow(11, Oop(smallInteger: 1))
    rt.waitAllTerminated(120, margin: "installRoots.end.\(prim)")
    let v = rt.vm.result(of: p)
    let failures = rt.image.om.counters.verifierFailures
    print("install-roots: prim=\(prim) held=\(held) installed=\(installed) collections=\(collections) answer=\(v) error=\(String(describing: rt.vm.error(of: p))) verifierFailures=\(failures) reports=\(rt.image.om.verifierReports.prefix(2))")
    #expect(held && installed)
    #expect(v == Oop(smallInteger: 42) && failures == 0, "the Array held only by the holder's stack was lost in the install's collection")
    rt.stop(verifyHeap: false)
}
