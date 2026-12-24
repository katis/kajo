import Foundation
import Synchronization
import Testing
@testable import KajoVM

// Who may use the compile thread's own state (docs/modules/
// jit-report-race.md): that thread alone while it lives. A host reads the
// record the thread handed over. The check sits where the state is reached
// (`own` on the publisher's pointer) and is a native verifier failure. The
// broken variant `jitReportReadsOwn` is the reports as they were; the
// compile thread is held still at its `.lowered` point meanwhile (outside
// the VM), so the variant's read is no data race and only the check fails.

/// What one round read.
private struct OwnerRound {
    var held = false
    /// The reports' record while the thread was held after its first
    /// batch's lowering, before the first publication.
    var record = NativeCompileRecord()
    var fields: [String: String] = [:]
    var failuresHeld: UInt64 = 0, failuresEnd: UInt64 = 0, failuresAfterJoin: UInt64 = 0
    var after = NativeCompileRecord()
    var line: String {
        "held=\(held) batches=\(record.batches) lowered=\(record.lowered) firstPublished=\(record.firstPublishedNs) jitLowered=\(fields["jitLowered"] ?? "-") "
            + "failures=\(failuresHeld)/\(failuresEnd)/\(failuresAfterJoin) after: batches=\(after.batches) lowered=\(after.lowered) cpuNs=\(after.cpuNs)"
    }
}

private func ownerRound(broken: Bool) throws -> OwnerRound {
    var r = OwnerRound()
    let rt = try jitRuntime(batch: 4, thread: true, start: false) { c in
        c.nativeCompileSwitches.jitReportReadsOwn = broken
    }
    let arrived = Atomic<Bool>(false)
    let go = DispatchSemaphore(value: 0)
    let hook = JitHook(.lowered, nil) {
        arrived.store(true, ordering: .releasing)
        go.wait()
    }
    hook.install(rt.vm)
    rt.vm.start()
    r.held = eventually(underThreadSanitizer ? 600 : 120, margin: "compile.record.held") { arrived.load(ordering: .acquiring) }
    if r.held {
        // As `ShellVM.jitWindow` and `engineReport` read, in a host stop, and
        // as `nativeJitStopped` does, with none.
        rt.vm.withWorldStopped { r.fields = Dictionary(rt.vm.nativeJitFields, uniquingKeysWith: { a, _ in a }) }
        r.record = rt.vm.nativeJitRecord ?? NativeCompileRecord()
        r.failuresHeld = rt.counter(.nativeVerifierFailures)
    }
    go.signal()
    r.failuresEnd = rt.counter(.nativeVerifierFailures)
    rt.vm.shutdown()
    // The thread is joined: its state is nobody's, and either read is right.
    r.after = rt.vm.nativeJitRecord ?? NativeCompileRecord()
    r.failuresAfterJoin = rt.counter(.nativeVerifierFailures)
    withExtendedLifetime(hook) {}
    rt.stop(shutdown: false)
    return r
}

@Suite struct CompileRecordOwnerTests {
    /// The reports read what was handed over: no failure, and the batch
    /// being published is in it whole before its first group is findable.
    @Test func aRunningHostReadsTheRecordHandedOver() throws {
        let r = try ownerRound(broken: false)
        print("compile record owner \(r.line)")
        #expect(r.held && r.failuresAfterJoin == 0, "\(r.line)")
        #expect(r.record.batches == 1 && r.record.lowered > 0 && r.record.firstPublishedNs == 0, "\(r.line)")
        #expect(r.fields["jitLowered"] == "\(r.record.lowered)", "\(r.line)")
        // After the join the record is all of it, the thread's CPU included.
        #expect(r.after.lowered >= r.record.lowered && r.after.cpuNs > 0 && r.after.firstPublishedNs > 0, "\(r.line)")
    }

    @Test func aHostThatReadsTheThreadsOwnRecordFailsTheCheck() throws {
        let r = try ownerRound(broken: true)
        print("compile record owner broken \(r.line)")
        #expect(r.held && r.failuresHeld >= 2, "\(r.line)")
        #expect(r.failuresAfterJoin == r.failuresEnd, "a read after the join is right: \(r.line)")
    }
}
