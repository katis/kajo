import Foundation
import Testing
@testable import KajoVM

// Inlined sends, part 1a (docs/modules/inlined-sends.md, "Tests (1a)"; the
// model's `dependency` configurations): a bound group may depend on other
// methods. No inlined code exists in this part, so the test seam declares
// the dependencies of a method's next publication
// (`VM.declareNativeDependencies`): `depSpin:` (unit 0, a loop with no
// send, so that it polls only at its backward jump and no return reads its
// line) depends on `f5:` (unit 2), which it does not send. The rules under test, each with its broken variant:
//  - the stop that finds the dependency dead unbinds the dependent group
//    (`depDeathKeepsGroup`: the verifier fails at that stop);
//  - the stop that forwards it does the same (`depForwardKeepsGroup`);
//  - a worker parked at a poll in the dependent's loop leaves for the
//    driver after that stop and the loop goes on interpreted, right answer
//    (`pollIgnoresUnbinding`: the worker stays in the unbound group's code,
//    shown by the polls' counter and the worker's code epoch word);
//  - a publication whose dependency died or was forwarded between the
//    declaration and the publication is dropped (`publishIgnoresDeps`: the
//    group is bound naming a freed entry, which the verifier reports);
//  - a dependency's entry taken by another method after its death is named
//    by no bound group.

enum DepEvent: String { case death, forward }

let depSrc = retireSrc + """

method UndefinedObject depSpin: temps=1
  push_int 0
  store_temp 1
again:
  push_temp 1
  push_int 1
  add
  store_temp 1
  push_temp 0
  push_int 1
  at
  is_nil
  jump_if_true again
  push_temp 1
  return_top
end
method UndefinedObject depRaise: temps=0
  push_temp 0
  push_int 1
  push_int 1
  at_put
  return_top
end
"""

/// The ring's units over `depSrc`, bound late, the publisher driven by the
/// test.
func depRuntime(start: Bool = true, stress: StressFlags = [], configure: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try Runtime(depSrc, background: 1, start: start, stress: stress, configure: { c in
        c.nativeBindLate = true
        c.nativePublisherThread = false
        configure(&c)
    }, native: false, units: { try NativeTest.units(for: $0, units: 3, generations: 2, assignKey: "dep", assign: ringAssign) })
}

struct DepRoundResult {
    var event = ""
    var bound = false
    var inside = false
    var unboundAfter = false
    var left = false
    var stillInside = false
    var answer: Int64 = 0
    var line = ""
}

/// A dependency of `spinUntil` dies (replaced, then collected) or is
/// forwarded (to `f4:`) while worker 1 runs `spinUntil`'s compiled loop.
/// Inlined sends, part 3, step 0, item 1: with `allocation` every
/// allocation collects (`collectAtEveryAllocation`, the random suite's
/// configuration that chased this event) and the death comes from the
/// collection of an allocation (the host's Array), not from a collection
/// asked for.
func depLoopRound(_ event: DepEvent, allocation: Bool = false,
                  configure: (inout NativeDepTestSwitches) -> Void = { _ in }) throws -> DepRoundResult {
    let rt = try depRuntime(stress: allocation ? .collectAtEveryAllocation : []) { c in
        c.sliceNs = 60_000_000_000
        configure(&c.nativeDepSwitches)
    }
    var r = DepRoundResult()
    r.event = event.rawValue
    let m = rt.method("depSpin:"), d = rt.method("f5:"), to = rt.method("f4:")
    rt.vm.declareNativeDependencies(m, [d])
    rt.publishAll()
    r.bound = rt.vm.isNativeBound(m)
    let flag = rt.vm.newArray(1)
    let p = rt.spawn("depSpin:", [flag])
    let wide = underThreadSanitizer ? 600.0 : 120.0
    r.inside = eventually(wide, margin: "dep.\(event.rawValue).inside") { rt.vm.nativeCodeEpochWord(worker: 1) != codeQuiescent }
    switch event {
    case .death:
        _ = rt.vm.replaceMethods([d])
        if allocation { _ = rt.vm.newArray(1) } else { rt.vm.collect() }
    case .forward:
        #expect(rt.vm.forwardMethods([d], to: [to]), "the forward was refused: \(rt.vm.lastForwardRefusal ?? "")")
    }
    r.unboundAfter = !rt.vm.isNativeBound(m)
    // The worker's way out: the next poll after the stop leaves for the
    // driver, which finds the line empty and interprets.
    r.left = eventually(wide, margin: "dep.\(event.rawValue).left") {
        rt.vm.nativePollCounters.leftAfterStop > 0 || rt.vm.nativePollCounters.ignored > 0
    }
    // Give the loop time to come round to more polls (a few slices' worth
    // of its own iterations, not a clock: the polls' counters).
    let polls0 = rt.vm.nativePollCounters
    _ = eventually(underThreadSanitizer ? 60 : 10) { rt.vm.nativePollCounters.ignored > polls0.ignored + 2 || polls0.leftAfterStop > 0 }
    r.stillInside = rt.vm.nativeCodeEpochWord(worker: 1) != codeQuiescent
    // The flag raised by a store with no stop (as `setGlobalNow` does): the
    // loop's worker holds its slice for a minute, so no Process could.
    rt.image.om.store(flag, 0, Oop(smallInteger: 1))
    rt.waitAllTerminated(wide, margin: "dep.\(event.rawValue).end")
    r.answer = rt.result(p)
    rt.vm.release(p)
    rt.vm.shutdown()
    let pc = rt.vm.nativePollCounters
    r.line = "dep-loop event=\(event.rawValue) allocation=\(allocation) bound=\(r.bound) inside=\(r.inside) unboundAfter=\(r.unboundAfter) left=\(r.left) "
        + "stillInside=\(r.stillInside) answer=\(r.answer) depGroups=\(rt.counter(.nativeDepGroups)) "
        + "depUnboundDeath=\(rt.counter(.nativeDepUnboundDeath)) depUnboundForward=\(rt.counter(.nativeDepUnboundForward)) "
        + "pollsLeftAfterStop=\(pc.leftAfterStop) pollsIgnored=\(pc.ignored) failures=\(rt.nativeVerifierFailures) \(rt.retireLine)"
    print(r.line)
    if rt.nativeVerifierFailures > 0 { print("dep-loop messages: \(rt.nativeMessages)") }
    rt.stop(shutdown: false)
    return r
}

/// A publication whose declared dependency died or was forwarded after the
/// declaration and before the publication.
func depPublicationRound(_ event: DepEvent, ignore: Bool = false) throws -> (dropped: UInt64, bound: Bool, failures: UInt64, line: String) {
    let rt = try depRuntime { c in c.nativeDepSwitches.publishIgnoresDeps = ignore }
    let m = rt.method("depSpin:"), d = rt.method("f5:"), to = rt.method("f4:")
    rt.vm.declareNativeDependencies(m, [d])
    switch event {
    case .death:
        _ = rt.vm.replaceMethods([d])
        rt.vm.collect()
    case .forward:
        #expect(rt.vm.forwardMethods([d], to: [to]))
    }
    rt.publishAll()
    let bound = rt.vm.isNativeBound(m)
    // A host stop right after the publication (its verifier runs at the
    // end): which groups name the dependency now. A collection would find
    // the gone dependency dead and unbind its dependents first.
    let named = rt.vm.nativeDependents(of: d).count
    let dropped = rt.counter(.nativeDepPublishDropped)
    let failures = rt.nativeVerifierFailures
    let line = "dep-publication event=\(event.rawValue) ignore=\(ignore) dropped=\(dropped) bound=\(bound) named=\(named) depGroups=\(rt.counter(.nativeDepGroups)) failures=\(failures) messages=\(rt.nativeMessages)"
    print(line)
    rt.stop(verifyHeap: !ignore)
    return (dropped, bound, failures, line)
}

@Suite(.serialized)
struct DependencyTests {
    @Test(arguments: [DepEvent.death, .forward])
    func aDependencysEventUnbindsTheGroupAndTheLoopGoesOnInterpreted(_ e: DepEvent) throws {
        let r = try depLoopRound(e)
        #expect(r.bound && r.inside, "\(r.line)")
        #expect(r.unboundAfter, "the dependent group is still bound: \(r.line)")
        #expect(r.left && !r.stillInside, "the worker did not leave the unbound group's code: \(r.line)")
        #expect(r.answer > 0, "\(r.line)")
        #expect(r.line.contains("failures=0"), "\(r.line)")
        #expect(r.line.contains(e == .death ? "depUnboundDeath=1" : "depUnboundForward=1"), "\(r.line)")
    }

    /// The stop keeps the dependent group (the rule off): the verifier at
    /// that stop reports a bound group that names a dependency that died or
    /// was forwarded in it.
    @Test(arguments: [DepEvent.death, .forward])
    func withTheGroupKeptTheVerifierReportsTheDependency(_ e: DepEvent) throws {
        let r = try depLoopRound(e) { s in
            if e == .death { s.depDeathKeepsGroup = true } else { s.depForwardKeepsGroup = true }
        }
        #expect(!r.unboundAfter, "the broken variant unbound the group: \(r.line)")
        #expect(!r.line.contains("failures=0"), "the verifier was silent: \(r.line)")
    }

    /// A poll after the stop goes on (the rule off): the worker stays in the
    /// unbound group's code, polls and is counted, and never leaves.
    @Test(arguments: [DepEvent.death, .forward])
    func withThePollGoingOnTheWorkerStaysInUnboundCode(_ e: DepEvent) throws {
        let r = try depLoopRound(e) { s in s.pollIgnoresUnbinding = true }
        #expect(r.unboundAfter, "\(r.line)")
        #expect(r.line.contains("pollsLeftAfterStop=0") && !r.line.contains("pollsIgnored=0"), "\(r.line)")
        #expect(r.stillInside, "the worker left native code: \(r.line)")
    }

    /// Inlined sends, part 3, step 0, item 1: what the random suite with a
    /// replacing thread chased under `collectEveryAllocation` (a group
    /// unbound for a dependency while every allocation collects), held: the
    /// dependency dies in the collection of the host's next allocation, the
    /// group is unbound and the loop goes on interpreted. Its broken variant
    /// (`depDeathKeepsGroup`) keeps the group and the verifier reports it.
    @Test(arguments: [false, true])
    func aDependencyThatDiesInAnAllocationsCollectionUnbindsTheGroup(_ broken: Bool) throws {
        let r = try depLoopRound(.death, allocation: true) { s in s.depDeathKeepsGroup = broken }
        #expect(r.bound && r.inside, "\(r.line)")
        if broken {
            #expect(!r.unboundAfter, "the broken variant unbound the group: \(r.line)")
            #expect(!r.line.contains("failures=0"), "the verifier was silent: \(r.line)")
        } else {
            #expect(r.unboundAfter && r.line.contains("depUnboundDeath=1"), "the dependent group is still bound: \(r.line)")
            #expect(r.left && !r.stillInside && r.answer > 0, "\(r.line)")
            #expect(r.line.contains("failures=0"), "\(r.line)")
        }
    }

    @Test(arguments: [DepEvent.death, .forward])
    func aPublicationWhoseDependencyWentIsDropped(_ e: DepEvent) throws {
        let r = try depPublicationRound(e)
        #expect(r.dropped == 1 && !r.bound && r.failures == 0, "\(r.line)")
    }

    /// `publishIgnoresDeps`: the group is bound naming the dependency's
    /// freed or forwarded entry; the verifier at the next stop reports it.
    @Test(arguments: [DepEvent.death, .forward])
    func withTheSlotsNotReadAgainTheGroupNamesAGoneDependency(_ e: DepEvent) throws {
        let r = try depPublicationRound(e, ignore: true)
        #expect(r.dropped == 0 && r.bound, "\(r.line)")
        #expect(r.failures > 0, "the verifier was silent: \(r.line)")
    }

    /// After the dependency's death another method takes its entry (copies
    /// of a decoy until one lands there): no bound group names the entry.
    /// With `depDeathKeepsGroup` one does.
    @Test(arguments: [false, true])
    func aDeadDependencysEntryTakenAgainIsNamedByNoGroup(_ keep: Bool) throws {
        let rt = try depRuntime { c in c.nativeDepSwitches.depDeathKeepsGroup = keep }
        let m = rt.method("depSpin:"), d = rt.method("f5:")
        rt.vm.declareNativeDependencies(m, [d])
        rt.publishAll()
        #expect(rt.vm.isNativeBound(m))
        _ = rt.vm.replaceMethods([d])
        rt.vm.collect()
        let freed = !rt.vm.inspect { om in om.isUsedReference(d) && om.classIndex(of: d) == WellKnown.method }
        var landed = false, tries = 0
        var decoy = rt.method("f3:")
        while freed && tries < 5000 && !landed {
            tries += 1
            guard let c = rt.vm.replaceMethods([decoy]).first else { break }
            if c == d { landed = true }
            decoy = c
        }
        let named = rt.vm.nativeDependents(of: d)
        let line = "dep-reuse keep=\(keep) freed=\(freed) landed=\(landed) tries=\(tries) dependents=\(named.count) bound=\(rt.vm.isNativeBound(m)) failures=\(rt.nativeVerifierFailures)"
        print(line)
        #expect(freed, "\(line)")
        if keep {
            #expect(named == [m], "\(line)")
        } else {
            #expect(named.isEmpty && !rt.vm.isNativeBound(m) && rt.nativeVerifierFailures == 0, "\(line)")
        }
        rt.stop(verifyHeap: !keep)
    }
}
