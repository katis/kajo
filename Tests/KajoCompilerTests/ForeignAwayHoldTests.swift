// Calling C, part 3 (docs/modules/ffi-leave-vm.md, position 4): what a call
// holds across C, each entry dropped everywhere else while C holds and
// stops run: an address named only by 176's Array (its memory freed by
// nobody), a binding compiled again and removed while its call is out, a
// direct buffer refused to `become:` both ways, the lookup cache flushed at
// the door, and a stack held only by the away worker scanned by proxy.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignAwayHoldTests {
        func spawnRaw(_ vm: ShellVM, _ expr: String) throws -> ShellProcess {
            try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false))
        }

        func held(_ margin: String) -> Bool {
            let t0 = Date()
            while kt_holding() == 0 && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
            printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
            if kt_holding() != 1 { print("foreign away \(margin): not held in \(awayBound) s") }
            return kt_holding() == 1
        }

        /// An `ExternalBytes` named only by an address in 176's Array: the
        /// Array's slot is overwritten and full collections run while C
        /// holds the address; the memory is not freed under the call (the
        /// counting C library), and C finds its bytes whole after the hold.
        /// Under part 2's rule (`rootOnlyBuffers`: the address not held)
        /// the collections free it under C (counted).
        @Test(arguments: [false, true])
        func anAddressNamedOnlyBy176sArrayKeepsItsMemory(rootOnlyBuffers: Bool) throws {
            kt_creset()
            var sw = ForeignTestSwitches()
            sw.rootOnlyBuffers = rootOnlyBuffers
            let vm = try followupShell(workers: 3, switches: sw)
            defer { _ = vm.close() }
            // Made in a block, so no frame keeps the ExternalBytes; resolved
            // first (a call that holds nothing).
            let address = try #require(UInt64(try fev(vm, """
            FT holdAt: nil n: 0 seed: 1 hold: 0.
            FT box at: 1 put: ([:m | 1 to: 64 do: [:i | m at: i put: (5 - 1 + i - 1) \\\\ 256].
                Array with: m + 0 with: 64 with: 5 with: 1] value: (ExternalBytes new: 64)).
            ((FT box at: 1) at: 1) address
            """)))
            let p = try spawnRaw(vm, "Foreign primCall: FT class >> #holdAt:n:seed:hold: arguments: (FT box at: 1). 0")
            try #require(held("foreign.away.address.held"))
            _ = try fev(vm, "(FT box at: 1) at: 1 put: nil. FT box at: 1 put: nil. 0")
            for _ in 0..<4 { _ = try fev(vm, "Smalltalk primGarbageCollect. 0"); usleep(50_000) }
            let freedWhileHeld = kt_cfrees_of(address)
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.address.end") { vm.state(of: p) == .terminated })
            vm.release(p)
            let found = kt_hold_fill_found(), foundAfter = kt_hold_fill_found_after()
            print("foreign away address rootOnlyBuffers=\(rootOnlyBuffers) freedWhileHeld=\(freedWhileHeld) found=\(found) foundAfter=\(foundAfter)")
            if rootOnlyBuffers {
                #expect(freedWhileHeld >= 1, "under part 2's rule the memory was not freed under the call")
            } else {
                #expect(freedWhileHeld == 0 && found == 64 && foundAfter == 64)
            }
        }

        /// A binding compiled again and then removed while its call is out,
        /// collections run and new bindings take entries: the held call's
        /// Process goes on right when C returns, and the binding's new form
        /// calls its new function.
        @Test func aBindingCompiledAgainAndRemovedWhileItsCallIsOut() throws {
            let vm = try foreignShell(workers: 3)
            defer { _ = vm.close() }
            _ = try fev(vm, "FT class compile: 'awayHold ^<Void> <cfunction: ''kt_hold''>' classified: #x. 0")
            let p = try spawnRaw(vm, "FT awayHold. 7 * 6")
            try #require(held("foreign.away.binding.held"))
            let again = try fev(vm, "FT class compile: 'awayHold ^<Int8> <cfunction: ''kt_neg8''>' classified: #x. FT awayHold")
            _ = try fev(vm, "FT class removeSelector: #awayHold. Smalltalk primGarbageCollect. Smalltalk primGarbageCollect. 0")
            var newer: [String] = []
            for k in 1...20 { newer.append(try fev(vm, "FT class compile: 'awayG\(k) ^<UInt8> <cfunction: ''kt_max8''>' classified: #x. FT awayG\(k)")) }
            let stillHeld = kt_holding() == 1
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.binding.end") { vm.state(of: p) == .terminated })
            let answer = vm.result(of: p)
            vm.release(p)
            print("foreign away binding again=\(again) newer=\(Set(newer)) heldThroughout=\(stillHeld) answer=\(String(describing: answer))")
            #expect(again == "-1" && Set(newer) == ["255"] && stillHeld)
            #expect(answer == .int(42), "\(String(describing: answer))")
        }

        /// `become:` both ways of a buffer C holds directly is refused, and
        /// says why; C's writes land in the buffer the program holds. The
        /// broken variant (`heldNotRefused`) exchanges it: C's writes then
        /// land in the body the other object now names.
        @Test(arguments: [false, true])
        func becomeOfAHeldBufferIsRefusedBothWays(heldNotRefused: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.heldNotRefused = heldNotRefused
            let vm = try foreignShell(sw, workers: 3)
            defer { _ = vm.close() }
            let n = 40_000
            _ = try fev(vm, "FT box at: 1 put: \(awayPatterned(n, 3)). FT box at: 2 put: (ByteArray new: \(n)). 0")
            let p = try spawnRaw(vm, "FT holdFill: (FT box at: 1) n: \(n) seed: 3 hold: 1. 0")
            try #require(held("foreign.away.become.held"))
            let one = try fev(vm, "[(FT box at: 1) become: (FT box at: 2). 'done'] on: Error do: [:e | e messageText]")
            let two = heldNotRefused ? "-" : try fev(vm, "[(FT box at: 2) become: (FT box at: 1). 'done'] on: Error do: [:e | e messageText]")
            let refusals = vm.vm.counters[.foreignHeldRefused]
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.become.end") { vm.state(of: p) == .terminated })
            vm.release(p)
            // kt_hold_fill wrote seed + i (from 0) into the buffer after its
            // hold: the program's buffer (box 1) has them.
            let wrong = try fev(vm, """
            | b bad | b := FT box at: 1. bad := 0.
            1 to: \(n) do: [:i | (b at: i) = ((3 + i - 1) \\\\ 256) ifFalse: [bad := bad + 1]]. bad
            """)
            print("foreign away become heldNotRefused=\(heldNotRefused) one=\(one) two=\(two) refusals=\(refusals) wrongInBox1=\(wrong)")
            if heldNotRefused {
                #expect(one == "'done'" && wrong != "0", "\(one) \(wrong)")
            } else {
                #expect(one.contains("C holds the body") && two.contains("C holds the body") && refusals >= 2, "\(one) \(two)")
                #expect(wrong == "0", Comment(rawValue: wrong))
            }
        }

        /// The door flushes the lookup cache when a stop ran during the
        /// call: a method installed during the call (the install primitive
        /// is a stop) is what the send after the call runs. The broken
        /// variant (`awayNoFlush`) keeps the line, and the send runs the old
        /// method.
        /// The broken case shows its fault only when no other stop lands
        /// between the door and the send (a park flushes the cache too): it
        /// takes fresh VMs, up to five, until one shows it (the follow-up:
        /// 1 run of 54 kept answered 12 under the loaded sanitizer).
        @Test(arguments: [false, true])
        func aSendAfterACallRunsAMethodInstalledDuringIt(noFlush: Bool) throws {
            var rounds = 0
            var last: (installed: String, answer: ShellValue?) = ("", nil)
            repeat {
                rounds += 1
                last = try flushRound(noFlush: noFlush)
            } while noFlush && last.answer != .int(11) && rounds < 5
            print("foreign away flush noFlush=\(noFlush) installed=\(last.installed) answer=\(String(describing: last.answer)) rounds=\(rounds)")
            #expect(last.installed == "2")
            #expect(last.answer == .int(noFlush ? 11 : 12), "\(String(describing: last.answer)) after \(rounds) rounds")
        }

        func flushRound(noFlush: Bool) throws -> (installed: String, answer: ShellValue?) {
            var sw = ForeignTestSwitches()
            sw.awayNoFlush = noFlush
            let vm = try foreignShell(sw, workers: 3)
            defer { _ = vm.close() }
            // Two expressions: a class defined in an expression is not a
            // global when that expression is compiled.
            _ = try fev(vm, "Object subclass: #AwayFlush instanceVariableNames: '' classVariableNames: '' package: 'AwayTests'. 0")
            #expect(try fev(vm, "AwayFlush compile: 'one ^ 1' classified: #x. AwayFlush new one") == "1")
            let p = try spawnRaw(vm, "| a b | a := AwayFlush new one. FT hold. b := AwayFlush new one. a * 10 + b")
            try #require(held("foreign.away.flush.held"))
            let installed = try fev(vm, "AwayFlush compile: 'one ^ 2' classified: #x. AwayFlush new one")
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.flush.end") { vm.state(of: p) == .terminated })
            let answer = vm.result(of: p)
            vm.release(p)
            return (installed, answer)
        }

        /// A young object of another worker's nursery held only by the away
        /// worker's stack while that nursery's owner collects it many times:
        /// the round's proxy scans the away stack, and the object is whole
        /// after C returns. The broken variant (`awayNotScanned`: the proxy
        /// as for a worker outside, no scan) loses the object; it damages
        /// memory and runs by hand only (`KAJO_AWAY_BROKEN=notScanned`).
        @Test func aStackHeldOnlyByAnAwayWorkerIsScannedByProxy() throws {
            let broken = ProcessInfo.processInfo.environment["KAJO_AWAY_BROKEN"] == "notScanned"
            var sw = ForeignTestSwitches()
            sw.awayNotScanned = broken
            let vm = try foreignShell(sw, workers: 2)
            defer { _ = vm.close() }
            // B makes the Array (young, in B's nursery) and hands it to A
            // through the box; A takes it into a temp, the box is cleared,
            // A goes to C; B then allocates through many collections of its
            // own nursery.
            let a = try spawnRaw(vm, """
            | x | [(FT box at: 1) isNil] whileTrue: [ProcessorScheduler yield].
            x := FT box at: 1. FT box at: 1 put: nil. FT box at: 2 put: true.
            FT hold. (x at: 1) + (x at: 8)
            """)
            let b = try spawnRaw(vm, """
            | x | x := Array new: 8. x at: 1 put: 40. x at: 8 put: 2. FT box at: 2 put: false. FT box at: 1 put: x. x := nil.
            [(FT box at: 2) == true] whileFalse: [ProcessorScheduler yield].
            1 to: 200000 do: [:i | Array new: 100]. FT count. 0
            """)
            try #require(held("foreign.away.scan.held"))
            kt_count_reset()
            let t0 = Date()
            while kt_count_now() == 0 && Date().timeIntervalSince(t0) < awayBound { usleep(2000) }
            let young = vm.vm.youngTotals.collections
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.scan.end") {
                vm.state(of: a) == .terminated && vm.state(of: b) == .terminated })
            let answer = vm.result(of: a)
            let failure = vm.failure(of: a)
            vm.release(a)
            vm.release(b)
            print("foreign away scan broken=\(broken) youngCollections=\(young) answer=\(String(describing: answer)) failure=\(failure ?? "-")")
            #expect(answer == .int(42), "\(String(describing: answer)) \(failure ?? "-")")
        }
    }
}
