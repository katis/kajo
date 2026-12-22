// The resume list's follow-up (docs/modules/resume-list.md, "The follow-up:
// a restarted run that called C ends"): `kajo run` of an image that a run
// saved, whose resumed run resolves a C binding (the resume list's hook
// allocates an `ExternalBytes` again), ends when its work is done. The
// tests start the `kajo` beside this bundle (as TestEngineTests do), each
// run with a save folder and a HOME of its own under a temporary directory.
// The fixture is `Fixtures/resume-run/`.

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoVM

private final class ResumeRunMarker {}

private let resumeRunFixture: String = {
    var url = URL(fileURLWithPath: #filePath)
    url.deleteLastPathComponent()
    return url.appendingPathComponent("Fixtures/resume-run").path
}()

/// `.build/lower/release/libkajo_lower.dylib` of this checkout, named
/// outright for the runs under the hot JIT (as TestEngineTests name it).
private let resumeRunLowerLibrary: String = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    return url.appendingPathComponent(".build/lower/release/libkajo_lower.dylib").path
}()

/// The kernel and the fixture, one build, written to a file of this process.
private let resumeRunImagePath: String = {
    let bytes = try! KernelBuild.build(KernelBuild.sources(in: [kernelDirectory, resumeRunFixture])).image
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-resume-run-\(getpid()).img").path
    FileManager.default.createFile(atPath: path, contents: Data(bytes))
    return path
}()

/// A pipe's bytes, written by its reader thread before the group's leave.
private final class ResumeRunText: @unchecked Sendable { var data = Data() }

private struct ResumeRun {
    var status: Int32
    var ended: Bool
    var seconds: Double
    var stdout: String
    var stderr: String
    /// The run line (`checksum=...`).
    var line: String { stdout.split(separator: "\n").map(String.init).last { $0.hasPrefix("checksum=") } ?? "" }
    func field(_ name: String) -> String? {
        for part in line.split(separator: " ") where part.hasPrefix(name + "=") { return String(part.dropFirst(name.count + 1)) }
        return nil
    }
}

/// Runs `kajo` until it exits or `bound` seconds passed (then it is
/// terminated, and `ended` is false). The wait is on the process itself.
private func runResumeKajo(_ arguments: [String], home: String, bound: Double, margin: String) throws -> ResumeRun {
    let dir = Bundle(for: ResumeRunMarker.self).bundleURL.deletingLastPathComponent()
    let kajo = ProcessInfo.processInfo.environment["KAJO_ENGINE_TEST_KAJO"] ?? dir.appendingPathComponent("kajo").path
    try #require(FileManager.default.isExecutableFile(atPath: kajo), "no kajo beside the test bundle; swift build --build-tests builds it")
    let p = Process()
    p.executableURL = URL(fileURLWithPath: kajo)
    p.arguments = arguments
    var env = ProcessInfo.processInfo.environment
    env["HOME"] = home
    env["XDG_DATA_HOME"] = nil
    if env["KAJO_LOWER_LIB"] == nil, FileManager.default.fileExists(atPath: resumeRunLowerLibrary) { env["KAJO_LOWER_LIB"] = resumeRunLowerLibrary }
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    let out = Pipe(), err = Pipe()
    p.standardOutput = out
    p.standardError = err
    try p.run()
    let o = ResumeRunText(), e = ResumeRunText()
    let g = DispatchGroup()
    g.enter()
    Thread { o.data = out.fileHandleForReading.readDataToEndOfFile(); g.leave() }.start()
    g.enter()
    Thread { e.data = err.fileHandleForReading.readDataToEndOfFile(); g.leave() }.start()
    let t0 = Date()
    while p.isRunning && Date().timeIntervalSince(t0) < bound { usleep(20_000) }
    let ended = !p.isRunning
    let seconds = Date().timeIntervalSince(t0)
    if !ended { p.terminate() }
    p.waitUntilExit()
    g.wait()
    printMargin(margin, .deadline, value: seconds, bound: bound)
    return ResumeRun(status: p.terminationStatus, ended: ended, seconds: seconds,
                     stdout: String(decoding: o.data, as: UTF8.self), stderr: String(decoding: e.data, as: UTF8.self))
}

/// A directory of this test (its real path), removed by the caller.
private func resumeRunDirectory(_ tag: String) -> String {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-resume-run-\(tag)-\(getpid())-\(UInt32.random(in: 0...UInt32.max))").path
    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    return URL(fileURLWithPath: d).resolvingSymlinksInPath().path
}

@Suite(.serialized) struct ResumeRunTests {
    /// The bound of one run: a resumed run of this fixture ends in about a
    /// second; one that does not end runs into it.
    private var bound: Double { compilerTestsUnderThreadSanitizer ? 300 : 60 }

    /// Saves with `workers` (1: the saver alone; 2: and a Process left
    /// waiting on a Semaphore for good), then starts the saved image again,
    /// interpreted or under the hot JIT. On bd0c322b the resumed run never
    /// ended: the hook's allocation resolved a C binding, whose entry keeps
    /// a pending root, and the run's end rule allowed only the finalization
    /// Semaphore's.
    private func roundTrip(workers: Int, jit: String) throws -> ResumeRun {
        let root = resumeRunDirectory("w\(workers)-\(jit)")
        defer { try? FileManager.default.removeItem(atPath: root) }
        let saves = root + "/saves"
        let w = ["--workers", "\(workers)", "--jit", jit, "--saves", saves]
        let first = try runResumeKajo(["run", resumeRunImagePath] + w, home: root, bound: bound,
                                      margin: "resumeRun.first.w\(workers).\(jit)")
        print("resume-run first workers=\(workers) jit=\(jit) rc=\(first.status) ended=\(first.ended) s=\(String(format: "%.2f", first.seconds)) line=\(first.line.prefix(160))")
        #expect(first.ended && first.status == 0, "the saving run: \(first.stdout) \(first.stderr)")
        #expect(first.stderr.contains("resume-run: saved"), "\(first.stderr)")
        let saved = saves + "/resume-run.img"
        try #require(FileManager.default.fileExists(atPath: saved), "no image saved: \(first.stdout) \(first.stderr)")
        let again = try runResumeKajo(["run", saved] + w, home: root, bound: bound, margin: "resumeRun.again.w\(workers).\(jit)")
        // The Transcript is the process's standard error.
        let said = again.stderr.split(separator: "\n").map(String.init).first { $0.hasPrefix("resume-run: resumed") } ?? "(no line)"
        print("resume-run again workers=\(workers) jit=\(jit) rc=\(again.status) ended=\(again.ended) s=\(String(format: "%.2f", again.seconds)) said=[\(said)] line=\(again.line.prefix(200)) stderr=\(again.stderr.prefix(200))")
        #expect(again.ended, "the resumed run did not end in \(bound) s; it said [\(said)]")
        #expect(again.status == 0, "\(again.stdout) \(again.stderr)")
        #expect(said == "resume-run: resumed value=42 fresh=true resumeCount=1", "\(again.stderr)")
        #expect(again.line.hasPrefix("checksum=42 "), "\(again.line)")
        let engine = jit == "off" ? "interpreter" : "jit-hot"
        #expect(first.line.contains(" engine=\(engine)") && again.line.contains(" engine=\(engine)"), "\(first.line) \(again.line)")
        return again
    }

    @Test(arguments: ["off", "hot"])
    func aRestartedRunThatCalledCEnds(jit: String) throws {
        let bodyClock = BodyClock("ResumeRunTests.aRestartedRunThatCalledCEnds.\(jit)"); defer { bodyClock.end() }
        let r = try roundTrip(workers: 1, jit: jit)
        #expect(r.field("answered") == "1", "\(r.line)")
    }

    /// A Process left waiting on a Semaphore for good does not keep the run
    /// from ending, and the run says so (`leftWaiting=`), as before.
    @Test(arguments: ["off", "hot"])
    func aRestartedRunWithAProcessLeftWaitingEndsAndSaysSo(jit: String) throws {
        let bodyClock = BodyClock("ResumeRunTests.aRestartedRunWithAProcessLeftWaitingEndsAndSaysSo.\(jit)"); defer { bodyClock.end() }
        let one = try roundTrip(workers: 1, jit: jit)
        let two = try roundTrip(workers: 2, jit: jit)
        let l1 = Int(one.field("leftWaiting") ?? "") ?? -1, l2 = Int(two.field("leftWaiting") ?? "") ?? -1
        print("resume-run leftWaiting jit=\(jit) alone=\(l1) withWaiter=\(l2)")
        #expect(l1 >= 0 && l2 == l1 + 1, "leftWaiting alone=\(l1) with the waiter=\(l2): \(two.line)")
    }
}
