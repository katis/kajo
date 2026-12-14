import Foundation
import Testing
@testable import KajoVM

// Inlined sends, part 1b, step 0, item 2 (docs/modules/inlined-sends.md,
// "Part 1b as revised after part 1a"): an index from a dependency to the
// bound methods that name it, written and cut with the groups'
// dependencies. By hand (`KAJO_DEP_INDEX_MEASURE=1`): the death pass's walk
// with 3560 bound methods of four dependencies each (made up, in a host
// stop; decision 89's walk of the bound list itself was 9.3 µs for 3560),
// and the dependents of 1000 forwarded dependencies by the index and by
// part 1a's scan. The correctness of the index is the verifier's (its new
// row: the index agrees with the side table) under DependencyTests.
@Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_DEP_INDEX_MEASURE"] != nil))
func theDependencyWalksWithAnIndexByHand() throws {
    let rt = try depRuntime()
    rt.publishAll()
    for _ in 0..<5 {
        let r = rt.vm.measureDepWalks(groups: 3560, each: 4, forwards: 1000, rounds: 9)
        let d = r.death.sorted(), ds = r.deathScan.sorted()
        func us(_ ns: UInt64) -> String { String(format: "%.1f", Double(ns) / 1000) }
        print("dep-index groups=3560 each=4 deathWalkMedianUs=\(us(d[d.count / 2])) deathWalkMaxUs=\(us(d.last!)) indexKeysWalkMedianUs=\(us(ds[ds.count / 2])) forwards=1000 indexUs=\(us(r.index)) scanUs=\(us(r.scan))")
    }
    rt.stop()
}
