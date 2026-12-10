import Foundation
import Synchronization
import Testing
@testable import KajoVM

// The product's configuration on real code, part 2, step 0 (docs/modules/
// product-config.md; decision 92's finding by the main session's reading):
// `markedSend` (a send the VM makes with a marker: `cannotReturn:`,
// `aboutToReturn:through:`, `modificationForbiddenAt:value:`, the
// interrupts) looks up the `doesNotUnderstand:` handler when the receiver
// does not understand the selector, and holds it as a raw word across the
// Message's two allocations, each of which can stall, park for another
// worker's stop or stop the world. This test has the shape of
// `DNUHandlerTests`: worker 1 is held at the one point after the lookup and
// before the allocations (the hook kind `markedHandlerHookKind`, which
// parks for a requested stop as an allocation would), the handler is
// replaced in its class and a collection runs; if the handler was freed, a
// decoy is copied until a copy takes the freed entry. The send is a
// `store_ivar` into a read-only Cell, whose class has no
// `modificationForbiddenAt:value:`: the store's marked send (discard) goes
// to `Cell>>doesNotUnderstand:`, which writes 7 into global 4 (the decoy
// writes 66); the run answers global 4.
//
// On b974ac7 (the hook alone added) the interpreter's run read `freed=true
// landed=false tries=300` and trapped at `ObjectMemory.swift:325` 3 of 3;
// the native run `freed=false answer=7` (a module bound at start keeps its
// methods as roots). The fix holds the handler in the worker's word
// `primitiveMethod` across the allocations.

private let markedHandlerSrc = """
class Cell Object 1
method Object setReadOnly: temps=0 prim=93
end
method Cell doesNotUnderstand: temps=0
  push_nil
  push_int 4
  push_int 7
  send globalAt:put: 2
  return_top
end
method Cell decoy: temps=0
  push_nil
  push_int 4
  push_int 66
  send globalAt:put: 2
  return_top
end
method Cell x: temps=0
  push_temp 0
  store_ivar 0
  push_self
  return_top
end
method UndefinedObject run temps=1
  push_lit @Cell
  send basicNew 0
  store_temp 0
  push_temp 0
  push_true
  send setReadOnly: 1
  pop
  push_temp 0
  push_int 5
  send x: 1
  pop
  push_nil
  push_int 4
  send globalAt: 1
  return_top
end
"""

/// The hook's side: worker 1 held in `markedSend` with `target` as its
/// handler until the test releases it.
final class MarkedHandlerHold: @unchecked Sendable {
    let vm: VM
    let target: UInt64
    let inside = Atomic<Bool>(false)
    let release = Atomic<Bool>(false)
    let fired = Atomic<Bool>(false)
    let parks = Atomic<Int>(0)
    init(vm: VM, target: Oop) { self.vm = vm; self.target = target.raw }

    func at(_ k: Int32, _ m: UInt64) {
        guard k == markedHandlerHookKind, m == target, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        inside.store(true, ordering: .releasing)
        let t0 = now()
        let bound: UInt64 = underThreadSanitizer ? 600_000_000_000 : 120_000_000_000
        while !release.load(ordering: .acquiring) && now() &- t0 < bound {
            if vm.parkIfStopRequested(worker: 1) { parks.add(1, ordering: .relaxed) } else { usleep(100) }
        }
    }
}

/// One round: worker 1 held in `markedSend` before the Message's
/// allocations, the handler replaced and a collection run, then the decoy
/// copied until a copy lands in the freed entry (when it was freed), then
/// the worker released.
func markedHandlerRound(native: Bool, configure: (inout VMConfig) -> Void = { _ in }) throws -> DNUHandlerResult {
    let rt = try Runtime(markedHandlerSrc, background: 1, configure: { c in
        c.sliceNs = 1_000_000_000
        configure(&c)
    }, native: native)
    var r = DNUHandlerResult()
    r.engine = native ? "native" : "interpreter"
    guard let cell = rt.image.classIndex(named: "Cell"), let dnu = rt.image.symbol("doesNotUnderstand:"),
          let handler = rt.image.lookup(cell, dnu), let decoySel = rt.image.symbol("decoy:"),
          let decoy = rt.image.lookup(cell, decoySel) else {
        Issue.record("no Cell, handler or decoy")
        rt.stop()
        return r
    }
    let box = MarkedHandlerHold(vm: rt.vm, target: handler)
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, m in unsafe Unmanaged<MarkedHandlerHold>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn("run")
    let bound = underThreadSanitizer ? 600.0 : 120.0
    r.fired = eventually(bound, margin: "markedHandler.inside.\(r.engine)") { box.inside.load(ordering: .acquiring) }
    if r.fired {
        _ = rt.vm.replaceMethods([handler])
        rt.vm.collect()
        r.freed = !rt.vm.inspect { om in om.isUsedReference(handler) && om.classIndex(of: handler) == WellKnown.method }
        if r.freed {
            var d = decoy
            while r.tries < 300 && !r.landed {
                r.tries += 1
                guard let c = rt.vm.replaceMethods([d]).first else { break }
                if c == handler { r.landed = true }
                d = c
            }
        }
        // Said before the worker reads the entry: on a commit where the
        // handler was freed and no copy landed, the read may trap.
        print("marked-handler before release: engine=\(r.engine) freed=\(r.freed) landed=\(r.landed) tries=\(r.tries)")
        fflush(stdout)
    }
    box.release.store(true, ordering: .releasing)
    rt.waitAllTerminated(bound, margin: "markedHandler.end.\(r.engine)")
    r.parks = box.parks.load(ordering: .relaxed)
    r.answer = rt.vm.result(of: p)
    r.error = String(describing: rt.vm.error(of: p))
    rt.vm.setNativeWrapperHook(nil)
    rt.stop()
    return r
}

@Suite(.serialized)
struct MarkedHandlerTests {
    @Test
    func aMarkedSendsHandlerIsHeldAcrossItsAllocationsInTheInterpreter() throws {
        try check(markedHandlerRound(native: false))
    }

    @Test
    func aMarkedSendsHandlerIsHeldAcrossItsAllocationsNatively() throws {
        try check(markedHandlerRound(native: true))
    }

    /// The broken variant (`primitiveMethodNotARoot`: the worker's word
    /// left out of the stop's roots), by hand: the handler is freed while
    /// the worker holds it.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_MARKED_HANDLER_BROKEN"] != nil))
    func theBrokenVariantFreesTheHandlerByHand() throws {
        let r = try markedHandlerRound(native: false) { c in c.nativeTestSwitches.primitiveMethodNotARoot = true }
        print(r.line.replacingOccurrences(of: "dnu-handler:", with: "marked-handler:"))
        #expect(r.freed, "the broken variant kept the handler: \(r.line)")
    }

    private func check(_ r: DNUHandlerResult) throws {
        print(r.line.replacingOccurrences(of: "dnu-handler:", with: "marked-handler:"))
        #expect(r.fired, "the hook never fired")
        #expect(!r.freed && r.answer == Oop(smallInteger: 7), "the handler was freed while the worker held it: \(r.line)")
    }
}
