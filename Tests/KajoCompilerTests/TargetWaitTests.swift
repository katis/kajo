// The Mac apps under the hot JIT, step 0c (docs/modules/mac-apps-jit.md): a
// headless target's main loop (`DevTarget.run`) waits untimed between turns.
// An idle target makes no turn while nothing arrives, and work that arrives
// after it idled (a main-affine Process spawned by the host, a Delay of a
// main-affine Process) still gets its turns: the wait is quiet-bounded on
// the target's own counters, never a clock on the machine.
//
// By hand, the broken variants (the variable is read when a target is made):
//   KAJO_BROKEN_TARGET_WAIT=timed   the start's 20 ms bound: the idle test
//                                   fails (empty turns while idle).
//   KAJO_BROKEN_TARGET_WAIT=nowake  a ready main-affine Process does not
//                                   wake the loop: the work test fails.

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoVM

@Suite(.serialized) struct TargetWaitTests {
    /// Waits until the loop has entered a wait and made no turn since, as
    /// two readings of its counters agree; answers the second reading.
    private func settle(_ t: RunningTarget) -> DevTarget.RunCounts {
        var a = t.target.runCounts
        for _ in 0..<400 {
            usleep(50_000)
            let b = t.target.runCounts
            if b == a && b.waits > 0 { return b }
            a = b
        }
        return a
    }

    /// An idle target makes at most one empty turn in half a second, where
    /// the 20 ms bound made one every 20 ms (a sleep in the safe direction:
    /// a loaded machine makes the timed loop turn less often, never the
    /// untimed one turn more).
    @Test func anIdleTargetMakesNoTurnWhileNothingArrives() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        _ = try s.eval("3 + 4")
        s.close()
        let a = settle(t)
        usleep(500_000)
        let b = t.target.runCounts
        print("target-wait idle before=\(a) after=\(b)")
        #expect(b.emptyTurns - a.emptyTurns <= 1, "an idle target turned \(b.emptyTurns - a.emptyTurns) times in 0.5 s: \(a) then \(b)")
    }

    /// Work that arrives after the target idled completes: a main-affine
    /// Process spawned by the host, and one that waits on a Delay first.
    /// Each wait is quiet-bounded on the loop's counters and the
    /// Process's state (60 s, 300 under the sanitizer, with no change).
    @Test func workAfterIdlingGetsItsTurns() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        // On a class the image was loaded with (the host's spawn finds a
        // class by the loader's table of names).
        for m in ["twPause\n\t(Delay forMilliseconds: 50) wait.\n\t^ 42", "twNow\n\t^ 7"] {
            _ = try s.request("method.compile", [("className", .string("SampleDebug")), ("source", .string(m)), ("side", .string("class"))])
        }
        for (selector, expected) in [("twNow", Int64(7)), ("twPause", Int64(42))] {
            let before = settle(t)
            guard let p = t.target.vm.spawn(selector, receiver: "SampleDebug", main: true) else {
                Issue.record("no spawn of SampleDebug \(selector)"); return
            }
            let quiet: Double = compilerTestsUnderThreadSanitizer ? 300 : 60
            var last = t.target.runCounts, lastChange = Date(), longest = 0.0
            while t.target.vm.state(of: p) != .terminated {
                usleep(10_000)
                let c = t.target.runCounts
                if c != last { longest = max(longest, Date().timeIntervalSince(lastChange)); last = c; lastChange = Date() }
                if Date().timeIntervalSince(lastChange) > quiet {
                    Issue.record("SampleDebug \(selector): the loop stood still \(quiet) s with the Process \(t.target.vm.state(of: p)): \(before) then \(last)")
                    break
                }
            }
            let after = t.target.runCounts
            let answer = t.target.vm.result(of: p)
            t.target.vm.release(p)
            print("target-wait work selector=\(selector) answer=\(answer.map { "\($0)" } ?? "nil") before=\(before) after=\(after)")
            printLargestMargin("targetWait.work.\(selector).quiet", .quiet, value: max(longest, Date().timeIntervalSince(lastChange)), bound: quiet)
            #expect(answer == .int(expected), "SampleDebug \(selector) answered \(answer.map { "\($0)" } ?? "nil")")
            #expect(after.turns > before.turns, "no turn ran the work: \(before) then \(after)")
        }
    }
}
