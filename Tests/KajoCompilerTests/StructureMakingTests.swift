import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

// What another Process can do in a park of `foreignMakeAhead`, where a
// structure's call makes the objects its answer needs
// (docs/modules/start-over-bound.md, "After the review"). The call goes on
// after a park, so the park is made where one of its waits can be: at the seam
// after its Array is made (`AwaySeamPoint.structureMaking`) the worker parks,
// as an allocation's wait parks, for every stop another Process on another
// worker asks for, until that Process has ended. The next object made is the
// structure's instance.

private func quoted(_ b: [UInt8]) -> String { String(decoding: b, as: UTF8.self).replacingOccurrences(of: "'", with: "''") }

private let makingImage: [UInt8] = {
    func load(_ name: String, _ fields: [String], of cls: String = "SPair") -> String {
        "{ #category : #a }\nMaking class >> \(name) [\n\t^ [Smalltalk readTonel: '\(quoted(structureSource(cls, fields).1))'. 'done'] on: Error do: [:e | e messageText]\n]\n\n"
    }
    let probe = """
    Class { #name : #Making, #superclass : #Object, #classVars : [ 'Kept' ] }

    { #category : #a }
    Making class >> call [
    \t| s |
    \ts := [FS pointer: 7 b: 1.5 hold: 0] on: ForeignError do: [:e | ^ e messageText].
    \t^ s class name , ' ' , s a printString , ' ' , s b printString
    ]

    { #category : #a }
    Making class >> remove [
    \t^ [Smalltalk removeClass: (Smalltalk classNamed: 'SPairSub'). Smalltalk removeClass: (Smalltalk classNamed: 'SPair'). 'done'] on: Error do: [:e | e messageText]
    ]

    { #category : #a }
    Making class >> removeRaw [
    \t"The primitive alone: the kernel does not forget the layouts."
    \t| r |
    \tr := Smalltalk primRemoveClass: (Smalltalk classNamed: 'SPairSub') as: #AnObsoleteSPairSub.
    \tr isString ifTrue: [^ r].
    \tr := Smalltalk primRemoveClass: (Smalltalk classNamed: 'SPair') as: #AnObsoleteSPair.
    \t^ r isString ifTrue: [r] ifFalse: ['done']
    ]

    { #category : #a }
    Making class >> mix [
    \t"An address, then a structure in the structure: made ahead in that order."
    \t| s |
    \ts := [FS mix: 7 b: 1.5 hold: 0] on: ForeignError do: [:e | ^ e messageText].
    \t^ s class name , ' ' , s in class name , ' ' , s in b printString
    ]

    { #category : #a }
    Making class >> arrays [
    \t"Every Array there is."
    \t^ Array allInstances
    ]


    """ + load("wider", ["a <Int64>", "b <Double>", "c <Int64>"]) + load("widerStill", ["a <Int64>", "b <Double>", "c <Int64>", "d <Int64>"])
        + load("widerOne", ["b <Double>", "c <Int64>"], of: "SOne") + load("widerOneStill", ["b <Double>", "c <Int64>", "d <Int64>"], of: "SOne")
    let mix = "\n{ #category : #calls }\nFS class >> mix: a <Int64> b: b <Double> hold: h <UInt32> ^<Pointer[SMix]> [\n\t<cfunction: 'kts_pair_pointer'>\n]\n\n"
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + structureClasses
        + [structureSource("SOne", ["b <Double>"]), structureSource("SMix", ["p <ExternalAddress>", "in <SOne>"])]
        + [("FS.class.st", Array((structureBindingsSource + mix).utf8), nil), ("Making.class.st", Array(probe.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

private let makingBound = compilerTestsUnderThreadSanitizer ? 1200.0 : 240.0

/// The seam: armed, it holds the next structure's call after its Array is
/// made, parking for each stop, until it is let go.
private final class InTheMaking: @unchecked Sendable {
    let vm = Mutex<VM?>(nil)
    private let armed = Atomic<Bool>(false), go = Atomic<Bool>(false), at = Atomic<Int>(-1), parked = Atomic<Int>(0)
    var worker: Int { at.load(ordering: .acquiring) }
    var parks: Int { parked.load(ordering: .relaxed) }
    var seam: ForeignAwaySeam {
        ForeignAwaySeam(hook: { ctx, who, point in
            guard point == AwaySeamPoint.structureMaking.rawValue else { return }
            Unmanaged<InTheMaking>.fromOpaque(ctx!).takeUnretainedValue().hold(Int(who))
        }, context: UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()))
    }

    func arm() { armed.store(true, ordering: .releasing) }
    func letGo() { go.store(true, ordering: .releasing) }

    private func hold(_ k: Int) {
        guard armed.exchange(false, ordering: .acquiringAndReleasing), let vm = vm.withLock({ $0 }) else { return }
        at.store(k, ordering: .releasing)
        let s = unsafe vm.state
        while !go.load(ordering: .acquiring) {
            // What an allocation's wait answers: a stop, a round, the epoch.
            unsafe s.pointee.safepointLock.lock()
            if unsafe s.pointee.safepoint.pointee.requested {
                unsafe parkLocked(s, s.worker(k), via: .wait)
                parked.wrappingAdd(1, ordering: .relaxed)
            }
            unsafe s.pointee.safepointLock.unlock()
            unsafe epochAdvance(s, s.worker(k))
            unsafe serviceRounds(s, s.worker(k))
            usleep(50)
        }
    }
}

private final class MakingRig {
    let img: Image, vm: VM, making = InTheMaking()
    private let driver: Oop

    /// `ownSlot` false: the pending table has no room for the workers' own
    /// slots, so the Array is held by an ordinary root.
    init(ownSlot: Bool = true, nurseryKB: Int, _ configure: (inout StartOverTestSwitches) -> Void) throws {
        var o = Headless.Options()
        o.heapMiB = 128
        o.workers = 2
        o.nurseryKB = nurseryKB
        o.verify = .stops
        var switches = ForeignTestSwitches()
        switches.awaySeam = making.seam
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: switches)
        var (vc, c) = try Headless.configs(o).get()
        configure(&vc.startOverSwitches)
        if !ownSlot { vc.pendingCapacity = 60 }
        c.onVerifyFailure = .record
        img = try Image.load(image: makingImage, config: c)
        vm = VM(image: img, config: vc)
        driver = img.om.classOop(img.classIndex(named: "Making")!)
        let vm = self.vm
        making.vm.withLock { $0 = vm }
        let base = unsafe vm.state.worker(1).pointee.foreignSpanBase
        try #require((base >= 0) == ownSlot, "the workers' own slots are not as asked for")
        vm.start()
    }

    /// The VM's own progress, or `makingBound` seconds with none.
    private func until(_ what: String, _ cond: () -> Bool) -> Bool {
        func words() -> [UInt64] { [vm.counters[.stops], vm.counters[.slices], vm.counters[.preemptions], vm.counters[.terminations]] }
        var last = words(), since = Date(), longest = 0.0
        defer { printMargin("structureMaking." + what, .quiet, value: longest, bound: makingBound) }
        while !cond() {
            let now = Date(), w = words()
            longest = Swift.max(longest, now.timeIntervalSince(since))
            if w != last { (last, since) = (w, now) }
            if now.timeIntervalSince(since) > makingBound { return cond() }
            usleep(200)
        }
        return true
    }

    func spawn(_ sel: String) throws -> Oop { try #require(vm.spawn(receiver: driver, selector: sel)) }
    func ended(_ p: Oop) -> Bool { vm.state(of: p) == .terminated }

    func text(_ p: Oop) -> String {
        if let e = vm.error(of: p) { return "error \(e)" }
        let v = vm.result(of: p)
        return vm.inspect { om in v.isObject && om.isBytes(v) ? String(decoding: om.bytes(of: v), as: UTF8.self) : "\(v)" }
    }

    func run(_ sel: String) throws -> String {
        let p = try spawn(sel)
        try #require(until(sel) { ended(p) })
        defer { vm.release(p) }
        return text(p)
    }

    /// `call` held in its making while `beside` runs to its end. Neither is
    /// released.
    func beside(_ sel: String, caller: String = "call", answers: String = "SPair 7 1.5", _ held: (VM) -> Void = { _ in }) throws -> (call: Oop, beside: Oop) {
        // Resolved, and called once by its worker's line.
        #expect(try run(caller) == answers && run(caller) == answers)
        making.arm()
        let call = try spawn(caller)
        guard until("inside", { making.worker >= 0 || ended(call) }), making.worker >= 0 else {
            making.letGo()
            throw NotInside()
        }
        let other = try spawn(sel), done = until("beside", { ended(other) })
        held(vm)
        making.letGo()
        try #require(done && until("call", { ended(call) }), "\(sel) or the call did not end")
        return (call, other)
    }
    private struct NotInside: Error {}

    func finish() {
        vm.shutdown()
        vm.destroy()
        img.destroy()
        making.vm.withLock { $0 = nil }
    }
}

#if DEBUG
private let debugBuild = true
#else
private let debugBuild = false
#endif

extension ForeignCSuites {
@Suite(.serialized) struct StructureMakingTests {
    /// The structure's class gets a third variable, or is removed (by the
    /// kernel, or by the primitive alone), in a park of the making; or the class
    /// of a structure nested in it changes, which is made after an address that
    /// reads its own class's count. No instance of the old count, or of the
    /// removed class, is placed (the class's next change would be refused for
    /// it), and the call is made again by what the classes say then. With the
    /// look left out one is, and a debug build says so for each.
    @Test(arguments: ["wider", "nested", "remove", "removeRaw"], [false, true])
    func aClassThatChangesInAParkOfTheMaking(_ change: String, _ broken: Bool) throws {
        let nested = change == "nested", removed = change.hasPrefix("remove")
        for nurseryKB in [0, 256] {
            let rig = try MakingRig(nurseryKB: nurseryKB) { $0.plannedNotLooked = broken }
            let cls = rig.img.classIndex(named: nested ? "SOne" : "SPair")!, before = rig.vm.counters[.stopVerifierFailures]
            let r = nested ? try rig.beside("widerOne", caller: "mix", answers: "SMix SOne 1.5") : try rig.beside(change)
            let answer = rig.text(r.call), changed = rig.text(r.beside), parks = rig.making.parks
            let reported = rig.vm.counters[.stopVerifierFailures] - before
            // The instances whose count is not the class's; of a removed class,
            // all: none was there when it was removed.
            let (slots, wrong): (Int, [Int]) = rig.vm.inspect { om in
                let n = om.classFormat(cls).namedSlots
                return (n, om.allInstances(of: cls).map { Int(om.count(of: $0)) }.filter { removed || $0 != n })
            }
            // Before the Processes are released: the instances are there still.
            let next = removed ? "-" : try rig.run(nested ? "widerOneStill" : "widerStill")
            let line = "structure making \(change) nursery=\(nurseryKB) broken=\(broken) parks=\(parks) change=\(changed) answer=\(answer) slots=\(slots) wrong=\(wrong) reported=\(reported) next=\(next) rounds=\(rig.vm.mostStartOverRounds)"
            print(line)
            #expect(parks >= 1 && changed == "done", "the order was not made: \(line)")
            // SMix by its plan, then SOne: two looks are left out there.
            #expect(reported == (broken && debugBuild ? (nested ? 2 : 1) : 0), "\(line)")
            if removed {
                #expect(wrong == (broken ? [2] : []), "\(line)")
                #expect(answer.contains("no C type"), "\(line)")
            } else {
                #expect(answer == (nested ? "SMix SOne 1.5" : "SPair 7 1.5") && slots == (nested ? 2 : 3), "\(line)")
                #expect(broken ? wrong == [nested ? 1 : 2] && next.contains("cannot be reshaped") : wrong.isEmpty && next == "done", "\(line)")
            }
            rig.vm.release(r.call)
            rig.vm.release(r.beside)
            rig.finish()
        }
    }

    /// `Array allInstances` in a park of the making does not answer the Array
    /// the call makes its objects in, held in the worker's own slot or by an
    /// ordinary pending root.
    @Test(arguments: [true, false], [false, true])
    func noWalkAnswersTheArrayBeingMade(_ ownSlot: Bool, _ broken: Bool) throws {
        let rig = try MakingRig(ownSlot: ownSlot, nurseryKB: 0) { $0.walkSeesAhead = broken }
        nonisolated(unsafe) var hold = Oop.none
        let r = try rig.beside("arrays") { vm in
            // The Array: of 4 slots (SPair by pointer: the instance and three
            // numbers), all nil still, among the stop's pending roots.
            hold = vm.inspect { om in
                let s = unsafe vm.state
                return unsafe (0..<s.pointee.pending.pointee.highWater).map { Oop(raw: unsafe foreignRootPeek(s, $0)) }
                    .first { o in
                        o != .none && om.classIndex(of: o) == WellKnown.array && om.count(of: o) == 4 && (0..<4).allSatisfy { om.load(o, $0) == vm.image.nilObject }
                    } ?? .none
            }
        }
        let all = rig.vm.result(of: r.beside)
        let (count, seen): (Int, Bool) = rig.vm.inspect { om in
            let n = Int(om.count(of: all))
            return (n, (0..<n).contains { om.load(all, $0) == hold })
        }
        let line = "structure making walk ownSlot=\(ownSlot) broken=\(broken) parks=\(rig.making.parks) found=\(hold != .none) arrays=\(count) seen=\(seen) answer=\(rig.text(r.call))"
        print(line)
        #expect(hold != .none && rig.making.parks >= 1 && count > 100, "the order was not made: \(line)")
        #expect(seen == broken && rig.text(r.call) == "SPair 7 1.5", "\(line)")
        rig.vm.release(r.call)
        rig.vm.release(r.beside)
        rig.finish()
    }
}
}
