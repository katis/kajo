import Darwin
import Dispatch
import Foundation
import KajoVM
import QuartzCore
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

// Module 11a (docs/modules/app-project.md): the entry a generated app's
// Swift calls. The app's whole Swift is (since module 11b both modules come
// from the distribution checkout's prebuilt frameworks)
//
//     import KajoApp
//     #if DEBUG
//     import KajoAppDevelopment
//     #endif
//
//     @main enum Main {
//         static func main() {
//             let app = KajoAppConfiguration(name: "Sample", appClass: "SampleApp")
//             #if DEBUG
//             KajoApplication.main(app, development: Development())
//             #else
//             KajoApplication.main(app)
//             #endif
//         }
//     }
//
// The bundled image (`<Resources>/kajo/app.img`) is opened, the app class's
// `open` runs as a main Process at UI priority, and from then on the app is
// its windows and the event loop. A development build passes the
// development half (KajoAppDevelopment), which serves the protocol from
// launch; a release build passes nothing and links none of it.
//
// Part B of the Mac apps under the hot JIT (docs/modules/mac-apps-jit-part-b.md):
// a Debug build on the Mac also passes the compiler (`import KajoAppJit`,
// `compiler: KajoAppJit.compiler`, under `#if DEBUG` and `#if os(macOS)`),
// and the app reads `kajo-jit=hot|all|product|off`; with none it takes
// `KajoApplication.hotByDefault`. No argument, request or image method gives
// an app a compiler its build does not carry.
//
// Calling C, part 5, part 2 (docs/modules/ffi-apps.md): the Mac Debug build
// of a project whose KAJO_FOREIGN is YES also passes what makes a C call
// (`foreign: KajoForeign.engine`, under `#if KAJO_FOREIGN`), the same way.

/// What a generated app tells the library: its name, the Smalltalk class
/// whose class-side `open` starts it, the image it bundles, and the VM's
/// size.
public struct KajoAppConfiguration: Sendable {
    /// The app's name (its Bonjour name in a development build, its menu).
    public var name: String
    /// The class whose `open` (class side) builds the first window.
    public var appClass: String
    /// The image in the bundle's `kajo/` resources directory.
    public var imageName: String
    public var workers: Int
    public var heapMiB: Int

    public init(name: String, appClass: String, imageName: String = "app.img", workers: Int = 2, heapMiB: Int = 256) {
        self.name = name
        self.appClass = appClass
        self.imageName = imageName
        self.workers = workers
        self.heapMiB = heapMiB
    }

    /// The bundled image's path.
    public var imagePath: String { (Bundle.main.resourcePath ?? ".") + "/kajo/" + imageName }
}

/// What a development build adds to a running app (KajoAppDevelopment's
/// `Development`): called once the app's `open` has run and its window is
/// on the screen (`KajoAppRunner.startDevelopment`).
@MainActor public protocol AppDevelopment: AnyObject {
    func started(_ app: KajoAppRunner)
}

/// Calling C from apps (docs/modules/ffi-apps.md): what a generated app
/// hands its VM for calling C. The engine is the developer's word, given at
/// the build (the project's KAJO_FOREIGN): with it a Debug build finds any
/// function by name, also while it serves its development session, and a
/// Release build calls the functions of the table its build linked in;
/// without it `Foreign whyNot` and every binding say how to give it.
/// Nothing else is read: no argument, no environment, no request.
enum AppForeign {
    /// `table` is read for a release build with the engine alone.
    static func config(engine: ForeignEngine?, development: Bool,
                       table: () -> [String: [String: UInt]]? = ForeignLinkTable.linkedInMainImage) -> ForeignConfig {
        guard let engine else {
            #if os(iOS)
            return ForeignConfig(engine: nil, refusal: iOSRefusal)
            #else
            return ForeignConfig(engine: nil, refusal: refusal(development: development))
            #endif
        }
        if development { return ForeignConfig(engine: engine) }
        guard let table = table() else { return ForeignConfig(engine: nil, refusal: noTable) }
        return ForeignConfig(engine: engine, libraries: table)
    }

    /// Why a Mac app without the engine calls no C.
    static func refusal(development: Bool) -> String {
        "this app was built with KAJO_FOREIGN off; to let it call C set KAJO_FOREIGN: YES in project.yml, run xcodegen generate and build \(development ? "Debug" : "Release") again"
    }

    static let iOSRefusal = "an iOS app calls no C yet; the project's Mac app can (KAJO_FOREIGN in project.yml)"

    /// A release build with the engine whose link lacks the table: a
    /// project whose build phase (scripts/build-foreign.sh) did not run.
    static let noTable = "this app was built with KAJO_FOREIGN on and holds no table of C functions (its project's scripts/build-foreign.sh makes it); build Release again"
}

/// One app: the runtime over the bundled image on a platform host, the
/// app class opened, and, after its first frame, the development half told.
@MainActor public final class KajoAppRunner {
    public let configuration: KajoAppConfiguration
    public let platform: ShellPlatform
    public let development: AppDevelopment?
    /// Part B: the compiler the app's build carries (a Debug build on the
    /// Mac), or nil.
    public let compiler: AppJit?
    /// Calling C from apps: what makes a C call, handed in by the Mac builds
    /// of a project whose KAJO_FOREIGN is YES, or nil.
    public let foreign: ForeignEngine?
    /// The launch's arguments and environment the engine's choice reads
    /// (`kajo-jit=`; the set-up's settings and seams). A test hands its own.
    public var arguments: [String] = CommandLine.arguments
    public var environment: [String: String] = ProcessInfo.processInfo.environment
    /// The line a `kajo-jit=` the app cannot have was refused with, or nil.
    public private(set) var engineRefusal: String?
    public private(set) var runtime: ShellRuntime?
    /// The shake on iOS, the development build's way to its pairing screen.
    public var onShake: (() -> Void)?

    public init(configuration: KajoAppConfiguration, platform: ShellPlatform, development: AppDevelopment?,
                compiler: AppJit? = nil, foreign: ForeignEngine? = nil) {
        self.configuration = configuration
        self.platform = platform
        self.development = development
        self.compiler = compiler
        self.foreign = foreign
    }

    /// Open the image (the bundled one, or `imagePath`) and run the app
    /// class's `open`. False when the app did not open (the reason is the
    /// status line). The development half is told by `startDevelopment`,
    /// which a launch calls after the app's first frame: nothing serving
    /// waits for comes before the window.
    @discardableResult
    public func start(imagePath: String? = nil) -> Bool {
        var o = Headless.Options()
        o.workers = configuration.workers
        o.heapMiB = configuration.heapMiB
        // An app runs for days: the collectors' logs keep the last records
        // only (their sums cover the whole run).
        o.logCapacity = Headless.Options.appLogCapacity
        // The development answers: a development build is a host a debugger
        // can come to (it serves from launch), so from before the image
        // resumes an unhandled error stops its Process, the app's own
        // start-up included; a release build reports and ends it.
        o.stopsForDebugger = development != nil
        // AOT 2 (docs/modules/aot-product.md): a Release build with the
        // native module on links it into the executable; it is bound when
        // the VM starts. None (Debug, the module off): interpreted.
        o.native = NativeModule.linkedInMainImage()
        // Where an image may be saved (docs/modules/image-save-path.md): a
        // name a program gives `Smalltalk snapshot:` goes into the app's
        // own folder, made on the first save.
        o.saves = KajoApplication.saveFolder()
        o.foreign = AppForeign.config(engine: foreign, development: development != nil)
        // Part B: the engine. A choice the app cannot have is refused with a
        // line and the app runs as it would have; a choice whose set-up
        // fails falls back to the interpreter with one line (part A's rule).
        let (choice, refusal) = AppEngine.appChoice(arguments: arguments, compiler: compiler, hotByDefault: KajoApplication.hotByDefault,
                                                    native: o.native != nil, environment: environment)
        engineRefusal = refusal
        if let refusal { appLog(refusal) }
        LaunchTrace.step("engine-chosen", "jit=\(choice?.mode ?? "off")")
        let rt: ShellRuntime
        do {
            rt = try ShellRuntime(imagePath: imagePath ?? configuration.imagePath, options: o, platform: platform,
                                  events: appTranscriptSink(), engine: choice)
        } catch {
            platform.showStatus("\(configuration.name): \(error)")
            return false
        }
        runtime = rt
        LaunchTrace.step("runtime-made", LaunchReport.engineFields(rt))
        if let line = rt.engineResult.line { appLog(line) }
        appLog("mode=app run=engine build=\(development == nil ? "release" : "debug") \(LaunchReport.engineFields(rt))")
        if o.native != nil { appLog(nativeBindLine(rt.vm)) }
        LaunchTrace.step("image-opened")
        rt.start()
        guard let p = rt.vm.spawn("open", receiver: configuration.appClass, main: true, priority: 2) else {
            platform.showStatus("\(configuration.name): the image has no class \(configuration.appClass)")
            return false
        }
        let end = ShellVM.now() + 10_000_000_000
        while rt.vm.state(of: p) != .terminated && ShellVM.now() < end {
            rt.turn(.wake)
            // An error in `open` stopped it for the debugger: serving starts
            // anyway (it does not depend on that Process), and a client
            // that connects finds the stop.
            if o.stopsForDebugger && rt.vm.state(of: p) == .waiting && rt.vm.isStoppedForDebugger(p) {
                appLog("\(configuration.name): \(configuration.appClass) open stopped for the debugger (process \(p.id))")
                break
            }
        }
        rt.vm.release(p)
        LaunchTrace.step("app-opened")
        return true
    }

    private var developmentStarted = false

    /// Tell the development half, once, after `start` opened the app (a
    /// release build has none: nothing happens).
    public func startDevelopment() {
        guard let d = development, runtime != nil, !developmentStarted else { return }
        developmentStarted = true
        d.started(self)
        LaunchTrace.step("development-started")
    }
}

/// `body` once, at the `frames`-th display frame from now or after `bound`
/// seconds, whichever comes first: a launch's step that must not delay the
/// first frame and must not wait for frames that may never come (no
/// display, an occluded window).
@MainActor final class AfterFrames {
    private var body: (@MainActor (String) -> Void)?
    private var link: LinkTarget?
    private var seen = 0

    @discardableResult
    init(frames: Int, bound: Double, display: Bool = true, _ body: @escaping @MainActor (String) -> Void) {
        self.body = body
        if display {
            link = LinkTarget { [weak self] _ in
                guard let self else { return }
                self.seen += 1
                if self.seen >= frames { self.fire("frame") }
            }.start()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + bound) { MainActor.assumeIsolated { self.fire("bound") } }
    }

    /// Whether `body` has run.
    var fired: Bool { body == nil }

    private func fire(_ why: String) {
        link?.stop()
        link = nil
        guard let b = body else { return }
        body = nil
        b(why)
    }
}

extension ShellVM {
    /// The development answers: whether `p` stands stopped for the
    /// debugger (asked of the kernel in a Process of its own, waited for at
    /// most two seconds). For a host waiting for a Process it spawned.
    public func isStoppedForDebugger(_ p: ShellProcess) -> Bool {
        guard let q = spawn("isStoppedProcessId:", receiver: "Debugger", arguments: [.int(p.id)]) else { return false }
        defer { release(q) }
        let end = ShellVM.now() + 2_000_000_000
        while state(of: q) != .terminated && ShellVM.now() < end { usleep(200) }
        return result(of: q) == .bool(true)
    }
}

/// The app's Transcript to its standard output (the console of a launch
/// from Xcode or `devicectl --console`). Built outside the main actor: VM
/// threads call it.
nonisolated func appTranscriptSink() -> @Sendable ([UInt8]) -> Void {
    { bytes in
        guard let t = transcriptText(ofLine: bytes) else { return }
        FileHandle.standardOutput.write(Data(("transcript: " + t + "\n").utf8))
    }
}

/// `kajo-launch-report` among the launch arguments: one line on standard
/// output with the time from the process's start to the first frame after
/// the app's `open` (module 11a's cold-launch measurement; a line, not a
/// mode, so the release build has it too).
/// The Mac apps under the hot JIT (docs/modules/mac-apps-jit.md): the line
/// ends with the engine the app's VM runs on, `engine=<e>`, and
/// `fallback=<word>` when a default fell back; a row that does not say its
/// engine cannot be compared with one that does. The shells' `mode=dev`
/// and the Kajo app arm it too (`armShell`), after their tools' window.
@MainActor public enum LaunchReport {
    static var link: AnyObject?

    /// `engine=<e>` and, when it fell back, ` fallback=<word>`.
    public static func engineFields(_ rt: ShellRuntime?) -> String {
        guard let rt else { return "engine=-" }
        return "engine=\(rt.engine)" + (rt.engineResult.fallback.map { " fallback=\($0)" } ?? "")
    }

    /// A shell's launch: the same line, its `build=` naming the mode.
    public static func armShell(build: String, runtime: ShellRuntime?) { arm(build: build, runtime: runtime) }

    static func arm(build: String, runtime: ShellRuntime?) {
        guard CommandLine.arguments.contains("kajo-launch-report"), let start = processStart() else { return }
        #if os(macOS)
        AppKitHost.wakeDisplay()
        #endif
        let engine = engineFields(runtime)
        let target = LinkTarget { ts in
            let now = Date().timeIntervalSince1970
            let ms = ((now - start) * 10_000).rounded() / 10
            appLog("mode=app run=launch build=\(build) first_frame_ms=\(ms) thermal=\(ProcessInfo.processInfo.thermalState.rawValue) \(engine)")
            (link as? Invalidating)?.stop()
            link = nil
        }
        link = target.start()
    }

    /// The process's start (wall clock, seconds).
    nonisolated public static func processStart() -> Double? {
        var info = unsafe kinfo_proc()
        var size = unsafe MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        let rc = unsafe sysctl(&mib, 4, &info, &size, nil, 0)
        guard rc == 0 else { return nil }
        let t = unsafe info.kp_proc.p_un.__p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1e6
    }
}

/// `kajo-launch-report` among the launch arguments: one console line per
/// step of the launch, `launch step=<name> ms=<ms>` with the time since the
/// process's start at which the step ended (taken when it happened, not
/// when the line is written), so a wait between the start and the first
/// frame shows where it is.
public enum LaunchTrace {
    public static let enabled = CommandLine.arguments.contains("kajo-launch-report")
    static let start: Double? = LaunchReport.processStart()

    /// Milliseconds from the process's start to the wall-clock time `wall`
    /// (seconds since 1970), or nil without a start (the first-launch
    /// follow-up: the measurement's own records on the launch's clock).
    public static func processMs(atWall wall: Double) -> Double? {
        start.map { ((wall - $0) * 10_000).rounded() / 10 }
    }

    /// The step `name` has ended; `detail` is appended to the line as is.
    public static func step(_ name: String, _ detail: String = "") {
        guard enabled, let s = start else { return }
        let ms = ((Date().timeIntervalSince1970 - s) * 10_000).rounded() / 10
        appLog("launch step=\(name) ms=\(ms)" + (detail.isEmpty ? "" : " " + detail))
    }
}

@MainActor protocol Invalidating: AnyObject { func stop() }

/// A one-shot display link: `fire` at the first frame.
@MainActor final class LinkTarget: NSObject, Invalidating {
    let fire: (Double) -> Void
    var link: CADisplayLink?
    init(_ fire: @escaping (Double) -> Void) { self.fire = fire }

    func start() -> LinkTarget {
        #if os(macOS)
        guard let screen = NSScreen.main else { return self }
        let l = screen.displayLink(target: self, selector: #selector(frame(_:)))
        #else
        let l = CADisplayLink(target: self, selector: #selector(frame(_:)))
        #endif
        l.add(to: .main, forMode: .common)
        link = l
        return self
    }

    @objc func frame(_ l: CADisplayLink) { fire(l.timestamp) }
    func stop() {
        link?.invalidate()
        link = nil
    }
}

/// The entry a generated app's `main` calls; it never returns.
public enum KajoApplication {
    /// The running app, once its host exists.
    @MainActor public private(set) static var current: KajoAppRunner?
    @MainActor static var pending: (KajoAppConfiguration, AppDevelopment?, AppJit?, ForeignEngine?)?
    /// Part B: whether a generated app that carries the compiler (a Debug
    /// build on the Mac) runs the hot JIT when no `kajo-jit=` is given,
    /// decided by the rule of docs/modules/mac-apps-jit-part-b.md, step 4,
    /// which read YES: on the Mac the hot JIT, `kajo-jit=off` the
    /// interpreter. An app with no compiler (every Release build, iOS)
    /// runs as it always did either way.
    #if os(macOS)
    public static let hotByDefault = true
    #else
    public static let hotByDefault = false
    #endif
    /// A release build's frames window (`kajo-frames=`), while it runs.
    @MainActor static var frames: FrameWindow?

    /// Run the app: the platform's application object, the host, the
    /// runtime, the app class opened after the first frame. `development`
    /// is a development build's half (nil in a release build); `compiler`
    /// the compiler a Debug build on the Mac carries (nil elsewhere);
    /// `foreign` what makes a C call, in a Mac build whose project says
    /// KAJO_FOREIGN: YES (nil elsewhere).
    @MainActor public static func main(_ configuration: KajoAppConfiguration, development: AppDevelopment? = nil,
                                       compiler: AppJit? = nil, foreign: ForeignEngine? = nil) -> Never {
        if let kernel = KernelBench.requested() { exit(KernelBench.run(kernel)) }
        pending = (configuration, development, compiler, foreign)
        #if os(macOS)
        // No window restoration: after a crash AppKit would ask, in a modal
        // alert at launch, whether to reopen windows (the Smalltalk windows
        // are the image's to open).
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
        // A measurement launch needs frames from an asleep display too.
        if CommandLine.arguments.contains(where: { $0 == "kajo-launch-report" || $0.hasPrefix("kajo-frames=") }) { AppKitHost.wakeDisplay() }
        let application = NSApplication.shared
        let delegate = AppKitAppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        application.run()
        exit(0)
        #else
        let code = unsafe UIApplicationMain(CommandLine.argc, CommandLine.unsafeArgv, nil, NSStringFromClass(KajoUIAppDelegate.self))
        exit(code)
        #endif
    }

    /// Make the runner on `platform` and open the app after the first frame
    /// (iOS kills an app that blocks its main thread at launch).
    @MainActor static func launch(on platform: ShellPlatform) -> KajoAppRunner? {
        guard let (c, d, j, f) = pending else { return nil }
        let r = KajoAppRunner(configuration: c, platform: platform, development: d, compiler: j, foreign: f)
        current = r
        LaunchTrace.step("host-ready")
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard r.start() else { return }
                LaunchReport.arm(build: d == nil ? "release" : "debug", runtime: r.runtime)
                // `kajo-frames=<s>`: a release build counts its frames from
                // here (a development build counts them beside its server).
                if d == nil, let secs = FrameWindow.requested() { frames = FrameWindow(seconds: secs, build: "release") }
                // The window first: the development half (serving, its
                // name, its token, Bonjour) starts once the app's first
                // frame is on the screen, at the second frame, or after a
                // second when no frames come.
                if d != nil {
                    AfterFrames(frames: 2, bound: 1) { why in
                        LaunchTrace.step("development-due", "by=\(why)")
                        r.startDevelopment()
                    }
                }
            }
        }
        return r
    }
}

/// Module 11b: `kajo-bench=<dir>/<kernel>.kasm [kajo-bench-runs=N]` among
/// the launch arguments runs one of the fixture kernels (with `prelude.kasm`
/// and `lib.kasm` from the same directory) on one worker, N times (3 by
/// default), prints one `bench kernel=<name> run=<i> ms=<ms> checksum=<n>`
/// line each, and exits before any window: the VM an app links, measured
/// in the app's own binary (a Debug build against a Release build of one
/// project, docs/modules/distribution.md). Nothing else reads the files.
enum KernelBench {
    static func requested() -> String? {
        CommandLine.arguments.first(where: { $0.hasPrefix("kajo-bench=") }).map { String($0.dropFirst(11)) }
    }

    static func run(_ kernel: String) -> Int32 {
        let dir = (kernel as NSString).deletingLastPathComponent
        let name = ((kernel as NSString).lastPathComponent as NSString).deletingPathExtension
        let runs = CommandLine.arguments.first(where: { $0.hasPrefix("kajo-bench-runs=") }).flatMap { Int($0.dropFirst(16)) } ?? 3
        var files: [(path: String, text: String)] = []
        for p in [dir + "/prelude.kasm", dir + "/lib.kasm", kernel] {
            guard let t = try? String(contentsOfFile: p, encoding: .utf8) else {
                appLog("bench kernel=\(name) error=cannot_read path=\(p)")
                return 1
            }
            files.append((p, t))
        }
        var o = Headless.Options()
        o.workers = 1
        o.heapMiB = 1024
        o.sliceMs = 0
        for i in 1...max(1, runs) {
            let r = Headless.run(files, options: o)
            switch r.checksum {
            case .success(let v): appLog("bench kernel=\(name) run=\(i) ms=\((r.milliseconds * 10).rounded() / 10) checksum=\(v)")
            case .failure(let f):
                appLog("bench kernel=\(name) run=\(i) error=\("\(f)".replacingOccurrences(of: " ", with: "_"))")
                return 1
            }
        }
        return 0
    }
}

/// An app's status lines (errors opening the image) to its standard output,
/// unbuffered (the console of a launch from Xcode or `devicectl --console`).
public nonisolated func appLog(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

#if os(macOS)
@MainActor final class AppKitAppDelegate: NSObject, NSApplicationDelegate {
    var host: AppKitHost?

    func applicationDidFinishLaunching(_ n: Notification) {
        // Part B: the step the shells' trace has (MacShell.swift), so a
        // launch that started late before any of Kajo's code ran is seen.
        LaunchTrace.step("did-finish-launching")
        let h = AppKitHost(statusWindow: false, keepDisplayAwake: false)
        h.onStatus = { appLog($0) }
        host = h
        NSApp.mainMenu = AppKitAppDelegate.menu(KajoApplication.pending?.0.name ?? "Kajo")
        _ = KajoApplication.launch(on: h)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    /// The app's menu bar: the app menu (Hide, Quit) and Edit (the text
    /// fields' commands). A development build adds its Pairing item to the
    /// app menu.
    static func menu(_ name: String) -> NSMenu {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        let app = NSMenu(title: name)
        app.addItem(withTitle: "Hide \(name)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit \(name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        bar.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        bar.addItem(editItem)
        return bar
    }
}
#elseif os(iOS)
@objc(KajoAppDelegate) public final class KajoUIAppDelegate: UIResponder, UIApplicationDelegate {
    public func application(_ application: UIApplication,
                            didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool { true }
}

/// The scene a generated app's Info.plist names (`KajoSceneDelegate`).
@objc(KajoSceneDelegate) public final class KajoSceneDelegate: UIResponder, UIWindowSceneDelegate {
    public var window: UIWindow?

    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = KajoWindow(windowScene: ws)
        w.rootViewController = KajoRootController()
        w.makeKeyAndVisible()
        window = w
        LaunchTrace.step("window")
    }
}

/// The window: a shake anywhere reaches it at the end of the responder
/// chain.
final class KajoWindow: UIWindow {
    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake, let r = KajoApplication.current, let s = r.onShake { s() } else { super.motionEnded(motion, with: event) }
    }
}

final class KajoRootController: UIViewController {
    var host: UIKitHost?
    var runner: KajoAppRunner?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if host != nil { return }
        let h = UIKitHost(root: view, statusLine: false, spinner: false)
        h.onStatus = { appLog($0) }
        host = h
        runner = KajoApplication.launch(on: h)
    }
}
#endif

/// AOT 2: the launch's one line about the linked native module: how many of
/// the image's methods it bound, the generator's own counts, the bind's time;
/// or its refusal (the app then runs interpreted).
func nativeBindLine(_ vm: ShellVM) -> String {
    guard let r = vm.nativeBindReport else { return "native=none" }
    if let why = r.refused { return "native=refused reason=\"\(why)\" (the image runs interpreted)" }
    let g = vm.nativeGenerated
    return "native=bound methods=\(r.methods) bound=\(r.bound) unbound=\(r.unboundNoMatch + r.unboundUnreadable) generated=\(g?.generated ?? 0) declined=\(g?.declined ?? 0) groups=\(r.groupsUsed) bind_ms=\(Double(r.bindNs / 1000) / 1000)"
}

extension KajoApplication {
    /// A generated app's save folder (docs/modules/image-save-path.md): on
    /// the Mac `Application Support/<bundle identifier>/Images`, on iOS the
    /// container's `Library/Application Support/Images`, both from the
    /// system's own answer for Application Support. nil when the system
    /// gives none (a name is then refused).
    public static func saveFolder(applicationSupport: String? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path,
                                  bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> ImageFolder? {
        #if os(iOS)
        let host = SaveHost.iosApp
        #else
        let host = SaveHost.macApp
        #endif
        guard let support = applicationSupport,
              let path = ImageFolders.folder(for: host, home: NSHomeDirectory(), environment: [:], applicationSupport: support,
                                             bundleIdentifier: bundleIdentifier) else { return nil }
        return ImageFolder(path)
    }
}
