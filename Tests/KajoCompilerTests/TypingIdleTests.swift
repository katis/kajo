// Typing on an idle Mac under the hot JIT (docs/modules/typing-idle.md):
// step 0a's activity against App Nap, and part 1's per-key record and gap
// lines of `mode=devsession`'s typing.

import Foundation
import Testing
@testable import KajoApp
@testable import KajoShellCore
@testable import KajoVM

extension MainThreadSuites {
@Suite struct TypingIdleTests {
    /// Step 0a: a measuring mode holds an activity against App Nap from its
    /// start; once held it stays held (the token is never ended).
    @MainActor @Test func aMeasuringModeHoldsAnActivityAgainstAppNap() {
        MeasurementActivity.hold()
        #if os(macOS)
        #expect(MeasurementActivity.held)
        MeasurementActivity.hold()
        #expect(MeasurementActivity.held)
        #else
        #expect(!MeasurementActivity.held)
        #endif
    }

    /// Part 1's per-key record: keys "typed" into a fake host (the shell
    /// fixture's counter: a click per key, the label's text set as the
    /// colouring), driven as `mode=devsession` drives a key (the counters
    /// read before `t0`, the turn recorded, the colouring and the draw
    /// noted). The record has one line a key typed, each key's times are
    /// in order, and worker 0's counters read with no stop do not decrease
    /// (the key's sends are more than none).
    @MainActor @Test func aKeysRecordHasOneLineAKeyItsTimesInOrderAndCountersThatDoNotDecrease() throws {
        let shell = TestShell()
        let vm = try openShell(shell)
        defer { vm.close() }
        let button = Int(try #require(try run(vm, "buildCounter")?.int))
        let label = Int(try #require(try run(vm, "labelHandle")?.int))
        #expect(try run(vm, "start", on: "UIEventLoop") == .bool(true))
        let tid = Telemetry.threadID()
        let r = KeyRecorder(keys: 8, sample: { vm.mainWorkerSample() }, thread: { ThreadCounts.of(tid) })
        let startS = Double(ShellVM.now()) / 1e9
        var samples: [ShellMainSample] = [vm.mainWorkerSample()]
        for k in 1...8 {
            r.keyStart()
            vm.post(ShellEvent(kind: .click, target: button, timeNs: ShellVM.now()))
            r.keyReturned(typed: true)
            #expect(drive(vm) {
                let t = vm.runTurn(budgetNs: 1_000_000)
                r.turn(t, .event, end: ShellVM.now())
                return shell.property(label, "text") == .string("\(k)")
            })
            r.coloured(ShellVM.now())
            r.view("text", at: ShellVM.now())
            r.drawn(ShellVM.now())
            samples.append(vm.mainWorkerSample())
        }
        let endS = Double(ShellVM.now()) / 1e9
        let lines = r.lines(frames: [], startS: startS, endS: endS, nominalHz: 120, header: "test=1")
        let keys = lines.filter { $0.hasPrefix("key ") }
        #expect(keys.count == 8)
        #expect(lines.first?.hasPrefix("# keyrecords test=1 keys=8") == true)
        func field(_ l: String, _ k: String) -> Double? {
            l.split(separator: " ").first { $0.hasPrefix(k + "=") }.flatMap { Double($0.dropFirst(k.count + 1)) }
        }
        var lastT0 = -1.0
        for l in keys {
            let t0 = try #require(field(l, "t0")), ret = try #require(field(l, "ret"))
            let col = try #require(field(l, "col")), draw = try #require(field(l, "draw"))
            #expect(lastT0 <= t0 && t0 <= ret && ret <= col && col <= draw, "\(l)")
            lastT0 = t0
            #expect((field(l, "sends") ?? 0) > 0, "\(l)")
            #expect((field(l, "turns") ?? 0) >= 1, "\(l)")
        }
        for (a, b) in zip(samples, samples.dropFirst()) {
            #expect(b.sends > a.sends && b.cacheMisses >= a.cacheMisses && b.cacheFlushes >= a.cacheFlushes)
            #expect(b.safepointContended >= a.safepointContended && b.schedContended >= a.schedContended)
            #expect(!b.jit && b.published == 0 && b.compileCpuNs == 0)
        }
    }

    /// Part 1's gap lines from planted frame timestamps at 120 Hz: a
    /// two-frame gap (16.7 ms: one frame missed), a three-frame gap (25 ms:
    /// two missed), and none between the other frames; a key's line counts
    /// the frames missed before the next key.
    @MainActor @Test func gapLinesFromPlantedTimestamps() {
        let n = 1.0 / 120
        let start = 100.0
        var frames: [Double] = []
        var t = start
        for _ in 0..<10 { t += n; frames.append(t) }  // even frames to 100.083
        t += 2 * n; frames.append(t)                      // a two-frame gap
        for _ in 0..<5 { t += n; frames.append(t) }
        t += 3 * n; frames.append(t)                      // a three-frame gap
        for _ in 0..<5 { t += n; frames.append(t) }
        let end = t + n / 2
        let gaps = KeyRecorder.gaps(frames: frames, start: start, end: end, nominalHz: 120)
        #expect(gaps.map(\.missed) == [1, 2])
        #expect(abs(gaps[0].to - gaps[0].from - 2 * n) < 1e-9 && abs(gaps[1].to - gaps[1].from - 3 * n) < 1e-9)
        #expect(KeyRecorder.gaps(frames: Array(frames.prefix(10)), start: start, end: start + 10 * n + n / 2, nominalHz: 120).isEmpty)
        // One key before each gap: its line names its gap and its missed.
        let r = KeyRecorder(keys: 2, sample: { ShellMainSample() }, thread: { ThreadCounts() })
        for at in [start + 5 * n, start + 12 * n] {
            r.keys.append(KeyRecorder.Key(t0: UInt64(at * 1e9), ret: UInt64(at * 1e9) + 1000))
        }
        let lines = r.lines(frames: frames, startS: start, endS: end, nominalHz: 120, header: "planted=1")
        let keys = lines.filter { $0.hasPrefix("key ") }, gapLines = lines.filter { $0.hasPrefix("gap ") }
        #expect(keys.count == 2 && gapLines.count == 2)
        #expect(keys[0].contains(" missed_next=1 gaps_next=1 ") && keys[1].contains(" missed_next=2 gaps_next=1 "))
        #expect(gapLines[0].contains(" missed=1 key=0 ") && gapLines[1].contains(" missed=2 key=1 "))
        #expect(gapLines[0].contains(" ms=16.667 ") && gapLines[1].contains(" ms=25.000 "))
    }

    /// Part 1's fourth and fifth arms: `typewait=diagnostics` types only
    /// after the diagnostics reply; without it the typing call is as before.
    @Test func theTypingCallWaitsForTheDiagnosticsOnlyWhenAsked() {
        var o = LaunchOptions()
        #expect(DevSessionMode.typingCall(o, socket: "/s").selector == "startTyping:")
        #expect(DevSessionMode.typingCall(o, socket: "/s").arguments == [.string("/s")])
        o.values["typewait"] = "diagnostics"
        #expect(DevSessionMode.typingCall(o, socket: "/s").selector == "startTyping:afterDiagnostics:")
        #expect(DevSessionMode.typingCall(o, socket: "/s").arguments == [.string("/s"), .bool(true)])
    }
}
}  // extension MainThreadSuites
