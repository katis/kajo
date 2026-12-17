#if canImport(Glibc)
import Glibc

// Threads on Linux (docs/modules/linux.md). A thread's port, the number
// other threads read its CPU time by (Darwin's Mach thread port), is a
// small number from a table this file keeps: 1, 2, 3 and so on, never
// reused, 0 being none. Each entry holds the thread's `pthread_t` and its
// CPU-time clock (`pthread_getcpuclockid`, taken while the thread is known
// to be joinable or running); the clock of a thread that has ended reads as
// an error, so a sample of it answers nil. A thread's priority is a label
// (LinuxPriority.swift): a new thread starts through a trampoline that sets
// the label it was created with, then runs its entry.

/// A thread's entry: a C function of one pointer, the pointer `create` was
/// given. It answers nil.
typealias ThreadEntry = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?

/// Glibc's form of a thread entry (an optional argument; the same ABI).
private typealias GlibcEntry = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?

/// The table of ports.
enum ThreadTable {
    struct Entry {
        var thread: pthread_t
        var clock: clockid_t
    }
    private struct State {
        var next: UInt32 = 1
        var byPort: [UInt32: Entry] = [:]
        var byThread: [pthread_t: UInt32] = [:]
    }
    /// Under a pthread mutex (`LockedState`), not `Synchronization.Mutex`:
    /// on Linux that one is a futex ThreadSanitizer does not see, and every
    /// access under it was reported as a race (part 5's first run).
    nonisolated(unsafe) private static let state = unsafe LockedState.make(State())

    /// The CPU-time clock of `t` (nil when the system refuses it).
    private static func clock(of t: pthread_t) -> clockid_t? {
        var c = clockid_t()
        return unsafe pthread_getcpuclockid(t, &c) == 0 ? c : nil
    }

    /// The port of `t`, registered now when it has none. `verify`: the
    /// caller is `t` itself, so a stale entry (a `pthread_t` value that an
    /// ended thread had) is told apart by its clock and replaced.
    static func port(of t: pthread_t, verify: Bool) -> UInt32 {
        let c = clock(of: t) ?? -1
        return unsafe state.withLock { s in
            if let p = s.byThread[t], !verify || s.byPort[p]?.clock == c { return p }
            let p = s.next
            s.next &+= 1
            s.byPort[p] = Entry(thread: t, clock: c)
            s.byThread[t] = p
            return p
        }
    }

    static func entry(_ port: UInt32) -> Entry? { unsafe state.withLock { $0.byPort[port] } }

    /// `t` was joined: its `pthread_t` value may be given to a new thread.
    static func joined(_ t: pthread_t) { unsafe state.withLock { s in _ = s.byThread.removeValue(forKey: t) } }
}

@unsafe private struct ThreadStart {
    let entry: ThreadEntry
    let arg: UnsafeMutableRawPointer
    let priority: ThreadPriority
}

/// A new thread's first function: set the priority label, run the entry.
private func threadTrampoline(_ p: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let box = unsafe p.unsafelyUnwrapped.assumingMemoryBound(to: ThreadStart.self)
    let s = unsafe box.move()
    unsafe box.deallocate()
    unsafe ThreadPriority.setCurrent(s.priority)
    return unsafe s.entry(s.arg)
}

/// An OS thread made by `create` (or found by `fromPort`).
@unsafe struct PlatformThread {
    /// Read only inside Platform/.
    let raw: pthread_t

    /// Start a thread labelled `priority` running `entry(arg)`. nil and the
    /// OS's error code when it could not be made.
    static func create(priority: ThreadPriority, arg: UnsafeMutableRawPointer, entry: ThreadEntry) -> (PlatformThread?, Int32) {
        let box = UnsafeMutablePointer<ThreadStart>.allocate(capacity: 1)
        unsafe box.initialize(to: ThreadStart(entry: entry, arg: arg, priority: priority))
        var t = pthread_t()
        let rc = unsafe pthread_create(&t, nil, threadTrampoline, box)
        if rc != 0 {
            unsafe box.deinitialize(count: 1)
            unsafe box.deallocate()
            return (nil, rc)
        }
        _ = ThreadTable.port(of: t, verify: false)
        return (unsafe PlatformThread(raw: t), 0)
    }

    /// Wait for the thread to end.
    func join() {
        unsafe pthread_join(raw, nil)
        unsafe ThreadTable.joined(raw)
    }

    /// Calling C, part 3, part 5: let the thread end on its own, never
    /// joined (a worker still inside a C call when its VM is closed).
    func detach() {
        unsafe pthread_detach(raw)
        unsafe ThreadTable.joined(raw)
    }

    /// The thread's port (0 is none).
    var port: UInt32 { unsafe ThreadTable.port(of: raw, verify: false) }

    /// The thread of a port another thread stored (nil when none).
    static func fromPort(_ port: UInt32) -> PlatformThread? {
        guard let e = ThreadTable.entry(port) else { return nil }
        return unsafe PlatformThread(raw: e.thread)
    }
}

/// glibc's `gettid`, which Swift's Glibc module does not show (it is
/// behind `_GNU_SOURCE`).
@_silgen_name("gettid")
private func kajoGettid() -> Int32

/// The calling thread.
enum ThisThread {
    /// The calling thread's port.
    static func port() -> UInt32 { ThreadTable.port(of: pthread_self(), verify: true) }

    /// The calling thread is the process's main thread (its thread id is
    /// the process id).
    static var isMain: Bool { kajoGettid() == getpid() }

    /// The calling thread's 64-bit id: its port on Linux (the per-thread
    /// counters it would key read nothing here).
    static func id() -> UInt64 { UInt64(port()) }
}
#endif
