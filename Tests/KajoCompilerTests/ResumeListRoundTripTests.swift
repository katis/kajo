// The resume list (docs/modules/resume-list.md), parts 2 and 3: an image
// saved with `Smalltalk snapshot: nil` and resumed in a new VM tells the
// classes that joined the list, in the order they joined, after the
// kernel's four; a member that raises is one Transcript line and the next
// is told; a removed class is not told; a class that joined in a resumed
// image is told after the next save; an image saved at a poll tells nobody;
// a Process that waits for the resume (`Smalltalk waitUntilResumed:`) sees
// the list told; and a class that owns C memory allocates it again in its
// hook. The scenarios are `ResumeScenarios` and the `ResumeMember` classes
// of `Fixtures/snapshot/`. Every wait for the resume waits on the resume
// itself (a Process in `waitUntilResumed:`), never on a clock; a wait that
// gives up says what the image read.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// A shell over `image` that keeps the images its Processes save; with
/// `foreign`, the tests' C library and the counting `malloc` and `free`.
private func resumeListShell(_ image: [UInt8], _ shell: TestShell, foreign: Bool = false, workers: Int = 2) throws -> ShellVM {
    var o = Headless.Options()
    o.heapMiB = 256
    o.workers = workers
    o.keepSavedImages = 4
    if foreign {
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary, "": countingLibC])
    }
    let vm = try ShellVM(image: image, options: o, callbacks: shell.callbacks)
    vm.start()
    return vm
}

/// `expr`'s printString with the quotes of a String taken off.
private func text(_ vm: ShellVM, _ expr: String) throws -> String {
    let s = try fev(vm, expr)
    guard s.count >= 2, s.hasPrefix("'"), s.hasSuffix("'") else { return s }
    return String(s.dropFirst().dropLast())
}

/// Wait in a resumed shell until the image was resumed more than `count`
/// times and its list was told: a Process in `Smalltalk waitUntilResumed:`,
/// driven until it ends. On giving up it prints what the image reads.
private func waitResumed(_ vm: ShellVM, _ shell: TestShell, past count: Int, _ name: String) -> Bool {
    guard let p = vm.spawn("evaluate:", receiver: "Compiler",
                                arguments: [.string("Smalltalk waitUntilResumed: \(count)")], main: false) else { return false }
    defer { vm.release(p) }
    let ok = drive(vm, margin: "resumeList.\(name).resumed") { vm.state(of: p) == .terminated }
    if !ok {
        let lines = transcriptLines(shell.state.withLock { $0.events })
        print("resume-list \(name): no resume past \(count): resumeCount=\((try? fev(vm, "Smalltalk resumeCount")) ?? "?") resumeErrors=\((try? fev(vm, "Smalltalk resumeErrors")) ?? "?") transcript=\(lines.suffix(6))")
    }
    return ok
}

/// Run `ResumeScenarios selector` in a fresh shell: its answer, the log
/// where it ran and the images it saved.
private func saveScenario(_ selector: String, foreign: Bool = false) throws -> (answer: String, told: String, images: [[UInt8]]) {
    let shell = TestShell()
    let vm = try resumeListShell(scenarioImage, shell, foreign: foreign)
    defer { _ = vm.close() }
    let a = try fev(vm, "ResumeScenarios \(selector)")
    let told = try text(vm, "ResumeScenarios toldText")
    return (a, told, vm.takeSavedImages())
}

@Suite struct ResumeListRoundTripTests {
    /// Told after the restart, not in the run that saved; in the order of
    /// joining (the build's own member first), after the kernel's four (the
    /// Delay step re-armed the pending Delay before the first of them).
    @Test func aJoinedClassIsToldAfterARestartInTheOrderOfJoining() throws {
        let bodyClock = BodyClock("ResumeListRoundTripTests.aJoinedClassIsToldAfterARestartInTheOrderOfJoining"); defer { bodyClock.end() }
        let run = try saveScenario("joinInOrderAndSave")
        #expect(run.answer == "false" && run.told == "" && run.images.count == 1, "\(run.answer) told '\(run.told)' images \(run.images.count)")
        guard let image = run.images.first else { return }
        let shell = TestShell()
        let vm = try resumeListShell(image, shell, workers: 3)
        defer { _ = vm.close() }
        #expect(waitResumed(vm, shell, past: 0, "order"))
        let told = try text(vm, "ResumeScenarios toldText")
        let four = try fev(vm, "(Smalltalk resumeList copyFrom: 1 to: 4) = {Delay. Ephemeron. View. UIEventLoop}")
        let tail = try text(vm, "ResumeScenarios tail: 4")
        let first = try fev(vm, "ResumeScenarios delayStepRanFirst")
        let counts = try fev(vm, "{Smalltalk resumeCount. Smalltalk resumeErrors}")
        print("resume-list order told='\(told)' four=\(four) tail='\(tail)' delayFirst=\(first) counts=\(counts)")
        #expect(told == "ResumeMemberInit ResumeMemberC ResumeMemberFirstTold ResumeMemberB")
        #expect(four == "true" && tail == "ResumeMemberInit ResumeMemberC ResumeMemberFirstTold ResumeMemberB")
        #expect(first == "true", "the Delay step had not run when the first member was told")
        #expect(counts == "#(1 0)")
    }

    /// A member that raises is one Transcript line, counted and kept; the
    /// next member is told and the resume is counted (without the guard the
    /// saver's Process ends at the Error and `resumeCount` stays 0).
    @Test func aMemberThatRaisesIsOneLineAndTheNextIsTold() throws {
        let bodyClock = BodyClock("ResumeListRoundTripTests.aMemberThatRaisesIsOneLineAndTheNextIsTold"); defer { bodyClock.end() }
        let run = try saveScenario("raiseAndSave")
        guard let image = run.images.first else { Issue.record("no image: \(run.answer)"); return }
        let shell = TestShell()
        let vm = try resumeListShell(image, shell)
        defer { _ = vm.close() }
        #expect(waitResumed(vm, shell, past: 0, "raise"))
        let told = try text(vm, "ResumeScenarios toldText")
        let counts = try fev(vm, "{Smalltalk resumeCount. Smalltalk resumeErrors}")
        let last = try text(vm, "Smalltalk lastResumeError")
        let lines = transcriptLines(shell.state.withLock { $0.events }).filter { $0.contains("resume list:") }
        print("resume-list raise told='\(told)' counts=\(counts) last='\(last)' lines=\(lines)")
        #expect(told == "ResumeMemberInit ResumeMemberRaiser ResumeMemberA")
        #expect(counts == "#(1 1)")
        #expect(last == "ResumeMemberRaiser: raised on resume")
        #expect(lines == ["resume list: ResumeMemberRaiser: raised on resume"])
    }

    /// The resume list's follow-up: a member that terminates the Process
    /// telling the list. The resume is still counted and the waiters go on
    /// (the count and the wake are in an `ensure:`); the member after it is
    /// not told, and no error is counted. On bd0c322b the count stayed 0 and
    /// the waiter never went on.
    @Test func aMemberThatTerminatesTheResumeStillLetsTheWaitersGoOn() throws {
        let bodyClock = BodyClock("ResumeListRoundTripTests.aMemberThatTerminatesTheResumeStillLetsTheWaitersGoOn"); defer { bodyClock.end() }
        let run = try saveScenario("terminateAndSave")
        guard let image = run.images.first else { Issue.record("no image: \(run.answer)"); return }
        let shell = TestShell()
        let vm = try resumeListShell(image, shell)
        defer { _ = vm.close() }
        let resumed = waitResumed(vm, shell, past: 0, "terminate")
        var seen = "nil"
        let wentOn = drive(vm, margin: "resumeList.terminate.waiter") {
            seen = (try? fev(vm, "ResumeScenarios seenText")) ?? "?"
            return seen != "nil"
        }
        let told = try text(vm, "ResumeScenarios toldText")
        let counts = try fev(vm, "{Smalltalk resumeCount. Smalltalk resumeErrors}")
        print("resume-list terminate resumed=\(resumed) wentOn=\(wentOn) seen=\(seen) told='\(told)' counts=\(counts)")
        #expect(resumed, "no resume was counted")
        #expect(wentOn && seen == "'ResumeMemberInit ResumeMemberTerminator'", "the waiter: \(seen)")
        #expect(told == "ResumeMemberInit ResumeMemberTerminator", "the member after the terminator was told: \(told)")
        #expect(counts == "#(1 0)")
    }

    /// A class joined and then removed before the save is not told (and
    /// no error is counted for it).
    @Test func aRemovedClassIsNotTold() throws {
        let bodyClock = BodyClock("ResumeListRoundTripTests.aRemovedClassIsNotTold"); defer { bodyClock.end() }
        let run = try saveScenario("removeAndSave")
        guard let image = run.images.first else { Issue.record("no image: \(run.answer)"); return }
        let shell = TestShell()
        let vm = try resumeListShell(image, shell)
        defer { _ = vm.close() }
        #expect(waitResumed(vm, shell, past: 0, "removed"))
        let told = try text(vm, "ResumeScenarios toldText")
        let counts = try fev(vm, "{Smalltalk resumeCount. Smalltalk resumeErrors}")
        let size = try fev(vm, "Smalltalk resumeList size")
        print("resume-list removed told='\(told)' counts=\(counts) listSize=\(size)")
        #expect(told == "ResumeMemberInit ResumeMemberA")
        #expect(counts == "#(1 0)")
        #expect(size == "6")
    }

    /// Saved twice. The first image, resumed, has ResumeMemberB join and
    /// saves again: B is not told in that resume, and told once where the
    /// image it saved resumes. The image the first run saved second never
    /// had B join.
    @Test func aClassThatJoinedInAResumedImageIsToldOnceAfterTheNextSave() throws {
        let bodyClock = BodyClock("ResumeListRoundTripTests.aClassThatJoinedInAResumedImageIsToldOnceAfterTheNextSave"); defer { bodyClock.end() }
        let run = try saveScenario("joinAfterResumeAndSaveAgain")
        #expect(run.answer == "1" && run.images.count == 2, "\(run.answer) images \(run.images.count)")
        guard run.images.count == 2 else { return }
        var again: [[UInt8]] = []
        do {
            let shell = TestShell()
            let vm = try resumeListShell(run.images[0], shell)
            defer { _ = vm.close() }
            #expect(waitResumed(vm, shell, past: 0, "joinAfter.first"))
            #expect(drive(vm, margin: "resumeList.joinAfter.saveAgain") { again += vm.takeSavedImages(); return !again.isEmpty })
            let b = try fev(vm, "ResumeScenarios toldCount: #ResumeMemberB")
            let joined = try fev(vm, "Smalltalk resumeList includes: ResumeMemberB")
            print("resume-list joinAfter first: toldB=\(b) joined=\(joined) saved=\(again.count)")
            #expect(b == "0" && joined == "true")
        }
        if let image = again.first {
            let shell = TestShell()
            let vm = try resumeListShell(image, shell)
            defer { _ = vm.close() }
            #expect(waitResumed(vm, shell, past: 1, "joinAfter.again"))
            let told = try text(vm, "ResumeScenarios toldText")
            print("resume-list joinAfter again: told='\(told)'")
            #expect(told == "ResumeMemberInit ResumeMemberInit ResumeMemberB")
        }
        do {
            let shell = TestShell()
            let vm = try resumeListShell(run.images[1], shell)
            defer { _ = vm.close() }
            #expect(waitResumed(vm, shell, past: 0, "joinAfter.second"))
            let told = try text(vm, "ResumeScenarios toldText")
            print("resume-list joinAfter second: told='\(told)'")
            #expect(told == "ResumeMemberInit")
        }
    }

    /// A Process of a higher priority than the saver that waits for the
    /// resume sees the list told, ResumeMemberSlow included, though that
    /// member gives every other Process turns before it logs.
    @Test func aProcessThatWaitsForTheResumeSeesTheListTold() throws {
        let bodyClock = BodyClock("ResumeListRoundTripTests.aProcessThatWaitsForTheResumeSeesTheListTold"); defer { bodyClock.end() }
        let run = try saveScenario("waiterAndSave")
        guard let image = run.images.first else { Issue.record("no image: \(run.answer)"); return }
        let shell = TestShell()
        let vm = try resumeListShell(image, shell, workers: 3)
        defer { _ = vm.close() }
        var seen = "nil"
        let ok = drive(vm, margin: "resumeList.waiter.seen") {
            seen = (try? fev(vm, "ResumeScenarios seenText")) ?? "?"
            return seen != "nil"
        }
        print("resume-list waiter seen=\(seen) ok=\(ok)")
        #expect(ok, "the waiter never went on: resumeCount \((try? fev(vm, "Smalltalk resumeCount")) ?? "?")")
        #expect(seen == "'ResumeMemberInit ResumeMemberSlow'")
    }

    /// An image saved at a poll (`kajo run --snapshot-at`) runs no kernel
    /// code on resume: nobody is told and the resume is not counted (as
    /// before the list).
    @Test func anImageSavedAtAPollTellsNobody() throws {
        let bodyClock = BodyClock("ResumeListRoundTripTests.anImageSavedAtAPollTellsNobody"); defer { bodyClock.end() }
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        let (vc0, c) = try Headless.configs(o).get()
        var vc = vc0
        vc.snapshotAtPoll = 50
        var oc = c
        oc.onVerifyFailure = .record
        let img = try Image.load(image: scenarioImage, config: oc)
        let vm = VM(image: img, config: vc)
        vm.start()
        let cls = img.om.classOop(img.classIndex(named: "ResumeScenarios")!)
        let p = try #require(vm.spawn(receiver: cls, selector: "joinAndSpin"))
        var images: [[UInt8]] = []
        let t0 = Clock.uptimeNs()
        let bound = 120.0 * driveScale
        while images.isEmpty, Double(Clock.uptimeNs() &- t0) / 1e9 < bound {
            images += vm.takeSavedImages()
            if images.isEmpty { usleep(1000) }
        }
        printMargin("resumeList.poll.saved", .deadline, value: Double(Clock.uptimeNs() &- t0) / 1e9, bound: bound)
        let slow = unsafe vm.state.pointee.slowPolls.pointee.load(ordering: .relaxed)
        print("resume-list poll saving: images=\(images.count) slowPolls=\(slow) snapshots=\(vm.counters[.snapshots]) refused=\(vm.counters[.snapshotsRefused]) refusedPending=\(vm.counters[.snapshotsRefusedPending]) dropped=\(vm.counters[.savesDropped]) state=\(vm.state(of: p))")
        vm.release(p)
        endVM(img, vm)
        let image = try #require(images.first, "no image saved at poll 50 in \(bound) s")
        let (img2, vm2) = try scenarioVM(image, workers: 2)
        let cls2 = img2.om.classOop(img2.classIndex(named: "ResumeScenarios")!)
        let r = try #require(vm2.spawn(receiver: cls2, selector: "pollReport"))
        vm2.waitUntilTerminated(r)
        let v = vm2.result(of: r)
        let report = v.isSmallInteger ? v.smallIntegerValue : -1
        print("resume-list poll report=\(report) resumedProcesses=\(vm2.resumedProcesses.count)")
        vm2.release(r)
        endVM(img2, vm2)
        // 1: ResumeMemberA had joined, nobody was told, resumeCount 0.
        #expect(report == 1)
    }
}

extension ForeignCSuites {
    /// Part 3, with calling C: a class that owns an ExternalBytes allocates
    /// again in its hook; a Process that waited for the resume writes and
    /// reads the new memory; the old launch's memory is a ForeignError, and
    /// dropping it frees nothing in C.
    @Suite struct ResumeListForeignTests {
        @Test func aClassThatOwnsCMemoryAllocatesAgainInItsHook() throws {
            let bodyClock = BodyClock("ResumeListForeignTests.aClassThatOwnsCMemoryAllocatesAgainInItsHook"); defer { bodyClock.end() }
            kt_creset()
            let saved: [UInt8]
            let a0: String
            do {
                let shell = TestShell()
                let vm = try resumeListShell(scenarioImage, shell, foreign: true)
                defer { _ = vm.close() }
                #expect(try fev(vm, "ResumeNativeBuffer saveWithAWaiter") == "false")
                a0 = try fev(vm, "ResumeNativeBuffer bytes address")
                saved = try #require(vm.takeSavedImages().first)
            }
            let frees0 = kt_cfrees()
            let shell = TestShell()
            let vm = try resumeListShell(saved, shell, foreign: true)
            defer { _ = vm.close() }
            var result = "nil"
            let ok = drive(vm, margin: "resumeList.foreign.result") {
                result = (try? fev(vm, "ResumeNativeBuffer result")) ?? "?"
                return result != "nil"
            }
            let oldUse = try fev(vm, "ResumeNativeBuffer oldUse")
            let oldAddress = try fev(vm, "ResumeNativeBuffer oldAddress")
            let newAddress = try fev(vm, "ResumeNativeBuffer bytes address")
            let before = Int(try fev(vm, "Smalltalk registry: [Ephemeron registry size]")) ?? -1
            _ = try fev(vm, "ResumeNativeBuffer dropOld")
            var after = before
            let mourned = drive(vm, margin: "resumeList.foreign.mourned") {
                _ = try? fev(vm, "Smalltalk primGarbageCollect. 0")
                after = Int((try? fev(vm, "Smalltalk registry: [Ephemeron registry size]")) ?? "") ?? -1
                return after == before - 1
            }
            print("resume-list foreign result=\(result) ok=\(ok) oldUse=\(oldUse) old=\(oldAddress) saved=\(a0) new=\(newAddress) mourners=\(before)->\(after) frees=\(kt_cfrees() - frees0)")
            #expect(ok && result == "42", "the waiter's write and read of the new memory: \(result)")
            #expect(oldUse == "1", "the old launch's memory was not a ForeignError")
            #expect(oldAddress == a0 && newAddress != a0)
            #expect(mourned, "the old ExternalBytes' finalizer did not run")
            #expect(kt_cfrees() == frees0, "frees \(kt_cfrees() - frees0)")
        }
    }
}
