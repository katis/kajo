// A worker's epoch word moves while the worker runs
// (docs/modules/epoch-progress.md, invariant YOUNG-15): a worker whose
// slices each end before `pollEvery` polls, and that always finds a Process
// to run, reaches neither a slow poll nor a wait. Its word moved at neither,
// and a young collection on another worker waited for it as long as that went
// on.
//
// The loops are bounded by a count of their own rounds, never by a clock: a
// loop gives up after `quietRounds` rounds in which the allocating Process
// made no progress (it says so in global 12 after every allocation).

import Synchronization
import Testing
@testable import KajoVM

/// Globals: 11 set when the allocating Process has ended, 12 its count so
/// far, 13 and 14 the Semaphores, 15 set when a loop has ended.
private let progressSrc = """
; t0 = n, t1 = i: n Arrays of 8, the count in global 12; then global 11 := 1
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
  push_nil
  push_int 12
  push_temp 1
  send globalAt:put: 2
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
; Yield until global 11 is set: answers the yields. After t0 yields with
; global 12 unchanged it gives up: answers minus the yields.
; t1 = yields, t2 = yields since global 12 changed, t3 = its last value
method UndefinedObject progressYield: temps=3
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
  push_int 0
  store_temp 3
loop:
  push_nil
  push_int 11
  send globalAt: 1
  push_nil
  identical
  jump_if_false ended
  push_nil
  push_int 12
  send globalAt: 1
  push_temp 3
  eq
  jump_if_true quiet
  push_nil
  push_int 12
  send globalAt: 1
  store_temp 3
  push_int 0
  store_temp 2
quiet:
  push_temp 0
  push_temp 2
  le
  jump_if_true gaveUp
  push_nil
  send yield 0
  pop
  push_temp 1
  push_int 1
  add
  store_temp 1
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump loop
gaveUp:
  push_int 0
  push_temp 1
  sub
  return_top
ended:
  push_temp 1
  return_top
end
; The same loop, each round one exchange with `progressPartner`: signal
; global 13, wait on global 14.
method UndefinedObject progressPair: temps=3
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
  push_int 0
  store_temp 3
loop:
  push_nil
  push_int 11
  send globalAt: 1
  push_nil
  identical
  jump_if_false ended
  push_nil
  push_int 12
  send globalAt: 1
  push_temp 3
  eq
  jump_if_true quiet
  push_nil
  push_int 12
  send globalAt: 1
  store_temp 3
  push_int 0
  store_temp 2
quiet:
  push_temp 0
  push_temp 2
  le
  jump_if_true gaveUp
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
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump loop
gaveUp:
  push_int 0
  push_temp 1
  sub
  store_temp 1
ended:
  push_nil
  push_int 15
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
  push_int 15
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
/// loop makes with no progress of it before it gives up.
private let wantedCollections: UInt64 = 3
private let quietRounds: Int64 = 1_000_000

/// Runs `shape`. Answers whether every loop saw the allocating Process end,
/// and prints what it counted.
private func progresses(_ shape: Shape, quietRounds: Int64 = quietRounds, _ configure: (inout VMConfig) -> Void = { _ in }) throws -> Bool {
    let background = shape == .threeYields ? 4 : shape == .mainTurn ? 1 : 2
    let rt = try Runtime(progressSrc, background: background, pollEvery: 1024, start: false, configure: { c in
        c.nursery.bytes = 1 << 19
        c.young.mode = .offload
        configure(&c)
    })
    #expect(rt.vm.hasYoungCollection)
    rt.vm.setGlobal(12, int(0))
    rt.vm.setGlobal(13, rt.vm.newSemaphore())
    rt.vm.setGlobal(14, rt.vm.newSemaphore())
    var loops: [Oop] = []
    let quiet = [int(quietRounds)]
    switch shape {
    case .yield: loops = [rt.spawn("progressYield:", quiet)]
    case .threeYields: loops = (0..<3).map { _ in rt.spawn("progressYield:", quiet) }
    case .semaphores:
        rt.spawn("progressPartner")
        loops = [rt.spawn("progressPair:", quiet)]
    case .mainTurn: loops = [rt.spawn("progressYield:", quiet, main: true)]
    }
    let allocates = rt.spawn("progressAllocate:", [int(100_000)])
    rt.start()
    // One turn with no deadline a test reaches: it ends with its Process.
    if shape == .mainTurn { while rt.vm.liveProcessCount > 0 { _ = rt.vm.runMain(budgetNs: 3_600_000_000_000) } }
    rt.waitAllTerminatedOnProgress("epochProgress.\(shape.rawValue)")
    let rounds = loops.map { rt.result($0) }
    #expect(rt.result(allocates) == 0)
    rt.vm.shutdown()
    let collections = rt.vm.youngCounters.collectionsLocal
    let wait = rt.vm.youngLog.map(\.epochWaitNs).max() ?? 0
    print("epoch-progress \(shape.rawValue) rounds=\(rounds) quietRounds=\(quietRounds) collections=\(collections) wanted=\(wantedCollections) slices=\(rt.vm.counters[.slices]) longestEpochWaitMs=\(Double(wait) / 1e6)")
    #expect(collections >= wantedCollections)
    rt.stop(shutdown: false)
    return rounds.allSatisfy { $0 >= 0 }
}

@Suite(.serialized) struct AWorkersEpochWordMovesWhileItRuns {
    @Test(arguments: Shape.allCases)
    fileprivate func aYoungCollectionEndsBesideShortSlices(_ shape: Shape) throws {
        #expect(try progresses(shape))
    }

    /// The broken variant (`sliceKeepsEpoch`, the code at 27fd6159): the
    /// loop gives up.
    @Test func withTheWordKeptAcrossSlicesTheCollectionStands() throws {
        #expect(try !progresses(.yield, quietRounds: 100_000) { $0.young.testSwitches.sliceKeepsEpoch = true })
    }

    /// The mechanism, by its other end: with the variant, a slow poll in
    /// every slice moves the word all the same.
    @Test func withASlowPollInEverySliceTheCollectionEnds() throws {
        #expect(try progresses(.yield) {
            $0.pollEvery = 2
            $0.young.testSwitches.sliceKeepsEpoch = true
        })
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
    rt.vm.setGlobal(12, int(0))
    rt.spawn("progressYield:", [int(1 << 40)])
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
    rt.vm.setGlobal(12, int(0))
    rt.vm.setGlobal(11, rt.image.nilObject)
    rt.start()
    rt.spawn("progressYield:", [int(1 << 40)])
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
