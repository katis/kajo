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
private final class AtOwnStop: @unchecked Sendable {
    private let fired = Atomic<Bool>(false), left = Atomic<Bool>(false)
    private let n: UInt64
    private let body: @Sendable (Int) -> Void
    private let hook: UnsafeMutablePointer<NativeWrapperHook>
    private let vm: VM
    var inside: Bool { fired.load(ordering: .acquiring) }
    var done: Bool { left.load(ordering: .acquiring) }

    init(_ vm: VM, primitive n: Int, _ body: @escaping @Sendable (_ worker: Int) -> Void) {
        self.vm = vm
        self.n = UInt64(n)
        self.body = body
        hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.pointee.at = { ctx, k, v in
            let me = unsafe Unmanaged<AtOwnStop>.fromOpaque(ctx!).takeUnretainedValue()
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
/// no nursery and no marking: no stop but the primitives' own.
private final class StopRig: @unchecked Sendable {
    let image: Image
    let vm: VM
    let s: UInt64
    let meta: UInt64
    private let driver: Oop
    private var pending: [Int] = []

    init(_ configure: (inout OwnStopTestSwitches) -> Void = { _ in }) throws {
        var o = KernelBuild.Options()
        o.initialize = false
        o.heapMiB = 64
        image = try Image.load(image: try KernelBuild.build(stopFiles, options: o).image)
        var vc = VMConfig()
        vc.backgroundWorkers = 2
        vc.nursery.bytes = 0
        vc.marking.enabled = false
        vc.relocation.enabled = false
        vc.young.mode = .stw
        vc.verifyStops = true
        configure(&vc.ownStopSwitches)
        vm = VM(image: image, config: vc)
        driver = image.om.classOop(image.classIndex(named: "D")!)
        vm.start()
        s = image.classIndex(named: "S")!
        meta = image.metaclassIndex(of: s)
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

/// Six earlier versions nothing names are forwarded to stubs in a full heap:
/// the redefinition collects once, at the first stub or, with room left for
/// `room` Arrays (a stub takes about three), at a later one.
private func versionsRound(room: Int, _ configure: Configure = { _ in }) throws -> StopRound {
    /// `most` Arrays, then `message`. Answers it, and the Arrays there was
    /// room for.
    func once(most: Int, _ message: String, _ name: String) throws -> (StopRound, filled: Int) {
        let rig = try StopRig(configure)
        let s = rig.cls(rig.s), om = rig.image.om
        #expect(try rig.run("removeVersionsIn:", [s]) == "1")
        let versions = rig.vm.inspect { om in om.allInstances(of: WellKnown.method).filter { om.load($0, MethodLayout.methodClass) == s }.count }
        let filled = Count(), collections = om.counters.collections, forwarded = om.counters.forwardedObjects
        let at = AtOwnStop(rig.vm, primitive: 146) { k in filled.n.store(fillHeap(rig, worker: k, most: most), ordering: .relaxed) }
        let answer = try rig.run(message, [s])
        at.remove()
        let c = om.counters.collections - collections, n = om.counters.forwardedObjects - forwarded
        let f = filled.n.load(ordering: .relaxed)
        return (try round(name, rig, (answer, "none", versions == 6 && c == 1), heap: "versions=\(versions) filled=\(f) collections=\(c) forwarded=\(n)"), f)
    }
    // The same image fills the same way: a first redefinition, refused for
    // its specification, says how far.
    let most = room == 0 ? Int.max : try once(most: .max, "redefine:", "versions, the room").filled - room
    return try once(most: most, "dropB:", "versions room=\(room)").0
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

    /// The broken variant: each of the orders above with the checks made
    /// before the stop, as they were.
    @Test func withTheChecksBeforeTheStopEachOrderIsMissed() throws {
        let freed = try freedRound(broken)
        #expect(freed.ordered && freed.first == "a metaclass" && freed.heap == "registered=false installed=true", "\(freed.line)")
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
}
