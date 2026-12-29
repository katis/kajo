// Calling C, structures (docs/modules/ffi-structures.md, positions 6, 7 and
// 3): what a call with a structure holds while C has it, and that nothing
// after C can fail:
//   - a structure by pointer named by nothing but its call, and a result's
//     instance named by nothing at all, through young, full and marking
//     collections begun and ended while C holds, by 173 and by 176;
//   - the object moved by a relocation and by its nursery's collection;
//   - a change of its class refused while C holds it, and taken after;
//   - `become:` while C holds: written into what the oop then names, or
//     nowhere when that is no such object;
//   - a heap filled to its end: every call C was asked for is answered; the
//     broken variant `structureMadeAfter` calls C and then has no room;
//   - a Process terminated in the call; a saved image.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

private let probeSource = """
Class { #name : #StructHold, #superclass : #Object, #classVars : [ 'Kept' ] }

{ #category : #a }
StructHold class >> make [
\tKept := SPair new a: 1; b: 2.0; yourself.
\tFS fill: SPair new a: 0 b: 0 hold: 0.
\t^ 0
]

{ #category : #a }
StructHold class >> makeOld [
\tself make.
\tSmalltalk primGarbageCollect.
\t^ 0
]

{ #category : #a }
StructHold class >> kept [ ^ Kept ]

{ #category : #a }
StructHold class >> collect [
\tSmalltalk primGarbageCollect.
\t^ 0
]

{ #category : #a }
StructHold class >> call [
\tFS fill: Kept a: 9223372036854775807 b: 1.0e300 hold: 1.
\t^ 0
]

{ #category : #a }
StructHold class >> churn [
\t20000 timesRepeat: [Array new: 200].
\t^ 0
]

{ #category : #a }
StructHold class >> right [
\t^ (Kept a = 9223372036854775807 and: [Kept b = 1.0e300]) ifTrue: [1] ifFalse: [0]
]
"""

private let holdImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + structureClasses
        + [("FS.class.st", Array(structureBindingsSource.utf8), nil), ("StructHold.class.st", Array(probeSource.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

/// A call held in C by hand: worker 1 makes it, worker 2 does the rest.
private final class Held: @unchecked Sendable {
    let img: Image
    let vm: VM
    let cls: Oop
    private let ended = NSLock()
    private var done = false

    init(_ configure: (inout VMConfig) -> Void = { _ in }) throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 3
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary])
        let (c0, c) = try Headless.configs(o).get()
        var vc = c0
        vc.marking.markerThread = false
        vc.relocation.testSwitches.manualRelocation = true
        vc.nursery.bytes = 1 << 20
        configure(&vc)
        var oc = c
        oc.onVerifyFailure = .record
        img = try Image.load(image: holdImage, config: oc)
        vm = VM(image: img, config: vc)
        cls = img.om.classOop(img.classIndex(named: "StructHold")!)
    }

    func settle(_ worker: Int) { for _ in 0..<20_000 where vm.runOneSlice(worker: worker) {} }

    func result(_ selector: String) throws -> Oop {
        let p = try #require(vm.spawn(receiver: cls, selector: selector))
        settle(2)
        defer { vm.release(p) }
        #expect(vm.state(of: p) == .terminated, "\(selector): \(vm.error(of: p).map { "\($0)" } ?? "-")")
        return vm.result(of: p)
    }

    func start() throws -> Oop {
        let caller = try #require(vm.spawn(receiver: cls, selector: "call"))
        Thread { self.settle(1); self.ended.withLock { self.done = true } }.start()
        return caller
    }
    var isDone: Bool { ended.withLock { done } }

    func end() {
        vm.terminateAll()
        settle(1)
        #expect(img.om.counters.verifierFailures == 0)
        vm.destroy()
        img.destroy()
    }
}

private func waitUntil(_ margin: String, _ cond: () -> Bool) -> Bool {
    let t0 = Date()
    while !cond() && Date().timeIntervalSince(t0) < awayBound { usleep(300) }
    printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
    return cond()
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignStructureHoldTests {
    func spawn(_ vm: ShellVM, _ expr: String) throws -> ShellProcess {
        try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false))
    }
    func held() -> Bool { waitUntil("foreign.structure.held") { kt_holding() == 1 } }
    func ended(_ vm: ShellVM, _ p: ShellProcess) -> Bool {
        drive(vm, seconds: awayBound, margin: "foreign.structure.ended") { vm.state(of: p) == .terminated }
    }

    /// `resolved`: the call is 173's; else the binding's first, 176's.
    @Test(arguments: ["young", "full", "marking"], [true, false])
    func nothingButTheCallNamesTheObject(kind: String, resolved: Bool) throws {
        for way in ["pointer", "result", "resultPointer"] {
            let vm = try structureShell(workers: 3, markingStress: kind == "marking" ? "cycle" : "", verify: .stops)
            defer { _ = vm.close() }
            if resolved { _ = try fev(vm, "FS fill: SPair new a: 1 b: 1.0 hold: 0. FS make: 1 b: 1.0 hold: 0. FS pointer: 1 b: 1.0 hold: 0. 0") }
            _ = try fev(vm, "| s | s := SPair new. FS box at: 1 put: s; at: 2 put: ((WeakArray new: 1) at: 1 put: s; yourself). 0")
            let pending0 = vm.vm.pendingRootCount
            let big = "9223372036854775807 b: 1.0e300 hold: 1"
            let p = try spawn(vm, way == "pointer" ? "FS fill: (FS box at: 1) a: \(big). FS box at: 3 put: ((FS box at: 2) at: 1). 0"
                : way == "result" ? "FS box at: 3 put: (FS make: \(big)). 0" : "FS box at: 3 put: (FS pointer: \(big)). 0")
            try #require(held())
            let slots = vm.vm.foreignSpanSlotsHeldNow
            _ = try fev(vm, "FS box at: 1 put: nil. 0")
            let young0 = vm.vm.youngTotals.collections, cycle0 = vm.vm.markingCycleNow, stops0 = vm.vm.counters.stops
            if kind == "full" {
                _ = try fev(vm, "Smalltalk garbageCollect. Smalltalk garbageCollect. 0")
            } else {
                let t0 = Date()
                while Date().timeIntervalSince(t0) < awayBound {
                    _ = try fev(vm, "1 to: 20000 do: [:i | Array new: 100]. 0")
                    if vm.vm.youngTotals.collections &- young0 >= 2 && (kind != "marking" || vm.vm.markingCycleNow &- cycle0 >= 2) { break }
                }
            }
            let young = vm.vm.youngTotals.collections &- young0, cycles = vm.vm.markingCycleNow &- cycle0, stops = vm.vm.counters.stops &- stops0
            let still = kt_holding()
            kt_release()
            #expect(ended(vm, p))
            vm.release(p)
            let got = try fev(vm, "| s | s := FS box at: 3. s isNil ifTrue: [#gone] ifFalse: [{s class name. s a. s b}]")
            print("foreign structures held kind=\(kind) resolved=\(resolved) way=\(way) young=\(young) cycles=\(cycles) stops=\(stops) heldThrough=\(still) slots=\(slots)->\(vm.vm.foreignSpanSlotsHeldNow) got=\(got)")
            #expect(still == 1)
            switch kind {
            case "young": #expect(young >= 2)
            case "full": #expect(stops >= 2)
            default: #expect(young >= 2 && cycles >= 2)
            }
            #expect(got == "#(#SPair 9223372036854775807 1.0e300)", "\(got)")
            #expect(slots == 1 && vm.vm.foreignSpanSlotsHeldNow == 0)
            #expect(vm.vm.counters[.stopVerifierFailures] == 0)
            if resolved { #expect(vm.vm.pendingRootCount == pending0) }
        }
    }

    /// The object's body moves while C holds the call: an old one by a
    /// relocation's steps, a young one by its nursery's collection.
    @Test(arguments: [true, false]) func theObjectMoves(relocated: Bool) throws {
        let t = try Held()
        defer { t.end() }
        _ = try t.result(relocated ? "makeOld" : "make")
        let kept = try t.result("kept"), om = t.img.om
        #expect((om.headerWord(kept.raw) & Header.youngBit == 0) == relocated)
        @Sendable func state() -> UInt64 { unsafe om.stateWordAtomic(kept.raw).pointee.load(ordering: .relaxed) }
        let before = state()
        let caller = try t.start()
        try #require(held())
        if relocated {
            let step = try #require(t.vm.stepBegin(kept), "the relocation's CAS failed")
            t.vm.stepCopy(step)
            t.vm.stepSwitch(step)
            kt_release()
        } else {
            // The collection copies the body and then waits for worker 1's
            // epoch word: C is released once the entry names the new body.
            Thread {
                _ = waitUntil("foreign.structure.moved") { state() != before && state() & EntryState.relocatingBit == 0 }
                kt_release()
            }.start()
            _ = try t.result("churn")
        }
        #expect(waitUntil("foreign.structure.done") { t.isDone })
        #expect(t.vm.state(of: caller) == .terminated)
        t.vm.release(caller)
        let right = try t.result("right"), moved = state() != before
        print("foreign structures moved relocated=\(relocated) moved=\(moved) right=\(right.smallIntegerValue)")
        #expect(moved && right.smallIntegerValue == 1)
    }

    /// A number made ahead of the call, old by a collection while C holds it,
    /// is being relocated when C returns: its body is copied and its entry not
    /// switched yet. The value C wrote is stored so that the switch does not
    /// lose it; stored raw it goes into the body that is left. No walk answers
    /// the Array of what was made ahead meanwhile.
    @Test(arguments: [false, true]) func aNumberMadeAheadMovesWhileCHolds(raw: Bool) throws {
        let most = 10
        for round in 1...most {
            let t = try Held { $0.startOverSwitches.aheadStoredRaw = raw }
            _ = try t.result("make")
            let caller = try t.start(), om = t.img.om
            try #require(held())
            _ = try t.result("collect")
            let state = unsafe t.vm.state, slot = unsafe state.worker(1).pointee.foreignSpanBase + foreignSpanSlots
            // `a` is past the SmallIntegers: the first object made ahead.
            let (number, hidden): (Oop, Bool) = t.vm.inspect { om in
                let hold = Oop(raw: unsafe foreignRootPeek(state, slot))
                return (om.load(hold, 0), unsafe pendingBuildingObjects(state).contains(hold.raw))
            }
            #expect(om.headerWord(number.raw) & Header.youngBit == 0 && hidden)
            let step = try #require(t.vm.stepBegin(number), "the relocation's CAS failed")
            t.vm.stepCopy(step)
            kt_release()
            // The raw store does not wait for the switch and the call ends; the
            // checked one waits, after the door.
            #expect(waitUntil("foreign.structure.number") {
                t.isDone || AwayWord.state(unsafe state.shared(1).pointee.away.load(ordering: .relaxed)) == AwayWord.inside
            })
            // `storesRedone` is a plain word of worker 1's: read in a stop it
            // would wait for the spin that waits for this thread. So the
            // checked store is given time, and a round it did not use is void.
            if raw { #expect(waitUntil("foreign.structure.number.done") { t.isDone }) } else { usleep(useconds_t(1000 * round)) }
            t.vm.stepSwitch(step)
            #expect(waitUntil("foreign.structure.done") { t.isDone })
            #expect(t.vm.state(of: caller) == .terminated)
            t.vm.release(caller)
            let right = try t.result("right").smallIntegerValue
            let redone = t.vm.inspect { _ in unsafe state.worker(1).pointee.relocation.storesRedone }
            t.end()
            print("foreign structures number moved raw=\(raw) round=\(round) storesRedone=\(redone) right=\(right)")
            if !raw && redone == 0 { continue }  // the switch came before the store
            #expect(right == (raw ? 0 : 1))
            return
        }
        Issue.record("the order was not made in \(most) rounds: no store met the copy")
    }

    /// The class of a structure C will write into is not changed: refused
    /// with the reason, by pointer and as a result, and taken once C
    /// returned; one that is only read by value is. A change C's call does
    /// not stop, of types alone, leaves the call its own layout. The broken
    /// variant (`heldNotRefused`): the change is made, and C's values, which
    /// fit no longer, go nowhere.
    @Test func aChangeOfTheClassWaitsForC() throws {
        func wider(_ name: String, _ fields: [String]) -> String {
            String(decoding: structureSource(name, fields).1, as: UTF8.self).replacingOccurrences(of: "'", with: "''")
        }
        let pair = wider("SPair", ["a <Int64>", "b <Double>", "c <Int8>"])
        for (call, result) in [("| s | s := SPair new. FS box at: 1 put: s. FS fill: s a: 7 b: 1.5 hold: 1. FS box at: 1 put: {s a. s b}. 0", "#(7 1.5)"),
                               ("| s | s := FS make: 7 b: 1.5 hold: 1. FS box at: 1 put: {s a. s b}. 0", "#(7 1.5)"),
                               ("| s | s := FS pointer: 7 b: 1.5 hold: 1. FS box at: 1 put: {s a. s b}. 0", "#(7 1.5)")] {
            let vm = try structureShell(workers: 3)
            defer { _ = vm.close() }
            let p = try spawn(vm, call)
            try #require(held())
            let during = try fev(vm, "Smalltalk readTonel: '\(pair)'. 0")
            let sizeDuring = try fev(vm, "SPair instSize"), other = try fev(vm, "(FS sum: (SPair new a: 1; b: 2.0; yourself))")
            // The types alone: Int64 to UInt64, no reshape.
            let types = try fev(vm, "Smalltalk readTonel: '\(wider("SPair", ["a <UInt64>", "b <Double>"]))'. 0")
            kt_release()
            #expect(ended(vm, p))
            vm.release(p)
            let after = try fev(vm, "FS box at: 1"), then = try fev(vm, "Smalltalk readTonel: '\(pair)'. SPair instSize")
            print("foreign structures reshape during=\(during) size=\(sizeDuring) other=\(other) types=\(types) after=\(after) then=\(then)")
            #expect(during.contains("C holds an instance in a call of kts_pair_"), "\(during)")
            #expect(sizeDuring == "2" && other == "3.0" && types == "0" && after == result && then == "3")
        }
        // By value: C has its bytes, the class may change.
        let vm = try structureShell(workers: 3)
        defer { _ = vm.close() }
        let p = try spawn(vm, "FS box at: 1 put: (FS bufferSum: SBuffer new hold: 1). 0")
        try #require(held())
        let during = try fev(vm, "Smalltalk readTonel: '\(wider("SBuffer", ["p <ExternalAddress>", "n <Int64>", "more <Int8>"]))'. SBuffer instSize")
        kt_release()
        #expect(ended(vm, p))
        vm.release(p)
        #expect(during == "3", "\(during)")
        #expect(try fev(vm, "FS box at: 1") == "0")
        // The broken variant.
        var sw = ForeignTestSwitches()
        sw.heldNotRefused = true
        let broken = try structureShell(sw, workers: 3)
        defer { _ = broken.close() }
        let q = try spawn(broken, "FS box at: 1 put: SPair new. FS fill: (FS box at: 1) a: 7 b: 1.5 hold: 1. 0")
        try #require(held())
        let made = try fev(broken, "Smalltalk readTonel: '\(pair)'. 0")
        kt_release()
        #expect(ended(broken, q))
        broken.release(q)
        let lost = try fev(broken, "{(FS box at: 1) a. (FS box at: 1) b}")
        print("foreign structures reshape broken: made=\(made) lost=\(lost)")
        #expect(made == "0" && lost == "#(0 0.0)")
    }

    /// `become:` of the object C will write into: what the oop names then
    /// gets C's values when it is such a structure, and nothing is written
    /// when it is not, or when it was made read-only.
    @Test func becomeWhileCHolds() throws {
        for (what, act, want) in [("alike", "s become: (FS box at: 2)", "#(7 7 #SPair)"), ("another", "s become: (FS box at: 3)", "#(0 5 #Array)"),
                                  ("readOnly", "s beReadOnly", "#(0 0 #SPair)")] {
            let vm = try structureShell(workers: 3)
            defer { _ = vm.close() }
            _ = try fev(vm, "FS box at: 1 put: SPair new; at: 2 put: SPair new; at: 3 put: (Array with: 5 with: 6). 0")
            let p = try spawn(vm, "FS fill: (FS box at: 1) a: 7 b: 1.5 hold: 1. 0")
            try #require(held())
            _ = try fev(vm, "| s | s := FS box at: 1. \(act). 0")
            kt_release()
            #expect(ended(vm, p))
            let failure = vm.failure(of: p)
            vm.release(p)
            let got = try fev(vm, "| s | s := FS box at: 1. {(s instVarAt: 1) = 7 ifTrue: [7] ifFalse: [0]. s isArray ifTrue: [s first] ifFalse: [s a]. s class name}")
            print("foreign structures become \(what): \(got) failure=\(failure ?? "-")")
            #expect(got == want && failure == nil, "\(what): \(got)")
        }
    }

    /// A heap filled to its end (with no nursery, so its end is one): large byte objects until none fits, then
    /// calls whose answers are all kept, until the Process ends for want of
    /// memory. C counts its calls and the program, in C, each answer it
    /// kept: as many, so no call was made whose answer had no room. The
    /// broken variant makes the instance after C: the last call has none.
    @Test(.weeklyUnderSanitizer("ForeignStructureHoldTests.atTheHeapsEnd"), arguments: [false, true])
    func atTheHeapsEndNoCallIsMadeInVain(madeAfter: Bool) throws {
        let bodyClock = BodyClock("ForeignStructureHoldTests.atTheHeapsEndNoCallIsMadeInVain.\(madeAfter)"); defer { bodyClock.end() }
        // The last: by pointer, both fields written back as new objects,
        // into structures that were there before the heap was filled.
        for (before, call) in [("0", "all at: i put: (FS make: i b: 1.0 hold: 0)"),
                               ("0", "all at: i put: (FS pointer: 9223372036854775807 b: 1.0e300 hold: 0)"),
                               ("1 to: all size do: [:i | all at: i put: SPair new]", "FS fill: (all at: i) a: 9223372036854775807 b: 1.0e300 hold: 0")] {
            var sw = ForeignTestSwitches()
            sw.structureMadeAfter = madeAfter
            let vm = try structureShell(sw, heapMiB: 48, nurseryKB: 0)
            defer { _ = vm.close() }
            _ = try fev(vm, "FS make: 1 b: 1.0 hold: 0. FS pointer: 1 b: 1.0 hold: 0. FS fill: SPair new a: 1 b: 1.0 hold: 0. FS keep. 0")
            kts_calls_reset()
            let p = try spawn(vm, """
            | all size fill | all := Array new: 200000. fill := Array new: 10000. size := 1048576.
            FS box at: 1 put: all; at: 2 put: fill.
            \(before).
            1 to: 10000 do: [:i | [size >= 40000 and: [(fill at: i) isNil]] whileTrue: [
                [fill at: i put: (ByteArray new: size)] on: Error do: [:e | size := size // 2]]].
            1 to: all size do: [:i | \(call). FS keep]. #whole
            """)
            #expect(ended(vm, p))
            let failure = vm.failure(of: p) ?? "-", calls = kts_calls(), kept = kts_kept()
            vm.release(p)
            print("foreign structures heap end madeAfter=\(madeAfter) calls=\(calls) kept=\(kept) failure=\(failure.prefix(80))")
            #expect(failure.contains("outOfMemory"), "\(failure)")
            #expect(calls > 100, "the heap was full before the calls")
            #expect(calls == (madeAfter ? kept + 1 : kept), "C was called \(calls) times and \(kept) answers kept")
        }
    }

    /// The same held rather than filled: with every allocation after C
    /// failing (`answerFails`), a structure's answer is whole, and so are
    /// the fields written back by pointer (that call's own plain answer then
    /// has no room, and the Process ends after they are written); made after
    /// C (the broken variant) the Process ends with C called once, nothing
    /// answered and no value written.
    @Test func withNoRoomAfterCTheAnswerIsWhole() throws {
        for madeAfter in [false, true] {
            var sw = ForeignTestSwitches()
            sw.answerFails = true
            sw.structureMadeAfter = madeAfter
            let vm = try structureShell(sw)
            defer { _ = vm.close() }
            kts_calls_reset()
            let p = try spawn(vm, "| s | s := FS make: 9223372036854775807 b: 1.0e300 hold: 0. (s a = 9223372036854775807 and: [s b = 1.0e300]) ifTrue: [1] ifFalse: [2]")
            #expect(ended(vm, p))
            let failure = vm.failure(of: p) ?? "-", answer = vm.result(of: p)
            vm.release(p)
            print("foreign structures no room madeAfter=\(madeAfter) calls=\(kts_calls()) answer=\(String(describing: answer)) failure=\(failure.prefix(60))")
            #expect(kts_calls() == 1)
            if madeAfter { #expect(failure.contains("outOfMemory")) } else { #expect(failure == "-" && answer == .int(1)) }
            kts_calls_reset()
            let q = try spawn(vm, "FS box at: 1 put: SPair new. FS fill: (FS box at: 1) a: 9223372036854775807 b: 1.0e300 hold: 0. 0")
            #expect(ended(vm, q))
            let ends = vm.failure(of: q) ?? "-"
            vm.release(q)
            let fields = try fev(vm, "{(FS box at: 1) a. (FS box at: 1) b}")
            print("foreign structures no room by pointer madeAfter=\(madeAfter) calls=\(kts_calls()) fields=\(fields) failure=\(ends.prefix(60))")
            #expect(kts_calls() == 1 && ends.contains("outOfMemory"))
            #expect(fields == (madeAfter ? "#(nil nil)" : "#(9223372036854775807 1.0e300)"))
        }
    }

    /// A Process terminated while C holds its call: it ends when C returns,
    /// the fields written back first, and nothing stays held.
    @Test func aProcessTerminatedInTheCall() throws {
        let vm = try structureShell(workers: 3, verify: .stops)
        defer { _ = vm.close() }
        _ = try fev(vm, "FS box at: 1 put: SPair new. FS fill: (FS box at: 1) a: 0 b: 0 hold: 0. 0")
        let pending0 = vm.vm.pendingRootCount
        let p = try spawn(vm, "FS box at: 3 put: ProcessorScheduler activeProcess. FS fill: (FS box at: 1) a: 7 b: 1.5 hold: 1. FS box at: 4 put: #after. 0")
        try #require(held())
        #expect(try fev(vm, "(FS box at: 3) terminate") == "false")
        kt_release()
        #expect(ended(vm, p))
        vm.release(p)
        _ = try fev(vm, "FS box at: 3 put: nil. Smalltalk garbageCollect. 0")
        #expect(try fev(vm, "{(FS box at: 1) a. (FS box at: 1) b. FS box at: 4}") == "#(7 1.5 nil)")
        #expect(vm.vm.foreignSpanSlotsHeldNow == 0 && vm.vm.pendingRootCount == pending0 && vm.vm.counters[.stopVerifierFailures] == 0)
    }

    /// An image saved with structures in it and their bindings resolved: in
    /// the next launch the objects are what they were, the bindings are
    /// resolved again from the layouts the image keeps, and call.
    @Test func aSavedImageCalls() throws {
        let saved: [UInt8]
        do {
            let vm = try structureShell(keep: 1)
            defer { _ = vm.close() }
            _ = try fev(vm, "| d | d := FS deepEcho: (SDeep new x: 0.5; yourself). d o in a: 9223372036854775807. FS box at: 1 put: d; at: 2 put: (FS make: 7 b: 1.5 hold: 0). FS sum: (FS box at: 2)")
            _ = try fev(vm, "Smalltalk snapshot: nil. 0")
            saved = try #require(vm.takeSavedImages().first)
        }
        let vm = try structureShell(image: saved)
        defer { _ = vm.close() }
        #expect(try fev(vm, "(FS deepEcho: (FS box at: 1)) asArray") == "#(0 9223372036854775807 0 0 0.5)")
        #expect(try fev(vm, "| s | s := FS box at: 2. FS fill: s a: s a + 1 b: 2.5 hold: 0. {s a. s b. FS sum: s}") == "#(8 2.5 10.5)")
    }
}
}
