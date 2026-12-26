// Calling C, part 1's follow-up (docs/modules/ffi-call.md, "The follow-up"):
// the four faults the main session found after the hand-back, each with the
// test that fails on 7b8c6f4 and passes after its fix.
//
//   1. a binding called through super ran the override twice on its first
//      call (the body made the call again by selector);
//   2. two workers resolving one binding: the second one's insert freed the
//      signature the first one was calling with;
//   3. ExternalBytes>>free freed and then marked, so a termination between
//      the two, or two senders at once, freed twice;
//   4. `kajo run` never ended once an Ephemeron existed (the finalization
//      Process waits for ever).

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoAOT
@testable import KajoCompiler
@testable import KajoVM

/// A subclass that overrides bindings and calls super, a probe of
/// ExternalBytes, and the counting C library for `LibC`.
let followupSource = """
"Overrides FT's bindings and calls super (the follow-up's item 1)."
Class { #name : #FTSub, #superclass : #FT, #classInstVars : [ 'times' ] }

{ #category : #a }
FTSub class >> times [
\t^ times ifNil: [0]
]

{ #category : #a }
FTSub class >> u64echo: v [
\ttimes := self times + 1.
\t^ (super u64echo: v) + 1
]

{ #category : #a }
FTSub class >> lsum: b n: n [
	"Calling C, part 2, part 4: a length checked through super."
	times := self times + 1.
	^ super lsum: b n: n
]

{ #category : #a }
FTSub class >> i64: v [
\t| x |
\tx := self i32: 5.
\t^ (super i64: v) + x
]

"""

let freeProbeSource = """
"One ExternalBytes at a time, its address, and the ways to free it (the follow-up's item 3)."
Class { #name : #FreeProbe, #superclass : #Object, #classInstVars : [ 'b', 'a', 'd' ] }

{ #category : #a }
FreeProbe class >> make [
\tb := ExternalBytes new: 16.
\ta := b address.
\t^ 0
]

{ #category : #a }
FreeProbe class >> derive [
	"Calling C, part 2, part 6: an address made from the ExternalBytes, which keeps it alive."
	d := b + 4.
	^ 0
]

{ #category : #a }
FreeProbe class >> dropDerived [
	d := nil.
	^ 0
]

{ #category : #a }
FreeProbe class >> address [
\t^ a
]

{ #category : #a }
FreeProbe class >> freeIt [
\tb free.
\t^ 0
]

{ #category : #a }
FreeProbe class >> freeQuietly [
\t[b free] on: ForeignError do: [:e | ^ 1].
\t^ 0
]

{ #category : #a }
FreeProbe class >> use [
\t[b at: 1] on: ForeignError do: [:e | ^ 1].
\t^ 0
]

{ #category : #a }
FreeProbe class >> drop [
\tb := nil.
\t^ 0
]

{ #category : #a }
FreeProbe class >> collect [
\tSmalltalk primGarbageCollect.
\t^ 0
]

{ #category : #a }
FreeProbe class >> mourners [
\t^ Smalltalk registry: [Ephemeron registry size]
]

"""

/// Bindings of FT that count C calls, one per round of the removal test.
let removeProbeSelectors = ["count", "countLarge", "countStr"]

let removeProbeSource = """
"Sends one of FT's counting bindings by its number, and removes it (the follow-up's item 1)."
Class { #name : #RemoveProbe, #superclass : #Object }

{ #category : #a }
RemoveProbe class >> selectors [
\t^ #(\(removeProbeSelectors.map { "#" + $0 }.joined(separator: " ")))
]

{ #category : #a }
RemoveProbe class >> call: k [
\t[FT perform: (self selectors at: k)] on: MessageNotUnderstood do: [:e | ^ -1].
\t^ FT countNow
]

{ #category : #a }
RemoveProbe class >> remove: k [
\tFT class removeSelector: (self selectors at: k).
\t^ 0
]

"""

let followupImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + [
        ("FT.class.st", Array(foreignBindingSource.utf8), nil), ("FTSub.class.st", Array(followupSource.utf8), nil),
        ("FreeProbe.class.st", Array(freeProbeSource.utf8), nil), ("RemoveProbe.class.st", Array(removeProbeSource.utf8), nil),
    ]
    return try! KernelBuild.build(files).image
}()

/// The counting C library standing in for the process's own (`LibC`'s
/// library '').
let countingLibC: [String: UInt] = {
    var t: [String: UInt] = [:]
    t["malloc"] = UInt(bitPattern: unsafe unsafeBitCast(kt_cmalloc as @convention(c) (UInt64) -> UnsafeMutableRawPointer?, to: UnsafeRawPointer.self))
    t["free"] = UInt(bitPattern: unsafe unsafeBitCast(kt_cfree as @convention(c) (UnsafeMutableRawPointer?) -> Void, to: UnsafeRawPointer.self))
    t["memcpy"] = UInt(bitPattern: unsafe unsafeBitCast(kt_cmemcpy as @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, UInt64) -> UnsafeMutableRawPointer?, to: UnsafeRawPointer.self))
    return t
}()

func followupShell(workers: Int = 2, engine: ForeignEngine = KajoForeign.engine, keep: Int? = nil,
                           image: [UInt8] = followupImage, gc: String = "cm",
                           switches: ForeignTestSwitches = ForeignTestSwitches()) throws -> ShellVM {
    var o = Headless.Options()
    o.heapMiB = 256
    o.workers = workers
    o.gc = gc
    o.foreign = ForeignConfig(engine: engine, libraries: ["kajo-test": foreignTestLibrary, "": countingLibC], switches: switches)
    o.keepSavedImages = keep
    let vm = try ShellVM(image: image, options: o, callbacks: TestShell().callbacks)
    vm.start()
    return vm
}

private func spawnExpr(_ vm: ShellVM, _ expr: String) throws -> ShellProcess {
    try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)]))
}

// MARK: - 1: an override that calls super

@Suite(.serialized) struct ForeignSuperTests {
    /// The override runs once a call, the first call included, and answers
    /// the binding's value plus one (on 7b8c6f4 the first call ran the
    /// override twice: times 2 and 9 + 2).
    @Test func aBindingCalledThroughSuperRunsTheOverrideOnce() throws {
        let bodyClock = BodyClock("ForeignFollowupTests.aBindingCalledThroughSuperRunsTheOverrideOnce"); defer { bodyClock.end() }
        let vm = try followupShell()
        defer { _ = vm.close() }
        let first = try fev(vm, "FTSub u64echo: 9")
        let t1 = try fev(vm, "FTSub times")
        let second = try fev(vm, "FTSub u64echo: 9")
        let t2 = try fev(vm, "FTSub times")
        print("foreign super first=\(first) times=\(t1) second=\(second) times=\(t2)")
        #expect(first == "10" && t1 == "1", "first \(first) times \(t1)")
        #expect(second == "10" && t2 == "2", "second \(second) times \(t2)")
    }

    /// An override that calls another binding not yet resolved before super.
    @Test func anOverrideThatCallsAnotherUnresolvedBindingFirst() throws {
        let bodyClock = BodyClock("ForeignFollowupTests.anOverrideThatCallsAnotherUnresolvedBindingFirst"); defer { bodyClock.end() }
        let vm = try followupShell()
        defer { _ = vm.close() }
        let first = try fev(vm, "FTSub i64: 10")
        let second = try fev(vm, "FTSub i64: 10")
        print("foreign super-other first=\(first) second=\(second)")
        #expect(first == "15" && second == "15", "\(first) \(second)")
    }

    /// `perform:` of a binding: its first call and its second.
    @Test func performOfABinding() throws {
        let bodyClock = BodyClock("ForeignFollowupTests.performOfABinding"); defer { bodyClock.end() }
        let vm = try followupShell()
        defer { _ = vm.close() }
        let a = try fev(vm, "FT perform: #u64echo: with: 77")
        let b = try fev(vm, "FT perform: #u64echo: with: 78")
        #expect(a == "77" && b == "78", "\(a) \(b)")
    }

    /// A binding removed while its body runs (its first call, before the
    /// call is made: the resolution in Kajo), at each poll in turn: the
    /// sender's call is made once with the method it was, and a later send
    /// finds no method. (A removal can land while C runs since calling C,
    /// part 3: no stop waits for a call. The call goes on with the function
    /// it was given; `ForeignAwayHoldTests.aBindingCompiledAgainAndRemoved
    /// WhileItsCallIsOut` holds that case.)
    @Test func aBindingRemovedWhileItsBodyRunsCallsTheMethodItWas() throws {
        let bodyClock = BodyClock("ForeignFollowupTests.aBindingRemovedWhileItsBodyRunsCallsTheMethodItWas"); defer { bodyClock.end() }
        let t = try FreeStepped(preemptEveryPoll: true, probe: "RemoveProbe")
        var bad: [String] = [], landed = 0
        for k in 1...removeProbeSelectors.count {
            kt_count_reset()
            let p = try t.spawn("call:", Oop(smallInteger: Int64(k)))
            var steps = 0
            while steps < k * 3, t.vm.state(of: p) == .ready, t.vm.runOneSlice(worker: 1) { steps += 1 }
            if t.vm.state(of: p) != .terminated { landed += 1 }
            let r = try t.spawn("remove:", Oop(smallInteger: Int64(k)))
            t.settle()
            let got = t.vm.result(of: p), removed = t.vm.result(of: r)
            t.vm.release(p)
            t.vm.release(r)
            let again = try t.answer("call:", Oop(smallInteger: Int64(k)))
            // call: answers the count of C calls (kt_count_now) after the
            // binding, or -1 when the send found no method.
            if got != Oop(smallInteger: 1) || removed != Oop(smallInteger: 0) || again != -1 {
                bad.append("k \(k): got \(got) removed \(removed) again \(String(describing: again))")
            }
        }
        print("foreign removed-in-body bindings=\(removeProbeSelectors.count) landedInBody=\(landed) bad=\(bad.count) \(bad.prefix(4))")
        #expect(bad.isEmpty, "\(bad.prefix(6))")
        #expect(landed > 0)
        t.end()
    }
}

// MARK: - 2: two workers resolve one binding

private final class RaceLook: Sendable {
    struct S { var prepares = 0; var inCall: Set<UInt> = []; var calls = 0; var releasedInCall = 0; var released = false }
    let s = Mutex(S())
}

@Suite(.serialized) struct ForeignResolveRaceTests {
    /// Both workers past the table's first look before either inserts; the
    /// second inserts only once the first is inside its call, and the call
    /// waits for a release (2 s): no signature is released while a call
    /// uses it (on 7b8c6f4 `releasedInCall=1`). Held through the engine's
    /// own closures, with no seam in the VM (the main session's test).
    @Test func aSignatureInUseIsNotFreedByASecondResolution() throws {
        let bodyClock = BodyClock("ForeignFollowupTests.aSignatureInUseIsNotFreedByASecondResolution"); defer { bodyClock.end() }
        let look = RaceLook()
        let real = KajoForeign.engine
        func until(_ s: Double, _ f: (inout RaceLook.S) -> Bool) -> Bool {
            let t = Date()
            while Date().timeIntervalSince(t) < s { if look.s.withLock({ f(&$0) }) { return true }; usleep(200) }
            return false
        }
        let engine = unsafe ForeignEngine(
            prepare: { k, r, sizes in
                let mine = look.s.withLock { $0.prepares += 1; return $0.prepares }
                let t = Date()
                while Date().timeIntervalSince(t) < 10 {
                    let go = look.s.withLock { mine == 1 ? $0.prepares >= 2 : ($0.calls >= 1) }
                    if go { break }
                    usleep(100)
                }
                return unsafe real.prepare(k, r, sizes)
            },
            release: { sig in
                let key = unsafe UInt(bitPattern: sig)
                look.s.withLock { if $0.inCall.contains(key) { $0.releasedInCall += 1 }; $0.released = true }
                // Not freed while in use: the test reports, it does not crash.
            },
            call: { sig, fn, r, a in
                let key = unsafe UInt(bitPattern: sig)
                let first = look.s.withLock { $0.inCall.insert(key); $0.calls += 1; return $0.calls == 1 }
                if first { let t = Date(); while Date().timeIntervalSince(t) < 2 { if look.s.withLock({ $0.released }) { break }; usleep(100) } }
                unsafe real.call(sig, fn, r, a)
                look.s.withLock { _ = $0.inCall.remove(key) }
            })
        let vm = try followupShell(workers: 4, engine: engine)
        defer { _ = vm.close() }
        _ = try fev(vm, "2 timesRepeat: [[[FT neg8] on: Error do: [:e | e]] fork]. 1")
        let done = until(compilerTestsUnderThreadSanitizer ? 120 : 20) { $0.calls >= 2 }
        let s = look.s.withLock { $0 }
        print("foreign resolve-race prepares=\(s.prepares) calls=\(s.calls) releasedInCall=\(s.releasedInCall) released=\(s.released) done=\(done)")
        #expect(done, "the two calls were not made")
        #expect(s.prepares == 2 && s.releasedInCall == 0)
    }
}

// MARK: - 3: ExternalBytes>>free

/// The follow-up image driven slice by slice on one worker (as the Monitor's
/// termination test drives `wait`), with the counting C library.
private final class FreeStepped {
    let img: Image
    let vm: VM
    let cls: Oop

    init(preemptEveryPoll: Bool, probe: String = "FreeProbe") throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary, "": countingLibC])
        let (c0, c) = try Headless.configs(o).get()
        var vc = c0
        if preemptEveryPoll { vc.stress = .preemptEveryPoll }
        var oc = c
        oc.onVerifyFailure = .record
        img = try Image.load(image: followupImage, config: oc)
        vm = VM(image: img, config: vc)
        cls = img.om.classOop(img.classIndex(named: probe)!)
    }

    func spawn(_ selector: String, _ args: Oop...) throws -> Oop { try #require(vm.spawn(receiver: cls, selector: selector, arguments: args)) }

    func settle() { for _ in 0..<20_000 where vm.runOneSlice(worker: 1) {} }

    func answer(_ selector: String, _ args: Oop...) throws -> Int64? {
        let p = try #require(vm.spawn(receiver: cls, selector: selector, arguments: args))
        settle()
        defer { vm.release(p) }
        let v = vm.result(of: p)
        return v.isSmallInteger ? v.smallIntegerValue : nil
    }

    func end() {
        vm.terminateAll()
        settle()
        #expect(img.om.counters.verifierFailures == 0)
        vm.destroy()
        img.destroy()
    }
}

extension ForeignCSuites {
@Suite(.serialized) struct ExternalBytesFreeTests {
    /// `free` is stopped at each poll in turn and terminated there, then
    /// freed again by another sender: each address reaches C's free at most
    /// once, and after the finalizer has run for every dropped one, never
    /// twice. On 7b8c6f4 a termination between C's free and the marks let
    /// the second sender free again.
    @Test func aTerminationAtEveryPollOfFreeFreesAtMostOnce() throws {
        kt_creset()
        let t = try FreeStepped(preemptEveryPoll: true)
        var reachedEnd = false
        var landed = 0, leaked = 0
        var bad: [String] = []
        for k in 1...400 where !reachedEnd {
            #expect(try t.answer("make") == 0)
            let a = UInt64(try #require(try t.answer("address")))
            let p = try t.spawn("freeIt")
            var steps = 0
            while steps < k, t.vm.state(of: p) == .ready, t.vm.runOneSlice(worker: 1) { steps += 1 }
            if t.vm.state(of: p) == .terminated { reachedEnd = true; t.vm.release(p); continue }
            landed += 1
            #expect(t.vm.interruptProcess(p, kind: 1))
            t.settle()
            t.vm.release(p)
            _ = try t.answer("freeQuietly")
            let n = kt_cfrees_of(a)
            if n == 0 { leaked += 1 }
            if n > 1 { bad.append("k \(k): \(n) frees") }
        }
        _ = try t.answer("drop")
        for _ in 0..<4 { _ = try t.answer("collect") }
        let doubles = kt_cdouble_frees()
        print("foreign free-every-poll polls=\(landed) leaked=\(leaked) bad=\(bad.count) doubles=\(doubles) frees=\(kt_cfrees()) \(bad.prefix(6))")
        #expect(reachedEnd, "free never ran to its end in 400 polls")
        #expect(landed >= 3, "terminations landed at \(landed) polls")
        #expect(bad.isEmpty, "\(bad.count) of \(landed): \(bad.prefix(8))")
        #expect(doubles == 0, "doubles=\(doubles)")
        t.end()
    }

    /// Two senders of `free` at once, the second started j polls after the
    /// first: one frees, the other is told it was freed.
    @Test func twoSendersOfFreeAtOnceFreeOnce() throws {
        kt_creset()
        let t = try FreeStepped(preemptEveryPoll: true)
        var bad: [String] = []
        for j in 0..<60 {
            #expect(try t.answer("make") == 0)
            let a = UInt64(try #require(try t.answer("address")))
            let p = try t.spawn("freeQuietly")
            var steps = 0
            while steps < j, t.vm.state(of: p) == .ready, t.vm.runOneSlice(worker: 1) { steps += 1 }
            let q = try t.spawn("freeQuietly")
            t.settle()
            let rp = t.vm.result(of: p), rq = t.vm.result(of: q)
            t.vm.release(p)
            t.vm.release(q)
            let n = kt_cfrees_of(a)
            let told = [rp, rq].filter { $0 == Oop(smallInteger: 1) }.count
            if n != 1 || told != 1 { bad.append("j \(j): frees \(n) told \(told)") }
        }
        print("foreign free-two-senders rounds=60 bad=\(bad.count) doubles=\(kt_cdouble_frees()) \(bad.prefix(6))")
        #expect(bad.isEmpty, "\(bad.prefix(8))")
        t.end()
    }

    /// The finalizer frees a forgotten ExternalBytes once, counted on the C
    /// side after a collection.
    @Test func theFinalizerFreesOnceCountedInC() throws {
        kt_creset()
        let vm = try followupShell()
        defer { _ = vm.close() }
        #expect(try fev(vm, "FreeProbe make") == "0")
        let a = UInt64(try fev(vm, "FreeProbe address"))!
        let before = Int(try fev(vm, "FreeProbe mourners")) ?? -1
        _ = try fev(vm, "FreeProbe drop")
        var after = before
        let ok = drive(vm) {
            _ = try? fev(vm, "FreeProbe collect")
            after = Int((try? fev(vm, "FreeProbe mourners")) ?? "") ?? -1
            return kt_cfrees_of(a) >= 1 && after == before - 1
        }
        for _ in 0..<3 { _ = try fev(vm, "FreeProbe collect") }
        print("foreign finalizer frees=\(kt_cfrees_of(a)) mourners=\(before)->\(after) ok=\(ok)")
        #expect(ok && kt_cfrees_of(a) == 1 && kt_cdouble_frees() == 0)
    }

    /// An image saved with an ExternalBytes in it: in the next launch each
    /// use is a ForeignError and its finalizer frees nothing (counted).
    @Test func aSavedImagesExternalBytesFreesNothingInTheNextLaunch() throws {
        kt_creset()
        let saved: [UInt8]
        do {
            let vm = try followupShell(keep: 1)
            defer { _ = vm.close() }
            #expect(try fev(vm, "FreeProbe make") == "0")
            _ = try fev(vm, "Smalltalk snapshot: nil. 0")
            saved = try #require(vm.takeSavedImages().first)
        }
        let frees0 = kt_cfrees()
        let vm = try followupShell(image: saved)
        defer { _ = vm.close() }
        let use = try fev(vm, "FreeProbe use")
        let freed = try fev(vm, "FreeProbe freeQuietly")
        let before = Int(try fev(vm, "FreeProbe mourners")) ?? -1
        _ = try fev(vm, "FreeProbe drop")
        var after = before
        let mourned = drive(vm) {
            _ = try? fev(vm, "FreeProbe collect")
            after = Int((try? fev(vm, "FreeProbe mourners")) ?? "") ?? -1
            return after == before - 1
        }
        print("foreign saved use=\(use) free=\(freed) mourners=\(before)->\(after) frees=\(kt_cfrees() - frees0)")
        #expect(use == "1" && freed == "1")
        #expect(mourned, "the finalizer did not run")
        #expect(kt_cfrees() == frees0, "frees \(kt_cfrees() - frees0)")
    }
}
}

// MARK: - 4: a run with an Ephemeron ends

private func runImage(_ extensionSource: String) throws -> [UInt8] {
    let files = try KernelBuild.sources(in: [kernelDirectory]) + [("UndefinedObject.extension.st", Array(extensionSource.utf8), nil)]
    return try KernelBuild.build(files).image
}

private let ephemeronRunSource = """
Extension { #name : #UndefinedObject }

{ #category : #try }
UndefinedObject >> run: w of: n [
\tEphemeron key: Object new value: 1 finalizer: [:v | nil].
\t^ 1
]

"""

private let forkedRunSource = """
Extension { #name : #UndefinedObject }

{ #category : #try }
UndefinedObject >> run: w of: n [
\tEphemeron key: Object new value: 1 finalizer: [:v | nil].
\t[(Delay forMilliseconds: 400) wait. Transcript showLine: 'forked-done'] fork.
\t^ 1
]

"""

/// `Headless.run` on a thread of its own, waited for at most `bound`
/// seconds: its outcome, or nil when it did not end (the thread is left).
private func boundedRun(_ image: [UInt8], _ o: Headless.Options, bound: Double) -> Headless.Outcome? {
    final class Box: @unchecked Sendable { var outcome: Headless.Outcome?; let done = DispatchSemaphore(value: 0) }
    let box = Box()
    let th = Thread { box.outcome = Headless.run(image: image, options: o); box.done.signal() }
    th.stackSize = 8 << 20
    th.start()
    let t0 = Date()
    let ended = box.done.wait(timeout: .now() + bound) == .success
    printMargin("foreign.runEnds", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
    return ended ? box.outcome : nil
}

@Suite(.serialized) struct RunWithAnEphemeronTests {
    /// A program that made an Ephemeron ends, interpreted and under the
    /// hot JIT (on 7b8c6f4 it never ended: the finalization Process waits).
    @Test(arguments: ["interpreter", "jit-hot"])
    func aRunWithAnEphemeronEnds(engine: String) throws {
        let bodyClock = BodyClock("ForeignFollowupTests.aRunWithAnEphemeronEnds.\(engine)"); defer { bodyClock.end() }
        let image = try runImage(ephemeronRunSource)
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 1
        if engine == "jit-hot" {
            switch JitSetups.make(mode: "hot", image: image, environment: jitServeSettings, library: checkoutLowerLibrary) {
            case .success(let setup): setup.apply(to: &o)
            case .failure(let f): Issue.record("set-up: \(f.word)"); return
            }
        }
        let out = boundedRun(image, o, bound: compilerTestsUnderThreadSanitizer ? 600 : 60)
        print("foreign ephemeron-run engine=\(engine) ended=\(out != nil) checksum=\(String(describing: out?.checksum))")
        let o2 = try #require(out, "the run did not end")
        #expect((try? o2.checksum.get()) == 1, "\(o2.checksum)")
    }

    /// A program whose Process forks another that is still working does not
    /// end before the forked one: the run takes the forked Delay's 400 ms.
    @Test func aRunWaitsForAForkedProcessThatStillWorks() throws {
        let bodyClock = BodyClock("ForeignFollowupTests.aRunWaitsForAForkedProcessThatStillWorks"); defer { bodyClock.end() }
        let image = try runImage(forkedRunSource)
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 1
        let out = boundedRun(image, o, bound: compilerTestsUnderThreadSanitizer ? 600 : 60)
        print("foreign forked-run ended=\(out != nil) ms=\(out?.milliseconds ?? -1)")
        let o2 = try #require(out, "the run did not end")
        #expect((try? o2.checksum.get()) == 1)
        #expect(o2.milliseconds >= 380, "ended after \(o2.milliseconds) ms")
    }
}
