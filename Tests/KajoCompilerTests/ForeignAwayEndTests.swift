// Calling C, part 3, part 5 (docs/modules/ffi-leave-vm.md): ending a
// Process that is inside C, ending a VM with a call in C, and a save while
// C holds a call. Nobody can stop C: `terminate` answers false after its
// usual bound naming the function, and the Process runs its exit blocks and
// ends when C returns; the close waits its bound and then gives up, says
// which calls are still in C and frees nothing they may touch; a save waits
// for the call.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// The start's `Process>>awaitUnwinding` and `terminateReporting` (091593e):
/// the cut-off after the bound, whatever the Process stood in.
private let startsAwaitUnwinding = """
awaitUnwinding
\t| waited |
\twaited := 0.
\t[self isTerminated or: [waited >= Process unwindBudgetMs]] whileFalse: [
\t\t(Delay forMilliseconds: 1) wait.
\t\twaited := waited + 1].
\tself isTerminated ifTrue: [Unwinding forget: self. ^ true].
\tself primTerminate.
\t^ Unwinding cutOff: self after: waited
"""
private let startsTerminateReporting = """
terminateReporting
\tself == ProcessorScheduler activeProcess ifTrue: [^ self unwindToEnd].
\tself isTerminated ifTrue: [^ true].
\t(self primInterrupt: 1) ifFalse: [self primTerminate. ^ true].
\t^ self awaitUnwinding
"""

/// A Swift string as a Smalltalk string literal's body.
private func quoted(_ s: String) -> String { s.replacingOccurrences(of: "'", with: "''") }

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignAwayEndTests {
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

        /// Terminate, twice, while C holds: each answers false within its
        /// bound (about a second each) and names the function; the Process
        /// is not cut off: once C returns it runs its ensure block and ends,
        /// and the statement after the call never runs. With the start's
        /// kernel methods put back (`startsRule`) the cut-off skips the
        /// ensure block (the check: the exit ran).
        @Test(arguments: [false, true])
        func terminateTwiceWhileCHolds(startsRule: Bool) throws {
            let bodyClock = BodyClock("ForeignAwayEndTests.terminateTwiceWhileCHolds.\(startsRule)"); defer { bodyClock.end() }
            let vm = try foreignShell(workers: 2)
            defer { bodyClock.phase("beforeClose"); _ = vm.close(); bodyClock.phase("close") }
            bodyClock.phase("vm")
            if startsRule {
                for src in [startsAwaitUnwinding, startsTerminateReporting] {
                    let r = try fev(vm, "Process compile: '\(quoted(src))' classified: #terminating. 0")
                    #expect(r == "0", Comment(rawValue: r))
                }
            }
            _ = try fev(vm, "FT box at: 2 put: nil. FT box at: 3 put: nil. 0")
            let p = try spawnRaw(vm, "FT box at: 1 put: ProcessorScheduler activeProcess. [FT hold] ensure: [FT box at: 2 put: #exitRan]. FT box at: 3 put: #after. 0")
            bodyClock.phase("setup")
            try #require(held("foreign.away.terminate.held"))
            bodyClock.phase("held")
            let t0 = Date()
            let answers = try fev(vm, "| p a b | p := FT box at: 1. a := p terminate. b := p terminate. {a. b. Foreign primCallOf: p} printString")
            let took = Date().timeIntervalSince(t0)
            bodyClock.phase("terminateTwice")
            let stillHeld = kt_holding() == 1
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.terminate.end") { vm.state(of: p) == .terminated })
            bodyClock.phase("end")
            vm.release(p)
            let exit = try fev(vm, "FT box at: 2"), after = try fev(vm, "FT box at: 3")
            print("foreign away terminate startsRule=\(startsRule) answers=\(answers) s=\(String(format: "%.2f", took)) heldThroughout=\(stillHeld) exit=\(exit) after=\(after)")
            #expect(stillHeld)
            #expect(after == "nil", "the statement after the call ran: \(after)")
            if startsRule {
                #expect(exit == "nil", "under the start's methods the ensure block ran")
            } else {
                printMargin("foreign.away.terminate", .deadline, value: took, bound: awayPrompt)
                #expect(took < awayPrompt)
                #expect(answers == "'#(false false ''kt_hold'')'" || answers == "#(false false 'kt_hold')", Comment(rawValue: answers))
                #expect(exit == "#exitRan", "the ensure block did not run: \(exit)")
            }
        }

        /// A close while C holds a call gives its report (the call named, the
        /// VM not freed) within its bounds and does not hang; under the
        /// start's rule (an untimed join, `closeAwayBoundSeconds` infinite)
        /// it does not return while C holds and returns after release. When
        /// C returns, the Process runs its ensure block in the VM the close
        /// kept.
        @Test(arguments: [false, true])
        func aCloseWhileCHoldsGivesItsReportAndDoesNotHang(startsRule: Bool) throws {
            let bodyClock = BodyClock("ForeignAwayEndTests.aCloseWhileCHoldsGivesItsReportAndDoesNotHang.\(startsRule)"); defer { bodyClock.end() }
            let vm = try foreignShell(workers: 2)
            vm.closeQuietSeconds = 1
            vm.expectsLiveAtClose = true
            if startsRule { vm.closeAwayBoundSeconds = .infinity }
            bodyClock.phase("vm")
            _ = try fev(vm, "FT box at: 2 put: nil. 0")
            let p = try spawnRaw(vm, "[FT hold] ensure: [FT box at: 2 put: #exitRan]. 0")
            try #require(held("foreign.away.close.held"))
            bodyClock.phase("held")
            vm.release(p)
            final class Box: @unchecked Sendable { var report: ShellCloseReport? }
            let box = Box()
            let w = onAnotherThread { box.report = vm.close() }
            let within = w.within(startsRule ? 4 : awayPrompt)
            bodyClock.phase("closeWhileHeld")
            kt_release()
            let after = within || w.after(awayBound)
            bodyClock.phase("closeAfterRelease")
            // The thread comes back to the kept VM and the Process ends.
            let t0 = Date()
            while kt_holding() == 1 && Date().timeIntervalSince(t0) < awayBound { usleep(1000) }
            bodyClock.phase("callBack")
            let r = box.report
            print("foreign away close startsRule=\(startsRule) within=\(within) after=\(after) destroyed=\(String(describing: r?.destroyed)) calls=\(r?.callsLeftInC ?? []) live=\(r?.liveProcesses.count ?? -1)")
            #expect(after, "the close did not return after the call was released")
            if startsRule {
                #expect(!within, "under the start's rule the close returned while C held the call")
            } else {
                #expect(within, "the close did not return within \(awayPrompt) s while C held the call")
                #expect(r?.destroyed == false && r?.callsLeftInC == ["kt_hold"], "\(String(describing: r))")
            }
        }

        /// A close after C returned is as before: the VM is freed and no call
        /// is named.
        @Test func aCloseAfterCReturnedIsAsBefore() throws {
            let bodyClock = BodyClock("ForeignAwayEndTests.aCloseAfterCReturnedIsAsBefore"); defer { bodyClock.end() }
            let vm = try foreignShell(workers: 2)
            bodyClock.phase("vm")
            let p = try spawnRaw(vm, "FT hold. 0")
            try #require(held("foreign.away.closeAfter.held"))
            bodyClock.phase("held")
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.closeAfter.end") { vm.state(of: p) == .terminated })
            vm.release(p)
            bodyClock.phase("end")
            let r = vm.close()
            bodyClock.phase("close")
            print("foreign away close-after destroyed=\(r.destroyed) calls=\(r.callsLeftInC)")
            #expect(r.destroyed && r.callsLeftInC.isEmpty)
        }

        /// A save while C holds a call waits for it (a Process in C cannot
        /// be saved), and is right after: the saved image loads and holds
        /// the value the held Process stored after its call.
        @Test func aSaveWhileCHoldsWaitsAndIsRightAfter() throws {
            let bodyClock = BodyClock("ForeignAwayEndTests.aSaveWhileCHoldsWaitsAndIsRightAfter"); defer { bodyClock.end() }
            let vm = try foreignShell(workers: 3, keep: 1)
            defer { bodyClock.phase("beforeClose"); _ = vm.close(); bodyClock.phase("close") }
            bodyClock.phase("vm")
            _ = try fev(vm, "FT box at: 2 put: nil. 0")
            let p = try spawnRaw(vm, "FT hold. FT box at: 2 put: 42. 0")
            try #require(held("foreign.away.save.held"))
            bodyClock.phase("held")
            let saver = try spawnRaw(vm, "Smalltalk snapshot: nil. 0")
            let t0 = Date()
            var savedWhileHeld = false
            while Date().timeIntervalSince(t0) < 2 {
                if vm.state(of: saver) == .terminated { savedWhileHeld = true; break }
                usleep(2000)
            }
            bodyClock.phase("saveWhileHeld")
            kt_release()
            #expect(drive(vm, seconds: awayBound, margin: "foreign.away.save.end") {
                vm.state(of: saver) == .terminated && vm.state(of: p) == .terminated })
            bodyClock.phase("saveEnd")
            vm.release(saver)
            vm.release(p)
            let bytes = vm.takeSavedImages().first
            var inSaved = "-"
            if let bytes {
                // The saved image's FT box at: 2 (read in a VM over it; a
                // Process saved before it stored resumes and stores).
                var o = Headless.Options()
                o.heapMiB = 256
                o.workers = 1
                o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary])
                let vm3 = try ShellVM(image: bytes, options: o, callbacks: TestShell().callbacks)
                vm3.start()
                defer { _ = vm3.close(); bodyClock.phase("loadedVMClose") }
                bodyClock.phase("loadedVM")
                let t1 = Date()
                repeat { inSaved = try fev(vm3, "FT box at: 2") } while inSaved != "42" && Date().timeIntervalSince(t1) < awayPrompt
            }
            print("foreign away save savedWhileHeld=\(savedWhileHeld) image=\(bytes?.count ?? -1) inSaved=\(inSaved)")
            #expect(!savedWhileHeld, "the save finished while C held the call")
            #expect(bytes != nil && inSaved == "42", "\(inSaved)")
        }
    }
}
