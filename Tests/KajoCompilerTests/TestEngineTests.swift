// Step 3 of docs/modules/loop-pin-hot-default.md: `kajo test` runs under
// the hot JIT by default on macOS, and falls back to the interpreter with a
// line that says why whenever the default cannot compile; `--jit off` names
// the interpreter; every summary and every run line names its engine. The
// tests start the `kajo` built beside this bundle (as ServeSignalTests do),
// or the one KAJO_ENGINE_TEST_KAJO names (a run by hand against another
// build: the start's, where they fail).

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoVM

private final class EngineBundleMarker {}

/// The `kajo` these tests run.
private func engineKajo() -> String? {
    if let k = ProcessInfo.processInfo.environment["KAJO_ENGINE_TEST_KAJO"] { return k }
    let dir = Bundle(for: EngineBundleMarker.self).bundleURL.deletingLastPathComponent()
    let path = dir.appendingPathComponent("kajo").path
    return FileManager.default.isExecutableFile(atPath: path) ? path : nil
}

/// A pipe's bytes, written by its reader thread before the group's leave
/// and read after the group's wait.
private final class PipeText: @unchecked Sendable { var data = Data() }

/// `.build/lower/release/libkajo_lower.dylib` of the checkout this file is in
/// (scripts/lower-build.sh builds it; the test gates build it first).
private let engineLowerLibrary: String = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return url.appendingPathComponent(".build/lower/release/libkajo_lower.dylib").path
}()

/// What one `kajo` run gave: its exit status and its standard error.
private struct EngineRun {
    var status: Int32
    var stderr: String
    var stdout: String
    var lines: [String] { stderr.split(separator: "\n").map(String.init) }
    /// The summary line that carries `verify=` (`kajo test: engine=...`).
    var summary: String { lines.first { $0.hasPrefix("kajo test:") && $0.contains(" verify=") } ?? "" }
}

/// Runs `kajo` with `arguments` and `environment` added, 600 s at most.
private func runKajo(_ arguments: [String], environment: [String: String] = [:]) throws -> EngineRun {
    let kajo = try #require(engineKajo(), "no kajo beside the test bundle; swift build --build-tests builds it")
    let p = Process()
    p.executableURL = URL(fileURLWithPath: kajo)
    p.arguments = arguments
    var env = ProcessInfo.processInfo.environment
    // The lowering's library of this checkout, named outright: a `kajo`
    // finds it only under the `.build` above itself, and a build whose
    // scratch path lies elsewhere (a sanitizer build by hand) would fall
    // back for that reason alone. A test that hides it names another file.
    if env["KAJO_LOWER_LIB"] == nil, FileManager.default.fileExists(atPath: engineLowerLibrary) { env["KAJO_LOWER_LIB"] = engineLowerLibrary }
    for (k, v) in environment { env[k] = v }
    p.environment = env
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    try p.run()
    // Both pipes drained on threads of their own while the process runs.
    let o = PipeText(), e = PipeText()
    let g = DispatchGroup()
    g.enter()
    Thread { o.data = out.fileHandleForReading.readDataToEndOfFile(); g.leave() }.start()
    g.enter()
    Thread { e.data = err.fileHandleForReading.readDataToEndOfFile(); g.leave() }.start()
    let t0 = Date()
    let bound = compilerTestsUnderThreadSanitizer ? 1800.0 : 600.0
    while p.isRunning && Date().timeIntervalSince(t0) < bound { usleep(20_000) }
    if p.isRunning {
        p.terminate()
        Issue.record("kajo \(arguments) did not end in \(bound) s")
    }
    p.waitUntilExit()
    g.wait()
    printMargin("engine.run", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
    return EngineRun(status: p.terminationStatus, stderr: String(decoding: e.data, as: UTF8.self), stdout: String(decoding: o.data, as: UTF8.self))
}

/// The kernel and the fixture project (a development image: no release
/// flag) written once to a file of this process.
private let engineImagePath: String = {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-engine-\(getpid()).img").path
    FileManager.default.createFile(atPath: path, contents: Data(projectImage))
    return path
}()

/// The same sources built as a release image.
private let engineReleaseImagePath: String = {
    var o = KernelBuild.Options()
    o.release = true
    let bytes = try! KernelBuild.build(KernelBuild.sources(in: [kernelDirectory, projectFixtureDirectory]), options: o).image
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-engine-release-\(getpid()).img").path
    FileManager.default.createFile(atPath: path, contents: Data(bytes))
    return path
}()

/// A few of the kernel's tests: enough to run, short under the sanitizer.
private let engineFilter = ["--filter", "BooleanTest"]

@Suite(.serialized) struct TestEngineTests {
    @Test func theDefaultIsTheHotJITAndTheSummarySaysSo() throws {
        let r = try runKajo(["test", engineImagePath] + engineFilter)
        #expect(r.status == 0, "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=jit-hot "), "\(r.stderr)")
        #expect(!r.summary.contains("fallback="), "\(r.summary)")
        #expect(r.lines.contains { $0.hasPrefix("native: ") && $0.contains("\"jit\":\"hot\"") }, "\(r.stderr)")
        #expect(!r.stderr.contains("the tests run interpreted"), "\(r.stderr)")
    }

    @Test func withNoLoweringTheDefaultRunsInterpretedAndSaysWhy() throws {
        let r = try runKajo(["test", engineImagePath] + engineFilter, environment: ["KAJO_LOWER_LIB": "/nonexistent/libkajo_lower.dylib"])
        #expect(r.status == 0, "\(r.stderr)")
        #expect(r.stderr.contains("kajo test: the default engine is the hot JIT, and no lowering was found"), "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=interpreter fallback=no-lowering "), "\(r.stderr)")
        #expect(!r.lines.contains { $0.hasPrefix("native: ") }, "\(r.stderr)")
    }

    @Test func withTheRegionRefusedTheDefaultRunsInterpretedAndSaysWhy() throws {
        let r = try runKajo(["test", engineImagePath] + engineFilter, environment: ["KAJO_COMPILE_REFUSE": "1"])
        #expect(r.status == 0, "\(r.stderr)")
        #expect(r.stderr.contains("kajo test: the default engine is the hot JIT, and its first unit was not made"), "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=interpreter fallback=refused "), "\(r.stderr)")
    }

    /// The two causes no environment of a real run can make (a lowering of
    /// another interface, a region full before the first unit) through the
    /// seam KAJO_JIT_DEFAULT_SEAM, which only the default reads.
    @Test(arguments: [("interface", "the lowering's memory front speaks another interface"), ("full", "its first unit was not made")])
    func aSeamedCauseRunsInterpretedAndSaysWhy(_ cause: String, _ text: String) throws {
        let r = try runKajo(["test", engineImagePath] + engineFilter, environment: ["KAJO_JIT_DEFAULT_SEAM": cause])
        #expect(r.status == 0, "\(r.stderr)")
        #expect(r.stderr.contains("kajo test: the default engine is the hot JIT, and \(text)"), "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=interpreter fallback=\(cause) "), "\(r.stderr)")
    }

    @Test func aReleaseImageRunsInterpretedWithNoLineOfComplaint() throws {
        let r = try runKajo(["test", engineReleaseImagePath] + engineFilter)
        #expect(r.status == 0, "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=interpreter "), "\(r.stderr)")
        #expect(!r.summary.contains("fallback="), "\(r.summary)")
        #expect(!r.stderr.contains("the default engine"), "\(r.stderr)")
    }

    @Test func jitOffRunsNoCompileThread() throws {
        let r = try runKajo(["test", engineImagePath, "--jit", "off"] + engineFilter)
        #expect(r.status == 0, "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=interpreter "), "\(r.stderr)")
        // No native event: no compile thread, no unit, no counter.
        #expect(!r.lines.contains { $0.hasPrefix("native: ") }, "\(r.stderr)")
        #expect(!r.stdout.contains("\"kind\":\"native\""))
        let both = try runKajo(["test", engineImagePath, "--jit", "off", "--compile", "all"] + engineFilter)
        #expect(both.status == 2 && both.stderr.contains("--jit off names the interpreter"), "\(both.stderr)")
    }

    @Test func anExplicitHotJITWithNoLoweringStillExitsOne() throws {
        let r = try runKajo(["test", engineImagePath, "--jit", "hot"] + engineFilter, environment: ["KAJO_LOWER_LIB": "/nonexistent/libkajo_lower.dylib"])
        #expect(r.status == 1, "\(r.stderr)")
        #expect(r.stderr.contains("kajo: --jit: "), "\(r.stderr)")
        #expect(!r.stderr.contains("the default engine"), "\(r.stderr)")
    }

    /// The hot JIT's set-up, step 1 (docs/modules/jit-setup.md): unit 0
    /// is made after the host's own load, and what it refuses reads as it
    /// did when it was made before. An explicit `--jit hot` whose region is
    /// refused says so and runs interpreted; one whose first unit fails
    /// (the seam KAJO_JIT_UNIT0_FAIL) stops `kajo` with exit 1 before any
    /// test; the default falls back with its line and the word `lowering`.
    @Test func anExplicitJitWhoseRegionIsRefusedGoesOnInterpreted() throws {
        let r = try runKajo(["test", engineImagePath, "--jit", "hot"] + engineFilter, environment: ["KAJO_COMPILE_REFUSE": "1"])
        #expect(r.status == 0, "\(r.stderr)")
        #expect(r.lines.filter { $0.hasPrefix("kajo: --jit: ") && $0.hasSuffix("; the run goes on interpreted") }.count == 1, "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=interpreter "), "\(r.stderr)")
        #expect(!r.summary.contains("fallback="), "\(r.summary)")
    }

    @Test func anExplicitJitWhoseFirstUnitFailsStopsBeforeAnyTest() throws {
        let r = try runKajo(["test", engineImagePath, "--jit", "hot"] + engineFilter, environment: ["KAJO_JIT_UNIT0_FAIL": "1"])
        #expect(r.status == 1, "\(r.stderr)")
        #expect(r.lines.contains("kajo: --jit: the test seam fails its lowering (KAJO_JIT_UNIT0_FAIL)"), "\(r.stderr)")
        #expect(r.summary.isEmpty, "\(r.stderr)")
        #expect(!r.stdout.contains("\"kind\":\"test."), "\(r.stdout.prefix(400))")
    }

    @Test func aDefaultWhoseFirstUnitFailsRunsInterpretedAndSaysWhy() throws {
        let r = try runKajo(["test", engineImagePath] + engineFilter, environment: ["KAJO_JIT_UNIT0_FAIL": "1"])
        #expect(r.status == 0, "\(r.stderr)")
        #expect(r.lines.filter { $0 == "kajo test: the default engine is the hot JIT, and its first unit was not made: the test seam fails its lowering (KAJO_JIT_UNIT0_FAIL); the tests run interpreted (--jit off names the interpreter)" }.count == 1, "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=interpreter fallback=lowering "), "\(r.stderr)")
        #expect(!r.lines.contains { $0.hasPrefix("native: ") }, "\(r.stderr)")
    }

    /// The broken variant (KAJO_JIT_BROKEN=nosecondhalf): the options get
    /// the compile thread and no second half, so no unit 0. The VM's
    /// configuration refuses it with its line; `kajo test` exits 2 and
    /// nothing traps.
    @Test func theBrokenVariantWithNoSecondHalfIsRefusedWithItsLine() throws {
        let r = try runKajo(["test", engineImagePath, "--jit", "hot"] + engineFilter, environment: ["KAJO_JIT_BROKEN": "nosecondhalf"])
        print("jit-setup broken status=\(r.status) stderr=\(r.lines.suffix(3))")
        #expect(r.status == 2, "\(r.stderr)")
        #expect(r.lines.contains { $0.hasPrefix("kajo test: ") && $0.contains("--jit: needs its trampoline unit") }, "\(r.stderr)")
    }

    /// Where an image may be saved, step 0c: an image that does not load
    /// makes no VM, so the JIT's second half never runs, and the summary
    /// names no engine as run: `engine=none` and the asked JIT's state
    /// (`jit=hot jitState=never-ran`), the default's and the explicit
    /// option's alike. On the start both read `engine=jit-hot`.
    @Test(arguments: [false, true])
    func anImageThatDoesNotLoadNamesNoEngineAsRun(_ explicit: Bool) throws {
        let dir = try temporaryDirectory("engine-bad")
        defer { try? FileManager.default.removeItem(at: dir) }
        let bad = dir.appendingPathComponent("bad.img").path
        FileManager.default.createFile(atPath: bad, contents: Data("garbage".utf8))
        let r = try runKajo(["test", bad] + (explicit ? ["--jit", "hot"] : []) + engineFilter)
        #expect(r.status == 2, "\(r.stderr)")
        #expect(r.summary.hasPrefix("kajo test: engine=none jit=hot jitState=never-ran "), "\(r.stderr)")
        #expect(r.stderr.contains("kajo test: load error: "), "\(r.stderr)")
        #expect(!r.summary.contains("fallback="), "\(r.summary)")
    }

    @Test func aRunStaysInterpretedAndItsLineNamesTheEngine() throws {
        let dir = try temporaryDirectory("engine-run")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("seven.kasm").path
        try "method UndefinedObject run:of: temps=0\n  push_int 7\n  return_top\nend\n".write(toFile: file, atomically: true, encoding: .utf8)
        let r = try runKajo(["run", file, "--workers", "1"])
        #expect(r.status == 0, "\(r.stderr)")
        let line = r.stdout.split(separator: "\n").last.map(String.init) ?? ""
        #expect(line.hasPrefix("checksum=7 ") && line.hasSuffix(" engine=interpreter"), "\(r.stdout) \(r.stderr)")
        let off = try runKajo(["run", file, "--workers", "1", "--jit", "off"])
        #expect(off.stdout.split(separator: "\n").last.map(String.init)?.hasSuffix(" engine=interpreter") == true, "\(off.stdout) \(off.stderr)")
    }
}
