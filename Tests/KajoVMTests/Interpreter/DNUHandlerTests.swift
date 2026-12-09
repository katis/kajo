import Foundation
import Synchronization
import Testing
@testable import KajoVM

// The iPhone's speed on `walk`, part 2, step 0 (docs/modules/iphone-walk.md;
// decision 90's finding): `doesNotUnderstand` looks the handler
// (`doesNotUnderstand:`) up and holds it as a raw word across the two
// allocations of its Message, each of which can stall, park for another
// worker's stop or stop the world. Meanwhile only the class's method
// dictionary holds the handler. The test holds worker 1 at the one point
// after the lookup and before the allocations (the hook kind
// `dnuHandlerHookKind`, which parks for a requested stop as an allocation
// would), replaces the handler in its class and collects; if the handler
// was freed, it copies a decoy method until a copy takes the freed entry,
// so a worker that reads the entry runs the decoy (66) where the handler
// answers 7. The interpreter's send and VT_SEND_SLOW (`nativeSendSlow`, a
// native send whose lookup found nothing) both reach `doesNotUnderstand`.
//
// On dd2f029 (the hook alone added) the interpreter's run read `freed=true
// answer=@1` with a nursery verifier failure ("root @412 names a freed
// entry") 3 of 3; the native run `freed=false answer=7` 3 of 3, because a
// module bound at start keeps its methods as roots. The fix holds the
// handler in the worker's word `primitiveMethod` across the allocations.

private let dnuHandlerSrc = """
method UndefinedObject doesNotUnderstand: temps=0
  push_int 7
  return_top
end
method UndefinedObject decoy temps=0
  push_int 66
  return_top
end
method UndefinedObject run temps=0
  push_nil
  send zork 0
  return_top
end
"""

/// The hook's side: worker 1 held in `doesNotUnderstand` with `target` as
/// its handler until the test releases it.
final class DNUHandlerHold: @unchecked Sendable {
    let vm: VM
    let target: UInt64
    let inside = Atomic<Bool>(false)
    let release = Atomic<Bool>(false)
    let fired = Atomic<Bool>(false)
    let parks = Atomic<Int>(0)
    init(vm: VM, target: Oop) { self.vm = vm; self.target = target.raw }

    func at(_ k: Int32, _ m: UInt64) {
        guard k == dnuHandlerHookKind, m == target, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        inside.store(true, ordering: .releasing)
        let t0 = now()
        let bound: UInt64 = underThreadSanitizer ? 600_000_000_000 : 120_000_000_000
        while !release.load(ordering: .acquiring) && now() &- t0 < bound {
            if vm.parkIfStopRequested(worker: 1) { parks.add(1, ordering: .relaxed) } else { usleep(100) }
        }
    }
}

struct DNUHandlerResult {
    var engine = ""
    var fired = false
    var freed = false
    var landed = false
    var tries = 0
    var parks = 0
    var answer = Oop.none
    var error = ""
    var line: String {
        "dnu-handler: engine=\(engine) fired=\(fired) freed=\(freed) landed=\(landed) tries=\(tries) parks=\(parks) "
            + "answer=\(answer.isSmallInteger ? "\(answer.smallIntegerValue)" : "\(answer)") error=\(error)"
    }
}

/// One round: worker 1 held in `doesNotUnderstand` before the Message's
/// allocations, the handler replaced and a collection run, then the decoy
/// copied until a copy lands in the freed entry (when it was freed), then
/// the worker released.
func dnuHandlerRound(native: Bool, configure: (inout VMConfig) -> Void = { _ in }) throws -> DNUHandlerResult {
    let rt = try Runtime(dnuHandlerSrc, background: 1, configure: { c in
        c.sliceNs = 1_000_000_000
        configure(&c)
    }, native: native)
    var r = DNUHandlerResult()
    r.engine = native ? "native" : "interpreter"
    let handler = rt.method("doesNotUnderstand:")
    let box = DNUHandlerHold(vm: rt.vm, target: handler)
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, m in unsafe Unmanaged<DNUHandlerHold>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn("run")
    let bound = underThreadSanitizer ? 600.0 : 120.0
    r.fired = eventually(bound, margin: "dnuHandler.inside.\(r.engine)") { box.inside.load(ordering: .acquiring) }
    if r.fired {
        _ = rt.vm.replaceMethods([handler])
        rt.vm.collect()
        r.freed = !rt.vm.inspect { om in om.isUsedReference(handler) && om.classIndex(of: handler) == WellKnown.method }
        if r.freed {
            var d = rt.method("decoy")
            while r.tries < 300 && !r.landed {
                r.tries += 1
                guard let c = rt.vm.replaceMethods([d]).first else { break }
                if c == handler { r.landed = true }
                d = c
            }
        }
        // Said before the worker reads the entry: on a commit where the
        // handler was freed and no copy landed, the read may trap.
        print("dnu-handler before release: engine=\(r.engine) freed=\(r.freed) landed=\(r.landed) tries=\(r.tries)")
        fflush(stdout)
    }
    box.release.store(true, ordering: .releasing)
    rt.waitAllTerminated(bound, margin: "dnuHandler.end.\(r.engine)")
    r.parks = box.parks.load(ordering: .relaxed)
    r.answer = rt.vm.result(of: p)
    r.error = String(describing: rt.vm.error(of: p))
    rt.vm.setNativeWrapperHook(nil)
    rt.stop()
    return r
}

@Suite(.serialized)
struct DNUHandlerTests {
    @Test
    func aDoesNotUnderstandHandlerIsHeldAcrossItsAllocationsInTheInterpreter() throws {
        try check(dnuHandlerRound(native: false))
    }

    @Test
    func aDoesNotUnderstandHandlerIsHeldAcrossItsAllocationsNatively() throws {
        try check(dnuHandlerRound(native: true))
    }

    /// The broken variant (`primitiveMethodNotARoot`: the worker's word
    /// left out of the stop's roots), by hand: the handler is freed while
    /// the worker holds it, and the run's verifier failure fails the
    /// runtime's own check at its stop.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_DNU_HANDLER_BROKEN"] != nil))
    func theBrokenVariantFreesTheHandlerByHand() throws {
        let r = try dnuHandlerRound(native: false) { c in c.nativeTestSwitches.primitiveMethodNotARoot = true }
        print(r.line)
        #expect(r.freed, "the broken variant kept the handler: \(r.line)")
    }

    private func check(_ r: DNUHandlerResult) throws {
        print(r.line)
        #expect(r.fired, "the hook never fired")
        #expect(!r.freed && r.answer == Oop(smallInteger: 7), "the handler was freed while the worker held it: \(r.line)")
    }
}
