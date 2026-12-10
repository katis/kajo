import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// The native tier, compiling in the process, part 2a
// (docs/modules/native-tier-compile.md, "The machinery in parts"): code
// compiled into memory of the process before the start, bound as a module
// file's code is, and given back at the VM's end. The kernels and the
// images' tests run compiled in memory in the native gates
// (scripts/native-check.sh, the configuration `memory`); here: that the
// code is the object file's, that a region the VMs share gives back what
// each took, two VMs compiling at once, and the refusals. ThreadSanitizer
// sees the Swift side only: the region's lock, its mapping and the code
// are the lowering's (Rust, not instrumented) and the generated code's.

/// The memory front of the library the native tests use.
private var library: String? { NativeTest.lowerLibrary }

/// The image's methods (every one) compiled into memory: the module, its
/// owner and the report.
private func compiled(_ src: String, region: CodeRegion?, options: AOTOptions = CompileMode.all.options)
    throws -> (NativeModule?, NativeCodeOwner?, MemoryReport) {
    let rt = try Runtime(src, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let im = rt.image
    return AOTLowering.memory(im.nativeMethodInfos(), nilOop: im.nilObject.raw, trueOop: im.trueObject.raw,
                              falseOop: im.falseObject.raw, specialSelectors: im.nativeSpecialSelectors, options: options,
                              region: region, library: library)
}

/// The object file's report for the same methods and options.
private func objectReport(_ src: String, options: AOTOptions = CompileMode.all.options) throws -> LoweringReport {
    let rt = try Runtime(src, background: 1, start: false, native: false)
    defer { rt.stop(verifyHeap: false) }
    let im = rt.image
    let path = NativeTest.directory.appendingPathComponent("kajo-memory-object-\(UUID().uuidString).o").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    switch AOTLowering.object(im.nativeMethodInfos(), nilOop: im.nilObject.raw, trueOop: im.trueObject.raw,
                              falseOop: im.falseObject.raw, specialSelectors: im.nativeSpecialSelectors, options: options,
                              to: path, library: library) {
    case .success(let r): return r
    case .failure(let e): throw NativeTest.CompileError(description: "\(e)")
    }
}

/// One VM over `src` with `module` (and its owner) bound at start: the
/// answer to `selector` `argument`, the sends and the native sends.
private func run(_ src: String, _ selector: String, _ argument: Int64, module: NativeModule?, owner: NativeCodeOwner?)
    throws -> (result: Int64?, sends: UInt64, nativeSends: UInt64, bound: Int) {
    let rt = try Runtime(src, background: 1, configure: { $0.nativeCodeOwner = owner }, native: false, module: module)
    let p = rt.spawn(selector, [Oop(smallInteger: argument)])
    #expect(rt.waitAllTerminated())
    let r = (rt.result(p), rt.vm.interpreterCounters.sends, rt.vm.nativeCounters.nativeSends, rt.vm.nativeBoundCount)
    rt.stop()
    return r
}

@Suite struct CompiledInMemoryTests {
    /// The code in memory is the object file's: lowered from one text (the
    /// facts' digest), the same counts, and in a VM the same answers, sends
    /// and native sends as the object file's module.
    @Test func codeInMemoryIsLoweredFromTheObjectFilesFactsAndRunsAsItDoes() throws {
        let cases: [(String, String, Int64, Int64)] = [(twoSendsProgram, "two:", 20, 40), (quotientProgram, "q:", 17, 3),
                                                       (operandAcrossPolls, "acc:", 3000, 9000)]
        for (src, selector, argument, want) in cases {
            for mode in [CompileMode.all, .product] {
                let (module, owner, r) = try compiled(src, region: nil, options: mode.options)
                #expect(r.cause == nil, "\(r.message)")
                let o = try objectReport(src, options: mode.options)
                print("compile-memory agrees \(selector) \(mode): methods \(r.methods) groups \(r.groups) resume \(r.resumePoints) functions \(r.functions) code \(r.codeBytes) data \(r.dataBytes) toggles \(r.toggles) facts \(r.factsDigest) object \(o.factsDigest)")
                #expect(r.factsDigest == o.factsDigest && !r.factsDigest.isEmpty)
                #expect((r.methods, r.groups, r.declined, r.resumePoints, r.functions, r.excluded)
                        == (o.methods, o.groups, o.declined, o.resumePoints, o.functions, o.excluded))
                #if canImport(Darwin)
                #expect(r.toggles == 2)
                #endif
                let objectModule = try NativeTest.lowered(for: try Runtime(src, background: 1, start: false, native: false).image,
                                                          options: mode.options)
                let m = try run(src, selector, argument, module: module, owner: owner)
                let k = try run(src, selector, argument, module: objectModule, owner: nil)
                #expect(m.result == want && k.result == want, "\(selector): \(String(describing: m.result))")
                #expect((m.sends, m.nativeSends, m.bound) == (k.sends, k.nativeSends, k.bound),
                        "\(selector) \(mode): memory \(m), object file \(k)")
                #expect(owner?.isEnded == true, "the VM's end gave the code back")
            }
        }
    }

    /// More VMs than the region holds without the give-back each compile,
    /// run and end, one after another: the region's high-water mark stays
    /// what one compile takes, and every arena goes back.
    @Test func manyVMsEachCompileAndGiveBackInARegionThatHoldsAFew() throws {
        guard let region = CodeRegion.make(bytes: 2 << 20, library: library) else { throw NativeTest.CompileError(description: "no region") }
        // What the region holds without the give-back: compiles kept until
        // one finds it full.
        var kept: [NativeCodeOwner] = []
        var full: MemoryReport? = nil
        while full == nil && kept.count < 64 {
            let (_, owner, r) = try compiled(operandAcrossPolls, region: region)
            if let owner { kept.append(owner) } else { full = r }
        }
        let holds = kept.count
        #expect(full?.cause == .full, "the region never filled: \(holds) compiles")
        for o in kept { o.end() }
        kept = []
        #expect(region.stats(library: library).live == 0)
        let vms = 2 * holds + 2
        for i in 0..<vms {
            let (module, owner, r) = try compiled(operandAcrossPolls, region: region)
            #expect(r.cause == nil, "VM \(i): \(r.message)")
            let m = try run(operandAcrossPolls, "acc:", 3000, module: module, owner: owner)
            #expect(m.result == 9000 && m.nativeSends > 0, "VM \(i): \(m)")
            #expect(owner?.isEnded == true && region.stats(library: library).live == 0, "VM \(i)'s end gave its code back")
        }
        let s = region.stats(library: library)
        print("compile-memory many-vms vms=\(vms) holds=\(holds) regionBytes=\(s.bytes) codeHigh=\(s.codeHigh) dataHigh=\(s.dataHigh) compiles=\(s.compiles) givenBack=\(s.givenBack) full=\(s.full) live=\(s.live)")
        #expect(s.live == 0 && s.codeBlocks == 0 && s.dataBlocks == 0)
        #expect(s.givenBack == s.compiles, "every compile's arena went back")
        #expect(s.codeHigh <= s.bytes / 2 && s.dataHigh <= s.bytes / 2)
        #expect(region.free(library: library))
    }

    /// Two VMs compile into one region at once, each on a thread of its
    /// own, run and end, several rounds: the answers right and every arena
    /// back (under ThreadSanitizer in the gates).
    @Test func twoVMsCompileAtOnceAndEach() throws {
        guard let region = CodeRegion.make(bytes: 32 << 20, library: library) else { throw NativeTest.CompileError(description: "no region") }
        let failures = Mutex<[String]>([])
        let rounds = 4
        let done = Atomic<Int>(0)
        // Both threads start at a gate, so their compiles overlap.
        let gate = DispatchSemaphore(value: 0)
        let group = DispatchGroup()
        for t in 0..<2 {
            group.enter()
            let th = Thread {
                defer { group.leave() }
                gate.wait()
                for i in 0..<rounds {
                    do {
                        let (module, owner, r) = try compiled(operandAcrossPolls, region: region)
                        guard r.cause == nil else { failures.withLock { $0.append("thread \(t) round \(i): \(r.message)") }; continue }
                        let m = try run(operandAcrossPolls, "acc:", 3000, module: module, owner: owner)
                        if m.result != 9000 || m.nativeSends == 0 || owner?.isEnded != true {
                            failures.withLock { $0.append("thread \(t) round \(i): \(m) ended \(String(describing: owner?.isEnded))") }
                        }
                    } catch {
                        failures.withLock { $0.append("thread \(t) round \(i): \(error)") }
                    }
                }
                done.add(1, ordering: .relaxed)
            }
            th.start()
        }
        gate.signal()
        gate.signal()
        let bound = underThreadSanitizer ? 600.0 : 120.0
        let t0 = Date()
        let finished = group.wait(timeout: .now() + bound) == .success
        printMargin("compileMemory.twoAtOnce", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
        #expect(finished, "the two threads did not end in \(bound) s (\(done.load(ordering: .relaxed)) of 2)")
        guard finished else { return }
        let s = region.stats(library: library)
        print("compile-memory two-at-once rounds=\(2 * rounds) compiles=\(s.compiles) givenBack=\(s.givenBack) codeHigh=\(s.codeHigh) dataHigh=\(s.dataHigh) live=\(s.live)")
        for f in failures.withLock({ $0 }) { Issue.record("\(f)") }
        #expect(s.compiles == 2 * rounds && s.givenBack == s.compiles && s.live == 0)
        #expect(region.free(library: library))
    }

    /// A region the system refuses (the seam: as a hardened process without
    /// the entitlement) is a cause with the system's line, maps nothing,
    /// and the program runs interpreted.
    @Test func aRefusedRegionIsACauseAndTheRunGoesOnInterpreted() throws {
        guard let region = CodeRegion.make(bytes: 1 << 20, refuse: true, library: library) else { throw NativeTest.CompileError(description: "no region") }
        let (module, owner, r) = try compiled(operandAcrossPolls, region: region)
        print("compile-memory refused cause=\(r.cause?.rawValue ?? "-") message=\(r.message)")
        #expect(module == nil && owner == nil && r.cause == .refused && r.cause?.goesOn == true)
        #expect(r.message.contains("was refused"))
        // Part 2c, step 0d: the message names the likely reason.
        #if os(macOS)
        #expect(r.message.contains("com.apple.security.cs.allow-jit"), "\(r.message)")
        #endif
        let m = try run(operandAcrossPolls, "acc:", 3000, module: nil, owner: nil)
        #expect(m.result == 9000 && m.nativeSends == 0)
        let s = region.stats(library: library)
        #expect(!s.mapped && s.refused == 1 && s.live == 0)
    }

    /// `--compile`'s values and refusals, and what each mode lowers.
    @Test func theOptionsAndTheirRefusals() {
        guard case .failure(let e) = CompileMode.parse("every") else { Issue.record("every parsed"); return }
        #expect(e.reason == "--compile takes all (every method) or product (kajo aot's subset rule), not every")
        #expect(CompileMode.all.options.subset == nil && !CompileMode.all.options.lowerColdSendHelper)
        #expect(CompileMode.product.options.loweringArguments == AOTOptions().loweringArguments)
        #expect(CompileMode.product.options.subset != nil)
        #expect(CompileMode.refusal(native: true, releaseImage: false)?.contains("part 2b") == true)
        #expect(CompileMode.refusal(native: false, serving: true, releaseImage: false)?.contains("does not serve") == true)
        #expect(CompileMode.refusal(native: false, releaseImage: true)?.contains("release image") == true)
        #expect(CompileMode.refusal(native: false, releaseImage: false) == nil)
        #expect(MemoryCause.full.goesOn && MemoryCause.refused.goesOn && !MemoryCause.lowering.goesOn && !MemoryCause.facts.goesOn)
    }

}
