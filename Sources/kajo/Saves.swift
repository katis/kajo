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

/// The command line's save folder, or a stop with exit 2 and the reason.
func commandLineSaves(_ given: String?) -> ImageFolder {
    let env = ProcessInfo.processInfo.environment
    let path: String
    if let given {
        path = given.hasPrefix("/") ? given : FileManager.default.currentDirectoryPath + "/" + given
    } else {
        let home = ImageFolders.home(environment: env, system: NSHomeDirectory())
        path = ImageFolders.folder(for: .commandLine, home: home, environment: env) ?? home
    }
    guard let folder = ImageFolder(path) else { fail("kajo: --saves: \(ImageFolder.refusal(of: path) ?? path)", 2) }
    return folder
}
