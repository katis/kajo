// Mutation under relocation of every live block (docs/modules/relocation.md
// "Tests"): `kernel` on four workers with a marker thread, a cycle at every
// scavenge, every live snapshot block selected in every cycle (cap 0.9),
// every verifier on; the checksum must equal stop-the-world's. The oldheap
// rewires and the fragment keeper writes race with the copies, and
// fragment's array copies with the hazard check: a lost store would change
// the checksum. Run also under ThreadSanitizer.

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Testing
@testable import KajoVM

/// The ring (32 768 nodes per worker) must wrap for fragment to keep
/// nodes and copy them: at least 4 x 32 768 iterations. Under
/// ThreadSanitizer (10 to 50 times slower) the smallest that still does.
#if DEBUG
private let oldheapIterations = underThreadSanitizer ? 300_000 : 1_000_000
private let fragmentIterations = underThreadSanitizer ? 140_000 : 160_000
#else
private let oldheapIterations = 4_000_000
private let fragmentIterations = 400_000
#endif

private let oldheapSource = kernel("oldheap") + """
method UndefinedObject oldheapMB temps=0
  push_int 4
  return_top
end
method UndefinedObject oldheapIters temps=0
  push_lit \(oldheapIterations)
  return_top
end
method UndefinedObject oldheapReplaceEvery temps=0
  push_lit 4096
  return_top
end
"""

private func fragmentKernel(_ iterations: Int) -> String {
    kernel("fragment") + """
    method UndefinedObject fragmentIters temps=0
      push_lit \(iterations)
      return_top
    end
    """
}
private let fragmentSource = fragmentKernel(fragmentIterations)

/// `run: i of: 4` on four workers; the summed checksum and the runtime
/// (stopped by the caller). With `finishCycle`, a marking cycle still
/// running when the kernel ends is waited for.
private func runKernel(_ src: String, heapBlocks: Int, relocate: Bool?, perturb: Bool = false,
                       young: YoungMode = YoungConfig().mode, finishCycle: Bool = false) throws -> (Int64, Runtime) {
    let rt = try Runtime(src, background: 4, heapBlocks: heapBlocks, entries: 1 << 21, pollEvery: 256, start: false,
                         configure: { c in
                             c.nursery.bytes = 1 << 20
                             c.young.mode = young
                             guard let relocate else {
                                 c.marking.enabled = false  // the oracle
                                 return
                             }
                             c.marking.stress = .cycleAtEveryScavenge
                             c.relocation.enabled = relocate
                             c.relocation.stress = [.relocateEveryLiveBlock, .relocateAtEveryCycle]
                             c.relocation.cap = 0.9
                             if perturb { c.perturb = Perturbation(seed: 7, probability: 0.05, maxSleepUs: relocationPerturbSleepUs) }
                         })
    rt.start()
    let t0 = now()
    var ps: [Oop] = []
    for i in 0..<4 { ps.append(rt.spawn("run:of:", [int(Int64(i)), int(4)])) }
    kernelEnds(rt, "relocation.runKernel.\(relocate.map { "\($0)" } ?? "stw").\(young)")
    if finishCycle {
        // A cycle the kernel started (planned at its initial mark, with the
        // mutators running) is let finish before the round is counted: the
        // marker needs no mutator to reach its final mark, selection, pass
        // and apply, and no new cycle starts without scavenges. Under
        // ThreadSanitizer, twelve busy loops and the whole suite, the
        // utility-QoS marker got 0.14 s of CPU in a 4.2 s pass and the third
        // of three runs ended with its second cycle planned but not yet at
        // its final mark (cyclesPlanned 2, cyclesSelected 1, one cycle
        // completed; the 2026-11-08 weekly run, docs/modules/relocation.md
        // "The round under load"). A wait for something that must come is
        // long (AGENTS.md); not reaching idle is a failure. The line below
        // says where each round stood when its kernel ended.
        let atEnd = (rt.marking, rt.relocation, rt.phase)
        let t1 = now()
        if !eventually(underThreadSanitizer ? 600 : 120, margin: "relocation.runKernel.idle", { rt.phase == .idle }) {
            Issue.record("the cycle the kernel started did not finish: \(rt.phase) \(rt.marking)")
        }
        let m = rt.marking, r = rt.relocation
        print("relocation round: kernel \(Double(t1 - t0) / 1e9) s, at its end phase \(atEnd.2) cycles \(atEnd.0.cycles) completed \(atEnd.0.cyclesCompleted) planned \(atEnd.1.cyclesPlanned) selected \(atEnd.1.cyclesSelected); finished in \(Double(now() - t1) / 1e9) s: cycles \(m.cycles) completed \(m.cyclesCompleted) planned \(r.cyclesPlanned) selected \(r.cyclesSelected); marker CPU \(Double(m.markerCpuNs) / 1e9) s, pass wall \(Double(r.passWallNs) / 1e9) s CPU \(Double(r.passCpuNs) / 1e9) s, final marks \(Double(m.finalMarkNs) / 1e9) s")
    }
    return (ps.map { rt.result($0) }.reduce(0, &+), rt)
}

/// Part 3b, step 0c (docs/modules/native-tier-compile.md): perturbation's
/// longest sleep in `runKernel`, 20 µs; `KAJO_RELOC_PERTURB_SLEEP_US` sets
/// another for a run by hand (the forced slow run: a kernel slower than the
/// old 180 s deadline that still makes progress).
private let relocationPerturbSleepUs = getenv("KAJO_RELOC_PERTURB_SLEEP_US").flatMap { UInt32(String(cString: $0)) } ?? 20

/// Part 3b, step 0c: the kernel's wait is on its own progress, not a clock
/// on a fixed amount of work (the 900 s deadline ran out once in a loaded
/// sanitizer gate and read 751 s in the next). Progress is what the kernel
/// makes the VM count while it runs, read without a stop: stops (every
/// scavenge under `young: .stw`, the cycle's marks), marking cycles begun,
/// and young collections made without a stop (the other young modes). The
/// wait fails when none of the three moved for the quiet bound (120 s, 600
/// under the sanitizer), or past the ceiling (1800 s, 3600 under the
/// sanitizer) with a message of its own; the assertions after it are the
/// test's, unchanged. Margins: `<name>.quiet` (the longest stretch with no
/// progress against the quiet bound) and `<name>` (the whole wait against
/// the ceiling).
private func kernelEnds(_ rt: Runtime, _ name: String) {
    let quiet: Double = underThreadSanitizer ? 600 : 120
    let ceiling: Double = underThreadSanitizer ? 3600 : 1800
    // Young collections are read under the safepoint mutex: at most every 100 ms.
    var youngAt: UInt64 = 0, young: UInt64 = 0
    func progress() -> [UInt64] {
        if youngAt == 0 || now() &- youngAt >= 100_000_000 {
            let y = rt.vm.youngCounters
            young = y.collectionsLocal &+ y.collectionsOffloaded
            youngAt = now()
        }
        return [rt.vm.counters[.stops], rt.vm.markingCycleNow, young]
    }
    let t0 = now()
    var last = progress(), lastChange = t0, longest: UInt64 = 0, nextLine = t0 + 30_000_000_000
    var ended = false, why = ""
    while true {
        if rt.vm.liveProcessCount == 0 { ended = true; break }
        let t = now()
        let p = progress()
        if p != last { last = p; lastChange = t }
        longest = max(longest, t &- lastChange)
        if t &- lastChange > UInt64(quiet * 1e9) { why = "QUIET: no stop, no cycle and no young collection for \(quiet) s"; break }
        if t &- t0 > UInt64(ceiling * 1e9) { why = "CEILING: still making progress after \(ceiling) s"; break }
        if t >= nextLine {
            print("relocation-kernel \(name) waited=\(String(format: "%.1f", Double(t &- t0) / 1e9)) progress=\(p.map(String.init).joined(separator: "/")) live=\(rt.vm.liveProcessCount)")
            nextLine = t + 30_000_000_000
        }
        usleep(10_000)
    }
    if !ended && rt.vm.liveProcessCount == 0 { ended = true }
    let waited = Double(now() &- t0) / 1e9
    print("relocation-kernel \(name) \(ended ? "ended" : why) waited=\(String(format: "%.1f", waited)) longestQuiet=\(String(format: "%.1f", Double(longest) / 1e9)) progress(stops/cycles/young)=\(progress().map(String.init).joined(separator: "/")) live=\(rt.vm.liveProcessCount)")
    printMargin(name + ".quiet", .quiet, value: Double(longest) / 1e9, bound: quiet)
    printMargin(name, .deadline, value: waited, bound: ceiling)
    if !ended { Issue.record("\(name): \(why); \(rt.vm.liveProcessCount) Processes still live") }
}

private func underRelocation(_ src: String, heapBlocks: Int, _ name: String) throws {
    let (a, stw) = try runKernel(src, heapBlocks: heapBlocks, relocate: nil)
    stw.stop()
    var (b, rt) = try runKernel(src, heapBlocks: heapBlocks, relocate: true, finishCycle: true)
    // Two selecting cycles need the marker to keep up with four workers;
    // in the release suite, beside every other test, it once completed one
    // (module 10's gate run; 8 and 9 alone). The round is repeated, never
    // the assertion weakened (AGENTS.md): at most three runs.
    var attempts = 1
    while rt.relocation.cyclesSelected < 2 && attempts < 3 {
        #expect(a == b)
        rt.noFailures()
        rt.stop()
        (b, rt) = try runKernel(src, heapBlocks: heapBlocks, relocate: true, finishCycle: true)
        attempts += 1
    }
    if attempts > 1 { print("\(name) under relocation: \(attempts) runs to see two selecting cycles") }
    #expect(a == b)
    let r = rt.relocation
    let m = rt.marking
    #expect(m.missed == 0 && r.verifierFailures == 0 && r.parksWhileRelocating == 0)
    // The relocation verifier runs at every pause from a final mark that
    // selected blocks to the first pause after the cycle: at least once
    // per selecting cycle.
    #expect(r.objectsMoved > 1000 && r.cyclesSelected >= 2 && r.verifierRuns >= r.cyclesSelected, "\(r)")
    if name == "fragment" { #expect(r.hazardsTaken > 0) }
    print("\(name) under relocation: \(m.cyclesCompleted) cycles, moved \(r.objectsMoved) objects (\(r.bytesMoved) bytes), \(r.blocksEvacuated) blocks evacuated, skipped pinned \(r.skippedPinned) hazard \(r.skippedHazard), stores redone \(r.storesRedone), spins \(r.spinEpisodes) (max \(r.spinMaxNs) ns), hazards taken \(r.hazardsTaken), freed by epoch \(r.freedByEpoch) at pauses \(r.freedAtPause), frame pins \(r.framePins)")
    rt.noFailures()
    rt.stop()
}

@Test func oldheapUnderAggressiveRelocationMatchesStopTheWorld() throws {
    try underRelocation(oldheapSource, heapBlocks: 72 * 32, "oldheap")
}

@Test func fragmentUnderAggressiveRelocationMatchesStopTheWorld() throws {
    try underRelocation(fragmentSource, heapBlocks: 128 * 32, "fragment")
}

/// The model's liveness finding as an assertion under stress: with
/// perturbation reaching the relocator between objects and inside every
/// copy (yields and sleeps between the CAS and the switch), and stops
/// coming from scavenges on four workers, the relocator never parks
/// between a CAS and its switch or revert (`park` counts it; checked
/// builds that trap stop there), and the perturbation did reach the copies.
@Test func theRelocatorNeverParksWhileRelocating() throws {
    // A release build runs 400 000 iterations in a fraction of a second,
    // too few cycles when the whole suite runs beside it; more iterations
    // need a larger heap: with perturbation slowing the relocator, a 128
    // MiB heap ran out (module 4's promotion reserve) at 1.6 million.
    #if DEBUG
    let (src, heap) = (fragmentSource, 128 * 32)
    #else
    let (src, heap) = (fragmentKernel(800_000), 512 * 32)
    #endif
    // Module 7: the stops come from stop-the-world scavenges (young
    // collections without stopping the world would leave only the cycle's).
    let (_, rt) = try runKernel(src, heapBlocks: heap, relocate: true, perturb: true, young: .stw)
    // The pass's totals are added when it ends; under load the utility-QoS
    // marker can still be in its first pass when the kernel finishes (one
    // loaded run: a 20 s final mark, 3357 objects copied, none counted yet),
    // so the progress check counts the copies perturbation reached.
    let r = rt.relocation
    #expect(r.perturbedCopies >= 200 && r.perturbedCopies >= 2 * r.objectsMoved, "\(r) \(rt.marking)")
    #expect(r.parksWhileRelocating == 0)
    #expect(rt.vm.counters.stops > 10)
    rt.noFailures()
    rt.stop()
}
