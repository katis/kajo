import Foundation
import KajoApp
import KajoAppDevelopment
import KajoDev
import KajoVM

/// A shell's runtime (module 11a: KajoApp's, with what the shells add): the
/// client transport of primitive 164 attached (its token prompt in the
/// pairing presenter's secure field), the image's kind noted for the
/// telemetry.
///
/// The Mac apps under the hot JIT (docs/modules/mac-apps-jit.md): the
/// engine is the launch's `jit=` (`shellEngineChoice`), with `hotByDefault`
/// for the modes whose default is the hot JIT (the Kajo app and
/// `mode=dev`); a fallback's line goes to the console once, and every
/// result line says the engine (`Telemetry.suffix`).
@MainActor func makeShellRuntime(imagePath: String, options: Headless.Options, platform: ShellPlatform,
                                 events: @escaping @Sendable ([UInt8]) -> Void, pairing: PairingPresenter?,
                                 launch: LaunchOptions = LaunchOptions(), hotByDefault: Bool = false,
                                 saveHost: SaveHost = .measuring) throws -> ShellRuntime {
    let host = ClientHost()
    var options = options
    let (saves, savesLine) = shellSaveFolder(launch, host: saveHost)
    if let savesLine { Output.shared.emit(savesLine) }
    options.saves = saves
    if options.native == nil { options.native = shellNativeModule(for: imagePath) }
    let (choice, refusal) = shellEngineChoice(launch, hotByDefault: hotByDefault, native: options.native != nil)
    if let refusal { Output.shared.emit(refusal) }
    LaunchTrace.step("engine-chosen", "jit=\(choice?.mode ?? "off")")
    let rt = try ShellRuntime(imagePath: imagePath, options: options, platform: platform, events: events, client: host.callback,
                              engine: choice)
    LaunchTrace.step("runtime-made", LaunchReport.engineFields(rt))
    if let line = rt.engineResult.line { Output.shared.emit(line) }
    rt.attachClient(host, secrets: pairing)
    Telemetry.noteImage(release: rt.vm.isReleaseImage)
    let vm = rt.vm
    Telemetry.noteEngine(rt.engine, fallback: rt.engineResult.fallback) { [weak vm] in vm?.engineReport() ?? "" }
    return rt
}

/// Where an image may be saved (docs/modules/image-save-path.md): the
/// shell's save folder. `saves=<dir>` names it (read as the system reads a
/// path, relative to the current directory: `ImageFolders.normalized`); else the host's
/// default (`ImageFolders.folder`): none for the measuring modes, the
/// container's `Library/Application Support/Images` for the iOS shell's
/// own modes, `<support>/Images` for the Kajo app (its product mode passes
/// it as `saves=`). A refused `saves=` is a line and no folder.
func shellSaveFolder(_ launch: LaunchOptions, host: SaveHost,
                     environment: [String: String] = ProcessInfo.processInfo.environment) -> (ImageFolder?, line: String?) {
    if let given = launch["saves"] {
        // The follow-up, F1: read as the system reads a path.
        let path = ImageFolders.normalized(given, relativeTo: FileManager.default.currentDirectoryPath)
        guard let path, let f = ImageFolder(path) else {
            return (nil, "saves=refused \(path.flatMap { ImageFolder.refusal(of: $0) } ?? "not a path: \(given)")")
        }
        return (f, nil)
    }
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.path
    guard let path = ImageFolders.folder(for: host, home: NSHomeDirectory(), environment: environment, applicationSupport: support,
                                         bundleIdentifier: Bundle.main.bundleIdentifier) else { return (nil, nil) }
    return (ImageFolder(path), nil)
}

/// What `jit=` asks for (`hot`, `all`, `product`, `off`; with none, the
/// hot JIT where `hotByDefault`, else the interpreter). Answers nil for the
/// interpreter. A host with no compiler (the iOS shell) refuses any `jit=`
/// but `off` with a line and runs interpreted; so does any host beside
/// `native=1`.
func shellEngineChoice(_ launch: LaunchOptions, hotByDefault: Bool, native: Bool,
                       environment: [String: String] = ProcessInfo.processInfo.environment) -> (AppEngineChoice?, refusal: String?) {
    let asked = launch["jit"]
    if asked == "off" { return (nil, nil) }
    if let asked {
        if launch.compiler == nil {
            return (nil, "jit=refused jit=\(asked): this host carries no compiler; the mode runs interpreted")
        }
        if native {
            return (nil, "jit=refused jit=\(asked): not beside native=1 (the native module is bound; no compile thread)")
        }
        return (AppEngineChoice(mode: asked, byDefault: false, jit: launch.compiler, environment: environment), nil)
    }
    guard hotByDefault, !native else { return (nil, nil) }
    return (AppEngineChoice(mode: "hot", byDefault: true, jit: launch.compiler, environment: environment), nil)
}

/// AOT 1, part 5: with the launch argument `native=1`, an image's compiled
/// module (`<image>.native.dylib` beside it, which apps/Shared/build-images.sh
/// builds when the shell is built with KAJO_SHELL_AOT=1) is handed to the
/// VM through the host surface (`Headless.Options.native`). Without the
/// argument, or without the file, the image runs interpreted; a module
/// that does not load is printed and the image runs interpreted. Since the
/// Release module's part 4 that module is the lowering's; any other value
/// of the argument (part 5 removed the second module's) is refused with a line and
/// the image runs interpreted.
func shellNativeModule(for imagePath: String) -> NativeModule? {
    let path: String
    switch LaunchOptions()["native"] {
    case "1": path = imagePath + ".native.dylib"
    case nil, "0": return nil
    case let v?:
        print("native=refused native=\(v): native=1 binds \((imagePath as NSString).lastPathComponent).native.dylib")
        return nil
    }
    guard FileManager.default.fileExists(atPath: path) else {
        print("native=refused no \((path as NSString).lastPathComponent)")
        return nil
    }
    switch NativeModule.load(dylib: path) {
    case .success(let m):
        print("native=loaded \((path as NSString).lastPathComponent)")
        return m
    case .failure(let e):
        print("native=refused \(e)")
        return nil
    }
}
