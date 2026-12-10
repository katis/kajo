import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// The native tier, compiling in the process, part 2b
// (docs/modules/native-tier-compile.md "Part 2b"; the model's
// `weakRequest`): a request for native code is a slot of a weak list, not a
// pending root. A death stop clears a dead method's slot, a forwarding stop
// rewrites a forwarded method's, and the publisher reads the slot only
// inside its participation. The vehicle: the ring of LateBindingTests in
// three units bound late, published by the test (no publisher thread).

/// The hook of the death test: at `.requested` for method `target` (the
/// publisher not yet a participant), the method is replaced by a copy and
/// collected, in host stops on the publisher's own thread.
final class KillAtRequest: @unchecked Sendable {
    let vm: VM
    let target: Oop
    let fired = Atomic<Bool>(false)
    init(vm: VM, target: Oop) { self.vm = vm; self.target = target }
    func at(_ point: Int32, _ m: UInt64) {
        guard point == NativePublishPoint.requested.rawValue, m == target.raw, !fired.load(ordering: .relaxed) else { return }
        fired.store(true, ordering: .relaxed)
        vm.replaceMethods([target])
        vm.collect()
    }
}

struct WeakRequestResult {
    let fired: Bool
    let dead: UInt64
    let dropped: UInt64
    let published: UInt64
    let requests: Int
    let failures: UInt64
    let messages: String
}

/// f1:'s request (one of the bind's) taken by the publisher; before it
/// becomes a participant f1: is replaced and dies. Every request is then
/// published or dropped and a stop's verifier runs.
func weakRequestRound(_ switches: @escaping (inout NativeCompileTestSwitches) -> Void = { _ in }) throws -> WeakRequestResult {
    let rt = try retireRuntime(units: 3, generations: 1, assign: ringAssign, assignKey: "ring", start: false) { c in
        switches(&c.nativeCompileSwitches)
    }
    let box = KillAtRequest(vm: rt.vm, target: rt.method("f1:"))
    var hook = unsafe NativePublishHook()
    unsafe hook.context = Unmanaged.passUnretained(box).toOpaque()
    unsafe hook.at = { ctx, point, m in unsafe Unmanaged<KillAtRequest>.fromOpaque(ctx!).takeUnretainedValue().at(point, m) }
    rt.vm.setNativePublishHook(hook)
    rt.publishAll()
    rt.vm.withWorldStopped {}
    let r = WeakRequestResult(fired: box.fired.load(ordering: .relaxed), dead: rt.counter(.nativeRequestsDead),
                              dropped: rt.counter(.nativeRequestsDropped), published: rt.counter(.nativeGroupsPublished),
                              requests: rt.vm.nativeRequests, failures: rt.nativeVerifierFailures, messages: rt.nativeMessages)
    print("weak-request death fired=\(r.fired) requests=\(r.requests) published=\(r.published) dead=\(r.dead) dropped=\(r.dropped) atRunTime=\(rt.counter(.nativeRequestsAtRunTime)) unboundDeath=\(rt.counter(.nativeUnboundDeath)) failures=\(r.failures) messages=\(r.messages)")
    rt.stop(verifyHeap: r.failures == 0)
    return r
}

/// The request's method dies between its taking and the publisher's
/// participation: the publisher finds the slot cleared, drops the request
/// as dead, and binds nothing for it; every other request (the bind's and
/// the copy's, made at its install) is published.
@Test func aRequestWhoseMethodDiesBeforeItsTurnIsDroppedAsDead() throws {
    let r = try weakRequestRound()
    #expect(r.fired)
    #expect(r.dead == 1 && r.dropped == 0)
    #expect(r.published == UInt64(r.requests), "the bind's other requests and the copy's: \(r.published) of \(r.requests) + 1 - 1")
    #expect(r.failures == 0, "\(r.messages)")
}

/// The broken variants: the death pass leaves the dead method's slot, or
/// the publisher uses the slot as it read it before `enterVM`; either way
/// it reads the freed entry, and its check (a native verifier failure)
/// says so.
@Test(arguments: ["nativeDeathLeavesRequest", "nativeRequestReadOutside"])
func withoutTheWeakRequestsRuleThePublisherReadsAFreedEntry(_ variant: String) throws {
    let r = try weakRequestRound { s in
        if variant == "nativeDeathLeavesRequest" { s.nativeDeathLeavesRequest = true } else { s.nativeRequestReadOutside = true }
    }
    print("weak-request broken=\(variant) failures=\(r.failures) dead=\(r.dead)")
    #expect(r.fired && r.failures > 0 && r.dead == 0)
    #expect(r.messages.contains("holds no method"), "\(r.messages)")
}

/// A forward before the publication: the slot follows the forward and the
/// comparison drops the request (f4:'s content is not f1:'s group); with
/// the slot left (`nativeForwardLeavesRequest`) the publisher reads the
/// forwarded method's freed entry.
func forwardLeavesRound(broken: Bool) throws -> WeakRequestResult {
    let rt = try retireRuntime(units: 3, generations: 1, assign: ringAssign, assignKey: "ring", start: false) { c in
        c.nativeCompileSwitches.nativeForwardLeavesRequest = broken
    }
    #expect(rt.vm.forwardMethods([rt.method("f1:")], to: [rt.method("f4:")]))
    rt.publishAll()
    rt.vm.withWorldStopped {}
    let r = WeakRequestResult(fired: true, dead: rt.counter(.nativeRequestsDead), dropped: rt.counter(.nativeRequestsDropped),
                              published: rt.counter(.nativeGroupsPublished), requests: rt.vm.nativeRequests,
                              failures: rt.nativeVerifierFailures, messages: rt.nativeMessages)
    print("weak-request forward broken=\(broken) requests=\(r.requests) published=\(r.published) dropped=\(r.dropped) dead=\(r.dead) failures=\(r.failures) messages=\(r.messages)")
    rt.stop(verifyHeap: r.failures == 0)
    return r
}

@Test func aForwardedMethodsRequestFollowsTheForward() throws {
    let r = try forwardLeavesRound(broken: false)
    #expect(r.dropped == 1 && r.failures == 0, "\(r.messages)")
}

@Test func withTheSlotLeftByTheForwardThePublisherReadsAFreedEntry() throws {
    let r = try forwardLeavesRound(broken: true)
    #expect(r.failures > 0 && r.messages.contains("holds no method"), "\(r.messages)")
}
