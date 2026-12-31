// A worker's epoch word moves while the worker runs
// (docs/modules/epoch-progress.md, invariant YOUNG-15): a worker whose
// slices each end before `pollEvery` polls, and that always finds a Process
// to run, reaches neither a slow poll nor a wait. Its word moved at neither,
// and a young collection on another worker waited for it as long as that went
// on.
//
// What ends a test is progress, never a clock and never a fixed amount of
// work: the allocating Process and the loops go on until the test ends them.
// Each loop counts its rounds by the worker it runs on, and the test watches
// the VM's words. A worker *stood* when it made `standRounds` more rounds
// while E and its own word stayed the same, the word below E and not 0
// (`watch`). A round has at least one poll, so that many rounds hold a slice's
// start or a slow poll, and with the rule either takes E: a thread off the
// CPU makes no rounds, so load alone cannot make a worker stand. And a test
// that no worker stood passes only when a worker made as many rounds as a
// stand takes and then went on through the wanted collections, making rounds
// between each and the next: each of them found that worker running since
// the last. With the fault, a worker that always has a next Process gets past
// one at most. (A collection counted so is not shown to have waited for that
// worker: while another worker is not yet in the VM, one worker runs the
// loop and the allocating Process in turn, a round a slice. That passes with
// the fault only if the other stays out for the whole of it, 17 s or more.)

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Synchronization
import Testing
@testable import KajoVM

/// Globals: 13 and 14 the Semaphores, 15 set by the test to end every loop,
/// 17 set when the pair's loop has ended, 20 + w the rounds made on worker w,
/// 40 + i set when loop i has begun.
private let progressSrc = """
; Arrays of 8 until global 15 is set
method UndefinedObject progressAllocate temps=0
loop:
  push_nil
  push_int 15
  send globalAt: 1
  push_nil
  identical
  jump_if_false ended
  push_lit @Array
  push_int 8
  send new: 1
  pop
  jump loop
ended:
  push_int 0
  return_top
end
; Yield until global 15 is set: answers the rounds.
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

/// The rounds a worker makes behind the epoch before it is said to stand: ten
/// times the polls between two slow polls (`pollEvery`, 1024 here).
private let standRounds: Int64 = 10_240
/// What a run in which no worker stands must have had before it may end: one
/// worker made so many rounds beside the collections, and after them so many
/// more collections reached their wait, with rounds of that worker before
/// each.
private let wantedCollections: UInt64 = 3
private let wantedRounds = standRounds

/// A worker that stood: the words as they were read then.
private struct Stand: Equatable, CustomStringConvertible {
    var worker: Int, epoch: UInt64, word: UInt64, rounds: Int64
    /// The nurseries whose collection was not done and not collecting: past
    /// its finish, in the sweep or the wait for the epoch, or for an instant
    /// while it opens. With a word below E the first is meant: E is above it
    /// because a collection has reached its wait.
    var waiting: [Int]
    var description: String { "worker \(worker) made \(rounds) rounds with its word at \(word) and E at \(epoch), waiting nurseries \(waiting)" }
}

private func waitingNurseries(_ vm: VM) -> [Int] {
    guard let y = unsafe vm.state.pointee.young else { return [] }
    return (0..<(unsafe y.pointee.count)).filter {
        unsafe !y.pointee.done[$0].load(ordering: .acquiring) && !y.pointee.collecting[$0].load(ordering: .acquiring)
    }
}

/// What a run is watched for.
private enum Until { case aWorkerStands, enoughWasSeen }

/// What the watch saw.
private struct Seen {
    var stand: Stand? = nil
    /// The epochs passed since the allocating Process was spawned: with no
    /// marking cycle, the collections that reached their wait.
    var collections: UInt64 = 0
    /// The most rounds one worker made between the first of them and the
    /// last.
    var rounds: Int64 = 0
    /// The most collections a worker went through after its wanted rounds.
    var after: UInt64 = 0
}

/// Watch until a worker stands, or (`enoughWasSeen`) until a worker has gone
/// through the wanted collections after its wanted rounds. With no stop: a
/// stop waits for the collection that stands, and would hang here, and its
/// poll would move the words that are watched. It says where it is once a
/// minute, so a run that is cut off from outside leaves its reason.
///
/// A stand: the rounds are read before and after the two words, the later
/// look's count before its words, the earlier one's after, so every round of
/// the difference was made between two looks at the same two words. E only
/// grows. A word takes E, `quiescentEpoch` (never below E) or, on the way into
/// the VM and out of a wait, 0 for a moment; E starts at 1, so a word that
/// stands is never 0, and a 0 is not behind. Any other word was E once, and
/// comes back to an old value never: equal at both looks is unmoved.
///
/// The rounds beside: the first look after the first epoch reads its counts
/// after E; when a later look finds E moved, the counts of the look before it
/// were read while E had not moved yet. The difference lies between the two.
///
/// The collections after: the rounds may all lie before the first collection
/// that finds the worker's word behind, and the look that finds E moved comes
/// before anyone knows whether that word will move. So from the look at which
/// a worker has its wanted rounds, a collection counts for it when a look
/// finds E moved and the worker had made rounds, before that move, since the
/// last look that counted. It ran on after an epoch, and the collection of
/// that epoch ended, since there is one allocating Process and its next
/// collection opens after. A worker whose word stays, and that finds a next
/// Process each time, is behind from the first move on and holds up that
/// collection: it is counted once at most.
private func watch(_ rt: Runtime, workers: Range<Int>, from start: UInt64, until: Until) -> Seen {
    let vm = rt.vm
    func rounds(_ w: Int) -> Int64 { vm.globalNow(20 + w).smallIntegerValue }
    var behind: [Int: (epoch: UInt64, word: UInt64, rounds: Int64)] = [:]
    var seen = Seen()
    var first: [Int64]? = nil, last: [Int64] = [], lastEpoch = start
    // By worker: the collections counted after its wanted rounds (nil before
    // it has them), and its rounds read after E at the look that counted.
    var after = [UInt64?](repeating: nil, count: workers.count), mark = [Int64](repeating: 0, count: workers.count)
    // The ceiling is for a fault this test does not name (what is watched for
    // never comes): a failure of its own, never read as either answer.
    let end = now() + 1_800_000_000_000
    var said = now()
    while true {
        if now() > end {
            Issue.record("not seen in 1800 s: \(until), so far \(seen); \(vm.collectorNow), behind \(behind)")
            return seen
        }
        if now() - said > 60_000_000_000 {
            print("epoch-progress watching for \(until): so far \(seen); \(vm.collectorNow), behind \(behind)")
            said = now()
        }
        // Every Process goes on until the test ends it.
        if vm.counters[.terminations] > 0 {
            Issue.record("a Process ended before the test ended it (process errors \(vm.counters[.processErrors])), so far \(seen)")
            return seen
        }
        let counts = workers.map(rounds)
        atomicMemoryFence(ordering: .sequentiallyConsistent)
        let e = vm.globalEpoch
        if e != lastEpoch {
            atomicMemoryFence(ordering: .sequentiallyConsistent)
            let moved = workers.map(rounds)
            if let first {
                for i in moved.indices {
                    if let n = after[i] {
                        if last[i] > mark[i] {
                            after[i] = n + 1
                            mark[i] = moved[i]
                        }
                    } else if last[i] - first[i] >= wantedRounds {
                        after[i] = 0
                        mark[i] = moved[i]
                    }
                    seen.rounds = max(seen.rounds, last[i] - first[i])
                    seen.after = max(seen.after, after[i] ?? 0)
                }
            } else {
                first = moved
            }
            seen.collections = e - start
            lastEpoch = e
            if until == .enoughWasSeen && seen.after >= wantedCollections { return seen }
        }
        last = counts
        for w in workers {
            let before = rounds(w)
            atomicMemoryFence(ordering: .sequentiallyConsistent)
            let epoch = vm.globalEpoch, word = vm.epochWord(worker: w)
            guard word != 0, word < epoch else { behind[w] = nil; continue }
            if let b = behind[w], b.epoch == epoch, b.word == word {
                if before - b.rounds >= standRounds {
                    seen.stand = Stand(worker: w, epoch: epoch, word: word, rounds: before - b.rounds, waiting: waitingNurseries(vm))
                    return seen
                }
                continue
            }
            atomicMemoryFence(ordering: .sequentiallyConsistent)
            behind[w] = (epoch, word, rounds(w))
        }
        usleep(200)
    }
}

/// Runs `shape`: the loops first, then, once each has begun, the allocating
/// Process beside them, until the watch has what it waits for. Answers what
/// it saw, and prints it beside what is wanted.
private func run(_ shape: Shape, until: Until, _ configure: (inout VMConfig) -> Void = { _ in }) throws -> Seen {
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
    let start = vm.globalEpoch
    let allocates = rt.spawn("progressAllocate")
    let seen = watch(rt, workers: 0..<(background + 1), from: start, until: until)
    vm.setGlobalNow(15, int(1))
    rt.waitAllTerminatedOnProgress("epochProgress.\(shape.rawValue)")
    turn?.join()
    let rounds = loops.map { rt.result($0) }
    #expect(rt.result(allocates) == 0)
    vm.shutdown()
    let wait = vm.youngLog.map(\.epochWaitNs).max() ?? 0
    print("epoch-progress \(shape.rawValue) stood=\(seen.stand.map { "\($0)" } ?? "none") standRounds=\(standRounds) collectionsBeside=\(seen.collections) roundsBeside=\(seen.rounds) wantedRounds=\(wantedRounds) collectionsAfter=\(seen.after) wantedCollections=\(wantedCollections) roundsInAll=\(rounds) collections=\(vm.youngCounters.collectionsLocal) slices=\(vm.counters[.slices]) stops=\(vm.counters[.stops]) longestEpochWaitMs=\(Double(wait) / 1e6)")
    rt.stop(shutdown: false)
    return seen
}

/// No worker stood, and one had the room to and went on through the wanted
/// collections after it.
private func expectNoStand(_ seen: Seen) {
    #expect(seen.stand == nil)
    #expect(seen.rounds >= wantedRounds)
    #expect(seen.after >= wantedCollections)
}

@Suite(.serialized) struct AWorkersEpochWordMovesWhileItRuns {
    /// The fixed arm: after ten thousand rounds of one worker, three more
    /// collections reach their wait beside it, and no worker stands.
    @Test(arguments: Shape.allCases)
    fileprivate func aYoungCollectionEndsBesideShortSlices(_ shape: Shape) throws {
        expectNoStand(try run(shape, until: .enoughWasSeen))
    }

    /// The broken variant (`sliceKeepsEpoch`, the code at 27fd6159), in
    /// every shape: the fault itself. The loop's worker went on for ten
    /// thousand rounds with its word below E, and a collection was waiting.
    /// The allocating Process goes on until then, however late the loop's
    /// worker comes into the VM.
    @Test(arguments: Shape.allCases)
    fileprivate func withTheWordKeptAcrossSlicesTheCollectionStands(_ shape: Shape) throws {
        let stand = try #require(try run(shape, until: .aWorkerStands) { $0.young.testSwitches.sliceKeepsEpoch = true }.stand)
        #expect(stand.word < stand.epoch && stand.rounds >= standRounds && !stand.waiting.isEmpty)
    }

    /// The mechanism, by its other end: with the variant, a slow poll in
    /// every slice moves the word all the same.
    @Test func withASlowPollInEverySliceTheCollectionEnds() throws {
        expectNoStand(try run(.yield, until: .enoughWasSeen) {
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
    rt.vm.setGlobal(21, int(0))
    rt.spawn("progressYield:", [int(0)])
    moreSlices(rt, 1000)
    let before = rt.vm.epochWord(worker: 1)
    // The epoch a collection would take; no nursery is behind this one.
    unsafe rt.vm.state.pointee.epoch.pointee.wrappingAdd(1, ordering: .sequentiallyConsistent)
    let epoch = rt.vm.globalEpoch
    moreSlices(rt, 1000)
    let word = rt.vm.epochWord(worker: 1)
    rt.vm.setGlobal(15, int(1))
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
    rt.start()
    rt.spawn("progressYield:", [int(0)])
    moreSlices(rt, 1000)
    let freed = rt.vm.relocationCountersNow.freedByEpoch
    rt.vm.relocate()
    let evacuated = rt.vm.pendingBlocksNow.count + Int(rt.vm.relocationCountersNow.freedByEpoch - freed)
    moreSlices(rt, 1000)
    rt.vm.freePendingNow()
    let left = rt.vm.pendingBlocksNow.count
    rt.vm.setGlobal(15, int(1))
    rt.waitAllTerminatedOnProgress("epochProgress.relocation")
    rt.stop()
    return (evacuated, left)
}
