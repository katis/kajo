// A blocking region lets the epoch pass (docs/modules/blocking-epoch.md): a
// worker inside a region polls nothing and begins no slice, so a word it
// keeps stands as long as the region does, and another worker's young
// collection waits for it. One test a user of the region: the shell call
// (primitive 29), the view call (150), the client's call (164), the saver's
// write (142) and the opening of a C library (174's `foreignResolve`).
//
// The region is held open by the host's side of each: a gate the test opens,
// and for the library a named pipe, whose opening waits for a writer. The
// test reads the VM's words with no stop (a stop waits for the region).
//
// What ends a run is one of two things the VM says, both with the region
// still held: `wantedCollections` collections have ended since the region was
// seen, or the region's worker *stands*: its word is below E, and a
// collection is past its finish and not done. While the region is held its
// worker stores nothing, so a word once seen below E stays there, and one
// reading is enough. With a word kept, at most one collection can end after
// the region is seen (one that had read the word before the last E); so the
// wanted ones cannot come with the fault, and the stand cannot be seen
// without it. The allocating Process goes on until the test ends it.

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation
import Synchronization
import Testing
@testable import KajoVM

/// Global 15 ends the allocating Process; 18 hands an object of its nursery
/// to the main worker's Process.
private let regionSrc = """
class RegionBinding Object 0
class RegionAddress Object 2 fixed
method RegionBinding class nothing temps=0 prim=173
  pragma cfunction:types: 'kajo_nothing' #(#Void)
  push_nil
  return_top
end
method UndefinedObject regionAllocate temps=0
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
; An Array with 42 in it into global 18, then garbage until the end
method UndefinedObject regionHandOver temps=1
  push_lit @Array
  push_int 1
  send new: 1
  store_temp 0
  push_temp 0
  push_int 1
  push_int 42
  send at:put: 2
  pop
  push_nil
  push_int 18
  push_temp 0
  send globalAt:put: 2
  pop
  push_nil
  store_temp 0
  push_nil
  send regionAllocate 0
  return_top
end
; Take it, so that only this stack names it, and read it after the region
method UndefinedObject regionHold temps=1
wait:
  push_nil
  push_int 18
  send globalAt: 1
  store_temp 0
  push_temp 0
  push_nil
  identical
  jump_if_false taken
  jump wait
taken:
  push_nil
  push_int 18
  push_nil
  send globalAt:put: 2
  pop
  push_nil
  push_int 21
  send setLabel: 1
  pop
  push_temp 0
  push_int 1
  send at: 1
  return_top
end
method UndefinedObject viewCall:handle:with: temps=0 prim=150
  push_int -1
  return_top
end
method UndefinedObject clientCall:handle:with: temps=0 prim=164
  push_int -1
  return_top
end
method UndefinedObject save: temps=0 prim=142
  push_int -1
  return_top
end
method UndefinedObject regionShell temps=0
  push_nil
  push_int 21
  send setLabel: 1
  return_top
end
method UndefinedObject regionView temps=0
  push_nil
  push_lit 'op'
  push_nil
  push_lit @Array
  push_int 0
  send new: 1
  send viewCall:handle:with: 3
  return_top
end
method UndefinedObject regionClient temps=0
  push_nil
  push_lit 'op'
  push_nil
  push_lit @Array
  push_int 0
  send new: 1
  send clientCall:handle:with: 3
  return_top
end
method UndefinedObject regionSave temps=0
  push_nil
  push_lit 'a.img'
  send save: 1
  jump_if_false here
  push_int 100
  return_top
here:
  push_int 42
  return_top
end

"""

private enum RegionUser: String, CaseIterable, Sendable {
    /// Primitive 29 on the main worker, in one turn.
    case shellCall
    /// Primitive 150 on the main worker.
    case viewCall
    /// Primitive 164 on a background worker.
    case clientCall
    /// Primitive 142's write, on a background worker.
    case save
#if canImport(Darwin)
    /// The opening of a library no table names, on the host's worker. (A
    /// pipe's opening is the Mac's loader's; not tried with Linux's.)
    case library
#endif

    var onMain: Bool { self == .shellCall || self == .viewCall }
}

private let wantedCollections = 3

/// The host's side of a region: entered, it waits until the test lets it go.
private final class RegionGate: ImageSaver, @unchecked Sendable {
    let open = Atomic<Bool>(false)
    let entered = Atomic<Bool>(false)
    let folder: String? = nil
    func hold() {
        entered.store(true, ordering: .releasing)
        while !open.load(ordering: .acquiring) { usleep(200) }
    }
    /// The hooks of a host whose shell call (primitive 29) holds here and
    /// answers twice its argument.
    var hooks: VMHooks {
        VMHooks(context: Unmanaged.passUnretained(self).toOpaque(), wakeMain: { _ in }, stuck: { _, _, _, _ in },
                shell: { ctx, _, v in
                    Unmanaged<RegionGate>.fromOpaque(ctx!).takeUnretainedValue().hold()
                    return v * 2
                })
    }
    func save(name: String, bytes: [UInt8]) -> ImageSaveAnswer {
        hold()
        return .written
    }
}

/// A thread the test ends with, whose end is waited for with a ceiling: one
/// that never comes is a failure that says so, not a hang.
private final class EndingThread: @unchecked Sendable {
    private let over = Atomic<Bool>(false)
    private var thread: TestThread? = nil
    init(_ body: @escaping () -> Void) {
        thread = TestThread { [self] in
            body()
            over.store(true, ordering: .releasing)
        }
    }
    var ended: Bool { over.load(ordering: .acquiring) }
    func join(_ what: String) {
        guard eventually(600, { ended }) else {
            Issue.record("600 s without the end of \(what)")
            return
        }
        thread?.join()
    }
}

/// One look at the VM under the safepoint mutex, where a region begins and
/// ends and a collection ends; the words are atomics.
private struct RegionLook: CustomStringConvertible {
    /// The worker in a region, nil with none.
    var worker: Int? = nil
    var word: UInt64 = 0
    var epoch: UInt64 = 0
    /// Collections ended since the VM began.
    var ended = 0
    /// Nurseries whose collection is past its finish and not done.
    var waiting: [Int] = []
    var stands: Bool { worker != nil && word != 0 && word < epoch && !waiting.isEmpty }
    var description: String {
        "worker=\(worker.map { "\($0)" } ?? "none") word=\(word == quiescentEpoch ? "quiescent" : "\(word)") E=\(epoch) ended=\(ended) waiting=\(waiting)"
    }

    init(_ vm: VM) {
        unsafe vm.state.pointee.safepointLock.lock()
        defer { unsafe vm.state.pointee.safepointLock.unlock() }
        let sp = unsafe vm.state.pointee.safepoint
        worker = (0..<(unsafe vm.state.pointee.workerCount)).first { unsafe sp.pointee.blocking[$0] }
        guard let y = unsafe vm.state.pointee.young else { return }
        // The word before E: a word that moved between the two reads is
        // never taken for one behind.
        if let w = worker { word = unsafe vm.state.shared(w).pointee.epoch.load(ordering: .sequentiallyConsistent) }
        epoch = vm.globalEpoch
        ended = unsafe Int(y.pointee.log.pointee.collectionsLocal + y.pointee.log.pointee.collectionsOffloaded)
        waiting = (0..<(unsafe y.pointee.count)).filter {
            unsafe !y.pointee.done[$0].load(ordering: .acquiring) && !y.pointee.collecting[$0].load(ordering: .acquiring)
        }
    }
}

private struct RegionSeen {
    var first: RegionLook
    var last: RegionLook
    /// Collections ended between the two, the region held at both.
    var ended: Int { last.ended - first.ended }
}

/// Runs the region of `user` beside a Process that allocates, until enough
/// collections ended or the region's worker stands; then lets the region go
/// and ends the run. Prints what it compared.
private func holdRegion(_ user: RegionUser, _ configure: (inout VMConfig) -> Void = { _ in }) throws -> RegionSeen {
    let background = user.onMain ? 1 : 2
    let rt = try Runtime(regionSrc, background: background, pollEvery: 1024, start: false, configure: { c in
        c.nursery.bytes = 1 << 19
        c.young.mode = .offload
        // No marking cycle: no stop is asked for while the region is held,
        // and only a young collection moves E.
        c.marking.enabled = false
        c.foreign = ForeignConfig(engine: randomForeignEngine, libraries: [:])
        configure(&c)
    })
    let vm = rt.vm
    #expect(vm.hasYoungCollection)
    let gate = RegionGate()
    var callbacks = ShellCallbacks()
    callbacks.views = { _ in gate.hold(); return .int(42) }
    callbacks.client = { _ in gate.hold(); return .int(42) }
    let bridge = ShellBridge(callbacks)
    var hooks = gate.hooks
    hooks.host = Unmanaged.passUnretained(bridge).toOpaque()
    vm.hooks = hooks
    vm.setImageHost(saver: gate, keep: 0)

    rt.start()
    rt.spawn("regionAllocate")
    var call: Oop = .none
    var side: EndingThread? = nil
    var letGo: () -> Void = { gate.open.store(true, ordering: .releasing) }
    switch user {
    case .shellCall, .viewCall:
        call = rt.spawn(user == .shellCall ? "regionShell" : "regionView", main: true)
        // One turn with no deadline a test reaches: it ends with its Process.
        side = EndingThread { _ = vm.runMain(budgetNs: 3_600_000_000_000) }
    case .clientCall: call = rt.spawn("regionClient")
    case .save: call = rt.spawn("regionSave")
#if canImport(Darwin)
    case .library:
        let pipe = NSTemporaryDirectory() + "kajo-region-\(getpid())-\(UInt32.random(in: 0...UInt32.max)).dylib"
        try #require(mkfifo(pipe, 0o600) == 0)
        let done = Atomic<Bool>(false)
        let refused = Mutex<[String]>([])
        side = EndingThread {
            let why = vm.resolveForeignForTest(className: "RegionBinding", selectors: ["nothing"], library: pipe, addressClass: "RegionAddress")
            refused.withLock { $0 = why }
            done.store(true, ordering: .releasing)
        }
        letGo = {
            // The opening returns once a writer opened the pipe; refused
            // here (ENXIO) while no reader waits.
            let end = now() + 600_000_000_000
            while !done.load(ordering: .acquiring) && now() < end {
                let fd = Glue.openForWriting(pipe)
                if fd >= 0 { close(fd) }
                usleep(1000)
            }
            unlink(pipe)
            let why = refused.withLock { $0 }
            #expect(why.count == 1 && why[0].contains("no library"), "\(why)")
        }
#endif
    }

    // The ceiling is for a fault this test does not name: a failure of its
    // own, and the region is let go whatever came.
    let end = now() + 600_000_000_000
    var first = RegionLook(vm)
    while first.worker == nil && now() < end {
        usleep(200)
        first = RegionLook(vm)
    }
    var seen = RegionSeen(first: first, last: first)
    if first.worker == nil { Issue.record("\(user): no region was entered in 600 s: \(first); \(vm.collectorNow)") }
    while first.worker != nil && seen.ended < wantedCollections && !seen.last.stands {
        if now() > end {
            Issue.record("\(user): neither seen in 600 s: first \(first), last \(seen.last); \(vm.collectorNow)")
            break
        }
        usleep(200)
        seen.last = RegionLook(vm)
    }
    letGo()
    // The collections go on once the region has ended, whatever it kept.
    let atEnd = RegionLook(vm).ended
    #expect(eventually(600) { RegionLook(vm).ended > atEnd })
    vm.setGlobalNow(15, int(1))
    rt.waitAllTerminatedOnProgress("blockingEpoch.\(user.rawValue)")
    side?.join("\(user)'s own thread")
    if call != .none { #expect(rt.result(call) == 42) }
    vm.shutdown()
    let wait = vm.youngLog.map(\.epochWaitNs).max() ?? 0
    print("blocking-epoch \(user.rawValue) first[\(seen.first)] last[\(seen.last)] endedWhileHeld=\(seen.ended) wanted=\(wantedCollections) stands=\(seen.last.stands) endedAtRelease=\(atEnd) longestEpochWaitMs=\(Double(wait) / 1e6)")
    rt.stop(shutdown: false)
    withExtendedLifetime((gate, bridge)) {}
    return seen
}

private enum Glue {
    static func openForWriting(_ path: String) -> Int32 { open(path, O_WRONLY | O_NONBLOCK) }
}

@Suite(.serialized) struct ABlockingRegionLetsTheEpochPass {
    /// Collections end while the region is held, its worker the same at the
    /// first look and the last, and it never stands.
    @Test(arguments: RegionUser.allCases)
    fileprivate func collectionsEndWhileTheRegionIsHeld(_ user: RegionUser) throws {
        let seen = try holdRegion(user)
        #expect(!seen.last.stands, "\(seen.last)")
        #expect(seen.ended >= wantedCollections)
        #expect(seen.first.worker != nil && seen.last.worker == seen.first.worker)
    }

    /// The broken variant (`regionKeepsEpoch`, the code at 58b7f830), for
    /// every user: a collection waits for its epoch, with the word of the
    /// region's worker below it.
    @Test(arguments: RegionUser.allCases)
    fileprivate func withTheWordKeptInARegionTheCollectionStands(_ user: RegionUser) throws {
        let seen = try holdRegion(user) { $0.young.testSwitches.regionKeepsEpoch = true }
        #expect(seen.last.stands, "\(seen.last)")
        #expect(seen.ended < wantedCollections && seen.last.worker == seen.first.worker)
    }

    /// What the region's Process holds is whole after it: an object of the
    /// allocating worker's nursery that only the main Process's stack names,
    /// while that nursery is collected and its eden reused again and again.
    @Test func whatTheRegionsStackHoldsIsWholeAfterIt() throws {
        let rt = try Runtime(regionSrc, background: 1, pollEvery: 1024, start: false, configure: { c in
            c.nursery.bytes = 1 << 19
            c.young.mode = .offload
            c.marking.enabled = false
        })
        let vm = rt.vm
        #expect(vm.hasYoungCollection)
        let gate = RegionGate()
        vm.hooks = gate.hooks
        rt.start()
        let hold = rt.spawn("regionHold", main: true)
        rt.spawn("regionHandOver")
        let turn = EndingThread { _ = vm.runMain(budgetNs: 3_600_000_000_000) }
        #expect(eventually(600) { gate.entered.load(ordering: .acquiring) })
        let first = RegionLook(vm)
        #expect(eventually(600) { RegionLook(vm).ended >= first.ended + wantedCollections })
        let last = RegionLook(vm)
        gate.open.store(true, ordering: .releasing)
        turn.join("the main worker's turn")
        vm.setGlobalNow(15, int(1))
        rt.waitAllTerminatedOnProgress("blockingEpoch.held")
        let v = rt.result(hold)
        print("blocking-epoch held object first[\(first)] last[\(last)] value=\(v)")
        #expect(first.worker == 0 && last.worker == 0)
        #expect(v == 42)
        rt.stop()
    }

    /// The relocator's frees look at the same words: with a worker in a
    /// region its evacuated blocks are freed by epoch, in either young mode
    /// (`stw` has relocation too, and no rounds). No thread of the VM runs
    /// but the turn that stands in the region: no order is left open.
    @Test(arguments: [YoungMode.offload, .stw])
    func evacuatedBlocksAreFreedWhileARegionIsHeld(_ mode: YoungMode) throws {
        let (evacuated, left, word) = try blocksLeftBesideARegion(mode)
        print("blocking-epoch relocation young=\(mode) word=\(word == quiescentEpoch ? "quiescent" : "\(word)") evacuated=\(evacuated) left=\(left)")
        #expect(evacuated >= 2)
        #expect(left == 0)
        let (held, still, kept) = try blocksLeftBesideARegion(mode) { $0.young.testSwitches.regionKeepsEpoch = true }
        print("blocking-epoch relocation young=\(mode) the word kept: word=\(kept) evacuated=\(held) left=\(still)")
        #expect(held >= 2 && still == held)
    }

    /// The way back: between the region's load of E and its store, where an
    /// offset may have been loaded already, the relocator evacuates the
    /// block. With the 0 the block stays; in the broken variant
    /// (`regionBackSkipsZero`) the word still reads quiescent and the block
    /// is freed under the offset.
    @Test(arguments: [YoungMode.offload, .stw])
    func aRegionsEndStoresEpochZeroFirst(_ mode: YoungMode) throws {
        #expect(try !blockFreedInTheWayBack(mode, skipsZero: false))
        #expect(try blockFreedInTheWayBack(mode, skipsZero: true))
    }
}

/// What the way back's hook reads and waits for.
private final class WayBack: @unchecked Sendable {
    let vm: VM
    let object: Oop
    let armed = Atomic<Bool>(false), inWindow = Atomic<Bool>(false), goOn = Atomic<Bool>(false)
    let offset = Atomic<UInt64>(0), word = Atomic<UInt64>(0)
    init(_ vm: VM, _ object: Oop) { self.vm = vm; self.object = object }
}

/// The main worker's region ends; in its way back the relocator moves an
/// object whose offset the worker has just loaded, and tries to free its
/// block. Answers whether the block was freed while the worker stood there.
private func blockFreedInTheWayBack(_ mode: YoungMode, skipsZero: Bool) throws -> Bool {
    let rt = try relocationBesideARegion(mode) { $0.young.testSwitches.regionBackSkipsZero = skipsZero }
    let vm = rt.vm
    let gate = RegionGate()
    vm.hooks = gate.hooks
    let back = WayBack(vm, rt.kept(0))
    let block = vm.block(of: back.object)
    vm.setEnterWindow({ ctx, worker in
        let b = Unmanaged<WayBack>.fromOpaque(ctx!).takeUnretainedValue()
        guard worker == 0, b.armed.exchange(false, ordering: .acquiringAndReleasing) else { return }
        b.offset.store(b.vm.stateWord(of: b.object), ordering: .relaxed)
        b.word.store(b.vm.epochWord(worker: 0), ordering: .relaxed)
        b.inWindow.store(true, ordering: .releasing)
        while !b.goOn.load(ordering: .acquiring) { usleep(100) }
    }, context: Unmanaged.passUnretained(back).toOpaque())
    let call = rt.spawn("regionShell", main: true)
    let turn = EndingThread { _ = vm.runMain(budgetNs: 3_600_000_000_000) }
    // Armed inside the region: the turn's own entry has passed the hook.
    let entered = eventually(600) { gate.entered.load(ordering: .acquiring) }
    #expect(entered, "no region was entered in 600 s: \(vm.collectorNow)")
    back.armed.store(true, ordering: .releasing)
    gate.open.store(true, ordering: .releasing)
    let there = eventually(600) { back.inWindow.load(ordering: .acquiring) }
    #expect(there)
    vm.relocate()  // moves the object, evacuates its block, looks at the words
    vm.freePendingNow()
    let freed = !vm.isBlockInUseNow(block)
    let word = back.word.load(ordering: .relaxed)
    back.goOn.store(true, ordering: .releasing)
    turn.join("the main worker's turn")
    print("blocking-epoch way back young=\(mode) skipsZero=\(skipsZero) word=\(word == quiescentEpoch ? "quiescent" : "\(word)") freedUnderTheOffset=\(freed)")
    #expect(BlockHeap.block(ofOffset: back.offset.load(ordering: .relaxed)) == block && vm.block(of: back.object) != block)
    vm.setEnterWindow(nil, context: nil)
    #expect(rt.result(call) == 42)
    rt.stop()
    withExtendedLifetime((gate, back)) {}
    return freed
}

/// A VM no thread of its own runs, sparse blocks marked and selected, and
/// the test's thread the relocator.
private func relocationBesideARegion(_ mode: YoungMode, _ configure: (inout VMConfig) -> Void) throws -> Runtime {
    let rt = try Runtime(relocSrc + regionSrc, background: 1, pollEvery: 1024, start: false, configure: { c in
        c.nursery.bytes = 1 << 20
        c.nursery.age = 1
        c.young.mode = mode
        c.marking.markerThread = false
        c.relocation.testSwitches.manualRelocation = true
        configure(&c)
    })
    #expect(rt.vm.hasYoungCollection == (mode == .offload))
    rt.sparseCycle()
    return rt
}

/// The main worker in a region; the relocator evacuates and frees what the
/// epochs let it. Answers the blocks evacuated, those still held and the
/// region's worker's word.
private func blocksLeftBesideARegion(_ mode: YoungMode, _ configure: (inout VMConfig) -> Void = { _ in }) throws -> (Int, Int, UInt64) {
    let rt = try relocationBesideARegion(mode, configure)
    let vm = rt.vm
    let gate = RegionGate()
    vm.hooks = gate.hooks
    let call = rt.spawn("regionShell", main: true)
    let turn = EndingThread { _ = vm.runMain(budgetNs: 3_600_000_000_000) }
    let entered = eventually(600) { gate.entered.load(ordering: .acquiring) }
    #expect(entered, "no region was entered in 600 s: \(vm.collectorNow)")
    let before = vm.relocationCountersNow.freedByEpoch
    vm.relocate()
    let evacuated = vm.pendingBlocksNow.count + Int(vm.relocationCountersNow.freedByEpoch - before)
    vm.freePendingNow()
    let left = vm.pendingBlocksNow.count, word = vm.epochWord(worker: 0)
    gate.open.store(true, ordering: .releasing)
    turn.join("the main worker's turn")
    #expect(rt.result(call) == 42)
    #expect(rt.keptSum == sparseSum)
    rt.stop()
    return (evacuated, left, word)
}
