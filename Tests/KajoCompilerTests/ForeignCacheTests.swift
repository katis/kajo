// Calling C, part 2, part 7 (docs/modules/ffi-buffers.md): a worker's line
// of the last binding it called, and what makes it stale. The VM is driven
// by hand so each call runs on the worker the test names. A forward (the
// seam `VM.forwardMethods`, as a reshape forwards) bumps the table's
// generation; the line is then planted to name another binding's method,
// as the forwarded method's freed oop given to a new binding would: the
// product looks the binding up and calls its own function, and the broken
// variant `cacheIgnoresGeneration` calls the old one. Another worker's
// resolution makes the line stale too, and the line is filled again.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

private let cacheProbeSource = """
"Calling C, part 2, part 7: FT's echo and xor bindings, called on the worker the test names."
Class { #name : #CacheProbe, #superclass : #Object }

{ #category : #a }
CacheProbe class >> echo [
\t^ (FT u64echo: 9) = 9 ifTrue: [1] ifFalse: [2]
]

{ #category : #a }
CacheProbe class >> xor [
\t^ (FT u64: 9) = 9 ifTrue: [1] ifFalse: [2]
]

{ #category : #a }
CacheProbe class >> other [
\t^ FT i64: 5
]
"""

private let cacheImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + [
        ("FT.class.st", Array(foreignBindingSource.utf8), nil), ("CacheProbe.class.st", Array(cacheProbeSource.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

private final class CacheStepped {
    let img: Image
    let vm: VM
    let probe: Oop

    init(_ switches: ForeignTestSwitches) throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 3
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: switches)
        let (vc, c) = try Headless.configs(o).get()
        var oc = c
        oc.onVerifyFailure = .record
        img = try Image.load(image: cacheImage, config: oc)
        vm = VM(image: img, config: vc)
        probe = img.om.classOop(img.classIndex(named: "CacheProbe")!)
    }

    /// `CacheProbe selector` run to its end on `worker`: its answer.
    func answer(_ selector: String, worker: Int) throws -> Int64? {
        let p = try #require(vm.spawn(receiver: probe, selector: selector))
        for _ in 0..<20_000 where vm.runOneSlice(worker: worker) {}
        defer { vm.release(p) }
        #expect(vm.state(of: p) == .terminated)
        let v = vm.result(of: p)
        return v.isSmallInteger ? v.smallIntegerValue : nil
    }

    /// FT's class-side method `selector`.
    func ft(_ selector: String) -> Oop {
        let meta = img.metaclassIndex(of: img.classIndex(named: "FT")!)
        return img.lookup(meta, img.symbol(selector)!)!
    }

    var line: ForeignCacheLine { vm.inspect { _ in unsafe vm.state.worker(1).pointee.foreignCache } }

    func end() {
        vm.terminateAll()
        for _ in 0..<20_000 where vm.runOneSlice(worker: 1) {}
        #expect(img.om.counters.verifierFailures == 0)
        vm.destroy()
        img.destroy()
    }
}

/// The state a forward leaves, held: worker 1's line names the echo
/// binding; the echo method is forwarded (the generation moves); the line
/// is planted to name the xor binding's method with the echo's entry. The
/// xor call on worker 1: its answer (2 is kt_u64's, 1 kt_echo_u64's) and
/// the line's fills.
private func staleLine(broken: Bool) throws -> (answer: Int64?, fills: UInt64, line: String) {
    var sw = ForeignTestSwitches()
    sw.cacheIgnoresGeneration = broken
    let t = try CacheStepped(sw)
    defer { t.end() }
    // Each binding resolved (its first call goes through its body, 176),
    // then called through 173, which fills the line.
    #expect(try t.answer("xor", worker: 1) == 2)
    #expect(try t.answer("xor", worker: 1) == 2)
    #expect(try t.answer("echo", worker: 1) == 1)
    #expect(try t.answer("echo", worker: 1) == 1)
    let echo = t.ft("u64echo:"), xor = t.ft("u64:")
    let before = t.line
    #expect(before.method == echo.raw, "the line names \(before.method), not the echo binding \(echo.raw)")
    let g0 = t.vm.life.foreign.generation.load(ordering: .relaxed)
    #expect(t.vm.forwardMethods([echo], to: [xor]), "\(t.vm.lastForwardRefusal ?? "-")")
    let g1 = t.vm.life.foreign.generation.load(ordering: .relaxed)
    t.vm.inspect { _ in unsafe t.vm.state.worker(1).pointee.foreignCache.method = xor.raw }
    let fills0 = t.line.fills
    let a = try t.answer("xor", worker: 1)
    let fills = t.line.fills - fills0
    let line = "foreign cache stale broken=\(broken) generation=\(g0)->\(g1) answer=\(a.map(String.init) ?? "nil") fills=\(fills)"
    print(line)
    #expect(g1 > g0, "the forward did not move the generation")
    return (a, fills, line)
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignCacheTests {
    /// The product: the stale line is looked up again, and the binding's
    /// own function is called.
    @Test func aLineAForwardLeftIsLookedUpAgain() throws {
        let r = try staleLine(broken: false)
        #expect(r.answer == 2 && r.fills == 1, Comment(rawValue: r.line))
    }

    /// The broken variant: the old function is called.
    @Test func withNoGenerationTheOldFunctionIsCalled() throws {
        let r = try staleLine(broken: true)
        #expect(r.answer == 1 && r.fills == 0, Comment(rawValue: r.line))
    }

    /// Another worker's resolution moves the generation: worker 1's next
    /// call of its line looks up again (the same entry) and answers right.
    @Test func anotherWorkersResolutionMakesTheLineStale() throws {
        let t = try CacheStepped(ForeignTestSwitches())
        defer { t.end() }
        #expect(try t.answer("echo", worker: 1) == 1)
        #expect(try t.answer("echo", worker: 1) == 1)
        let f0 = t.line.fills, h0 = t.line.hits
        #expect(try t.answer("echo", worker: 1) == 1)
        let hit = t.line.hits - h0
        #expect(try t.answer("other", worker: 2) == 5)
        #expect(try t.answer("echo", worker: 1) == 1)
        let fills = t.line.fills - f0
        print("foreign cache resolution hit=\(hit) fills=\(fills)")
        #expect(hit == 1 && fills == 1)
    }
}
}
