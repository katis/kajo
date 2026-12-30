#if canImport(Glibc)
import Glibc

// Threads on Linux (docs/modules/linux.md). A thread's port, the number
// other threads read its CPU time by (Darwin's Mach thread port), is a
// small number from the process's port table (PortTable.swift): 1, 2, 3 and
// so on, never given twice, 0 being none. It is the thread's own for its
// life (docs/modules/port-table-linux.md): the thread carries it in a slot,
// and its entry, the `pthread_t` and the CPU-time clock
// (`pthread_getcpuclockid`), goes as the thread ends. `create` takes the
// port before the thread is made, so the creator knows it without a look.
// A thread's priority is a label (LinuxPriority.swift): a new thread starts
// through a trampoline that sets the label it was created with and takes its
// port, then runs its entry.

/// A thread's entry: a C function of one pointer, the pointer `create` was
/// given. It answers nil.
typealias ThreadEntry = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?

/// Glibc's form of a thread entry (an optional argument; the same ABI).
private typealias GlibcEntry = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?

/// The process's port table, and what it is told of a thread.
enum ThreadTable {
    nonisolated(unsafe) fileprivate static let table = unsafe PortTable.make()

    /// `t`'s entry: `t` is the calling thread, or one that was not joined.
    /// The clock is -1 when the system refuses it (a thread that has ended).
    fileprivate static func known(_ t: pthread_t) -> PortEntry {
        var c = clockid_t()
        let ok = unsafe pthread_getcpuclockid(t, &c) == 0
        return PortEntry(thread: UInt(t), clock: ok ? Int32(c) : -1)
    }

    /// The entry of the thread `port` was given to, while it lives.
    static func entry(_ port: UInt32) -> PortEntry? { unsafe table.entry(port) }
}

@unsafe private struct ThreadStart {
    let entry: ThreadEntry
    let arg: UnsafeMutableRawPointer
    let priority: ThreadPriority
    let port: UInt32
}

/// A new thread's first function: set the priority label, take the port,
/// run the entry.
private func threadTrampoline(_ p: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let box = unsafe p.unsafelyUnwrapped.assumingMemoryBound(to: ThreadStart.self)
    let s = unsafe box.move()
    unsafe box.deallocate()
    unsafe ThreadPriority.setCurrent(s.priority)
    unsafe ThreadTable.table.begin(s.port, ThreadTable.known(pthread_self()))
    return unsafe s.entry(s.arg)
}

/// An OS thread made by `create` (or found by `fromPort`).
@unsafe struct PlatformThread {
    /// Read only inside Platform/.
    let raw: pthread_t
    /// The thread's port, which it reads of itself (never 0).
    let port: UInt32

    /// Start a thread labelled `priority` running `entry(arg)`. nil and the
    /// OS's error code when it could not be made.
    static func create(priority: ThreadPriority, arg: UnsafeMutableRawPointer, entry: ThreadEntry) -> (PlatformThread?, Int32) {
        let box = UnsafeMutablePointer<ThreadStart>.allocate(capacity: 1)
        var t = pthread_t()
        var rc: Int32 = 0
        let port = unsafe ThreadTable.table.create { port in
            unsafe box.initialize(to: ThreadStart(entry: entry, arg: arg, priority: priority, port: port))
            rc = unsafe pthread_create(&t, nil, threadTrampoline, box)
            return rc == 0 ? ThreadTable.known(t) : nil
        }
        if rc != 0 {
            unsafe box.deinitialize(count: 1)
            unsafe box.deallocate()
            return (nil, rc)
        }
        return (unsafe PlatformThread(raw: t, port: port), 0)
    }

    /// Wait for the thread to end; it took its port's entry with it.
    func join() { unsafe pthread_join(raw, nil) }

    /// Calling C, part 3, part 5: let the thread end on its own, never
    /// joined (a worker still inside a C call when its VM is closed). It
    /// keeps its port until then.
    func detach() { unsafe pthread_detach(raw) }

    /// The thread of a port another thread stored, while it lives (nil when
    /// none).
    static func fromPort(_ port: UInt32) -> PlatformThread? {
        guard let e = ThreadTable.entry(port) else { return nil }
        return unsafe PlatformThread(raw: pthread_t(e.thread), port: port)
    }
}

/// glibc's `gettid`, which Swift's Glibc module does not show (it is
/// behind `_GNU_SOURCE`).
@_silgen_name("gettid")
private func kajoGettid() -> Int32

/// The calling thread.
enum ThisThread {
    /// The calling thread's port: a read of its slot after the first look.
    static func port() -> UInt32 { unsafe ThreadTable.table.port(ThreadTable.known(pthread_self())) }

    /// The calling thread is the process's main thread (its thread id is
    /// the process id).
    static var isMain: Bool { kajoGettid() == getpid() }

    /// The calling thread's 64-bit id: its port on Linux (the per-thread
    /// counters it would key read nothing here).
    static func id() -> UInt64 { UInt64(port()) }
}
#endif
