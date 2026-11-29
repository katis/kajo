#if canImport(Glibc)
import Glibc

// ThreadPriority on Linux (docs/modules/linux.md): a label. A thread
// remembers the class it was created with or last set, in a thread-specific
// slot, and answers it; nothing reaches the kernel's scheduler (open
// question 6: `nice` or a scheduling class is a later question, with a
// measurement). A thread that was never given a class answers `default`,
// as a Darwin thread made with default attributes does (AGENTS.md). The
// override does nothing; the VM's own counter of raises
// (`stopperQoSRaises`, `markerOverrides`) still counts them.

/// A thread's priority class, the same values as Darwin's QoS classes (the
/// counters and run lines print the same numbers on both systems).
struct ThreadPriority: RawRepresentable, Hashable, Sendable, Comparable {
    let rawValue: UInt32
    @_transparent init(rawValue: UInt32) { self.rawValue = rawValue }

    @_transparent static var unspecified: ThreadPriority { ThreadPriority(rawValue: 0x00) }
    @_transparent static var background: ThreadPriority { ThreadPriority(rawValue: 0x09) }
    @_transparent static var utility: ThreadPriority { ThreadPriority(rawValue: 0x11) }
    @_transparent static var `default`: ThreadPriority { ThreadPriority(rawValue: 0x15) }
    @_transparent static var userInitiated: ThreadPriority { ThreadPriority(rawValue: 0x19) }
    @_transparent static var userInteractive: ThreadPriority { ThreadPriority(rawValue: 0x21) }

    static func < (a: ThreadPriority, b: ThreadPriority) -> Bool { a.rawValue < b.rawValue }

    /// The name the logs print.
    var name: String {
        switch self {
        case .unspecified: "unspecified"
        case .background: "background"
        case .utility: "utility"
        case .default: "default"
        case .userInitiated: "user-initiated"
        case .userInteractive: "user-interactive"
        default: "qos-\(rawValue)"
        }
    }

    /// The calling thread's label.
    static func current() -> ThreadPriority { ThreadPriority(rawValue: currentRaw()) }

    /// The calling thread's label as a raw number.
    static func currentRaw() -> UInt32 {
        let v = UInt(bitPattern: unsafe pthread_getspecific(priorityKey))
        return v == 0 ? ThreadPriority.default.rawValue : UInt32(truncatingIfNeeded: v & 0xFF)
    }

    /// Label the calling thread.
    static func setCurrent(_ p: ThreadPriority) {
        // Bit 8 marks a label as set, so `unspecified` (0) is not read as
        // no label.
        _ = unsafe pthread_setspecific(priorityKey, UnsafeRawPointer(bitPattern: UInt(p.rawValue) | 0x100))
    }
}

/// The thread-specific slot the label lives in (made once).
private let priorityKey: pthread_key_t = {
    var k = pthread_key_t()
    unsafe pthread_key_create(&k, nil)
    return k
}()

/// A raise of another thread's class (Darwin's QoS override): nothing on
/// Linux. Ended exactly once by `end()`.
@unsafe struct ThreadPriorityOverride {
    let raw: UInt

    static func start(_ thread: PlatformThread, _ priority: ThreadPriority) -> ThreadPriorityOverride {
        unsafe ThreadPriorityOverride(raw: 0)
    }

    func end() {}
}
#endif
