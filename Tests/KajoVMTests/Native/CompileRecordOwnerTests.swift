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
    /// The owner word while the thread was held, the reading thread's port,
    /// whether it is the main thread, and the verifier's messages.
    var owner: UInt64 = 0, reader: UInt32 = 0, onMain = false
    var messages: [String] = []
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
        r.owner = rt.vm.publisherOwnerWord
        r.reader = ThisThread.port()
        r.onMain = ThisThread.isMain
        r.messages = rt.vm.nativeVerifierMessages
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

private extension VM {
    /// Whose the publishing thread's own state is now, as the check reads it.
    var publisherOwnerWord: UInt64 {
        unsafe state.pointee.native?.pointee.publisher?.pointee.owner.pointee.thread.load(ordering: .relaxed) ?? 0
    }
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
        // The failure says who (docs/modules/publisher-owner-linux.md): the
        // owner word, the caller's port and what the caller is.
        print("compile record owner broken owner=\(r.owner) reader=\(r.reader) messages=\(r.messages)")
        let who = r.onMain ? "the process's main thread" : "neither a worker of the VM nor the main thread"
        #expect(!r.messages.isEmpty && r.messages.count == Int(min(r.failuresHeld, 4)), "\(r.messages)")
        #expect(r.messages.allSatisfy {
            $0.contains("used by another thread while it lives") && $0.contains("the owner word reads port \(r.owner),")
                && $0.contains("the caller's port is \(r.reader),") && $0.hasSuffix("the caller is \(who)")
        }, "owner \(r.owner), reader \(r.reader): \(r.messages)")
    }

    /// Each owner word and each caller the message can name. No compile
    /// thread runs: the test writes the owner word, and the worker's port
    /// into its line as `backgroundLoop` does (no worker has started). Six
    /// refused uses: each is counted, the first four are kept, in order.
    @Test func theMessageNamesTheOwnerWordAndTheCaller() throws {
        let rt = try jitRuntime(batch: 4, start: false)
        let ps = unsafe try #require(rt.vm.state.pointee.native?.pointee.publisher)
        let word = unsafe ps.pointee.owner
        // Port 0 is no thread's, so no caller is the owner by it.
        let foreign = UInt64(1) << 32
        var ports: [UInt32] = []
        func use(_ owner: UInt64, asWorker: Bool) {
            let t = TestThread {
                ports.append(ThisThread.port())
                if asWorker { unsafe rt.vm.state.shared(1).pointee.machThread.store(ThisThread.port(), ordering: .relaxed) }
                unsafe word.pointee.thread.store(owner, ordering: .relaxed)
                _ = unsafe ps.own
                unsafe word.pointee.thread.store(0, ordering: .relaxed)
                unsafe rt.vm.state.shared(1).pointee.machThread.store(0, ordering: .relaxed)
            }
            t.join()
        }
        use(NativePublisherOwner.starting, asWorker: false)
        use(NativePublisherOwner.starting, asWorker: true)
        use(foreign, asWorker: false)
        use(foreign, asWorker: true)
        use(foreign, asWorker: false)
        use(foreign, asWorker: false)
        let messages = rt.vm.nativeVerifierMessages
        let failures = rt.counter(.nativeVerifierFailures)
        print("compile record owner messages failures=\(failures) ports=\(ports) messages=\(messages)")
        let neither = NativePublisherMisuse.neither
        let want = [(NativePublisherOwner.starting, neither), (NativePublisherOwner.starting, 1), (foreign, neither), (foreign, 1)]
        #expect(failures == 6 && ports.count == 6)
        #expect(messages == zip(want, ports).map { NativePublisherMisuse.text(owner: $0.0, caller: $1, who: $0.1) }, "\(messages)")
        rt.stop()

        let head = "the publishing thread's own state used by another thread while it lives: the owner word reads "
        let who = [(NativePublisherOwner.starting, 1, "starting", "worker 1 of the VM"),
                   (0, NativePublisherMisuse.mainThread, "none", "the process's main thread"),
                   (7, NativePublisherMisuse.publishingThread, "port 7", "the publishing thread itself, whose port changed"),
                   (7, neither, "port 7", "neither a worker of the VM nor the main thread")]
        for (owner, caller, reads, name) in who {
            #expect(NativePublisherMisuse.text(owner: owner, caller: 9, who: caller) == head + "\(reads), the caller's port is 9, the caller is \(name)")
        }
    }
}
