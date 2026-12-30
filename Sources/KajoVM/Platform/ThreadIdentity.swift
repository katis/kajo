#if canImport(Glibc)
import Glibc
#endif

// Is the calling thread the one a port was given to (docs/modules/
// publisher-owner-linux.md)? For a failure's message, never on a path that
// runs when nothing failed. On Linux "my port is this port" does not answer
// it: the port table can give a live thread another port, and its entry for
// the first one stays.

extension ThisThread {
#if canImport(Glibc)
    /// The table's entry for `port` holds the calling thread's `pthread_t`
    /// and its CPU clock (no two live threads have one clock). Takes the
    /// table's lock, as `port()` does.
    static func hasPort(_ port: UInt32) -> Bool {
        guard let e = ThreadTable.entry(port) else { return false }
        var c = clockid_t()
        return unsafe pthread_getcpuclockid(pthread_self(), &c) == 0 && e.clock == c && e.thread == pthread_self()
    }
#else
    /// Darwin's port is the kernel's: a thread keeps it for its life.
    static func hasPort(_ port: UInt32) -> Bool { port == Self.port() }
#endif
}
