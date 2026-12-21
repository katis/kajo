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
        // KAJO_TARGET_WAIT_SPIN=1 (by hand, the follow-up of the thin tests
        // of 2026-12-21): a main-affine spinner spawned after each work
        // Process keeps the turn that ends the work going for its budget, and
        // the wait looks every 0.1 ms.
        let spin = ProcessInfo.processInfo.environment["KAJO_TARGET_WAIT_SPIN"] == "1"
        for m in ["twPause\n\t(Delay forMilliseconds: 50) wait.\n\t^ 42", "twNow\n\t^ 7",
                  "twSpin\n\t1 to: 3000000 do: [:i | i + 1].\n\t^ 0"] {
            _ = try s.request("method.compile", [("className", .string("SampleDebug")), ("source", .string(m)), ("side", .string("class"))])
        }
        for (selector, expected) in [("twNow", Int64(7)), ("twPause", Int64(42))] {
            let before = settle(t)
            guard let p = t.target.vm.spawn(selector, receiver: "SampleDebug", main: true) else {
                Issue.record("no spawn of SampleDebug \(selector)"); return
            }
            let spinner = spin ? t.target.vm.spawn("twSpin", receiver: "SampleDebug", main: true) : nil
            let quiet: Double = compilerTestsUnderThreadSanitizer ? 300 : 60
            var last = t.target.runCounts, lastChange = Date(), longest = 0.0
            while t.target.vm.state(of: p) != .terminated {
                usleep(spin ? 100 : 10_000)
                let c = t.target.runCounts
                if c != last { longest = max(longest, Date().timeIntervalSince(lastChange)); last = c; lastChange = Date() }
                if Date().timeIntervalSince(lastChange) > quiet {
                    Issue.record("SampleDebug \(selector): the loop stood still \(quiet) s with the Process \(t.target.vm.state(of: p)): \(before) then \(last)")
                    break
                }
            }
            // The follow-up of the thin tests of 2026-12-21: the loop counts a
            // turn after `runTurn` returns (DevTarget.run), and the work can
            // read terminated inside the turn that ran it, before the count:
            // the counter is read with a bounded wait, never once (the tier's
            // failure, `RunCounts(turns: 1, ...)` twice;
            // KAJO_TARGET_WAIT_SPIN=1 forces it).
            let tCount = Date()
            while t.target.runCounts.turns <= before.turns && Date().timeIntervalSince(tCount) < quiet { usleep(1_000) }
            printLargestMargin("targetWait.work.\(selector).counted", .deadline, value: Date().timeIntervalSince(tCount), bound: quiet)
            let after = t.target.runCounts
            let answer = t.target.vm.result(of: p)
            t.target.vm.release(p)
            if let spinner {
                while t.target.vm.state(of: spinner) != .terminated { usleep(10_000) }
                t.target.vm.release(spinner)
            }
            print("target-wait work selector=\(selector) answer=\(answer.map { "\($0)" } ?? "nil") before=\(before) after=\(after)")
            printLargestMargin("targetWait.work.\(selector).quiet", .quiet, value: max(longest, Date().timeIntervalSince(lastChange)), bound: quiet)
            #expect(answer == .int(expected), "SampleDebug \(selector) answered \(answer.map { "\($0)" } ?? "nil")")
            #expect(after.turns > before.turns, "no turn ran the work: \(before) then \(after)")
        }
    }
}

/// The Mac apps under the hot JIT, step 0b (docs/modules/mac-apps-jit.md):
/// `test.run` of the whole kernel through one request replies in a serving
/// target. On the start every test passed, `run.finished` came and the
/// reply never did: a kernel test (`DevelopmentTest>>
/// testARequestWhoseMethodIsGoneIsAnErrorReply`) ran `DevProtocol run:...`
/// in its own Process, which is the request's Process in a serving target,
/// and took the place of the request's pending entry. The wait is
/// quiet-bounded on the target's progress: its events (every test sends
/// some) and its sends (a test that runs long sends no event, and in the
/// loaded plain gate one ran past 60 s with none), with a ceiling.
final class ReplyBox: @unchecked Sendable {
    private let lock = NSLock()
    private var r: Result<JSONValue, Error>?
    var value: Result<JSONValue, Error>? { lock.lock(); defer { lock.unlock() }; return r }
    func set(_ v: Result<JSONValue, Error>) { lock.lock(); r = v; lock.unlock() }
}

@Suite(.serialized) struct WholeKernelTestRunTests {
    @Test(.plainGatesOnly("WholeKernelTestRunTests.testRunOfTheWholeKernelReplies"))
    func testRunOfTheWholeKernelReplies() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        let mark = s.eventMark
        let quiet: Double = 120
        let ceiling: Double = 1800
        let box = ReplyBox()
        Thread { box.set(Result { try s.send("test.run", [("filter", .null), ("tag", .null)], timeout: ceiling) }) }.start()
        let vm = t.target.vm.vm
        func progress() -> (Int, UInt64) { (s.eventMark, vm.interpreterCounters.sends) }
        var last = progress(), t0 = Date(), lastChange = t0, longest = 0.0
        while box.value == nil {
            usleep(200_000)
            let p = progress(), now = Date()
            if p != last { longest = max(longest, now.timeIntervalSince(lastChange)); last = p; lastChange = now }
            if now.timeIntervalSince(lastChange) >= quiet || now.timeIntervalSince(t0) >= ceiling {
                let finished = s.waitForEvent(since: mark, timeout: 1) { $0["kind"]?.string == "run.finished" }
                Issue.record("test.run of the whole kernel: no reply, and the target stood still \(f1(now.timeIntervalSince(lastChange))) s (no event, no send) \(f1(now.timeIntervalSince(t0))) s in, \(s.eventMark - mark) events; run.finished \(finished.map { "\($0)" } ?? "not seen")")
                return
            }
        }
        let total = Date().timeIntervalSince(t0)
        longest = max(longest, Date().timeIntervalSince(lastChange))
        guard case .success(let reply)? = box.value else { Issue.record("test.run: \(String(describing: box.value))"); return }
        let finished = s.waitForEvent(since: mark, timeout: 60) { $0["kind"]?.string == "run.finished" }
        let failing = s.events(since: mark).filter { ["test.failed", "test.errored"].contains($0["kind"]?.string ?? "") }
            .map { "\($0["test"]?.string ?? "?")" }
        print("whole-kernel test.run failing=\(failing)")
        print("whole-kernel test.run total_s=\(f1(total)) longest_quiet_s=\(f1(longest)) events=\(s.eventMark - mark) reply=\(reply) finished=\(finished.map { "\($0)" } ?? "-")")
        printLargestMargin("wholeKernel.testRun.quiet", .quiet, value: longest, bound: quiet)
        printLargestMargin("wholeKernel.testRun.total", .deadline, value: total, bound: ceiling)
        #expect(reply["ok"] == .bool(true), "\(reply)")
        #expect((finished?["total"]?.int ?? 0) >= 271, "\(finished.map { "\($0)" } ?? "no run.finished")")
        let fe = (finished?["failed"]?.int ?? -1) + (finished?["errored"]?.int ?? -1)
        #expect(reply["result"]?["failuresAndErrors"]?.int == fe, "the reply and run.finished disagree: \(reply) \(finished.map { "\($0)" } ?? "-")")
    }
}
