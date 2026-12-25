// Calling C, part 3 (docs/modules/ffi-leave-vm.md): the VM does not wait for
// a C call. While a Process is inside C its worker is away: stops,
// collections and host entries go on without it, and it comes back through
// a door that waits out a stop. The tests hold a call in C (`kt_hold`,
// `kt_hold_fill`) on a background worker and do the thing that used to
// wait for it. The broken variants are `ForeignTestSwitches`' `away...`
// switches: `awayStillCounted` is the starting commit's rule (every stop
// waits for the call), and each test that must show "it waits for ever on
// the start" runs under it with a bound and says which clause ran out.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// How long a test waits for something that must come (a stop to return,
/// a call to be held): long under the sanitizer, the lesson's 120 s
/// otherwise.
var awayBound: Double { compilerTestsUnderThreadSanitizer ? 600 : 120 }

/// How long a stop may take while a call is held for the test to call it
/// "at once": what a stop takes with nothing in C, many times over.
var awayPrompt: Double { compilerTestsUnderThreadSanitizer ? 60 : 10 }

/// Thin tests of 2026-12-21 (docs/modules/thin-tests-1221.md, item 2): the
/// tests' C file counts its holds (entered, left by a release, left by the
/// 600 s bound), the releases asked and the holds inside now. A wait that
/// never saw a call held prints them as they stood before the case's reset
/// and at the failure.
struct HoldCounts: CustomStringConvertible {
    let entered: UInt64, byRelease: UInt64, byBound: UInt64, asked: UInt64
    let inside: Int64, holding: Int32, fillFound: UInt32, fillFoundAfter: UInt32
    static var now: HoldCounts {
        HoldCounts(entered: kt_holds_entered(), byRelease: kt_holds_by_release(), byBound: kt_holds_by_bound(),
                   asked: kt_releases_asked(), inside: kt_holds_inside(), holding: kt_holding(),
                   fillFound: kt_hold_fill_found(), fillFoundAfter: kt_hold_fill_found_after())
    }
    var description: String {
        "entered=\(entered) leftByRelease=\(byRelease) leftByBound=\(byBound) releasesAsked=\(asked) inside=\(inside) holding=\(holding) fillFound=\(fillFound) fillFoundAfter=\(fillFoundAfter)"
    }
}

/// Where a case starts that holds a call: the hold counters and the
/// kt_hold_fill globals back to 0 (the case before set them too), and what
/// they were before, for the failure line.
func holdCaseStart() -> HoldCounts {
    let before = HoldCounts.now
    kt_hold_counts_reset()
    kt_hold_fill_reset()
    return before
}

/// By hand (`KAJO_HOLD_RELEASE_EARLY=1`): a thread releases every hold for
/// two seconds from the spawn, so the call is made and not held: the
/// failure holdCall's line must name (thin tests of 2026-12-21, item 2).
let holdReleaseEarly = ProcessInfo.processInfo.environment["KAJO_HOLD_RELEASE_EARLY"] == "1"

func releaseEarlyIfAsked() {
    guard holdReleaseEarly else { return }
    Thread {
        let t0 = Date()
        while Date().timeIntervalSince(t0) < 2 { kt_release(); usleep(20) }
    }.start()
}

/// Spawn `expr` on a background worker and wait until C holds its call
/// (`kt_holding`). This thread drives no turn: no turn is needed, and a
/// turn of the main worker is a stop's participant.
func holdCall(_ vm: ShellVM, _ expr: String, margin: String) throws -> ShellProcess {
    let before = holdCaseStart()
    let p = try #require(vm.spawn("evaluate:", receiver: "Compiler",
                                  arguments: [.string("[[\(expr)] value printString] on: Error do: [:e | 'error: ' , e messageText]")],
                                  main: false))
    releaseEarlyIfAsked()
    let t0 = Date()
    while kt_holding() == 0 && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
    printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
    // Where the Process stood when C never held the call (the follow-up:
    // check-4's swift-test-load had this case run out with no other word),
    // and the holds since the case's start: whether this case's call was
    // entered, and whether a release or the bound ended it.
    let why = kt_holding() == 1 ? "" : " (the Process: \(String(describing: vm.state(of: p))), answer \(String(describing: vm.result(of: p))), the call worker 1 is in \(vm.vm.awayCall(1) ?? "none"), worker 2 \(vm.vm.awayCall(2) ?? "none"); holds since the case's start: \(HoldCounts.now); before its reset: \(before))"
    try #require(kt_holding() == 1, "the call was not held within \(awayBound) s\(why)")
    return p
}

/// Run `body` on another thread; answer whether it returned within
/// `seconds`, and a wait for it after.
func onAnotherThread(_ body: @escaping @Sendable () -> Void) -> (within: (Double) -> Bool, after: (Double) -> Bool) {
    let done = DispatchSemaphore(value: 0)
    let t = Thread { body(); done.signal() }
    t.start()
    return ({ s in done.wait(timeout: .now() + s) == .success }, { s in done.wait(timeout: .now() + s) == .success })
}

/// `n` bytes, byte i (from 1) being (seed - 1 + i - 1) mod 256.
func awayPatterned(_ n: Int, _ seed: Int) -> String {
    "([:n | | b | b := ByteArray new: n. 1 to: n do: [:i | b at: i put: (\(seed) - 1 + i - 1) \\\\ 256]. b] value: \(n))"
}

/// The stops the brief names, each asked for while a call is held.
enum HeldStop: String, CaseIterable, Sendable {
    /// A host's inspection (`VM.inspect`).
    case inspect
    /// A full collection (`VM.collect`).
    case full
    /// A marking cycle: its initial mark (a host stop) and the marker's
    /// final mark.
    case finalMark
    /// An install of a method, by another Process.
    case install
    /// A class redefined with a new shape, by another Process.
    case redefine
}

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignAwayTests {
        /// The stop asked for while C holds the call, from the kind's side
        /// (the host's thread, or another Process); answers whether it ended.
        func ask(_ vm: ShellVM, _ kind: HeldStop, within seconds: Double, cyclesBefore c0: UInt64) -> (ended: Bool, wait: (Double) -> Bool, what: String) {
            switch kind {
            case .inspect:
                let w = onAnotherThread { vm.vm.inspect { _ in () } }
                return (w.within(seconds), w.after, "inspect")
            case .full:
                let w = onAnotherThread { vm.vm.collect() }
                return (w.within(seconds), w.after, "full")
            case .finalMark:
                let w = onAnotherThread {
                    vm.vm.startCycle()
                    // The marker's final mark ends the cycle: wait until a
                    // cycle more has completed (each read is a stop too).
                    let t0 = Date()
                    while vm.vm.cycleTotals.completed <= c0 && Date().timeIntervalSince(t0) < awayBound { usleep(1000) }
                }
                return (w.within(seconds), w.after, "cycle \(c0)")
            case .install, .redefine:
                // Spawned and waited for on another thread: under the
                // start's rule a host entry waits while the stop is asked
                // for, and the stop waits for the call.
                let expr = kind == .install
                    ? "FT class compile: 'awayInstalled ^ 41' classified: #x. FT awayInstalled + 1"
                    : """
                    Object subclass: #AwayShape instanceVariableNames: 'a b c' classVariableNames: '' package: 'AwayTests'.
                    FT box at: 3 put: AwayShape instVarNames size
                    """
                let w = onAnotherThread {
                    guard let p = vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false) else { return }
                    let t0 = Date()
                    while vm.state(of: p) != .terminated && Date().timeIntervalSince(t0) < awayBound { usleep(1000) }
                    vm.release(p)
                }
                return (w.within(seconds), w.after, kind.rawValue)
            }
        }

        /// A stop asked for while C holds a call returns at once, and the
        /// call's answer and buffer are right after; under the start's rule
        /// (`awayStillCounted`) the stop does not return while the call is
        /// held (the bound `awayPrompt` runs out) and returns once released.
        @Test(arguments: HeldStop.allCases, [false, true])
        func aStopDuringAHeldCallReturnsAtOnce(_ kind: HeldStop, startsRule: Bool) throws {
            let bodyClock = BodyClock("ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce.\(kind).\(startsRule)"); defer { bodyClock.end() }
            var sw = ForeignTestSwitches()
            sw.awayStillCounted = startsRule
            sw.awayKeepsEpoch = startsRule
            let vm = try foreignShell(sw, workers: 2)
            defer { _ = vm.close() }
            let n = 4_000
            _ = try fev(vm, "FT box at: 1 put: \(awayPatterned(n, 9)). FT box at: 3 put: nil. 0")
            if kind == .redefine {
                // Defined (with an instance) before the call is held; the
                // stop reshapes it. A class defined in an expression is no
                // global when that expression is compiled.
                _ = try fev(vm, "Object subclass: #AwayShape instanceVariableNames: 'a' classVariableNames: '' package: 'AwayTests'. 0")
                _ = try fev(vm, "Smalltalk at: #AwayShapeOne put: AwayShape new. 0")
            }
            // Read before the call is held: it is a stop, which under the
            // start's rule would wait for the call.
            let cycles0 = vm.vm.cycleTotals.completed
            let p = try holdCall(vm, "FT holdFill: (FT box at: 1) n: \(n) seed: 9 hold: 1. FT holdFound",
                                 margin: "foreign.away.held.\(kind.rawValue)")
            let t0 = Date()
            // A final mark ends a marking cycle, and the cycle is the
            // marker's CPU (a utility thread under load): its bound is the
            // long one, and what the case shows is that the cycle ends while
            // C still holds the call (the follow-up: 10.01 s of 10 in
            // check-2's swift-test-load).
            let bound = startsRule ? 1 : (kind == .finalMark ? awayBound : awayPrompt)
            let asked = ask(vm, kind, within: bound, cyclesBefore: cycles0)
            let tookS = Date().timeIntervalSince(t0)
            let heldAll = kt_holding() == 1
            kt_release()
            let endedAfter = asked.ended || asked.wait(awayBound)
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.after.\(kind.rawValue)") { vm.state(of: p) == .terminated })
            let answer = vm.result(of: p)
            vm.release(p)
            // kt_hold_fill counts the bytes that are what Kajo put (all).
            let want = "\(n)"
            print("foreign away stop=\(kind.rawValue) startsRule=\(startsRule) ended=\(asked.ended) inS=\(String(format: "%.3f", tookS)) heldThroughout=\(heldAll) endedAfter=\(endedAfter) answer=\(String(describing: answer))")
            if !startsRule { printMargin("foreign.away.stop.\(kind.rawValue)", .deadline, value: tookS, bound: bound) }
            if startsRule {
                // The clause that ran out: the stop's own return within 1 s.
                #expect(!asked.ended, "under the start's rule the stop returned while C held the call")
            } else {
                #expect(asked.ended && heldAll, "the stop (\(asked.what)) did not return within \(bound) s while C held the call (held throughout: \(heldAll))")
            }
            #expect(endedAfter)
            #expect(answer == .string(want), "\(String(describing: answer)) for \(want)")
            if kind == .redefine { #expect(try fev(vm, "FT box at: 3") == "3", "the redefinition did not take") }
        }

        /// Spawn `expr` (no printString: nothing allocated after the call
        /// but what the expression allocates) as an "any" Process.
        func spawnRaw(_ vm: ShellVM, _ expr: String) throws -> ShellProcess {
            try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false))
        }

        /// Wait (bounded, `awayBound`) until `cond`; answers whether it held.
        func until(_ margin: String, _ bound: Double = awayBound, _ cond: () -> Bool) -> Bool {
            let t0 = Date()
            while !cond() {
                if Date().timeIntervalSince(t0) > bound { return false }
                usleep(500)
            }
            printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: bound)
            return true
        }

        /// Come back during a stop: the host's stop releases C and holds
        /// the world while the worker comes back. It waits at the door:
        /// nothing after the call runs during the stop (the call's own
        /// count, made after the door, and its copy back into the heap),
        /// and the door counted a wait. The broken variant `awayNoDoor` lets
        /// the worker go on during the stop: the call is counted and its
        /// bytes copied back while the world is stopped (the check "nothing
        /// runs during a stop", the model's claim 9); its next send parks.
        @Test(arguments: [false, true])
        func aCallThatComesBackDuringAStopWaitsAtTheDoor(noDoor: Bool) throws {
            let reached = Atomic<Int>(0), wentAway = Atomic<Int>(0)
            var sw = ForeignTestSwitches()
            sw.awayNoDoor = noDoor
            sw.afterAway = { _ in wentAway.wrappingAdd(1, ordering: .relaxed) }
            sw.beforeDoor = { _ in reached.wrappingAdd(1, ordering: .relaxed) }
            // The broken variant runs with no stop verifier: the verifier's
            // "a worker came back from C while the stop's work ran" traps
            // (run by hand, `KAJO_AWAY_DOOR_VERIFY=1`, its message in the
            // module doc); this test's own check is what it fails here.
            let byHand = ProcessInfo.processInfo.environment["KAJO_AWAY_DOOR_VERIFY"] == "1"
            let vm = try foreignShell(sw, workers: 2, verify: noDoor && !byHand ? .off : nil)
            defer { _ = vm.close() }
            _ = try fev(vm, "FT box at: 1 put: \(awayPatterned(4000, 9)). 0")
            let p = try spawnRaw(vm, "FT holdFill: (FT box at: 1) n: 4000 seed: 9 hold: 1. FT count. 0")
            try #require(until("foreign.away.door.held") { kt_holding() == 1 })
            kt_count_reset()
            let waits0 = vm.vm.counters[.foreignDoorWaits]
            var countInStop: UInt64 = 99, cameBack = false
            vm.vm.withWorldStopped {
                let calls0 = vm.vm.counters[.foreignCalls]
                kt_release()
                cameBack = until("foreign.away.door.reached", awayPrompt) { reached.load(ordering: .relaxed) >= 1 }
                // Long enough for a worker that did not wait to count its
                // call and copy its bytes back.
                usleep(300_000)
                countInStop = vm.vm.counters[.foreignCalls] - calls0
            }
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.door.end") { vm.state(of: p) == .terminated })
            vm.release(p)
            let after = kt_count_now()  // FT count, the next call
            let waits = vm.vm.counters[.foreignDoorWaits] - waits0
            print("foreign away door noDoor=\(noDoor) cameBack=\(cameBack) countInStop=\(countInStop) after=\(after) doorWaits=\(waits)")
            #expect(cameBack && wentAway.load(ordering: .relaxed) >= 2)
            if noDoor {
                #expect(countInStop >= 1, "the broken variant did not run during the stop: \(countInStop)")
            } else {
                #expect(countInStop == 0 && after == 1 && waits >= 1, "\(countInStop) \(after) \(waits)")
            }
        }

        /// Collections go on: two Processes allocate 300 MB between them
        /// while one call is held; they end while it is held, through young
        /// collections and marking cycles. Under the start's rule
        /// (`awayStillCounted`, `awayKeepsEpoch`) they do not end in 20 s
        /// (a young collection's eden waits for the call's epoch word, a
        /// stop for the call).
        @Test(arguments: [false, true])
        func collectionsGoOnWhileACallIsHeld(startsRule: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.awayStillCounted = startsRule
            sw.awayKeepsEpoch = startsRule
            let vm = try foreignShell(sw, workers: 3)
            defer { _ = vm.close() }
            let y0 = vm.vm.youngTotals.collections
            let c0 = vm.vm.cycleTotals.completed
            kt_count_reset()
            // One Process forks the call, waits until C holds it, then forks
            // the allocators and counts in C when they end (`FT count`):
            // this thread enters the VM for nothing while C holds (under the
            // start's rule a host entry can wait for a collection or a stop
            // that waits for the call).
            let held = try spawnRaw(vm, """
            | s | s := Semaphore new.
            [FT hold] fork.
            [FT holding = 0] whileTrue: [ProcessorScheduler yield].
            1 to: 2 do: [:k | [1 to: 180000 do: [:i | Array new: 100]. s signal] fork].
            2 timesRepeat: [s wait]. FT count. 0
            """)
            try #require(until("foreign.away.churn.held") { kt_holding() == 1 })
            let bound: Double = startsRule ? 20 : awayBound
            let t0 = Date()
            var ended = false
            while Date().timeIntervalSince(t0) < bound {
                if kt_count_now() >= 1 { ended = true; break }
                usleep(2_000)
            }
            let s = Date().timeIntervalSince(t0)
            let heldThroughout = kt_holding() == 1
            kt_release()
            let young = vm.vm.youngTotals.collections - y0
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.churn.end") { vm.state(of: held) == .terminated })
            vm.release(held)
            let cycles = vm.vm.cycleTotals.completed - c0
            print("foreign away churn startsRule=\(startsRule) endedWhileHeld=\(ended) s=\(String(format: "%.2f", s)) heldThroughout=\(heldThroughout) young=\(young) cyclesInAll=\(cycles)")
            if startsRule {
                #expect(!ended, "under the start's rule the allocators ended while C held the call")
            } else {
                printMargin("foreign.away.churn", .deadline, value: s, bound: bound)
                #expect(ended && heldThroughout && young >= 10, "ended=\(ended) young=\(young)")
            }
        }

        /// Two Processes that meet in C: readers block in read(2) on a pipe,
        /// then a writer writes one byte for each. With one background
        /// worker its only worker is in C, so a spare runs the writer; with
        /// eight and a reader on every one, the same. Under the start's
        /// rule with no spares the writer never runs (the bounded wait for
        /// the readers' answers runs out) and the test writes from Swift to
        /// end them.
        @Test(arguments: [(1, 1), (8, 1), (8, 8)], [false, true])
        func twoProcessesMeetInC(_ shape: (workers: Int, readers: Int), startsRule: Bool) throws {
            // Decision 142: one case of this test hung once and its output did
            // not say where. A line before each entry into the VM, out of the
            // buffer at once, so the last one names the wait of a hang.
            func entering(_ what: String) {
                print("foreign away pipe workers=\(shape.workers) readers=\(shape.readers) startsRule=\(startsRule) entering: \(what)")
                fflush(nil)
            }
            var sw = ForeignTestSwitches()
            sw.awayStillCounted = startsRule
            sw.awayKeepsEpoch = startsRule
            entering("the shell")
            let vm = try foreignShell(sw, workers: shape.workers, spareWorkers: startsRule ? 0 : 8)
            defer {
                entering("the close")
                _ = vm.close()
            }
            entering("FT pipeOpen")
            _ = try fev(vm, "FT pipeOpen")
            defer { kt_pipe_close() }
            kt_count_reset()
            let n = shape.readers
            // One coordinator forks the readers, waits until each is in
            // read(2), writes a byte for each and counts in C when every
            // reader has its byte: this thread enters the VM for nothing
            // meanwhile (under the start's rule a host entry can wait for
            // what waits for a call).
            entering("the coordinator's spawn")
            let coordinator = try spawnRaw(vm, """
            | a s | a := Array new: \(n). FT box at: 1 put: a. s := Semaphore new.
            1 to: \(n) do: [:i | [a at: i put: FT pipeRead. s signal] fork].
            [FT pipeReaders < \(n) and: [a includes: nil]] whileTrue: [ProcessorScheduler yield].
            1 to: \(n) do: [:i | FT pipeWrite: i].
            \(n) timesRepeat: [s wait]. FT count. 0
            """)
            entering("the wait for the readers (no entry; the counts are C's)")
            // The readers in read(2), or already through (the writer can be
            // quick enough that no look sees them all inside).
            try #require(until("foreign.away.pipe.readers") { kt_pipe_readers() == Int32(n) || kt_count_now() >= 1 })
            let bound: Double = startsRule ? 3 : awayBound
            let t0 = Date()
            var met = false
            while Date().timeIntervalSince(t0) < bound {
                if kt_count_now() >= 1 { met = true; break }
                usleep(1_000)
            }
            let s = Date().timeIntervalSince(t0)
            if !met { for i in 0..<n { _ = kt_pipe_write(UInt8(100 + i)) } }
            entering("the drive to the coordinator's end")
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.pipe.end") { vm.state(of: coordinator) == .terminated })
            vm.release(coordinator)
            entering("FT box")
            let gotText = try fev(vm, "FT box at: 1")
            let got = gotText.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.sorted()
            let slots = vm.vm.runSlotsNow
            print("foreign away pipe workers=\(shape.workers) readers=\(n) startsRule=\(startsRule) met=\(met) s=\(String(format: "%.3f", s)) sparesStarted=\(vm.vm.counters[.sparesStarted]) watcherWakes=\(vm.vm.counters[.watcherWakes]) looks=\(vm.vm.counters[.watcherLooks]) got=\(got) slots=\(String(describing: slots))")
            if startsRule && n == shape.workers {
                // The clause that ran out: the readers' bytes within 3 s.
                #expect(!met, "under the start's rule with no spares the writer ran")
            } else {
                printMargin("foreign.away.pipe.\(shape.workers).\(n).\(startsRule)", .deadline, value: s, bound: bound)
                #expect(met)
                #expect(got == Array(1...n), "\(gotText)")
                if n == shape.workers && !startsRule { #expect(vm.vm.counters[.sparesStarted] >= 1) }
            }
        }

        /// Every worker in C and work ready: two readers hold both
        /// background workers in read(2); the coordinator and four Processes
        /// that loop run on spares meanwhile. When the readers' bytes come,
        /// more runners than asked for hold slots for a moment, and the
        /// extra ones leave at a poll (`overCapLeaves`): sampled after that,
        /// no more than two run Kajo code. Then the VM is idle and wakes
        /// nothing: no idle worker, spare or watcher wake-up in a second.
        @Test func everyWorkerInCThenTheAskedNumberRunAndAnIdleVMWakesNothing() throws {
            let bodyClock = BodyClock("ForeignAwayTests.everyWorkerInCThenTheAskedNumberRunAndAnIdleVMWakesNothing"); defer { bodyClock.end() }
            let vm = try foreignShell(workers: 2)
            defer { _ = vm.close() }
            _ = try fev(vm, "FT pipeOpen")
            defer { kt_pipe_close() }
            kt_count_reset()
            let p = try spawnRaw(vm, """
            | s d | s := Semaphore new. d := Semaphore new.
            1 to: 2 do: [:i | [FT pipeRead. s signal] fork].
            [FT pipeReaders < 2] whileTrue: [ProcessorScheduler yield].
            1 to: 4 do: [:i | [1 to: 20000000 do: [:j | ]. d signal] fork].
            FT sleepUs: 200000.
            FT pipeWrite: 1. FT pipeWrite: 2.
            2 timesRepeat: [s wait]. 4 timesRepeat: [d wait]. FT count. 0
            """)
            try #require(until("foreign.away.cap.readers") { kt_pipe_readers() == 2 })
            try #require(until("foreign.away.cap.returned") { kt_pipe_readers() == 0 })
            usleep(50_000)
            var settled = 0
            let t1 = Date()
            while Date().timeIntervalSince(t1) < 0.5 && kt_count_now() == 0 {
                if let r = vm.vm.runSlotsNow { settled = max(settled, r.holders - r.away) }
                usleep(1_000)
            }
            try #require(until("foreign.away.cap.end") { kt_count_now() >= 1 })
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.cap.drive") { vm.state(of: p) == .terminated })
            vm.release(p)
            usleep(500_000)
            let c0 = vm.vm.counters
            usleep(1_000_000)
            let c1 = vm.vm.counters
            let idle = c1[.idleWakeups] - c0[.idleWakeups], looks = c1[.watcherLooks] - c0[.watcherLooks]
            let wakes = c1[.watcherWakes] - c0[.watcherWakes]
            let slots = vm.vm.runSlotsNow
            print("foreign away cap sparesStarted=\(c1[.sparesStarted]) overCapLeaves=\(c1[.overCapLeaves]) settledMax=\(settled) maxRunningAtDequeue=\(slots?.maxRunning ?? -1) idleWakeupsInASecond=\(idle) watcherLooks=\(looks) watcherWakes=\(wakes) watcherQoS=\(slots?.watcherQoS ?? 0)")
            #expect(c1[.sparesStarted] >= 1)
            #expect(settled <= 2 && (slots?.maxRunning ?? 99) <= 2, "\(settled) \(String(describing: slots))")
            #expect(idle == 0 && looks == 0 && wakes == 0, "idle \(idle) looks \(looks) wakes \(wakes)")
        }
    }
}
