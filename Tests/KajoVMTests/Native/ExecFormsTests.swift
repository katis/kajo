import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// Inlined sends, part 3, step 3 (docs/modules/inlined-sends.md, "Step 3: the
// class table's writers"): under `LOWER_EXEC_FORMS` compiled code answers
// `class_of` itself (the class index as the send's probe takes it, then the
// class table's entry, its storage's address loaded again at every use),
// and the pc after `push_closure` and `push_new_array` is a hot pc, so that
// after the VM ran the instruction the method goes on in a hot function and
// not through the cold one's table.

let execFormsSrc = primFormsSrc + """

method UndefinedObject cClass: temps=0
  push_temp 0
  class_of
  return_top
end
method UndefinedObject mkCls temps=0
  push_lit @Array
  return_top
end
method UndefinedObject mkMeta temps=0
  push_lit @Array
  class_of
  return_top
end
method UndefinedObject closures: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
again:
  push_temp 2
  push_temp 0
  lt
  jump_if_false done
  push_closure blk 0
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump again
done:
  push_temp 1
  return_top
block blk args=0 copied=0 temps=0
  push_nil
  block_return
end
"""

/// A runtime over the exec forms' source with the exec forms on (or off),
/// the compile thread driven by the test, the special sends and inlining
/// off, and part 4's allocation forms off (its default is on since part 4's
/// rule; these tests count the closures VT_EXEC makes).
func execFormsRuntime(forms: Bool = true) throws -> Runtime {
    try hotRuntime(retireSrc + formsSrc + execFormsSrc, ticks: 1 << 30, calls: 65535, thread: false, inline: false,
                   specialSends: false, execForms: forms, allocForms: false)
}

@Suite(.serialized)
struct ExecFormsTests {
    /// `class_of` on every kind of receiver: a SmallInteger, a SmallFloat, a
    /// Character, nil, true, a String, an Array, a class and a metaclass.
    /// Compiled answers equal the interpreter's, the form answered each,
    /// and VT_EXEC ran no `class_of`.
    @Test func classOfAnswersEveryKindOfReceiverAsTheInterpreter() throws {
        let rt = try execFormsRuntime()
        let receivers: [Oop] = [Oop(smallInteger: 5), Oop(smallFloat: 2.5)!, Oop(character: 97), rt.image.nilObject, rt.image.trueObject,
                                rt.formAnswerObject("mkStr", []), rt.made("mkArray:", 3), rt.formAnswerObject("mkCls", []),
                                rt.formAnswerObject("mkMeta", [])]
        let before = receivers.map { rt.formAnswer("cClass:", [$0]) }
        rt.compileForms("cClass:")
        let after = receivers.map { rt.formAnswer("cClass:", [$0]) }
        rt.vm.shutdown()
        let w = rt.vm.nativePart3Words
        let line = "exec-forms classOf cases=\(receivers.count) same=\(before == after) formClassOf=\(w.classOf) "
            + "vtExecClassOf=\(rt.vm.nativeSlowExecCalls(Int(Opcode.classOf.rawValue))) \(rt.jitLine)"
        print(line)
        #expect(before == after, "\(before) \(after)")
        #expect(w.classOf == UInt64(receivers.count), "\(line)")
        #expect(rt.vm.nativeSlowExecCalls(Int(Opcode.classOf.rawValue)) == 0, "\(line)")
        rt.stop()
    }

    /// The class table grows between two reads (a thousand classes
    /// registered in a stop, as the define primitive registers one, so the
    /// table's storage is reallocated): the second read follows the storage
    /// and answers as the first.
    @Test func classOfReadsTheTableAfterItGrewInAStop() throws {
        let rt = try execFormsRuntime()
        let a = rt.made("mkArray:", 3)
        rt.compileForms("cClass:")
        let first = rt.formAnswer("cClass:", [a])
        let grown = rt.vm.inspect { om -> (Int, Int) in
            let n0 = om.classCount
            for _ in 0..<1000 { om.registerClass(.none) }
            return (n0, om.classCount)
        }
        let second = rt.formAnswer("cClass:", [a])
        rt.vm.inspect { om in om.unregisterLastClasses(1000) }
        rt.vm.shutdown()
        let line = "exec-forms classOf grown \(grown.0)->\(grown.1) first=\(first) second=\(second) formClassOf=\(rt.vm.nativePart3Words.classOf)"
        print(line)
        // The class of an Array is Array, an instance of its metaclass.
        #expect(first == second && first.hasPrefix("object class=\(WellKnown.metaclass(of: WellKnown.array)) "), "\(line)")
        #expect(rt.vm.nativePart3Words.classOf == 2, "\(line)")
        rt.stop()
    }

    /// A loop that makes a closure an iteration: with the exec forms the
    /// pc after `push_closure` is a hot pc, and the loop's code after the VM
    /// made the closure is a hot function of its own (the lowering's unit
    /// test reads its continuation; here the answers and the counts):
    /// VT_EXEC ran every `push_closure`, the answer is the interpreter's,
    /// and the method's code grew by one hot function.
    @Test func aClosureLoopGoesOnInAHotFunctionAfterTheVMMadeTheClosure() throws {
        var lines: [String] = []
        var answers: [String] = []
        for on in [false, true] {
            let rt = try execFormsRuntime(forms: on)
            rt.compileForms("closures:")
            answers.append(rt.formAnswer("closures:", [Oop(smallInteger: 1000)]))
            rt.vm.shutdown()
            lines.append("exec-forms closures on=\(on) answer=\(answers.last!) vtExecPushClosure=\(rt.vm.nativeSlowExecCalls(Int(Opcode.pushClosure.rawValue))) \(rt.jitLine)")
            rt.stop()
        }
        for l in lines { print(l) }
        #expect(answers == ["\(Oop(smallInteger: 1000).raw)", "\(Oop(smallInteger: 1000).raw)"], "\(lines)")
        #expect(lines.allSatisfy { $0.contains("vtExecPushClosure=1000 ") }, "\(lines)")
    }

    @Test func aModuleOfInterfaceVersion7IsRefused() throws {
        #expect(nativeFormatVersion == 9)
        let module = try moduleLowered(from: hotSrc, editingFacts: editingConstant("FORMAT_VERSION") { _ in 7 })
        let rt = try Runtime(hotSrc, background: 1, native: false, module: module)
        let r = try #require(rt.vm.nativeReport)
        print("exec-forms version7: refused=\(r.refused ?? "-") bound=\(r.bound)")
        #expect(r.refused?.contains("interface version 7") == true && r.bound == 0, "\(r)")
        rt.stop()
    }

    @Test func theLayoutHashCoversTheClassTablesWay() throws {
        let c = NativeLayout.constants
        for name in ["W_OM_SHARED", "SHARED_GC", "GC_CLASS_TABLE"] {
            let i = try #require(c.firstIndex { $0.name == name }, "\(name)")
            var moved = c
            moved[i].value += 8
            #expect(NativeLayout.hash(of: moved) != NativeLayout.hash, "\(name)")
        }
    }

    @Test func theDefaultAndTheFlag() {
        #expect(NativeJitConfig.execFormsByDefault == true)
        #expect(nativeLowerExecForms == 1 << 34)
    }
}
