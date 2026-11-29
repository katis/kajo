#if canImport(Darwin)
import Darwin
// ThreadPriority (docs/modules/foundations.md): Darwin's QoS classes as the
// module's own enum, the calling thread's class, setting it, and a
// temporary raise of another thread (an override). "A QoS override is
// worth what the process's ceiling lets it be" (AGENTS.md): a command-line
// process runs user-initiated at the priority of default-QoS busy loops.

/// A thread's priority class, ordered as Darwin orders its QoS classes.
/// The raw value is Darwin's class number, which the counters and the run
/// lines print. A struct of one `UInt32` and not an enum: a field of this
/// type (`YoungConfig.collectorQoS`) keeps the four bytes `qos_class_t` had,
/// so no struct that holds one changes its layout (an enum is one byte, and
/// moved every later field of `VMConfig` and `VMState` by 8).
struct ThreadPriority: RawRepresentable, Hashable, Sendable, Comparable {
    let rawValue: UInt32
    @_transparent init(rawValue: UInt32) { self.rawValue = rawValue }

    // Computed, as Darwin's constants are imported: stored `static let`s
    // made the marker's poll (`applyWantedQoS`, inlined into `markerPoll`)
    // branch where the constants had given a select.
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

    /// Darwin's value of the class.
    @_transparent var qos: qos_class_t { qos_class_t(rawValue: rawValue) }

    /// The calling thread's class, as Darwin reports it.
    @_transparent static func current() -> ThreadPriority { ThreadPriority(rawValue: qos_class_self().rawValue) }

    /// The calling thread's class as Darwin's raw number (what the shared
    /// per-thread words hold).
    @_transparent static func currentRaw() -> UInt32 { qos_class_self().rawValue }

    /// Set the calling thread's class.
    @_transparent static func setCurrent(_ p: ThreadPriority) { pthread_set_qos_class_self_np(p.qos, 0) }
}

/// A raise of another thread's class for as long as the override lives
/// (Darwin's QoS override). Ended exactly once by `end()`.
@unsafe struct ThreadPriorityOverride {
    let raw: pthread_override_t

    /// Raise `thread` to `priority`.
    static func start(_ thread: PlatformThread, _ priority: ThreadPriority) -> ThreadPriorityOverride {
        unsafe ThreadPriorityOverride(raw: pthread_override_qos_class_start_np(thread.raw, priority.qos, 0))
    }

    func end() { unsafe pthread_override_qos_class_end_np(raw) }
}
#endif // canImport(Darwin)
