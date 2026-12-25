// Calling C, part 5, part 2 (docs/modules/ffi-apps.md): a generated app's
// Debug build calls C when its build handed the engine in (the project's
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
    private static let offRelease = "this app was built with KAJO_FOREIGN off; to let it call C set KAJO_FOREIGN: YES in project.yml, run xcodegen generate and build Release again"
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

    /// A release app calls C only through the table linked into it, and says
    /// what is missing: the setting, or the table (this test's process has
    /// none; `just new-check` launches an app that has one).
    @Test func aReleaseAppWithoutTheEngineOrItsTableSaysWhichIsMissing() throws {
        for (engine, want) in [(nil, Self.offRelease), (KajoForeign.engine, AppForeign.noTable)] as [(ForeignEngine?, String)] {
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
            print("app foreign release engine=\(engine != nil): \(String(describing: vm.result(of: p)))")
            #expect(vm.result(of: p) == .string(want))
        }
    }

    @Test func eachRefusalSaysWhatToDo() {
        #expect(AppForeign.refusal(development: true) == Self.off)
        #expect(AppForeign.refusal(development: false) == Self.offRelease)
        // No system has words of its own: an iPhone's app has the setting too.
        #expect(AppForeign.config(engine: nil, development: true).refusal == Self.off)
        #expect(AppForeign.config(engine: nil, development: false).refusal == Self.offRelease)
    }

    /// The table is a release app's alone: a development app with the engine
    /// is not asked for one and hands none, and no app without the engine
    /// hands an engine.
    @Test func onlyAReleaseAppWithTheEngineHandsItsTable() {
        let table = ["libz.dylib": ["crc32": UInt(1)]]
        let release = AppForeign.config(engine: KajoForeign.engine, development: false, table: { table })
        #expect(release.libraries == table && release.engine != nil && release.refusal == nil)
        let debug = AppForeign.config(engine: KajoForeign.engine, development: true, table: { Issue.record("asked for a table"); return table })
        #expect(debug.libraries.isEmpty && debug.engine != nil && debug.refusal == nil)
        for development in [false, true] {
            let off = AppForeign.config(engine: nil, development: development, table: { Issue.record("asked for a table"); return table })
            #expect(off.engine == nil && off.refusal != nil && off.libraries.isEmpty)
        }
    }
}
}  // extension MainThreadSuites
