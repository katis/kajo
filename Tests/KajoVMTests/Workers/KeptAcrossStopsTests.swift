import Foundation
import Synchronization
import Testing
@testable import KajoVM

// What a worker keeps while it waits for another worker's stop
// (docs/modules/kept-across-stops.md, Workers/KeptWord.swift).
// `doesNotUnderstand` makes the Array of the arguments, then the Message,
// `keeping:` the Array. Each test acts at the hook that send already has
// before the two allocations, on the worker's own thread, its registers
// saved. No stress flag makes the order, and the allocation has no seam.
//
// The sizes matter: an object of n slots is 8 + 8n bytes in eden, so the
// Array of two arguments is 24 bytes, of three 32, the Message 24. The
// tests fill the eden with garbage until exactly the Array fits.

/// `run` answers the Message.
private let keptSrc = """
method Message arguments temps=0
  push_ivar 1
  return_top
end
method UndefinedObject doesNotUnderstand: temps=0
  push_temp 0
  return_top
end
method UndefinedObject run temps=0
  push_nil
  push_int 41
  push_int 42
  send zork:with: 2
  return_top
end
method UndefinedObject run3 temps=0
  push_nil
  push_int 41
  push_int 42
  push_int 43
  send zork:with:with: 3
  return_top
end
; After the send: global 2 := 1, then spin until global 1 is 1.
method UndefinedObject runThenSpin temps=0
  push_nil
  push_int 41
  push_int 42
  send zork:with: 2
  pop
  push_nil
  push_int 2
  push_int 1
  send globalAt:put: 2
  pop
again:
  push_nil
  push_int 1
  send globalAt: 1
  push_int 1
  eq
  jump_if_false again
  push_int 7
  return_top
end
"""

private let keptBound = underThreadSanitizer ? 600.0 : 120.0

/// Runs `body` once, on the worker that reaches the hook first.
private final class AtTheSend: @unchecked Sendable {
    private let fired = Atomic<Bool>(false)
    private let body: @Sendable () -> Void
    private let hook: UnsafeMutablePointer<NativeWrapperHook>
    private let vm: VM

    init(_ vm: VM, _ body: @escaping @Sendable () -> Void) {
        self.vm = vm
        self.body = body
        hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.pointee.at = { ctx, k, _ in
            let me = unsafe Unmanaged<AtTheSend>.fromOpaque(ctx!).takeUnretainedValue()
            if k == dnuHandlerHookKind, !me.fired.exchange(true, ordering: .relaxed) { me.body() }
        }
        vm.setNativeWrapperHook(hook)
    }

    func remove() {
        vm.setNativeWrapperHook(nil)
        hook.deallocate()
    }
}

/// On worker `k`'s own thread: garbage until `room` bytes of its eden are
/// left (less, for a room no garbage leaves). Answers the room.
private func fillEden(_ vm: VM, worker k: Int, room: UInt64, largest: UInt64 = 4096) -> UInt64 {
    let w = unsafe vm.state.worker(k)
    let m = unsafe vm.machine(w)
    let a = unsafe w.pointee.interp.young!
    while true {
        let left = unsafe a.pointee.end - a.pointee.top
        if left <= room { return left }
        let over = left - room
        if over < 16 { return left }
        // A byte object is 16 bytes at least; never leave 8 over.
        let body = over <= largest ? over : (over - largest < 16 ? largest - 16 : largest)
        if m.allocateBytes(WellKnown.string, count: Int(body) - 8) == .none { return left }
    }
}

/// On worker `k`'s own thread: the entry its next young object takes.
private func nextEntry(_ vm: VM, worker k: Int) -> Oop {
    let a = unsafe vm.state.worker(k).pointee.interp.young!
    return Oop(raw: unsafe UInt64(a.pointee.stash.base![a.pointee.stash.next]) << 4)
}

private func stopRequested(_ vm: VM) -> Bool { unsafe vm.state.pointee.flag.pointee.load(ordering: .acquiring) & 1 != 0 }

/// A host stop, from this thread.
private func hostStop(_ vm: VM, _ work: (ObjectMemory, WorkerPointer, StopContext) -> Void) {
    unsafe vm.host { w in
        _ = unsafe stopWorld(vm.state, w, retry: true) { stop in unsafe work(vm.image.om, w, stop) }
    }
}

private func isArray(_ om: ObjectMemory, _ o: Oop, _ n: UInt64) -> Bool {
    om.isUsedReference(o) && om.classIndex(of: o) == WellKnown.array && om.count(of: o) == n
}

/// The arguments of the Message `p` answered, or what stands there instead.
private func argumentsRead(_ rt: Runtime, _ p: Oop) -> String {
    let message = rt.vm.result(of: p)
    return rt.vm.inspect { om in
        guard message.isObject, om.classIndex(of: message) == WellKnown.message else { return "no Message: \(message)" }
        let args = om.load(message, MessageLayout.arguments)
        guard om.isUsedReference(args) else { return "\(args), a free entry" }
        guard om.classIndex(of: args) == WellKnown.array else { return args == message ? "the Message itself" : "another object" }
        return "\((0..<Int(om.count(of: args))).map { om.load(args, $0) }.map { $0.isSmallInteger ? Int($0.smallIntegerValue) : -1 })"
    }
}

// MARK: - the made order

enum KeptStop: String, CaseIterable, Sendable { case none, scavenge, full }

struct KeptResult {
    var name = "", ordered = false, made = false, freed = false, landed = false
    var room: UInt64 = 0, via = "none", kept = "none", arguments = ""
    var failures: UInt64 = 0
    var line: String {
        "kept-across-stops \(name): ordered=\(ordered) room=\(room) array=24 message=24 via=\(via) kept=\(kept) made=\(made) "
            + "freed=\(freed) landed=\(landed) arguments=\(arguments)"
    }
}

/// Worker 1 is let go at the send once the host's stop is requested: the
/// Array takes the last room of its eden, the Message finds none, and the
/// worker parks inside that allocation for the host's stop.
func keptRound(_ mode: YoungMode, _ stops: KeptStop, _ configure: (inout KeptTestSwitches) -> Void = { _ in }) throws -> KeptResult {
    let rt = try Runtime(keptSrc, background: 1, configure: { c in
        c.sliceNs = 0
        c.young.mode = mode
        configure(&c.keptSwitches)
    }, native: false)
    let vm = rt.vm
    var r = KeptResult()
    r.name = "\(mode.name) \(stops)"
    let inside = KeptFlag(), asked = KeptFlag(), entry = KeptCell(), room = KeptCell()
    let at = AtTheSend(vm) {
        room.value = fillEden(vm, worker: 1, room: 24)
        entry.value = nextEntry(vm, worker: 1).raw
        inside.set()
        if stops != .none, eventually(keptBound, { stopRequested(vm) }) { asked.set() }
    }
    let p = rt.spawn("run")
    try #require(eventually(keptBound, margin: "kept.inside") { inside.isSet })
    let array = Oop(raw: entry.value)
    r.room = room.value
    if stops != .none {
        hostStop(vm) { om, w, stop in
            r.via = "\(stop.slowestVia)"
            let k = unsafe vm.state.worker(1).pointee.kept
            r.kept = k == 0 ? "0" : k == array.raw ? "the Array" : "another"
            r.made = isArray(om, array, 2)
            if stops == .full { unsafe fullCollection(vm.state, stop) } else { unsafe youngPause(vm.state, w, stop, full: false) }
            r.freed = r.made && !om.isUsedReference(array)
            if r.freed { r.landed = unsafe makeNext(om, vm.state.worker(1).pointee.interp.young!, array) }
        }
        r.ordered = eventually(keptBound) { asked.isSet }
        // Said here too: a build that asserts may end before the last line.
        print("before the worker goes on: \(r.line)")
        fflush(stdout)
    } else {
        r.ordered = true
    }
    rt.waitAllTerminated(keptBound, margin: "kept.end")
    at.remove()
    r.arguments = argumentsRead(rt, p)
    r.failures = vm.counters[.stopVerifierFailures]
    print(r.line)
    rt.stop()
    return r
}

/// World stopped: the free entry `o` becomes the next one the nursery hands
/// out, so that the Message takes the entry the Array lost and the fault is
/// read in the answer (a debug build's store asserts on a free entry and
/// ends the process). A full collection gave the stash's entries back to the
/// pool, which hands them out in runs.
private func makeNext(_ om: ObjectMemory, _ a: UnsafeMutablePointer<NurseryAlloc>, _ o: Oop) -> Bool {
    let stash = unsafe a.pointer(to: \NurseryAlloc.stash)!
    for _ in 0..<4096 {
        let next = unsafe stash.pointee.next, count = unsafe stash.pointee.count
        for i in next..<count where unsafe UInt64(stash.pointee.base![i]) << 4 == o.raw {
            unsafe stash.pointee.base![i] = stash.pointee.base![next]
            unsafe stash.pointee.base![next] = UInt32(o.raw >> 4)
            return true
        }
        if !om.refillStash(stash, atLeast: count - next + 1) { return false }
    }
    return false
}

// MARK: - other waits

/// What a round's stop or collection saw of a kept object.
struct NamedResult {
    var name = "", ordered = false, made = false, named = false, whole = false
    var detail = ""
    var line: String { "kept-across-stops \(name): ordered=\(ordered) made=\(made) named=\(named) whole=\(whole) \(detail)" }
}

/// An old object kept through an initial mark. Objects past 24 bytes are
/// allocated old, so the Array of three arguments (32) is, and the Message
/// (24) is young and finds the eden full. The host's stop is an initial
/// mark: it frees nothing, and its snapshot holds the Array's entry. `named`:
/// the initial mark marked it. When it did not, the test marks it there, or
/// the sweep would free it under the Message.
private func keptThroughAnInitialMark(_ configure: (inout KeptTestSwitches) -> Void = { _ in }) throws -> NamedResult {
    let rt = try Runtime(keptSrc, background: 1, configure: { c in
        c.sliceNs = 0
        c.nursery.bytes = 64 << 10
        c.nursery.largeObjectBytes = 24
        configure(&c.keptSwitches)
    }, native: false)
    let vm = rt.vm
    var r = NamedResult()
    r.name = "old object, initial mark"
    let inside = KeptFlag(), asked = KeptFlag()
    let at = AtTheSend(vm) {
        _ = fillEden(vm, worker: 1, room: 8, largest: 24)
        inside.set()
        if eventually(keptBound, { stopRequested(vm) }) { asked.set() }
    }
    let p = rt.spawn("run3")
    try #require(eventually(keptBound, margin: "kept.old.inside") { inside.isSet })
    let mk = try #require(unsafe vm.state.pointee.marking), y = try #require(unsafe vm.state.pointee.young)
    var phase = "", array = Oop.none, old = false
    hostStop(vm) { om, _, stop in
        array = Oop(raw: unsafe vm.state.worker(1).pointee.kept)
        r.made = array.raw != 0 && isArray(om, array, 3)
        old = r.made && om.headerWord(array.raw) & Header.youngBit == 0
        unsafe initialMarkPause(vm.state, y, mk, stop, trigger: .forced)
        phase = "\(unsafe mk.phaseNow)"
        r.named = r.made && om.isMarked(array)
        if r.made && !r.named { unsafe greyIfCandidate(mk, om, mk.pointee.marker, array.raw) }
    }
    r.ordered = eventually(keptBound) { asked.isSet } && old && phase == "marking"
    rt.waitAllTerminated(keptBound, margin: "kept.old.end")
    at.remove()
    // The sweep of that cycle is over and applied: what it did not mark is free.
    let idle = eventually(keptBound, margin: "kept.old.idle") { vm.markingPhase == .idle }
    let read = argumentsRead(rt, p)
    r.whole = idle && read == "[41, 42, 43]"
    r.detail = "old=\(old) phase=\(phase) idle=\(idle) arguments=\(read) array=32 message=24"
    print(r.line)
    rt.stop()
    return r
}

/// The collector thread's side of the second wait: before the collection of
/// nursery 0 opens its first round it waits until the main worker waits for
/// it before a stop of its own; after H1 it reads what was handed over.
private final class SecondWait: @unchecked Sendable {
    let vm: VM
    let rescue: Bool
    let array = Atomic<UInt64>(0)
    let waited = KeptFlag(), named = KeptFlag(), swept = KeptFlag(), kept = KeptFlag()
    /// The collector thread's.
    var handle = -1
    /// The entries taken out of circulation (the main worker's hook, then
    /// the test once the Process has ended).
    let entries = UnsafeMutablePointer<EntryStash>.allocate(capacity: 1)
    init(_ vm: VM, rescue: Bool) {
        self.vm = vm
        self.rescue = rescue
        unsafe entries.initialize(to: EntryStash())
    }

    func at(_ k: Int, _ point: Int) {
        guard k == 0, array.load(ordering: .acquiring) != 0, !swept.isSet else { return }
        let s = unsafe vm.state
        let a = Oop(raw: array.load(ordering: .relaxed))
        switch point {
        case 0:
            if eventually(keptBound, {
                unsafe s.pointee.safepointLock.lock()
                defer { unsafe s.pointee.safepointLock.unlock() }
                return unsafe s.pointee.safepoint.pointee.stwWanted > 0
            }) { waited.set() }
            // The broken variant would go on to a stop with a freed root.
            if rescue { handle = unsafe registerPending(s, a) }
        case 1:
            unsafe s.pointee.safepointLock.lock()
            let h = unsafe s.pointee.young!.handshake(0)
            for i in unsafe 0..<h.pointee.roots.count where unsafe h.pointee.roots[i] == a.raw { named.set() }
            unsafe s.pointee.safepointLock.unlock()
        case 2:
            if isArray(vm.image.om, a, 2) { kept.set() }
            swept.set()
        default: break
        }
    }
}

/// The main worker's allocation flips its eden with the Array in the old
/// half and returns from `collectOwnNursery`; the table has no entry left, so
/// it stops the world itself and waits for that collection first
/// (`waitForCollectionsLocked`), acknowledging its rounds. `named`: its H1
/// acknowledgement handed the Array over.
private func keptThroughTheSecondWait(_ configure: (inout KeptTestSwitches) -> Void = { _ in }) throws -> NamedResult {
    var switches = KeptTestSwitches()
    configure(&switches)
    let rescue = switches.allocationSetsNoKept
    // The collector's hook needs the VM, which needs the hook's context.
    let link = KeptLink()
    let rt = try Runtime(keptSrc, background: 1, entries: 1 << 16, configure: { c in
        c.sliceNs = 0
        c.young.mode = .offload
        c.keptSwitches = switches
        unsafe c.young.testSwitches.hookContext = Unmanaged.passUnretained(link).toOpaque()
        unsafe c.young.testSwitches.hook = { ctx, k, point in
            unsafe Unmanaged<KeptLink>.fromOpaque(ctx!).takeUnretainedValue().wait.withLock { $0 }?.at(k, point)
        }
    }, native: false)
    let vm = rt.vm
    let s = SecondWait(vm, rescue: rescue)
    link.wait.withLock { $0 = s }
    let at = AtTheSend(vm) {
        let om = vm.image.om
        let w = unsafe vm.state.worker(0)
        _ = fillEden(vm, worker: 0, room: 24)
        // Every free entry but eight of this half's goes into a stash of the
        // test's own, so the flip finds an empty stash and an empty pool.
        let mine = unsafe s.entries
        unsafe om.registerStash(mine)
        while unsafe om.refillStash(mine, atLeast: mine.pointee.count + 1) {}
        func take(_ from: UnsafeMutablePointer<EntryStash>, keep: Int) {
            while unsafe from.pointee.count - from.pointee.next > keep {
                unsafe from.pointee.count -= 1
                unsafe mine.pointee.append(from.pointee.base![from.pointee.count])
            }
        }
        unsafe take(w.pointee.interp.young!.pointer(to: \NurseryAlloc.stash)!, keep: 8)
        unsafe take(vm.state.pointee.nursery!.survivors(0).pointer(to: \NurserySurvivors.stash2)!, keep: 0)
        s.array.store(nextEntry(vm, worker: 0).raw, ordering: .releasing)
    }
    let p = rt.spawn("run", main: true)
    let ended = eventually(keptBound, margin: "kept.second.end") {
        _ = vm.runMain(budgetNs: 5_000_000)
        return vm.liveProcessCount == 0
    }
    at.remove()
    link.wait.withLock { $0 = nil }
    if s.handle >= 0 { unsafe vm.host { _ in unsafe unregisterPending(vm.state, s.handle) } }
    var r = NamedResult()
    r.name = "the main worker's own stop"
    r.ordered = ended && s.waited.isSet && s.swept.isSet
    r.made = s.array.load(ordering: .relaxed) != 0
    r.named = s.named.isSet
    let read = argumentsRead(rt, p)
    r.whole = read == "[41, 42]"
    r.detail = "keptByTheCollection=\(s.kept.isSet) rescued=\(rescue) arguments=\(read) array=24 message=24"
    print(r.line)
    hostStop(vm) { om, _, _ in
        unsafe om.trimStash(s.entries, keep: 0)
        unsafe om.unregisterStash(s.entries)
        unsafe s.entries.pointee.free()
    }
    s.entries.deallocate()
    rt.stop()
    return r
}

private final class KeptLink: Sendable { let wait = Mutex<SecondWait?>(nil) }

private final class KeptCell: Sendable {
    private let w = Atomic<UInt64>(0)
    var value: UInt64 {
        get { w.load(ordering: .acquiring) }
        set { w.store(newValue, ordering: .releasing) }
    }
}

private final class KeptFlag: Sendable {
    private let f = Atomic<Bool>(false)
    func set() { f.store(true, ordering: .releasing) }
    var isSet: Bool { f.load(ordering: .acquiring) }
}

enum OwnStop: String, CaseIterable, Sendable {
    /// `stopWorld(retry: true, keeping:)`, the object in the kept word.
    case retry
    /// The same with the object in the list alone.
    case retryListOnly
    /// `allocateOld`, in a VM with no nursery whose every allocation
    /// collects.
    case oldAllocation
}

/// Worker 1, at the send, makes an Array only it names and goes into a stop
/// of its own, for which it parks first: the host's stop is requested
/// already. `named`: the host's stop had the Array as a root. When it did
/// not, the test makes it a pending root, or the worker's own stop would take
/// a freed one. `whole`: the Array is whole after the worker's own stop.
private func keptThroughAnOwnStop(_ own: OwnStop, _ configure: (inout KeptTestSwitches) -> Void = { _ in }) throws -> NamedResult {
    let old = own == .oldAllocation
    let rt = try Runtime(keptSrc, background: 1, stress: old ? [.collectAtEveryAllocation] : [], configure: { c in
        c.sliceNs = 0
        if old { c.nursery.bytes = 0 }
        configure(&c.keptSwitches)
    }, native: false)
    let vm = rt.vm
    let inside = KeptFlag(), asked = KeptFlag(), after = KeptFlag(), ran = KeptFlag()
    let array = KeptCell()
    let at = AtTheSend(vm) {
        let w = unsafe vm.state.worker(1)
        let m = unsafe vm.machine(w)
        let om = vm.image.om
        inside.set()
        guard eventually(keptBound, { stopRequested(vm) }) else { return }
        asked.set()
        // The fast path of each: no park.
        let a = old ? om.tryAllocateAny(unsafe w.pointee.interp.context, classIndex: WellKnown.array, count: 2, isBytes: false, fill: m.nilObject)
            : m.allocate(WellKnown.array, slots: 2)
        guard a != .none else { return }
        om.store(a, 0, Oop(smallInteger: 41))
        om.store(a, 1, Oop(smallInteger: 42))
        array.value = a.raw
        func whole() -> Bool {
            isArray(om, a, 2) && om.load(a, 0) == Oop(smallInteger: 41) && om.load(a, 1) == Oop(smallInteger: 42)
        }
        if old {
            if m.allocate(WellKnown.message, slots: MessageLayout.size, keeping: a) != .none { ran.set() }
        } else {
            let before = own == .retry ? unsafe beginKeeping(w, a) : 0
            unsafe stopWorld(vm.state, w, retry: true, keeping: [a]) { stop in
                unsafe fullCollection(vm.state, stop)
                ran.set()
            }
            if own == .retry { unsafe endKeeping(vm.state, w, a, before) }
        }
        if whole() { after.set() }
    }
    var r = NamedResult()
    r.name = "own stop, \(own)"
    let p = rt.spawn("run")
    try #require(eventually(keptBound, margin: "kept.own.inside") { inside.isSet })
    var handle = -1
    hostStop(vm) { om, _, stop in
        let a = Oop(raw: array.value)
        r.detail = "via=\(stop.slowestVia)"
        r.made = a.raw != 0 && isArray(om, a, 2)
        r.named = stop.roots().contains(a)
        if r.made && !r.named { handle = unsafe registerPending(vm.state, a) }
        unsafe fullCollection(vm.state, stop)
    }
    rt.waitAllTerminated(keptBound, margin: "kept.own.end")
    at.remove()
    if handle >= 0 { unsafe vm.host { _ in unsafe unregisterPending(vm.state, handle) } }
    r.ordered = asked.isSet && ran.isSet && r.detail == "via=stopper"
    r.whole = after.isSet
    r.detail += " rescued=\(handle >= 0) then=\(argumentsRead(rt, p))"
    print(r.line)
    rt.stop()
    return r
}

/// A forwarding stop while worker 1's word names the method it forwards.
private func forwardUnderAKeptWord(_ configure: (inout KeptTestSwitches) -> Void = { _ in }) throws -> (forwarded: Bool, word: String) {
    let rt = try Runtime(keptSrc, background: 1, start: false, configure: { c in configure(&c.keptSwitches) }, native: false)
    let vm = rt.vm
    let old = rt.method("run")
    let new = try #require(vm.replaceMethods([old]).first)
    // No thread runs worker 1: this one stands for it.
    unsafe vm.state.worker(1).pointee.kept = old.raw
    let ok = vm.forwardMethods([old], to: [new])
    let k = unsafe vm.state.worker(1).pointee.kept
    unsafe vm.state.worker(1).pointee.kept = 0
    let word = k == new.raw ? "the new method" : k == old.raw ? "the freed entry" : "\(k)"
    print("kept-across-stops forward: forwarded=\(ok) \(vm.lastForwardRefusal ?? "") word=\(word)")
    rt.stop()
    return (ok, word)
}

/// The verifier's count at a poll's park, and after the worker left the VM,
/// for a worker whose slow allocation is over.
private func wordLeft(_ configure: (inout KeptTestSwitches) -> Void = { _ in }) throws -> (park: UInt64, leave: UInt64) {
    let rt = try Runtime(keptSrc, background: 1, verify: .stops, configure: { c in
        c.sliceNs = 0
        configure(&c.keptSwitches)
    }, native: false)
    let vm = rt.vm
    vm.setGlobalNow(1, Oop(smallInteger: 0))
    vm.setGlobalNow(2, Oop(smallInteger: 0))
    let at = AtTheSend(vm) { _ = fillEden(vm, worker: 1, room: 24) }
    let p = rt.spawn("runThenSpin")
    try #require(eventually(keptBound, margin: "kept.left.spins") { vm.globalNow(2) == Oop(smallInteger: 1) })
    let before = vm.counters[.stopVerifierFailures]
    // The worker spins, so it parks for this stop at a poll.
    hostStop(vm) { _, _, _ in }
    let park = vm.counters[.stopVerifierFailures] - before
    vm.setGlobalNow(1, Oop(smallInteger: 1))
    rt.waitAllTerminated(keptBound, margin: "kept.left.end")
    #expect(rt.result(p) == 7)
    at.remove()
    let atEnd = before + park
    // The worker leaves the VM when it goes idle; the shutdown joins it.
    vm.shutdown()
    let leave = vm.counters[.stopVerifierFailures] - atEnd
    print("kept-across-stops word left: before=\(before) park=\(park) leave=\(leave)")
    rt.stop(shutdown: false)
    return (park, leave)
}

@Suite(.serialized)
struct KeptAcrossStopsTests {
    static let modes: [YoungMode] = [.offload, .stw], stops: [KeptStop] = [.full, .scavenge]

    @Test(arguments: modes, stops)
    func theArgumentsLiveThroughAnotherWorkersStop(_ mode: YoungMode, _ stop: KeptStop) throws {
        let r = try keptRound(mode, stop)
        #expect(r.ordered && r.made && r.room == 24, "the order was not made: \(r.line)")
        #expect(r.kept == "the Array" && !r.freed && r.arguments == "[41, 42]", "\(r.line)")
    }

    @Test(arguments: modes, stops)
    func withTheWordNotReadTheArgumentsAreFreed(_ mode: YoungMode, _ stop: KeptStop) throws {
        let r = try keptRound(mode, stop) { $0.stopIgnoresKept = true }
        #expect(r.ordered && r.made && r.room == 24, "the order was not made: \(r.line)")
        #expect(r.freed && r.landed && r.arguments == "the Message itself", "the broken variant kept them: \(r.line)")
    }

    /// In the stop-the-world mode only the slow allocation sets the word.
    @Test func withTheWordNotSetTheArgumentsAreFreed() throws {
        let r = try keptRound(.stw, .scavenge) { $0.allocationSetsNoKept = true }
        #expect(r.ordered && r.made && r.room == 24, "the order was not made: \(r.line)")
        #expect(r.kept == "0" && r.freed && r.arguments == "the Message itself", "\(r.line)")
    }

    /// The control: the same eden with no stop.
    @Test(arguments: modes)
    func withNoStopTheArgumentsAreWhole(_ mode: YoungMode) throws {
        let r = try keptRound(mode, .none)
        #expect(r.ordered && r.room == 24 && r.arguments == "[41, 42]", "\(r.line)")
    }

    @Test func anOldObjectLivesThroughAnInitialMark() throws {
        let r = try keptThroughAnInitialMark()
        #expect(r.ordered && r.made && r.named && r.whole, "\(r.line)")
    }

    @Test func withTheWordNotReadAnInitialMarkDoesNotMarkAnOldObject() throws {
        let r = try keptThroughAnInitialMark { $0.stopIgnoresKept = true }
        #expect(r.ordered && r.made && r.whole, "the order was not made: \(r.line)")
        #expect(!r.named, "the broken variant marked it: \(r.line)")
    }

    @Test func theMainWorkerNamesItInTheRoundsBeforeItsOwnStop() throws {
        let r = try keptThroughTheSecondWait()
        #expect(r.ordered && r.made && r.named && r.whole, "\(r.line)")
    }

    @Test func withTheWordNotSetTheMainWorkersRoundsDoNotNameIt() throws {
        let r = try keptThroughTheSecondWait { $0.allocationSetsNoKept = true }
        #expect(r.ordered && r.made && r.whole, "the order was not made: \(r.line)")
        #expect(!r.named, "the broken variant named it: \(r.line)")
    }

    @Test(arguments: [OwnStop.retry, .oldAllocation])
    func anObjectIsKeptThroughAStopBeforeTheWorkersOwn(_ own: OwnStop) throws {
        let r = try keptThroughAnOwnStop(own)
        #expect(r.ordered && r.made && r.named && r.whole, "\(r.line)")
    }

    /// `stopWorld`'s list alone is no root of the stop it parks for, and
    /// `allocateOld` that does not set the word has nothing else.
    @Test func aStopsListAloneIsNoRootOfAnothersStop() throws {
        let list = try keptThroughAnOwnStop(.retryListOnly)
        #expect(list.ordered && list.made && !list.named, "\(list.line)")
        let old = try keptThroughAnOwnStop(.oldAllocation) { $0.allocationSetsNoKept = true }
        #expect(old.ordered && old.made && !old.named, "\(old.line)")
    }

    @Test func aForwardRewritesAKeptWord() throws {
        let r = try forwardUnderAKeptWord()
        #expect(r.forwarded && r.word == "the new method", "\(r)")
        let broken = try forwardUnderAKeptWord { $0.forwardLeavesKept = true }
        #expect(broken.forwarded && broken.word == "the freed entry", "\(broken)")
    }

    @Test func theVerifierReportsAWordLeftSet() throws {
        let r = try wordLeft()
        #expect(r.park == 0 && r.leave == 0, "\(r)")
        let broken = try wordLeft { $0.keptLeftSet = true }
        #expect(broken.park == 1 && broken.leave >= 1, "\(broken)")
    }
}
