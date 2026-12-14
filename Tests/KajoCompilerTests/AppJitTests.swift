// The Mac apps under the hot JIT, part B (docs/modules/mac-apps-jit-part-b.md,
// step 2): a generated app's runner (`KajoAppRunner`, what
// `KajoApplication.main` makes) with the compiler a Debug build on the Mac
// hands in. With it and `kajo-jit=hot` the app's VM runs the hot JIT and
// compiles what the app runs hot; with no compiler, with `kajo-jit=off` and
// over a release image it runs interpreted; a refused code region falls
// back with its line; `kajo-jit=` is read as the brief says.
//
// The built app's runs (the generated project's Debug and Release builds,
// the binaries' symbols, the round trip, the rule's launches) are in the
// module's doc and `scripts/new-check.sh`: they need the built app.
//
// Broken variant by hand: KAJO_APP_JIT_TEST=nocompiler makes every runner of
// this suite carry no compiler (as the start's KajoAppRunner, which took
// none); the tests that claim the hot JIT or a fallback of its set-up fail.

import Foundation
import Testing
@testable import KajoApp
@testable import KajoAppDevelopment
import KajoAppJit
@testable import KajoCompiler
@testable import KajoVM

extension MainThreadSuites {
@Suite(.serialized) @MainActor struct AppJitTests {
    /// The runners' platform is unowned by the runtime: the suite holds it.
    private static let platform = PropertyPlatform()

    /// A generated app's runner over `image` with `arguments` (after the
    /// executable's name), the compiler when `compiler`, and the tests'
    /// hot thresholds with the checkout's lowering named, plus `extra`.
    private func runner(_ image: String, _ arguments: [String], compiler: Bool = true,
                        extra: [String: String] = [:]) -> KajoAppRunner {
        let broken = ProcessInfo.processInfo.environment["KAJO_APP_JIT_TEST"] == "nocompiler"
        let r = KajoAppRunner(configuration: KajoAppConfiguration(name: "Sample", appClass: "SampleApp"), platform: Self.platform,
                              development: nil, compiler: compiler && !broken ? KajoAppJit.compiler : nil)
        r.arguments = ["Sample"] + arguments
        r.environment = shellJitEnvironment(extra)
        return r
    }

    /// The fields of the VM's engine report (` key=value`...); any thread.
    nonisolated static func report(_ vm: ShellVM) -> [String: String] {
        var d: [String: String] = [:]
        for f in vm.engineReport().split(separator: " ") {
            let kv = f.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { d[String(kv[0])] = String(kv[1]) }
        }
        return d
    }

    /// With the compiler and `kajo-jit=hot`: the VM says `jit-hot` with
    /// nothing fallen back, and a loop the app runs is lowered and entered
    /// (a quiet bound on the compile thread's counters, and a ceiling). The
    /// wait runs off the main thread: a suite beside this one (the app's
    /// serving tests) hops to the main thread for a view call, and the
    /// tier's loaded sanitizer gate saw that hop wait out its 60 s while
    /// this test held the main thread.
    @Test func aDebugAppWithTheCompilerRunsTheHotJitAndCompiles() async throws {
        let app = runner(sampleDevelopmentImage, ["kajo-jit=hot"])
        #expect(app.start(imagePath: sampleDevelopmentImage))
        defer { closeApp(app) }
        let rt = try #require(app.runtime)
        print("app-jit hot engine=\(rt.engine) result=\(rt.engineResult) refusal=\(app.engineRefusal ?? "-")")
        #expect(rt.engine == "jit-hot")
        #expect(rt.engineResult == AppEngineResult())
        #expect(app.engineRefusal == nil)
        let vm = rt.vm
        let quiet: Double = compilerTestsUnderThreadSanitizer ? 300 : 60
        let (answers, rounds, quietFor, lowered, entered, line) = try await offMain { () -> ([String], Int, Double, Int, Int, String) in
            // No view in the loop: a view call would hop to the main thread.
            let source = "| s | s := 0. 1 to: 20000 do: [:i | s := s + i printString byteSize]. ^ s"
            var answers: [String] = [], rounds = 0, last = "", lastChange = Date()
            let t0 = Date()
            var r = AppJitTests.report(vm)
            while (Int(r["jit_lowered"] ?? "") ?? 0) == 0 || (Int(r["jit_entered"] ?? "") ?? 0) == 0 {
                guard let p = vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(source)]) else { answers.append("no spawn"); break }
                let end = Date().addingTimeInterval(quiet)
                while vm.state(of: p) != .terminated && Date() < end { usleep(1000) }
                answers.append(String(describing: vm.result(of: p)))
                vm.release(p)
                rounds += 1
                r = AppJitTests.report(vm)
                let now = "\(r["jit_lowered"] ?? "-")/\(r["jit_entered"] ?? "-")"
                if now != last { last = now; lastChange = Date() }
                if Date().timeIntervalSince(lastChange) > quiet || Date().timeIntervalSince(t0) > 10 * quiet { break }
            }
            return (answers, rounds, Date().timeIntervalSince(lastChange), Int(r["jit_lowered"] ?? "") ?? 0, Int(r["jit_entered"] ?? "") ?? 0,
                    "rounds=\(rounds) s=\(Int(Date().timeIntervalSince(t0)))\(vm.engineReport())")
        }
        print("app-jit hot \(line)")
        printMargin("appJit.hot.compiles", .quiet, value: quietFor, bound: quiet)
        #expect(answers.allSatisfy { $0 == String(describing: ShellValue?.some(.int(88894))) }, "the loop answered \(answers)")
        #expect(lowered > 0 && entered > 0, "nothing was lowered and entered after \(rounds) rounds: \(line)")
    }

    /// The interpreter: no compiler and no argument (a Release build), the
    /// compiler and `kajo-jit=off`, no compiler and `kajo-jit=hot` (refused
    /// with its line, the app runs), and the compiler over a release image
    /// (the set-up refuses it: a fallback with its word).
    @Test func withNoCompilerOffOrAReleaseImageTheAppRunsInterpreted() throws {
        let cases: [(String, String, [String], Bool, String?, String?)] = [
            ("no compiler", sampleReleaseImage, [], false, nil, nil),
            ("off", sampleDevelopmentImage, ["kajo-jit=off"], true, nil, nil),
            ("no compiler, hot", sampleReleaseImage, ["kajo-jit=hot"], false, nil,
             "kajo-jit=refused kajo-jit=hot: this app carries no compiler (only a Debug build on the Mac does); it runs interpreted"),
            ("release image", sampleReleaseImage, ["kajo-jit=hot"], true, "release-image", nil),
        ]
        for (name, image, args, compiler, fallback, refusal) in cases {
            let app = runner(image, args, compiler: compiler)
            #expect(app.start(imagePath: image), "\(name)")
            defer { closeApp(app) }
            let rt = try #require(app.runtime)
            print("app-jit \(name.replacingOccurrences(of: " ", with: "_")) engine=\(rt.engine) fallback=\(rt.engineResult.fallback ?? "-") refusal=\(app.engineRefusal ?? "-")")
            #expect(rt.engine == "interpreter", "\(name)")
            #expect(rt.engineResult.fallback == fallback, "\(name)")
            #expect(app.engineRefusal == refusal, "\(name)")
            #expect(Self.platform.views.values.contains { $0["text"] == .string("Hello from Kajo") }, "\(name): the app opened")
        }
    }

    /// A refused code region (the seam KAJO_COMPILE_REFUSE=1): the app runs
    /// interpreted, the word is `refused`, and the line names the argument
    /// the app takes.
    @Test func aRefusedRegionFallsBackWithItsLine() throws {
        let app = runner(sampleDevelopmentImage, ["kajo-jit=hot"], extra: ["KAJO_COMPILE_REFUSE": "1"])
        #expect(app.start(imagePath: sampleDevelopmentImage))
        defer { closeApp(app) }
        let rt = try #require(app.runtime)
        print("app-jit refused engine=\(rt.engine) line=\(rt.engineResult.line ?? "-")")
        #expect(rt.engine == "interpreter")
        #expect(rt.engineResult.fallback == "refused")
        let line = rt.engineResult.line ?? ""
        #expect(line.hasPrefix("engine: kajo-jit=hot was asked for, and ") && line.hasSuffix("(kajo-jit=off names the interpreter)"), "\(line)")
    }

    /// Step 4's rule read YES (docs/modules/mac-apps-jit-part-b.md): a
    /// generated app that carries the compiler (a Debug build on the Mac)
    /// runs the hot JIT with no `kajo-jit=` named, nothing fallen back, and
    /// `kajo-jit=off` names the interpreter. An app with no compiler runs as
    /// it did.
    @Test func theDefaultIsTheHotJitWhereTheAppCarriesTheCompiler() throws {
        #expect(KajoApplication.hotByDefault)
        let app = runner(sampleDevelopmentImage, [])
        #expect(app.start(imagePath: sampleDevelopmentImage))
        defer { closeApp(app) }
        let rt = try #require(app.runtime)
        print("app-jit default engine=\(rt.engine) result=\(rt.engineResult)")
        #expect(rt.engine == "jit-hot")
        #expect(rt.engineResult == AppEngineResult())
        let off = runner(sampleDevelopmentImage, ["kajo-jit=off"])
        #expect(off.start(imagePath: sampleDevelopmentImage))
        defer { closeApp(off) }
        #expect(off.runtime?.engine == "interpreter")
        let none = runner(sampleReleaseImage, [], compiler: false)
        #expect(none.start(imagePath: sampleReleaseImage))
        defer { closeApp(none) }
        #expect(none.runtime?.engine == "interpreter" && none.runtime?.engineResult == AppEngineResult() && none.engineRefusal == nil)
    }

    /// `kajo-jit=` as the brief reads it: the last one counts; `off` is the
    /// interpreter; no compiler refuses any mode but `off`; beside a bound
    /// module it is refused; with none, the hot JIT only where the default
    /// says so and the app carries a compiler.
    @Test func theArgumentIsRead() {
        let j = KajoAppJit.compiler
        func ask(_ a: [String], _ c: AppJit?, _ d: Bool, _ n: Bool = false) -> (String?, Bool?, String?) {
            let (choice, refusal) = AppEngine.appChoice(arguments: ["Sample"] + a, compiler: c, hotByDefault: d, native: n)
            return (choice?.mode, choice?.byDefault, refusal)
        }
        #expect(ask(["kajo-jit=hot"], j, false) == ("hot", false, nil))
        #expect(ask(["kajo-jit=all", "kajo-jit=product"], j, false) == ("product", false, nil))
        #expect(ask(["kajo-jit=off"], j, true) == (nil, nil, nil))
        #expect(ask(["jit=hot"], j, false) == (nil, nil, nil))
        #expect(ask([], j, false) == (nil, nil, nil))
        #expect(ask([], j, true) == ("hot", true, nil))
        #expect(ask([], nil, true) == (nil, nil, nil))
        #expect(ask([], j, true, true) == (nil, nil, nil))
        #expect(ask(["kajo-jit=off"], nil, false) == (nil, nil, nil))
        #expect(ask(["kajo-jit=hot"], nil, false).2 == "kajo-jit=refused kajo-jit=hot: this app carries no compiler (only a Debug build on the Mac does); it runs interpreted")
        #expect(ask(["kajo-jit=hot"], nil, false, true).2 == "kajo-jit=refused kajo-jit=hot: this app carries no compiler (only a Debug build on the Mac does); it runs its native module")
        #expect(ask(["kajo-jit=hot"], j, false, true).2 == "kajo-jit=refused kajo-jit=hot: not beside the native module (it is bound; no compile thread)")
        // A mode the set-up does not take reaches it and falls back there
        // (`mode`), as the shells' `jit=warm` does.
        #expect(ask(["kajo-jit=warm"], j, false) == ("warm", false, nil))
    }
}
}  // extension MainThreadSuites
