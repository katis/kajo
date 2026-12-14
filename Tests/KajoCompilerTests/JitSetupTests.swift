// The hot JIT's set-up, step 1 (docs/modules/jit-setup.md): a launch under
// the JIT loads its image once, in the host's own load, and walks no
// method's facts unless the mode is `product` (once there). Each test counts
// the loads and the walks of its own set-up on its own thread
// (`ImageLoadTally.counting`), for the three hosts: a `ShellRuntime` made the
// shells' way, `Headless.test` (what `kajo test` runs) and a `DevTarget` (a
// serving `kajo`). On b1a89b0 with the tally alone each read two loads and
// one walk (~/kajo-scratch/jit-setup/step1/).
//
// The broken variant (KAJO_JIT_BROKEN=nosecondhalf in the environment the
// set-up is handed): the second half never runs, so the options carry the
// compile thread with no unit 0, and the VM's configuration refuses it with
// its line; nothing traps.

import Foundation
import Testing
@testable import KajoApp
import KajoAppJit
@testable import KajoAOT
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoVM

extension MainThreadSuites {
@Suite(.serialized) struct JitSetupTests {
    @MainActor private static let platform = PropertyPlatform()

    @MainActor private func runtime(_ mode: String, _ env: [String: String] = [:]) throws -> (ShellRuntime, ImageLoadTally) {
        var o = Headless.Options()
        o.workers = 2
        o.heapMiB = 512
        let choice = AppEngineChoice(mode: mode, byDefault: false, jit: KajoAppJit.compiler, environment: shellJitEnvironment(env))
        return try ImageLoadTally.counting {
            try ShellRuntime(imagePath: shellEngineImageFile, options: o, platform: Self.platform, events: { _ in }, engine: choice)
        }
    }

    /// `hot` and `all` in a shell's runtime: one load (the ShellVM's), no
    /// walk of the facts, and the engine said.
    @Test(arguments: ["hot", "all"]) @MainActor func aShellRuntimeUnderTheJitLoadsItsImageOnce(_ mode: String) throws {
        let (rt, tally) = try runtime(mode)
        defer { rt.vm.close() }
        print("jit-setup shell mode=\(mode) loads=\(tally.loads) facts=\(tally.facts) engine=\(rt.engine) result=\(rt.engineResult)")
        #expect(tally.loads == 1, "loads=\(tally.loads)")
        #expect(tally.facts == 0, "facts=\(tally.facts)")
        #expect(rt.engine == "jit-\(mode)")
        #expect(rt.engineResult == AppEngineResult())
    }

    /// `product`: one load, the facts walked once (the subset rule reads
    /// them), from the host's own load.
    @Test @MainActor func aProductShellRuntimeWalksTheFactsOnceOverItsOneLoad() throws {
        let (rt, tally) = try runtime("product")
        defer { rt.vm.close() }
        print("jit-setup shell mode=product loads=\(tally.loads) facts=\(tally.facts) engine=\(rt.engine)")
        #expect(tally.loads == 1, "loads=\(tally.loads)")
        #expect(tally.facts == 1, "facts=\(tally.facts)")
        #expect(rt.engine == "jit-product")
        rt.start()
        let p = try #require(rt.vm.spawn("classCount", receiver: "Smalltalk"))
        rt.vm.waitUntilTerminated(p)
        #expect((rt.vm.result(of: p)?.int ?? 0) > 100)
        rt.vm.release(p)
    }

    /// Step 2b: the window's counters. Interpreted there are none; under
    /// the hot JIT they read and only grow.
    @Test @MainActor func theJitWindowIsReadUnderTheJitAndIsNilInterpreted() throws {
        var o = Headless.Options()
        o.workers = 2
        o.heapMiB = 512
        let plain = try ShellRuntime(imagePath: shellEngineImageFile, options: o, platform: Self.platform, events: { _ in })
        #expect(plain.vm.jitWindow() == nil)
        plain.vm.close()
        let (rt, _) = try runtime("hot")
        defer { rt.vm.close() }
        rt.start()
        let a = try #require(rt.vm.jitWindow())
        for _ in 0..<3 {
            let p = try #require(rt.vm.spawn("classCount", receiver: "Smalltalk"))
            rt.vm.waitUntilTerminated(p)
            rt.vm.release(p)
        }
        let b = try #require(rt.vm.jitWindow())
        print("jit-setup window a=\(a) b=\(b)")
        #expect(b.ticks >= a.ticks && b.entered >= a.entered && b.lowered >= a.lowered && b.compileCpuNs >= a.compileCpuNs)
        #expect(b.ticksMain <= b.ticks && b.flushesMain <= b.flushes)
    }

    /// `kajo test`'s way: the set-up, then `Headless.test` over the same
    /// bytes. One load, no walk, and the tests ran under the compile thread.
    @Test func aTestRunUnderTheJitLoadsItsImageOnce() throws {
        var o = Headless.Options()
        o.heapMiB = 512
        let lines = Lines()
        let (r, tally) = ImageLoadTally.counting { () -> Result<Int64, Headless.Failure> in
            switch JitSetups.make(mode: "hot", image: kernelImage, environment: jitServeSettings, library: checkoutLowerLibrary) {
            case .success(let setup): setup.apply(to: &o)
            case .failure(let f): return .failure(.unsupported("set-up: \(f.word)"))
            }
            return Headless.test(image: kernelImage, arguments: ["--test", "WeakTest>>testWeakArrayLosesItsReferent"], options: o) { lines.add($0) }
        }
        let native = lines.all.map { String(decoding: $0, as: UTF8.self) }.first { $0.contains("\"kind\":\"native\"") } ?? ""
        print("jit-setup test loads=\(tally.loads) facts=\(tally.facts) result=\(r) native=\(native.prefix(200))")
        #expect((try? r.get()) == 0, "\(r)")
        #expect(tally.loads == 1, "loads=\(tally.loads)")
        #expect(tally.facts == 0, "facts=\(tally.facts)")
        #expect(native.contains("\"jit\":\"hot\""), "\(native)")
    }

    /// A serving `kajo`'s way: the set-up, then a `DevTarget` over the same
    /// bytes. One load, no walk, and the target says `jit-hot`.
    @Test func aTargetUnderTheJitLoadsItsImageOnce() throws {
        let (target, tally) = try ImageLoadTally.counting { () throws -> DevTarget in
            var o = Headless.Options()
            o.workers = 2
            o.heapMiB = 512
            switch JitSetups.make(mode: "hot", image: projectImage, environment: jitServeSettings, library: checkoutLowerLibrary) {
            case .success(let setup): setup.apply(to: &o)
            case .failure(let f): throw ProtocolError("set-up: \(f.word)")
            }
            return try DevTarget(image: projectImage, options: o, socket: socketNames.next())
        }
        defer { target.close() }
        print("jit-setup target loads=\(tally.loads) facts=\(tally.facts) engine=\(target.vm.engine)")
        #expect(tally.loads == 1, "loads=\(tally.loads)")
        #expect(tally.facts == 0, "facts=\(tally.facts)")
        #expect(target.vm.engine == "jit-hot")
    }
}
}  // extension MainThreadSuites
