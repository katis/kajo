// Where an image may be saved (docs/modules/image-save-path.md): primitive
// 142 takes nil or a file name, refuses anything else as a value with its
// reason before anything is saved, and hands a name to the host's saver,
// which writes into its folder and nowhere else. These tests run on the Mac
// and on Linux (no row of `linuxRows`).

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation
import Synchronization
import Testing
@testable import KajoVM

/// `nil save: x` answers what primitive 142 answered (false, a String, or
/// -1 when the primitive failed); `saver` saves `a.img` and answers 1 where
/// it saved and 100 where the image resumed; `folder` answers primitive
/// 142 with no argument.
private let saveNameSrc = """
method UndefinedObject save: temps=0 prim=142
  push_int -1
  return_top
end
method UndefinedObject saveDirectory temps=0 prim=142
  push_int -1
  return_top
end
method UndefinedObject folder temps=0
  push_nil
  send saveDirectory 0
  return_top
end
method UndefinedObject saveAs: temps=0
  push_nil
  push_temp 0
  send save: 1
  return_top
end
method UndefinedObject saver: temps=0
  push_nil
  push_temp 0
  send save: 1
  jump_if_false here
  push_int 100
  return_top
here:
  push_int 1
  return_top
end

"""

/// A directory of this test, removed by the caller (its real path: /var is
/// a link on the Mac, and the relative row below must be exact).
func saveTestDirectory(_ tag: String) -> String {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-save-\(tag)-\(getpid())-\(UInt32.random(in: 0...UInt32.max))").path
    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    return realPath(d)
}

private func realPath(_ p: String) -> String {
    guard let r = realpath(p, nil) else { return p }
    defer { free(r) }
    return String(cString: r)
}

/// Every file and directory under `dir`, relative to it, sorted.
func treeOf(_ dir: String) -> [String] {
    var out: [String] = []
    if let e = FileManager.default.enumerator(atPath: dir) { while let f = e.nextObject() as? String { out.append(f) } }
    return out.sorted()
}

/// A String object of exactly these bytes (invalid UTF-8 included), kept
/// for the host.
private func rawString(_ rt: Runtime, _ bytes: [UInt8]) -> Oop {
    unsafe rt.vm.host { w in
        let o = rt.vm.machine(w).newString(bytes)
        precondition(o != .none, "heap full")
        rt.vm.keepForHost(o)
        return o
    }
}

/// The String the primitive answered, or a description of what it answered.
private func answerText(_ rt: Runtime, _ v: Oop) -> String {
    if v == rt.image.falseObject { return "false" }
    if v.isSmallInteger { return "int \(v.smallIntegerValue)" }
    return rt.vm.inspect { om in
        om.isBytes(v) ? String(decoding: om.bytes(of: v), as: UTF8.self) : "object"
    }
}

/// A saver that records the bytes it was handed and writes through a real
/// folder.
final class RecordingSaver: ImageSaver, @unchecked Sendable {
    let inner: ImageFolder
    private let lock = NSLock()
    private var _saved: [(String, [UInt8])] = []
    init(_ inner: ImageFolder) { self.inner = inner }
    var folder: String? { inner.folder }
    var saved: [(String, [UInt8])] { lock.lock(); defer { lock.unlock() }; return _saved }
    func save(name: String, bytes: [UInt8]) -> ImageSaveAnswer {
        lock.lock(); _saved.append((name, bytes)); lock.unlock()
        return inner.save(name: name, bytes: bytes)
    }
}

@Suite struct SavePathTests {
    /// The refusal table: each row refused with its reason, before anything
    /// is saved (`snapshots` unchanged, `savesRefused` up by one), and no
    /// file appears in the watched tree (the test's directory, which holds
    /// the host's folder and the targets the absolute and the relative
    /// rows name). On the start the first two rows wrote a file there.
    @Test func everyNameTheRuleRefusesIsAValueAndNothingIsWritten() throws {
        let watched = saveTestDirectory("table")
        defer { try? FileManager.default.removeItem(atPath: watched) }
        let rt = try Runtime(saveNameSrc, background: 1)
        defer { rt.stop() }
        rt.vm.setImageHost(saver: ImageFolder(watched + "/saves"), keep: 8)
        // A relative path from the process's directory to the watched tree.
        let cwd = realPath(FileManager.default.currentDirectoryPath)
        let up = cwd.split(separator: "/").map { _ in ".." }.joined(separator: "/")
        let rows: [(String, Oop, String)] = [
            ("absolute", rt.vm.newStringArray([watched + "/abs.img"]), "holds a /"),
            ("relative", rt.vm.newStringArray([up + watched + "/rel.img"]), "holds a /"),
            ("dotdot", rt.vm.newStringArray([".."]), "the name is . or .."),
            ("dot", rt.vm.newStringArray(["."]), "the name is . or .."),
            ("hidden", rt.vm.newStringArray([".hidden.img"]), "starts with ."),
            ("empty", rt.vm.newStringArray([""]), "the name is empty"),
            ("256", rt.vm.newStringArray([String(repeating: "a", count: 256)]), "longer than 255 bytes"),
            ("nul", rt.vm.newStringArray(["a\u{0}b.img"]), "holds a NUL"),
            // The follow-up, F3: ASCII control characters (on f5a187e each was saved).
            ("newline", rt.vm.newStringArray(["two\nlines.img"]), "holds a control character"),
            ("tab", rt.vm.newStringArray(["a\tb.img"]), "holds a control character"),
            ("0x1F", rt.vm.newStringArray(["a\u{1F}b.img"]), "holds a control character"),
            ("0x7F", rt.vm.newStringArray(["a\u{7F}b.img"]), "holds a control character"),
            ("utf8", .none, "not valid UTF-8"),
            ("int", .none, "not a String or a Symbol"),
            ("array", .none, "not a String or a Symbol"),
        ]
        for (label, holder, reason) in rows {
            let arg: Oop
            switch label {
            case "utf8": arg = rawString(rt, [0x61, 0xFF, 0x2E, 0x69])
            case "int": arg = int(42)
            case "array": arg = rt.vm.newStringArray(["a.img"])
            default: arg = rt.vm.inspect { $0.load(holder, 0) }
            }
            let snapshots0 = rt.vm.counters[.snapshots], refused0 = rt.vm.counters[.savesRefused]
            let p = rt.spawn("saveAs:", [arg])
            rt.waitAllTerminated(margin: nil)
            let text = answerText(rt, rt.vm.result(of: p))
            print("save-refusal row=\(label) answer=\(text.prefix(80))")
            #expect(text.contains(reason), "\(label): \(text)")
            #expect(rt.vm.counters[.snapshots] == snapshots0, "\(label): something was saved")
            #expect(rt.vm.counters[.savesRefused] == refused0 + 1, "\(label)")
            rt.vm.release(p)
        }
        #expect(treeOf(watched) == [], "files appeared: \(treeOf(watched))")
        #expect(rt.vm.counters[.savesWritten] == 0)
    }

    /// The follow-up, F3: names the rule accepts land under their own
    /// name: a space inside, letters beyond ASCII, exactly 255 bytes, a dot
    /// inside, two dots inside.
    @Test func namesTheRuleAcceptsLand() throws {
        let watched = saveTestDirectory("accepted")
        defer { try? FileManager.default.removeItem(atPath: watched) }
        let rt = try Runtime(saveNameSrc, background: 1)
        defer { rt.stop() }
        rt.vm.setImageHost(saver: ImageFolder(watched + "/saves"), keep: 8)
        let names = ["a b.img", "Kääntö-ñ.img", String(repeating: "x", count: 251) + ".img", "a.b.img", "a..b"]
        #expect(names[2].utf8.count == 255)
        let holder = rt.vm.newStringArray(names)
        for (i, name) in names.enumerated() {
            let arg = rt.vm.inspect { $0.load(holder, i) }
            let p = rt.spawn("saveAs:", [arg])
            rt.waitAllTerminated()
            let text = answerText(rt, rt.vm.result(of: p))
            print("save-accepted name=\(name.prefix(20)) answer=\(text.prefix(60))")
            #expect(text == "false", "\(name): \(text)")
            #expect(FileManager.default.fileExists(atPath: watched + "/saves/" + name), "\(name)")
            rt.vm.release(p)
        }
        #expect(rt.vm.counters[.savesWritten] == UInt64(names.count))
    }

    /// No folder set: a name is refused with its line, nothing is saved, and
    /// `snapshot: nil` still hands the bytes to the host. The image reads
    /// nil as its save folder.
    @Test func aHostWithNoFolderRefusesANameAndNilStillSaves() throws {
        let rt = try Runtime(saveNameSrc, background: 1)
        defer { rt.stop() }
        let folder = rt.spawn("folder")
        rt.waitAllTerminated()
        #expect(rt.vm.result(of: folder) == rt.image.nilObject)
        let names = rt.vm.newStringArray(["a.img"])
        let name = rt.vm.inspect { $0.load(names, 0) }
        let p = rt.spawn("saveAs:", [name])
        rt.waitAllTerminated()
        #expect(answerText(rt, rt.vm.result(of: p)) == "this host gives no place to save")
        #expect(rt.vm.counters[.snapshots] == 0)
        let q = rt.spawn("saveAs:", [rt.image.nilObject])
        rt.waitAllTerminated()
        #expect(rt.vm.result(of: q) == rt.image.falseObject)
        #expect(rt.vm.counters[.snapshots] == 1)
        #expect(rt.vm.takeSavedImages().count == 1)
    }

    /// A good name lands in the host's folder (made on this first save) and
    /// nowhere else; the same name again leaves the second image; the file
    /// loads and resumes the saver with true. The image reads its folder.
    @Test func aGoodNameLandsInTheHostsFolderAndResumes() throws {
        let watched = saveTestDirectory("good")
        defer { try? FileManager.default.removeItem(atPath: watched) }
        let folder = watched + "/deep/saves"
        let saver = RecordingSaver(try #require(ImageFolder(folder)))
        let rt = try Runtime(saveNameSrc, background: 1)
        rt.vm.setImageHost(saver: saver, keep: 8)
        #expect(treeOf(watched) == [], "the folder was made before the first save")
        let f = rt.spawn("folder")
        rt.waitAllTerminated()
        #expect(answerText(rt, rt.vm.result(of: f)) == folder)
        let names = rt.vm.newStringArray(["a.img"])
        let name = rt.vm.inspect { $0.load(names, 0) }
        let first = rt.spawn("saver:", [name])
        rt.waitAllTerminated()
        #expect(rt.result(first) == 1)
        let second = rt.spawn("saver:", [name])
        rt.waitAllTerminated()
        #expect(rt.result(second) == 1)
        #expect(rt.vm.counters[.savesWritten] == 2)
        #expect(rt.vm.counters[.snapshots] == 2)
        #expect(treeOf(watched) == ["deep", "deep/saves", "deep/saves/a.img"])
        let file = try #require(FileManager.default.contents(atPath: folder + "/a.img"))
        let last = try #require(saver.saved.last)
        #expect(saver.saved.count == 2 && last.0 == "a.img")
        #expect([UInt8](file) == last.1)
        #expect(saver.saved[0].1 != last.1, "two saves gave the same bytes; the test cannot tell them apart")
        #if canImport(Darwin)
        var st = stat()
        #expect(lstat(folder + "/a.img", &st) == 0 && (st.st_mode & 0o777) == 0o600)
        #endif
        rt.noFailures()
        rt.stop()
        let r = try Resumed([UInt8](file), background: 1)
        r.waitAllTerminated()
        #expect(r.vm.resumedProcesses.compactMap { r.result($0) }.contains(100))
        r.stop()
    }
}

/// The confined write itself, under links.
@Suite struct ImageFolderTests {
    private func outsideFile(_ dir: String) -> String {
        let o = dir + "/outside.txt"
        FileManager.default.createFile(atPath: o, contents: Data("outside".utf8))
        return o
    }

    /// The target name is a link to a file outside: the link is replaced by
    /// the image, the outside file is untouched.
    @Test func aLinkAtTheNameIsReplacedAndNeverFollowed() throws {
        let d = saveTestDirectory("link-name")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let outside = outsideFile(d)
        try FileManager.default.createDirectory(atPath: d + "/saves", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: d + "/saves/a.img", withDestinationPath: outside)
        let f = try #require(ImageFolder(d + "/saves"))
        #expect(f.save(name: "a.img", bytes: [1, 2, 3]) == .written)
        #expect(String(decoding: FileManager.default.contents(atPath: outside)!, as: UTF8.self) == "outside")
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: d + "/saves/a.img")) == nil)
        #expect([UInt8](FileManager.default.contents(atPath: d + "/saves/a.img")!) == [1, 2, 3])
    }

    /// The folder's last component is a link: refused, nothing written
    /// where it points.
    @Test func aFolderThatIsALinkIsRefused() throws {
        let d = saveTestDirectory("link-folder")
        defer { try? FileManager.default.removeItem(atPath: d) }
        try FileManager.default.createDirectory(atPath: d + "/real", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: d + "/saves", withDestinationPath: d + "/real")
        let f = try #require(ImageFolder(d + "/saves"))
        guard case .refused(let why) = f.save(name: "a.img", bytes: [1]) else { Issue.record("written through a link"); return }
        #expect(why.contains("is a link"), "\(why)")
        #expect(treeOf(d + "/real") == [])
    }

    /// A link planted while a save is in progress does not move the write:
    /// at the name (replaced by the rename), and in the folder's own place
    /// (the write goes on in the folder the descriptor holds, moved away).
    @Test func aLinkPlantedDuringASaveDoesNotMoveTheWrite() throws {
        let d = saveTestDirectory("link-during")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let outside = outsideFile(d)
        try FileManager.default.createDirectory(atPath: d + "/elsewhere", withIntermediateDirectories: true)
        // At the name.
        guard let atName = ImageFolder(d + "/saves", beforeRename: { _ in
            try? FileManager.default.createSymbolicLink(atPath: d + "/saves/a.img", withDestinationPath: outside)
        }) else { Issue.record("no folder"); return }
        #expect(atName.save(name: "a.img", bytes: [7]) == .written)
        #expect(String(decoding: FileManager.default.contents(atPath: outside)!, as: UTF8.self) == "outside")
        #expect([UInt8](FileManager.default.contents(atPath: d + "/saves/a.img")!) == [7])
        // In the folder's place: the folder moved, a link to another folder put there.
        guard let swapped = ImageFolder(d + "/swap", beforeRename: { _ in
            try? FileManager.default.moveItem(atPath: d + "/swap", toPath: d + "/moved")
            try? FileManager.default.createSymbolicLink(atPath: d + "/swap", withDestinationPath: d + "/elsewhere")
        }) else { Issue.record("no folder"); return }
        #expect(swapped.save(name: "b.img", bytes: [9]) == .written)
        #expect(treeOf(d + "/elsewhere") == [], "the write followed the link: \(treeOf(d + "/elsewhere"))")
        #expect(FileManager.default.contents(atPath: d + "/moved/b.img").map([UInt8].init) == [9])
        // No temporary file is left anywhere.
        #expect(!treeOf(d).contains { $0.contains(".kajo-save-") }, "\(treeOf(d))")
    }

    /// The broken variants show what each guard holds: with the names
    /// joined to the folder's path the swapped folder's image is not in the
    /// moved folder (the rename goes through the link and fails); written in
    /// place under its name, a link at the name refuses the save.
    @Test(arguments: [ImageFolderBroken.pathNotDescriptor, .inPlace])
    func theLinkTestsFailOnTheirBrokenVariants(_ broken: ImageFolderBroken) throws {
        let d = saveTestDirectory("broken")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let outside = outsideFile(d)
        try FileManager.default.createDirectory(atPath: d + "/elsewhere", withIntermediateDirectories: true)
        switch broken {
        case .pathNotDescriptor:
            guard let swapped = ImageFolder(d + "/swap", beforeRename: { _ in
                try? FileManager.default.moveItem(atPath: d + "/swap", toPath: d + "/moved")
                try? FileManager.default.createSymbolicLink(atPath: d + "/swap", withDestinationPath: d + "/elsewhere")
            }, broken: broken) else { Issue.record("no folder"); return }
            let answer = swapped.save(name: "b.img", bytes: [9])
            print("save-broken pathNotDescriptor answer=\(answer) moved=\(treeOf(d + "/moved")) elsewhere=\(treeOf(d + "/elsewhere"))")
            #expect(FileManager.default.contents(atPath: d + "/moved/b.img") == nil)
        case .inPlace:
            try FileManager.default.createDirectory(atPath: d + "/saves", withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(atPath: d + "/saves/a.img", withDestinationPath: outside)
            guard let f = ImageFolder(d + "/saves", beforeRename: nil, broken: broken) else { Issue.record("no folder"); return }
            let answer = f.save(name: "a.img", bytes: [1, 2, 3])
            print("save-broken inPlace answer=\(answer)")
            #expect(answer != .written)
        case .none:
            break
        }
    }

    /// The follow-up, F2: the host's folder may lie under links (its path is
    /// the host's own); a folder one and two missing levels below a parent
    /// that is a link is made and saved into. On f5a187e both were refused
    /// ("could not be made").
    @Test(arguments: ["newdir", "a/b"])
    func aFolderUnderALinkedParentIsMade(_ missing: String) throws {
        let d = saveTestDirectory("linkparent")
        defer { try? FileManager.default.removeItem(atPath: d) }
        try FileManager.default.createDirectory(atPath: d + "/real", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: d + "/linkparent", withDestinationPath: d + "/real")
        let f = try #require(ImageFolder(d + "/linkparent/" + missing))
        let answer = f.save(name: "a.img", bytes: [5])
        print("save-linkparent missing=\(missing) answer=\(answer) tree=\(treeOf(d + "/real"))")
        #expect(answer == .written)
        #expect(FileManager.default.contents(atPath: d + "/real/" + missing + "/a.img").map([UInt8].init) == [5])
    }

    /// The host's folder itself: an absolute path; a name checked again.
    @Test func aFolderIsAnAbsolutePathAndANameIsCheckedAgain() throws {
        #expect(ImageFolder("relative/saves") == nil)
        #expect(ImageFolder("/a/../b") == nil)
        #expect(ImageFolder("/") == nil)
        #expect(ImageFolder("/a/b/")?.folder == "/a/b")
        let d = saveTestDirectory("again")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let f = try #require(ImageFolder(d + "/saves"))
        #expect(f.save(name: "../x.img", bytes: [1]) != .written)
        #expect(treeOf(d) == [], "\(treeOf(d))")
    }
}

/// Each host's default folder, by the system's convention, through the
/// seam for the home directory and the environment; no two hosts share one
/// when case is ignored (the Mac's default file system ignores it).
@Suite struct SaveFolderTests {
    @Test func eachHostsDefaultFolder() {
        let home = "/home/u", env: [String: String] = [:]
        #expect(ImageFolders.folder(for: .commandLine, system: .mac, home: "/Users/u", environment: env) == "/Users/u/Library/Application Support/kajo-cli/Images")
        #expect(ImageFolders.folder(for: .commandLine, system: .linux, home: home, environment: env) == "/home/u/.local/share/kajo/images")
        #expect(ImageFolders.folder(for: .commandLine, system: .linux, home: home, environment: ["XDG_DATA_HOME": "/data"]) == "/data/kajo/images")
        // A relative XDG_DATA_HOME is ignored, as the XDG text says.
        #expect(ImageFolders.folder(for: .commandLine, system: .linux, home: home, environment: ["XDG_DATA_HOME": "data"]) == "/home/u/.local/share/kajo/images")
        #expect(ImageFolders.folder(for: .kajoApp, system: .mac, home: "/Users/u", environment: env) == "/Users/u/Library/Application Support/Kajo/Images")
        #expect(ImageFolders.folder(for: .kajoApp, system: .mac, home: "/Users/u", environment: ["KAJO_SUPPORT_DIR": "/t/s"]) == "/t/s/Images")
        #expect(ImageFolders.folder(for: .macApp, system: .mac, home: "/Users/u", environment: env,
                                    applicationSupport: "/Users/u/Library/Application Support", bundleIdentifier: "com.example.app")
                == "/Users/u/Library/Application Support/com.example.app/Images")
        #expect(ImageFolders.folder(for: .macApp, system: .mac, home: "/Users/u", environment: env, bundleIdentifier: nil) == nil)
        #expect(ImageFolders.folder(for: .iosApp, system: .ios, home: "/c", environment: env,
                                    applicationSupport: "/c/Library/Application Support") == "/c/Library/Application Support/Images")
        #expect(ImageFolders.folder(for: .measuring, system: .mac, home: "/Users/u", environment: env) == nil)
        #expect(ImageFolders.home(environment: ["HOME": "/h"], system: "/s") == "/h")
        #expect(ImageFolders.home(environment: ["HOME": "rel"], system: "/s") == "/s")
    }

    /// The follow-up, F1: the one normalizing function, a table of
    /// spellings (relative to `/w`), and the defaults it folds.
    @Test func pathsAreReadAsTheSystemReadsThem() {
        let rows: [(String, String?)] = [
            ("/a/b", "/a/b"), ("/a/b/", "/a/b"), ("//a///b//", "/a/b"), ("/a/./b/.", "/a/b"),
            ("/a/b/../c", "/a/c"), ("/..", "/"), ("/../../a", "/a"), ("/", "/"),
            ("x", "/w/x"), ("./x", "/w/x"), ("x//y/", "/w/x/y"), ("../up", "/up"), ("../../../up", "/up"),
            (".", "/w"), ("a..b", "/w/a..b"), ("...", "/w/..."), ("", nil),
        ]
        for (given, want) in rows {
            #expect(ImageFolders.normalized(given, relativeTo: "/w") == want, "\(given)")
        }
        #expect(ImageFolders.normalized("x", relativeTo: "rel") == nil)
        // Defaults: a home of `/`, a home ending in `/`, an XDG_DATA_HOME ending in `/`.
        #expect(ImageFolders.folder(for: .commandLine, system: .mac, home: "/", environment: [:]) == "/Library/Application Support/kajo-cli/Images")
        #expect(ImageFolders.folder(for: .commandLine, system: .mac, home: "/Users/u/", environment: [:]) == "/Users/u/Library/Application Support/kajo-cli/Images")
        #expect(ImageFolders.folder(for: .commandLine, system: .linux, home: "/", environment: [:]) == "/.local/share/kajo/images")
        #expect(ImageFolders.folder(for: .commandLine, system: .linux, home: "/h", environment: ["XDG_DATA_HOME": "/data/"]) == "/data/kajo/images")
        #expect(ImageFolders.folder(for: .kajoApp, system: .mac, home: "/Users/u", environment: ["KAJO_SUPPORT_DIR": "/t/s/"]) == "/t/s/Images")
        // Every default is a folder `ImageFolder` takes.
        for host in SaveHost.allCases where host != .measuring {
            for home in ["/", "/Users/u/", "/Users/u"] {
                if let f = ImageFolders.folder(for: host, system: .mac, home: home, environment: [:], applicationSupport: home + "/Library/Application Support",
                                              bundleIdentifier: "com.example.app") {
                    #expect(ImageFolder(f) != nil, "\(host) \(home): \(f)")
                }
            }
        }
    }

    /// A default that cannot be had refuses every name with its reason and
    /// answers no folder.
    @Test func anUnavailableDefaultRefusesWithItsReason() {
        let u = UnavailableSaveFolder(reason: "the default save folder could not be had: test")
        #expect(u.folder == nil)
        #expect(u.save(name: "a.img", bytes: [1]) == .refused("the default save folder could not be had: test"))
    }

    @Test func noTwoHostsShareAFolderWithCaseIgnored() {
        let home = "/Users/u", support = home + "/Library/Application Support"
        // The Kajo app's own bundle identifier names its token's folder; a
        // generated app takes another.
        let folders: [(String, String?)] = [
            ("kajo", ImageFolders.folder(for: .commandLine, system: .mac, home: home, environment: [:])),
            ("Kajo app", ImageFolders.folder(for: .kajoApp, system: .mac, home: home, environment: [:])),
            ("generated", ImageFolders.folder(for: .macApp, system: .mac, home: home, environment: [:], applicationSupport: support,
                                              bundleIdentifier: "dev.katajamaki.kajo.sample")),
            ("token folder", support + "/dev.katajamaki.kajo/Images"),
        ]
        let lower = folders.compactMap { $0.1?.lowercased() }
        #expect(lower.count == folders.count)
        #expect(Set(lower).count == lower.count, "\(folders)")
    }
}
