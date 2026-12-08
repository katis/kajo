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
