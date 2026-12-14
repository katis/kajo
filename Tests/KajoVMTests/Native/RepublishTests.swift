import Foundation
import Synchronization
import Testing
@testable import KajoVM

// Inlined sends, part 1b, step 0, item 1 (docs/modules/inlined-sends.md,
// "Part 1b as revised after part 1a"; the model: docs/models/native-tier.md,
// "Part 1b of inlined sends, step 0", the rule `republishAfterCodeEpoch`):
// the polls leave after a stop that unbound a group, but every other
// wrapper returns through `nativeContinue`, which goes on inline in the
// code the worker is in whenever the frame's line names any group. So a
// method unbound for a dependency and published again while a worker is
// parked inside a primitive goes on in its old code.
//
// The forcing test, with the compile thread's steps driven by the test
// (`--jit hot`, no thresholds reached): `loopP:` (which sends the
// primitive method `pid:` in a loop) and `spin:` are compiled in one batch,
// so their unit keeps a live group and never retires (no trap is met);
// `loopP:` depends on `f5:` (the seam). Worker 1 runs `loopP:`'s code and is
// held inside the primitive's wrapper (the hook of kind invoke, method
// `pid:`); `f5:` is forwarded (a stop unbinds `loopP:` for its dependency);
// the test asks for `loopP:` again and runs one compile step; then the
// worker is released.
//
// What it reads: `republishedInside`, `loopP:` bound again while the worker
// was still inside native code; `leftAfterStop`, polls that left native
// code after a stop, which only a worker that went on in its old code
// meets (one that came back to an empty line goes on interpreted and
// enters the new code through the driver, which takes the stop's token).

struct RepublishResult {
    var bound = false
    var inside = false
    var unbound = false
    var republishedInside = false
    var boundAfter = false
    var answer: Int64 = 0
    var leftAfterStop: UInt64 = 0
    var line = ""
}

func republishRound(configure: (inout VMConfig) -> Void = { _ in }) throws -> RepublishResult {
    let rt = try hotRuntime(ticks: 1 << 30, calls: 65535, thread: false) { c in
        c.sliceNs = 1_000_000_000
        configure(&c)
    }
    var r = RepublishResult()
    let m = rt.method("loopP:"), n = rt.method("spin:"), d = rt.method("f5:"), to = rt.method("f4:"), pid = rt.method("pid:")
    rt.vm.declareNativeDependencies(m, [d])
    #expect(rt.vm.jitAskForTest(m) && rt.vm.jitAskForTest(n))
    rt.compileAll()
    r.bound = rt.vm.isNativeBound(m) && rt.vm.isNativeBound(n)
    let box = InsideWrapper(vm: rt.vm, kind: .invoke, target: pid)
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, mm in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(k, mm) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn("loopP:", [Oop(smallInteger: 5000)])
    let wide = underThreadSanitizer ? 600.0 : 120.0
    r.inside = eventually(wide, margin: "republish.inside") { box.inside.load(ordering: .acquiring) }
    if r.inside {
        #expect(rt.vm.forwardMethods([d], to: [to]), "the forward was refused: \(rt.vm.lastForwardRefusal ?? "")")
        r.unbound = !rt.vm.isNativeBound(m)
        #expect(rt.vm.jitAskForTest(m))
        rt.compileAll()
        r.republishedInside = rt.vm.isNativeBound(m) && rt.vm.nativeCodeEpochWord(worker: 1) != codeQuiescent
        box.release.store(true, ordering: .releasing)
    } else {
        Issue.record("the hook never fired: \(rt.jitLine)")
    }
    rt.waitAllTerminated(wide, margin: "republish.end")
    r.answer = rt.result(p)
    rt.vm.setNativeWrapperHook(nil)
    // After the worker left native code the request goes through.
    rt.compileAll()
    r.boundAfter = rt.vm.isNativeBound(m)
    rt.vm.withWorldStopped {}
    r.leftAfterStop = rt.vm.nativePollCounters.leftAfterStop
    r.line = "republish bound=\(r.bound) inside=\(r.inside) unbound=\(r.unbound) republishedInside=\(r.republishedInside) "
        + "boundAfter=\(r.boundAfter) answer=\(r.answer) leftAfterStop=\(r.leftAfterStop) "
        + "toInterpreterUnbound=\(rt.vm.nativeCounters.toInterpreterUnbound) primAfterStop=\(rt.vm.goOnCounters.primAfterStop) "
        + "depUnboundForward=\(rt.counter(.nativeDepUnboundForward)) rebindDeferred=\(rt.counter(.nativeRebindDeferred)) \(rt.jitLine) messages=\(rt.nativeMessages)"
    print(r.line)
    rt.stop(verifyHeap: false)
    return r
}

@Suite(.serialized)
struct RepublishTests {
    /// The rule: a method unbound for a dependency while a worker was inside
    /// native code is not published again before that worker left; the
    /// worker comes back from the wrapper to an empty line and goes on
    /// interpreted; the right answer; the request goes through afterwards.
    @Test func aMethodUnboundForADependencyIsNotPublishedAgainWhileAWorkerIsInside() throws {
        let r = try republishRound()
        #expect(r.bound && r.inside && r.unbound, "\(r.line)")
        #expect(!r.republishedInside, "republished under a worker inside a wrapper: \(r.line)")
        #expect(r.leftAfterStop == 0, "the worker went on in its old code: \(r.line)")
        #expect(r.answer == 5000 && r.boundAfter, "\(r.line)")
        #expect(r.line.contains("failures=0"), "\(r.line)")
        #expect(r.line.contains("rebindDeferred=1"), "\(r.line)")
    }

    /// The broken variant `republishBeforeCodeEpoch` (the start's code): the
    /// method is published again under the worker inside the wrapper, which
    /// goes on in its old code (a poll after the stop leaves it), and the
    /// verifier reports the publication.
    @Test func withoutTheWaitTheMethodIsPublishedUnderTheWorkerAndTheVerifierReportsIt() throws {
        let r = try republishRound { c in c.nativeDepSwitches.republishBeforeCodeEpoch = true }
        #expect(r.republishedInside && r.leftAfterStop > 0, "\(r.line)")
        #expect(!r.line.contains("failures=0"), "the verifier was silent: \(r.line)")
        #expect(r.answer == 5000, "\(r.line)")
    }
}
