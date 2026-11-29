#if canImport(Glibc)
import Glibc

// The VM tests on Linux (docs/modules/linux.md, part 4): the Darwin names
// the tests use for their own clocks and for the priority classes they
// compare a label with, under the same names, so no test line changes.
// `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)` is the monotonic clock in
// nanoseconds (it stops in a suspend, as the Mac's does); the QoS classes
// are Darwin's numbers, which Linux's priority labels use too.

func clock_gettime_nsec_np(_ c: clockid_t) -> UInt64 {
    var ts = timespec()
    _ = clock_gettime(c, &ts)
    return UInt64(truncatingIfNeeded: ts.tv_sec) &* 1_000_000_000 &+ UInt64(truncatingIfNeeded: ts.tv_nsec)
}

let CLOCK_UPTIME_RAW = CLOCK_MONOTONIC

/// Glibc's `stdout` is a mutable global Swift 6 refuses to read here; the
/// tests' `fputs(line, stdout)` and `fflush(stdout)` write through a stream
/// of their own on descriptor 1, each line flushed.
nonisolated(unsafe) let stdout: UnsafeMutablePointer<FILE> = fdopen(1, "w")!

/// Darwin's `pthread_create`: an optional `pthread_t` and an entry with a
/// non-optional argument (the tests' own helper threads, `TestThread` and
/// `FakeMain`); the same ABI as Glibc's.
func pthread_create(_ t: UnsafeMutablePointer<pthread_t?>, _ attr: UnsafePointer<pthread_attr_t>?,
                    _ body: @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?,
                    _ arg: UnsafeMutableRawPointer?) -> Int32 {
    typealias GlibcEntry = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    var made = pthread_t()
    let rc = Glibc.pthread_create(&made, attr, unsafeBitCast(body, to: GlibcEntry.self), arg)
    t.pointee = rc == 0 ? made : nil
    return rc
}

struct DarwinQoSClass { let rawValue: UInt32 }
let QOS_CLASS_UTILITY = DarwinQoSClass(rawValue: 0x11)
let QOS_CLASS_USER_INITIATED = DarwinQoSClass(rawValue: 0x19)
#endif
