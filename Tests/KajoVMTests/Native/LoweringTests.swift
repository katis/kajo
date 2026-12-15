import Foundation
import Testing
import KajoAOT
@testable import KajoVM

// The Release module's part 2 (docs/modules/cranelift-release.md, Tests):
// the lowering, the producer of native code (the only one since part 5).
// Tests of a new engine cannot fail on the starting commit, which has none;
// their evidence is the broken variants below, each failing a named check
// with a value the variant defines.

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

/// The lowering and the interpreter agree: the answer and the send count;
/// and the lowering's native sends are the counts both producers agreed on
/// while there were two (the oracle until part 5,
/// docs/modules/cranelift-release-part-5.md, held as numbers).
@Test func theLoweringsModuleAgreesWithTheInterpreter() throws {
    let cases: [(String, String, Int64, Int64, UInt64?)] = [(twoSendsProgram, "two:", 20, 40, 2), (quotientProgram, "q:", 17, 3, 0),
                                                             (operandAcrossPolls, "acc:", 3000, 9000, 1)]
    for (src, selector, argument, want, nativeSends) in cases {
        let i = try answer(src, selector, argument, module: nil)
        let k = try answer(src, selector, argument, module: try moduleLowered(from: src))
        print("lowering agrees \(selector): answer \(String(describing: k.result)) sends \(k.sends) of \(i.sends) native sends \(k.nativeSends)")
        #expect(i.result == want && k.result == want, "\(selector): \(String(describing: k.result))")
        #expect(k.sends == i.sends, "\(selector): sends \(i.sends) \(k.sends)")
        #expect(k.nativeSends == nativeSends, "\(selector): native sends \(k.nativeSends), held \(String(describing: nativeSends))")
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
/// (nothing compiles the lowering's output against the mirrors, so it is
/// read back).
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
    let v = AOTLowering.factsVersion
    #expect(refusal(text.replacingOccurrences(of: "kajo-facts \(v)\n", with: "kajo-facts \(v + 1)\n")).contains("version \(v + 1)"))
    #expect(refusal(String(text.dropFirst(13))).contains("version line"))
    let cut = try #require(text.range(of: "\nend\n", options: .backwards))
    #expect(refusal(String(text[..<cut.lowerBound]) + "\n").contains("truncated"))
    #expect(refusal(text + "ins nonsense\n").contains("does not parse"))
    #expect(refusal(text, triple: "x86_64-apple-darwin").contains("arm64"))
    #expect(refusal(text, triple: "arm64-no-such-system").contains("no code generator"))
    // A send whose selector is literal 99 of none: the library's own
    // failure. Since part 2c, step 0 (docs/modules/native-tier-compile.md)
    // it is the method's: declined with its reason, the module made.
    let bogus = text + "method 0 0 0 1 0 0 0 4 1 2 0 0 bogus\nlits\nins 12 send 0 3 99 0 0 1 0 1\nins 13 return_top 3 1 0 0 0 1 0 1\nend\n"
    #expect(refusal(bogus) == "", "a method's failure is its own")
    if case .success(let r) = AOTLowering.object(facts: Array(bogus.utf8), flags: 1, to: out, library: library) {
        #expect(r.declinedReasons.contains { $0.hasPrefix("bogus: the lowering failed:") }, "\(r.declinedReasons)")
    } else { Issue.record("the module with a failing method was not made") }
    #expect(refusal(text, library: "/nonexistent/libkajo_lower.dylib").contains("does not load"))
    #expect(AOTLowering.libraryPath(environment: ["KAJO_LOWER_LIB": "/nonexistent/lib"], executable: "/bin/ls") == nil)
}

// Part 3, step 0 (docs/modules/cranelift-release-part-3.md): the review's
// findings (docs/reviews/2026-12-07/lowering.md), each test written before
// its fix and run on the starting commit first.

/// A program's facts and the library, for the tests that add methods to
/// them by hand.
private func baseFacts() throws -> (text: String, library: String) {
    let rt = try Runtime(twoSendsProgram, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let library = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    return (AOTLowering.facts(rt.image.nativeMethodInfos(), nilOop: rt.image.nilObject.raw, trueOop: rt.image.trueObject.raw,
                              falseOop: rt.image.falseObject.raw), library)
}

/// `ins` lines in the facts' form for an opcode at a pc.
private func ins(_ op: Opcode, _ pc: Int, _ length: Int, a: Int = 0, b: Int = 0, depth: Int) -> String {
    "ins \(op.rawValue) \(op.mnemonic) \(pc) \(length) \(a) \(b) 0 \(depth) \(op.isJump ? 1 : 0) \(op.specialArgc)\n"
}

/// Review F3: a method the slow paths' word cannot hold (code past 2^24
/// bytes, a send whose next pc reaches bit 32 of its word) and a resume
/// point with no traced depth are declined with a reason, as the C
/// generator declines; the module is made. On the starting commit the
/// first panicked inside the library ("the lowering failed") and the
/// second packed a wrong pc with no refusal.
@Test func theLoweringDeclinesWhatItCannotPack() throws {
    let (text, library) = try baseFacts()
    let big = 1 << 24
    var t = text
    // (a) a special send past 2^24: wpack's pc.
    t += "method 0 0 0 2 0 0 0 \(big + 16) 901 1 0 0 pastSpecial\nlits\n" + ins(.pushInt, 0, 2, a: 1, depth: 0)
        + ins(.pushInt, big, 2, a: 2, depth: 1) + ins(.add, big + 2, 1, depth: 2) + ins(.returnTop, big + 3, 1, depth: 1) + "end\n"
    // (b) only a send past 2^24: `next << 8` into the resume index.
    t += "method 0 0 0 1 0 0 0 \(big + 16) 902 1 0 0 pastSend\nlits 0\n" + ins(.pushNil, 0, 1, depth: 0)
        + ins(.send, big, 3, a: 0, b: 0, depth: 1) + ins(.returnTop, big + 3, 1, depth: 1) + "end\n"
    // (c) a send whose next pc has no traced depth.
    t += "method 0 0 0 1 0 0 0 4 903 1 0 0 untraced\nlits 0\n" + ins(.pushNil, 0, 1, depth: 0)
        + ins(.send, 1, 2, a: 0, b: 0, depth: 1) + ins(.returnTop, 3, 1, depth: -1) + "end\n"
    let out = NativeTest.directory.appendingPathComponent("declined-\(getpid()).o").path
    defer { try? FileManager.default.removeItem(atPath: out) }
    let whole = AOTLowering.object(facts: Array(text.utf8), flags: 1, to: out, library: library)
    let r = AOTLowering.object(facts: Array(t.utf8), flags: 1, to: out, library: library)
    switch (whole, r) {
    case (.success(let w), .success(let d)):
        #expect(d.declined == w.declined + 3 && d.methods == w.methods, "declined \(d.declined) of \(w.declined)")
        let reasons = d.declinedReasons.joined(separator: "; ")
        #expect(reasons.contains("pastSpecial: \(big + 16) bytes of code"), "\(reasons)")
        #expect(reasons.contains("pastSend: \(big + 16) bytes of code"), "\(reasons)")
        #expect(reasons.contains("untraced: a resume point at pc 3 with no traced depth"), "\(reasons)")
    case (_, .failure(let e)): Issue.record("the module was not made: \(e)")
    case (.failure(let e), _): Issue.record("the base facts did not lower: \(e)")
    }
}

/// Review F7: an instruction that falls through to a pc with no block is
/// refused when the module is made, not a trap when a program reaches it.
/// Review F8: an empty text is a refusal on both sides of the boundary.
@Test func theLoweringRefusesAFallThroughAndAnEmptyText() throws {
    let (text, library) = try baseFacts()
    let out = NativeTest.directory.appendingPathComponent("fallthrough-\(getpid()).o").path
    defer { try? FileManager.default.removeItem(atPath: out) }
    let t = text + "method 0 0 0 1 0 0 0 2 904 1 0 0 fallsOff\nlits\n" + ins(.pushNil, 0, 1, depth: 0) + "end\n"
    // Since part 2c, step 0 (docs/modules/native-tier-compile.md): the
    // method is declined with its reason and the rest of the module stands.
    let whole = AOTLowering.object(facts: Array(text.utf8), flags: 1, to: out, library: library)
    switch (whole, AOTLowering.object(facts: Array(t.utf8), flags: 1, to: out, library: library)) {
    case (.success(let w), .success(let r)):
        #expect(r.methods == w.methods && r.declined == w.declined + 1, "methods \(r.methods) declined \(r.declined)")
        #expect(r.declinedReasons.contains { $0.hasPrefix("fallsOff: the lowering failed:") && $0.contains("falls through to pc 1") },
                "\(r.declinedReasons)")
    case (_, .failure(let e)): Issue.record("the module with a fall-through was not made: \(e.reason)")
    case (.failure(let e), _): Issue.record("the base facts did not lower: \(e.reason)")
    }
    if ProcessInfo.processInfo.environment["KAJO_REVIEW_F8_BEFORE"] == nil {
        switch AOTLowering.object(facts: [], flags: 1, to: out, library: library) {
        case .success: Issue.record("an empty text was lowered")
        case .failure(let e): #expect(e.reason.contains("version line"), "\(e.reason)")
        }
    }
}

/// Review F4: the library is found by the executable's real path, never
/// by the current directory. A relative name (how a shell passes `kajo`
/// run from PATH) finds nothing, even with a library under the current
/// directory's `.build` (this checkout's, built by scripts/lower-build.sh,
/// where `swift test` runs); an executable beside a planted library finds
/// that one, and so does one in a `.build` tree.
@Test func theLibraryIsFoundBesideTheExecutableAndNeverByTheCurrentDirectory() throws {
    let cwdLibrary = FileManager.default.currentDirectoryPath + "/.build/lower/release/\(AOTLowering.libraryName)"
    print("review-F4 cwd library exists=\(FileManager.default.fileExists(atPath: cwdLibrary))")
    #expect(AOTLowering.libraryPath(environment: [:], executable: "kajo") == nil)
    #expect(AOTLowering.libraryPath(environment: [:], executable: "./kajo") == nil)
    let dir = NativeTest.directory.appendingPathComponent("planted-\(getpid())")
    let bin = dir.appendingPathComponent("bin"), build = dir.appendingPathComponent(".build/release")
    let lowered = dir.appendingPathComponent(".build/lower/release")
    for d in [bin, build, lowered] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    defer { try? FileManager.default.removeItem(at: dir) }
    FileManager.default.createFile(atPath: bin.appendingPathComponent(AOTLowering.libraryName).path, contents: Data())
    FileManager.default.createFile(atPath: lowered.appendingPathComponent(AOTLowering.libraryName).path, contents: Data())
    #expect(AOTLowering.libraryPath(environment: [:], executable: bin.appendingPathComponent("kajo").path)
            == bin.appendingPathComponent(AOTLowering.libraryName).path)
    #expect(AOTLowering.libraryPath(environment: [:], executable: build.appendingPathComponent("kajo").path)
            == lowered.appendingPathComponent(AOTLowering.libraryName).path)
}

/// The Release module's part 4 (docs/modules/cranelift-release-part-4.md):
/// `--target` is read as clang and Xcode spell a triple, and the object
/// names the platform the triple names; a triple whose system the lowering
/// does not know is a refusal with a line.
@Test func theTargetIsReadAsClangSpellsItAndTheObjectNamesItsPlatform() throws {
    #expect(AOTLowering.loweringTriple("arm64-apple-macos15.0") == "arm64-apple-macosx15.0")
    #expect(AOTLowering.loweringTriple("arm64-apple-macosx15.0") == "arm64-apple-macosx15.0")
    #expect(AOTLowering.loweringTriple("arm64-apple-ios18.0-simulator") == "arm64-apple-ios18.0-sim")
    #expect(AOTLowering.loweringTriple("arm64-apple-ios18.0") == "arm64-apple-ios18.0")
    #expect(AOTLowering.loweringTriple("aarch64-apple-darwin") == "aarch64-apple-darwin")
    #expect(AOTLowering.loweringTriple("aarch64-unknown-linux-gnu") == "aarch64-unknown-linux-gnu")
    #expect(AOTLowering.loweringTriple("simulator") == "simulator")
    let (text, library) = try baseFacts()
    // LC_BUILD_VERSION's platform (1 macOS, 2 iOS, 7 the iOS simulator)
    // read from the object's load commands.
    func platform(_ triple: String) throws -> UInt32? {
        let path = NativeTest.directory.appendingPathComponent("platform-\(getpid())-\(triple).o").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        guard case .success = AOTLowering.object(facts: Array(text.utf8), flags: 0, triple: triple, to: path, library: library) else { return nil }
        let d = try #require(FileManager.default.contents(atPath: path))
        let b = [UInt8](d)
        func u32(_ o: Int) -> UInt32 { UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24 }
        var at = 32
        for _ in 0..<Int(u32(16)) {
            if u32(at) == 0x32 { return u32(at + 8) }  // LC_BUILD_VERSION
            at += Int(u32(at + 4))
        }
        return 0
    }
    #expect(try platform("arm64-apple-macos15.0") == 1)
    #expect(try platform("arm64-apple-ios18.0") == 2)
    #expect(try platform("arm64-apple-ios18.0-simulator") == 7)
    #expect(try platform("arm64-apple-tvos18.0-simulator") == 8, "a triple Cranelift knows and Kajo has no product for still lowers")
    let path = NativeTest.directory.appendingPathComponent("platform-\(getpid())-bad.o").path
    guard case .failure(let e) = AOTLowering.object(facts: Array(text.utf8), flags: 0, triple: "arm64-apple-nosuchos1.0", to: path, library: library) else {
        Issue.record("an unknown system lowered"); return
    }
    #expect(e.reason.contains("no code generator for arm64-apple-nosuchos1.0"), "\(e.reason)")
}

/// The Release module's part 4: where `kajo aot` finds the lowering, in
/// order: the library `KAJO_LOWER_LIB` names, the lowering linked into the
/// executable, the library beside it or in its `.build`; when none, the
/// refusal names every place it looked (an installed `kajo` reached
/// through a symbolic link names the link's target's directory).
@Test func theLoweringIsFoundLinkedInOrBesideAndItsRefusalNamesWhereItLooked() throws {
    let dir = NativeTest.directory.appendingPathComponent("entry-\(getpid())")
    let bin = dir.appendingPathComponent("Kajo.app/Contents/Helpers"), links = dir.appendingPathComponent("usr-local-bin")
    for d in [bin, links] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    defer { try? FileManager.default.removeItem(at: dir) }
    let exe = bin.appendingPathComponent("kajo").path, link = links.appendingPathComponent("kajo").path
    FileManager.default.createFile(atPath: exe, contents: Data())
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: exe)
    let beside = bin.appendingPathComponent(AOTLowering.libraryName).path
    #expect(AOTLowering.entry(environment: [:], executable: link, linked: false) == nil)
    let why = AOTLowering.notFound(environment: [:], executable: link)
    print("part4 refusal: \(why)")
    #expect(why.contains("not linked into this kajo") && why.contains(beside) && !why.contains(links.path))
    #expect(AOTLowering.entry(environment: [:], executable: link, linked: true) == .linked)
    FileManager.default.createFile(atPath: beside, contents: Data())
    #expect(AOTLowering.entry(environment: [:], executable: link, linked: false) == .library(beside))
    #expect(AOTLowering.entry(environment: [:], executable: link, linked: true) == .linked, "linked in comes before a library beside")
    #expect(AOTLowering.entry(environment: ["KAJO_LOWER_LIB": beside], executable: link, linked: true) == .library(beside),
            "KAJO_LOWER_LIB comes first")
    #expect(AOTLowering.entry(environment: ["KAJO_LOWER_LIB": "/nonexistent/lib"], executable: link, linked: true) == nil)
    #expect(AOTLowering.notFound(environment: ["KAJO_LOWER_LIB": "/nonexistent/lib"], executable: link).contains("/nonexistent/lib"))
    // The test bundle links nothing of the lowering.
    #expect(!AOTLowering.isLinkedIn)
}

/// Part 5 (docs/modules/cranelift-release-part-5.md): the removed
/// producer's options and `--producer` are refused, each with a line
/// that names the two ways on; `--full` and the subset rule are taken.
@Test func theRemovedOptionsAndTheProducerAreRefused() {
    for a in AOTOptions.removedOptions + ["--producer"] {
        guard case .failure(let e) = AOTOptions.parse(["--full", a, "x"]) else {
            Issue.record("\(a) was taken")
            continue
        }
        #expect(e.reason.hasPrefix(a == "--producer" ? "--producer is gone: kajo aot has one producer" : "\(a) was an option of"), "\(a): \(e)")
        #expect(e.reason.contains("KAJO_NATIVE=NO") && e.reason.contains("kajo new"), "\(a): \(e)")
    }
    if case .success(let (_, rest)) = AOTOptions.parse(["--full", "--subset", "callees", "--no-subset", "--no-lower-verify"]) {
        #expect(rest == ["--no-lower-verify"])
    } else { Issue.record("the lowering's own options were refused") }
}

/// Review F2's other paths that no test forced under the lowering, each
/// run interpreted and under the lowering, the same answer or the same
/// error from both (the other producer's arm went in part 5): a non-Boolean jump and a slot
/// read and a slot write past a shrunk receiver (`fail`), a primitive that
/// fails into its method's body (the primitive activation's frame), an
/// extended push and an extended send (`ext`), a block activated with the
/// wrong argument count (the block activation's fallback).
@Test func theSlowPathsNoTestForcedAgreeNatively() throws {
    var lits = ""
    for i in 0..<300 { lits += "  push_lit \(1000 + i)\n  pop\n" }
    let src = """
    class P Object 3
    class Q Object 1
    method UndefinedObject notBoolean temps=0
      push_int 3
      jump_if_true yes
      push_int 1
      return_top
    yes:
      push_int 2
      return_top
    end
    method P shrinkAndRead temps=0
      push_self
      push_lit @Q
      send basicNew 0
      send become: 1
      pop
      push_ivar 2
      return_top
    end
    method UndefinedObject read temps=0
      push_lit @P
      send basicNew 0
      send shrinkAndRead 0
      return_top
    end
    method UndefinedObject gat: temps=0 prim=14
      push_int 99
      return_top
    end
    method UndefinedObject primFails temps=0
      push_nil
      push_int 0
      send gat: 1
      push_nil
      push_int 1
      send gat: 1
      pop
      return_top
    end
    method UndefinedObject id: temps=0
      push_temp 0
      return_top
    end
    method UndefinedObject extended temps=0
    \(lits)  push_nil
      push_lit 1299
      send id: 1
      return_top
    end
    method BlockClosure value temps=0
      push_int 55
      return_top
    end
    method UndefinedObject wrongCount temps=0
      push_closure one 0
      value
      return_top
    block one args=1 copied=0 temps=0
      push_temp 0
      block_return
    end
    """
    let cases: [(String, String)] = [("notBoolean", "mustBeBoolean"), ("read", "invalidSlotAccess"), ("primFails", "99"),
                                     ("extended", "1299"), ("wrongCount", "55")]
    for native in [false, true] {
        let h = try Harness(src)
        defer { h.destroy() }
        if native {
            let r = h.interpreter.bind(native: try NativeTest.module(for: h.image))
            #expect(r.refused == nil && r.bound == r.methods, "\(r)")
        }
        for (selector, want) in cases {
            let got: String
            switch h.run(selector, []) {
            case .success(let v): got = v.isSmallInteger ? "\(v.smallIntegerValue)" : "\(v)"
            case .failure(let e): got = "\(e.kind)"
            }
            #expect(got == want, "\(selector) \(native ? "natively" : "interpreted"): \(got)")
        }
        if native { #expect(h.interpreter.nativeCounters.nativeSends > 0) }
    }
}

/// The activation's overflow path from a native send and the block
/// activation's room check: recursion through a send and a block, deep
/// enough that the stack grows under native frames.
@Test func theStackGrowsUnderNativeFramesThroughSendsAndBlocks() throws {
    let src = """
    method UndefinedObject down: temps=0
      push_temp 0
      push_int 0
      eq
      jump_if_false more
      push_int 0
      return_top
    more:
      push_nil
      push_closure step 1
      push_temp 0
      push_int 1
      sub
      value1
      push_int 1
      add
      return_top
    block step args=1 copied=1 temps=0
      push_temp 1
      push_temp 0
      send down: 1
      block_return
    end
    """
    let rt = try Runtime(src, background: 1, native: true)
    let p = rt.spawn("down:", [Oop(smallInteger: 20000)])
    #expect(rt.waitAllTerminated())
    #expect(rt.result(p) == 20000)
    #expect(rt.vm.counters.stackGrowths > 0 && rt.vm.nativeCounters.nativeSends > 10000, "\(rt.vm.counters.stackGrowths) growths")
    rt.stop()
}

/// Review F6 beside `native-cc`'s check: the inline store is an `stlr`
/// (Cranelift's seq_cst store on arm64) and its broken variant, a plain
/// store, has none. Counted on the object's words (arm64's encodings, any
/// registers), so it reads the same on Linux.
@Test func theInlineStoreIsAReleaseStoreAndItsBrokenVariantIsNot() throws {
    let src = """
    class Cell Object 2
    method Cell put: temps=0
      push_temp 0
      store_ivar 1
      push_self
      return_top
    end
    """
    let rt = try Runtime(src, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let library = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    func words(_ options: AOTOptions) throws -> (stlr: Int, ldar: Int) {
        let out = NativeTest.directory.appendingPathComponent("stlr-\(getpid())-\(options.brokenLowerPlainStore).o").path
        defer { try? FileManager.default.removeItem(atPath: out) }
        let infos = rt.image.nativeMethodInfos()
        if case .failure(let e) = AOTLowering.object(infos, nilOop: rt.image.nilObject.raw, trueOop: rt.image.trueObject.raw,
                                                    falseOop: rt.image.falseObject.raw, specialSelectors: rt.image.nativeSpecialSelectors,
                                                    options: options, to: out, library: library) {
            throw NativeTest.CompileError(description: "\(e)")
        }
        let bytes = [UInt8](try Data(contentsOf: URL(fileURLWithPath: out)))
        var stlr = 0, ldar = 0
        for i in stride(from: 0, to: bytes.count - 3, by: 4) {
            let w = UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16 | UInt32(bytes[i + 3]) << 24
            if w & 0xFFFF_FC00 == 0xC89F_FC00 { stlr += 1 }
            if w & 0xFFFF_FC00 == 0xC8DF_FC00 { ldar += 1 }
        }
        return (stlr, ldar)
    }
    var o = NativeTest.options
    o.subset = nil
    let whole = try words(o)
    o.brokenLowerPlainStore = true
    let broken = try words(o)
    print("lowering stores: stlr=\(whole.stlr) ldar=\(whole.ldar); plain-store variant stlr=\(broken.stlr) ldar=\(broken.ldar)")
    #expect(whole.stlr > 0 && whole.ldar >= whole.stlr)
    #expect(broken.stlr == 0 && broken.ldar == whole.ldar)
}

/// The size part (docs/modules/cranelift-release-size.md): a send in a cold
/// function is one tail call of the shared `k_send`. With the hot function
/// after a special send turned off, the code after `\\` continues in the
/// cold function and its first send goes through the helper; the second
/// send, after the first one's return, is in a hot function. Interpreted,
/// with the helper and without it, every run answers 2 and counts the same
/// sends; the helper's broken variant (`brokenLowerHelperNoCount`, a helper
/// that does not count its send) reads one send fewer a run, and the same
/// variant with the helper off changes nothing, so the send it loses is the
/// helper's.
@Test func theColdSendHelperCountsItsSendsAndItsBrokenVariantDoesNot() throws {
    let src = """
    method UndefinedObject one temps=0
      push_int 1
      return_top
    end
    method UndefinedObject r: temps=0
      push_temp 0
      push_int 5
      mod
      pop
      push_self
      send one 0
      push_self
      send one 0
      add
      return_top
    end
    """ + runOf(" push_int 0\n return_top")
    let runs = 10
    func sends(_ lowered: (helper: Bool, broken: Bool)?) throws -> (UInt64, [Int64]) {
        let h = try Harness(src)
        defer { h.destroy() }
        if let lowered {
            var o = NativeTest.options
            o.lowerHotSpecial = false
            o.lowerColdSendHelper = lowered.helper
            o.brokenLowerHelperNoCount = lowered.broken
            let r = h.interpreter.bind(native: try NativeTest.lowered(for: h.image, options: o))
            #expect(r.refused == nil && r.bound == r.methods, "\(r)")
        }
        let before = h.interpreter.counters.sends
        var answers: [Int64] = []
        for _ in 0..<runs { answers.append(try h.value("r:", [17])) }
        return (h.interpreter.counters.sends - before, answers)
    }
    let (interpreted, ia) = try sends(nil)
    let (helper, ha) = try sends((true, false))
    let (inline, na) = try sends((false, false))
    let (broken, ba) = try sends((true, true))
    let (brokenOff, boa) = try sends((false, true))
    print("cold send helper: sends interpreted \(interpreted), helper \(helper), inline \(inline), broken variant \(broken), broken variant with the helper off \(brokenOff)")
    #expect(Set(ia + ha + na + ba + boa) == [2])
    #expect(helper == interpreted && inline == interpreted && brokenOff == interpreted)
    #expect(broken == interpreted - UInt64(runs), "the broken variant counts \(broken) of \(interpreted)")
}

/// Part 5 (docs/modules/cranelift-release-part-5.md), the store table: the
/// lowering names each store's purpose and `scripts/store-check.awk`, the
/// check `native-cc` runs, finds a row for every store of the object and a
/// stlr for every heap store. Its broken variant, the inline store as a
/// plain store, fails the check with a line that names the store.
@Test(.notOnLinux("LoweringTests.theStoreTableNamesEveryStoreAndAPlainHeapStoreFails"))
func theStoreTableNamesEveryStoreAndAPlainHeapStoreFails() throws {
    let src = """
    class Cell Object 2
    method Cell put: temps=0
      push_temp 0
      store_ivar 1
      push_self
      return_top
    end
    """
    let rt = try Runtime(src, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let library = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    let awk = root.appendingPathComponent("scripts/store-check.awk").path
    func check(_ options: AOTOptions) throws -> [String] {
        let out = NativeTest.directory.appendingPathComponent("stores-\(getpid())-\(options.brokenLowerPlainStore).o").path
        defer {
            try? FileManager.default.removeItem(atPath: out)
            try? FileManager.default.removeItem(atPath: out + ".stores")
            try? FileManager.default.removeItem(atPath: out + ".s")
        }
        let infos = rt.image.nativeMethodInfos()
        if case .failure(let e) = AOTLowering.object(infos, nilOop: rt.image.nilObject.raw, trueOop: rt.image.trueObject.raw,
                                                    falseOop: rt.image.falseObject.raw, specialSelectors: rt.image.nativeSpecialSelectors,
                                                    options: options, to: out, library: library) {
            throw NativeTest.CompileError(description: "\(e)")
        }
        let (rc, dis) = NativeTest.run("/usr/bin/otool", ["-tV", out])
        #expect(rc == 0)
        try dis.write(toFile: out + ".s", atomically: true, encoding: .utf8)
        let (arc, lines) = NativeTest.run("/usr/bin/awk", ["-f", awk, out + ".stores", out + ".s"])
        #expect(arc == 0)
        return lines.split(separator: "\n").map(String.init)
    }
    var o = NativeTest.options
    o.subset = nil
    o.lowerStoreTable = true
    let whole = try check(o)
    o.brokenLowerPlainStore = true
    let broken = try check(o)
    print("store table: \(whole.last ?? "-"); plain-store variant: \(broken.last ?? "-") \(broken.first ?? "-")")
    #expect(whole.count == 1 && whole[0].hasPrefix("stores=") && whole[0].contains(" norow=0 plainheap=0") && !whole[0].contains(" heap=0 "),
            "\(whole)")
    #expect(broken.contains { $0.hasPrefix("FAIL heap store not a stlr: kn_") && $0.contains("\tstr\t") }, "\(broken)")
    #expect(broken.last?.contains(" plainheap=0") == false, "\(broken)")
}

/// Inlined sends, part 3, step 0, item 3 (docs/modules/inlined-sends.md):
/// the store table of code made under the compile thread's flags (the
/// forms, the special sends, inlining), which no gate read before: a
/// caller whose `x:` (a `store_ivar`) is inlined and whose `at:put:` is the
/// form, its facts as the compile thread writes them (the guessed callee in
/// `inline` lines, the image's special selectors), lowered by the object
/// front with the store table on. Every store has its row and every heap
/// store is a stlr; the JIT's flags add heap stores to the plain flags'
/// (the inlined body's and the form's). Its broken variant
/// (`LOWER_BROKEN_FORM_PLAIN_STORE`) makes those two plain stores and the
/// check names them in the caller's functions.
@Test(.notOnLinux("LoweringTests.theStoreTableOfTheCompileThreadsShapesNamesEveryStore"))
func theStoreTableOfTheCompileThreadsShapesNamesEveryStore() throws {
    let src = """
    class SCell Object 2
    method SCell x: temps=0
      push_temp 0
      store_ivar 0
      push_self
      return_top
    end
    method UndefinedObject sloop:cell:array: temps=1
      push_int 0
      store_temp 3
    again:
      push_temp 3
      push_temp 0
      lt
      jump_if_false done
      push_temp 1
      push_temp 3
      send x: 1
      pop
      push_temp 2
      push_int 1
      push_temp 3
      at_put
      pop
      push_temp 3
      push_int 1
      add
      store_temp 3
      jump again
    done:
      push_temp 3
      return_top
    end
    """
    // Part 4, step 0, item 1: a primitive method with a form and a method
    // with `class_of` and `push_new_array`, so that the JIT's every flag
    // (the primitive and the exec forms too) has code in the object.
    let src4 = src + """

    method Object pByteAt: temps=0 prim=132
      push_int -1
      return_top
    end
    method UndefinedObject sclass:n: temps=0
      push_temp 0
      class_of
      pop
      push_temp 1
      push_closure sb 1
      pop
      push_new_array 3
      return_top
    block sb args=0 copied=1 temps=0
      push_temp 0
      block_return
    end
    method Object pNew temps=0 prim=4
      push_nil
      return_top
    end
    method Object pNew: temps=0 prim=3
      push_nil
      return_top
    end
    """
    let rt = try Runtime(src4, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let library = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    let awk = root.appendingPathComponent("scripts/store-check.awk").path
    let infos = rt.image.nativeMethodInfos()
    #expect(infos.contains { $0.primitive == 132 })
    let caller = try #require(infos.first { $0.name.hasSuffix("sloop:cell:array:") })
    let callee = try #require(infos.first { $0.name.hasSuffix("SCell>>x:") })
    let facts = nativeFactsText(infos, nilOop: rt.image.nilObject.raw, trueOop: rt.image.trueObject.raw,
                                falseOop: rt.image.falseObject.raw, inlines: [caller.oop: [callee]],
                                specials: rt.image.specialSelectors.map(\.raw))
    var o = NativeTest.options
    o.subset = nil
    o.lowerStoreTable = true
    let plain = AOTLowering.flags(o)
    let jit = plain | nativeLowerInline | nativeLowerSpecialForms | nativeLowerSpecialSends | nativeLowerPrimForms | nativeLowerExecForms
    func check(_ flags: UInt64, _ tag: String) throws -> [String] {
        let out = NativeTest.directory.appendingPathComponent("jit-stores-\(getpid())-\(tag).o").path
        defer {
            try? FileManager.default.removeItem(atPath: out)
            try? FileManager.default.removeItem(atPath: out + ".stores")
            try? FileManager.default.removeItem(atPath: out + ".s")
        }
        if case .failure(let e) = AOTLowering.object(facts: Array(facts.utf8), flags: flags, to: out, library: library) {
            throw NativeTest.CompileError(description: "\(e)")
        }
        let (rc, dis) = NativeTest.run("/usr/bin/otool", ["-tV", out])
        #expect(rc == 0)
        try dis.write(toFile: out + ".s", atomically: true, encoding: .utf8)
        let (arc, lines) = NativeTest.run("/usr/bin/awk", ["-f", awk, out + ".stores", out + ".s"])
        #expect(arc == 0)
        return lines.split(separator: "\n").map(String.init)
    }
    func heap(_ l: [String]) -> Int { Int(l.last?.split(separator: " ").first { $0.hasPrefix("heap=") }?.dropFirst(5) ?? "") ?? -1 }
    let without = try check(plain, "plain")
    let with = try check(jit, "jit")
    let broken = try check(jit | nativeLowerBrokenFormPlainStore, "broken")
    print("jit store table: plain flags \(without.last ?? "-"); the JIT's \(with.last ?? "-"); broken variant \(broken.last ?? "-") "
          + "\(broken.filter { $0.hasPrefix("FAIL") }.count) FAIL lines, the first \(broken.first ?? "-")")
    #expect(with.count == 1 && with[0].contains(" norow=0 plainheap=0"), "\(with)")
    #expect(heap(with) >= heap(without) + 2, "the JIT's flags made no more heap stores: \(without.last ?? "-") \(with.last ?? "-")")
    #expect(broken.contains { $0.hasPrefix("FAIL heap store not a stlr: kn_") && $0.contains("\tstr\t") }, "\(broken)")
    #expect(broken.last?.contains(" plainheap=0") == false && without.last?.contains(" plainheap=0") == true, "\(broken)")
    // Part 4: with the allocation forms (a closure, primitives 4 and 3) the
    // allocations' stores have their rows, are plain, and each state word
    // is stored last; the broken variant that stores it first fails the
    // order.
    let alloc = jit | nativeLowerAllocForms | nativeLowerAllocPrims
    let with4 = try check(alloc, "alloc")
    let stateFirst = try check(alloc | nativeLowerBrokenAllocStateFirst, "state-first")
    func field(_ l: [String], _ k: String) -> Int { Int(l.last?.split(separator: " ").first { $0.hasPrefix(k + "=") }?.dropFirst(k.count + 1) ?? "") ?? -1 }
    print("jit store table, part 4: \(with4.last ?? "-"); state word first: \(stateFirst.last ?? "-") \(stateFirst.first { $0.hasPrefix("FAIL") } ?? "-")")
    #expect(with4.count == 1 && with4[0].contains(" norow=0 plainheap=0") && field(with4, "order") == 0, "\(with4)")
    #expect(field(with4, "state") >= 3 && field(with4, "alloc") >= 4 * field(with4, "state"), "\(with4)")
    #expect(stateFirst.contains { $0.hasPrefix("FAIL state word stored with no allocation open") } && field(stateFirst, "order") > 0, "\(stateFirst)")
}

/// Inlined sends, part 4, step 0, item 1: the store table's purposes for an
/// allocation's stores (4 the nursery's state, 5 a fresh body, 6 a fresh
/// header, 7 a fresh state word) and `scripts/store-check.awk`'s rules for
/// them, on a fixture (a table and a disassembly written here): the VM's
/// order (the nursery's two words, the body, the header, the state word
/// last) passes; the state word first, a body store after the state word,
/// an allocation left open and a stlr among them each fail with a line.
@Test
func theStoreCheckReadsAnAllocationsOrder() throws {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<4 { root.deleteLastPathComponent() }
    let awk = root.appendingPathComponent("scripts/store-check.awk").path
    func check(_ name: String, _ purposes: [Int], op: (Int) -> String = { _ in "str" }) throws -> [String] {
        let dir = NativeTest.directory.appendingPathComponent("store-order-\(getpid())-\(name)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var table = "", dis = "/fixture.o:\n(__TEXT,__text) section\n_kn_alloc:\n"
        for (i, p) in purposes.enumerated() {
            table += "kn_alloc \(i * 4) \(i * 4 + 4) \(p)\n"
            dis += String(format: "%016x", i * 4) + "\t\(op(i))\tx1, [x0, #0x\(String(i * 8, radix: 16))]\n"
        }
        dis += String(format: "%016x", purposes.count * 4) + "\tret\n"
        try table.write(to: dir.appendingPathComponent("t.stores"), atomically: true, encoding: .utf8)
        try dis.write(to: dir.appendingPathComponent("t.s"), atomically: true, encoding: .utf8)
        let (rc, lines) = NativeTest.run("/usr/bin/awk", ["-f", awk, dir.appendingPathComponent("t.stores").path, dir.appendingPathComponent("t.s").path])
        #expect(rc == 0)
        return lines.split(separator: "\n").map(String.init)
    }
    let vmOrder = try check("vm", [4, 4, 5, 5, 5, 6, 7, 4, 4, 5, 6, 7])
    let stateFirst = try check("state-first", [7, 4, 4, 5, 5, 6])
    let bodyAfter = try check("body-after", [4, 4, 5, 6, 7, 5])
    let open = try check("open", [4, 4, 5, 6])
    let release = try check("release", [4, 4, 5, 6, 7], op: { $0 == 6 - 2 ? "stlr" : "str" })
    for (n, l) in [("vm", vmOrder), ("state-first", stateFirst), ("body-after", bodyAfter), ("open", open), ("release", release)] {
        print("store order \(n): \(l.last ?? "-") \(l.first { $0.hasPrefix("FAIL") } ?? "")")
    }
    #expect(vmOrder.count == 1 && vmOrder[0].hasSuffix(" alloc=10 state=2 order=0") && vmOrder[0].contains(" norow=0 plainheap=0 "), "\(vmOrder)")
    #expect(stateFirst.contains { $0.hasPrefix("FAIL state word stored with no allocation open") }, "\(stateFirst)")
    #expect(bodyAfter.contains { $0.hasPrefix("FAIL allocation store after its state word") }, "\(bodyAfter)")
    #expect(open.contains { $0.hasPrefix("FAIL allocation stores with no state word after them") }, "\(open)")
    #expect(release.contains { $0.hasPrefix("FAIL allocation store not plain") }, "\(release)")
}

/// The relocation tests' program and `setPair:`, which stores 7 and 8 into
/// its argument with `x:y:` (two `store_ivar`).
let conflictSrc = relocSrc + """
method UndefinedObject setPair: temps=0
  push_temp 0
  push_int 7
  push_int 8
  send x:y: 2
  pop
  push_int 0
  return_top
end
"""

/// One `setPair:` on `kept(0)` run natively on worker 1 while the test
/// holds that object RELOCATING (the relocation tests' step functions, its
/// copy made), and the switch published 20 ms later. Answers the two slots
/// after, the lowering's conflicts and the stores the VM redid.
func storeIvarNativelyDuringRelocating(_ options: AOTOptions = NativeTest.options) throws -> (x: Oop, y: Oop, conflicts: UInt64, redone: UInt64) {
    let module = try moduleLowered(from: conflictSrc, options: options)
    let rt = try Runtime(conflictSrc, background: 1, heapBlocks: 2048, start: false, configure: { c in
        c.nursery.bytes = 1 << 20
        c.nursery.age = 1
        c.marking.markerThread = false
        c.relocation.testSwitches.manualRelocation = true
    }, native: false, module: module)
    rt.sparseCycle()
    let a = rt.kept(0)
    let p = rt.spawn("setPair:", [a])
    guard let step = rt.vm.stepBegin(a) else {
        Issue.record("the CAS failed")
        rt.stop()
        return (.none, .none, 0, 0)
    }
    rt.vm.stepCopy(step)
    let vm = rt.vm
    let done = Flag()
    let t = TestThread {
        while vm.liveProcessCount > 0 { _ = vm.runOneSlice(worker: 1) }
        done.set()
    }
    if !options.brokenLowerNoConflict {
        // Nothing may stop the world while the step holds `a` RELOCATING;
        // the store spins in the conflict's slow path until the switch.
        usleep(20_000)
        #expect(!done.isSet)
    } else {
        t.join()
    }
    rt.vm.stepSwitch(step)
    if !options.brokenLowerNoConflict { t.join() }
    #expect(rt.result(p) == 0)
    vm.release(p)
    let r = (rt.image.om.load(a, 0), rt.image.om.load(a, 1), vm.nativeCounters.storeConflicts,
             vm.mutatorRelocationCounters(1).storesRedone)
    rt.noFailures()
    rt.stop()
    return r
}

/// Part 5 (docs/modules/cranelift-release-part-5.md), the conflict half of
/// the lowering's inline store (decision 82: reached by no test): a native
/// `store_ivar` into an object the relocator holds RELOCATING after its
/// copy fails its post-store check, waits in the slow path for the switch
/// and lands in the new body. The broken variant (the check left out)
/// stores into the old body; the slot reads as before the store.
@Test func aLoweredStoreIntoARelocatingObjectTakesTheConflictsSlowPath() throws {
    let whole = try storeIvarNativelyDuringRelocating()
    print("conflict half: x=\(whole.x) y=\(whole.y) nativeStoreConflicts=\(whole.conflicts) storesRedone=\(whole.redone)")
    #expect(whole.x == Oop(smallInteger: 7) && whole.y == Oop(smallInteger: 8))
    #expect(whole.conflicts == 1 && whole.redone == 1, "conflicts \(whole.conflicts) redone \(whole.redone)")
    var o = NativeTest.options
    o.brokenLowerNoConflict = true
    let broken = try storeIvarNativelyDuringRelocating(o)
    print("conflict half, broken variant (no post-store check): x=\(broken.x) y=\(broken.y) nativeStoreConflicts=\(broken.conflicts) storesRedone=\(broken.redone)")
    #expect(broken.conflicts == 0)
    #expect(broken.x != Oop(smallInteger: 7), "the store into the old body went unnoticed: x=\(broken.x)")
}
