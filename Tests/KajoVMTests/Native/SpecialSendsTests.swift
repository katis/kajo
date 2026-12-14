import Foundation
import Testing
@testable import KajoVM

// Inlined sends, part 2, step 2 (docs/modules/inlined-sends.md, "Part 2:
// special sends"): where a special send's inline path does not apply and
// the receiver is of a class the VM's fast path does not take for the
// selector, the compile thread's code makes the send itself (the plain
// send's probe with the special selector) and, with inlining, runs an
// eligible guessed callee's body there. Each test runs its cases
// interpreted first (nothing compiled), then compiled, and compares; the
// worker's count of special sends made natively and the VM's tally of
// VT_SPECIAL calls say which path each case took.

let sendsSrc = """

method Object = temps=0
  push_self
  push_temp 0
  identical
  return_top
end
method Object value temps=0
  push_self
  return_top
end
class SOC Object 2
method SOC size temps=0
  push_ivar 1
  return_top
end
method SOC at: temps=0
  push_ivar 0
  push_temp 0
  at
  return_top
end
method SOC at:put: temps=0
  push_ivar 0
  push_temp 0
  push_temp 1
  at_put
  return_top
end
class SEq Object 1
method SEq = temps=0
  push_int 77
  return_top
end
method UndefinedObject seq:with: temps=0
  push_temp 0
  push_temp 1
  eq
  return_top
end
method UndefinedObject ssize: temps=0
  push_temp 0
  size
  return_top
end
method UndefinedObject sat:at: temps=0
  push_temp 0
  push_temp 1
  at
  return_top
end
method UndefinedObject sput:at:value: temps=0
  push_temp 0
  push_temp 1
  push_temp 2
  at_put
  return_top
end
method UndefinedObject svalue: temps=0
  push_temp 0
  value
  return_top
end
method UndefinedObject svalue:with: temps=0
  push_temp 0
  push_temp 1
  value1
  return_top
end
method UndefinedObject splus:to: temps=0
  push_temp 0
  push_temp 1
  add
  return_top
end
method UndefinedObject mkSOC temps=0
  push_lit @SOC
  send basicNew 0
  return_top
end
method UndefinedObject mkSEq temps=0
  push_lit @SEq
  send basicNew 0
  return_top
end
method UndefinedObject symFoo temps=0
  push_lit #foo
  return_top
end
method UndefinedObject symBar temps=0
  push_lit #bar
  return_top
end
method UndefinedObject strAbc temps=0
  push_lit 'abc'
  return_top
end
method UndefinedObject seqLoop:with:times: temps=1
  push_int 0
  store_temp 3
again:
  push_temp 3
  push_temp 2
  lt
  jump_if_false done
  push_temp 0
  push_temp 1
  eq
  pop
  push_temp 3
  push_int 1
  add
  store_temp 3
  jump again
done:
  push_temp 0
  push_temp 1
  eq
  return_top
end
"""

/// A runtime over `inlineSrc`, `formsSrc` and `sendsSrc` with the special
/// sends on (or off), inlining as asked and `flags` (the broken variants),
/// the compile thread driven by the test. The forms off (their default is
/// on since the rule's reading): these tests count the sends alone.
func sendsRuntime(sends: Bool = true, inline: Bool = false, flags: UInt64 = 0) throws -> Runtime {
    try hotRuntime(retireSrc + inlineSrc + formsSrc + sendsSrc, ticks: 1 << 30, calls: 65535, thread: false, inline: inline,
                   inlineFlags: flags, specialForms: false, specialSends: sends)
}

extension Runtime {
    /// The Object made by `sel` (no argument), kept by its Process.
    func made0(_ sel: String) -> Oop {
        let p = spawn(sel)
        waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "specialSends.make")
        return vm.result(of: p)
    }
    /// An answer as text, as `formAnswer`, but an object answer by its
    /// class only (the identity of a made object differs between runs).
    func sendAnswer(_ sel: String, _ args: [Oop]) -> String {
        let a = formAnswer(sel, args)
        return a.hasPrefix("object ") ? String(a.prefix { $0 != " " }) + " " + a.split(separator: " ")[1] : a
    }
    var sendsLine: String {
        "slowEq=\(vm.nativeSlowSpecialCalls(7)) slowSize=\(vm.nativeSlowSpecialCalls(16)) slowValue=\(vm.nativeSlowSpecialCalls(18)) \(formsLine) \(inlineLine)"
    }
}

@Suite(.serialized)
struct SpecialSendsTests {
    /// The cases: `=` on Symbols, Characters, Strings, an object of a class
    /// that defines `=` and a SmallInteger with a Symbol; `size`, `at:` and
    /// `at:put:` on a collection that is no Array and on nil; `value` on an
    /// object and on a SmallInteger; `value:` on what does not understand
    /// it; `+` on an object and on maxVal. The receivers that are no
    /// number, no Array and no BlockClosure are sent natively (14), the
    /// others left to the VM.
    func cases(_ rt: Runtime) -> [(String, [Oop])] {
        let foo = rt.made0("symFoo"), bar = rt.made0("symBar"), abc = rt.made0("strAbc"), abc2 = rt.made0("strAbc")
        let soc = rt.made0("mkSOC"), arr = rt.made("mkArray:", 3), seq = rt.made0("mkSEq"), cell = newCell(rt)
        rt.image.om.store(soc, 0, arr)
        rt.image.om.store(soc, 1, Oop(smallInteger: 3))
        let a = Oop(character: 97), b = Oop(character: 98), nilv = rt.image.nilObject
        return [("seq:with:", [foo, foo]), ("seq:with:", [foo, bar]), ("seq:with:", [a, a]), ("seq:with:", [a, b]),
                ("seq:with:", [abc, abc2]), ("seq:with:", [seq, foo]), ("seq:with:", [Oop(smallInteger: 3), foo]),
                ("ssize:", [soc]), ("ssize:", [arr]), ("ssize:", [nilv]),
                ("sat:at:", [soc, Oop(smallInteger: 2)]), ("sput:at:value:", [soc, Oop(smallInteger: 3), Oop(smallInteger: 5)]),
                ("svalue:", [cell]), ("svalue:", [Oop(smallInteger: 4)]), ("svalue:with:", [soc, Oop(smallInteger: 1)]),
                ("splus:to:", [soc, Oop(smallInteger: 1)]), ("splus:to:", [Oop(smallInteger: smallMax), Oop(smallInteger: 1)])]
    }

    @Test func aSpecialSendOnAReceiverTheVMDoesNotTakeIsMadeNatively() throws {
        let rt = try sendsRuntime()
        let cs = cases(rt)
        let before = cs.map { rt.sendAnswer($0.0, $0.1) }
        let sels = Set(cs.map(\.0))
        for s in sels.sorted() { rt.compileForms(s) }
        let after = cs.map { rt.sendAnswer($0.0, $0.1) }
        rt.vm.shutdown()
        var wrong: [String] = []
        for (i, c) in cs.enumerated() where before[i] != after[i] { wrong.append("\(c.0) case \(i) interpreted=\(before[i]) compiled=\(after[i])") }
        let line = "special-sends cases=\(cs.count) wrong=\(wrong.count) \(rt.sendsLine)"
        print(line)
        for w in wrong { print("special-sends wrong: \(w)") }
        print("special-sends answers=\(after)")
        #expect(wrong.isEmpty, "\(line)")
        #expect(rt.vm.nativeSpecialWords.sends == 14, "\(line)")
        // Left to the VM: `=` on 3, `size` on the Array, `+` on maxVal.
        #expect(rt.vm.nativeSlowSpecialCalls(7) == 1 && rt.vm.nativeSlowSpecialCalls(16) == 1 && rt.vm.nativeSlowSpecialCalls(0) == 1, "\(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// With the special sends off every case calls the VM and none is sent
    /// natively; the answers are the same.
    @Test func withTheSendsOffEveryCaseCallsTheVM() throws {
        let rt = try sendsRuntime(sends: false)
        let cs = cases(rt)
        let before = cs.map { rt.sendAnswer($0.0, $0.1) }
        for s in Set(cs.map(\.0)).sorted() { rt.compileForms(s) }
        let after = cs.map { rt.sendAnswer($0.0, $0.1) }
        rt.vm.shutdown()
        let line = "special-sends off \(rt.sendsLine)"
        print(line)
        #expect(before == after && rt.vm.nativeSpecialWords.sends == 0, "\(line)")
        #expect(rt.vm.nativeSlowSpecialCalls(7) == 7, "\(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// The broken variant that sends the next special selector: `=` sent as
    /// `==`, which nothing in the image defines as a method: the answer is
    /// an error where the interpreter answers true.
    @Test func theWrongSelectorAnswersWrong() throws {
        let rt = try sendsRuntime(flags: nativeLowerBrokenSendWrongSelector)
        let foo = rt.made0("symFoo")
        let before = rt.sendAnswer("seq:with:", [foo, foo])
        rt.compileForms("seq:with:")
        let after = rt.sendAnswer("seq:with:", [foo, foo])
        rt.vm.shutdown()
        let line = "special-sends broken=wrongselector interpreted=\(before) compiled=\(after) \(rt.sendsLine)"
        print(line)
        #expect(before != after, "the wrong selector answered right: \(line)")
        rt.stop(verifyHeap: false, shutdown: false)
    }

    /// The broken variant that sends a SmallInteger receiver instead of
    /// leaving it to the VM: `maxVal + 1` (the inline form overflows) is
    /// sent natively, where the unbroken code leaves it to the VM.
    @Test func aNumberReceiverIsLeftToTheVM() throws {
        for broken in [false, true] {
            let rt = try sendsRuntime(flags: broken ? nativeLowerBrokenSendNumber : 0)
            rt.compileForms("splus:to:")
            let a = rt.sendAnswer("splus:to:", [Oop(smallInteger: smallMax), Oop(smallInteger: 1)])
            rt.vm.shutdown()
            let line = "special-sends number broken=\(broken) answer=\(a) \(rt.sendsLine)"
            print(line)
            #expect(rt.vm.nativeSpecialWords.sends == (broken ? 1 : 0), "\(line)")
            rt.stop(verifyHeap: false, shutdown: false)
        }
    }

    /// With inlining: `Object>>=` guessed for `seqLoop:with:times:`'s `=` is
    /// inlined at the special site (on Symbols); the loop answers right and
    /// the inlined sends ran. An override installed after (`Symbol`'s own
    /// `=` replacing `Object>>=`'s callee: the callee replaced) takes the
    /// plain way, and the replaced callee's death unbinds the caller.
    @Test func aSpecialSiteRunsAGuessedCalleeInlineAndItsReplacementUnbindsIt() throws {
        let rt = try sendsRuntime(inline: true)
        let loop = rt.method("seqLoop:with:times:")
        let foo = rt.made0("symFoo")
        let eq = try #require(rt.image.symbol("=").flatMap { rt.image.lookup(classIndexOf(rt.image.om, foo.raw), $0) })
        #expect(rt.vm.jitAskForTest(loop, guesses: [eq]))
        rt.compileAll()
        #expect(rt.vm.isNativeBound(loop))
        let p1 = rt.spawn("seqLoop:with:times:", [foo, foo, Oop(smallInteger: 1000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "specialSends.inline.first")
        let first = rt.vm.nativeInlined
        #expect(rt.vm.replaceMethods([eq]).count == 1)
        let p2 = rt.spawn("seqLoop:with:times:", [foo, foo, Oop(smallInteger: 1000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "specialSends.inline.second")
        let second = rt.vm.nativeInlined
        rt.vm.collect()
        let unbound = !rt.vm.isNativeBound(loop)
        rt.vm.shutdown()
        let line = "special-sends inline answers=\(rt.vm.result(of: p1) == rt.image.trueObject),\(rt.vm.result(of: p2) == rt.image.trueObject) ranFirst=\(first.ran) plainAfter=\(second.plain - first.plain) unbound=\(unbound) depUnboundDeath=\(rt.counter(.nativeDepUnboundDeath)) \(rt.sendsLine)"
        print(line)
        #expect(rt.vm.result(of: p1) == rt.image.trueObject && rt.vm.result(of: p2) == rt.image.trueObject, "\(line)")
        #expect(first.ran >= 990, "the special site did not run its callee inline: \(line)")
        #expect(second.plain - first.plain >= 990, "the replaced callee's sends did not take the plain way: \(line)")
        #expect(unbound && rt.counter(.nativeDepUnboundDeath) == 1 && rt.nativeVerifierFailures == 0, "\(line)")
        rt.stop(shutdown: false)
    }

    /// The broken variant with one argument fewer, by hand
    /// (`KAJO_SPECIAL_SENDS_BROKEN=argc`): `=` sent with no argument reads
    /// its receiver from the argument's slot and activates a method of one
    /// argument with none; what it answers or traps is recorded.
    @Test func theWrongArgumentCountByHand() throws {
        guard ProcessInfo.processInfo.environment["KAJO_SPECIAL_SENDS_BROKEN"] == "argc" else { return }
        let rt = try sendsRuntime(flags: nativeLowerBrokenSendWrongArgc)
        let seq = rt.made0("mkSEq"), foo = rt.made0("symFoo")
        let before = rt.sendAnswer("seq:with:", [seq, foo])
        rt.compileForms("seq:with:")
        let after = rt.sendAnswer("seq:with:", [seq, foo])
        rt.vm.shutdown()
        print("special-sends broken=argc interpreted=\(before) compiled=\(after) \(rt.sendsLine)")
        rt.stop(verifyHeap: false, shutdown: false)
    }
}
