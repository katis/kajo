// Calling C, part 2, step 0 a (docs/modules/ffi-buffers.md, starting
// position 1): an exit block that has begun is finished. A Process in each
// exit the kernel has is terminated at each poll in turn, from before the
// protected block to after the exit, driven slice by slice on one worker
// with every poll but a slice's first preempting (as decision 50's Monitor
// test): afterwards the lock is free with its one signal, the exit block
// ran once and whole, and the Process ended. On the starting commit a
// termination at a poll inside an exit block (after `ensure:` marked itself
// complete) cut the rest of the block off: a Mutex, a Semaphore, a Monitor
// and `Smalltalk registry:` stayed taken for good.

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoVM

private let exitsDirectory: String = {
    var url = URL(fileURLWithPath: #filePath)
    url.deleteLastPathComponent()
    return url.appendingPathComponent("Fixtures/exits").path
}()

private let exitsImage: [UInt8] = {
    try! KernelBuild.build(KernelBuild.sources(in: [kernelDirectory, exitsDirectory])).image
}()

private final class ExitStepped {
    let img: Image
    let vm: VM
    let cls: Oop

    init() throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        let (c0, c) = try Headless.configs(o).get()
        var vc = c0
        vc.stress = .preemptEveryPoll
        var oc = c
        oc.onVerifyFailure = .record
        img = try Image.load(image: exitsImage, config: oc)
        vm = VM(image: img, config: vc)
        cls = img.om.classOop(img.classIndex(named: "ExitProbe")!)
    }

    func spawn(_ selector: String) throws -> Oop { try #require(vm.spawn(receiver: cls, selector: selector)) }

    /// Run slices on worker 1 until nothing is ready (bounded).
    func settle() {
        for _ in 0..<20_000 where vm.runOneSlice(worker: 1) {}
    }

    /// `ExitProbe selector` run to its end: its SmallInteger answer, or nil
    /// when it did not end (a lock still taken) or answered something else.
    func answer(_ selector: String) throws -> Int64? {
        let p = try spawn(selector)
        settle()
        defer { vm.release(p) }
        guard vm.state(of: p) == .terminated else { return nil }
        let v = vm.result(of: p)
        return v.isSmallInteger ? v.smallIntegerValue : nil
    }

    /// Calling C, part 4e, step 0d: the helper's move needs a host that
    /// turns a main worker (`wakeMain`); the stepped VM is that host and
    /// turns worker 0 itself (`settleBoth`, `stepBoth`).
    func turnMain() {
        unsafe vm.hooks = unsafe VMHooks(wakeMain: { _ in })
    }

    /// One slice on worker 1, else on worker 0 (the main worker).
    func stepBoth() -> Bool { vm.runOneSlice(worker: 1) || vm.runOneSlice(worker: 0) }

    /// Run slices on both workers until nothing is ready (bounded).
    func settleBoth() {
        for _ in 0..<40_000 where stepBoth() {}
    }

    /// `answer` with both workers turned.
    func answerBoth(_ selector: String) throws -> Int64? {
        let p = try spawn(selector)
        settleBoth()
        defer { vm.release(p) }
        guard vm.state(of: p) == .terminated else { return nil }
        let v = vm.result(of: p)
        return v.isSmallInteger ? v.smallIntegerValue : nil
    }

    func end() {
        vm.terminateAll()
        settle()
        #expect(img.om.counters.verifierFailures == 0)
        vm.destroy()
        img.destroy()
    }
}

/// What one exit's run must leave: the probes that read it.
private struct ExitCase: Sendable, CustomStringConvertible {
    let run: String
    /// Each must answer 1 after the termination (the lock's one signal, a
    /// fresh entry that gets in).
    let free: [String]
    /// The exit block's two counts (before and after its own polls): equal,
    /// at most 1, and exactly 1 when `always` and the protected block began
    /// (`ranR`).
    let counted: Bool
    let always: Bool
    var description: String { run }
}

private let exitCases: [ExitCase] = [
    ExitCase(run: "mutexRun", free: ["mutexExcess", "enterMutex", "mutexExcess"], counted: false, always: false),
    ExitCase(run: "semaphoreRun", free: ["semaphoreExcess", "enterSemaphore", "semaphoreExcess"], counted: false, always: false),
    ExitCase(run: "monitorRun", free: ["monitorExcess", "enterMonitor", "monitorExcess"], counted: false, always: false),
    ExitCase(run: "registryRun", free: ["enterRegistry"], counted: false, always: false),
    // The lock `Process>>terminateUnwinding` itself takes (`Unwinding note:for:`).
    ExitCase(run: "notesRun", free: ["enterNotes"], counted: false, always: false),
    ExitCase(run: "ensureRun", free: [], counted: true, always: true),
    ExitCase(run: "curtailRun", free: [], counted: true, always: false),
    ExitCase(run: "returnRun", free: [], counted: true, always: true),
    ExitCase(run: "curtailReturnRun", free: [], counted: true, always: true),
]

/// The size a tier's sanitizer gate runs (the resume list's step 0,
/// docs/modules/resume-list.md; the owner, 2026-12-21: "yes to smaller
/// suite"): the every-poll tests terminate at every second poll (k odd)
/// there and at every poll elsewhere; the nested-exit test runs with no
/// second termination there and with 0, 1 and 2 elsewhere. The plain gates
/// of every tier and the weekly run's gates (`KAJO_TEST_SIZE=full`) run the
/// suite whole. No assertion and no bound depends on the size.
private let exitPollStep: Int = sized("ExitTerminationTests.everyPoll", tier: compilerTestsUnderThreadSanitizer ? 2 : 1, full: 1)
private let exitSeconds: [Int] = sized("ExitTerminationTests.nestedSecond", tier: compilerTestsUnderThreadSanitizer ? [0] : [0, 1, 2], full: [0, 1, 2])

/// One line a case: the size it ran.
private func printExitSize(_ test: String) {
    print("exit-size test=\(test) size=\(testSize.rawValue) sanitizer=\(compilerTestsUnderThreadSanitizer) pollStep=\(exitPollStep) seconds=\(exitSeconds)")
}

// Serialized: the resume list's step 0 ran it unserialized under the
// brief's clause and took that back (the compiler shard under the loaded
// sanitizer read 3838 s against 3896, bound by ForeignCSuites).
@Suite(.serialized) struct ExitTerminationTests {
    @Test(arguments: exitCases)
    fileprivate func aTerminationAtEveryPollLeavesTheExitWhole(_ c: ExitCase) throws {
        let bodyClock = BodyClock("ExitTerminationTests.aTerminationAtEveryPollLeavesTheExitWhole.\(c)"); defer { bodyClock.end() }
        printExitSize("aTerminationAtEveryPollLeavesTheExitWhole.\(c)")
        let t = try ExitStepped()
        var ended = false
        var landed = 0
        var bad: [String] = []
        for k in stride(from: 1, through: 800, by: exitPollStep) where !ended {
            #expect(try t.answer("setUp") == 0)
            let p = try t.spawn(c.run)
            var steps = 0
            while steps < k, t.vm.state(of: p) == .ready, t.vm.runOneSlice(worker: 1) { steps += 1 }
            if t.vm.state(of: p) == .terminated { ended = true; t.vm.release(p); break }
            landed += 1
            #expect(t.vm.interruptProcess(p, kind: 1))
            t.settle()
            var why: [String] = []
            if t.vm.state(of: p) != .terminated { why.append("not ended: \(t.vm.state(of: p))") }
            for probe in c.free {
                let v = try t.answer(probe)
                if v != 1 { why.append("\(probe) \(v.map(String.init) ?? "did not end")") }
            }
            if c.counted {
                let a = try t.answer("ranA"), b = try t.answer("ranB"), r = try t.answer("ranR")
                if a != b || (a ?? 9) > 1 || (c.always && r == 1 && a != 1) {
                    why.append("exit block ran \(a.map(String.init) ?? "?") begun, \(b.map(String.init) ?? "?") whole")
                }
            }
            if !why.isEmpty { bad.append("k \(k): \(why.joined(separator: ", "))") }
            t.vm.release(p)
            // A lock left taken blocks every later run: the first is the finding.
            if !why.isEmpty && !c.free.isEmpty { break }
        }
        print("exit-every-poll run=\(c.run) polls=\(landed) ended=\(ended) bad=\(bad.count) \(bad.prefix(6))")
        #expect(ended, "\(c.run) never ran to its end in 800 polls")
        #expect(landed > 5, "terminations landed at \(landed) polls")
        #expect(bad.isEmpty, "\(c.run): \(bad.count) of \(landed) polls: \(bad.prefix(8))")
        t.end()
    }

    /// Calling C, part 4e, step 0d: a Process inside `ProcessorScheduler
    /// onMainDo:` (an exit block inside the helper's block, on the main
    /// worker) terminated at each poll in turn, from before the move to after
    /// the move back, both workers turned slice by slice with every poll but
    /// a slice's first preempting: it ends, its exit block ran once and
    /// whole when its protected block began, it never went on past the
    /// helper, and the helper works afterwards for a fresh Process (the main
    /// worker free, the move back made). Sized as its neighbours are.
    @Test func aTerminationAtEveryPollOfTheHelperLeavesTheMainWorkerFree() throws {
        let bodyClock = BodyClock("ExitTerminationTests.aTerminationAtEveryPollOfTheHelperLeavesTheMainWorkerFree"); defer { bodyClock.end() }
        printExitSize("aTerminationAtEveryPollOfTheHelperLeavesTheMainWorkerFree")
        let t = try ExitStepped()
        t.turnMain()
        var ended = false
        var landed = 0
        var bad: [String] = []
        #expect(try t.answerBoth("helperFree") == 1, "the helper before any termination")
        for k in stride(from: 1, through: 1500, by: exitPollStep) where !ended {
            #expect(try t.answerBoth("setUp") == 0)
            let p = try t.spawn("helperRun")
            var steps = 0
            while steps < k, t.vm.state(of: p) == .ready, t.stepBoth() { steps += 1 }
            if t.vm.state(of: p) == .terminated { ended = true; t.vm.release(p); break }
            landed += 1
            #expect(t.vm.interruptProcess(p, kind: 1))
            t.settleBoth()
            var why: [String] = []
            if t.vm.state(of: p) != .terminated { why.append("not ended: \(t.vm.state(of: p))") }
            let a = try t.answerBoth("ranA"), b = try t.answerBoth("ranB"), r = try t.answerBoth("ranR"), w = try t.answerBoth("wentOn")
            if a != b || (a ?? 9) > 1 || (r == 1 && a != 1) { why.append("exit block ran \(a ?? -1) begun, \(b ?? -1) whole") }
            if w == 1 { why.append("went on after the termination") }
            let free = try t.answerBoth("helperFree")
            if free != 1 { why.append("helperFree \(free.map(String.init) ?? "did not end")") }
            if !why.isEmpty { bad.append("k \(k): \(why.joined(separator: ", "))") }
            t.vm.release(p)
            if free != 1 { break }
        }
        print("exit-helper polls=\(landed) ended=\(ended) bad=\(bad.count) \(bad.prefix(6))")
        #expect(ended, "helperRun never ran to its end in 1500 polls")
        #expect(landed > 5, "terminations landed at \(landed) polls")
        #expect(bad.isEmpty, "helperRun: \(bad.count) of \(landed) polls: \(bad.prefix(8))")
        t.end()
    }

    /// A second termination while the first waits for an exit block to
    /// end (`j` slices after the first, so it lands inside the block the
    /// first let run): it waits for the same block, which still runs once
    /// and whole, and the Process ends.
    @Test(arguments: exitCases.filter { ["mutexRun", "ensureRun", "returnRun", "curtailReturnRun", "notesRun"].contains($0.run) })
    fileprivate func aSecondTerminationWaitsForTheSameExit(_ c: ExitCase) throws {
        let bodyClock = BodyClock("ExitTerminationTests.aSecondTerminationWaitsForTheSameExit.\(c)"); defer { bodyClock.end() }
        printExitSize("aSecondTerminationWaitsForTheSameExit.\(c)")
        let t = try ExitStepped()
        var ended = false
        var landed = 0
        var bad: [String] = []
        for k in stride(from: 1, through: 800, by: exitPollStep) where !ended {
            for j in [1, 2] {
                #expect(try t.answer("setUp") == 0)
                let p = try t.spawn(c.run)
                var steps = 0
                while steps < k, t.vm.state(of: p) == .ready, t.vm.runOneSlice(worker: 1) { steps += 1 }
                if t.vm.state(of: p) == .terminated { ended = true; t.vm.release(p); break }
                landed += 1
                #expect(t.vm.interruptProcess(p, kind: 1))
                var more = 0
                while more < j, t.vm.state(of: p) == .ready, t.vm.runOneSlice(worker: 1) { more += 1 }
                if t.vm.state(of: p) != .terminated { _ = t.vm.interruptProcess(p, kind: 1) }
                t.settle()
                var why: [String] = []
                if t.vm.state(of: p) != .terminated { why.append("not ended: \(t.vm.state(of: p))") }
                for probe in c.free {
                    let v = try t.answer(probe)
                    if v != 1 { why.append("\(probe) \(v.map(String.init) ?? "did not end")") }
                }
                if c.counted {
                    let a = try t.answer("ranA"), b = try t.answer("ranB"), r = try t.answer("ranR")
                    if a != b || (a ?? 9) > 1 || (c.always && r == 1 && a != 1) {
                        why.append("exit block ran \(a.map(String.init) ?? "?") begun, \(b.map(String.init) ?? "?") whole")
                    }
                }
                if !why.isEmpty { bad.append("k \(k) j \(j): \(why.joined(separator: ", "))") }
                t.vm.release(p)
                if !why.isEmpty && !c.free.isEmpty { ended = true; break }
            }
        }
        print("exit-twice run=\(c.run) landed=\(landed) bad=\(bad.count) \(bad.prefix(6))")
        #expect(landed > 5, "terminations landed at \(landed) polls")
        #expect(bad.isEmpty, "\(c.run): \(bad.count) of \(landed): \(bad.prefix(8))")
        t.end()
    }

    /// An exit block inside another, left by a return or an exception's
    /// return (the main session's check of part 2): terminated at each
    /// poll, the outer block runs once and whole with the value the inner
    /// method answered (2), and the Process never goes on past it. Before
    /// the fix the unwinder took the termination for done while the outer
    /// block still had to run, dropped the return (the method went on past
    /// its `^` and answered 3, or the Error), and a termination that landed
    /// while the unwinder was leaving an exit was lost.
    @Test(arguments: ["nestedReturnRun", "nestedHandledRun", "leaveRun"], exitSeconds)
    func anExitLeftByAReturnInsideAnotherKeepsItsValueAndItsTermination(_ run: String, _ second: Int) throws {
        let bodyClock = BodyClock("ExitTerminationTests.anExitLeftByAReturnInsideAnotherKeepsItsValueAndItsTermination.\(run).\(second)"); defer { bodyClock.end() }
        printExitSize("anExitLeftByAReturnInsideAnotherKeepsItsValueAndItsTermination.\(run).\(second)")
        let t = try ExitStepped()
        var ended = false
        var landed = 0
        var bad: [String] = []
        for k in 1...1500 where !ended {
            #expect(try t.answer("setUp") == 0)
            let p = try t.spawn(run)
            var steps = 0
            while steps < k, t.vm.state(of: p) == .ready, t.vm.runOneSlice(worker: 1) { steps += 1 }
            if t.vm.state(of: p) == .terminated { ended = true; t.vm.release(p); break }
            landed += 1
            #expect(t.vm.interruptProcess(p, kind: 1))
            if second > 0 {
                var more = 0
                while more < second, t.vm.state(of: p) == .ready, t.vm.runOneSlice(worker: 1) { more += 1 }
                if t.vm.state(of: p) != .terminated { _ = t.vm.interruptProcess(p, kind: 1) }
            }
            t.settle()
            var why: [String] = []
            if t.vm.state(of: p) != .terminated { why.append("not ended: \(t.vm.state(of: p))") }
            let a = try t.answer("ranA"), b = try t.answer("ranB"), r = try t.answer("ranR"), v = try t.answer("ranV"), w = try t.answer("wentOn")
            if a != b || (a ?? 9) > 1 || (r == 1 && a != 1) { why.append("outer exit \(a ?? -1) begun, \(b ?? -1) whole") }
            if run != "leaveRun", b == 1, v != 2 { why.append("the inner method answered \(v ?? -1)") }
            // No poll lies between W's store and the Process's end.
            if w == 1 { why.append("went on after the termination") }
            if !why.isEmpty { bad.append("k \(k): \(why.joined(separator: ", "))") }
            t.vm.release(p)
        }
        print("exit-nested run=\(run) second=\(second) polls=\(landed) ended=\(ended) bad=\(bad.count) \(bad.prefix(6))")
        #expect(ended && landed > 5, "terminations landed at \(landed) polls")
        #expect(bad.isEmpty, "\(run): \(bad.count) of \(landed) polls: \(bad.prefix(8))")
        t.end()
    }
}
