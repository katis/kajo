import Foundation
import Testing
import KajoAOT
@testable import KajoVM

// The third review's small fixes, part 2, item 1 (interpreter.A2): the
// layout hash covers every layout fact the generated code relies on. The
// barrier word's place in the flag line is a constant of the layout (its
// value the VM's own `barrierWordIndex`), so moving it changes the hash and
// a module built before the move is refused at bind. The descriptor's
// mirrors are read back from the lowering's object
// (`theLoweringsDescriptorIsAtTheMirrorsOffsets`).

/// The constant is the distance the VM itself uses, and a change of it
/// changes the hash (the seam: the same hash over a changed list).
@Test func theLayoutHashCoversTheBarrierWordsPlace() throws {
    let c = NativeLayout.constants
    let i = try #require(c.firstIndex { $0.name == "FLAG_BARRIER_WORD" })
    let flag = makeFlagLine()
    defer { freeFlagLine(flag) }
    #expect(c[i].value == UInt64(barrierWord(flag) - flag), "the constant is not barrierWord's own distance")
    #expect(NativeLayout.hash(of: c) == NativeLayout.hash)
    var moved = c
    moved[i].value += 1
    #expect(NativeLayout.hash(of: moved) != NativeLayout.hash)
}

/// Part 5 (docs/modules/cranelift-release-part-5.md): the float counter's
/// offset (`W_NFLOATS`) is a layout constant, the worker's own field's
/// offset, and the hash covers it.
@Test func theLayoutHashCoversTheFloatCounter() throws {
    let c = NativeLayout.constants
    let i = try #require(c.firstIndex { $0.name == "W_NFLOATS" })
    #expect(c[i].value == NativeLayout.floatAnswersOffset)
    #expect(c.filter { $0.name == "W_NFLOATS" }.count == 1)
    var moved = c
    moved[i].value += 8
    #expect(NativeLayout.hash(of: moved) != NativeLayout.hash)
}

/// Inlined sends, part 1a, step 0: the descriptor's, a group record's and a
/// resume entry's offsets as Swift mirrors them are the fixture's
/// (`lower/record-offsets.txt`), which the lowering's own unit test
/// (`the_records_offsets_are_the_fixtures`) writes a record against.
@Test func theRecordOffsetsAreTheFixtures() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lower/record-offsets.txt")
    let text = try String(contentsOf: url, encoding: .utf8)
    var fixture: [String: Int] = [:]
    for l in text.split(separator: "\n") where !l.hasPrefix("#") && !l.isEmpty {
        let f = l.split(separator: " ")
        try #require(f.count == 2, "a fixture line: \(l)")
        fixture[String(f[0])] = Int(f[1])
    }
    let swift: [String: Int] = [
        "module.magic": ModuleOffset.magic, "module.version": ModuleOffset.version, "module.layout0": ModuleOffset.layout0,
        "module.layout1": ModuleOffset.layout1, "module.nilOop": ModuleOffset.nilOop, "module.trueOop": ModuleOffset.trueOop,
        "module.falseOop": ModuleOffset.falseOop, "module.groupCount": ModuleOffset.groupCount, "module.groups": ModuleOffset.groups,
        "module.resumeCount": ModuleOffset.resumeCount, "module.resume": ModuleOffset.resume, "module.enter": ModuleOffset.enter,
        "module.generated": ModuleOffset.generated, "module.declined": ModuleOffset.declined,
        "module.resumeBase": ModuleOffset.resumeBase, "module.unit": ModuleOffset.unit, "module.size": ModuleOffset.size,
        "group.h0": GroupOffset.h0, "group.h1": GroupOffset.h1, "group.activate": GroupOffset.activate, "group.cold": GroupOffset.cold,
        "group.rx": GroupOffset.rx, "group.depth": GroupOffset.depth, "group.codeLen": GroupOffset.codeLen,
        "group.unit": GroupOffset.unit, "group.stride": GroupOffset.stride,
        "resume.fn": ResumeOffset.fn, "resume.pc": ResumeOffset.pc, "resume.depth": ResumeOffset.depth,
        "resume.stride": ResumeOffset.stride,
    ]
    #expect(fixture == swift, "fixture \(fixture.sorted { $0.key < $1.key }) against Swift's mirrors")
}
