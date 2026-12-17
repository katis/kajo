// Calling C, part 2, part 3 (docs/modules/ffi-buffers.md): the direct
// buffer. A byte object that is a run (32 761 bytes or more) and not
// read-only is passed where it lies; a read-only one is copied, and refused
// past the copy's limit. C writes into a direct buffer during a call held
// while young collections, marking cycles and relocation run beside it, and
// the bytes are there after; a stop asked for meanwhile waits; the buffer
// is held with no other reference than the call's, through 173 and through
// 176 with the Array's slot overwritten during the call. Counted on the run
// line (`foreignDirect`, `foreignCopied`).

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// A patterned ByteArray of `n` bytes: `seed - 1 + i` at index i (from 0).
private func patterned(_ n: Int, _ seed: Int) -> String {
    "([:n | | b | b := ByteArray new: n. 1 to: n do: [:i | b at: i put: (\(seed) - 1 + i - 1) \\\\ 256]. b] value: \(n))"
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignDirectTests {
    /// Runs and their edges, past 16 MiB too: C reads what Kajo put and
    /// Kajo reads what C wrote, each passed where it lies (counted), a
    /// short one copied (counted).
    @Test func aRunIsPassedWhereItLiesAndAShortOneIsCopied() throws {
        let vm = try foreignShell()
        defer { _ = vm.close() }
        let d0 = vm.vm.counters[.foreignDirect], c0 = vm.vm.counters[.foreignCopied]
        var lines: [String] = []
        for n in [32_760, 32_761, 40_000, 1 << 20, (1 << 24) + 17] {
            // Past 1 MiB C fills the buffer and Kajo reads every 4099th byte
            // back (an interpreted loop over 16 MiB is minutes under the
            // sanitizer); C reads every byte both ways.
            let big = n > 1 << 20
            let got = try fevLong(vm, big ? """
            | b bad | bad := 0. b := ByteArray new: \(n).
            FT fill: b n: \(n) seed: 3 spin: 0.
            bad := bad + (FT check: b n: \(n) seed: 4).
            bad := bad + (FT fill: b n: \(n) seed: 4 spin: 0).
            1 to: \(n) by: 4099 do: [:i | (b at: i) = ((4 + i) \\\\ 256) ifFalse: [bad := bad + 1]].
            (b at: \(n)) = ((4 + \(n)) \\\\ 256) ifFalse: [bad := bad + 1].
            bad
            """ : """
            | b bad | bad := 0. b := \(patterned(n, 5)).
            bad := bad + (FT check: b n: \(n) seed: 4).
            bad := bad + (FT fill: b n: \(n) seed: 4 spin: 0).
            1 to: \(n) do: [:i | (b at: i) = ((4 + i) \\\\ 256) ifFalse: [bad := bad + 1]].
            bad
            """, margin: "foreign.direct.sizes")
            lines.append("n=\(n) bad=\(got)")
            #expect(got == "0", "\(n): \(got)")
        }
        let direct = vm.vm.counters[.foreignDirect] - d0, copied = vm.vm.counters[.foreignCopied] - c0
        print("foreign direct sizes \(lines) direct=\(direct) copied=\(copied)")
        // Four sizes are runs (two calls each, three for the largest), one
        // is not (two copies).
        #expect(direct == 9 && copied == 2, "direct \(direct) copied \(copied)")
    }

    /// A read-only run is copied and stays as it was though C writes into
    /// its copy (a binding that declares `ByteArray` for a buffer C writes);
    /// as an `InOutBytes` it is refused; past the copy's limit it is refused
    /// with the reason.
    @Test func aReadOnlyRunIsCopiedUnchangedAndRefusedPastTheLimit() throws {
        let vm = try foreignShell()
        defer { _ = vm.close() }
        let c0 = vm.vm.counters[.foreignCopied]
        let unchanged = try fevLong(vm, """
        | b bad | bad := 0. b := \(patterned(40_000, 5)). b beReadOnly.
        FT addEachRO: b n: 40000 d: 9.
        1 to: 40000 do: [:i | (b at: i) = ((5 - 1 + i - 1) \\\\ 256) ifFalse: [bad := bad + 1]].
        bad
        """, margin: "foreign.direct.readOnly")
        #expect(unchanged == "0", Comment(rawValue: unchanged))
        #expect(vm.vm.counters[.foreignCopied] - c0 == 1)
        let inOut = try fev(vm, "| b | b := ByteArray new: 40000. b beReadOnly. FT fill: b n: 4 seed: 1 spin: 0")
        #expect(inOut.contains("read-only"), Comment(rawValue: inOut))
        let past = try fevLong(vm, "| b | b := ByteArray new: \((1 << 24) + 8). b beReadOnly. FT check: b n: 4 seed: 1",
                               margin: "foreign.direct.pastLimit")
        print("foreign direct read-only unchanged=\(unchanged) inout=\(inOut) past=\(past)")
        #expect(past.contains("read-only byte object past 16777208 bytes"), Comment(rawValue: past))
    }

    /// C holds a direct buffer while eight Processes churn (young
    /// collections; a marking cycle at every scavenge, relocation at every
    /// cycle) and a stop is asked for from another thread: the stop has not
    /// returned while the call is held, the buffer stayed whole while C held
    /// it, and C's bytes are in it after.
    @Test func aHeldDirectBufferStaysWholeWhileCollectionsRunAndAStopWaits() throws {
        let vm = try foreignShell(workers: 8)
        defer { _ = vm.close() }
        let n = 40_000
        let setup = try fev(vm, "FT box at: 1 put: \(patterned(n, 3)). FT holdFill: (ByteArray new: 4) n: 4 seed: 1 hold: 0. 0")
        #expect(setup == "0", Comment(rawValue: setup))
        // One Process forks the call, waits until C holds it, then forks
        // the churn and waits for all of it (the shape the memory test
        // has: this thread spawns nothing and takes no turn meanwhile). The
        // first form spawned the caller and the churn from here and drove
        // turns; once, in a loaded tier, the call was not held in 120 s and
        // nothing said where the Processes stood (0 of 30 alone after).
        let coordinator = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("""
        | s c |
        s := Semaphore new. c := Semaphore new.
        [FT holdFill: (FT box at: 1) n: \(n) seed: 3 hold: 1. c signal] fork.
        [FT holding = 0] whileTrue: [ProcessorScheduler yield].
        1 to: 6 do: [:k | [1 to: 20000 do: [:i | Array new: 200]. s signal] fork].
        6 timesRepeat: [s wait]. c wait. 0
        """)], main: false))
        let bound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
        let t0 = Date()
        while kt_holding() == 0 && Date().timeIntervalSince(t0) < bound { usleep(500) }
        printLargestMargin("foreign.direct.held", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
        if kt_holding() != 1 {
            // Where it stood: a stop asked for and not ended is said and
            // nothing enters the VM; otherwise every live Process with its
            // frames.
            let stop = vm.vm.stopRequestedNow
            let where_ = stop ? "a stop is asked for" : vm.vm.liveProcesses(frames: 6).map(\.description).joined(separator: "; ")
            print("foreign direct held: not held in \(bound) s stopRequested=\(stop) idleWorkers=\(stop ? -1 : vm.vm.idleWorkerCount) markingCycle=\(vm.vm.markingCycleNow) processes: \(where_)")
        }
        try #require(kt_holding() == 1, "the call was not held within \(bound) s")
        // The churn runs on the background workers beside the held call for
        // a while (its allocations may stall: a cycle's final mark is a
        // stop, which waits for the call). This thread, the main worker,
        // takes no turn meanwhile: a turn would park it in such a stop, and
        // the call would never be released. Then a stop is asked for from
        // another thread.
        let cycles0 = vm.vm.markingCycleNow
        usleep(1_500_000)
        // A young collection copies while the call is held and then waits
        // for the calling worker's epoch word, which the blocking region
        // keeps, before its eden is reused: so the churn does not end while
        // the call is held (found here; the doc says it). Nothing here asks
        // the VM for a Process's state meanwhile: that is a stop.
        let cyclesHeld = vm.vm.markingCycleNow - cycles0
        let done = DispatchSemaphore(value: 0)
        let th = Thread { vm.vm.inspect { _ in () }; done.signal() }
        th.start()
        let returnedWhileHeld = done.wait(timeout: .now() + 0.2) == .success
        kt_release()
        let returned = done.wait(timeout: .now() + bound) == .success
        #expect(drive(vm, seconds: 600, margin: "foreign.direct.churn") { vm.state(of: coordinator) == .terminated })
        #expect(vm.result(of: coordinator) == .int(0))
        vm.release(coordinator)
        let after = try fev(vm, """
        | b bad | b := FT box at: 1. bad := 0.
        1 to: \(n) do: [:i | (b at: i) = ((3 + i - 1) \\\\ 256) ifFalse: [bad := bad + 1]].
        bad
        """)
        let found = kt_hold_fill_found(), foundAfter = kt_hold_fill_found_after()
        print("foreign direct held returnedWhileHeld=\(returnedWhileHeld) returned=\(returned) found=\(found) foundAfter=\(foundAfter) wrongAfter=\(after) cyclesBegunWhileHeld=\(cyclesHeld)")
        #expect(!returnedWhileHeld && returned)
        #expect(found == UInt32(n) && foundAfter == UInt32(n))
        #expect(after == "0", Comment(rawValue: after))
    }

    /// The buffer held by nothing but the call: through 173 an expression's
    /// value, through 176 an Array whose slot another Process overwrites
    /// while C holds the buffer; three Processes allocate meanwhile (and
    /// stall: their collections wait for the call). C finds the bytes whole
    /// before and after its hold; a weak slot shows the object afterwards,
    /// if no cycle took it yet. Between the hold and the release the
    /// releasing Process allocates nothing: an allocation could wait for a
    /// collection that waits for the call. Eight workers: a stalled
    /// allocator keeps its worker, and the releaser needs one.
    @Test(arguments: [173, 176])
    func aBufferHeldOnlyByTheCallStaysWhole(_ primitive: Int) throws {
        // No concurrent marker: a stop asked for while C holds (a cycle's
        // final mark) parks every other worker, the releasing Process's
        // too, and the call is then never released (found here; the doc
        // says it).
        let vm = try foreignShell(workers: 8, gc: "stw")
        defer { _ = vm.close() }
        let n = 40_000
        let call = primitive == 173
            ? "FT holdFill: ((FT box at: 2) at: 1 put: \(patterned(n, 3))) n: \(n) seed: 3 hold: 1"
            : "Foreign primCall: FT class >> #holdFill:n:seed:hold: arguments: (FT box at: 3)"
        let got = try fevLong(vm, """
        | done s bad b |
        FT holdFill: (ByteArray new: 4) n: 4 seed: 1 hold: 0. FT holding. FT release.
        FT box at: 2 put: (WeakArray new: 1).
        FT box at: 3 put: (Array with: nil with: \(n) with: 3 with: 1).
        FT box at: 4 put: false.
        \(primitive == 176 ? "(FT box at: 3) at: 1 put: ((FT box at: 2) at: 1 put: \(patterned(n, 3)))." : "")
        done := Semaphore new. s := Semaphore new.
        1 to: 3 do: [:k | [[(FT box at: 4) == true] whileFalse: [ProcessorScheduler yield].
            1 to: 3000 do: [:i | Array new: 200]. s signal] fork].
        [\(call). done signal] fork.
        [FT holding = 0] whileTrue: [ProcessorScheduler yield].
        (FT box at: 3) at: 1 put: nil.
        FT box at: 4 put: true.
        1 to: 3000000 do: [:i | ].
        FT release.
        done wait.
        3 timesRepeat: [s wait].
        b := (FT box at: 2) at: 1. bad := 0.
        b isNil ifFalse: [1 to: \(n) do: [:i | (b at: i) = ((3 + i - 1) \\\\ 256) ifFalse: [bad := bad + 1]]].
        {FT holdFound. FT holdFoundAfter. bad. b isNil}
        """, margin: "foreign.direct.onlyCall.\(primitive)")
        print("foreign direct only-the-call primitive=\(primitive) got=\(got)")
        #expect(got == "#(\(n) \(n) 0 false)" || got == "#(\(n) \(n) 0 true)", Comment(rawValue: got))
    }
}
}
