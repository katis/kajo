#if canImport(Darwin)
import Darwin
// Clock (docs/modules/foundations.md): uptime in nanoseconds and in the
// tick unit deadlines are kept in, the calling thread's CPU time, the wall
// clock, and the tick conversions.
#if !KAJO_SEEDED
/// Mach ticks: deadlines are kept in ticks so the budget check never
/// converts (experiments/ui-thread-scheduling RESULTS "Clock").
@_transparent
func ticks() -> UInt64 { mach_absolute_time() }

/// Uptime in nanoseconds (does not advance while the machine sleeps).
func nanoseconds() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

enum Clock {
    /// Uptime in nanoseconds, the same clock as `nanoseconds()`, inline.
    @_transparent static func uptimeNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    /// The calling thread's CPU time in nanoseconds.
    @_transparent static func threadCPUNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }
    /// Wall-clock time in nanoseconds since 1970.
    @_transparent static func wallNs() -> UInt64 { clock_gettime_nsec_np(CLOCK_REALTIME) }
}
#endif
/// The tick unit: ns = ticks * numer / denom.
let timebase: (numer: UInt64, denom: UInt64) = {
    var info = mach_timebase_info_data_t()
    unsafe mach_timebase_info(&info)
    return (UInt64(info.numer), UInt64(info.denom))
}()

func ticksToNs(_ t: UInt64) -> UInt64 { t.multipliedFullWidth(by: timebase.numer).low / timebase.denom }
func nsToTicks(_ ns: UInt64) -> UInt64 {
    let (hi, lo) = ns.multipliedFullWidth(by: timebase.denom)
    return hi >= timebase.numer ? .max : timebase.numer.dividingFullWidth((hi, lo)).quotient
}
#endif // canImport(Darwin)
