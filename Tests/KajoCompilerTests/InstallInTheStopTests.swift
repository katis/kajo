import Foundation
import Synchronization
import Testing
@testable import KajoCompiler
@testable import KajoVM

// A primitive that checks its arguments and then stops the world may first
// wait for another worker's stop (docs/modules/install-in-the-stop.md). Each
// test holds worker 1's Process at the hook such a primitive has right before
// its own stop (`ownStopHookKind`) until another Process has asked for its
// stop: worker 1 then parks inside `stopWorld`, the other's change runs, and
// worker 1's stop comes after it.

private func extend(_ name: String, _ methods: String) -> (file: String, text: [UInt8]) {
    ("\(name)Extras.st", Array("Extension { #name : #\(name) }\n\n\(methods)".utf8))
}

/// `S` is the class that changes, `D` sends the primitives.
private let stopFiles: [(file: String, text: [UInt8])] = miniKernel + [
    extend("Object", """
    Object >> primBecome: other [ <primitive: 8> ^ #refused ]
    Object >> instVarAt: i [ <primitive: 91> ^ nil ]
    Object >> instVarAt: i put: v [ <primitive: 92> ^ nil ]
    Object >> primReadOnly: aBoolean [ <primitive: 93> ^ #refused ]
    """),
    extend("Behavior", """
    Behavior >> primAdd: aSymbol with: aMethod [ <primitive: 97> ^ #refused ]
    Behavior >> primRemove: aSymbol [ <primitive: 98> ^ #refused ]
    """),
    extend("Metaclass", "Metaclass >> extra [ ^ self yourself ]"),
    tonel("S", ivars: ["a", "b"], """
    S >> getA [ ^ a ]
    S >> getB [ ^ b ]
    S >> v1 [ ^ b ]
    S >> v2 [ ^ b ]
    S >> v3 [ ^ b ]
    S >> v4 [ ^ b ]
    S class >> made [ ^ self yourself ]
    S class >> prim [ <primitive: 5> ^ nil ]
    """),
    tonel("Code", "Object", ivars: ["selector", "bytecodes", "literals", "argc", "temps", "maxStack", "primitive", "flags", "copied"], """
    Code >> primMakeMethodIn: aBehavior [ <primitive: 143> ^ #refused ]
    """),
    tonel("D", "Object", """
    D class >> instancesOf: aBehavior limit: n [ <primitive: 167> ^ #refused ]
    D class >> countOf: aBehavior [ <primitive: 168> ^ #refused ]
    D class >> onlyInstanceOf: aBehavior [
        | a |
        a := self instancesOf: aBehavior limit: 10.
        a class == Array ifFalse: [^ a].
        a size = 1 ifFalse: [^ a size].
        ^ a at: 1
    ]
    D class >> define: spec [ <primitive: 145> ^ #failed ]
    D class >> freeThenDefine [
        | n |
        n := self free.
        self define: {#Newer. Object. #(). #(). #(). #fixed. nil. 0. 0}.
        ^ n
    ]
    D class >> makeIn: aBehavior [
        | c |
        c := Code basicNew.
        c instVarAt: 1 put: #yourself.
        c instVarAt: 2 put: #[\(Opcode.pushSelf.rawValue) \(Opcode.returnTop.rawValue)].
        c instVarAt: 3 put: #().
        c instVarAt: 4 put: 0.
        c instVarAt: 5 put: 0.
        c instVarAt: 6 put: 1.
        c instVarAt: 7 put: 0.
        c instVarAt: 8 put: 0.
        c instVarAt: 9 put: 0.
        ^ c primMakeMethodIn: aBehavior
    ]
    D class >> add: aSymbol with: aMethod in: aBehavior [ ^ aBehavior primAdd: aSymbol with: aMethod ]
    D class >> remove: aSymbol in: aBehavior [ ^ aBehavior primRemove: aSymbol ]
    D class >> removeVersionsIn: aBehavior [
        aBehavior primRemove: #v1.
        aBehavior primRemove: #v2.
        aBehavior primRemove: #v3.
        aBehavior primRemove: #v4.
        ^ 1
    ]
    D class >> redefine: spec [ <primitive: 146> ^ #failed ]
    D class >> remove: aClass as: aSymbol [ <primitive: 147> ^ #failed ]
    D class >> free [ <primitive: 163> ^ #failed ]
    D class >> dropB: aClass [
        "S loses b and every method."
        ^ self redefine: {{{aClass. 1. #(1)}}. {{aClass. {}}}. {}. #gone. {{aClass. #(#a). #()}}}
    ]
    D class >> removeS: aClass [ ^ self remove: aClass as: #AnObsoleteS ]
    D class >> become: a with: b [ ^ a primBecome: b ]
    D class >> instanceOf: aClass with: a [ | o | o := aClass basicNew. o instVarAt: 1 put: a. ^ o ]
    D class >> readOnly: a [ ^ a primReadOnly: true ]
    """),
]

private let stopBound = 120.0

/// Runs `body` once, on the worker whose primitive `n` is about to stop.
/// `at146`: a redefinition is about to; it waits there for `let146` when
/// `holds146`.
private final class AtOwnStop: @unchecked Sendable {
    private let fired = Atomic<Bool>(false), left = Atomic<Bool>(false)
    private let n: UInt64
    private let body: @Sendable (Int) -> Void
    private let hook: UnsafeMutablePointer<NativeWrapperHook>
    private let vm: VM
    private let redefines = Atomic<Bool>(false), lets = Atomic<Bool>(false), holds146: Bool
    func let146() { lets.store(true, ordering: .releasing) }
    var at146: Bool { redefines.load(ordering: .acquiring) }
    var inside: Bool { fired.load(ordering: .acquiring) }
    var done: Bool { left.load(ordering: .acquiring) }

    init(_ vm: VM, primitive n: Int, holds146: Bool = false, _ body: @escaping @Sendable (_ worker: Int) -> Void) {
        self.vm = vm
        self.n = UInt64(n)
        self.body = body
        self.holds146 = holds146
        hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.pointee.at = { ctx, k, v in
            let me = unsafe Unmanaged<AtOwnStop>.fromOpaque(ctx!).takeUnretainedValue()
            if k == ownStopHookKind && v & 0xFFFF == 146 {
                me.redefines.store(true, ordering: .releasing)
                if me.holds146 { _ = until("let146") { me.lets.load(ordering: .acquiring) } }
            }
            guard k == ownStopHookKind, v & 0xFFFF == me.n, !me.fired.exchange(true, ordering: .acquiringAndReleasing) else { return }
            me.body(Int(v >> 16))
            me.left.store(true, ordering: .releasing)
        }
        vm.setNativeWrapperHook(hook)
    }

    func remove() {
        vm.setNativeWrapperHook(nil)
        hook.deallocate()
    }
}

private func until(_ what: String, _ cond: () -> Bool) -> Bool {
    let t0 = DispatchTime.now().uptimeNanoseconds
    defer { printMargin("installInTheStop." + what, .deadline, value: Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9, bound: stopBound) }
    while Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9 < stopBound {
        if cond() { return true }
        usleep(200)
    }
    return cond()
}

/// Another worker has asked for its stop (this worker has not).
private func stopRequested(_ vm: VM) -> Bool {
    unsafe vm.state.pointee.safepointLock.lock()
    defer { unsafe vm.state.pointee.safepointLock.unlock() }
    return unsafe vm.state.pointee.safepoint.pointee.requested
}

/// An image of `stopFiles` and a VM of two background workers over it, with
/// no marking and, but where a test asks for one, no nursery: no stop but the
/// primitives' own.
private final class StopRig: @unchecked Sendable {
    let image: Image
    let vm: VM
    let s: UInt64
    let meta: UInt64
    private let driver: Oop
    private var pending: [Int] = []

    init(stress: StressFlags = [], nursery: Int = 0, workers: Int = 2, verifyStops: Bool = true,
         _ configure: (inout OwnStopTestSwitches) -> Void = { _ in }) throws {
        var c = ObjectMemoryConfig()
        c.stress = stress
        image = try Image.load(image: try StopRig.built(), config: c)
        var vc = VMConfig()
        vc.backgroundWorkers = workers
        vc.nursery.bytes = nursery
        vc.marking.enabled = false
        vc.relocation.enabled = false
        vc.young.mode = .stw
        vc.verifyStops = verifyStops
        configure(&vc.ownStopSwitches)
        vm = VM(image: image, config: vc)
        driver = image.om.classOop(image.classIndex(named: "D")!)
        vm.start()
        s = image.classIndex(named: "S")!
        meta = image.metaclassIndex(of: s)
    }

    static func built() throws -> [UInt8] {
        var o = KernelBuild.Options()
        o.initialize = false
        o.heapMiB = 64
        return try KernelBuild.build(stopFiles, options: o).image
    }

    func cls(_ i: UInt64) -> Oop { vm.inspect { $0.classOop(i) } }
    func symbol(_ n: String) -> Oop { vm.inspect { _ in image.symbol(n)! } }

    /// The method `sel` in the class's own dictionary, or nil.
    func method(_ behavior: Oop, _ sel: String) -> Oop? {
        let key = symbol(sel)
        return vm.inspect { om in
            let d = om.load(behavior, ClassLayout.methodDict)
            guard d != image.nilObject else { return nil }
            for i in 0..<Int(om.count(of: d) / 2) where om.load(d, 2 * i) == key { return om.load(d, 2 * i + 1) }
            return nil
        }
    }

    func root(_ o: Oop) { unsafe vm.host { _ in pending.append(unsafe registerPending(vm.state, o)) } }
    /// What the first of `root`'s slots names now.
    var rooted: Oop { unsafe vm.host { _ in unsafe Oop(raw: vm.state.pointee.pendingSlots[pending[0]]) } }
    func unroot() {
        unsafe vm.host { _ in for h in pending { unsafe unregisterPending(vm.state, h) } }
        pending = []
    }

    func spawn(_ sel: String, _ args: [Oop] = []) throws -> Oop {
        try #require(vm.spawn(receiver: driver, selector: sel, arguments: args))
    }

    /// What `p` answered, in words.
    func answer(_ p: Oop) -> String {
        if let e = vm.error(of: p) { return "error \(e)" }
        let v = vm.result(of: p)
        let s: String = vm.inspect { om in
            if v == image.nilObject { return "nil" }
            if v == image.trueObject { return "true" }
            if v == image.falseObject { return "false" }
            if v.isSmallInteger { return "\(v.smallIntegerValue)" }
            guard v.isObject else { return "\(v)" }
            if om.isBehavior(v) {
                return om.classIndex(of: v) == WellKnown.metaclass ? "a metaclass" : "class \(image.symbolName(om.load(v, ClassLayout.name)) ?? "?")"
            }
            if om.isBytes(v) { return String(decoding: om.bytes(of: v), as: UTF8.self) }
            return "an object of class \(om.classIndex(of: v))"
        }
        vm.release(p)
        return s
    }

    /// One Process alone.
    func run(_ sel: String, _ args: [Oop] = []) throws -> String {
        let p = try spawn(sel, args)
        try #require(until("alone") { vm.liveProcessCount == 0 })
        return answer(p)
    }

    /// `first` is held before its own stop until `second` has asked for its
    /// (its `stops`th: worker 1 parks for those before at the hook).
    func beside(primitive n: Int, _ first: (String, [Oop]), _ second: (String, [Oop]), stops times: Int = 1) throws -> (first: String, second: String, ordered: Bool) {
        let vm = self.vm
        let at = AtOwnStop(vm, primitive: n) { k in
            for i in 1...times where until("requested", { stopRequested(vm) }) && i < times { vm.parkIfStopRequested(worker: k) }
        }
        let a = try spawn(first.0, first.1)
        // From here to the end no host stop: worker 1 would park for it.
        try #require(until("inside") { at.inside })
        let stops = vm.stops.count
        let b = try spawn(second.0, second.1)
        try #require(until("end") { vm.liveProcessCount == 0 })
        // The other's stop is the first since, and worker 1 parked for it in
        // `stopWorld`; then comes worker 1's own.
        let since = vm.stops.dropFirst(stops)
        let i = since.firstIndex { $0.slowestVia == .stopper }
        let ordered = at.done && i != nil && since.last!.requester != since[i!].requester
        at.remove()
        return (answer(a), answer(b), ordered)
    }

    func finish() throws -> String {
        vm.shutdown()
        image.om.retireAllContexts()
        let reports = image.om.verifyHeap() + image.om.verifyFreeLists()
        let stopFailures = vm.counters[.stopVerifierFailures]
        vm.destroy()
        defer { image.destroy() }
        guard reports.isEmpty && stopFailures == 0 else { return "\(reports.prefix(2)) \(stopFailures)" }
        do {
            let again = try Image.load(image: try image.saveImage())
            again.destroy()
            return "loads"
        } catch { return "\(error)" }
    }
}

/// Old space filled with garbage from worker `k`'s own thread: Arrays of ten
/// slots, at most `most`. Answers how many. With no bound the next object of
/// that size cannot be had.
private func fillHeap(_ rig: StopRig, worker k: Int, most: Int) -> Int {
    let om = rig.image.om, w = unsafe rig.vm.state.worker(k)
    var made = 0
    while made < most, om.tryAllocateAny(unsafe w.pointee.interp.context, classIndex: WellKnown.array, count: 10, isBytes: false,
                                         fill: rig.image.nilObject) != .none { made += 1 }
    return made
}

private final class Count: Sendable {
    let n = Atomic<Int>(0)
}

/// What a round answered: the two Processes, whether worker 1 parked in its
/// `stopWorld` for the other's stop, what the heap shows, and whether the
/// image saved afterwards loads.
private struct StopRound {
    var name = "", first = "", second = "", ordered = false, heap = "", image = ""
    var line: String { "install-in-the-stop \(name): first=\(first) second=\(second) ordered=\(ordered) \(heap) image=\(image)" }
}

private func round(_ name: String, _ rig: StopRig, _ r: (first: String, second: String, ordered: Bool), heap: String) throws -> StopRound {
    let s = StopRound(name: name, first: r.first, second: r.second, ordered: r.ordered, heap: heap, image: try rig.finish())
    print(s.line)
    return s
}

private typealias Configure = (inout OwnStopTestSwitches) -> Void

/// 97 waits while another worker drops the slot its method reads, and every
/// method of the class (`removedFirst`: the method is in no dictionary).
private func reshapeRound(removedFirst: Bool, _ configure: Configure = { _ in }) throws -> StopRound {
    let rig = try StopRig(configure)
    let s = rig.cls(rig.s), m = try #require(rig.method(s, "getB")), sel = rig.symbol("getB")
    rig.root(m)
    if removedFirst { #expect(try rig.run("remove:in:", [sel, s]) == "class S") }
    let r = try rig.beside(primitive: 97, ("add:with:in:", [sel, m, s]), ("dropB:", [s]))
    rig.unroot()
    let slots = rig.vm.inspect { $0.classFormat(rig.s).namedSlots }
    return try round("reshape removedFirst=\(removedFirst)", rig, r, heap: "slots=\(slots) installed=\(rig.method(s, "getB") == m)")
}

/// 97 on the class side of a removed class waits while the class is freed.
private func freedRound(_ configure: Configure = { _ in }) throws -> StopRound {
    let rig = try StopRig(configure)
    let meta = rig.cls(rig.meta), sel = rig.symbol("made"), m = try #require(rig.method(meta, "made"))
    rig.root(m)
    rig.root(meta)
    #expect(try rig.run("removeS:", [rig.cls(rig.s)]) == "nil")
    let r = try rig.beside(primitive: 97, ("add:with:in:", [sel, m, meta]), ("free", []))
    let registered = rig.vm.inspect { $0.classOop(rig.meta) == meta }
    let installed = rig.method(meta, "made") != nil
    rig.unroot()
    return try round("freed", rig, r, heap: "registered=\(registered) installed=\(installed)")
}

/// 98 on a class's class side waits while the class is removed.
private func removedRound(_ configure: Configure = { _ in }) throws -> StopRound {
    let rig = try StopRig(configure)
    let meta = rig.cls(rig.meta), sel = rig.symbol("made")
    let r = try rig.beside(primitive: 98, ("remove:in:", [sel, meta]), ("removeS:", [rig.cls(rig.s)]))
    let dictionary = rig.vm.inspect { $0.load(meta, ClassLayout.methodDict) != rig.image.nilObject }
    return try round("removed", rig, r, heap: "dictionary=\(dictionary)")
}

/// Two removals of one extension of a sealed class.
private func sealedRound(_ configure: Configure = { _ in }) throws -> StopRound {
    let rig = try StopRig(configure)
    let c = rig.cls(WellKnown.metaclass), sel = rig.symbol("extra")
    let r = try rig.beside(primitive: 98, ("remove:in:", [sel, c]), ("remove:in:", [sel, c]))
    return try round("sealed", rig, r, heap: "there=\(rig.method(c, "extra") != nil)")
}

/// 143 for the class side of a removed class waits while the class is freed.
private func madeRound(_ configure: Configure = { _ in }) throws -> StopRound {
    let rig = try StopRig(configure)
    let meta = rig.cls(rig.meta)
    #expect(try rig.run("removeS:", [rig.cls(rig.s)]) == "nil")
    let r = try rig.beside(primitive: 143, ("makeIn:", [meta]), ("free", []))
    return try round("made", rig, r, heap: "")
}

/// 167 or 168 waits while the class it was asked for is freed and another
/// takes its index.
private func instancesRound(_ n: Int, _ configure: Configure = { _ in }) throws -> StopRound {
    let rig = try StopRig(configure)
    let meta = rig.cls(rig.meta)
    #expect(try rig.run("removeS:", [rig.cls(rig.s)]) == "nil")
    let r = try rig.beside(primitive: n, (n == 167 ? "onlyInstanceOf:" : "countOf:", [meta]), ("freeThenDefine", []), stops: 2)
    return try round("instances \(n)", rig, r, heap: "")
}

/// 8 waits while another worker makes the receiver read-only (no stop).
private func becomeRound(_ configure: Configure = { _ in }) throws -> StopRound {
    let rig = try StopRig(configure)
    let s = rig.cls(rig.s), vm = rig.vm
    let made = try (1...2).map { k in
        let p = try rig.spawn("instanceOf:with:", [s, Oop(smallInteger: Int64(k))])
        try #require(until("alone") { vm.liveProcessCount == 0 })
        let o = vm.result(of: p)
        rig.root(o)
        vm.release(p)
        return o
    }
    let readOnly = Count(), seen = Count()
    let at = AtOwnStop(vm, primitive: 8) { _ in
        if until("readOnly", { readOnly.n.load(ordering: .acquiring) == 1 }) && rig.image.om.isReadOnly(made[0]) { seen.n.store(1, ordering: .relaxed) }
    }
    let a = try rig.spawn("become:with:", made)
    try #require(until("inside") { at.inside })
    let b = try rig.spawn("readOnly:", [made[0]])
    try #require(until("ended") { vm.liveProcessCount == 1 })
    readOnly.n.store(1, ordering: .releasing)
    try #require(until("end") { vm.liveProcessCount == 0 })
    let ordered = at.done && seen.n.load(ordering: .relaxed) == 1
    at.remove()
    let r = (first: rig.answer(a), second: rig.answer(b), ordered: ordered)
    let values = vm.inspect { om in made.map { om.load($0, 0).smallIntegerValue } }
    rig.unroot()
    return try round("become", rig, r, heap: "values=\(values)")
}

/// Six methods of S are forwarded to stubs in a full heap, the two its
/// dictionary still has and four earlier versions that nothing names:
/// the redefinition collects once, at the first stub or, with room left for
/// `room` Arrays (a stub takes about three), at a later one.
///
/// One background worker. The removals leave the worker that ran them a block
/// it goes on filling; with two workers the redefinition ran on it or on the
/// other as it fell out, and the room measured in one VM was not the room of
/// the next: six stubs could fit with no collection (the second review).
private func versionsRound(room: Int, _ configure: Configure = { _ in }) throws -> StopRound {
    /// `most` Arrays, then `message`. Answers it, and the Arrays there was
    /// room for.
    func once(most: Int, _ message: String, _ name: String) throws -> (StopRound, filled: Int) {
        let rig = try StopRig(workers: 1, configure)
        let s = rig.cls(rig.s), om = rig.image.om
        let removedBy = Count(), redefinedBy = Count()
        let removal = AtOwnStop(rig.vm, primitive: 98) { k in removedBy.n.store(k, ordering: .relaxed) }
        #expect(try rig.run("removeVersionsIn:", [s]) == "1")
        removal.remove()
        let versions = rig.vm.inspect { om in om.allInstances(of: WellKnown.method).filter { om.load($0, MethodLayout.methodClass) == s }.count }
        let filled = Count(), collections = om.counters.collections, forwarded = om.counters.forwardedObjects
        let at = AtOwnStop(rig.vm, primitive: 146) { k in
            redefinedBy.n.store(k, ordering: .relaxed)
            filled.n.store(fillHeap(rig, worker: k, most: most), ordering: .relaxed)
        }
        let answer = try rig.run(message, [s])
        at.remove()
        let c = om.counters.collections - collections, n = om.counters.forwardedObjects - forwarded
        let f = filled.n.load(ordering: .relaxed), by = (removedBy.n.load(ordering: .relaxed), redefinedBy.n.load(ordering: .relaxed))
        return (try round(name, rig, (answer, "none", versions == 6 && c == 1),
                          heap: "removedBy=\(by.0) redefinedBy=\(by.1) versions=\(versions) filled=\(f) collections=\(c) forwarded=\(n)"), f)
    }
    // The same image fills the same way, on the same worker: a first
    // redefinition, refused for its specification, says how far.
    let most = room == 0 ? Int.max : try once(most: .max, "redefine:", "versions, the room").filled - room
    return try once(most: most, "dropB:", "versions room=\(room)").0
}

/// How a method of S reads against the class as it is: "fits", or why not.
private func fit(_ rig: StopRig, _ m: Oop) -> String {
    rig.vm.inspect { verifyHeapMethod($0, m, classIndex: rig.s, nilObject: rig.image.nilObject) ?? "fits" }
}

/// An earlier version that only a pending root names, and a redefinition that
/// drops the slot it reads.
private func rootedRound(_ configure: Configure = { _ in }) throws -> (answer: String, line: String, moved: Bool, fit: String) {
    let rig = try StopRig(configure)
    let s = rig.cls(rig.s), m = try #require(rig.method(s, "getB"))
    rig.root(m)
    #expect(try rig.run("remove:in:", [rig.symbol("getB"), s]) == "class S")
    let answer = try rig.run("dropB:", [s])
    let now = rig.rooted
    let how = fit(rig, now)
    rig.unroot()
    let line = "install-in-the-stop rooted: answer=\(answer) moved=\(now != m) version=\(how) image=\(try rig.finish())"
    print(line)
    return (answer, line, now != m, how)
}

/// Worker 1 makes a Process that will run `getB`, and parks inside the
/// Process's allocation for a redefinition that drops the method and its
/// slot. The Process never runs: its stack's first word says what it would.
private func forkedRound(_ configure: Configure = { _ in }) throws -> (r: StopRound, moved: Bool, fit: String) {
    let rig = try StopRig(stress: .collectAtEveryAllocation, configure)
    let vm = rig.vm
    let s = rig.cls(rig.s), m = try #require(rig.method(s, "getB"))
    let p = try rig.spawn("instanceOf:with:", [s, Oop(smallInteger: 1)])
    try #require(until("alone") { vm.liveProcessCount == 0 })
    let o = vm.result(of: p)
    rig.root(o)
    vm.release(p)
    let link = ForkedLink()
    @Sendable func slots() -> Int { rig.image.om.classFormat(rig.s).namedSlots }
    let at = AtOwnStop(vm, primitive: 8, holds146: true) { k in
        let w = unsafe vm.state.worker(k)
        // The other worker's allocations stop too (the stress flag): parked
        // for here, until it is about to stop for the redefinition and waits.
        guard until("redefines", {
            if link.at.withLock({ $0?.at146 ?? false }) { return true }
            vm.parkIfStopRequested(worker: k)
            return false
        }) else { return }
        link.at.withLock { $0?.let146() }
        guard until("requested", { stopRequested(vm) }) else { return }
        let before = slots()
        let q = unsafe createProcess(vm.state, w, receiver: o, method: m, args: [], priority: Priority.normal, main: true, exit: .none)
        guard q != .none else { return }
        // Read before anything can stop again; then the Process goes.
        let i = Int(rig.image.om.load(q, ProcessLayout.record).smallIntegerValue)
        let now = Oop(raw: unsafe records(vm.state, i).pointee.base![0])
        let how = verifyHeapMethod(rig.image.om, now, classIndex: rig.s, nilObject: rig.image.nilObject) ?? "fits"
        link.saw.withLock { $0 = (before, slots(), now != m, how) }
        unsafe terminateProcess(vm.state, w, q)
    }
    link.at.withLock { $0 = at }
    let a = try rig.spawn("become:with:", [o, o])
    try #require(until("inside") { at.inside })
    let b = try rig.spawn("dropB:", [s])
    try #require(until("end") { vm.liveProcessCount == 0 })
    at.remove()
    link.at.withLock { $0 = nil }
    rig.unroot()
    let saw = link.saw.withLock { $0 }
    // The class changed inside the Process's allocation.
    let r = try round("forked", rig, (rig.answer(a), rig.answer(b), at.done && saw.before == 2 && saw.after == 1),
                      heap: "slots=\(saw.before) to \(saw.after) moved=\(saw.moved) starts=\(saw.fit)")
    return (r, saw.moved, saw.fit)
}

private final class ForkedLink: Sendable {
    let at = Mutex<AtOwnStop?>(nil)
    let saw = Mutex<(before: Int, after: Int, moved: Bool, fit: String)>((0, 0, false, "no Process"))
}

/// A word of an idle worker that a redefinition must not forward: `kept`,
/// whose allocation goes on with a copy, or the result register, which no
/// forward rewrites. Nothing in the product puts a method in either.
///
/// Without the stop verifiers: the planted `kept` is this test's own breach
/// of the rule they hold (a worker's words are 0 at `leaveVM`), and the
/// other worker is not always idle yet when it is planted. The spawn of
/// `run` wakes both workers; the one that finds no Process goes idle again
/// through `leaveVM`, and beside a load it was still on that way: the
/// verifier trapped in 18 of 600 runs (decision 169). What is asserted
/// here is the own stop's check, which reads the words itself.
private func copiedRound(kept: Bool, _ configure: Configure = { _ in }) throws -> (answer: String, slots: Int) {
    let rig = try StopRig(verifyStops: false, configure)
    let vm = rig.vm, s = rig.cls(rig.s), m = try #require(rig.method(s, "getB"))
    let at = AtOwnStop(vm, primitive: 146) { k in
        let other = unsafe vm.state.worker(k == 1 ? 2 : 1)
        if kept { unsafe other.pointee.kept = m.raw } else { unsafe other.pointee.interp.regs.result = m }
    }
    let answer = try rig.run("dropB:", [s])
    at.remove()
    for k in 1...2 {
        unsafe vm.state.worker(k).pointee.kept = 0
        unsafe vm.state.worker(k).pointee.interp.regs.result = .none
    }
    let slots = vm.inspect { $0.classFormat(rig.s).namedSlots }
    print("install-in-the-stop copied kept=\(kept): answer=\(answer) slots=\(slots) image=\(try rig.finish())")
    return (answer, slots)
}

private func broken(_ s: inout OwnStopTestSwitches) { s.checksBeforeStop = true }

@Suite(.serialized)
struct InstallInTheStopTests {
    /// The method lies on the installing Process's stack, so the running-frame
    /// rule refuses the reshape, whenever the install makes its checks.
    @Test(arguments: [true, false])
    func aReshapeWhileAnInstallWaitsIsRefused(_ removedFirst: Bool) throws {
        for r in [try reshapeRound(removedFirst: removedFirst), try reshapeRound(removedFirst: removedFirst, broken)] {
            #expect(r.ordered && r.second.contains("runs S>>getB"), "\(r.line)")
            #expect(r.first == "class S" && r.heap == "slots=2 installed=true" && r.image == "loads", "\(r.line)")
        }
    }

    /// The class was removed before, so 97 refuses it whenever it looks.
    @Test func anInstallAfterItsClassIsFreedFails() throws {
        let r = try freedRound()
        #expect(r.ordered && r.second == "1", "the order was not made: \(r.line)")
        #expect(r.first == "refused" && r.heap == "registered=false installed=false" && r.image == "loads", "\(r.line)")
    }

    @Test func aRemovalAfterItsClassIsRemovedFails() throws {
        let r = try removedRound()
        #expect(r.ordered && r.second == "nil", "the order was not made: \(r.line)")
        #expect(r.first == "refused" && r.heap == "dictionary=false" && r.image == "loads", "\(r.line)")
    }

    @Test func theSecondRemovalFromASealedClassFails() throws {
        let r = try sealedRound()
        #expect(r.ordered && r.second == "class Metaclass", "the order was not made: \(r.line)")
        #expect(r.first == "refused" && r.heap == "there=false" && r.image == "loads", "\(r.line)")
    }

    @Test func aMethodIsNotMadeForAClassFreedMeanwhile() throws {
        let r = try madeRound()
        #expect(r.ordered && r.second == "1", "the order was not made: \(r.line)")
        #expect(r.first == "refused" && r.image == "loads", "\(r.line)")
    }

    @Test(arguments: [167, 168])
    func instancesAreThoseOfTheClassAsked(_ n: Int) throws {
        let r = try instancesRound(n)
        #expect(r.ordered && r.second == "1", "the order was not made: \(r.line)")
        #expect(r.first == "refused" && r.image == "loads", "\(r.line)")
    }

    @Test func anObjectMadeReadOnlyMeanwhileIsNotExchanged() throws {
        let r = try becomeRound()
        #expect(r.ordered && r.second == "false", "the order was not made: \(r.line)")
        #expect(r.first == "refused" && r.heap == "values=[1, 2]" && r.image == "loads", "\(r.line)")
    }

    /// The broken variant: each order above that a change can make, with the checks made
    /// before the stop, as they were.
    @Test func withTheChecksBeforeTheStopEachOrderIsMissed() throws {
        let removed = try removedRound(broken)
        #expect(removed.ordered && removed.first == "a metaclass" && removed.heap == "dictionary=true", "\(removed.line)")
        let sealed = try sealedRound(broken)
        #expect(sealed.ordered && sealed.first == "class Metaclass", "\(sealed.line)")
        let made = try madeRound(broken)
        #expect(made.ordered && made.first == "an object of class \(WellKnown.method)", "\(made.line)")
        let instances = try instancesRound(167, broken)
        #expect(instances.ordered && instances.first == "class Newer", "\(instances.line)")
        let count = try instancesRound(168, broken)
        #expect(count.ordered && count.first == "1", "\(count.line)")
        let become = try becomeRound(broken)
        #expect(become.ordered && become.heap == "values=[2, 1]", "\(become.line)")
    }

    @Test(arguments: [0, 8])
    func earlierVersionsLiveUntilTheyAreForwarded(_ room: Int) throws {
        let r = try versionsRound(room: room)
        #expect(r.ordered, "the order was not made: \(r.line)")
        #expect(r.first == "nil" && r.heap.hasSuffix("forwarded=6") && r.image == "loads", "\(r.line)")
    }

    @Test(arguments: [0, 8])
    func withTheVersionsNotHeldACollectionFreesThem(_ room: Int) throws {
        let r = try versionsRound(room: room) { $0.versionsNotHeld = true }
        #expect(r.ordered, "the order was not made: \(r.line)")
        #expect(r.first.contains("was freed while the stubs were made") && r.image == "loads", "\(r.line)")
    }

    /// A removed class takes no method on its class side, so its metaclass has
    /// no dictionary when it is freed, and an image that still holds a
    /// primitive's method of it loads (`primitiveProblem`).
    @Test(arguments: [false, true])
    func aRemovedClassTakesNoMethod(_ broken: Bool) throws {
        let rig = try StopRig { $0.removedClassTakesMethods = broken }
        let meta = rig.cls(rig.meta), s = rig.cls(rig.s)
        let made = try #require(rig.method(meta, "made")), prim = try #require(rig.method(meta, "prim"))
        for o in [made, prim, meta] { rig.root(o) }
        let removed = try rig.run("removeS:", [s])
        let installed = try rig.run("add:with:in:", [rig.symbol("made"), made, meta])
        let taken = try rig.run("remove:in:", [rig.symbol("made"), meta])
        let dictionary = rig.vm.inspect { $0.load(meta, ClassLayout.methodDict) != rig.image.nilObject }
        rig.vm.setGlobal(3, prim)
        let freed = try rig.run("free")
        rig.unroot()
        let end = try rig.finish()
        print("install-in-the-stop removed class broken=\(broken): removed=\(removed) install=\(installed) remove=\(taken) dictionary=\(dictionary) freed=\(freed) image=\(end)")
        #expect(removed == "nil" && freed == "1")
        if broken { #expect(installed == "a metaclass" && dictionary && end.contains("a primitive (5)")) }
        else { #expect(installed == "refused" && taken == "refused" && !dictionary && end == "loads") }
    }

    @Test func aVersionOnlyARootNamesIsForwarded() throws {
        let r = try rootedRound()
        #expect(r.answer == "nil" && r.moved && r.fit == "fits", "\(r.line)")
        let broken = try rootedRound { $0.rootedVersionsSkipped = true }
        #expect(broken.answer == "nil" && !broken.moved && broken.fit.contains("instance variable 1 outside"), "\(broken.line)")
    }

    @Test(arguments: [true, false])
    func aMethodAWorkerHasACopyOfRefusesTheRedefinition(_ kept: Bool) throws {
        let r = try copiedRound(kept: kept)
        #expect(r.answer.contains("a worker holds a method") && r.slots == 2)
        let broken = try copiedRound(kept: kept) { $0.copiesForwarded = true }
        #expect(broken.answer == "nil" && broken.slots == 1)
    }

    @Test func aProcessBeingMadeRunsNoMethodTheClassLost() throws {
        let r = try forkedRound()
        #expect(r.r.ordered && r.r.second == "nil", "the order was not made: \(r.r.line)")
        #expect(r.moved && r.fit == "fits" && r.r.image == "loads", "\(r.r.line)")
        let broken = try forkedRound { $0.rootedVersionsSkipped = true }
        #expect(broken.r.ordered && !broken.moved && broken.fit.contains("instance variable 1 outside"), "\(broken.r.line)")
    }

    /// The walks' stop promotes what is young; a refused walk does not.
    @Test func aRefusedWalkPromotesNothing() throws {
        let rig = try StopRig(nursery: 1 << 20)
        let before = rig.vm.nurseryCounters.promotedObjects
        let refused = try rig.run("countOf:", [Oop(smallInteger: 3)])
        let after = rig.vm.nurseryCounters.promotedObjects
        let counted = try rig.run("countOf:", [rig.cls(rig.meta)])
        let walked = rig.vm.nurseryCounters.promotedObjects
        let end = try rig.finish()
        print("install-in-the-stop refused walk: \(refused) promoted=\(after - before), \(counted) promoted=\(walked - after) image=\(end)")
        #expect(refused == "refused" && after == before)
        #expect(counted == "1" && walked > after && end == "loads")
    }

    /// 97 and 98 in an interpreter alone, with no VM.
    @Test func withNoVMTheChecksAreTheSame() throws {
        let image = try Image.load(image: try StopRig.built())
        let i = Interpreter(image: image), stack = Stack(words: 1 << 14), om = image.om
        defer { stack.destroy(); i.destroy(); image.destroy() }
        let d = om.classOop(image.classIndex(named: "D")!), s = om.classOop(image.classIndex(named: "S")!)
        let sealed = om.classOop(WellKnown.metaclass)
        func send(_ sel: String, _ args: [Oop]) throws -> String {
            let v = try i.run(on: stack, receiver: d, selector: sel, arguments: args).get()
            return v == s || v == sealed ? "the class" : om.isBytes(v) ? String(decoding: om.bytes(of: v), as: UTF8.self) : "\(v)"
        }
        let getB = image.symbol("getB")!, getA = image.symbol("getA")!, extra = image.symbol("extra")!
        let m = image.lookup(image.classIndex(named: "S")!, getB)!, h = om.addRoot(m)
        let answers = [try send("remove:in:", [getB, s]), try send("add:with:in:", [getA, m, s]), try send("add:with:in:", [getB, m, sealed]),
                       try send("add:with:in:", [getB, m, s]), try send("remove:in:", [extra, sealed]), try send("remove:in:", [extra, sealed])]
        om.removeRoot(h)
        print("install-in-the-stop no VM: \(answers)")
        #expect(answers == ["the class", "refused", "installing getB into a sealed class: it reads or writes an instance variable", "the class",
                            "the class", "refused"])
    }
}
