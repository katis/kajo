import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// The native tier's core, part 2 (docs/modules/native-tier-core.md "Part 2
// as built"): units and the publication of a group while workers run. The
// test vehicle is a program's methods lowered into three units
// (`NativeTest.units`, `kajo aot --units 3 --count-unit-returns`), bound at
// start or one group at a time while workers run. ThreadSanitizer sees the
// VM's side of every publication and none of the generated code.

/// Six methods that call each other round a ring (f0 calls f1 and f2, f1
/// calls f2 and f3, ...), so that with their methods split into units by
/// hash a callee in one unit returns into a caller in another; `work: k`
/// runs `f0: 18` k times, `loop` until global 11 is set.
let unitRing: String = {
    var s = ""
    for k in 0..<6 {
        s += """
        method UndefinedObject f\(k): temps=0
          push_temp 0
          push_int 2
          lt
          jump_if_false rec
          push_temp 0
          return_top
        rec:
          push_nil
          push_temp 0
          push_int 1
          sub
          send f\((k + 1) % 6): 1
          push_nil
          push_temp 0
          push_int 2
          sub
          send f\((k + 2) % 6): 1
          add
          push_int \(k)
          push_int \(k)
          sub
          add
          return_top
        end

        """
    }
    s += """
    method UndefinedObject work: temps=2
      push_int 0
      store_temp 1
      push_int 0
      store_temp 2
    loop:
      push_temp 2
      push_temp 0
      lt
      jump_if_false done
      push_temp 1
      push_nil
      push_int 18
      send f0: 1
      add
      store_temp 1
      push_temp 2
      push_int 1
      add
      store_temp 2
      jump loop
    done:
      push_temp 1
      return_top
    end
    method UndefinedObject g: temps=0
      push_nil
      push_temp 0
      send globalAt: 1
      return_top
    end
    method UndefinedObject loop temps=1
      push_int 0
      store_temp 0
    again:
      push_nil
      push_int 18
      send f0: 1
      push_lit 2584
      identical
      jump_if_false wrong
      push_temp 0
      push_int 1
      add
      store_temp 0
      push_nil
      push_int 11
      send g: 1
      push_nil
      identical
      jump_if_true again
      push_temp 0
      return_top
    wrong:
      push_lit -1
      return_top
    end
    """
    return s
}()

/// A runtime over `unitRing` with its methods in `units` units: bound at
/// start, or late (requests published by the publisher thread every
/// `intervalUs`, or by the test when `thread` is false).
func unitRuntime(units: Int = 3, late: Bool, thread: Bool = true, intervalUs: Int = 0, background: Int = 1,
                 start: Bool = true, src: String = unitRing,
                 switches: (inout VMTestSwitches) -> Void = { _ in }) throws -> Runtime {
    try Runtime(src, background: background, start: start, configure: { c in
        c.nativeBindLate = late
        c.nativePublisherThread = thread
        c.nativePublishIntervalUs = intervalUs
        switches(&c.testSwitches)
    }, native: false, units: { try NativeTest.units(for: $0, units: units) })
}

/// The native verifier's failures and its runs.
extension Runtime {
    var nativeVerifierFailures: UInt64 { vm.counters[.nativeVerifierFailures] }
    func counter(_ c: Counter) -> UInt64 { vm.counters[c] }
    func method(_ selector: String) -> Oop {
        let cls = classIndexOf(image.om, image.nilObject.raw)
        guard let sel = image.symbol(selector), let m = image.lookup(cls, sel) else {
            Issue.record("no method \(selector)")
            return .none
        }
        return m
    }
}

/// The oracle on the ring: bound late, the answer and the sends of the run
/// bound at start, at 1 and 4 workers; every request published, none
/// dropped, no stop taken, the verifier silent; returns crossed units.
@Test(arguments: [1, 4])
func theRingBoundLateAnswersAsBoundAtStart(_ workers: Int) throws {
    var results: [(Int64, UInt64)] = []
    for late in [false, true] {
        let rt = try unitRuntime(late: late, background: workers)
        let ps = (0..<4).map { _ in rt.spawn("work:", [Oop(smallInteger: 6)]) }
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "lateBinding.ring.\(workers)")
        let answer = ps.map { rt.result($0) }.reduce(0, +)
        rt.vm.shutdown()
        let sends = rt.vm.interpreterCounters.sends
        print("late-binding ring workers=\(workers) late=\(late) answer=\(answer) sends=\(sends) nativeSends=\(rt.vm.nativeCounters.nativeSends) requests=\(rt.vm.nativeRequests) published=\(rt.counter(.nativeGroupsPublished)) dropped=\(rt.counter(.nativeRequestsDropped)) units=\(rt.vm.nativeUnitCount) registered=\(rt.counter(.nativeUnitsRegistered)) cross=\(rt.vm.nativeCrossUnitReturns) stops=\(rt.counter(.nativePublicationStops)) verifies=\(rt.counter(.nativeVerifies)) failures=\(rt.nativeVerifierFailures)")
        #expect(rt.vm.nativeUnitCount == 3)
        #expect(rt.vm.nativeCrossUnitReturns > 0, "no return crossed units")
        #expect(rt.counter(.nativePublicationStops) == 0)
        #expect(rt.nativeVerifierFailures == 0)
        if late {
            #expect(rt.vm.nativeRequests > 0 && rt.counter(.nativeGroupsPublished) == UInt64(rt.vm.nativeRequests))
            #expect(rt.counter(.nativeRequestsDropped) == 0 && rt.counter(.nativeHashCompared) == UInt64(rt.vm.nativeRequests))
            #expect(rt.counter(.nativeUnitsRegistered) == 2)
        }
        results.append((answer, sends))
        rt.stop(shutdown: false)
    }
    #expect(results[0].0 == 4 * 6 * 2584 && results[1].0 == results[0].0)
    #expect(results[0].1 == results[1].1, "sends: at start \(results[0].1), late \(results[1].1)")
}

/// Publication while a Process runs: the loop runs until the test sets
/// global 11, which it does only after the counter says every request is
/// published; each publication happened with a worker inside, and the loop
/// went on answering right. The publisher's thread waits for a worker
/// before its first publication; the requests are published 2 ms apart.
/// Part 3's follow-up, item 3: the order is made. The Process is ready
/// before the VM starts, so worker 1's first entry finds it and the worker
/// stays inside until global 11 (the loop never waits); before, the VM
/// started first, worker 1 entered and left at once with nothing ready,
/// and the publisher's wait for "a worker inside" could be met by that
/// entry or by the spawn's own host entry, so its first publication could
/// find nobody inside (55 of 56 once on Linux).
@Test func groupsArePublishedWhileAProcessRunsThem() throws {
    let rt = try unitRuntime(late: true, intervalUs: 2000, start: false)
    let p = rt.spawn("loop")
    rt.start()
    let n = UInt64(rt.vm.nativeRequests)
    let ok = eventually(underThreadSanitizer ? 600 : 120, margin: "lateBinding.whileRunning") {
        rt.counter(.nativeGroupsPublished) + rt.counter(.nativeRequestsDropped) == n
    }
    #expect(ok, "published \(rt.counter(.nativeGroupsPublished)) of \(n)")
    rt.vm.setGlobalNow(11, Oop(smallInteger: 1))
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "lateBinding.whileRunning.end")
    let iterations = rt.result(p)
    rt.vm.shutdown()
    print("late-binding while-running requests=\(n) published=\(rt.counter(.nativeGroupsPublished)) whileRunning=\(rt.counter(.nativePublishedWhileRunning)) iterations=\(iterations) nativeSends=\(rt.vm.nativeCounters.nativeSends) cross=\(rt.vm.nativeCrossUnitReturns) toNativeAtPoll=\(rt.vm.nativeCounters.toNativeAtPoll)")
    #expect(iterations > 0)
    #expect(rt.counter(.nativePublishedWhileRunning) == n, "every publication with the Process running")
    #expect(rt.vm.nativeCounters.nativeSends > 0 && rt.vm.nativeCrossUnitReturns > 0)
    #expect(rt.counter(.nativePublicationStops) == 0 && rt.nativeVerifierFailures == 0)
    rt.stop(shutdown: false)
}

// MARK: - the broken variants

/// A forward before the publication: with the comparison the request is
/// dropped; without it the old method's group is bound to the new method,
/// and the verifier at the next stop says so.
///
/// Part 3a: `b` is a copy of f4: made by an install (its request queued after
/// the bind's), so `a`'s request, rewritten to `b`, meets the comparison
/// whatever order the bind's requests take. With f4: itself the order
/// decided it: a content hash covers the interface version, so version 4
/// moved the methods between units, f4:'s own request came first, and `a`'s
/// was dropped as bound already, the comparison never reached.
func forwardBeforePublication(recheck: Bool) throws -> (dropped: UInt64, failures: UInt64) {
    let rt = try unitRuntime(late: true, thread: false, start: false) { $0.publishWithoutRecheck = !recheck }
    let a = rt.method("f1:"), b = try #require(rt.vm.replaceMethods([rt.method("f4:")]).first)
    #expect(rt.vm.forwardMethods([a], to: [b]))
    while rt.vm.publishNativeNext() != .none {}
    rt.vm.withWorldStopped {}
    let r = (rt.counter(.nativeRequestsDropped), rt.nativeVerifierFailures)
    print("late-binding broken=publishWithoutRecheck recheck=\(recheck) dropped=\(r.0) nativeVerifierFailures=\(r.1) published=\(rt.counter(.nativeGroupsPublished))")
    rt.stop(verifyHeap: false)
    return r
}

@Test func aRequestAForwardOvertookIsDroppedByItsComparison() throws {
    let r = try forwardBeforePublication(recheck: true)
    #expect(r.dropped == 1 && r.failures == 0)
}

@Test func withoutTheComparisonTheVerifierSeesAnotherMethodsCode() throws {
    let r = try forwardBeforePublication(recheck: false)
    #expect(r.dropped == 0 && r.failures > 0)
}

/// The hook of the participation test: at `.compared` for method `a` it
/// forwards `a` to `b` on another thread and waits until that stop waits
/// for the publisher (a participant) or, outside participation, has run.
final class ForwardAtCompare: @unchecked Sendable {
    let vm: VM
    let a: Oop, b: Oop
    let outside: Bool
    let done = Atomic<Bool>(false)
    let fired = Atomic<Bool>(false)
    var thread: Thread? = nil
    init(vm: VM, a: Oop, b: Oop, outside: Bool) { self.vm = vm; self.a = a; self.b = b; self.outside = outside }

    func at(_ point: Int32, _ m: UInt64) {
        guard point == NativePublishPoint.compared.rawValue, m == a.raw, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        let t = Thread { [self] in
            _ = vm.forwardMethods([a], to: [b])
            done.store(true, ordering: .releasing)
        }
        thread = t
        t.start()
        let t0 = now()
        let bound = underThreadSanitizer ? 120.0 : 30.0
        let ok = eventually(bound) { outside ? done.load(ordering: .acquiring) : vm.stopRequestedNow }
        printMargin("lateBinding.forwardAtCompare.\(outside ? "outside" : "inside")", .deadline,
                    value: Double(now() &- t0) / 1e9, bound: bound)
        if !ok { Issue.record("the forward's stop neither waited nor ran") }
    }
}

func forwardAtCompare(outside: Bool) throws -> UInt64 {
    let rt = try unitRuntime(late: true, thread: false, start: false) { $0.publishOutsideParticipation = outside }
    let box = ForwardAtCompare(vm: rt.vm, a: rt.method("f1:"), b: rt.method("f4:"), outside: outside)
    var hook = unsafe NativePublishHook()
    unsafe hook.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.at = { ctx, point, m in
        unsafe Unmanaged<ForwardAtCompare>.fromOpaque(ctx!).takeUnretainedValue().at(point, m)
    }
    rt.vm.setNativePublishHook(hook)
    while rt.vm.publishNativeNext() != .none {}
    _ = eventually(underThreadSanitizer ? 120 : 30) { box.done.load(ordering: .acquiring) }
    rt.vm.withWorldStopped {}
    let f = rt.nativeVerifierFailures
    print("late-binding broken=publishOutsideParticipation outside=\(outside) forwarded=\(box.done.load(ordering: .acquiring)) nativeVerifierFailures=\(f) published=\(rt.counter(.nativeGroupsPublished)) dropped=\(rt.counter(.nativeRequestsDropped))")
    #expect(box.fired.load(ordering: .relaxed) && box.done.load(ordering: .acquiring))
    rt.stop(verifyHeap: false)
    return f
}

@Test func aForwardWaitsForAPublicationInsideParticipation() throws {
    #expect(try forwardAtCompare(outside: false) == 0)
}

@Test func outsideParticipationAForwardFreesTheMethodUnderThePublisher() throws {
    #expect(try forwardAtCompare(outside: true) > 0)
}

/// The unit's entries written after the line (and after the publisher
/// left): a stop between the two finds a line whose group belongs to no
/// registered unit. Idle VM: no worker reads the line meanwhile (one that
/// did would return into a zero resume entry).
final class StopAtLined: @unchecked Sendable {
    let vm: VM
    let stops = Atomic<Int>(0)
    init(vm: VM) { self.vm = vm }
    func at(_ point: Int32) {
        guard point == NativePublishPoint.lined.rawValue else { return }
        vm.withWorldStopped {}
        stops.add(1, ordering: .relaxed)
    }
}

func unitAfterLine(broken: Bool) throws -> UInt64 {
    let rt = try unitRuntime(late: true, thread: false, start: false) { $0.publishLineBeforeUnit = broken }
    let box = StopAtLined(vm: rt.vm)
    var hook = unsafe NativePublishHook()
    unsafe hook.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.at = { ctx, point, _ in unsafe Unmanaged<StopAtLined>.fromOpaque(ctx!).takeUnretainedValue().at(point) }
    rt.vm.setNativePublishHook(hook)
    // Round robin: the second request is unit 1's first.
    rt.vm.publishNativeNext()
    rt.vm.publishNativeNext()
    rt.vm.withWorldStopped {}
    let f = rt.nativeVerifierFailures
    print("late-binding broken=publishLineBeforeUnit broken=\(broken) stopsAtLined=\(box.stops.load(ordering: .relaxed)) nativeVerifierFailures=\(f) registered=\(rt.counter(.nativeUnitsRegistered))")
    rt.stop(verifyHeap: false)
    return f
}

@Test func aUnitsEntriesAreWrittenBeforeItsFirstLine() throws {
    #expect(try unitAfterLine(broken: false) == 0)
}

@Test func withTheEntriesAfterTheLineAStopSeesAGroupOfNoUnit() throws {
    #expect(try unitAfterLine(broken: true) > 0)
}

// MARK: - the units' refusals and the counters

/// Two units whose ranges of the one table overlap are refused whole.
@Test func unitsWhoseRangesOverlapAreRefused() throws {
    let rt = try Runtime(unitRing, background: 1, start: false, native: false,
                         units: { let ms = try NativeTest.units(for: $0, units: 3); return [ms[0], ms[0]] })
    let r = try #require(rt.vm.nativeReport)
    #expect(r.refused?.contains("overlap") == true, "\(String(describing: r.refused))")
    rt.stop(verifyHeap: false)
}

/// A request's method its class holds survives a collection before its
/// publication (part 2b: a request holds no root; its slot is weak), and a
/// late-bound method its class still holds stays bound across one (part 3:
/// a bound method is no root; the bound list is a weak list,
/// RetirementTests).
@Test func requestedAndBoundMethodsTheirClassHoldsStayBound() throws {
    let rt = try unitRuntime(late: true, thread: false, start: false)
    rt.vm.collect()
    rt.vm.publishNativeNext()
    rt.vm.collect()
    while rt.vm.publishNativeNext() != .none {}
    rt.vm.collect()
    rt.vm.withWorldStopped {}
    #expect(rt.counter(.nativeGroupsPublished) == UInt64(rt.vm.nativeRequests) && rt.nativeVerifierFailures == 0)
    rt.stop()
}
