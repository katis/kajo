// Calling C, part 4d, revision 1 (docs/modules/ffi-main-thread.md): a
// binding marked `<mainThread>` only checks: sent by a Process that is not
// on the main worker it is a `ForeignError` that names the helper, before
// anything of the call has an effect; on the main worker it is called as
// any binding, after the thread check. The helper `ProcessorScheduler
// onMainDo: aBlock` runs a block on the main worker (primitive 27's hop)
// and is "any" again by every way out (primitive 32 in an `ensure:`).
//
// `ForeignCSuites`: the tests use the tests' C library's globals (its
// thread checks, its hold). The main worker is turned by a `MainTurner`
// that stands in for the process's main thread (`mainThreadStandsIn`),
// but in the test that checks the thread. `MainThreadSuites` holds the
// test over a `ShellRuntime` on the real main thread.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
import KajoAOT
@testable import KajoApp
@testable import KajoCompiler
@testable import KajoVM

/// A counter of the VM by name.
func vmCounter(_ vm: ShellVM, _ name: String) -> UInt64 {
    vm.counters.first { $0.name == name }?.value ?? 0
}

/// The helper with no way back: the broken variant, a kernel edit made
/// by the test (`ProcessorScheduler class compile:`).
let onMainDoWithNoWayBack = """
onMainDo: aBlock
\tself activeProcess isMainAffine ifTrue: [^ aBlock value].
\tself primToMain ifNil: [^ self error: 'no main worker'].
\t^ aBlock value
"""

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignMainThreadTests {
        /// A marked binding sent off the main worker: a `ForeignError` that
        /// names the helper, on the binding's first call and its second,
        /// through `super` and `perform:`, interpreted and hot; C is never
        /// called (the C side counts 0), the VM's count of calls made does
        /// not move, the Process stays where it was. The broken variant
        /// (`mainThreadNotChecked`) calls C off the main worker.
        @Test(arguments: [false, true], [false, true])
        func aMarkedBindingOffTheMainWorkerIsRefused(hot: Bool, broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.mainThreadNotChecked = broken
            let vm = try mainShell(hot: hot, switches: sw)
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            kt_main_expect(turner.id)
            let calls0 = vmCounter(vm, "foreignCalls")
            let exprs = ["FT mainCheckedMarked: 1", "FT mainCheckedMarked: 1", "FTMain mainCheckedMarked: 1", "FTMain mainCheckedMarked: 1",
                         "FT perform: #mainCheckedMarked: with: 1", "FT perform: #mainCheckedMarked: with: 1"]
            var answers: [String] = []
            for e in exprs {
                answers.append(evalWaiting(vm, "{\(e). ProcessorScheduler activeProcess isMainAffine}", main: false, margin: "foreign.mainThread.refused") ?? "none")
            }
            let made = vmCounter(vm, "foreignCalls") - calls0
            print("foreign mainThread refused hot=\(hot) broken=\(broken) answers=\(answers) cCalls=\(kt_main_calls()) made=\(made)")
            if broken {
                #expect(kt_main_calls() > 0 && kt_main_misses() > 0, "the broken variant did not call C off the main worker")
                return
            }
            for a in answers { #expect(a.hasPrefix("error: ") && a.contains("onMainDo:"), Comment(rawValue: a)) }
            #expect(kt_main_calls() == 0 && made == 0, "C was called: \(kt_main_calls()) by C's count, \(made) by the VM's")
        }

        /// Inside the helper: from a Process that is not main-affine the
        /// function runs on the turning thread, the answer is the block's
        /// value, and after it the Process is not main-affine and runs on
        /// another worker; through `super` and `perform:` too; the hops are
        /// counted. From a main-affine Process no hop is counted and it
        /// stays. The broken variant (the helper with no way back) leaves
        /// the Process main-affine.
        @Test(arguments: [false, true], [false, true])
        func insideTheHelperTheCallRunsOnTheTurningThread(hot: Bool, broken: Bool) throws {
            let vm = try mainShell(hot: hot)
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            if broken {
                let r = evalWaiting(vm, "ProcessorScheduler class compile: '\(onMainDoWithNoWayBack.replacingOccurrences(of: "'", with: "''"))' classified: #x. 0",
                                    main: false, margin: "foreign.mainThread.broken")
                #expect(r == "0", Comment(rawValue: r ?? "none"))
            }
            let id = turner.id
            let hops0 = vmCounter(vm, "hops")
            let any = evalWaiting(vm, """
                | a b c d |
                a := ProcessorScheduler onMainDo: [FT mainThreadId].
                b := ProcessorScheduler onMainDo: [FT mainThreadId].
                c := ProcessorScheduler onMainDo: [FTMain mainCheckedMarked: 1].
                d := ProcessorScheduler onMainDo: [FT perform: #mainCheckedMarked: with: 1].
                {a. b. c. d. ProcessorScheduler activeProcess isMainAffine. ProcessorScheduler workerId > 0}
                """, main: false, margin: "foreign.mainThread.helper.any")
            let hops = vmCounter(vm, "hops") - hops0
            let main = evalWaiting(vm, "{ProcessorScheduler onMainDo: [FT mainThreadId]. ProcessorScheduler activeProcess isMainAffine}",
                                   main: true, margin: "foreign.mainThread.helper.main")
            let hopsMain = vmCounter(vm, "hops") - hops0 - hops
            print("foreign mainThread helper hot=\(hot) broken=\(broken) any=\(any ?? "-") hops=\(hops) main=\(main ?? "-") hopsMain=\(hopsMain) turner=\(id)")
            if broken {
                #expect(any?.contains("true") == true, "the broken helper left the Process any: \(any ?? "none")")
                return
            }
            #expect(any == "#(\(id) \(id) 102 2 false true)", Comment(rawValue: any ?? "none"))
            #expect(hops >= 4, "\(hops) hops for four helpers")
            #expect(main == "#(\(id) true)" && hopsMain == 0, "\(main ?? "none") hops \(hopsMain)")
        }

        /// The ways out of the helper's block: an error signalled in it
        /// reaches the sender's handler with the Process off the main worker
        /// again; a return out of the block; a nested helper; a resumable
        /// error resumed (the block goes on on the main worker).
        @Test(arguments: [false, true])
        func theWaysOutOfTheHelper(hot: Bool) throws {
            let vm = try mainShell(hot: hot)
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            let id = turner.id
            let compiled = evalWaiting(vm, """
                FT class compile: 'earlyOut ProcessorScheduler onMainDo: [^ FT mainThreadId]. ^ 0' classified: #x. 0
                """, main: false, margin: "foreign.mainThread.ways.compile")
            #expect(compiled == "0")
            let error = evalWaiting(vm, """
                [ProcessorScheduler onMainDo: [FT mainThreadId. 1 / 0]] on: ZeroDivide do: [:e |
                    {ProcessorScheduler activeProcess isMainAffine. ProcessorScheduler workerId > 0}]
                """, main: false, margin: "foreign.mainThread.ways.error")
            let afterError = evalWaiting(vm, """
                [ProcessorScheduler onMainDo: [1 / 0]] on: ZeroDivide do: [:e | 0].
                {ProcessorScheduler activeProcess isMainAffine}
                """, main: false, margin: "foreign.mainThread.ways.afterError")
            let ret = evalWaiting(vm, "{FT earlyOut = \(id). ProcessorScheduler activeProcess isMainAffine}", main: false, margin: "foreign.mainThread.ways.return")
            let nested = evalWaiting(vm, """
                {ProcessorScheduler onMainDo: [ProcessorScheduler onMainDo: [FT mainThreadId]]. ProcessorScheduler activeProcess isMainAffine}
                """, main: false, margin: "foreign.mainThread.ways.nested")
            let resumed = evalWaiting(vm, """
                {[ProcessorScheduler onMainDo: [(ModificationForbidden new signal: 'x'). FT mainThreadId]] on: ModificationForbidden do: [:e | e resume: 0].
                 ProcessorScheduler activeProcess isMainAffine}
                """, main: false, margin: "foreign.mainThread.ways.resumed")
            print("foreign mainThread ways hot=\(hot) error=\(error ?? "-") afterError=\(afterError ?? "-") return=\(ret ?? "-") nested=\(nested ?? "-") resumed=\(resumed ?? "-")")
            #expect(error == "#(false true)", Comment(rawValue: error ?? "none"))
            #expect(afterError == "#(false)", Comment(rawValue: afterError ?? "none"))
            #expect(ret == "#(true false)", Comment(rawValue: ret ?? "none"))
            #expect(nested == "#(\(id) false)", Comment(rawValue: nested ?? "none"))
            #expect(resumed == "#(\(id) false)", Comment(rawValue: resumed ?? "none"))
        }

        /// Termination at any moment of the helper: Processes that run the
        /// helper around a marked call in a loop are terminated after a
        /// delay that walks through the helper's steps (waiting in the main
        /// worker's queue, in the block, in the way back); each ends, and
        /// no Process alive is main-affine.
        @Test func aProcessTerminatedAnywhereInTheHelperEnds() throws {
            let vm = try mainShell()
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            let rounds = compilerTestsUnderThreadSanitizer ? 20 : 60
            var ended = 0
            for k in 0..<rounds {
                let p = try spawnExpr(vm, "[true] whileTrue: [ProcessorScheduler onMainDo: [FT mainThreadId]]", main: false)
                usleep(UInt32(50 + 97 * k))
                vm.terminate(p)
                let t0 = Date()
                while vm.state(of: p) != .terminated && Date().timeIntervalSince(t0) < awayBound { usleep(200) }
                if vm.state(of: p) == .terminated { ended += 1 }
                vm.release(p)
            }
            let live = vm.vm.liveProcesses(frames: 0)
            print("foreign mainThread terminate rounds=\(rounds) ended=\(ended) live=\(live)")
            printMargin("foreign.mainThread.terminate.ended", .ceiling, value: Double(rounds - ended), bound: 0, unit: "processes")
            #expect(ended == rounds)
            #expect(!live.contains { $0.mainAffine }, "a Process alive is main-affine: \(live)")
        }

        /// Inside the helper: `<errno>`, a buffer passed where it lies and
        /// one copied, a span, a declared length that is refused; after
        /// each the Process is any again, and nothing is held or used.
        @Test(arguments: [false, true])
        func callsOfEveryFormInsideTheHelper(hot: Bool) throws {
            let vm = try mainShell(hot: hot)
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            let r = evalWaiting(vm, """
                | small big errno direct copied span refused |
                small := ByteArray new: 64. 1 to: 64 do: [:i | small at: i put: i \\\\ 7].
                big := ByteArray new: 40000. 1 to: 40000 do: [:i | big at: i put: i \\\\ 5].
                errno := ProcessorScheduler onMainDo: [FT mainSetErrno: 9. Foreign errno].
                direct := ProcessorScheduler onMainDo: [FT mainSum: big n: 40000].
                copied := ProcessorScheduler onMainDo: [FT mainSum: small n: 64].
                span := ProcessorScheduler onMainDo: [(FT mainFnv: (ByteSpan on: small from: 2 size: 8) n: 8) = (FT fnv: (small copyFrom: 2 to: 9) n: 8)].
                refused := [ProcessorScheduler onMainDo: [FT mainLsum: small n: 65]. #called] on: ForeignError do: [:e | #refused].
                {errno. direct. copied. span. refused. ProcessorScheduler activeProcess isMainAffine. Foreign primHeld: big. Foreign primUses: big}
                """, main: false, margin: "foreign.mainThread.forms")
            let direct = (1...40000).reduce(0) { $0 + $1 % 5 }, copied = (1...64).reduce(0) { $0 + $1 % 7 }
            print("foreign mainThread forms hot=\(hot) answer=\(r ?? "-")")
            #expect(r == "#(9 \(direct) \(copied) true #refused false false 0)", Comment(rawValue: r ?? "none"))
        }

        /// Without the stand-in promise, turned by a thread that is not the
        /// process's main thread: a marked call is refused before C is
        /// called (C's count says 0), and the Process is any again. The
        /// broken variant (`mainThreadThreadNotChecked`) calls C.
        @Test(arguments: [false, true])
        func aMainWorkerTurnedOffTheMainThreadRefusesAMarkedCall(broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.mainThreadThreadNotChecked = broken
            let vm = try mainShell(switches: sw, standsIn: false)
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            kt_main_expect(turner.id)
            let r = evalWaiting(vm, """
                {[ProcessorScheduler onMainDo: [FT mainCheckedMarked: 1]] on: ForeignError do: [:e | e messageText].
                 ProcessorScheduler activeProcess isMainAffine}
                """, main: false, margin: "foreign.mainThread.notMainThread")
            print("foreign mainThread not-the-main-thread broken=\(broken) answer=\(r ?? "-") cCalls=\(kt_main_calls())")
            if broken {
                #expect(kt_main_calls() == 1, "the broken variant did not call C")
                return
            }
            #expect(r?.contains("not the process''s main thread") == true || r?.contains("not the process's main thread") == true, Comment(rawValue: r ?? "none"))
            #expect(r?.hasSuffix("false)") == true)
            #expect(kt_main_calls() == 0)
        }

        /// Primitive 27 given the VM's own objects as its receiver (a
        /// Process, a class, a method) and an argument it does not take,
        /// from a main-affine Process and from an any one: it answers the
        /// receiver (moving the any one) or fails; nothing traps.
        @Test func primitive27TakesTheVMsOwnObjects() throws {
            let vm = try mainShell()
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            let compiled = evalWaiting(vm, """
                Object compile: 'p27 <primitive: 27> ^ #failed' classified: #x.
                Object compile: 'p27: x <primitive: 27> ^ #failed' classified: #x. 0
                """, main: false, margin: "foreign.mainThread.p27.compile")
            #expect(compiled == "0")
            let expr = """
                | p c m |
                p := ProcessorScheduler activeProcess. c := Object. m := Object >> #printString.
                {p p27 == p. c p27 == c. m p27 == m. (p p27: p) == #failed. (c p27: m) == #failed. ProcessorScheduler workerId}
                """
            let onMain = evalWaiting(vm, expr, main: true, margin: "foreign.mainThread.p27.main")
            let fromAny = evalWaiting(vm, expr, main: false, margin: "foreign.mainThread.p27.any")
            print("foreign mainThread p27 main=\(onMain ?? "-") any=\(fromAny ?? "-")")
            #expect(onMain == "#(true true true true true 0)" && fromAny == "#(true true true true true 0)", "\(onMain ?? "none") \(fromAny ?? "none")")
        }

        /// Eight Processes that each run the helper 2000 times around a
        /// marked call, beside background callers of plain bindings, a
        /// Delay ticker and allocation, both young modes, verify level all:
        /// every marked call ran on the turning thread (C counts the ones
        /// that did not), every answer right, every Process any at its end.
        @Test(arguments: ["stw", "offload"])
        func eightHelperLoopsBesideTheRest(young: String) throws {
            let vm = try mainShell(workers: 4, young: young, verify: .all)
            let turner = MainTurner(vm)
            defer { turner.stop(within: awayBound); _ = vm.close() }
            kt_main_expect(turner.id)
            let n = compilerTestsUnderThreadSanitizer ? 300 : 2000
            let loop = "| bad | bad := 0. 1 to: \(n) do: [:i | (ProcessorScheduler onMainDo: [FT mainCheckedMarked: i]) = (i + 1) ifFalse: [bad := bad + 1]]. {bad. ProcessorScheduler activeProcess isMainAffine}"
            let ps = try (0..<8).map { _ in try spawnExpr(vm, "[\(loop)] value printString", main: false) }
            let side = try [
                spawnExpr(vm, "1 to: \(n * 4) do: [:i | FT u64: i]. 0", main: false),
                spawnExpr(vm, "1 to: \(n * 4) do: [:i | FT u64: i]. 0", main: false),
                spawnExpr(vm, "1 to: 200 do: [:i | (Delay forMilliseconds: 1) wait]. 0", main: false),
                spawnExpr(vm, "1 to: \(n * 50) do: [:i | Array new: 20]. 0", main: false),
            ]
            let t0 = Date()
            while (ps + side).contains(where: { vm.state(of: $0) != .terminated }) && Date().timeIntervalSince(t0) < awayBound * 4 { usleep(2000) }
            let took = Date().timeIntervalSince(t0)
            let answers = ps.map { vm.result(of: $0) }
            let allEnded = (ps + side).allSatisfy { vm.state(of: $0) == .terminated }
            for p in ps + side { vm.release(p) }
            print("foreign mainThread eight young=\(young) n=\(n) s=\(String(format: "%.2f", took)) ended=\(allEnded) cCalls=\(kt_main_calls()) misses=\(kt_main_misses()) answers=\(Set(answers.map { String(describing: $0) }))")
            printMargin("foreign.mainThread.eight.\(young)", .deadline, value: took, bound: awayBound * 4)
            #expect(allEnded)
            #expect(kt_main_calls() == UInt64(8 * n) && kt_main_misses() == 0)
            #expect(answers.allSatisfy { $0 == .string("#(0 false)") }, "\(answers)")
        }
    }
}

/// The foreign image as a file, for a `ShellRuntime`.
let foreignImageFile: String = {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-foreign-main-\(getpid()).img").path
    FileManager.default.createFile(atPath: path, contents: Data(foreignImage))
    return path
}()

extension MainThreadSuites {
    /// Over a `ShellRuntime` on the main actor (the test process's main
    /// thread turns the main worker) with the engine handed and no stand-in:
    /// `kt_is_main_thread` marked, inside the helper, answers 1 from a
    /// background Process; plain, sent from a background Process, 0; marked
    /// and sent outside the helper, the `ForeignError`. Waits run with the
    /// main actor free (`Task.sleep`), so the runtime's turns come.
    @Suite(.serialized) struct ForeignMainRuntimeTests {
        @MainActor private static let platform = PropertyPlatform()

        @Test @MainActor func onTheProcessesMainThreadTheMarkedCallRunsThere() async throws {
            var o = Headless.Options()
            o.workers = 2
            o.heapMiB = 256
            o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary])
            let rt = try ShellRuntime(imagePath: foreignImageFile, options: o, platform: Self.platform, events: { _ in }, engine: nil)
            defer { _ = rt.vm.close() }
            rt.start()
            let src = """
            [{ProcessorScheduler onMainDo: [FT mainIsMain]. FT isMainThread.
              [FT mainIsMain. #called] on: ForeignError do: [:e | #refused]. ProcessorScheduler activeProcess isMainAffine} printString]
                on: Error do: [:e | 'error: ' , e messageText]
            """
            let p = try #require(rt.vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(src)], main: false))
            let t0 = Date()
            while rt.vm.state(of: p) != .terminated && Date().timeIntervalSince(t0) < awayBound { try await Task.sleep(nanoseconds: 1_000_000) }
            printLargestMargin("foreign.mainThread.runtime", .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
            let r = rt.vm.result(of: p)
            rt.vm.release(p)
            print("foreign mainThread runtime answer=\(String(describing: r))")
            #expect(r == .string("#(1 0 #refused false)"), "\(String(describing: r))")
        }
    }
}
