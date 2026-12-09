// Small faults the Linux module found (docs/modules/linux-small-faults.md,
// part 3): a serving `kajo run --protocol` ends in order on SIGTERM and on
// SIGINT. The test starts the `kajo` built beside this test bundle on the
// shared kernel image and a Unix socket, opens a session and evaluates once,
// sends the signal with the client still connected, and expects exit status
// 0 (only the `exit(0)` after `target.close()` gives it) and the socket file
// gone (the close's `server.stop()` removes it).
//
// On Linux the same lines ignored both signals: the signal sources were
// released before `run` because `_ = sources` did not keep them alive; the
// Linux gate's `stop` piece is the check there (scripts/linux-inside.sh).
// On the Mac the starting commit passes this test: it is a regression test
// for a fault that the Mac's code generation happened to hide.
//
// TCP is not started here: `--protocol tcp:<port>` listens on every
// interface and advertises with Bonjour, which no test of the suite does on
// the gate's machine. The Linux piece runs both.
//
// The token is read from the target's standard output into memory only;
// its line is never printed, recorded or written.

import Foundation
import Synchronization
import Testing
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoVM

private final class BundleMarker {}

/// The `kajo` executable of this build: `swift build --build-tests` puts it
/// beside the test bundle (`.build/<config>/kajo`, the scratch path's under
/// a gate).
private func builtKajo() -> String? {
    let dir = Bundle(for: BundleMarker.self).bundleURL.deletingLastPathComponent()
    let path = dir.appendingPathComponent("kajo").path
    return FileManager.default.isExecutableFile(atPath: path) ? path : nil
}

/// The target's standard output as lines, read on a thread of its own; the
/// token line is kept apart and never among `lines`.
private final class TargetOutput: @unchecked Sendable {
    private let state = Mutex<(lines: [String], token: String?, ended: Bool)>(([], nil, false))
    private let ready = DispatchSemaphore(value: 0)

    init(_ handle: FileHandle) {
        let t = Thread { [self] in
            var pending = Data()
            var signalled = false
            while true {
                let d = handle.availableData
                if d.isEmpty { break }
                pending.append(d)
                while let nl = pending.firstIndex(of: 10) {
                    let line = String(decoding: pending[pending.startIndex..<nl], as: UTF8.self)
                    pending.removeSubrange(pending.startIndex...nl)
                    let isToken = line.hasPrefix("kajo: token ")
                    state.withLock { s in
                        if isToken { s.token = String(line.dropFirst("kajo: token ".count)) } else { s.lines.append(line) }
                    }
                    if isToken && !signalled {
                        signalled = true
                        ready.signal()
                    }
                }
            }
            state.withLock { $0.ended = true }
            if !signalled { ready.signal() }
        }
        t.name = "kajo-test-serve-output"
        t.start()
    }

    /// Waits for the token line (or the end of the output) at most `bound`
    /// seconds; the token, or nil.
    func token(within bound: Double) -> String? {
        _ = ready.wait(timeout: .now() + bound)
        return state.withLock { $0.token }
    }

    var lines: [String] { state.withLock { $0.lines } }
}

@Suite(.serialized) struct ServeSignalTests {
    /// The whole round for one signal on a Unix socket.
    @Test(arguments: [SIGTERM, SIGINT])
    func aServingTargetEndsInOrderOnASignal(_ sig: Int32) throws {
        try serveSignalRound(sig, holdMs: nil, margin: #function)
    }

    /// What a stop inside a primitive does not see (docs/modules/
    /// primitive-stops.md, item 3): the target held after its token line
    /// (`KAJO_SERVE_HOLD_MS`, read by `serveTarget` right after the flush),
    /// and the signal sent inside the hold. Before the signals were set
    /// ahead of the address line, the default action killed the target
    /// (status 15 or 2, the socket left).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SERVE_HOLD_BY_HAND"] != nil), arguments: [SIGTERM, SIGINT])
    func aSignalWhileTheTargetIsHeldAfterItsTokenLineEndsInOrder(_ sig: Int32) throws {
        try serveSignalRound(sig, holdMs: compilerTestsUnderThreadSanitizer ? 60_000 : 10_000, margin: #function)
    }
}

/// One round: a serving `kajo` on a Unix socket, one evaluate, the signal,
/// the end. `holdMs`: the target's hold after its token line (nil: none).
private func serveSignalRound(_ sig: Int32, holdMs: Int?, margin: String) throws {
    let name = sig == SIGTERM ? "TERM" : "INT"
    let tag = holdMs == nil ? "" : ".hold"
    guard let kajo = builtKajo() else {
        Issue.record("no kajo beside the test bundle (\(Bundle(for: BundleMarker.self).bundleURL.path)); swift build --build-tests builds it")
        return
    }
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("kajo-serve-\(getpid())-\(name)").path
    try? fm.removeItem(atPath: dir)
    try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: dir) }
    let image = dir + "/kernel.img"
    let socket = dir + "/t.sock"
    guard fm.createFile(atPath: image, contents: Data(kernelImage)) else { Issue.record("cannot write \(image)"); return }

    let p = Process()
    p.executableURL = URL(fileURLWithPath: kajo)
    p.arguments = ["run", image, "--protocol", socket]
    if let holdMs {
        var env = ProcessInfo.processInfo.environment
        env["KAJO_SERVE_HOLD_MS"] = "\(holdMs)"
        p.environment = env
    }
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    let exited = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in exited.signal() }
    try p.run()
    let output = TargetOutput(out.fileHandleForReading)
    // The target is ended by its pid in every path below.
    var ended = false
    defer {
        if !ended {
            kill(p.processIdentifier, SIGKILL)
            _ = exited.wait(timeout: .now() + 60)
        }
    }

    // The address and token lines: an image load and a VM start.
    let startBound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
    let t0 = Date()
    let token = output.token(within: startBound)
    let tokenAt = Date()
    printMargin("serve.signal.tokenLine\(tag)", .deadline, value: tokenAt.timeIntervalSince(t0), bound: startBound)
    guard let token else {
        Issue.record("SIG\(name): no token line in \(startBound) s; output: \(output.lines)")
        return
    }
    #expect(output.lines.contains("kajo: development protocol on \(socket)"), "\(output.lines)")

    // One request, and the client still connected when the signal comes.
    let c = try ProtocolClient(path: socket)
    defer { c.close() }
    try c.open(token: token, client: "agent:serve-signal", margin: margin)
    let v = try c.request("evaluate", [("source", .string("3 + 4"))], timeout: compilerTestsUnderThreadSanitizer ? 300 : 60,
                          margin: margin)
    #expect(v["value"]?.string == "7", "\(v)")

    let exitBound: Double = (compilerTestsUnderThreadSanitizer ? 300 : 60) + Double(holdMs ?? 0) / 1000
    let t1 = Date()
    // Inside the hold: the signal came before the target could have
    // left it (the hold began before the token line was read).
    let inHold = holdMs.map { t1.timeIntervalSince(tokenAt) * 1000 < Double($0) }
    kill(p.processIdentifier, sig)
    let r = exited.wait(timeout: .now() + exitBound)
    printMargin("serve.signal.exit\(tag)", .deadline, value: Date().timeIntervalSince(t1), bound: exitBound)
    if let inHold, let holdMs {
        printMargin("serve.signal.inHold", .deadline, value: t1.timeIntervalSince(tokenAt), bound: Double(holdMs) / 1000)
        #expect(inHold, "SIG\(name): the signal came after the hold of \(holdMs) ms; the order was not forced")
    }
    guard r == .success else {
        Issue.record("SIG\(name): the target was alive \(exitBound) s after the signal")
        return
    }
    ended = true
    let errText = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    print("serve-signal SIG\(name)\(holdMs.map { " hold_ms=\($0) in_hold=\(inHold ?? false)" } ?? "") status=\(p.terminationStatus) reason=\(p.terminationReason == .exit ? "exit" : "signal") "
          + "ms=\(Int(Date().timeIntervalSince(t1) * 1000)) socket_left=\(fm.fileExists(atPath: socket)) stderr_lines=\(errText.split(separator: "\n").count)")
    #expect(p.terminationReason == .exit && p.terminationStatus == 0,
            "SIG\(name): \(p.terminationReason == .exit ? "exit status" : "killed by signal") \(p.terminationStatus); stderr: \(errText.prefix(2000))")
    #expect(!fm.fileExists(atPath: socket), "SIG\(name): the socket file is left, so the close did not run")
}
