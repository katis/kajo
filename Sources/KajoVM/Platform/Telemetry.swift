#if canImport(Darwin)
import Darwin
import Foundation
// Telemetry (docs/modules/foundations.md): a thread's CPU time, priority
// and run state by its port, its 64-bit id, the per-thread counters of CPU
// time, cycles and instructions by core type, and the thermal state.
// Darwin's `thread_info` and the private `proc_pidinfo` flavor
// PROC_PIDTHREADCOUNTS (34) that experiments/power read on iOS; Foundation
// for the thermal state only. None of it is on a path `just arc-check`
// covers.

/// A thread's state as `thread_info(THREAD_EXTENDED_INFO)` reports it:
/// CPU time, current and base priority, run state (1 running, 2 stopped,
/// 3 waiting, 4 uninterruptible, 5 halted).
struct ThreadSample: Sendable {
    var cpuNs: UInt64
    var curpri: Int32
    var basepri: Int32
    var runState: Int32
}

enum ThreadTelemetry {
    /// The thread of `port`'s sample (nil for port 0 or when it cannot be
    /// read).
    static func sample(port: UInt32) -> ThreadSample? {
        if port == 0 { return nil }
        var info = thread_extended_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_extended_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            unsafe $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                unsafe thread_info(port, thread_flavor_t(THREAD_EXTENDED_INFO), $0, &count)
            }
        }
        if kr != KERN_SUCCESS { return nil }
        return ThreadSample(cpuNs: info.pth_user_time &+ info.pth_system_time, curpri: info.pth_curpri,
                            basepri: info.pth_priority, runState: info.pth_run_state)
    }

    /// The 64-bit id of the thread of `port` (nil when it cannot be read).
    static func threadID(port: UInt32) -> UInt64? {
        var info = thread_identifier_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_identifier_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            unsafe $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                unsafe thread_info(port, thread_flavor_t(THREAD_IDENTIFIER_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? info.thread_id : nil
    }

    /// The per-thread counters of thread `id` of this process into
    /// `buffer` (`bytes` long, zeroed first): one word of header, then per
    /// core type five words (instructions, cycles, user and system time in
    /// ticks, one more). Answers the bytes written, 8 or less when nothing
    /// was read.
    static func counts(threadID id: UInt64, into buffer: UnsafeMutableRawPointer, bytes: Int) -> Int32 {
        unsafe memset(buffer, 0, bytes)
        return unsafe kajoProcPidinfo(getpid(), 34, id, buffer, Int32(bytes))
    }
}

/// libproc's `proc_pidinfo`, which the iOS SDK does not declare (the
/// shells' telemetry declares it the same way).
@_silgen_name("proc_pidinfo")
private func kajoProcPidinfo(_ pid: Int32, _ flavor: Int32, _ arg: UInt64, _ buffer: UnsafeMutableRawPointer?, _ size: Int32) -> Int32

/// The calling thread's CPU time and cycles on performance and efficiency
/// cores, from proc_pidinfo(PROC_PIDTHREADCOUNTS = 34), the private flavor
/// experiments/power read on iOS (level 0 the performance cores). `ok` is
/// false where it does not read (the record then says so).
struct CoreTime: Sendable {
    var ok = false
    var pCpuNs: UInt64 = 0
    var eCpuNs: UInt64 = 0
    var pCycles: UInt64 = 0
    var eCycles: UInt64 = 0

    @inline(never)
    static func now() -> CoreTime {
        let tid = ThisThread.id()
        // Two levels of five words each after one word of header.
        var buf = (UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0),
                   UInt64(0), UInt64(0), UInt64(0), UInt64(0), UInt64(0))
        let bytes = Int32(MemoryLayout.size(ofValue: buf))
        let r = withUnsafeMutableBytes(of: &buf) { unsafe kajoProcPidinfo(getpid(), 34, tid, $0.baseAddress, bytes) }
        var out = CoreTime()
        guard r > 8 else { return out }
        let levels = Swift.min(2, (Int(r) - 8) / 40)
        var tb = mach_timebase_info_data_t()
        unsafe mach_timebase_info(&tb)
        withUnsafeBytes(of: &buf) { raw in
            for i in 0..<levels {
                let w = { (k: Int) -> UInt64 in unsafe raw.load(fromByteOffset: 8 + i * 40 + k * 8, as: UInt64.self) }
                let cpu = (w(2) &+ w(3)) &* UInt64(tb.numer) / UInt64(Swift.max(1, tb.denom))
                if i == 0 { out.pCpuNs = cpu; out.pCycles = w(1) } else { out.eCpuNs &+= cpu; out.eCycles &+= w(1) }
            }
        }
        out.ok = levels > 0
        return out
    }

    func since(_ a: CoreTime) -> CoreTime {
        CoreTime(ok: ok && a.ok, pCpuNs: pCpuNs &- a.pCpuNs, eCpuNs: eCpuNs &- a.eCpuNs,
                 pCycles: pCycles &- a.pCycles, eCycles: eCycles &- a.eCycles)
    }
}

/// `ProcessInfo.thermalState` as a number: 0 nominal, 1 fair, 2 serious,
/// 3 critical.
@inline(never)
func thermalStateNow() -> UInt8 {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: 0
    case .fair: 1
    case .serious: 2
    case .critical: 3
    @unknown default: 9
    }
}
#endif // canImport(Darwin)
