// A worker's epoch word moves while the worker runs
// (docs/modules/epoch-progress.md, invariant YOUNG-15): a worker whose
// slices each end before `pollEvery` polls, and that always finds a Process
// to run, reaches neither a slow poll nor a wait. Its word moved at neither,
// and a young collection on another worker waited for it as long as that went
// on.
//
// What ends a test is progress, never a clock and never a count that runs
// on without the allocating Process. Each loop counts its rounds by the
// worker it runs on, and the test watches the VM's words: a worker *stood*
// when it made `standRounds` more rounds while E and its own word stayed the
// same with the word below E (`watch`). A round has at least one poll, so
// that many rounds hold a slice's start or a slow poll, and either would have
// taken E. A thread off the CPU makes no rounds, so no load can show it.

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Synchronization
import Testing
@testable import KajoVM

/// Globals: 11 set when the allocating Process has ended, 13 and 14 the
/// Semaphores, 15 set by the test to end the loops, 17 set when the pair's
/// loop has ended, 20 + w the rounds made on worker w, 40 + i set when loop i
/// has begun.
private let progressSrc = """
; t0 = n, t1 = i: n Arrays of 8, then global 11 := 1
method UndefinedObject progressAllocate: temps=1
  push_int 1
  store_temp 1
loop:
  push_temp 1
  push_temp 0
  le
  jump_if_false done
  push_lit @Array
  push_int 8
  send new: 1
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump loop
done:
  push_nil
  push_int 11
  push_int 1
  send globalAt:put: 2
  pop
  push_int 0
  return_top
end
; Yield until global 11 or 15 is set: answers the rounds.
; t0 = the loop's number, t1 = rounds, t2 = 20 + the worker
method UndefinedObject progressYield: temps=2
  push_int 0
  store_temp 1
  push_nil
  push_temp 0
  push_int 40
  add
  push_int 1
  send globalAt:put: 2
  pop
loop:
  push_nil
  push_int 11
  send globalAt: 1
  push_nil
  identical
  jump_if_false ended
  push_nil
  push_int 15
  send globalAt: 1
  push_nil
  identical
  jump_if_false ended
  push_nil
  send workerId 0
  push_int 20
  add
  store_temp 2
  push_nil
  push_temp 2
  push_nil
  push_temp 2
  send globalAt: 1
  push_int 1
  add
  send globalAt:put: 2
  pop
  push_nil
  send yield 0
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump loop
ended:
  push_temp 1
  return_top
end
; The same loop, each round one exchange with `progressPartner`: signal
; global 13, wait on global 14.
; t0 = the loop's number, t1 = rounds, t2 = 20 + the worker
method UndefinedObject progressPair: temps=2
  push_int 0
  store_temp 1
  push_nil
  push_temp 0
  push_int 40
  add
  push_int 1
  send globalAt:put: 2
  pop
loop:
  push_nil
  push_int 11
  send globalAt: 1
  push_nil
  identical
  jump_if_false ended
  push_nil
  push_int 15
  send globalAt: 1
  push_nil
  identical
  jump_if_false ended
  push_nil
  send workerId 0
  push_int 20
  add
  store_temp 2
  push_nil
  push_temp 2
  push_nil
  push_temp 2
  send globalAt: 1
  push_int 1
  add
  send globalAt:put: 2
  pop
  push_nil
  push_int 13
  send globalAt: 1
  send signal 0
  pop
  push_nil
  push_int 14
  send globalAt: 1
  send wait 0
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump loop
ended:
  push_nil
  push_int 17
  push_int 1
  send globalAt:put: 2
  pop
  push_nil
  push_int 13
  send globalAt: 1
  send signal 0
  pop
  push_temp 1
  return_top
end
method UndefinedObject progressPartner temps=0
loop:
  push_nil
  push_int 13
  send globalAt: 1
  send wait 0
  pop
  push_nil
  push_int 17
  send globalAt: 1
  push_nil
  identical
  jump_if_false ended
  push_nil
  push_int 14
  send globalAt: 1
  send signal 0
  pop
  jump loop
ended:
  push_int 0
  return_top
end

"""

private enum Shape: String, CaseIterable, Sendable {
    /// Two workers: one Process allocates, one yields.
    case yield
    /// Two workers: one Process allocates, two wake each other.
    case semaphores
    /// Four workers: one Process allocates, three yield.
    case threeYields
    /// One background worker allocates; the main worker's one turn runs a
    /// Process that yields.
    case mainTurn
}

/// The collections the allocating Process must have had, and the rounds a
/// worker makes behind the epoch before it is said to stand: ten times the
/// polls between two slow polls (`pollEvery`, 1024 here).
private let wantedCollections: UInt64 = 3
private let standRounds: Int64 = 10_240

/// A worker that stood: the words as they were read then.
private struct Stand: Equatable, CustomStringConvertible {
    var worker: Int, epoch: UInt64, word: UInt64, rounds: Int64
    /// The nurseries whose collection was past its finish and not done:
    /// between the two are only the sweep and the wait for the epoch.
    var waiting: [Int]
    var description: String { "worker \(worker) made \(rounds) rounds with its word at \(word) and E at \(epoch), waiting nurseries \(waiting)" }
}

private func waitingNurseries(_ vm: VM) -> [Int] {
    guard let y = unsafe vm.state.pointee.young else { return [] }
    return (0..<(unsafe y.pointee.count)).filter {
        unsafe !y.pointee.done[$0].load(ordering: .acquiring) && !y.pointee.collecting[$0].load(ordering: .acquiring)
    }
}

/// Watch until the allocating Process has ended (nil) or a worker stands.
/// With no stop: a stop waits for the collection that stands, and would hang
/// here, and its poll would move the words that are watched.
/// The rounds are read before and after the two words: the later sample's
/// count before its words, the earlier one's after, so every round of the
/// difference was made between the two looks at the same two words. The
/// epoch only grows and a word only takes it, so equal at both looks is
/// unmoved between them.
private func watch(_ rt: Runtime, workers: Range<Int>) -> Stand? {
    let vm = rt.vm
    func rounds(_ w: Int) -> Int64 { vm.globalNow(20 + w).smallIntegerValue }
    var behind: [Int: (epoch: UInt64, word: UInt64, rounds: Int64)] = [:]
    // The ceiling is for a fault this test does not name (nothing ends and
    // nothing stands): a failure of its own, never read as either answer.
    let end = now() + 1_800_000_000_000
    while vm.globalNow(11) == rt.image.nilObject {
        if now() > end {
            Issue.record("neither ended nor stood in 1800 s: \(vm.collectorNow), behind \(behind)")
            return nil
        }
        for w in workers {
            let before = rounds(w)
            atomicMemoryFence(ordering: .sequentiallyConsistent)
            let epoch = vm.globalEpoch, word = vm.epochWord(worker: w)
            guard word < epoch else { behind[w] = nil; continue }
            if let b = behind[w], b.epoch == epoch, b.word == word {
                if before - b.rounds >= standRounds {
                    return Stand(worker: w, epoch: epoch, word: word, rounds: before - b.rounds, waiting: waitingNurseries(vm))
                }
                continue
            }
            atomicMemoryFence(ordering: .sequentiallyConsistent)
            behind[w] = (epoch, word, rounds(w))
        }
        usleep(200)
    }
    return nil
}

/// Runs `shape`: the loops first, then, once each has begun, the allocating
/// Process beside them. Answers the worker that stood, if one did, and
/// prints what it compared.
private func standing(_ shape: Shape, _ configure: (inout VMConfig) -> Void = { _ in }) throws -> Stand? {
    let background = shape == .threeYields ? 4 : shape == .mainTurn ? 1 : 2
    let rt = try Runtime(progressSrc, background: background, pollEvery: 1024, start: false, configure: { c in
        c.nursery.bytes = 1 << 19
        c.young.mode = .offload
        // No marking cycle: only a young collection moves E here, and the
        // globals the test reads outside the VM do not move.
        c.marking.enabled = false
        configure(&c)
    })
    let vm = rt.vm
    #expect(vm.hasYoungCollection)
    for w in 0...background { vm.setGlobal(20 + w, int(0)) }
    vm.setGlobal(13, vm.newSemaphore())
    vm.setGlobal(14, vm.newSemaphore())
    var loops: [Oop] = []
    switch shape {
    case .yield: loops = [rt.spawn("progressYield:", [int(0)])]
    case .threeYields: loops = (0..<3).map { rt.spawn("progressYield:", [int($0)]) }
    case .semaphores:
        rt.spawn("progressPartner")
        loops = [rt.spawn("progressPair:", [int(0)])]
    case .mainTurn: loops = [rt.spawn("progressYield:", [int(0)], main: true)]
    }
    rt.start()
    // One turn with no deadline a test reaches, on a thread of its own: it
    // ends with its Process.
    let turn = shape == .mainTurn ? TestThread { _ = vm.runMain(budgetNs: 3_600_000_000_000) } : nil
    #expect(eventually(600) { loops.indices.allSatisfy { vm.globalNow(40 + $0) != rt.image.nilObject } })
    let allocates = rt.spawn("progressAllocate:", [int(100_000)])
    let stand = watch(rt, workers: 0..<(background + 1))
    vm.setGlobalNow(15, int(1))
    rt.waitAllTerminatedOnProgress("epochProgress.\(shape.rawValue)")
    turn?.join()
    let rounds = loops.map { rt.result($0) }
    #expect(rt.result(allocates) == 0)
    vm.shutdown()
    let collections = vm.youngCounters.collectionsLocal
    let wait = vm.youngLog.map(\.epochWaitNs).max() ?? 0
    print("epoch-progress \(shape.rawValue) stood=\(stand.map { "\($0)" } ?? "none") standRounds=\(standRounds) rounds=\(rounds) collections=\(collections) wanted=\(wantedCollections) slices=\(vm.counters[.slices]) stops=\(vm.counters[.stops]) longestEpochWaitMs=\(Double(wait) / 1e6)")
    #expect(collections >= wantedCollections)
    #expect(rounds.allSatisfy { $0 > 0 })
    rt.stop(shutdown: false)
    return stand
}

@Suite(.serialized) struct AWorkersEpochWordMovesWhileItRuns {
    @Test(arguments: Shape.allCases)
    fileprivate func aYoungCollectionEndsBesideShortSlices(_ shape: Shape) throws {
        #expect(try standing(shape) == nil)
    }

    /// The broken variant (`sliceKeepsEpoch`, the code at 27fd6159), in
    /// every shape: the fault itself. The loop's worker went on for ten
    /// thousand rounds with its word below E, and a collection was waiting.
    @Test(arguments: Shape.allCases)
    fileprivate func withTheWordKeptAcrossSlicesTheCollectionStands(_ shape: Shape) throws {
        let stand = try #require(try standing(shape) { $0.young.testSwitches.sliceKeepsEpoch = true })
        #expect(stand.word < stand.epoch && stand.rounds >= standRounds && !stand.waiting.isEmpty)
    }

    /// The mechanism, by its other end: with the variant, a slow poll in
    /// every slice moves the word all the same.
    @Test func withASlowPollInEverySliceTheCollectionEnds() throws {
        #expect(try standing(.yield) {
            $0.pollEvery = 2
            $0.young.testSwitches.sliceKeepsEpoch = true
        } == nil)
    }

    /// The word itself: the epoch moves while one worker runs nothing but
    /// slices of a loop of yields; a thousand slices later its word has it.
    @Test func aThousandShortSlicesTakeTheEpoch() throws {
        let (before, epoch, word) = try wordAfterSlices()
        print("epoch-progress word before=\(before) epoch=\(epoch) word=\(word)")
        #expect(word == epoch)
        let (_, epochThen, kept) = try wordAfterSlices { $0.young.testSwitches.sliceKeepsEpoch = true }
        print("epoch-progress word kept across slices epoch=\(epochThen) word=\(kept)")
        #expect(kept < epochThen)
    }

    /// The relocator's frees wait for the same word: its evacuated blocks
    /// are free a thousand slices later, with no pause.
    @Test(arguments: [YoungMode.offload, .stw])
    func evacuatedBlocksAreFreedBesideShortSlices(_ mode: YoungMode) throws {
        let (evacuated, left) = try blocksLeft(mode)
        print("epoch-progress relocation young=\(mode) evacuated=\(evacuated) leftAfterSlices=\(left)")
        #expect(evacuated >= 2)
        #expect(left == 0)
        let (held, still) = try blocksLeft(mode) { $0.young.testSwitches.sliceKeepsEpoch = true }
        print("epoch-progress relocation young=\(mode) word kept across slices evacuated=\(held) leftAfterSlices=\(still)")
        #expect(held >= 2 && still == held)
    }
}

/// Wait until the VM has begun `n` more slices.
private func moreSlices(_ rt: Runtime, _ n: UInt64) {
    let from = rt.vm.counters[.slices]
    #expect(eventually(600) { rt.vm.counters[.slices] >= from + n })
}

private func wordAfterSlices(_ configure: (inout VMConfig) -> Void = { _ in }) throws -> (UInt64, UInt64, UInt64) {
    let rt = try Runtime(progressSrc, background: 1, pollEvery: 1024, configure: configure)
    rt.vm.setGlobal(21, int(0))
    rt.spawn("progressYield:", [int(0)])
    moreSlices(rt, 1000)
    let before = rt.vm.epochWord(worker: 1)
    // The epoch a collection would take; no nursery is behind this one.
    unsafe rt.vm.state.pointee.epoch.pointee.wrappingAdd(1, ordering: .sequentiallyConsistent)
    let epoch = rt.vm.globalEpoch
    moreSlices(rt, 1000)
    let word = rt.vm.epochWord(worker: 1)
    rt.vm.setGlobal(11, int(1))
    rt.waitAllTerminatedOnProgress("epochProgress.word")
    rt.stop()
    return (before, epoch, word)
}

private func blocksLeft(_ mode: YoungMode, _ configure: (inout VMConfig) -> Void = { _ in }) throws -> (Int, Int) {
    let rt = try Runtime(relocSrc + progressSrc, background: 1, pollEvery: 1024, start: false, configure: { c in
        c.nursery.bytes = 1 << 20
        c.nursery.age = 1
        c.young.mode = mode
        c.marking.markerThread = false
        c.relocation.testSwitches.manualRelocation = true
        configure(&c)
    })
    rt.sparseCycle()
    rt.vm.setGlobal(21, int(0))
    rt.vm.setGlobal(11, rt.image.nilObject)
    rt.start()
    rt.spawn("progressYield:", [int(0)])
    moreSlices(rt, 1000)
    let freed = rt.vm.relocationCountersNow.freedByEpoch
    rt.vm.relocate()
    let evacuated = rt.vm.pendingBlocksNow.count + Int(rt.vm.relocationCountersNow.freedByEpoch - freed)
    moreSlices(rt, 1000)
    rt.vm.freePendingNow()
    let left = rt.vm.pendingBlocksNow.count
    rt.vm.setGlobal(11, int(1))
    rt.waitAllTerminatedOnProgress("epochProgress.relocation")
    rt.stop()
    return (evacuated, left)
}
