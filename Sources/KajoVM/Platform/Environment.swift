#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif // the same C calls on both systems (docs/modules/linux.md)
// The process's environment (foundations, part 7): a variable's value, an exit
// hook, text appended to a file; only `-DKAJO_COUNT_OPCODES` uses them.

enum Environment {
    /// The value of the environment variable `name`, nil when unset.
    static func value(_ name: String) -> String? {
        unsafe getenv(name).map { unsafe String(cString: $0) }
    }

    /// The C library's errno on this thread now (calling C, part 4c: only
    /// the broken variant `errnoAfterDoor` reads it; a binding's own errno
    /// is read in C, inside the engine's call).
    static var errnoNow: Int32 { errno }

    /// Run `f` when the process exits normally.
    static func atExit(_ f: @convention(c) () -> Void) { _ = atexit(f) }

    /// Append `text` to the file at `path` (created when missing); false
    /// when it could not be opened.
    @discardableResult
    static func append(_ text: String, to path: String) -> Bool {
        guard let f = unsafe fopen(path, "a") else { return false }
        unsafe fputs(text, f)
        unsafe fclose(f)
        return true
    }
}
