import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// The native tier, compiling in the process, part 2c
// (docs/modules/native-tier-compile.md, "Part 2c: the compile thread"; the
// model: docs/models/native-tier.md, "Part 2c of the compiling module"): a
// thread of the VM reads methods' facts from the running heap, lowers a
// batch into memory, registers it as a unit made at run time in a span of
// the one resume table, and publishes each group by the core's steps. Most
// tests drive the thread's steps on their own thread (`compileNativeNext`,
// no compile thread runs) so that a hook at the publisher's points runs
// where the test is; the rest run the thread. ThreadSanitizer sees the
// Swift side: the facts' reads, the slots, the units' registration and the
// spans; not the lowering (Rust) nor the code.

/// A runtime over `src` with the compile thread's configuration: unit 0 a
/// batch of no method, compiled first (its owner the VM's), every method of
/// the image asked for at the bind.
func jitRuntime(_ src: String = retireSrc, batch: Int = 32, region: CodeRegion? = nil, thread: Bool = false, background: Int = 1,
                start: Bool = true, holdUs: Int = 0, configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    let lib = try #require(NativeTest.lowerLibrary, "scripts/lower-build.sh")
    let probe = try Runtime(src, background: 1, start: false, native: false)
    let im = probe.image
    let (unit0, owner, r) = AOTLowering.memory([], nilOop: im.nilObject.raw, trueOop: im.trueObject.raw, falseOop: im.falseObject.raw,
                                               specialSelectors: [:], options: CompileMode.all.options, region: region, library: lib)
    probe.stop(verifyHeap: false)
    guard let unit0 else { throw NativeTest.CompileError(description: "unit 0: \(r.message)") }
    let jit = try NativeTest.jitConfig(batch: batch, region: region, holdUs: holdUs)
    return try Runtime(src, background: background, start: start, configure: { c in
        c.nativeCodeOwner = owner
        c.nativeJit = jit
        c.nativePublisherThread = thread
        configure(&c)
    }, native: false, module: unit0)
}

extension Runtime {
    /// Every batch the compile thread's steps have now (no thread runs).
    func compileAll() { while vm.compileNativeNext() {} }

    /// The compile thread's counters on one line.
    var jitLine: String {
        let o = vm.nativeJitOwn
        return "batches=\(o?.batches ?? 0) read=\(o?.methodsRead ?? 0) lowered=\(o?.lowered ?? 0) unpublished=\(o?.unpublished ?? 0) spans=\(o?.spans.given ?? 0) givenBack=\(o?.spans.givenBack ?? 0) high=\(o?.spans.high ?? 0) stopped=\(o?.stopped ?? "-") units=\(vm.nativeUnitCount) published=\(counter(.nativeGroupsPublished)) dead=\(counter(.nativeRequestsDead)) dropped=\(counter(.nativeRequestsDropped)) alreadyBound=\(counter(.nativeRequestsAlreadyBound)) registered=\(counter(.nativeUnitsRegistered)) retired=\(counter(.nativeUnitsRetired)) released=\(counter(.nativeRangesReleased)) atRunTime=\(counter(.nativeRequestsAtRunTime)) failures=\(nativeVerifierFailures)"
    }
}

/// A hook at the publisher's points for the compile thread's tests: at
/// `point` for method `target`, once, `body` runs (outside participation).
final class JitHook: @unchecked Sendable {
    let point: NativePublishPoint
    /// nil: any method.
    let target: UInt64?
    let body: () -> Void
    let fired = Atomic<Bool>(false)
    /// Calls to let pass first.
    let skip: Int
    var seen = 0
    init(_ point: NativePublishPoint, _ target: Oop?, skip: Int = 0, body: @escaping () -> Void) {
        self.point = point
        self.target = target?.raw
        self.skip = skip
        self.body = body
    }
    func at(_ p: Int32, _ m: UInt64) {
        guard p == point.rawValue, target == nil || m == target, !fired.load(ordering: .relaxed) else { return }
        seen += 1
        guard seen > skip else { return }
        fired.store(true, ordering: .relaxed)
        body()
    }
    func install(_ vm: VM) {
        var hook = unsafe NativePublishHook()
        unsafe hook.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.at = { ctx, point, m in unsafe Unmanaged<JitHook>.fromOpaque(ctx!).takeUnretainedValue().at(point, m) }
        vm.setNativePublishHook(hook)
    }
}

/// Part 3a, step 0a: `nil spinUntil: flag` sends `pid:` until slot 1 of the
/// Array `flag` is not nil and answers the rounds; `nil raise: flag` sets it.
let jitSpinSrc = """

method UndefinedObject spinUntil: temps=1
  push_int 0
  store_temp 1
again:
  push_temp 0
  push_int 1
  at
  is_nil
  jump_if_false done
  push_nil
  push_nil
  send pid: 1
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
method UndefinedObject raise: temps=0
  push_temp 0
  push_int 1
  push_int 1
  at_put
  return_top
end
"""

@Suite struct JitTests {
    // MARK: - the facts from the running heap

    /// The facts the compile thread reads from a running heap equal the
    /// facts `kajo aot` reads from the image, for every method (blocks too),
    /// but the name, which the reader leaves (it reads no Symbol's or class's
    /// body: those may be relocated).
    @Test func theLiveFactsAreTheImagesFacts() throws {
        let rt = try Runtime(retireSrc + kernel("closures"), background: 1, start: false, native: false)
        defer { rt.stop(verifyHeap: false) }
        let file = rt.image.nativeMethodInfos()
        var same = 0, differ: [String] = []
        rt.vm.inspect { om in
            for f in file {
                guard let l = liveNativeMethodInfo(om, Oop(raw: f.oop)) else { differ.append("\(f.name): unreadable"); continue }
                let a = nativeFactsText([f], nilOop: 1, trueOop: 2, falseOop: 3).replacingOccurrences(of: " " + f.name.map { $0.isWhitespace ? "_" : $0 }.reduce("") { $0 + String($1) } + "\n", with: " X\n")
                let b = nativeFactsText([l], nilOop: 1, trueOop: 2, falseOop: 3).replacingOccurrences(of: " m\(f.oop)\n", with: " X\n")
                if a == b { same += 1 } else { differ.append(f.name) }
            }
        }
        print("jit live-facts methods=\(file.count) same=\(same) differ=\(differ.count) \(differ.prefix(4))")
        #expect(same == file.count && file.count > 20, "\(differ.prefix(8))")
    }

    /// The span allocator: first fit, the high-water mark, neighbours merged,
    /// a tail at the high-water mark given back to it.
    @Test func theSpanAllocatorTakesFirstFitAndMerges() {
        var s = NativeSpans()
        let a = s.take(10, capacity: 100), b = s.take(10, capacity: 100), c = s.take(10, capacity: 100)
        #expect((a, b, c) == (0, 10, 20) && s.high == 30)
        s.give(10, 10)
        #expect(s.take(4, capacity: 100) == 10 && s.free.count == 1 && s.free[0].base == 14)
        s.give(0, 10)
        s.give(10, 4)
        #expect(s.free.count == 1 && s.free[0].base == 0 && s.free[0].count == 20, "\(s.free)")
        s.give(20, 10)
        #expect(s.free.isEmpty && s.high == 0, "the whole table back: \(s.free) high \(s.high)")
        #expect(s.take(101, capacity: 100) == nil)
    }

    // MARK: - compiled while the program runs

    /// The ring under the compile thread's steps while a Process runs it:
    /// every method lowered into units made at run time and published while a
    /// worker ran, the answers right, the native verifier silent.
    ///
    /// Part 3a, step 0a: the Process spins until the test raises its flag
    /// after the last batch (`spinUntil:`), not for a fixed count: twenty
    /// million rounds of `loopP:` took 39 s plain and 512 of the 600 s bound
    /// under the loaded sanitizer (part 2c's tier). `whileRunning` is
    /// asserted, not only printed.
    @Test func methodsAreCompiledAndPublishedWhileAProcessRunsThem() throws {
        let rt = try jitRuntime(retireSrc + jitSpinSrc, batch: 8)
        let flag = rt.vm.newArray(1)
        let p = rt.spawn("spinUntil:", [flag])
        // The Process runs before the first batch: a publication while a worker
        // is inside the VM.
        _ = eventually(60, margin: "jit.running") { rt.vm.liveProcessCount > 0 }
        usleep(2000)
        rt.compileAll()
        let whileRunning = rt.counter(.nativePublishedWhileRunning)
        rt.spawn("raise:", [flag])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "jit.running.end")
        let answer = rt.result(p)
        rt.vm.withWorldStopped {}
        print("jit running answer=\(answer) whileRunning=\(whileRunning) \(rt.jitLine)")
        #expect(answer > 0)
        #expect(whileRunning > 0, "no group was published while the Process ran")
        #expect(rt.counter(.nativeGroupsPublished) > 0 && rt.counter(.nativeUnitsRegistered) > 1)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// The compile thread itself (its loop, its waits), several workers: the
    /// ring answers right, every bind request ends published or dropped, the
    /// thread waits untimed once its queue is empty and ends at the shutdown.
    @Test func theCompileThreadCompilesWhileWorkersRun() throws {
        let rt = try jitRuntime(batch: 16, thread: true, background: 3)
        var ps: [Oop] = []
        for _ in 0..<4 { ps.append(rt.spawn("loopP:", [Oop(smallInteger: 2_000_000)])) }
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "jit.thread.end")
        let ok = eventually(underThreadSanitizer ? 600 : 120, margin: "jit.thread.published") {
            rt.counter(.nativeGroupsPublished) + rt.counter(.nativeRequestsAlreadyBound) + rt.counter(.nativeRequestsDead) > 0
        }
        rt.vm.shutdown()
        print("jit thread ok=\(ok) answers=\(ps.map { rt.result($0) }) \(rt.jitLine)")
        for p in ps { #expect(rt.result(p) == 2_000_000) }
        #expect(rt.counter(.nativeGroupsPublished) > 0 && rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop(shutdown: false)
    }

    // MARK: - the forcing tests

    /// A method forwarded between its facts' reading and its publication: the
    /// request follows the forward, and the comparison drops it (the other
    /// method's content is not the group's); without the comparison
    /// (`publishWithoutRecheck`) the forwarded-to method is bound to code of
    /// the old content and the verifier says so.
    func forwardAfterLowering(broken: Bool) throws -> (dropped: UInt64, failures: UInt64, fired: Bool, messages: String) {
        let rt = try jitRuntime(batch: 64) { c in c.testSwitches.publishWithoutRecheck = broken }
        let f1 = rt.method("f1:"), f4 = rt.method("f4:")
        let hook = JitHook(.lowered, f1) { _ = rt.vm.forwardMethods([f1], to: [f4]) }
        hook.install(rt.vm)
        rt.compileAll()
        rt.vm.withWorldStopped {}
        let r = (rt.counter(.nativeRequestsDropped), rt.nativeVerifierFailures, hook.fired.load(ordering: .relaxed), rt.nativeMessages)
        print("jit forward-after-lowering broken=\(broken) fired=\(r.2) dropped=\(r.0) failures=\(r.1) \(rt.jitLine) messages=\(r.3.prefix(300))")
        rt.stop(verifyHeap: false)
        return r
    }

    @Test func aMethodForwardedAfterItsFactsWereReadIsDroppedNeverBoundToOldContent() throws {
        let r = try forwardAfterLowering(broken: false)
        #expect(r.fired && r.dropped >= 1 && r.failures == 0, "\(r.messages)")
    }

    @Test func withoutTheComparisonTheForwardedMethodIsBoundToOldContent() throws {
        let r = try forwardAfterLowering(broken: true)
        #expect(r.fired && r.failures > 0, "\(r.messages)")
    }

    /// A method that dies while its batch is lowered: its slot is cleared in
    /// the death's stop and the publication drops it as dead; nothing is bound
    /// for it. Its copy (an install) is a request of its own, compiled later.
    @Test func aMethodThatDiesWhileItsBatchIsLoweredIsDroppedAsDead() throws {
        let rt = try jitRuntime(batch: 64)
        let f1 = rt.method("f1:")
        let hook = JitHook(.lowered, f1) {
            rt.vm.replaceMethods([f1])
            rt.vm.collect()
        }
        hook.install(rt.vm)
        rt.compileAll()
        rt.vm.withWorldStopped {}
        let bound = rt.vm.nativeBoundCount
        print("jit death-while-lowered fired=\(hook.fired.load(ordering: .relaxed)) bound=\(bound) \(rt.jitLine)")
        #expect(hook.fired.load(ordering: .relaxed) && rt.counter(.nativeRequestsDead) >= 1)
        #expect(rt.counter(.nativeRequestsAtRunTime) >= 1, "the copy's install asked for it")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// The facts read inside a participation: a method replaced and collected
    /// between the batch's taking and the facts' reading is found dead (its
    /// slot cleared). With the facts read outside one (`jitFactsReadOutside`)
    /// the thread reads the freed entry, and its check says so. A data race by
    /// construction (the freed entry read while the world may run): skipped
    /// under the sanitizer, as the house's rule for such variants says.
    func factsAfterDeath(broken: Bool) throws -> (dead: UInt64, failures: UInt64, fired: Bool, messages: String) {
        let rt = try jitRuntime(batch: 64) { c in c.nativeCompileSwitches.jitFactsReadOutside = broken }
        let f1 = rt.method("f1:")
        let hook = JitHook(.factsRequested, f1) {
            rt.vm.replaceMethods([f1])
            rt.vm.collect()
        }
        hook.install(rt.vm)
        rt.compileAll()
        rt.vm.withWorldStopped {}
        let r = (rt.counter(.nativeRequestsDead), rt.nativeVerifierFailures, hook.fired.load(ordering: .relaxed), rt.nativeMessages)
        print("jit facts-after-death broken=\(broken) fired=\(r.2) dead=\(r.0) failures=\(r.1) \(rt.jitLine) messages=\(r.3.prefix(300))")
        rt.stop(verifyHeap: false)
        return r
    }

    @Test func aMethodThatDiesBeforeItsFactsAreReadIsFoundDead() throws {
        let r = try factsAfterDeath(broken: false)
        #expect(r.fired && r.dead >= 1 && r.failures == 0, "\(r.messages)")
    }

    @Test(.enabled(if: !underThreadSanitizer))
    func withTheFactsReadOutsideTheCompileThreadReadsAFreedEntry() throws {
        let r = try factsAfterDeath(broken: true)
        #expect(r.fired && r.failures > 0 && r.messages.contains("holds no method"), "\(r.messages)")
    }

    /// The group's line before its unit is registered (`publishLineBeforeUnit`
    /// for a unit made at run time): a stop between the two (the test's, at
    /// the point `lined`) finds a bound line naming a group of no registered
    /// unit. In order, the unit is registered before its first line.
    func lineBeforeUnit(broken: Bool) throws -> (failures: UInt64, messages: String) {
        let rt = try jitRuntime(batch: 64) { c in c.testSwitches.publishLineBeforeUnit = broken }
        // At the first group of a unit, the only one whose line comes before
        // its unit in the broken order.
        let hook = JitHook(.lined, nil) { rt.vm.withWorldStopped {} }
        hook.install(rt.vm)
        rt.compileAll()
        rt.vm.withWorldStopped {}
        let r = (rt.nativeVerifierFailures, rt.nativeMessages)
        print("jit line-before-unit broken=\(broken) failures=\(r.0) \(rt.jitLine) messages=\(r.1.prefix(300))")
        rt.stop(verifyHeap: false)
        return r
    }

    @Test func aUnitMadeAtRunTimeIsRegisteredBeforeItsFirstLine() throws {
        #expect(try lineBeforeUnit(broken: false).failures == 0)
    }

    @Test func withTheLineBeforeTheUnitAStopSeesAGroupOfNoRegisteredUnit() throws {
        let r = try lineBeforeUnit(broken: true)
        #expect(r.failures > 0 && r.messages.contains("no registered unit"), "\(r.messages)")
    }

    /// A unit none of whose groups was published is never registered: its
    /// slot is not used and its span goes back at once (a batch of one method
    /// that dies while it is lowered).
    @Test func aUnitWithNoGroupPublishedIsNeverRegistered() throws {
        let rt = try jitRuntime(batch: 1)
        let f1 = rt.method("f1:")
        let hook = JitHook(.lowered, f1) {
            rt.vm.replaceMethods([f1])
            rt.vm.collect()
        }
        hook.install(rt.vm)
        rt.compileAll()
        rt.vm.withWorldStopped {}
        let o = rt.vm.nativeJitOwn
        print("jit unpublished \(rt.jitLine)")
        #expect(hook.fired.load(ordering: .relaxed) && (o?.unpublished ?? 0) == 1)
        #expect(rt.vm.nativeUnitCount == 1 + Int(rt.counter(.nativeUnitsRegistered)), "no slot taken by the unpublished unit")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// A unit made at run time that retires while its batch is still
    /// being published: after its first two groups, both are unbound in a
    /// stop and the unit retires there. The batch's later requests go back
    /// to the queue and into a later unit. Found by the
    /// random programs that replace methods under `stopEveryPoll`. With
    /// `jitPublishIntoRetired` f1: is published into the retired unit and
    /// the verifier says so.
    func retiredMidBatch(broken: Bool) throws -> (deferred: UInt64, failures: UInt64, fired: Bool, messages: String) {
        let rt = try jitRuntime(batch: 64) { c in c.nativeCompileSwitches.jitPublishIntoRetired = broken }
        // At the third method of the first batch to be published, every
        // group published so far is unbound in a stop (the tests' seam, as
        // a death would), so the batch's unit retires there.
        let all = rt.image.nativeMethodInfos().map { Oop(raw: $0.oop) }
        let hook = JitHook(.lowered, nil, skip: 2) { _ = rt.vm.unbindNativeForTest(all) }
        hook.install(rt.vm)
        rt.compileAll()
        rt.vm.withWorldStopped {}
        let r = (rt.counter(.nativeRequestsDeferred), rt.nativeVerifierFailures, hook.fired.load(ordering: .relaxed), rt.nativeMessages)
        print("jit retired-mid-batch broken=\(broken) fired=\(r.2) deferred=\(r.0) failures=\(r.1) \(rt.jitLine) messages=\(r.3.prefix(300))")
        rt.stop(verifyHeap: false)
        return r
    }

    @Test func aUnitThatRetiresMidBatchSendsItsLaterRequestsToALaterUnit() throws {
        let r = try retiredMidBatch(broken: false)
        #expect(r.fired && r.failures == 0, "\(r.messages)")
        // Part 3a, step 0b: the count it prints is what it shows.
        #expect(r.deferred > 0, "no later request of the batch went back to the queue")
    }

    @Test func publishedIntoItsRetiredUnitALineNamesARetiredGroup() throws {
        let r = try retiredMidBatch(broken: true)
        #expect(r.fired && r.failures > 0, "\(r.messages)")
    }

    /// Part 3a, step 0c: a later unit takes a retired unit's span. Every
    /// group is unbound in a stop (the tests' seam, as a death would), so
    /// every unit retires; an install asks for a copy of f1:, and the
    /// compile thread's next step gives the retired spans back (no worker is
    /// inside native code) and lowers the copy into one of them
    /// (`nativeSpansReused`, on the run line).
    @Test func aRetiredUnitsSpanIsTakenByALaterUnit() throws {
        let rt = try jitRuntime(batch: 8)
        rt.compileAll()
        let all = rt.image.nativeMethodInfos().map { Oop(raw: $0.oop) }
        _ = rt.vm.unbindNativeForTest(all)
        let retired = rt.counter(.nativeUnitsRetired)
        rt.vm.replaceMethods([rt.method("f1:")])
        rt.compileAll()
        rt.vm.withWorldStopped {}
        print("jit span-reused retired=\(retired) reused=\(rt.counter(.nativeSpansReused)) \(rt.jitLine)")
        #expect(retired > 0 && rt.counter(.nativeSpansReused) >= 1)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    // MARK: - a retired unit's span while a worker is inside it

    /// The ring's primitive method `pid:` in a unit of its own (batches of
    /// one), a worker inside its activation's wrapper (VT_INVOKE, through the
    /// primitive helper); `pid:` is forwarded to a copy, so its unit retires
    /// in that stop with the worker inside. The compile thread's step then
    /// compiles the copy: its span is not the retired unit's while the worker
    /// is inside (the code epoch), and the retired span goes back only after
    /// the worker left. With `nativeReuseWithoutCodeEpoch` the span goes back
    /// at once and the verifier's reuse check fails.
    func spanWhileInside(broken: Bool) throws -> (releasedInside: UInt64, releasedAfter: UInt64, failures: UInt64, answer: Int64, messages: String) {
        let rt = try jitRuntime(batch: 1, background: 1) { c in
            c.sliceNs = 1_000_000_000
            c.nativeTestSwitches.nativeReuseWithoutCodeEpoch = broken
        }
        rt.compileAll()
        let target = rt.method("pid:")
        let box = InsideWrapper(vm: rt.vm, kind: .invoke, target: target)
        let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        defer { hook.deallocate() }
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
        unsafe hook.pointee.at = { ctx, k, m in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
        rt.vm.setNativeWrapperHook(hook)
        let p = rt.spawn("loopP:", [Oop(smallInteger: 5000)])
        var releasedInside: UInt64 = 0
        let bound = underThreadSanitizer ? 600.0 : 120.0
        if eventually(bound, margin: "jit.inside") { box.inside.load(ordering: .acquiring) } {
            let copy = rt.vm.replaceMethods([target])
            #expect(rt.vm.forwardMethods([target], to: copy))
            rt.compileAll()
            releasedInside = rt.counter(.nativeRangesReleased)
            box.release.store(true, ordering: .releasing)
        } else {
            Issue.record("the hook never fired: \(rt.jitLine)")
        }
        rt.waitAllTerminated(bound, margin: "jit.inside.end")
        let answer = rt.result(p)
        rt.vm.setNativeWrapperHook(nil)
        _ = eventually(bound, margin: "jit.inside.released") { rt.vm.serviceNativeRetired(); return rt.counter(.nativeRangesReleased) > 0 }
        rt.vm.withWorldStopped {}
        let r = (releasedInside, rt.counter(.nativeRangesReleased), rt.nativeVerifierFailures, answer, rt.nativeMessages)
        print("jit span-inside broken=\(broken) releasedInside=\(r.0) releasedAfter=\(r.1) answer=\(r.3) \(rt.jitLine) messages=\(r.4.prefix(300))")
        rt.stop(verifyHeap: false)
        return r
    }

    @Test func aRetiredUnitsSpanIsNotGivenBackWhileAWorkerIsInsideIt() throws {
        let r = try spanWhileInside(broken: false)
        #expect(r.answer == 5000 && r.releasedInside == 0 && r.releasedAfter >= 1 && r.failures == 0, "\(r.messages)")
    }

    @Test func withoutTheCodeEpochARetiredUnitsSpanIsGivenBackUnderAWorkerInside() throws {
        let r = try spanWhileInside(broken: true)
        #expect(r.releasedInside >= 1 && r.failures > 0, "\(r.messages)")
    }

    // MARK: - the region, several VMs, the VM's end

    /// A region that holds unit 0 and one batch: the second batch finds it
    /// full, the thread stops compiling with its reason, and the program ends
    /// right.
    @Test func aFullRegionStopsTheCompilingAndTheProgramEndsRight() throws {
        let region = try #require(CodeRegion.make(bytes: 1 << 20, library: NativeTest.lowerLibrary))
        let rt = try jitRuntime(batch: 4, region: region)
        rt.compileAll()
        let p = rt.spawn("loopP:", [Oop(smallInteger: 100_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "jit.full.end")
        let answer = rt.result(p)
        let o = rt.vm.nativeJitOwn
        print("jit full answer=\(answer) \(rt.jitLine) afterStop=\(rt.counter(.nativeJitRequestsAfterStop))")
        #expect(answer == 100_000)
        #expect(o?.stoppedCause == "full" && (o?.stopped ?? "").contains("is full"), "\(o?.stopped ?? "-")")
        #expect(rt.counter(.nativeJitRequestsAfterStop) > 0 && rt.nativeVerifierFailures == 0)
        rt.stop()
        #expect(region.stats(library: NativeTest.lowerLibrary).live == 0, "every arena back at the VM's end")
    }

    /// Several VMs in one process, each with its compile thread, one after
    /// another and two at once, into one region: every answer right, every
    /// arena back.
    @Test func severalVMsEachCompileAndGiveBackTheirUnits() throws {
        let region = try #require(CodeRegion.make(bytes: 64 << 20, library: NativeTest.lowerLibrary))
        func one(_ i: Int) throws -> Int64 {
            let rt = try jitRuntime(batch: 16, region: region, thread: true)
            let p = rt.spawn("loopP:", [Oop(smallInteger: 200_000 + Int64(i))])
            rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "jit.several.\(i)")
            let a = rt.result(p)
            rt.stop()
            return a
        }
        for i in 0..<4 { #expect(try one(i) == 200_000 + Int64(i)) }
        let answers = Mutex<[Int64]>([])
        let ts = (0..<2).map { i in TestThread { if let a = try? one(10 + i) { answers.withLock { $0.append(a) } } } }
        for t in ts { t.join() }
        let s = region.stats(library: NativeTest.lowerLibrary)
        print("jit several answers=\(answers.withLock { $0.sorted() }) compiles=\(s.compiles) givenBack=\(s.givenBack) live=\(s.live) codeHigh=\(s.codeHigh)")
        #expect(answers.withLock { $0.sorted() } == [200_010, 200_011])
        #expect(s.live == 0 && s.compiles == s.givenBack + s.full + s.refused)
    }

    /// A VM ended while its compile thread holds a batch before lowering it:
    /// the shutdown waits for the batch, the thread ends, and the VM's end
    /// gives every arena back.
    @Test func aVMEndedWhileItsThreadIsMidBatchEndsInOrder() throws {
        let region = try #require(CodeRegion.make(bytes: 64 << 20, library: NativeTest.lowerLibrary))
        let rt = try jitRuntime(batch: 8, region: region, thread: true, holdUs: 300_000)
        _ = eventually(60, margin: "jit.midBatch") { rt.counter(.nativeJitBatches) > 0 }
        let t0 = now()
        rt.vm.shutdown()
        let shutdownMs = Double(now() &- t0) / 1e6
        let s0 = region.stats(library: NativeTest.lowerLibrary)
        let line = rt.jitLine
        rt.stop(shutdown: false)
        let s = region.stats(library: NativeTest.lowerLibrary)
        print("jit mid-batch shutdownMs=\(shutdownMs) liveBeforeEnd=\(s0.live) live=\(s.live) \(line)")
        #expect(shutdownMs >= 100 || underThreadSanitizer, "the shutdown waited for the held batch")
        #expect(s.live == 0)
    }
}
