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
