// The lookup step (docs/modules/lookup-step.md), part 2: primitive 99,
// `Behavior>>lookupSelector:`, answers the method object the scan written in
// Smalltalk answered, for every class and selector of the kernel's image, and
// after every change of a class; it fails for a receiver that is no class and
// an argument that is no Symbol, and the scan is its fallback.

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoVM
import KajoAOT

/// One built image for the suite: the kernel and `LookupProbe`.
private let lookupImage: [UInt8] = {
    var url = URL(fileURLWithPath: #filePath)
    url.deleteLastPathComponent()
    let fixtures = url.appendingPathComponent("Fixtures/lookup-selector").path
    return try! KernelBuild.build(KernelBuild.sources(in: [kernelDirectory, fixtures])).image
}()

/// The image driven slice by slice, on the worker a test names.
private final class LookupRun {
    let img: Image
    let vm: VM
    let probe: Oop

    init(broken: Bool = false, unnoted: Bool = false, jit: Bool = false) throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        if jit {
            switch JitSetups.make(mode: "hot", image: lookupImage, library: checkoutLowerLibrary) {
            case .success(let setup): setup.apply(to: &o)
            case .failure(let f): throw RunError.vm("the JIT's set-up: \(f.word)")
            }
        }
        var (vc, c) = try Headless.configs(o).get()
        c.testSwitches.lookupSkipsOwnClass = broken
        c.testSwitches.fillsNotNoted = unnoted
        img = try Image.load(image: lookupImage, config: c)
        if let f = Headless.afterLoad(img, &o, &vc) { throw f }
        vm = VM(image: img, config: vc)
        probe = img.om.classOop(img.classIndex(named: "LookupProbe")!)
    }

    /// `LookupProbe selector args`, run to its end on `worker`.
    func answer(_ selector: String, _ args: [Int64] = [], worker: Int = 1) throws -> Int64 {
        let p = try #require(vm.spawn(receiver: probe, selector: selector, arguments: args.map { Oop(smallInteger: $0) }))
        while vm.runOneSlice(worker: worker) {}
        try #require(vm.state(of: p) == .terminated, "\(selector) did not end")
        defer { vm.release(p) }
        if let e = vm.error(of: p) { throw RunError.vm("\(selector): \(e)") }
        let v = vm.result(of: p)
        try #require(v.isSmallInteger, "\(selector) answered no SmallInteger: an error ended it")
        return v.smallIntegerValue
    }

    func end() {
        vm.terminateAll()
        while vm.runOneSlice(worker: 1) {}
        vm.destroy()
        img.destroy()
    }
}

@Suite struct LookupSelectorTests {
    /// Every behavior against every selector. `broken`: the primitive starts
    /// at the superclass.
    @Test(.weeklyUnderSanitizer("LookupSelectorTests.wholeImage"), arguments: [false, true])
    func theWholeImageAnswersAsTheScan(broken: Bool) throws {
        let t = try LookupRun(broken: broken)
        defer { t.end() }
        let t0 = Date()
        let differed = try t.answer("compareEvery:", [997]), asked = try t.answer("asked")
        print("lookupSelector: broken=\(broken) pairs=\(asked) differed=\(differed) in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        #expect(asked > 500_000)
        if broken { #expect(differed > 0) } else { #expect(differed == 0) }
    }

    /// It is the primitive that answers, not the scan behind it: three asks
    /// and a loop's step are a handful of sends, and no primitive fails.
    @Test func thePrimitiveAnswers() throws {
        let t = try LookupRun()
        defer { t.end() }
        let a = t.vm.interpreterCounters
        #expect(try t.answer("askTimes:", [1000]) == 1000)
        let b = t.vm.interpreterCounters
        print("lookupSelector: 3000 asks: sends=\(b.sends - a.sends) primitiveCalls=\(b.primitiveCalls - a.primitiveCalls) failures=\(b.primitiveFailures - a.primitiveFailures)")
        #expect(b.sends - a.sends < 12_000)
        #expect(b.primitiveCalls - a.primitiveCalls >= 3000)
        #expect(b.primitiveFailures == a.primitiveFailures)
    }

    /// Methods installed, replaced and removed, both classes reshaped and
    /// one removed between two asks: each ask answers the method the class has now.
    @Test(arguments: [false, true])
    func aChangedClassAnswersItsNewMethod(broken: Bool) throws {
        let t = try LookupRun(broken: broken)
        defer { t.end() }
        let step = try t.answer("changes")
        print("lookupSelector: broken=\(broken) the first ask that answered another method: \(step)")
        #expect(step == (broken ? 3 : 0))
    }

    /// The same order over two workers: asked on worker 1, installed on
    /// worker 2, asked on worker 1 again.
    @Test(arguments: [false, true])
    func anInstallOnAnotherWorkerIsSeen(broken: Bool) throws {
        let t = try LookupRun(broken: broken)
        defer { t.end() }
        _ = try t.answer("defineSample")
        var whose = [try t.answer("whoseSample")]
        for c: Int64 in [1, 2] {
            _ = try t.answer("installIn:", [c], worker: 2)
            whose.append(try t.answer("whoseSample"))
        }
        print("lookupSelector: broken=\(broken) whose method after each install: \(whose)")
        #expect(whose == (broken ? [0, 1, 1] : [0, 1, 2]))
    }

    /// The lookup caches' emptying (LookupCache.swift): each change of a class,
    /// made on worker 2 while both workers' caches hold the pair, and then a
    /// send of it on worker 2 and on worker 1. `jit`: with native code's own
    /// cache beside the interpreter's (both are filled by an interpreted
    /// send). `unnoted`: a fill leaves no note, so an emptying leaves the
    /// entry, and the send after an install runs the method before it; the
    /// changes after that are not made, since a freed method would be run.
    @Test(arguments: [false, true], [false, true])
    func aSendAfterAChangeFindsTheNewMethod(jit: Bool, unnoted: Bool) throws {
        let t = try LookupRun(unnoted: unnoted, jit: jit)
        defer { t.end() }
        func both() throws -> [Int64] { [try t.answer("sendSample", worker: 2), try t.answer("sendSample", worker: 1)] }
        func owned(_ i: Int) -> Bool { t.vm.host { _ in let w = t.vm.state.worker(i); return unsafe w.pointee.nativeCache != w.pointee.interp.cache } }
        #expect(owned(1) == jit && owned(2) == jit)
        _ = try t.answer("defineSample", worker: 2)
        _ = try t.answer("installIn:", [1], worker: 2)
        var got = [try both()]
        _ = try t.answer("installIn:", [2], worker: 2)
        got.append(try both())
        if unnoted {
            print("lookup cache: jit=\(jit) fills not noted: \(got)")
            #expect(got == [[1, 1], [1, 1]])
            return
        }
        _ = try t.answer("addShape", worker: 2)
        got.append(try both())
        _ = try t.answer("dropSample", worker: 2)
        got.append(try both())
        let freed = try t.answer("freeSample", worker: 2), used = try t.answer("reuseSample", worker: 2)
        got.append(try both())
        print("lookup cache: jit=\(jit) inherited, installed, reshaped, removed, another class of index \(freed) (now \(used)): \(got)")
        #expect(got == [[1, 1], [2, 2], [3, 3], [1, 1], [7, 7]])
        #expect(freed == used)
    }

    /// What is no class or no Symbol fails, the VM's own objects and an Array
    /// with the slots of a class among them, and so does another count of
    /// arguments; two good asks beside them do not.
    @Test func whatIsNoClassOrNoSymbolFails() throws {
        let files = miniKernel + [
            ("ObjectExtras.st", Array("""
            Extension { #name : #Object }

            Object >> primLookup: s [ <primitive: 99> ^ #refused ]
            Object >> primLookup: s with: t [ <primitive: 99> ^ #refused ]
            Object >> primLookupNothing [ <primitive: 99> ^ #refused ]
            Object >> slotAt: i [ <primitive: 117> ^ nil ]
            """.utf8)),
            tonel("D", "Object", """
            D >> mine [ ^ 1 ]
            D class >> refusals [
                | n method asClass |
                n := 0.
                method := D primLookup: #mine.
                asClass := {D slotAt: 1. D slotAt: 2. D slotAt: 3. D slotAt: 4. D slotAt: 5}.
                {3. $a. 2.5. nil. true. 'mine'. #mine. #(1 2 3 4 5). asClass. D new. [3]. method. D slotAt: 2. method slotAt: 1} do: [:r |
                    (r primLookup: #mine) == #refused ifTrue: [n := n + 1]].
                {3. $a. 2.5. nil. true. 'mine'. #(1 2). asClass. D. D new. [3]. method. D slotAt: 2. method slotAt: 1} do: [:s |
                    (D primLookup: s) == #refused ifTrue: [n := n + 1]].
                (D primLookup: #mine with: #mine) == #refused ifTrue: [n := n + 1].
                D primLookupNothing == #refused ifTrue: [n := n + 1].
                method class == (D slotAt: 2) class ifTrue: [^ -1].
                (method slotAt: 6) == #mine ifFalse: [^ -2].
                (D primLookup: #nobodyUnderstandsThis) == nil ifFalse: [^ -3].
                (D class primLookup: #refusals) == nil ifTrue: [^ -4].
                (D primLookup: #refusals) == nil ifFalse: [^ -5].
                ^ n
            ]
            """),
        ]
        let n = try runClassSide(files, "D", "refusals")
        print("lookupSelector: refused \(n) of 30")
        #expect(n == 30)
    }
}
