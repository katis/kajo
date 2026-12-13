// Where an image may be saved (docs/modules/image-save-path.md): each host
// gives its folder (or none), a serving target saves a name into its folder
// and refuses a path as an error reply, a release image saves a name into
// its app's folder, the host's own save takes the image as bytes, and a
// host that takes no `snapshot: nil` image drops it. No test here writes
// under the real Application Support or the real home: each folder is a
// directory the test made, and `kajo` runs with HOME set to one.

import Foundation
import Testing
@testable import KajoApp
@testable import KajoCompiler
@testable import KajoShellCore
@testable import KajoVM

/// A directory of this test (its real path), removed by the caller.
private func hostTestDirectory(_ tag: String) -> String {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-savehost-\(tag)-\(getpid())-\(UInt32.random(in: 0...UInt32.max))").path
    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    return (try? FileManager.default.destinationOfSymbolicLink(atPath: d)) ?? URL(fileURLWithPath: d).resolvingSymlinksInPath().path
}

private func tree(_ dir: String) -> [String] {
    var out: [String] = []
    if let e = FileManager.default.enumerator(atPath: dir) { while let f = e.nextObject() as? String { out.append(f) } }
    return out.sorted()
}

@Suite(.serialized) struct SavePathHostTests {
    /// A serving target with a folder: `Smalltalk saveDirectory` answers
    /// it, a name lands there and loads, a path is an error reply that
    /// writes nothing. On the start the path was written.
    @Test func aServingTargetSavesANameIntoItsFolderAndRefusesAPath() throws {
        let d = hostTestDirectory("serve")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let folder = d + "/saves"
        let t = try RunningTarget { $0.saves = ImageFolder(folder) }
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        let dirReply = try s.eval("Smalltalk saveDirectory")
        print("save-serve saveDirectory reply=\(dirReply["value"] ?? .null)")
        #expect(dirReply["value"] == .string("'\(folder)'"), "\(dirReply)")
        #expect(tree(d) == [], "the folder was made before the first save: \(tree(d))")
        let refused = try s.send("evaluate", [("source", .string("Smalltalk snapshot: '\(d)/a.img'"))], timeout: 120)
        print("save-serve path reply=\(refused)")
        #expect(refused["ok"] == .bool(false), "\(refused)")
        #expect(refused["error"]?.string?.contains("never a folder") == true, "\(refused)")
        #expect(tree(d) == [], "the path wrote: \(tree(d))")
        let saved = try s.eval("Smalltalk snapshot: 'a.img'")
        print("save-serve name reply=\(saved)")
        #expect(saved["value"] == .string("false"), "\(saved)")
        #expect(tree(d) == ["saves", "saves/a.img"], "\(tree(d))")
        let bytes = try #require(FileManager.default.contents(atPath: folder + "/a.img"))
        let vm = try ShellVM(image: [UInt8](bytes), callbacks: ShellCallbacks())
        #expect(vm.resumedProcessCount > 0)
        vm.close()
    }

    /// A serving target given no folder refuses a name with its line.
    @Test func aTargetWithNoFolderRefusesAName() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        #expect(try s.eval("Smalltalk saveDirectory")["value"] == .string("nil"))
        let r = try s.eval("[Smalltalk snapshot: 'a.img'. nil] on: Error do: [:e | e return: e messageText]")
        #expect(r["value"]?.string?.contains("this host gives no place to save") == true, "\(r)")
    }

    /// A release image saves a name into its app's folder (choice 3 of the
    /// brief), and the image it wrote is a release image.
    @Test func aReleaseImageSavesANameIntoItsFolder() throws {
        let d = hostTestDirectory("release")
        defer { try? FileManager.default.removeItem(atPath: d) }
        var o = Headless.Options()
        o.workers = 1
        o.heapMiB = 256
        o.saves = ImageFolder(d + "/Images")
        let vm = try ShellVM(image: answersReleaseImage, options: o, callbacks: ShellCallbacks())
        defer { vm.close() }
        vm.start()
        let p = try #require(vm.spawn("snapshot:", arguments: [.string("r.img")]))
        vm.waitUntilTerminated(p)
        #expect(vm.failure(of: p) == nil)
        #expect(vm.result(of: p) == .bool(false))
        vm.release(p)
        let bytes = try #require(FileManager.default.contents(atPath: d + "/Images/r.img"))
        #expect(Headless.isReleaseImage([UInt8](bytes)) == true)
    }

    /// A `ShellVM` host keeps no `snapshot: nil` image unless it asks
    /// (dropped and counted), keeps them when it asks and takes them with
    /// `takeSavedImages`; its own save takes the bytes and writes the
    /// host's path with no path passing through the image.
    @Test func aShellHostDropsNilSavesUnlessItTakesThem() throws {
        let d = hostTestDirectory("nil")
        defer { try? FileManager.default.removeItem(atPath: d) }
        for keep in [nil, 2] as [Int?] {
            var o = Headless.Options()
            o.workers = 1
            o.heapMiB = 256
            o.keepSavedImages = keep
            let vm = try ShellVM(image: answersImage, options: o, callbacks: ShellCallbacks())
            vm.start()
            let p = try #require(vm.spawn("snapshot:", arguments: [.nil]))
            vm.waitUntilTerminated(p)
            #expect(vm.result(of: p) == .bool(false))
            vm.release(p)
            let counters = Dictionary(uniqueKeysWithValues: vm.counters.map { ($0.name, $0.value) })
            print("save-nil keep=\(keep.map(String.init) ?? "default") snapshots=\(counters["snapshots"] ?? 0) dropped=\(counters["savesDropped"] ?? 0)")
            if keep == nil {
                #expect(counters["savesDropped"] == 1)
                #expect(vm.takeSavedImages().isEmpty)
            } else {
                #expect(counters["savesDropped"] == 0)
                #expect(vm.takeSavedImages().count == 1)
            }
            // The host's own save, with nothing kept.
            #expect(vm.snapshot(to: d + "/own-\(keep ?? 0).img"))
            #expect(FileManager.default.fileExists(atPath: d + "/own-\(keep ?? 0).img"))
            #expect(vm.saveDirectory == nil)
            vm.close()
        }
    }

    /// Inlined sends, part 1a, step 0 (decision 110's leftover): another
    /// Process's `snapshot: nil` made after the host's own save took its
    /// token and before the host's Process saves (the seam
    /// `ownSaveSeamForTests`) is not the image the host writes. The mark: a
    /// Process forked after the other save holds an AnswersSample, so the
    /// host's image has one and the other's none. On the start (52db182)
    /// with the seam alone the host wrote the other's image (`samples=0`,
    /// ~/kajo-scratch/inlining/v1/part1a/step0/item4a-start.txt).
    @Test func theHostsOwnSaveWritesItsOwnImage() throws {
        let d = hostTestDirectory("token")
        defer { try? FileManager.default.removeItem(atPath: d) }
        var o = Headless.Options()
        o.workers = 1
        o.heapMiB = 256
        let vm = try ShellVM(image: answersImage, options: o, callbacks: ShellCallbacks())
        vm.start()
        func eval(_ v: ShellVM, _ s: String) -> ShellValue? {
            guard let p = v.spawn("evaluate:", receiver: "Compiler", arguments: [.string(s)]) else { return nil }
            v.waitUntilTerminated(p)
            defer { v.release(p) }
            return v.result(of: p)
        }
        var marked: ShellValue? = nil
        vm.ownSaveSeamForTests = {
            if let p = vm.spawn("snapshot:", arguments: [.nil]) {
                vm.waitUntilTerminated(p)
                vm.release(p)
            }
            marked = eval(vm, "| x | x := AnswersSample new. [Semaphore new wait. x] forkAt: 1. ^ AnswersSample allInstances size")
        }
        let path = d + "/own.img"
        #expect(vm.snapshot(to: path))
        vm.ownSaveSeamForTests = nil
        let counters = Dictionary(uniqueKeysWithValues: vm.counters.map { ($0.name, $0.value) })
        vm.close()
        let bytes = try [UInt8](Data(contentsOf: URL(fileURLWithPath: path)))
        let again = try ShellVM(image: bytes, options: o, callbacks: ShellCallbacks())
        again.start()
        let samples = eval(again, "^ AnswersSample allInstances size")
        again.close()
        print("host-save token: marked=\(marked.map { "\($0)" } ?? "none") samples=\(samples.map { "\($0)" } ?? "none") snapshots=\(counters["snapshots"] ?? 0) dropped=\(counters["savesDropped"] ?? 0)")
        #expect(marked == .int(1), "the mark was not made: \(String(describing: marked))")
        #expect(samples == .int(1), "the host wrote another Process's image: samples \(String(describing: samples))")
    }

    /// The Kajo app's folder, a generated app's, the shells': each read
    /// from the host's own code, with a seam in place of the real places.
    @Test func eachAppHostNamesItsFolder() throws {
        let p = ProductPaths(version: "0.3", bundle: "/A/Kajo.app", environment: [:], home: "/Users/me")
        #expect(p.imagesFolder == "/Users/me/Library/Application Support/Kajo/Images")
        let q = ProductPaths(version: "0.3", bundle: "/A/Kajo.app", environment: ["KAJO_SUPPORT_DIR": "/t/s"], home: "/Users/me")
        #expect(q.imagesFolder == "/t/s/Images")
        #if os(macOS)
        #expect(KajoApplication.saveFolder(applicationSupport: "/Users/me/Library/Application Support", bundleIdentifier: "com.example.app")?.folder
                == "/Users/me/Library/Application Support/com.example.app/Images")
        #expect(KajoApplication.saveFolder(applicationSupport: "/S", bundleIdentifier: nil) == nil)
        #endif
        #expect(KajoApplication.saveFolder(applicationSupport: nil, bundleIdentifier: "com.example.app") == nil)
        // The shells: the measuring modes give none, `saves=` names one, a
        // relative `saves=` is refused with a line.
        let none = shellSaveFolder(LaunchOptions(["kajo", "mode=tests"]), host: .measuring)
        #expect(none.0 == nil && none.line == nil)
        let given = shellSaveFolder(LaunchOptions(["kajo", "saves=/x/y"]), host: .measuring)
        #expect(given.0?.folder == "/x/y" && given.line == nil)
        // The follow-up, F1: a relative `saves=` is read from the current
        // directory; an empty one is refused with a line.
        let rel = shellSaveFolder(LaunchOptions(["kajo", "saves=./rel//x/.."]), host: .measuring)
        #expect(rel.0?.folder == ImageFolders.normalized("rel", relativeTo: FileManager.default.currentDirectoryPath) && rel.line == nil)
        let bad = shellSaveFolder(LaunchOptions(["kajo", "saves="]), host: .measuring)
        #expect(bad.0 == nil && bad.line?.hasPrefix("saves=refused ") == true)
        #if os(macOS)
        #expect(DevMode.saveHost == .measuring)
        #endif
    }
}

/// `kajo run` and `kajo test` with the folder by the system's convention
/// under a HOME the test made, and with `--saves`.
@Suite(.serialized) struct SavePathCommandLineTests {
    private func kajo() -> String? {
        let dir = Bundle(for: SavePathMarker.self).bundleURL.deletingLastPathComponent()
        let path = dir.appendingPathComponent("kajo").path
        return FileManager.default.isExecutableFile(atPath: path) ? path : nil
    }

    private func run(_ args: [String], home: String, cwd: String? = nil) throws -> (Int32, String, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: try #require(kajo(), "no kajo beside the test bundle"))
        p.arguments = args
        if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = home
        env["XDG_DATA_HOME"] = nil
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try p.run()
        let o = out.fileHandleForReading.readDataToEndOfFile(), e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
    }

    private let program = """
    method UndefinedObject save: temps=0 prim=142
      push_int -1
      return_top
    end
    method UndefinedObject run:of: temps=0
      push_nil
      push_lit 'cli.img'
      send save: 1
      jump_if_false ok
      push_int 7
      return_top
    ok:
      push_int 1
      return_top
    end
    """

    /// The follow-up, F1: a run that saves nothing is never stopped by its
    /// default folder. With `HOME=/` (the program saves nothing, so nothing
    /// can be written under `/Library`) the run prints its run line; with a
    /// home that ends in `/` a good name lands under that home. On f5a187e
    /// both stopped with "kajo: --saves: ... empty, . or .. component".
    @Test func aHomeOfSlashOrEndingInSlashNeverStopsARun() throws {
        let home = hostTestDirectory("slashhome")
        defer { try? FileManager.default.removeItem(atPath: home) }
        let quiet = home + "/quiet.kasm"
        try "method UndefinedObject run:of: temps=0\n  push_int 5\n  return_top\nend\n".write(toFile: quiet, atomically: true, encoding: .utf8)
        let (rc, out, err) = try run(["run", quiet, "--workers", "1"], home: "/")
        print("save-cli home=/ rc=\(rc) line=\(out.split(separator: "\n").last.map { String($0.prefix(60)) } ?? "") err=\(err.prefix(120))")
        #expect(rc == 0 && out.hasPrefix("checksum=5 "), "\(out) \(err)")
        #expect(!err.contains("--saves"), "\(err)")
        let file = home + "/save.kasm"
        try program.write(toFile: file, atomically: true, encoding: .utf8)
        let (rc2, out2, err2) = try run(["run", file, "--workers", "1"], home: home + "/")
        print("save-cli home=<dir>/ rc=\(rc2) err=\(err2.prefix(120))")
        #expect(rc2 == 0 && out2.contains(" savesWritten=1 "), "\(out2) \(err2)")
        #expect(FileManager.default.fileExists(atPath: home + "/Library/Application Support/kajo-cli/Images/cli.img"), "\(tree(home))")
    }

    /// The follow-up, F1: an explicit `--saves` is read as the system reads a
    /// path: relative to the current directory, `.` and repeated `/` folded,
    /// `..` resolved. On f5a187e the first three rows stopped with exit 2.
    @Test func savesIsReadAsTheSystemReadsAPath() throws {
        let root = hostTestDirectory("spellings")
        defer { try? FileManager.default.removeItem(atPath: root) }
        let cwd = root + "/cwd"
        try FileManager.default.createDirectory(atPath: cwd, withIntermediateDirectories: true)
        let file = root + "/save.kasm"
        try program.write(toFile: file, atomically: true, encoding: .utf8)
        let rows: [(String, String)] = [
            ("./dotsaves", cwd + "/dotsaves"), ("a//b", cwd + "/a/b"), ("../up", root + "/up"),
            ("trail/", cwd + "/trail"), (root + "/./abs//x/../y", root + "/abs/y"),
        ]
        for (given, landed) in rows {
            let (rc, out, err) = try run(["run", file, "--workers", "1", "--saves", given], home: root, cwd: cwd)
            print("save-cli saves=[\(given)] rc=\(rc) err=\(err.prefix(100))")
            #expect(rc == 0 && out.contains(" savesWritten=1 "), "\(given): \(out) \(err)")
            #expect(FileManager.default.fileExists(atPath: landed + "/cli.img"), "\(given): \(tree(root))")
        }
    }

    @Test func theDefaultFolderIsTheUsersDataFolderAndSavesNamesAnother() throws {
        let home = hostTestDirectory("home")
        defer { try? FileManager.default.removeItem(atPath: home) }
        let file = home + "/save.kasm"
        try program.write(toFile: file, atomically: true, encoding: .utf8)
        // A run that saves nothing makes no folder.
        let quiet = home + "/quiet.kasm"
        try "method UndefinedObject run:of: temps=0\n  push_int 1\n  return_top\nend\n".write(toFile: quiet, atomically: true, encoding: .utf8)
        let (q, _, qe) = try run(["run", quiet, "--workers", "1"], home: home)
        #expect(q == 0, "\(qe)")
        #expect(tree(home) == ["quiet.kasm", "save.kasm"], "a run that saved nothing made \(tree(home))")
        let (rc, out, err) = try run(["run", file, "--workers", "1"], home: home)
        print("save-cli default rc=\(rc) line=\(out.split(separator: "\n").last.map { String($0.prefix(200)) } ?? "")")
        #expect(rc == 0, "\(err)")
        #expect(out.contains(" savesWritten=1 "), "\(out)")
        #if os(macOS)
        let expected = home + "/Library/Application Support/kajo-cli/Images/cli.img"
        #else
        let expected = home + "/.local/share/kajo/images/cli.img"
        #endif
        #expect(FileManager.default.fileExists(atPath: expected), "\(tree(home))")
        let (rc2, out2, err2) = try run(["run", file, "--workers", "1", "--saves", home + "/mine"], home: home)
        #expect(rc2 == 0, "\(err2)")
        #expect(out2.contains(" savesWritten=1 "), "\(out2)")
        #expect(FileManager.default.fileExists(atPath: home + "/mine/cli.img"), "\(tree(home))")
        let (rc3, _, err3) = try run(["run", file, "--workers", "1", "--saves", "/"], home: home)
        #expect(rc3 == 2 && err3.contains("kajo: --saves: "), "\(err3)")
    }
}

private final class SavePathMarker {}
