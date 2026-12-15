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
}
