import Darwin

// The process's environment (docs/modules/foundations.md, part 7): a
// variable's value, a function run at exit, and text appended to a file.
// Only the opcode-counting build uses them (`-DKAJO_COUNT_OPCODES`,
// Interpreter/OpcodeCounts.swift), which no product build compiles; the
// inventory's typecheck did not see that code and the source test did.

enum Environment {
    /// The value of the environment variable `name`, nil when unset.
    static func value(_ name: String) -> String? {
        unsafe getenv(name).map { unsafe String(cString: $0) }
    }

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
