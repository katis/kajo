// Calling C, part 4d, step 1 (docs/modules/ffi-main-thread.md): the main
// worker in C. A Process on the main worker (main-affine) that sends a
// binding is called on the thread that turns the main worker; until this
// part nothing tested it. The main worker's turns run on a thread of the
// test's own (`MainTurner`) where the call may hold that thread in C, so
// that this test's thread stays free to ask for stops, saves and closes;
// no test here drives a turn on its own thread while a turner runs.
//
// Nested in `ForeignCSuites`: the tests use the tests' C library's globals
// (its hold, its count, its thread checks).

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
import KajoAOT
@testable import KajoDev
@testable import KajoCompiler
@testable import KajoVM

/// A thread that turns the main worker as a host's main thread does: a
/// turn, and a short sleep after a turn that ran nothing, until `stop`.
final class MainTurner: @unchecked Sendable {
    let vm: ShellVM
    private let stopping = Atomic<Bool>(false)
    private let idWord = Atomic<UInt64>(0)
    let turns = Atomic<Int>(0)
    private let done = DispatchSemaphore(value: 0)

    init(_ vm: ShellVM, budgetNs: UInt64 = 2_000_000) {
        self.vm = vm
        let t = Thread { [self] in
            idWord.store(myThread(), ordering: .sequentiallyConsistent)
            while !stopping.load(ordering: .sequentiallyConsistent) {
                let r = vm.runTurn(budgetNs: budgetNs)
                turns.wrappingAdd(1, ordering: .relaxed)
                if r.slices == 0 { usleep(200) }
            }
            done.signal()
        }
        t.name = "kajo-test-main-turner"
        t.start()
        while idWord.load(ordering: .sequentiallyConsistent) == 0 { usleep(100) }
    }

    /// The turning thread's id (`pthread_threadid_np`).
    var id: UInt64 { idWord.load(ordering: .sequentiallyConsistent) }

    /// Ask the thread to stop after the turn it is in (no wait).
    func requestStop() { stopping.store(true, ordering: .sequentiallyConsistent) }

    /// Stop turning; answers whether the thread left within `bound` seconds
    /// (a thread held in C does not).
    @discardableResult
    func stop(within bound: Double) -> Bool {
        stopping.store(true, ordering: .sequentiallyConsistent)
        return done.wait(timeout: .now() + bound) == .success
    }
}

/// A shell over the foreign image for the main worker's tests:
/// interpreted or under the hot JIT, either young mode, any verify level.
func mainShell(hot: Bool = false, workers: Int = 2, young: String = "offload", verify: VerificationLevel? = nil,
               keep: Int? = nil, switches: ForeignTestSwitches = ForeignTestSwitches(), standsIn: Bool = true) throws -> ShellVM {
    var o = Headless.Options()
    o.heapMiB = 256
    o.workers = workers
    o.young = young
    o.keepSavedImages = keep
    if let verify { o.verify = verify }
    // The turner (a thread of the test's own) stands in for the main thread
    // (starting position 5) unless `standsIn` is false.
    o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: switches,
                              mainThreadStandsIn: standsIn)
    if hot {
        switch JitSetups.make(mode: "hot", image: foreignImage, environment: jitServeSettings, library: checkoutLowerLibrary) {
        case .success(let setup): setup.apply(to: &o)
        case .failure(let f): throw ShellError.options("the hot JIT's set-up: \(f.word)")
        }
    }
    let vm = try ShellVM(image: foreignImage, options: o, callbacks: TestShell().callbacks)
    vm.start()
    return vm
}

/// `expr`'s printString (or "error: ..."), evaluated by a Process spawned
/// `main` or not, waited for with no turn on this thread (a turner, or the
/// background workers, run it). nil when it did not end within `bound`.
func evalWaiting(_ vm: ShellVM, _ expr: String, main: Bool, bound: Double = awayBound, margin: String) -> String? {
    let src = "[[\(expr)] value printString] on: Error do: [:e | 'error: ' , e messageText]"
    guard let p = vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(src)], main: main) else { return nil }
    defer { vm.release(p) }
    let t0 = Date()
    while vm.state(of: p) != .terminated && Date().timeIntervalSince(t0) < bound { usleep(500) }
    printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: bound)
    guard vm.state(of: p) == .terminated, case .string(let s)? = vm.result(of: p) else { return nil }
    return s
}

/// Spawn `expr` (no printString) main-affine or not.
func spawnExpr(_ vm: ShellVM, _ expr: String, main: Bool) throws -> ShellProcess {
    try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: main))
}

/// Wait (bounded) for C to hold a call; answers whether it did.
func heldInC(_ margin: String) -> Bool {
    let t0 = Date()
    while kt_holding() == 0 && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
    printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
    return kt_holding() == 1
}

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignMainWorkerTests {
        /// A main-affine Process that sends a plain binding: the call is
        /// made on the thread that turns the main worker, on the binding's
        /// first call (the method's body: primitives 174 and 176) and on its
        /// second (primitive 173); an "any" Process's call is made on
        /// another thread.
        @Test(arguments: [false, true])
        func aMainAffineProcessCallsOnTheTurningThread(hot: Bool) throws {
            let vm = try mainShell(hot: hot)
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            let onMain = evalWaiting(vm, "{FT threadId. FT threadId. FT threadId}", main: true, margin: "foreign.main.thread.main")
            let onAny = evalWaiting(vm, "FT threadId", main: false, margin: "foreign.main.thread.any")
            let want = "#(\(turner.id) \(turner.id) \(turner.id))"
            print("foreign main-worker thread hot=\(hot) turner=\(turner.id) main=\(onMain ?? "-") any=\(onAny ?? "-")")
            #expect(onMain == want, "\(onMain ?? "none") for \(want)")
            #expect(onAny != nil && onAny != "\(turner.id)", "an any Process's call ran on the turning thread")
        }

        /// A stop asked for while the main worker's call is held returns at
        /// once, at verify level `all` (the stop verifier runs at it).
        @Test(arguments: [false, true])
        func aStopWhileTheMainWorkersCallIsHeldReturnsAtOnce(hot: Bool) throws {
            let vm = try mainShell(hot: hot, verify: .all)
            let turner = MainTurner(vm)
            _ = holdCaseStart()
            let p = try spawnExpr(vm, "FT hold. 0", main: true)
            try #require(heldInC("foreign.main.stop.held"))
            let before = vm.vm.stops.count
            let w = onAnotherThread { vm.vm.inspect { _ in () } }
            let t0 = Date()
            let within = w.within(awayPrompt)
            let took = Date().timeIntervalSince(t0)
            let heldThroughout = kt_holding() == 1
            kt_release()
            let after = within || w.after(awayBound)
            let t1 = Date()
            while vm.state(of: p) != .terminated && Date().timeIntervalSince(t1) < awayBound { usleep(500) }
            let ended = vm.state(of: p) == .terminated
            vm.release(p)
            let stops = vm.vm.stops.count - before
            print("foreign main-worker stop hot=\(hot) within=\(within) inS=\(String(format: "%.3f", took)) heldThroughout=\(heldThroughout) after=\(after) ended=\(ended) stops=\(stops) verifies=\(vm.image.om.counters.verifierRuns)")
            if within { printMargin("foreign.main.stop", .deadline, value: took, bound: awayPrompt) }
            turner.stop(within: awayBound)
            _ = vm.close()
            #expect(within && heldThroughout, "the stop did not return within \(awayPrompt) s while the main worker's call was held")
            #expect(after && ended)
        }

        /// Young collections complete while the main worker's call is held,
        /// in both young modes, at verify level `all`: an "any" Process
        /// allocates through many collections of its nursery and ends while
        /// C still holds the main worker's call.
        @Test(arguments: ["stw", "offload"], [false, true])
        func youngCollectionsCompleteWhileTheMainWorkersCallIsHeld(young: String, hot: Bool) throws {
            let vm = try mainShell(hot: hot, young: young, verify: .all)
            let turner = MainTurner(vm)
            _ = holdCaseStart()
            let p = try spawnExpr(vm, "| x | x := Array new: 8. x at: 1 put: 40. x at: 8 put: 2. FT hold. (x at: 1) + (x at: 8)", main: true)
            try #require(heldInC("foreign.main.young.held.\(young)"))
            let y0 = vm.vm.youngTotals.collections, s0 = vm.vm.nurseryCounters.scavenges
            let alloc = evalWaiting(vm, "1 to: 200000 do: [:i | Array new: 100]. #done", main: false, margin: "foreign.main.young.alloc.\(young)")
            let heldThroughout = kt_holding() == 1
            let y = vm.vm.youngTotals.collections - y0, s = vm.vm.nurseryCounters.scavenges - s0
            kt_release()
            let t1 = Date()
            while vm.state(of: p) != .terminated && Date().timeIntervalSince(t1) < awayBound { usleep(500) }
            let answer = vm.result(of: p)
            vm.release(p)
            print("foreign main-worker young=\(young) hot=\(hot) alloc=\(alloc ?? "-") heldThroughout=\(heldThroughout) youngCollections=\(y) scavenges=\(s) answer=\(String(describing: answer))")
            turner.stop(within: awayBound)
            _ = vm.close()
            #expect(alloc == "#done" && heldThroughout, "the allocating Process did not end while the main worker's call was held")
            #expect(y + s > 0, "no young collection ran")
            #expect(answer == .int(42), "\(String(describing: answer))")
        }

        /// A save asked for while a main-affine Process is in C waits for
        /// the call; then `terminate` of a main-affine Process in C answers
        /// false and names the function, and the Process runs its ensure
        /// block when C returns. (A save is refused while a terminate is
        /// pending, by its rule: the two are asked one after the other.)
        @Test func aSaveWaitsAndTerminateNamesTheFunction() throws {
            let vm = try mainShell(workers: 3, keep: 1)
            let turner = MainTurner(vm)
            _ = holdCaseStart()
            _ = evalWaiting(vm, "FT box at: 2 put: nil. FT box at: 3 put: nil. 0", main: false, margin: "foreign.main.save.setup")
            let q = try spawnExpr(vm, "FT hold. 0", main: true)
            try #require(heldInC("foreign.main.save.held"))
            let saver = try spawnExpr(vm, "[(Smalltalk snapshot: nil) printString] on: Error do: [:e | 'error: ' , e messageText]", main: false)
            let t0 = Date()
            var savedWhileHeld = false
            while Date().timeIntervalSince(t0) < 2 {
                if vm.state(of: saver) == .terminated { savedWhileHeld = true; break }
                usleep(2000)
            }
            let heldThroughSave = kt_holding() == 1
            kt_release()
            var t1 = Date()
            while (vm.state(of: q) != .terminated || vm.state(of: saver) != .terminated) && Date().timeIntervalSince(t1) < awayBound { usleep(500) }
            let saveAnswer = vm.result(of: saver)
            vm.release(q)
            vm.release(saver)
            let saved = vm.takeSavedImages().count
            _ = holdCaseStart()
            let p = try spawnExpr(vm, "FT box at: 1 put: ProcessorScheduler activeProcess. [FT hold] ensure: [FT box at: 2 put: #exitRan]. FT box at: 3 put: #after. 0", main: true)
            try #require(heldInC("foreign.main.terminate.held"))
            let answers = evalWaiting(vm, "| p | p := FT box at: 1. {p terminate. Foreign primCallOf: p}", main: false, margin: "foreign.main.terminate")
            let heldThroughTerminate = kt_holding() == 1
            kt_release()
            t1 = Date()
            while vm.state(of: p) != .terminated && Date().timeIntervalSince(t1) < awayBound { usleep(500) }
            let ended = vm.state(of: p) == .terminated
            vm.release(p)
            let exit = evalWaiting(vm, "FT box at: 2", main: false, margin: "foreign.main.terminate.exit")
            let after = evalWaiting(vm, "FT box at: 3", main: false, margin: "foreign.main.terminate.after")
            print("foreign main-worker save-terminate savedWhileHeld=\(savedWhileHeld) heldThroughSave=\(heldThroughSave) saved=\(saved) saveAnswer=\(String(describing: saveAnswer)) answers=\(answers ?? "-") heldThroughTerminate=\(heldThroughTerminate) ended=\(ended) exit=\(exit ?? "-") after=\(after ?? "-")")
            turner.stop(within: awayBound)
            _ = vm.close()
            #expect(!savedWhileHeld && heldThroughSave, "the save did not wait for the main worker's call")
            #expect(saved == 1, "\(String(describing: saveAnswer))")
            #expect(answers == "#(false 'kt_hold')" && heldThroughTerminate, "\(answers ?? "none")")
            #expect(ended && exit == "#exitRan" && after == "nil")
        }

        /// `ShellVM.close()` called from another thread while the main
        /// worker is in C gives up by name after its bound: the VM is not
        /// freed (the turning thread comes back into it), the call is named.
        /// The broken variant (`shutdownIgnoresMain`, the start's shutdown)
        /// frees the VM under the turning thread: signal 11, by hand only
        /// (`KAJO_MAIN_CLOSE_BROKEN=1`).
        @Test func aCloseWhileTheMainWorkerIsInCGivesUpByName() throws {
            var sw = ForeignTestSwitches()
            sw.shutdownIgnoresMain = ProcessInfo.processInfo.environment["KAJO_MAIN_CLOSE_BROKEN"] == "1"
            let vm = try mainShell(switches: sw)
            vm.closeQuietSeconds = 1
            vm.expectsLiveAtClose = true
            let turner = MainTurner(vm)
            _ = holdCaseStart()
            let p = try spawnExpr(vm, "FT hold. 0", main: true)
            try #require(heldInC("foreign.main.close.held"))
            vm.release(p)
            final class Box: @unchecked Sendable { var report: ShellCloseReport? }
            let box = Box()
            let w = onAnotherThread { box.report = vm.close() }
            let within = w.within(awayPrompt)
            let heldThroughout = kt_holding() == 1
            // The turner leaves after the turn C held (no turn after a close:
            // `runTurn` refuses it, a trap), then C returns.
            turner.requestStop()
            kt_release()
            let after = within || w.after(awayBound)
            let turnerLeft = turner.stop(within: awayBound)
            let r = box.report
            print("foreign main-worker close within=\(within) heldThroughout=\(heldThroughout) after=\(after) turnerLeft=\(turnerLeft) destroyed=\(String(describing: r?.destroyed)) calls=\(r?.callsLeftInC ?? [])")
            #expect(within && heldThroughout, "the close did not return within \(awayPrompt) s while the main worker was in C")
            #expect(r?.destroyed == false && r?.callsLeftInC == ["kt_hold"], "\(String(describing: r))")
            #expect(after && turnerLeft)
        }

        /// Calling C, part 4e, step 0e: `ShellVM.close()` from another thread
        /// while the main worker is inside a turn and not in C (held in a
        /// view call that does not return: a blocking region, inside the VM)
        /// gives up after its bound and names the turn; the VM is not freed.
        /// The broken variant (`mainTurnUnbounded`, part 4d's shutdown) waits
        /// for as long as the turn lasts: the close does not return while the
        /// view call holds it. The view call is let go after the close's
        /// return or after the watchdog, whichever comes first.
        @Test(arguments: [false, true])
        func aCloseWhileTheMainWorkerIsHeldInATurnGivesUpByName(broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.mainTurnUnbounded = broken
            final class Hold: @unchecked Sendable {
                let entered = Atomic<Bool>(false)
                let gate = DispatchSemaphore(value: 0)
            }
            let hold = Hold()
            var callbacks = TestShell().callbacks
            callbacks.views = { _ in
                hold.entered.store(true, ordering: .sequentiallyConsistent)
                hold.gate.wait()
                return .int(1)
            }
            var o = Headless.Options()
            o.heapMiB = 256
            o.workers = 2
            o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: sw,
                                      mainThreadStandsIn: true)
            let vm = try ShellVM(image: foreignImage, options: o, callbacks: callbacks)
            vm.start()
            vm.closeQuietSeconds = 1
            vm.expectsLiveAtClose = true
            let turner = MainTurner(vm)
            let p = try spawnExpr(vm, "View primCall: #get handle: 1 with: #(1). 0", main: true)
            let t0 = Date()
            while !hold.entered.load(ordering: .sequentiallyConsistent) && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
            printLargestMargin("foreign.main.turnClose.entered", .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
            let entered = hold.entered.load(ordering: .sequentiallyConsistent)
            try #require(entered, "the view call was never entered")
            vm.release(p)
            final class Box: @unchecked Sendable { var report: ShellCloseReport? }
            let box = Box()
            let w = onAnotherThread { box.report = vm.close() }
            // The close's own bound is its quiet bound (1 s) for the
            // termination and 1 s for the turn; `awayPrompt` is far past both.
            let within = w.within(awayPrompt)
            turner.requestStop()
            hold.gate.signal()
            let after = within || w.after(awayBound)
            let turnerLeft = turner.stop(within: awayBound)
            let r = box.report
            print("foreign main-worker turn close broken=\(broken) within=\(within) after=\(after) turnerLeft=\(turnerLeft) destroyed=\(String(describing: r?.destroyed)) left=\(r?.callsLeftInC ?? [])")
            if broken {
                #expect(!within, "the broken variant's close returned while the turn held the main worker")
            } else {
                #expect(within, "the close did not return within \(awayPrompt) s while the main worker was held in a turn")
                #expect(r?.destroyed == false && r?.callsLeftInC == [VM.mainTurnName], "\(String(describing: r))")
            }
            #expect(after && turnerLeft)
        }

        /// `ShellVM.spawn` from another thread returns while the main worker
        /// is held in a view call (a blocking region, which a stop waits
        /// for): it takes no stop. The broken variant (`spawnStopsForItsId`,
        /// the spawn until 2027-01-02) reads the new Process's id with the
        /// world stopped and does not return while the view call lasts.
        /// Found by a fast gate cut off at its bound: the test above spawned
        /// a Process whose view call waits for the test, the turner ran it
        /// before the spawn's stop, and each waited for the other.
        ///
        /// The first Process is spawned before there is a turner, so nothing
        /// runs it beside its own spawn: the order is made, not met.
        @Test(arguments: [false, true])
        func aSpawnWhileTheMainWorkerIsHeldInAViewCallReturns(broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.spawnStopsForItsId = broken
            final class Hold: @unchecked Sendable {
                let entered = Atomic<Bool>(false)
                let gate = DispatchSemaphore(value: 0)
            }
            let hold = Hold()
            var callbacks = TestShell().callbacks
            callbacks.views = { _ in
                hold.entered.store(true, ordering: .sequentiallyConsistent)
                hold.gate.wait()
                return .int(1)
            }
            var o = Headless.Options()
            o.heapMiB = 256
            o.workers = 2
            o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: sw,
                                      mainThreadStandsIn: true)
            let vm = try ShellVM(image: foreignImage, options: o, callbacks: callbacks)
            vm.start()
            // A throw in the middle lets go of what the test holds: the gate
            // is opened, the turner stopped and the VM closed.
            final class Ending: @unchecked Sendable { var turner: MainTurner?; var done = false }
            let ending = Ending()
            defer {
                if !ending.done {
                    hold.gate.signal()
                    ending.turner?.stop(within: awayBound)
                    _ = vm.close()
                }
            }
            let p = try spawnExpr(vm, "View primCall: #get handle: 1 with: #(1). 0", main: true)
            let turner = MainTurner(vm)
            ending.turner = turner
            let t0 = Date()
            while !hold.entered.load(ordering: .sequentiallyConsistent) && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
            printLargestMargin("foreign.main.spawnBeside.entered", .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
            let entered = hold.entered.load(ordering: .sequentiallyConsistent)
            try #require(entered, "the view call was never entered")
            final class Box: @unchecked Sendable { var second: ShellProcess? }
            let box = Box()
            let w = onAnotherThread { box.second = vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("3 + 4")]) }
            let within = w.within(awayPrompt)
            hold.gate.signal()
            let after = within || w.after(awayBound)
            var answer: ShellValue? = nil
            if after, let q = box.second {
                let t1 = Date()
                while vm.state(of: q) != .terminated && Date().timeIntervalSince(t1) < awayBound { usleep(500) }
                printLargestMargin("foreign.main.spawnBeside.second", .deadline, value: Date().timeIntervalSince(t1), bound: awayBound)
                answer = vm.result(of: q)
                vm.release(q)
            }
            let t2 = Date()
            while vm.state(of: p) != .terminated && Date().timeIntervalSince(t2) < awayBound { usleep(500) }
            printLargestMargin("foreign.main.spawnBeside.first", .deadline, value: Date().timeIntervalSince(t2), bound: awayBound)
            let firstEnded = vm.state(of: p) == .terminated
            vm.release(p)
            let turnerLeft = turner.stop(within: awayBound)
            _ = vm.close()
            ending.done = true
            print("foreign main-worker spawn beside a view call broken=\(broken) within=\(within) after=\(after) answer=\(String(describing: answer)) firstEnded=\(firstEnded) turnerLeft=\(turnerLeft)")
            if broken {
                #expect(!within, "the broken variant's spawn returned while the view call held the main worker")
            } else {
                #expect(within, "the spawn did not return within \(awayPrompt) s while the main worker was held in a view call")
            }
            #expect(after && firstEnded && turnerLeft)
            if case .int(let n)? = answer { #expect(n == 7) } else { Issue.record("the second Process answered \(String(describing: answer))") }
        }

        /// A main-affine loop of calls of 200 µs each in 1 ms turns: a turn
        /// ends at the first poll after the call that passed its deadline,
        /// so one turn makes few calls (the turn's own time bounds it).
        /// The broken variant (`noDeadlineAfterCall`) makes many calls a turn.
        @Test(arguments: [false, true], [false, true])
        func aTurnOfCallsEndsAtItsDeadline(hot: Bool, broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.noDeadlineAfterCall = broken
            let vm = try mainShell(hot: hot, switches: sw)
            defer { _ = vm.close() }
            kt_count_reset()
            let p = try spawnExpr(vm, "1 to: 300 do: [:i | FT sleepUs: 200. FT count]. 0", main: true)
            // This thread turns the main worker here (no turner): a turn
            // returns when the Process leaves it.
            var perTurn: [UInt64] = []
            var walls: [Double] = []
            var last: UInt64 = 0
            let t0 = Date()
            while vm.state(of: p) != .terminated && perTurn.count < 40 && Date().timeIntervalSince(t0) < awayBound {
                let s = Date()
                _ = vm.runTurn(budgetNs: 1_000_000)
                walls.append(Date().timeIntervalSince(s) * 1000)
                let now = kt_count_now()
                perTurn.append(now - last)
                last = now
            }
            // The rest of the loop runs out (bounded), not counted.
            while vm.state(of: p) != .terminated && Date().timeIntervalSince(t0) < awayBound { _ = vm.runTurn(budgetNs: 1_000_000) }
            kt_count_reset()
            let worst = perTurn.max() ?? 0
            let wallMax = walls.max() ?? 0
            print("foreign main-worker turn hot=\(hot) broken=\(broken) turns=\(perTurn.count) callsPerTurn=\(perTurn.prefix(12)) maxCalls=\(worst) turnMsMax=\(String(format: "%.2f", wallMax))")
            vm.release(p)
            // 1 ms at 200 µs a call: 5 calls, and the one that passed it.
            if broken {
                #expect(worst > 20, "the broken variant made at most \(worst) calls a turn")
                return
            }
            printMargin("foreign.main.turn.calls.\(hot)", .ceiling, value: Double(worst), bound: 8, unit: "calls")
            #expect(worst <= 8, "a 1 ms turn made \(worst) calls of 200 µs (\(String(format: "%.1f", wallMax)) ms)")
        }
    }
}

/// Calling C, part 4d, step 1: a serving `kajo --foreign on` whose main
/// worker is in a long C call (`sleep`) gets SIGTERM. It ends inside its
/// close's bound with a line that names the call. Not in `ForeignCSuites`:
/// the call is made in the served process, by its own C library.
@Suite(.serialized) struct ForeignMainServeTests {
    @Test func aServingKajoWhoseMainWorkerIsInCEndsOnSIGTERM() throws {
        let dir = try servedDirectory("main-in-c")
        let path = dir + "/image.img"
        #expect(FileManager.default.createFile(atPath: path, contents: Data(kernelImage)))
        let socket = dir + "/t.sock"
        let broken = ProcessInfo.processInfo.environment["KAJO_SERVE_BROKEN"].map { ["KAJO_SERVE_BROKEN": $0] } ?? [:]
        let p = try ServedProcess(["run", path, "--protocol", socket, "--foreign", "on", "--jit", "off"], environment: broken, directory: dir)
        let startBound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
        let token = try #require(p.token(within: startBound), "the target did not serve: \(p.err)")
        let c = try ProtocolClient(path: socket)
        _ = try c.open(token: token, client: "agent:main-in-c", timeout: compilerTestsUnderThreadSanitizer ? 300 : 60, margin: "foreign.main.serve.open")
        // A binding of the process's own C library, called by a main-affine
        // Process for 120 s.
        let src = """
        LibC class compile: 'mainSleep: s <UInt32> ^<UInt32> <cfunction: ''sleep''>' classified: #x.
        [LibC mainSleep: 120] fork: #forkedValue with: nil priority: 1 main: true exit: nil. 0
        """
        let r = try c.request("evaluate", [("source", .string(src))], timeout: compilerTestsUnderThreadSanitizer ? 300 : 60)
        print("foreign main-worker serve evaluate=\(r)")
        // The main worker is in C once the fork ran: a second request is
        // answered by a background worker; wait a little past it.
        usleep(500_000)
        c.close()
        let t0 = Date()
        let exitBound: Double = 60
        let exited = p.signal(SIGTERM, within: exitBound)
        let took = Date().timeIntervalSince(t0)
        let lines = p.err.filter { $0.contains("in C") || $0.contains("sleep") }
        print("foreign main-worker serve exited=\(exited) s=\(String(format: "%.2f", took)) status=\(exited ? p.process.terminationStatus : -1) lines=\(lines) out=\(p.out.suffix(2))")
        // Two seconds for `run`, the close's quiet bound (5 s) and its bound
        // for calls in C (5 s): about 12 s; the bound is 40 (the start took
        // as long as C did).
        if exited { printMargin("foreign.main.serve.exit", .deadline, value: took, bound: 40) }
        #expect(exited && took < 40, "the target did not end within 40 s of SIGTERM (\(String(format: "%.1f", took)) s)")
        #expect(lines.contains { $0.contains("sleep") }, "no line named the call: \(p.err)")
        #expect(p.out.contains { $0.hasPrefix("kajo: end engine=") }, "no end line: \(p.out)")
    }

    /// Revision 1: a serving `kajo --foreign on` turns its main worker on
    /// the process's main thread. `pthread_main_np` marked, inside the
    /// helper, answers 1 from a request's (background) Process; plain, 0;
    /// marked and sent outside the helper, the `ForeignError`.
    @Test func aServingKajoCallsAMarkedBindingOnItsMainThread() throws {
        let dir = try servedDirectory("main-marked")
        let path = dir + "/image.img"
        #expect(FileManager.default.createFile(atPath: path, contents: Data(kernelImage)))
        let socket = dir + "/t.sock"
        let p = try ServedProcess(["run", path, "--protocol", socket, "--foreign", "on"], directory: dir)
        let startBound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
        let token = try #require(p.token(within: startBound), "the target did not serve: \(p.err)")
        let c = try ProtocolClient(path: socket)
        _ = try c.open(token: token, client: "agent:main-marked", timeout: compilerTestsUnderThreadSanitizer ? 300 : 60, margin: "foreign.main.serve.marked.open")
        let timeout: Double = compilerTestsUnderThreadSanitizer ? 300 : 60
        _ = try c.request("evaluate", [("source", .string("""
            LibC class compile: 'markedMainNp ^<Int32> <cfunction: ''pthread_main_np''> <mainThread>' classified: #x.
            LibC class compile: 'plainMainNp ^<Int32> <cfunction: ''pthread_main_np''>' classified: #x. 0
            """))], timeout: timeout)
        let r = try c.request("evaluate", [("source", .string("""
            {ProcessorScheduler onMainDo: [LibC markedMainNp]. LibC plainMainNp.
             [LibC markedMainNp. #called] on: ForeignError do: [:e | #refused]. ProcessorScheduler activeProcess isMainAffine}
            """))], timeout: timeout)
        c.close()
        let exited = p.signal(SIGTERM, within: 60)
        print("foreign main-worker serve marked answer=\(r) exited=\(exited)")
        #expect(r["value"]?.string == "#(1 0 #refused false)", "\(r)")
        #expect(exited)
    }
}
