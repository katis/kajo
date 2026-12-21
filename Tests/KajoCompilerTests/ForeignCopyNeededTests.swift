// Calling C, part 2, step 0 b (docs/modules/ffi-buffers.md): the state that
// needs the copy, held rather than hoped for. A call holds a buffer in C
// (`kt_hold_fill`) while the buffer moves: an old ByteArray of 16 000 bytes
// (old at birth, in an ordinary block) moved by the relocation's steps, and
// a young one of another worker's nursery copied by that worker's own
// collection. C then writes every byte. The product copied the buffer into
// C memory and back, so the bytes are in the object after the call; the
// broken variant `heapPointerPassed` hands C the body's address in the
// heap, and C's writes go to the body the object left: lost. Neither form
// damages memory: the old body stays until the calling worker's epoch word
// passes, which its blocking region keeps, so both run in the suite.
//
// The VM is driven by hand (no worker threads): worker 1 runs the call on
// a thread of the test's, worker 2 the buffer's owner on the test's own.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

private let holdProbeSource = """
"Calling C, part 2, step 0 b: a buffer held in C while it moves."
Class {
\t#name : #HoldProbe,
\t#superclass : #Object,
\t#classVars : [
\t\t'Buf'
\t]
}

{ #category : #lib }
HoldProbe class >> library [
\t<library: 'kajo-test'>
]

{ #category : #calls }
HoldProbe class >> fill: b <InOutBytes> n: n <UInt32> seed: s <UInt8> hold: h <UInt32> ^<Void> [
\t<cfunction: 'kt_hold_fill'>
]

{ #category : #probing }
HoldProbe class >> make: n [
\tBuf := ByteArray new: n.
\t1 to: n do: [:i | Buf at: i put: (2 + i - 1) \\\\ 256].
\t^ 0
]

{ #category : #probing }
HoldProbe class >> warm [
\tself fill: (ByteArray new: 4) n: 4 seed: 9 hold: 0.
\t^ 0
]

{ #category : #probing }
HoldProbe class >> call [
\tself fill: Buf n: Buf size seed: 3 hold: 1.
\t^ 0
]

{ #category : #probing }
HoldProbe class >> buf [
\t^ Buf
]

{ #category : #probing }
HoldProbe class >> churn: n [
\tn timesRepeat: [Array new: 200].
\t^ 0
]

{ #category : #probing }
HoldProbe class >> wrong [
\t| bad |
\tbad := 0.
\t1 to: Buf size do: [:i | (Buf at: i) = ((3 + i - 1) \\\\ 256) ifFalse: [bad := bad + 1]].
\t^ bad
]
"""

private let holdImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + [("HoldProbe.class.st", Array(holdProbeSource.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

private final class HeldCall: @unchecked Sendable {
    let img: Image
    let vm: VM
    let cls: Oop

    init(_ switches: ForeignTestSwitches) throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 3
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: switches)
        let (c0, c) = try Headless.configs(o).get()
        var vc = c0
        vc.marking.markerThread = false
        vc.relocation.testSwitches.manualRelocation = true
        vc.nursery.bytes = 1 << 20
        var oc = c
        oc.onVerifyFailure = .record
        img = try Image.load(image: holdImage, config: oc)
        vm = VM(image: img, config: vc)
        cls = img.om.classOop(img.classIndex(named: "HoldProbe")!)
    }

    func spawn(_ selector: String, _ args: [Oop] = []) throws -> Oop {
        try #require(vm.spawn(receiver: cls, selector: selector, arguments: args))
    }

    /// Run slices on `worker` until nothing is ready there (bounded).
    func settle(_ worker: Int) {
        for _ in 0..<20_000 where vm.runOneSlice(worker: worker) {}
    }

    /// `HoldProbe selector` run to its end on `worker`: its SmallInteger answer.
    func answer(_ selector: String, _ args: [Oop] = [], worker: Int = 2) throws -> Int64? {
        let p = try spawn(selector, args)
        settle(worker)
        defer { vm.release(p) }
        #expect(vm.state(of: p) == .terminated, "\(selector) did not end: \(vm.error(of: p).map { "\($0)" } ?? "-")")
        let v = vm.result(of: p)
        return v.isSmallInteger ? v.smallIntegerValue : nil
    }

    func end() {
        vm.terminateAll()
        settle(1)
        #expect(img.om.counters.verifierFailures == 0)
        vm.destroy()
        img.destroy()
    }
}

private final class DoneFlag: @unchecked Sendable {
    private let flag = Mutex(false)
    func set() { flag.withLock { $0 = true } }
    var isSet: Bool { flag.withLock { $0 } }
}

enum HeldMove: String, CaseIterable, Sendable { case relocated, collected }

/// One held call whose buffer moves while C holds it: the bytes C wrote
/// that the object has after the call, and whether the body moved.
private func heldCall(_ move: HeldMove, broken: Bool, directForAny: Bool = false) throws -> (wrong: Int64?, moved: Bool, line: String) {
    var sw = ForeignTestSwitches()
    sw.heapPointerPassed = broken
    sw.directForAny = directForAny
    let t = try HeldCall(sw)
    defer { t.end() }
    #expect(try t.answer("warm") == 0)
    let size: Int64 = move == .relocated ? 16_000 : 1000
    #expect(try t.answer("make:", [Oop(smallInteger: size)], worker: 2) == 0)
    // The buffer, held by the Process's result (a root) for the test.
    let holder = try t.spawn("buf")
    t.settle(2)
    let buf = t.vm.result(of: holder)
    let om = t.img.om
    let young = om.headerWord(buf.raw) & Header.youngBit != 0
    #expect(young == (move == .collected), "the buffer of \(size) bytes is young: \(young)")
    let before = om.stateWordAtomic(buf.raw).pointee.load(ordering: .relaxed)
    // The call, on worker 1, from a thread of the test's: held in C.
    let caller = try t.spawn("call")
    let callDone = DoneFlag()
    let th = Thread {
        t.settle(1)
        callDone.set()
    }
    th.start()
    let bound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
    let t0 = Date()
    while kt_holding() == 0 && Date().timeIntervalSince(t0) < bound { usleep(200) }
    printLargestMargin("foreign.copyNeeded.held", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
    try #require(kt_holding() == 1, "the call was not held within \(bound) s")
    switch move {
    case .relocated:
        let step = try #require(t.vm.stepBegin(buf), "the relocation's CAS failed")
        t.vm.stepCopy(step)
        t.vm.stepSwitch(step)
        kt_release()
    case .collected:
        // Worker 2, the buffer's owner, allocates until its nursery is
        // collected. The collection copies the buffer and then waits for
        // worker 1's epoch word, which the call's blocking region keeps: a
        // watcher releases C once the entry names the new body.
        let watcher = Thread {
            let w0 = Date()
            while Date().timeIntervalSince(w0) < bound {
                let now = om.stateWordAtomic(buf.raw).pointee.load(ordering: .relaxed)
                if now != before && now & EntryState.relocatingBit == 0 { break }
                usleep(100)
            }
            kt_release()
        }
        watcher.start()
        #expect(try t.answer("churn:", [Oop(smallInteger: 20_000)], worker: 2) == 0)
    }
    let t1 = Date()
    while !callDone.isSet && Date().timeIntervalSince(t1) < bound { usleep(200) }
    printLargestMargin("foreign.copyNeeded.ended", .deadline, value: Date().timeIntervalSince(t1), bound: bound)
    try #require(callDone.isSet, "the call did not end")
    #expect(t.vm.state(of: caller) == .terminated, "\(t.vm.error(of: caller).map { "\($0)" } ?? "-")")
    t.vm.release(caller)
    let after = om.stateWordAtomic(buf.raw).pointee.load(ordering: .relaxed)
    let found = kt_hold_fill_found()
    let wrong = try t.answer("wrong", worker: 2)
    t.vm.release(holder)
    let line = "foreign copy-needed move=\(move) broken=\(broken) directForAny=\(directForAny) size=\(size) moved=\(after != before) cFound=\(found) wrong=\(wrong.map(String.init) ?? "nil")"
    print(line)
    return (wrong, after != before, line)
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignCopyNeededTests {
    /// The product: C's bytes are in the object after the call, though the
    /// object moved while C held its copy; C found the bytes Kajo had put.
    @Test(arguments: HeldMove.allCases)
    func aBufferThatMovesDuringTheCallGetsCsBytes(_ move: HeldMove) throws {
        let bodyClock = BodyClock("ForeignCopyNeededTests.aBufferThatMovesDuringTheCallGetsCsBytes.\(move)"); defer { bodyClock.end() }
        let r = try heldCall(move, broken: false)
        #expect(r.moved, Comment(rawValue: r.line))
        #expect(r.wrong == 0, Comment(rawValue: r.line))
    }

    /// The broken variant `heapPointerPassed`: C writes where the body was,
    /// and the object, moved, has none of it.
    @Test(.plainGatesOnly("ForeignCopyNeededTests.brokenVariants"), arguments: HeldMove.allCases)
    func withTheHeapPointerPassedCsWritesAreLost(_ move: HeldMove) throws {
        let r = try heldCall(move, broken: true)
        #expect(r.moved, Comment(rawValue: r.line))
        #expect((r.wrong ?? 0) > 0, "the broken variant lost nothing: \(r.line)")
    }

    /// Part 3's rule broken (`directForAny`): a short object passed where it
    /// lies, as only a run may be, loses C's writes the same way.
    @Test(.plainGatesOnly("ForeignCopyNeededTests.brokenVariants"), arguments: HeldMove.allCases)
    func withAShortObjectPassedWhereItLiesCsWritesAreLost(_ move: HeldMove) throws {
        let r = try heldCall(move, broken: false, directForAny: true)
        #expect(r.moved, Comment(rawValue: r.line))
        #expect((r.wrong ?? 0) > 0, "the broken variant lost nothing: \(r.line)")
    }
}
}
