#if canImport(Glibc)
import Glibc

// The command line on Linux (docs/modules/linux.md). Glibc's `stdout` is a
// mutable global, which Swift 6 refuses to read from this code; here
// `stdout` names nil, and `fflush(nil)` flushes every output stream,
// standard output among them, which is what main.swift's one
// `fflush(stdout)` wants.
nonisolated(unsafe) let stdout: UnsafeMutablePointer<FILE>? = nil
#endif
