import Foundation
import KajoVM

// Where an image may be saved (docs/modules/image-save-path.md): the folder
// a program's `Smalltalk snapshot: 'name'` goes to under `kajo run`, `kajo
// test` and a serving `kajo`. `--saves <dir>` names it (relative to the
// current directory); else the user's data folder by the system's
// convention (`ImageFolders.folder(for: .commandLine ...)`):
// `~/Library/Application Support/kajo-cli/Images` on the Mac,
// `$XDG_DATA_HOME/kajo/images` or `~/.local/share/kajo/images` on Linux.
// The folder is made on the first save, never here.

/// The command line's save folder. An explicit `--saves` is the person's
/// own words, read as the system reads a path (`ImageFolders.normalized`,
/// relative to the current directory); one that still cannot be a folder
/// stops with exit 2 and its reason. With no `--saves` the default never
/// stops a run (the follow-up, F1): one that cannot be a folder is no
/// folder, and a name is refused with the reason.
func commandLineSaves(_ given: String?) -> ImageSaver {
    let env = ProcessInfo.processInfo.environment
    if let given {
        let path = ImageFolders.normalized(given, relativeTo: FileManager.default.currentDirectoryPath)
        guard let path, let folder = ImageFolder(path) else {
            fail("kajo: --saves: \(path.flatMap { ImageFolder.refusal(of: $0) } ?? "a save folder is a path, not \"\(given)\"")", 2)
        }
        return folder
    }
    let home = ImageFolders.home(environment: env, system: NSHomeDirectory())
    guard let path = ImageFolders.folder(for: .commandLine, home: home, environment: env) else {
        return UnavailableSaveFolder(reason: "the default save folder could not be had: no folder for the home \(home)")
    }
    guard let folder = ImageFolder(path) else {
        return UnavailableSaveFolder(reason: "the default save folder could not be had: \(ImageFolder.refusal(of: path) ?? path)")
    }
    return folder
}
