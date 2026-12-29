import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

// The rounds of a primitive that starts over have a bound
// (docs/modules/start-over-bound.md, Workers/StartOver.swift). The heap here
// is nearly full: at every wait of an allocation another worker's stop
// collects and leaves old space `room` free blocks and no more, as when other
// Processes had filled the rest. So the allocation that waited gets its
// object, and nothing is left for one that a later round makes again.
//
// The rounds are counted. A call goes on when it has started over
// `goesOn` times (a broken variant `goesOnBroken`); there the heap gets its
// room back, so the call ends and
// the test says the count.

/// Far above any bound claimed here (2 rounds after the first at most).
private let goesOn = 1000
/// The same for a broken variant.
private let goesOnBroken = 50

private let boundFiles: [(file: String, text: [UInt8])] = miniKernel + [
    ("ObjectExtras.st", Array("""
    Extension { #name : #Object }

    Object >> primNextEvent [ <primitive: 154> ^ #refused ]
    Object >> primSymbol [ <primitive: 129> ^ #refused ]
    Object >> primNextRequest [ <primitive: 160> ^ #refused ]
    Object >> primNextRequest: s [ <primitive: 160> ^ #refused ]
    Object >> primCountOf: aClass [ <primitive: 168> ^ #refused ]
    """.utf8)),
    tonel("D", "Object", """
    D class >> array: n [ ^ Array new: n ]
    D class >> arrays: n times: k [
        | i a |
        i := 0.
        [i < k] whileTrue: [a := nil. a := Array new: n. i := i + 1].
        ^ a
    ]
    D class >> event [ ^ self primNextEvent ]
    D class >> request [ ^ self primNextRequest ]
    D class >> request: s [ ^ self primNextRequest: s ]
    D class >> forever [ [true] whileTrue: [self yourself] ]
    D class >> count: aClass [ ^ self primCountOf: aClass ]
    D class >> interned: a [
        "First a whole block, which waits: the stop there leaves no room in any block, so the bucket waits too."
        Array new: 4095.
        ^ a primSymbol
    ]
    """),
    tonel("V", ivars: ["a"], ""),
]

private let boundImage: [UInt8] = {
    var o = KernelBuild.Options()
    o.initialize = false
    o.heapMiB = 64
    return try! KernelBuild.build(boundFiles, options: o).image
}()

/// A structure of 15 structures of 128 Int64 fields: a call that takes it by
/// pointer makes 3840 numbers and an Array of 3840 slots ahead, three blocks.
private let wideAhead = 15 * 128 * 2
private let wideImage: [UInt8] = {
    let wide = structureSource("SWide", (1...15).map { "g\($0) <SLimit>" })
    let probe = """
    Class { #name : #WideProbe, #superclass : #Object, #classVars : [ 'Kept' ] }

    { #category : #a }
    WideProbe class >> library [
    \t<library: 'kajo-test'>
    ]

    { #category : #a }
    WideProbe class >> wide: s <Pointer[SWide]> ^<Int32> [
    \t<cfunction: 'kts_all_is_null'>
    ]

    { #category : #a }
    WideProbe class >> warm [
    \tKept := SWide new.
    \tKept g1 f1: 4611686018427387904.
    \tself wide: Kept.
    \t^ self wide: Kept
    ]

    { #category : #a }
    WideProbe class >> call [
    \t"C's answer, and a number too large for a SmallInteger as the call wrote it back."
    \t| answer |
    \tanswer := self wide: Kept.
    \t^ answer printString , ' ' , Kept g1 f1 printString
    ]

    """
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + [structureClasses.first { $0.0 == "SLimit.class.st" }!, wide]
        + [("WideProbe.class.st", Array(probe.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

private let boundWait = compilerTestsUnderThreadSanitizer ? 1200.0 : 240.0

/// Until `cond`, for as long as the VM makes stops or starts primitives over:
/// `quiet` seconds with neither give up.
private func whileItStops(_ vm: VM, _ what: String?, quiet boundWait: Double = boundWait, _ cond: () -> Bool) -> Bool {
    func words() -> [UInt64] { [vm.counters[.stops], vm.counters[.primitivesStartedOver]] }
    var last = words(), since = DispatchTime.now().uptimeNanoseconds, longest = 0.0
    defer { if let what { printMargin("startOverBound." + what, .deadline, value: longest, bound: boundWait) } }
    while true {
        if cond() { return true }
        let now = DispatchTime.now().uptimeNanoseconds, w = words()
        longest = Swift.max(longest, Double(now - since) / 1e9)
        if w != last { (last, since) = (w, now) }
        if Double(now - since) / 1e9 >= boundWait { return cond() }
        usleep(50)
    }
}

/// At each wait of an allocation of the worker that runs the test's Process:
/// the worker is held until this side's stop is asked for, and parks for it
/// in the wait's own way.
private final class RoomAtEachWait: @unchecked Sendable {
    private let vm: VM, om: ObjectMemory, hook: UnsafeMutablePointer<NativeWrapperHook>
    private let holds = Atomic<Bool>(false), over = Atomic<Bool>(false), waits = Atomic<Int>(0)
    private let softLimit: Int
    /// The classes of the first waits' allocations.
    let classes = Mutex<[UInt64]>([])
    /// The free blocks each stop leaves; nil: the hook makes no stop.
    let room: Int?
    var waited: Int { waits.load(ordering: .relaxed) }
    /// The call had started over `goesOn` times.
    var wentOn: Bool { over.load(ordering: .relaxed) }

    private let most: Int, inStop: ((ObjectMemory) -> Void)?

    init(_ vm: VM, room: Int?, most: Int, inStop: ((ObjectMemory) -> Void)? = nil) {
        self.most = most
        self.inStop = inStop
        self.vm = vm
        self.om = vm.image.om
        self.room = room
        softLimit = vm.image.om.softLimitBlocks
        hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.pointee.at = { ctx, k, v in
            let me = unsafe Unmanaged<RoomAtEachWait>.fromOpaque(ctx!).takeUnretainedValue()
            guard k == allocationWaitHookKind else { return }
            me.atWait(Int(v >> 32), v & 0xFFFF_FFFF)
        }
        vm.setNativeWrapperHook(hook)
    }

    private var requested: Bool {
        unsafe vm.state.pointee.safepointLock.lock()
        defer { unsafe vm.state.pointee.safepointLock.unlock() }
        return unsafe vm.state.pointee.safepoint.pointee.requested
    }

    private func atWait(_ k: Int, _ cls: UInt64) {
        // The old space's way has the hook twice before one wait; the host's
        // own allocations are this side's.
        if unsafe requested || k == vm.state.pointee.workerCount - 1 { return }
        waits.wrappingAdd(1, ordering: .relaxed)
        classes.withLock { if $0.count < 8 { $0.append(cls) } }
        if wentOn { return }
        // The worker's own thread reads its own word.
        if unsafe vm.state.worker(k).pointee.startOver.rounds >= most {
            over.store(true, ordering: .relaxed)
            om.softLimitBlocks = softLimit
            return
        }
        if room == nil { return }
        holds.store(true, ordering: .releasing)
        _ = whileItStops(vm, nil) {
            // What the wait itself answers meanwhile: a young collection's
            // round and its epoch.
            unsafe epochAdvance(vm.state, vm.state.worker(k))
            unsafe serviceRounds(vm.state, vm.state.worker(k))
            return requested || wentOn
        }
    }

    /// The heap's room back, and no worker is held any more.
    func letGo() {
        over.store(true, ordering: .relaxed)
        om.softLimitBlocks = softLimit
    }

    /// One stop of the world that collects and leaves `room` free blocks and
    /// no room in a block that is in use (its contexts are retired).
    func leave(_ room: Int) {
        unsafe vm.host { w in
            _ = unsafe stopWorld(vm.state, w, retry: true) { stop in
                om.softLimitBlocks = softLimit
                unsafe fullCollection(vm.state, stop)
                om.softLimitBlocks = Swift.min(softLimit, om.blocksInUse + room)
                om.withdrawFromPool { om.heap.isInUse($0) }
                inStop?(om)
            }
        }
    }

    /// Makes the stops until every Process has ended.
    func run(quiet: Double = boundWait) -> Bool {
        whileItStops(vm, "end", quiet: quiet) {
            if let room, holds.exchange(false, ordering: .acquiringAndReleasing) { leave(room) }
            return vm.liveProcessCount == 0
        }
    }

    func remove() {
        vm.setNativeWrapperHook(nil)
        hook.deallocate()
        om.softLimitBlocks = softLimit
    }
}

private let classNames: [UInt64: String] = [
    WellKnown.array: "Array", WellKnown.string: "String", WellKnown.symbol: "Symbol", WellKnown.weakArray: "bucket",
    WellKnown.largePositiveInteger: "number", WellKnown.largeNegativeInteger: "number",
]

private struct BoundConfig {
    /// 0: none.
    var nursery = 0
    var young = YoungMode.stw
    var marking = false
    /// Every entry of the pending table taken.
    var full = false
    var pendingCapacity = 256
}

private final class BoundRig {
    let vm: VM, image: Image
    private let driver: Oop
    private var filled: [Int] = []

    init(_ bytes: [UInt8], _ driver: String, _ b: BoundConfig, bridge: ShellBridge? = nil, _ configure: (inout VMConfig) -> Void = { _ in }) throws {
        var vc = VMConfig()
        vc.backgroundWorkers = 1
        vc.nursery.bytes = b.nursery
        vc.marking.enabled = b.marking
        vc.relocation.enabled = false
        vc.young.mode = b.young
        vc.pendingCapacity = b.pendingCapacity
        if bridge == nil { vc.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary]) }
        var c = ObjectMemoryConfig()
        c.heapBytes = 64 << 20
        VerificationLevel.stops.apply(&vc, &c)
        configure(&vc)
        c.onVerifyFailure = .record
        c.reserveBytes = vc.nursery.reserveBytes(workers: vc.workerSlots)
        c.nurseryRegionBytes = vc.nursery.regionBytes(workers: vc.workerSlots)
        image = try Image.load(image: bytes, config: c)
        vm = VM(image: image, config: vc)
        if let bridge { unsafe vm.state.pointee.hooks.host = Unmanaged.passUnretained(bridge).toOpaque() }
        self.driver = image.om.classOop(image.classIndex(named: driver)!)
        try #require(vm.hasYoungCollection == (b.nursery > 0 && b.young == .offload), "the young mode is not the one asked for")
        vm.start()
    }

    /// Every free entry of the pending table taken, as by as many Delays.
    func fill() -> Int {
        let nilObject = image.nilObject
        unsafe vm.host { _ in
            while true {
                let h = unsafe registerPending(vm.state, nilObject)
                if h < 0 { return }
                filled.append(h)
            }
        }
        return filled.count
    }

    func run(_ sel: String, _ args: [Oop] = []) throws -> Oop {
        let p = try spawn(sel, args)
        guard whileItStops(vm, "alone", { vm.liveProcessCount == 0 }) else {
            let ended = abandon()
            print("start-over-bound \(sel) given up: ended=\(ended) end=\(ended ? finish() : "no")")
            throw NeitherEndedNorWentOn(ended: ended)
        }
        return p
    }

    func spawn(_ sel: String, _ args: [Oop] = []) throws -> Oop {
        try #require(vm.spawn(receiver: driver, selector: sel, arguments: args))
    }

    /// The answer, a pointer object as its count of slots.
    func text(_ p: Oop) -> String {
        if let e = vm.error(of: p) { return "error \(e)" }
        let v = vm.result(of: p)
        return vm.inspect { om in
            if v == image.nilObject { return "nil" }
            if v.isSmallInteger { return "\(v.smallIntegerValue)" }
            guard v.isObject else { return "\(v)" }
            if om.isBytes(v) { return om.count(of: v) < 40 ? String(decoding: om.bytes(of: v), as: UTF8.self) : "\(om.count(of: v)) bytes" }
            return "\(om.count(of: v)) slots"
        }
    }

    /// Every Process told to end, and waited for.
    func abandon() -> Bool {
        vm.terminateAll()
        return whileItStops(vm, "given up") { vm.liveProcessCount == 0 }
    }

    func finish() -> String {
        unsafe vm.host { _ in for h in filled { unsafe unregisterPending(vm.state, h) } }
        let pending = vm.pendingRootCount
        vm.shutdown()
        image.om.retireAllContexts()
        let reports = image.om.verifyHeap() + image.om.verifyFreeLists(), stops = vm.counters[.stopVerifierFailures]
        vm.destroy()
        image.destroy()
        return reports.isEmpty && stops == 0 ? "whole pending=\(pending)" : "\(reports.prefix(2)) stop verifier \(stops)"
    }
}

/// One call in the nearly full heap: `answer` and the rounds after its first.
private struct BoundResult {
    var answer = "", rounds = 0, waits = 0, wentOn = false, end = "", line = ""
}

private struct NeitherEndedNorWentOn: Error { let ended: Bool }

private func boundRound(_ name: String, _ rig: BoundRig, _ b: BoundConfig, room: Int?, first: Int, most: Int = goesOn, _ sel: String, _ args: [Oop] = [],
                        quiet: Double = boundWait, inStop: ((ObjectMemory) -> Void)? = nil) throws -> BoundResult {
    let taken = b.full ? rig.fill() : 0
    // The Process is made while there is room; it begins after the first stop.
    let at = RoomAtEachWait(rig.vm, room: room, most: most, inStop: inStop)
    let before = rig.vm.mostStartOverRounds
    at.leave(first)
    let p = try rig.spawn(sel, args)
    guard at.run(quiet: quiet) else {
        // Nothing runs on beside the next test.
        at.letGo()
        let ended = rig.abandon()
        at.remove()
        print("start-over-bound \(name) given up: ended=\(ended) end=\(ended ? rig.finish() : "no")")
        throw NeitherEndedNorWentOn(ended: ended)
    }
    at.remove()
    var r = BoundResult()
    r.answer = rig.text(p)
    r.rounds = rig.vm.mostStartOverRounds
    r.waits = at.waited
    r.wentOn = at.wentOn
    rig.vm.release(p)
    r.end = rig.finish()
    r.line = "start-over-bound \(name) nursery=\(b.nursery) mode=\(b.young.name) marking=\(b.marking) tableFull=\(b.full) taken=\(taken) room=\(room ?? first) answer=\(r.answer) "
        + "waits=\(r.waits) of=\(at.classes.withLock { $0 }.map { classNames[$0] ?? "\($0)" }) roundsBefore=\(before) rounds=\(r.rounds) goesOn=\(r.wentOn) end=\(r.end)"
    print(r.line)
    return r
}

@Suite(.serialized)
struct StartOverBoundTests {
    /// Three blocks.
    static let slots = Oop(smallInteger: 10_000)

    /// Case 1: one old object and no entry left in the pending table. With an
    /// entry left it is the control.
    @Test(arguments: [0, 65536], [false, true])
    func anOldObjectWithThePendingTableFull(_ nursery: Int, _ full: Bool) throws {
        let b = BoundConfig(nursery: nursery, young: nursery > 0 ? .offload : .stw, full: full)
        let r = try boundRound("one old object", try BoundRig(boundImage, "D", b), b, room: 3, first: 2, "array:", [Self.slots])
        #expect(r.answer == "10000 slots" && r.end.hasPrefix("whole"), "\(r.line)")
        #expect(r.rounds == 1, "\(r.line)")
    }

    /// Case 1 with nobody else: a background worker that finds no room waits
    /// for the collector, and parks in the collector's own stops. Each Array
    /// is garbage when the next is made.
    @Test(arguments: [false, true])
    func anOldObjectBesideTheCollectorAlone(_ full: Bool) throws {
        let b = BoundConfig(nursery: 65536, young: .offload, marking: true, full: full)
        let r = try boundRound("one old object, alone", try BoundRig(boundImage, "D", b), b, room: nil, first: 4, "arrays:times:", [Self.slots, Oop(smallInteger: 20)])
        #expect(r.answer == "10000 slots" && r.end.hasPrefix("whole"), "\(r.line)")
        #expect(r.rounds >= 1, "the order was not made: no allocation parked: \(r.line)")
        #expect(r.rounds == 1, "\(r.line)")
    }

    /// A Process that neither ends nor starts over, a loop in Smalltalk, fails
    /// its test and leaves nothing running. (Not a primitive in its rounds: a
    /// terminate does not reach one, SAFE-20. The heap's room given back ends
    /// that, which `letGo` does first.)
    @Test func aLoopThatDoesNotEndIsTerminated() throws {
        let b = BoundConfig(nursery: 65536, young: .offload)
        let rig = try BoundRig(boundImage, "D", b)
        do {
            _ = try boundRound("a loop", rig, b, room: 3, first: 64, "forever", quiet: 0.5)
            Issue.record("a loop ended")
        } catch let e as NeitherEndedNorWentOn { #expect(e.ended) }
    }

    /// The broken variant: the object is given up. The table has room.
    @Test func withNothingOfferedAnOldObjectGoesOn() throws {
        let b = BoundConfig(nursery: 65536, young: .offload)
        let rig = try BoundRig(boundImage, "D", b) { $0.startOverSwitches.oldNotOffered = true }
        let r = try boundRound("one old object, not offered", rig, b, room: 3, first: 2, most: goesOnBroken, "array:", [Self.slots])
        #expect(r.answer == "10000 slots" && r.wentOn && r.end.hasPrefix("whole"), "\(r.line)")
    }

    /// Case 2: a structure's call that makes 3841 objects, three blocks of
    /// them. Without a nursery all are old; with one of 64 KiB they are more
    /// than its eden. The broken variant starts over for each.
    @Test(arguments: [(0, YoungMode.stw), (65536, .stw), (65536, .offload)], [false, true])
    func aStructuresCallThatMakesManyObjects(_ m: (Int, YoungMode), _ broken: Bool) throws {
        let b = BoundConfig(nursery: m.0, young: m.1, pendingCapacity: 1024)
        let rig = try wideRig(b) { $0.startOverSwitches.eachStartsOver = broken }
        let r = try boundRound("a structure's call, \(wideAhead + 1) objects, broken=\(broken)", rig, b, room: m.0 > 0 ? 64 : 1, first: m.0 > 0 ? 64 : 1,
                               most: broken ? goesOnBroken : goesOn, "call")
        #expect(r.answer == "0 4611686018427387904" && r.end.hasPrefix("whole"), "\(r.line)")
        #expect(broken ? r.wentOn : r.rounds == 1, "\(r.line)")
    }

    private func wideRig(_ b: BoundConfig, _ configure: (inout VMConfig) -> Void) throws -> BoundRig {
        let rig = try BoundRig(wideImage, "WideProbe", b, configure)
        let w = try rig.run("warm")
        #expect(rig.text(w) == "0", "\(rig.text(w))")
        rig.vm.release(w)
        return rig
    }

    /// The round that takes the Array of what was made ahead looks at each
    /// object in it: in the stops of the first round the first number is taken
    /// out of the Array (as a `become:` of it would). The number is made again.
    /// Taken with no look, the field that needs it is nil.
    @Test(arguments: [false, true])
    func whatWasMadeAheadIsLookedAtAgain(_ broken: Bool) throws {
        let b = BoundConfig(pendingCapacity: 1024)
        let rig = try wideRig(b) { $0.startOverSwitches.aheadNotChecked = broken }
        let state = unsafe rig.vm.state, nilObject = rig.image.nilObject
        // The background worker's own slot for the Array (`foreignHoldRoot`).
        let slot = unsafe state.worker(1).pointee.foreignSpanBase + foreignSpanSlots
        try #require(slot >= foreignSpanSlots, "the worker has no slot of its own")
        nonisolated(unsafe) var out = 0
        let r = try boundRound("a structure's call, one object taken out, broken=\(broken)", rig, b, room: 1, first: 1, "call") { om in
            let hold = Oop(raw: unsafe state.pointee.pendingSlots[slot])
            guard hold != .none, om.load(hold, 0) != nilObject else { return }
            om.store(hold, 0, nilObject)
            out += 1
        }
        #expect(out >= 1, "the order was not made: \(out) \(r.line)")
        #expect(r.answer == (broken ? "0 nil" : "0 4611686018427387904") && r.rounds == 1 && r.end.hasPrefix("whole"), "taken out \(out) times, \(r.line)")
    }

    /// Case 3: a text and then its Array, an event's (154) and a request's
    /// (160). In a VM with no nursery both are old. The broken variant starts
    /// over for each.
    @Test(arguments: ["event", "request"], [(0, false, false), (0, true, false), (65536, false, false), (65536, true, false), (0, false, true)])
    func aTextAndItsArray(_ which: String, _ c: (nursery: Int, full: Bool, broken: Bool)) throws {
        let b = BoundConfig(nursery: c.nursery, young: c.nursery > 0 ? .offload : .stw, full: c.full)
        let bridge = ShellBridge(ShellCallbacks()), text = String(repeating: "x", count: 80_000)
        let rig = try BoundRig(boundImage, "D", b, bridge: bridge) { $0.startOverSwitches.eachStartsOver = c.broken }
        if which == "event" {
            bridge.post(ShellEvent(kind: .click, target: 7, value: .string(text), timeNs: 0))
        } else {
            bridge.openProtocol()
            bridge.postRequest(connection: 7, json: Array(text.utf8))
        }
        let r = try boundRound("\(which) of 80000 bytes, broken=\(c.broken)", rig, b, room: 3, first: 2, most: c.broken ? goesOnBroken : goesOn, which)
        withExtendedLifetime(bridge) {}
        #expect(r.answer == (which == "event" ? "4 slots" : "2 slots") && r.end.hasPrefix("whole"), "\(r.line)")
        #expect(c.broken ? r.wentOn : r.rounds == 1, "\(r.line)")
    }

    /// 160 asks for the registration before it makes the text and the Array, and
    /// again after: another Semaphore registered in the Array's own wait, which
    /// goes on, gets the request, and the one that asked gets nil.
    @Test func aRequestWhoseSemaphoreIsReplacedInTheArraysWait() throws {
        let b = BoundConfig()
        let bridge = ShellBridge(ShellCallbacks())
        let rig = try BoundRig(boundImage, "D", b, bridge: bridge)
        let mine = rig.vm.newString("mine"), other = rig.image.nilObject
        let h = unsafe rig.vm.host { _ in unsafe registerPending(rig.vm.state, mine) }
        bridge.openProtocol()
        _ = bridge.registerProtocol(mine, handle: -1)
        bridge.postRequest(connection: 7, json: Array(String(repeating: "x", count: 80_000).utf8))
        nonisolated(unsafe) var stops = 0
        // The stops: before the call, in the text's wait, in the Array's.
        let r = try boundRound("a request, its Semaphore replaced", rig, b, room: 3, first: 2, "request:", [mine]) { _ in
            stops += 1
            if stops == 3 { _ = bridge.registerProtocol(other, handle: -1) }
        }
        _ = h
        #expect(stops == 3 && r.waits == 2, "the order was not made: stops=\(stops) \(r.line)")
        #expect(r.answer == "nil" && bridge.queuedRequests == 1, "queued=\(bridge.queuedRequests) \(r.line)")
    }

    /// 129 makes a bucket and then the Symbol, both old: the bucket stays in
    /// the table, so one round more for each. The Symbol fills a block of its own.
    @Test(arguments: [false, true])
    func aSymbolAndItsBucket(_ full: Bool) throws {
        let b = BoundConfig(full: full)
        let rig = try BoundRig(boundImage, "D", b)
        // A text whose bucket is not made yet.
        let texts = (0...).lazy.map { "\($0)" + String(repeating: "s", count: 32_750) }
        let s = String(texts.first { t in
            let j = Int(truncatingIfNeeded: utf8Hash(Array(t.utf8))) & (SymbolTable.buckets - 1)
            return rig.vm.inspect { $0.load(rig.image.symbolTable, j) == rig.image.nilObject }
        }!.prefix(32_750)), a = rig.vm.newString(s)
        let h = unsafe rig.vm.host { _ in unsafe registerPending(rig.vm.state, a) }
        defer { _ = h }
        let r = try boundRound("a Symbol and its bucket", rig, b, room: 1, first: 1, "interned:", [a])
        #expect(r.answer == "32750 bytes" && r.end.hasPrefix("whole"), "\(r.line)")
        #expect(r.rounds == 2, "\(r.line)")
    }

    // MARK: - the offered word is a root

    /// An old object that only the offered word of a worker names: an
    /// instance walk does not answer it, a full collection leaves it, and a
    /// forwarding stop makes the word name the other one. Each reader left
    /// out misses it.
    @Test(arguments: ["", "walk", "stop", "forward"])
    func theOfferedWordIsReadAndRewritten(_ broken: String) throws {
        let b = BoundConfig(nursery: 65536, young: .offload)
        let rig = try BoundRig(boundImage, "D", b) {
            $0.startOverSwitches.walkSeesOffered = broken == "walk"
            $0.startOverSwitches.stopIgnoresOffered = broken == "stop"
            $0.startOverSwitches.forwardLeavesOffered = broken == "forward"
        }
        let vm = rig.vm, om = rig.image.om, v = rig.image.classIndex(named: "V")!
        let o: Oop = unsafe vm.host { w in
            let m = unsafe Machine(state: UnsafeMutableRawPointer(w).assumingMemoryBound(to: InterpreterState.self))
            let o = m.allocateOld(v, count: 1, bytes: false, keeping: .none)
            // The main worker's word: nothing runs on it here.
            _ = unsafe stopWorld(vm.state, w, retry: true, keeping: [o]) { _ in unsafe vm.state.worker(0).pointee.startOver.offered = o.raw }
            return o
        }
        let p = try rig.run("count:", [om.classOop(v)]), counted = rig.text(p)
        vm.release(p)
        var used = false, names = Oop.none
        unsafe vm.host { w in
            _ = unsafe stopWorld(vm.state, w, retry: true) { stop in
                unsafe fullCollection(vm.state, stop)
                used = om.isUsedReference(o)
                // Only the word is asked here: nothing is freed.
                unsafe forwardPendingRoots(vm.state, from: [o], to: [rig.image.nilObject])
                names = Oop(raw: unsafe vm.state.worker(0).pointee.startOver.offered)
                unsafe vm.state.worker(0).pointee.startOver.offered = 0
            }
        }
        let forwarded = names == rig.image.nilObject, end = rig.finish()
        let line = "start-over-bound offered word broken=\(broken) counted=\(counted) used=\(used) forwarded=\(forwarded) end=\(end)"
        print(line)
        #expect(counted == (broken == "walk" ? "1" : "0") && used == (broken != "stop") && forwarded == (broken != "forward"), "\(line)")
        #expect(end.hasPrefix("whole"), "\(line)")
    }

    /// A worker that leaves the VM offers nothing: the stop verifier says so.
    @Test(arguments: [false, true])
    func anOfferLeftAtTheEndIsReported(_ left: Bool) throws {
        let rig = try BoundRig(boundImage, "D", BoundConfig()), vm = rig.vm
        let before = vm.counters[.stopVerifierFailures]
        unsafe vm.host { w in unsafe w.pointee.startOver.offered = left ? rig.image.nilObject.raw : 0 }
        let reported = vm.counters[.stopVerifierFailures] - before
        unsafe vm.host { w in unsafe w.pointee.startOver.offered = 0 }
        print("start-over-bound offer left=\(left) reported=\(reported)")
        #expect(reported == (left ? 1 : 0))
        _ = rig.finish()
    }

    /// The worker collects its own nursery with a young object that only its
    /// offered word names: its round acknowledgement hands it over.
    @Test(arguments: [false, true])
    func aRoundReadsTheOfferedWord(_ broken: Bool) throws {
        let b = BoundConfig(nursery: 65536, young: .offload)
        let at = OfferAcrossARound()
        let rig = try BoundRig(boundImage, "D", b) {
            $0.startOverSwitches.roundIgnoresOffered = broken
            unsafe $0.young.testSwitches.hookContext = Unmanaged.passUnretained(at).toOpaque()
            unsafe $0.young.testSwitches.hook = { ctx, k, point in
                if k == 1 && point == 2 { unsafe Unmanaged<OfferAcrossARound>.fromOpaque(ctx!).takeUnretainedValue().afterSweep() }
            }
        }
        at.begin(rig.vm)
        let p = try rig.run("arrays:times:", [Oop(smallInteger: 500), Oop(smallInteger: 200)])
        at.end(rig.vm)
        rig.vm.release(p)
        let seen = at.seen.load(ordering: .acquiring), end = rig.finish()
        at.vm.withLock { $0 = nil }
        let line = "start-over-bound offered across a round broken=\(broken) offered=\(at.object.load(ordering: .relaxed) != 0) kept=\(seen == 1) end=\(end)"
        print(line)
        #expect(seen != 0, "the order was not made: \(line)")
        #expect(seen == (broken ? 2 : 1) && end.hasPrefix("whole"), "\(line)")
    }
}

/// At the first wait of an allocation on the background worker, whose eden is
/// full for it: a small young object that only the worker's offered word names.
/// After the sweep of the collection the worker then makes itself: whether the
/// object is there still. The word is cleared there, or the next allocation
/// would withdraw a freed offer.
private final class OfferAcrossARound: @unchecked Sendable {
    /// Set before the VM starts anything, cleared by nobody.
    let vm = Mutex<VM?>(nil)
    private let hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
    let object = Atomic<UInt64>(0)
    /// 1: kept; 2: lost.
    let seen = Atomic<Int>(0)
    private let mark = Oop(smallInteger: 4711)

    func begin(_ v: VM) {
        vm.withLock { $0 = v }
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.pointee.at = { ctx, k, v in
            let me = unsafe Unmanaged<OfferAcrossARound>.fromOpaque(ctx!).takeUnretainedValue()
            if k == allocationWaitHookKind && v >> 32 == 1 { me.atWait() }
        }
        v.setNativeWrapperHook(hook)
    }

    func end(_ v: VM) {
        v.setNativeWrapperHook(nil)
        hook.deallocate()
    }

    private func atWait() {
        guard object.load(ordering: .relaxed) == 0, let v = vm.withLock({ $0 }) else { return }
        let w = unsafe v.state.worker(1)
        guard let a = unsafe w.pointee.interp.young else { return }
        let new = unsafe tryAllocateYoung(a, v.image.om, classIndex: WellKnown.array, slots: 1, fill: mark)
        if new == .none { return }
        unsafe w.pointee.startOver.offered = new.raw
        object.store(new.raw, ordering: .relaxed)
    }

    /// The collection of nursery 1, on worker 1's own thread.
    func afterSweep() {
        guard object.load(ordering: .relaxed) != 0, seen.load(ordering: .relaxed) == 0, let v = vm.withLock({ $0 }) else { return }
        let r = Oop(raw: object.load(ordering: .relaxed)), om = v.image.om
        let kept = om.isUsedReference(r) && om.classIndex(of: r) == WellKnown.array && om.count(of: r) == 1 && om.load(r, 0) == mark
        unsafe v.state.worker(1).pointee.startOver.offered = 0
        seen.store(kept ? 1 : 2, ordering: .releasing)
    }
}
