#if canImport(Glibc)
import Glibc

// Telemetry on Linux (docs/modules/linux.md). A thread's CPU time is read
// from its CPU-time clock, in its port's entry (PortTable.swift). What Linux does not
// give here prints as unknown: a sample's current and base priorities and
// run state are -1; the per-thread counters (cycles, instructions,
// per-core-type time) read nothing, so their readers say not ok
// (`workerCountersOk=0`, `CoreTime.ok` false, "-"); the thermal state is 9,
// the value Darwin's `@unknown default` gives.

/// A thread's state: CPU time, and -1 (unknown on Linux) for the current
/// and base priority and the run state.
struct ThreadSample: Sendable {
    var cpuNs: UInt64
    var curpri: Int32
    var basepri: Int32
    var runState: Int32
}

enum ThreadTelemetry {
    /// The thread of `port`'s sample (nil for port 0, or one whose thread
    /// has ended: its entry is gone, or its clock no longer reads).
    static func sample(port: UInt32) -> ThreadSample? {
        if port == 0 { return nil }
        guard let e = ThreadTable.entry(port), e.clock != -1 else { return nil }
        var ts = timespec()
        guard unsafe clock_gettime(clockid_t(e.clock), &ts) == 0 else { return nil }
        let ns = UInt64(truncatingIfNeeded: ts.tv_sec) &* 1_000_000_000 &+ UInt64(truncatingIfNeeded: ts.tv_nsec)
        return ThreadSample(cpuNs: ns, curpri: -1, basepri: -1, runState: -1)
    }

    /// The 64-bit id of the thread of `port`: the port itself on Linux (nil
    /// for 0).
    static func threadID(port: UInt32) -> UInt64? { port == 0 ? nil : UInt64(port) }

    /// The per-thread counters: nothing on Linux. The buffer is zeroed and
    /// 0 bytes are answered, which every reader takes as "not read".
    static func counts(threadID id: UInt64, into buffer: UnsafeMutableRawPointer, bytes: Int) -> Int32 {
        unsafe memset(buffer, 0, bytes)
        return 0
    }
}

/// The calling thread's CPU time and cycles by core type: not read on
/// Linux (`ok` false, every field 0).
struct CoreTime: Sendable {
    var ok = false
    var pCpuNs: UInt64 = 0
    var eCpuNs: UInt64 = 0
    var pCycles: UInt64 = 0
    var eCycles: UInt64 = 0

    @inline(never)
    static func now() -> CoreTime { CoreTime() }

    func since(_ a: CoreTime) -> CoreTime {
        CoreTime(ok: ok && a.ok, pCpuNs: pCpuNs &- a.pCpuNs, eCpuNs: eCpuNs &- a.eCpuNs,
                 pCycles: pCycles &- a.pCycles, eCycles: eCycles &- a.eCycles)
    }
}

/// The thermal state: 9, unknown, on Linux (0 to 3 are Darwin's nominal to
/// critical).
@inline(never)
func thermalStateNow() -> UInt8 { 9 }
#endif
