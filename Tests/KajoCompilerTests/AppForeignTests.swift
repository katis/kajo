// Calling C, part 5, part 2 (docs/modules/ffi-apps.md): a generated app's
// Mac Debug build calls C when its build handed the engine in (the project's
// KAJO_FOREIGN), and by nothing else. At the level AppServingTests work at:
// the app's runner on a host that keeps the views' properties, its session
// opened on loopback. `just new-check` holds the same on the built apps.

import Foundation
import KajoForeign
import Testing
@testable import KajoApp
@testable import KajoAppDevelopment
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoVM

extension MainThreadSuites {
@Suite(.serialized) @MainActor struct AppForeignTests {
    private static let off = "this app was built with KAJO_FOREIGN off; to let it call C set KAJO_FOREIGN: YES in project.yml, run xcodegen generate and build Debug again"
    private static let crc = "[(LibZ crc32: 0 bytes: 'abc' length: 3) printString] on: ForeignError do: [:e | e messageText]"

    /// The answers of a serving development app, made with `engine`, to each
    /// of `sources`, asked over its protocol.
    private func answers(_ tag: String, engine: ForeignEngine?, arguments: [String] = [], environment: [String: String] = [:],
                         _ sources: [String]) async throws -> [String] {
        let dir = scratchDirectory("app-foreign-" + tag)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let store = PairingTokenStore(directory: dir)
        let development = Development(store: store, loopbackOnly: true, advertise: false, presenter: RecordingPresenter())
        let platform = PropertyPlatform()
        let app = KajoAppRunner(configuration: KajoAppConfiguration(name: "Sample", appClass: "SampleApp"), platform: platform,
                                development: development, foreign: engine)
        app.arguments += arguments
        app.environment.merge(environment) { $1 }
        #expect(app.start(imagePath: sampleDevelopmentImage))
        defer { closeApp(app) }
        app.startDevelopment()
        let port = try #require(development.server?.port)
        let token = store.load()
        let got: [String] = try await offMain {
            let c = try ProtocolClient(address: .tcp(host: "127.0.0.1", port: port))
            defer { c.close() }
            try c.open(token: token, client: "developer", package: "Sample", margin: #function)
            return try sources.map { try c.request("evaluate", [("source", .string($0))])["value"]?.string ?? "no value" }
        }
        print("app foreign \(tag): \(got)")
        return got
    }

    @Test func anAppHandedTheEngineCallsCWhileItServes() async throws {
        let got = try await answers("on", engine: KajoForeign.engine, ["Foreign whyNot", Self.crc])
        #expect(got == ["nil", "'891568578'"])
    }

    /// The build alone decides: with no engine handed in, neither the
    /// launch's arguments, nor its environment, nor a session's client
    /// turns calling C on, and the refusal names the setting that does.
    @Test func onlyTheBuildTurnsCallingCOn() async throws {
        let got = try await answers("off", engine: nil, arguments: ["--foreign", "on", "kajo-foreign=on", "KAJO_FOREIGN=YES"],
                                    environment: ["KAJO_FOREIGN": "YES"], ["Foreign whyNot", Self.crc, "Foreign isAvailable"])
        #expect(got == ["'\(Self.off)'", "'\(Self.off)'", "false"])
    }

    /// A release image refuses first, whatever the host handed.
    @Test func aReleaseImageCallsNoCWithTheEngineToo() throws {
        for engine in [nil, KajoForeign.engine] {
            let platform = PropertyPlatform()
            let app = KajoAppRunner(configuration: KajoAppConfiguration(name: "Sample", appClass: "SampleApp"), platform: platform,
                                    development: nil, foreign: engine)
            #expect(app.start(imagePath: sampleReleaseImage))
            defer { closeApp(app) }
            let vm = try #require(app.runtime?.vm)
            let p = try #require(vm.spawn("whyNot", receiver: "Foreign"))
            defer { vm.release(p) }
            let end = ShellVM.now() + 120_000_000_000
            while vm.state(of: p) != .terminated && ShellVM.now() < end { usleep(1000) }
            #expect(vm.result(of: p) == .string("a release image calls no C"))
        }
    }

    @Test func eachRefusalSaysWhatToDo() {
        #expect(AppForeign.refusal(iOS: false) == Self.off)
        #expect(AppForeign.refusal(iOS: true) == "an iOS app calls no C yet; the Debug build of the project's Mac app can (KAJO_FOREIGN in project.yml)")
        // A release build without the engine hands its VM nothing, as before.
        #expect(AppForeign.config(engine: nil, development: false) == nil)
    }
}
}  // extension MainThreadSuites
