// Calling C, part 3, the follow-up (docs/modules/ffi-leave-vm.md, "The
// follow-up"): the main session's findings F1 to F4, each a test that
// failed on 8fca07b (F2's with its seam alone added) before its fix.
//
// F1: an outside signal (a Delay's) is work for the watcher when every
//     runner is in C and none is idle.
// F2: the watcher stores its sleep and looks again before it sleeps, so a
//     call that goes away in between is seen (the seam `watcherBeforeSleep`).
// F3: with the spares used up the watcher sleeps untimed.
// F4: `VM.shutdown` bounds its wait for a worker that enters C after the
//     check.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// The watcher's window of one round (F2's test): what its hook saw as it
/// opened, and the test's word that the round is given up.
private final class WatcherWindow: Sendable {
    let vm = Mutex<ShellVM?>(nil)
    let armed = Atomic<Bool>(false), heldInHook = Atomic<Bool>(false), gaveUp = Atomic<Bool>(false)
    /// How often the hook came past its guard; the first time is the window.
    let fired = Atomic<Int>(0)
    /// Written before `opened`, which is written before the gate is opened.
    let count = Atomic<Int>(-1), spares = Atomic<Int>(-1), opened = Atomic<Bool>(false)

    /// The VM's count of spares started: a load of its counters' atomics, no
    /// lock and no entry (the hook holds the scheduler lock).
    var sparesNow: Int { Int(vm.withLock { $0 }?.vm.counters[.sparesStarted] ?? 0) }
}

/// KAJO_WINDOW_LATE_SPAWN=1 (by hand, docs/modules/watcher-window-test.md):
/// the spawning thread is held after its Process is ready and before the
/// inspection that reads the Process's id (`ShellVM.spawn`), until the
/// watcher's hook has the window or 2 s: the test before its Process
/// waited for a byte failed 3 of 3. The hook of `enterVM` that the
/// relocation tests use; it acts on the thread that made it only.
/// For a plain run by hand, never under a sanitizer: the hook is two plain
/// words meant to be set before any worker runs, and this VM is started, so
/// a worker that enters at that moment races with the store (it could read
/// the function with no context, and trap).
private final class LateSpawn: @unchecked Sendable {
    let thread = pthread_self(), vm: VM, forks: UInt64
    let windowOpen: @Sendable () -> Bool
    var held = false
    init(_ vm: VM, _ windowOpen: @escaping @Sendable () -> Bool) {
        self.vm = vm
        self.windowOpen = windowOpen
        forks = vm.counters[.forks]
        unsafe vm.setEnterWindow({ ctx, _ in
            unsafe Unmanaged<LateSpawn>.fromOpaque(ctx!).takeUnretainedValue().entered()
        }, context: Unmanaged.passRetained(self).toOpaque())  // never given back: the close enters the VM too
    }
    private func entered() {
        guard pthread_equal(pthread_self(), thread) != 0, !held, vm.counters[.forks] > forks else { return }
        held = true
        // Outside the VM, as a thread off its core before it enters: a stop
        // of the Process's own (its compile makes one) does not wait for it.
        let s = unsafe vm.state
        let host = unsafe s.hostWorker
        unsafe leaveVM(s, host)
        let t0 = Date()
        while !windowOpen() && Date().timeIntervalSince(t0) < 2 {}
        unsafe enterVM(s, host)
        print("late-spawn forced: windowOpen=\(windowOpen()) s=\(String(format: "%.3f", Date().timeIntervalSince(t0)))")
    }
}

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignAwayFollowupTests {
        func spawnRaw(_ vm: ShellVM, _ expr: String) throws -> ShellProcess {
            try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false))
        }

        /// `margin` nil: no margin line (a broken case whose wait must run
        /// to its bound would read PAST in the margins table).
        func until(_ margin: String?, _ bound: Double = awayBound, _ cond: () -> Bool) -> Bool {
            let t0 = Date()
            while !cond() && Date().timeIntervalSince(t0) < bound { usleep(1000) }
            if let margin { printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: bound) }
            return cond()
        }

        /// F1: every runner reads a pipe in C (the background workers and
        /// the one spare the watcher starts for the reader beyond them);
        /// one more Process waits on a Delay of 300 ms and then writes the
        /// bytes. Calling C, part 4c, part 0 (decision 126): the order is
        /// made. The Delay's Process is forked first and the readers only
        /// once it waits on its Delay's Semaphore (slot 3 of a Process is
        /// `waitingOn`, slot 2 of a Delay its `semaphore`; `Delay>>wait` may
        /// wait on its class's lock first, which is not this wait). Before,
        /// both were forked in one go and the readers could take every
        /// runner while the Delay's Process was still ready. The Delay's signal is pushed while no worker is idle and
        /// spares are left: the watcher must take it (a spare drains it). On
        /// 8fca07b nobody drained it and the readers waited for ever (the
        /// main session's holds-a0); the bound here is 10 s, then the test
        /// writes the bytes itself so that the VM ends.
        ///
        /// Thin tests of 2026-12-21 (docs/modules/thin-tests-1221.md, item
        /// 3): the broken variant shows its fault only when no runner is
        /// idle when the Delay falls due; an idle runner takes outside
        /// signals in the broken variant too. The weekly run of 2026-12-21
        /// read sparesStarted=2 on its failing `(1, broken)` line where every
        /// passing broken line read 1: a spare started beside the one the
        /// second reader needed stood idle. So once the readers are in C the
        /// test settles the runners: for each idle one it forks one more
        /// reader and waits until that reader is in C too (`extras`), and the
        /// Delay's Process counts in C (`FT count`) before it writes, so
        /// `met` says the Delay's Process ran. A round whose Delay fired
        /// before the runners were settled is void (its signal met a runner
        /// in Kajo code, which says nothing of the watcher) and is made
        /// again on a new VM with the Delay twice as long, at most
        /// `delayRounds` times. `KAJO_FOLLOWUP_IDLE_SPARE=1` (by hand) makes
        /// a spare idle after the readers are in C: on c0ccea5d with that
        /// alone the broken case read met (the fault let through).
        @Test(arguments: [1, 2], [false, true])
        func aDelayFiresWhileEveryRunnerIsInC(workers: Int, broken: Bool) throws {
            let bodyClock = BodyClock("ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC.\(workers).\(broken)"); defer { bodyClock.end() }
            let delayRounds = 4
            var delayMs = 300
            for round in 1...delayRounds {
                let voided = try delayRound(workers: workers, broken: broken, delayMs: delayMs, round: round,
                                            last: round == delayRounds)
                if !voided {
                    printMargin("foreign.followup.delay.rounds.\(workers).\(broken)", .ceiling, value: Double(round),
                                bound: Double(delayRounds), unit: "rounds")
                    return
                }
                delayMs *= 2
            }
            Issue.record("every one of \(delayRounds) rounds was void: the Delay fired before the runners were settled")
        }

        /// One round; answers whether it was void.
        func delayRound(workers: Int, broken: Bool, delayMs: Int, round: Int, last: Bool) throws -> Bool {
            var sw = ForeignTestSwitches()
            sw.signalsNotWatched = broken
            let vm = try foreignShell(sw, workers: workers)
            // The VM first: a Process the test did not wait for (the
            // Delay's, in the broken case) may still write to the pipe.
            defer { _ = vm.close(); kt_pipe_close() }
            _ = try fev(vm, "FT pipeOpen")
            kt_count_reset()
            let n = workers + 1
            let p = try spawnRaw(vm, """
            | s dl d | s := Semaphore new. dl := Delay forMilliseconds: \(delayMs).
            d := [dl wait. FT count. 1 to: \(n) do: [:i | FT pipeWrite: i]] fork.
            [(dl instVarAt: 2) notNil and: [(d slotAt: 3) == (dl instVarAt: 2)]] whileFalse: [ProcessorScheduler yield].
            1 to: \(n) do: [:i | [FT pipeRead. s signal] fork].
            \(n) timesRepeat: [s wait]. 0
            """)
            #expect(until("foreign.followup.delay.readers") { kt_pipe_readers() == Int32(n) || kt_count_now() >= 1 })
            if ProcessInfo.processInfo.environment["KAJO_FOLLOWUP_IDLE_SPARE"] == "1" {
                // The forcing run: a short Process while every runner is in
                // C; a spare is started for it and then stands idle.
                let q = try spawnRaw(vm, "0")
                _ = until(nil, 5) { vm.state(of: q) == .terminated }
                vm.release(q)
                print("idle-spare forced: sparesStarted=\(vm.vm.counters[.sparesStarted]) idleWorkers=\(vm.vm.idleWorkerCount) delaysFired=\(vm.vm.delayLateness.fired)")
            }
            // Settle: every runner (the background workers and every spare
            // started) is in C. An idle runner is given a reader of its own;
            // a spare started and not yet idle is waited for (bounded).
            var extras: [ShellProcess] = []
            let idleAtReaders = vm.vm.idleWorkerCount
            func runners() -> Int { workers + Int(vm.vm.counters[.sparesStarted]) }
            let tSettle = Date()
            while (runners() != Int(kt_pipe_readers()) || vm.vm.idleWorkerCount > 0) && extras.count < 8
                    && vm.vm.delayLateness.fired == 0 && kt_count_now() == 0 && Date().timeIntervalSince(tSettle) < awayBound {
                if vm.vm.idleWorkerCount > 0 {
                    extras.append(try spawnRaw(vm, "FT pipeRead. 0"))
                    let want = Int32(n + extras.count)
                    _ = until(nil, awayBound) { kt_pipe_readers() == want || kt_count_now() >= 1 }
                } else {
                    usleep(1000)
                }
            }
            printLargestMargin("foreign.followup.delay.settle", .deadline, value: Date().timeIntervalSince(tSettle), bound: awayBound)
            let settled = (fired: vm.vm.delayLateness.fired, idle: vm.vm.idleWorkerCount, spares: vm.vm.counters[.sparesStarted],
                           readers: kt_pipe_readers())
            let void = settled.fired > 0 || kt_count_now() >= 1 || settled.idle > 0 || runners() != Int(settled.readers)
            let bound: Double = compilerTestsUnderThreadSanitizer ? 60 : 10
            let t0 = Date()
            var met = false
            while !void && Date().timeIntervalSince(t0) < bound {
                if kt_count_now() >= 1 { met = true; break }
                usleep(1000)
            }
            let s = Date().timeIntervalSince(t0)
            // The Delay's bytes when it did not run, and one for each extra
            // reader in any case.
            let toWrite = (kt_count_now() >= 1 ? 0 : n) + extras.count
            for i in 0..<toWrite { _ = kt_pipe_write(UInt8(100 + i)) }
            #expect(until("foreign.followup.delay.end") { vm.state(of: p) == .terminated && extras.allSatisfy { vm.state(of: $0) == .terminated } })
            vm.release(p)
            for e in extras { vm.release(e) }
            let c = vm.vm.counters
            print("foreign followup delay workers=\(workers) readers=\(n) broken=\(broken) round=\(round) delayMs=\(delayMs) void=\(void) met=\(met) s=\(String(format: "%.3f", s)) idleAtReaders=\(idleAtReaders) extras=\(extras.count) settled[fired=\(settled.fired) idle=\(settled.idle) sparesStarted=\(settled.spares) inC=\(settled.readers)] sparesStarted=\(c[.sparesStarted]) watcherWakes=\(c[.watcherWakes])")
            if void && !last { return true }
            #expect(!void, "the round was void: the Delay fired (\(settled.fired)), a runner was idle (\(settled.idle)) or not every runner was in C (\(settled.readers) of \(workers) workers and \(settled.spares) spares) before the runners were settled")
            if broken {
                #expect(!met, "with outside signals not watched the Delay's Process ran")
            } else {
                printMargin("foreign.followup.delay.\(workers)", .deadline, value: s, bound: bound)
                #expect(met, "the Delay's Process did not run while every runner was in C")
            }
            return false
        }

        /// F2: the watcher, awake from a short call, decides it has nothing
        /// to look at; at that moment (the seam) the same Process goes into
        /// a long call with a forked Process ready. A watcher that sleeps on
        /// its first reading was seen awake by that call and is not woken:
        /// the ready Process waits for the long call (8fca07b with the seam
        /// alone: `~/kajo-scratch/ffi/leave-vm/followup/f2-seam-only.diff`).
        /// It must run within the bound while C holds.
        ///
        /// A round is void when a spare was started, or the forked Process had
        /// counted, before the window opened: a poll of the gate stayed in C
        /// over two of the watcher's looks, so the watcher gave the forked
        /// Process a runner, and no ready Process stands beside the long call.
        /// Such a round shows nothing (the product's arm would pass, the
        /// broken one fail) and is made again on a new VM, at most
        /// `windowRounds` times (docs/modules/watcher-window-test.md).
        /// KAJO_WINDOW_EARLY_SPARE=<microseconds> (by hand) makes a call of
        /// that length after the fork, in the first round, or in the first
        /// KAJO_WINDOW_EARLY_SPARE_ROUNDS rounds.
        @Test(arguments: [false, true])
        func aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen(broken: Bool) throws {
            let windowRounds = 4
            var made = 0
            // On every way out: four void rounds and a throw have their margin too.
            defer {
                printMargin("foreign.followup.window.rounds.\(broken)", .ceiling, value: Double(made),
                            bound: Double(windowRounds), unit: "rounds")
            }
            for round in 1...windowRounds {
                made = round
                if try !windowRound(broken: broken, round: round, last: round == windowRounds) { return }
            }
        }

        /// One round; answers whether it was void and is to be made again.
        func windowRound(broken: Bool, round: Int, last: Bool) throws -> Bool {
            let window = WatcherWindow()
            var sw = ForeignTestSwitches()
            sw.watcherNoRecheck = broken
            sw.watcherBeforeSleep = {
                // Only once the Process polls the gate (a poll that finds the
                // watcher asleep wakes it): the watcher's first sleep at its
                // start must not take the window, since the hook holds the
                // scheduler lock and the Process could not be dequeued.
                guard window.armed.load(ordering: .relaxed), kt_gate_polls() >= 3,
                      window.fired.wrappingAdd(1, ordering: .relaxed).oldValue == 0 else { return }
                // What stands beside the call to come.
                window.count.store(Int(kt_count_now()), ordering: .relaxed)
                window.spares.store(window.sparesNow, ordering: .relaxed)
                window.opened.store(true, ordering: .releasing)
                // Open the Process's gate and hold the watcher in its window
                // until the long call is in C (or the round is given up).
                kt_gate_open()
                let t0 = Date()
                while kt_holding() == 0 && !window.gaveUp.load(ordering: .relaxed) && Date().timeIntervalSince(t0) < 10 { usleep(200) }
                window.heldInHook.store(kt_holding() == 1, ordering: .relaxed)
            }
            // The follow-up of the thin tests of 2026-12-21: no time slice.
            // The hook runs with the scheduler lock held (Spares.swift,
            // watcherLoop), and a Process whose slice ran out between the
            // gate's opening and its long call is preempted there, which takes
            // that lock (requeueCurrent): the call could not be made inside the
            // window and the hook's wait ran out (the tier's failure, 3 of 10
            // and 2 of 10 beside twelve loops; KAJO_WINDOW_SPIN=1 forces it).
            // With no slice nothing preempts the Process on that path; the
            // claim (the call goes away inside the window) is unchanged.
            let vm = try foreignShell(sw, workers: 1, sliceMs: 0)
            window.vm.withLock { $0 = vm }
            defer { _ = vm.close(); kt_pipe_close(); window.vm.withLock { $0 = nil } }
            #expect(kt_pipe_open() == 0)
            kt_count_reset()
            kt_gate_reset()
            // One worker: the forked Process is ready while this one polls
            // the gate with short calls (one that finds the watcher asleep
            // wakes it), then goes into a long call.
            // The fork below the spawned Process's priority (1): a slice
            // that ends while this one polls must not run it before the hold
            // (beside twelve loops it did, 1 run of 5, with no spare started).
            // KAJO_WINDOW_SPIN=1 (by hand, the follow-up of the thin tests
            // of 2026-12-21): the Process spins in Kajo code for longer than
            // a slice between the gate's opening and its long call.
            let env = ProcessInfo.processInfo.environment
            let spin = env["KAJO_WINDOW_SPIN"] == "1" ? " 1 to: 3000000 do: [:i | i + 1]." : ""
            var early = ""
            if let us = env["KAJO_WINDOW_EARLY_SPARE"].flatMap({ Int($0) }),
               round <= env["KAJO_WINDOW_EARLY_SPARE_ROUNDS"].flatMap({ Int($0) }) ?? 1 {
                early = " FT sleepUs: \(us)."
            }
            if env["KAJO_WINDOW_LATE_SPAWN"] == "1" {
                _ = LateSpawn(vm.vm, { window.fired.load(ordering: .relaxed) > 0 })
            }
            // The spawn is over before the window can open (docs/modules/
            // watcher-window-test.md). `spawnRaw` makes the Process ready
            // and then stops the world to read its id; the stop's verifier
            // takes the scheduler lock, which the hook holds, and the
            // Process waits at the door for that stop: with this thread off
            // its core in between, the call could not be made inside the
            // window (red once, 2026-12-30; KAJO_WINDOW_LATE_SPAWN=1 forces
            // it). So the Process first reads a byte from the pipe, nothing
            // forked yet and nothing for the watcher to do; it is written
            // once the spawn has returned and the Process reads, and from
            // then until the long call is in C this thread only loads
            // atomics: C's words, the window's and the VM's counters. It
            // enters no VM and takes no lock of one.
            let p = try spawnRaw(vm, "FT pipeRead. [FT count] forkAt: 0.\(early) [FT gate = 0] whileTrue.\(spin) FT hold. 0")
            #expect(until("foreign.followup.window.reader") { kt_pipe_readers() == 1 })
            let stopsAtArm = vm.vm.counters[.stops]
            window.armed.store(true, ordering: .relaxed)
            #expect(kt_pipe_write(1) == 1)
            // Ends early when a spare was started and the window has not
            // opened: the round is void, and the hook may never come. Latched:
            // `until` looks once more after its loop, and the hook may have
            // opened the window by then with the long call not yet in C.
            var givenUp = false
            #expect(until("foreign.followup.window.held") {
                if !givenUp { givenUp = window.sparesNow > 0 && !window.opened.load(ordering: .acquiring) }
                return givenUp || kt_holding() == 1
            })
            // Read once. In a round whose window made the long call it was
            // opened before the call held, which was seen above.
            let opened = window.opened.load(ordering: .acquiring)
            let countAtWindow = opened ? window.count.load(ordering: .relaxed) : -1
            let sparesAtWindow = opened ? window.spares.load(ordering: .relaxed) : window.sparesNow
            let void = sparesAtWindow > 0 || countAtWindow > 0
            // A void round's Process may still poll, and its hook may still
            // come: both are let go, and the call is in C before it is
            // released (a release before the hold would be lost).
            if void { window.gaveUp.store(true, ordering: .relaxed) }
            kt_gate_open()
            if void { #expect(until("foreign.followup.window.voidHeld") { kt_holding() == 1 }) }
            let bound: Double = compilerTestsUnderThreadSanitizer ? 30 : 5
            let ran = void ? kt_count_now() >= 1 : until(broken ? nil : "foreign.followup.window.ran", bound) { kt_count_now() >= 1 }
            kt_release()
            #expect(until("foreign.followup.window.end") { vm.state(of: p) == .terminated })
            vm.release(p)
            let inHook = window.heldInHook.load(ordering: .relaxed)
            print("foreign followup window broken=\(broken) round=\(round) void=\(void) fired=\(window.fired.load(ordering: .relaxed)) countAtWindow=\(countAtWindow) sparesAtWindow=\(sparesAtWindow) heldInHook=\(inHook) ranWhileHeld=\(ran) sparesStarted=\(vm.vm.counters[.sparesStarted]) watcherWakes=\(vm.vm.counters[.watcherWakes]) stopsAtArm=\(stopsAtArm) stopsAtEnd=\(vm.vm.counters[.stops])")
            if void {
                #expect(!last, "every round was void: a spare was started (\(sparesAtWindow)) or the forked Process had counted (\(countAtWindow); -1: the window never opened) before the window, so no ready Process stood beside the long call")
                return true
            }
            #expect(inHook, "the long call was not made inside the watcher's window")
            if broken {
                #expect(!ran, "with no second look the ready Process ran while C held")
            } else {
                #expect(ran, "the ready Process did not run while C held: the watcher slept through the call")
            }
            return false
        }

        /// F3: one background worker and one spare, three readers in C:
        /// the spare is started for the second, the third has none. The
        /// watcher then sleeps untimed: over a second while the calls last it
        /// looks a handful of times, not every half millisecond.
        @Test(arguments: [false, true])
        func withTheSparesUsedUpTheWatcherSleeps(broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.watcherTimedWhenExhausted = broken
            let vm = try foreignShell(sw, workers: 1, spareWorkers: 1)
            // The VM first: a Process the test did not wait for (the
            // Delay's, in the broken case) may still write to the pipe.
            defer { _ = vm.close(); kt_pipe_close() }
            _ = try fev(vm, "FT pipeOpen")
            kt_count_reset()
            let p = try spawnRaw(vm, """
            | s | s := Semaphore new.
            1 to: 3 do: [:i | [FT pipeRead. s signal] fork].
            3 timesRepeat: [s wait]. FT count. 0
            """)
            #expect(until("foreign.followup.exhausted.readers") { kt_pipe_readers() >= 2 && vm.vm.counters[.sparesStarted] >= 1 })
            usleep(200_000)
            let c0 = vm.vm.counters
            usleep(1_000_000)
            let c1 = vm.vm.counters
            let looks = c1[.watcherLooks] - c0[.watcherLooks]
            let exhausted = c1[.sparesExhausted]
            for i in 0..<3 { _ = kt_pipe_write(UInt8(i)) }
            #expect(until("foreign.followup.exhausted.end") { vm.state(of: p) == .terminated })
            vm.release(p)
            print("foreign followup exhausted broken=\(broken) looksInASecond=\(looks) sparesExhausted=\(exhausted) sparesStarted=\(c1[.sparesStarted])")
            if broken {
                #expect(looks > 100, "with the timed wait the watcher looked \(looks) times")
            } else {
                #expect(looks <= 10, "the watcher looked \(looks) times in a second with the spares used up")
                #expect(exhausted >= 1 && exhausted <= 10, "sparesExhausted \(exhausted)")
            }
        }

        /// F4: a Process runs Kajo code when `VM.shutdown` looks at its
        /// worker and enters C after: the shutdown gives up on it within
        /// its bound and names the call, where 8fca07b joined it with no
        /// bound (the test then releases the pipe and the shutdown ends).
        /// The Process polls a C gate (short calls) until the test opens it,
        /// 0.3 s after the shutdown began, and then reads the pipe: a fixed
        /// loop is a clock at the build's speed and ended before the
        /// shutdown looked in a release build.
        @Test(arguments: [false, true])
        func aCallEnteredAfterShutdownLookedIsBounded(broken: Bool) throws {
            let bodyClock = BodyClock("ForeignAwayFollowupTests.aCallEnteredAfterShutdownLookedIsBounded.\(broken)"); defer { bodyClock.end() }
            var sw = ForeignTestSwitches()
            sw.shutdownJoinsUntimed = broken
            let vm = try foreignShell(sw, workers: 1)
            _ = try fev(vm, "FT pipeOpen")
            defer { kt_pipe_close() }
            kt_count_reset()
            kt_gate_reset()
            // Kajo code between the gate's polls: a loop that is mostly in C
            // keeps the broken check's re-reads finding it away until the
            // bound, and the broken variant then gives up as the fix does
            // (the first form, 1 run of 3 beside twelve loops).
            _ = try spawnRaw(vm, "| t | t := 0. [FT gate = 0] whileTrue: [1 to: 200000 do: [:i | t := t + 1]]. FT count. FT pipeRead. 0")
            #expect(until("foreign.followup.shutdown.polls") { kt_gate_polls() >= 3 })
            let shut = onAnotherThread { _ = vm.vm.shutdown(awayBoundNs: 1_000_000_000) }
            usleep(300_000)
            let busyAtCheck = kt_count_now() == 0
            kt_gate_open()
            let within = shut.within(compilerTestsUnderThreadSanitizer ? 60 : 8)
            let readers = kt_pipe_readers()
            _ = kt_pipe_write(7)
            // One signal: the first wait that saw it took it.
            #expect(within || shut.after(awayBound), "the shutdown did not end after the pipe was written")
            let abandoned = vm.vm.abandonedCalls
            print("foreign followup shutdown broken=\(broken) busyAtCheck=\(busyAtCheck) within=\(within) readersAtCheck=\(readers) abandoned=\(abandoned)")
            // The worker came back after the write: wait for its thread to
            // leave the VM before it is freed (destroy keeps a VM with calls
            // left in C).
            usleep(200_000)
            _ = vm.close()
            if broken {
                #expect(!within, "the untimed join ended within its bound")
            } else {
                #expect(within, "the shutdown waited past its bound for a worker that entered C after its check")
                #expect(readers == 1 && abandoned == ["kt_pipe_read"], "readers \(readers) abandoned \(abandoned)")
            }
        }
    }
}
