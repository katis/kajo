// The Mac apps under the hot JIT, step 1 (docs/modules/mac-apps-jit.md): the
// engine of an app's or a shell's VM, chosen through KajoApp's seam
// (`AppEngine.prepare`, `ShellRuntime.init`) with the compiler the Mac shell
// carries (`KajoAppJit.compiler`). Each fallback has its line and its word,
// and the VM runs interpreted; the engine is what `session.open` answers;
// a host with no compiler refuses `jit=`; and a client debugs an error
// inside a compiled method of a runtime served the app's way.
//
// The scripted app runs (the Mac shell's modes, the Kajo app's launch, the
// iOS shell's binary, the scratch dmg) are in the module's doc: they need
// the built app.

import Foundation
import Testing
@testable import KajoApp
@testable import KajoAppDevelopment
import KajoAppJit
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoShellCore
@testable import KajoVM

/// The tests' settings for the hot JIT (the serving tests' low thresholds)
/// with the checkout's lowering named, plus `extra`.
func shellJitEnvironment(_ extra: [String: String] = [:]) -> [String: String] {
    var env = jitServeSettings
    if FileManager.default.fileExists(atPath: checkoutLowerLibrary) { env["KAJO_LOWER_LIB"] = checkoutLowerLibrary }
    return env.merging(extra) { _, b in b }
}

/// The project image (the kernel and the Sample package) as a file.
let shellEngineImageFile: String = {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-shell-engine-\(getpid()).img").path
    FileManager.default.createFile(atPath: path, contents: Data(projectImage))
    return path
}()

extension MainThreadSuites {
@Suite(.serialized) struct ShellEngineTests {
    /// A runtime made the shells' way with `choice`.
    /// The runtime's platform is unowned: the suite holds it.
    @MainActor private static let platform = PropertyPlatform()

    @MainActor private func runtime(_ choice: AppEngineChoice?) throws -> ShellRuntime {
        var o = Headless.Options()
        o.workers = 2
        o.heapMiB = 512
        o.stopsForDebugger = true
        // By hand: KAJO_SHELL_ENGINE_TEST=off makes every runtime the
        // start's (no choice reaches it): the tests that claim compiled code
        // or the hot JIT must fail.
        let off = ProcessInfo.processInfo.environment["KAJO_SHELL_ENGINE_TEST"] == "off"
        return try ShellRuntime(imagePath: shellEngineImageFile, options: o, platform: Self.platform, events: { _ in },
                                engine: off ? nil : choice)
    }

    /// `jit=hot` with the compiler: the runtime's VM says `jit-hot`, and
    /// nothing fell back.
    @Test @MainActor func theHotJitIsSetUpAndTheEngineSaid() throws {
        let rt = try runtime(AppEngineChoice(mode: "hot", byDefault: false, jit: KajoAppJit.compiler, environment: shellJitEnvironment()))
        defer { rt.vm.close() }
        print("shell-engine hot engine=\(rt.engine) result=\(rt.engineResult)")
        #expect(rt.engine == "jit-hot")
        #expect(rt.engineResult == AppEngineResult())
    }

    /// No choice: the interpreter, said.
    @Test @MainActor func noChoiceIsTheInterpreterSaid() throws {
        let rt = try runtime(nil)
        defer { rt.vm.close() }
        #expect(rt.engine == "interpreter")
        #expect(rt.engineResult == AppEngineResult())
    }

    /// Every way the default cannot compile: the runtime is made all the
    /// same, runs interpreted, and says the word and why in one line.
    @Test(arguments: [
        ("no-lowering", ["KAJO_LOWER_LIB": "/nonexistent/libkajo_lower.dylib"]),
        ("refused", ["KAJO_COMPILE_REFUSE": "1"]),
        ("interface", ["KAJO_JIT_DEFAULT_SEAM": "interface"]),
        ("full", ["KAJO_JIT_DEFAULT_SEAM": "full"]),
        ("setting", ["KAJO_JIT_TICKS": "0"]),
        ("lowering", ["KAJO_JIT_UNIT0_FAIL": "1"]),
    ])
    @MainActor func aDefaultThatCannotCompileRunsInterpretedWithItsLine(_ word: String, _ seam: [String: String]) throws {
        let rt = try runtime(AppEngineChoice(mode: "hot", byDefault: true, jit: KajoAppJit.compiler, environment: shellJitEnvironment(seam)))
        defer { rt.vm.close() }
        rt.start()
        print("shell-engine fallback seam=\(seam) engine=\(rt.engine) fallback=\(rt.engineResult.fallback ?? "-") line=\(rt.engineResult.line ?? "-")")
        #expect(rt.engine == "interpreter")
        #expect(rt.engineResult.fallback == word)
        #expect(rt.engineResult.line?.hasPrefix("engine: the default engine is the hot JIT, and ") == true, "\(rt.engineResult)")
        #expect(rt.engineResult.line?.hasSuffix("the image runs interpreted (jit=off names the interpreter)") == true)
        // It runs: a Process answers.
        let p = try #require(rt.vm.spawn("classCount", receiver: "Smalltalk"))
        rt.vm.waitUntilTerminated(p)
        #expect((rt.vm.result(of: p)?.int ?? 0) > 100, "\(rt.vm.result(of: p).map { "\($0)" } ?? "nil")")
        rt.vm.release(p)
    }

    /// The hot JIT's set-up, step 1 (docs/modules/jit-setup.md): an
    /// explicit `jit=hot` whose first unit cannot be made (after the
    /// runtime's own load) falls back as a default does, with the
    /// explicit choice's line: an app never stops.
    @Test(arguments: [("refused", ["KAJO_COMPILE_REFUSE": "1"]), ("lowering", ["KAJO_JIT_UNIT0_FAIL": "1"])])
    @MainActor func anExplicitChoiceWhoseFirstUnitFailsRunsInterpretedWithItsLine(_ word: String, _ seam: [String: String]) throws {
        let rt = try runtime(AppEngineChoice(mode: "hot", byDefault: false, jit: KajoAppJit.compiler, environment: shellJitEnvironment(seam)))
        defer { rt.vm.close() }
        print("shell-engine explicit seam=\(seam) engine=\(rt.engine) fallback=\(rt.engineResult.fallback ?? "-") line=\(rt.engineResult.line ?? "-")")
        #expect(rt.engine == "interpreter")
        #expect(rt.engineResult.fallback == word)
        #expect(rt.engineResult.line?.hasPrefix("engine: jit=hot was asked for, and its first unit was not made: ") == true, "\(rt.engineResult)")
        #expect(rt.engineResult.line?.hasSuffix("the image runs interpreted (jit=off names the interpreter)") == true)
    }

    /// A host that carries no compiler (the iOS shell) refuses any `jit=`
    /// but `off`, with its line; so does any host beside `native=1`; the
    /// default is taken only where asked, and `jit=off` is the interpreter.
    @Test func theLaunchArgumentIsReadAndRefused() {
        let bare = LaunchOptions(["shell", "jit=hot"])
        let (c1, r1) = shellEngineChoice(bare, hotByDefault: false, native: false)
        #expect(c1?.mode == nil && r1 == "jit=refused jit=hot: this host carries no compiler; the mode runs interpreted")
        var withCompiler = bare
        withCompiler.compiler = KajoAppJit.compiler
        let (c2, r2) = shellEngineChoice(withCompiler, hotByDefault: false, native: true)
        #expect(c2?.mode == nil && r2 == "jit=refused jit=hot: not beside native=1 (the native module is bound; no compile thread)")
        let (c3, r3) = shellEngineChoice(withCompiler, hotByDefault: false, native: false)
        #expect(c3?.mode == "hot" && c3?.byDefault == false && r3 == nil)
        var none = LaunchOptions(["shell"])
        none.compiler = KajoAppJit.compiler
        #expect(shellEngineChoice(none, hotByDefault: false, native: false).0?.mode == nil)
        #expect(shellEngineChoice(none, hotByDefault: true, native: false).0?.byDefault == true)
        #expect(shellEngineChoice(none, hotByDefault: true, native: true).0?.mode == nil)
        var off = LaunchOptions(["shell", "jit=off"])
        off.compiler = KajoAppJit.compiler
        let (c4, r4) = shellEngineChoice(off, hotByDefault: true, native: false)
        #expect(c4?.mode == nil && r4 == nil)
        // The iOS shell with jit=off says nothing.
        let (c5, r5) = shellEngineChoice(LaunchOptions(["shell", "jit=off"]), hotByDefault: false, native: false)
        #expect(c5?.mode == nil && r5 == nil)
    }

    /// The developer UI's default (docs/modules/typing-idle.md, "The
    /// default's rule, fourth reading"; decision 112's addendum): on the Mac
    /// the Kajo app and `mode=dev` take the hot JIT when no `jit=` is given,
    /// so a launch with none runs `jit-hot` with nothing fallen back, and
    /// `jit=off` still names the interpreter.
    @Test @MainActor func theDeveloperUIsDefaultOnTheMacIsTheHotJit() throws {
        #expect(DevMode.hotByDefault)
        var none = LaunchOptions(["shell"])
        none.compiler = KajoAppJit.compiler
        let (c1, r1) = shellEngineChoice(none, hotByDefault: DevMode.hotByDefault, native: false, environment: shellJitEnvironment())
        #expect(c1?.mode == "hot" && c1?.byDefault == true && r1 == nil)
        let rt = try runtime(c1)
        defer { rt.vm.close() }
        print("shell-engine default engine=\(rt.engine) result=\(rt.engineResult)")
        #expect(rt.engine == "jit-hot")
        #expect(rt.engineResult == AppEngineResult())
        var off = LaunchOptions(["shell", "jit=off"])
        off.compiler = KajoAppJit.compiler
        let (c2, r2) = shellEngineChoice(off, hotByDefault: DevMode.hotByDefault, native: false)
        #expect(c2 == nil && r2 == nil)
        let rt2 = try runtime(c2)
        defer { rt2.vm.close() }
        #expect(rt2.engine == "interpreter")
    }

    /// A mode `jit=` does not take, and a host's choice with no compiler.
    @Test func aBadModeAndNoCompilerFallBack() {
        var o = Headless.Options()
        let r1 = AppEngine.prepare(AppEngineChoice(mode: "warm", byDefault: false, jit: KajoAppJit.compiler), options: &o)
        #expect(r1.fallback == "mode" && o.engine == "interpreter")
        let r2 = AppEngine.prepare(AppEngineChoice(mode: "hot", byDefault: true, jit: nil), options: &o)
        #expect(r2.fallback == "no-compiler" && o.engine == "interpreter")
    }

    /// Test 7 of the brief: the debugger in a runtime served the app's way
    /// (ShellRuntime with the protocol served by KajoAppDevelopment), under
    /// the hot JIT: an error inside a method the session made hot stops,
    /// the stopped Process's stack carries a native marker, its frames are
    /// read, and after the missing method is defined the send is retried and
    /// the Process finishes.
    @Test @MainActor func anErrorInAHotMethodOfTheAppsVMIsDebugged() async throws {
        let rt = try runtime(AppEngineChoice(mode: "hot", byDefault: true, jit: KajoAppJit.compiler, environment: shellJitEnvironment()))
        rt.start()
        defer {
            rt.stopProtocol()
            rt.vm.close()
        }
        #expect(rt.engine == "jit-hot")
        let server = try #require(try rt.serveProtocol(socket: socketNames.next()))
        let token = server.token, path = server.path
        let vm = rt.vm
        let (engine, marked, methods, answer) = try await offMain { () -> (String, Int, [String], String) in
            let s = try ProtocolClient(path: path)
            defer { s.close() }
            let info = try s.open(token: token, client: "agent:shell-engine", package: "Sample", timeout: 60, margin: "shellEngine")
            let src = "sum: n fail: k\n\t| s |\n\ts := 0.\n\t1 to: n do: [:i | s := s + i. i = k ifTrue: [s := s + (self zork: s)]].\n\t^ s"
            try s.defineClass("SEErr", [src])
            // Hot: run it until the compile thread bound it (quiet-bounded
            // on the bound list, with a ceiling).
            let quiet: Double = compilerTestsUnderThreadSanitizer ? 300 : 60
            var last = vm.nativeLook().bound.count, lastChange = Date(), t0 = Date()
            while !vm.nativeLook().isBound("SEErr>>sum:fail:") {
                _ = try s.eval("SEErr new sum: 200000 fail: 0")
                let n = vm.nativeLook().bound.count
                if n != last { last = n; lastChange = Date() }
                if Date().timeIntervalSince(lastChange) > quiet || Date().timeIntervalSince(t0) > 10 * quiet {
                    Issue.record("SEErr>>sum:fail: was not bound: \(vm.nativeLook().bound.count) methods bound")
                    break
                }
            }
            let (p, e) = try s.stopIn("SampleDebug result: (SEErr new sum: 200000 fail: 777)")
            #expect(e["reason"] == .string("error"))
            let marked = vm.nativeLook().markers[p.int ?? -1] ?? 0
            let fs = try s.request("process.frames", [("process", p)]).array ?? []
            try s.compile("SEErr", "zork: x\n\t^ 1")
            _ = try s.request("process.retrySend", [("process", p)])
            try s.waitForResult("20000100001")
            let answer = try s.eval("SampleDebug result")["value"]?.string ?? "?"
            return (info["engine"]?.string ?? "-", marked, fs.compactMap { $0["method"]?.string }, answer)
        }
        print("shell-engine debug engine=\(engine) markers=\(marked) frames=\(methods.prefix(4)) answer=\(answer)")
        #expect(engine == "jit-hot", "session.open said \(engine)")
        #expect(marked > 0, "no native marker on the stopped Process's stack")
        #expect(methods.contains("SEErr>>sum:fail:"), "\(methods)")
        #expect(answer == "20000100001")
    }
}
}  // extension MainThreadSuites
