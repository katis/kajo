import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// Inlined sends, part 4 (docs/modules/inlined-sends.md, "Part 4: allocation
// in compiled code"): the allocations compiled code asks the VM for, split
// (step 1), and the forms that make them in compiled code.

let allocSrc = """

class AllocCell Object 2
method Object aNew temps=0 prim=4
  push_nil
  return_top
end
method Object aNew: temps=0 prim=3
  push_nil
  return_top
end
; t0 = n, t1 = i
method UndefinedObject allocs: temps=1
  push_int 0
  store_temp 1
again:
  push_temp 1
  push_temp 0
  lt
  jump_if_false done
  push_closure b0 0
  pop
  push_temp 1
  push_closure b1 1
  pop
  push_new_array 3
  pop
  push_lit @AllocCell
  send aNew 0
  pop
  push_lit @Array
  push_int 5
  send aNew: 1
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump again
done:
  push_temp 1
  return_top
block b0 args=0 copied=0 temps=0
  push_nil
  block_return
block b1 args=0 copied=1 temps=0
  push_temp 0
  block_return
end
method Object vNew: temps=0 prim=3
  push_nil
  return_top
end
method UndefinedObject newOf:size: temps=0
  push_temp 0
  push_temp 1
  send aNew: 1
  return_top
end
method UndefinedObject vNewOf:size: temps=0
  push_temp 0
  push_temp 1
  send vNew: 1
  return_top
end
method UndefinedObject new0Of: temps=0
  push_temp 0
  send aNew 0
  return_top
end
method UndefinedObject cl0 temps=0
  push_closure k0 0
  value
  return_top
block k0 args=0 copied=0 temps=0
  push_int 40
  block_return
end
method UndefinedObject cl1: temps=0
  push_temp 0
  push_closure k1 1
  return_top
block k1 args=0 copied=1 temps=0
  push_temp 0
  block_return
end
method UndefinedObject cl2:b: temps=0
  push_temp 0
  push_temp 1
  push_closure k2 2
  value
  return_top
block k2 args=0 copied=2 temps=0
  push_temp 0
  push_temp 1
  add
  block_return
end
method UndefinedObject cl3:b:c: temps=0
  push_temp 0
  push_temp 1
  push_temp 2
  push_closure k3 3
  value
  return_top
block k3 args=0 copied=3 temps=0
  push_temp 0
  push_temp 1
  add
  push_temp 2
  add
  block_return
end
method UndefinedObject cl4:b:c:d: temps=0
  push_temp 0
  push_temp 1
  push_temp 2
  push_temp 3
  push_closure k4 4
  value
  return_top
block k4 args=0 copied=4 temps=0
  push_temp 3
  block_return
end
method UndefinedObject clSelf temps=0
  push_closure ks 0
  value
  return_top
block ks args=0 copied=0 temps=0
  push_self
  block_return
end
method UndefinedObject clHome temps=0
  push_closure kh 0
  value
  pop
  push_int 9
  return_top
block kh args=0 copied=0 temps=0
  push_int 5
  nonlocal_return
end
method UndefinedObject clv: temps=0
  push_temp 0
  push_closure ka 1
  value
  return_top
block ka args=0 copied=1 temps=0
  push_temp 0
  block_return
end
method UndefinedObject clOther: temps=0
  push_temp 0
  push_closure kb 1
  push_temp 0
  push_closure kn 1
  pop
  return_top
block kb args=0 copied=1 temps=0
  push_temp 0
  push_int 1
  add
  block_return
block kn args=0 copied=1 temps=0
  push_temp 0
  nonlocal_return
end
method UndefinedObject mkCell temps=0
  push_lit @AllocCell
  send aNew 0
  return_top
end
"""

/// A runtime over the allocations' source, the compile thread driven by the
/// test, the special sends and inlining off; this part's switches as given.
func allocRuntime(forms: Bool = false, prims: Bool = false, flags: UInt64 = 0, start: Bool = true, stress: StressFlags = [],
                  configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try hotRuntime(retireSrc + formsSrc + allocSrc, ticks: 1 << 30, calls: 65535, thread: false, start: start, inline: false,
                   inlineFlags: flags, specialSends: false, allocForms: forms, allocPrims: prims, stress: stress, configure: configure)
}

extension Runtime {
    /// Run `sel` with `args` to its end on worker 1, driven from the test's
    /// thread (a runtime made with `start: false`); its answer.
    func onWorker1(_ sel: String, _ args: [Oop]) -> Oop { onWorker(1, sel, args).1 }
    /// The same on worker `i`; the Process (its result a root until it is
    /// released) and its answer.
    func onWorker(_ i: Int, _ sel: String, _ args: [Oop]) -> (Oop, Oop) {
        let p = spawn(sel, args)
        while vm.liveProcessCount > 0 { _ = vm.runOneSlice(worker: i) }
        return (p, vm.result(of: p))
    }
}

/// What a young allocation must leave (the VM's `placeYoung` and
/// `initializeObject`): from the words before it and the object's class
/// index and slots, the mismatches found in the object and the words after.
func allocMismatches(_ rt: Runtime, _ o: Oop, before b: YoungAllocWords, after a: YoungAllocWords, classIndex: UInt64, slots: Int) -> [String] {
    let om = rt.image.om
    var bad: [String] = []
    let bytes = UInt64(slots) * 8 + 8
    if o.raw != b.nextEntry { bad.append("oop \(o.raw) not the stash's next \(b.nextEntry)") }
    if a.top != b.top + bytes { bad.append("top \(a.top) not \(b.top + bytes)") }
    if a.next != b.next + 1 { bad.append("next \(a.next) not \(b.next + 1)") }
    if om.stateWord(o.raw) != b.top { bad.append("state word \(om.stateWord(o.raw)) not the old top \(b.top)") }
    let want = classIndex | UInt64(slots) << Header.countShift | b.youngMark
    if om.header(o).raw != want { bad.append("header \(String(om.header(o).raw, radix: 16)) not \(String(want, radix: 16))") }
    let back = om.heap.word(atOffset: b.top)
    if back != BackRef.make(entryIndex: o.raw >> 4, words: bytes >> 3) { bad.append("back reference \(back)") }
    for i in 0..<slots where om.heap.word(atOffset: b.top + 8 + UInt64(i) * 8) != rt.image.nilObject.raw {
        bad.append("slot \(i) not nil")
        break
    }
    return bad
}

@Suite(.serialized)
struct AllocSplitTests {
    /// Step 1: the tally's split of the allocations a compiled loop asks
    /// the VM for (`NativeSlowTally.alloc`): two closures with no home (0
    /// and 1 copied values, every value an immediate or old), an Array of 3
    /// nils, `basicNew` of `AllocCell` (a kasm class is of the variable kind) and `basicNew: 5` of Array, each
    /// an iteration, counted by home, copied count, size, kind, body bytes
    /// and class.
    @Test func theTallySplitsEachAllocationByWhatItMakes() throws {
        let rt = try allocRuntime()
        for m in ["allocs:", "aNew", "aNew:"] { rt.compileForms(m) }
        let n: Int64 = 100
        let answer = rt.formAnswer("allocs:", [Oop(smallInteger: n)])
        rt.vm.shutdown()
        typealias T = NativeSlowTally
        func w(_ k: Int) -> UInt64 { rt.vm.nativeSlowWord(k) }
        let cell = try #require(rt.image.classIndex(named: "AllocCell"))
        let line = "alloc-split answer=\(answer) home=\((0..<4).map { w(T.closureHome + $0) }) copied0=\(w(T.closureCopied)) "
            + "copied1=\(w(T.closureCopied + 1)) foreign=\(w(T.closureForeign)) eligible=\(w(T.closureEligible)) "
            + "array3=\(w(T.newArray + 3)) p4kinds=\((0..<8).map { w(T.p4Kind + $0) }) p3variable=\(w(T.p3Kind + 1)) p3bytes1-64=\(w(T.p3Bytes + 1)) "
            + "p3array=\(w(T.p3Class + Int(WellKnown.array))) p4cell=\(w(T.p4Class + Int(cell)))"
        print(line)
        let u = UInt64(n)
        #expect(answer == "\(Oop(smallInteger: n).raw)", "\(line)")
        #expect((0..<4).map { w(T.closureHome + $0) } == [2 * u, 0, 0, 0], "\(line)")
        #expect(w(T.closureCopied) == u && w(T.closureCopied + 1) == u && w(T.closureForeign) == 0 && w(T.closureEligible) == 2 * u, "\(line)")
        #expect(w(T.newArray + 3) == u && w(T.p4Kind + 1) == u && w(T.p3Kind + 1) == u && w(T.p3Bytes + 1) == u, "\(line)")
        #expect(w(T.p3Class + Int(WellKnown.array)) == u && w(T.p4Class + Int(cell)) == u, "\(line)")
        rt.stop()
    }
}

@Suite(.serialized)
struct AllocFormsTests {
    /// The allocation function against the VM's: `basicNew:` of Array for
    /// sizes from 0 slots to the fast limit's last (1023 at the default 8
    /// KiB, a body of 8192 bytes) through the form (`aNew:`, compiled) and through the VM's
    /// primitive (`vNew:`, never compiled), each from the same words before:
    /// both leave the oop of the stash's next entry, `top` and `next` moved
    /// by the object, the state word the old top, the header with the
    /// nursery's young mark, the back reference and nil in every slot; the
    /// form answered each and the helper none. One slot past the limit, the
    /// helper (the VM's slow path allocates it old).
    @Test func theFormLeavesTheWordsTheVMsPathLeaves() throws {
        let rt = try allocRuntime(prims: true, start: false)
        for m in ["newOf:size:", "aNew:"] { #expect(rt.vm.jitAskForTest(rt.method(m))) }
        rt.compileAll()
        let arr = rt.image.om.classOop(WellKnown.array)
        let limit = try #require(rt.vm.youngAllocWords(worker: 1)).fastLimit
        let last = Int(limit / 8) - 1
        var bad: [String] = []
        // The first allocation refills the empty stash (the VM's).
        _ = rt.onWorker1("vNewOf:size:", [arr, Oop(smallInteger: 1)])
        for n in [0, 1, 2, 3, 255, last] {
            for sel in ["newOf:size:", "vNewOf:size:"] {
                let b = try #require(rt.vm.youngAllocWords(worker: 1))
                let o = rt.onWorker1(sel, [arr, Oop(smallInteger: Int64(n))])
                let a = try #require(rt.vm.youngAllocWords(worker: 1))
                // A Process's own allocations (its stack) come first: none
                // here, a spawn allocates nothing in eden.
                for m in allocMismatches(rt, o, before: b, after: a, classIndex: WellKnown.array, slots: n) { bad.append("\(sel) \(n): \(m)") }
            }
        }
        let formsBefore = rt.vm.nativePart4Words.basicNewSize, helperBefore = rt.vm.nativeSlowPrimCalls(3)
        let big = rt.onWorker1("newOf:size:", [arr, Oop(smallInteger: Int64(last + 1))])
        let w = rt.vm.nativePart4Words
        let line = "alloc-forms words limit=\(limit) last=\(last) mismatches=\(bad.count) form=\(w.basicNewSize) helper=\(rt.vm.nativeSlowPrimCalls(3)) "
            + "past: form+\(w.basicNewSize - formsBefore) helper+\(rt.vm.nativeSlowPrimCalls(3) - helperBefore) young=\(rt.image.om.header(big).isYoung) "
            + "count=\(rt.image.om.count(of: big))"
        print(line)
        for x in bad.prefix(8) { print("alloc-forms mismatch: \(x)") }
        #expect(bad.isEmpty, "\(line)")
        #expect(formsBefore == 6 && helperBefore == 0, "\(line)")
        #expect(w.basicNewSize == formsBefore && rt.vm.nativeSlowPrimCalls(3) == helperBefore + 1, "\(line)")
        #expect(!rt.image.om.header(big).isYoung && rt.image.om.count(of: big) == UInt64(last + 1), "\(line)")
        rt.stop()
    }

    /// The three tests' edges and the two other refusals: an eden with room
    /// for exactly one more (the form), one word short (the VM); a stash
    /// with one entry left (the form), none (the VM, which refills it); a
    /// `fastLimit` of 0 (the VM); no nursery (the VM). The VM called for
    /// exactly the cases the tests refuse, the answers right in each.
    @Test func theFormGoesToTheVMForExactlyTheCasesTheTestsRefuse() throws {
        let rt = try allocRuntime(prims: true, start: false)
        for m in ["newOf:size:", "aNew:"] { #expect(rt.vm.jitAskForTest(rt.method(m))) }
        rt.compileAll()
        let arr = rt.image.om.classOop(WellKnown.array)
        let n = 3, bytes = UInt64(n * 8 + 8)
        var rows: [String] = []
        func one(_ name: String, _ set: (YoungAllocWords) -> Void, put: (YoungAllocWords) -> Void, form: Bool) throws {
            let b = try #require(rt.vm.youngAllocWords(worker: 1))
            set(b)
            let f0 = rt.vm.nativePart4Words.basicNewSize, h0 = rt.vm.nativeSlowPrimCalls(3)
            let o = rt.onWorker1("newOf:size:", [arr, Oop(smallInteger: Int64(n))])
            let tookForm = rt.vm.nativePart4Words.basicNewSize == f0 + 1, tookVM = rt.vm.nativeSlowPrimCalls(3) == h0 + 1
            put(b)
            let right = o.isObject && rt.image.om.classIndex(of: o) == WellKnown.array && rt.image.om.count(of: o) == UInt64(n)
            let a = try #require(rt.vm.youngAllocWords(worker: 1))
            rows.append("\(name):\(tookForm ? "form" : tookVM ? "vm" : "neither")/\(right ? "right" : "wrong")(top \(b.top)->\(a.top))")
            #expect(right && (form ? tookForm && !tookVM : tookVM && !tookForm), "\(name)")
        }
        // A fresh VM's stash is empty (next == count == 0): the first
        // allocation is the VM's, which refills it.
        try one("no-entry-left", { #expect($0.next == $0.count) }, put: { _ in }, form: false)
        try one("room-for-one", { rt.vm.setYoungAllocForTest(worker: 1, end: $0.top + bytes) }, put: { rt.vm.setYoungAllocForTest(worker: 1, end: $0.end) }, form: true)
        try one("one-word-short", { rt.vm.setYoungAllocForTest(worker: 1, end: $0.top + bytes - 8) }, put: { rt.vm.setYoungAllocForTest(worker: 1, end: $0.end) }, form: false)
        try one("one-entry-left", { rt.vm.setYoungAllocForTest(worker: 1, count: $0.next + 1) }, put: { rt.vm.setYoungAllocForTest(worker: 1, count: $0.count) }, form: true)
        try one("fastLimit-0", { _ in rt.vm.setYoungAllocForTest(worker: 1, fastLimit: 0) }, put: { rt.vm.setYoungAllocForTest(worker: 1, fastLimit: $0.fastLimit) }, form: false)
        print("alloc-forms edges " + rows.joined(separator: " "))
        rt.stop()
        // No nursery: `young` nil.
        let none = try allocRuntime(prims: true, start: false) { c in c.nursery.bytes = 0 }
        for m in ["newOf:size:", "aNew:"] { #expect(none.vm.jitAskForTest(none.method(m))) }
        none.compileAll()
        #expect(none.vm.youngAllocWords(worker: 1) == nil)
        let o = none.onWorker1("newOf:size:", [none.image.om.classOop(WellKnown.array), Oop(smallInteger: 3)])
        print("alloc-forms edges no-nursery form=\(none.vm.nativePart4Words.basicNewSize) helper=\(none.vm.nativeSlowPrimCalls(3))")
        #expect(none.image.om.count(of: o) == 3 && none.vm.nativePart4Words.basicNewSize == 0 && none.vm.nativeSlowPrimCalls(3) == 1)
        none.stop()
    }
}

/// One round of the words' test with a broken variant's flag: the
/// mismatches `allocMismatches` names over a few sizes, and the line.
func allocBrokenRound(_ flag: UInt64) throws -> (bad: [String], form: UInt64, line: String) {
    let rt = try allocRuntime(prims: true, flags: flag, start: false)
    for m in ["newOf:size:", "aNew:"] { #expect(rt.vm.jitAskForTest(rt.method(m))) }
    rt.compileAll()
    let arr = rt.image.om.classOop(WellKnown.array)
    _ = rt.onWorker1("vNewOf:size:", [arr, Oop(smallInteger: 1)])
    var bad: [String] = []
    for n in [0, 3, 7] {
        guard let b = rt.vm.youngAllocWords(worker: 1) else { break }
        let o = rt.onWorker1("newOf:size:", [arr, Oop(smallInteger: Int64(n))])
        guard let a = rt.vm.youngAllocWords(worker: 1) else { break }
        bad += allocMismatches(rt, o, before: b, after: a, classIndex: WellKnown.array, slots: n).map { "\(n): \($0)" }
    }
    let form = rt.vm.nativePart4Words.basicNewSize
    let line = "alloc-forms broken flag=\(flag) form=\(form) mismatches=\(bad.count) first=\(bad.first ?? "-")"
    print(line)
    rt.stop(verifyHeap: false)
    return (bad, form, line)
}

@Suite(.serialized)
struct AllocClosureTests {
    /// Every closure kind of the table: 0 to 4 copied values (a cell young
    /// in this nursery among them), the receiver as a value (nil, old:
    /// `clSelf`; the receivers the form tests are the frame's), and a block
    /// that needs its
    /// home (`clHome`, a non-local return): compiled answers equal the
    /// interpreter's; the form made every closure but the one with a home,
    /// which VT_EXEC made.
    @Test func eachClosureAnswersAsTheInterpreterAndTheHomeLeaves() throws {
        let rt = try allocRuntime(forms: true, prims: true)
        let cell = rt.formAnswerObject("mkCell", [])
        let calls: [(String, [Oop])] = [("cl0", []), ("cl1:", [Oop(smallInteger: 7)]), ("cl2:b:", [Oop(smallInteger: 3), Oop(smallInteger: 4)]),
                                        ("cl3:b:c:", [Oop(smallInteger: 1), Oop(smallInteger: 2), Oop(smallInteger: 3)]),
                                        ("cl4:b:c:d:", [rt.image.nilObject, cell, Oop(smallInteger: 5), rt.image.trueObject]),
                                        ("clHome", [])]
        func answer(_ c: (String, [Oop])) -> String {
            if c.0 == "cl1:" {
                // The closure itself: its class and its copied value.
                let o = rt.formAnswerObject(c.0, c.1)
                return "class=\(rt.image.om.classIndex(of: o)) count=\(rt.image.om.count(of: o)) v=\(rt.image.om.load(o, ClosureLayout.size).raw)"
            }
            return rt.formAnswer(c.0, c.1)
        }
        let before = calls.map(answer) + [rt.formAnswer("clSelf", [])]
        for m in calls.map(\.0) + ["clSelf"] { rt.compileForms(m) }
        let after = calls.map(answer) + [rt.formAnswer("clSelf", [])]
        rt.vm.shutdown()
        let w = rt.vm.nativePart4Words
        let line = "alloc-closures same=\(before == after) closures=\(w.closures) vtExecPushClosure=\(rt.vm.nativeSlowExecCalls(Int(Opcode.pushClosure.rawValue))) "
            + "answers=\(after) failures=\(rt.nativeVerifierFailures)"
        print(line)
        #expect(before == after, "\(before) \(after)")
        // cl0 .. cl4 and clSelf (whose receiver, nil, is the value): 6.
        #expect(w.closures == 6, "\(line)")
        #expect(rt.vm.nativeSlowExecCalls(Int(Opcode.pushClosure.rawValue)) == 1, "\(line)")
        rt.stop()
    }

    /// A value young in another nursery: a cell made on worker 2, copied
    /// into a closure made by compiled code on worker 1 under young
    /// collection beside the workers (`young=offload`). The form leaves for
    /// VT_EXEC, whose store remembers the closure for nursery 2. With the
    /// broken variant (`LOWER_BROKEN_ALLOC_NO_VALUE_TEST`) the form makes the
    /// closure, nothing remembers it, and once the cell's other holder is
    /// let go a collection of nursery 2 frees the cell under the closure:
    /// the young verifier reports it.
    func foreignRound(broken: Bool) throws -> (form: UInt64, vt: UInt64, remembered: Bool, failures: UInt64, line: String) {
        let rt = try allocRuntime(forms: true, flags: broken ? nativeLowerBrokenAllocNoValueTest : 0, start: false) { c in
            c.nursery.bytes = 1 << 20
            c.young.mode = .offload
            c.young.verify = true
            c.young.verifyEvery = 1
            c.marking.markerThread = false
        }
        #expect(rt.vm.jitAskForTest(rt.method("cl1:")))
        rt.compileAll()
        // Each worker's first allocation refills its empty stash (the VM's).
        _ = rt.onWorker(1, "mkArray:", [Oop(smallInteger: 1)])
        let (maker, cell) = rt.onWorker(2, "mkCell", [])
        let (_, closure) = rt.onWorker(1, "cl1:", [cell])
        let remembered = rt.vm.isRemembered(closure)
        rt.vm.release(maker)
        rt.vm.collectYoung(worker: 2)
        rt.vm.verifyYoung()
        let failures = rt.image.om.counters.verifierFailures
        let w = rt.vm.nativePart4Words
        let vt = rt.vm.nativeSlowExecCalls(Int(Opcode.pushClosure.rawValue))
        let line = "alloc-closures foreign broken=\(broken) form=\(w.closures) vtExec=\(vt) remembered=\(remembered) "
            + "cellYoung2=\((rt.image.om.header(cell).raw & Header.youngNurseryMask) >> Header.nurseryShift) failures=\(failures) "
            + "first=\(rt.image.om.verifierReports.first ?? "-")"
        print(line)
        rt.stop(verifyHeap: false)
        return (w.closures, vt, remembered, failures, line)
    }

    @Test func aValueYoungInAnotherNurseryLeavesForTheVMWhichRemembersTheClosure() throws {
        let r = try foreignRound(broken: false)
        #expect(r.form == 0 && r.vt == 1 && r.remembered && r.failures == 0, "\(r.line)")
    }

    @Test func withoutTheValuesTestTheClosureIsNotRememberedAndTheYoungVerifierReports() throws {
        let r = try foreignRound(broken: true)
        #expect(r.form == 1 && !r.remembered, "\(r.line)")
        #expect(r.failures > 0, "the broken variant was not seen: \(r.line)")
    }
}

@Suite(.serialized)
struct AllocLiteralTests {
    /// The block method a `push_closure` makes is read from the frame's
    /// method's literal frame at every closure, as the VM's `pushClosure`
    /// reads it, never folded into the code: the method hash covers no
    /// block literal, so code bound to a method can meet another block
    /// method at that literal (a method recompiled from the same source into
    /// a reused entry; found by the core tier's `native-jit` gate on the
    /// first form, which folded it: closures of a freed block method, "a
    /// block of 1 arguments called with 2"). Here the literal is swapped in
    /// a stop for another block method (`kb`: x + 1), then for one that
    /// needs a home (`kn`, a non-local return): compiled `clv:` answers what
    /// interpreted code answers, the second through VT_EXEC (the form tests
    /// the block's `needsHome` at run time too).
    @Test func theBlockLiteralIsReadAtEveryClosureAndItsHomeTested() throws {
        let rt = try allocRuntime(forms: true)
        rt.compileForms("clv:")
        let clv = rt.method("clv:"), other = rt.method("clOther:")
        let (ka, kb, kn) = rt.vm.inspect { om -> (Oop, Oop, Oop) in
            let l = om.load(clv, MethodLayout.literals), lo = om.load(other, MethodLayout.literals)
            var blocks: [Oop] = []
            for i in 0..<Int(om.count(of: lo)) where om.load(lo, i).isObject && om.classIndex(of: om.load(lo, i)) == WellKnown.method {
                blocks.append(om.load(lo, i))
            }
            var a = Oop.none
            for i in 0..<Int(om.count(of: l)) where om.load(l, i).isObject && om.classIndex(of: om.load(l, i)) == WellKnown.method { a = om.load(l, i) }
            return (a, blocks.first ?? .none, blocks.last ?? .none)
        }
        func swap(_ b: Oop) {
            rt.vm.inspect { om in
                let l = om.load(clv, MethodLayout.literals)
                for i in 0..<Int(om.count(of: l)) where om.load(l, i).isObject && om.classIndex(of: om.load(l, i)) == WellKnown.method {
                    om.store(l, i, b)
                }
            }
        }
        let x = Oop(smallInteger: 41)
        let first = rt.formAnswer("clv:", [x])
        swap(kb)
        let second = rt.formAnswer("clv:", [x])
        swap(kn)
        let third = rt.formAnswer("clv:", [x])
        swap(ka)
        rt.vm.shutdown()
        let line = "alloc-literal first=\(first) second=\(second) third=\(third) closures=\(rt.vm.nativePart4Words.closures) "
            + "vtExec=\(rt.vm.nativeSlowExecCalls(Int(Opcode.pushClosure.rawValue))) kb=\(kb.raw) kn=\(kn.raw)"
        print(line)
        #expect(first == "\(Oop(smallInteger: 41).raw)" && second == "\(Oop(smallInteger: 42).raw)" && third == first, "\(line)")
        // The first closure is the VM's (the worker's empty stash), the
        // second the form's, the third (a home) the VM's.
        #expect(rt.vm.nativePart4Words.closures == 1 && rt.vm.nativeSlowExecCalls(Int(Opcode.pushClosure.rawValue)) == 2, "\(line)")
        rt.stop()
    }
}

@Suite(.serialized)
struct AllocBrokenTests {
    @Test func withoutTheNextBumpTheStashsEntryIsTakenTwice() throws {
        let r = try allocBrokenRound(nativeLowerBrokenAllocNoNext)
        #expect(r.bad.contains { $0.contains("next ") }, "\(r.line)")
    }
    @Test func withoutTheBackReferenceTheBodyDoesNotNameItsEntry() throws {
        let r = try allocBrokenRound(nativeLowerBrokenAllocNoBackref)
        #expect(r.bad.contains { $0.contains("back reference") }, "\(r.line)")
    }
    @Test func withoutTheYoungMarkTheHeaderIsNotYoung() throws {
        let r = try allocBrokenRound(nativeLowerBrokenAllocNoYoungMark)
        #expect(r.bad.contains { $0.contains("header") }, "\(r.line)")
    }
    /// The `end` test left out: with `end` one word short of the request,
    /// the form allocates past it (the VM's path would collect).
    @Test func withoutTheEndTestTheFormAllocatesPastTheEnd() throws {
        var lines: [String] = []
        for broken in [false, true] {
            let rt = try allocRuntime(prims: true, flags: broken ? nativeLowerBrokenAllocNoEnd : 0, start: false)
            for m in ["newOf:size:", "aNew:"] { #expect(rt.vm.jitAskForTest(rt.method(m))) }
            rt.compileAll()
            let arr = rt.image.om.classOop(WellKnown.array)
            _ = rt.onWorker1("vNewOf:size:", [arr, Oop(smallInteger: 1)])
            let b = try #require(rt.vm.youngAllocWords(worker: 1))
            rt.vm.setYoungAllocForTest(worker: 1, end: b.top + 32 - 8)
            _ = rt.onWorker1("newOf:size:", [arr, Oop(smallInteger: 3)])
            let a = try #require(rt.vm.youngAllocWords(worker: 1))
            let past = a.top > b.top + 32 - 8 && a.top == b.top + 32
            rt.vm.setYoungAllocForTest(worker: 1, end: b.end)
            lines.append("broken=\(broken) form=\(rt.vm.nativePart4Words.basicNewSize) past=\(past)")
            #expect(past == broken && rt.vm.nativePart4Words.basicNewSize == (broken ? 1 : 0), "\(lines)")
            rt.stop(verifyHeap: false)
        }
        print("alloc-forms end-test " + lines.joined(separator: " "))
    }
    /// The `fastLimit` test left out, with `fastLimit` 0 (the one word
    /// `collectAtEveryAllocation` acts through, set here on the worker: the
    /// stress flag's runtime refused the test's requests, not looked into;
    /// narrower than the brief's line): the form allocates where the VM must
    /// collect, so the form's counter is above 0 where it must be 0.
    @Test func withoutTheFastLimitTestTheFormAllocatesUnderCollectAtEveryAllocation() throws {
        var lines: [String] = []
        for broken in [false, true] {
            let rt = try allocRuntime(prims: true, flags: broken ? nativeLowerBrokenAllocNoFastLimit : 0, start: false)
            for m in ["newOf:size:", "aNew:"] { #expect(rt.vm.jitAskForTest(rt.method(m))) }
            rt.compileAll()
            let arr = rt.image.om.classOop(WellKnown.array)
            _ = rt.onWorker1("vNewOf:size:", [arr, Oop(smallInteger: 1)])
            // The word `collectAtEveryAllocation` acts through: every
            // nursery's `fastLimit` 0 (NurseryState.swift 453-454).
            let b = try #require(rt.vm.youngAllocWords(worker: 1))
            rt.vm.setYoungAllocForTest(worker: 1, fastLimit: 0)
            for _ in 0..<3 { _ = rt.onWorker1("newOf:size:", [arr, Oop(smallInteger: 3)]) }
            let form = rt.vm.nativePart4Words.basicNewSize
            lines.append("broken=\(broken) fastLimit=\(rt.vm.youngAllocWords(worker: 1)?.fastLimit ?? 99) form=\(form) helper=\(rt.vm.nativeSlowPrimCalls(3))")
            rt.vm.setYoungAllocForTest(worker: 1, fastLimit: b.fastLimit)
            #expect((form > 0) == broken, "\(lines)")
            rt.stop(verifyHeap: false)
        }
        print("alloc-forms fastLimit-test " + lines.joined(separator: " "))
    }
}

@Suite struct AllocVersionTests {
    @Test func aModuleOfInterfaceVersion8IsRefused() throws {
        #expect(nativeFormatVersion == 9 && nativeFactsVersion == 7)
        let module = try moduleLowered(from: hotSrc, editingFacts: editingConstant("FORMAT_VERSION") { _ in 8 })
        let rt = try Runtime(hotSrc, background: 1, native: false, module: module)
        let r = try #require(rt.vm.nativeReport)
        print("alloc-forms version8: refused=\(r.refused ?? "-") bound=\(r.bound)")
        #expect(r.refused?.contains("interface version 8") == true && r.bound == 0, "\(r)")
        rt.stop()
    }

    @Test func theLayoutHashCoversTheAllocationsWords() throws {
        let c = NativeLayout.constants
        for name in ["W_YOUNG", "NA_TOP", "NA_END", "NA_FASTLIMIT", "NA_YOUNGMARK", "NA_STASH_BASE", "NA_STASH_NEXT", "NA_STASH_COUNT",
                     "BACKREF_WORDS_SHIFT", "HDR_MAX_SLOTS", "CLOSURE_HOME", "GC_CLASS_FORMATS", "GC_CLASS_COUNT", "CLASS_INDEX_SLOT",
                     "FMT_NAMED_MASK", "FMT_KIND_SHIFT", "FMT_SEALED_BIT", "FMT_BEHAVIORS_BIT",
                     "W_NALLOC_CLOSURE", "W_NALLOC_BASICNEW", "W_NALLOC_BASICNEWN", "METHOD_LITERALS", "METHOD_FLAGS",
                     "MFLAG_NEEDS_HOME"] {
            let i = try #require(c.firstIndex { $0.name == name }, "\(name)")
            var moved = c
            moved[i].value += 8
            #expect(NativeLayout.hash(of: moved) != NativeLayout.hash, "\(name)")
        }
        #expect(BackRef.make(entryIndex: 0, words: 1) == 1 << BackRef.wordsShift)
    }

    /// The defaults the rule named (ANB: both on, and part 3's blocks), and
    /// the flags' values the lowering's.
    @Test func theDefaultsAndTheFlags() {
        #expect(NativeJitConfig.allocFormsByDefault == true && NativeJitConfig.allocPrimsByDefault == true)
        #expect([nativeLowerAllocForms, nativeLowerAllocPrims, nativeLowerBrokenAllocNoNext, nativeLowerBrokenAllocNoBackref,
                 nativeLowerBrokenAllocNoEnd, nativeLowerBrokenAllocNoFastLimit, nativeLowerBrokenAllocNoYoungMark,
                 nativeLowerBrokenAllocStateFirst, nativeLowerBrokenAllocNoValueTest] == (38...46).map { UInt64(1) << $0 })
    }
}

/// By hand (`KAJO_ALLOC_DISASM=<dir>`): the object of the allocation source
/// lowered with the compile thread's flags and this part's two, and its
/// disassembly, for reading the new shapes (decision 118's lesson).
@Test func theAllocationShapesDisassembledByHand() throws {
    guard let dir = ProcessInfo.processInfo.environment["KAJO_ALLOC_DISASM"] else { return }
    let rt = try Runtime(retireSrc + formsSrc + allocSrc, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let library = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    let infos = rt.image.nativeMethodInfos()
    let facts = nativeFactsText(infos, nilOop: rt.image.nilObject.raw, trueOop: rt.image.trueObject.raw,
                                falseOop: rt.image.falseObject.raw, specials: rt.image.specialSelectors.map(\.raw))
    var o = NativeTest.options
    o.subset = nil
    let base = AOTLowering.flags(o) | nativeLowerSpecialForms | nativeLowerPrimForms | nativeLowerExecForms
    for (tag, flags) in [("off", base), ("on", base | nativeLowerAllocForms | nativeLowerAllocPrims)] {
        let out = dir + "/alloc-\(tag).o"
        if case .failure(let e) = AOTLowering.object(facts: Array(facts.utf8), flags: flags, to: out, library: library) {
            throw NativeTest.CompileError(description: "\(e)")
        }
        let (_, dis) = NativeTest.run("/usr/bin/otool", ["-tV", out])
        try dis.write(toFile: out + ".s", atomically: true, encoding: .utf8)
    }
    try infos.map { "\($0.oop) \($0.name)" }.joined(separator: "\n").write(toFile: dir + "/methods.txt", atomically: true, encoding: .utf8)
}
