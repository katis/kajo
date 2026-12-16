import Foundation
import Testing
import KajoAOT
@testable import KajoVM

// Calling C, part 1, part 0 b (docs/modules/ffi-call.md; decision 120's
// leftover 4): `primBasicNew`'s refusals through the compiled form of
// `basicNew:` and `basicNew`, one by one. For each case the form answers
// nothing itself (its counter does not move), the VM's primitive is called
// once through the helper, and the answer is the interpreter's: nil from the
// fallback for a refusal, an object for a byte class (the VM's answer: the
// form does not make byte objects, and that is no refusal of the VM's).

@Suite(.serialized)
struct AllocRefusalsTests {
    struct Row { let name: String; let cls: Oop; let size: Int64?; let refused: Bool }

    /// The rows: a byte class, a sealed class, a negative size, a size past
    /// the count field, and a size other than 0 for a fixed class.
    func rows(_ rt: Runtime) throws -> [Row] {
        let om = rt.image.om
        var fixed: UInt64? = nil, sealed: UInt64? = nil
        for ci in 1..<UInt64(om.classCount) where om.classOop(ci).isObject {
            if ci == WellKnown.smallInteger || ci == WellKnown.smallFloat || ci == WellKnown.character { continue }
            if sealed == nil && om.isSealed(ci) { sealed = ci }
            if fixed == nil && !om.isSealed(ci) && om.classFormat(ci).kind == .fixed { fixed = ci }
        }
        let f = try #require(fixed, "a fixed class"), s = try #require(sealed, "a sealed class")
        let arr = om.classOop(WellKnown.array)
        return [
            Row(name: "byte-class", cls: om.classOop(WellKnown.byteArray), size: 5, refused: false),
            Row(name: "sealed-class", cls: om.classOop(s), size: 0, refused: true),
            Row(name: "sealed-class-basicNew", cls: om.classOop(s), size: nil, refused: true),
            Row(name: "negative-size", cls: arr, size: -1, refused: true),
            Row(name: "past-the-limit", cls: arr, size: Int64(Header.maxLargeCount) + 1, refused: true),
            Row(name: "fixed-class-size-3", cls: om.classOop(f), size: 3, refused: true),
        ]
    }

    /// One round over the rows, the form compiled with `flags`: each row's
    /// line and the mismatches against the interpreter's answers.
    func round(flags: UInt64) throws -> (bad: [String], lines: [String]) {
        let interp = try allocRuntime(start: false)
        let rt = try allocRuntime(prims: true, flags: flags, start: false)
        for m in ["newOf:size:", "new0Of:", "aNew:", "aNew"] { #expect(rt.vm.jitAskForTest(rt.method(m))) }
        rt.compileAll()
        var bad: [String] = [], lines: [String] = []
        for (r, ir) in zip(try rows(rt), try rows(interp)) {
            let f0 = rt.vm.nativePart4Words.basicNewSize, n0 = rt.vm.nativePart4Words.basicNew
            let h0 = rt.vm.nativeSlowPrimCalls(3) + rt.vm.nativeSlowPrimCalls(4)
            let o: Oop, io: Oop
            if let size = r.size {
                o = rt.onWorker1("newOf:size:", [r.cls, Oop(smallInteger: size)])
                io = interp.onWorker1("newOf:size:", [ir.cls, Oop(smallInteger: size)])
            } else {
                o = rt.onWorker1("new0Of:", [r.cls])
                io = interp.onWorker1("new0Of:", [ir.cls])
            }
            let form = (rt.vm.nativePart4Words.basicNewSize - f0) + (rt.vm.nativePart4Words.basicNew - n0)
            let helper = rt.vm.nativeSlowPrimCalls(3) + rt.vm.nativeSlowPrimCalls(4) - h0
            let nilAnswer = o == rt.image.nilObject, iNil = io == interp.image.nilObject
            let line = "\(r.name): form=\(form) helper=\(helper) answer=\(nilAnswer ? "nil" : "object") interpreter=\(iNil ? "nil" : "object")"
            lines.append(line)
            if form != 0 { bad.append("\(r.name): the form answered") }
            if helper != 1 { bad.append("\(r.name): the VM was called \(helper) times") }
            if nilAnswer != iNil || nilAnswer != r.refused { bad.append("\(r.name): answer \(nilAnswer ? "nil" : "an object"), interpreter \(iNil ? "nil" : "an object")") }
        }
        print("alloc-refusals flags=\(flags) " + lines.joined(separator: "; "))
        rt.stop(verifyHeap: flags == 0)
        interp.stop()
        return (bad, lines)
    }

    @Test func eachRefusalOfBasicNewGoesThroughTheVMAndAnswersAsTheInterpreter() throws {
        let r = try round(flags: 0)
        #expect(r.bad.isEmpty, "\(r.bad) \(r.lines)")
    }

    /// The broken variant `LOWER_BROKEN_ALLOC_FIXED_ANY_SIZE`: the form takes
    /// a size other than 0 for a fixed class and answers an object where the
    /// VM refuses.
    @Test func withoutTheFixedClassTestTheFormAnswersWhereTheVMRefuses() throws {
        let r = try round(flags: nativeLowerBrokenAllocFixedAnySize)
        #expect(r.bad.contains { $0.hasPrefix("fixed-class-size-3: the form answered") }, "\(r.bad) \(r.lines)")
    }
}
