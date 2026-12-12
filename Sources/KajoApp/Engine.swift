import Foundation
import KajoVM

// The Mac apps under the hot JIT, part A (docs/modules/mac-apps-jit.md,
// step 1): the engine an app's or a shell's VM runs on. KajoApp does not
// depend on the compiler (KajoAOT): the JIT's set-up reaches it as a value
// the host hands in (`AppJit`), as the development half does. The Mac shell
// passes `KajoAppJit.compiler` (the library product `KajoAppJit`, which it
// alone links); the iOS shell and a generated app pass nothing, and nothing
// of the compiler is in their binaries.
//
// `AppEngine.prepare` is the one place an app's or a shell's options get a
// JIT (every maker of options goes through it: `ShellRuntime.init` and the
// shells' golden mode, which runs no ShellVM); `ShellRuntime.init` is the one
// place `ShellVM.engine` is set. A default never stops an app that would
// have launched: whatever keeps the JIT from being set up, the VM runs
// interpreted, `fallback` names why in one word and `line` in a sentence.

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
/// configuration and unit 0.
public final class AppJitSetup: @unchecked Sendable {
    let give: (inout Headless.Options) -> Void
    public init(_ give: @escaping (inout Headless.Options) -> Void) { self.give = give }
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
    public init(mode: String?, byDefault: Bool, jit: AppJit?,
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.mode = mode
        self.byDefault = byDefault
        self.jit = jit
        self.environment = environment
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
    public static func prepare(_ choice: AppEngineChoice, imagePath: String? = nil, files: [(path: String, text: String)] = [],
                               options: inout Headless.Options) -> AppEngineResult {
        guard let mode = choice.mode else { return AppEngineResult() }
        let who = choice.byDefault ? "the default engine is the hot JIT" : "jit=\(mode) was asked for"
        func no(_ word: String, _ why: String) -> AppEngineResult {
            AppEngineResult(fallback: word, line: "engine: \(who), and \(why); the image runs interpreted (jit=off names the interpreter)")
        }
        guard modes.contains(mode) else { return no("mode", "jit= takes hot, all, product or off, not \(mode)") }
        guard let jit = choice.jit else { return no("no-compiler", "this host carries no compiler") }
        guard options.native == nil else { return no("native", "a native module is bound (native=1): the two do not share a run") }
        var bytes: [UInt8]? = nil
        if let imagePath {
            guard let data = FileManager.default.contents(atPath: imagePath) else { return no("image", "the image \(imagePath) cannot be read") }
            bytes = [UInt8](data)
        }
        // The launch trace splits the set-up (step 2: it holds the first
        // frame when it comes before the window).
        LaunchTrace.step("engine-image-read")
        let made = jit.make(mode, bytes, files, choice.environment)
        LaunchTrace.step("engine-set-up")
        switch made {
        case .ready(let setup):
            setup.give(&options)
            return AppEngineResult()
        case .refused(let word, let line):
            return no(word, line)
        }
    }
}
