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
