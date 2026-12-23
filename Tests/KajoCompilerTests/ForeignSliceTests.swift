// Calling C, part 4e (docs/modules/ffi-call-slices.md): a Process that loops
// over short C calls gives way. On the start a background worker in such a
// loop kept its worker until its budget check, every `pollEvery` (1024)
// polls, while other ready work waited: each call is in C at nearly every
// look of the watcher, but no one call lasts two looks. Since this part the
// watcher gives waited work a runner after a slice's worth of looks that
// each found every runner holding a slot away in C (W). Each test asserts a
// count against a count: the calls the looper made between two consecutive
// wake-ups of the waiting Process, against half of `pollEvery`. The broken
// variant `watcherIgnoresWaitedWork` is the start's watcher.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
import KajoAOT
@testable import KajoDev
@testable import KajoCompiler
@testable import KajoVM

/// The looper's calls between consecutive wake-ups of the waiting Process
/// (`log`: the looper's count read at each wake-up, the first entry its
/// count at the start).
private func steps(_ log: [Int]) -> [Int] { zip(log.dropFirst(), log).map { $0 - $1 } }

/// The largest of them.
private func largestStep(_ log: [Int]) -> Int { steps(log).max() ?? Int.max }

/// `vm.result(of:)`, a String of integers each followed by a blank (what
/// the Processes below answer: `log inject: '' into: [...]`), as Ints.
private func intArray(_ v: ShellValue?) -> [Int]? {
    guard case .string(let s)? = v else { return nil }
    let parts = s.split(separator: " ").map { Int($0) }
    return parts.contains(nil) ? nil : parts.map { $0! }
}

/// A looper: calls of 100 µs, each counted in slot `k` of the Array in
/// `FT box at: 2`, until slot 1 of the Array in `FT box at: 1` is set. Its
/// loop polls once a call, as the rule's row does (the binding's send; the
/// rest are sends the interpreter answers inline), so a budget check comes
/// every `pollEvery` calls.
private func looperSource(_ k: Int) -> String {
    "| stop cnt | stop := FT box at: 1. cnt := FT box at: 2. [(stop at: 1) isNil] whileTrue: [FT sleepUs: 100. cnt at: \(k) put: (cnt at: \(k)) + 1]. 0"
}

/// Smalltalk that answers `log` (an OrderedCollection of SmallIntegers) as
/// such a String.
private let logText = "(log inject: '' into: [:a :x | a , x printString , ' '])"

/// Wait for `p` to end; gives up on a ceiling (a Process that never ends:
/// the looper's count moves meanwhile, so no quiet bound applies) and says
/// so. The margin is printed.
private func waitEnded(_ vm: ShellVM, _ p: ShellProcess, margin: String) -> Bool {
    let t0 = Date()
    while vm.state(of: p) != .terminated && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
    printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
    if vm.state(of: p) != .terminated { print("foreign slice \(margin): the Process did not end in \(awayBound) s: \(vm.state(of: p))") }
    return vm.state(of: p) == .terminated
}

/// One round of the forcing tests: what it read.
private struct SliceRound {
    var ended = false, log: [Int] = [], step = 0, wrong = 0, pollEvery = 0
    /// The steps of at least `bound` calls (the wake-ups that waited about
    /// as long as a budget check comes).
    func slow(_ bound: Int) -> Int { steps(log).filter { $0 >= bound }.count }
    var acts: UInt64 = 0, spares: UInt64 = 0, waited: UInt64 = 0, lowered: UInt64 = 0, entered: UInt64 = 0
    var line: String {
        "ended=\(ended) wrong=\(wrong) log=\(log) largestStep=\(step) pollEvery=\(pollEvery) spares=\(spares) waited=\(waited) acts=\(acts) lowered=\(lowered) entered=\(entered)"
    }
}

/// One background worker; one looper and a Process waiting on Delays, or
/// two loopers and a Process making helper rounds (a turner turns the main
/// worker); the counts it read.
private func sliceRound(hot: Bool, broken: Bool, helper: Bool) throws -> SliceRound {
    var sw = ForeignTestSwitches()
    sw.watcherIgnoresWaitedWork = broken
    let vm = try mainShell(hot: hot, workers: 1, switches: sw)
    let turner = helper ? MainTurner(vm) : nil
    defer { turner?.stop(within: awayBound); _ = vm.close() }
    var r = SliceRound()
    r.pollEvery = Int(vm.vm.config.pollEvery)
    let tag = "\(helper ? "helper" : "delay").\(hot).\(broken)"
    _ = evalWaiting(vm, "FT box at: 1 put: (Array new: 1). FT box at: 2 put: (Array new: 2 withAll: 0). 0", main: false, margin: "foreign.slice.\(tag).setup")
    if hot {
        // Under the hot JIT the rows are read with compiled code in them:
        // short evaluations that send a kernel method again and again until
        // the compile thread has lowered and the VM has entered compiled code
        // (a looper alone may enter none: its loop is one activation and its
        // one send is a binding). Bounded; the counters are printed.
        let t0 = Date()
        while Date().timeIntervalSince(t0) < awayBound {
            if let w = vm.jitWindow(), w.lowered > 0 && w.entered > 0 { break }
            _ = evalWaiting(vm, "1 to: 2000 do: [:i | i printString]. 0", main: false, margin: "foreign.slice.\(tag).warm")
        }
        printLargestMargin("foreign.slice.\(tag).compiled", .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
    }
    let loopers = try (helper ? [1, 2] : [1]).map { k in try spawnExpr(vm, looperSource(k), main: false) }
    let waiter = try spawnExpr(vm, helper ? """
        | log wrong cnt | cnt := FT box at: 2. log := OrderedCollection new. wrong := 0. log add: (cnt at: 1) + (cnt at: 2).
        24 timesRepeat: [
            (ProcessorScheduler onMainDo: [ProcessorScheduler workerId]) = 0 ifFalse: [wrong := wrong + 1].
            log add: (cnt at: 1) + (cnt at: 2)].
        (FT box at: 1) at: 1 put: true. log add: wrong. \(logText)
        """ : """
        | log cnt | cnt := FT box at: 2. log := OrderedCollection new. log add: (cnt at: 1).
        12 timesRepeat: [(Delay forMilliseconds: 10) wait. log add: (cnt at: 1)].
        (FT box at: 1) at: 1 put: true. \(logText)
        """, main: false)
    r.ended = waitEnded(vm, waiter, margin: "foreign.slice.\(tag)")
    r.log = intArray(vm.result(of: waiter)) ?? []
    if helper { r.wrong = r.log.popLast() ?? -1 }
    for l in loopers { _ = waitEnded(vm, l, margin: "foreign.slice.\(tag).looper"); vm.release(l) }
    let window = vm.jitWindow()
    vm.release(waiter)
    r.step = largestStep(r.log)
    let c = Dictionary(vm.counters.map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a })
    r.acts = c["watcherActs"] ?? 0
    r.spares = c["sparesStarted"] ?? 0
    r.waited = c["watcherWaited"] ?? 0
    r.lowered = window?.lowered ?? 0
    r.entered = window?.entered ?? 0
    return r
}

@Suite struct ForeignSliceTests {
    /// The forcing test: one background worker; a Process loops over
    /// calls of 100 µs, counting them; a second Process waits on twelve
    /// Delays of 10 ms and reads the count at each wake-up. At most a
    /// quarter of the wake-ups come after half of `pollEvery` calls or more;
    /// on the start every one waited for the looper's budget checks, 1024
    /// calls (the loop polls once a call). (The first form held the largest
    /// step under the bound: under the loaded sanitizer one wake-up of
    /// twelve can wait for a slow look, runs/tsan-new-2.txt.) Interpreted
    /// and under the hot JIT.
    @Test(arguments: [false, true])
    func aLoopOfShortCallsGivesWayToADelay(hot: Bool) throws {
        let r = try sliceRound(hot: hot, broken: false, helper: false)
        print("foreign slice delay hot=\(hot) \(r.line)")
        #expect(r.ended && r.log.count == 13, "\(r.log)")
        if hot { #expect(r.lowered > 0 && r.entered > 0, "no compiled code: \(r.line)") }
        let slow = r.slow(r.pollEvery / 2), allowed = (r.log.count - 1) / 4
        printMargin("foreign.slice.delay.slow.\(hot)", .ceiling, value: Double(slow), bound: Double(allowed), unit: "wake-ups")
        #expect(slow <= allowed, "\(slow) wake-ups of \(r.log.count - 1) came after \(r.pollEvery / 2) calls or more: \(r.log)")
    }

    /// Two loopers on one background worker and a Process that makes
    /// rounds of `ProcessorScheduler onMainDo:` (a turner turns the main
    /// worker): at most a quarter of the rounds come after `pollEvery` of
    /// the loopers' calls or more. On the start every round waited for both
    /// loopers' budget checks: 2048 calls. (Under the loaded sanitizer and
    /// the hot JIT two rounds of 24 took 1540 and 1047, runs/tsan-new-2.txt.)
    @Test(arguments: [false, true])
    func twoLoopersGiveWayToTheHelper(hot: Bool) throws {
        let r = try sliceRound(hot: hot, broken: false, helper: true)
        print("foreign slice helper hot=\(hot) \(r.line)")
        #expect(r.ended && r.log.count == 25 && r.wrong == 0, "\(r.log) wrong \(r.wrong)")
        if hot { #expect(r.lowered > 0 && r.entered > 0, "no compiled code: \(r.line)") }
        let slow = r.slow(r.pollEvery), allowed = (r.log.count - 1) / 4
        printMargin("foreign.slice.helper.slow.\(hot)", .ceiling, value: Double(slow), bound: Double(allowed), unit: "rounds")
        #expect(slow <= allowed, "\(slow) rounds of \(r.log.count - 1) came after \(r.pollEvery) calls or more: \(r.log)")
    }

    /// The broken variant (`watcherIgnoresWaitedWork`, the start's watcher)
    /// of both, by hand (`KAJO_SLICE_BROKEN=1`): every wake-up waits for a
    /// budget check, at least `pollEvery` calls (one looper) or twice that
    /// (two). A round in which the watcher still acted is void: a call it
    /// saw at two looks (one that lasted half a millisecond: the start's own
    /// rule) gives a spare that then takes every later wake-up. Up to eight
    /// rounds; one that is not void must show the fault. By hand, not in a
    /// gate: beside load calls of 100 µs last half a millisecond often
    /// enough that the start's own rule acted in every round, under the
    /// sanitizer (`~/kajo-scratch/ffi/part4e/build/runs/tsan-new-1.txt`,
    /// four of four) and in the core tier's plain gate beside twelve loops
    /// (`~/kajo-scratch/ffi/part4e/build/check/bundles/
    /// swift-test-load.compiler.txt`, eight of eight); quiet, 0 or 1 of
    /// eight were void.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SLICE_BROKEN"] != nil), arguments: [false, true], [false, true])
    func theStartsWatcherMakesTheWorkWaitForABudgetCheck(helper: Bool, hot: Bool) throws {
        var void = 0
        for round in 1...8 {
            let r = try sliceRound(hot: hot, broken: true, helper: helper)
            print("foreign slice broken helper=\(helper) hot=\(hot) round=\(round) \(r.line)")
            #expect(r.ended && r.log.count == (helper ? 25 : 13) && r.wrong == 0, "\(r.log) wrong \(r.wrong)")
            if r.acts > 0 { void += 1; continue }
            let fast = steps(r.log).filter { $0 < r.pollEvery * (helper ? 2 : 1) }.count
            #expect(fast == 0, "the broken variant gave way \(fast) times: \(r.log)")
            break
        }
        print("foreign slice broken helper=\(helper) hot=\(hot) void=\(void) of 8")
        #expect(void < 8, "every round of the broken variant was void (the watcher acted for a call seen twice)")
    }

    /// Eight background workers, eight loopers and a waiting Process: the
    /// loopers' counts add up to the calls the VM counted; a full
    /// collection (a stop) and young collections (an allocating Process)
    /// complete beside them; one looper is terminated and ends; a save is
    /// made and kept. Nothing is asserted on time.
    @Test func eightLoopersBesideStopsCollectionsATerminateAndASave() throws {
        let vm = try mainShell(workers: 8, keep: 1)
        let turner = MainTurner(vm)
        defer { turner.stop(within: awayBound); _ = vm.close() }
        let before = Dictionary(vm.counters.map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a })["foreignCalls"] ?? 0
        _ = evalWaiting(vm, "FT box at: 1 put: false. FT box at: 2 put: (Array new: 8 withAll: 0). FT box at: 3 put: 0. 0", main: false, margin: "foreign.slice.eight.setup")
        var loopers: [ShellProcess] = []
        for k in 1...8 {
            loopers.append(try spawnExpr(vm, "| c | c := FT box at: 2. [(FT box at: 1) == true] whileFalse: [FT sleepUs: 100. c at: \(k) put: (c at: \(k)) + 1]. 0", main: false))
        }
        let other = try spawnExpr(vm, """
            | junk n | n := 0.
            6 timesRepeat: [(Delay forMilliseconds: 10) wait. Smalltalk garbageCollect.
                1 to: 2000 do: [:i | junk := Array new: 40 withAll: i]. n := n + 1].
            FT box at: 3 put: n. n
            """, main: false)
        let saver = try spawnExpr(vm, "[(Smalltalk snapshot: nil) printString] on: Error do: [:e | 'error: ' , e messageText]", main: false)
        let otherEnded = waitEnded(vm, other, margin: "foreign.slice.eight.other")
        let saved = waitEnded(vm, saver, margin: "foreign.slice.eight.save")
        let saveAnswer = vm.result(of: saver)
        vm.terminate(loopers[0])
        let killed = waitEnded(vm, loopers[0], margin: "foreign.slice.eight.terminate")
        _ = evalWaiting(vm, "FT box at: 1 put: true. 0", main: false, margin: "foreign.slice.eight.stop")
        var allEnded = true
        for l in loopers.dropFirst() { allEnded = waitEnded(vm, l, margin: "foreign.slice.eight.looper") && allEnded }
        let sumText = evalWaiting(vm, "(FT box at: 2) inject: 0 into: [:a :b | a + b]", main: false, margin: "foreign.slice.eight.sum") ?? "-"
        let after = Dictionary(vm.counters.map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a })
        // The evaluations above make no call; the loopers' calls are the
        // VM's calls since `before` (each counted after it returned: a
        // terminated looper's last call is counted by the VM and, ended
        // before its store, not by the looper).
        let calls = Int((after["foreignCalls"] ?? 0) - before)
        let sum = Int(sumText) ?? -1
        let images = vm.takeSavedImages().count
        for p in loopers + [other, saver] { vm.release(p) }
        print("foreign slice eight otherEnded=\(otherEnded) saved=\(saved) saveAnswer=\(String(describing: saveAnswer)) images=\(images) killed=\(killed) allEnded=\(allEnded) sum=\(sum) calls=\(calls) "
              + "spares=\(after["sparesStarted"] ?? 0) waited=\(after["watcherWaited"] ?? 0) stops=\(after["stops"] ?? 0)")
        #expect(otherEnded && saved && killed && allEnded)
        #expect(images == 1, "\(String(describing: saveAnswer))")
        #expect(sum > 0 && calls - sum >= 0 && calls - sum <= 1, "the loopers counted \(sum), the VM \(calls)")
    }
}
