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
        @Test(arguments: [1, 2], [false, true])
        func aDelayFiresWhileEveryRunnerIsInC(workers: Int, broken: Bool) throws {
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
            | s dl d | s := Semaphore new. dl := Delay forMilliseconds: 300.
            d := [dl wait. 1 to: \(n) do: [:i | FT pipeWrite: i]] fork.
            [(dl instVarAt: 2) notNil and: [(d slotAt: 3) == (dl instVarAt: 2)]] whileFalse: [ProcessorScheduler yield].
            1 to: \(n) do: [:i | [FT pipeRead. s signal] fork].
            \(n) timesRepeat: [s wait]. FT count. 0
            """)
            #expect(until("foreign.followup.delay.readers") { kt_pipe_readers() == Int32(n) || kt_count_now() >= 1 })
            let bound: Double = compilerTestsUnderThreadSanitizer ? 60 : 10
            let t0 = Date()
            var met = false
            while Date().timeIntervalSince(t0) < bound {
                if kt_count_now() >= 1 { met = true; break }
                usleep(1000)
            }
            let s = Date().timeIntervalSince(t0)
            if !met { for i in 0..<n { _ = kt_pipe_write(UInt8(100 + i)) } }
            #expect(until("foreign.followup.delay.end") { vm.state(of: p) == .terminated })
            vm.release(p)
            let c = vm.vm.counters
            print("foreign followup delay workers=\(workers) readers=\(n) broken=\(broken) met=\(met) s=\(String(format: "%.3f", s)) sparesStarted=\(c[.sparesStarted]) watcherWakes=\(c[.watcherWakes])")
            if broken {
                #expect(!met, "with outside signals not watched the Delay's Process ran")
            } else {
                printMargin("foreign.followup.delay.\(workers)", .deadline, value: s, bound: bound)
                #expect(met, "the Delay's Process did not run while every runner was in C")
            }
        }

        /// F2: the watcher, awake from a short call, decides it has nothing
        /// to look at; at that moment (the seam) the same Process goes into
        /// a long call with a forked Process ready. A watcher that sleeps on
        /// its first reading was seen awake by that call and is not woken:
        /// the ready Process waits for the long call (8fca07b with the seam
        /// alone: `~/kajo-scratch/ffi/leave-vm/followup/f2-seam-only.diff`).
        /// It must run within the bound while C holds.
        @Test(arguments: [false, true])
        func aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen(broken: Bool) throws {
            let armed = Atomic<Bool>(false), fired = Atomic<Int>(0), heldInHook = Atomic<Bool>(false)
            var sw = ForeignTestSwitches()
            sw.watcherNoRecheck = broken
            sw.watcherBeforeSleep = {
                // Only once the Process polls the gate (each poll is a short
                // call that wakes the watcher): the watcher's first sleep at
                // its start must not take the window, since the hook holds
                // the scheduler lock and the Process could not be dequeued.
                guard armed.load(ordering: .relaxed), kt_gate_polls() >= 3,
                      fired.wrappingAdd(1, ordering: .relaxed).oldValue == 0 else { return }
                // Open the Process's gate and hold the watcher in its window
                // until the long call is in C.
                kt_gate_open()
                let t0 = Date()
                while kt_holding() == 0 && Date().timeIntervalSince(t0) < 10 { usleep(200) }
                heldInHook.store(kt_holding() == 1, ordering: .relaxed)
            }
            let vm = try foreignShell(sw, workers: 1)
            defer { _ = vm.close() }
            kt_count_reset()
            kt_gate_reset()
            armed.store(true, ordering: .relaxed)
            // One worker: the forked Process is ready while this one polls
            // the gate with short calls (each goes away and wakes the
            // watcher), then goes into a long call.
            // The fork below the spawned Process's priority (1): a slice
            // that ends while this one polls must not run it before the hold
            // (beside twelve loops it did, 1 run of 5, with no spare started).
            let p = try spawnRaw(vm, "[FT count] forkAt: 0. [FT gate = 0] whileTrue. FT hold. 0")
            #expect(until("foreign.followup.window.held") { kt_holding() == 1 })
            let bound: Double = compilerTestsUnderThreadSanitizer ? 30 : 5
            let ran = until(broken ? nil : "foreign.followup.window.ran", bound) { kt_count_now() >= 1 }
            kt_release()
            #expect(until("foreign.followup.window.end") { vm.state(of: p) == .terminated })
            vm.release(p)
            let inHook = heldInHook.load(ordering: .relaxed)
            print("foreign followup window broken=\(broken) fired=\(fired.load(ordering: .relaxed)) heldInHook=\(inHook) ranWhileHeld=\(ran) sparesStarted=\(vm.vm.counters[.sparesStarted]) watcherWakes=\(vm.vm.counters[.watcherWakes])")
            #expect(inHook, "the long call was not made inside the watcher's window")
            if broken {
                #expect(!ran, "with no second look the ready Process ran while C held")
            } else {
                #expect(ran, "the ready Process did not run while C held: the watcher slept through the call")
            }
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
