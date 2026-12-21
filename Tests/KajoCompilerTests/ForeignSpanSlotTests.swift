// Calling C, part 4c's follow-up (docs/modules/ffi-views-errno.md, "The
// follow-up as built", part 3): a span's object is held for its call in one
// of the calling worker's own pending-root slots, stored before the call
// goes away and cleared after its door, with no lock. Each test holds C in
// the call (the tests' gate functions) while another Process acts:
//   - the object the span named is alive and gets the bytes when the span's
//     slot is stored into during the call, with a young collection, a full
//     collection and a marking cycle each begun and ended while C holds;
//   - a call with more spans than the worker's slots holds the rest by
//     ordinary pending roots, and every part gets its bytes;
//   - a Process terminated in a call with a span ends after it, its slot 0;
//   - a VM closed with a span's call left in C counts the span as a pending
//     root, as the lock's root was (the close reads what it read);
//   - after a call the worker's slots are 0, and the stop verifier fails
//     when one is not (the broken variant `spanSlotKept`).
// Interpreted and under the hot JIT; the lock-free way and the mutex way.
// The broken variant of holding (`spanNotRooted`) stays by hand
// (ForeignSpanTests.theObjectNotHeldByHand).

import Foundation
import Testing
import ForeignTestFunctions
import KajoAOT
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

func slotShell(_ switches: ForeignTestSwitches = ForeignTestSwitches(), hot: Bool, workers: Int = 3, markingStress: String = "",
               verify: VerificationLevel? = nil) throws -> ShellVM {
    var o = Headless.Options()
    o.heapMiB = 256
    o.workers = workers
    o.markingStress = markingStress
    if let verify { o.verify = verify }
    o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: switches)
    if hot {
        switch JitSetups.make(mode: "hot", image: spanImage, environment: jitServeSettings, library: checkoutLowerLibrary) {
        case .success(let setup): setup.apply(to: &o)
        case .failure(let f): throw ShellError.options("the hot JIT's set-up: \(f.word)")
        }
    }
    let vm = try ShellVM(image: spanImage, options: o, callbacks: TestShell().callbacks)
    vm.start()
    return vm
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignSpanSlotTests {
    func spawnRaw(_ vm: ShellVM, _ expr: String) throws -> ShellProcess {
        try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false))
    }

    func held(_ margin: String) -> Bool {
        let t0 = Date()
        while kt_holding() == 0 && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
        printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
        return kt_holding() == 1
    }

    /// The span's slot is stored into during the held call (the old object
    /// then held by nothing but the call and a weak slot), and while C
    /// holds a collection of the kind asked for begins and ends; the object
    /// is alive throughout and the bytes go back into it; the worker's slot
    /// held it (1 during the call) and is 0 after.
    @Test(arguments: ["young", "full", "marking"].flatMap { k in [(k, false, false), (k, true, false), (k, false, true), (k, true, true)] })
    func aSpansObjectSurvivesACollectionInTheCall(kind: String, hot: Bool, mutexWay: Bool) throws {
        let bodyClock = BodyClock("ForeignSpanSlotTests.aSpansObjectSurvivesACollectionInTheCall.\(kind).\(hot).\(mutexWay)"); defer { bodyClock.end() }
        var sw = ForeignTestSwitches()
        sw.awayMutexWay = mutexWay
        let vm = try slotShell(sw, hot: hot, markingStress: kind == "marking" ? "cycle" : "")
        defer { _ = vm.close() }
        _ = try fev(vm, """
        | b w | b := ByteArray new: 16. w := WeakArray new: 1. w at: 1 put: b.
        FT box at: 2 put: (ByteSpan on: b from: 4 size: 5); at: 3 put: w. 0
        """)
        // The binding resolved first (its first call runs the method's body,
        // which holds each argument by an ordinary root through 176).
        _ = try fev(vm, "FT holdFill: (ByteArray new: 4) n: 0 seed: 0 hold: 0. 0")
        let pending0 = vm.vm.pendingRootCount
        let p = try spawnRaw(vm, "FT holdFill: (FT box at: 2) n: 5 seed: 7 hold: 1. FT box at: 4 put: ((FT box at: 3) at: 1). 0")
        try #require(held("foreign.spanSlot.collect.held"))
        let slotsDuring = vm.vm.foreignSpanSlotsHeldNow
        let pendingDuring = vm.vm.pendingRootCount
        let young0 = vm.vm.youngTotals.collections, cycle0 = vm.vm.markingCycleNow, stops0 = vm.vm.counters.stops
        _ = try fev(vm, "(FT box at: 2) instVarAt: 1 put: (ByteArray new: 16). 0")
        switch kind {
        case "full":
            _ = try fev(vm, "Smalltalk garbageCollect. Smalltalk garbageCollect. 0")
        default:
            // Allocate until two young collections (and, under the marking
            // stress, two marking cycles: one begun and ended, the next
            // begun) came while C held, bounded.
            let t0 = Date()
            while Date().timeIntervalSince(t0) < awayBound {
                _ = try fev(vm, "1 to: 20000 do: [:i | Array new: 100]. 0")
                if vm.vm.youngTotals.collections &- young0 >= 2 && (kind != "marking" || vm.vm.markingCycleNow &- cycle0 >= 2) { break }
            }
        }
        let young = vm.vm.youngTotals.collections &- young0, cycles = vm.vm.markingCycleNow &- cycle0, stops = vm.vm.counters.stops &- stops0
        let gone = try fev(vm, "((FT box at: 3) at: 1) isNil")
        let stillHeld = kt_holding()
        kt_release()
        #expect(drive(vm, seconds: awayBound, margin: "foreign.spanSlot.collect.end") { vm.state(of: p) == .terminated })
        vm.release(p)
        let bytes = try fev(vm, "| b | b := FT box at: 4. b isNil ifTrue: ['gone'] ifFalse: [b asArray]")
        let slotsAfter = vm.vm.foreignSpanSlotsHeldNow
        print("foreign span slot collect kind=\(kind) hot=\(hot) mutexWay=\(mutexWay) young=\(young) cycles=\(cycles) stops=\(stops) gone=\(gone) heldThrough=\(stillHeld) slotsDuring=\(slotsDuring) slotsAfter=\(slotsAfter) pending=\(pending0)/\(pendingDuring)/\(vm.vm.pendingRootCount) bytes=\(bytes)")
        #expect(stillHeld == 1, "C was not holding the call while the collections ran")
        switch kind {
        case "young": #expect(young >= 2)
        case "full": #expect(stops >= 2)
        default: #expect(young >= 2 && cycles >= 2)
        }
        #expect(gone == "false", "the object was let go of during the call")
        #expect(bytes == "#(0 0 0 7 8 9 10 11 0 0 0 0 0 0 0 0)", Comment(rawValue: bytes))
        #expect(slotsDuring == 1, "the span was not held in the worker's own slot")
        #expect(pendingDuring == pending0 + 1, "the pending count did not read the span held in C")
        #expect(slotsAfter == 0)
        #expect(vm.vm.pendingRootCount == pending0)
    }

    /// Five spans in one call, more than a worker's four slots: four in the
    /// worker's own slots and the fifth an ordinary pending root, every
    /// part gets its bytes, the counts read during the held call and after.
    @Test(arguments: [false, true], [false, true])
    func moreSpansThanSlotsTakeOrdinaryRoots(hot: Bool, mutexWay: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.awayMutexWay = mutexWay
        let vm = try slotShell(sw, hot: hot)
        defer { _ = vm.close() }
        _ = try fev(vm, """
        | s | s := (1 to: 5) collect: [:k | ByteSpan on: (ByteArray new: 8 withAll: k) from: 3 size: 4].
        FT box at: 2 put: s. 0
        """)
        _ = try fev(vm, "| b | b := ByteArray new: 1. FT add5: b b: b c: b d: b e: b n: 0 k: 0 hold: 0. 0")
        let pending0 = vm.vm.pendingRootCount
        let p = try spawnRaw(vm, "| s | s := FT box at: 2. FT add5: (s at: 1) b: (s at: 2) c: (s at: 3) d: (s at: 4) e: (s at: 5) n: 4 k: 10 hold: 1. 0")
        try #require(held("foreign.spanSlot.five.held"))
        let slotsDuring = vm.vm.foreignSpanSlotsHeldNow, pendingDuring = vm.vm.pendingRootCount
        kt_release()
        #expect(drive(vm, seconds: awayBound, margin: "foreign.spanSlot.five.end") { vm.state(of: p) == .terminated })
        vm.release(p)
        let r = try fev(vm, "((FT box at: 2) collect: [:x | x bytes asArray]) asArray")
        print("foreign span slot five hot=\(hot) mutexWay=\(mutexWay) slotsDuring=\(slotsDuring) pending=\(pending0)/\(pendingDuring)/\(vm.vm.pendingRootCount) slotsAfter=\(vm.vm.foreignSpanSlotsHeldNow) r=\(r)")
        #expect(slotsDuring == 4)
        #expect(pendingDuring == pending0 + 5)
        #expect(vm.vm.pendingRootCount == pending0)
        #expect(vm.vm.foreignSpanSlotsHeldNow == 0)
        #expect(r == "#(#(1 1 11 11 11 11 1 1) #(2 2 12 12 12 12 2 2) #(3 3 13 13 13 13 3 3) #(4 4 14 14 14 14 4 4) #(5 5 15 15 15 15 5 5))", Comment(rawValue: r))
    }

    /// A Process terminated while C holds its call with a span: `terminate`
    /// answers false (part 3), the Process ends when C returns, the bytes
    /// went back first and the worker's slot is 0.
    @Test(arguments: [false, true])
    func aProcessTerminatedInASpansCallEndsWithItsSlotCleared(mutexWay: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.awayMutexWay = mutexWay
        let vm = try slotShell(sw, hot: false)
        defer { _ = vm.close() }
        _ = try fev(vm, "FT box at: 2 put: (ByteArray new: 8); at: 3 put: nil; at: 4 put: nil. 0")
        let p = try spawnRaw(vm, "FT box at: 3 put: ProcessorScheduler activeProcess. FT holdFill: (ByteSpan on: (FT box at: 2) from: 2 size: 3) n: 3 seed: 4 hold: 1. FT box at: 4 put: #after. 0")
        try #require(held("foreign.spanSlot.terminate.held"))
        let answer = try fev(vm, "(FT box at: 3) terminate")
        kt_release()
        #expect(drive(vm, seconds: awayBound, margin: "foreign.spanSlot.terminate.end") { vm.state(of: p) == .terminated })
        vm.release(p)
        let r = try fev(vm, "{(FT box at: 2) asArray. FT box at: 4}")
        print("foreign span slot terminate mutexWay=\(mutexWay) answer=\(answer) r=\(r) slots=\(vm.vm.foreignSpanSlotsHeldNow) pending=\(vm.vm.pendingRootCount)")
        #expect(answer == "false")
        #expect(r == "#(#(0 4 5 6 0 0 0 0) nil)", Comment(rawValue: r))
        #expect(vm.vm.foreignSpanSlotsHeldNow == 0)
    }

    /// A VM closed while C holds a call with a span: the close's report
    /// reads what it read when the lock's root held the span (the arm
    /// `spanSlotsUnused` is that root, as at the start): the same pending
    /// roots and the call named, the VM kept. Both arms in one test.
    @Test func aCloseWithASpanLeftInCReadsWhatItRead() throws {
        var reports: [String] = []
        for slotsUnused in [true, false] {
            var sw = ForeignTestSwitches()
            sw.spanSlotsUnused = slotsUnused
            let vm = try slotShell(sw, hot: false, workers: 2)
            vm.closeQuietSeconds = 1
            vm.expectsLiveAtClose = true
            _ = try fev(vm, "FT box at: 2 put: (ByteArray new: 8). FT holdFill: (ByteArray new: 4) n: 0 seed: 0 hold: 0. 0")
            let p = try spawnRaw(vm, "FT holdFill: (ByteSpan on: (FT box at: 2) from: 1 size: 4) n: 4 seed: 1 hold: 1. 0")
            try #require(held("foreign.spanSlot.close.held"))
            let during = vm.vm.pendingRootCount
            vm.release(p)
            final class Box: @unchecked Sendable { var report: ShellCloseReport? }
            let box = Box()
            let w = onAnotherThread { box.report = vm.close() }
            let within = w.within(awayPrompt)
            kt_release()
            _ = within || w.after(awayBound)
            let t0 = Date()
            while kt_holding() == 1 && Date().timeIntervalSince(t0) < awayBound { usleep(1000) }
            let r = box.report
            print("foreign span slot close slotsUnused=\(slotsUnused) within=\(within) pendingDuring=\(during) destroyed=\(String(describing: r?.destroyed)) pendingRoots=\(r?.pendingRoots ?? -1) calls=\(r?.callsLeftInC ?? [])")
            #expect(within, "the close did not return while C held the call")
            #expect(r?.destroyed == false && r?.callsLeftInC == ["kt_hold_fill"], "\(String(describing: r))")
            reports.append("pendingDuring=\(during) pendingRoots=\(r?.pendingRoots ?? -1) destroyed=\(String(describing: r?.destroyed))")
        }
        #expect(reports[0] == reports[1], "the close read otherwise with the worker's slot: \(reports)")
    }

    /// Part 4 of the follow-up: an argument made ready for C is 72 bytes, as
    /// before part 4c (its four fields packed into the padding).
    @Test func anArgumentIsSeventyTwoBytes() {
        print("foreign argument size=\(MemoryLayout<ForeignArgument>.size) stride=\(MemoryLayout<ForeignArgument>.stride)")
        #expect(MemoryLayout<ForeignArgument>.size == 72)
    }

    /// After calls with spans the worker's slots are 0 and the stop
    /// verifier is quiet.
    @Test func afterCallsWithSpansTheSlotsAreZero() throws { try slotLeftHolding(broken: false) }

    /// By hand (`KAJO_SPAN_SLOT_KEPT=1`): the broken variant `spanSlotKept`
    /// (the release leaves the slot holding its object); the stop verifier
    /// fails at the next stop, which traps in a checked build ("kajo
    /// verify: worker N's span slot 0 holds an object outside a call").
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SPAN_SLOT_KEPT"] == "1"))
    func aSlotLeftHoldingFailsTheStopVerifierByHand() throws { try slotLeftHolding(broken: true) }

    func slotLeftHolding(broken: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.spanSlotKept = broken
        let vm = try slotShell(sw, hot: false, workers: 2, verify: .stops)
        defer { _ = vm.close() }
        let r = try fev(vm, "| b s | b := ByteArray new: 32 withAll: 3. s := 0. 1 to: 100 do: [:i | s := s + (FT sum: (ByteSpan on: b from: 5 size: 8) n: 8)]. s")
        let f0 = vm.vm.counters[.stopVerifierFailures]
        _ = try fev(vm, "Smalltalk garbageCollect. 0")
        let f1 = vm.vm.counters[.stopVerifierFailures]
        let slots = vm.vm.foreignSpanSlotsHeldNow
        print("foreign span slot verifier broken=\(broken) r=\(r) slots=\(slots) stopVerifierFailures=\(f0)->\(f1)")
        #expect(r == "2400")
        if broken {
            #expect(f1 > f0, "the stop verifier did not fail on a slot left holding")
            #expect(slots >= 1)
        } else {
            #expect(f1 == f0 && slots == 0)
        }
    }
}
}
