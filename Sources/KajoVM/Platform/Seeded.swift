#if KAJO_SEEDED
import Darwin

// The seeded scheduler (docs/modules/seeded-scheduler.md): a test
// instrument, compiled only with `-DKAJO_SEEDED` (`just seeded`). The
// threads of one run take turns: exactly one registered thread holds the
// run token, it gives it up only inside a scheduling point (an operation of
// the platform module's locks, conditions, threads and sleeps, a
// perturbation hook, a non-relaxed atomic on a heap word), and a seed
// decides which runnable thread runs next. A failure that depends on timing
// then depends on the seed only: the same seed gives the same run, the same
// step count and the same trace hash.
//
// Not to be confused with the Process scheduler (module 3), which decides
// which Smalltalk Process a worker runs; this one decides which operating-
// system thread of a run executes.
//
// A run belongs to one scheduler, and nothing here is global but the
// thread-local key (`seededKey`): a thread finds its scheduler through its
// own slot, set when it registers. Two runs in one process do not see each
// other. The scheduler's own state is guarded by one real mutex (`m`); the
// token is `current`, handed over by signalling the chosen thread's own
// real condition. Time is the scheduler's: a virtual clock that advances
// at every point (`pointNs`) and by one nanosecond at every read, and jumps
// to the earliest timed wait when nothing is runnable.
//
// The limits (the doc's "Limits"): one thread at a time gives sequentially
// consistent interleavings at the grain of the points only. A reordering of
// two memory operations by the processor cannot appear, nor a preemption
// between two instructions with no point between them.

/// What a thread was doing at a step.
enum SeededPoint: UInt8, CustomStringConvertible {
    case start, lock, unlock, tryLock, wait, timedWait, signal, broadcast, create, join, end, sleep, yield,
         atomic, relock, word
    var description: String {
        switch self {
        case .start: "start"
        case .lock: "lock"
        case .unlock: "unlock"
        case .tryLock: "tryLock"
        case .wait: "wait"
        case .timedWait: "timedWait"
        case .signal: "signal"
        case .broadcast: "broadcast"
        case .create: "create"
        case .join: "join"
        case .end: "end"
        case .sleep: "sleep"
        case .yield: "yield"
        case .atomic: "atomic"
        case .relock: "relock"
        case .word: "word"
        }
    }
}

/// How the next thread is chosen (docs/modules/seeded-scheduler.md, "The
/// strategy"; fixed in part 2 on the toys).
enum SeededStrategy: Sendable, CustomStringConvertible {
    /// At a point the running thread keeps the token with probability
    /// `keep`; else a runnable thread is drawn uniformly.
    case randomWalk(keep: Double)
    /// Probabilistic concurrency testing: a random priority per thread, the
    /// highest runnable runs, and `depth - 1` change points drawn in
    /// `1...steps` lower the running thread below every other.
    case pct(depth: Int, steps: UInt64)

    var description: String {
        switch self {
        case .randomWalk(let k): "randomWalk(keep: \(k))"
        case .pct(let d, let s): "pct(depth: \(d), steps: \(s))"
        }
    }
}

struct SeededOptions: Sendable {
    var strategy: SeededStrategy = Seeded.defaultStrategy
    /// Virtual nanoseconds per scheduling point.
    var pointNs: UInt64 = 10_000
    /// Real seconds a run may go without a step before the watchdog
    /// reports the running thread.
    var watchdogSeconds: Double = 120
    /// A run with more steps than this is reported (a schedule that never
    /// lets the program end).
    var maxSteps: UInt64 = 200_000_000
    /// The stack of the run's first thread (the test's body).
    var stackBytes: Int = 16 << 20
    /// Steps kept for the report.
    var ringSize: Int = 64
    /// The non-relaxed atomics on heap words are points (part 4); off, the
    /// VM words' points are off too.
    var atomicPoints: Bool = true
    /// The taken VM words' non-relaxed operations, compare-exchanges and
    /// exchanges are points (docs/modules/seeded-points.md, `VMWords.swift`).
    var vmWordPoints: Bool = true
}

/// The end of one seeded run.
struct SeededOutcome<T> {
    let seed: UInt64
    let steps: UInt64
    let hash: UInt64
    /// nil when the run ended with every thread finished; else the report
    /// (a deadlock, the watchdog, the step bound).
    let failure: String?
    /// The body's answer, when it ended.
    let value: T?
    /// The last steps, one per line.
    let trace: String
    let threads: Int
    let virtualNs: UInt64
    /// Steps by kind, indexed by `SeededPoint.rawValue`.
    let kinds: [UInt64]
    /// Steps of one kind.
    func count(_ k: SeededPoint) -> UInt64 { kinds[Int(k.rawValue)] }
    /// "seed=.. steps=.. hash=.." for a failure line.
    var line: String { "seed=\(seed) steps=\(steps) hash=\(String(hash, radix: 16))" }
}

private let seededKey: pthread_key_t = {
    var k = pthread_key_t()
    unsafe pthread_key_create(&k, nil)
    return k
}()

/// One thread of a run.
@safe final class SeededThread: @unchecked Sendable {
    enum State { case runnable, blocked, finished }
    enum Wait { case none, mutex(SeededMutexState), cond(SeededCondState), sleep, join(SeededThread) }

    let index: Int
    unowned(unsafe) let sched: SeededScheduler
    let cond: UnsafeMutablePointer<pthread_cond_t>
    var state = State.runnable
    var wait = Wait.none
    /// Virtual deadline of a timed wait or sleep (.max: none).
    var deadline = UInt64.max
    var timedOut = false
    var pthread: pthread_t? = nil
    /// Reaped by a join of the program (the run reaps the others).
    var joined = false
    var cpuNs: UInt64 = 0
    var priority = 0
    var lastKind = SeededPoint.start
    var lastFile: StaticString = "start"
    var lastLine: UInt = 0
    var entry: ThreadEntry? = nil
    var arg: UnsafeMutableRawPointer? = nil
    var body: (() -> Void)? = nil

    init(index: Int, sched: SeededScheduler) {
        self.index = index
        unsafe self.sched = sched
        unsafe cond = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
        unsafe pthread_cond_init(cond, nil)
    }

    /// The calling thread's record, nil when it is not in a schedule.
    @inline(__always)
    static func current() -> SeededThread? {
        guard let p = unsafe pthread_getspecific(seededKey) else { return nil }
        return unsafe Unmanaged<SeededThread>.fromOpaque(p).takeUnretainedValue()
    }

    fileprivate func register() {
        unsafe pthread_setspecific(seededKey, Unmanaged.passUnretained(self).toOpaque())
    }

    var waitText: String {
        switch wait {
        case .none: return state == .runnable ? "runnable" : (state == .finished ? "finished" : "blocked")
        case .mutex(let m): return "waits for mutex #\(m.id) held by \(m.owner.map { "thread \($0.index)" } ?? "nobody")"
        case .cond(let c): return "waits on condition #\(c.id)\(deadline == .max ? "" : " until \(deadline)")"
        case .sleep: return "sleeps until \(deadline)"
        case .join(let t): return "joins thread \(t.index) (\(t.state))"
        }
    }
}

/// A mutex of the seeded build (`PlatformMutex` and `PoolLock` there):
/// owned by a run when a scheduled thread made it, else a real mutex.
@safe final class SeededMutexState: @unchecked Sendable {
    let id: Int
    unowned(unsafe) let sched: SeededScheduler?
    var owner: SeededThread? = nil
    let real: UnsafeMutablePointer<pthread_mutex_t>?

    init() {
        if let me = SeededThread.current() {
            unsafe sched = me.sched
            id = unsafe me.sched.nextMutexId()
            unsafe real = nil
        } else {
            unsafe sched = nil
            id = -1
            let r = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
            unsafe pthread_mutex_init(r, nil)
            unsafe real = r
        }
    }
}

/// A condition of the seeded build, the same shape.
@safe final class SeededCondState: @unchecked Sendable {
    let id: Int
    unowned(unsafe) let sched: SeededScheduler?
    var waiters: [SeededThread] = []
    let real: UnsafeMutablePointer<pthread_cond_t>?

    init() {
        if let me = SeededThread.current() {
            unsafe sched = me.sched
            id = unsafe me.sched.nextCondId()
            unsafe real = nil
        } else {
            unsafe sched = nil
            id = -1
            let r = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
            unsafe pthread_cond_init(r, nil)
            unsafe real = r
        }
    }
}

/// The entry of every scheduled thread but the first.
func seededThreadMain(_ arg: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    let t = unsafe Unmanaged<SeededThread>.fromOpaque(arg).takeUnretainedValue()
    let s = unsafe t.sched
    t.register()
    s.lock()
    s.waitForToken(t)
    s.unlock()
    var r: UnsafeMutableRawPointer? = nil
    if let body = t.body {
        body()
    } else if let e = unsafe t.entry, let a = unsafe t.arg {
        unsafe r = unsafe e(a)
    }
    s.lock()
    s.threadEnded(t)
    s.unlock()
    pthread_setspecific(seededKey, nil)
    return unsafe r
}

@safe final class SeededScheduler: @unchecked Sendable {
    let seed: UInt64
    let options: SeededOptions
    let m: UnsafeMutablePointer<pthread_mutex_t>
    let hostCond: UnsafeMutablePointer<pthread_cond_t>
    var threads: [SeededThread] = []
    /// The token: the index of the thread that runs; -1 when none may (the
    /// run ended or was stopped by a report).
    var current = 0
    var steps: UInt64 = 0
    var hash: UInt64 = 0x9E37_79B9_7F4A_7C15
    var kinds = [UInt64](repeating: 0, count: Int(SeededPoint.word.rawValue) + 1)
    var ring: [(step: UInt64, thread: Int, kind: SeededPoint, file: StaticString, line: UInt)] = []
    var rng: UInt64
    var now: UInt64 = 1_000_000_000
    var failure: String? = nil
    var done = false
    var mutexes = 0
    var conds = 0
    var changePoints: [UInt64] = []
    var nextLow = -1

    init(seed: UInt64, options: SeededOptions) {
        self.seed = seed
        self.options = options
        rng = seed &+ 0x2545_F491_4F6C_DD1D
        unsafe m = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        unsafe pthread_mutex_init(m, nil)
        unsafe hostCond = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
        unsafe pthread_cond_init(hostCond, nil)
        ring.reserveCapacity(options.ringSize)
        if case .pct(let depth, let n) = options.strategy {
            for _ in 0..<max(0, depth - 1) { changePoints.append(1 + random() % max(n, 1)) }
            changePoints.sort()
        }
    }

    func lock() { unsafe pthread_mutex_lock(m) }
    func unlock() { unsafe pthread_mutex_unlock(m) }
    func nextMutexId() -> Int { lock(); defer { unlock() }; mutexes += 1; return mutexes }
    func nextCondId() -> Int { lock(); defer { unlock() }; conds += 1; return conds }

    /// splitmix64.
    func random() -> UInt64 {
        rng &+= 0x9E37_79B9_7F4A_7C15
        var z = rng
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    func unit() -> Double { Double(random() >> 11) / Double(UInt64(1) << 53) }

    /// A new thread's record (lock held).
    func newThread() -> SeededThread {
        let t = SeededThread(index: threads.count, sched: self)
        if case .pct = options.strategy { t.priority = Int(random() % 1_000_000) + 1000 }
        threads.append(t)
        return t
    }

    // MARK: - steps

    /// Count a step of `me` at `kind` (lock held): the hash, the ring, the
    /// clock.
    func record(_ me: SeededThread, _ kind: SeededPoint, _ file: StaticString, _ line: UInt) {
        steps &+= 1
        kinds[Int(kind.rawValue)] &+= 1
        var z = hash ^ (UInt64(truncatingIfNeeded: me.index) &<< 8 | UInt64(kind.rawValue)) ^ (steps &* 0xD6E8_FEB8_6659_FD93)
        z = (z ^ (z >> 32)) &* 0xD6E8_FEB8_6659_FD93
        z = (z ^ (z >> 32)) &* 0xD6E8_FEB8_6659_FD93
        hash = z ^ (z >> 32)
        if ring.count < options.ringSize {
            ring.append((steps, me.index, kind, file, line))
        } else {
            ring[Int(steps % UInt64(options.ringSize))] = (steps, me.index, kind, file, line)
        }
        me.lastKind = kind
        me.lastFile = file
        me.lastLine = line
        now &+= options.pointNs
        me.cpuNs &+= options.pointNs
        if steps > options.maxSteps && failure == nil {
            report("step bound: \(steps) steps without the run ending")
        }
    }

    /// A point: record it and let the strategy choose who runs on (lock
    /// held). Answers when `me` holds the token again.
    func point(_ me: SeededThread, _ kind: SeededPoint, _ file: StaticString, _ line: UInt) {
        record(me, kind, file, line)
        reschedule(me)
    }

    /// `me` waits (lock held) until another thread makes it runnable or its
    /// deadline passes; then it holds the token again.
    func block(_ me: SeededThread, _ wait: SeededThread.Wait, deadline: UInt64, _ kind: SeededPoint,
               _ file: StaticString, _ line: UInt) {
        me.state = .blocked
        me.wait = wait
        me.deadline = deadline
        me.timedOut = false
        record(me, kind, file, line)
        reschedule(me)
    }

    func makeRunnable(_ t: SeededThread) {
        guard t.state == .blocked else { return }
        t.state = .runnable
        t.wait = .none
        t.deadline = .max
    }

    private func reschedule(_ me: SeededThread) {
        if failure != nil { stopHere(me) }
        guard let next = choose(me) else { stopHere(me) }
        handOver(to: next, from: me)
    }

    /// The token goes to `next`; `me` waits until it comes back.
    private func handOver(to next: SeededThread, from me: SeededThread) {
        if next === me { return }
        current = next.index
        unsafe pthread_cond_signal(next.cond)
        waitForToken(me)
    }

    func waitForToken(_ me: SeededThread) {
        while current != me.index { unsafe pthread_cond_wait(me.cond, m) }
    }

    /// After a report no thread of the run runs again: each one that
    /// reaches a point parks here for good (the run's memory is kept).
    func stopHere(_ me: SeededThread) -> Never {
        while true { unsafe pthread_cond_wait(me.cond, m) }
    }

    /// Timed waits whose time has come are runnable, timed out.
    private func wakeExpired() {
        for t in threads where t.state == .blocked && t.deadline <= now {
            if case .cond(let c) = t.wait { c.waiters.removeAll { $0 === t } }
            makeRunnable(t)
            t.timedOut = true
        }
    }

    /// The next thread to run, nil after a deadlock report.
    private func choose(_ me: SeededThread?) -> SeededThread? {
        wakeExpired()
        var runnable = threads.filter { $0.state == .runnable }
        if runnable.isEmpty {
            let timed = threads.filter { $0.state == .blocked && $0.deadline != .max }
            guard let soonest = timed.map(\.deadline).min() else {
                report("deadlock: no thread is runnable and no timed wait is pending")
                return nil
            }
            now = max(now, soonest)
            wakeExpired()
            runnable = threads.filter { $0.state == .runnable }
        }
        switch options.strategy {
        case .randomWalk(let keep):
            if let me, me.state == .runnable, runnable.count == 1 || unit() < keep { return me }
            return runnable[Int(random() % UInt64(runnable.count))]
        case .pct:
            while let c = changePoints.first, c <= steps {
                changePoints.removeFirst()
                if let me, me.state == .runnable { me.priority = nextLow; nextLow -= 1 }
            }
            return runnable.max { $0.priority < $1.priority }!
        }
    }

    /// A thread's entry returned (lock held): joiners run again, and the
    /// token goes on; the run is done when every thread has ended.
    func threadEnded(_ me: SeededThread) {
        if failure != nil { stopHere(me) }
        record(me, .end, "end", 0)
        me.state = .finished
        for t in threads {
            if case .join(let j) = t.wait, j === me { makeRunnable(t) }
        }
        if threads.allSatisfy({ $0.state == .finished }) {
            done = true
            current = -1
            unsafe pthread_cond_signal(hostCond)
            return
        }
        guard let next = choose(nil) else { return }
        current = next.index
        unsafe pthread_cond_signal(next.cond)
    }

    /// The run fails with `what` (lock held): every thread's wait, the seed,
    /// the steps and the hash, and the last steps. No thread runs again.
    func report(_ what: String) {
        guard failure == nil else { return }
        var text = "seeded run failed: \(what)\nseed=\(seed) steps=\(steps) hash=\(String(hash, radix: 16)) "
            + "strategy=\(options.strategy) virtualNs=\(now)\n"
        for t in threads {
            text += "  thread \(t.index): \(t.state), \(t.waitText); last point \(t.lastKind) at \(t.lastFile):\(t.lastLine)\n"
        }
        text += traceText()
        failure = text
        current = -1
        unsafe pthread_cond_signal(hostCond)
    }

    func traceText() -> String {
        var rows = ring
        rows.sort { $0.step < $1.step }
        return rows.map { "  step \($0.step) thread \($0.thread) \($0.kind) at \($0.file):\($0.line)" }.joined(separator: "\n")
    }
}

// MARK: - the entry tests use

enum Seeded {
    /// Keep 0.9: decision 73 measured it on seeds 1 to 2000, docs/modules/seeded-walk.md part 1 on 2001
    /// to 4000; 0.5, fixed on the toys (seeded-scheduler.md), weakened with the VM words' points.
    static let defaultStrategy = SeededStrategy.randomWalk(keep: 0.9)

    /// The calling thread runs in a schedule.
    static var isScheduled: Bool { SeededThread.current() != nil }

    /// Run `body` as the first thread of a new schedule decided by `seed`;
    /// the calling thread waits outside the schedule (it is the watchdog)
    /// until every thread of the run has ended or a report stopped it. After
    /// a report the run's threads stay parked and its memory is kept.
    static func run<T>(seed: UInt64, options: SeededOptions = SeededOptions(), _ body: @escaping () -> T) -> SeededOutcome<T> {
        precondition(SeededThread.current() == nil, "a seeded run starts outside any schedule")
        let s = SeededScheduler(seed: seed, options: options)
        let box = ResultBox<T>()
        s.lock()
        let first = s.newThread()
        first.body = { box.value = body() }
        s.current = 0
        s.unlock()
        var attr = pthread_attr_t()
        unsafe pthread_attr_init(&attr)
        unsafe pthread_attr_setstacksize(&attr, options.stackBytes)
        var pt: pthread_t? = nil
        let rc = unsafe pthread_create(&pt, &attr, { unsafe seededThreadMain($0) },
                                       Unmanaged.passUnretained(first).toOpaque())
        unsafe pthread_attr_destroy(&attr)
        precondition(rc == 0, "pthread_create failed: \(rc)")
        unsafe first.pthread = pt
        // The watchdog: no step for `watchdogSeconds` of real time.
        s.lock()
        var lastSteps = s.steps
        var lastChange = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        while !s.done && s.failure == nil {
            var ts = timespec(tv_sec: 0, tv_nsec: 200_000_000)
            _ = unsafe pthread_cond_timedwait_relative_np(s.hostCond, s.m, &ts)
            let t = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            if s.steps != lastSteps { lastSteps = s.steps; lastChange = t; continue }
            if !s.done && s.failure == nil && Double(t - lastChange) / 1e9 >= options.watchdogSeconds {
                let who = s.current >= 0 ? s.threads[s.current] : nil
                s.report("watchdog: \(who.map { "thread \($0.index)" } ?? "no thread") ran \(options.watchdogSeconds) s "
                         + "of real time with no scheduling point since step \(s.steps)"
                         + (who.map { " (its last point: \($0.lastKind) at \($0.lastFile):\($0.lastLine))" } ?? ""))
            }
        }
        let outcome = SeededOutcome(seed: seed, steps: s.steps, hash: s.hash, failure: s.failure,
                                    value: s.failure == nil ? box.value : nil, trace: s.traceText(),
                                    threads: s.threads.count, virtualNs: s.now, kinds: s.kinds)
        let failed = s.failure != nil
        s.unlock()
        if failed {
            // Parked threads still name the scheduler: keep it for good.
            _ = unsafe Unmanaged.passRetained(s)
        } else {
            for t in s.threads where !t.joined { if let p = unsafe t.pthread { unsafe pthread_join(p, nil) } }
        }
        return outcome
    }

    /// A non-relaxed atomic on a heap word (HeapAtomics.swift): a point
    /// when the run has `atomicPoints` on.
    @inline(never)
    static func atomicPoint(_ file: StaticString, _ line: UInt) {
        guard let me = SeededThread.current() else { return }
        let s = unsafe me.sched
        guard s.options.atomicPoints else { return }
        s.lock()
        s.point(me, .atomic, file, line)
        s.unlock()
    }

    /// A non-relaxed operation, a compare-exchange or an exchange on a taken
    /// VM word (VMWords.swift): a point of kind `word` when the run has
    /// both `atomicPoints` and `vmWordPoints` on.
    @inline(never)
    static func wordPoint(_ file: StaticString, _ line: UInt) {
        guard let me = SeededThread.current() else { return }
        let s = unsafe me.sched
        guard s.options.atomicPoints && s.options.vmWordPoints else { return }
        s.lock()
        s.point(me, .word, file, line)
        s.unlock()
    }

    /// A scheduled thread's point at the call site (`yield` kind).
    @inline(never)
    static func point(_ kind: SeededPoint = .yield, _ file: StaticString = #fileID, _ line: UInt = #line) {
        guard let me = SeededThread.current() else { return }
        let s = unsafe me.sched
        s.lock()
        s.point(me, kind, file, line)
        s.unlock()
    }
}

/// What a seeded VM refuses (the doc's "What a seeded VM refuses"): a
/// trap with the message, never a real operation outside the schedule.
func seededRefuses(_ what: String) -> Never {
    fatalError("seeded: a seeded VM refuses \(what)")
}

private final class ResultBox<T>: @unchecked Sendable {
    var value: T? = nil
}

// MARK: - the platform types' seeded operations (SeededPlatform.swift)

/// The caller's record when it may use `owner`'s object; a thread outside
/// the schedule on a scheduled object traps with a message, and a
/// scheduled thread on another run's object too.
@inline(__always)
func seededCaller(_ owner: SeededScheduler?, _ what: StaticString, _ id: Int, _ file: StaticString, _ line: UInt) -> SeededThread? {
    let me = SeededThread.current()
    if let me {
        if unsafe owner !== me.sched {
            fatalError("seeded: thread \(me.index) of seed \(unsafe me.sched.seed) used \(what) #\(id) "
                       + (owner == nil ? "made outside any schedule" : "of another run") + " at \(file):\(line)")
        }
    } else if owner != nil {
        fatalError("seeded: a thread outside the schedule used \(what) #\(id) of seed \(owner!.seed)'s run at \(file):\(line)")
    }
    return me
}

extension SeededScheduler {
    func acquire(_ me: SeededThread, _ x: SeededMutexState, _ kind: SeededPoint, _ file: StaticString, _ line: UInt) {
        if x.owner === me { report("thread \(me.index) locks mutex #\(x.id), which it holds, at \(file):\(line)"); stopHere(me) }
        point(me, kind, file, line)
        while x.owner != nil { block(me, .mutex(x), deadline: .max, .lock, file, line) }
        x.owner = me
    }

    func release(_ me: SeededThread, _ x: SeededMutexState, _ file: StaticString, _ line: UInt) {
        if x.owner !== me { report("thread \(me.index) unlocks mutex #\(x.id), which it does not hold, at \(file):\(line)"); stopHere(me) }
        x.owner = nil
        for t in threads {
            if case .mutex(let w) = t.wait, w === x { makeRunnable(t) }
        }
    }

    func condWait(_ me: SeededThread, _ c: SeededCondState, _ x: SeededMutexState, deadline: UInt64,
                  _ file: StaticString, _ line: UInt) -> Bool {
        release(me, x, file, line)
        c.waiters.append(me)
        block(me, .cond(c), deadline: deadline, deadline == .max ? .wait : .timedWait, file, line)
        let timedOut = me.timedOut
        while x.owner != nil { block(me, .mutex(x), deadline: .max, .relock, file, line) }
        x.owner = me
        return !timedOut
    }

    func condSignal(_ me: SeededThread, _ c: SeededCondState, all: Bool, _ file: StaticString, _ line: UInt) {
        if all {
            for t in c.waiters { makeRunnable(t) }
            c.waiters.removeAll()
        } else if !c.waiters.isEmpty {
            let i = c.waiters.count == 1 ? 0 : Int(random() % UInt64(c.waiters.count))
            makeRunnable(c.waiters.remove(at: i))
        }
        point(me, all ? .broadcast : .signal, file, line)
    }
}
#endif
