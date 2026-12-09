import Foundation
import Synchronization
import Testing
@testable import KajoVM

// What a stop inside a primitive does not see (docs/modules/
// primitive-stops.md, item 2): `primitiveSend` takes its method as a raw
// word and reads it again after a failed primitive (the bytecodes' count,
// `activate`, the error's selector). A primitive can stop or park before it
// fails, and in that time nothing else holds the method: no frame of it
// exists yet and the saved registers name the caller's. The test holds a
// worker at the one point between the failed primitive and the method's
// use (the hook kind `primitiveFailedHookKind`, which parks for a
// requested stop as a poll would), replaces the method in its class and
// collects; if the method was freed, it copies a decoy method until a copy
// takes the freed entry, so that a worker that reads the entry runs the
// decoy (66) where the method's own bytecodes answer 7. The interpreter's
// send and VT_INVOKE (`nativeInvoke`) both reach `primitiveSend`; the
// native run names the wrapper the method came back through.
//
// On 4499e31 with the hook alone added (part 1), the interpreter's run
// printed `freed=true landed=false tries=300` 3 of 3 and then trapped in
// the load of the freed entry (ObjectMemory.swift:206); the native run read
// `freed=false invokeAfter=true answer=7` 3 of 3, because a module bound
// at start keeps its methods as roots. The fix holds the method in the
// worker's word `primitiveMethod` for the primitive's length.

private let primitiveMethodSrc = """
method UndefinedObject failing temps=0 prim=3
  push_int 7
  return_top
end
method UndefinedObject decoy temps=0
  push_int 66
  return_top
end
method UndefinedObject run temps=0
  push_nil
  send failing 0
  return_top
end
"""

/// The hook's side: worker 1 held at the failed primitive of `target`
/// until the test releases it; whether the VT_INVOKE wrapper's hook saw the
/// same method after (the native run).
final class FailedPrimitiveHold: @unchecked Sendable {
    let vm: VM
    let target: UInt64
    let inside = Atomic<Bool>(false)
    let release = Atomic<Bool>(false)
    let fired = Atomic<Bool>(false)
    let invokeAfter = Atomic<Bool>(false)
    let parks = Atomic<Int>(0)
    init(vm: VM, target: Oop) { self.vm = vm; self.target = target.raw }

    func at(_ k: Int32, _ m: UInt64) {
        if k == NativeWrapperKind.invoke.rawValue && m == target && fired.load(ordering: .relaxed) {
            invokeAfter.store(true, ordering: .relaxed)
            return
        }
        guard k == primitiveFailedHookKind, m == target, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        inside.store(true, ordering: .releasing)
        let t0 = now()
        let bound: UInt64 = underThreadSanitizer ? 600_000_000_000 : 120_000_000_000
        while !release.load(ordering: .acquiring) && now() &- t0 < bound {
            if vm.parkIfStopRequested(worker: 1) { parks.add(1, ordering: .relaxed) } else { usleep(100) }
        }
    }
}

/// How the native run binds `failing`: with the module at start (a root),
/// late (weak once published; the iPhone's speed on `walk`, part 2), or
/// not at all (its module lowered from a `failing` of other bytecodes, so
/// the send finds no native code and goes through VT_SEND_SLOW).
enum PrimitiveMethodBinding: String { case start, late, none }

struct PrimitiveMethodResult {
    var engine = ""
    var fired = false
    var freed = false
    var landed = false
    var tries = 0
    var parks = 0
    var invokeAfter = false
    var answer = Oop.none
    var error = ""
    var line: String {
        "primitive-method: engine=\(engine) fired=\(fired) freed=\(freed) landed=\(landed) tries=\(tries) parks=\(parks) "
            + "invokeAfter=\(invokeAfter) answer=\(answer.isSmallInteger ? "\(answer.smallIntegerValue)" : "\(answer)") error=\(error)"
    }
}

/// One round: worker 1 held after `failing`'s primitive failed, the method
/// replaced and a collection run, then the decoy copied until a copy lands
/// in the freed entry (when it was freed), then the worker released.
func primitiveMethodRound(native: Bool, binding: PrimitiveMethodBinding = .start,
                          configure: (inout VMConfig) -> Void = { _ in }) throws -> PrimitiveMethodResult {
    let rt: Runtime
    switch (native, binding) {
    case (true, .late):
        rt = try Runtime(primitiveMethodSrc, background: 1, configure: { c in
            c.sliceNs = 1_000_000_000
            c.nativeBindLate = true
            c.nativePublisherThread = false
            configure(&c)
        }, native: false, units: { try NativeTest.units(for: $0, units: 2) })
        rt.publishAll()
    case (true, .none):
        let module = try moduleLowered(from: primitiveMethodSrc.replacingOccurrences(of: "  push_int 7\n", with: "  push_int 8\n"))
        rt = try Runtime(primitiveMethodSrc, background: 1, configure: { c in
            c.sliceNs = 1_000_000_000
            configure(&c)
        }, native: false, module: module)
    default:
        rt = try Runtime(primitiveMethodSrc, background: 1, configure: { c in
            c.sliceNs = 1_000_000_000
            configure(&c)
        }, native: native)
    }
    var r = PrimitiveMethodResult()
    r.engine = !native ? "interpreter" : binding == .start ? "native" : "native-\(binding.rawValue)"
    let failing = rt.method("failing")
    let box = FailedPrimitiveHold(vm: rt.vm, target: failing)
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, m in unsafe Unmanaged<FailedPrimitiveHold>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn("run")
    let bound = underThreadSanitizer ? 600.0 : 120.0
    r.fired = eventually(bound, margin: "primitiveMethod.inside.\(r.engine)") { box.inside.load(ordering: .acquiring) }
    if r.fired {
        _ = rt.vm.replaceMethods([failing])
        rt.vm.collect()
        r.freed = !rt.vm.inspect { om in om.isUsedReference(failing) && om.classIndex(of: failing) == WellKnown.method }
        if r.freed {
            var d = rt.method("decoy")
            while r.tries < 300 && !r.landed {
                r.tries += 1
                guard let c = rt.vm.replaceMethods([d]).first else { break }
                if c == failing { r.landed = true }
                d = c
            }
        }
        // Said before the worker reads the entry: on a commit where the
        // method was freed and no copy landed, the read may trap.
        print("primitive-method before release: engine=\(r.engine) freed=\(r.freed) landed=\(r.landed) tries=\(r.tries)")
        fflush(stdout)
    }
    box.release.store(true, ordering: .releasing)
    rt.waitAllTerminated(bound, margin: "primitiveMethod.end.\(r.engine)")
    r.parks = box.parks.load(ordering: .relaxed)
    r.invokeAfter = box.invokeAfter.load(ordering: .relaxed)
    r.answer = rt.vm.result(of: p)
    r.error = String(describing: rt.vm.error(of: p))
    rt.vm.setNativeWrapperHook(nil)
    rt.stop()
    return r
}

@Suite(.serialized)
struct PrimitiveMethodTests {
    @Test func aFailedPrimitivesMethodIsHeldInTheInterpretersSend() throws {
        try check(primitiveMethodRound(native: false), native: false)
    }

    @Test func aFailedPrimitivesMethodIsHeldInVTInvoke() throws {
        try check(primitiveMethodRound(native: true), native: true)
    }

    /// The iPhone's speed on `walk`, part 2: the primitive helper (VT_PRIM)
    /// with the method bound late (weak once published: nothing but the
    /// worker's word holds it while its primitive runs), and with no native
    /// code for it (VT_SEND_SLOW). Both reach `primitiveSend`.
    @Test func aFailedPrimitivesMethodIsHeldInThePrimitiveHelperBoundLate() throws {
        try check(primitiveMethodRound(native: true, binding: .late), native: true)
    }

    @Test func aFailedPrimitivesMethodIsHeldWhenItHasNoNativeCode() throws {
        try check(primitiveMethodRound(native: true, binding: .none), native: true)
    }

    /// The broken variant through the helper bound late, by hand (as the
    /// interpreter's above: the read of the freed entry traps).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_PRIMITIVE_METHOD_BROKEN"] != nil))
    func theBrokenVariantFreesTheMethodInTheHelperBoundLateByHand() throws {
        let r = try primitiveMethodRound(native: true, binding: .late) { c in c.nativeTestSwitches.primitiveMethodNotARoot = true }
        print(r.line)
        #expect(r.freed, "the broken variant kept the method: \(r.line)")
    }

    /// The broken variant (`primitiveMethodNotARoot`: the worker's word
    /// left out of the stop's roots), by hand: the method is freed while
    /// the worker holds it (`freed=true` in the line said before the
    /// release) and the worker's read of the freed entry traps
    /// (`ObjectMemory.swift:206`, the load's assertion, in a debug build),
    /// which ends the test process: it cannot live in the suite.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_PRIMITIVE_METHOD_BROKEN"] != nil))
    func theBrokenVariantFreesTheMethodByHand() throws {
        let r = try primitiveMethodRound(native: false) { c in c.nativeTestSwitches.primitiveMethodNotARoot = true }
        print(r.line)
        #expect(r.freed, "the broken variant kept the method: \(r.line)")
    }

    private func check(_ r: PrimitiveMethodResult, native: Bool) throws {
        print(r.line)
        #expect(r.fired, "the hook never fired")
        if native { #expect(r.invokeAfter, "the native run did not come back through VT_INVOKE") }
        #expect(!r.freed && r.answer == Oop(smallInteger: 7), "the method was freed while the worker held it: \(r.line)")
    }
}
