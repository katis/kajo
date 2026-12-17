// Calling C, part 2, part 6 (docs/modules/ffi-buffers.md): an address knows
// its memory, and a free waits for the uses. `free` while another
// Process's call is held in C on the memory waits for that call, and the
// memory is whole until then (C finds its bytes after its hold; the free
// is counted in C, through the counting C library `LibC` has here); a use
// after the free began is refused; `+` past either end; a derived address
// after the free; the finalizer while only a derived address is left; a
// declared length against the bytes left in an `ExternalBytes`.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// One free of an `ExternalBytes` while a call holds its memory in C: the
/// frees counted in C while it was held and after, what C found before and
/// after its hold, the late use's answer.
private func freeWhileHeld(usesNotCounted: Bool) throws -> (whileHeld: UInt64, after: UInt64, found: UInt32, foundAfter: UInt32, late: String) {
        kt_creset()
        // Calling C, part 3: with the concurrent marker (a cycle's final
        // mark, a stop, no longer waits for the call; part 2 ran this with
        // `gc: "stw"` because it did).
        var sw = ForeignTestSwitches()
        sw.usesNotCounted = usesNotCounted
        let vm = try followupShell(workers: 8, switches: sw)
        defer { _ = vm.close() }
        let setup = try fev(vm, """
        | b | b := ExternalBytes new: 64.
        1 to: 64 do: [:i | b at: i put: (2 + i - 1) \\\\ 256].
        FT box at: 1 put: b. FT holdAt: nil n: 0 seed: 1 hold: 0. FT holding. FT lsumAt: b n: 0. b address
        """)
        print("foreign memory setup=\(setup)")
        let address = try #require(UInt64(setup))
        // One Process forks the call, waits until C holds it, forks the late
        // use (which waits until the free has taken the stamp) and frees.
        // Calling C, part 3: this thread enters the VM while C holds (a
        // host stop and the coordinator's state, below): part 2 could not,
        // since an entry waited for any stop asked for meanwhile, and the
        // stop for the call.
        let coordinator = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("""
        | sem late |
        sem := Semaphore new.
        [FT holdAt: (FT box at: 1) + 0 n: 64 seed: 3 hold: 1. sem signal] fork.
        [FT holding = 0] whileTrue: [ProcessorScheduler yield].
        [[(FT box at: 1) isFreed] whileFalse: [ProcessorScheduler yield].
            late := [FT lsumAt: (FT box at: 1) + 0 n: 4] on: ForeignError do: [:e | e messageText].
            sem signal] fork.
        (FT box at: 1) free.
        sem wait. sem wait.
        late
        """)], main: false))
        let bound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
        let t0 = Date()
        while kt_holding() == 0 && Date().timeIntervalSince(t0) < bound { usleep(500) }
        printLargestMargin("foreign.memory.held", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
        try #require(kt_holding() == 1, "the call was not held within \(bound) s")
        usleep(600_000)
        vm.vm.inspect { _ in () }
        _ = vm.state(of: coordinator)
        let freesWhileHeld = kt_cfrees_of(address)
        kt_release()
        #expect(drive(vm, seconds: 600, margin: "foreign.memory.free") { vm.state(of: coordinator) == .terminated })
        let lateAnswer = vm.result(of: coordinator)
        vm.release(coordinator)
        let found = kt_hold_fill_found(), foundAfter = kt_hold_fill_found_after()
        var late = "\(String(describing: lateAnswer))"
        if case .string(let t)? = lateAnswer { late = t }
        print("foreign memory free-waits usesNotCounted=\(usesNotCounted) freesWhileHeld=\(freesWhileHeld) frees=\(kt_cfrees_of(address)) found=\(found) foundAfter=\(foundAfter) late=\(late)")
        return (freesWhileHeld, kt_cfrees_of(address), found, foundAfter, late)
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignMemoryTests {
    /// The memory is whole until the held call returns (the C library
    /// that frees keeps every block, so a free under the call is a count,
    /// not a crash).
    @Test func aFreeWaitsForACallHeldOnItsMemory() throws {
        let r = try freeWhileHeld(usesNotCounted: false)
        #expect(r.whileHeld == 0 && r.after == 1 && kt_cdouble_frees() == 0)
        #expect(r.found == 64 && r.foundAfter == 64)
        #expect(r.late.contains("freed"), Comment(rawValue: r.late))
    }

    /// The broken variant `usesNotCounted`: the free does not wait, and the
    /// memory is freed while C still uses it.
    @Test func withTheUsesNotCountedTheFreeRunsUnderTheCall() throws {
        let r = try freeWhileHeld(usesNotCounted: true)
        #expect(r.whileHeld == 1, "the broken variant's free waited: \(r)")
    }

    /// `+` past either end, a derived address after the free, a length
    /// against the bytes left.
    @Test func anAddressStaysInsideItsMemoryAndDiesWithIt() throws {
        kt_creset()
        let vm = try followupShell()
        defer { _ = vm.close() }
        let cases: [(String, String)] = [
            ("| b | b := ExternalBytes new: 64. b + 65", "an address outside its ExternalBytes (65 of 64 bytes)"),
            ("| b | b := ExternalBytes new: 64. b + -1", "an address outside its ExternalBytes (-1 of 64 bytes)"),
            ("| b | b := ExternalBytes new: 64. (b + 64) address - b address", "64"),
            ("| b | b := ExternalBytes new: 64. (b + 10) + 55", "an address outside its ExternalBytes (65 of 64 bytes)"),
            ("| b | b := ExternalBytes new: 64. (b + 10) asExternalAddress memory == b", "true"),
            ("| b | b := ExternalBytes new: 64. (FT lsumAt: b + 4 n: 60) isInteger", "true"),
            ("| b | b := ExternalBytes new: 64. FT lsumAt: b + 4 n: 61", "61 bytes where the buffer holds 60"),
            ("| b | b := ExternalBytes new: 64. (FT lsumAt: b n: 64) isInteger", "true"),
            ("| b a | b := ExternalBytes new: 64. a := b + 4. b free. FT lsumAt: a n: 1", "an address of freed memory"),
            ("| b a | b := ExternalBytes new: 64. a := (b + 4) asExternalAddress. b free. FT lsumAt: a n: 1", "an address of freed memory"),
        ]
        var bad: [String] = []
        for (expr, want) in cases {
            let got = try fev(vm, "| r | r := [\(expr)] on: ForeignError do: [:e | e messageText]. r")
            print("foreign memory expr=\(expr) got=\(got)")
            if !got.contains(want) { bad.append("\(expr) => \(got)") }
        }
        #expect(bad.isEmpty, "\(bad)")
    }

    /// The finalizer never runs while a derived address is left; once it
    /// is gone too, it frees once (counted in C).
    @Test func aDerivedAddressKeepsItsMemoryAlive() throws {
        kt_creset()
        let vm = try followupShell()
        defer { _ = vm.close() }
        #expect(try fev(vm, "FreeProbe make") == "0")
        let a = UInt64(try fev(vm, "FreeProbe address"))!
        #expect(try fev(vm, "FreeProbe derive") == "0")
        _ = try fev(vm, "FreeProbe drop")
        for _ in 0..<5 { _ = try fev(vm, "FreeProbe collect") }
        usleep(200_000)
        for _ in 0..<3 { _ = try fev(vm, "FreeProbe collect") }
        let whileDerived = kt_cfrees_of(a)
        _ = try fev(vm, "FreeProbe dropDerived")
        let ok = drive(vm) {
            _ = try? fev(vm, "FreeProbe collect")
            return kt_cfrees_of(a) >= 1
        }
        for _ in 0..<3 { _ = try fev(vm, "FreeProbe collect") }
        print("foreign memory derived whileDerived=\(whileDerived) frees=\(kt_cfrees_of(a)) ok=\(ok)")
        #expect(whileDerived == 0 && ok && kt_cfrees_of(a) == 1 && kt_cdouble_frees() == 0)
    }
}
}
