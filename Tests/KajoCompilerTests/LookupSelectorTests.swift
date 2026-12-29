// The lookup step (docs/modules/lookup-step.md), part 2: primitive 99,
// `Behavior>>lookupSelector:`, answers the method object the scan written in
// Smalltalk answered, for every class and selector of the kernel's image, and
// after every change of a class; it fails for a receiver that is no class and
// an argument that is no Symbol, and the scan is its fallback.

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoVM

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

    init(broken: Bool = false) throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        let (vc, c) = try Headless.configs(o).get()
        var oc = c
        oc.testSwitches.lookupSkipsOwnClass = broken
        img = try Image.load(image: lookupImage, config: oc)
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
