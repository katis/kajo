import Foundation
import Testing
@testable import KajoVM

// Inlined sends, part 2, step 1 (docs/modules/inlined-sends.md, "Part 2:
// special sends"): the compile thread's code answers `size`, `//`, `\\` and
// `at:put:` inline for exactly the cases `specialFastPath` takes, and leaves
// every other case to `k_special` as before. Each test runs its cases
// interpreted first (nothing compiled), then compiled with the forms on, and
// compares the answers; the forms' own counters say the inline path ran, the
// VM's tally of VT_SPECIAL calls says which cases left.

let formsSrc = """

method Object size temps=0 prim=95
end
method UndefinedObject fsize: temps=0
  push_temp 0
  size
  return_top
end
method UndefinedObject fdiv:by: temps=0
  push_temp 0
  push_temp 1
  int_div
  return_top
end
method UndefinedObject fmod:by: temps=0
  push_temp 0
  push_temp 1
  mod
  return_top
end
method UndefinedObject fput:at:value: temps=0
  push_temp 0
  push_temp 1
  push_temp 2
  at_put
  return_top
end
method UndefinedObject mkArray: temps=0
  push_lit @Array
  push_temp 0
  send new: 1
  return_top
end
method UndefinedObject mkBytes: temps=0
  push_lit @ByteArray
  push_temp 0
  send new: 1
  return_top
end
"""

/// A runtime over `inlineSrc` and `formsSrc` with the forms on (or off) and
/// `flags` (the broken variants), the compile thread driven by the test.
/// The special sends off (their default is on since part 2b's rule): these
/// tests count the forms and the VM's calls alone.
func formsRuntime(forms: Bool = true, flags: UInt64 = 0, configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try hotRuntime(retireSrc + inlineSrc + formsSrc, ticks: 1 << 30, calls: 65535, thread: false, inline: false,
                   inlineFlags: flags, specialForms: forms, specialSends: false, configure: configure)
}

extension Runtime {
    /// One Process of `sel` with `args`; its answer as text (an immediate's
    /// raw word, an object's class and count, or its error).
    func formAnswer(_ sel: String, _ args: [Oop]) -> String {
        let p = spawn(sel, args)
        waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "specialForms.run")
        if let e = vm.error(of: p) { return "error \(e)" }
        let r = vm.result(of: p)
        return r.isObject ? "object class=\(image.om.classIndex(of: r)) count=\(image.om.count(of: r))" : "\(r.raw)"
    }
    /// A new object made by `sel` with `n`, kept by its Process's result.
    func made(_ sel: String, _ n: Int64) -> Oop {
        let p = spawn(sel, [Oop(smallInteger: n)])
        waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "specialForms.make")
        return vm.result(of: p)
    }
    /// Compile `sel` (asked as a worker asks) and check it is bound.
    func compileForms(_ sel: String) {
        #expect(vm.jitAskForTest(method(sel)))
        compileAll()
        #expect(vm.isNativeBound(method(sel)), "\(sel) not bound")
    }
    var formsLine: String {
        let w = vm.nativeSpecialWords
        return "formSize=\(w.size) formDivMod=\(w.divMod) formAtPut=\(w.atPut) specialSendsMade=\(w.sends) "
            + "slowSize=\(vm.nativeSlowSpecialCalls(16)) slowIntDiv=\(vm.nativeSlowSpecialCalls(10)) slowMod=\(vm.nativeSlowSpecialCalls(11)) "
            + "slowAtPut=\(vm.nativeSlowSpecialCalls(15)) failures=\(nativeVerifierFailures) \(jitLine)"
    }
}

let smallMax: Int64 = (1 << 62) - 1
let smallMin: Int64 = -(1 << 62)

@Suite(.serialized)
struct SpecialFormsTests {
    /// `//` and `\\` over the edge values: negative operands, a zero
    /// divisor, minVal and maxVal, minVal // -1 (a LargeInteger), a divisor
    /// that is no integer. Compiled answers equal the interpreter's; the
    /// form answered every pair of SmallIntegers but the zero divisors and
    /// minVal // -1, which left.
    @Test func floorDivisionAndItsRemainderAnswerAsTheInterpreterDoes() throws {
        let rt = try formsRuntime()
        let xs: [Int64] = [0, 1, -1, 7, -7, 3, -3, 100, -100, smallMax, smallMin, smallMin + 1]
        let ys: [Int64] = [1, -1, 2, -2, 7, -7, 3, -3, 0, smallMax, smallMin]
        var cases: [(String, [Oop])] = []
        for sel in ["fdiv:by:", "fmod:by:"] {
            for x in xs { for y in ys { cases.append((sel, [Oop(smallInteger: x), Oop(smallInteger: y)])) } }
            cases.append((sel, [Oop(smallInteger: 7), rt.image.nilObject]))  // nil: no integer
        }
        let before = cases.map { rt.formAnswer($0.0, $0.1) }
        rt.compileForms("fdiv:by:")
        rt.compileForms("fmod:by:")
        let after = cases.map { rt.formAnswer($0.0, $0.1) }
        rt.vm.shutdown()
        var wrong: [String] = []
        for (i, c) in cases.enumerated() where before[i] != after[i] {
            wrong.append("\(c.0) \(c.1.map { $0.isSmallInteger ? "\($0.smallIntegerValue)" : "\($0.raw)" }) interpreted=\(before[i]) compiled=\(after[i])")
        }
        let line = "special-forms divmod cases=\(cases.count) wrong=\(wrong.count) \(rt.formsLine)"
        print(line)
        for w in wrong.prefix(10) { print("special-forms divmod wrong: \(w)") }
        #expect(wrong.isEmpty, "\(line)")
        // Every SmallInteger pair but the zero divisors (12 a selector) and
        // minVal // -1 (one) answered inline; those and the nil divisors left.
        let inline = UInt64(2 * xs.count * ys.count - 2 * xs.count - 1)
        #expect(rt.vm.nativeSpecialWords.divMod == inline, "\(line)")
        #expect(rt.vm.nativeSlowSpecialCalls(10) + rt.vm.nativeSlowSpecialCalls(11) == UInt64(2 * xs.count + 1 + 2), "\(line)")
        rt.stop(shutdown: false)
    }

    /// The broken variant (a truncating division, no floor): -7 // 2
    /// answers -3 where the interpreter answers -4.
    @Test func aTruncatingDivisionAnswersWrongForNegativeOperands() throws {
        let rt = try formsRuntime(flags: nativeLowerBrokenFormTruncDiv)
        rt.compileForms("fdiv:by:")
        let a = rt.formAnswer("fdiv:by:", [Oop(smallInteger: -7), Oop(smallInteger: 2)])
        rt.vm.shutdown()
        let line = "special-forms broken=truncdiv -7//2=\(a) \(rt.formsLine)"
        print(line)
        #expect(a == "\(Oop(smallInteger: -3).raw)", "the broken division did not truncate: \(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// `size` on an empty and a full Array, a ByteArray, an object that is
    /// no Array (its own `size`, by the send), a SmallInteger and nil:
    /// compiled answers equal the interpreter's; the Arrays and the
    /// ByteArray were answered inline.
    @Test func sizeAnswersAsTheInterpreterDoes() throws {
        let rt = try formsRuntime()
        let objs: [Oop] = [rt.made("mkArray:", 0), rt.made("mkArray:", 3), rt.made("mkArray:", 1000), rt.made("mkBytes:", 5),
                           newCell(rt), Oop(smallInteger: 12), rt.image.nilObject]
        let before = objs.map { rt.formAnswer("fsize:", [$0]) }
        rt.compileForms("fsize:")
        let after = objs.map { rt.formAnswer("fsize:", [$0]) }
        rt.vm.shutdown()
        let line = "special-forms size interpreted=\(before) compiled=\(after) \(rt.formsLine)"
        print(line)
        #expect(before == after, "\(line)")
        #expect(rt.vm.nativeSpecialWords.size == 4 && rt.vm.nativeSlowSpecialCalls(16) == 3, "\(line)")
        rt.stop(shutdown: false)
    }

    /// A ByteArray at the long-bytes sentinel: its count field is no
    /// length, and the form leaves it to the VM (the send's primitive
    /// answers its length).
    @Test func aByteArrayAtTheSentinelIsLeftToTheVM() throws {
        let rt = try formsRuntime()
        let n = Int64(Header.longBytesFrom)
        let big = rt.made("mkBytes:", n)
        let before = rt.formAnswer("fsize:", [big])
        rt.compileForms("fsize:")
        let after = rt.formAnswer("fsize:", [big])
        rt.vm.shutdown()
        let line = "special-forms size sentinel n=\(n) interpreted=\(before) compiled=\(after) \(rt.formsLine)"
        print(line)
        #expect(before == after && after == "\(Oop(smallInteger: n).raw)", "\(line)")
        #expect(rt.vm.nativeSpecialWords.size == 0 && rt.vm.nativeSlowSpecialCalls(16) == 1, "\(line)")
        rt.stop(shutdown: false)
    }

    /// `at:put:` on an Array at the indexes 0, 1, the count, the count plus
    /// one, minVal, maxVal and nil, into a read-only Array, an object that
    /// is no Array and a ByteArray: compiled answers and contents equal the
    /// interpreter's; the stores in bounds into the writable Array were
    /// answered inline.
    @Test func atPutAnswersAndStoresAsTheInterpreterDoes() throws {
        let rt = try formsRuntime()
        func run() -> [String] {
            var out: [String] = []
            for ix: Oop in [Oop(smallInteger: 0), Oop(smallInteger: 1), Oop(smallInteger: 3), Oop(smallInteger: 4),
                            Oop(smallInteger: smallMin), Oop(smallInteger: smallMax), rt.image.nilObject] {
                let a = rt.made("mkArray:", 3)
                let r = rt.formAnswer("fput:at:value:", [a, ix, Oop(smallInteger: 9)])
                out.append("\(r) [\((0..<3).map { rt.image.om.load(a, $0).raw })]")
            }
            let ro = rt.made("mkArray:", 3)
            rt.image.om.setReadOnly(ro, true)
            out.append("\(rt.formAnswer("fput:at:value:", [ro, Oop(smallInteger: 2), Oop(smallInteger: 9)])) [\((0..<3).map { rt.image.om.load(ro, $0).raw })]")
            let cell = newCell(rt)
            out.append("\(rt.formAnswer("fput:at:value:", [cell, Oop(smallInteger: 1), Oop(smallInteger: 9)]))")
            let b = rt.made("mkBytes:", 4)
            out.append("\(rt.formAnswer("fput:at:value:", [b, Oop(smallInteger: 2), Oop(smallInteger: 200)])) \(rt.image.om.loadByte(b, 1))")
            return out
        }
        let before = run()
        rt.compileForms("fput:at:value:")
        let after = run()
        rt.vm.shutdown()
        let line = "special-forms atput interpreted=\(before) compiled=\(after) \(rt.formsLine)"
        print(line)
        #expect(before == after, "\(line)")
        // Inline: the indexes 1 and 3 into the writable Arrays.
        #expect(rt.vm.nativeSpecialWords.atPut == 2, "\(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// The broken variant with no read-only check: the store into a
    /// read-only Array is made (the interpreter refuses it).
    @Test func withoutTheReadOnlyCheckAReadOnlyArrayIsWritten() throws {
        let rt = try formsRuntime(flags: nativeLowerBrokenFormNoReadOnly)
        rt.compileForms("fput:at:value:")
        let ro = rt.made("mkArray:", 3)
        rt.image.om.setReadOnly(ro, true)
        let r = rt.formAnswer("fput:at:value:", [ro, Oop(smallInteger: 2), Oop(smallInteger: 9)])
        rt.vm.shutdown()
        let line = "special-forms broken=noreadonly answer=\(r) slot=\(rt.image.om.load(ro, 1).raw) \(rt.formsLine)"
        print(line)
        #expect(rt.image.om.load(ro, 1) == Oop(smallInteger: 9), "the read-only Array was not written: \(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// The store's young barrier: a young value into an old Array leaves
    /// the form (k_special), the VM stores again and remembers the Array; a
    /// young collection then keeps the value.
    @Test func aYoungValueIntoAnOldArrayLeavesAndIsRemembered() throws {
        let rt = try formsRuntime()
        rt.compileForms("fput:at:value:")
        let a = rt.made("mkArray:", 3)
        rt.vm.collect()
        let young = newCell(rt, x: Oop(smallInteger: 42))
        let r = rt.formAnswer("fput:at:value:", [a, Oop(smallInteger: 2), young])
        rt.vm.collect()
        rt.vm.shutdown()
        let kept = rt.image.om.load(a, 1)
        let line = "special-forms remember answer=\(r) slotIsValue=\(kept == young) valueX=\(rt.image.om.load(kept, 0)) \(rt.formsLine)"
        print(line)
        #expect(kept == young && rt.image.om.load(kept, 0) == Oop(smallInteger: 42), "\(line)")
        #expect(rt.vm.nativeSpecialWords.atPut == 0 && rt.vm.nativeSlowSpecialCalls(15) == 1, "\(line)")
        rt.stop(shutdown: false)
    }

    /// The marking barrier on (a cycle started and held, no marker thread):
    /// the form's barrier-word test leaves before any store, the VM stores
    /// through its barriers.
    @Test func aStoreWhileMarkingLeavesBeforeItStores() throws {
        let rt = try formsRuntime { c in
            c.marking.enabled = true
            c.marking.markerThread = false
        }
        rt.compileForms("fput:at:value:")
        let a = rt.made("mkArray:", 3)
        rt.vm.startCycle()
        let r = rt.formAnswer("fput:at:value:", [a, Oop(smallInteger: 3), Oop(smallInteger: 6)])
        rt.vm.finalMark()
        rt.vm.sweep()
        rt.vm.shutdown()
        let line = "special-forms barriers answer=\(r) slot=\(rt.image.om.load(a, 2).raw) \(rt.formsLine)"
        print(line)
        #expect(rt.image.om.load(a, 2) == Oop(smallInteger: 6), "\(line)")
        #expect(rt.vm.nativeSpecialWords.atPut == 0 && rt.vm.nativeSlowSpecialCalls(15) == 1, "\(line)")
        rt.stop(shutdown: false)
    }

    /// Interface version 6: a module made for version 5 (no `W_NFORM_*`,
    /// no `W_NSPECIAL_SENDS`, the worker's last field one struct shorter)
    /// is refused whole at the bind, and the program runs interpreted.
    @Test func aModuleOfInterfaceVersion5IsRefused() throws {
        #expect(nativeFormatVersion == 9)  // 7 since inlined sends, part 3, step 2; 8 since its step 3, 9 since part 4
        let module = try moduleLowered(from: hotSrc, editingFacts: editingConstant("FORMAT_VERSION") { _ in 5 })
        let rt = try Runtime(hotSrc, background: 1, native: false, module: module)
        let r = try #require(rt.vm.nativeReport)
        print("special-forms version5: refused=\(r.refused ?? "-") bound=\(r.bound)")
        #expect(r.refused?.contains("interface version 5") == true && r.bound == 0, "\(r)")
        let p = rt.spawn("callLoop:", [Oop(smallInteger: 100)])
        #expect(rt.waitAllTerminated())
        #expect(rt.result(p) == leafSum(100))
        rt.stop()
    }

    /// The defaults the rules decided: the forms on (part 2's run3 on
    /// b9b14a4), the special sends and inlining on (part 2b's reading on
    /// 7d11f80).
    @Test func theDefaultsAreTheRules() {
        #expect(NativeJitConfig.specialFormsByDefault == true)
        #expect(NativeJitConfig.specialSendsByDefault == true)
        #expect(NativeJitConfig.inlineByDefault == true)
    }

    /// The flags' values are the lowering's (`LOWER_SPECIAL_FORMS` and the
    /// broken variants, lower/src/lib.rs, whose own test names them too).
    @Test func theFlagsAreTheLowerings() {
        #expect(nativeLowerSpecialForms == 1 << 23 && nativeLowerSpecialSends == 1 << 24)
        #expect([nativeLowerBrokenFormNoBounds, nativeLowerBrokenFormNoReadOnly, nativeLowerBrokenFormNoCheck,
                 nativeLowerBrokenFormTruncDiv, nativeLowerBrokenSendWrongSelector, nativeLowerBrokenSendWrongArgc,
                 nativeLowerBrokenSendNumber] == (25...31).map { UInt64(1) << UInt64($0) })
    }

    /// The broken variant with no bounds check, by hand
    /// (`KAJO_SPECIAL_FORMS_BROKEN=nobounds`): a store at the count plus one
    /// writes past the Array's last slot; the heap verifier at the end (or
    /// a trap) says so. Not in the suite: the write lands in whatever lies
    /// after the body.
    @Test func withoutTheBoundsCheckAStorePastTheEndByHand() throws {
        guard ProcessInfo.processInfo.environment["KAJO_SPECIAL_FORMS_BROKEN"] == "nobounds" else { return }
        let rt = try formsRuntime(flags: nativeLowerBrokenFormNoBounds)
        rt.compileForms("fput:at:value:")
        let a = rt.made("mkArray:", 3)
        let b = rt.made("mkArray:", 3)
        let r = rt.formAnswer("fput:at:value:", [a, Oop(smallInteger: 4), Oop(smallInteger: 9)])
        rt.vm.shutdown()
        print("special-forms broken=nobounds answer=\(r) next=\((0..<3).map { rt.image.om.load(b, $0).raw }) \(rt.formsLine)")
        rt.stop()
    }

    /// With the forms off the same methods compile with no form, answer the
    /// same, and every case calls the VM.
    @Test func withTheFormsOffEveryCaseCallsTheVM() throws {
        let rt = try formsRuntime(forms: false)
        rt.compileForms("fsize:")
        rt.compileForms("fdiv:by:")
        let s = rt.formAnswer("fsize:", [rt.made("mkArray:", 3)])
        let d = rt.formAnswer("fdiv:by:", [Oop(smallInteger: -7), Oop(smallInteger: 2)])
        rt.vm.shutdown()
        let line = "special-forms off size=\(s) div=\(d) \(rt.formsLine)"
        print(line)
        #expect(s == "\(Oop(smallInteger: 3).raw)" && d == "\(Oop(smallInteger: -4).raw)", "\(line)")
        let w = rt.vm.nativeSpecialWords
        #expect(w.size == 0 && w.divMod == 0 && rt.vm.nativeSlowSpecialCalls(16) == 1 && rt.vm.nativeSlowSpecialCalls(10) == 1, "\(line)")
        rt.stop(shutdown: false)
    }
}
