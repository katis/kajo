#if KAJO_SEEDED
import Darwin

// The platform types' seeded forms (docs/modules/seeded-scheduler.md): in a
// build with `-DKAJO_SEEDED` these replace the definitions that
// `Locks.swift`, `Threads.swift`, `Sleep.swift` and `Clock.swift` hold
// under `#if !KAJO_SEEDED`. Each operation is a scheduling point when the
// calling thread is in a schedule (Seeded.swift), and the real operation
// when it is not. An object made by a scheduled thread belongs to that run;
// a thread outside the schedule that uses it traps with a message.

/// A mutex of the seeded build: one pointer, to a `SeededMutexState`.
@unsafe struct PlatformMutex {
    let raw: UnsafeMutableRawPointer
    var state: SeededMutexState { unsafe Unmanaged<SeededMutexState>.fromOpaque(raw).takeUnretainedValue() }

    func lock(_ file: StaticString = #fileID, _ line: UInt = #line) {
        let x = unsafe state
        guard let me = unsafe seededCaller(x.sched, "mutex", x.id, file, line) else {
            unsafe pthread_mutex_lock(x.real!)
            return
        }
        let s = unsafe me.sched
        s.lock()
        s.acquire(me, x, .lock, file, line)
        s.unlock()
    }

    func unlock(_ file: StaticString = #fileID, _ line: UInt = #line) {
        let x = unsafe state
        guard let me = unsafe seededCaller(x.sched, "mutex", x.id, file, line) else {
            unsafe pthread_mutex_unlock(x.real!)
            return
        }
        let s = unsafe me.sched
        s.lock()
        s.release(me, x, file, line)
        s.point(me, .unlock, file, line)
        s.unlock()
    }

    func tryLock(_ file: StaticString = #fileID, _ line: UInt = #line) -> Bool {
        let x = unsafe state
        guard let me = unsafe seededCaller(x.sched, "mutex", x.id, file, line) else {
            return unsafe pthread_mutex_trylock(x.real!) == 0
        }
        let s = unsafe me.sched
        s.lock()
        defer { s.unlock() }
        s.point(me, .tryLock, file, line)
        if x.owner != nil { return false }
        x.owner = me
        return true
    }
}

@unsafe struct PlatformCondition {
    let raw: UnsafeMutableRawPointer
    var state: SeededCondState { unsafe Unmanaged<SeededCondState>.fromOpaque(raw).takeUnretainedValue() }

    func wait(_ m: PlatformMutex, _ file: StaticString = #fileID, _ line: UInt = #line) {
        let c = unsafe state, x = unsafe m.state
        guard let me = unsafe seededCaller(c.sched, "condition", c.id, file, line) else {
            unsafe pthread_cond_wait(c.real!, x.real!)
            return
        }
        let s = unsafe me.sched
        s.lock()
        _ = s.condWait(me, c, x, deadline: .max, file, line)
        s.unlock()
    }

    func signal(_ file: StaticString = #fileID, _ line: UInt = #line) {
        let c = unsafe state
        guard let me = unsafe seededCaller(c.sched, "condition", c.id, file, line) else {
            unsafe pthread_cond_signal(c.real!)
            return
        }
        let s = unsafe me.sched
        s.lock()
        s.condSignal(me, c, all: false, file, line)
        s.unlock()
    }

    func broadcast(_ file: StaticString = #fileID, _ line: UInt = #line) {
        let c = unsafe state
        guard let me = unsafe seededCaller(c.sched, "condition", c.id, file, line) else {
            unsafe pthread_cond_broadcast(c.real!)
            return
        }
        let s = unsafe me.sched
        s.lock()
        s.condSignal(me, c, all: true, file, line)
        s.unlock()
    }

    /// The timed wait: its deadline is on the virtual clock.
    func wait(_ m: PlatformMutex, relativeNs ns: UInt64, _ file: StaticString = #fileID, _ line: UInt = #line) {
        let c = unsafe state, x = unsafe m.state
        guard let me = unsafe seededCaller(c.sched, "condition", c.id, file, line) else {
            var ts = timespec(tv_sec: Int(ns / 1_000_000_000), tv_nsec: Int(ns % 1_000_000_000))
            _ = unsafe pthread_cond_timedwait_relative_np(c.real!, x.real!, &ts)
            return
        }
        let s = unsafe me.sched
        s.lock()
        let (d, o) = s.now.addingReportingOverflow(ns)
        _ = s.condWait(me, c, x, deadline: o ? .max - 1 : d, file, line)
        s.unlock()
    }
}

func makeMutex() -> PlatformMutex {
    unsafe PlatformMutex(raw: Unmanaged.passRetained(SeededMutexState()).toOpaque())
}

func makeCond() -> PlatformCondition {
    unsafe PlatformCondition(raw: Unmanaged.passRetained(SeededCondState()).toOpaque())
}

func freeMutex(_ m: PlatformMutex) {
    let x = unsafe m.state
    if let r = unsafe x.real { unsafe pthread_mutex_destroy(r); unsafe r.deallocate() }
    unsafe Unmanaged<SeededMutexState>.fromOpaque(m.raw).release()
}

func freeCond(_ c: PlatformCondition) {
    let x = unsafe c.state
    if let r = unsafe x.real { unsafe pthread_cond_destroy(r); unsafe r.deallocate() }
    unsafe Unmanaged<SeededCondState>.fromOpaque(c.raw).release()
}

/// The pool lock of the seeded build: a seeded mutex.
@unsafe struct PoolLock {
    let m: PlatformMutex

    static func make() -> PoolLock { unsafe PoolLock(m: makeMutex()) }
    func free() { unsafe freeMutex(m) }
    func lock(_ file: StaticString = #fileID, _ line: UInt = #line) { unsafe m.lock(file, line) }
    func unlock(_ file: StaticString = #fileID, _ line: UInt = #line) { unsafe m.unlock(file, line) }
}

extension PlatformThread {
    /// A scheduled thread's new thread joins its schedule before its entry
    /// runs, and runs when the strategy first chooses it.
    static func create(priority: ThreadPriority, arg: UnsafeMutableRawPointer, entry: ThreadEntry,
                       _ file: StaticString = #fileID, _ line: UInt = #line) -> (PlatformThread?, Int32) {
        var attr = pthread_attr_t()
        unsafe pthread_attr_init(&attr)
        unsafe pthread_attr_set_qos_class_np(&attr, priority.qos, 0)
        defer { unsafe pthread_attr_destroy(&attr) }
        var t: pthread_t? = nil
        guard let me = SeededThread.current() else {
            let rc = unsafe pthread_create(&t, &attr, entry, arg)
            return unsafe (t.map { unsafe PlatformThread(raw: $0) }, rc)
        }
        let s = unsafe me.sched
        s.lock()
        let rec = s.newThread()
        unsafe rec.entry = entry
        unsafe rec.arg = arg
        s.unlock()
        let rc = unsafe pthread_create(&t, &attr, { unsafe seededEntry($0) }, Unmanaged.passUnretained(rec).toOpaque())
        s.lock()
        if rc != 0 { rec.state = .finished } else { unsafe rec.pthread = t }
        s.point(me, .create, file, line)
        s.unlock()
        return unsafe (t.map { unsafe PlatformThread(raw: $0) }, rc)
    }

    /// Calling C, part 3, part 5: in the seeded build a detach joins (no
    /// seeded scenario closes a VM with a call left in C).
    func detach(_ file: StaticString = #fileID, _ line: UInt = #line) { unsafe join(file, line) }

    /// A scheduled join waits in the schedule for the thread's end, then
    /// reaps it.
    func join(_ file: StaticString = #fileID, _ line: UInt = #line) {
        guard let me = SeededThread.current() else {
            unsafe pthread_join(raw, nil)
            return
        }
        let s = unsafe me.sched
        s.lock()
        let mine = unsafe raw
        guard let t = s.threads.first(where: { unsafe $0.pthread.map { unsafe pthread_equal($0, mine) != 0 } ?? false }) else {
            s.report("thread \(me.index) joins a thread outside its run at \(file):\(line)")
            s.stopHere(me)
        }
        s.point(me, .join, file, line)
        while t.state != .finished { s.block(me, .join(t), deadline: .max, .join, file, line) }
        t.joined = true
        s.unlock()
        unsafe pthread_join(raw, nil)
    }
}

private func seededEntry(_ arg: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    unsafe seededThreadMain(arg)
}

enum Sleep {
    /// A scheduled thread sleeps `us` microseconds of the virtual clock.
    static func microseconds(_ us: UInt32, _ file: StaticString = #fileID, _ line: UInt = #line) {
        guard let me = SeededThread.current() else { _ = usleep(us); return }
        let s = unsafe me.sched
        s.lock()
        s.block(me, .sleep, deadline: s.now &+ UInt64(us) &* 1000, .sleep, file, line)
        s.unlock()
    }

    /// A point: the strategy may let another thread run.
    static func yield(_ file: StaticString = #fileID, _ line: UInt = #line) {
        guard let me = SeededThread.current() else { _ = sched_yield(); return }
        let s = unsafe me.sched
        s.lock()
        s.point(me, .yield, file, line)
        s.unlock()
    }
}

// The clock: a scheduled thread reads the run's virtual clock, which
// advances by one nanosecond at every read (no two reads are equal) and by
// `pointNs` at every point. Only the token's holder runs, so the read
// needs no lock.

@inline(__always)
private func seededNow() -> UInt64? {
    guard let me = SeededThread.current() else { return nil }
    let s = unsafe me.sched
    s.now &+= 1
    return s.now
}

func ticks() -> UInt64 { seededNow().map { nsToTicks($0) } ?? mach_absolute_time() }

func nanoseconds() -> UInt64 { seededNow() ?? clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

enum Clock {
    static func uptimeNs() -> UInt64 { seededNow() ?? clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }
    /// A scheduled thread's CPU time: the virtual time it held the token,
    /// and a microsecond per read. A loop that spins until its own CPU time
    /// has passed a bound (the marker's slowdown, `markerSlowdownSpin`)
    /// reads it once per round: at a nanosecond a read the slowed marker
    /// took 29 s a random program (part 6).
    static func threadCPUNs() -> UInt64 {
        guard let me = SeededThread.current() else { return clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }
        me.cpuNs &+= 1000
        return me.cpuNs
    }
    /// A fixed epoch plus the virtual clock.
    static func wallNs() -> UInt64 {
        seededNow().map { 1_800_000_000_000_000_000 &+ $0 } ?? clock_gettime_nsec_np(CLOCK_REALTIME)
    }
}
#endif
