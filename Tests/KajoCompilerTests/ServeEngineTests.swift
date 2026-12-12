// Serving under the JIT (docs/modules/jit-serving.md): what a serving
// `kajo run <image> --protocol <socket>` says and refuses, run as the `kajo`
// built beside this bundle (as ServeSignalTests and TestEngineTests do), or
// the one KAJO_ENGINE_TEST_KAJO names (a run by hand against another build:
// the start's, where the new tests fail).
//
// The token line is read into memory only and never printed, recorded or
// written.

import Foundation
import Synchronization
import Testing
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoVM

private final class ServeEngineMarker {}

/// The `kajo` these tests run.
func servedKajo() -> String? {
    if let k = ProcessInfo.processInfo.environment["KAJO_ENGINE_TEST_KAJO"] { return k }
    let dir = Bundle(for: ServeEngineMarker.self).bundleURL.deletingLastPathComponent()
    let path = dir.appendingPathComponent("kajo").path
    return FileManager.default.isExecutableFile(atPath: path) ? path : nil
}

/// `.build/lower/release/libkajo_lower.dylib` of the checkout this file is
/// in (scripts/lower-build.sh builds it; the test gates build it first).
let checkoutLowerLibrary: String = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return url.appendingPathComponent(".build/lower/release/\(AOTLoweringName.library)").path
}()

enum AOTLoweringName {
    #if os(Linux)
    static let library = "libkajo_lower.so"
    #else
    static let library = "libkajo_lower.dylib"
    #endif
}

/// What the reader threads of a `ServedProcess` fill: held by them, not by
/// the process object, so that the object's `deinit` (which kills the
/// `kajo`) is not held back by a thread that reads until the `kajo` ends.
final class ServedOutput: @unchecked Sendable {
    let state = Mutex<(out: [String], err: [String], token: String?, outEnded: Bool, errEnded: Bool)>(([], [], nil, false, false))
    let tokenSeen = DispatchSemaphore(value: 0)

    func read(_ handle: FileHandle, isOut: Bool) {
        let t = Thread { [self] in
            var pending = Data()
            while true {
                let d = handle.availableData
                if d.isEmpty { break }
                pending.append(d)
                while let nl = pending.firstIndex(of: 10) {
                    let line = String(decoding: pending[pending.startIndex..<nl], as: UTF8.self)
                    pending.removeSubrange(pending.startIndex...nl)
                    let isToken = isOut && line.hasPrefix("kajo: token ")
                    state.withLock { s in
                        if isToken { s.token = String(line.dropFirst("kajo: token ".count)) } else if isOut { s.out.append(line) } else { s.err.append(line) }
                    }
                    if isToken { tokenSeen.signal() }
                }
            }
            state.withLock { s in if isOut { s.outEnded = true } else { s.errEnded = true } }
            if isOut { tokenSeen.signal() }
        }
        t.name = "kajo-test-served-\(isOut ? "out" : "err")"
        t.start()
    }
}

/// A `kajo` started with arguments, its two outputs read on threads of
/// their own as lines (the token line kept apart), ended by its pid on
/// every path (`deinit` kills one still running).
final class ServedProcess: @unchecked Sendable {
    let process = Process()
    private let output = ServedOutput()
    private let exited = DispatchSemaphore(value: 0)
    let directory: String

    /// `arguments` after `kajo`; `environment` added to this process's, with
    /// KAJO_LOWER_LIB naming the checkout's library unless it is given.
    init(_ arguments: [String], environment: [String: String] = [:], directory: String) throws {
        let kajo = try #require(servedKajo(), "no kajo beside the test bundle; swift build --build-tests builds it")
        self.directory = directory
        process.executableURL = URL(fileURLWithPath: kajo)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        if env["KAJO_LOWER_LIB"] == nil, FileManager.default.fileExists(atPath: checkoutLowerLibrary) { env["KAJO_LOWER_LIB"] = checkoutLowerLibrary }
        for (k, v) in environment { env[k] = v }
        process.environment = env
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        let e = exited
        process.terminationHandler = { _ in e.signal() }
        try process.run()
        output.read(out.fileHandleForReading, isOut: true)
        output.read(err.fileHandleForReading, isOut: false)
    }

    /// The token line's token, waiting at most `bound` seconds (nil when the
    /// output ended first or the bound ran out).
    func token(within bound: Double) -> String? {
        _ = output.tokenSeen.wait(timeout: .now() + bound)
        output.tokenSeen.signal()
        return output.state.withLock { $0.token }
    }

    var out: [String] { output.state.withLock { $0.out } }
    var err: [String] { output.state.withLock { $0.err } }

    /// Waits for the exit at most `bound` seconds; true when it exited.
    func waitExit(_ bound: Double) -> Bool {
        guard exited.wait(timeout: .now() + bound) == .success else { return false }
        exited.signal()
        // The outputs end after the exit; wait for both readers (bounded).
        for _ in 0..<500 where !output.state.withLock({ $0.outEnded && $0.errEnded }) { usleep(10_000) }
        return true
    }

    /// Sends `sig` and waits for the exit (true when it exited in `bound`).
    func signal(_ sig: Int32, within bound: Double) -> Bool {
        kill(process.processIdentifier, sig)
        return waitExit(bound)
    }

    /// Kills a `kajo` still running (SIGKILL) and waits for it.
    func kill9() {
        guard process.isRunning else { return }
        kill(process.processIdentifier, SIGKILL)
        _ = exited.wait(timeout: .now() + 60)
    }

    deinit {
        kill9()
        try? FileManager.default.removeItem(atPath: directory)
    }
}

/// A fresh directory of this test process for one served `kajo`.
func servedDirectory(_ name: String) throws -> String {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("kajo-served-\(getpid())-\(name)").path
    try? fm.removeItem(atPath: dir)
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
}

@Suite(.serialized) struct ServeEngineTests {
    /// Step 0d: `--snapshot-at` beside `--protocol` is refused with a line
    /// and exit 2. On the start the target served and said nothing (the
    /// option reached no VM): this test then kills it after its bound.
    @Test func snapshotAtBesideProtocolIsRefused() throws {
        let dir = try servedDirectory("snapshot-at")
        let image = dir + "/kernel.img"
        #expect(FileManager.default.createFile(atPath: image, contents: Data(kernelImage)))
        let p = try ServedProcess(["run", image, "--protocol", dir + "/t.sock", "--snapshot-at", "5", "--snapshot-to", dir + "/s.img"],
                                  directory: dir)
        let bound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
        let t0 = Date()
        let ended = p.waitExit(bound)
        printMargin("serve.snapshotAt.refused", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
        print("serve snapshot-at ended=\(ended) status=\(ended ? p.process.terminationStatus : -1) err=\(p.err) out=\(p.out)")
        #expect(ended, "a serving kajo with --snapshot-at served for \(bound) s instead of refusing")
        guard ended else { return }
        #expect(p.process.terminationStatus == 2)
        #expect(p.err.contains { $0.hasPrefix("kajo: --snapshot-at does not serve") }, "\(p.err)")
        #expect(!FileManager.default.fileExists(atPath: dir + "/t.sock"))
    }
}

/// What one round of a served `kajo` gave: it serves on a Unix socket, a
/// session opens, `work` runs over it, SIGTERM ends it.
struct ServeRound {
    var started = false
    var engineLine = ""
    var sessionEngine: String? = nil
    var endLine = ""
    var status: Int32 = -1
    var exited = false
    var out: [String] = []
    var err: [String] = []

    /// The end line's field `name`.
    func endField(_ name: String) -> String? {
        endLine.split(separator: " ").first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
    }
}

/// A served `kajo run <image> --protocol <socket> <extra>` with `environment`,
/// one session, `work` over it, then SIGTERM; bounded throughout.
func serveRound(_ name: String, image: [UInt8], extra: [String] = [], environment: [String: String] = [:],
                work: (ProtocolClient) throws -> Void = { _ in }) throws -> ServeRound {
    let dir = try servedDirectory(name)
    let path = dir + "/image.img"
    #expect(FileManager.default.createFile(atPath: path, contents: Data(image)))
    let socket = dir + "/t.sock"
    let p = try ServedProcess(["run", path, "--protocol", socket] + extra, environment: environment, directory: dir)
    var r = ServeRound()
    let startBound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
    let t0 = Date()
    let token = p.token(within: startBound)
    printLargestMargin("serve.engine.tokenLine", .deadline, value: Date().timeIntervalSince(t0), bound: startBound)
    r.engineLine = p.out.first { $0.hasPrefix("kajo: engine=") } ?? ""
    if let token {
        r.started = true
        let c = try ProtocolClient(path: socket)
        let info = try c.open(token: token, client: "agent:serve-engine", timeout: compilerTestsUnderThreadSanitizer ? 300 : 60, margin: name)
        r.sessionEngine = info["engine"]?.string
        try work(c)
        c.close()
        let exitBound: Double = compilerTestsUnderThreadSanitizer ? 300 : 60
        let t1 = Date()
        r.exited = p.signal(SIGTERM, within: exitBound)
        printLargestMargin("serve.engine.exit", .deadline, value: Date().timeIntervalSince(t1), bound: exitBound)
    } else {
        r.exited = p.waitExit(startBound)
    }
    if r.exited { r.status = p.process.terminationStatus }
    r.out = p.out
    r.err = p.err
    r.endLine = r.out.last { $0.hasPrefix("kajo: end ") } ?? ""
    print("serve-engine \(name) exited=\(r.exited) status=\(r.status) engine_line=[\(r.engineLine)] session_engine=\(r.sessionEngine ?? "-") end=[\(r.endLine)] err=\(r.err.prefix(3))")
    return r
}

/// Work that runs compiled code under `--jit hot`: a send-heavy doit and a
/// loop, a few times (the default thresholds: 64 ticks, 256 calls).
func compiledWork(_ c: ProtocolClient) throws {
    for _ in 0..<4 {
        _ = try c.request("evaluate", [("source", .string("(1 to: 30) inject: 0 into: [:a :k | a + ((Smalltalk methodListsOf: #(#Object)) first byteSize)]"))],
                          timeout: compilerTestsUnderThreadSanitizer ? 1800 : 300)
        _ = try c.request("evaluate", [("source", .string("| s | s := 0. 1 to: 3000000 do: [:i | s := s + (i \\\\ 7)]. s"))],
                          timeout: compilerTestsUnderThreadSanitizer ? 1800 : 300)
    }
}

@Suite(.serialized) struct ServeJitTests {
    /// Step 1: `--jit hot` serves; the engine is said at start, in
    /// session.open's answer and at the end with the compile thread's
    /// counters (read after the close joined it).
    @Test func aServingKajoUnderTheJitSaysItsEngineAndWhatItCompiled() throws {
        let r = try serveRound("jit-hot", image: kernelImage, extra: ["--jit", "hot"], work: compiledWork)
        #expect(r.engineLine == "kajo: engine=jit-hot", "\(r.out)")
        #expect(r.sessionEngine == "jit-hot")
        #expect(r.exited && r.status == 0, "\(r.err)")
        #expect(r.endField("engine") == "jit-hot", "\(r.endLine)")
        #expect((Int(r.endField("jitLowered") ?? "") ?? 0) > 0, "\(r.endLine)")
        #expect((Int(r.endField("nativeGroupsPublished") ?? "") ?? 0) > 0, "\(r.endLine)")
        #expect((Int(r.endField("jitEntered") ?? "") ?? 0) > 0, "\(r.endLine)")
        #expect(r.endField("jitStopped") == "-", "\(r.endLine)")
        // The engine line comes before the address line.
        let e = r.out.firstIndex { $0.hasPrefix("kajo: engine=") }, a = r.out.firstIndex { $0.hasPrefix("kajo: development protocol on") }
        #expect(e != nil && a != nil && e! < a!, "\(r.out)")
    }

    /// `--jit off` names the interpreter: no compile thread, and the lines
    /// say so.
    @Test func jitOffServesInterpreted() throws {
        let r = try serveRound("jit-off", image: kernelImage, extra: ["--jit", "off"]) { c in
            let v = try c.request("evaluate", [("source", .string("3 + 4"))])
            #expect(v["value"] == .string("7"))
        }
        #expect(r.engineLine == "kajo: engine=interpreter", "\(r.out)")
        #expect(r.sessionEngine == "interpreter")
        #expect(r.endLine == "kajo: end engine=interpreter", "\(r.out)")
        #expect(r.exited && r.status == 0)
    }

    /// An explicit `--jit hot` that cannot start stops `kajo` with its line,
    /// as `kajo run` without `--protocol` does; `--compile` beside
    /// `--protocol` stays refused.
    @Test func anExplicitJitThatCannotStartStopsAndCompileStaysRefused() throws {
        var r = try serveRound("jit-no-lowering", image: kernelImage, extra: ["--jit", "hot"],
                               environment: ["KAJO_LOWER_LIB": "/nonexistent/libkajo_lower.dylib"])
        #expect(!r.started && r.exited && r.status == 1, "\(r.err)")
        #expect(r.err.contains { $0.hasPrefix("kajo: --jit: KAJO_LOWER_LIB names /nonexistent") }, "\(r.err)")
        // The hot JIT's set-up, step 1 (docs/modules/jit-setup.md): unit 0
        // is made after the target's own load; when it fails, an explicit
        // --jit still stops kajo with exit 1 before the engine and address
        // lines.
        r = try serveRound("jit-unit0-fails", image: kernelImage, extra: ["--jit", "hot"], environment: ["KAJO_JIT_UNIT0_FAIL": "1"])
        #expect(!r.started && r.exited && r.status == 1, "\(r.err)")
        #expect(r.err.contains("kajo: --jit: the test seam fails its lowering (KAJO_JIT_UNIT0_FAIL)"), "\(r.err)")
        #expect(!r.out.contains { $0.hasPrefix("kajo: engine=") || $0.hasPrefix("kajo: development protocol") }, "\(r.out)")
        // A refused region: said, then served interpreted.
        r = try serveRound("jit-refused", image: kernelImage, extra: ["--jit", "hot"], environment: ["KAJO_COMPILE_REFUSE": "1"]) { c in
            let v = try c.request("evaluate", [("source", .string("3 + 4"))])
            #expect(v["value"] == .string("7"))
        }
        #expect(r.engineLine == "kajo: engine=interpreter", "\(r.out)")
        #expect(r.err.filter { $0.hasPrefix("kajo: --jit: ") && $0.hasSuffix("; the run goes on interpreted") }.count == 1, "\(r.err)")
        #expect(r.sessionEngine == "interpreter" && r.exited && r.status == 0, "\(r.err)")
        r = try serveRound("compile-serving", image: kernelImage, extra: ["--compile", "all"])
        #expect(!r.started && r.exited && r.status == 2, "\(r.err)")
        #expect(r.err.contains { $0.contains("--compile does not serve yet") }, "\(r.err)")
    }
}

/// Step 2 (docs/modules/jit-serving.md): a serving `kajo` with no engine
/// named runs the hot JIT on macOS, and when it cannot compile it serves
/// interpreted with one line that says why; a default never stops a target
/// that would have served.
@Suite(.serialized) struct ServeDefaultTests {
    /// The default: the hot JIT, no line about a fallback.
    @Test func aServingKajoRunsTheHotJitByDefault() throws {
        let r = try serveRound("default", image: kernelImage, work: compiledWork)
        #if os(macOS)
        #expect(r.engineLine == "kajo: engine=jit-hot", "\(r.out)")
        #expect(r.sessionEngine == "jit-hot")
        #expect(r.endField("engine") == "jit-hot" && (Int(r.endField("jitLowered") ?? "") ?? 0) > 0, "\(r.endLine)")
        #expect(!r.err.contains { $0.contains("the default engine of a serving kajo") }, "\(r.err)")
        #endif
        #expect(r.exited && r.status == 0)
    }

    /// Each way the default cannot compile: it serves interpreted, the
    /// start line names the fallback, one line on stderr says why, and the
    /// target answers.
    @Test(arguments: [("no-lowering", ["KAJO_LOWER_LIB": "/nonexistent/libkajo_lower.dylib"]),
                      ("refused", ["KAJO_COMPILE_REFUSE": "1"]),
                      ("interface", ["KAJO_JIT_DEFAULT_SEAM": "interface"]),
                      ("full", ["KAJO_JIT_DEFAULT_SEAM": "full"]),
                      ("setting", ["KAJO_JIT_TICKS": "0"]),
                      ("lowering", ["KAJO_JIT_UNIT0_FAIL": "1"])])
    func theDefaultFallsBackAndServes(_ word: String, _ environment: [String: String]) throws {
        let r = try serveRound("fallback-\(word)", image: kernelImage, environment: environment) { c in
            let v = try c.request("evaluate", [("source", .string("3 + 4"))])
            #expect(v["value"] == .string("7"))
        }
        #if os(macOS)
        #expect(r.engineLine == "kajo: engine=interpreter fallback=\(word)", "\(r.out)")
        #expect(r.err.filter { $0.hasPrefix("kajo run: the default engine of a serving kajo is the hot JIT, and ") && $0.hasSuffix("; it serves interpreted (--jit off names the interpreter)") }.count == 1, "\(r.err)")
        #endif
        #expect(r.sessionEngine == "interpreter")
        #expect(r.endLine == "kajo: end engine=interpreter", "\(r.out)")
        #expect(r.exited && r.status == 0, "\(r.err)")
    }

    /// A release image is refused by the target as before, with no line
    /// about engines.
    @Test func aReleaseImageIsRefusedWithNoLineAboutEngines() throws {
        guard case .success(let sealed) = Headless.seal(image: kernelImage) else { Issue.record("seal"); return }
        let r = try serveRound("release", image: sealed)
        #expect(!r.started && r.exited && r.status == 1, "\(r.err)")
        #expect(r.err.contains { $0.contains("a release image serves no development protocol") }, "\(r.err)")
        #expect(!r.err.contains { $0.contains("default engine") || $0.contains("--jit") }, "\(r.err)")
        #expect(!r.out.contains { $0.hasPrefix("kajo: engine=") }, "\(r.out)")
    }
}
