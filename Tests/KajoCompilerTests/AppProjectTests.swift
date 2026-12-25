// Module 11a: the app project generator (docs/modules/app-project.md, part
// 2); since module 11b the prebuilt pin and the wizard's targets
// (docs/modules/distribution.md). Its output for a fixed input, byte for byte against the fixture
// project; every refusal and the name rules; writing into a directory; the
// generated Tonel compiles with the kernel and its test passes.

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoGenerator
@testable import KajoVM

let appProjectFixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/app-project/Sample").path

let fixtureSpec = AppProjectSpec(name: "Sample", bundleIdentifier: "dev.katajamaki.kajo.sample", team: "BDN6M642M2",
                                 kajo: .path("/path/to/kajo"))

func generated(_ spec: AppProjectSpec) throws -> [GeneratedFile] {
    switch AppProjectGenerator.files(for: spec) {
    case .success(let f): return f
    case .failure(let r): throw r
    }
}

func scratchDirectory(_ tag: String) -> String {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-new-\(getpid())-\(tag)-\(UInt32.random(in: 0...UInt32.max))").path
    try? FileManager.default.removeItem(atPath: d)
    return d
}

@Suite struct AppProjectTests {
    @Test func theOutputForAFixedInputIsTheFixtureByteForByte() throws {
        let files = try generated(fixtureSpec)
        var onDisk: [String] = []
        let e = FileManager.default.enumerator(atPath: appProjectFixture)
        while let p = e?.nextObject() as? String {
            var dir: ObjCBool = false
            FileManager.default.fileExists(atPath: appProjectFixture + "/" + p, isDirectory: &dir)
            if !dir.boolValue { onDisk.append(p) }
        }
        #expect(files.map(\.path) == onDisk.sorted())
        #expect(files.map(\.path) == files.map(\.path).sorted())
        for f in files {
            let want = try #require(FileManager.default.contents(atPath: appProjectFixture + "/" + f.path))
            #expect(Array(f.text.utf8) == Array(want), "\(f.path) differs from the fixture")
        }
        // The same input twice: the same bytes.
        #expect(try generated(fixtureSpec) == files)
        #expect(files.filter(\.executable).map(\.path) == ["scripts/build-foreign.sh", "scripts/build-images.sh", "scripts/build-native.sh"])
    }

    @Test func onlyDebugPlistsNameTheLocalNetwork() throws {
        let files = try generated(fixtureSpec)
        for f in files where f.path.hasSuffix(".plist") {
            let debug = f.path.contains("Debug")
            #expect(f.text.contains("NSBonjourServices") == debug, "\(f.path)")
            #expect(f.text.contains("NSLocalNetworkUsageDescription") == debug, "\(f.path)")
            // An iPhone app renders at 120 Hz only with this key, in both
            // configurations; the Mac has no such cap.
            #expect(f.text.contains("<key>CADisableMinimumFrameDurationOnPhone</key>\n\t<true/>") == f.path.contains("iOS"), "\(f.path)")
            #expect(try PropertyListSerialization.propertyList(from: Data(f.text.utf8), format: nil) is [String: Any])
        }
        let yml = try #require(files.first { $0.path == "project.yml" }).text
        // Debug links the development objects, Release does not; neither
        // links the development product through Xcode.
        #expect(yml.components(separatedBy: "-framework KajoAppDevelopment -framework KajoDev").count == 3)
        // The development product and what calls C (calling C, part 5) in
        // both targets, the compiler's (part B) in the Mac target.
        #expect(yml.components(separatedBy: "link: false").count == 6)
    }

    @Test func thePinIsTheCheckoutsPrebuiltPackageInBothConfigurations() throws {
        let spec = AppProjectSpec(name: "Notes", bundleIdentifier: "com.example.notes",
                                  kajo: .path("/Users/me/Library/Application Support/Kajo/0.2/"))
        let files = try generated(spec)
        let yml = try #require(files.first { $0.path == "project.yml" }).text
        // One local package, the prebuilt one; no package of Kajo's sources,
        // no trait, nothing fetched.
        #expect(yml.contains("packages:\n  Kajo:\n    path: \"/Users/me/Library/Application Support/Kajo/0.2/Prebuilt\"\n"))
        #expect(!yml.contains("KajoPin") && !yml.contains("KajoAppBuild") && !yml.contains("url:"))
        #expect(yml.components(separatedBy: "product: KajoApp\n").count == 3)
        #expect(!yml.contains("DEVELOPMENT_TEAM"))
        #expect(yml.contains("Notes-macOS:") && yml.contains("Notes-iOS:"))
        #expect(yml.contains("ARCHS: arm64"))
        #expect(!files.contains { $0.path.hasPrefix("KajoPin/") })
        let script = try #require(files.first { $0.path == "scripts/build-images.sh" }).text
        #expect(script.contains("kajo_root='/Users/me/Library/Application Support/Kajo/0.2'\nkajo=$kajo_root/Prebuilt/bin/kajo\n"))
        // The build phase compiles nothing: no swift, no toolchain.
        #expect(!script.contains("swift build") && !script.contains("swiftly"))
        let app = try #require(files.first { $0.path == "Sources/App.swift" }).text
        #expect(app.contains("import KajoApp\n#if DEBUG\nimport KajoAppDevelopment\n#if os(macOS)\nimport KajoAppJit\n"))
        #expect(files.contains { $0.path == "src/NotesApp.class.st" })
    }

    /// Part B (docs/modules/mac-apps-jit-part-b.md): the compiler is linked
    /// by the Mac target's Debug configuration alone, with the debug dylib
    /// off there, and handed in by the Swift under `#if DEBUG && os(macOS)`;
    /// the iOS target and every Release configuration name none of it.
    @Test func theMacDebugBuildAloneCarriesTheCompiler() throws {
        let files = try generated(fixtureSpec)
        let yml = try #require(files.first { $0.path == "project.yml" }).text
        let lowering = "\"-Wl,-force_load,$(KAJO_LOWERING)\" -Wl,-u,_kajo_lower_abi -Wl,-u,_kajo_lower_object -Wl,-u,_kajo_lower_memory_abi"
            + " -Wl,-u,_kajo_lower_memory -Wl,-u,_kajo_lower_memory_release -Wl,-u,_kajo_lower_region_new -Wl,-u,_kajo_lower_region_free"
            + " -Wl,-u,_kajo_lower_region_stats"
        let macDebug = """
                Debug:
                  INFOPLIST_FILE: Info-macOS-Debug.plist
                  # The compiler: the app's code in the executable itself (no
                  # debug dylib), where the lowering's entries are looked up.
                  ENABLE_DEBUG_DYLIB: NO
                  KAJO_LOWERING: /path/to/kajo/Prebuilt/lib/libkajo_lower.a
                  OTHER_LDFLAGS: $(inherited) -framework KajoAppDevelopment -framework KajoDev -framework KajoAppJit -framework KajoAOT \(lowering) $(KAJO_FOREIGN_LDFLAGS_$(KAJO_FOREIGN))

        """
        #expect(yml.contains(macDebug), "the Mac target's Debug configuration")
        // Once each: the Mac Debug flags, the setting, the dylib, the product.
        for once in ["-framework KajoAppJit", "-framework KajoAOT", "-force_load,$(KAJO_LOWERING)", "KAJO_LOWERING:", "ENABLE_DEBUG_DYLIB",
                     "product: KajoAppJit\n        link: false"] {
            #expect(yml.components(separatedBy: once).count == 2, "\(once) once")
        }
        // The product is the Mac target's dependency, before the iOS target.
        let mac = try #require(yml.range(of: "Sample-macOS:")), ios = try #require(yml.range(of: "Sample-iOS:"))
        let jit = try #require(yml.range(of: "product: KajoAppJit"))
        #expect(mac.upperBound < jit.lowerBound && jit.upperBound < ios.lowerBound)
        #expect(!yml[ios.lowerBound...].contains("KajoAppJit") && !yml[ios.lowerBound...].contains("kajo_lower"))
        // Release names none of it.
        for release in yml.components(separatedBy: "Release:").dropFirst() {
            let config = release.components(separatedBy: "dependencies:").first ?? ""
            #expect(!config.contains("KajoAppJit") && !config.contains("KajoAOT") && !config.contains("kajo_lower"), "\(config)")
        }
        let app = try #require(files.first { $0.path == "Sources/App.swift" }).text
        #expect(app.contains("import KajoApp\n#if DEBUG\nimport KajoAppDevelopment\n#if os(macOS)\nimport KajoAppJit\n#endif\n#endif\n#if KAJO_FOREIGN\nimport KajoForeign\n#endif\n"))
        #expect(app.contains("""
                #if DEBUG && os(macOS) && KAJO_FOREIGN
                KajoApplication.main(app, development: Development(), compiler: KajoAppJit.compiler, foreign: KajoForeign.engine)
                #elseif DEBUG && os(macOS)
                KajoApplication.main(app, development: Development(), compiler: KajoAppJit.compiler)
                #elseif DEBUG && KAJO_FOREIGN
                KajoApplication.main(app, development: Development(), foreign: KajoForeign.engine)
                #elseif DEBUG
                KajoApplication.main(app, development: Development())
                #elseif KAJO_FOREIGN
                KajoApplication.main(app, foreign: KajoForeign.engine)
                #else
                KajoApplication.main(app)
                #endif
        """))
        // An iOS-only project names nothing of the compiler.
        var spec = fixtureSpec
        spec.platforms = [.iOS]
        for f in try generated(spec) {
            // (build-native.sh names KAJO_LOWER_LIB's libkajo_lower.dylib, a
            // tool's library for kajo aot, as before.)
            #expect(!f.text.contains("KajoAppJit") && !f.text.contains("_kajo_lower_") && !f.text.contains("KAJO_LOWERING"), "\(f.path)")
        }
    }

    /// Calling C from apps (docs/modules/ffi-apps.md): one setting, NO as
    /// written, that every target reads: both configurations take the
    /// frameworks and the condition by it, Release the table its phase
    /// writes for the platform too. The same with one target, whichever.
    @Test func callingCIsOneSettingOffAndOfEveryTarget() throws {
        for platforms in [[.macOS, .iOS], [.macOS], [.iOS]] as [[AppPlatform]] {
            var spec = fixtureSpec
            spec.platforms = platforms
            let files = try generated(spec)
            let yml = try #require(files.first { $0.path == "project.yml" }).text
            func count(_ s: String) -> Int { yml.components(separatedBy: s).count - 1 }
            for once in ["\n    KAJO_FOREIGN: NO\n", "KAJO_FOREIGN_LDFLAGS_YES: -framework KajoForeign -framework CFFI\n", "KAJO_FOREIGN_CONDITION_YES: KAJO_FOREIGN\n",
                         "KAJO_FOREIGN_TABLE_YES: '\"$(PROJECT_DIR)/.build/kajo/foreign/$(PLATFORM_NAME)/kajo_foreign.o\"'\n"] {
                #expect(count(once) == 1, "\(platforms) \(once) once")
            }
            #expect(count("KAJO_FOREIGN: YES") == 0)
            for each in ["$(inherited) $(KAJO_FOREIGN_CONDITION_$(KAJO_FOREIGN))\n", "$(KAJO_FOREIGN_TABLE_$(KAJO_FOREIGN))\n",
                         "product: KajoForeign\n        link: false\n", "scripts/build-foreign.sh\"\n",
                         "          - $(PROJECT_DIR)/.build/kajo/foreign/$(PLATFORM_NAME)/kajo_foreign.o\n"] {
                #expect(count(each) == platforms.count, "\(platforms) \(each) once a target")
            }
            #expect(count("$(KAJO_FOREIGN_LDFLAGS_$(KAJO_FOREIGN))") == 2 * platforms.count, "Debug's link and Release's")
            // The table is Release's: Debug finds a function by name.
            for debug in yml.components(separatedBy: "      Debug:\n").dropFirst() {
                let flags = debug.components(separatedBy: "      Release:\n")[0]
                #expect(flags.contains("$(KAJO_FOREIGN_LDFLAGS_") && !flags.contains("KAJO_FOREIGN_TABLE"), "\(platforms)")
            }
            let phase = try #require(files.first { $0.path == "scripts/build-foreign.sh" }).text
            #expect(phase.contains("if [[ ${CONFIGURATION:-} != Release || ${KAJO_FOREIGN:-NO} != YES ]]; then\n  rm -f $table\n  exit 0\n"))
            #expect(phase.contains("--target $ARCHS-apple-$LLVM_TARGET_TRIPLE_OS_VERSION${LLVM_TARGET_TRIPLE_SUFFIX:-} "), "the simulator's target has a suffix")
            for word in ["clang", "swiftc", ".c "] { #expect(!phase.contains(word), "a build phase runs no compiler: \(word)") }
            let app = try #require(files.first { $0.path == "Sources/App.swift" }).text
            #expect(app.contains("#if KAJO_FOREIGN\nimport KajoForeign\n#endif\n"))
            #expect(app.contains("KAJO_FOREIGN\n        KajoApplication.main(app, development: Development(), foreign: KajoForeign.engine)\n"))
            #expect(app.contains("        #elseif KAJO_FOREIGN\n        KajoApplication.main(app, foreign: KajoForeign.engine)\n"))
        }
    }

    @Test func theWizardsTargetsChooseThePlatforms() throws {
        var spec = fixtureSpec
        spec.platforms = [.macOS]
        var files = try generated(spec)
        var yml = try #require(files.first { $0.path == "project.yml" }).text
        #expect(yml.contains("Sample-macOS:") && !yml.contains("Sample-iOS:") && !yml.contains("iOS: \"18.0\""))
        #expect(files.filter { $0.path.hasSuffix(".plist") }.map(\.path) == ["Info-macOS-Debug.plist", "Info-macOS-Release.plist"])
        spec.platforms = [.iOS]
        files = try generated(spec)
        yml = try #require(files.first { $0.path == "project.yml" }).text
        #expect(!yml.contains("Sample-macOS:") && yml.contains("Sample-iOS:") && !yml.contains("macOS: \"15.0\"") && !yml.contains("ARCHS: arm64"))
        // The iOS target builds only arm64 for the simulator (the prebuilt
        // simulator slice is arm64 only; docs/modules/simulator-slices.md).
        #expect(yml.contains("\"ARCHS[sdk=iphonesimulator*]\": arm64"))
        #expect(files.filter { $0.path.hasSuffix(".plist") }.map(\.path) == ["Info-iOS-Debug.plist", "Info-iOS-Release.plist"])
        // Both, as the fixture: the same files as the default.
        spec.platforms = [.macOS, .iOS]
        #expect(try generated(spec) == (try generated(fixtureSpec)))
        spec.platforms = []
        #expect(AppProjectGenerator.files(for: spec) == .failure(.noTargets))
    }

    @Test func aCheckoutWithoutThePrebuiltKajoIsRefused() throws {
        let fm = FileManager.default
        let d = scratchDirectory("checkout")
        defer { try? fm.removeItem(atPath: d) }
        try fm.createDirectory(atPath: d + "/Prebuilt/bin", withIntermediateDirectories: true)
        #expect(AppProjectGenerator.checkCheckout(.path(d)) == .notACheckout(d))
        fm.createFile(atPath: d + "/Prebuilt/Package.swift", contents: Data())
        fm.createFile(atPath: d + "/Prebuilt/bin/kajo", contents: Data(), attributes: [.posixPermissions: 0o644])
        try fm.createDirectory(atPath: d + "/kernel", withIntermediateDirectories: true)
        #expect(AppProjectGenerator.checkCheckout(.path(d)) == .notACheckout(d))
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d + "/Prebuilt/bin/kajo")
        #expect(AppProjectGenerator.checkCheckout(.path(d)) == nil)
        #expect(AppProjectGenerator.checkCheckout(.path("relative")) != nil)
    }

    @Test func theNameRules() {
        for ok in ["Sample", "Ab", "Notes2", "MyApp", String(repeating: "A", count: 30)] {
            #expect(AppProjectGenerator.checkName(ok) == nil, "\(ok)")
        }
        for bad in ["", "A", "sample", "1App", "My App", "My-App", "My_App", "Ünicode", "Café", String(repeating: "A", count: 31), "App.", "../App"] {
            guard case .invalidName? = AppProjectGenerator.checkName(bad) else {
                Issue.record("\(bad.debugDescription) was not refused as a name")
                continue
            }
        }
        for taken in ["Swift", "Foundation", "UIKit", "AppKit", "Kernel", "Tools", "KajoApp", "KajoPin", "Kajo2", "Object", "Main"] {
            #expect(AppProjectGenerator.checkName(taken) == .reservedName(taken), "\(taken)")
        }
    }

    @Test func everyRefusalIsAValue() {
        func refusal(_ s: AppProjectSpec) -> GeneratorRefusal? {
            if case .failure(let r) = AppProjectGenerator.files(for: s) { return r }
            return nil
        }
        var s = fixtureSpec
        s.name = "bad name"
        guard case .invalidName? = refusal(s) else { Issue.record("name"); return }
        s = fixtureSpec
        s.name = "UIKit"
        #expect(refusal(s) == .reservedName("UIKit"))
        for b in ["", "sample", "dev..sample", ".dev.sample", "dev.sample.", "dev.-sample", "dev.sam ple", "dev.sämple", "dev.sample/x",
                  String(repeating: "a.", count: 80) + "a"] {
            s = fixtureSpec
            s.bundleIdentifier = b
            guard case .invalidBundleIdentifier? = refusal(s) else { Issue.record("bundle identifier \(b.debugDescription)"); continue }
        }
        for t in ["", "ABC", "bdn6m642m2", "BDN6M642M2X", "BDN6M642M!"] {
            s = fixtureSpec
            s.team = t
            #expect(refusal(s) == .invalidTeam(t), "\(t)")
        }
        let badSources: [KajoSource] = [
            .path(""), .path("relative/kajo"), .path("/a/\"b"), .path("/a/$HOME"), .path("/a/`x`"), .path("/a/b\\c"), .path("/a/b\nc"),
            .path("/"), .path("/a/.."),
        ]
        for k in badSources {
            s = fixtureSpec
            s.kajo = k
            guard case .invalidKajoSource? = refusal(s) else { Issue.record("Kajo source \(k)"); continue }
        }
        // Accepted forms.
        for k: KajoSource in [.path("/Users/me/code/kajo"), .path("/Users/me/Library/Application Support/Kajo/0.1")] {
            s = fixtureSpec
            s.kajo = k
            #expect(refusal(s) == nil, "\(k)")
        }
        #expect(GeneratorRefusal.invalidTeam("x").description.contains("development team"))
    }

    @Test func aPathWithAParentComponentIsRefused() {
        let base = "/Users/me/apps"
        #expect(AppProjectGenerator.resolve("Sample", base: base) == .success("/Users/me/apps/Sample"))
        #expect(AppProjectGenerator.resolve("./x/Sample", base: base) == .success("/Users/me/apps/x/Sample"))
        #expect(AppProjectGenerator.resolve("/tmp/Sample", base: base) == .success("/tmp/Sample"))
        for p in ["../Sample", "a/../../b", "x/..", "/tmp/../etc", "", "a\nb"] {
            #expect(AppProjectGenerator.resolve(p, base: base) == .failure(.pathEscapes(p)), "\(p.debugDescription)")
        }
    }

    @Test func writingRefusesADirectoryInUseAndALink() throws {
        let fm = FileManager.default
        let d = scratchDirectory("write")
        defer { try? fm.removeItem(atPath: d) }
        let written = try AppProjectGenerator.write(fixtureSpec, into: d).get()
        #expect(written.count == 14)
        let mode = try fm.attributesOfItem(atPath: d + "/scripts/build-images.sh")[.posixPermissions] as? Int
        #expect(mode == 0o755)
        #expect(fm.contents(atPath: d + "/src/package.st") == Data("Package { #name : #Sample }\n".utf8))
        // Again into the same directory: it is not empty now.
        #expect(AppProjectGenerator.write(fixtureSpec, into: d) == .failure(.directoryNotEmpty(d)))
        // An empty directory is fine; a file or a link in its place is not.
        let empty = scratchDirectory("empty")
        try fm.createDirectory(atPath: empty, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: empty) }
        #expect((try? AppProjectGenerator.write(fixtureSpec, into: empty).get())?.count == 14)
        let file = scratchDirectory("file")
        fm.createFile(atPath: file, contents: Data("x".utf8))
        defer { try? fm.removeItem(atPath: file) }
        #expect(AppProjectGenerator.write(fixtureSpec, into: file) == .failure(.directoryNotEmpty(file)))
        let target = scratchDirectory("target")
        try fm.createDirectory(atPath: target, withIntermediateDirectories: true)
        let link = scratchDirectory("link")
        try fm.createSymbolicLink(atPath: link, withDestinationPath: target)
        defer {
            try? fm.removeItem(atPath: link)
            try? fm.removeItem(atPath: target)
        }
        #expect(AppProjectGenerator.write(fixtureSpec, into: link) == .failure(.pathEscapes(link)))
        #expect((try fm.contentsOfDirectory(atPath: target)).isEmpty)
        // A refused spec writes nothing.
        var bad = fixtureSpec
        bad.name = "x"
        let none = scratchDirectory("none")
        guard case .failure(.invalidName) = AppProjectGenerator.write(bad, into: none) else { Issue.record("written"); return }
        #expect(!fm.fileExists(atPath: none))
    }

    // The native-by-default follow-up (docs/modules/native-by-default.md):
    // a spec that does not name the module turns it on; `native: false`
    // writes NO, and the setting is the only line of the project that
    // differs. The build script's by-hand default follows the setting's.
    @Test func aSpecThatDoesNotNameTheModuleTurnsItOn() throws {
        let on = try #require(try generated(fixtureSpec).first { $0.path == "project.yml" }).text
        #expect(on.contains("\n    KAJO_NATIVE: YES\n"))
        var spec = fixtureSpec
        spec.native = false
        let off = try #require(try generated(spec).first { $0.path == "project.yml" }).text
        #expect(off.contains("\n    KAJO_NATIVE: NO\n"))
        let a = on.split(separator: "\n", omittingEmptySubsequences: false), b = off.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(a.count == b.count)
        #expect(zip(a, b).filter { $0 != $1 }.map { String($0.0) } == ["    KAJO_NATIVE: YES"])
        let script = try #require(try generated(fixtureSpec).first { $0.path == "scripts/build-native.sh" }).text
        #expect(script.contains("${KAJO_NATIVE:-YES} != YES"))
        // A failed step names the setting that turns the module off.
        #expect(script.contains("Set KAJO_NATIVE=NO (in project.yml, or on the xcodebuild line)"))
    }

    // The Release module's part 4 (docs/modules/cranelift-release-part-4.md):
    // the native phase makes the module with the lowering, one object per
    // architecture for the triple Xcode's variables compose, archived by
    // libtool. No C compiler and no C file: the script names neither, nor
    // any option of the producer part 5 removed.
    @Test func theNativePhaseLowersWithNoCompilerAndNoC() throws {
        let script = try #require(try generated(fixtureSpec).first { $0.path == "scripts/build-native.sh" }).text
        #expect(script.contains("aot --target $a-apple-$osver$suffix") && !script.contains("--producer"))
        #expect(script.contains("libtool -static"))
        for word in ["clang", ".c ", ".c\"", "kajo_native_*", "-O2", "--cold-minsize", "--send-helper", "xargs"] {
            #expect(!script.contains(word), "the native phase names \(word)")
        }
        #expect(Templates.nativeAOTOptions.isEmpty, "the lowering's default is its product configuration")
        // An architecture the lowering refuses ends in the line that names
        // the setting.
        #expect(script.contains("die \"kajo aot failed for $a\""))
    }

    // `kajo new` with no flag, `--native` and `--no-native`: the project's
    // setting read back from the written project.yml.
    @Test func kajoNewTurnsTheModuleOnUnlessToldNo() throws {
        let base = ["Notes", "--bundle-id", "com.example.notes", "--kajo", "/path/to/kajo"]
        for (flags, want) in [([String](), "YES"), (["--native"], "YES"), (["--no-native"], "NO"),
                              (["--no-native", "--native"], "YES"), (["--native", "--no-native"], "NO")] {
            let a = try NewArguments.parse(base + flags).get()
            #expect(a.checkout == "/path/to/kajo" && a.directory == nil && a.spec.name == "Notes")
            var spec = a.spec
            spec.kajo = .path(try #require(a.checkout))
            let d = scratchDirectory("native")
            defer { try? FileManager.default.removeItem(atPath: d) }
            _ = try AppProjectGenerator.write(spec, into: d).get()
            let yml = try String(contentsOfFile: d + "/project.yml", encoding: .utf8)
            #expect(yml.contains("\n    KAJO_NATIVE: \(want)\n"), "\(flags)")
        }
        #expect(NewArguments.parse(base + ["--natve"]) == .failure(.init(message: "unknown option --natve", showUsage: true)))
        #expect(NewArguments.parse(["--kajo"]) == .failure(.init(message: "--kajo needs a value", showUsage: true)))
        #expect(NewArguments.parse(base + ["--platforms", "tvOS"]).map(\.spec) == .failure(.init(message: "kajo new: --platforms takes macOS, iOS or macOS,iOS", showUsage: false)))
        #expect(try NewArguments.parse(base + ["--platforms", "iOS", "--team", "T", "--directory", "x"]).get().spec.platforms == [.iOS])
    }

    @Test func theGeneratedAppCompilesWithTheKernelAndItsTestPasses() throws {
        let d = scratchDirectory("tonel")
        defer { try? FileManager.default.removeItem(atPath: d) }
        _ = try AppProjectGenerator.write(fixtureSpec, into: d).get()
        let r = try KernelBuild.build(KernelBuild.sources(in: [kernelDirectory, d + "/src"]))
        #expect(r.warnings.isEmpty)
        #expect(KernelBuild.package(ofFile: d + "/src/SampleApp.class.st") == "Sample")
        let (result, lines) = runKernelTests(r.image, ["--filter", "SampleAppTest"])
        let report = TestReport(lines)
        #expect(try result.get() == 0, "\(report.failures)")
        #expect(report.total == 1 && report.passed == 1)
    }
}
