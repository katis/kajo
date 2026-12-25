// Calling C from apps, part 3 (docs/modules/ffi-apps.md): what a Release
// app's build puts in its table of C functions, and the object it goes to
// the link in. `just new-check` runs the same through a generated project.

import Foundation
import Testing
@testable import KajoAOT
@testable import KajoCompiler
@testable import KajoVM

private func built(_ files: [(file: String, text: [UInt8], tag: String?)], on system: ForeignSystem = .running) throws -> (bindings: [ForeignBindingInfo], tests: [String]) {
    var o = KernelBuild.Options()
    o.release = true
    let r = try KernelBuild.build(files, options: o)
    let image = try Headless.imageForNative(files: [], image: r.image).get()
    defer { image.close() }
    return (image.foreignBindings(on: system), r.testClasses)
}

private func classFile(_ name: String, _ superclass: String, library: String?, function: String) -> [UInt8] {
    let lib = library.map { "{ #category : #a }\n\(name) class >> library [\n\t\($0)\n]\n\n" } ?? ""
    return Array(("\"Bindings.\"\nClass { #name : #\(name), #superclass : #\(superclass) }\n\n" + lib
                  + "{ #category : #a }\n\(name) class >> f ^<Int32> [\n\t<cfunction: '\(function)'>\n]\n").utf8)
}

private func binding(_ cls: String, _ function: String, _ library: String?) -> ForeignBindingInfo {
    ForeignBindingInfo(className: cls, method: "\(cls) class>>\(function)", function: function, library: library)
}

@Suite struct ForeignTableTests {
    /// The kernel's own bindings, sorted by the rule of what a test class
    /// is, against the written list (an expected result: a binding added to
    /// the kernel changes it).
    @Test func theKernelsBindingsAreSortedAsWritten() throws {
        let (bindings, tests) = try built(KernelBuild.sources(in: [kernelDirectory]))
        let got = bindings.map { "\(tests.contains($0.className) ? "left-out" : "kept") \($0.method) \($0.function)" }.sorted()
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/foreign-table/kernel-bindings.txt").path
        let want = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") }
        print("foreign table: the kernel's bindings \(got)")
        #expect(got == want)
        #expect(!tests.contains("TestCase") && tests.contains("ForeignTest"))
    }

    /// The two halves of the rule, each alone, and what is neither.
    @Test func aTestClassInheritsFromTestCaseOrLiesInTests() throws {
        let files = try KernelBuild.sources(in: [kernelDirectory]) + [
            ("src/InRoot.class.st", classFile("InRoot", "TestCase", library: "<library: ''>", function: "getpid"), nil),
            ("src/Below.class.st", classFile("Below", "InRoot", library: nil, function: "getppid"), nil),
            ("src/Tests/Helper.class.st", classFile("Helper", "Object", library: "<library: ''>", function: "getuid"), "Tests"),
            ("src/Calls/Mine.class.st", classFile("Mine", "Object", library: "<library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>", function: "zlibVersion"), "Calls"),
            ("src/Bare.class.st", classFile("Bare", "Object", library: nil, function: "getgid"), nil),
        ]
        let (bindings, tests) = try built(files)
        #expect(["InRoot", "Below", "Helper"].allSatisfy(tests.contains) && !tests.contains("Mine") && !tests.contains("Bare"), "\(tests)")
        func library(_ cls: String) -> String?? { bindings.first { $0.className == cls }.map(\.library) }
        // The library as the VM finds it: inherited, this system's own, none.
        #expect(library("Below") == .some(""))
        #expect(library("Mine") == .some(foreignLibraryFile(["z", "libz.dylib", "libz.so.1"])))
        #expect(library("Bare") == .some(nil))
        #expect(bindings.first { $0.className == "Mine" }?.method == "Mine class>>f")
    }

    /// Which file each system is asked for, for each form of the pragma: an
    /// iPhone, an iPad and their simulator take the Mac's.
    @Test func aLibrarysNameIsSaidForEachSystem() {
        let forms: [[String?]] = [["z"], ["z", "libz.dylib", "libz.so.1"], ["/usr/lib/libz.1.dylib"], [""], ["libz.tbd"], ["z", nil, nil], [nil]]
        let want: [ForeignSystem: [String?]] = [
            .macOS: ["libz.dylib", "libz.dylib", "/usr/lib/libz.1.dylib", "", "libz.tbd", "libz.dylib", nil],
            .iOS: ["libz.dylib", "libz.dylib", "/usr/lib/libz.1.dylib", "", "libz.tbd", "libz.dylib", nil],
            .linux: ["libz.so", "libz.so.1", "/usr/lib/libz.1.dylib", "", "libz.tbd", "libz.so", nil],
        ]
        for system in ForeignSystem.allCases {
            let got = forms.map { foreignLibraryFile($0, on: system) }
            print("foreign library names \(system): \(got.map { $0 ?? "nil" })")
            #expect(got == want[system], "\(system)")
        }
    }

    /// The build on the Mac writes the name the VM will ask for where the
    /// app runs: both are `foreignLibraryFile`'s for the target's system.
    @Test func theBuildersNameIsTheTargetsNotTheHosts() throws {
        for (target, system) in [("arm64-apple-macos15.0", .macOS), ("arm64-apple-ios18.0", .iOS), ("arm64-apple-ios18.0-simulator", .iOS),
                                 ("aarch64-unknown-linux-gnu", .linux), ("wasm32-unknown-wasi", nil)] as [(String, ForeignSystem?)] {
            #expect(ForeignSystem(target: target) == system, "\(target)")
        }
        #if os(macOS)
        #expect(ForeignSystem.running == .macOS)
        #elseif os(Linux)
        #expect(ForeignSystem.running == .linux)
        #endif
        let pragma = "<library: 'z' macOS: 'libmine.dylib' linux: 'libmine.so.1'>"
        let files = try KernelBuild.sources(in: [kernelDirectory]) + [("src/Mine.class.st", classFile("Mine", "Object", library: pragma, function: "zlibVersion"), nil)]
        for system in ForeignSystem.allCases {
            let file = try #require(try built(files, on: system).bindings.first { $0.className == "Mine" }?.library)
            print("foreign table \(system): Mine \(file)")
            #expect(file == foreignLibraryFile(["z", "libmine.dylib", "libmine.so.1"], on: system))
            #expect(file == (system == .linux ? "libmine.so.1" : "libmine.dylib"))
        }
    }

    @Test func aPlanHoldsEachFunctionOnceAndAsksForEachLibraryOnce() throws {
        let bs = [binding("A", "getpid", ""), binding("B", "getpid", ""), binding("A", "crc32", "libz.dylib"), binding("A", "adler32", "libz.dylib"),
                  binding("S", "SecRandomCopyBytes", "/System/Library/Frameworks/Security.framework/Security"), binding("T", "no_such", "libnone.dylib")]
        let found: Set = ["/sdk/lib/libz.tbd", "/sdk/fw/Security.framework"]
        let plan = try ForeignTablePlan.make(bs, testClasses: ["T"], libraries: ["/other", "/sdk/lib"], frameworks: ["/sdk/fw"], exists: found.contains).get()
        #expect(plan.text == """
        link\t-framework\tSecurity
        link\t-lz
        entry\t/System/Library/Frameworks/Security.framework/Security\tSecRandomCopyBytes\tS class>>SecRandomCopyBytes
        entry\tlibz.dylib\tadler32\tA class>>adler32
        entry\tlibz.dylib\tcrc32\tA class>>crc32
        entry\t\tgetpid\tA class>>getpid, B class>>getpid

        """)
        #expect(plan.leftOut == [bs[5]])
    }

    /// Each refusal, with every binding it is about, all in one go.
    @Test func aPlanThatCannotHoldIsRefusedByName() {
        func lines(_ bs: [ForeignBindingInfo]) -> [String] {
            guard case .failure(let r) = ForeignTablePlan.make(bs, testClasses: [], libraries: ["/l"], frameworks: ["/f"], exists: { $0 == "/l/libz.tbd" }) else { return [] }
            print("foreign table refused: \(r.lines)")
            return r.lines
        }
        #expect(lines([binding("A", "f", nil)]) == ["the function 'f' (bound by A class>>f) has no library: the class has no #library method with a library pragma"])
        #expect(lines([binding("A", "f\tg", "")]) == ["the names of A class>>f\tg hold a control character"])
        #expect(lines([binding("A", "malloc", ""), binding("B", "malloc", "libz.dylib"), binding("C", "h", "libkajo-none.dylib"),
                       binding("D", "i", "Foo.framework/Foo"), binding("E", "j", "thing.so")]) == [
            "the function 'malloc' is bound from two libraries, and a link binds a name once: the process itself (bound by A class>>malloc), 'libz.dylib' (bound by B class>>malloc). Name one library in all of them",
            "no library 'Foo.framework/Foo' (bound by D class>>i) where the linker looks: /f",
            "no library 'libkajo-none.dylib' (bound by C class>>h) where the linker looks: /l",
            "the library 'thing.so' (bound by E class>>j) cannot be linked: a library is named lib<name>.dylib, a framework <name>.framework/<name>",
        ])
    }

    #if os(macOS)
    /// The object through Apple's linker under `-dead_strip`, with nothing
    /// that names the table and no library on the line: the entries are
    /// bound and read back by the app's reader; the control without the
    /// used mark has no section; a function that does not exist fails the
    /// link, which names it and the method that binds it.
    @Test func theLinkBindsTheTableAndNamesWhatIsMissing() throws {
        let dir = scratchDirectory("foreign-table")
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        func link(_ tag: String, _ bs: [ForeignBindingInfo], used: Bool = true) throws -> (rc: Int32, said: String, dylib: String) {
            let sdk = tool("/usr/bin/xcrun", ["--show-sdk-path"]).said.trimmingCharacters(in: .whitespacesAndNewlines)
            let plan = try ForeignTablePlan.make(bs, testClasses: [], libraries: [sdk + "/usr/lib"], frameworks: []).get()
            let o = "\(dir)/\(tag).o", d = "\(dir)/\(tag).dylib"
            #expect(AOTLowering.foreignTable(plan, triple: "arm64-apple-macos15.0", to: o, used: used, library: checkoutLowerLibrary) == nil)
            let r = tool("/usr/bin/xcrun", ["clang", "-shared", "-target", "arm64-apple-macos15.0", "-Wl,-dead_strip", "-o", d, o])
            return (r.rc, r.said, d)
        }
        func section(_ path: String) throws -> (UnsafeRawPointer, UInt)? {
            _ = try #require(unsafe dlopen(path, RTLD_NOW | RTLD_LOCAL), "\(path)")
            for i in 0..<_dyld_image_count() where unsafe String(cString: _dyld_get_image_name(i)).hasSuffix((path as NSString).lastPathComponent) {
                var size: UInt = 0
                let h = unsafe UnsafeRawPointer(_dyld_get_image_header(i)!).assumingMemoryBound(to: mach_header_64.self)
                return unsafe getsectiondata(h, "__DATA_CONST", "__kajo_ffi", &size).map { (UnsafeRawPointer($0), size) }
            }
            return nil
        }
        let bs = [binding("Mine", "getpid", ""), binding("Mine", "crc32", "libz.dylib")]
        let kept = try link("kept", bs)
        #expect(kept.rc == 0 && !kept.said.contains("warning"), "\(kept.said)")
        let s = try #require(try section(kept.dylib))
        let table = unsafe ForeignLinkTable.read(s.0, bytes: Int(s.1))
        print("foreign table linked: bytes=\(s.1) \(table.mapValues { $0.keys.sorted() })")
        #expect(table.keys.sorted() == ["", "libz.dylib"])
        let process = unsafe UInt(bitPattern: dlsym(UnsafeMutableRawPointer(bitPattern: -2), "getpid"))
        #expect(process != 0 && table[""]?["getpid"] == process)
        let crc = try #require(unsafe UnsafeRawPointer(bitPattern: table["libz.dylib"]?["crc32"] ?? 0))
        typealias Crc = @convention(c) (UInt, UnsafePointer<UInt8>, UInt32) -> UInt
        #expect(unsafe unsafeBitCast(crc, to: Crc.self)(0, [97, 98, 99], 3) == 891_568_578)

        let control = try link("control", bs, used: false)
        #expect(control.rc == 0)
        #expect(try section(control.dylib) == nil, "the linker kept a table nothing marks used")

        let missing = try link("missing", bs + [binding("Mine", "kajo_no_such_function", "")])
        print("foreign table missing: \(missing.said)")
        #expect(missing.rc != 0 && missing.said.contains("_kajo_no_such_function") && missing.said.contains("Mine class>>kajo_no_such_function"), "\(missing.said)")
    }

    private func tool(_ path: String, _ arguments: [String]) -> (rc: Int32, said: String) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.standardOutput = out
        p.standardError = out
        guard (try? p.run()) != nil else { return (-1, "cannot run \(path)") }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
    #endif
}
