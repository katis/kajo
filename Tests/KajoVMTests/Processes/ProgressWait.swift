import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Testing
@testable import KajoVM

/// Where an image may be saved, step 0a: a wait for a test's Processes that
/// fails on a quiet stretch of the VM's own progress, never on the clock
/// alone (the stall tests' and the relocation kernels' rule). Progress is
/// any change of the stops, the slices, the preemptions, the terminations,
/// the young collections opened (each nursery's sequence word) or the
/// marking cycle: all atomic reads, so a held collector cannot hold the
/// waiter. A run that keeps making progress past `ceiling` fails too.
///
/// It prints the margins `<name>.quiet` (kind quiet, the longest stretch
/// with no progress against `quiet`) and `<name>` (kind deadline, the whole
/// wait against `ceiling`), and on a failure a line that says what the
/// collector was doing (atomic reads first) and a line for each live
/// Process (`VM.liveProcesses`, read in a host stop on a thread of its own
/// that the waiter gives 30 s).
///
/// By hand: `KAJO_WAIT_HOLD_MS=<ms>` holds the safepoint mutex (so the
/// young collector, every stop and every collection opened) for that long,
/// then lets it go for `KAJO_WAIT_GAP_MS` (default 50), until the wait
/// ends: a held collector. `KAJO_WAIT_QUIET_S` sets the quiet bound for a
/// run by hand.
extension Runtime {
    @discardableResult
    func waitAllTerminatedOnProgress(_ name: String, quiet: Double? = nil, ceiling: Double? = nil) -> Bool {
        let env = ProcessInfo.processInfo.environment
        let quiet = env["KAJO_WAIT_QUIET_S"].flatMap(Double.init) ?? quiet ?? (underThreadSanitizer ? 600 : 120)
        let ceiling = ceiling ?? (underThreadSanitizer ? 3600 : 1800)
        let hold = ProgressHold.start(vm, env)
        defer { hold?.end() }
        let t0 = now()
        var last = vm.progressWords, lastChange = t0, longest: UInt64 = 0, nextLine = t0 + 60_000_000_000
        var ended = false, why = ""
        while true {
            if vm.liveProcessCount == 0 { ended = true; break }
            let t = now()
            let p = vm.progressWords
            if p != last { last = p; lastChange = t }
            longest = max(longest, t &- lastChange)
            if t &- lastChange > UInt64(quiet * 1e9) {
                why = "QUIET: no stop, slice, preemption, termination, young collection, marking cycle or chunk of byte work for \(quiet) s"
                break
            }
            if t &- t0 > UInt64(ceiling * 1e9) { why = "CEILING: still making progress after \(ceiling) s"; break }
            if t >= nextLine {
                print("progress-wait \(name) waited=\(String(format: "%.1f", Double(t &- t0) / 1e9)) progress=\(p.map(String.init).joined(separator: "/")) live=\(vm.liveProcessCount)")
                nextLine = t + 60_000_000_000
            }
            usleep(2_000)
        }
        if !ended && vm.liveProcessCount == 0 { ended = true }
        let waited = Double(now() &- t0) / 1e9
        print("progress-wait \(name) \(ended ? "ended" : why) waited=\(String(format: "%.1f", waited)) longestQuiet=\(String(format: "%.1f", Double(longest) / 1e9)) progress(stops/slices/preemptions/terminations/young/cycle/byteChunks)=\(vm.progressWords.map(String.init).joined(separator: "/")) live=\(vm.liveProcessCount)\(hold.map { " held=\($0.count)" } ?? "")")
        printMargin(name + ".quiet", .quiet, value: Double(longest) / 1e9, bound: quiet)
        printMargin(name, .deadline, value: waited, bound: ceiling)
        if !ended {
            let collector = vm.collectorNow
            hold?.end()
            print("progress-wait \(name) collector: \(collector)")
            let stood = vm.liveProcessesBounded(seconds: 30)
            for line in stood { print("progress-wait \(name) \(line)") }
            Issue.record("\(name): \(why); \(vm.liveProcessCount) Processes still live; collector: \(collector); \(stood.joined(separator: "; "))")
        }
        return ended
    }
}

extension VM {
    /// The words a progress wait compares (atomic reads only).
    var progressWords: [UInt64] {
        let c = counters
        return [c[.stops], c[.slices], c[.preemptions], c[.terminations], youngSeqSum, markingCycleNow, c[.byteChunks]]
    }

    /// The young collections opened so far: the sum of every nursery's
    /// sequence word (0 without module 7's state).
    var youngSeqSum: UInt64 {
        guard let y = unsafe state.pointee.young else { return 0 }
        var s: UInt64 = 0
        for i in 0..<(unsafe y.pointee.count) { s &+= unsafe y.pointee.seq[i].load(ordering: .relaxed) }
        return s
    }

    /// What the collectors were doing, from atomic reads and the threads'
    /// own counters: the nurseries whose collection runs, the young
    /// collector's CPU and wakeups, the marking cycle and the marker's CPU.
    var collectorNow: String {
        var parts: [String] = []
        if let y = unsafe state.pointee.young {
            let n = unsafe y.pointee.count
            let collecting = (0..<n).filter { unsafe y.pointee.collecting[$0].load(ordering: .relaxed) }
            let done = (0..<n).filter { unsafe y.pointee.done[$0].load(ordering: .relaxed) }
            parts.append("young=\(youngMode) collecting=[\(collecting.map(String.init).joined(separator: ","))] done=\(done.count)/\(n) opened=\(youngSeqSum)")
            parts.append("collectorCpu=\(String(format: "%.3f", Double(youngCollectorCPUNanoseconds) / 1e9))s wakeups=\(unsafe y.pointee.collectorWaits.pointee.load(ordering: .relaxed))")
        } else {
            parts.append("young=none")
        }
        parts.append("cycle=\(markingCycleNow)")
        if let m = markerThreadSample {
            parts.append("markerCpu=\(String(format: "%.3f", Double(m.cpuNs) / 1e9))s markerRun=\(m.runState) markerQoS=\(m.qos)")
        }
        let c = counters
        parts.append("stops=\(c[.stops]) slices=\(c[.slices]) terminations=\(c[.terminations])")
        return parts.joined(separator: " ")
    }

    /// `liveProcesses` (a host stop) on a thread of its own, answered
    /// within `seconds` or said not to have been.
    func liveProcessesBounded(seconds: Double) -> [String] {
        final class Box: @unchecked Sendable { var lines: [String]? = nil; let lock = NSLock() }
        let box = Box()
        let t = TestThread { [self] in
            let ls = self.liveProcesses().map { "\($0)" }
            box.lock.lock(); box.lines = ls; box.lock.unlock()
        }
        let end = now() + UInt64(seconds * 1e9)
        while now() < end {
            box.lock.lock(); let ls = box.lines; box.lock.unlock()
            if let ls { t.join(); return ls }
            usleep(10_000)
        }
        return ["live Processes: no host stop in \(seconds) s"]
    }
}

/// `KAJO_WAIT_HOLD_MS`: a thread that holds the safepoint mutex.
final class ProgressHold: @unchecked Sendable {
    private let vm: VM
    private let holdUs: UInt64, gapUs: UInt64
    private let flag = NSLock()
    private var stopping = false, joined = false
    private var holds = 0
    var count: Int { flag.lock(); defer { flag.unlock() }; return holds }
    private var thread: TestThread? = nil

    static func start(_ vm: VM, _ env: [String: String]) -> ProgressHold? {
        guard let ms = env["KAJO_WAIT_HOLD_MS"].flatMap(Double.init), ms > 0 else { return nil }
        let gap = env["KAJO_WAIT_GAP_MS"].flatMap(Double.init) ?? 50
        let h = ProgressHold(vm, holdUs: UInt64(ms * 1000), gapUs: UInt64(gap * 1000))
        print("progress-wait hold: the safepoint mutex held \(ms) ms at a time, \(gap) ms apart")
        h.thread = TestThread { h.run() }
        return h
    }

    private init(_ vm: VM, holdUs: UInt64, gapUs: UInt64) { self.vm = vm; self.holdUs = holdUs; self.gapUs = gapUs }

    private var isStopping: Bool { flag.lock(); defer { flag.unlock() }; return stopping }

    private func run() {
        while !isStopping {
            unsafe vm.state.pointee.safepointLock.lock()
            flag.lock(); holds += 1; flag.unlock()
            // Held in slices of 10 ms so that `end` is not kept waiting.
            var left = holdUs
            while left > 0 && !isStopping { let s = min(left, 10_000); usleep(UInt32(s)); left -= s }
            unsafe vm.state.pointee.safepointLock.unlock()
            usleep(UInt32(min(gapUs, 1_000_000)))
        }
    }

    func end() {
        flag.lock(); stopping = true; let j = joined; joined = true; flag.unlock()
        if !j { thread?.join() }
    }
}
