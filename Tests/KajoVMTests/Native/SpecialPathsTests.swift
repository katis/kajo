import Foundation
import Synchronization
import Testing
@testable import KajoVM

// Inlined sends, part 2b, step 0, item 3 (docs/modules/inlined-sends.md,
// "Part 2b: the special send's block"): the three paths part 2 built and
// no test reached, each reached by holding the state.
//
// 1. The `at:put:` form's post-store check: the form stores into an Array
//    the relocator holds RELOCATING after its copy (the relocation tests'
//    step functions, as `aLoweredStoreIntoARelocatingObjectTakesTheConflictsSlowPath`
//    holds a Pair); the check sends the store to the VM (`k_special`),
//    whose own store waits for the switch and lands in the new body. The
//    broken variant `LOWER_BROKEN_FORM_NO_CHECK` goes on: the store is in
//    the old body only.
// 2. A stepped Process at a special send: the Process steps itself
//    (primitive 158) from compiled code just before a special `=` the
//    compiled code would send natively. The primitive helper takes
//    `nativeContinue` after the step, which hands the frame to the
//    interpreter (rule 11), so no special send is made natively. With the
//    broken variant `goOnIgnoresStops` the helper goes on in compiled code
//    and the special send is made there (its poll then stops the step).
// 3. A callee replaced while a worker is held inside at a special site: a
//    loop whose special `=` runs its guessed callee `Object>>=` inline, held
//    inside the VM's `size` (VT_SPECIAL, the wrapper hook of kind special);
//    the callee is replaced and dies; released, the worker comes back to an
//    empty line and goes on interpreted: no inlined body runs after. With
//    the broken variant `depDeathKeepsGroup` the loop stays bound and its
//    old inlined body runs on.

// MARK: 1. the form's post-store check under relocation

let formRelocSrc = relocSrc + """

method UndefinedObject rput:at:value: temps=0
  push_temp 0
  push_temp 1
  push_temp 2
  at_put
  pop
  push_int 0
  return_top
end
"""

struct FormRelocResult {
    var compiled = false
    var doneBeforeSwitch = false
    var slot = Oop(raw: 0)
    var formAtPut: UInt64 = 0
    var slowAtPut: UInt64 = 0
    var redone: UInt64 = 0
    var answer: Int64 = -1
    var line = ""
}

/// `rput:at:value:` compiled with the forms on (and `flags`), run on worker
/// 1 with `(global 8)`, an old Array of the sparse cycle's kept Pairs, held
/// RELOCATING after its copy; the switch published 20 ms later.
func formStoreDuringRelocating(flags: UInt64) throws -> FormRelocResult {
    let rt = try hotRuntime(formRelocSrc, ticks: 1 << 30, calls: 65535, thread: false, start: false, inline: false,
                            inlineFlags: flags, specialForms: true, specialSends: false) { c in
        c.nursery.bytes = 1 << 20
        c.nursery.age = 1
        c.marking.markerThread = false
        c.relocation.testSwitches.manualRelocation = true
    }
    var r = FormRelocResult()
    let put = rt.method("rput:at:value:")
    #expect(rt.vm.jitAskForTest(put))
    rt.compileAll()
    r.compiled = rt.vm.isNativeBound(put)
    rt.sparseCycle()
    let a = rt.global(8)
    #expect(rt.image.om.classIndex(of: a) == WellKnown.array)
    let p = rt.spawn("rput:at:value:", [a, Oop(smallInteger: 1), Oop(smallInteger: 9)])
    guard let step = rt.vm.stepBegin(a) else {
        Issue.record("the CAS failed")
        rt.stop()
        return r
    }
    rt.vm.stepCopy(step)
    let vm = rt.vm
    let done = Flag()
    let t = TestThread {
        while vm.liveProcessCount > 0 { _ = vm.runOneSlice(worker: 1) }
        done.set()
    }
    if flags & nativeLowerBrokenFormNoCheck == 0 {
        // Nothing may stop the world while the step holds the Array
        // RELOCATING; the VM's store waits in its conflict path.
        usleep(20_000)
        r.doneBeforeSwitch = done.isSet
    } else {
        t.join()
        r.doneBeforeSwitch = true
    }
    rt.vm.stepSwitch(step)
    if flags & nativeLowerBrokenFormNoCheck == 0 { t.join() }
    r.answer = rt.result(p)
    vm.release(p)
    r.slot = rt.image.om.load(a, 0)
    r.formAtPut = vm.nativeSpecialWords.atPut
    r.slowAtPut = vm.nativeSlowSpecialCalls(15)
    r.redone = vm.mutatorRelocationCounters(1).storesRedone
    r.line = "special-paths form-reloc broken=\(flags != 0) compiled=\(r.compiled) doneBeforeSwitch=\(r.doneBeforeSwitch) "
        + "slot=\(r.slot.isSmallInteger ? "\(r.slot.smallIntegerValue)" : "obj") answer=\(r.answer) formAtPut=\(r.formAtPut) "
        + "slowAtPut=\(r.slowAtPut) storesRedone=\(r.redone) \(rt.jitLine)"
    print(r.line)
    rt.stop(verifyHeap: flags == 0)
    return r
}

// MARK: 2. a stepped Process at a special send

let stepSpecialSrc = """

method Process primStep:frame: temps=0 prim=158
  push_nil
  return_top
end
method Process stopForDebugger temps=0
  push_self
  push_int 0
  push_nil
  send primStep:frame: 2
  return_top
end
method UndefinedObject stepEq:with: temps=0
  push_nil
  send activeProcess 0
  push_int 1
  push_this_context
  send primStep:frame: 2
  pop
  push_temp 0
  push_temp 1
  eq
  pop
  push_temp 0
  push_temp 1
  eq
  return_top
end
"""

struct StepSpecialResult {
    var compiled = false
    var answerTrue = false
    var stepStops: UInt64 = 0
    var stepping: UInt64 = 0
    var specialSends: UInt64 = 0
    var primAfterStop: UInt64 = 0
    var line = ""
}

func stepAtSpecialSend(broken: Bool) throws -> StepSpecialResult {
    let rt = try hotRuntime(retireSrc + inlineSrc + formsSrc + sendsSrc + stepSpecialSrc, ticks: 1 << 30, calls: 65535,
                            thread: false, inline: false, specialForms: false, specialSends: true) { c in
        c.nativeTestSwitches.goOnIgnoresStops = broken
    }
    var r = StepSpecialResult()
    let foo = rt.made0("symFoo")
    let m = rt.method("stepEq:with:")
    #expect(rt.vm.jitAskForTest(m))
    rt.compileAll()
    r.compiled = rt.vm.isNativeBound(m)
    let p = rt.spawn("stepEq:with:", [foo, foo])
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "specialPaths.step.\(broken ? "broken" : "head")")
    r.answerTrue = rt.vm.result(of: p) == rt.image.trueObject
    r.stepStops = rt.vm.counters[.stepStops]
    r.stepping = rt.vm.nativeCounters.toInterpreterStepping
    r.specialSends = rt.vm.nativeSpecialWords.sends
    r.primAfterStop = rt.vm.goOnCounters.primAfterStop
    rt.vm.shutdown()
    r.line = "special-paths step broken=\(broken) compiled=\(r.compiled) answerTrue=\(r.answerTrue) stepStops=\(r.stepStops) "
        + "toInterpreterStepping=\(r.stepping) specialSendsMade=\(r.specialSends) primAfterStop=\(r.primAfterStop) \(rt.jitLine)"
    print(r.line)
    rt.stop(verifyHeap: false, shutdown: false)
    return r
}

// MARK: 3. a callee replaced while a worker is held inside at a special site

let heldSpecialSrc = """

method UndefinedObject eqSize:with:arr:times: temps=1
  push_int 0
  store_temp 4
again:
  push_temp 4
  push_temp 3
  lt
  jump_if_false done
  push_temp 0
  push_temp 1
  eq
  pop
  push_temp 2
  size
  pop
  push_temp 4
  push_int 1
  add
  store_temp 4
  jump again
done:
  push_temp 0
  push_temp 1
  eq
  return_top
end
"""

struct HeldSpecialResult {
    var bound = false
    var inside = false
    var unbound = false
    var answerTrue = false
    var ranAtHold: UInt64 = 0
    var ranAfter: UInt64 = 0
    var sizeCallsAtHold: UInt64 = 0
    var sizeCallsAfter: UInt64 = 0
    var leftAfterStop: UInt64 = 0
    var depDeaths: UInt64 = 0
    var failures: UInt64 = 0
    var line = ""
}

func calleeReplacedHeldAtSpecialSite(configure: (inout VMConfig) -> Void = { _ in }) throws -> HeldSpecialResult {
    // The forms off: `size` on an Array is a VT_SPECIAL call (the hook's
    // place); the special sends and inlining on.
    let rt = try hotRuntime(retireSrc + inlineSrc + formsSrc + sendsSrc + heldSpecialSrc, ticks: 1 << 30, calls: 65535,
                            thread: false, inline: true, specialForms: false, specialSends: true) { c in
        c.sliceNs = 1_000_000_000
        configure(&c)
    }
    var r = HeldSpecialResult()
    let loop = rt.method("eqSize:with:arr:times:")
    let foo = rt.made0("symFoo")
    let arr = rt.made("mkArray:", 3)
    let eq = try #require(rt.image.symbol("=").flatMap { rt.image.lookup(classIndexOf(rt.image.om, foo.raw), $0) })
    #expect(rt.vm.jitAskForTest(loop, guesses: [eq]))
    rt.compileAll()
    r.bound = rt.vm.isNativeBound(loop)
    // A first run fills native code's lookup cache for (Symbol, =), so the
    // held run's first `=` runs its callee inline.
    let warm = rt.spawn("eqSize:with:arr:times:", [foo, foo, arr, Oop(smallInteger: 10)])
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "specialPaths.held.warm")
    rt.vm.release(warm)
    let box = InsideWrapper(vm: rt.vm, kind: .special, target: Oop(raw: 0))
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, mm in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(k, mm) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn("eqSize:with:arr:times:", [foo, foo, arr, Oop(smallInteger: 1000)])
    let wide = underThreadSanitizer ? 600.0 : 120.0
    r.inside = eventually(wide, margin: "specialPaths.held.inside") { box.inside.load(ordering: .acquiring) }
    if r.inside {
        r.ranAtHold = rt.vm.nativeInlined.ran
        r.sizeCallsAtHold = rt.vm.nativeSlowSpecialCalls(16)
        #expect(rt.vm.replaceMethods([eq]).count == 1)
        rt.vm.collect()
        r.unbound = !rt.vm.isNativeBound(loop)
        box.release.store(true, ordering: .releasing)
    } else {
        Issue.record("the hook never fired: \(rt.jitLine)")
    }
    rt.waitAllTerminated(wide, margin: "specialPaths.held.end")
    r.answerTrue = rt.vm.result(of: p) == rt.image.trueObject
    rt.vm.setNativeWrapperHook(nil)
    rt.vm.withWorldStopped {}
    r.ranAfter = rt.vm.nativeInlined.ran
    r.sizeCallsAfter = rt.vm.nativeSlowSpecialCalls(16)
    r.leftAfterStop = rt.vm.nativePollCounters.leftAfterStop
    r.depDeaths = rt.counter(.nativeDepUnboundDeath)
    r.failures = rt.nativeVerifierFailures
    r.line = "special-paths held bound=\(r.bound) inside=\(r.inside) unbound=\(r.unbound) answerTrue=\(r.answerTrue) "
        + "inlinedAtHold=\(r.ranAtHold) inlinedAfter=\(r.ranAfter) sizeCallsAtHold=\(r.sizeCallsAtHold) sizeCallsAfter=\(r.sizeCallsAfter) leftAfterStop=\(r.leftAfterStop) depUnboundDeath=\(r.depDeaths) "
        + "slowSize=\(rt.vm.nativeSlowSpecialCalls(16)) \(rt.inlineLine) \(rt.jitLine) messages=\(rt.nativeMessages)"
    print(r.line)
    rt.stop(verifyHeap: false)
    return r
}

@Suite(.serialized)
struct SpecialPathsTests {
    @Test func theAtPutFormsStoreIntoARelocatingArrayGoesToTheVMAndLandsInTheNewBody() throws {
        let r = try formStoreDuringRelocating(flags: 0)
        #expect(r.compiled, "\(r.line)")
        #expect(!r.doneBeforeSwitch, "the store did not wait for the switch: \(r.line)")
        #expect(r.slot == Oop(smallInteger: 9) && r.answer == 0, "\(r.line)")
        #expect(r.formAtPut == 0 && r.slowAtPut == 1, "the post-store check did not send the store to the VM: \(r.line)")
        #expect(r.redone == 1, "the VM did not redo its store after the switch: \(r.line)")
    }

    /// `LOWER_BROKEN_FORM_NO_CHECK`: the form goes on after its store into
    /// the old body; the new body, copied before the store, lacks it.
    @Test func withoutThePostStoreCheckTheStoreIsLostInTheOldBody() throws {
        let r = try formStoreDuringRelocating(flags: nativeLowerBrokenFormNoCheck)
        #expect(r.compiled && r.formAtPut == 1 && r.slowAtPut == 0, "\(r.line)")
        #expect(r.slot != Oop(smallInteger: 9), "the store into the old body went unnoticed: \(r.line)")
    }

    @Test func aProcessSteppedBeforeASpecialSendMakesItInTheInterpreter() throws {
        let r = try stepAtSpecialSend(broken: false)
        #expect(r.compiled && r.answerTrue, "\(r.line)")
        #expect(r.stepStops >= 1 && r.stepping >= 1 && r.primAfterStop >= 1, "\(r.line)")
        #expect(r.specialSends == 0, "a stepped frame made the special send in compiled code: \(r.line)")
    }

    /// `goOnIgnoresStops`: the helper goes on in compiled code after the
    /// step and the special send is made there (its poll stops the step,
    /// so the answer is the same).
    @Test func withTheTokenIgnoringTheStepTheSpecialSendIsMadeNatively() throws {
        let r = try stepAtSpecialSend(broken: true)
        #expect(r.compiled && r.answerTrue && r.stepStops >= 1, "\(r.line)")
        #expect(r.specialSends == 1 && r.primAfterStop == 0, "\(r.line)")
    }

    @Test func aCalleeReplacedWhileAWorkerIsHeldInsideAtASpecialSiteRunsNoMoreInline() throws {
        let r = try calleeReplacedHeldAtSpecialSite()
        #expect(r.bound && r.inside && r.unbound && r.answerTrue, "\(r.line)")
        #expect(r.ranAtHold >= 1, "the special site did not run its callee inline before the hold: \(r.line)")
        #expect(r.ranAfter == r.ranAtHold, "an inlined body ran after its callee died: \(r.line)")
        // The held call itself is counted when its wrapper returns.
        #expect(r.sizeCallsAfter <= r.sizeCallsAtHold + 1, "compiled code ran after its callee died: \(r.line)")
        #expect(r.leftAfterStop == 0 && r.depDeaths == 1 && r.failures == 0, "\(r.line)")
    }

    /// `depDeathKeepsGroup`: the loop stays bound when its callee dies; the
    /// released worker goes on in the loop's code (its `size` calls the VM
    /// on every iteration left; the inline compare against the new callee
    /// fails, so the old body itself does not run), and the native verifier
    /// names the dead dependency.
    @Test func withTheGroupKeptAtItsCalleesDeathTheLoopsCodeRunsOn() throws {
        let r = try calleeReplacedHeldAtSpecialSite { c in c.nativeDepSwitches.depDeathKeepsGroup = true }
        #expect(r.inside && r.answerTrue, "\(r.line)")
        #expect(!r.unbound && r.sizeCallsAfter > r.sizeCallsAtHold + 900 && r.failures >= 1, "\(r.line)")
    }
}
