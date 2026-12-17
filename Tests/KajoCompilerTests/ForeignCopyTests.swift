// Calling C, part 2, part 2 (docs/modules/ffi-buffers.md): the copies. Every
// size from 0 to 130 and around each threshold (the stack arena's 1024
// bytes, 8 KiB where a ByteArray is old at birth, 32 760 and 32 761 where it
// becomes a run, the edges of one chunk of 256 KiB), in and back, every byte compared:
// `FT check:` reads a ByteArray argument (in), `FT fill:` an InOutBytes
// (in, then C writes every byte and Kajo reads each back), `FT strlen:` a
// CString, and two buffers in one call (the second past the arena). Plain,
// under the `scavenge` stress with eight workers each running the list,
// and with a marking cycle at every scavenge relocating at every cycle on
// eight workers.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// The sizes the copies are checked at.
/// (Past 32 760 bytes a buffer that is not read-only is a run and passed
/// where it lies, part 3's test; the sizes past it here are the edge, one
/// of 64 KiB and the edges of one chunk.)
/// Under the sanitizer each edge keeps its neighbours and the long runs
/// between edges go: in the loaded sanitizer gate the full list took 1949 s
/// of an interpreted loop's CPU beside the shard's protocol tests, two of
/// which then got no reply in 60 s (the second and third tiers of this
/// part). Every edge the copies have (0, the stack arena's 1024, a block's
/// 8192, the run threshold 32 760, a chunk's 262 144) is still crossed.
let foreignCopySizes: [Int] = compilerTestsUnderThreadSanitizer
    ? Array(0...20) + [63, 64, 65, 127, 128, 129] + Array(1020...1028) + Array(8188...8196) + Array(32756...32765)
        + [65_536, 262_143, 262_144, 262_145]
    : Array(0...130) + Array(1000...1040) + Array(8184...8200) + Array(32750...32770)
        + [65_536, 262_143, 262_144, 262_145]

/// The Kajo loop over `sizes`: the bytes found wrong, in and back.
func foreignCopyExpression(_ sizes: [Int]) -> String {
    let list = sizes.map(String.init).joined(separator: " ")
    return """
    | bad | bad := 0.
    #(\(list)) do: [:n | | b a s |
        s := (n \\\\ 200) + 1.
        b := ByteArray new: n. 1 to: n do: [:i | b at: i put: (s + i - 1) \\\\ 256].
        bad := bad + (FT check: b n: n seed: s).
        bad := bad + (FT fill: b n: n seed: s spin: 0).
        1 to: n do: [:i | (b at: i) = ((s + i) \\\\ 256) ifFalse: [bad := bad + 1]].
        (FT strlen: (String new: n withAll: $a)) = n ifFalse: [bad := bad + 1].
        a := ByteArray new: 600. 1 to: 600 do: [:i | a at: i put: (7 + i - 1) \\\\ 256].
        1 to: n do: [:i | b at: i put: (s + i - 1) \\\\ 256].
        bad := bad + (FT fill: a n: 600 seed: 7 and: b n: n seed: s).
        1 to: 600 do: [:i | (a at: i) = ((7 + i) \\\\ 256) ifFalse: [bad := bad + 1]].
        1 to: n do: [:i | (b at: i) = ((s + i) \\\\ 256) ifFalse: [bad := bad + 1]].
        50 timesRepeat: [Array new: 300]].
    bad
    """
}

/// The sizes each of eight Processes checks under a stress: every
/// threshold's edges, fewer of the small ones.
let foreignStressSizes: [Int] = Array(0...40) + Array(1016...1032) + Array(8190...8194) + [32_760, 32_761]

/// `fev` with a longer bound and a margin (the stress runs).
func fevLong(_ vm: ShellVM, _ expr: String, margin: String) throws -> String {
    let src = "[[\(expr)] value printString] on: Error do: [:e | 'error: ' , e messageText]"
    let p = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(src)], main: false))
    defer { vm.release(p) }
    #expect(drive(vm, seconds: 600, margin: margin) { vm.state(of: p) == .terminated })
    if let f = vm.failure(of: p) { return "failure: \(f)" }
    guard case .string(let s)? = vm.result(of: p) else { return "no answer" }
    return s
}

enum CopyStress: String, CaseIterable, Sendable { case plain, scavenge, everycycle }

@Suite(.serialized) struct ForeignCopyTests {
    @Test(arguments: CopyStress.allCases)
    func everySizeIsCopiedInAndBackWhole(_ stress: CopyStress) throws {
        let vm: ShellVM
        switch stress {
        case .plain: vm = try foreignShell()
        case .scavenge: vm = try foreignShell(workers: 8, stress: "scavenge")
        case .everycycle: vm = try foreignShell(workers: 8, relocationStress: "everycycle", markingStress: "cycle")
        }
        defer { _ = vm.close() }
        let one = foreignCopyExpression(stress == .plain ? foreignCopySizes : foreignStressSizes)
        let got: String
        if stress == .plain {
            got = try fevLong(vm, one, margin: "foreign.copies.plain")
        } else {
            // Eight Processes, each the stress list.
            got = try fevLong(vm, """
            | bad sem | bad := 0. sem := Semaphore new.
            1 to: 8 do: [:k | [bad := bad + ([\(one)] value). sem signal] fork].
            8 timesRepeat: [sem wait]. bad
            """, margin: "foreign.copies.\(stress)")
        }
        let moved = vm.vm.relocationCounters.objectsMoved
        let sizes = stress == .plain ? foreignCopySizes.count : foreignStressSizes.count
        print("foreign copies stress=\(stress) sizes=\(sizes) processes=\(stress == .plain ? 1 : 8) bad=\(got) relocated=\(moved)")
        #expect(got == "0", "\(stress): \(got)")
        if stress == .everycycle { #expect(moved > 0, "nothing was relocated") }
    }
}
