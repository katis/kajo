// Where an image may be saved (docs/modules/image-save-path.md). The image
// gives at most a file name (`ImageSaveName`, the one rule); the host owns
// the folder and the write. An `ImageFolder` is a host's folder: made on the
// first save, never at launch; held by a descriptor opened without following
// a link while a save writes; the bytes written to a temporary file created
// exclusively without following a link, synced, and renamed over the name in
// one step. No byte of a name from the image is joined to anything but this
// folder, and the name is checked again here before it is used.
//
// `ImageFolders.folder` is the one function that decides each host's
// default folder, by the system's convention; it takes the home directory
// and the environment as arguments (the tests' seam).

/// What a save of a name answered: written, or refused with its reason.
public enum ImageSaveAnswer: Sendable, Equatable {
    case written
    case refused(String)
}

/// A host's side of a named save (primitive 142 calls it with a checked
/// name, in a blocking region).
public protocol ImageSaver: AnyObject, Sendable {
    /// The folder, as the image may read it (`Smalltalk saveDirectory`);
    /// nil for a saver that holds no folder (a default that could not be
    /// had, which refuses every name with its reason).
    var folder: String? { get }
    func save(name: String, bytes: [UInt8]) -> ImageSaveAnswer
}

/// The confined write's broken variants (tests only): the names joined to
/// the folder's path instead of opened through its descriptor, and the
/// image written in place under its name instead of renamed over it.
enum ImageFolderBroken: Sendable { case none, pathNotDescriptor, inPlace }

/// A host's folder for the images a program names.
public final class ImageFolder: ImageSaver, Sendable {
    /// The folder's absolute path.
    public let path: String
    public var folder: String? { path }
    /// Test seam: called with the temporary name after its bytes were
    /// written and synced, before the rename (a link planted there, the
    /// folder moved away).
    let beforeRename: (@Sendable (String) -> Void)?
    let broken: ImageFolderBroken

    /// The mode of a saved image: the user's alone (an image holds the
    /// program's state).
    public static let mode: UInt16 = 0o600

    /// Why `path` cannot be a host's folder, or nil: an absolute path of at
    /// most 1024 bytes, no NUL, no empty, `.` or `..` component (a trailing
    /// `/` is dropped).
    public static func refusal(of path: String) -> String? {
        let b = Array(path.utf8)
        if b.first != 0x2F { return "a save folder is an absolute path, not \(path)" }
        if b.count > 1024 { return "a save folder's path is at most 1024 bytes" }
        if b.contains(0) { return "a save folder's path holds a NUL" }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        let inner = parts.last == "" ? parts.dropLast() : parts
        if inner.isEmpty { return "a save folder is not the root" }
        for p in inner where p.isEmpty || p == "." || p == ".." { return "a save folder's path has an empty, . or .. component" }
        return nil
    }

    /// nil when `path` is refused (`refusal(of:)` says why).
    public convenience init?(_ path: String) { self.init(path, beforeRename: nil) }

    init?(_ path: String, beforeRename: (@Sendable (String) -> Void)?, broken: ImageFolderBroken = .none) {
        guard ImageFolder.refusal(of: path) == nil else { return nil }
        var p = path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        self.path = p
        self.beforeRename = beforeRename
        self.broken = broken
    }

    public func save(name: String, bytes: [UInt8]) -> ImageSaveAnswer {
        if let why = ImageSaveName.refusal(name) { return .refused(why) }
        if PlatformFiles.isLink(path) == true { return .refused("the host's save folder \(path) is a link") }
        if !makeFolder() { return .refused("the host's save folder \(path) could not be made") }
        let dir = PlatformFiles.openDirectory(path)
        guard dir >= 0 else { return .refused("the host's save folder \(path) is not a directory, or is a link") }
        defer { PlatformFiles.close(dir) }
        // The temporary name starts with `.`, which no saved name can.
        for _ in 0..<8 {
            let hex = String(PlatformFiles.randomWord(), radix: 16)
            let tmp = broken == .inPlace ? name : ".kajo-save-" + String(repeating: "0", count: 16 - hex.count) + hex
            let fd: Int32
            let made = broken == .pathNotDescriptor ? PlatformFiles.createExclusive(path + "/" + tmp)
                : PlatformFiles.createExclusive(tmp, in: dir, mode: ImageFolder.mode)
            switch made {
            case .opened(let d): fd = d
            case .exists: continue
            case .failed: return .refused("the host's save folder \(path) took no file")
            }
            var off = 0, ok = true
            while off < bytes.count {
                let (k, interrupted) = bytes.withUnsafeBytes { unsafe PlatformFiles.write(fd, $0.baseAddress! + off, bytes.count - off) }
                if interrupted { continue }
                if k <= 0 { ok = false; break }
                off += k
            }
            if ok { ok = PlatformFiles.sync(fd) }
            PlatformFiles.close(fd)
            if ok {
                beforeRename?(tmp)
                switch broken {
                case .none: ok = PlatformFiles.rename(tmp, name, in: dir)
                case .pathNotDescriptor: ok = PlatformFiles.rename(path + "/" + tmp, path + "/" + name)
                case .inPlace: break
                }
            }
            if !ok {
                if broken == .none { PlatformFiles.remove(tmp, in: dir) }
                return .refused("the image could not be written into the host's save folder \(path)")
            }
            return .written
        }
        return .refused("the host's save folder \(path) gave no temporary name")
    }

    /// The folder and each missing component, made whatever their parents
    /// are (the follow-up, F2: the path is the host's own, so a parent may
    /// be a link, as `/tmp` and `/var` are on the Mac); only the folder
    /// itself may not be a link, which `save` refuses before and the
    /// descriptor opened with `O_NOFOLLOW` after. True when the folder is a
    /// directory now. `--sources`' `makeDirectory(_:in:)` does not change.
    private func makeFolder() -> Bool {
        let d = PlatformFiles.openDirectory(path)
        if d >= 0 { PlatformFiles.close(d); return true }
        var here = ""
        for part in path.split(separator: "/") {
            here += "/" + part
            // Nothing there (lstat): make it, following its parents' links.
            // Something there (a directory, a link to one): go on.
            if PlatformFiles.isLink(here) == nil && !PlatformFiles.makeDirectory(at: here) {
                // Another saver may have made it meanwhile.
                if PlatformFiles.isLink(here) == nil { return false }
            }
        }
        let e = PlatformFiles.openDirectory(path)
        guard e >= 0 else { return false }
        PlatformFiles.close(e)
        return true
    }
}

/// A host's default folder that could not be had (the follow-up, F1): no
/// folder, and every name refused with the reason. The run goes on.
public final class UnavailableSaveFolder: ImageSaver, Sendable {
    public let reason: String
    public init(reason: String) { self.reason = reason }
    public var folder: String? { nil }
    public func save(name: String, bytes: [UInt8]) -> ImageSaveAnswer { .refused(reason) }
}

/// The hosts of docs/modules/image-save-path.md's table.
public enum SaveHost: String, Sendable, CaseIterable {
    /// `kajo run`, `kajo test` and a serving `kajo`, with no `--saves`.
    case commandLine
    /// The Kajo app's product mode.
    case kajoApp
    /// A generated app on the Mac.
    case macApp
    /// A generated app on iOS, and the iOS shell.
    case iosApp
    /// The shells' measuring modes: none unless `saves=` names one.
    case measuring
}

/// The system whose convention a folder follows.
public enum SaveSystem: String, Sendable, CaseIterable {
    case mac, linux, ios

    public static var current: SaveSystem {
        #if os(iOS)
        return .ios
        #elseif os(Linux)
        return .linux
        #else
        return .mac
        #endif
    }
}

public enum ImageFolders {
    /// The Kajo app's support folder: `KAJO_SUPPORT_DIR`, else
    /// `<home>/Library/Application Support/Kajo` (its copied checkout, its
    /// project memory and, since this module, its `Images`).
    public static func kajoAppSupport(home: String, environment: [String: String]) -> String {
        environment["KAJO_SUPPORT_DIR"] ?? home + "/Library/Application Support/Kajo"
    }

    /// Each host's default folder, by the system's convention, or nil where
    /// the host gives none. `applicationSupport` is the system's own answer
    /// for an app (`FileManager.urls(for: .applicationSupportDirectory, in:
    /// .userDomainMask)`, the container's on iOS); `bundleIdentifier` a
    /// generated Mac app's. A relative `XDG_DATA_HOME` is ignored, as the
    /// XDG text says.
    public static func folder(for host: SaveHost, system: SaveSystem = .current, home: String,
                              environment: [String: String], applicationSupport: String? = nil,
                              bundleIdentifier: String? = nil) -> String? {
        // The follow-up, F1: a home of `/`, one ending in `/` and the like
        // are folded by the one normalizing function.
        defaultFolder(for: host, system: system, home: home, environment: environment, applicationSupport: applicationSupport,
                      bundleIdentifier: bundleIdentifier).flatMap { normalized($0, relativeTo: "/") }
    }

    private static func defaultFolder(for host: SaveHost, system: SaveSystem, home: String,
                                      environment: [String: String], applicationSupport: String?,
                                      bundleIdentifier: String?) -> String? {
        let support = applicationSupport ?? home + "/Library/Application Support"
        switch host {
        case .measuring:
            return nil
        case .kajoApp:
            return kajoAppSupport(home: home, environment: environment) + "/Images"
        case .macApp:
            guard let id = bundleIdentifier, ImageSaveName.refusal(id) == nil else { return nil }
            return support + "/" + id + "/Images"
        case .iosApp:
            return support + "/Images"
        case .commandLine:
            switch system {
            case .linux:
                if let x = environment["XDG_DATA_HOME"], x.hasPrefix("/") { return x + "/kajo/images" }
                return home + "/.local/share/kajo/images"
            case .mac, .ios:
                return home + "/Library/Application Support/kajo-cli/Images"
            }
        }
    }

    /// The follow-up, F1: a folder's path read as the system reads a path.
    /// A relative path is taken from `directory` (the current one); every
    /// empty component (repeated or trailing `/`) and every `.` is folded,
    /// and `..` removes the component before it, lexically, never through
    /// the file system: the folder and its parents may not exist yet, and
    /// what the person wrote is what the host shows back. Above the root
    /// `..` stays at the root, as the system does. nil for an empty path,
    /// or a relative one with no absolute `directory`. The one normalizing
    /// function: the command line's `--saves` and default, the shells'
    /// `saves=` and every default folder go through it.
    public static func normalized(_ path: String, relativeTo directory: String) -> String? {
        if path.isEmpty { return nil }
        let whole: String
        if path.hasPrefix("/") {
            whole = path
        } else {
            guard directory.hasPrefix("/") else { return nil }
            whole = directory + "/" + path
        }
        var parts: [Substring] = []
        for p in whole.split(separator: "/", omittingEmptySubsequences: true) {
            if p == "." { continue }
            if p == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(p)
        }
        return "/" + parts.joined(separator: "/")
    }

    /// The home directory a command-line host reads: `HOME` when it is
    /// absolute, else the system's answer given.
    public static func home(environment: [String: String], system fallback: String) -> String {
        if let h = environment["HOME"], h.hasPrefix("/") { return h }
        return fallback
    }
}

extension VM {
    /// The host's saver and how many `snapshot: nil` images to keep (nil:
    /// as it was, 8).
    func setImageHost(saver: ImageSaver?, keep: Int?) { unsafe state.pointee.savedImages.setHost(saver: saver, keep: keep) }
    var imageSaver: ImageSaver? { unsafe state.pointee.savedImages.saver }
    /// The host's own save takes the next `snapshot: nil` image.
    func claimSavedImage() -> Int64 { unsafe state.pointee.savedImages.claim() }
    func takeClaimedImage(_ token: Int64) -> [UInt8]? { unsafe state.pointee.savedImages.take(token: token) }
}
