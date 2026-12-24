// The compile thread's record (docs/modules/jit-report-race.md): a host
// reads `ShellVM.jitWindow()` and `engineReport()` while the compile thread
// writes its record outside the VM, where no host stop parks it. The order
// is made, not hoped for: the compile thread is held at a point of its own
// after a batch's lowering (`NativePublishPoint.lowered`, outside a
// participation) and writes its record there, the dictionary growing from
// empty again and again, until the reads are done; a read counts only when
// the writer's rounds moved across it. On 2e7fff9d the readers copied the
// record itself: the first nightly run ended with signal 11 there. Since
// the fix the thread hands its record over whole (`handOverRecord`), here
// after every round, and the readers take the one handed over last.
//
// ThreadSanitizer does not report that copy: the compiler copies a struct
// with references through an outlined function (`...VWOc`) whose loads
// carry no instrumentation (66 loads, no `__tsan_read`). Under the
// sanitizer this test fails on the old readers as it does plain, by the
// crash; the check of who uses the thread's own state
// (`CompileRecordOwnerTests`) is what holds the rule.

import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoCompiler
@testable import KajoVM

/// The writer: what the compile thread does at its hook, once.
private final class RecordWriter: @unchecked Sendable {
    /// Rounds written so far (0: not there yet). Relaxed, as is `stop`: the
    /// test's own words must not order the record's accesses for the
    /// sanitizer.
    let rounds = Atomic<Int>(0)
    let stop = Atomic<Bool>(false)
    let left = Atomic<Bool>(false)
    /// Written before the VM starts.
    let vm: VM
    private var fired = false

    init(_ vm: VM) { self.vm = vm }

    /// On the compile thread. Each round adds one to `lowered`, keeps
    /// `codeBytes` at 64 times it, adds one key to `inlineNot` (`keys` of
    /// them after round n) and hands the record over.
    static func keys(_ n: Int) -> Int { n < 1024 ? n : n % 1024 + 1 }
    func write() {
        guard !fired, let ps = unsafe vm.state.pointee.native?.pointee.publisher else { return }
        fired = true
        let own = unsafe ps.own
        unsafe own.pointee.compile.record.lowered = 0
        unsafe own.pointee.compile.record.codeBytes = 0
        unsafe own.pointee.compile.record.inlineNot = [:]
        var n = 0
        while !stop.load(ordering: .relaxed) {
            n += 1
            unsafe own.pointee.compile.record.lowered = n
            unsafe own.pointee.compile.record.codeBytes = 64 * n
            if n % 1024 == 0 { unsafe own.pointee.compile.record.inlineNot = [:] }
            unsafe own.pointee.compile.record.inlineNot["a reason longer than a small string \(n % 1024)", default: 0] += 1
            unsafe handOverRecord(ps)
            rounds.store(n, ordering: .relaxed)
        }
        left.store(true, ordering: .relaxed)
    }

    func install() {
        var hook = unsafe NativePublishHook()
        unsafe hook.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.at = { ctx, point, _ in
            guard point == NativePublishPoint.lowered.rawValue else { return }
            unsafe Unmanaged<RecordWriter>.fromOpaque(ctx!).takeUnretainedValue().write()
        }
        vm.setNativePublishHook(hook)
    }
}

/// A shell's VM over the kernel under `--jit all` (every method asked for at
/// the bind, so the compile thread has a batch with no program running), not
/// started.
private func recordShell() throws -> ShellVM {
    var o = Headless.Options()
    o.heapMiB = 256
    o.workers = 1
    switch JitSetups.make(mode: "all", image: kernelImage, environment: jitServeSettings, library: checkoutLowerLibrary) {
    case .success(let setup): setup.apply(to: &o)
    case .failure(let f): throw ShellError.options("the JIT's set-up: \(f.word)")
    }
    return try ShellVM(image: kernelImage, options: o, callbacks: TestShell().callbacks)
}

@Suite struct CompileRecordTests {
    /// Every read made while the compile thread writes is of a record that
    /// was whole.
    @Test func aHostReadsTheCompileThreadsRecordWhileItIsWritten() throws {
        let vm = try recordShell()
        let writer = RecordWriter(vm.vm)
        writer.install()
        vm.start()
        defer {
            writer.stop.store(true, ordering: .relaxed)
            _ = vm.close()
            withExtendedLifetime(writer) {}
        }
        let t0 = Date()
        func late() -> Bool { Date().timeIntervalSince(t0) > awayBound }
        while writer.rounds.load(ordering: .relaxed) == 0 && !late() { usleep(500) }
        try #require(writer.rounds.load(ordering: .relaxed) > 0, "the compile thread never lowered a batch")
        let wanted = 100
        var during = 0, reads = 0, torn: [String] = [], seen = Set<Int>()
        while during < wanted && !late() {
            let before = writer.rounds.load(ordering: .relaxed)
            let w = try #require(vm.jitWindow())
            let line = vm.engineReport()
            let r = try #require(vm.vm.nativeJitRecord)
            let after = writer.rounds.load(ordering: .relaxed)
            reads += 1
            if after > before { during += 1 }
            var f: [String: Int] = [:]
            for part in line.split(separator: " ") {
                let kv = part.split(separator: "=")
                if kv.count == 2, let v = Int(kv[1]) { f[String(kv[0])] = v }
            }
            let line1 = f["jit_lowered"] ?? -1
            seen.insert(r.lowered)
            if f["jit_code_bytes"] != 64 * line1 { torn.append(line) }
            if r.codeBytes != 64 * r.lowered || r.inlineNot.count != RecordWriter.keys(r.lowered) {
                torn.append("lowered=\(r.lowered) codeBytes=\(r.codeBytes) keys=\(r.inlineNot.count)")
            }
            // Never older than a read before it, and no newer than the
            // writer's round (one is handed over before it is counted).
            if line1 < Int(w.lowered) || r.lowered < line1 || r.lowered > writer.rounds.load(ordering: .relaxed) + 1 {
                torn.append("window lowered=\(w.lowered), line \(line1), record \(r.lowered), rounds \(after)")
            }
        }
        printLargestMargin("compile.record.reads", .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
        print("compile record reads=\(reads) during=\(during) of \(wanted) rounds=\(writer.rounds.load(ordering: .relaxed)) distinct=\(seen.count) torn=\(torn.count) \(torn.first ?? "")")
        #expect(during >= wanted, "\(during) of \(reads) reads fell inside the writing")
        #expect(seen.count > wanted / 2, "the reads saw \(seen.count) records: the hand-over does not reach a running reader")
        #expect(torn.isEmpty, "\(torn.count) reads were of no whole record: \(torn.prefix(3))")
    }
}
