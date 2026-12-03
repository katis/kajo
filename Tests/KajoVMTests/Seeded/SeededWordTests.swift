#if KAJO_SEEDED
// The VM words' points (docs/modules/seeded-points.md, part 2): the taken
// words (`Sources/KajoVM/Workers/VMWords.swift`) are scheduling points of
// kind `word` in the seeded build; `atomicPoints` off turns them off with
// the heap words', `vmWordPoints` off turns off only them, and a seed
// still decides the run. Compiled only in the seeded build. These tests
// cannot fail on the starting commit, which has no such point: their
// evidence is the variants of SeededVariantTests.

import Foundation
import Testing
@testable import KajoVM

@Suite struct SeededWordTests {
    /// The smallest VM passes points of kind `word` with the default
    /// options, none with `vmWordPoints` off, and none of either kind with
    /// `atomicPoints` off.
    @Test func theOptionsTurnTheWordPointsOff() {
        var off = SeededOptions()
        off.atomicPoints = false
        var wordsOff = SeededOptions()
        wordsOff.vmWordPoints = false
        let on = smallestVM(seed: 1)
        let a = smallestVM(seed: 1, options: off)
        let w = smallestVM(seed: 1, options: wordsOff)
        for (name, o) in [("on", on), ("atomicPoints off", a), ("vmWordPoints off", w)] {
            print("seeded words options=\(name) \(o.line) word=\(o.count(.word)) atomic=\(o.count(.atomic))"
                  + " failure=\(o.failure != nil) ok=\(o.value?.ok ?? false)")
            #expect(o.failure == nil && o.value?.ok == true, "\(name): \(o.failure ?? "\(o.value?.failures ?? [])")")
        }
        #expect(on.count(.word) > 0 && on.count(.atomic) > 0)
        #expect(a.count(.word) == 0 && a.count(.atomic) == 0)
        #expect(w.count(.word) == 0 && w.count(.atomic) > 0)
    }

    /// The same seed is the same run (steps and hash) twice, with the word
    /// points on and with them off.
    @Test func aSeedIsTheSameRunWithAndWithoutTheWordPoints() {
        var wordsOff = SeededOptions()
        wordsOff.vmWordPoints = false
        for seed in UInt64(1)...3 {
            let a = smallestVM(seed: seed), b = smallestVM(seed: seed)
            let c = smallestVM(seed: seed, options: wordsOff), d = smallestVM(seed: seed, options: wordsOff)
            print("seeded words seed=\(seed) on: \(a.line) \(b.line) off: \(c.line) \(d.line)")
            #expect(a.steps == b.steps && a.hash == b.hash)
            #expect(c.steps == d.steps && c.hash == d.hash)
            #expect(a.count(.word) == b.count(.word) && c.count(.word) == 0)
        }
    }
}
#endif
