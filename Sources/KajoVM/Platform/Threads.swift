#if canImport(Darwin)
import Darwin
// Threads (docs/modules/foundations.md): create at a priority, join, the
// calling thread, the main-thread test and the ids the telemetry reads.
// VM threads are OS threads, never Swift Tasks (AGENTS.md).

/// A thread's entry: a C function of one pointer, the pointer `create` was
/// given. It answers nil.
typealias ThreadEntry = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?

/// An OS thread made by `create` (or found by `fromPort`). One pointer
/// wide, so `PlatformThread?` is too. Unsafe: joining it twice, or using it
/// after its thread ended and was joined, is not checked.
@unsafe struct PlatformThread {
    /// Read only inside Platform/.
    let raw: pthread_t
#if !KAJO_SEEDED
    /// Start a thread at `priority` running `entry(arg)`. nil and the OS's
    /// error code when it could not be made.
    static func create(priority: ThreadPriority, arg: UnsafeMutableRawPointer, entry: ThreadEntry) -> (PlatformThread?, Int32) {
        var attr = pthread_attr_t()
        unsafe pthread_attr_init(&attr)
        unsafe pthread_attr_set_qos_class_np(&attr, priority.qos, 0)
        var t: pthread_t? = nil
        let rc = unsafe pthread_create(&t, &attr, entry, arg)
        unsafe pthread_attr_destroy(&attr)
        return unsafe (t.map { unsafe PlatformThread(raw: $0) }, rc)
    }

    /// Wait for the thread to end.
    func join() { unsafe pthread_join(raw, nil) }

    /// Calling C, part 3, part 5: let the thread end on its own, never
    /// joined (a worker still inside a C call when its VM is closed).
    func detach() { unsafe pthread_detach(raw) }
#endif
    /// The thread's port: the number other threads use to read its CPU
    /// time and ids (Darwin's Mach thread port; 0 is none).
    var port: UInt32 { unsafe pthread_mach_thread_np(raw) }

    /// The thread of a port another thread stored (nil when none).
    static func fromPort(_ port: UInt32) -> PlatformThread? {
        guard let t = unsafe pthread_from_mach_thread_np(port) else { return nil }
        return unsafe PlatformThread(raw: t)
    }
}

/// The calling thread.
enum ThisThread {
    /// The calling thread's port.
    @_transparent static func port() -> UInt32 { unsafe pthread_mach_thread_np(pthread_self()) }

    /// The calling thread is the process's main thread.
    @_transparent static var isMain: Bool { pthread_main_np() != 0 }

    /// The calling thread's 64-bit id (the one the per-thread counters
    /// take).
    static func id() -> UInt64 {
        var tid: UInt64 = 0
        unsafe pthread_threadid_np(nil, &tid)
        return tid
    }
}
#endif // canImport(Darwin)
