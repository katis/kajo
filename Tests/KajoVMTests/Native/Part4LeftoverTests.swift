import Foundation
import Testing
import KajoAOT
@testable import KajoVM

// Inlined sends, part 4, step 0 (docs/modules/inlined-sends.md, "Part 4:
// allocation in compiled code"): two of part 3's forms held in states its
// tests did not reach. Both test part 3's code, which this part does not
// change: they pass on the starting commit, and neither has a broken
// variant (said in the doc).

let reuseSrc = """

class ReuseProbe Object 0
class ReuseOther Object 0
method UndefinedObject mkProbe temps=0
  push_lit @ReuseProbe
  send basicNew 0
  return_top
end
method UndefinedObject mkOther temps=0
  push_lit @ReuseOther
  return_top
end
method UndefinedObject cClass2: temps=0
  push_temp 0
  class_of
  return_top
end
"""

@Suite(.serialized)
struct Part4LeftoverTests {
    /// Item 2: `class_of` across a class removed and its index taken again
    /// by another class. In a stop, as `removeClass` leaves a hole and the
    /// define primitive takes the hole again (LiveClasses.swift), the
    /// probe's index is made a hole and then given another class's object
    /// and format; an object that still carries the index is then asked its
    /// class by compiled code (`cClass:`) and by interpreted code
    /// (`cClass2:`, never compiled). Both answer the new class: the form
    /// reads the table's entry at every use.
    @Test func classOfFollowsAnIndexTakenAgainByAnotherClass() throws {
        let rt = try hotRuntime(retireSrc + formsSrc + execFormsSrc + reuseSrc, ticks: 1 << 30, calls: 65535, thread: false,
                                inline: false, specialSends: false, execForms: true)
        let p = rt.formAnswerObject("mkProbe", [])
        let other = rt.formAnswerObject("mkOther", [])
        rt.compileForms("cClass:")
        let before = rt.formAnswer("cClass:", [p])
        let ci = rt.image.om.classIndex(of: p)
        let saved = rt.vm.inspect { om -> (Oop, ClassFormat) in
            let was = (om.classOop(ci), om.classFormat(ci))
            let oi = UInt64(om.load(other, ClassLayout.classIndex).smallIntegerValue)
            om.makeClassHole(ci)
            om.setClassOop(ci, other)
            om.setClassFormat(ci, om.classFormat(oi))
            return was
        }
        let compiled = rt.formAnswer("cClass:", [p])
        let interpreted = rt.formAnswer("cClass2:", [p])
        rt.vm.inspect { om in
            om.makeClassHole(ci)
            om.setClassOop(ci, saved.0)
            om.setClassFormat(ci, saved.1)
        }
        let restored = rt.formAnswer("cClass:", [p])
        rt.vm.shutdown()
        let words = rt.vm.nativePart3Words
        let line = "part4 classOf reused index=\(ci) before=\(before) compiled=\(compiled) interpreted=\(interpreted) restored=\(restored) "
            + "formClassOf=\(words.classOf) bound2=\(rt.vm.isNativeBound(rt.method("cClass2:")))"
        print(line)
        #expect(before != compiled, "\(line)")
        #expect(compiled == interpreted && restored == before, "\(line)")
        #expect(words.classOf == 3 && !rt.vm.isNativeBound(rt.method("cClass2:")), "\(line)")
        rt.stop()
    }

    /// Item 3: a byte object held RELOCATING under the primitive forms, as
    /// part 3 held an Array (`slotAtDuringRelocating`): a ByteArray promoted
    /// into the sparse cycle's blocks, begun and copied by the relocation
    /// steps and not yet switched, read by `byteAt:` and `byteSize` through
    /// their forms. The forms read through the state word they load (the old
    /// body until the switch) and answer what the bytes are.
    @Test func byteAtAndByteSizeThroughTheFormsOnARelocatingByteArray() throws {
        let rt = try hotRuntime(relocSrc + formsSrc + primFormsSrc, ticks: 1 << 30, calls: 65535, thread: false, start: false, inline: false,
                                specialSends: false, primForms: true) { c in
            c.nursery.bytes = 1 << 20
            c.nursery.age = 1
            c.marking.markerThread = false
            c.relocation.testSwitches.manualRelocation = true
        }
        func run(_ sel: String, _ args: [Oop]) -> Oop {
            let p = rt.spawn(sel, args)
            while rt.vm.liveProcessCount > 0 { _ = rt.vm.runOneSlice(worker: 1) }
            let r = rt.vm.result(of: p)
            return r
        }
        let b = run("mkBytes:", [Oop(smallInteger: 8)])
        #expect(rt.image.om.classIndex(of: b) == WellKnown.byteArray)
        let expected: [Int64] = [3, 1, 4, 1, 5, 9, 2, 6]
        for (i, v) in expected.enumerated() { rt.image.om.storeByte(b, i, UInt8(v)) }
        for m in ["cByteAt:at:", "pByteAt:", "cByteSize:", "pByteSize"] { #expect(rt.vm.jitAskForTest(rt.method(m))) }
        rt.compileAll()
        rt.sparseCycle()
        #expect(!rt.image.om.header(b).isYoung)
        guard let step = rt.vm.stepBegin(b) else {
            Issue.record("the CAS failed")
            rt.stop()
            return
        }
        rt.vm.stepCopy(step)
        let relocating = rt.image.om.stateWord(b.raw) & EntryState.relocatingBit != 0
        var answers: [Int64] = []
        for i in 1...expected.count { answers.append(run("cByteAt:at:", [b, Oop(smallInteger: Int64(i))]).smallIntegerValue) }
        let size = run("cByteSize:", [b]).smallIntegerValue
        rt.vm.stepSwitch(step)
        let w = rt.vm.nativePart3Words
        let line = "part4 reloc bytes relocating=\(relocating) answers=\(answers) size=\(size) formByteAt=\(w.byteAt) formByteSize=\(w.byteSize) "
            + "helper132=\(rt.vm.nativeSlowPrimCalls(132)) helper133=\(rt.vm.nativeSlowPrimCalls(133))"
        print(line)
        #expect(relocating, "\(line)")
        #expect(answers == expected && size == 8, "\(line)")
        #expect(w.byteAt == UInt64(expected.count) && w.byteSize == 1, "\(line)")
        rt.stop()
    }
}
