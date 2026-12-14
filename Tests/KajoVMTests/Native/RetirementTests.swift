import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// The native tier's core, part 3 (docs/modules/native-tier-core.md "Part 3
// as built"): unbinding by a forward and by death, retirement, the code
// epoch and the reuse of a range. The test vehicle chooses each method's
// unit by its name and lowers every unit but unit 0 again in later
// generations (`kajo aot --generations`), so that a retired unit's range
// is given to the next generation once the code epoch passed it.
// ThreadSanitizer sees the VM's side of every unbind, retirement and reuse,
// and none of the generated code.

/// The ring of LateBindingTests with a primitive method (`pid:`, the
/// identity primitive 18), a method with a large frame that a deep
/// recursion activates at the stack's end (`leaf:`, from `deep:`), and a
/// block with a large frame a recursion activates there (`blk:`).
let retireSrc: String = unitRing + """

method UndefinedObject pid: temps=0 prim=18
  push_false
  return_top
end
method UndefinedObject loopP: temps=2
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
  push_nil
  send pid: 1
  jump_if_false skip
  push_temp 1
  push_int 1
  add
  store_temp 1
skip:
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump again
done:
  push_temp 1
  return_top
end
method UndefinedObject leaf: temps=200
  push_temp 0
  return_top
end
method UndefinedObject deep: temps=0
  push_temp 0
  push_int 1
  lt
  jump_if_false rec
  push_int 0
  return_top
rec:
  push_nil
  push_temp 0
  send leaf: 1
  push_nil
  push_temp 0
  push_int 1
  sub
  send deep: 1
  add
  return_top
end
method UndefinedObject blk: temps=0
  push_temp 0
  push_int 1
  lt
  jump_if_false rec
  push_int 0
  return_top
rec:
  push_closure big 0
  push_temp 0
  value1
  push_nil
  push_temp 0
  push_int 1
  sub
  send blk: 1
  add
  return_top
block big args=1 copied=0 temps=200
  push_temp 0
  block_return
end
method UndefinedObject spin: temps=1
  push_int 0
  store_temp 1
again:
  push_temp 1
  push_temp 0
  lt
  jump_if_false done
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump again
done:
  push_temp 1
  return_top
end
method UndefinedObject spinUntil temps=1
  push_int 0
  store_temp 0
again:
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
end
method UndefinedObject race temps=1
  push_int 0
  store_temp 0
again:
  push_nil
  push_int 10
  send f0: 1
  push_int 55
  identical
  jump_if_false wrong
  push_nil
  push_lit 20000
  send spin: 1
  pop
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

/// The ring's methods in units 1 (f0: to f2:) and 2 (f3: to f5:), the rest
/// in unit 0. (A block method is named `Class>>block[selector]`.)
func ringAssign(_ name: String) -> Int? {
    for k in 0..<3 where name == "UndefinedObject>>f\(k):" { return 1 }
    for k in 3..<6 where name == "UndefinedObject>>f\(k):" { return 2 }
    return 0
}

/// The three wrappers' units: the primitive method alone in unit 1, the
/// large-framed method in unit 2, the block method in unit 3.
func wrapperAssign(_ name: String) -> Int? {
    switch name {
    case "UndefinedObject>>pid:": return 1
    case "UndefinedObject>>leaf:": return 2
    case "UndefinedObject>>blk:[big]", "UndefinedObject>>big[blk:]": return 3
    default: return 0
    }
}

/// A runtime over `retireSrc` with its methods in units by `assign`, every
/// unit but unit 0 lowered `generations` times, bound late.
func retireRuntime(units: Int, generations: Int, assign: @escaping (String) -> Int?, assignKey: String,
                   thread: Bool = false, background: Int = 1, start: Bool = true,
                   configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try Runtime(retireSrc, background: background, start: start, configure: { c in
        c.nativeBindLate = true
        c.nativePublisherThread = thread
        configure(&c)
    }, native: false, units: { try NativeTest.units(for: $0, units: units, generations: generations, assignKey: assignKey, assign: assign) })
}

extension Runtime {
    /// The native verifier's last messages, for a failure's line.
    var nativeMessages: String { vm.nativeVerifierMessages.joined(separator: " | ") }

    /// Publish every request the publisher has now (manual publisher).
    func publishAll() { while vm.publishNativeNext() != .none {} }

    /// The ring's methods f<k>: for k in `ks`.
    func ring(_ ks: Range<Int>) -> [Oop] { ks.map { method("f\($0):") } }

    /// The part 3 counters on one line.
    var retireLine: String {
        "unboundForward=\(counter(.nativeUnboundForward)) unboundDeath=\(counter(.nativeUnboundDeath)) retired=\(counter(.nativeUnitsRetired)) retiredWhileInNative=\(counter(.nativeRetiredWhileInNative)) reused=\(counter(.nativeRangesReused)) released=\(counter(.nativeRangesReleased)) epochWaits=\(counter(.nativeCodeEpochWaits)) atRunTime=\(counter(.nativeRequestsAtRunTime)) deferred=\(counter(.nativeRequestsDeferred)) dropped=\(counter(.nativeRequestsDropped)) noUnit=\(counter(.nativeRequestsNoUnit)) alreadyBound=\(counter(.nativeRequestsAlreadyBound)) published=\(counter(.nativeGroupsPublished)) states=\(vm.nativeUnitStates) groups=\(vm.nativeUnitGroups) failures=\(nativeVerifierFailures)"
    }
}

// MARK: - unbinding, retirement and reuse

/// Death: the ring's six methods replaced by copies (requests made at the
/// install, deferred to the next generation of their ranges), the old ones
/// die in a collection, their groups are unbound by death, units 1 and 2
/// retire with no worker inside native code, their ranges go to the next
/// generation (units 3 and 4) and the copies are published there; the ring
/// then answers as before, its sends native.
@Test func aDeadMethodIsUnboundAndItsUnitRetiresAndItsRangeIsReused() throws {
    let rt = try retireRuntime(units: 3, generations: 4, assign: ringAssign, assignKey: "ring")
    rt.publishAll()
    let old = rt.ring(0..<6)
    let copies = rt.vm.replaceMethods(old)
    #expect(copies.count == 6)
    rt.publishAll()
    #expect(rt.counter(.nativeRequestsDeferred) == 6, "the copies wait for the next generation: \(rt.retireLine)")
    rt.vm.collect()
    rt.publishAll()
    rt.vm.withWorldStopped {}
    let p = rt.spawn("work:", [Oop(smallInteger: 6)])
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "retirement.death")
    let answer = rt.result(p)
    rt.vm.withWorldStopped {}
    print("retirement death: answer=\(answer) nativeSends=\(rt.vm.nativeCounters.nativeSends) cross=\(rt.vm.nativeCrossUnitReturns) \(rt.retireLine)")
    #expect(answer == 6 * 2584)
    #expect(rt.counter(.nativeUnboundDeath) == 6 && rt.counter(.nativeUnitsRetired) == 2 && rt.counter(.nativeRangesReused) == 2)
    #expect(rt.vm.nativeUnitStates == [1, 3, 3, 1, 1, 0, 0, 0, 0], "\(rt.vm.nativeUnitStates)")
    #expect(rt.vm.nativeUnitGroups[3] == 3 && rt.vm.nativeUnitGroups[4] == 3)
    #expect(rt.vm.nativeCounters.nativeSends > 0 && rt.vm.nativeCrossUnitReturns > 0)
    #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
    #expect(rt.counter(.nativePublicationStops) == 0)
    rt.stop()
}

/// A forward: f0: to f2: forwarded to their copies; their groups are
/// unbound by the forward, unit 1 retires, its range goes to unit 3.
@Test func aForwardUnbindsAndItsUnitRetires() throws {
    let rt = try retireRuntime(units: 3, generations: 4, assign: ringAssign, assignKey: "ring")
    rt.publishAll()
    let old = rt.ring(0..<3)
    let copies = rt.vm.replaceMethods(old)
    #expect(rt.vm.forwardMethods(old, to: copies))
    rt.publishAll()
    rt.vm.withWorldStopped {}
    print("retirement forward: \(rt.retireLine)")
    #expect(rt.counter(.nativeUnboundForward) == 3 && rt.counter(.nativeUnitsRetired) == 1 && rt.counter(.nativeRangesReused) == 1)
    #expect(rt.vm.nativeUnitStates[1] == NativeUnitState.released && rt.vm.nativeUnitStates[3] == NativeUnitState.registered)
    #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
    let p = rt.spawn("work:", [Oop(smallInteger: 2)])
    rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "retirement.forward")
    #expect(rt.result(p) == 2 * 2584)
    rt.stop()
}

/// Part 2's stale entry (decision 87, "Not verified"): a late-bound method
/// a forward frees used to keep its entry in the bound list; once a
/// recompiled method took the freed entry and was published as another
/// group, the verifier read a group other than the one its publication
/// wrote. f1: is forwarded to f4:, then f2: is copied until a copy lands in
/// f1:'s freed entry, and published: the verifier is silent, because an
/// unbound method leaves the list. (Run with the unbind's removal taken out
/// by hand, this test failed: Part 3 as built.)
@Test func aForwardedMethodLeavesTheBoundListAndItsEntryIsReusedCleanly() throws {
    let rt = try unitRuntime(late: true, thread: false, start: false)
    rt.publishAll()
    let f1 = rt.method("f1:"), f2 = rt.method("f2:"), f4 = rt.method("f4:")
    #expect(rt.vm.forwardMethods([f1], to: [f4]))
    var landed = false
    var tries = 0
    while !landed && tries < 2000 {
        tries += 1
        guard let c = rt.vm.replaceMethods([rt.method("f2:")]).first else { break }
        landed = c == f1
    }
    rt.publishAll()
    rt.vm.withWorldStopped {}
    print("retirement stale-entry: landed=\(landed) tries=\(tries) f2=\(f2.raw) f1=\(f1.raw) published=\(rt.counter(.nativeGroupsPublished)) atRunTime=\(rt.counter(.nativeRequestsAtRunTime)) unboundForward=\(rt.counter(.nativeUnboundForward)) failures=\(rt.nativeVerifierFailures) \(rt.nativeMessages)")
    #expect(landed, "no copy took the forwarded method's entry in \(tries) tries")
    #expect(rt.counter(.nativeUnboundForward) == 1)
    #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
    rt.stop(verifyHeap: false)
}

// MARK: - the broken variants of death

/// A bound method kept bound after its death: its line survives the method,
/// the sweep frees the entry, and the verifier at the stop's end finds a
/// bound line on an entry that holds no method.
func deathKeepsLine(broken: Bool) throws -> (failures: UInt64, deaths: UInt64, message: String) {
    let rt = try retireRuntime(units: 3, generations: 1, assign: ringAssign, assignKey: "ring", start: false) {
        $0.nativeTestSwitches.nativeDeathKeepsLine = broken
    }
    rt.publishAll()
    rt.vm.replaceMethods(rt.ring(0..<1))
    rt.vm.collect()
    rt.vm.withWorldStopped {}
    let r = (rt.nativeVerifierFailures, rt.counter(.nativeUnboundDeath), rt.nativeMessages)
    print("retirement broken=nativeDeathKeepsLine broken=\(broken) nativeVerifierFailures=\(r.0) unboundDeath=\(r.1) messages=\(r.2)")
    rt.stop(verifyHeap: false)
    return r
}

@Test func aDeadMethodsLineIsEmptiedInTheStopThatFindsItDead() throws {
    let r = try deathKeepsLine(broken: false)
    #expect(r.failures == 0 && r.deaths == 1)
}

@Test func keptBoundAfterItsDeathItsLineNamesAFreedEntry() throws {
    let r = try deathKeepsLine(broken: true)
    #expect(r.failures > 0 && r.deaths == 1)
}

/// Death decided at the start of the final mark's stop, before its drain
/// and its bound: with the test as the marker and nothing traced, every
/// bound method looks unmarked there, is unbound as dead, and is marked by
/// the drain; the check at the commit says so. In order, nothing live dies.
func deathBeforeBound(broken: Bool) throws -> (failures: UInt64, deaths: UInt64, message: String) {
    let rt = try retireRuntime(units: 3, generations: 1, assign: ringAssign, assignKey: "ring", start: false) { c in
        c.marking.enabled = true
        c.marking.markerThread = false
        c.nativeTestSwitches.nativeDeathBeforeBound = broken
    }
    rt.publishAll()
    rt.vm.startCycle()
    rt.vm.finalMark()
    rt.vm.sweep()
    rt.vm.withWorldStopped {}
    let r = (rt.nativeVerifierFailures, rt.counter(.nativeUnboundDeath), rt.nativeMessages)
    print("retirement broken=nativeDeathBeforeBound broken=\(broken) nativeVerifierFailures=\(r.0) unboundDeath=\(r.1) messages=\(r.2.prefix(400))")
    rt.stop(verifyHeap: false)
    return r
}

@Test func deathIsDecidedAfterTheFinalMarksBoundHeld() throws {
    let r = try deathBeforeBound(broken: false)
    #expect(r.failures == 0 && r.deaths == 0)
}

@Test func deathDecidedBeforeTheBoundUnbindsALiveMethod() throws {
    let r = try deathBeforeBound(broken: true)
    #expect(r.failures > 0 && r.deaths > 0)
}

// MARK: - a retirement while a worker is inside a wrapper

/// The hook inside a wrapper (on worker 1): the first time it is called for
/// `target` (by kind), it tells the test it is inside, parks for each stop
/// the test requests, and goes on when the test says so; then it records
/// what the range's state was as it returned into the unit's code.
final class InsideWrapper: @unchecked Sendable {
    let vm: VM
    let kind: NativeWrapperKind
    let target: UInt64
    let inside = Atomic<Bool>(false)
    let release = Atomic<Bool>(false)
    let returned = Atomic<Bool>(false)
    let reusedAtReturn = Atomic<UInt64>(UInt64.max)
    let fired = Atomic<Bool>(false)
    init(vm: VM, kind: NativeWrapperKind, target: Oop) { self.vm = vm; self.kind = kind; self.target = target.raw }

    func at(_ k: Int32, _ m: UInt64) {
        guard k == kind.rawValue, m == target, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        inside.store(true, ordering: .releasing)
        let t0 = now()
        let bound: UInt64 = underThreadSanitizer ? 600_000_000_000 : 120_000_000_000
        while !release.load(ordering: .acquiring) && now() &- t0 < bound {
            if !vm.parkIfStopRequested(worker: 1) { usleep(100) }
        }
        reusedAtReturn.store(vm.counters[.nativeRangesReused], ordering: .relaxed)
        returned.store(true, ordering: .releasing)
    }
}

/// Retire the unit whose shared function called the wrapper `kind` while
/// worker 1 is inside it, then ask for the range (the publisher's step).
/// `variant`: nil, `nativeReuseWithoutCodeEpoch` or `nativeReuseOnStopEpoch`
/// (two stops inside the one wrapper call: module 6's rule frees there).
/// Answers what the test reads.
struct InsideResult {
    var reusedInside: UInt64 = 0
    var reusedAtReturn: UInt64 = 0
    var reusedAfter: UInt64 = 0
    var waits: UInt64 = 0
    var retiredWhileInNative: UInt64 = 0
    var failures: UInt64 = 0
    var answer: Int64 = 0
    var messages = ""
}

func retireInside(_ kind: NativeWrapperKind, variant: String? = nil) throws -> InsideResult {
    let rt = try retireRuntime(units: 4, generations: 2, assign: wrapperAssign, assignKey: "wrappers", background: 1) { c in
        c.sliceNs = 1_000_000_000
        c.nativeTestSwitches.nativeReuseWithoutCodeEpoch = variant == "nativeReuseWithoutCodeEpoch"
        c.nativeTestSwitches.nativeReuseOnStopEpoch = variant == "nativeReuseOnStopEpoch"
    }
    if let refused = rt.vm.nativeReport?.refused { Issue.record("refused: \(refused)") }
    rt.publishAll()
    let target: Oop, selector: String, arg: Int64, want: Int64
    switch kind {
    case .invoke: (target, selector, arg, want) = (rt.method("pid:"), "loopP:", 5000, 5000)
    case .overflow: (target, selector, arg, want) = (rt.method("leaf:"), "deep:", 3000, 3000 * 3001 / 2)
    case .special:
        let blk = rt.method("blk:")
        let lits = rt.vm.inspect { $0.load(blk, MethodLayout.literals) }
        let block = rt.vm.inspect { om in (0..<Int(om.count(of: lits))).map { om.load(lits, $0) }.first { $0.isObject && om.classIndex(of: $0) == WellKnown.method } }
        (target, selector, arg, want) = (block ?? .none, "blk:", 3000, 3000 * 3001 / 2)
    case .inlineOut:
        // Inlined sends, part 1b: not a unit's shared function of this
        // vehicle (InlineTests holds a worker there).
        Issue.record("retireInside has no case for the inlined body's way out")
        return InsideResult()
    }
    let box = InsideWrapper(vm: rt.vm, kind: kind, target: target)
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, m in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn(selector, [Oop(smallInteger: arg)])
    var r = InsideResult()
    let bound = underThreadSanitizer ? 600.0 : 120.0
    if !eventually(bound, margin: "retirement.inside.\(kind)") { box.inside.load(ordering: .acquiring) } {
        Issue.record("the hook never fired for \(kind): \(rt.retireLine)")
    } else {
        // The retirement, in a stop the worker parks in inside the wrapper.
        if kind == .invoke {
            let copy = rt.vm.replaceMethods([target])
            #expect(rt.vm.forwardMethods([target], to: copy))
        } else {
            #expect(rt.vm.unbindNativeForTest([target]) == 1)
        }
        if variant == "nativeReuseOnStopEpoch" { rt.vm.withWorldStopped {} }
        rt.vm.serviceNativeRetired()
        r.reusedInside = rt.counter(.nativeRangesReused)
        box.release.store(true, ordering: .releasing)
    }
    rt.waitAllTerminated(bound, margin: "retirement.inside.\(kind).end")
    r.answer = rt.result(p)
    // The iPhone's speed on `walk`, part 2: `pid:`'s activation is `k_prim`,
    // so the worker was inside the primitive helper (VT_PRIM) when its unit
    // retired.
    if kind == .invoke { #expect(rt.vm.goOnCounters.primCalls > 0, "the primitive helper was not reached") }
    rt.vm.serviceNativeRetired()
    rt.vm.withWorldStopped {}
    r.reusedAtReturn = box.reusedAtReturn.load(ordering: .relaxed)
    r.reusedAfter = rt.counter(.nativeRangesReused)
    r.waits = rt.counter(.nativeCodeEpochWaits)
    r.retiredWhileInNative = rt.counter(.nativeRetiredWhileInNative)
    r.failures = rt.nativeVerifierFailures
    r.messages = rt.nativeMessages
    rt.vm.setNativeWrapperHook(nil)
    print("retirement inside=\(kind) variant=\(variant ?? "none") answer=\(r.answer) want=\(want) reusedInside=\(r.reusedInside) reusedAtReturn=\(r.reusedAtReturn) reusedAfter=\(r.reusedAfter) epochWaits=\(r.waits) retiredWhileInNative=\(r.retiredWhileInNative) nativeVerifierFailures=\(r.failures) \(rt.retireLine) messages=\(r.messages)")
    #expect(r.answer == want)
    rt.stop(verifyHeap: false)
    return r
}

/// VT_INVOKE from a primitive method's activation, VT_OVERFLOW from
/// `k_overflow`, VT_SPECIAL from `k_block_fallback`: the unit retires with
/// the worker inside the wrapper, the worker returns into the unit's code,
/// and the range is given out only after it left native code.
@Test(arguments: [NativeWrapperKind.invoke, .overflow, .special])
func aRangeIsNotGivenOutWhileAWorkerIsInsideItsUnitsWrapper(_ kind: NativeWrapperKind) throws {
    let r = try retireInside(kind)
    #expect(r.retiredWhileInNative == 1 && r.reusedInside == 0 && r.reusedAtReturn == 0 && r.waits >= 1)
    #expect(r.reusedAfter == 1 && r.failures == 0, "\(r.messages)")
}

/// The broken variants: no code epoch, and module 6's rule (two stops in
/// one wrapper call): the range is given out under the worker inside, and
/// the verifier's reuse check fails.
@Test func withoutTheCodeEpochARangeIsGivenOutUnderAWorkerInside() throws {
    let r = try retireInside(.invoke, variant: "nativeReuseWithoutCodeEpoch")
    #expect(r.reusedInside == 1 && r.failures > 0)
}

@Test func onModule6sEpochARangeIsGivenOutUnderAWorkerParkedTwiceInOneWrapper() throws {
    let r = try retireInside(.invoke, variant: "nativeReuseOnStopEpoch")
    #expect(r.reusedInside == 1 && r.failures > 0)
}

// MARK: - a real death while a worker is inside a wrapper (item 2)

/// Part 3's follow-up, item 2: VT_OVERFLOW holds the callee's raw method
/// oop across `stackOverflow`, which cannot stop (`growStack` mallocs a
/// segment and takes the scheduler lock; no poll, no park, no heap
/// allocation), and after it the callee is in the frame the overflow
/// activated. Worker 1 stops inside the wrapper (the hook, after the slow
/// path: the only stop inside it); `leaf:` is replaced in its class by a
/// copy, so nothing but that frame holds the old method, and a collection
/// runs. The frame is a root (`gatherRoots` scans the stack to the saved
/// sp): the old `leaf:` survives with its line, no copy of `spin:` takes
/// its entry, and the Process answers right. (A forward cannot land there
/// in the product: the redefine primitive refuses while a frame runs a
/// method of the class, `frameHolding`; `VM.forwardMethods` is a seam
/// without that rule.)
@Test func aCalleeReplacedWhileAWorkerIsInsideVTOverflowIsHeldByItsFrame() throws {
    let rt = try retireRuntime(units: 4, generations: 2, assign: wrapperAssign, assignKey: "wrappers", background: 1) { c in
        c.sliceNs = 1_000_000_000
    }
    rt.publishAll()
    let leaf = rt.method("leaf:")
    let box = InsideWrapper(vm: rt.vm, kind: .overflow, target: leaf)
    let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { hook.deallocate() }
    hook.initialize(to: NativeWrapperHook())
    unsafe hook.pointee.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.pointee.at = { ctx, k, m in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
    rt.vm.setNativeWrapperHook(hook)
    let p = rt.spawn("deep:", [Oop(smallInteger: 3000)])
    let bound = underThreadSanitizer ? 600.0 : 120.0
    var survived = false, landed = false, tries = 0
    if eventually(bound, margin: "retirement.deathInside.overflow") { box.inside.load(ordering: .acquiring) } {
        #expect(rt.vm.replaceMethods([leaf]).count == 1)
        rt.vm.collect()
        survived = rt.vm.inspect { om in om.isUsedReference(leaf) && om.classIndex(of: leaf) == WellKnown.method }
        while !landed && tries < 200 {
            tries += 1
            guard let c = rt.vm.replaceMethods([rt.method("spin:")]).first else { break }
            landed = c == leaf
        }
        box.release.store(true, ordering: .releasing)
    } else {
        Issue.record("the hook never fired")
    }
    rt.waitAllTerminated(bound, margin: "retirement.deathInside.overflow.end")
    let answer = rt.result(p)
    rt.vm.withWorldStopped {}
    rt.vm.setNativeWrapperHook(nil)
    let line = "retirement death-inside=overflow answer=\(answer) survived=\(survived) landed=\(landed) tries=\(tries) heapVerifierFailures=\(rt.image.om.counters.verifierFailures) \(rt.retireLine)"
    print(line)
    #expect(survived && !landed, "\(line)")
    #expect(answer == 3000 * 3001 / 2 && rt.nativeVerifierFailures == 0 && rt.image.om.counters.verifierFailures == 0, "\(line)")
    rt.stop()
}

extension NativeWrapperKind: CustomTestStringConvertible {
    public var testDescription: String { "\(self)" }
}

// MARK: - two retirements in one pass of the publisher

/// The hook of the next test, on the publisher's thread (the test's): at
/// `.serviced` for unit `first` (its range just handled, the next unit's
/// state not yet read), worker 1 enters unit `second`'s code and stops
/// inside a wrapper (`inside`), and unit `second` retires in a host stop.
final class RetireBetweenUnits: @unchecked Sendable {
    let first: Int
    let body: () -> Void
    let fired = Atomic<Bool>(false)
    init(first: Int, body: @escaping () -> Void) { self.first = first; self.body = body }
    func at(_ point: Int32, _ m: UInt64) {
        guard point == NativePublishPoint.serviced.rawValue, m == UInt64(first), !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        body()
    }
}

/// What the stale-reading test reads.
struct BetweenUnitsResult {
    var fired = false
    var inside = false
    var reusedBefore: UInt64 = 0
    var reusedWhileInside: UInt64 = 0
    var secondStateWhileInside = -1
    var reusedAfter: UInt64 = 0
    var failures: UInt64 = 0
    var answer: Int64 = 0
    var messages = ""
    var line = ""
}

/// Part 3's follow-up, item 1: the publisher's `serviceRetired` handles
/// unit 1 (retired with no worker inside native code); between that unit
/// and the next, worker 1 enters unit 2's code (`leaf:`, from `deep:`) and
/// stops inside VT_OVERFLOW, and a host stop retires unit 2. In the same
/// call the publisher then reads unit 2 retired: its range must not be
/// given out while worker 1 is inside. `oneReading`: the broken variant
/// `nativeReuseOneReading` (the words read once, at the first retired unit,
/// as on 0110a25).
func retireBetweenUnits(oneReading: Bool = false) throws -> BetweenUnitsResult {
    let rt = try retireRuntime(units: 4, generations: 2, assign: wrapperAssign, assignKey: "wrappers", background: 1) { c in
        c.sliceNs = 1_000_000_000
        c.nativeTestSwitches.nativeReuseOneReading = oneReading
    }
    if let refused = rt.vm.nativeReport?.refused { Issue.record("refused: \(refused)") }
    rt.publishAll()
    var r = BetweenUnitsResult()
    let pid = rt.method("pid:"), leaf = rt.method("leaf:")
    // Unit 1 retires with no worker in native code.
    #expect(rt.vm.unbindNativeForTest([pid]) == 1)
    let inside = InsideWrapper(vm: rt.vm, kind: .overflow, target: leaf)
    let wrapper = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    defer { wrapper.deallocate() }
    wrapper.initialize(to: NativeWrapperHook())
    unsafe wrapper.pointee.context = Unmanaged.passUnretained(inside).toOpaque()
    unsafe wrapper.pointee.at = { ctx, k, m in unsafe Unmanaged<InsideWrapper>.fromOpaque(ctx!).takeUnretainedValue().at(k, m) }
    rt.vm.setNativeWrapperHook(wrapper)
    let bound = underThreadSanitizer ? 600.0 : 120.0
    var p = Oop.none
    let between = RetireBetweenUnits(first: 1) {
        p = rt.spawn("deep:", [Oop(smallInteger: 3000)])
        if eventually(bound, margin: "retirement.betweenUnits.inside") { inside.inside.load(ordering: .acquiring) } {
            r.inside = true
            #expect(rt.vm.unbindNativeForTest([leaf]) == 1)
        }
    }
    var hook = unsafe NativePublishHook()
    unsafe hook.context = Unmanaged.passUnretained(between).toOpaque()
    unsafe hook.at = { ctx, point, m in unsafe Unmanaged<RetireBetweenUnits>.fromOpaque(ctx!).takeUnretainedValue().at(point, m) }
    rt.vm.setNativePublishHook(hook)
    r.reusedBefore = rt.counter(.nativeRangesReused)
    rt.vm.serviceNativeRetired()
    r.fired = between.fired.load(ordering: .relaxed)
    // The product's claim: with worker 1 still inside VT_OVERFLOW, unit 2's
    // range has not been given out.
    r.reusedWhileInside = rt.counter(.nativeRangesReused)
    r.secondStateWhileInside = rt.vm.nativeUnitStates[2]
    inside.release.store(true, ordering: .releasing)
    rt.waitAllTerminated(bound, margin: "retirement.betweenUnits.end")
    if p != .none { r.answer = rt.result(p) }
    rt.vm.setNativePublishHook(NativePublishHook())
    rt.vm.serviceNativeRetired()
    rt.vm.withWorldStopped {}
    r.reusedAfter = rt.counter(.nativeRangesReused)
    r.failures = rt.nativeVerifierFailures
    r.messages = rt.nativeMessages
    rt.vm.setNativeWrapperHook(nil)
    r.line = "retirement between-units oneReading=\(oneReading) fired=\(r.fired) inside=\(r.inside) reusedBefore=\(r.reusedBefore) reusedWhileInside=\(r.reusedWhileInside) unit2WhileInside=\(r.secondStateWhileInside) reusedAfter=\(r.reusedAfter) answer=\(r.answer) nativeVerifierFailures=\(r.failures) \(rt.retireLine) messages=\(r.messages)"
    print(r.line)
    rt.stop(verifyHeap: false)
    return r
}

/// Two retirements in one pass of the publisher: the second unit is judged
/// by the workers' words read after its own state, so its range waits for
/// the worker inside it (one reuse while inside: unit 1's), and is given
/// out once it left.
@Test func aUnitRetiredDuringThePublishersPassIsJudgedByWordsReadAfterIt() throws {
    let r = try retireBetweenUnits()
    #expect(r.fired && r.inside, "\(r.line)")
    #expect(r.reusedWhileInside == 1 && r.secondStateWhileInside == NativeUnitState.retired,
            "unit 2's range was given out while worker 1 was inside its code: \(r.line)")
    #expect(r.reusedAfter == 2 && r.answer == 3000 * 3001 / 2, "\(r.line)")
    #expect(r.failures == 0, "\(r.messages)")
}

/// The broken variant: the words read once per pass, as on 0110a25. Unit
/// 2's range is given out with worker 1 inside its code; the verifier's
/// check at the reuse (the words read again there) names it, where the
/// check of the decision's own reading is silent.
@Test func readOnceForThePassTheSecondUnitsRangeIsGivenOutUnderAWorkerInside() throws {
    let r = try retireBetweenUnits(oneReading: true)
    #expect(r.fired && r.inside, "\(r.line)")
    #expect(r.reusedWhileInside == 2 && r.secondStateWhileInside == NativeUnitState.released, "\(r.line)")
    #expect(r.failures > 0 && r.messages.contains("inside its code"), "\(r.messages)")
}

// MARK: - while workers run

/// The hook of the native-loop tests, on the publisher thread: at
/// `.serviced` for unit 1 (its range just handled), the first time the unit
/// reads released, worker 1's code epoch word at that moment (an atomic).
final class ReleaseOrder: @unchecked Sendable {
    let vm: VM
    let released = Atomic<Bool>(false)
    let wordAtRelease = Atomic<UInt64>(0)
    init(vm: VM) { self.vm = vm }
    func at(_ point: Int32, _ m: UInt64) {
        guard point == NativePublishPoint.serviced.rawValue, m == 1, !released.load(ordering: .relaxed),
              vm.nativeUnitStates[1] == NativeUnitState.released else { return }
        wordAtRelease.store(vm.nativeCodeEpochWord(worker: 1), ordering: .relaxed)
        released.store(true, ordering: .releasing)
    }
}

/// What the native-loop test reads.
struct NativeLoopResult {
    var native = false
    var reused = false
    var retiredAt: UInt64 = 0
    var wordAtRelease: UInt64 = 0
    var leaves: UInt64 = 0
    var preemptions: UInt64 = 0
    var stopS = 0.0
    var totalS = 0.0
    var epochWaitMaxMs = 0.0
    var quietS = 0.0
    var failures: UInt64 = 0
    var reusedAtEnd: UInt64 = 0
    var iterations: Int64 = 0
    var line = ""
}

/// A worker in a native loop of unit 0 that does not return to the driver
/// of its own accord (`spinUntil`: a backward jump and a primitive send,
/// nothing interpreted; a slice of a minute): unit 1, which it does not use,
/// retires (its lines emptied by the test's seam), and the publisher
/// thread's reuse waits for the code epoch; the worker passes a point at
/// its next native poll (`nativeEpochLeaves`), and the range is given out.
/// Part 3's follow-up, item 5: no wall-clock bound decides. The wait for
/// the reuse ends on the reuse or on `quiet` seconds in which worker 1's
/// code epoch word did not change (the worker neither left native code nor
/// entered again); the order is the assertion: when the publisher found
/// unit 1 released, worker 1's word was past the retirement's E (it had
/// left the code it was in at the retirement and entered again, or was
/// outside). `noLeave`: the broken variant `nativeNoEpochLeave`.
func nativeLoopRetirement(noLeave: Bool, quiet: Double) throws -> NativeLoopResult {
    let rt = try retireRuntime(units: 3, generations: 2, assign: ringAssign, assignKey: "ring", thread: true) { c in
        c.sliceNs = 60_000_000_000
        c.nativeTestSwitches.nativeNoEpochLeave = noLeave
        // Inlined sends, part 1a: a native poll after a stop that unbound a
        // group leaves for the driver too; the broken variant ("no leave at
        // a native poll") turns that leave off as well.
        c.nativeDepSwitches.pollIgnoresUnbinding = noLeave
    }
    let order = ReleaseOrder(vm: rt.vm)
    var hook = unsafe NativePublishHook()
    unsafe hook.context = Unmanaged.passUnretained(order).toOpaque()
    unsafe hook.at = { ctx, point, m in unsafe Unmanaged<ReleaseOrder>.fromOpaque(ctx!).takeUnretainedValue().at(point, m) }
    rt.vm.setNativePublishHook(hook)
    let p = rt.spawn("spinUntil")
    let wide = underThreadSanitizer ? 600.0 : 120.0
    var r = NativeLoopResult()
    // Worker 1 inside native code: its code epoch word (an atomic) is not
    // quiescent.
    r.native = eventually(wide, margin: "retirement.nativeLoop.native") {
        rt.counter(.nativeGroupsPublished) == UInt64(rt.vm.nativeRequests) && rt.vm.nativeCodeEpochWord(worker: 1) != codeQuiescent
    }
    r.retiredAt = rt.vm.nativeCodeEpoch
    let t0 = now()
    #expect(rt.vm.unbindNativeForTest(rt.ring(0..<3)) == 3)
    r.stopS = Double(now() &- t0) / 1e9
    // The quiet wait: progress is a change of worker 1's word.
    var last = rt.vm.nativeCodeEpochWord(worker: 1)
    var lastChange = now()
    while !order.released.load(ordering: .acquiring) {
        let w = rt.vm.nativeCodeEpochWord(worker: 1)
        if w != last { last = w; lastChange = now() }
        if Double(now() &- lastChange) / 1e9 > quiet { break }
        usleep(500)
    }
    r.reused = order.released.load(ordering: .acquiring)
    r.totalS = Double(now() &- t0) / 1e9
    r.quietS = Double(now() &- lastChange) / 1e9
    r.wordAtRelease = order.wordAtRelease.load(ordering: .relaxed)
    if r.reused {
        printMargin("retirement.nativeLoop", .quiet, value: r.quietS, bound: quiet)
        printMargin("retirement.nativeLoop.total", .time, value: r.totalS, bound: nil)
    }
    rt.vm.setGlobalNow(11, Oop(smallInteger: 1))
    rt.waitAllTerminated(wide, margin: "retirement.nativeLoop.end")
    r.iterations = rt.result(p)
    // The worker is outside native code now: the range goes at the
    // publisher's next pass (the broken variant's only reuse).
    _ = eventually(wide) { rt.counter(.nativeRangesReused) == 1 }
    rt.vm.shutdown()
    // Inlined sends, part 1a: the poll after the unbinding stop may leave
    // first (`nativePollMustLeave`), before the publisher asks for the
    // epoch; either leave counts.
    r.leaves = rt.vm.nativeEpochLeaves + rt.vm.nativePollCounters.leftAfterStop
    r.preemptions = rt.vm.counters.preemptions
    r.epochWaitMaxMs = Double(rt.vm.nativeCodeEpochWaitMaxNs) / 1e6
    r.failures = rt.nativeVerifierFailures
    r.reusedAtEnd = rt.counter(.nativeRangesReused)
    r.line = "retirement native-loop: noLeave=\(noLeave) reused=\(r.reused) s=\(String(format: "%.4f", r.totalS)) stopS=\(String(format: "%.4f", r.stopS)) epochWaitMaxMs=\(String(format: "%.3f", r.epochWaitMaxMs)) quietS=\(String(format: "%.4f", r.quietS)) quietBound=\(quiet) retiredAt=\(r.retiredAt) wordAtRelease=\(r.wordAtRelease) leaves=\(r.leaves) preemptions=\(r.preemptions) iterations=\(r.iterations) reusedAtEnd=\(r.reusedAtEnd) \(rt.retireLine)"
    print(r.line)
    rt.stop(shutdown: false)
    return r
}

/// The range is released after the worker left the code it was in at the
/// retirement, never before, and it left at a native poll (no preemption:
/// the slice is a minute). The time is a margin, not the assertion.
@Test func aRetirementCompletesWhileAWorkerRunsANativeLoop() throws {
    let r = try nativeLoopRetirement(noLeave: false, quiet: underThreadSanitizer ? 600 : 60)
    #expect(r.native, "the loop never ran natively: \(r.line)")
    #expect(r.reused, "no reuse, worker 1's word unchanged for \(r.quietS) s: \(r.line)")
    #expect(r.wordAtRelease > r.retiredAt, "released while worker 1's word read \(r.wordAtRelease): \(r.line)")
    #expect(r.leaves > 0 && r.preemptions == 0, "\(r.line)")
    #expect(r.iterations > 0 && r.failures == 0, "\(r.line)")
}

/// The broken variant: with no leave at a native poll the worker keeps the
/// retired range for good; the wait ends on its quiet bound with no reuse
/// and no leave, and the range goes only once the loop ends.
@Test func withNoLeaveAtANativePollTheRangeWaitsForTheLoopToEnd() throws {
    let r = try nativeLoopRetirement(noLeave: true, quiet: 2)
    #expect(r.native, "\(r.line)")
    #expect(!r.reused && r.leaves == 0, "\(r.line)")
    #expect(r.reusedAtEnd == 1, "\(r.line)")
}

/// The race, driven: four Processes run the ring and a native loop of
/// unit 0 (`race`: `f0: 10`, then `spin: 20000`) while the test replaces
/// all six of the ring's methods and collects, a round every 20 ms, and the
/// publisher thread gives the retired ranges to the next generation; until
/// a retirement happened with a worker inside native code and each range
/// was reused at least twice (generations 16). Every Process answers right
/// (`race` answers -1 on a wrong ring), the verifier is silent, no
/// publication or retirement took a stop of its own.
@Test func aMethodReplacedWhileItRunsRetiresItsUnitAndItsRangeIsReused() throws {
    let rt = try retireRuntime(units: 3, generations: 16, assign: ringAssign, assignKey: "ring16", thread: true, background: 4)
    let ps = (0..<4).map { _ in rt.spawn("race") }
    let wide = underThreadSanitizer ? 600.0 : 120.0
    let t0 = now()
    var rounds = 0
    let done = eventually(wide, margin: "retirement.race") {
        if rt.counter(.nativeRangesReused) >= 4 && rt.counter(.nativeRetiredWhileInNative) > 0 { return true }
        rt.vm.replaceMethods(selectors: (0..<6).map { "f\($0):" })
        rt.vm.collect()
        rounds += 1
        usleep(20_000)
        return false
    }
    rt.vm.setGlobalNow(11, Oop(smallInteger: 1))
    rt.waitAllTerminated(wide, margin: "retirement.race.end")
    let answers = ps.map { rt.result($0) }
    rt.vm.shutdown()
    print("retirement race: rounds=\(rounds) s=\(String(format: "%.2f", Double(now() &- t0) / 1e9)) answers=\(answers) leaves=\(rt.vm.nativeEpochLeaves) nativeSends=\(rt.vm.nativeCounters.nativeSends) cross=\(rt.vm.nativeCrossUnitReturns) stops=\(rt.counter(.nativePublicationStops)) \(rt.retireLine)")
    #expect(done, "rounds \(rounds): \(rt.retireLine)")
    #expect(answers.allSatisfy { $0 > 0 })
    #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
    #expect(rt.counter(.nativePublicationStops) == 0)
    rt.stop(shutdown: false)
}

// MARK: - a publication into a unit a stop retired

/// The hook of the next test: at `.requested` for method `a` (the
/// publisher not yet a participant), the unit of `b`'s group retires (its
/// one bound method unbound by the test's seam, in a host stop).
final class RetireAtRequest: @unchecked Sendable {
    let vm: VM
    let a: Oop, b: Oop
    let fired = Atomic<Bool>(false)
    init(vm: VM, a: Oop, b: Oop) { self.vm = vm; self.a = a; self.b = b }
    func at(_ point: Int32, _ m: UInt64) {
        guard point == NativePublishPoint.requested.rawValue, m == a.raw, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        _ = vm.unbindNativeForTest([b])
    }
}

/// The publisher chose unit 1 for f1:'s group; before it became a
/// participant a stop retired unit 1 (f0:, its one bound method, unbound).
/// Under participation it finds the unit retired, defers the request to the
/// range's next generation, and publishes it there once the range is given
/// out: no line names a retired unit.
@Test func aPublicationIntoAUnitThatRetiredMeanwhileGoesToItsNextGeneration() throws {
    let rt = try retireRuntime(units: 3, generations: 2, assign: ringAssign, assignKey: "ring", start: false) { c in
        c.nativeRequestOrder = .byUnit
    }
    let box = RetireAtRequest(vm: rt.vm, a: rt.method("f1:"), b: rt.method("f0:"))
    var hook = unsafe NativePublishHook()
    unsafe hook.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.at = { ctx, point, m in unsafe Unmanaged<RetireAtRequest>.fromOpaque(ctx!).takeUnretainedValue().at(point, m) }
    rt.vm.setNativePublishHook(hook)
    rt.publishAll()
    rt.vm.withWorldStopped {}
    let fired = box.fired.load(ordering: .relaxed)
    print("retirement publish-into-retired: fired=\(fired) \(rt.retireLine) messages=\(rt.nativeMessages)")
    #expect(fired)
    #expect(rt.counter(.nativeUnitsRetired) == 1 && rt.counter(.nativeRangesReused) == 1 && rt.counter(.nativeRequestsDeferred) >= 1)
    #expect(rt.vm.nativeUnitStates[1] == NativeUnitState.released && rt.vm.nativeUnitGroups[3] == 2)
    #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
    rt.stop()
}
