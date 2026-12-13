#if canImport(Darwin)
import Darwin
// Files (docs/modules/foundations.md): what the file primitives (145 to
// 149's reads and writes under `--sources`, ObjectModel/LiveClasses.swift)
// ask of the system: whether a name is a link, a directory made without
// following one, a real path, a file created exclusively, written, read,
// renamed over another and removed, and a random word for a temporary
// name. A descriptor is a plain `Int32` here, opened and closed inside one
// function of the caller.

enum PlatformFiles {
    /// nil when nothing is at `path`, else whether it is a symbolic link
    /// (the name itself, never what it points to).
    static func isLink(_ path: String) -> Bool? {
        var st = stat()
        guard unsafe lstat(path, &st) == 0 else { return nil }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    /// Create the directory `name` in the directory `parent`: `mkdirat` on
    /// a descriptor opened without following a link, failing when anything
    /// (a dangling link among them) is in its place.
    static func makeDirectory(_ name: String, in parent: String) -> Bool {
        let fd = unsafe open(parent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        return unsafe mkdirat(fd, name, 0o755) == 0
    }

    /// The path with every link and `..` resolved, nil when it does not
    /// resolve.
    static func realPath(_ p: String) -> String? {
        guard let r = unsafe realpath(p, nil) else { return nil }
        defer { unsafe Darwin.free(r) }
        return unsafe String(cString: r)
    }

    /// Rename `from` over `to` in one step.
    static func rename(_ from: String, _ to: String) -> Bool { unsafe Darwin.rename(from, to) == 0 }

    static func remove(_ path: String) { _ = unsafe unlink(path) }

    /// Eight random bytes.
    static func randomWord() -> UInt64 {
        var r: UInt64 = 0
        unsafe arc4random_buf(&r, 8)
        return r
    }

    enum Created {
        case opened(Int32)
        /// Something (a link included) is already there.
        case exists
        case failed
    }

    /// Create `path` for writing, only if nothing is there, without
    /// following a link (mode 0644).
    static func createExclusive(_ path: String) -> Created {
        let fd = unsafe open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        if fd >= 0 { return .opened(fd) }
        return errno == EEXIST ? .exists : .failed
    }

    /// Open `path` for reading without following a link (negative on
    /// failure).
    static func openForReading(_ path: String) -> Int32 { unsafe open(path, O_RDONLY | O_NOFOLLOW) }

    /// Write up to `n` bytes: the count written (negative on failure), and
    /// whether a failure was an interruption to retry.
    static func write(_ fd: Int32, _ p: UnsafeRawPointer, _ n: Int) -> (Int, interrupted: Bool) {
        let k = unsafe Darwin.write(fd, p, n)
        return (k, k < 0 && errno == EINTR)
    }

    /// Read up to `n` bytes: the count read, 0 at the end, negative on
    /// failure.
    static func read(_ fd: Int32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int { unsafe Darwin.read(fd, p, n) }

    static func close(_ fd: Int32) { _ = Darwin.close(fd) }

    // Where an image may be saved (docs/modules/image-save-path.md): a
    // folder held by a descriptor, and names created, renamed and removed
    // relative to it, so a link put in the folder's place after it was
    // opened does not move a write.

    /// Open the directory `path` without following a link in its last
    /// component (negative on failure).
    static func openDirectory(_ path: String) -> Int32 { unsafe open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW) }

    /// Create `name` in the directory `dir` for writing, only if nothing is
    /// there, without following a link, with `mode`.
    static func createExclusive(_ name: String, in dir: Int32, mode: UInt16) -> Created {
        let fd = unsafe openat(dir, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(mode))
        if fd >= 0 { return .opened(fd) }
        return errno == EEXIST ? .exists : .failed
    }

    /// Rename `from` over `to`, both names in `dir`, in one step.
    static func rename(_ from: String, _ to: String, in dir: Int32) -> Bool { unsafe renameat(dir, from, dir, to) == 0 }

    static func remove(_ name: String, in dir: Int32) { _ = unsafe unlinkat(dir, name, 0) }

    /// Write a file's bytes to its device before it is renamed into place.
    static func sync(_ fd: Int32) -> Bool { fsync(fd) == 0 }

    /// Make the directory `path` (mode 0755), following links in its
    /// parents: an image folder's path is the host's own (the follow-up of
    /// docs/modules/image-save-path.md, F2). Fails when anything, a link
    /// included, is in its place. `makeDirectory(_:in:)`, which takes a
    /// name from the image under `--sources`, does not follow a parent link.
    static func makeDirectory(at path: String) -> Bool { unsafe mkdir(path, 0o755) == 0 }
}
#endif // canImport(Darwin)
