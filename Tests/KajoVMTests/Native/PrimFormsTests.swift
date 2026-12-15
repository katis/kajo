import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// Inlined sends, part 3, step 2 (docs/modules/inlined-sends.md, "Part 3: the
// VM's calls from compiled code" and "Step 2: the forms' tables"): a
// primitive method's activation answers `byteAt:`, `slotAt:`, `byteSize`,
// `bitAnd:`, `identityHash`, `scalarAt:` and `scalarSizeAt:` itself
// (`LOWER_PRIM_FORMS`) for exactly the cases the VM's primitive answers with
// no allocation, stop or failure, and tail-calls `k_prim` for every other.
// Each test runs its cases interpreted first, then from compiled callers with
// the forms on, and compares the answers; the forms' own words say which
// cases they answered, the tally of the primitive helper which left, and a
// Swift predicate written from the tables says which must have left.

let primFormsSrc = """

method Object pByteAt: temps=0 prim=132
  push_int -1
  return_top
end
method Object pSlotAt: temps=0 prim=117
  push_int -1
  return_top
end
method Object pByteSize temps=0 prim=133
  push_int -1
  return_top
end
method Object pBitAnd: temps=0 prim=54
  push_int -1
  return_top
end
method Object pIdHash temps=0 prim=19
  push_int -1
  return_top
end
method Object pScalarAt: temps=0 prim=124
  push_int -1
  return_top
end
method Object pScalarSizeAt: temps=0 prim=136
  push_int -1
  return_top
end
method UndefinedObject cByteAt:at: temps=0
  push_temp 0
  push_temp 1
  send pByteAt: 1
  return_top
end
method UndefinedObject cSlotAt:at: temps=0
  push_temp 0
  push_temp 1
  send pSlotAt: 1
  return_top
end
method UndefinedObject cByteSize: temps=0
  push_temp 0
  send pByteSize 0
  return_top
end
method UndefinedObject cBitAnd:with: temps=0
  push_temp 0
  push_temp 1
  send pBitAnd: 1
  return_top
end
method UndefinedObject cIdHash: temps=0
  push_temp 0
  send pIdHash 0
  return_top
end
method UndefinedObject cScalarAt:at: temps=0
  push_temp 0
  push_temp 1
  send pScalarAt: 1
  return_top
end
method UndefinedObject cScalarSizeAt:at: temps=0
  push_temp 0
  push_temp 1
  send pScalarSizeAt: 1
  return_top
end
method UndefinedObject mkStr temps=0
  push_lit 'abcdef'
  return_top
end
method UndefinedObject mkUni temps=0
  push_lit 'añ€😀'
  return_top
end
method UndefinedObject mkSym temps=0
  push_lit #abc
  return_top
end
"""

/// A runtime over the forms' source with the primitive forms on (or off)
/// and `flags` (the broken variants), the compile thread driven by the
/// test; the special sends and inlining off (the tests count the forms and
/// the helper alone).
func primFormsRuntime(forms: Bool = true, flags: UInt64 = 0, configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try hotRuntime(retireSrc + formsSrc + primFormsSrc, ticks: 1 << 30, calls: 65535, thread: false, inline: false,
                   inlineFlags: flags, specialSends: false, primForms: forms, configure: configure)
}

/// One primitive's callers, its method and its number.
struct PrimFormCase {
    let caller: String
    let prim: Int
    let method: String
}

let primFormCases = [
    PrimFormCase(caller: "cByteAt:at:", prim: 132, method: "pByteAt:"),
    PrimFormCase(caller: "cSlotAt:at:", prim: 117, method: "pSlotAt:"),
    PrimFormCase(caller: "cByteSize:", prim: 133, method: "pByteSize"),
    PrimFormCase(caller: "cBitAnd:with:", prim: 54, method: "pBitAnd:"),
    PrimFormCase(caller: "cIdHash:", prim: 19, method: "pIdHash"),
    PrimFormCase(caller: "cScalarAt:at:", prim: 124, method: "pScalarAt:"),
    PrimFormCase(caller: "cScalarSizeAt:at:", prim: 136, method: "pScalarSizeAt:"),
]

struct PrimFormsResult {
    var wrong: [String] = []
    var answered: [Int: UInt64] = [:]
    var left: [Int: UInt64] = [:]
    var expectedLeft: [Int: UInt64] = [:]
    var cases = 0
    var line = ""
}

/// The receivers and arguments: text (ASCII, multibyte, a Symbol, one made
/// read-only), a ByteArray, a long ByteArray (past the count field's
/// sentinel), an Array, immediates; indexes in range, at each end, past
/// each end, at the sentinel, the extreme SmallIntegers, and no integer.
func primFormsRound(flags: UInt64 = 0, only: Set<Int>? = nil) throws -> PrimFormsResult {
    let rt = try primFormsRuntime(flags: flags)
    let str = rt.formAnswerObject("mkStr", []), uni = rt.formAnswerObject("mkUni", []), sym = rt.formAnswerObject("mkSym", [])
    let bytes = rt.made("mkBytes:", 8)
    let longBytes = rt.made("mkBytes:", Int64(Header.longBytesFrom) + 16)
    let arr = rt.made("mkArray:", 4)
    let roStr = rt.made("mkBytes:", 3)
    rt.image.om.setReadOnly(roStr, true)
    let objects = [str, uni, sym, bytes, longBytes, arr, roStr]
    let receivers: [Oop] = objects + [rt.image.nilObject, Oop(smallInteger: 7), Oop(smallInteger: -1), Oop(character: 97)]
    let sentinel = Int64(Header.longBytesFrom)
    // The broken variant without the upper bound reads where an index
    // points: only indexes a few words past an object, never a wild one.
    let far: [Int64] = flags & nativeLowerBrokenPrimNoBounds != 0 ? [] : [sentinel, sentinel + 1, smallMax, smallMin]
    let indexes: [Oop] = ([0, 1, 2, 3, 4, 5, 6, 7, 9, 11, -1] + far).map { Oop(smallInteger: $0) }
        + [rt.image.nilObject, Oop(character: 98)]
    var calls: [(PrimFormCase, [Oop])] = []
    for c in primFormCases where only == nil || only!.contains(c.prim) {
        for r in receivers {
            if c.prim == 133 || c.prim == 19 { calls.append((c, [r])); continue }
            if c.prim == 54 {
                for x in [Oop(smallInteger: 12), Oop(smallInteger: -3), Oop(smallInteger: smallMax), rt.image.nilObject, str] {
                    calls.append((c, [r, x]))
                }
                continue
            }
            for x in indexes { calls.append((c, [r, x])) }
        }
    }
    // What must leave, by the tables (docs/modules/inlined-sends.md, "Step
    // 2: the forms' tables").
    let om = rt.image.om
    func countField(_ o: Oop) -> Int64 { Int64(om.header(o).count) }
    func leaves(_ prim: Int, _ args: [Oop]) -> Bool {
        let r = args[0]
        switch prim {
        case 19: return false
        case 54: return !(r.isSmallInteger && args[1].isSmallInteger)
        case 133: return !(r.isObject && om.isBytes(r) && UInt64(countField(r)) < Header.longBytesFrom)
        default:
            guard r.isObject, args[1].isSmallInteger else { return true }
            let i = args[1].smallIntegerValue, n = countField(r)
            switch prim {
            case 132: return !(om.isBytes(r) && i >= 1 && i <= n)
            case 117: return !(!om.isBytes(r) && i >= 1 && i <= n)
            default:
                let cls = om.classIndex(of: r)
                guard (cls == WellKnown.string || cls == WellKnown.symbol) && om.isBytes(r) && i >= 1 && i <= n else { return true }
                return om.loadByte(r, Int(i - 1)) >= 0x80
            }
        }
    }
    let before = calls.map { rt.formAnswer($0.0.caller, $0.1) }
    // The callers and the primitive methods (a primitive method with no
    // code is the helper's through VT_SEND_SLOW).
    for c in primFormCases where only == nil || only!.contains(c.prim) {
        rt.compileForms(c.caller)
        rt.compileForms(c.method)
    }
    let after = calls.map { rt.formAnswer($0.0.caller, $0.1) }
    rt.vm.shutdown()
    var r = PrimFormsResult()
    r.cases = calls.count
    func show(_ o: Oop) -> String { o.isSmallInteger ? "\(o.smallIntegerValue)" : "\(o.raw)" }
    for (i, c) in calls.enumerated() {
        if before[i] != after[i] {
            r.wrong.append("\(c.0.method) \(c.1.map(show)) interpreted=\(before[i]) compiled=\(after[i])")
        }
        if leaves(c.0.prim, c.1) { r.expectedLeft[c.0.prim, default: 0] += 1 }
    }
    let w = rt.vm.nativePart3Words
    r.answered = [132: w.byteAt, 117: w.slotAt, 133: w.byteSize, 54: w.bitAnd, 19: w.identityHash, 124: w.scalarAt, 136: w.scalarSize]
    for c in primFormCases { r.left[c.prim] = rt.vm.nativeSlowPrimCalls(c.prim) }
    r.line = "prim-forms flags=\(flags) cases=\(r.cases) wrong=\(r.wrong.count) "
        + primFormCases.map { "p\($0.prim)=\(r.answered[$0.prim]!)/\(r.left[$0.prim]!)/\(r.expectedLeft[$0.prim, default: 0])" }.joined(separator: " ")
        + " failures=\(rt.nativeVerifierFailures)"
    print(r.line)
    for x in r.wrong.prefix(6) { print("prim-forms wrong: \(x)") }
    rt.stop(verifyHeap: true)
    return r
}

extension Runtime {
    /// An object a maker method answers, kept by its Process's result.
    func formAnswerObject(_ sel: String, _ args: [Oop]) -> Oop {
        let p = spawn(sel, args)
        waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "primForms.make")
        return vm.result(of: p)
    }
}

/// `slotAt:` read through the form while a marking cycle marks (the marking
/// suite's `aWeakReferentCopiedOutDuringMarkingIsKeptAlive`, its program
/// compiled): a referent held only weakly at the snapshot, read by
/// `weakToHBySlotAt` and stored into a holder the marker scanned. With the
/// barrier word set the form leaves for the VM, whose read keeps the
/// referent alive; with `LOWER_BROKEN_PRIM_NO_BARRIER` the form reads it
/// and it is lost (the final mark reports it missed, or the sweep frees it).
func slotAtDuringMarking(broken: Bool) throws -> (missed: UInt64, alive: Bool, formSlotAt: UInt64, left: UInt64, line: String) {
    let lib = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    let src = weakMarkingSrc + primFormsSrc
    let probe = try Runtime(src, background: 1, start: false, native: false)
    let im = probe.image
    let (unit0, owner, r0) = AOTLowering.memory([], nilOop: im.nilObject.raw, trueOop: im.trueObject.raw, falseOop: im.falseObject.raw,
                                                specialSelectors: [:], options: CompileMode.all.options, library: lib)
    probe.stop(verifyHeap: false)
    guard let unit0 else { throw NativeTest.CompileError(description: "unit 0: \(r0.message)") }
    let jit = try NativeTest.jitConfig(mode: "hot", ticks: 1 << 30, calls: 65535, inline: false,
                                       inlineFlags: broken ? nativeLowerBrokenPrimNoBarrier : 0, specialSends: false, primForms: true)
    let rt = try Runtime(src, background: 1, start: false, configure: { c in
        c.nursery.bytes = 1024 * 1024
        c.nursery.age = 1
        c.marking.enabled = true
        c.marking.markerThread = false
        c.nativeCodeOwner = owner
        c.nativeJit = jit
        c.nativePublisherThread = false
    }, native: false, module: unit0)
    // The program's `slotAt:` is the forms' primitive: compiled, the caller
    // sends it natively and its activation is the form.
    #expect(rt.vm.jitAskForTest(rt.method("weakToHBySlotAt")))
    #expect(rt.vm.jitAskForTest(rt.method("slotAt:")))
    rt.compileAll()
    #expect(rt.vm.isNativeBound(rt.method("weakToHBySlotAt")) && rt.vm.isNativeBound(rt.method("slotAt:")))
    rt.run("makeWeakOld")
    rt.run("mkWeakH")
    rt.scavenge()
    let a = rt.global(11), h = rt.global(13)
    rt.vm.setGlobal(11, rt.image.nilObject)
    rt.vm.startCycle()
    _ = rt.vm.markStep(10_000_000)  // H and the bag scanned; A not marked
    let w0 = rt.vm.nativePart3Words.slotAt
    rt.run("weakToHBySlotAt")
    let formSlotAt = rt.vm.nativePart3Words.slotAt - w0
    let left = rt.vm.nativeSlowPrimCalls(117)
    _ = rt.vm.markStep(10_000_000)
    rt.vm.finalMark()
    let missed = rt.marking.missed
    var alive = false
    if missed == 0 {
        rt.vm.sweep()
        rt.scavenge()
        let hx: Oop = rt.slot(h, 0)
        #expect(hx == a || hx == rt.image.nilObject)
        alive = rt.vm.inspect { $0.isUsedReference(a) }
    }
    let line = "prim-forms marking broken=\(broken) missed=\(missed) alive=\(alive) formSlotAt=\(formSlotAt) helper117=\(left)"
    print(line)
    rt.stop(verifyHeap: missed == 0 && alive)
    return (missed, alive, formSlotAt, left, line)
}

/// `slotAt:` read through the form on an Array the relocator holds
/// RELOCATING after its copy (the relocation tests' step functions, as
/// `SpecialPathsTests` holds one for the `at:put:` form): the form reads
/// through the state word it loads, the old body until the switch, and
/// answers what the interpreter answers; a read needs no conflict path.
func slotAtDuringRelocating() throws -> (answers: [Int64], expected: [Int64], form: UInt64, line: String) {
    let rt = try hotRuntime(relocSrc + primFormsSrc, ticks: 1 << 30, calls: 65535, thread: false, start: false, inline: false,
                            specialSends: false, primForms: true) { c in
        c.nursery.bytes = 1 << 20
        c.nursery.age = 1
        c.marking.markerThread = false
        c.relocation.testSwitches.manualRelocation = true
    }
    let caller = rt.method("cSlotAt:at:")
    #expect(rt.vm.jitAskForTest(caller) && rt.vm.jitAskForTest(rt.method("pSlotAt:")))
    rt.compileAll()
    #expect(rt.vm.isNativeBound(caller) && rt.vm.isNativeBound(rt.method("pSlotAt:")))
    rt.sparseCycle()
    let a = rt.global(8)
    #expect(rt.image.om.classIndex(of: a) == WellKnown.array)
    let n = Int(rt.image.om.count(of: a))
    let expected = (0..<n).map { rt.image.om.load(a, $0).raw }.map { Int64(bitPattern: $0) }
    guard let step = rt.vm.stepBegin(a) else {
        Issue.record("the CAS failed")
        rt.stop()
        return ([], expected, 0, "")
    }
    rt.vm.stepCopy(step)
    var answers: [Int64] = []
    for i in 1...n {
        let p = rt.spawn("cSlotAt:at:", [a, Oop(smallInteger: Int64(i))])
        while rt.vm.liveProcessCount > 0 { _ = rt.vm.runOneSlice(worker: 1) }
        answers.append(Int64(bitPattern: rt.vm.result(of: p).raw))
        rt.vm.release(p)
    }
    rt.vm.stepSwitch(step)
    let form = rt.vm.nativePart3Words.slotAt
    let line = "prim-forms reloc slots=\(n) same=\(answers == expected) formSlotAt=\(form) helper117=\(rt.vm.nativeSlowPrimCalls(117))"
    print(line)
    rt.stop()
    return (answers, expected, form, line)
}

@Suite(.serialized)
struct PrimFormsTests {
    /// Every case of each primitive's table: compiled answers equal the
    /// interpreter's, each form answered, and the helper was called for
    /// exactly the cases the tables leave to the VM.
    @Test func eachFormAnswersAsTheInterpreterAndLeavesWhatItsTableLeaves() throws {
        let r = try primFormsRound()
        #expect(r.wrong.isEmpty, "\(r.wrong.prefix(6))")
        for c in primFormCases {
            #expect(r.answered[c.prim]! > 0, "p\(c.prim) never answered: \(r.line)")
            #expect(r.left[c.prim]! == r.expectedLeft[c.prim, default: 0], "p\(c.prim) left \(r.left[c.prim]!), its table \(r.expectedLeft[c.prim, default: 0]): \(r.line)")
        }
        #expect(r.line.contains("failures=0"), "\(r.line)")
    }

    /// With the forms off every case goes to the helper.
    @Test func withTheFormsOffEveryCaseCallsTheVM() throws {
        let rt = try primFormsRuntime(forms: false)
        rt.compileForms("cByteAt:at:")
        rt.compileForms("pByteAt:")
        let s = rt.formAnswerObject("mkStr", [])
        #expect(rt.formAnswer("cByteAt:at:", [s, Oop(smallInteger: 2)]) == "\(Oop(smallInteger: 98).raw)")
        rt.vm.shutdown()
        #expect(rt.vm.nativePart3Words.prims == 0 && rt.vm.nativeSlowPrimCalls(132) == 1)
        rt.stop()
    }

    /// `LOWER_BROKEN_PRIM_NO_BOUNDS`: the upper bound left out, `byteAt:`,
    /// `scalarAt:` and `scalarSizeAt:` past the end answer a byte beyond
    /// the object where the VM fails. (`slotAt:` past the end reads a word
    /// that is no reference and traps in the object memory: by hand,
    /// `KAJO_PRIM_FORMS_BROKEN=slotat`.)
    @Test func withoutTheUpperBoundAnIndexPastTheEndAnswersWrong() throws {
        let only: Set<Int> = ProcessInfo.processInfo.environment["KAJO_PRIM_FORMS_BROKEN"] == "slotat" ? [117] : [132, 124, 136]
        let r = try primFormsRound(flags: nativeLowerBrokenPrimNoBounds, only: only)
        #expect(!r.wrong.isEmpty, "the broken variant answered as the interpreter: \(r.line)")
    }

    /// `LOWER_BROKEN_PRIM_NO_LONG`: `byteSize` answers a long byte object's
    /// count field (the sentinel) where the VM answers its length.
    @Test func withoutTheLongObjectTestByteSizeAnswersTheSentinel() throws {
        let r = try primFormsRound(flags: nativeLowerBrokenPrimNoLong, only: [133])
        #expect(r.wrong.contains { $0.hasPrefix("pByteSize") }, "\(r.line)")
    }

    @Test func slotAtThroughTheFormBesideMarkingKeepsAWeakReferentAlive() throws {
        let r = try slotAtDuringMarking(broken: false)
        #expect(r.missed == 0 && r.alive, "\(r.line)")
        #expect(r.formSlotAt == 0 && r.left == 1, "the form did not leave for the VM: \(r.line)")
        let b = try slotAtDuringMarking(broken: true)
        #expect(b.formSlotAt == 1, "the broken variant's form did not read: \(b.line)")
        #expect(b.missed > 0 || !b.alive, "the broken variant kept the referent: \(b.line)")
    }

    @Test func slotAtThroughTheFormOnARelocatingArrayAnswersItsSlots() throws {
        let r = try slotAtDuringRelocating()
        #expect(!r.answers.isEmpty && r.answers == r.expected && r.form == UInt64(r.answers.count), "\(r.line)")
    }

    @Test func aModuleOfInterfaceVersion6IsRefused() throws {
        #expect(nativeFormatVersion == 8)
        let module = try moduleLowered(from: hotSrc, editingFacts: editingConstant("FORMAT_VERSION") { _ in 6 })
        let rt = try Runtime(hotSrc, background: 1, native: false, module: module)
        let r = try #require(rt.vm.nativeReport)
        print("prim-forms version6: refused=\(r.refused ?? "-") bound=\(r.bound)")
        #expect(r.refused?.contains("interface version 6") == true && r.bound == 0, "\(r)")
        let p = rt.spawn("callLoop:", [Oop(smallInteger: 100)])
        #expect(rt.waitAllTerminated())
        #expect(rt.result(p) == leafSum(100))
        rt.stop()
    }

    @Test func theLayoutHashCoversThePrimitiveFormsWords() throws {
        let c = NativeLayout.constants
        for name in ["W_NPRIM_BYTEAT", "W_NPRIM_SLOTAT", "W_NPRIM_BYTESIZE", "W_NPRIM_BITAND", "W_NPRIM_IDHASH",
                     "W_NPRIM_SCALARAT", "W_NPRIM_SCALARSIZE", "W_NEXEC_CLASSOF", "CLS_STRING", "CLS_SYMBOL", "CHAR_TAG"] {
            let i = try #require(c.firstIndex { $0.name == name }, "\(name)")
            var moved = c
            moved[i].value += 8
            #expect(NativeLayout.hash(of: moved) != NativeLayout.hash, "\(name)")
        }
    }

    /// The default the rule decides (off until it names it), and the flags'
    /// values the lowering's.
    @Test func theDefaultAndTheFlags() {
        #expect(NativeJitConfig.primFormsByDefault == false)
        #expect([nativeLowerPrimForms, nativeLowerBrokenPrimNoBounds, nativeLowerBrokenPrimNoLong, nativeLowerBrokenPrimNoBarrier]
                == [1 << 33, 1 << 35, 1 << 36, 1 << 37])
    }
}
