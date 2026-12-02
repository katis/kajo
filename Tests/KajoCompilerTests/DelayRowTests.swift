// The Delay row (docs/modules/delay-row.md): the shells' rows carry the
// Delays' timer lateness (`ShellVM.collectorReport`), and ShellBench's
// tickers, background Processes that wait on Delays in a loop, note the
// Process's lateness. A headless host with the scenario image's classes
// runs tickers until the VM's counter has seen Delays fire (no wall-clock
// assertion), stops them, and checks the two readings of the same waits
// against each other.

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoVM

let appsSmalltalkDirectory: String = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return url.appendingPathComponent("apps/Shared/smalltalk").path
}()

/// The kernel and the scenarios' Smalltalk (shell.img's sources), built once.
let benchImage: [UInt8] = {
    try! KernelBuild.build(KernelBuild.sources(in: [kernelDirectory, appsSmalltalkDirectory])).image
}()

/// The Delay lateness fields `collectorReport` must carry, as `kajo run`'s
/// line names them.
let delayReportFields = ["delaysFired", "delayLateMeanMs", "delayLateMaxMs", "delaysLate10ms", "delaysLate100ms"]

@Suite(.serialized) struct DelayRowTests {
    @Test(arguments: [false, true])
    func tickersFireDelaysAndTheRowsCarryTheirLateness(burst: Bool) throws {
        let shell = TestShell()
        let vm = try openShell(shell, image: benchImage, workers: 2)
        defer { vm.close() }
        let report = { Dictionary(vm.collectorReport(seconds: 1).map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a }) }
        // Every field is there before any Delay, the count 0.
        let before = report()
        for k in delayReportFields { #expect(before[k] != nil, "collectorReport lacks \(k)") }
        #expect(before["delaysFired"] == "0")
        let n = 4
        #expect(try run(vm, "startTickers:ms:priority:burst:", on: "ShellBench",
                        [.int(Int64(n)), .int(5), .int(2), .bool(burst)], main: false) == .int(Int64(n)))
        // Until the VM's counter has seen 40 Delays fire.
        let fired = { UInt64(report()["delaysFired"] ?? "") ?? 0 }
        #expect(drive(vm, margin: burst ? "delayRow.fired.burst" : "delayRow.fired.spread") { fired() >= 40 },
                "the timers' counter read \(fired()) Delays fired")
        // Stop, and wait until every ticker has ended its wait.
        #expect(try run(vm, "stopTickers", on: "ShellBench", main: false) != nil)
        var ended: Int64 = -1
        #expect(drive(vm, margin: burst ? "delayRow.ended.burst" : "delayRow.ended.spread") {
            ended = (try? run(vm, "tickersEnded", on: "ShellBench", main: false))?.int ?? -1
            return ended == Int64(n)
        }, "tickers ended: \(ended) of \(n)")
        let text = try #require(try run(vm, "tickerReport", on: "ShellBench", main: false)?.string)
        let r = text.split(separator: " ").compactMap { Int64($0) }
        try #require(r.count == 11, "tickerReport: \(text)")
        let (tickers, done, waits, noted, negative) = (r[0], r[1], r[2], r[3], r[4])
        let after = report()
        print("delay-row burst=\(burst) report=\(text) fired=\(after["delaysFired"] ?? "-") timerMaxMs=\(after["delayLateMaxMs"] ?? "-")")
        #expect(tickers == Int64(n) && done == Int64(n))
        // The Process's lateness is never negative, and every completed wait
        // is noted once.
        #expect(negative == 0, "\(negative) waits ended before the time they asked for")
        #expect(noted + negative == waits && waits >= 40)
        // The two readings of the same waits agree: with every ticker
        // ended, the VM's timers fired exactly the waits the tickers
        // completed.
        #expect(after["delaysFired"] == "\(waits)", "timers fired \(after["delaysFired"] ?? "-"), tickers completed \(waits)")
        // The longest lateness is the largest one noted, and the counts are
        // inside the waits.
        #expect(r[6] >= 0 && r[7] <= noted && r[8] <= r[7])
        #expect(r[9] > 0 && r[9] <= r[10])
        for k in delayReportFields { #expect(after[k] != nil && after[k] != "", "collectorReport lacks \(k)") }
    }
}
