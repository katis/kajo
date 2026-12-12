// Serving under the JIT, step 1 (docs/modules/jit-serving.md, "Step 1: the
// table of operations"): each operation of the development protocol against
// compiled code in a real target, a `DevTarget` under `--jit hot` with low
// thresholds. Each test defines its own class through the protocol, runs
// the methods under test until the bound list names them, and asserts by a
// counter or by the native markers on a Process's stack (read in a host
// stop, `ShellVM.nativeLook`) that the operation met compiled code: a test
// that passes interpreted proves nothing here.
//
// By hand:
//   KAJO_JIT_SERVE_ENGINE=off  the targets serve interpreted, as the start's
//                              did: every test must fail on its assertion
//                              that compiled code was met.
//   KAJO_JIT_SERVE_STRESS=stop|preempt  the VM's stress flags (a stop at
//                              every poll, a preemption at every poll).
//   KAJO_JIT_SERVE_BROKEN=jitEntryIgnoresStepping|jitNoFlushAfterPublication
//                              a broken variant of the entry.
//   KAJO_JIT_SERVE_FORK=idle   a forked Process waits on a Semaphore and
//                              runs no loop: the six forked-loop tests must
//                              fail on their assertion that the Process is
//                              inside compiled code (the Mac apps' module,
//                              step 0a).
//   KAJO_JIT_SERVE_ENTRY=0     the interpreter's entry at a send off
//                              (KAJO_JIT_ENTRY=0 in the targets' settings):
//                              the forked loops start interpreted (the Mac
//                              apps' module, step 0a).

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoVM
import KajoAOT

private let jitEnv = ProcessInfo.processInfo.environment

/// The tests' thresholds: a method is asked for at its second tick or its
/// second call from native code, and a batch is taken at once.
let jitServeSettings = ["KAJO_JIT_TICKS": "2", "KAJO_JIT_CALLS": "2", "KAJO_JIT_GATHER_US": "0"]

/// The targets serve under the JIT unless KAJO_JIT_SERVE_ENGINE=off.
private var jitServeOn: Bool { jitEnv["KAJO_JIT_SERVE_ENGINE"] != "off" }

/// A target under `--jit hot` with the tests' thresholds (and the by-hand
/// stress flag or broken variant), or interpreted under
/// KAJO_JIT_SERVE_ENGINE=off.
func jitServeTarget(settings: [String: String] = [:], saves: String? = nil) throws -> RunningTarget {
    var s = jitServeSettings.merging(settings) { _, b in b }
    if let entry = jitEnv["KAJO_JIT_SERVE_ENTRY"] { s["KAJO_JIT_ENTRY"] = entry }
    return try RunningTarget(jit: jitServeOn ? "hot" : nil, jitEnvironment: s) { o in
        if let stress = jitEnv["KAJO_JIT_SERVE_STRESS"] { o.vmStress = stress }
        if let saves { o.saves = ImageFolder(saves) }
        switch jitEnv["KAJO_JIT_SERVE_BROKEN"] {
        case "jitEntryIgnoresStepping": o.nativeSwitches.jitEntryIgnoresStepping = true
        case "jitNoFlushAfterPublication": o.nativeSwitches.jitNoFlushAfterPublication = true
        default: break
        }
    }
}

extension RunningTarget {
    var look: ShellNativeLook { target.vm.nativeLook() }

    /// One line of what the engine did, for failure messages and the log.
    func lookLine(_ l: ShellNativeLook? = nil) -> String {
        let l = l ?? look
        return "bound=\(l.bound.count) groups=\(l.groupsPublished) entered=\(l.jit.entered) blockEntered=\(l.jit.blockEntered) "
            + "ticks=\(l.jit.ticks) requests=\(l.jit.tickRequests + l.jit.callRequests) toNativeAtPoll=\(l.native.toNativeAtPoll) "
            + "nativeSends=\(l.native.nativeSends) declinedStepping=\(l.jit.declinedStepping) enteredWhileStepping=\(l.jit.enteredWhileStepping) "
            + "inside=\(l.inside.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")) "
            + "unboundDeath=\(l.unboundDeath) markers=\(l.markers) places=\(l.places.sorted { $0.key < $1.key }.map { "\($0.key):[\($0.value)]" }.joined(separator: " "))"
    }

    /// Waits until `done` holds of the engine's look: quiet-bounded on what
    /// the compile thread and the workers do (groups published, ticks,
    /// requests, entries, the interpreter leaving for native code), with a
    /// ceiling; runs `drive` between looks when given. Records an issue that
    /// says where it stood when the wait fails. Answers the last look.
    /// `progress` replaces what counts as the engine moving (a wait for one
    /// Process to be inside native code counts entries and hand-overs only:
    /// an interpreted loop ticks for ever).
    @discardableResult
    func waitEngine(_ why: String, test: String = #function, drive: (() throws -> Void)? = nil,
                    progress custom: ((ShellNativeLook) -> UInt64)? = nil,
                    _ done: (ShellNativeLook) -> Bool) throws -> ShellNativeLook {
        let quiet: Double = compilerTestsUnderThreadSanitizer ? 300 : 60
        let ceiling: Double = compilerTestsUnderThreadSanitizer ? 3600 : 600
        let t0 = Date()
        var lastChange = t0, longest = 0.0
        func progress(_ l: ShellNativeLook) -> UInt64 {
            if let custom { return custom(l) }
            return l.groupsPublished &+ l.jit.ticks &+ l.jit.tickRequests &+ l.jit.callRequests &+ l.jit.entered &+ l.native.toNativeAtPoll
        }
        var l = look, p = progress(l)
        while !done(l) {
            if !jitServeOn {
                // Interpreted: nothing will compile; drive once and stop.
                try drive?()
                l = look
                break
            }
            if let drive { try drive() } else { usleep(50_000) }
            l = look
            let now = Date(), q = progress(l)
            if q != p {
                longest = max(longest, now.timeIntervalSince(lastChange))
                p = q
                lastChange = now
            }
            if now.timeIntervalSince(lastChange) >= quiet || now.timeIntervalSince(t0) >= ceiling {
                Issue.record("\(why): the engine stood still for \(f1(now.timeIntervalSince(lastChange))) s (\(f1(now.timeIntervalSince(t0))) s in): \(lookLine(l)) bound: \(l.bound.filter { !$0.contains("DoIt") }.prefix(40))")
                break
            }
        }
        let name = "jitServe.\(marginTest(test)).\(why.split(separator: " ").joined(separator: "_"))"
        printLargestMargin(name + ".quiet", .quiet, value: max(longest, Date().timeIntervalSince(lastChange)), bound: quiet)
        printLargestMargin(name + ".total", .deadline, value: Date().timeIntervalSince(t0), bound: ceiling)
        return l
    }
}

extension RunningTarget {
    /// Waits until the Process `pid` is inside native code in a look (its
    /// worker's code epoch word is not quiescent), quiet-bounded on entries
    /// and hand-overs at a poll, and answers that look. The Mac apps'
    /// module, step 0a: the VM's count of entries is no evidence about one
    /// Process, since the session's own evaluate raises it too.
    /// Prints both readings: `inside=` (this assertion) and
    /// `entriesRose=` (the old one: the VM's entries rose after `before`,
    /// the look taken before the fork).
    func waitInside(_ pid: JSONValue, _ why: String, before: ShellNativeLook, test: String = #function) throws -> ShellNativeLook {
        let id = pid.int ?? -1
        let l = try waitEngine(why, test: test, progress: { $0.jit.entered &+ $0.native.toNativeAtPoll &+ $0.groupsPublished }) {
            $0.inside[id] == true
        }
        print("jit-serve inside test=\(marginTest(test)) process=\(id) inside=\(l.inside[id] == true) entriesRose=\(l.jit.entered > before.jit.entered)")
        return l
    }
}

extension ProtocolClient {
    /// A class of the test's own, with its methods (instance side, or the
    /// class side for a source that begins `class `).
    func defineClass(_ name: String, superclass: String = "Object", classVariables: String = "", _ methods: [String]) throws {
        _ = try request("class.define", [("name", .string(name)), ("superclass", .string(superclass)),
                                         ("classVariables", .string(classVariables))])
        for m in methods {
            if m.hasPrefix("class ") {
                _ = try request("method.compile", [("className", .string(name)), ("source", .string(String(m.dropFirst(6)))),
                                                   ("side", .string("class"))])
            } else {
                try compile(name, m)
            }
        }
    }

    /// A Process forked at priority 0 running `source`; its id. Under
    /// KAJO_JIT_SERVE_FORK=idle (by hand, the Mac apps' module, step 0a) the
    /// Process waits on a Semaphore instead and never runs `source`: a test
    /// that asserts its Process met compiled code must then fail.
    func fork(_ source: String) throws -> JSONValue {
        let body = jitEnv["KAJO_JIT_SERVE_FORK"] == "idle" ? "Semaphore new wait" : source
        let id = try eval("([\(body)] forkAt: 0) id")["value"]?.string ?? ""
        return .int(Int64(id) ?? -1)
    }

    /// The frames of a stopped Process.
    func frames(_ p: JSONValue) throws -> [JSONValue] {
        try request("process.frames", [("process", p)]).array ?? []
    }

    /// `process.evaluate` in frame `frame` (1-based).
    func evalIn(_ p: JSONValue, _ frame: Int, _ source: String) throws -> String? {
        try request("process.evaluate", [("process", p), ("frame", .int(Int64(frame))), ("source", .string(source))])["value"]?.string
    }
}

/// The text of a frame's source range.
func rangeText(_ frame: JSONValue, source: String) -> String {
    guard let r = frame["range"]?.array, let a = r.first?.int, let b = r.last?.int else { return "?" }
    let bytes = Array(source.utf8)
    guard a >= 1, Int(b) <= bytes.count, a <= b else { return "?" }
    return String(decoding: bytes[Int(a - 1)..<Int(b)], as: UTF8.self)
}

@Suite(.serialized) struct JitProtocolTests {
    /// An error inside a compiled method stops for the debugger: its frames,
    /// the failing send's source range and the frame's variables are right,
    /// and evaluate in the frame reads and writes them.
    @Test func anErrorInACompiledMethodStopsWithItsFramesAndVariables() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        let src = "sum: n fail: k\n\t| s |\n\ts := 0.\n\t1 to: n do: [:i | s := s + i. i = k ifTrue: [self zork: s]].\n\t^ s"
        try s.defineClass("SJErr", [src])
        try t.waitEngine("sum:fail: bound", drive: { _ = try s.eval("SJErr new sum: 200000 fail: 0") }) { $0.isBound("SJErr>>sum:fail:") }
        let before = t.look
        let (p, e) = try s.stopIn("SampleDebug result: (SJErr new sum: 200000 fail: 777)")
        let at = t.look
        print("jit-serve error-stop \(t.lookLine(at))")
        #expect(e["reason"] == .string("error"))
        #expect(at.isBound("SJErr>>sum:fail:"), "\(t.lookLine(at))")
        #expect(at.jit.entered > before.jit.entered, "the doit's send did not enter compiled code: \(t.lookLine(at))")
        #expect((at.markers[p.int ?? -1] ?? 0) > 0, "no native marker on the stopped Process's stack: \(t.lookLine(at))")
        let frames = try s.frames(p)
        guard let k = frames.firstIndex(where: { $0["method"] == .string("SJErr>>sum:fail:") }) else {
            Issue.record("no sum:fail: frame in \(frames)"); return
        }
        #expect(frames.first?["method"] == .string("Object>>doesNotUnderstand:"))
        #expect(rangeText(frames[k], source: frames[k]["source"]?.string ?? "") == "self zork: s")
        let names = Set((frames[k]["variables"]?.array ?? []).compactMap { $0["name"]?.string })
        #expect(names.isSuperset(of: ["n", "k", "s"]), "\(names)")
        #expect(try s.evalIn(p, k + 1, "s") == "302253")
        #expect(try s.evalIn(p, k + 1, "n") == "200000")
        #expect(try s.evalIn(p, k + 1, "k") == "777")
        _ = try s.evalIn(p, k + 1, "s := 5")
        #expect(try s.evalIn(p, k + 1, "s") == "5")
        _ = try s.request("process.terminate", [("process", p)])
    }

    /// Step over, into a bound method and out of it from a stop, then
    /// proceed: the stepped Process runs interpreted (the entry declines),
    /// the step into stops in the bound callee's frame, and after the
    /// proceed the Process enters compiled code again. Broken variant:
    /// KAJO_JIT_SERVE_BROKEN=jitEntryIgnoresStepping.
    @Test func aStopInACompiledMethodStepsThroughBoundMethodsAndProceedsCompiled() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        try s.defineClass("SJStep", [
            "twice: x\n\t^ x * 2",
            "work: n\n\t| s |\n\ts := 0.\n\t1 to: n do: [:i | s := s + (self twice: i)].\n\t^ s",
            "stepIn: n\n\t| a |\n\tself notYetDefined.\n\ta := self work: n.\n\ta := self twice: a.\n\ta := a + (self work: n).\n\t^ a",
        ])
        try t.waitEngine("work: and twice: bound", drive: { _ = try s.eval("SJStep new work: 50000") }) {
            $0.isBound("SJStep>>work:") && $0.isBound("SJStep>>twice:")
        }
        let (p, _) = try s.stopIn("SampleDebug result: (SJStep new stepIn: 100)")
        let frames = try s.frames(p)
        guard let k = frames.firstIndex(where: { $0["method"] == .string("SJStep>>stepIn:") }) else {
            Issue.record("no stepIn: frame in \(frames)"); return
        }
        let source = frames[k]["source"]?.string ?? ""
        func step(_ mode: String, _ frame: Int) throws -> JSONValue {
            let mark = s.eventMark
            _ = try s.request("process.step", [("process", p), ("mode", .string(mode)), ("frame", .int(Int64(frame)))])
            let e = try s.stopped(since: mark, process: p)
            #expect(e["reason"] == .string("step"))
            return e
        }
        var e = try step("over", k + 1)
        #expect(e["frames"]?.array?.first?["method"] == .string("SJStep>>stepIn:"))
        #expect(rangeText(e["frames"]?.array?.first ?? .null, source: source) == "self work: n")
        let beforeInto = t.look
        e = try step("into", 1)
        let afterInto = t.look
        print("jit-serve step into \(t.lookLine(afterInto))")
        #expect(e["frames"]?.array?.first?["method"] == .string("SJStep>>work:"), "\(e["frames"]?.array?.first ?? .null)")
        #expect(afterInto.jit.declinedStepping > beforeInto.jit.declinedStepping, "the step's send to a bound method was not declined: \(t.lookLine(afterInto))")
        #expect(afterInto.isBound("SJStep>>work:"))
        e = try step("out", 1)
        #expect(e["frames"]?.array?.first?["method"] == .string("SJStep>>stepIn:"))
        #expect(rangeText(e["frames"]?.array?.first ?? .null, source: source) == "self work: n")
        e = try step("over", 1)
        #expect(rangeText(e["frames"]?.array?.first ?? .null, source: source) == "self twice: a")
        #expect(try s.evalIn(p, 1, "a") == "10100")
        let beforeProceed = t.look
        _ = try s.request("process.proceed", [("process", p)])
        try s.waitForResult("30300")
        let after = t.look
        print("jit-serve step proceeded \(t.lookLine(after))")
        #expect(after.jit.entered > beforeProceed.jit.entered, "after proceed no entry into compiled code: \(t.lookLine(after))")
        #expect(after.jit.enteredWhileStepping == 0, "\(t.lookLine(after))")
    }

    /// `process.retrySend` and `process.restart` in a frame of a bound
    /// method stopped at a send that found no method.
    @Test func restartAndRetryInAFrameOfABoundMethod() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        try s.defineClass("SJRetry", [
            "calcA: x\n\t| s |\n\ts := 0.\n\t1 to: 20000 do: [:i | s := s + i].\n\tx > 0 ifTrue: [s := s + (self zorkA: x)].\n\t^ s",
            "calcB: x\n\t| s |\n\ts := 0.\n\t1 to: 20000 do: [:i | s := s + i].\n\tx > 0 ifTrue: [s := s + (self zorkB: x)].\n\t^ s",
        ])
        try t.waitEngine("calcA: and calcB: bound", drive: { _ = try s.eval("SJRetry new calcA: 0; calcB: 0") }) {
            $0.isBound("SJRetry>>calcA:") && $0.isBound("SJRetry>>calcB:")
        }
        // Retry: the send that found nothing, after its method is defined.
        var (p, _) = try s.stopIn("SampleDebug result: (SJRetry new calcA: 5)")
        var l = t.look
        print("jit-serve retry stop \(t.lookLine(l))")
        #expect((l.markers[p.int ?? -1] ?? 0) > 0, "no native marker on the stopped Process's stack: \(t.lookLine(l))")
        try s.compile("SJRetry", "zorkA: x\n\t^ x * 100")
        _ = try s.request("process.retrySend", [("process", p)])
        try s.waitForResult("200010500")
        // Restart: the bound method's frame runs again from its start.
        (p, _) = try s.stopIn("SampleDebug result: (SJRetry new calcB: 7)")
        l = t.look
        #expect((l.markers[p.int ?? -1] ?? 0) > 0, "no native marker on the stopped Process's stack: \(t.lookLine(l))")
        let frames = try s.frames(p)
        guard let k = frames.firstIndex(where: { $0["method"] == .string("SJRetry>>calcB:") }) else {
            Issue.record("no calcB: frame in \(frames)"); return
        }
        // After the restart the frame runs its loop again and sends zorkB:,
        // which stops at a send that finds nothing once more: a native
        // marker on the Process's stack in that second stop says that this
        // Process's restarted frame went back into compiled code (the Mac
        // apps' module, step 0a: the VM's count of entries says nothing of
        // one Process).
        try s.compile("SJRetry", "zorkB: x\n\t^ self zorkB2: x")
        let mark = s.eventMark
        _ = try s.request("process.restart", [("process", p), ("frame", .int(Int64(k + 1)))])
        _ = try s.stopped(since: mark, process: p)
        l = t.look
        print("jit-serve restart stopped again \(t.lookLine(l))")
        #expect((l.markers[p.int ?? -1] ?? 0) > 0, "after the restart no native marker on the Process's stack: \(t.lookLine(l))")
        try s.compile("SJRetry", "zorkB2: x\n\t^ x * 1000")
        _ = try s.request("process.retrySend", [("process", p)])
        try s.waitForResult("200017000")
        let after = t.look
        print("jit-serve restart \(t.lookLine(after))")
        #expect(after.isBound("SJRetry>>calcB:"), "\(t.lookLine(after))")
    }

    /// `process.suspend` of a Process inside a compiled loop stops it at a
    /// poll; its top frame is the loop's method with its variables.
    @Test func suspendStopsACompiledLoopAtAPoll() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        try s.defineClass("SJLoop", ["spinFor: n\n\t| s |\n\ts := 0.\n\t1 to: n do: [:i | s := s + (i \\\\ 7)].\n\t^ s"])
        try t.waitEngine("spinFor: bound", drive: { _ = try s.eval("SJLoop new spinFor: 200000") }) { $0.isBound("SJLoop>>spinFor:") }
        let before = t.look
        let pid = try s.fork("SampleDebug result: (SJLoop new spinFor: 2000000000)")
        let l = try t.waitInside(pid, "the fork is inside spinFor:'s code", before: before)
        print("jit-serve suspend running \(t.lookLine(l))")
        #expect(l.isBound("SJLoop>>spinFor:") && l.inside[pid.int ?? -1] == true, "the forked Process is not inside compiled code: \(t.lookLine(l))")
        let mark = s.eventMark
        _ = try s.request("process.suspend", [("process", pid)])
        let e = try s.stopped(since: mark, process: pid)
        #expect(e["reason"] == .string("suspended"))
        let frames = try s.frames(pid)
        guard let k = frames.firstIndex(where: { $0["method"] == .string("SJLoop>>spinFor:") }) else {
            Issue.record("no spinFor: frame in \(frames)"); return
        }
        #expect(k <= 1, "the loop's frame is not the top: \(frames.map { $0["method"] ?? .null })")
        let i = Int(try s.evalIn(pid, k + 1, "i") ?? "") ?? -1
        #expect(i > 0, "i read \(i)")
        _ = try s.request("process.terminate", [("process", pid)])
    }

    /// `process.terminate` of a Process running a compiled loop inside an
    /// `ensure:` runs the unwind block.
    @Test func terminateUnwindsThroughACompiledLoop() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        try s.defineClass("SJLoop", ["spinFor: n\n\t| s |\n\ts := 0.\n\t1 to: n do: [:i | s := s + (i \\\\ 7)].\n\t^ s"])
        try t.waitEngine("spinFor: bound", drive: { _ = try s.eval("SJLoop new spinFor: 200000") }) { $0.isBound("SJLoop>>spinFor:") }
        let before = t.look
        let pid = try s.fork("[SJLoop new spinFor: 2000000000] ensure: [SampleDebug result: #ensured]")
        let l = try t.waitInside(pid, "the fork is inside spinFor:'s code", before: before)
        print("jit-serve terminate running \(t.lookLine(l))")
        #expect(l.isBound("SJLoop>>spinFor:") && l.inside[pid.int ?? -1] == true, "the forked Process is not inside compiled code: \(t.lookLine(l))")
        _ = try s.request("process.terminate", [("process", pid)])
        try s.waitForResult("#ensured")
        #expect(!(try s.request("process.list").array ?? []).contains { $0["process"] == pid })
    }

    /// `method.compile` of a method another Process calls in a compiled
    /// loop: the next call runs the new method, no call runs neither, and
    /// the old method's code is unbound once it died.
    @Test func aMethodReplacedUnderACompiledLoopIsCalledNextAndTheOldOneUnbound() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        try s.defineClass("SJCall", classVariables: "Stop Counts", [
            "leaf\n\t^ 1",
            "callLoop: n\n\t| v k |\n\tCounts := Array with: 0 with: 0 with: 0.\n\tStop := false.\n\tk := 0.\n\t[Stop or: [k >= n]] whileFalse: [k := k + 1. v := self leaf. v = 1 ifTrue: [Counts at: 1 put: (Counts at: 1) + 1] ifFalse: [v = 2 ifTrue: [Counts at: 2 put: (Counts at: 2) + 1] ifFalse: [Counts at: 3 put: (Counts at: 3) + 1]]].\n\t^ Counts",
            "stop\n\tStop := true",
            "counts\n\t^ Counts",
        ])
        try t.waitEngine("callLoop: and leaf bound", drive: { _ = try s.eval("SJCall new callLoop: 200000") }) {
            $0.isBound("SJCall>>callLoop:") && $0.isBound("SJCall>>leaf")
        }
        let before = t.look
        let pid = try s.fork("SJCall new callLoop: 2000000000")
        let l = try t.waitInside(pid, "the fork is inside callLoop:'s code", before: before)
        print("jit-serve replace running \(t.lookLine(l))")
        #expect(l.isBound("SJCall>>callLoop:") && l.isBound("SJCall>>leaf") && l.inside[pid.int ?? -1] == true,
                "the forked Process is not inside compiled code: \(t.lookLine(l))")
        try s.compile("SJCall", "leaf\n\t^ 2")
        var twos = 0
        for _ in 0..<3000 {
            twos = Int(try s.eval("SJCall new counts at: 2")["value"]?.string ?? "") ?? 0
            if twos > 0 { break }
            usleep(10_000)
        }
        _ = try s.eval("SJCall new stop")
        let counts = try s.eval("SJCall new counts")["value"]?.string ?? ""
        print("jit-serve replace counts=\(counts)")
        #expect(twos > 0, "no call ran the new method: \(counts)")
        #expect(counts.hasSuffix(" 0)"), "a call answered neither: \(counts)")
        // The old method died with nothing holding it: a full collection's
        // death pass unbinds it.
        _ = try s.eval("Smalltalk garbageCollect")
        let after = t.look
        print("jit-serve replace collected \(t.lookLine(after))")
        #expect(after.unboundDeath > l.unboundDeath, "the old method's code was not unbound: \(t.lookLine(after))")
    }

    /// `method.remove` of an override a compiled loop calls: the next call
    /// runs the inherited method, no call runs neither.
    @Test func aMethodRemovedUnderACompiledLoopFallsToTheInheritedOne() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        try s.defineClass("SJBase", classVariables: "Stop Counts", [
            "leaf\n\t^ 1",
            "callLoop: n\n\t| v k |\n\tCounts := Array with: 0 with: 0 with: 0.\n\tStop := false.\n\tk := 0.\n\t[Stop or: [k >= n]] whileFalse: [k := k + 1. v := self leaf. v = 1 ifTrue: [Counts at: 1 put: (Counts at: 1) + 1] ifFalse: [v = 2 ifTrue: [Counts at: 2 put: (Counts at: 2) + 1] ifFalse: [Counts at: 3 put: (Counts at: 3) + 1]]].\n\t^ Counts",
            "stop\n\tStop := true",
            "counts\n\t^ Counts",
        ])
        try s.defineClass("SJSub", superclass: "SJBase", ["leaf\n\t^ 2"])
        try t.waitEngine("callLoop: and the override bound", drive: { _ = try s.eval("SJSub new callLoop: 200000") }) {
            $0.isBound("SJBase>>callLoop:") && $0.isBound("SJSub>>leaf")
        }
        let before = t.look
        let pid = try s.fork("SJSub new callLoop: 2000000000")
        let l = try t.waitInside(pid, "the fork is inside callLoop:'s code", before: before)
        print("jit-serve remove running \(t.lookLine(l))")
        #expect(l.isBound("SJBase>>callLoop:") && l.isBound("SJSub>>leaf") && l.inside[pid.int ?? -1] == true,
                "the forked Process is not inside compiled code: \(t.lookLine(l))")
        _ = try s.request("method.remove", [("className", .string("SJSub")), ("selector", .string("leaf"))])
        // Counts at: 1 counts the inherited method's answers from here on.
        var ones = 0
        for _ in 0..<3000 {
            ones = Int(try s.eval("SJBase new counts at: 1")["value"]?.string ?? "") ?? 0
            if ones > 0 { break }
            usleep(10_000)
        }
        _ = try s.eval("SJBase new stop")
        let counts = try s.eval("SJBase new counts")["value"]?.string ?? ""
        print("jit-serve remove counts=\(counts)")
        #expect(ones > 0, "no call ran the inherited method: \(counts)")
        #expect(counts.hasSuffix(" 0)"), "a call answered neither: \(counts)")
        _ = try s.eval("Smalltalk garbageCollect")
        let after = t.look
        print("jit-serve remove collected \(t.lookLine(after))")
        #expect(after.unboundDeath > l.unboundDeath, "the removed method's code was not unbound: \(t.lookLine(after))")
    }

    /// A class is not reshaped while a Process runs a compiled method of it,
    /// nor removed while one runs a compiled class-side method of it: the
    /// refusal names the Process (the running-frame rule finds the frame of
    /// a worker stopped inside native code).
    @Test func aClassIsNotReshapedOrRemovedUnderItsCompiledLoop() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        let loop = "spinFor: n\n\t| s |\n\ts := 0.\n\t1 to: n do: [:i | s := s + (i \\\\ 7)].\n\t^ s"
        try s.defineClass("SJHold", [loop, "class " + loop])
        // Reshape: an instance-side compiled loop.
        try t.waitEngine("both spinFor: bound", drive: { _ = try s.eval("SJHold new spinFor: 200000. (Smalltalk at: #SJHold) spinFor: 200000") }) {
            $0.isBound("SJHold>>spinFor:") && $0.isBound("SJHold class>>spinFor:")
        }
        var before = t.look
        var pid = try s.fork("SJHold new spinFor: 2000000000")
        var l = try t.waitInside(pid, "the fork is inside SJHold>>spinFor:'s code", before: before)
        print("jit-serve reshape running \(t.lookLine(l))")
        #expect(l.isBound("SJHold>>spinFor:") && l.inside[pid.int ?? -1] == true, "the forked Process is not inside compiled code: \(t.lookLine(l))")
        var r = try s.send("class.define", [("name", .string("SJHold")), ("superclass", .string("Object")), ("instanceVariables", .string("extra"))])
        print("jit-serve reshape reply \(r)")
        #expect(r["ok"] == .bool(false) && r["error"]?.string?.contains("the Process \(pid.int ?? -1) runs SJHold>>spinFor:") == true, "\(r)")
        _ = try s.request("process.terminate", [("process", pid)])
        // Remove: a class-side compiled loop (no instance, nothing names the
        // class: the doit finds it by name).
        before = t.look
        pid = try s.fork("(Smalltalk at: #SJHold) spinFor: 2000000000")
        l = try t.waitInside(pid, "the fork is inside SJHold class>>spinFor:'s code", before: before)
        print("jit-serve remove-class running \(t.lookLine(l))")
        #expect(l.isBound("SJHold class>>spinFor:") && l.inside[pid.int ?? -1] == true, "the forked Process is not inside compiled code: \(t.lookLine(l))")
        r = try s.send("class.remove", [("className", .string("SJHold"))])
        print("jit-serve remove-class reply \(r)")
        #expect(r["ok"] == .bool(false) && r["error"]?.string?.contains("the Process \(pid.int ?? -1) runs SJHold class>>spinFor:") == true, "\(r)")
        _ = try s.request("process.terminate", [("process", pid)])
        for _ in 0..<3000 where (try s.request("process.list").array ?? []).contains(where: { $0["process"] == pid }) { usleep(10_000) }
        // With the Process gone, the same reshape goes through.
        r = try s.send("class.define", [("name", .string("SJHold")), ("superclass", .string("Object")), ("instanceVariables", .string("extra"))])
        #expect(r["ok"] == .bool(true), "\(r)")
    }

    /// A plain `evaluate` whose send enters a bound method.
    @Test func evaluateSendsIntoABoundMethod() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        try s.defineClass("SJEval", ["work: n\n\t| s |\n\ts := 0.\n\t1 to: n do: [:i | s := s + i].\n\t^ s"])
        try t.waitEngine("work: bound", drive: { _ = try s.eval("SJEval new work: 100000") }) { $0.isBound("SJEval>>work:") }
        let before = t.look
        #expect(try s.eval("SJEval new work: 10")["value"] == .string("55"))
        let after = t.look
        print("jit-serve evaluate \(t.lookLine(after))")
        #expect(after.jit.entered > before.jit.entered, "\(t.lookLine(after))")
    }

    /// `test.run` of some of the kernel's TestCases through the protocol:
    /// every test passes, with groups published and entries made meanwhile.
    @Test func kernelTestsRunThroughTheProtocolUnderTheJit() throws {
        let t = try jitServeTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        let before = t.look
        let filters = (jitEnv["KAJO_JIT_SERVE_TESTS"] ?? "IntegerTest* StringTest* OrderedCollectionTest* DictionaryTest* IntervalTest* SymbolTest*")
            .split(separator: " ").map(String.init)
        // The subsets are run again until compiled code ran them: in a
        // release build one round ends before the compile thread's first
        // group (a fixed amount of work is a clock at the build's speed).
        var total = 0, rounds = 0
        let after = try t.waitEngine("groups published and entered during test.run", drive: {
            rounds += 1
            for f in filters {
                let mark = s.eventMark
                let r = try s.request("test.run", [("filter", .string(f))], timeout: compilerTestsUnderThreadSanitizer ? 1800 : 600)
                #expect(r["failuresAndErrors"]?.int == 0, "\(f): \(r)")
                let finished = s.waitForEvent(since: mark, timeout: 60) { $0["kind"]?.string == "run.finished" }
                total += Int(finished?["total"]?.int ?? 0)
            }
        }) { $0.groupsPublished > before.groupsPublished && $0.jit.entered > before.jit.entered && rounds > 0 }
        print("jit-serve test.run rounds=\(rounds) tests=\(total) \(t.lookLine(after))")
        #expect(total > 20, "only \(total) tests ran")
        #expect(after.groupsPublished > before.groupsPublished && after.jit.entered > before.jit.entered, "\(t.lookLine(after))")
    }

    /// `Smalltalk snapshot: 'saved.img'` through `evaluate` while the compile
    /// thread works (held 20 ms in each batch, and asked for a method at every
    /// round of a forked Process): the save completes, groups are
    /// published after it, and the saved image resumes interpreted with
    /// its Process going on.
    @Test func aSaveWhileTheCompileThreadWorksLoadsAndResumesInterpreted() throws {
        // Where an image may be saved: the image gives a name, the target's
        // folder (a directory of this test) takes it.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-jit-save-\(getpid())").path
        try? FileManager.default.removeItem(atPath: dir)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let t = try jitServeTarget(settings: ["KAJO_JIT_HOLD_US": "20000", "KAJO_JIT_BATCH": "1"], saves: dir)
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        // Twenty methods with a loop each, called in turn by one Process
        // forever: requests keep coming and each batch is held 0.1 s.
        let methods = (1...20).map { "m\($0): n\n\t| s |\n\ts := 0.\n\t1 to: n do: [:i | s := s + i + \($0)].\n\t^ s" }
        try s.defineClass("SJSave", classVariables: "Rounds", methods + [
            "spin\n\tRounds := 0.\n\t[true] whileTrue: [\n\t\t1 to: 20 do: [:k | self perform: ('m', k printString, ':') asSymbol with: 3000].\n\t\tRounds := Rounds + 1]",
            "rounds\n\t^ Rounds", "class rounds\n\t^ self new rounds",
        ])
        _ = try s.fork("SJSave new spin")
        let l0 = try t.waitEngine("a first group published") { $0.groupsPublished > 0 && $0.bound.contains { $0.hasPrefix("SJSave>>m") } }
        let path = dir + "/saved.img"
        let saved = try s.request("evaluate", [("source", .string("Smalltalk snapshot: 'saved.img'"))], timeout: compilerTestsUnderThreadSanitizer ? 1800 : 300)
        let l1 = t.look
        print("jit-serve save answered=\(saved["value"] ?? .null) before=\(t.lookLine(l0)) at=\(t.lookLine(l1))")
        #expect(saved["value"] == .string("false"), "the saver's answer: \(saved)")
        // The compile thread goes on after the save.
        let l2 = try t.waitEngine("a group published after the save") { $0.groupsPublished > l1.groupsPublished }
        #expect(l2.groupsPublished > l1.groupsPublished, "\(t.lookLine(l2))")
        guard let bytes = FileManager.default.contents(atPath: path) else { Issue.record("no saved image at \(path)"); return }
        // The saved image in a VM of its own, interpreted: it loads (the
        // loader refuses a native marker) and its Process goes on.
        let vm = try ShellVM(image: [UInt8](bytes), callbacks: ShellCallbacks())
        defer { vm.close() }
        #expect(vm.resumedProcessCount > 0)
        vm.start()
        func rounds() -> Int64 {
            guard let p = vm.spawn("rounds", receiver: "SJSave") else { return -1 }
            vm.waitUntilTerminated(p)
            defer { vm.release(p) }
            if case .int(let n) = vm.result(of: p) { return n }
            return -1
        }
        let r0 = rounds()
        var r1 = r0
        for _ in 0..<3000 where r1 <= r0 {
            usleep(10_000)
            r1 = rounds()
        }
        print("jit-serve save resumed rounds=\(r0)->\(r1) engine=\(vm.engine)")
        #expect(r0 >= 0 && r1 > r0, "the resumed Process did not go on: \(r0) then \(r1)")
        #expect(vm.engine == "interpreter")
    }
}
