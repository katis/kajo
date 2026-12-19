// Calling C, part 4b (docs/modules/ffi-parallel-calls.md): calls made from
// several workers at once. Eight Processes on eight workers call one
// binding, or eight bindings one each, both ways out of the VM (the mutex
// way and part 4a's fast way): every answer is right and the VM counts
// every call. Correctness only; no time is asserted (a wall-clock bound
// under load fails on a loaded machine, and the rows are run by hand).

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// Eight callers forked at once, each making `calls` calls, the evaluating
/// Process waiting on their marks; answers the wrong answers' sum. With
/// `eight` each caller has a binding of its own (eight echo bindings of
/// `FT`), else all eight call `FT i64:`.
func parallelCallersExpression(calls: Int, eight: Bool, meanwhile: String = "") -> String {
    let one = "[:k :n | (FT i64: n * 7 + k) = (n * 7 + k)]"
    let each = """
    {[:k :n | (FT i8: n \\\\ 100) = (n \\\\ 100)]. [:k :n | (FT i16: n \\\\ 100) = (n \\\\ 100)].
     [:k :n | (FT i32: n \\\\ 100) = (n \\\\ 100)]. [:k :n | (FT i64: n \\\\ 100) = (n \\\\ 100)].
     [:k :n | (FT u8: n \\\\ 100) = (n \\\\ 100)]. [:k :n | (FT u16: n \\\\ 100) = (n \\\\ 100)].
     [:k :n | (FT u32: n \\\\ 100) = (n \\\\ 100)]. [:k :n | (FT u64echo: n \\\\ 100) = (n \\\\ 100)]}
    """
    return """
    | done wrong checks rebinds |
    rebinds := 0.
    checks := \(eight ? each : "Array new: 8 withAll: \(one)").
    done := Array new: 8 withAll: 0.
    1 to: 8 do: [:k | | check |
        check := checks at: k.
        [| bad | bad := 0.
         1 to: \(calls) do: [:n | (check value: k value: n) ifFalse: [bad := bad + 1]].
         done at: k put: bad + 1] fork].
    [(1 to: 8) allSatisfy: [:i | (done at: i) > 0]] whileFalse: [\(meanwhile) (Delay forMilliseconds: 1) wait].
    wrong := 0.
    1 to: 8 do: [:i | wrong := wrong + (done at: i) - 1].
    wrong * 1000000 + rebinds
    """
}

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignParallelTests {
        /// Eight callers at once on eight workers, one binding or eight, the
        /// mutex way and the fast way: no wrong answer, and the VM's count of
        /// calls rose by every call made.
        @Test(arguments: [true, false], [false, true])
        func eightCallersAtOnceGetEveryAnswerRight(mutexWay: Bool, eightBindings: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = mutexWay
            let vm = try foreignShell(sw, workers: 8)
            defer { _ = vm.close() }
            // Resolve every binding first, so that the count below is of the
            // callers' calls only.
            #expect(try fev(vm, "(FT i8: 1) + (FT i16: 1) + (FT i32: 1) + (FT i64: 1) + (FT u8: 1) + (FT u16: 1) + (FT u32: 1) + (FT u64echo: 1)") == "8")
            let calls = 5_000
            let before = vm.vm.counters[.foreignCalls]
            let t0 = Date()
            let r = try fev(vm, parallelCallersExpression(calls: calls, eight: eightBindings))
            let made = vm.vm.counters[.foreignCalls] &- before
            print("foreign parallel mutexWay=\(mutexWay) eightBindings=\(eightBindings) wrong=\(r) calls=\(made) of \(8 * calls) s=\(String(format: "%.3f", Date().timeIntervalSince(t0)))")
            #expect(r == "0")
            #expect(made == UInt64(8 * calls))
        }

        /// Decision 121's lifetime with eight callers (part 4b uses an entry
        /// unretained: the table keeps every entry it published): the
        /// binding is compiled again, a new method each time, while eight
        /// Processes call it. A call in flight goes on with the entry it
        /// has; the next call of each caller misses its line, runs the
        /// method's body and resolves the new method. Every answer right,
        /// every call counted once, the binding rebound at least once.
        @Test(arguments: [true, false])
        func aBindingCompiledAgainWhileEightWorkersCallItAnswersRight(mutexWay: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = mutexWay
            let vm = try foreignShell(sw, workers: 8)
            defer { _ = vm.close() }
            #expect(try fev(vm, "FT i64: 1") == "1")
            let calls = 20_000
            let before = vm.vm.counters[.foreignCalls]
            let entries0 = vm.vm.life.foreign.entryCount
            let rebind = "FT class compile: 'i64: v <Int64> ^<Int64> <cfunction: ''kt_echo_i64''>' classified: #calls. rebinds := rebinds + 1."
            let r = try fev(vm, parallelCallersExpression(calls: calls, eight: false, meanwhile: rebind))
            let made = vm.vm.counters[.foreignCalls] &- before
            let n = Int(r) ?? -1
            print("foreign parallel rebind mutexWay=\(mutexWay) answer=\(r) wrong=\(n / 1_000_000) rebinds=\(n % 1_000_000) calls=\(made) of \(8 * calls) entries=\(entries0)->\(vm.vm.life.foreign.entryCount) retired=\(vm.vm.life.foreign.retiredCount)")
            #expect(n >= 0 && n / 1_000_000 == 0, "wrong answers: \(r)")
            #expect(n % 1_000_000 >= 1, "the binding was not compiled again while the callers called")
            #expect(made == UInt64(8 * calls))
        }

        /// Part 4b's run slots (docs/models/run-slots.md): a call made the
        /// fast way no longer adds to the run slots' count; its runner's
        /// word says it is away, and the readers read the words. The one
        /// background runner is held in C (the fast way); a Process made
        /// ready then (`makeReadyLocked` on the host's thread: the producer
        /// of the pair) must wake the watcher, which gives it a spare. The
        /// broken variant `awayCountOnly` (the readers read the count alone)
        /// loses the wake: the Process does not run while the call is held
        /// (the clause that runs out: it ran within 3 s).
        @Test(arguments: [false, true])
        func workMadeReadyBesideAHeldFastCallGetsARunner(broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false
            sw.awayCountOnly = broken
            let vm = try foreignShell(sw, workers: 1)
            defer { _ = vm.close() }
            _ = try fev(vm, "FT box at: 2 put: 0. 0")
            let held = try holdCall(vm, "FT hold. 7", margin: "foreign.parallel.beside.held")
            let ready = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("FT box at: 2 put: 42. 0")], main: false))
            let bound: Double = broken ? 3 : awayBound
            let t0 = Date()
            var met = false
            while Date().timeIntervalSince(t0) < bound {
                if vm.state(of: ready) == .terminated { met = true; break }
                usleep(1_000)
            }
            let s = Date().timeIntervalSince(t0)
            let word = vm.vm.awayWordForTest(1)
            let c = vm.vm.counters
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.parallel.beside.end") {
                vm.state(of: held) == .terminated && vm.state(of: ready) == .terminated
            })
            vm.release(held)
            vm.release(ready)
            print("foreign parallel beside-held broken=\(broken) met=\(met) s=\(String(format: "%.3f", s)) word=\(word) sparesStarted=\(c[.sparesStarted]) watcherWakes=\(c[.watcherWakes]) box=\(try fev(vm, "FT box at: 2"))")
            #expect(AwayWord.state(word) == AwayWord.away, "the held call did not go the fast way (word \(word))")
            if broken {
                #expect(!met, "with the readers reading the count alone the ready Process still ran beside the held call")
            } else {
                printMargin("foreign.parallel.beside.ran", .deadline, value: s, bound: bound)
                #expect(met, "the Process made ready beside the held call did not run within \(bound) s")
                #expect(c[.sparesStarted] >= 1)
            }
            #expect(try fev(vm, "FT box at: 2") == "42")
        }

        /// Part 4b, step 5: a worker whose call comes back while a stop is
        /// requested stands at its door with its word "away" for the stop's
        /// length, and the watcher used to take it for a call in C seen at
        /// two looks and give runners that could not run. Three Processes
        /// call `FT i64:` back to back on two workers (one always ready), and
        /// the host asks for stops of 30 ms each. Every look taken in a stop
        /// counts no call twice; the broken variant `watcherActsInStop` (the
        /// code before the part) counts them (`watcherTwiceInStop`).
        @Test(arguments: [false, true])
        func theWatcherCountsNoCallSeenTwiceInAStop(broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false
            sw.watcherActsInStop = broken
            let vm = try foreignShell(sw, workers: 2)
            defer { _ = vm.close() }
            _ = try fev(vm, "FT box at: 1 put: false. FT i64: 1")
            var procs: [ShellProcess] = []
            for _ in 0..<3 {
                procs.append(try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(
                    "| n | n := 0. [FT box at: 1] whileFalse: [n := n + (FT i64: 1)]. n")], main: false)))
            }
            let c0 = vm.vm.counters
            var stops = 0
            let t0 = Date()
            // Stops until the watcher has looked in one a few times, or a bound.
            while Date().timeIntervalSince(t0) < awayBound {
                vm.vm.inspect { _ in usleep(30_000) }
                stops += 1
                let c = vm.vm.counters
                if stops >= 20 && c[.watcherLooksInStop] &- c0[.watcherLooksInStop] >= 12 { break }
            }
            let c1 = vm.vm.counters
            _ = try fev(vm, "FT box at: 1 put: true. 0")
            #expect(drive(vm, seconds: awayBound, margin: "foreign.parallel.stops.end") { procs.allSatisfy { vm.state(of: $0) == .terminated } })
            for p in procs { vm.release(p) }
            let looks = c1[.watcherLooksInStop] &- c0[.watcherLooksInStop]
            let twice = c1[.watcherTwiceInStop] &- c0[.watcherTwiceInStop]
            print("foreign parallel stops broken=\(broken) stops=\(stops) looksInStop=\(looks) twiceInStop=\(twice) acts=\(c1[.watcherActs] &- c0[.watcherActs]) sparesStarted=\(c1[.sparesStarted]) sparesExhausted=\(c1[.sparesExhausted] &- c0[.sparesExhausted])")
            #expect(looks >= 1, "the watcher took no look in a stop")
            if broken {
                #expect(twice >= 1, "the code before the part counted no call twice in a stop: the case was not reached")
            } else {
                #expect(twice == 0)
            }
        }
    }
}
