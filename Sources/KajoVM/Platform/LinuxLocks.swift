#if canImport(Glibc)
import Glibc

// Locks on Linux (docs/modules/linux.md): the same types and calls as
// Locks.swift's Darwin forms, each one pointer to separately allocated OS
// state. Two differ. The relative timed wait is `pthread_cond_timedwait` on
// an absolute deadline, on a condition made with `CLOCK_MONOTONIC` (so a
// change of the wall clock moves no deadline). The pool lock, Darwin's
// `os_unfair_lock`, is a `pthread_mutex` here.

/// A mutex (Locks.swift's `PlatformMutex`).
@unsafe struct PlatformMutex {
    fileprivate let raw: UnsafeMutablePointer<pthread_mutex_t>

    @_transparent func lock() { unsafe pthread_mutex_lock(raw) }
    @_transparent func unlock() { unsafe pthread_mutex_unlock(raw) }
    /// True when the lock was taken without waiting.
    @_transparent func tryLock() -> Bool { unsafe pthread_mutex_trylock(raw) == 0 }
}

/// A condition variable on the monotonic clock.
@unsafe struct PlatformCondition {
    fileprivate let raw: UnsafeMutablePointer<pthread_cond_t>

    /// Wait with `m` held (it is held again on return).
    @_transparent func wait(_ m: PlatformMutex) { unsafe pthread_cond_wait(raw, m.raw) }
    @_transparent func signal() { unsafe pthread_cond_signal(raw) }
    @_transparent func broadcast() { unsafe pthread_cond_broadcast(raw) }
    /// Wait with `m` held for at most `ns` nanoseconds from now: until
    /// now plus `ns` on `CLOCK_MONOTONIC`, the clock the condition was made
    /// with.
    func wait(_ m: PlatformMutex, relativeNs ns: UInt64) {
        var now = timespec()
        _ = unsafe clock_gettime(CLOCK_MONOTONIC, &now)
        var nsec = now.tv_nsec + Int(ns % 1_000_000_000)
        var sec = now.tv_sec + Int(ns / 1_000_000_000)
        if nsec >= 1_000_000_000 { nsec -= 1_000_000_000; sec += 1 }
        var ts = timespec(tv_sec: sec, tv_nsec: nsec)
        _ = unsafe pthread_cond_timedwait(raw, m.raw, &ts)
    }
}

func makeMutex() -> PlatformMutex {
    let m = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    unsafe pthread_mutex_init(m, nil)
    return unsafe PlatformMutex(raw: m)
}

func makeCond() -> PlatformCondition {
    let c = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
    var attr = pthread_condattr_t()
    unsafe pthread_condattr_init(&attr)
    unsafe pthread_condattr_setclock(&attr, CLOCK_MONOTONIC)
    unsafe pthread_cond_init(c, &attr)
    unsafe pthread_condattr_destroy(&attr)
    return unsafe PlatformCondition(raw: c)
}

func freeMutex(_ m: PlatformMutex) {
    unsafe pthread_mutex_destroy(m.raw)
    unsafe m.raw.deallocate()
}

func freeCond(_ c: PlatformCondition) {
    unsafe pthread_cond_destroy(c.raw)
    unsafe c.raw.deallocate()
}

/// The object memory's pool lock: a plain `pthread_mutex` on Linux.
@unsafe struct PoolLock {
    fileprivate let raw: UnsafeMutablePointer<pthread_mutex_t>

    static func make() -> PoolLock {
        let l = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        unsafe pthread_mutex_init(l, nil)
        return unsafe PoolLock(raw: l)
    }

    func free() {
        unsafe pthread_mutex_destroy(raw)
        unsafe raw.deallocate()
    }
    @_transparent func lock() { unsafe pthread_mutex_lock(raw) }
    @_transparent func unlock() { unsafe pthread_mutex_unlock(raw) }
}
#endif
