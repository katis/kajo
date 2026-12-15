import Foundation
import Testing
@testable import KajoVM

// The iPhone's speed on `walk`, part 2 (docs/modules/iphone-walk.md): a
// native send to a primitive method no longer goes through VT_INVOKE
// (`nativeInvoke`: `regsAt`, `invoke`, `nativeContinue`). A primitive
// method's activation tail-calls the shared `k_prim`, which calls VT_PRIM
// (`nativePrimitive`), and a primitive method with no native code found by
// VT_SEND_SLOW goes the same way (`nativePrimitiveSend`). Both run the VM's
// own `primitiveSend` and answer "go on" with no `nativeContinue` only for a
// plain success in the same frame with no stop and no step since the frame
// was checked (`NativeGoOn`). Each way out of the helper is reached here,
// natively and interpreted, with the answers equal and the helper's
// counter of that way above 0.

private let waysSrc = """
method UndefinedObject failing temps=0 prim=3
  push_int 7
  return_top
end
method Object setReadOnly: temps=0 prim=93
end
method Object modificationForbiddenAt:value: temps=0
  push_int -5
  return_top
end
method UndefinedObject succeed temps=1
  push_lit @Array
  push_int 3
  send new: 1
  store_temp 0
  push_temp 0
  push_int 2
  push_int 9
  send at:put: 2
  pop
  push_temp 0
  push_int 2
  send at: 1
  return_top
end
method UndefinedObject failWithCode temps=0
  push_nil
  send failing 0
  return_top
end
method UndefinedObject failWithout temps=0
  push_nil
  push_int 1
  send at: 1
  return_top
end
method UndefinedObject refuse temps=1
  push_lit @Array
  push_int 1
  send new: 1
  store_temp 0
  push_temp 0
  push_true
  send setReadOnly: 1
  pop
  push_temp 0
  push_int 1
  push_int 3
  send at:put: 2
  return_top
end
method UndefinedObject stop temps=1
  push_nil
  push_int 0
  send gc: 1
  pop
  push_lit @Array
  push_int 3
  send new: 1
  store_temp 0
  push_temp 0
  push_int 2
  push_int 9
  send at:put: 2
  pop
  push_temp 0
  push_int 2
  send at: 1
  return_top
end
method UndefinedObject waiter temps=1
  push_nil
  send newSemaphore 0
  store_temp 0
  push_nil
  push_int 3
  push_temp 0
  send globalAt:put: 2
  pop
  push_temp 0
  send wait 0
  pop
  push_int 5
  return_top
end
method UndefinedObject signaler temps=0
again:
  push_nil
  push_int 4
  send globalAt: 1
  push_nil
  identical
  jump_if_true again
  push_nil
  push_int 3
  send globalAt: 1
  send signal 0
  pop
  push_int 1
  return_top
end
"""

struct HelperWay {
    var answer = Oop.none
    var error: VMError? = nil
    var counters = NativeGoOn()
    var line = ""
}

/// Run `selector` (and for the suspension, the signaler after the waiter
/// is suspended) and answer what it gave and the helper's counters.
func helperWay(_ selector: String, native: Bool) throws -> HelperWay {
    let rt = try Runtime(waysSrc, background: 1, native: native)
    let p = rt.spawn(selector)
    if selector == "waiter" {
        let q = rt.spawn("signaler")
        // The signaler waits for global 4, set once the waiter is suspended.
        _ = eventually(120, margin: "primitiveHelper.waiter.\(native)") { rt.vm.state(of: p) == .waiting }
        rt.vm.setGlobalNow(4, Oop(smallInteger: 1))
        _ = q
    }
    rt.waitAllTerminated(120, margin: "primitiveHelper.\(selector).\(native)")
    var w = HelperWay()
    w.answer = rt.vm.result(of: p)
    w.error = rt.vm.error(of: p)
    w.counters = rt.vm.goOnCounters
    let c = w.counters
    w.line = "primitive-helper way=\(selector) engine=\(native ? "native" : "interpreter") answer=\(w.answer) "
        + "error=\(w.error.map { "\($0.kind)" } ?? "-") primCalls=\(c.primCalls) primGoOn=\(c.primGoOn) "
        + "sendSlowPrims=\(c.sendSlowPrims) sendSlowGoOn=\(c.sendSlowGoOn) primAfterStop=\(c.primAfterStop) primOther=\(c.primOther)"
    print(w.line)
    rt.stop()
    return w
}

@Suite(.serialized)
struct PrimitiveHelperTests {
    /// Each way out, natively against the interpreter, and the native
    /// counter that says the way was taken.
    @Test(arguments: ["succeed", "failWithCode", "failWithout", "refuse", "stop", "waiter"])
    func eachWayOutOfThePrimitiveHelperAnswersAsTheInterpreterDoes(_ way: String) throws {
        let n = try helperWay(way, native: true)
        let i = try helperWay(way, native: false)
        #expect(n.answer == i.answer, "\(n.line) | \(i.line)")
        #expect(n.error?.kind == i.error?.kind, "\(n.line) | \(i.line)")
        let c = n.counters
        #expect(c.primCalls + c.sendSlowPrims > 0, "the helper was not reached: \(n.line)")
        switch way {
        case "succeed":
            #expect(n.answer == Oop(smallInteger: 9) && c.primGoOn + c.sendSlowGoOn >= 3, "\(n.line)")
        case "failWithCode":
            #expect(n.answer == Oop(smallInteger: 7) && c.primOther >= 1, "\(n.line)")
        case "failWithout":
            #expect(n.error?.kind == .primitiveFailed && c.primOther >= 1, "\(n.line)")
        case "refuse":
            #expect(n.answer == Oop(smallInteger: -5) && c.primOther >= 1, "\(n.line)")
        case "stop":
            #expect(n.answer == Oop(smallInteger: 9) && c.primAfterStop >= 1, "\(n.line)")
        default:
            #expect(n.answer == Oop(smallInteger: 5) && c.primOther >= 1, "\(n.line)")
        }
    }
}

// MARK: - the early answer and a stop inside the helper

/// The primitive method alone in unit 1 and its caller `loopP:` alone in
/// unit 2, the rest in unit 0.
func callerAssign(_ name: String) -> Int? {
    switch name {
    case "UndefinedObject>>pid:": return 1
    case "UndefinedObject>>loopP:": return 2
    default: return 0
    }
}

/// Worker 1 held inside the helper (VT_PRIM for `pid:`, the hook after the
/// primitive) while the test unbinds the caller `loopP:` in a stop the
/// worker parks in: unit 2 retires and its range of the resume table holds
/// the trap. The token (`NativeGoOn.stops`) moved, so the helper does not
/// answer "go on": `nativeContinue` finds the caller unbound and the
/// interpreter goes on with it. With `goOnIgnoresStops` the helper answers
/// "go on" and `k_prim` resumes the caller through its retired range: the
/// trap (by hand).
func callerRetiredInsideTheHelper(broken: Bool) throws -> (answer: Int64, counters: NativeGoOn, unbound: UInt64, line: String) {
    let rt = try retireRuntime(units: 3, generations: 2, assign: callerAssign, assignKey: "callerInHelper", background: 1) { c in
        c.sliceNs = 1_000_000_000
        c.nativeTestSwitches.goOnIgnoresStops = broken
    }
    if let refused = rt.vm.nativeReport?.refused { Issue.record("refused: \(refused)") }
    rt.publishAll()
    let target = rt.method("pid:"), caller = rt.method("loopP:")
    let box = InsideWrapper(vm: rt.vm, kind: .invoke, target: target)
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, m in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn("loopP:", [Oop(smallInteger: 5000)])
    let bound = underThreadSanitizer ? 600.0 : 120.0
    if !eventually(bound, margin: "primitiveHelper.callerRetired.inside") { box.inside.load(ordering: .acquiring) } {
        Issue.record("the hook never fired: \(rt.retireLine)")
    } else {
        #expect(rt.vm.unbindNativeForTest([caller]) == 1)
        box.release.store(true, ordering: .releasing)
    }
    rt.waitAllTerminated(bound, margin: "primitiveHelper.callerRetired.end")
    let answer = rt.result(p)
    let c = rt.vm.goOnCounters
    let unbound = rt.vm.nativeCounters.toInterpreterUnbound
    rt.vm.setNativeWrapperHook(nil)
    let line = "primitive-helper callerRetired broken=\(broken) answer=\(answer) primCalls=\(c.primCalls) primGoOn=\(c.primGoOn) "
        + "primAfterStop=\(c.primAfterStop) primOther=\(c.primOther) toInterpreterUnbound=\(unbound) \(rt.retireLine)"
    print(line)
    rt.stop(verifyHeap: false)
    return (answer, c, unbound, line)
}

extension PrimitiveHelperTests {
    @Test func aCallerRetiredWhileAWorkerIsInsideTheHelperIsNotResumedNatively() throws {
        let r = try callerRetiredInsideTheHelper(broken: false)
        #expect(r.answer == 5000, "\(r.line)")
        #expect(r.counters.primAfterStop >= 1 && r.unbound >= 1, "\(r.line)")
    }

    /// The broken variant `goOnIgnoresStops`, by hand: the resume through the
    /// retired range's trap ends the test process ("native: a worker entered
    /// the code of a retired unit through its resume range").
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_GO_ON_BROKEN"] != nil))
    func theBrokenVariantResumesTheRetiredCallerByHand() throws {
        let r = try callerRetiredInsideTheHelper(broken: true)
        Issue.record("the broken variant did not trap: \(r.line)")
    }
}

// MARK: - the interface version

extension PrimitiveHelperTests {
    /// A module of interface version 2 (no VT_PRIM, a primitive method's
    /// activation calling VT_INVOKE) is refused whole by a VM of version 3,
    /// and the program runs interpreted.
    @Test func aModuleOfInterfaceVersion2IsRefused() throws {
        #expect(nativeFormatVersion == 9)  // 4 since part 3a (W_CACHE moved), 6 since inlined sends, part 2, 7 and 8 since part 3, 9 since part 4
        let module = try moduleLowered(from: waysSrc, editingFacts: editingConstant("FORMAT_VERSION") { _ in 2 })
        let rt = try Runtime(waysSrc, background: 1, native: false, module: module)
        let r = try #require(rt.vm.nativeReport)
        print("primitive-helper version2: refused=\(r.refused ?? "-") bound=\(r.bound)")
        #expect(r.refused?.contains("interface version 2") == true && r.bound == 0, "\(r)")
        let p = rt.spawn("succeed")
        #expect(rt.waitAllTerminated())
        #expect(rt.result(p) == 9)
        #expect(rt.vm.nativeCounters.entries == 0 && rt.vm.goOnCounters.primCalls == 0)
        rt.stop()
    }
}

// MARK: - the broken variant with no save

private let noSaveSrc = """
method UndefinedObject keep temps=2
  push_lit @Array
  push_int 3
  send new: 1
  store_temp 0
  push_temp 0
  push_int 1
  push_int 42
  send at:put: 2
  pop
  push_int 0
  store_temp 1
again:
  push_temp 1
  push_int 50
  lt
  jump_if_false done
  push_lit @Array
  push_int 2
  send new: 1
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump again
done:
  push_temp 0
  push_int 1
  send at: 1
  return_top
end
"""

extension PrimitiveHelperTests {
    /// `primitiveHelperNoSave`, by hand: VT_PRIM runs `new:` with no save of
    /// the registers while every allocation collects; the collection scans
    /// the stack to a stale saved sp, so the Array held only by the frame's
    /// temp is lost (a wrong answer, a verifier failure or a trap).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_PRIMITIVE_HELPER_NO_SAVE"] != nil))
    func theBrokenVariantWithNoSaveByHand() throws {
        let rt = try Runtime(noSaveSrc, background: 1, stress: .collectAtEveryAllocation, configure: { c in
            c.nativeTestSwitches.primitiveHelperNoSave = true
        }, native: true)
        let p = rt.spawn("keep")
        rt.waitAllTerminated(120, margin: "primitiveHelper.noSave")
        let v = rt.vm.result(of: p)
        let failures = rt.image.om.counters.verifierFailures
        print("primitive-helper noSave: answer=\(v) error=\(String(describing: rt.vm.error(of: p))) verifierFailures=\(failures) primCalls=\(rt.vm.goOnCounters.primCalls) reports=\(rt.image.om.verifierReports.prefix(2))")
        #expect(v != Oop(smallInteger: 42) || failures > 0, "the broken variant answered right with no verifier failure")
        rt.stop(verifyHeap: false)
    }
}

// MARK: - an exhausted heap

private let exhaustSrc = """
method UndefinedObject run:of: temps=2
  push_nil
  store_temp 2
loop:
  push_lit @Array
  push_lit 2000
  send new: 1
  store_temp 3
  push_temp 3
  push_int 1
  push_temp 2
  send at:put: 2
  pop
  push_temp 3
  store_temp 2
  jump loop
end
"""

extension PrimitiveHelperTests {
    /// The allocation stalls' full-heap program (AllocationStallTests), with
    /// Arrays of 2000 slots for few allocations, in a
    /// 1 MiB heap, natively: `new:` runs out of memory inside the helper and
    /// the run fails with the interpreter's error.
    @Test func anExhaustedHeapInsideTheHelperFailsAsTheInterpreterDoes() throws {
        let files = [("prelude.kasm", kernel("prelude")), ("lib.kasm", kernel("lib")), ("full.kasm", exhaustSrc)]
        var o = Headless.Options()
        o.workers = 1
        o.heapMiB = 1
        o.young = "stw"
        o.native = try moduleLowered(from: exhaustSrc)
        let out = Headless.run(files, options: o)
        var failure: String? = nil
        if case .failure(let f) = out.checksum { failure = "\(f)" }
        var report: [String: String] = [:]
        for (k, v) in out.report { report[k] = v }
        let line = "primitive-helper exhaust: failure=\(failure ?? "-") nativeBound=\(report["nativeBound"] ?? "-") "
            + "nativePrimCalls=\(report["nativePrimCalls"] ?? "-") nativePrimOther=\(report["nativePrimOther"] ?? "-")"
        print(line)
        #expect(failure?.contains("outOfMemory") == true || failure?.contains("out of memory") == true, "\(line)")
        #expect(Int(report["nativePrimCalls"] ?? "") ?? 0 > 0 && Int(report["nativePrimOther"] ?? "") ?? 0 >= 1, "\(line)")
    }
}
