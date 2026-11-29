import Darwin

// The platform module (docs/modules/foundations.md): every call the core
// makes to the operating system goes through `Sources/KajoVM/Platform/`,
// and no other file of the core imports Darwin, MachO or CommonCrypto
// (`PlatformRuleTests` reads the sources). One implementation, for Darwin.
// What a second system would implement is this directory's internal
// interface; the doc lists it with the Darwin facility behind each entry.
//
// Locks: the mutex, the condition, the counted acquisition and the pool
// lock. Each type is one pointer to separately allocated OS state, so a
// struct that held the raw pointer before holds the same word now, and
// each call is `@_transparent` over the one OS call it was before.
#if !KAJO_SEEDED
/// A mutex: one pointer to a separately allocated OS mutex (never a lock
/// inside the struct it guards, AGENTS.md). Unsafe to use: it is freed by
/// hand (`freeMutex`), and nothing stops a use after that.
@unsafe struct PlatformMutex {
    fileprivate let raw: UnsafeMutablePointer<pthread_mutex_t>

    @_transparent func lock() { unsafe pthread_mutex_lock(raw) }
    @_transparent func unlock() { unsafe pthread_mutex_unlock(raw) }
    /// True when the lock was taken without waiting.
    @_transparent func tryLock() -> Bool { unsafe pthread_mutex_trylock(raw) == 0 }
}

/// A condition variable, the same shape as `PlatformMutex`.
@unsafe struct PlatformCondition {
    fileprivate let raw: UnsafeMutablePointer<pthread_cond_t>

    /// Wait with `m` held (it is held again on return).
    @_transparent func wait(_ m: PlatformMutex) { unsafe pthread_cond_wait(raw, m.raw) }
    @_transparent func signal() { unsafe pthread_cond_signal(raw) }
    @_transparent func broadcast() { unsafe pthread_cond_broadcast(raw) }
    /// Wait with `m` held for at most `ns` nanoseconds from now. Darwin's
    /// relative form (`pthread_cond_timedwait_relative_np`); a system
    /// without one waits until an absolute deadline on the same clock.
    func wait(_ m: PlatformMutex, relativeNs ns: UInt64) {
        var ts = timespec(tv_sec: Int(ns / 1_000_000_000), tv_nsec: Int(ns % 1_000_000_000))
        _ = unsafe pthread_cond_timedwait_relative_np(raw, m.raw, &ts)
    }
}

func makeMutex() -> PlatformMutex {
    let m = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
    unsafe pthread_mutex_init(m, nil)
    return unsafe PlatformMutex(raw: m)
}

func makeCond() -> PlatformCondition {
    let c = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
    unsafe pthread_cond_init(c, nil)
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

/// The object memory's pool lock: a short, uncontended-by-design spin-free
/// lock (Darwin's `os_unfair_lock`; a plain mutex elsewhere).
@unsafe struct PoolLock {
    fileprivate let raw: os_unfair_lock_t

    static func make() -> PoolLock {
        let l = os_unfair_lock_t.allocate(capacity: 1)
        unsafe l.initialize(to: os_unfair_lock())
        return unsafe PoolLock(raw: l)
    }

    func free() { unsafe raw.deallocate() }
    @_transparent func lock() { unsafe os_unfair_lock_lock(raw) }
    @_transparent func unlock() { unsafe os_unfair_lock_unlock(raw) }
}
#endif
/// A lock that hands out its state (docs/modules/foundations.md, part 6):
/// a mutex and the state it guards, each separately allocated (never the
/// lock inside the struct it guards, AGENTS.md), and the state reached only
/// through `withLock`, with the lock held. Two words, laid out as the
/// pointer and the mutex the code held before (state first), so a struct
/// that held them keeps its layout.
///
/// Unsafe: it is freed by hand (`free`), and `withLock` does not stop a
/// body from letting the state escape, or from taking the lock again (a
/// deadlock). Inside the body nothing may wait for another thread that
/// needs the lock.
@unsafe struct LockedState<State> {
    private let state: UnsafeMutablePointer<State>
    private let mutex: PlatformMutex

    /// The state in its own lines (`lined`) and a new mutex.
    static func make(_ initial: State) -> LockedState {
        unsafe LockedState(state: lined(initial), mutex: makeMutex())
    }

    /// Free the state and the mutex (no other thread uses either).
    func free() {
        unsafe unlined(state)
        unsafe freeMutex(mutex)
    }

    /// Run `body` with the lock held and the state handed to it.
    @inline(__always)
    func withLock<R>(_ body: (inout State) throws -> R) rethrows -> R {
        unsafe mutex.lock()
        defer { unsafe mutex.unlock() }
        return try unsafe body(&state.pointee)
    }

    /// With the lock held, wait on `condition` until `ready` answers true
    /// for the state (handed in again after every wake), then run `body`.
    /// Whoever makes `ready` true does so inside `withLock`, then signals
    /// or broadcasts `condition`.
    @inline(__always)
    func withLock<R>(waitingOn condition: PlatformCondition, until ready: (inout State) -> Bool,
                     _ body: (inout State) throws -> R) rethrows -> R {
        unsafe mutex.lock()
        defer { unsafe mutex.unlock() }
        while unsafe !ready(&state.pointee) { unsafe condition.wait(mutex) }
        return try unsafe body(&state.pointee)
    }
}
