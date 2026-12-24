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

/// Part 3b: whether a method's name is a block's of class `cls`, or with
/// `Class>>selector` of that method only (the loader names a block
/// `Class>>selector[block]`).
func isBlockName(_ name: String, of cls: String) -> Bool {
    name.hasPrefix(cls.contains(">>") ? cls + "[" : cls + ">>") && name.hasSuffix("]")
}

/// A runtime over `src` with `--jit hot`: unit 0 holds the methods whose
/// selectors `atStart` names and (part 3b) the block methods of the classes
/// `blocksOf` names (`isBlockName`; bound at start, as a module file beside `--jit` is),
/// nothing is asked for at the bind.
func hotRuntime(_ src: String = retireSrc + hotSrc, atStart: [String] = [], blocksOf: [String] = [], ticks: Int = 64, calls: Int = 256, entry: Bool = true,
                batch: Int = 32, gatherUs: Int = 2000, thread: Bool = false, background: Int = 1, start: Bool = true,
                inline: Bool = NativeJitConfig.inlineByDefault, inlineFlags: UInt64 = 0,
                specialForms: Bool = NativeJitConfig.specialFormsByDefault,
                specialSends: Bool = NativeJitConfig.specialSendsByDefault,
                primForms: Bool = NativeJitConfig.primFormsByDefault,
                execForms: Bool = NativeJitConfig.execFormsByDefault,
                blocksWithMethod: Bool = NativeJitConfig.blocksWithMethodByDefault,
                allocForms: Bool = NativeJitConfig.allocFormsByDefault,
                allocPrims: Bool = NativeJitConfig.allocPrimsByDefault, stress: StressFlags = [],
                configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    let lib = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    let probe = try Runtime(src, background: 1, start: false, native: false)
    let im = probe.image
    let infos = im.nativeMethodInfos().filter { i in atStart.contains { i.name.hasSuffix(">>" + $0) } || blocksOf.contains { isBlockName(i.name, of: $0) } }
    let (unit0, owner, r) = AOTLowering.memory(infos, nilOop: im.nilObject.raw, trueOop: im.trueObject.raw, falseOop: im.falseObject.raw,
                                               specialSelectors: [:], options: CompileMode.all.options, library: lib)
    probe.stop(verifyHeap: false)
    guard let unit0 else { throw NativeTest.CompileError(description: "unit 0: \(r.message)") }
    let jit = try NativeTest.jitConfig(mode: "hot", batch: batch, ticks: ticks, calls: calls, entry: entry, gatherUs: gatherUs,
                                       inline: inline, inlineFlags: inlineFlags, specialForms: specialForms,
                                       specialSends: specialSends, primForms: primForms, execForms: execForms, blocksWithMethod: blocksWithMethod,
                                       allocForms: allocForms, allocPrims: allocPrims)
    return try Runtime(src, background: background, start: start, stress: stress, configure: { c in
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
        return "ticks=\(h.ticks) tickRequests=\(h.tickRequests) calls=\(h.calls) callRequests=\(h.callRequests) refused=\(h.refused) flushes=\(h.flushes) entryMisses=\(h.entryMisses) entered=\(h.entered) lineEvictions=\(h.lineEvictions) pastAsked=\(h.pastAsked) duplicates=\(counter(.nativeJitDuplicates)) \(jitLine)"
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
    /// (`callUntil:`, bound at start) leaves for is asked for where it
    /// leaves (calls: 16), compiled, and published while the loop runs. The
    /// loop runs until the test has seen the group published and a budget
    /// check after the publication, then the flag: the first tier's fixed
    /// 200 000 iterations of `callLoop:` ended in a release build before the
    /// compile thread's first batch (3 runs of 3, part3a/thin/before/). The
    /// wait has a ceiling under the terminate wait and fails with its own
    /// message.
    @Test func aMethodNativeCodeLeavesForIsAskedFor() throws {
        let rt = try hotRuntime(entrySrc, atStart: ["callUntil:"], ticks: 1 << 20, calls: 16, thread: true)
        let flag = rt.vm.newArray(1)
        let p = rt.spawn("callUntil:", [flag])
        let ceiling: Double = underThreadSanitizer ? 600 : 120
        if !eventually(ceiling, margin: "hot.calls.published", {
            rt.counter(.nativeGroupsPublished) > 0 && rt.counter(.nativeJitPublicationsSeen) > 0
        }) {
            Issue.record("leafOne: was not published and seen within \(ceiling) s: groups=\(rt.counter(.nativeGroupsPublished)) seen=\(rt.counter(.nativeJitPublicationsSeen))")
        }
        rt.spawn("raise:", [flag])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.calls.end")
        rt.vm.shutdown()
        let answer = rt.result(p)
        let leaf = rt.vm.isNativeBound(rt.method("leafOne:"))
        print("hot calls answer=\(answer) leafBound=\(leaf) nativeSends=\(rt.vm.nativeCounters.nativeSends) \(rt.hotLine)")
        #expect(answer > 0)
        #expect(rt.hot.calls > 0 && rt.hot.callRequests > 0 && rt.hot.tickRequests == 0, "no call asked for leafOne:")
        #expect(leaf, "leafOne: was not bound")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop(shutdown: false)
    }

    /// Part 3a's addition: a primitive method with no code (`klass`) that
    /// native code (`primUntil:`, bound at start) sends to runs its
    /// primitive in the VM and goes on at the send's resume point, so
    /// `nativeContinue` never counts it. `nativeSendSlow` counts the call
    /// (`jitPrimCallsTaken`), the worker asks, the method is bound, and
    /// native code then activates it natively (`nativePrimCalls`). Driven
    /// as `aMethodNativeCodeLeavesForIsAskedFor`: the loop runs until the
    /// publication was seen at a budget check, with a ceiling.
    @Test func aPrimitiveMethodNativeCodeCallsIsAskedFor() throws {
        let rt = try hotRuntime(primSrc, atStart: ["primUntil:"], ticks: 1 << 20, calls: 16, thread: true)
        let flag = rt.vm.newArray(1)
        let p = rt.spawn("primUntil:", [flag])
        let ceiling: Double = underThreadSanitizer ? 600 : 120
        if !eventually(ceiling, margin: "hot.primCalls.published", {
            rt.counter(.nativeGroupsPublished) > 0 && rt.counter(.nativeJitPublicationsSeen) > 0
        }) {
            Issue.record("klass was not published and seen within \(ceiling) s: groups=\(rt.counter(.nativeGroupsPublished)) seen=\(rt.counter(.nativeJitPublicationsSeen))")
        }
        rt.spawn("raise:", [flag])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.primCalls.end")
        rt.vm.shutdown()
        let answer = rt.result(p)
        let bound = rt.vm.isNativeBound(rt.method("klass"))
        let g = rt.vm.goOnCounters
        print("hot primCalls answer=\(answer) klassBound=\(bound) primCallsTaken=\(rt.hot.primCalls) nativePrimCalls=\(g.primCalls) sendSlowPrims=\(g.sendSlowPrims) \(rt.hotLine)")
        #expect(answer > 0)
        #expect(rt.hot.primCalls > 0 && rt.hot.callRequests > 0, "no call asked for klass")
        #expect(bound, "klass was not bound")
        #expect(g.primCalls > 0, "native code never activated klass natively")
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
        #expect(rt.counter(.nativeJitDuplicates) == 1 && rt.vm.nativeJitRecord?.methodsRead == 1)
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

// MARK: - the interpreter's entry (step 3)

/// `nil primUntil: flag` sends `klass` (primitive 5, `class`) until slot 1
/// of `flag` is not nil, answering the rounds.
let primSrc = jitSpinSrc + """

method UndefinedObject klass temps=0 prim=5
end
method UndefinedObject primUntil: temps=1
  push_int 0
  store_temp 1
again:
  push_temp 0
  push_int 1
  at
  is_nil
  jump_if_false done
  push_nil
  send klass 0
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump again
done:
  push_temp 1
  return_top
end
"""

/// `nil callUntil: flag` sends `leafOne:` until slot 1 of `flag` is not
/// nil, answering the last answer; `nil performLoop: n` and `nil
/// viaPerform: i` send `leafOne:` through `perform:with:` (primitive 87,
/// whose `send` runs inside the primitive: inside native code when the
/// sender is native); `nil stepped` steps itself into `plus:` (primitive
/// 158, as StepTokenTests).
let entrySrc = hotSrc + jitSpinSrc + """

method UndefinedObject callUntil: temps=1
  push_int 0
  store_temp 1
again:
  push_temp 0
  push_int 1
  at
  is_nil
  jump_if_false done
  push_nil
  push_temp 1
  send leafOne: 1
  store_temp 1
  jump again
done:
  push_temp 1
  return_top
end
method UndefinedObject perform:with: temps=0 prim=87
  push_nil
  return_top
end
method UndefinedObject viaPerform: temps=0
  push_nil
  push_lit #leafOne:
  push_temp 0
  send perform:with: 2
  return_top
end
method UndefinedObject performLoop: temps=2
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
  send viaPerform: 1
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
method Process primStep:frame: temps=0 prim=158
  push_nil
  return_top
end
method Process stopForDebugger temps=0
  push_self
  push_int 0
  push_nil
  send primStep:frame: 2
  return_top
end
method UndefinedObject plus: temps=0
  push_nil
  push_temp 0
  send leafOne: 1
  return_top
end
method UndefinedObject stepped temps=0
  push_nil
  send activeProcess 0
  push_int 1
  push_this_context
  send primStep:frame: 2
  pop
  push_nil
  push_int 40
  send plus: 1
  push_nil
  push_int 0
  send plus: 1
  add
  return_top
end
"""

/// The sum `callLoop:` and `performLoop:` answer for n.
func leafSum(_ n: Int64) -> Int64 { n * (n + 1) / 2 }

extension HotTests {
    /// An interpreted send to a bound method enters its code at pc 0
    /// (`callLoop:` interpreted, `leafOne:` bound at start; no tick asks for
    /// anything): the answer right, every send but the first few through
    /// the entry, the native verifier silent.
    @Test func anInterpretedSendToABoundMethodEntersItsCode() throws {
        let rt = try hotRuntime(entrySrc, atStart: ["leafOne:"], ticks: 1 << 20, calls: 65535)
        let p = rt.spawn("callLoop:", [Oop(smallInteger: 100_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.entry.end")
        rt.vm.withWorldStopped {}
        print("hot entry answer=\(rt.result(p)) entries=\(rt.vm.nativeCounters.entries) \(rt.hotLine)")
        #expect(rt.result(p) == leafSum(100_000))
        #expect(rt.hot.entered > 90_000 && rt.hot.entryMisses >= rt.hot.entered, "\(rt.hotLine)")
        #expect(rt.hot.enteredInsideNative == 0 && rt.hot.enteredWhileStepping == 0)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// Part 3b, step 0b: the same with a stop requested at every poll
    /// (`stopEveryPoll`), the configuration the hot random suites no longer
    /// assert entries in (their callers are compiled at a tick of one and a
    /// Process resumed after a stop is entered at the resume, so an
    /// interpreted send to a bound method is rare there). Here the caller
    /// stays interpreted and every stop flushes the caches: sends between
    /// stops miss and enter, and the stops are counted.
    @Test func anInterpretedSendEntersWithAStopAtEveryPoll() throws {
        let rt = try hotRuntime(entrySrc, atStart: ["leafOne:"], ticks: 1 << 20, calls: 65535) { c in c.stress = .stopEveryPoll }
        // Every poll is a stop: 2000 iterations took 437 s of 600 under the
        // sanitizer beside twelve loops and did not end in 120 s in the
        // loaded debug suite (the first tier, part3b/check/); 200 (about
        // 400 stops) in every build.
        let n: Int64 = 200
        let p = rt.spawn("callLoop:", [Oop(smallInteger: n)])
        rt.waitAllTerminated(600, margin: "hot.entryStopEveryPoll.end")
        rt.vm.withWorldStopped {}
        let stops = rt.vm.counters.stops
        print("hot entry stopEveryPoll answer=\(rt.result(p)) stops=\(stops) \(rt.hotLine)")
        #expect(rt.result(p) == leafSum(n))
        #expect(stops > 10 && rt.hot.entered > 0 && rt.hot.enteredInsideNative == 0, "stops=\(stops) \(rt.hotLine)")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// The entry off (`KAJO_JIT_ENTRY=0`, here the configuration's `entry`):
    /// the same program runs with no entry and no entry miss, through the
    /// interpreter's own cache.
    @Test func withTheEntryOffNothingEnters() throws {
        let rt = try hotRuntime(entrySrc, atStart: ["leafOne:"], ticks: 1 << 20, calls: 65535, entry: false)
        let p = rt.spawn("callLoop:", [Oop(smallInteger: 100_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.entryOff.end")
        rt.vm.withWorldStopped {}
        print("hot entry-off answer=\(rt.result(p)) entries=\(rt.vm.nativeCounters.entries) \(rt.hotLine)")
        #expect(rt.result(p) == leafSum(100_000))
        let h = rt.hot
        #expect(h.entered == 0 && h.entryMisses == 0 && h.declinedInNative == 0 && h.declinedOther == 0 && h.declinedNoResume == 0)
        rt.stop()
    }

    /// Inside native code's slow paths the miss answers the method and the
    /// send activates it inline (`viaPerform:` bound: its `perform:with:`
    /// runs in VT_INVOKE, whose `send` misses for `leafOne:`, bound):
    /// `declinedInNative` counts them, no entry is decided there. The broken
    /// variant `jitEntryInsideNative` decides the entry inside the wrapper,
    /// and its own count says so (the driver then enters the frame at pc 0,
    /// so the program's answer stays right: the variant shows as the
    /// count).
    func insideNative(broken: Bool) throws -> NativeJitWorkerCounters {
        let rt = try hotRuntime(entrySrc, atStart: ["leafOne:", "viaPerform:", "perform:with:"], ticks: 1 << 20, calls: 65535) { c in
            c.nativeCompileSwitches.jitEntryInsideNative = broken
        }
        let p = rt.spawn("performLoop:", [Oop(smallInteger: 20_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.inNative.end")
        rt.vm.withWorldStopped {}
        print("hot in-native broken=\(broken) answer=\(rt.result(p)) \(rt.hotLine)")
        #expect(rt.result(p) == leafSum(20_000))
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        let h = rt.hot
        rt.stop()
        return h
    }

    @Test func insideNativeCodeTheSendActivatesInline() throws {
        let h = try insideNative(broken: false)
        #expect(h.declinedInNative > 0 && h.enteredInsideNative == 0 && h.entered > 0, "\(h)")
    }

    @Test func theBrokenEntryInsideNativeCodeIsCounted() throws {
        let h = try insideNative(broken: true)
        #expect(h.enteredInsideNative > 0, "the broken variant decided no entry inside native code: \(h)")
    }

    /// A method bound while a worker holds it in its lookup cache is
    /// entered after the worker's next budget check (the flush after a
    /// publication). `callUntil:` interpreted sends `leafOne:`, unbound and
    /// in the worker's cache; `leafOne:` is then compiled and published
    /// (the test's own steps); a second publication's sighting says a
    /// budget check came after the first; then the flag. The broken variant
    /// `jitNoFlushAfterPublication` never flushes: nothing enters (no stop
    /// runs meanwhile, which would flush).
    func boundWhileCached(broken: Bool) throws -> (answer: Int64, h: NativeJitWorkerCounters, seen: UInt64) {
        let rt = try hotRuntime(entrySrc, ticks: 1 << 20, calls: 65535) { c in c.nativeCompileSwitches.jitNoFlushAfterPublication = broken }
        let flag = rt.vm.newArray(1)
        let p = rt.spawn("callUntil:", [flag])
        _ = eventually(60, margin: "hot.cached.running") { rt.vm.liveProcessCount > 0 }
        usleep(5000)
        #expect(rt.vm.jitAskForTest(rt.method("leafOne:")))
        rt.compileAll()
        let bound = eventually(underThreadSanitizer ? 600 : 120, margin: "hot.cached.seen1") { rt.counter(.nativeJitPublicationsSeen) >= 1 }
        #expect(rt.vm.jitAskForTest(rt.method("plus:")))
        rt.compileAll()
        let again = eventually(underThreadSanitizer ? 600 : 120, margin: "hot.cached.seen2") { rt.counter(.nativeJitPublicationsSeen) >= 2 }
        rt.spawn("raise:", [flag])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.cached.end")
        rt.vm.withWorldStopped {}
        let r = (rt.result(p), rt.hot, rt.counter(.nativeJitPublicationsSeen))
        print("hot bound-while-cached broken=\(broken) seen=\(bound) \(again) answer=\(r.0) \(rt.hotLine)")
        #expect(bound && again)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
        return r
    }

    @Test func aMethodBoundWhileCachedIsEnteredAfterTheNextBudgetCheck() throws {
        let r = try boundWhileCached(broken: false)
        #expect(r.answer > 0 && r.h.flushes >= 1 && r.h.entered > 0, "\(r.h)")
    }

    @Test func withoutTheFlushABoundMethodInTheCacheIsNeverEntered() throws {
        let r = try boundWhileCached(broken: true)
        #expect(r.answer > 0 && r.h.flushes == 0 && r.h.entered == 0, "\(r.h)")
    }

    /// A stepped Process never enters (rule 11): stepping into a bound
    /// method (`plus:`, bound at start, whose send of `leafOne:` is a poll)
    /// stops in its frame as interpreted stepping does (the same step stops
    /// as with no native code). The
    /// broken variant `jitEntryIgnoresStepping` decides the entry while the
    /// Process steps; the driver refuses it again (rule 11 is the driver's
    /// too), so it shows as its count.
    func steppedEntry(broken: Bool, native: Bool = true) throws -> (answer: Int64, stepStops: UInt64, h: NativeJitWorkerCounters) {
        let rt = native
            ? try hotRuntime(entrySrc, atStart: ["plus:"], ticks: 1 << 20, calls: 65535) { c in c.nativeCompileSwitches.jitEntryIgnoresStepping = broken }
            : try Runtime(entrySrc, background: 1, native: false)
        let p = rt.spawn("stepped")
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.stepped.end")
        rt.vm.withWorldStopped {}
        let r = (rt.result(p), rt.vm.counters[.stepStops], rt.hot)
        print("hot stepped native=\(native) broken=\(broken) answer=\(r.0) stepStops=\(r.1) \(rt.hotLine)")
        rt.stop()
        return r
    }

    @Test func aSteppedProcessNeverEntersAndStepsIntoTheBoundMethodsFrame() throws {
        let plain = try steppedEntry(broken: false, native: false)
        let r = try steppedEntry(broken: false)
        #expect(r.answer == 42 && plain.answer == 42)
        // The first send of `plus:` is made while the Process steps (into:
        // its stop comes at the poll inside `plus:`); the second after the
        // step ended, and enters.
        #expect(r.h.declinedStepping > 0 && r.h.enteredWhileStepping == 0, "\(r.h)")
        #expect(r.stepStops == plain.stepStops && r.stepStops > 0, "step stops \(r.stepStops), interpreted \(plain.stepStops)")
    }

    @Test func theBrokenEntryWhileSteppingIsCounted() throws {
        let r = try steppedEntry(broken: true)
        #expect(r.answer == 42 && r.h.enteredWhileStepping > 0, "\(r.h)")
    }

    /// A terminate waiting for the worker's next budget check: the entries
    /// in between are declined (`declinedInterrupt`), so the Process goes
    /// no further into native code. Repeated until one round sees the window
    /// (a terminate set just before a budget check leaves none).
    @Test func aPendingTerminateDeclinesTheEntry() throws {
        var declined: UInt64 = 0
        for round in 0..<10 where declined == 0 {
            let rt = try hotRuntime(entrySrc, atStart: ["leafOne:"], ticks: 1 << 20, calls: 65535)
            let flag = rt.vm.newArray(1)
            let p = rt.spawn("callUntil:", [flag])
            _ = eventually(60, margin: "hot.terminate.running") { rt.vm.liveProcessCount > 0 }
            usleep(2000)
            rt.vm.terminate(p)
            rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.terminate.end")
            rt.vm.withWorldStopped {}
            declined = rt.hot.declinedInterrupt
            print("hot terminate round=\(round) state=\(rt.state(p)) \(rt.hotLine) declinedInterrupt=\(declined)")
            rt.stop()
        }
        #expect(declined > 0)
    }

    /// The line read again after the activation: a test's hook between the
    /// activation and the entry's checks unbinds `leafOne:` in a stop (the
    /// tests' seam, as a death would); the entry finds no resume point and
    /// the frame runs interpreted, the answer right.
    @Test func aMethodUnboundBetweenTheMissAndTheEntryRunsInterpreted() throws {
        let rt = try hotRuntime(entrySrc, atStart: ["leafOne:"], ticks: 1 << 20, calls: 65535, start: false)
        let leaf = rt.method("leafOne:")
        let box = EntryHookBox(rt.vm, leaf)
        box.install()
        rt.start()
        let p = rt.spawn("callLoop:", [Oop(smallInteger: 1000)])
        if eventually(underThreadSanitizer ? 600 : 120, margin: "hot.unbound.inside", { box.inside.load(ordering: .acquiring) }) {
            _ = rt.vm.unbindNativeForTest([leaf])
        }
        box.release.store(true, ordering: .releasing)
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.unbound.end")
        rt.vm.setNativeWrapperHook(nil)
        rt.vm.withWorldStopped {}
        print("hot unbound-at-entry fired=\(box.fired.load(ordering: .relaxed)) answer=\(rt.result(p)) bound=\(rt.vm.isNativeBound(leaf)) \(rt.hotLine)")
        #expect(box.fired.load(ordering: .relaxed) && rt.result(p) == leafSum(1000))
        #expect(rt.hot.declinedNoResume >= 1 && !rt.vm.isNativeBound(leaf), "\(rt.hotLine)")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// `perform:` from interpreted code of a bound method: `isSelectorOf`
    /// takes the plain lookup (the method, never the entry's 0), and the
    /// `send` inside the primitive enters (`performLoop:` and `viaPerform:`
    /// interpreted, `leafOne:` bound).
    @Test func aPerformFromInterpretedCodeFindsTheBoundMethodAndEntersIt() throws {
        let rt = try hotRuntime(entrySrc, atStart: ["leafOne:"], ticks: 1 << 20, calls: 65535)
        let p = rt.spawn("performLoop:", [Oop(smallInteger: 20_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "hot.perform.end")
        rt.vm.withWorldStopped {}
        print("hot perform answer=\(rt.result(p)) \(rt.hotLine)")
        #expect(rt.result(p) == leafSum(20_000) && rt.hot.entered > 0)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// A module made for interface version 3 (`W_CACHE` the interpreter's
    /// cache) is refused whole by this VM, and the program runs interpreted.
    @Test func aModuleOfInterfaceVersion3IsRefused() throws {
        #expect(nativeFormatVersion == 9)  // 6 since inlined sends, part 2; 7 and 8 since part 3, 9 since part 4
        let module = try moduleLowered(from: hotSrc, editingFacts: editingConstant("FORMAT_VERSION") { _ in 3 })
        let rt = try Runtime(hotSrc, background: 1, native: false, module: module)
        let r = try #require(rt.vm.nativeReport)
        print("hot version3: refused=\(r.refused ?? "-") bound=\(r.bound)")
        #expect(r.refused?.contains("interface version 3") == true && r.bound == 0, "\(r)")
        let p = rt.spawn("callLoop:", [Oop(smallInteger: 100)])
        #expect(rt.waitAllTerminated())
        #expect(rt.result(p) == leafSum(100))
        rt.stop()
    }
}

/// The entry's test hook: at the first entry of `leafOne:`, worker 1 is held
/// (parking for any stop, its registers saved) until the test, which unbinds
/// the method in a stop meanwhile, releases it.
final class EntryHookBox: @unchecked Sendable {
    let vm: VM
    let method: Oop
    /// The hook's kind it acts at (part 3b: `jitBlockEntryHookKind` too).
    let kind: Int32
    let inside = Atomic<Bool>(false)
    let release = Atomic<Bool>(false)
    let fired = Atomic<Bool>(false)
    let cell = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    init(_ vm: VM, _ method: Oop, kind: Int32 = jitEntryHookKind) {
        self.vm = vm
        self.method = method
        self.kind = kind
    }
    deinit { cell.deallocate() }
    func at(_ kind: Int32, _ m: UInt64) {
        guard kind == self.kind, m == method.raw, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        inside.store(true, ordering: .releasing)
        let t0 = now()
        let bound: UInt64 = underThreadSanitizer ? 600_000_000_000 : 120_000_000_000
        while !release.load(ordering: .acquiring) && now() &- t0 < bound {
            if !vm.parkIfStopRequested(worker: 1) { usleep(100) }
        }
    }
    func install() {
        var hook = unsafe NativeWrapperHook()
        unsafe hook.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.at = { ctx, kind, m in unsafe Unmanaged<EntryHookBox>.fromOpaque(ctx!).takeUnretainedValue().at(kind, m) }
        unsafe cell.initialize(to: hook)
        vm.setNativeWrapperHook(cell)
    }
}
