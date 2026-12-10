import Foundation
import Testing
import KajoAOT
@testable import KajoVM

// The product's configuration on real code, part 2, step 1 (docs/modules/
// product-config.md): the subset rule follows special sends. Part 1 found
// that nine tenths of the product configuration's crossings in the kernel's
// tests went into the fallbacks of special sends (`Symbol>>=`,
// `OrderedCollection>>size`, `Character>>=`, `OrderedCollection>>at:`),
// which the rule never compiled because it took callees from `send`
// instructions only. With `special=<selector>` a special send of that
// selector counts as a send, and with `depth=<n>|all` callees are followed
// further.

/// A loop that sends `=` to two Symbols that are not the same (an identical
/// pair would answer on the fast path) and `size` and `at:` to a collection
/// of its own class, three special sends whose fast paths do not apply, so
/// each falls back to a send of its selector: `Symbol>>=`, `OC>>size` and
/// `OC>>at:`. `run:` answers 1000 iterations' sum.
let specialCalleesProgram = """
class OC Object 2
method Symbol = temps=0
  push_self
  push_temp 0
  identical
  return_top
end
method OC size temps=0
  push_ivar 1
  return_top
end
method OC at: temps=0
  push_ivar 0
  push_temp 0
  at
  return_top
end
method OC init: temps=1
  push_lit @Array
  push_temp 0
  send new: 1
  store_ivar 0
  push_temp 0
  store_ivar 1
  push_int 1
  store_temp 1
loop:
  push_temp 1
  push_temp 0
  le
  jump_if_false done
  push_ivar 0
  push_temp 1
  push_temp 1
  push_temp 1
  mul
  at_put
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump loop
done:
  push_self
  return_top
end
method UndefinedObject run: temps=3
  push_lit @OC
  send basicNew 0
  push_int 10
  send init: 1
  store_temp 1
  push_int 0
  store_temp 3
  push_int 1
  store_temp 2
loop:
  push_temp 2
  push_temp 0
  le
  jump_if_false done
  push_lit #foo
  push_lit #bar
  eq
  jump_if_true skip
  push_temp 3
  push_temp 1
  size
  add
  push_temp 1
  push_int 3
  at
  add
  store_temp 3
skip:
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump loop
done:
  push_temp 3
  return_top
end
"""

struct SpecialCalleesResult {
    var rule = ""
    var answer: Int64 = 0
    var bound = 0
    var unbound = 0
    var crossings: UInt64 = 0
    var entries: UInt64 = 0
    var sends: UInt64 = 0
    var line: String {
        "subset-specials: rule=\(rule) answer=\(answer) bound=\(bound) unbound=\(unbound) toInterpreterUnbound=\(crossings) "
            + "nativeEntries=\(entries) sends=\(sends)"
    }
}

/// The program under a module made with `subset` (nil: interpreted).
func specialCalleesRun(_ subset: AOTSubset?, interpreted: Bool = false) throws -> SpecialCalleesResult {
    var r = SpecialCalleesResult()
    var module: NativeModule? = nil
    if !interpreted {
        var o = NativeTest.options
        o.subset = subset
        module = try moduleLowered(from: specialCalleesProgram, options: o)
        r.rule = subset?.spelling ?? "--no-subset"
    } else {
        r.rule = "interpreted"
    }
    let rt = try Runtime(specialCalleesProgram, background: 1, native: false, module: module)
    let p = rt.spawn("run:", [Oop(smallInteger: 1000)])
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "subsetSpecials.end")
    r.answer = rt.result(p)
    if let rep = rt.vm.nativeReport {
        r.bound = rep.bound
        r.unbound = rep.unboundNoMatch
    }
    r.crossings = rt.vm.nativeCounters.toInterpreterUnbound
    r.entries = rt.vm.nativeCounters.entries
    r.sends = rt.vm.interpreterCounters.sends
    rt.stop()
    return r
}

/// The rule before part 2 (callees through `send` only) and the default
/// candidate's (`=`, `size` and `at:` count as sent).
let oldCalleesRule = AOTSubset(callees: true)
let specialCalleesRule = AOTSubset(callees: true, specials: ["=", "size", "at:"])

@Suite(.serialized)
struct SubsetSpecialsTests {
    /// Under the rule that follows `=`, `size` and `at:`, the loop's three
    /// fallbacks are compiled and the run does not cross; under the rule
    /// before, it crosses at least once an iteration. Both answer the
    /// interpreter's answer with its send count. (The rule before crosses
    /// 2000 times in 1000 iterations, not 3000: a hand-over in one fallback
    /// can carry the frame past the next before native code takes it back.)
    @Test
    func aLoopsSpecialSendFallbacksAreCompiledWhenTheRuleFollowsThem() throws {
        let i = try specialCalleesRun(nil, interpreted: true)
        let old = try specialCalleesRun(oldCalleesRule)
        print(i.line)
        print(old.line)
        #expect(old.answer == i.answer && old.sends == i.sends, "\(old.line) against \(i.line)")
        #expect(old.crossings >= 1000, "the rule before part 2 does not cross here: \(old.line)")
        try check(specialCalleesRun(specialCalleesRule), interpreted: i, old: old)
    }

    /// The broken variant, by hand (`KAJO_SUBSET_SPECIALS_BROKEN=1`): the
    /// rule before part 2 under the same checks, which fail on the
    /// crossings.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SUBSET_SPECIALS_BROKEN"] != nil))
    func theOldRuleFailsTheChecksByHand() throws {
        let i = try specialCalleesRun(nil, interpreted: true)
        let old = try specialCalleesRun(oldCalleesRule)
        try check(specialCalleesRun(oldCalleesRule), interpreted: i, old: old)
    }

    /// The closure with every special selector compiles every method of
    /// this program but `OC>>init:`'s callees it already had, crosses no
    /// more than the candidate and answers the same.
    @Test
    func theClosureWithEverySpecialSelectorAnswersTheSame() throws {
        let i = try specialCalleesRun(nil, interpreted: true)
        let all = try specialCalleesRun(AOTSubset(callees: true, specials: AOTSubset.specialNames, depth: .max))
        print(all.line)
        #expect(all.answer == i.answer && all.sends == i.sends, "\(all.line) against \(i.line)")
        #expect(all.crossings < 100, "\(all.line)")
    }

    private func check(_ r: SpecialCalleesResult, interpreted i: SpecialCalleesResult, old: SpecialCalleesResult) throws {
        print(r.line)
        #expect(r.answer == i.answer && r.sends == i.sends, "\(r.line) against \(i.line)")
        #expect(r.bound > old.bound, "the rule bound no more methods: \(r.line) against \(old.line)")
        #expect(r.crossings < 100, "the special sends' fallbacks still cross: \(r.line)")
    }

    @Test
    func theSubsetOptionsParseRoundTripAndRefuse() throws {
        let o = try leverOptions(["--subset", "callees,special==,special=size,special=at:"])
        let r = try #require(o.subset)
        #expect(r.callees && r.depth == 1 && Set(r.specials) == ["=", "size", "at:"], "\(r)")
        #expect(try leverOptions(o.loweringArguments).subset == r)
        #expect(try leverOptions(o.loweringArguments).loweringArguments == o.loweringArguments)
        print("subset-spelling: \(o.loweringArguments.joined(separator: " "))")
        for v in ["callees,special=all,depth=all", "callees,depth=2,no-accessors,max=64", "callees,special=\\\\,special=//",
                  "loops", "callees"] {
            let x = try leverOptions(["--subset", v])
            #expect(try leverOptions(x.loweringArguments).subset == x.subset, "\(v)")
        }
        let all = try #require(try leverOptions(["--subset", "callees,special=all,depth=all"]).subset)
        #expect(all.specials == AOTSubset.specialNames && all.depth == .max)
        for bad in ["callees,special=foo", "callees,special=", "loops,special==", "callees,depth=0", "callees,depth=x",
                    "loops,depth=2", "callees,,special==", "callees,special=at"] {
            switch AOTOptions.parse(["--subset", bad]) {
            case .success: Issue.record("accepted \(bad)")
            case .failure(let e):
                #expect(e.reason == AOTSubset.usage, "\(bad): \(e.reason)")
                print("subset-refusal: \(bad): \(e.reason)")
            }
        }
        #expect(AOTSubset.usage.contains("at:put:") && AOTSubset.usage.contains("special=<selector>|all"))
    }
}
