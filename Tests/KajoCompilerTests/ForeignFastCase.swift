// One case of `ForeignFastWayTests`: its VM, its holds and its Processes, and
// the line a wait of it prints when it runs out. A wait of
// `aCallThatGoesAwayUnderAStopperWakesIt` ran out once in a gate and said
// nothing of where the worker stood (decision 153).

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
@testable import KajoCompiler
@testable import KajoVM

extension FastHold {
    /// Where the hold stands, in one word a field.
    var standing: String {
        "\(point): armed=\(armed.load(ordering: .sequentiallyConsistent)) reached=\(reached.load(ordering: .sequentiallyConsistent)) held=\(held.load(ordering: .sequentiallyConsistent)) who=\(who.load(ordering: .sequentiallyConsistent)) opened=\(opened.load(ordering: .sequentiallyConsistent))"
    }
}

/// What a thread that reads or calls for a case leaves for it.
private final class Slot: @unchecked Sendable {
    let text = Mutex<String?>(nil)
    let count = Atomic<Int>(0)
}

final class FastCase: @unchecked Sendable {
    let vm: ShellVM
    private let holds: [FastHold]
    /// Calls past `awayBegin`, so past every wait of the VM before C.
    private let pastAway = Slot()
    private let holdsBefore: HoldCounts
    private let counters0: VMCounters
    private let began = Date()
    private var processes: [ShellProcess] = []
    private var letGo = false
    private let closed = Atomic<Bool>(false)
    private let readings = DispatchGroup()

    init(_ switches: ForeignTestSwitches, _ holds: [FastHold] = [], workers: Int = 2, verify: VerificationLevel? = nil) throws {
        self.holds = holds
        holdsBefore = holdCaseStart()
        var sw = switches
        sw.afterAway = { [pastAway] _ in pastAway.count.wrappingAdd(1, ordering: .sequentiallyConsistent) }
        vm = try foreignShell(sw, workers: workers, verify: verify)
        counters0 = vm.vm.counters
    }

    func spawn(_ expr: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> ShellProcess {
        let p = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false), sourceLocation: sourceLocation)
        processes.append(p)
        return p
    }

    /// `came`: what the wait for `what` answered. When it is false the line
    /// is printed and then the test throws.
    func need(_ what: String, _ came: Bool, sourceLocation: SourceLocation = #_sourceLocation) throws {
        if !came { waitFailed(what) }
        try #require(came, "the wait for \"\(what)\" ran out (the line \"foreign fast wait failed\" says where each party stood)", sourceLocation: sourceLocation)
    }

    /// Turns on this thread until every Process of the case has ended.
    func end(margin: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let ended = drive(vm, seconds: awayBound, margin: margin) { processes.allSatisfy { vm.state(of: $0) == .terminated } }
        if !ended { waitFailed("the Processes to end") }
        #expect(ended, "the Processes did not end (the line \"foreign fast wait failed\" says where each party stood)", sourceLocation: sourceLocation)
    }

    /// `read` on a thread of its own, for two seconds: it may need a lock
    /// that a stop which never ends holds, and that is then its answer.
    private func bounded(_ read: @escaping @Sendable () -> String) -> String {
        let slot = Slot(), done = DispatchSemaphore(value: 0)
        readings.enter()
        Thread { [readings] in
            let s = read()
            slot.text.withLock { $0 = s }
            done.signal()
            readings.leave()
        }.start()
        guard done.wait(timeout: .now() + 2) == .success else { return "no answer in 2 s" }
        return slot.text.withLock { $0 } ?? "?"
    }

    /// The line. What is read with no lock comes first; then the scheduler
    /// lock (the slots), the safepoint mutex (the calls in C) and the host's
    /// lock (the Processes' states), each bounded.
    private func waitFailed(_ what: String) {
        let vm = self.vm, ps = processes, seconds = String(format: "%.1f", Date().timeIntervalSince(began))
        let held = holds.map(\.standing).joined(separator: "; ")
        let past = pastAway.count.load(ordering: .sequentiallyConsistent), c = HoldCounts.now
        let words = (0..<(unsafe vm.vm.state.pointee.workerCount)).compactMap { i -> String? in
            let v = vm.vm.awayWordForTest(i)
            return v == 0 && i > 2 ? nil : "\(i)=\(["inside", "away", "back", "?"][Int(v & 3)])#\(v >> 2):\(vm.vm.callEntryNameForTest(i) ?? "none")"
        }.joined(separator: " ")
        let k = vm.vm.counters
        let counts = [("calls", Counter.foreignCalls), ("awaySlow", .foreignAwaySlow), ("doorSlow", .foreignDoorSlow), ("stops", .stops),
                      ("watcherWakes", .watcherWakes), ("schedContended", .schedContended)]
            .map { "\($0.0)=\(k[$0.1] - counters0[$0.1])" }.joined(separator: " ")
        let slots = bounded { String(describing: vm.vm.runSlotsNow) }
        let calls = bounded { (0..<3).map { "\($0)=\(vm.vm.awayCall($0) ?? "none")" }.joined(separator: " ") }
        let states = bounded { ps.map { String(describing: vm.state(of: $0)) }.joined(separator: ",") }
        print("foreign fast wait failed: \"\(what)\" \(seconds) s after the case began; holds [\(held)] words [\(words)] pastAway=\(past) C [\(c)] C before the case [\(holdsBefore)] counters [\(counts)] processes [\(states)] in C [\(calls)] slots [\(slots)]")
        release()
    }

    /// A case that failed is let go: a call left in `kt_hold` holds it for
    /// its 600 s, and under a broken variant the stop, the host's lock and so
    /// the close with it. Again and again, since `kt_hold` forgets a release
    /// that came before it.
    private func release() {
        for h in holds { h.open() }
        if letGo { return }
        letGo = true
        Thread { [self] in
            while !closed.load(ordering: .sequentiallyConsistent) { kt_release(); usleep(10_000) }
        }.start()
    }

    /// Closes the VM, after the readings that are still inside it.
    func close() {
        if readings.wait(timeout: .now() + awayBound) != .success { print("foreign fast wait failed: a reading had no answer in \(awayBound) s; closing beside it") }
        _ = vm.close()
        closed.store(true, ordering: .sequentiallyConsistent)
    }
}
