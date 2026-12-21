// Calling C, part 4c's follow-up (docs/modules/ffi-views-errno.md, "The
// follow-up"): a worker counts the buffers, spans and errno calls of its own
// calls on its own line, as it counts its calls since part 4b, and
// `VM.counters` adds every worker's to the VM's counters of the same names.
// Eight callers on eight workers, each making calls with a copied buffer, a
// buffer passed where it lies, a span and an `<errno>` binding: the VM's
// four counts rose by exactly the calls made. The broken variant
// `countersOneWorker` (`VM.counters` reads worker 0's line only) reads less.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// Eight callers forked at once, each making `calls` rounds of four calls (a
/// small ByteArray copied, a large one where it lies, a span of the small
/// one, an `<errno>` binding); answers the wrong answers' count.
func countedCallersExpression(calls: Int) -> String {
    """
    | done wrong |
    done := Array new: 8 withAll: 0.
    1 to: 8 do: [:k |
        [| bad small big sp |
         bad := 0.
         small := ByteArray new: 64 withAll: k. big := ByteArray new: 40000 withAll: k.
         sp := ByteSpan on: small from: 9 size: 16.
         1 to: \(calls) do: [:n |
            (FT sum: small n: 64) = (64 * k) ifFalse: [bad := bad + 1].
            (FT sum: big n: 16) = (16 * k) ifFalse: [bad := bad + 1].
            (FT sum: sp n: 16) = (16 * k) ifFalse: [bad := bad + 1].
            (FT setErrno: k) = -1 ifFalse: [bad := bad + 1]].
         done at: k put: bad + 1] fork].
    [(1 to: 8) allSatisfy: [:i | (done at: i) > 0]] whileFalse: [(Delay forMilliseconds: 1) wait].
    wrong := 0.
    1 to: 8 do: [:i | wrong := wrong + (done at: i) - 1].
    wrong
    """
}

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignCountsTests {
        /// The VM's counts of buffers passed where they lie and copied, of
        /// spans and of errno calls are exact over eight callers on eight
        /// workers, interpreted and under the hot JIT, the lock-free way and
        /// the mutex way; with the broken variant they read less.
        @Test(arguments: [false, true].flatMap { m in [(m, false, false), (m, true, false), (m, false, true), (m, true, true)] })
        func eightCallersBuffersSpansAndErrnoAreCountedExactly(mutexWay: Bool, broken: Bool, hot: Bool) throws {
            let bodyClock = BodyClock("ForeignCountsTests.eightCallersBuffersSpansAndErrnoAreCountedExactly.\(mutexWay).\(broken).\(hot)"); defer { bodyClock.end() }
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = mutexWay
            sw.countersOneWorker = broken
            let vm = try slotShell(sw, hot: hot, workers: 8)
            defer { _ = vm.close() }
            // Resolve each binding first.
            let first = try fev(vm, "(FT sum: (ByteArray new: 2 withAll: 1) n: 2) + (FT setErrno: 0)")
            #expect(first == "1", "the first calls answered \(first)")
            let calls = 2_000
            let c0 = vm.vm.counters
            let r = try fev(vm, countedCallersExpression(calls: calls))
            let c1 = vm.vm.counters
            func d(_ k: Counter) -> UInt64 { c1[k] &- c0[k] }
            let made = UInt64(8 * calls)
            print("foreign counts mutexWay=\(mutexWay) broken=\(broken) hot=\(hot) wrong=\(r) calls=\(d(.foreignCalls)) direct=\(d(.foreignDirect)) copied=\(d(.foreignCopied)) spans=\(d(.foreignSpans)) errno=\(d(.foreignErrnoCalls)) of \(made) rounds")
            #expect(r == "0")
            if broken {
                // Worker 0's line alone: fewer than were made (the callers
                // ran on eight workers; one worker cannot have made them all,
                // or the test did not reach what it asserts).
                #expect(d(.foreignCopied) < 2 * made && d(.foreignDirect) < made && d(.foreignSpans) < made && d(.foreignErrnoCalls) < made,
                        "with the counts read from worker 0 only the VM still read every call made")
            } else {
                #expect(d(.foreignCalls) == 4 * made)
                #expect(d(.foreignDirect) == made)
                #expect(d(.foreignCopied) == 2 * made)  // the small ByteArray and the span's copy
                #expect(d(.foreignSpans) == made)
                #expect(d(.foreignErrnoCalls) == made)
            }
        }
    }
}
