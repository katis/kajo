import Foundation
import Testing
import KajoAOT
@testable import KajoVM

// The Release module's part 2 (docs/modules/cranelift-release.md, Tests):
// the lowering, the second producer of native code. Tests of a new engine
// cannot fail on the starting commit, which has none; their evidence is
// the broken variants below, each failing a named check with a value the
// variant defines. The rest of the native suite runs under the lowering
// with KAJO_NATIVE_PRODUCER=cranelift.

/// The lowering's module for a program's methods.
func moduleLowered(from src: String, options: AOTOptions = NativeTest.options) throws -> NativeModule {
    let rt = try Runtime(src, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    return try NativeTest.lowered(for: rt.image, options: options)
}

/// `17 // 5` through a special send that has no inline path: its slow
/// path gets the operands from the frame.
let quotientProgram = """
method UndefinedObject q: temps=0
  push_temp 0
  push_int 5
  int_div
  return_top
end
"""

/// Two sends whose answers are both operands when the second returns: the
/// first is below the top at that resume point and comes from the frame.
let twoSendsProgram = """
method UndefinedObject id: temps=0
  push_temp 0
  return_top
end
method UndefinedObject two: temps=0
  push_nil
  push_temp 0
  send id: 1
  push_nil
  push_temp 0
  send id: 1
  add
  return_top
end
"""

private func answer(_ src: String, _ selector: String, _ argument: Int64, module: NativeModule?,
                    configure: (inout VMConfig) -> Void = { _ in }) throws -> (result: Int64?, sends: UInt64, nativeSends: UInt64) {
    let rt = try Runtime(src, background: 1, configure: configure, native: false, module: module)
    let p = rt.spawn(selector, [Oop(smallInteger: argument)])
    #expect(rt.waitAllTerminated())
    let r = (rt.result(p), rt.vm.interpreterCounters.sends, rt.vm.nativeCounters.nativeSends)
    rt.stop()
    return r
}

/// The two producers and the interpreter agree: the answer and the send
/// count, and the two modules' native sends (the oracle the C producer is
/// until the module's part 5).
@Test func theLoweringsModuleAgreesWithTheCGeneratorsAndTheInterpreter() throws {
    let cases: [(String, String, Int64, Int64)] = [(twoSendsProgram, "two:", 20, 40), (quotientProgram, "q:", 17, 3),
                                                   (operandAcrossPolls, "acc:", 3000, 9000)]
    for (src, selector, argument, want) in cases {
        let i = try answer(src, selector, argument, module: nil)
        let c = try answer(src, selector, argument, module: try moduleGenerated(from: src))
        let k = try answer(src, selector, argument, module: try moduleLowered(from: src))
        #expect(i.result == want && c.result == want && k.result == want, "\(selector): \(String(describing: k.result))")
        #expect(k.sends == i.sends && c.sends == i.sends, "\(selector): sends \(i.sends) \(c.sends) \(k.sends)")
        #expect(k.nativeSends == c.nativeSends, "\(selector): native sends \(c.nativeSends) against \(k.nativeSends)")
    }
}

/// Broken variant: a lowering that does not bump the send count.
@Test func aSendTheLoweringDoesNotCountIsSeen() throws {
    var o = NativeTest.options
    o.brokenNoSendCount = true
    let broken = try answer(twoSendsProgram, "two:", 20, module: try moduleLowered(from: twoSendsProgram, options: o))
    let whole = try answer(twoSendsProgram, "two:", 20, module: try moduleLowered(from: twoSendsProgram))
    #expect(broken.result == 40 && whole.result == 40)
    #expect(broken.sends < whole.sends, "the uncounted sends: \(broken.sends) against \(whole.sends)")
}

/// Broken variant: no flush before a backward jump's poll. The preempted
/// Process continues from the frame's stale slot (a SmallInteger from the
/// first, as `operandAcrossPolls` says) and answers wrong.
@Test func anOperandTheLoweringLeavesOutOfTheFrameAtAPollIsLost() throws {
    let stress: (inout VMConfig) -> Void = { $0.stress = .preemptEveryPoll }
    let whole = try answer(operandAcrossPolls, "acc:", 3000, module: try moduleLowered(from: operandAcrossPolls), configure: stress)
    #expect(whole.result == 9000)
    var o = NativeTest.options
    o.brokenNoFlushAtPoll = true
    let broken = try answer(operandAcrossPolls, "acc:", 3000, module: try moduleLowered(from: operandAcrossPolls, options: o),
                            configure: stress)
    #expect(broken.result != 9000, "the broken variant went unnoticed")
}

/// Broken variant of the lowering's own shape: a special send's slow path
/// that flushes the SmallInteger 7 for every operand. `17 // 5` is then
/// `7 // 7`.
@Test func aSlowPathThatFlushesTheWrongOperandsAnswersWrong() throws {
    var o = NativeTest.options
    o.brokenLowerWrongFlush = true
    let broken = try answer(quotientProgram, "q:", 17, module: try moduleLowered(from: quotientProgram, options: o))
    #expect(broken.result == 1, "7 // 7, not \(String(describing: broken.result))")
}

/// Broken variant of the lowering's own shape: a function entry that takes
/// the SmallInteger 7 for every operand below the top. The first send's
/// answer is then 7 when the second returns: 7 + 20.
@Test func anEntryThatReloadsTheWrongOperandsAnswersWrong() throws {
    var o = NativeTest.options
    o.brokenLowerWrongReload = true
    let broken = try answer(twoSendsProgram, "two:", 20, module: try moduleLowered(from: twoSendsProgram, options: o))
    #expect(broken.result == 27, "7 + 20, not \(String(describing: broken.result))")
}

/// The descriptor the object holds, read at the Swift mirrors' offsets
/// (the C generator's file asserts them at compile time; nothing compiles
/// the lowering's output, so it is read back).
@Test func theLoweringsDescriptorIsAtTheMirrorsOffsets() throws {
    let rt = try Runtime(twoSendsProgram, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let infos = rt.image.nativeMethodInfos()
    let m = try NativeTest.lowered(for: rt.image)
    #expect(m.word(ModuleOffset.magic) == nativeModuleMagic)
    #expect(m.word(ModuleOffset.version) == nativeFormatVersion)
    #expect(m.word(ModuleOffset.layout0) == NativeLayout.hash.0 && m.word(ModuleOffset.layout1) == NativeLayout.hash.1)
    #expect(m.word(ModuleOffset.nilOop) == rt.image.nilObject.raw && m.word(ModuleOffset.trueOop) == rt.image.trueObject.raw
            && m.word(ModuleOffset.falseOop) == rt.image.falseObject.raw)
    #expect(m.methodsGenerated == UInt64(infos.count) && m.methodsDeclined == 0)
    let hashes = Set(infos.map { "\($0.hash.0)-\($0.hash.1)" })
    let groups = Int(m.word(ModuleOffset.groupCount))
    #expect(groups == hashes.count)
    let table = try #require(m.pointer(ModuleOffset.groups))
    let lengths = Dictionary(infos.map { ("\($0.hash.0)-\($0.hash.1)", UInt64($0.codeLength)) }, uniquingKeysWith: { a, _ in a })
    var last: (UInt64, UInt64) = (0, 0)
    for g in 0..<groups {
        let at = unsafe table + g * GroupOffset.stride
        let h = unsafe (at.load(fromByteOffset: GroupOffset.h0, as: UInt64.self), at.load(fromByteOffset: GroupOffset.h1, as: UInt64.self))
        #expect(lengths["\(h.0)-\(h.1)"] == (unsafe at.load(fromByteOffset: GroupOffset.codeLen, as: UInt64.self)), "group \(g)")
        #expect(g == 0 || last.0 < h.0 || (last.0 == h.0 && last.1 < h.1), "the groups are sorted by hash")
        #expect(unsafe at.load(fromByteOffset: GroupOffset.activate, as: UnsafeRawPointer?.self) != nil
                && at.load(fromByteOffset: GroupOffset.cold, as: UnsafeRawPointer?.self) != nil)
        last = h
    }
    let resumes = Int(m.word(ModuleOffset.resumeCount))
    let resume = try #require(m.pointer(ModuleOffset.resume))
    #expect(resumes >= groups && m.pointer(ModuleOffset.enter) != nil)
    for r in 0..<resumes {
        let at = unsafe resume + r * ResumeOffset.stride
        #expect(unsafe at.load(fromByteOffset: ResumeOffset.fn, as: UnsafeRawPointer?.self) != nil)
        #expect(unsafe at.load(fromByteOffset: ResumeOffset.depth, as: UInt32.self) <= 4096)
    }
}

/// The interface refuses what it cannot read, with a line, and a failure
/// inside the library is a refusal too, never a trap of the caller.
@Test func theLoweringRefusesWhatItCannotRead() throws {
    let rt = try Runtime(twoSendsProgram, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let library = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    let text = AOTLowering.facts(rt.image.nativeMethodInfos(), nilOop: rt.image.nilObject.raw, trueOop: rt.image.trueObject.raw,
                                 falseOop: rt.image.falseObject.raw)
    let out = NativeTest.directory.appendingPathComponent("refused-\(getpid()).o").path
    defer { try? FileManager.default.removeItem(atPath: out) }
    func refusal(_ facts: String, triple: String = AOTLowering.hostTriple, library l: String? = library) -> String {
        switch AOTLowering.object(facts: Array(facts.utf8), flags: 1, triple: triple, to: out, library: l) {
        case .success: return ""
        case .failure(let e): return e.reason
        }
    }
    #expect(refusal(text) == "", "the whole text lowers")
    #expect(refusal(text.replacingOccurrences(of: "kajo-facts 1\n", with: "kajo-facts 2\n")).contains("version 2"))
    #expect(refusal(String(text.dropFirst(13))).contains("version line"))
    let cut = try #require(text.range(of: "\nend\n", options: .backwards))
    #expect(refusal(String(text[..<cut.lowerBound]) + "\n").contains("truncated"))
    #expect(refusal(text + "ins nonsense\n").contains("does not parse"))
    #expect(refusal(text, triple: "x86_64-apple-darwin").contains("arm64"))
    #expect(refusal(text, triple: "arm64-no-such-system").contains("no code generator"))
    // A send whose selector is literal 99 of none: the library's own failure.
    let bogus = text + "method 0 0 0 1 0 0 0 4 1 2 0 0 bogus\nlits\nins 12 send 0 3 99 0 0 1 0 1\nins 13 return_top 3 1 0 0 0 1 0 1\nend\n"
    #expect(refusal(bogus).contains("the lowering failed"))
    #expect(refusal(text, library: "/nonexistent/libkajo_lower.dylib").contains("does not load"))
    #expect(AOTLowering.libraryPath(environment: ["KAJO_LOWER_LIB": "/nonexistent/lib"], executable: "/bin/ls") == nil)
}
