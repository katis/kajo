import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// The native tier, compiling in the process, part 3a
// (docs/modules/native-tier-compile.md, "Part 3a: what is hot, and the
// interpreter's entry"; the model: docs/models/native-tier.md, "Part 3a of
// the compiling module"): `--jit hot` asks for nothing at the bind; workers
// ask for what they spend their time in (ticks at budget checks, calls where
// native code leaves for an unbound method), and the compile thread
// compiles it. ThreadSanitizer sees the Swift side (the tables, the slots,
// the queue); not the lowering nor the code.

/// `nil callLoop: n` sends `leafOne:` n times (a method with no send and no
/// loop: never the frame at a budget check) and answers the sum.
let hotSrc = """

method UndefinedObject leafOne: temps=0
  push_temp 0
  push_int 1
  add
  return_top
end
method UndefinedObject callLoop: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
again:
  push_temp 2
  push_temp 0
  lt
  jump_if_false done
  push_nil
  push_temp 2
  send leafOne: 1
  push_temp 1
  add
  store_temp 1
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump again
done:
  push_temp 1
  return_top
end
"""

/// A runtime over `src` with `--jit hot`: unit 0 holds the methods whose
/// selectors `atStart` names (bound at start, as a module file beside
/// `--jit` is), nothing is asked for at the bind.
func hotRuntime(_ src: String = retireSrc + hotSrc, atStart: [String] = [], ticks: Int = 64, calls: Int = 256, entry: Bool = true,
                batch: Int = 32, gatherUs: Int = 2000, thread: Bool = false, background: Int = 1, start: Bool = true,
                configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    let lib = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    let probe = try Runtime(src, background: 1, start: false, native: false)
    let im = probe.image
    let infos = im.nativeMethodInfos().filter { i in atStart.contains { i.name.hasSuffix(">>" + $0) } }
    let (unit0, owner, r) = AOTLowering.memory(infos, nilOop: im.nilObject.raw, trueOop: im.trueObject.raw, falseOop: im.falseObject.raw,
                                               specialSelectors: [:], options: CompileMode.all.options, library: lib)
    probe.stop(verifyHeap: false)
    guard let unit0 else { throw NativeTest.CompileError(description: "unit 0: \(r.message)") }
    let jit = try NativeTest.jitConfig(mode: "hot", batch: batch, ticks: ticks, calls: calls, entry: entry, gatherUs: gatherUs)
    return try Runtime(src, background: background, start: start, configure: { c in
        c.nativeCodeOwner = owner
        c.nativeJit = jit
        c.nativePublisherThread = thread
        configure(&c)
    }, native: false, module: unit0)
}

extension Runtime {
    /// The workers' part 3a counters.
    var hot: NativeJitWorkerCounters { vm.nativeJitWorkerCounters }
    var hotLine: String {
        let h = hot
        return "ticks=\(h.ticks) tickRequests=\(h.tickRequests) calls=\(h.calls) callRequests=\(h.callRequests) refused=\(h.refused) flushes=\(h.flushes) entryMisses=\(h.entryMisses) entered=\(h.entered) duplicates=\(counter(.nativeJitDuplicates)) \(jitLine)"
    }
}

@Suite struct HotTests {
    /// A method whose frame budget checks find with no line is asked for by
    /// the worker that ticks (ticks: 4), compiled by the thread, and the loop
    /// leaves for its code at a later budget check; the answer right, the
    /// native verifier silent.
    @Test func aWorkerAsksForTheMethodItsBudgetChecksFind() throws {
        let rt = try hotRuntime(ticks: 4, thread: true)
        let p = rt.spawn("loopP:", [Oop(smallInteger: 2_000_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.ticks.end")
        rt.vm.shutdown()
        let answer = rt.result(p)
        print("hot ticks answer=\(answer) toNativeAtPoll=\(rt.vm.nativeCounters.toNativeAtPoll) \(rt.hotLine)")
        #expect(answer == 2_000_000)
        #expect(rt.hot.ticks > 0 && rt.hot.tickRequests > 0, "no tick asked for the loop's method")
        #expect(rt.counter(.nativeGroupsPublished) > 0 && rt.vm.nativeReport?.requests == 0)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop(shutdown: false)
    }

    /// A method with no send and no loop (`leafOne:`) that native code
    /// (`callLoop:`, bound at start) leaves for is asked for where it
    /// leaves (calls: 16), compiled, and then sent natively.
    @Test func aMethodNativeCodeLeavesForIsAskedFor() throws {
        let rt = try hotRuntime(atStart: ["callLoop:"], ticks: 1 << 20, calls: 16, thread: true)
        let p = rt.spawn("callLoop:", [Oop(smallInteger: 200_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.calls.end")
        rt.vm.shutdown()
        let answer = rt.result(p)
        let leaf = rt.vm.isNativeBound(rt.method("leafOne:"))
        print("hot calls answer=\(answer) leafBound=\(leaf) nativeSends=\(rt.vm.nativeCounters.nativeSends) \(rt.hotLine)")
        #expect(answer == 200_000 * 199_999 / 2 + 200_000)
        #expect(rt.hot.calls > 0 && rt.hot.callRequests > 0 && rt.hot.tickRequests == 0, "no call asked for leafOne:")
        #expect(leaf, "leafOne: was not bound")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop(shutdown: false)
    }

    /// A method asked for by two workers (two requests queued) is lowered
    /// once: the batch drops the second request (`jitDuplicates`).
    @Test func aMethodAskedForByTwoWorkersIsLoweredOnce() throws {
        let rt = try hotRuntime()
        let f1 = rt.method("f1:")
        #expect(rt.vm.jitAskForTest(f1) && rt.vm.jitAskForTest(f1))
        rt.compileAll()
        rt.vm.withWorldStopped {}
        print("hot twice bound=\(rt.vm.isNativeBound(f1)) \(rt.hotLine)")
        #expect(rt.counter(.nativeJitDuplicates) == 1 && rt.vm.nativeJitOwn?.methodsRead == 1)
        #expect(rt.counter(.nativeGroupsPublished) == 1 && rt.vm.isNativeBound(f1))
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// A method a worker asked for that dies before its facts are read (its
    /// frame returned, the method replaced and collected): its slot is
    /// cleared in the death's stop and the request is dropped as dead. With
    /// the request queued as a raw oop (`jitRequestNoSlot`: no slot, so no
    /// stop clears it) the compile thread reads the freed entry, and its
    /// check says so.
    func diesBeforeFacts(broken: Bool) throws -> (dead: UInt64, failures: UInt64, fired: Bool, messages: String) {
        let rt = try hotRuntime { c in c.nativeCompileSwitches.jitRequestNoSlot = broken }
        let f1 = rt.method("f1:")
        let hook = JitHook(.factsRequested, broken ? nil : f1) {
            rt.vm.replaceMethods([f1])
            rt.vm.collect()
        }
        hook.install(rt.vm)
        #expect(rt.vm.jitAskForTest(f1))
        rt.compileAll()
        rt.vm.withWorldStopped {}
        let r = (rt.counter(.nativeRequestsDead), rt.nativeVerifierFailures, hook.fired.load(ordering: .relaxed), rt.nativeMessages)
        print("hot dies-before-facts broken=\(broken) fired=\(r.2) dead=\(r.0) failures=\(r.1) \(rt.hotLine) messages=\(r.3.prefix(300))")
        rt.stop(verifyHeap: false)
        return r
    }

    @Test func aMethodThatDiesBetweenItsRequestAndItsFactsIsDropped() throws {
        let r = try diesBeforeFacts(broken: false)
        #expect(r.fired && r.dead >= 1 && r.failures == 0, "\(r.messages)")
    }

    @Test func aRequestWithNoSlotReadsAFreedEntry() throws {
        let r = try diesBeforeFacts(broken: true)
        #expect(r.fired && r.failures > 0 && r.messages.contains("holds no method"), "\(r.messages)")
    }

    /// `--jit hot` asks for nothing at the bind, and an install asks for
    /// nothing at once (it is ticked like any other method).
    @Test func hotAsksForNothingAtTheBindOrAtAnInstall() throws {
        let rt = try hotRuntime()
        rt.vm.replaceMethods([rt.method("f1:")])
        rt.vm.withWorldStopped {}
        print("hot nothing-at-bind requests=\(rt.vm.nativeReport?.requests ?? -1) atRunTime=\(rt.counter(.nativeRequestsAtRunTime)) live=\(rt.vm.nativeRequestSlotsLive)")
        #expect(rt.vm.nativeReport?.requests == 0 && rt.counter(.nativeRequestsAtRunTime) == 0 && rt.vm.nativeRequestSlotsLive == 0)
        rt.stop()
    }
}
