#if KAJO_SEEDED
// The VM's broken variants under seeds (docs/modules/seeded-scheduler.md,
// part 5, part1/rules/variants-rule.txt): each scenario of an existing
// test without its hand-made forcing (no hook, no pause, no widened window,
// no start gate, one round), the existing check unchanged; the seed alone
// decides whether the broken protocol shows. Compiled only in the seeded
// build.

import Foundation
import Testing
@testable import KajoVM

enum SeededVariant: String, CaseIterable, Sendable {
    case stopReleasedAsParked, publishBeforeClearing, internNoSecondLookup, youngDeletionBarrier, hazardRule, enterZero
    // docs/modules/seeded-points.md, part 5: on the taken VM words
    case secondHandshake, handshakeStackScan
    // The native tier's core, part 2 (docs/modules/native-tier-core.md):
    // the publication's broken variants, the publisher on one thread and a
    // forwarding stop (or two empty stops) on another
    case publishWithoutRecheck, publishOutsideParticipation, publishLineBeforeUnit
    // Part 3: the reuse of a retired range: one thread runs the ring in a
    // native loop on worker 1 while another retires unit 2 (its groups
    // unbound by the test's seam, the methods kept), stops once more (the
    // module 6 variant), and asks for the range; the verifier at the next
    // stop is the check. The death variants decide in a stop alone.
    case nativeReuseWithoutCodeEpoch, nativeReuseOnStopEpoch, nativeDeathKeepsLine, nativeDeathBeforeBound
    // Part 3's follow-up: the words read once per pass of the publisher.
    // Worker 1 runs the ring (units 1 and 2) while one thread retires unit
    // 1 and then unit 2, each in a stop of its own, and another asks for
    // the ranges; the verifier's check at the reuse is the check.
    case nativeReuseOneReading
    // Part 2b of docs/modules/native-tier-compile.md: the weak request's
    // rules. One thread publishes every request of the ring bound late
    // while another replaces f1: and collects (its request's slot is
    // cleared) or forwards f1: to f4: (its slot is rewritten); the
    // publisher's check and the verifier at the next stop are the check.
    case nativeDeathLeavesRequest, nativeRequestReadOutside, nativeForwardLeavesRequest
    // Part 3a of docs/modules/native-tier-compile.md: the compile thread's
    // scenarios (part 2c built none). One thread runs the compile thread's
    // steps (`compileNativeNext`) while another replaces f1: and collects
    // after a worker's request for it was queued: with the request a raw
    // oop (`jitRequestNoSlot`) the facts reader's check is the check. And
    // one thread compiles a batch of the ring (every method a request) while
    // another unbinds every group published so far in a stop (the tests'
    // seam, as a death): with `jitPublishIntoRetired` a later group goes
    // into the retired unit and the verifier at the next stop says so.
    case jitRequestNoSlot, jitPublishIntoRetired
    // Inlined sends, part 1a (docs/modules/inlined-sends.md): a bound
    // group's dependencies. `depSpin:` names `f5:` (the seam); one thread
    // publishes every request of the units bound late while another kills
    // `f5:` (replaced, collected) or forwards it to `f4:`; the verifier at
    // the next stop is the check. And one thread runs `depSpin:` natively on
    // worker 1 while another kills `f5:`: a poll after that stop that goes
    // on in the unbound group's code is the check (the polls' counter).
    case depDeathKeepsGroup, depForwardKeepsGroup, publishIgnoresDeps, pollIgnoresUnbinding
    // Inlined sends, part 1b, step 0, item 1: `loopP:` names `f5:` (the
    // seam) and is compiled; one thread runs it natively on worker 1 while
    // another forwards `f5:` (a stop unbinds `loopP:`), asks for `loopP:`
    // again and compiles it: published while worker 1 is still inside the
    // code it was in at that stop is the check (the verifier at the next
    // stop).
    case republishBeforeCodeEpoch
    // Calling C, part 3 (docs/modules/ffi-leave-vm.md): a worker in C goes
    // away. Worker 1 runs `cLoop:` (a C call that sleeps, then one that
    // answers, forty times) while the host stops the world three times
    // (`awayNoDoor`: the stop verifier's "came back from C while the stop's
    // work ran" is the check), or while worker 2 allocates through its own
    // nursery's collections with the loop's answer in a young Array only
    // worker 1's stack holds (`awayNotScanned`: the answer and the heap
    // verifier are the check).
    case awayNoDoor, awayNotScanned
    // Calling C, part 4a (docs/modules/ffi-call-price.md): the fast way's
    // store-then-load pairs in `awayNoDoor`'s scenario (forty calls on
    // worker 1, three host stops), each broken: no load after "back", the
    // stopper's read before its store, "back" read as away (the stop
    // verifier's "came back from C while the stop's work ran" or the
    // answer is the check), and no load after "away" (a stopper that read
    // the worker inside is woken by nobody: the run's end is the check).
    case fastNoLoadAfterBack, fastStopperLoadsFirst, fastBackReadAsAway, fastNoLoadAfterAway

    /// The run's options: the default, or the VM words' points off for a
    /// search that asks whether they were needed (KAJO_SEEDED_WORD_POINTS=off).
    static var options: SeededOptions {
        var o = SeededOptions()
        if ProcessInfo.processInfo.environment["KAJO_SEEDED_WORD_POINTS"] == "off" { o.vmWordPoints = false }
        return o
    }

    /// One run of the scenario with the switch broken or at its rule value.
    /// `numbers["failed"]` is 1 when the existing check fails.
    func run(seed: UInt64, broken: Bool) -> SeededOutcome<SeededVMResult> {
        run(seed: seed, broken: broken, options: Self.options)
    }

    /// One run with the options given (the hit count's arms).
    func run(seed: UInt64, broken: Bool, options: SeededOptions) -> SeededOutcome<SeededVMResult> {
        Seeded.run(seed: seed, options: options) { () -> SeededVMResult in
            var r = SeededVMResult()
            do { try self.body(broken: broken, &r) } catch { r.failures.append("runtime: \(error)") }
            return r
        }
    }

    private func body(broken: Bool, _ r: inout SeededVMResult) throws {
        switch self {
        case .stopReleasedAsParked:
            // SafepointTests.backToBackStopsDoNotLetReleasedWorkersRun: seven
            // workers churn while the host stops the world twice back to
            // back, once (its test repeats up to 400 stops).
            let rt = try Runtime(churnSrc, background: 7, heapBlocks: 512, configure: {
                $0.testSwitches.countReleasedAsParked = broken
            }, native: false)
            for _ in 0..<7 { rt.spawn("churn:", [int(3_000)]) }
            rt.vm.withWorldStopped {}
            rt.vm.withWorldStopped {}
            let failed = rt.vm.counters.stopVerifierFailures > 0
            r.numbers["failed"] = failed ? 1 : 0
            if broken { rt.vm.terminateAll() }
            if !seededWait({ rt.vm.liveProcessCount == 0 }) { r.failures.append("Processes still live") }
            seededStop(rt, verifyHeap: !broken, &r)
        case .publishBeforeClearing:
            // ProcessRootsTests.aSuspendedProcessIsPublishedAfterClearingCurrent:
            // two Processes yield and allocate on three workers while the
            // host collects; no perturbation (its test widens the window
            // with perturbWindow and runs up to 20 000 stops).
            let rt = try Runtime(yieldLoopSrc, background: 3, heapBlocks: 256, configure: {
                $0.testSwitches.publishBeforeClearing = broken
            }, native: false)
            let n: Int64 = 200
            let ps = (0..<2).map { _ in rt.spawn("yieldLoop:", [int(n)]) }
            while rt.vm.liveProcessCount > 0 {
                rt.vm.collect()
                if broken && rt.vm.counters.scheduleVerifierFailures > 0 { break }
            }
            let failed = rt.vm.counters.scheduleVerifierFailures > 0
            r.numbers["failed"] = failed ? 1 : 0
            if !seededWait({ rt.vm.liveProcessCount == 0 }) { r.failures.append("Processes still live") }
            if !broken {
                for p in ps where rt.vm.result(of: p) != int((n - 1) * n / 2) { r.failures.append("answer \(rt.vm.result(of: p))") }
            }
            seededStop(rt, verifyHeap: !broken, &r)
        case .internNoSecondLookup:
            // SymbolInterningTests.withoutTheSecondLookupTwoSymbolsOfTheSameBytesAppear:
            // eight Processes on seven workers intern the same names, one
            // round, no start gate (its test starts them at a gate, up to
            // 40 rounds of 300 names).
            let rt = try Runtime(internAllSrc, background: 7, heapBlocks: 4096, configure: { c in
                c.verifySymbols = true
                c.marking.enabled = true
                c.testSwitches.internNoSecondLookup = broken
            }, native: false)
            let names = (0..<40).map { "d\($0)" }
            let ps = (0..<8).map { _ in rt.spawn("internAll:", [rt.vm.newStringArray(names)]) }
            if !seededWait({ rt.vm.liveProcessCount == 0 }) { r.failures.append("Processes still live") }
            let answers = ps.map { p -> [Oop] in
                let a = rt.vm.result(of: p)
                return rt.vm.inspect { om in (0..<names.count).map { om.load(a, $0) } }
            }
            let dup = (0..<names.count).filter { i in Set(answers.map { $0[i] }).count > 1 }.count
            rt.vm.scavenge()
            r.numbers["duplicates"] = UInt64(dup)
            let failed = dup > 0 || rt.vm.counters[.symbolVerifierFailures] > 0
            r.numbers["failed"] = failed ? 1 : 0
            for p in ps { rt.vm.release(p) }
            seededStop(rt, verifyHeap: !broken, &r)
        case .youngDeletionBarrier:
            // YoungCollectionTests.withoutTheYoungDeletionBarrierTheValueIsLost:
            // P holds Y in nursery 1; a helper thread collects nursery 1
            // while another runs the thief on worker 2 (its test runs the
            // thief from a collector hook at H1).
            let rt = try youngRuntime(.offload) { $0.young.testSwitches.youngDeletionBarrier = !broken }
            let sem = rt.semaphore(global: 10)
            rt.spawn("mkP")
            _ = rt.vm.runOneSlice(worker: 1)
            let thief = rt.spawn("steal")
            let collector = toySpawn { rt.vm.collectYoung(worker: 1) }
            let worker2 = toySpawn { _ = rt.vm.runOneSlice(worker: 2) }
            collector.join()
            worker2.join()
            let f = rt.image.om.counters.verifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            if f == 0 {
                rt.vm.signal(sem)
                _ = rt.vm.runOneSlice(worker: 2)
                if rt.vm.result(of: thief) != int(42) { r.failures.append("thief answered \(rt.vm.result(of: thief))") }
            }
            seededStop(rt, verifyHeap: f == 0, &r)
        case .hazardRule:
            // RelocationTests.withoutTheHazardCheckThePrimitivesStoreIsLost:
            // worker 1 holds a's body under a hazard and stores through it
            // on one thread while the relocator runs on another (its test
            // runs the whole pass inside the hazard on one thread).
            let rt = try relocRuntime { $0.testSwitches.hazardRule = !broken }
            _ = rt.runInt("mkSparse:", 4000)
            rt.scavenge()
            rt.vm.setGlobal(7, rt.image.nilObject)
            rt.vm.startCycle()
            _ = rt.vm.markStep(10_000_000)
            rt.vm.finalMark()
            let a = rt.kept(0)
            let holder = toySpawn {
                rt.vm.enter(worker: 1)
                let body = rt.vm.hazardAcquireForTest(worker: 1, slot: 0, a)
                rt.image.om.storeSlot(atState: body, 0, Oop(smallInteger: 99).raw)
                rt.vm.hazardReleaseForTest(worker: 1, slot: 0)
                rt.vm.leave(worker: 1)
            }
            let relocator = toySpawn { rt.vm.relocate() }
            holder.join()
            relocator.join()
            let seen = rt.image.om.load(a, 0) == Oop(smallInteger: 99)
            r.numbers["failed"] = seen ? 0 : 1
            seededStop(rt, verifyHeap: seen, &r)
        case .enterZero:
            // RelocationTests.withoutTheEpochZeroAtEnterTheBlockIsFreedUnderTheWorker:
            // worker 1 enters, loads a's body offset and stays inside while
            // the relocator runs on another thread (its test stops the
            // entering worker inside enterVM's window with a hook).
            let rt = try relocRuntime { $0.testSwitches.enterZero = !broken }
            _ = rt.runInt("mkSparse:", 4000)
            rt.scavenge()
            rt.vm.setGlobal(7, rt.image.nilObject)
            rt.vm.startCycle()
            _ = rt.vm.markStep(10_000_000)
            rt.vm.finalMark()
            let a = rt.kept(0)
            let state = EnterState()
            let enterer = toySpawn {
                rt.vm.enter(worker: 1)
                state.block = BlockHeap.block(ofOffset: rt.vm.stateWord(of: a) & ~EntryState.relocatingBit)
                state.loaded = true
                Sleep.yield()
                state.inside = false
                rt.vm.leave(worker: 1)
            }
            let relocator = toySpawn {
                rt.vm.relocate()
                if state.loaded && state.inside && !rt.vm.isBlockInUseNow(state.block) { state.freedUnder = true }
            }
            enterer.join()
            relocator.join()
            r.numbers["failed"] = state.freedUnder ? 1 : 0
            seededStop(rt, verifyHeap: !state.freedUnder, &r)
        case .secondHandshake:
            // YoungCollectionTests.withoutTheSecondHandshakeTheDeletionRecordIsNeverSeen:
            // youngDeletionBarrier's scenario with the drain round left out
            // (its test runs the thief from a collector hook at H1).
            let rt = try youngRuntime(.offload) { $0.young.testSwitches.secondHandshake = !broken }
            let sem = rt.semaphore(global: 10)
            rt.spawn("mkP")
            _ = rt.vm.runOneSlice(worker: 1)
            let thief = rt.spawn("steal")
            let collector = toySpawn { rt.vm.collectYoung(worker: 1) }
            let worker2 = toySpawn { _ = rt.vm.runOneSlice(worker: 2) }
            collector.join()
            worker2.join()
            let f = rt.image.om.counters.verifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            if f == 0 {
                rt.vm.signal(sem)
                _ = rt.vm.runOneSlice(worker: 2)
                if rt.vm.result(of: thief) != int(42) { r.failures.append("thief answered \(rt.vm.result(of: thief))") }
            }
            seededStop(rt, verifyHeap: f == 0, &r)
        case .publishWithoutRecheck, .publishOutsideParticipation, .publishLineBeforeUnit:
            // LateBindingTests' broken variants without their hooks: the
            // ring's methods in three units bound late, one thread publishes
            // every request while another forwards f1: to f4: (or, for the
            // unit's order, stops the world twice); then a stop, whose
            // verifier is the check.
            let rt = try unitRuntime(late: true, thread: false, start: false) { s in
                switch self {
                case .publishWithoutRecheck: s.publishWithoutRecheck = broken
                case .publishOutsideParticipation: s.publishOutsideParticipation = broken
                default: s.publishLineBeforeUnit = broken
                }
            }
            let a = rt.method("f1:"), b = rt.method("f4:")
            let publisher = toySpawn { while rt.vm.publishNativeNext() != .none {} }
            let other = toySpawn {
                if self == .publishLineBeforeUnit {
                    rt.vm.withWorldStopped {}
                    rt.vm.withWorldStopped {}
                } else {
                    _ = rt.vm.forwardMethods([a], to: [b])
                }
            }
            publisher.join()
            other.join()
            rt.vm.withWorldStopped {}
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            r.numbers["published"] = rt.counter(.nativeGroupsPublished)
            r.numbers["dropped"] = rt.counter(.nativeRequestsDropped)
            seededStop(rt, verifyHeap: f == 0, &r)
        case .nativeReuseWithoutCodeEpoch, .nativeReuseOnStopEpoch:
            let rt = try retireRuntime(units: 3, generations: 2, assign: ringAssign, assignKey: "ring", start: false) { c in
                c.nativeTestSwitches.nativeReuseWithoutCodeEpoch = broken && self == .nativeReuseWithoutCodeEpoch
                c.nativeTestSwitches.nativeReuseOnStopEpoch = broken && self == .nativeReuseOnStopEpoch
                // Inlined sends, part 1a: a native poll after the unbinding
                // stop leaves for the driver too, which stores the worker's
                // code epoch word and closes the window these variants need
                // (nativeReuseOnStopEpoch 0 of 200 with it): left off here,
                // in both arms, so the code epoch's rule is tested alone.
                c.nativeDepSwitches.pollIgnoresUnbinding = true
            }
            rt.publishAll()
            let p = rt.spawn("loop")
            let worker = toySpawn { while rt.vm.liveProcessCount > 0 { _ = rt.vm.runOneSlice(worker: 1) } }
            let other = toySpawn {
                rt.vm.unbindNativeForTest(rt.ring(3..<6))
                if self == .nativeReuseOnStopEpoch { rt.vm.withWorldStopped {} }
                rt.vm.serviceNativeRetired()
                rt.vm.withWorldStopped {}
                rt.vm.setGlobalNow(11, int(1))
            }
            other.join()
            worker.join()
            rt.vm.serviceNativeRetired()
            rt.vm.withWorldStopped {}
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            r.numbers["reused"] = rt.counter(.nativeRangesReused)
            r.numbers["retiredWhileInNative"] = rt.counter(.nativeRetiredWhileInNative)
            if rt.vm.result(of: p) == int(-1) { r.failures.append("the ring answered wrong") }
            seededStop(rt, verifyHeap: f == 0, &r)
        case .nativeReuseOneReading:
            let rt = try retireRuntime(units: 3, generations: 2, assign: ringAssign, assignKey: "ring", start: false) { c in
                c.nativeTestSwitches.nativeReuseOneReading = broken
            }
            rt.publishAll()
            let p = rt.spawn("loop")
            let worker = toySpawn { while rt.vm.liveProcessCount > 0 { _ = rt.vm.runOneSlice(worker: 1) } }
            let retirer = toySpawn {
                rt.vm.unbindNativeForTest(rt.ring(0..<3))
                rt.vm.unbindNativeForTest(rt.ring(3..<6))
            }
            let publisher = toySpawn {
                rt.vm.serviceNativeRetired()
                rt.vm.serviceNativeRetired()
            }
            retirer.join()
            publisher.join()
            rt.vm.withWorldStopped {}
            rt.vm.setGlobalNow(11, int(1))
            worker.join()
            rt.vm.serviceNativeRetired()
            rt.vm.withWorldStopped {}
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            r.numbers["reused"] = rt.counter(.nativeRangesReused)
            r.numbers["retiredWhileInNative"] = rt.counter(.nativeRetiredWhileInNative)
            if rt.vm.result(of: p) == int(-1) { r.failures.append("the ring answered wrong") }
            if f > 0 && ProcessInfo.processInfo.environment["KAJO_SEEDED_REPLAY"] != nil { print("seeded native messages: \(rt.nativeMessages)") }
            seededStop(rt, verifyHeap: f == 0, &r)
        case .nativeDeathKeepsLine:
            // RetirementTests.deathKeepsLine, the collection on another thread.
            let rt = try retireRuntime(units: 3, generations: 1, assign: ringAssign, assignKey: "ring", start: false) {
                $0.nativeTestSwitches.nativeDeathKeepsLine = broken
            }
            rt.publishAll()
            rt.vm.replaceMethods(rt.ring(0..<1))
            let other = toySpawn { rt.vm.collect() }
            other.join()
            rt.vm.withWorldStopped {}
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            seededStop(rt, verifyHeap: f == 0, &r)
        case .nativeDeathBeforeBound:
            // RetirementTests.deathBeforeBound, the marker's steps on another
            // thread while one more publishes.
            let rt = try retireRuntime(units: 3, generations: 1, assign: ringAssign, assignKey: "ring", start: false) { c in
                c.marking.enabled = true
                c.marking.markerThread = false
                c.nativeTestSwitches.nativeDeathBeforeBound = broken
            }
            let publisher = toySpawn { rt.publishAll() }
            let marker = toySpawn {
                rt.vm.startCycle()
                rt.vm.finalMark()
                rt.vm.sweep()
            }
            publisher.join()
            marker.join()
            rt.vm.withWorldStopped {}
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            seededStop(rt, verifyHeap: f == 0, &r)
        case .nativeDeathLeavesRequest, .nativeRequestReadOutside, .nativeForwardLeavesRequest:
            let rt = try retireRuntime(units: 3, generations: 1, assign: ringAssign, assignKey: "ring", start: false) { c in
                c.nativeCompileSwitches.nativeDeathLeavesRequest = broken && self == .nativeDeathLeavesRequest
                c.nativeCompileSwitches.nativeRequestReadOutside = broken && self == .nativeRequestReadOutside
                c.nativeCompileSwitches.nativeForwardLeavesRequest = broken && self == .nativeForwardLeavesRequest
            }
            let a = rt.method("f1:"), b = rt.method("f4:")
            let publisher = toySpawn { rt.publishAll() }
            let other = toySpawn {
                if self == .nativeForwardLeavesRequest {
                    _ = rt.vm.forwardMethods([a], to: [b])
                } else {
                    rt.vm.replaceMethods([a])
                    rt.vm.collect()
                }
            }
            publisher.join()
            other.join()
            rt.publishAll()
            rt.vm.withWorldStopped {}
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            r.numbers["dead"] = rt.counter(.nativeRequestsDead)
            r.numbers["dropped"] = rt.counter(.nativeRequestsDropped)
            seededStop(rt, verifyHeap: f == 0, &r)
        case .jitRequestNoSlot:
            let rt = try hotRuntime(start: false) { c in c.nativeCompileSwitches.jitRequestNoSlot = broken }
            let a = rt.method("f1:")
            guard rt.vm.jitAskForTest(a) else { r.failures.append("no request"); break }
            let compiler = toySpawn { rt.compileAll() }
            let other = toySpawn {
                rt.vm.replaceMethods([a])
                rt.vm.collect()
            }
            compiler.join()
            other.join()
            rt.compileAll()
            rt.vm.withWorldStopped {}
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            r.numbers["dead"] = rt.counter(.nativeRequestsDead)
            seededStop(rt, verifyHeap: f == 0, &r)
        case .jitPublishIntoRetired:
            let rt = try jitRuntime(batch: 64, start: false) { c in c.nativeCompileSwitches.jitPublishIntoRetired = broken }
            let all = rt.image.nativeMethodInfos().map { Oop(raw: $0.oop) }
            let compiler = toySpawn { rt.compileAll() }
            let other = toySpawn { _ = rt.vm.unbindNativeForTest(all) }
            compiler.join()
            other.join()
            rt.compileAll()
            rt.vm.withWorldStopped {}
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            r.numbers["deferred"] = rt.counter(.nativeRequestsDeferred)
            seededStop(rt, verifyHeap: f == 0, &r)
        case .depDeathKeepsGroup, .depForwardKeepsGroup, .publishIgnoresDeps:
            // DependencyTests' rounds with the publication on one thread.
            let rt = try depRuntime(start: false) { c in
                c.nativeDepSwitches.depDeathKeepsGroup = broken && self == .depDeathKeepsGroup
                c.nativeDepSwitches.depForwardKeepsGroup = broken && self == .depForwardKeepsGroup
                c.nativeDepSwitches.publishIgnoresDeps = broken && self == .publishIgnoresDeps
            }
            let m = rt.method("depSpin:"), d = rt.method("f5:"), to = rt.method("f4:")
            rt.vm.declareNativeDependencies(m, [d])
            // The keep variants' window is after the publication (the walk
            // ran the other thread first in all 200 seeds of the first
            // search, so the publication always dropped): published first,
            // then the event races a worker running the dependent loop.
            if self != .publishIgnoresDeps { rt.publishAll() }
            let flag = rt.vm.newArray(1)
            let p = self != .publishIgnoresDeps ? rt.spawn("depSpin:", [flag]) : Oop.none
            let publisher = toySpawn {
                if self == .publishIgnoresDeps { rt.publishAll() } else { while rt.vm.liveProcessCount > 0 { _ = rt.vm.runOneSlice(worker: 1) } }
            }
            let other = toySpawn {
                defer { rt.image.om.store(flag, 0, int(1)) }
                if self == .depForwardKeepsGroup {
                    _ = rt.vm.forwardMethods([d], to: [to])
                } else {
                    rt.vm.replaceMethods([d])
                    rt.vm.collect()
                }
            }
            publisher.join()
            other.join()
            rt.publishAll()
            rt.vm.withWorldStopped {}
            if p != .none && !rt.vm.result(of: p).isSmallInteger { r.failures.append("depSpin: answered no count") }
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            r.numbers["depGroups"] = rt.counter(.nativeDepGroups)
            r.numbers["depDropped"] = rt.counter(.nativeDepPublishDropped)
            if f > 0 && ProcessInfo.processInfo.environment["KAJO_SEEDED_REPLAY"] != nil { print("seeded native messages: \(rt.nativeMessages)") }
            seededStop(rt, verifyHeap: f == 0, &r)
        case .republishBeforeCodeEpoch:
            let rt = try hotRuntime(ticks: 1 << 30, calls: 65535, start: false) { c in
                c.nativeDepSwitches.republishBeforeCodeEpoch = broken
            }
            let m = rt.method("loopP:"), n = rt.method("spin:"), d = rt.method("f5:"), to = rt.method("f4:")
            rt.vm.declareNativeDependencies(m, [d])
            _ = rt.vm.jitAskForTest(m)
            _ = rt.vm.jitAskForTest(n)
            rt.compileAll()
            let p = rt.spawn("loopP:", [int(3000)])
            let worker = toySpawn { while rt.vm.liveProcessCount > 0 { _ = rt.vm.runOneSlice(worker: 1) } }
            let other = toySpawn {
                _ = rt.vm.forwardMethods([d], to: [to])
                _ = rt.vm.jitAskForTest(m)
                rt.compileAll()
            }
            other.join()
            worker.join()
            rt.compileAll()
            rt.vm.withWorldStopped {}
            if !rt.vm.result(of: p).isSmallInteger { r.failures.append("loopP: answered no count") }
            let f = rt.nativeVerifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            r.numbers["deferred"] = rt.counter(.nativeRebindDeferred)
            seededStop(rt, verifyHeap: f == 0, &r)
        case .awayNoDoor, .awayNotScanned, .fastNoLoadAfterBack, .fastStopperLoadsFirst, .fastBackReadAsAway, .fastNoLoadAfterAway:
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false
            switch self {
            case .awayNoDoor: sw.awayNoDoor = broken
            case .awayNotScanned: sw.awayNotScanned = broken
            case .fastNoLoadAfterBack: sw.fastNoLoadAfterBack = broken
            case .fastStopperLoadsFirst: sw.fastStopperLoadsFirst = broken
            case .fastBackReadAsAway: sw.fastBackReadAsAway = broken
            default: sw.fastNoLoadAfterAway = broken
            }
            let rt = try Runtime(awayScenarioSource + awayHoldSource, background: 2, heapBlocks: 256,
                                 configure: { c in
                c.foreign = ForeignConfig(engine: randomForeignEngine, libraries: ["rp": randomForeignLibrary],
                                          switches: sw, spareWorkers: 0)
                c.nursery.bytes = 24 << 10
                c.nursery.survivorBytes = 2 << 10
            }, native: false)
            let refused = rt.vm.resolveForeignForTest(className: "RPC", selectors: ["rpNow:", "rpSleep:"], library: "rp",
                                                      addressClass: "RPAddr")
            if !refused.isEmpty { r.failures.append("resolve: \(refused)") }
            let p = rt.spawn(self == .awayNotScanned ? "cHold:" : "cLoop:", [int(40)])
            let c = self == .awayNotScanned ? rt.spawn("churn:", [int(4000)]) : .none
            if self != .awayNotScanned {
                let host = toySpawn { for _ in 0..<3 { rt.vm.withWorldStopped {} } }
                host.join()
            }
            if !seededWait({ rt.vm.liveProcessCount == 0 }) { r.failures.append("Processes still live") }
            let want = self != .awayNotScanned ? Int64(240) : 240 + 42
            let v = rt.vm.result(of: p)
            let wrong = !v.isSmallInteger || v.smallIntegerValue != want
            let fails = rt.vm.counters.stopVerifierFailures + rt.image.om.counters.verifierFailures
            r.numbers["failed"] = wrong || fails > 0 ? 1 : 0
            r.numbers["doorWaits"] = rt.vm.counters[.foreignDoorWaits]
            _ = c
            seededStop(rt, verifyHeap: !broken, &r)
        case .pollIgnoresUnbinding:
            let rt = try depRuntime(start: false) { c in c.nativeDepSwitches.pollIgnoresUnbinding = broken }
            let m = rt.method("depSpin:"), d = rt.method("f5:")
            rt.vm.declareNativeDependencies(m, [d])
            rt.publishAll()
            let flag = rt.vm.newArray(1)
            let p = rt.spawn("depSpin:", [flag])
            let worker = toySpawn { while rt.vm.liveProcessCount > 0 { _ = rt.vm.runOneSlice(worker: 1) } }
            let other = toySpawn {
                rt.vm.replaceMethods([d])
                rt.vm.collect()
                rt.vm.withWorldStopped {}
                rt.image.om.store(flag, 0, int(1))
            }
            other.join()
            worker.join()
            let pc = rt.vm.nativePollCounters
            r.numbers["failed"] = pc.ignored > 0 ? 1 : 0
            r.numbers["leftAfterStop"] = pc.leftAfterStop
            if !rt.vm.result(of: p).isSmallInteger { r.failures.append("depSpin: answered no count") }
            seededStop(rt, &r)
        case .handshakeStackScan:
            // YoungCollectionTests.withoutTheHandshakeStackScanTheValueIsLost:
            // worker 2 (a helper thread) runs a Process that takes Y off
            // global 8 and spins holding it while another helper collects
            // nursery 1 (its test waits until Y is taken before collecting).
            let rt = try youngRuntime(.offload) { $0.young.testSwitches.handshakeStackScan = !broken }
            rt.spawn("mkY")
            _ = rt.vm.runOneSlice(worker: 1)
            let p = rt.spawn("spinHolding")
            let worker2 = toySpawn { _ = rt.vm.runOneSlice(worker: 2) }
            let collector = toySpawn { rt.vm.collectYoung(worker: 1) }
            collector.join()
            let f = rt.image.om.counters.verifierFailures
            r.numbers["failed"] = f > 0 ? 1 : 0
            // Lost: the Process would send to a freed entry; it is
            // terminated at its next budget check instead.
            if f > 0 { rt.vm.terminate(p) } else { rt.vm.setGlobalNow(11, int(1)) }
            worker2.join()
            var slices = 0
            while rt.vm.liveProcessCount > 0 && slices < 1000 { _ = rt.vm.runOneSlice(worker: 2); slices += 1 }
            if rt.vm.liveProcessCount > 0 { r.failures.append("Process still live") }
            if f == 0 && rt.vm.result(of: p) != int(42) { r.failures.append("answered \(rt.vm.result(of: p))") }
            seededStop(rt, verifyHeap: f == 0, &r)
        }
    }
}

private final class EnterState: @unchecked Sendable {
    var block = -1
    var loaded = false
    var inside = true
    var freedUnder = false
}

/// ProcessRootsTests' yield loop: n yields, each with a 2-slot Array.
let yieldLoopSrc = """
; t0 = n, t1 = i, t2 = acc
method UndefinedObject yieldLoop: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
loop:
  push_temp 1
  push_temp 0
  lt
  jump_if_false done
  push_lit @Array
  push_int 2
  send new: 1
  pop
  push_nil
  send yield 0
  pop
  push_temp 2
  push_temp 1
  add
  store_temp 2
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump loop
done:
  push_temp 2
  return_top
end
"""

/// The variants' budget (part1/rules/variants-rule.txt).
let variantBudget: UInt64 = 200

/// A seed's verdict: the check failed, passed, or the run did not end in
/// its check (a report, or a failure of the scenario itself).
enum VariantVerdict: Equatable { case failed, passed, other(String) }

func verdict(_ o: SeededOutcome<SeededVMResult>) -> VariantVerdict {
    if let f = o.failure { return .other(String(f.prefix(300))) }
    guard let v = o.value else { return .other("no value") }
    if v.numbers["failed"] == 1 { return .failed }
    if !v.failures.isEmpty { return .other(v.failures.joined(separator: "; ")) }
    return .passed
}

/// Seeds known to hold a failing one for each found variant, the first
/// failing seed and the two before it (seeds 1 to 3 where it is the first),
/// with the VM words' points on and the default walk keeping the token 0.9
/// (docs/modules/seeded-walk.md, search/search-all.txt; hits of 200 there:
/// stopReleasedAsParked 28, publishBeforeClearing 200, internNoSecondLookup
/// 189, youngDeletionBarrier 45, hazardRule 2, secondHandshake 45,
/// handshakeStackScan 106): the gate searches these only. enterZero is not
/// found in 1...200 (its fault needs a store buffer) and has no row. Under
/// the walk at 0.5 stopReleasedAsParked was first found at seed 1571.
let variantGateSeeds: [SeededVariant: [UInt64]] = [
    // A slice's start moves the worker's epoch word (decision 169): the
    // epoch and the word are points, so every slice's start has two more.
    // stopReleasedAsParked moved from seed 2 to 6 (43 hits of 200),
    // nativeReuseOnStopEpoch from 1 to 14 (17 of 200) and
    // fastStopperLoadsFirst from 15 to 4 (19 of 200); every other row's
    // seeds still hold a failing one, and seeds 1 to 200 pass unbroken for
    // all 32 (epoch-progress/verify/seeded-search/search-all-200.txt).
    .stopReleasedAsParked: [4, 5, 6], .publishBeforeClearing: [1, 2, 3], .internNoSecondLookup: [1, 2, 3],
    .youngDeletionBarrier: [1, 2, 3], .hazardRule: [55, 56, 57],
    .secondHandshake: [1, 2, 3], .handshakeStackScan: [1, 2, 3],
    // The native tier's core, part 2 (docs/modules/native-tier-core.md,
    // "Part 2 as built"; hits of 200: publishWithoutRecheck 200,
    // publishLineBeforeUnit 13, first at seed 10). publishOutsideParticipation
    // is not found in 1...2000 and has no row: its fault needs the whole
    // forwarding stop to run between one publication's hash and its line
    // store; LateBindingTests forces that order with a hook.
    .publishWithoutRecheck: [1, 2, 3],
    // The native tier's core, part 3: its new points (a unit's state, the
    // code epoch's words) moved publishLineBeforeUnit's first failing seed
    // from 10 to 6 (hits 10 of 200; part3/runs/seeded-search-*.txt). The
    // new variants' hits of 200: nativeReuseWithoutCodeEpoch 80,
    // nativeReuseOnStopEpoch 22, nativeDeathKeepsLine 200,
    // nativeDeathBeforeBound 108, each first at seed 1.
    // Calling C, part 4a: the stopper's seq_cst bit and its reads of the
    // workers' words are points now; publishLineBeforeUnit moved from 4 to
    // 14 (5 hits of 200; ffi/price/step5/search-all-200.txt, where every
    // other row's first seed is still inside its gate seeds).
    .publishLineBeforeUnit: [14, 15, 16],
    .nativeReuseWithoutCodeEpoch: [1, 2, 3], .nativeReuseOnStopEpoch: [12, 13, 14],
    .nativeDeathKeepsLine: [1, 2, 3], .nativeDeathBeforeBound: [1, 2, 3],
    // Part 3's follow-up: nativeReuseOneReading is not found in 1...200
    // (hits 0, part3-followup/runs/seeded-search-nativeReuseOneReading-2.txt)
    // and has no row: its window needs the publisher's one reading to find
    // worker 1 outside native code, then worker 1's entry into unit 2 and
    // unit 2's retirement before the publisher reads that unit's state.
    // RetirementTests forces that order with a hook between two units.
    // Part 2b of docs/modules/native-tier-compile.md: the weak request's
    // variants, hits of 200 (part2b/runs/seeded/search-*.txt):
    // nativeDeathLeavesRequest 185 and nativeForwardLeavesRequest 196, each
    // first at seed 1; nativeRequestReadOutside 19, first at seed 10.
    .nativeDeathLeavesRequest: [1, 2, 3], .nativeForwardLeavesRequest: [1, 2, 3],
    // Inlined sends, part 1a: the publication's new read of the
    // dependencies' slots (a lock, a point) moved it to 11 of 200, first at
    // seed 16 (inlining/v1/part1a/runs/seeded-search-nativeRequestReadOutside.txt).
    .nativeRequestReadOutside: [14, 15, 16],
    // Part 3a of docs/modules/native-tier-compile.md: the compile thread's
    // scenarios (part3a/runs/seeded-search-*.txt): jitRequestNoSlot hits 65
    // of 200, first at seed 2; jitPublishIntoRetired is not found in 1...2000
    // and has no row (its window needs the whole unbinding stop between two
    // publications of one batch); JitTests forces that order with a hook.
    .jitRequestNoSlot: [1, 2, 3],
    // Inlined sends, part 1a (docs/modules/inlined-sends.md), hits of 200
    // (inlining/v1/part1a/runs/seeded-search-*): depDeathKeepsGroup 200 and
    // depForwardKeepsGroup 200 with the publication first (0 of 200 when the
    // publication raced the event: the walk ran the event first every time),
    // publishIgnoresDeps 200, pollIgnoresUnbinding 150, each first at seed 1.
    .depDeathKeepsGroup: [1, 2, 3], .depForwardKeepsGroup: [1, 2, 3], .publishIgnoresDeps: [1, 2, 3],
    .pollIgnoresUnbinding: [1, 2, 3],
    // Inlined sends, part 1b, step 0, item 1: republishBeforeCodeEpoch hits
    // 20 of 200, first at seed 1 (inlining/v1/part1b/runs/
    // seeded-search-republishBeforeCodeEpoch.txt).
    .republishBeforeCodeEpoch: [1, 2, 3],
    // Calling C, part 3 (docs/modules/ffi-leave-vm.md): awayNoDoor hits 13
    // of 40, first at seed 4 (leave-vm/runs/seeded-search-awayNoDoor.txt).
    // awayNotScanned is not found in 1...40 and has no row: the young Array
    // lies in the away worker's own nursery, which only its owner collects
    // here; ForeignAwayHoldTests forces a collection of it by hand.
    .awayNoDoor: [4, 5, 6],
    // Calling C, part 4a (docs/modules/ffi-call-price.md), hits of 2000
    // (ffi/price/step5/search-*.txt): fastNoLoadAfterBack 667, first at seed
    // 3; fastStopperLoadsFirst 168, first at 15; fastBackReadAsAway 80,
    // first at 9; awayNoDoor 760 with the fast way, first at 4.
    // fastNoLoadAfterAway is not found in 1...2000 and has no row: its fault
    // is a stopper asleep that nobody wakes, and in this scenario the call
    // returns and its door wakes the stopper, so the stop is late, never
    // wrong; ForeignFastWayTests.aCallThatGoesAwayUnderAStopperWakesIt holds
    // the worker before its store and shows the stop waiting for the call.
    .fastNoLoadAfterBack: [3, 4, 5], .fastStopperLoadsFirst: [4, 5, 6], .fastBackReadAsAway: [9, 10, 11],
]

@Suite struct SeededVariantTests {
    /// A look at the scenarios before any search (KAJO_SEEDED_SMOKE=1):
    /// seeds 1 to 3 at the rule's value.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SEEDED_SMOKE"] != nil), arguments: SeededVariant.allCases)
    func smoke(_ v: SeededVariant) {
        for seed in UInt64(1)...3 {
            let o = v.run(seed: seed, broken: false)
            print("seeded smoke variant=\(v) seed=\(seed) \(o.line) verdict=\(verdict(o)) numbers=\(o.value?.numbers ?? [:])")
        }
    }

    /// The gate: each found variant fails its check on one of its seeds
    /// and replays that seed as the same run; at the rule's value seeds 1
    /// to 20 pass.
    @Test(arguments: SeededVariant.allCases)
    func theSchedulerStillFindsTheVariant(_ v: SeededVariant) {
        if let seeds = variantGateSeeds[v] {
            var found: (UInt64, SeededOutcome<SeededVMResult>)? = nil
            for seed in seeds {
                let o = v.run(seed: seed, broken: true)
                if verdict(o) == .failed { found = (seed, o); break }
            }
            if let (seed, o) = found {
                let r = v.run(seed: seed, broken: true)
                print("seeded gate variant=\(v) found seed=\(seed) steps=\(o.steps) hash=\(String(o.hash, radix: 16))"
                      + " replay=\(r.steps == o.steps && r.hash == o.hash)")
                #expect(verdict(r) == .failed && r.steps == o.steps && r.hash == o.hash)
            } else {
                Issue.record("\(v): no failing seed in \(seeds)")
            }
        }
        var bad: [String] = []
        for seed in UInt64(1)...20 {
            let o = v.run(seed: seed, broken: false)
            if verdict(o) != .passed { bad.append("seed \(seed): \(verdict(o))") }
        }
        print("seeded gate variant=\(v) unbroken seeds=20 failing=\(bad.count)")
        #expect(bad.isEmpty, "\(bad.prefix(3))")
    }

    /// The full search (KAJO_SEEDED_SEARCH=<variant>|all): seeds 1 to 200
    /// broken, each counted (docs/modules/seeded-walk.md: a rate, not only a
    /// seed), ten replays of the first failure, then seeds 1 to 200 at the
    /// rule's value.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SEEDED_SEARCH"] != nil), arguments: SeededVariant.allCases)
    func search(_ v: SeededVariant) {
        let want = ProcessInfo.processInfo.environment["KAJO_SEEDED_SEARCH"] ?? ""
        guard want == "all" || want == v.rawValue else { return }
        let t0 = Date()
        var first: (UInt64, SeededOutcome<SeededVMResult>)? = nil
        var others: [String] = []
        var searched: UInt64 = 0
        var hits = 0
        // A wider search by hand, outside the rule's budget
        // (KAJO_SEEDED_BUDGET; docs/modules/seeded-points.md, part 4).
        let budget = UInt64(ProcessInfo.processInfo.environment["KAJO_SEEDED_BUDGET"] ?? "") ?? variantBudget
        for seed in 1...budget {
            searched = seed
            let o = v.run(seed: seed, broken: true)
            switch verdict(o) {
            case .failed: hits += 1; if first == nil { first = (seed, o) }
            case .passed: break
            case .other(let s): others.append("seed \(seed): \(s)")
            }
        }
        let dtFind = Date().timeIntervalSince(t0)
        print("seeded variant=\(v) hits=\(hits) of=\(searched) first=\(first?.0 ?? 0) strategy=\(SeededVariant.options.strategy)"
              + " vmWordPoints=\(SeededVariant.options.vmWordPoints)")
        if let (seed, o) = first {
            var same = 0
            for _ in 0..<10 {
                let r = v.run(seed: seed, broken: true)
                if verdict(r) == .failed && r.steps == o.steps && r.hash == o.hash { same += 1 }
            }
            print("seeded variant=\(v) FOUND seed=\(seed) steps=\(o.steps) hash=\(String(o.hash, radix: 16)) searched=\(searched)"
                  + " replays=\(same)/10 s=\(String(format: "%.1f", dtFind)) numbers=\(o.value?.numbers ?? [:])")
        } else {
            print("seeded variant=\(v) NOT FOUND searched=\(searched) s=\(String(format: "%.1f", dtFind))")
        }
        for s in others.prefix(5) { print("seeded variant=\(v) broken other \(s)") }
        print("seeded variant=\(v) broken others=\(others.count)")
        let t1 = Date()
        var bad: [String] = []
        var steps: UInt64 = 0
        for seed in 1...variantBudget {
            let o = v.run(seed: seed, broken: false)
            steps += o.steps
            if verdict(o) != .passed { bad.append("seed \(seed): \(verdict(o))") }
        }
        let dt = Date().timeIntervalSince(t1)
        print("seeded variant=\(v) unbroken seeds=\(variantBudget) failing=\(bad.count) s=\(String(format: "%.1f", dt))"
              + " s-per-seed=\(String(format: "%.3f", dt / Double(variantBudget))) steps-per-s=\(Int(Double(steps) / dt))")
        for b in bad.prefix(5) { print("seeded variant=\(v) unbroken \(b)") }
    }
}

/// The hit count (KAJO_SEEDED_HITS=<variant>|all; docs/modules/seeded-walk.md,
/// open question 2): for each variant, with the VM words' points on and off,
/// how many of the broken seeds KAJO_SEEDED_FIRST (1) to FIRST + SEEDS - 1
/// (KAJO_SEEDED_SEEDS, 2000) fail its check, how many end otherwise, and the
/// unbroken seeds FIRST to FIRST + 199. The walk keeps the token with
/// KAJO_SEEDED_KEEP (the default strategy when unset). A run's step bound is
/// 100 times the median steps of the unbroken seeds 1 to 50 with the same
/// options (decision 73's probe, whose counts it gives).
@Suite struct SeededHitCount {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SEEDED_HITS"] != nil),
          arguments: SeededVariant.allCases, [true, false])
    func hits(_ v: SeededVariant, words: Bool) {
        let env = ProcessInfo.processInfo.environment
        let want = env["KAJO_SEEDED_HITS"] ?? ""
        guard want == "all" || want == v.rawValue else { return }
        let seeds = UInt64(env["KAJO_SEEDED_SEEDS"] ?? "") ?? 2000
        let firstSeed = UInt64(env["KAJO_SEEDED_FIRST"] ?? "") ?? 1
        var o = SeededOptions()
        o.vmWordPoints = words
        if let k = Double(env["KAJO_SEEDED_KEEP"] ?? "") { o.strategy = .randomWalk(keep: k) }
        var ks: [UInt64] = []
        for seed in UInt64(1)...50 { ks.append(v.run(seed: seed, broken: false, options: o).steps) }
        ks.sort()
        let k = ks[25]
        o.maxSteps = k * 100
        var hits = 0, passed = 0, others = 0, done: UInt64 = 0
        var first: UInt64 = 0, steps: UInt64 = 0
        var samples: [String] = []
        for seed in firstSeed..<(firstSeed + seeds) {
            let r = v.run(seed: seed, broken: true, options: o)
            done += 1
            steps += r.steps
            switch verdict(r) {
            case .failed: hits += 1; if first == 0 { first = seed }
            case .passed: passed += 1
            case .other(let s): others += 1; if samples.count < 3 { samples.append("broken seed \(seed): \(s.prefix(160))") }
            }
        }
        var ubad = 0, uother = 0
        for seed in firstSeed..<(firstSeed + 200) {
            let r = v.run(seed: seed, broken: false, options: o)
            switch verdict(r) {
            case .failed: ubad += 1; if samples.count < 6 { samples.append("unbroken seed \(seed): failed") }
            case .passed: break
            case .other(let s): uother += 1; if samples.count < 6 { samples.append("unbroken seed \(seed): \(s.prefix(160))") }
            }
        }
        print("seeded hits variant=\(v) words=\(words ? "on" : "off") strategy=\(o.strategy) k=\(k) firstSeed=\(firstSeed)"
              + " seeds=\(seeds) hits=\(hits) first=\(first) passed=\(passed) others=\(others)"
              + " steps_per_seed=\(steps / max(done, 1)) unbroken_failing=\(ubad) unbroken_others=\(uother)")
        for s in samples { print("seeded hits-other variant=\(v) words=\(words ? "on" : "off") \(s.replacingOccurrences(of: "\n", with: " | "))") }
        #expect(ubad == 0 && uother == 0, "unbroken runs failed: \(samples)")
    }
}
#endif
