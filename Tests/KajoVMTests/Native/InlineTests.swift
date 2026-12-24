import Foundation
import Synchronization
import Testing
@testable import KajoVM

// Inlined sends, part 1b (docs/modules/inlined-sends.md, "Part 1b" and "Part
// 1b as revised after part 1a"; ADR 0016): a worker that asks for a hot
// method names up to four callees from its lookup caches, and the compile
// thread's code runs an eligible callee's body in the caller behind the
// send's own probe, with no frame, writing the frame only on the way out.
//
// Most tests drive the compile thread's steps on their own thread
// (`compileNativeNext`, `--jit hot` with no threshold reached) and ask for
// the caller with its guesses as a worker's `jitCount` would
// (`jitAskForTest(_:guesses:)`), so the test decides what is compiled and
// when.

let inlineSrc = """

class ICell Object 2
method ICell x temps=0
  push_ivar 0
  return_top
end
method ICell x: temps=0
  push_temp 0
  store_ivar 0
  push_self
  return_top
end
method ICell k temps=0
  push_int 7
  return_top
end
method ICell sq temps=0
  push_ivar 0
  push_ivar 0
  mul
  return_top
end
method ICell pick: temps=0
  push_temp 0
  jump_if_false no
  push_int 1
  return_top
no:
  push_int 2
  return_top
end
method ICell other temps=0
  push_int 9
  return_top
end
class JCell ICell 2
method JCell k temps=0
  push_int 8
  return_top
end
method UndefinedObject iloop:cell: temps=2
  push_int 0
  store_temp 2
  push_int 0
  store_temp 3
again:
  push_temp 3
  push_temp 0
  lt
  jump_if_false done
  push_temp 1
  push_temp 3
  send x: 1
  pop
  push_temp 2
  push_temp 1
  send x 0
  add
  push_temp 1
  send k 0
  add
  store_temp 2
  push_temp 3
  push_int 1
  add
  store_temp 3
  jump again
done:
  push_temp 2
  return_top
end
method UndefinedObject isq: temps=0
  push_temp 0
  send sq 0
  push_temp 0
  send x 0
  int_div
  return_top
end
method UndefinedObject iset:to: temps=0
  push_temp 0
  push_temp 1
  send x: 1
  pop
  push_temp 0
  send x 0
  return_top
end
method UndefinedObject iprim:cell: temps=1
  push_int 0
  store_temp 2
again:
  push_temp 2
  push_temp 0
  lt
  jump_if_false done
  push_nil
  push_nil
  send pid: 1
  pop
  push_temp 1
  send k 0
  pop
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump again
done:
  push_temp 1
  send k 0
  return_top
end
method UndefinedObject ideep:cell: temps=0
  push_temp 0
  push_int 1
  lt
  jump_if_false rec
  push_temp 1
  send sq 0
  return_top
rec:
  push_nil
  push_temp 0
  push_int 1
  sub
  push_temp 1
  send ideep:cell: 2
  pop
  push_temp 1
  send sq 0
  return_top
end
method UndefinedObject mkICell temps=0
  push_lit @ICell
  send basicNew 0
  return_top
end
method UndefinedObject mkJCell temps=0
  push_lit @JCell
  send basicNew 0
  return_top
end
method UndefinedObject ipick:with: temps=0
  push_temp 0
  push_temp 1
  send pick: 1
  return_top
end
"""

/// The ICell methods by selector.
extension Runtime {
    func icell(_ sel: String, _ cls: String = "ICell") -> Oop {
        let c = newCell(self, cls)
        guard let s = image.symbol(sel), let m = image.lookup(classIndexOf(image.om, c.raw), s) else {
            Issue.record("no method \(cls)>>\(sel)")
            return .none
        }
        return m
    }
    var inlineLine: String {
        let w = vm.nativeInlined
        let o = vm.nativeJitRecord
        return "inlined=\(w.ran) plain=\(w.plain) guesses=\(o?.inlineGuesses ?? 0) sites=\(o?.inlineSites ?? 0) groups=\(o?.inlineGroups ?? 0) "
            + "not=\(o?.inlineNot ?? [:]) outRead=\(counter(.nativeInlineOutRead)) outStore=\(counter(.nativeInlineOutStore)) "
            + "outBarriers=\(counter(.nativeInlineOutBarriers)) outConflict=\(counter(.nativeInlineOutConflict)) "
            + "outRemember=\(counter(.nativeInlineOutRemember)) outArith=\(counter(.nativeInlineOutArith)) outJump=\(counter(.nativeInlineOutJump)) "
            + "depGroups=\(counter(.nativeDepGroups)) failures=\(nativeVerifierFailures) \(jitLine)"
    }
}

/// A runtime over `inlineSrc` with inlining on (`inlineFlags`: the broken
/// variants), the compile thread driven by the test.
func inlineRuntime(inline: Bool = true, inlineFlags: UInt64 = 0, start: Bool = true,
                   configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try hotRuntime(retireSrc + inlineSrc, ticks: 1 << 30, calls: 65535, thread: false, start: start, inline: inline,
                   inlineFlags: inlineFlags, configure: configure)
}

/// A new ICell (class `cls`) with slot 0 `x` (a SmallInteger), made by a
/// Process the test keeps (its result slot roots the cell).
func newCell(_ rt: Runtime, _ cls: String = "ICell", x: Oop = Oop(smallInteger: 0)) -> Oop {
    let p = rt.spawn("mk\(cls)")
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.mk")
    let c = rt.vm.result(of: p)
    rt.image.om.store(c, 0, x)
    return c
}

/// `iset:to:` warmed (two runs fill the worker's caches, the probe's
/// misses taking the plain way), then the run under test; the Process's
/// result and error.
func setRuns(_ rt: Runtime, _ cell: Oop, _ v: Oop, warm: Oop? = nil) -> (result: Oop, error: String) {
    let m = rt.method("iset:to:")
    if !rt.vm.isNativeBound(m) {
        #expect(rt.vm.jitAskForTest(m, guesses: [rt.icell("x:"), rt.icell("x")]))
        rt.compileAll()
    }
    let w = warm ?? newCell(rt)
    for _ in 0..<2 {
        _ = rt.spawn("iset:to:", [w, Oop(smallInteger: 1)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.set.warm")
    }
    let p = rt.spawn("iset:to:", [cell, v])
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.set.end")
    return (rt.vm.result(of: p), rt.vm.error(of: p).map { "\($0)" } ?? "-")
}

@Suite(.serialized)
struct InlineTests {
    /// A getter, a setter and a constant method inlined at their plain
    /// sends: the loop answers what the interpreter answers and the
    /// inlined sends ran (all but the first of each, whose probe missed).
    @Test func aGetterASetterAndAConstantRunInlinedAndAnswerRight() throws {
        let rt = try inlineRuntime()
        let loop = rt.method("iloop:cell:")
        #expect(rt.vm.jitAskForTest(loop, guesses: [rt.icell("x:"), rt.icell("x"), rt.icell("k")]))
        rt.compileAll()
        #expect(rt.vm.isNativeBound(loop))
        let cell = newCell(rt)
        let n: Int64 = 1000
        let p = rt.spawn("iloop:cell:", [Oop(smallInteger: n), cell])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.loop.end")
        let answer = rt.result(p)
        rt.vm.shutdown()
        let line = "inline loop answer=\(answer) \(rt.inlineLine)"
        print(line)
        #expect(answer == n * (n - 1) / 2 + 7 * n, "\(line)")
        // Every send of the three sites ran inlined but those whose probe
        // missed (the first of each, and again after a cache flush).
        let w = rt.vm.nativeInlined
        #expect(w.ran + w.plain == UInt64(3 * n) && w.ran >= UInt64(3 * n - 12), "\(line)")
        #expect(rt.vm.nativeJitRecord?.inlineSites == 3 && rt.vm.nativeJitRecord?.inlineGroups == 1, "\(line)")
        #expect(rt.counter(.nativeDepGroups) == 1 && rt.nativeVerifierFailures == 0, "\(line)")
        rt.stop(shutdown: false)
    }

    /// With inlining off the same request compiles no site, and the loop
    /// answers the same.
    @Test func withInliningOffNothingIsInlined() throws {
        let rt = try inlineRuntime(inline: false)
        let loop = rt.method("iloop:cell:")
        #expect(rt.vm.jitAskForTest(loop, guesses: [rt.icell("x:"), rt.icell("x"), rt.icell("k")]))
        rt.compileAll()
        let p = rt.spawn("iloop:cell:", [Oop(smallInteger: 100), newCell(rt)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.off.end")
        rt.vm.shutdown()
        let line = "inline off answer=\(rt.result(p)) \(rt.inlineLine)"
        print(line)
        #expect(rt.result(p) == 100 * 99 / 2 + 700 && rt.vm.nativeInlined.ran == 0 && rt.vm.nativeJitRecord?.inlineSites == 0, "\(line)")
        rt.stop(shutdown: false)
    }

    /// A receiver of a subclass that overrides `k`: the probe finds another
    /// method and the send takes the plain way, right answer (8 not 7).
    @Test func aSiteThatTurnsPolymorphicTakesThePlainWay() throws {
        let rt = try inlineRuntime()
        let loop = rt.method("iloop:cell:")
        #expect(rt.vm.jitAskForTest(loop, guesses: [rt.icell("x:"), rt.icell("x"), rt.icell("k")]))
        rt.compileAll()
        let p1 = rt.spawn("iloop:cell:", [Oop(smallInteger: 100), newCell(rt)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.poly.first")
        let p2 = rt.spawn("iloop:cell:", [Oop(smallInteger: 100), newCell(rt, "JCell")])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.poly.end")
        rt.vm.shutdown()
        let line = "inline polymorphic first=\(rt.result(p1)) second=\(rt.result(p2)) \(rt.inlineLine)"
        print(line)
        #expect(rt.result(p1) == 4950 + 700 && rt.result(p2) == 4950 + 800, "\(line)")
        #expect(rt.vm.nativeInlined.plain >= 99, "\(line)")
        rt.stop(shutdown: false)
    }

    /// An arithmetic the inline form does not take (`sq` of 2^40, a
    /// LargeInteger): the way out writes `sq`'s frame and the VM runs the
    /// multiply; the caller gets the right quotient.
    @Test func anOverflowingSquaredLeavesTheInlinedBodyAndAnswersRight() throws {
        let rt = try inlineRuntime()
        let m = rt.method("isq:")
        #expect(rt.vm.jitAskForTest(m, guesses: [rt.icell("sq"), rt.icell("x")]))
        rt.compileAll()
        // The first runs fill the worker's cache (the probe's misses take the
        // plain way); the third runs the body inline and leaves it.
        var p = Oop.none
        for _ in 0..<3 {
            p = rt.spawn("isq:", [newCell(rt, x: Oop(smallInteger: 1 << 40))])
            rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.sq.end")
        }
        rt.vm.shutdown()
        let line = "inline sq answer=\(rt.result(p)) \(rt.inlineLine)"
        print(line)
        #expect(rt.result(p) == 1 << 40, "\(line)")
        #expect(rt.counter(.nativeInlineOutArith) >= 1, "\(line)")
        rt.stop(shutdown: false)
    }

    /// A read-only receiver at an inlined setter: the store's guard leaves,
    /// and the refusal the VM raises names the callee's frame.
    @Test func aReadOnlyReceiverAtASetterLeavesWithTheCalleesFrame() throws {
        let rt = try inlineRuntime()
        let cell = newCell(rt)
        rt.image.om.setReadOnly(cell, true)
        let r = setRuns(rt, cell, Oop(smallInteger: 5))
        rt.vm.shutdown()
        let line = "inline read-only error=\(r.error) slot=\(rt.image.om.load(cell, 0)) \(rt.inlineLine)"
        print(line)
        #expect(rt.counter(.nativeInlineOutStore) == 1, "\(line)")
        #expect(r.error.contains("x:"), "the refusal does not name the callee's frame: \(line)")
        #expect(rt.image.om.load(cell, 0) == Oop(smallInteger: 0), "\(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// A young value stored into an old receiver: the young barrier's slow
    /// half is the way out, the VM stores again and remembers the receiver;
    /// a young collection then keeps the value (the heap verifier at the
    /// end checks the remembered set).
    @Test func aYoungValueIntoAnOldReceiverLeavesAndIsRemembered() throws {
        let rt = try inlineRuntime()
        let cell = newCell(rt)
        let warm = newCell(rt)
        rt.vm.collect()
        let young = newCell(rt, x: Oop(smallInteger: 42))
        let r = setRuns(rt, cell, young, warm: warm)
        rt.vm.collect()
        rt.vm.shutdown()
        let kept = rt.image.om.load(cell, 0)
        let line = "inline remember result=\(r.result == young) slotIsValue=\(kept == young) valueX=\(rt.image.om.load(kept, 0)) \(rt.inlineLine)"
        print(line)
        #expect(rt.counter(.nativeInlineOutRemember) >= 1, "\(line)")
        #expect(r.result == young && kept == young && rt.image.om.load(kept, 0) == Oop(smallInteger: 42), "\(line)")
        rt.stop(shutdown: false)
    }

    /// The marking barrier on (a cycle started and held, no marker thread):
    /// the store's first test leaves, the VM stores through its barriers.
    @Test func aStoreWhileMarkingLeavesThroughTheBarriers() throws {
        let rt = try inlineRuntime { c in
            c.marking.enabled = true
            c.marking.markerThread = false
        }
        let cell = newCell(rt)
        let warm = newCell(rt)
        _ = setRuns(rt, warm, Oop(smallInteger: 1), warm: warm)
        rt.vm.startCycle()
        let r = setRuns(rt, cell, Oop(smallInteger: 6), warm: warm)
        rt.vm.finalMark()
        rt.vm.sweep()
        rt.vm.shutdown()
        let line = "inline barriers result=\(r.result) \(rt.inlineLine)"
        print(line)
        #expect(rt.counter(.nativeInlineOutBarriers) >= 1, "\(line)")
        #expect(r.result == Oop(smallInteger: 6) && rt.image.om.load(cell, 0) == Oop(smallInteger: 6), "\(line)")
        rt.stop(shutdown: false)
    }

    /// A callee replaced by an install: the next sends' probe finds the new
    /// method and they take the plain way; the old callee dies at the next
    /// collection and the caller's group is unbound for it in that stop.
    @Test func aCalleeReplacedTakesThePlainWayAndItsDeathUnbindsTheCaller() throws {
        let rt = try inlineRuntime()
        let loop = rt.method("iloop:cell:")
        let k = rt.icell("k")
        #expect(rt.vm.jitAskForTest(loop, guesses: [rt.icell("x:"), rt.icell("x"), k]))
        rt.compileAll()
        let cell = newCell(rt)
        let p1 = rt.spawn("iloop:cell:", [Oop(smallInteger: 100), cell])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.replace.first")
        let before = rt.vm.nativeInlined
        #expect(rt.vm.replaceMethods([k]).count == 1)
        let p2 = rt.spawn("iloop:cell:", [Oop(smallInteger: 100), cell])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.replace.second")
        let after = rt.vm.nativeInlined
        rt.vm.collect()
        let unbound = !rt.vm.isNativeBound(loop)
        let p3 = rt.spawn("iloop:cell:", [Oop(smallInteger: 100), cell])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.replace.third")
        rt.vm.shutdown()
        let line = "inline replace answers=\(rt.result(p1)),\(rt.result(p2)),\(rt.result(p3)) plainBefore=\(before.plain) plainAfter=\(after.plain) unbound=\(unbound) depUnboundDeath=\(rt.counter(.nativeDepUnboundDeath)) \(rt.inlineLine)"
        print(line)
        #expect(rt.result(p1) == 5650 && rt.result(p2) == 5650 && rt.result(p3) == 5650, "\(line)")
        #expect(after.plain >= before.plain + 99, "the replaced callee's sends did not take the plain way: \(line)")
        #expect(unbound && rt.counter(.nativeDepUnboundDeath) == 1, "\(line)")
        #expect(rt.nativeVerifierFailures == 0, "\(line)")
        rt.stop(shutdown: false)
    }

    /// The broken variant with no probe compare: the inlined body runs for
    /// the subclass's override too, and the answer is wrong.
    @Test func withoutTheProbesCompareAnOverrideRunsTheInlinedBody() throws {
        let rt = try inlineRuntime(inlineFlags: 4194304)
        let loop = rt.method("iloop:cell:")
        #expect(rt.vm.jitAskForTest(loop, guesses: [rt.icell("x:"), rt.icell("x"), rt.icell("k")]))
        rt.compileAll()
        let p1 = rt.spawn("iloop:cell:", [Oop(smallInteger: 100), newCell(rt)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.nocompare.first")
        let p2 = rt.spawn("iloop:cell:", [Oop(smallInteger: 100), newCell(rt, "JCell")])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.nocompare.end")
        rt.vm.shutdown()
        let line = "inline broken=nocompare first=\(rt.result(p1)) second=\(rt.result(p2)) \(rt.inlineLine)"
        print(line)
        #expect(rt.result(p2) != 5750, "the override's answer was right with the compare left out: \(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// The broken variant with the caller's pc of the send itself in the
    /// written frame: after the way out the callee returns to the send and
    /// sends it again, and the answer is wrong.
    @Test func withTheWrongCallerPCTheWayOutAnswersWrong() throws {
        let rt = try inlineRuntime(inlineFlags: 1048576)
        let m = rt.method("isq:")
        #expect(rt.vm.jitAskForTest(m, guesses: [rt.icell("sq"), rt.icell("x")]))
        rt.compileAll()
        var p = Oop.none
        for _ in 0..<3 {
            p = rt.spawn("isq:", [newCell(rt, x: Oop(smallInteger: 1 << 40))])
            rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.wrongpc.end")
        }
        let answer = rt.vm.result(of: p)
        let error = rt.vm.error(of: p).map { "\($0)" } ?? "-"
        rt.vm.shutdown()
        let line = "inline broken=wrongpc answer=\(answer) error=\(error) \(rt.inlineLine)"
        print(line)
        #expect(rt.counter(.nativeInlineOutArith) >= 1, "\(line)")
        #expect(answer != Oop(smallInteger: 1 << 40), "the answer was right with the wrong caller pc: \(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// Step 0's addition: a callee replaced by an install while a worker is
    /// held on the way out of its inlined body (the hook in VT_INLINE_OUT,
    /// the callee's frame written): the frame runs to its end, the right
    /// answer, and no later send of the site runs the old body inline (the
    /// count of inlined sends does not move).
    @Test func aCalleeReplacedWhileAWorkerIsHeldOnTheWayOut() throws {
        let rt = try inlineRuntime()
        let m = rt.method("isq:"), sq = rt.icell("sq")
        #expect(rt.vm.jitAskForTest(m, guesses: [sq, rt.icell("x")]))
        rt.compileAll()
        for _ in 0..<2 {
            _ = rt.spawn("isq:", [newCell(rt, x: Oop(smallInteger: 3))])
            rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.heldout.warm")
        }
        let box = InsideWrapper(vm: rt.vm, kind: .inlineOut, target: sq)
        let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        defer { hook.deallocate() }
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
        unsafe hook.pointee.at = { ctx, k, mm in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(k, mm) }
        rt.vm.setNativeWrapperHook(hook)
        let p = rt.spawn("isq:", [newCell(rt, x: Oop(smallInteger: 1 << 40))])
        let wide = underThreadSanitizer ? 600.0 : 120.0
        let inside = eventually(wide, margin: "inline.heldout.inside") { box.inside.load(ordering: .acquiring) }
        var inlinedAtStop = UInt64(0)
        if inside {
            #expect(rt.vm.replaceMethods([sq]).count == 1)
            rt.vm.collect()
            inlinedAtStop = rt.vm.nativeInlined.ran
            box.release.store(true, ordering: .releasing)
        }
        rt.waitAllTerminated(wide, margin: "inline.heldout.end")
        rt.vm.setNativeWrapperHook(nil)
        let answer = rt.result(p)
        // Three more runs: each `sq` send finds the new method and takes the
        // plain way; only `x`'s site runs inlined (at most one a run).
        let mid = rt.vm.nativeInlined
        var p2 = Oop.none
        for _ in 0..<3 {
            p2 = rt.spawn("isq:", [newCell(rt, x: Oop(smallInteger: 5))])
            rt.waitAllTerminated(wide, margin: "inline.heldout.after")
        }
        rt.vm.shutdown()
        let end = rt.vm.nativeInlined
        let line = "inline held-out inside=\(inside) answer=\(answer) after=\(rt.result(p2)) inlinedAtStop=\(inlinedAtStop) mid=\(mid.ran)/\(mid.plain) end=\(end.ran)/\(end.plain) \(rt.inlineLine)"
        print(line)
        #expect(inside && answer == 1 << 40 && rt.result(p2) == 5, "\(line)")
        #expect(end.plain >= mid.plain + 3 && end.ran <= mid.ran + 3, "the replaced callee's site ran inlined after the stop: \(line)")
        #expect(rt.nativeVerifierFailures == 0, "\(line)")
        rt.stop(shutdown: false)
    }

    /// Step 0's addition: a callee replaced while a worker is held in a
    /// primitive the caller called (VT_PRIM's hook): after the stop the
    /// site's probe finds the new method and takes the plain way; the
    /// inlined count does not move; the right answer.
    @Test func aCalleeReplacedWhileAWorkerIsHeldInAPrimitiveOfTheCaller() throws {
        let rt = try inlineRuntime()
        let m = rt.method("iprim:cell:"), k = rt.icell("k"), pid = rt.method("pid:")
        #expect(rt.vm.jitAskForTest(m, guesses: [k]))
        rt.compileAll()
        let cell = newCell(rt)
        _ = rt.spawn("iprim:cell:", [Oop(smallInteger: 50), cell])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.heldprim.warm")
        let box = InsideWrapper(vm: rt.vm, kind: .invoke, target: pid)
        let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        defer { hook.deallocate() }
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
        unsafe hook.pointee.at = { ctx, kk, mm in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(kk, mm) }
        rt.vm.setNativeWrapperHook(hook)
        let p = rt.spawn("iprim:cell:", [Oop(smallInteger: 50), cell])
        let wide = underThreadSanitizer ? 600.0 : 120.0
        let inside = eventually(wide, margin: "inline.heldprim.inside") { box.inside.load(ordering: .acquiring) }
        var atStop = NativeInlineWords()
        if inside {
            #expect(rt.vm.replaceMethods([k]).count == 1)
            atStop = rt.vm.nativeInlined
            box.release.store(true, ordering: .releasing)
        }
        rt.waitAllTerminated(wide, margin: "inline.heldprim.end")
        rt.vm.setNativeWrapperHook(nil)
        rt.vm.shutdown()
        let end = rt.vm.nativeInlined
        let line = "inline held-prim inside=\(inside) answer=\(rt.result(p)) ranAtStop=\(atStop.ran) ranEnd=\(end.ran) plainAtStop=\(atStop.plain) plainEnd=\(end.plain) \(rt.inlineLine)"
        print(line)
        #expect(inside && rt.result(p) == 7, "\(line)")
        #expect(end.ran == atStop.ran && end.plain > atStop.plain, "the site ran the old body inline after the stop: \(line)")
        rt.stop(shutdown: false)
    }

    /// The lowering's flag the compile thread sets (`LOWER_INLINE`, whose
    /// own test names the same value).
    @Test func theInlineFlagIsTheLoweringsValue() {
        #expect(nativeLowerInline == 262144)
    }

    /// Interface version 5: a module made for version 4 (no VT_INLINE_OUT,
    /// no `W_NINLINE`) is refused whole at the bind, and the program runs
    /// interpreted.
    @Test func aModuleOfInterfaceVersion4IsRefused() throws {
        #expect(nativeFormatVersion == 9)  // 6 since inlined sends, part 2; 7 and 8 since part 3, 9 since part 4
        let module = try moduleLowered(from: hotSrc, editingFacts: editingConstant("FORMAT_VERSION") { _ in 4 })
        let rt = try Runtime(hotSrc, background: 1, native: false, module: module)
        let r = try #require(rt.vm.nativeReport)
        print("inline version4: refused=\(r.refused ?? "-") bound=\(r.bound)")
        #expect(r.refused?.contains("interface version 4") == true && r.bound == 0, "\(r)")
        let p = rt.spawn("callLoop:", [Oop(smallInteger: 100)])
        #expect(rt.waitAllTerminated())
        #expect(rt.result(p) == leafSum(100))
        rt.stop()
    }

    /// The broken variants that crash, by hand (`KAJO_INLINE_BROKEN=noframe`
    /// or `noroom`): with no frame written the VM continues a frame of
    /// garbage at the way out; with no room check the way out writes the
    /// callee's frame past the stack's end at the depth where the plain
    /// send would have grown the stack (a recursion 3000 deep, each level
    /// leaving `sq`'s body). The trap's message is the evidence.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_INLINE_BROKEN"] != nil))
    func theBrokenVariantsThatCrashByHand() throws {
        let which = ProcessInfo.processInfo.environment["KAJO_INLINE_BROKEN"] ?? ""
        let rt = try inlineRuntime(inlineFlags: which == "noroom" ? 2097152 : 524288)
        let m = rt.method(which == "noroom" ? "ideep:cell:" : "isq:")
        #expect(rt.vm.jitAskForTest(m, guesses: [rt.icell("sq"), rt.icell("x")]))
        rt.compileAll()
        var p = Oop.none
        for _ in 0..<3 {
            p = which == "noroom" ? rt.spawn("ideep:cell:", [Oop(smallInteger: 3000), newCell(rt, x: Oop(smallInteger: 1 << 40))])
                : rt.spawn("isq:", [newCell(rt, x: Oop(smallInteger: 1 << 40))])
            rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.broken.byhand")
        }
        rt.vm.shutdown()
        print("inline broken=\(which) answer=\(rt.vm.result(of: p)) error=\(rt.vm.error(of: p).map { "\($0)" } ?? "-") \(rt.inlineLine)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// A jump on a non-Boolean inside the inlined body: the way out, and
    /// the error the interpreter raises names the callee's frame.
    @Test func aNonBooleanJumpLeavesWithTheCalleesFrame() throws {
        let rt = try inlineRuntime()
        let m = rt.method("ipick:with:")
        #expect(rt.vm.jitAskForTest(m, guesses: [rt.icell("pick:")]))
        rt.compileAll()
        let ok = rt.spawn("ipick:with:", [newCell(rt), rt.image.trueObject])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.pick.ok")
        let bad = rt.spawn("ipick:with:", [newCell(rt), Oop(smallInteger: 3)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "inline.pick.bad")
        let failure = rt.vm.error(of: bad).map { "\($0)" } ?? "-"
        rt.vm.shutdown()
        let line = "inline pick ok=\(rt.result(ok)) failure=\(failure) \(rt.inlineLine)"
        print(line)
        #expect(rt.result(ok) == 1, "\(line)")
        #expect(rt.counter(.nativeInlineOutJump) == 1, "\(line)")
        #expect(failure.contains("pick:"), "the error does not name the callee's frame: \(line)")
        rt.stop(shutdown: false)
    }
}
