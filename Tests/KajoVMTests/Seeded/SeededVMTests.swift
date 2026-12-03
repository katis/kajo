#if KAJO_SEEDED
// The VM under the seeded scheduler (docs/modules/seeded-scheduler.md,
// parts 3 and 4): the smallest VM (two workers, the marker and the young
// collector, the test's body as thread 0, the virtual clock) and its
// determinism. Compiled only in the seeded build.

import Foundation
import Testing
@testable import KajoVM

/// What a seeded VM run found, gathered on the scheduled thread and read
/// on the test's own (Swift Testing's expectations stay on the test's
/// thread).
struct SeededVMResult: Sendable {
    var failures: [String] = []
    var numbers: [String: UInt64] = [:]
    var ok: Bool { failures.isEmpty }
}

/// A wait inside the schedule: each look is a sleep of a virtual
/// millisecond, a point. False after `bound` looks.
@discardableResult
func seededWait(bound: Int = 1_000_000, _ cond: () -> Bool) -> Bool {
    var n = 0
    while !cond() {
        if n >= bound { return false }
        Sleep.microseconds(1000)
        n += 1
    }
    return true
}

/// Shut down, verify and release a seeded VM, adding what fails to `r`.
func seededStop(_ rt: Runtime, verifyHeap: Bool = true, _ r: inout SeededVMResult) {
    rt.vm.shutdown()
    let c = rt.vm.counters
    r.numbers["stops"] = c.stops
    r.numbers["stopVerifierFailures"] = c.stopVerifierFailures
    r.numbers["scheduleVerifierFailures"] = c.scheduleVerifierFailures
    if verifyHeap {
        rt.image.om.retireAllContexts()
        let reports = rt.image.om.verifyHeap() + rt.image.om.verifyFreeLists()
        if !reports.isEmpty { r.failures.append("heap: \(reports.prefix(3))") }
        if rt.image.om.counters.verifierFailures != 0 {
            r.failures.append("verifier: \(rt.image.om.verifierReports.prefix(3))")
        }
    }
    _ = rt.vm.destroy()
    rt.image.destroy()
}

/// The smallest VM: two background workers, the marker and the young
/// collector; three Processes allocate 20-slot Arrays while the body stops
/// the world five times; every answer is checked.
func smallestVM(seed: UInt64, options: SeededOptions = SeededOptions()) -> SeededOutcome<SeededVMResult> {
    Seeded.run(seed: seed, options: options) { () -> SeededVMResult in
        var r = SeededVMResult()
        let rt: Runtime
        do { rt = try Runtime(churnSrc, background: 2, heapBlocks: 256, native: false) } catch {
            r.failures.append("runtime: \(error)")
            return r
        }
        let ps = (0..<3).map { _ in rt.spawn("churn:", [int(20_000)]) }
        for _ in 0..<5 { rt.vm.collect() }
        if !seededWait({ rt.vm.liveProcessCount == 0 }) { r.failures.append("Processes still live") }
        for p in ps where rt.vm.result(of: p) != int(20_000) { r.failures.append("answer \(rt.vm.result(of: p))") }
        seededStop(rt, &r)
        return r
    }
}

/// One random program (Workers/RandomPrograms.swift) under one of its
/// configurations, as a seeded run: the answer against the model, and the
/// checks the VM keeps (the stop and schedule verifiers, the heap's).
func seededRandom(program: UInt64, _ config: RandomConfig, schedule: UInt64,
                  atomicPoints: Bool = true, vmWordPoints: Bool = true) -> SeededOutcome<SeededVMResult> {
    var o = SeededOptions()
    o.atomicPoints = atomicPoints
    o.vmWordPoints = vmWordPoints
    return Seeded.run(seed: schedule, options: o) { () -> SeededVMResult in
        var r = SeededVMResult()
        let p = randomProgram(program)
        let rt: Runtime
        do { rt = try config.runtime(p) } catch {
            r.failures.append("runtime: \(error)")
            return r
        }
        let root = rt.spawn("root")
        if config == .offloadCollection {
            // The shell's part: main turns until everything has terminated.
            while rt.vm.liveProcessCount > 0 {
                if rt.vm.runMain(budgetNs: 2_000_000).slices == 0 { Sleep.microseconds(200) }
            }
        }
        if !seededWait({ rt.vm.liveProcessCount == 0 }) {
            r.failures.append("program \(program) \(config): did not finish")
            rt.vm.terminateAll()
            seededWait { rt.vm.liveProcessCount == 0 }
            seededStop(rt, verifyHeap: false, &r)
            return r
        }
        let v = rt.vm.result(of: root)
        if v != Oop(smallInteger: p.expected) { r.failures.append("program \(program) \(config): answered \(v), the model \(p.expected)") }
        if let e = rt.vm.error(of: root) { r.failures.append("program \(program) \(config): \(e)") }
        let c = rt.vm.counters
        if c.forks != UInt64(p.tasks + 1) || c.processErrors != 0 { r.failures.append("forks \(c.forks) errors \(c.processErrors)") }
        if c.stopVerifierFailures != 0 { r.failures.append("stop verifier \(c.stopVerifierFailures)") }
        if c.scheduleVerifierFailures != 0 { r.failures.append("schedule verifier \(c.scheduleVerifierFailures)") }
        if rt.vm.markingCounters.missed != 0 { r.failures.append("marking missed \(rt.vm.markingCounters.missed)") }
        r.numbers["scavenges"] = rt.vm.nurseryCounters.scavenges
        r.numbers["cycles"] = rt.vm.markingCounters.cycles
        seededStop(rt, &r)
        return r
    }
}

/// Part 6: program seeds and schedule seeds per configuration
/// (KAJO_SEEDED_PROGRAMS and KAJO_SEEDED_SCHEDULES override).
let seededPrograms = UInt64(ProcessInfo.processInfo.environment["KAJO_SEEDED_PROGRAMS"] ?? "") ?? 20
let seededSchedules = UInt64(ProcessInfo.processInfo.environment["KAJO_SEEDED_SCHEDULES"] ?? "") ?? 10

@Suite struct SeededVMTests {
    /// The random programs under seeds (part 6): every program of
    /// `seededPrograms` under every schedule of `seededSchedules`, in every
    /// configuration, agrees with its model and passes the VM's checks. A
    /// disagreement prints its program, configuration, schedule seed, steps,
    /// hash and the run's report or failures.
    @Test(arguments: RandomConfig.allCases)
    func randomProgramsAgreeUnderSeeds(_ config: RandomConfig) {
        if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
        let t0 = Date()
        var failed: [String] = []
        var steps: UInt64 = 0
        for program in UInt64(1)...seededPrograms {
            for schedule in UInt64(1)...seededSchedules {
                let o = seededRandom(program: program, config, schedule: schedule)
                steps += o.steps
                if let f = o.failure {
                    failed.append("program=\(program) config=\(config) schedule=\(schedule) \(o.line)\n\(f)")
                } else if let v = o.value, !v.ok {
                    failed.append("program=\(program) config=\(config) schedule=\(schedule) \(o.line) \(v.failures)\n\(o.trace)")
                }
            }
        }
        let dt = Date().timeIntervalSince(t0)
        print("seeded random config=\(config) programs=\(seededPrograms) schedules=\(seededSchedules) failing=\(failed.count)"
              + " s=\(String(format: "%.2f", dt)) steps=\(steps) steps-per-s=\(Int(Double(steps) / max(dt, 1e-9)))")
        for f in failed.prefix(3) { print("seeded random FAILURE \(f)") }
        #expect(failed.isEmpty)
    }

    /// Part 4's cost: one random program under each listed configuration,
    /// with no atomic points, with the heap words' only, and with the VM
    /// words' too (docs/modules/seeded-points.md); steps and seconds a run.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SEEDED_COST"] != nil))
    func theCostOfARandomProgram() {
        for config in [RandomConfig.oneWorker, .eightWorkers, .backgroundCollection, .markingAlwaysOn, .relocateEveryLiveBlock] {
            for (atomic, words) in [(false, false), (true, false), (true, true)] {
                let t0 = Date()
                var steps: UInt64 = 0, failed = 0
                for program in UInt64(1)...5 {
                    let o = seededRandom(program: program, config, schedule: 1, atomicPoints: atomic, vmWordPoints: words)
                    steps += o.steps
                    if o.failure != nil || o.value?.ok != true { failed += 1; print(o.failure ?? "\(o.value?.failures ?? [])") }
                }
                let dt = Date().timeIntervalSince(t0)
                print("seeded cost config=\(config) atomicPoints=\(atomic) vmWordPoints=\(words) programs=5 steps-per-run=\(steps / 5)"
                      + " s-per-run=\(String(format: "%.3f", dt / 5)) steps-per-s=\(Int(Double(steps) / dt)) failed=\(failed)")
            }
        }
    }

    /// One seed, twenty runs, one hash; and the run's checks pass.
    @Test func theSmallestVMRunsTheSameForOneSeed() {
        var runs: [String: Int] = [:]
        var failures: [String] = []
        let t0 = Date()
        var steps: UInt64 = 0
        for _ in 0..<20 {
            let o = smallestVM(seed: 1)
            steps += o.steps
            runs["\(o.steps) \(String(o.hash, radix: 16))", default: 0] += 1
            if let f = o.failure { failures.append(f) } else if let v = o.value, !v.ok { failures.append("\(v.failures)") }
        }
        let dt = Date().timeIntervalSince(t0)
        print("seeded vm=smallest seed=1 runs=20 distinct=\(runs.count) \(runs.keys.sorted().joined(separator: ", "))"
              + " s-per-seed=\(String(format: "%.3f", dt / 20)) steps-per-s=\(Int(Double(steps) / dt))")
        if let f = failures.first { print(f) }
        #expect(failures.isEmpty)
        #expect(runs.count == 1)
    }

    /// Twenty seeds of the smallest VM, each passing its checks.
    @Test func theSmallestVMPassesTwentySeeds() {
        var failed: [String] = []
        for seed in UInt64(1)...20 {
            let o = smallestVM(seed: seed)
            if let f = o.failure { failed.append("seed \(seed): \(f)") }
            else if let v = o.value, !v.ok { failed.append("seed \(seed): \(v.failures)") }
            else { print("seeded vm=smallest seed=\(seed) \(o.line) threads=\(o.threads) stops=\(o.value?.numbers["stops"] ?? 0) virtualMs=\(o.virtualNs / 1_000_000)") }
        }
        if let f = failed.first { print(f) }
        #expect(failed.isEmpty)
    }
}
#endif
