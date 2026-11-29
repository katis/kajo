#if canImport(Glibc)
import Glibc

// Clock on Linux (docs/modules/linux.md): `clock_gettime`. Ticks are
// nanoseconds of `CLOCK_MONOTONIC` (a timebase of 1/1), which, like the
// Mac's `CLOCK_UPTIME_RAW`, does not advance while the machine is
// suspended.

@inline(__always)
func clockNs(_ c: clockid_t) -> UInt64 {
    var ts = timespec()
    _ = unsafe clock_gettime(c, &ts)
    return UInt64(truncatingIfNeeded: ts.tv_sec) &* 1_000_000_000 &+ UInt64(truncatingIfNeeded: ts.tv_nsec)
}

/// Ticks: nanoseconds of the monotonic clock.
@_transparent
func ticks() -> UInt64 { clockNs(CLOCK_MONOTONIC) }

/// Uptime in nanoseconds (does not advance while the machine is suspended).
func nanoseconds() -> UInt64 { clockNs(CLOCK_MONOTONIC) }

enum Clock {
    /// Uptime in nanoseconds, the same clock as `nanoseconds()`.
    @_transparent static func uptimeNs() -> UInt64 { clockNs(CLOCK_MONOTONIC) }
    /// The calling thread's CPU time in nanoseconds.
    @_transparent static func threadCPUNs() -> UInt64 { clockNs(CLOCK_THREAD_CPUTIME_ID) }
    /// Wall-clock time in nanoseconds since 1970.
    @_transparent static func wallNs() -> UInt64 { clockNs(CLOCK_REALTIME) }
}

/// The tick unit: ns = ticks * numer / denom (1/1 here).
let timebase: (numer: UInt64, denom: UInt64) = (1, 1)

func ticksToNs(_ t: UInt64) -> UInt64 { t.multipliedFullWidth(by: timebase.numer).low / timebase.denom }
func nsToTicks(_ ns: UInt64) -> UInt64 {
    let (hi, lo) = ns.multipliedFullWidth(by: timebase.denom)
    return hi >= timebase.numer ? .max : timebase.numer.dividingFullWidth((hi, lo)).quotient
}
#endif
