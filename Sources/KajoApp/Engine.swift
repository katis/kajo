import Foundation
import KajoVM

// The Mac apps under the hot JIT, part A (docs/modules/mac-apps-jit.md,
// step 1): the engine an app's or a shell's VM runs on. KajoApp does not
// depend on the compiler (KajoAOT): the JIT's set-up reaches it as a value
// the host hands in (`AppJit`), as the development half does. The Mac shell
// passes `KajoAppJit.compiler` (the library product `KajoAppJit`); the iOS
// shell passes nothing, and nothing of the compiler is in its binary.
//
// `AppEngine.prepare` is the one place an app's or a shell's options get a
// JIT (every maker of options goes through it: `ShellRuntime.init` and the
// shells' golden mode, which runs no ShellVM); `ShellRuntime.init` is the one
// place `ShellVM.engine` is set. A default never stops an app that would
// have launched: whatever keeps the JIT from being set up, the VM runs
// interpreted, `fallback` names why in one word and `line` in a sentence.
//
// Part B (docs/modules/mac-apps-jit-part-b.md): a generated app's Debug
// build on the Mac carries the compiler too, handed in by its own Swift
// (`KajoApplication.main(_:development:compiler:)`), and reads
// `kajo-jit=hot|all|product|off` (`AppEngine.appChoice`); its Release build,
// its iOS build and its simulator build hand in none.

/// The JIT's set-up, handed in by a host that carries the compiler.
public struct AppJit: Sendable {
    /// One set-up for `mode` (`hot`, `all` or `product`) over an image's
    /// bytes or kasm files, with the environment's settings and seams.
    public typealias Make = @Sendable (_ mode: String, _ image: [UInt8]?, _ files: [(path: String, text: String)],
                                       _ environment: [String: String]) -> AppJitOutcome
    public let make: Make
    public init(make: @escaping Make) { self.make = make }
}

/// What a set-up answered: something that gives a VM's options the
/// compile thread, or a refusal.
public enum AppJitOutcome: Sendable {
    case ready(AppJitSetup)
    case refused(word: String, line: String)
}

/// A set-up, opaque to the app: it gives the options the compile thread's
/// configuration and unit 0. The hot JIT's set-up (docs/modules/jit-setup.md,
/// step 1): what it gives is the set-up's second half, which the VM's host
/// runs on its own load of the image; `refusal` answers, once the host ran
/// it, the word and the clause of a refusal there (nil before, and when the
/// compile thread was had).
public final class AppJitSetup: @unchecked Sendable {
    let give: (inout Headless.Options) -> Void
    let refusal: () -> (word: String, line: String)?
    public init(_ give: @escaping (inout Headless.Options) -> Void,
                refusal: @escaping () -> (word: String, line: String)? = { nil }) {
        self.give = give
        self.refusal = refusal
    }
}

/// What a launch asks of the engine.
public struct AppEngineChoice: Sendable {
    /// `hot`, `all` or `product`; nil runs interpreted.
    public var mode: String?
    /// The choice is a default (the Kajo app, `mode=dev`), not a `jit=`.
    public var byDefault: Bool
    /// The host's compiler; nil where the host carries none.
    public var jit: AppJit?
    /// The settings and seams the set-up reads (the process's; a test hands
    /// its own).
    public var environment: [String: String]
    /// The launch argument that names the engine, for the fallback's line:
    /// `jit` in the shells, `kajo-jit` in a generated app.
    public var argument: String
    public init(mode: String?, byDefault: Bool, jit: AppJit?,
                environment: [String: String] = ProcessInfo.processInfo.environment, argument: String = "jit") {
        self.mode = mode
        self.byDefault = byDefault
        self.jit = jit
        self.environment = environment
        self.argument = argument
    }
}

/// What came of a choice: the word of a fallback and its line, both nil
/// when the choice was had (or none was made).
public struct AppEngineResult: Sendable, Equatable {
    public var fallback: String?
    public var line: String?
    public init(fallback: String? = nil, line: String? = nil) {
        self.fallback = fallback
        self.line = line
    }
}

public enum AppEngine {
    /// The modes `jit=` takes besides `off`.
    public static let modes = ["hot", "all", "product"]

    /// Gives `options` the JIT `choice` asks for over the image at
    /// `imagePath` (or the kasm `files`), or answers why not. Never throws
    /// and never stops: every refusal is a fallback to the interpreter.
    /// The hot JIT's set-up (docs/modules/jit-setup.md, step 1): this is the
    /// set-up's first half (the image's header is all it reads); the second
    /// half runs in the host that loads the image, and a refusal there is
    /// read after it with `secondHalf`.
    public static func prepare(_ choice: AppEngineChoice, imagePath: String? = nil, files: [(path: String, text: String)] = [],
                               options: inout Headless.Options) -> AppEngineResult {
        prepareHalves(choice, imagePath: imagePath, files: files, options: &options).0
    }

    /// The line of a choice that fell back with `word` and `why`.
    static func fallback(_ choice: AppEngineChoice, _ word: String, _ why: String) -> AppEngineResult {
        let who = choice.byDefault ? "the default engine is the hot JIT" : "\(choice.argument)=\(choice.mode ?? "-") was asked for"
        return AppEngineResult(fallback: word, line: "engine: \(who), and \(why); the image runs interpreted (\(choice.argument)=off names the interpreter)")
    }

    /// `prepare`, and the set-up whose second half the options now carry.
    public static func prepareHalves(_ choice: AppEngineChoice, imagePath: String? = nil, files: [(path: String, text: String)] = [],
                              options: inout Headless.Options) -> (AppEngineResult, AppJitSetup?) {
        guard let mode = choice.mode else { return (AppEngineResult(), nil) }
        func no(_ word: String, _ why: String) -> (AppEngineResult, AppJitSetup?) { (fallback(choice, word, why), nil) }
        guard modes.contains(mode) else { return no("mode", "jit= takes hot, all, product or off, not \(mode)") }
        guard let jit = choice.jit else { return no("no-compiler", "this host carries no compiler") }
        guard options.native == nil else { return no("native", "a native module is bound (native=1): the two do not share a run") }
        // The image's header (its release flag): the first half reads no
        // more of the file; the host's own load is the only one.
        var bytes: [UInt8]? = nil
        if let imagePath {
            guard let h = FileHandle(forReadingAtPath: imagePath) else { return no("image", "the image \(imagePath) cannot be read") }
            bytes = [UInt8](h.readData(ofLength: 64))
            try? h.close()
        }
        LaunchTrace.step("engine-image-read")
        let made = jit.make(mode, bytes, files, choice.environment)
        LaunchTrace.step("engine-set-up")
        switch made {
        case .ready(let setup):
            setup.give(&options)
            // The launch trace's two steps around the second half: the
            // host's load ended, and unit 0 made (or refused).
            options.jitAfterLoad = options.jitAfterLoad?.wrapped(before: { LaunchTrace.step("engine-image-loaded") },
                                                                 after: { LaunchTrace.step("engine-unit0", $0 ? "made" : "refused") })
            return (AppEngineResult(), setup)
        case .refused(let word, let line):
            return no(word, line)
        }
    }

    /// Part B: what a generated app's launch asks of the engine. The last
    /// `kajo-jit=` among `arguments` (`hot`, `all`, `product`, `off`); with
    /// none, the hot JIT where `hotByDefault` and the app carries a
    /// compiler, else the interpreter. An app with no compiler (a Release
    /// build, an iOS or simulator build) refuses any `kajo-jit=` but `off`
    /// with a line and runs as it would have; so does an app whose native
    /// module is bound. Answers nil for the interpreter (or the module).
    public static func appChoice(arguments: [String], compiler: AppJit?, hotByDefault: Bool, native: Bool,
                                 environment: [String: String] = ProcessInfo.processInfo.environment)
        -> (choice: AppEngineChoice?, refusal: String?) {
        let asked = arguments.last(where: { $0.hasPrefix("kajo-jit=") }).map { String($0.dropFirst(9)) }
        let runs = native ? "its native module" : "interpreted"
        if asked == "off" { return (nil, nil) }
        if let asked {
            if compiler == nil {
                return (nil, "kajo-jit=refused kajo-jit=\(asked): this app carries no compiler (only a Debug build on the Mac does); it runs \(runs)")
            }
            if native {
                return (nil, "kajo-jit=refused kajo-jit=\(asked): not beside the native module (it is bound; no compile thread)")
            }
            return (AppEngineChoice(mode: asked, byDefault: false, jit: compiler, environment: environment, argument: "kajo-jit"), nil)
        }
        guard hotByDefault, compiler != nil, !native else { return (nil, nil) }
        return (AppEngineChoice(mode: "hot", byDefault: true, jit: compiler, environment: environment, argument: "kajo-jit"), nil)
    }

    /// What came of a choice once the host ran the set-up's second half:
    /// `first` unless the second half refused.
    public static func secondHalf(_ choice: AppEngineChoice?, _ first: AppEngineResult, _ setup: AppJitSetup?) -> AppEngineResult {
        guard let choice, let setup, let (word, line) = setup.refusal() else { return first }
        return fallback(choice, word, line)
    }
}
