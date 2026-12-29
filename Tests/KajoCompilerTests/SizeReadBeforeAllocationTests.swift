import Foundation
import Synchronization
import Testing
@testable import KajoCompiler
@testable import KajoVM

// A primitive reads a size, a class or a count and then allocates. When the
// allocation finds no room its slow way may wait for another worker's stop
// (docs/modules/size-read-before-allocation.md). Each test holds the Process
// at the hook the slow way has before its first wait
// (`allocationWaitHookKind`) until another Process has asked for its stop: a
// redefinition, a removal or a `become:`. No stress flag but where a test
// says so.
//
// The primitive starts over (Workers/StartOver.swift): each test prints how
// often (`startedOver`) and the most rounds one call took after its first
// (`rounds`). Each rule's broken variant is in a test of its own, on a class
// or an object that grows: a debug build ends at a read past the end.

private func extend(_ name: String, _ methods: String) -> (file: String, text: [UInt8]) {
    ("\(name)Extras.st", Array("Extension { #name : #\(name) }\n\n\(methods)".utf8))
}

/// `S` (fixed) and `V` (variable) change, `D` sends the primitives.
private let sizeFiles: [(file: String, text: [UInt8])] = miniKernel + [
    extend("Object", """
    Object >> primBecome: other [ <primitive: 8> ^ #refused ]
    Object >> instVarAt: i [ <primitive: 91> ^ nil ]
    Object >> instVarAt: i put: v [ <primitive: 92> ^ nil ]
    Object >> primCopy [ <primitive: 96> ^ #refused ]
    Object >> primConcat: other [ <primitive: 123> ^ #refused ]
    Object >> primFrom: a to: b [ <primitive: 127> ^ #refused ]
    Object >> primText [ <primitive: 130> ^ #refused ]
    Object >> primSymbol [ <primitive: 129> ^ #refused ]
    Object >> primRepaired [ <primitive: 131> ^ #refused ]
    Object >> bytes [ <primitive: 133> ^ -1 ]
    Object >> primCompare: other [ <primitive: 120> ^ #refused ]
    Object >> primSame: other [ "The kernel's own fallback for a String." <primitive: 121> ^ false ]
    Object >> primHash [ <primitive: 122> ^ #refused ]
    Object >> primScalars [ <primitive: 126> ^ #refused ]
    Object >> primIndexOf: other from: i [ <primitive: 134> ^ #refused ]
    """),
    extend("Behavior", "Behavior >> basicNew: n [ <primitive: 3> ^ nil ]"),
    tonel("S", ivars: ["a", "b"], "S >> getB [ ^ b ]"),
    tonel("V", ivars: ["a", "b"], type: "variable", "V >> getB [ ^ b ]"),
    tonel("D", "Object", """
    D class >> make: n of: aClass [
        | i o last |
        i := 0.
        [i < n] whileTrue: [
            o := aClass basicNew.
            o instVarAt: 1 put: last.
            last := o.
            i := i + 1].
        ^ last
    ]
    D class >> make: n of: aClass size: k [
        | i o last |
        i := 0.
        [i < n] whileTrue: [
            o := aClass basicNew: k.
            o instVarAt: 1 put: last.
            last := o.
            i := i + 1].
        ^ last
    ]
    D class >> drop: n of: aClass [
        "Makes and drops."
        | i |
        i := 0.
        [i < n] whileTrue: [
            aClass basicNew.
            i := i + 1].
        ^ i
    ]
    D class >> copy: anObject times: n [
        | i o last |
        i := 0.
        [i < n] whileTrue: [
            o := anObject primCopy.
            o instVarAt: 1 put: last.
            last := o.
            i := i + 1].
        ^ last
    ]
    D class >> array: k with: v [
        | a i |
        a := Array new: k.
        i := 1.
        [i <= k] whileTrue: [a at: i put: v. i := i + 1].
        ^ a
    ]
    D class >> copyArray: a times: n [
        "The first copy with another size than its receiver, asked right after the primitive."
        | i o |
        i := 0.
        [i < n] whileTrue: [
            o := a primCopy.
            o size = a size ifFalse: [^ o].
            i := i + 1].
        ^ nil
    ]
    D class >> copyAny: a times: n [
        "The first copy of another class than its receiver, asked right after the primitive."
        | i o |
        i := 0.
        [i < n] whileTrue: [
            o := a primCopy.
            o class == a class ifFalse: [^ o].
            i := i + 1].
        ^ nil
    ]
    D class >> concat: a with: b times: n [
        | i o |
        i := 0.
        [i < n] whileTrue: [
            o := a primConcat: b.
            o bytes = (a bytes + b bytes) ifFalse: [^ o].
            i := i + 1].
        ^ nil
    ]
    D class >> part: a to: k times: n [
        | i o |
        i := 0.
        [i < n] whileTrue: [
            o := a primFrom: 1 to: k.
            a bytes = k ifFalse: [^ o].
            i := i + 1].
        ^ nil
    ]
    D class >> text: a times: n [
        | i o |
        i := 0.
        [i < n] whileTrue: [
            o := a primText.
            o bytes = a bytes ifFalse: [^ o].
            i := i + 1].
        ^ nil
    ]
    D class >> repaired: a times: n [
        | i o |
        i := 0.
        [i < n] whileTrue: [
            o := a primRepaired.
            o bytes = a bytes ifFalse: [^ o].
            i := i + 1].
        ^ nil
    ]
    D class >> interned: a [ ^ a primSymbol ]
    D class >> copyOf: a [ ^ a primCopy ]
    D class >> copyOf: a to: k [ ^ a primFrom: 1 to: k ]
    D class >> textOf: a [ ^ a primText ]
    D class >> repairedOf: a [ ^ a primRepaired ]
    D class >> compare: a with: b until: cell [
        "This and the next four send their primitive until the cell is not 0, and answer what the last send did."
        | v |
        v := a primCompare: b.
        [(cell at: 1) = 0] whileTrue: [v := a primCompare: b].
        ^ v
    ]
    D class >> same: a with: b until: cell [
        | v |
        v := a primSame: b.
        [(cell at: 1) = 0] whileTrue: [v := a primSame: b].
        ^ v
    ]
    D class >> hash: a until: cell [
        | v |
        v := a primHash.
        [(cell at: 1) = 0] whileTrue: [v := a primHash].
        ^ v
    ]
    D class >> scalars: a until: cell [
        | v |
        v := a primScalars.
        [(cell at: 1) = 0] whileTrue: [v := a primScalars].
        ^ v
    ]
    D class >> index: a of: b until: cell [
        | v |
        v := a primIndexOf: b from: 1.
        [(cell at: 1) = 0] whileTrue: [v := a primIndexOf: b from: 1].
        ^ v
    ]
    D class >> torn: a times: n [
        "The copies that are neither two sevens nor forty nines."
        | i o v torn |
        torn := 0.
        i := 0.
        [i < n] whileTrue: [
            o := a primCopy.
            v := o at: 1.
            (o size = 2 and: [v = 7 and: [(o at: 2) = 7]]) ifFalse: [
                (o size = 40 and: [v = 9 and: [(o at: 40) = 9]]) ifFalse: [torn := torn + 1]].
            i := i + 1].
        ^ torn
    ]
    D class >> swap: a with: b times: n [
        "An exchange, then a pause in which the others' edens fill: each stop empties them."
        | i k |
        i := 0.
        [i < n] whileTrue: [
            a primBecome: b.
            k := 0.
            [k < 20000] whileTrue: [k := k + 1].
            i := i + 1].
        ^ i
    ]
    D class >> call: s times: n [
        | i o |
        i := 0.
        [i < n] whileTrue: [
            o := self primCall: s handle: nil with: #().
            o bytes = 5 ifFalse: [^ o].
            i := i + 1].
        ^ nil
    ]
    D class >> primCall: op handle: h with: args [ <primitive: 164> ^ #refused ]
    D class >> join: a with: b [ ^ a primConcat: b ]
    D class >> redefine: spec [ <primitive: 146> ^ #failed ]
    D class >> remove: aClass as: aSymbol [ <primitive: 147> ^ #failed ]
    D class >> dropB: aClass [ ^ self redefine: {{{aClass. 1. #(1)}}. {{aClass. {}}}. {}. #gone. {{aClass. #(#a). #()}}} ]
    D class >> addC: aClass [ ^ self redefine: {{{aClass. 3. #(1 2 0)}}. {{aClass. {}}}. {}. #gone. {{aClass. #(#a #b #c). #()}}} ]
    D class >> addC: aClass after: n [ self drop: n of: aClass. ^ self addC: aClass ]
    D class >> removeS: aClass [ ^ self remove: aClass as: #AnObsoleteS ]
    D class >> become: a with: b [ (a primBecome: b) == a ifTrue: [^ 1]. ^ 0 ]
    """),
]

private let sizeImage: [UInt8] = {
    var o = KernelBuild.Options()
    o.initialize = false
    o.heapMiB = 64
    return try! KernelBuild.build(sizeFiles, options: o).image
}()

// Under the loaded sanitizer a hold read 113 s (2026-12-29).
private let sizeBound = compilerTestsUnderThreadSanitizer ? 600.0 : 120.0

private func until(_ what: String, _ cond: () -> Bool) -> Bool {
    let t0 = DispatchTime.now().uptimeNanoseconds
    defer { printMargin("sizeRead." + what, .deadline, value: Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9, bound: sizeBound) }
    while Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9 < sizeBound {
        if cond() { return true }
        usleep(200)
    }
    return cond()
}

private func stopRequested(_ vm: VM) -> Bool {
    unsafe vm.state.pointee.safepointLock.lock()
    defer { unsafe vm.state.pointee.safepointLock.unlock() }
    return unsafe vm.state.pointee.safepoint.pointee.requested
}

/// Holds worker `k`, at a hook, until another has asked for a stop. It answers
/// what a young collection asks of it meanwhile, as the wait it stands for
/// does (`waitServicing`): no stop is asked for while a collection is open.
private func holdUntilStop(_ what: String, _ vm: VM, _ k: Int) {
    _ = until(what) {
        if stopRequested(vm) { return true }
        answerCollections(vm, k)
        return false
    }
}

/// A round of every worker, and its epoch word gone on: an open young
/// collection ends with neither missing. As a poll does it; worker `k` holds no
/// body pointer at a hook before a wait.
private func answerCollections(_ vm: VM, _ k: Int) {
    let w = unsafe vm.state.worker(k)
    unsafe epochAdvance(vm.state, w)
    unsafe serviceRounds(vm.state, w)
}

/// Runs `body` once, on the first worker whose allocation of a `cls` found
/// no room.
private final class AtAllocationWait: @unchecked Sendable {
    private let fired = Atomic<Bool>(false), changing = Atomic<Bool>(false), cls: UInt64, change: UInt64?
    let worker = Atomic<Int>(-1)
    private let body: @Sendable (Int) -> Void
    private let hook: UnsafeMutablePointer<NativeWrapperHook>
    private let vm: VM
    var inside: Bool { worker.load(ordering: .acquiring) >= 0 }

    /// `change`: the primitive whose own stop is waited for. The stops other
    /// requests make before it (under a stress flag every allocation of the
    /// other Process makes one) are parked for, as the slow way's waits park.
    init(_ vm: VM, _ cls: UInt64, change: UInt64? = nil, _ body: @escaping @Sendable (Int) -> Void) {
        self.vm = vm
        self.cls = cls
        self.change = change
        self.body = body
        hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.pointee.at = { ctx, k, v in
            let me = unsafe Unmanaged<AtAllocationWait>.fromOpaque(ctx!).takeUnretainedValue()
            if k == ownStopHookKind && v & 0xFFFF == me.change { me.changing.store(true, ordering: .releasing) }
            guard k == allocationWaitHookKind, v & 0xFFFF_FFFF == me.cls, !me.fired.exchange(true, ordering: .acquiringAndReleasing) else { return }
            me.worker.store(Int(v >> 32), ordering: .releasing)
            if me.change != nil { me.parkUntilTheChange(Int(v >> 32)) }
            me.body(Int(v >> 32))
        }
        vm.setNativeWrapperHook(hook)
    }

    private func parkUntilTheChange(_ k: Int) {
        _ = until("change") {
            if changing.load(ordering: .acquiring) { return true }
            if stopRequested(vm) {
                unsafe vm.state.pointee.safepointLock.lock()
                unsafe parkLocked(vm.state, vm.state.worker(k), via: .wait)
                unsafe vm.state.pointee.safepointLock.unlock()
            }
            answerCollections(vm, k)
            return false
        }
    }

    func remove() {
        vm.setNativeWrapperHook(nil)
        hook.deallocate()
    }
}

/// The young generation's mode: the product's (a worker collects its own
/// nursery) or the oracle's (a scavenge in a stop).
private let modes: [YoungMode] = [.offload, .stw]

private final class SizeRig: @unchecked Sendable {
    let image: Image
    let vm: VM
    private let driver: Oop
    private var pending: [Int] = []
    private let bridge: ShellBridge?
    /// Why `exchange` could not make its exchange.
    private var refusal: String?

    /// What the verifiers report is counted, not a trap: a broken variant's
    /// run goes on.
    init(_ mode: YoungMode, stress: StressFlags = [], level: VerificationLevel? = nil, bridge: ShellBridge? = nil,
         _ configure: (inout VMConfig) -> Void = { _ in }) throws {
        var vc = VMConfig()
        vc.backgroundWorkers = 2
        vc.nursery.bytes = 65536
        vc.marking.enabled = false
        vc.relocation.enabled = false
        vc.young.mode = mode
        vc.verifyStops = true
        configure(&vc)
        // Without a region of its own for the nurseries, mapped twice, the VM
        // falls back to the stop-the-world mode and says nothing.
        var c = ObjectMemoryConfig()
        c.heapBytes = 256 << 20
        level?.apply(&vc, &c)
        c.stress = stress
        c.onVerifyFailure = .record
        c.reserveBytes = vc.nursery.reserveBytes(workers: vc.workerSlots)
        c.nurseryRegionBytes = vc.nursery.regionBytes(workers: vc.workerSlots)
        image = try Image.load(image: sizeImage, config: c)
        self.bridge = bridge
        vm = VM(image: image, config: vc)
        if let bridge { unsafe vm.state.pointee.hooks.host = Unmanaged.passUnretained(bridge).toOpaque() }
        driver = image.om.classOop(image.classIndex(named: "D")!)
        try #require(vm.hasYoungCollection == (mode == .offload), "the young mode is not the one asked for")
        vm.start()
    }

    func index(_ n: String) -> UInt64 { image.classIndex(named: n)! }
    func cls(_ n: String) -> Oop { vm.inspect { $0.classOop(image.classIndex(named: n)!) } }

    func spawn(_ sel: String, _ args: [Oop]) throws -> Oop {
        try #require(vm.spawn(receiver: driver, selector: sel, arguments: args))
    }

    /// A new object `sel` answers, held by a pending root to the end.
    func made(_ sel: String, _ args: [Oop]) throws -> Oop {
        let p = try spawn(sel, args)
        try #require(until("alone") { vm.liveProcessCount == 0 })
        let o = vm.result(of: p)
        unsafe vm.host { _ in pending.append(unsafe registerPending(vm.state, o)) }
        vm.release(p)
        return o
    }

    func string(_ s: String) -> Oop {
        let o = vm.newString(s)
        unsafe vm.host { _ in pending.append(unsafe registerPending(vm.state, o)) }
        return o
    }

    func text(_ p: Oop) -> String {
        if let e = vm.error(of: p) { return "error \(e)" }
        let v = vm.result(of: p)
        return vm.inspect { om in
            if v == image.nilObject { return "nil" }
            if v == image.trueObject || v == image.falseObject { return "\(v == image.trueObject)" }
            if v.isSmallInteger { return "\(v.smallIntegerValue)" }
            if v.isObject && om.isBytes(v) { return String(decoding: om.bytes(of: v), as: UTF8.self) }
            return v.isObject ? "an object of class \(om.classIndex(of: v))" : "\(v)"
        }
    }

    /// `first` is held in the slow way of an allocation of a `cls` until
    /// `second` has asked for its stop. Answers both Processes, not released,
    /// and how the holder parked in that stop.
    func beside(_ cls: UInt64, _ first: (String, [Oop]), _ second: (String, [Oop]), change: UInt64? = nil) throws -> (first: Oop, second: Oop, order: String) {
        let vm = self.vm
        let at = AtAllocationWait(vm, cls, change: change) { k in holdUntilStop("requested", vm, k) }
        let a = try spawn(first.0, first.1)
        try #require(until("inside") { at.inside })
        let stops = vm.stops.count
        let b = try spawn(second.0, second.1)
        try #require(until("end") { vm.liveProcessCount == 0 })
        let k = at.worker.load(ordering: .relaxed)
        // Both spawns' host stops park the held worker only at its hook's
        // end, so the first stop with the holder as its last parker is the
        // other's.
        let r = vm.stops.dropFirst(stops).first { $0.requester != k && $0.slowest == k }
        at.remove()
        return (a, b, r.map { "parked=\($0.slowestVia)" } ?? "no")
    }

    /// One stop of the world. When a worker is parked in it inside the
    /// primitive whose method answers to `selector`, `a` and `b` are exchanged
    /// there, as `become:` does it, and the cell's first slot is set to 1. An
    /// exchange that throws is kept in `refusal`.
    func exchange(_ a: Oop, _ b: Oop, insideOf selector: Oop, telling cell: Oop) -> Bool {
        var made = false
        unsafe vm.host { w in
            _ = unsafe stopWorld(vm.state, w, retry: true) { _ in
                let om = image.om
                let inside = unsafe (0..<vm.state.pointee.workerCount).contains { k in
                    let method = unsafe vm.state.worker(k).pointee.primitiveMethod
                    return method != 0 && om.load(Oop(raw: method), MethodLayout.selector) == selector
                }
                guard inside else { return }
                do { try om.becomeExchange(a, b) } catch {
                    refusal = "\(error)"
                    return
                }
                om.store(cell, 0, Oop(smallInteger: 1))
                made = true
            }
        }
        return made
    }

    /// Runs `loop`, which sends the primitive `sent` until the cell its last
    /// argument is says no more, and makes the exchange in a parked poll of it.
    /// Answers the Process, not released, the stops it took and the parked
    /// polls. When it cannot, the Process is told to end and waited for and the
    /// rig is finished, so that nothing runs on beside the next test.
    func exchangeInPoll(of sent: String, _ loop: String, _ args: [Oop], _ a: Oop, _ b: Oop) throws -> (process: Oop, stops: Int, parked: UInt64) {
        let cell = try made("array:with:", [Oop(smallInteger: 1), Oop(smallInteger: 0)])
        do {
            let selector = try #require(found(sent)), parks = vm.byteWorkCounters.parks
            let p = try spawn(loop, args + [cell])
            let most = 1000
            let s = stopsUntilExchanged(a, b, insideOf: selector, telling: cell, most: most)
            if let refusal { print("size-read polled \(sent) the exchange was refused: \(refusal)") }
            try #require(refusal == nil, "the exchange was refused: \(refusal ?? "")")
            printMargin("sizeRead.polled.stops", .ceiling, value: Double(s.counted), bound: Double(most), unit: "stops")
            try #require(s.exchanged, "the order was not made in \(s.all) stops, \(s.counted) of them after a chunk was read")
            try #require(whileItReads("end") { vm.liveProcessCount == 0 })
            return (p, s.all, vm.byteWorkCounters.parks - parks)
        } catch {
            vm.inspect { $0.store(cell, 0, Oop(smallInteger: 1)) }
            let ended = until("given up") { vm.liveProcessCount == 0 }
            print("size-read polled \(sent) given up: ended=\(ended) finish=\(ended ? try finish() : "no")")
            throw error
        }
    }

    /// Stops the world until one stop makes the exchange. The Process reads for
    /// as long as it is not told, so there is a ceiling, and a stop counts toward
    /// it only when a chunk was read since the last that did: a worker that is
    /// not scheduled uses none up, and has `quiet` seconds.
    func stopsUntilExchanged(_ a: Oop, _ b: Oop, insideOf selector: Oop, telling cell: Oop, most: Int,
                             quiet: Double = sizeBound) -> (all: Int, counted: Int, exchanged: Bool) {
        var all = 0, counted = 0, exchanged = false, chunks = vm.counters[.byteChunks]
        _ = whileItReads("exchange", quiet: quiet) {
            all += 1
            exchanged = exchange(a, b, insideOf: selector, telling: cell)
            let now = vm.counters[.byteChunks]
            if now != chunks { (chunks, counted) = (now, counted + 1) }
            return exchanged || refusal != nil || counted == most
        }
        return (all, counted, exchanged)
    }

    /// Until `cond`, for as long as chunks of bytes are read: it gives up when
    /// none was for `quiet` seconds. The margin is the longest such quiet.
    func whileItReads(_ what: String, quiet: Double = sizeBound, _ cond: () -> Bool) -> Bool {
        var seen = vm.counters[.byteChunks], since = DispatchTime.now().uptimeNanoseconds, longest = 0.0
        defer { printMargin("sizeRead.polled." + what, .deadline, value: longest, bound: quiet) }
        while true {
            if cond() { return true }
            let now = DispatchTime.now().uptimeNanoseconds, chunks = vm.counters[.byteChunks]
            longest = Swift.max(longest, Double(now - since) / 1e9)
            if chunks != seen { (seen, since) = (chunks, now) }
            if Double(now - since) / 1e9 >= quiet { return cond() }
            usleep(100)
        }
    }

    /// How often a primitive started over, and the most rounds one took.
    var again: String { "startedOver=\(startedOver) rounds=\(rounds)" }
    var startedOver: UInt64 { vm.counters[.primitivesStartedOver] }
    var rounds: Int { vm.mostStartOverRounds }
    /// What the debug build's check counted (with the stop verifier's).
    var reported: UInt64 { vm.counters[.stopVerifierFailures] }

    func finish() throws -> String {
        unsafe vm.host { _ in for h in pending { unsafe unregisterPending(vm.state, h) } }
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

    /// The instances of `name` with another count than the class says
    /// (`indexed` more for a variable class).
    func wrong(_ name: String, indexed: Int = 0) -> (slots: Int, all: Int, wrong: [Int]) {
        vm.inspect { om in
            let i = image.classIndex(named: name)!, slots = om.classFormat(i).namedSlots
            let counts = om.allInstances(of: i).map { Int(om.count(of: $0)) }
            return (slots, counts.count, counts.filter { $0 != slots + indexed })
        }
    }

    /// The Symbol the table has for a text.
    func found(_ name: String) -> Oop? { vm.inspect { _ in image.symbol(name) } }

    /// The raw words of a pointer object.
    func words(_ o: Oop) -> [String] {
        vm.inspect { om in
            (0..<Int(om.count(of: o))).map { i in
                let v = om.load(o, i)
                if v == image.nilObject { return "nil" }
                if v.isSmallInteger { return "\(v.smallIntegerValue)" }
                return (om.isUsedReference(v) ? "@" : "?0x") + String(v.raw, radix: 16)
            }
        }
    }
}

/// The check of part 4 is in a debug build only.
#if DEBUG
private let debugBuild = true
#else
private let debugBuild = false
#endif

private let many = Oop(smallInteger: 20000)

/// A search of it for `a` and another byte has done a chunk of work, and
/// polls, when it has compared the `a` of its `ab`.
private let insideAMatch = String(repeating: "x", count: ByteWork.chunk - 1) + "ab" + String(repeating: "x", count: 30_000)

/// What a reshape round read: `line` for the output, `wrong` the counts that
/// do not fit the class.
private func reshapeRound(_ name: String, _ mode: YoungMode, _ change: String, on cls: String = "S", indexed: Int = 0,
                          stress: StressFlags = [], _ configure: (inout VMConfig) -> Void = { _ in },
                          first: (SizeRig) throws -> (String, [Oop])) throws -> (ordered: Bool, wrong: [Int], rounds: Int, line: String) {
    let rig = try SizeRig(mode, stress: stress, configure)
    let r = try rig.beside(rig.index(cls), try first(rig), (change, [rig.cls(cls)]), change: stress.isEmpty ? nil : 146)
    let (a, b) = (rig.text(r.first), rig.text(r.second))
    let w = rig.wrong(cls, indexed: indexed)
    // The wrong object's words, before anything collects.
    let words = rig.vm.inspect { om in om.allInstances(of: rig.index(cls)).first { Int(om.count(of: $0)) != w.slots + indexed } }.map { rig.words($0) }
    let head = "size-read \(name) mode=\(mode.name) \(change) first=\(a) second=\(b) order=\(r.order) slots=\(w.slots) instances=\(w.all) wrong=\(w.wrong) words=\(words ?? []) \(rig.again)"
    let rounds = rig.rounds
    print(head)
    // Another change of the class while the first Process's answer keeps
    // every instance.
    let again = try rig.spawn(change == "addC:" ? "dropB:" : "addC:", [rig.cls(cls)])
    try #require(until("again") { rig.vm.liveProcessCount == 0 })
    let after = rig.wrong(cls, indexed: indexed)
    let then = "then=\(rig.text(again)) slots=\(after.slots) wrong=\(after.wrong)"
    rig.vm.release(again)
    rig.vm.release(r.first)
    rig.vm.release(r.second)
    let line = head + " \(then) end=\(try rig.finish())"
    print(line)
    return (r.order != "no" && b == "nil", w.wrong, rounds, line)
}

@Suite(.serialized)
struct SizeReadBeforeAllocationTests {
    // Position 1.
    @Test(arguments: ["dropB:", "addC:"], modes)
    func basicNewBesideARedefinition(_ change: String, _ mode: YoungMode) throws {
        let r = try reshapeRound("basicNew", mode, change, first: { ("make:of:", [many, $0.cls("S")]) })
        #expect(r.ordered, "the order was not made: \(r.line)")
        #expect(r.wrong.isEmpty && !r.line.contains("cannot be reshaped") && r.line.hasSuffix("end=loads"), "\(r.line)")
        #expect(r.rounds == 1, "the primitive that waited did not end in its second round: \(r.line)")
    }

    // Position 2.
    @Test(arguments: ["dropB:", "addC:"], modes)
    func basicNewSizeBesideARedefinition(_ change: String, _ mode: YoungMode) throws {
        let r = try reshapeRound("basicNew:", mode, change, on: "V", indexed: 3, first: { ("make:of:size:", [many, $0.cls("V"), Oop(smallInteger: 3)]) })
        #expect(r.ordered, "the order was not made: \(r.line)")
        #expect(r.wrong.isEmpty && !r.line.contains("cannot be reshaped") && r.line.hasSuffix("end=loads"), "\(r.line)")
        #expect(r.rounds == 1, "the primitive that waited did not end in its second round: \(r.line)")
    }

    /// The second Process fills its own worker's eden before it redefines, so a
    /// young collection is open while the first is held: it needs a round of
    /// the held worker, and no stop is asked for before it ends.
    @Test func aHeldAllocationAnswersTheRoundsOfACollection() throws {
        let rig = try SizeRig(.offload)
        let r = try rig.beside(rig.index("S"), ("make:of:", [many, rig.cls("S")]), ("addC:after:", [rig.cls("S"), many]))
        let w = rig.wrong("S")
        let line = "size-read held beside a collection second=\(rig.text(r.second)) order=\(r.order) slots=\(w.slots) wrong=\(w.wrong) \(rig.again)"
        print(line)
        #expect(r.order != "no" && rig.text(r.second) == "nil", "the order was not made: \(line)")
        #expect(w.slots == 3 && w.wrong.isEmpty && rig.rounds == 1, "\(line)")
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    // Position 3. With "dropB:" a debug build ends at the load past the end.
    @Test(arguments: ["dropB:", "addC:"], modes)
    func shallowCopyBesideARedefinition(_ change: String, _ mode: YoungMode) throws {
        let r = try reshapeRound("shallowCopy", mode, change, first: { rig in
            ("copy:times:", [try rig.made("make:of:", [Oop(smallInteger: 1), rig.cls("S")]), many])
        })
        #expect(r.ordered, "the order was not made: \(r.line)")
        #expect(r.wrong.isEmpty && !r.line.contains("cannot be reshaped") && r.line.hasSuffix("end=loads"), "\(r.line)")
        #expect(r.rounds == 1, "the primitive that waited did not end in its second round: \(r.line)")
    }

    /// "What is known": a class on another Process's stack is not removed.
    @Test(arguments: modes)
    func aRemovalBesideBasicNewIsRefused(_ mode: YoungMode) throws {
        let rig = try SizeRig(mode)
        let r = try rig.beside(rig.index("S"), ("drop:of:", [many, rig.cls("S")]), ("removeS:", [rig.cls("S")]))
        let line = "size-read removal mode=\(mode.name) first=\(rig.text(r.first)) second=\(rig.text(r.second)) order=\(r.order)"
        let why = rig.text(r.second)
        rig.vm.release(r.first); rig.vm.release(r.second)
        print(line + " end=\(try rig.finish())")
        #expect(r.order != "no" && why != "nil", "\(line)")
    }

    // Position 4: the receiver, an Array of `from` sevens, is exchanged with
    // one of `to`; the copy with another size than its receiver is answered.
    // A shorter one ends a debug build.
    @Test(arguments: [[40, 2], [2, 40]], modes)
    func shallowCopyBesideABecome(_ size: [Int], _ mode: YoungMode) throws {
        let rig = try SizeRig(mode)
        let a = try rig.made("array:with:", [Oop(smallInteger: Int64(size[0])), Oop(smallInteger: 7)])
        let b = try rig.made("array:with:", [Oop(smallInteger: Int64(size[1])), Oop(smallInteger: 9)])
        let r = try rig.beside(WellKnown.array, ("copyArray:times:", [a, many]), ("become:with:", [a, b]))
        let v = rig.vm.result(of: r.first), none = v == rig.image.nilObject
        let line = "size-read shallowCopy become \(size[0]) to \(size[1]) mode=\(mode.name) second=\(rig.text(r.second)) order=\(r.order) copy=\(none ? [] : rig.words(v)) \(rig.again)"
        print(line)
        #expect(r.order != "no" && rig.text(r.second) == "1", "the order was not made: \(line)")
        #expect(none && rig.rounds == 1, "\(line)")
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        print("size-read shallowCopy become end=\(end)")
        #expect(end == "loads")
    }

    /// Position 4 with a byte object in the receiver's place: its bytes
    /// become the copy's slots. 85 is the SmallInteger 42's raw word. (A
    /// debug build ends.)
    @Test(arguments: modes)
    func shallowCopyBesideABecomeOfBytes(_ mode: YoungMode) throws {
        let rig = try SizeRig(mode)
        let a = try rig.made("array:with:", [Oop(smallInteger: 4), Oop(smallInteger: 7)])
        let b = rig.string(String(repeating: "U\0\0\0\0\0\0\0", count: 4))
        let r = try rig.beside(WellKnown.array, ("copyAny:times:", [a, many]), ("become:with:", [a, b]))
        let v = rig.vm.result(of: r.first), none = v == rig.image.nilObject
        let line = "size-read shallowCopy become bytes mode=\(mode.name) first=\(rig.text(r.first)) second=\(rig.text(r.second)) order=\(r.order) copy=\(none || !v.isObject ? [] : rig.words(v)) \(rig.again)"
        print(line)
        #expect(r.order != "no" && rig.text(r.second) == "1", "the order was not made: \(line)")
        #expect(none && rig.rounds == 1, "\(line)")
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        print("size-read shallowCopy become bytes end=\(end)")
        #expect(end == "loads")
    }

    /// Position 6 for a long String, whose length "is asked again after each
    /// poll": not after the polls of the result's own zeroing. The receiver is
    /// exchanged with "ab" there, and the copy asks its length only then. A
    /// debug build ends.
    @Test(arguments: [123, 130], modes)
    func aLongStringPrimitiveBesideABecome(_ n: Int, _ mode: YoungMode) throws {
        let rig = try SizeRig(mode)
        // The host makes no long String: two halves joined.
        let size = Int(Header.longBytesFrom) + (1 << 20), half = rig.string(String(repeating: "x", count: size / 2))
        let a = try rig.made("join:with:", [half, half]), b = rig.string("ab"), tail = rig.string("-tail")
        let once = Oop(smallInteger: 3)
        let r = try rig.beside(WellKnown.string, n == 123 ? ("concat:with:times:", [a, tail, once]) : ("text:times:", [a, once]), ("become:with:", [a, b]))
        let v = rig.vm.result(of: r.first), none = v == rig.image.nilObject || !v.isObject
        let bytes: [UInt8] = none ? [] : rig.vm.inspect { $0.bytes(of: v) }
        var kinds: [String: Int] = [:]
        for x in bytes { kinds[x == 0 ? "zero" : x == UInt8(ascii: "x") ? "x" : "other", default: 0] += 1 }
        let line = "size-read long primitive \(n) size=\(size) mode=\(mode.name) first=\(rig.vm.error(of: r.first).map { "error \($0)" } ?? "-") second=\(rig.text(r.second)) order=\(r.order) result=\(bytes.count) starts=\(Array(bytes.prefix(12))) bytes=\(kinds.sorted { $0.key < $1.key }) utf8=\(String(validating: bytes, as: UTF8.self) != nil) \(rig.again)"
        print(line)
        #expect(r.order != "no" && rig.text(r.second) == "1", "the order was not made: \(line)")
        #expect(none && rig.rounds == 1, "\(line)")
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        print("size-read long primitive \(n) end=\(end)")
        #expect(end == "loads")
    }

    // Position 6. `to` in the receiver's place while the result is made; the
    // result's bytes after. Shorter ends a debug build; the longer one cuts a
    // character.
    @Test(arguments: [123, 127, 130, 131], ["ab", "\u{e9}\u{e9}\u{e9}\u{e9}\u{e9}\u{e9}\u{e9}\u{e9}\u{e9}\u{e9}\u{e9}"])
    func aStringPrimitiveBesideABecome(_ n: Int, _ to: String) throws {
        for mode in modes {
            let rig = try SizeRig(mode)
            let a = rig.string("0123456789abcdefghijk"), b = rig.string(to), tail = rig.string("-tail")
            let first: (String, [Oop]) = switch n {
            case 123: ("concat:with:times:", [a, tail, many])
            case 127: ("part:to:times:", [a, Oop(smallInteger: 21), many])
            case 130: ("text:times:", [a, many])
            default: ("repaired:times:", [a, many])
            }
            let r = try rig.beside(WellKnown.string, first, ("become:with:", [a, b]))
            let v = rig.vm.result(of: r.first), none = v == rig.image.nilObject
            let bytes: [UInt8] = none ? [] : rig.vm.inspect { $0.bytes(of: v) }
            let valid = String(validating: bytes, as: UTF8.self) != nil
            let line = "size-read primitive \(n) become \(to.utf8.count) bytes mode=\(mode.name) second=\(rig.text(r.second)) order=\(r.order) result=\(bytes) utf8=\(valid) \(rig.again)"
            print(line)
            #expect(r.order != "no" && rig.text(r.second) == "1", "the order was not made: \(line)")
            // 127 refuses the receiver as it is after the change: a refusal
            // is right, bytes 1 to 21 of it are not.
            #expect(none || n == 127 && bytes == Array("refused".utf8), "\(line)")
            #expect(rig.rounds == 1, "\(line)")
            rig.vm.release(r.first); rig.vm.release(r.second)
            let end = try rig.finish()
            print("size-read primitive \(n) end=\(end)")
            #expect(end == "loads")
        }
    }

    // MARK: - part 3's own tests

    /// An instance past a block, allocated old: under a collection at every
    /// allocation the wait is the old space's own. The class changed in it, so
    /// no object of the old count is placed (the class's next change would
    /// fail for it); without the rule the count is wrong.
    @Test(arguments: [false, true], modes)
    func anOldInstanceBesideARedefinition(_ broken: Bool, _ mode: YoungMode) throws {
        let size = 5000
        let r = try reshapeRound("old basicNew: broken=\(broken)", mode, "addC:", on: "V", indexed: size, stress: .collectAtEveryAllocation,
                                 { $0.startOverSwitches.placesAfterPark = broken },
                                 first: { ("make:of:size:", [Oop(smallInteger: 4), $0.cls("V"), Oop(smallInteger: Int64(size))]) })
        #expect(r.ordered, "the order was not made: \(r.line)")
        if broken {
            #expect(r.wrong == [size + 2], "the broken variant placed no object of the old count: \(r.line)")
        } else {
            #expect(r.wrong.isEmpty && r.rounds >= 1 && !r.line.contains("cannot be reshaped") && r.line.hasSuffix("end=loads"), "\(r.line)")
        }
    }

    /// The rule off: the allocation that parked answers its object, as
    /// before the module. One instance with the old count; the first two
    /// slots of forty; a debug build's check counts each.
    @Test(arguments: modes)
    func withTheObjectPlacedAfterAParkTheOldSizeStands(_ mode: YoungMode) throws {
        let r = try reshapeRound("broken basicNew", mode, "addC:", { $0.startOverSwitches.placesAfterPark = true },
                                 first: { ("make:of:", [many, $0.cls("S")]) })
        #expect(r.ordered && r.wrong == [2] && r.rounds == 0, "\(r.line)")
        let rig = try SizeRig(mode) { $0.startOverSwitches.placesAfterPark = true }
        let a = try rig.made("array:with:", [Oop(smallInteger: 2), Oop(smallInteger: 7)])
        let b = try rig.made("array:with:", [Oop(smallInteger: 40), Oop(smallInteger: 9)])
        let c = try rig.beside(WellKnown.array, ("copyArray:times:", [a, many]), ("become:with:", [a, b]))
        let v = rig.vm.result(of: c.first), none = v == rig.image.nilObject
        let words = none ? [] : rig.words(v)
        print("size-read broken shallowCopy mode=\(mode.name) order=\(c.order) copy=\(words) \(rig.again) reported=\(rig.reported)")
        #expect(c.order != "no" && words.count == 2, "\(c.order) \(words)")
        #expect(rig.reported == (debugBuild ? 1 : 0))
        rig.vm.release(c.first); rig.vm.release(c.second)
        _ = try rig.finish()
    }

    /// A long String's zeroing polls, and the test asks for a stop at the
    /// first poll of each round, five rounds at most. The second round takes
    /// the object the first was given, so it zeroes nothing (its copy polls, and
    /// parks there with nothing to start over). Given up instead, every round zeroes a new one and parks again.
    @Test(arguments: [false, true])
    func anOldObjectIsOfferedToTheNextRound(_ broken: Bool) throws {
        let rig = try SizeRig(.offload) { $0.startOverSwitches.oldNotOffered = broken }
        let size = Int(Header.longBytesFrom) + (1 << 20), half = rig.string(String(repeating: "x", count: size / 2))
        let stops = StopAtEachRound(rig.vm, limit: 5)
        let p = try rig.spawn("join:with:", [half, half])
        while rig.vm.liveProcessCount > 0 {
            if stops.waiting { unsafe rig.vm.host { w in _ = unsafe stopWorld(rig.vm.state, w, retry: true) { _ in } } }
            usleep(100)
        }
        stops.remove()
        let v = rig.vm.result(of: p), bytes = v.isObject ? rig.vm.inspect { om in Int(om.count(of: v)) } : -1
        let line = "size-read offered broken=\(broken) stopsAsked=\(stops.asked) result=\(bytes) \(rig.again)"
        print(line)
        #expect(bytes == size / 2 * 2, "\(line)")
        #expect(rig.rounds == (broken ? 5 : 1) && stops.asked >= rig.rounds, "\(line)")
        rig.vm.release(p)
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// Primitive 164 calls the host and then makes its answer. With every
    /// slow allocation of a primitive told that it parked, the host is still
    /// called once for each send; the broken variant calls it twice for each
    /// answer that took the slow way.
    @Test(arguments: [false, true])
    func anEffectIsMadeOnce(_ broken: Bool) throws {
        let calls = Atomic<Int>(0), n = 5000
        try withoutActuallyEscaping({ @Sendable in _ = calls.add(1, ordering: .relaxed) }) { count in
            var callbacks = ShellCallbacks()
            callbacks.client = { _ in count(); return .string("hello") }
            let bridge = ShellBridge(callbacks)
            let rig = try SizeRig(.offload, bridge: bridge) {
                $0.startOverSwitches.everySlowWay = true
                $0.startOverSwitches.effectsRunAgain = broken
            }
            let p = try rig.spawn("call:times:", [rig.string("op"), Oop(smallInteger: Int64(n))])
            try #require(until("called") { rig.vm.liveProcessCount == 0 })
            let made = calls.load(ordering: .relaxed)
            let line = "size-read effect broken=\(broken) sends=\(n) hostCalls=\(made) answer=\(rig.text(p)) \(rig.again)"
            print(line)
            #expect(rig.text(p) == "nil", "\(line)")
            #expect(broken ? made > n : made == n, "\(line)")
            rig.vm.release(p)
            _ = try rig.finish()
            withExtendedLifetime(bridge) {}
        }
    }

    /// 129 beside a `become:`: the Symbol is made outside the intern lock (the
    /// path of a full old space, forced) and waits. It answers the Symbol of
    /// what the receiver is then, which the table finds. The broken variant copies the old count of bytes.
    @Test(arguments: [false, true])
    func aSymbolBesideABecome(_ broken: Bool) throws {
        let rig = try SizeRig(.stw, stress: .collectAtEveryAllocation) {
            $0.testSwitches.internSlowAllocation = true
            $0.startOverSwitches.placesAfterPark = broken
        }
        let a = rig.string("before"), b = rig.string("afterwards")
        let r = try rig.beside(WellKnown.symbol, ("interned:", [a]), ("become:with:", [a, b]), change: 8)
        let line = "size-read 129 broken=\(broken) first=\(rig.text(r.first)) second=\(rig.text(r.second)) order=\(r.order) found=\(rig.found("afterwards") == rig.vm.result(of: r.first)) \(rig.again)"
        print(line)
        #expect(r.order != "no" && rig.text(r.second) == "1", "the order was not made: \(line)")
        #expect(broken ? rig.text(r.first) == "afterw" : rig.text(r.first) == "afterwards" && line.contains("found=true") && rig.rounds == 1, "\(line)")
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        #expect(broken || end == "loads", "\(end)")
    }
}

extension SizeReadBeforeAllocationTests {
    /// "No stop from here to there": a poll between chunks of work, an
    /// allocation's slow way and a park, each inside the scope and each
    /// outside it, with no stop asked for. A release build has no check.
    @Test func aScopeWithNoStopReportsEachPlaceThatMayPark() throws {
        let rig = try SizeRig(.offload)
        var counts: [UInt64] = []
        func round(_ inside: Bool, _ body: (Machine) -> Void) {
            let before = rig.reported
            unsafe rig.vm.host { w in
                let m = unsafe Machine(state: UnsafeMutableRawPointer(w).assumingMemoryBound(to: InterpreterState.self))
                if inside { m.noStopBegins() }
                body(m)
                if inside { m.noStopEnds() }
            }
            counts.append(rig.reported - before)
        }
        for inside in [true, false] {
            round(inside) { _ = $0.byteWorkPoll(1) }
            round(inside) { _ = $0.allocateSlow(WellKnown.array, count: 3, bytes: false, keeping: .none) }
            round(inside) { m in
                let w = unsafe workerOf(m.state), vm = unsafe rig.vm.state
                unsafe vm.pointee.safepointLock.lock()
                unsafe parkLocked(vm, w)
                unsafe vm.pointee.safepointLock.unlock()
            }
        }
        print("size-read no-stop debug=\(debugBuild) inside=\(counts.prefix(3)) outside=\(counts.suffix(3))")
        #expect(counts == (debugBuild ? [1, 1, 1, 0, 0, 0] : [0, 0, 0, 0, 0, 0]))
        _ = try rig.finish()
    }
}

extension SizeReadBeforeAllocationTests {
    /// Nothing is held: three Processes copy an object that a fourth goes on
    /// exchanging. No copy is torn, and all of them end. How often one started
    /// over is printed, not asserted: nothing makes it (41 to 110 of a run's
    /// 600 000 copies in release). The verifier at the stops only: a debug
    /// build's at every pause took this test three minutes.
    @Test(arguments: modes)
    func copiesBesideExchangesAreWhole(_ mode: YoungMode) throws {
        let rig = try SizeRig(mode, level: .stops) { $0.backgroundWorkers = 4 }
        let a = try rig.made("array:with:", [Oop(smallInteger: 2), Oop(smallInteger: 7)])
        let b = try rig.made("array:with:", [Oop(smallInteger: 40), Oop(smallInteger: 9)])
        let copiers = try (0..<3).map { _ in try rig.spawn("torn:times:", [a, Oop(smallInteger: 200000)]) }
        let swapper = try rig.spawn("swap:with:times:", [a, b, Oop(smallInteger: 500)])
        try #require(until("ended") { rig.vm.liveProcessCount == 0 })
        let torn = copiers.map { rig.text($0) }
        let line = "size-read free running mode=\(mode.name) torn=\(torn) swaps=\(rig.text(swapper)) stops=\(rig.vm.counters[.stops]) \(rig.again)"
        print(line)
        #expect(torn == ["0", "0", "0"] && rig.text(swapper) == "500", "\(line)")
        for p in copiers + [swapper] { rig.vm.release(p) }
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    // MARK: - part 5: the polls of a long object, and a full bucket

    /// A copy of 40 000 slots polls once, after 32 768. In that poll the
    /// receiver is exchanged with another object of 40 000: an Array, or a
    /// String, whose bytes would be read as slots. The copy is of what is
    /// there then. Compared by count alone it is of two Arrays; with a change
    /// that fails the primitive, a correct program's copy is refused.
    @Test(arguments: [("array", ""), ("string", ""), ("array", "count"), ("array", "fails")])
    func aLongCopyBesideABecomeOfTheSameCount(_ to: String, _ broken: String) throws {
        let rig = try SizeRig(.offload) {
            $0.startOverSwitches.pollsCompareCounts = broken == "count"
            $0.startOverSwitches.changedPollFails = broken == "fails"
        }
        let n = 40000, bytes = String(repeating: "U\0\0\0\0\0\0\0", count: n / 8)
        let a = try rig.made("array:with:", [Oop(smallInteger: Int64(n)), Oop(smallInteger: 7)])
        let b = to == "string" ? rig.string(bytes)
            : try rig.made("array:with:", [Oop(smallInteger: Int64(n)), Oop(smallInteger: 9)])
        // The polls of a new object name the class String at the hook.
        let r = try rig.beside(WellKnown.string, ("copyOf:", [a]), ("become:with:", [a, b]))
        let v = rig.vm.result(of: r.first), text = rig.text(r.first)
        let isBytes = rig.vm.inspect { $0.isBytes(v) }
        var kinds: [String: Int] = [:]
        if !isBytes { for w in rig.words(v) { kinds[w, default: 0] += 1 } }
        let line = "size-read long copy become \(to) broken=\(broken) bytes=\(isBytes ? text.utf8.count : 0) second=\(rig.text(r.second)) order=\(r.order) slots=\(kinds.sorted { $0.key < $1.key }) \(rig.again)"
        print(line)
        #expect(r.order == "parked=poll" && rig.text(r.second) == "1", "the order was not made: \(line)")
        switch broken {
        case "count": #expect(kinds == ["7": 32768, "9": n - 32768] && rig.rounds == 0, "\(line)")
        case "fails": #expect(text == "refused" && rig.rounds == 0, "\(line)")
        default: #expect((to == "string" ? text == bytes : kinds == ["9": n]) && rig.rounds == 1, "\(line)")
        }
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// The byte copies the same way: the receiver of 300 000 bytes is exchanged,
    /// in the poll of its copy, with another of as many. 123, 127, 130 and 131
    /// answer the bytes that are there then, whole.
    @Test(arguments: [(123, false), (127, false), (130, false), (131, false), (123, true)])
    func aLongStringPrimitiveStartsOverInItsCopy(_ n: Int, _ broken: Bool) throws {
        let rig = try SizeRig(.offload) { $0.startOverSwitches.changedPollFails = broken }
        let size = 300_000, new = String(repeating: "\u{e9}", count: size / 2)
        let a = rig.string(String(repeating: "x", count: size)), b = rig.string(new), tail = rig.string("-tail")
        let first: (String, [Oop]) = switch n {
        case 123: ("join:with:", [a, tail])
        case 127: ("copyOf:to:", [a, Oop(smallInteger: Int64(size))])
        case 130: ("textOf:", [a])
        default: ("repairedOf:", [a])
        }
        let r = try rig.beside(WellKnown.string, first, ("become:with:", [a, b]))
        let text = rig.text(r.first), right = text == (n == 123 ? new + "-tail" : new)
        let line = "size-read long \(n) in its copy broken=\(broken) second=\(rig.text(r.second)) order=\(r.order) result=\(text.utf8.count) right=\(right) \(rig.again)"
        print(line)
        #expect(r.order == "parked=poll" && rig.text(r.second) == "1", "the order was not made: \(line)")
        #expect(broken ? text == "refused" : right && rig.rounds == 1, "\(line)")
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// 123, whose receiver of 300 000 bytes polls in its own copy. The argument
    /// is exchanged in that poll, and its count was read at the start: with a
    /// short String, whose end the second copy would pass, and with a longer
    /// one of two-byte characters, which it would cut. (The review's probe.)
    @Test(arguments: [("ab", false), ("\u{e9}", false), ("\u{e9}", true)])
    func theArgumentOfAConcatenationBesideABecome(_ to: String, _ broken: Bool) throws {
        let rig = try SizeRig(.offload) { $0.startOverSwitches.argumentNotCompared = broken }
        let x = 300_000, old = 99_999, new = to == "ab" ? to : String(repeating: to, count: 100_000)
        let a = rig.string(String(repeating: "x", count: x))
        let b = rig.string(String(repeating: "y", count: old)), c = rig.string(new)
        let r = try rig.beside(WellKnown.string, ("join:with:", [a, b]), ("become:with:", [b, c]))
        let v = rig.vm.result(of: r.first), bytes: [UInt8] = v.isObject ? rig.vm.inspect { $0.bytes(of: v) } : []
        let right = bytes == Array((String(repeating: "x", count: x) + new).utf8)
        let line = "size-read 123 argument to=\(to) broken=\(broken) second=\(rig.text(r.second)) order=\(r.order) result=\(bytes.count) right=\(right) utf8=\(String(validating: bytes, as: UTF8.self) != nil) \(rig.again)"
        print(line)
        #expect(r.order == "parked=poll" && rig.text(r.second) == "1", "the order was not made: \(line)")
        #expect(broken ? bytes.count == x + old && line.contains("utf8=false") : right && rig.rounds == 1, "\(line)")
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// An object offered to the next round is held across no wait but the
    /// polls that read a long object: a slow allocation, and 129's wait for a
    /// full bucket, begin with none.
    @Test func aWaitBeginsWithNoOffer() throws {
        let rig = try SizeRig(.offload)
        let held: [Int] = unsafe rig.vm.host { w in
            let m = unsafe Machine(state: UnsafeMutableRawPointer(w).assumingMemoryBound(to: InterpreterState.self))
            let o = m.allocateOld(WellKnown.symbol, count: 5, bytes: true, keeping: .none)
            _ = m.startOver(offering: o)
            let before = unsafe Int(w.pointee.startOver.offered)
            _ = m.beginAllocationRound(WellKnown.symbol)
            let after = unsafe Int(w.pointee.startOver.offered)
            // The Symbol nobody filled is no Symbol any more.
            return [before, after, Int(m.om.classIndex(of: o))]
        }
        print("size-read offer held=\(held[0] != 0) atAWait=\(held[1]) class=\(held[2])")
        #expect(held[0] != 0 && held[1] == 0 && held[2] == Int(WellKnown.string), "\(held)")
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// The same for a poll that found an object changed with nothing made yet
    /// (130 and 131, in the check of a long object's bytes): an earlier round's
    /// offer ends there, or a later round would take a small old object that
    /// was held across the check's polls.
    @Test func aChangeInThePollsOfACheckLeavesNoOffer() throws {
        let rig = try SizeRig(.offload)
        let held: [Int] = unsafe rig.vm.host { w in
            let m = unsafe Machine(state: UnsafeMutableRawPointer(w).assumingMemoryBound(to: InterpreterState.self))
            let o = m.allocateOld(WellKnown.string, count: 5, bytes: true, keeping: .none)
            // As inside a primitive's call: the word that says so. No wait
            // from here to its clearing.
            unsafe w.pointee.primitiveMethod = o.raw
            _ = m.startOver(offering: o)
            let before = unsafe Int(w.pointee.startOver.offered)
            unsafe w.pointee.startOver.wanted = false
            m.startOverAfterPoll()
            let after = unsafe Int(w.pointee.startOver.offered), wanted = unsafe w.pointee.startOver.wanted
            m.withdrawOffer()
            unsafe w.pointee.startOver.wanted = false
            unsafe w.pointee.primitiveMethod = 0
            return [before, after, wanted ? 1 : 0]
        }
        print("size-read offer after a check held=\(held[0] != 0) after=\(held[1]) startsOver=\(held[2])")
        #expect(held[0] != 0 && held[1] == 0 && held[2] == 1, "\(held)")
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// 130 and 131 check a long object's bytes before they make anything, in
    /// 64 polled chunks here. The receiver is exchanged in one of them, with
    /// another of the same length: the bytes answered are the new one's, all
    /// of them. (The second review's probe.) No seam holds the check: a round
    /// whose exchange came after its last chunk is void and made again.
    @Test(arguments: [(130, false), (131, false), (130, true)])
    func aLongStringPrimitiveStartsOverInItsCheck(_ n: Int, _ broken: Bool) throws {
        let size = Int(Header.longBytesFrom) + 2, new = String(repeating: "\u{e9}", count: size / 2), most = 10
        let ofCheck = UInt64(size / ByteWork.chunk)
        for round in 1...most {
            let rig = try SizeRig(.offload) { $0.startOverSwitches.changedPollFails = broken }
            let a = rig.string(String(repeating: "x", count: size)), b = rig.string(new)
            let chunks = rig.vm.counters[.byteChunks]
            let p = try rig.spawn(n == 130 ? "textOf:" : "repairedOf:", [a])
            try #require(until("chunks") { rig.vm.counters[.byteChunks] > chunks })
            let exchanged = rig.vm.become(a, b), at = rig.vm.counters[.byteChunks] - chunks
            try #require(until("end") { rig.vm.liveProcessCount == 0 })
            let text = rig.text(p), again = rig.rounds
            print("size-read long \(n) in its check broken=\(broken) round=\(round) exchanged=\(exchanged) atChunk=\(at) of=\(ofCheck) result=\(text.utf8.count) right=\(text == new) \(rig.again)")
            rig.vm.release(p)
            let end = try rig.finish()
            #expect(exchanged && end == "loads", "\(end)")
            if at >= ofCheck { continue }
            printMargin("sizeRead.check.rounds", .ceiling, value: Double(round), bound: Double(most), unit: "rounds")
            #expect(broken ? text == "refused" && again == 0 : text == new && again == 1)
            return
        }
        Issue.record("the order was not made in \(most) rounds: no exchange came before the check's last chunk")
    }

    /// The primitives that read a long object in chunks and make none (120,
    /// 121, 122, 126, 134): an exchange in a parked poll of theirs, and the
    /// answer is for the objects as they then are. Their polls have no hook. So
    /// the Process sends the primitive again and again, and this thread stops
    /// the world until it finds the worker inside that primitive, which parks
    /// nowhere but at its poll. The exchange is made in that very stop, and with
    /// it the Process is told to send no more: what it answers is what the send
    /// that was parked answered. `inside`: the argument is exchanged, and the
    /// poll is the one inside a comparison, after the first byte of a match.
    /// `other`: two objects the primitive does not read are exchanged there, and
    /// it goes on.
    @Test(arguments: [(120, "receiver"), (120, "argument"), (121, "receiver"), (121, "argument"), (122, "receiver"),
                      (126, "receiver"), (134, "receiver"), (134, "argument"), (134, "inside"), (122, "other"), (134, "other")], [false, true])
    func aPolledReadStartsOverBesideABecome(_ order: (Int, String), _ broken: Bool) throws {
        let (n, which) = order, size = 300_000
        let xs = String(repeating: "x", count: size), ends = String(repeating: "x", count: size - 1) + "y"
        let found = String(repeating: "x", count: size - 6) + "needle", wide = String(repeating: "\u{e9}", count: size / 2)
        // What is read at first, what the exchanged one becomes, and the
        // right answers before and after.
        let (receiver, argument, new, before, after): (String, String, String, String, String) = switch (n, which) {
        case (120, "receiver"): (xs, xs, ends, "0", "1")
        case (120, _): (xs, xs, ends, "0", "-1")
        case (121, "receiver"): (xs, xs, xs, "true", "true")  // equal before and after
        case (121, _): (xs, ends, xs, "false", "true")
        case (122, _): (xs, "", wide, "\(utf8Hash(Array(xs.utf8)))", "\(utf8Hash(Array(wide.utf8)))")
        case (126, _): (xs, "", wide, "\(size)", "\(size / 2)")
        case (_, "inside"): (insideAMatch, "ac", "abx", "0", "262144")
        case (_, "argument"): (found, "ab", "needle", "0", "\(size - 5)")
        default: (xs, "needle", found, "0", "\(size - 5)")
        }
        let (loop, sent) = switch n {
        case 120: ("compare:with:until:", "primCompare:")
        case 121: ("same:with:until:", "primSame:")
        case 122: ("hash:until:", "primHash")
        case 126: ("scalars:until:", "primScalars")
        default: ("index:of:until:", "primIndexOf:from:")
        }
        let rig = try SizeRig(.offload) { $0.startOverSwitches.changedPollFails = broken }
        let a = rig.string(receiver), b = rig.string(argument), c = rig.string(new), d = rig.string(xs)
        let from = which == "receiver" ? a : which == "other" ? d : b
        let (p, stops, parked) = try rig.exchangeInPoll(of: sent, loop, argument.isEmpty ? [a] : [a, b], from, c)
        let text = rig.text(p), change = which != "other"
        let right = change ? after : before, refused = n == 121 ? "false" : "refused"
        let line = "size-read polled \(n) \(which) broken=\(broken) stops=\(stops) parkedPolls=\(parked) before=\(before) answered=\(text) right=\(right) \(rig.again)"
        print(line)
        #expect(parked >= 1, "the order was not made: \(line)")
        #expect(text == (change && broken ? refused : right) && rig.rounds == (change && !broken ? 1 : 0), "\(line)")
        rig.vm.release(p)
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// 134's needle exchanged for another of its class and count. One that is
    /// not large has no body whose place says so: its bytes' hash does. In the
    /// poll inside a comparison (after `a` of `ac`; `cb` comes, and `ab` is
    /// what the haystack has), and between two positions (`absent` at the end,
    /// `needle` at the start). Without the hash the first answers a place where
    /// neither needle is and the second misses the match. A large needle is
    /// told by its body, with the switch or without. A small Array (`array`) is
    /// told by its class and has no bytes to hash: 134 starts over, and fails
    /// for an argument that is no text.
    @Test(arguments: ["inside", "between", "large", "array"], [false, true])
    func aNeedleOfTheSameCountStartsTheSearchOver(_ order: String, _ broken: Bool) throws {
        let size = 300_000
        let (hay, old, new, before, after, stale) = switch order {
        case "inside": (insideAMatch, "ac", "cb", "0", "0", "262144")
        case "array": (insideAMatch, "ac", "", "0", "refused", "")
        case "between": ("needle" + String(repeating: "x", count: size - 12) + "absent", "absent", "needle", "\(size - 5)", "1", "0")
        // More positions than a chunk, or the search does not poll.
        default: (String(repeating: "x", count: size + 40_000), String(repeating: "z", count: 40_000), String(repeating: "x", count: 40_000), "0", "1", "")
        }
        let rig = try SizeRig(.offload) { $0.startOverSwitches.needleHashNotCompared = broken }
        let a = rig.string(hay), b = rig.string(old)
        let c = order == "array" ? try rig.made("array:with:", [Oop(smallInteger: 2), Oop(smallInteger: 7)]) : rig.string(new)
        let isLarge = rig.vm.inspect { $0.header(b).isLarge }
        let (p, stops, parked) = try rig.exchangeInPoll(of: "primIndexOf:from:", "index:of:until:", [a, b], b, c)
        let text = rig.text(p), missed = broken && (order == "inside" || order == "between")
        let line = "size-read needle \(order) broken=\(broken) large=\(isLarge) stops=\(stops) parkedPolls=\(parked) before=\(before) answered=\(text) right=\(after) \(rig.again)"
        print(line)
        #expect(parked >= 1 && isLarge == (order == "large"), "the order was not made: \(line)")
        #expect(text == (missed ? stale : after) && rig.rounds == (missed ? 0 : 1), "\(line)")
        rig.vm.release(p)
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// The ceiling on the stops of `exchangeInPoll` is no clock: with no Process
    /// to read, none of them counts.
    @Test func aStopWithNothingReadDoesNotCount() throws {
        let rig = try SizeRig(.offload)
        let a = rig.string("a"), b = rig.string("b"), selector = try #require(rig.found("primHash"))
        let cell = try rig.made("array:with:", [Oop(smallInteger: 1), Oop(smallInteger: 0)])
        let s = rig.stopsUntilExchanged(a, b, insideOf: selector, telling: cell, most: 1000, quiet: 1)
        print("size-read idle stops=\(s.all) counted=\(s.counted) exchanged=\(s.exchanged)")
        #expect(s.all > 0 && s.counted == 0 && !s.exchanged)
        let end = try rig.finish()
        #expect(end == "loads", "\(end)")
    }

    /// 129 with its bucket at the largest and no hole: it waits for a
    /// collection as an allocation does, and the text is exchanged in that
    /// wait. The bucket holds dead Symbols, so the collection makes room.
    @Test(arguments: [false, true])
    func aSymbolOfAFullBucketBesideABecome(_ broken: Bool) throws {
        let rig = try SizeRig(.stw) {
            $0.testSwitches.symbolBucketMax = 4
            $0.startOverSwitches.placesAfterPark = broken
        }
        // Texts of one bucket.
        let bucket = Int(truncatingIfNeeded: utf8Hash(Array("bk1".utf8))) & (SymbolTable.buckets - 1)
        let names = (1...).lazy.map { "bk\($0)" }.filter { Int(truncatingIfNeeded: utf8Hash(Array($0.utf8))) & (SymbolTable.buckets - 1) == bucket }
        var it = names.makeIterator(), made = 0
        func full() -> Bool { rig.vm.inspect { $0.symbolSlot(rig.image.symbolTable, hash: utf8Hash(Array("bk1".utf8))) == nil } }
        while !(full() && made > 0) && made < 5000 {
            let p = try rig.spawn("interned:", [rig.string(it.next()!)])
            try #require(until("alone") { rig.vm.liveProcessCount == 0 })
            rig.vm.release(p)
            made += 1
        }
        let old = it.next()!, new = "afterwards-and-more"
        let a = rig.string(old), b = rig.string(new)
        let r = try rig.beside(WellKnown.symbol, ("interned:", [a]), ("become:with:", [a, b]))
        let line = "size-read 129 full bucket broken=\(broken) filled=\(made) of=\(old) first=\(rig.text(r.first)) second=\(rig.text(r.second)) order=\(r.order) \(rig.again)"
        print(line)
        #expect(r.order != "no" && rig.text(r.second) == "1", "the order was not made: \(line)")
        #expect(rig.text(r.first) == (broken ? String(new.prefix(old.count)) : new) && rig.rounds == (broken ? 0 : 1), "\(line)")
        rig.vm.release(r.first); rig.vm.release(r.second)
        let end = try rig.finish()
        #expect(broken || end == "loads", "\(end)")
    }
}

/// At the first wait of each round of a primitive that starts over, up to
/// `limit` rounds: the worker waits until another has asked for a stop.
private final class StopAtEachRound: @unchecked Sendable {
    private let vm: VM, limit: Int
    private let hook: UnsafeMutablePointer<NativeWrapperHook>
    private let rounds = Atomic<Int>(0), holds = Atomic<Bool>(false)
    var waiting: Bool { holds.load(ordering: .acquiring) }
    var asked: Int { rounds.load(ordering: .relaxed) }

    init(_ vm: VM, limit: Int) {
        self.vm = vm
        self.limit = limit
        hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.pointee.at = { ctx, k, v in
            let me = unsafe Unmanaged<StopAtEachRound>.fromOpaque(ctx!).takeUnretainedValue()
            guard k == allocationWaitHookKind else { return }
            // The worker's own thread reads its own word.
            let round = unsafe me.vm.state.worker(Int(v >> 32)).pointee.startOver.rounds
            guard round == me.rounds.load(ordering: .relaxed), round < me.limit else { return }
            me.rounds.store(round + 1, ordering: .relaxed)
            me.holds.store(true, ordering: .releasing)
            holdUntilStop("round", me.vm, Int(v >> 32))
            me.holds.store(false, ordering: .releasing)
        }
        vm.setNativeWrapperHook(hook)
    }

    func remove() {
        vm.setNativeWrapperHook(nil)
        hook.deallocate()
    }
}
