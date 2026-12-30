#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// The port table (docs/modules/port-table-linux.md; docs/INVARIANTS.md,
// PLAT-5): the number a thread is known by to other threads, where the
// system gives none. Linux's threads use it (LinuxThreads.swift); Darwin's
// ports are the kernel's, and there only the tests use this file, so that
// the table's logic runs where the VM is built. It names no system's clock.
//
// A thread carries its port itself, in a thread-specific slot: given once,
// by whoever makes the thread (`create`, then `begin` as the new thread's
// first act) or at a foreign thread's first look (`port`). The slot's
// destructor takes the entry out as the thread ends, and nothing else does:
// a join and a detach leave the table alone. No live thread is looked up by
// its `pthread_t`, which the system gives to a new thread as soon as the
// old one was joined.

/// What the table knows of a thread: its `pthread_t`'s bits, and its
/// CPU-time clock (-1 when the system gave none).
struct PortEntry: Equatable {
    var thread: UInt
    var clock: Int32

    /// The entry of a port whose thread is being made (no `pthread_t` is 0).
    static var unmade: PortEntry { PortEntry(thread: 0, clock: -1) }
}

/// Broken variants of the port table (`PortTableTests`).
struct PortTableTestSwitches: Sendable {
    /// The table as it was before 2026-12-30: a port is found by the
    /// thread's `pthread_t`, a joiner takes the entry out by it after the
    /// join (`joined`), and no entry by port ever goes.
    var keyedByThread = false
    /// A creator writes the entry of a thread that has ended already.
    var notesAnEndedThread = false
}

/// A table of ports: 1, 2, 3 and so on, never given twice, 0 being none.
/// Unsafe: freed by hand (`free`), when no thread that has a port of it
/// lives.
@unsafe struct PortTable {
    private struct State {
        var next: UInt32 = 1
        /// The threads that live, and those being made.
        var entries: [UInt32: PortEntry] = [:]
        /// `keyedByThread` only.
        var byThread: [UInt: UInt32] = [:]

        mutating func take(_ e: PortEntry) -> UInt32 {
            let p = next
            next &+= 1
            entries[p] = e
            return p
        }
    }

    /// What a thread's slot leads to: allocated and freed by that thread.
    @unsafe private struct Slot {
        let port: UInt32
        let state: LockedState<State>
    }

    private let key: pthread_key_t
    /// Under a pthread mutex (`LockedState`), not `Synchronization.Mutex`:
    /// on Linux that one is a futex ThreadSanitizer does not see, and every
    /// access under it was reported as a race. A leaf: held for one look or
    /// one change of a dictionary.
    private let state: LockedState<State>
    private let switches: PortTableTestSwitches

    static func make(_ switches: PortTableTestSwitches = PortTableTestSwitches()) -> PortTable {
        var k = pthread_key_t()
        let rc = unsafe pthread_key_create(&k) { unsafe PortTable.threadEnds($0) }
        precondition(rc == 0, "pthread_key_create failed: \(rc)")
        return unsafe PortTable(key: k, state: .make(State()), switches: switches)
    }

    func free() {
        _ = unsafe pthread_key_delete(key)
        unsafe state.free()
    }

    /// Make a thread. `make` is given its port, makes the thread, which
    /// calls `begin` with that port before anything else, and answers its
    /// entry, or nil when it made none. The port, 0 when there is no thread.
    /// The entry is the thread's own when this returns; the creator leaves
    /// one alone that the thread wrote, or took out at its end, before that.
    func create(_ make: (UInt32) -> PortEntry?) -> UInt32 {
        if unsafe switches.keyedByThread {
            guard let e = make(0) else { return 0 }
            return unsafe portByThread(e, verify: false)
        }
        let p = unsafe state.withLock { $0.take(.unmade) }
        let made = make(p)
        unsafe state.withLock { s in
            if unsafe made == nil || s.entries[p] == .unmade || switches.notesAnEndedThread { s.entries[p] = made }
        }
        return made == nil ? 0 : p
    }

    /// The first act of a thread made by `create`: `port` is its own.
    func begin(_ port: UInt32, _ me: PortEntry) {
        if unsafe switches.keyedByThread { return }
        unsafe state.withLock { $0.entries[port] = me }
        unsafe keep(port)
    }

    /// The calling thread's port; `me`, its entry, is asked for only at the
    /// first look of a thread `create` did not make. After that one read of
    /// the slot: no lock and no other call of the system.
    @inline(__always)
    func port(_ me: @autoclosure () -> PortEntry) -> UInt32 {
        if let s = unsafe pthread_getspecific(key) { return unsafe s.assumingMemoryBound(to: Slot.self).pointee.port }
        return unsafe firstLook(me())
    }

    @inline(never)
    private func firstLook(_ me: PortEntry) -> UInt32 {
        if unsafe switches.keyedByThread { return unsafe portByThread(me, verify: true) }
        let p = unsafe state.withLock { $0.take(me) }
        unsafe keep(p)
        return p
    }

    /// Put `port` into the calling thread's slot. A thread with no slot
    /// would get another port at each look, so a failure ends the process.
    private func keep(_ port: UInt32) {
        let s = UnsafeMutablePointer<Slot>.allocate(capacity: 1)
        unsafe s.initialize(to: Slot(port: port, state: state))
        let rc = unsafe pthread_setspecific(key, s)
        precondition(rc == 0, "pthread_setspecific failed: \(rc)")
    }

    /// The slot's destructor, on the thread that ends: a joiner returns
    /// after it. A destructor of another slot that asks for the port after
    /// this one is given a new port, whose entry goes the same way within
    /// the system's rounds of destructors (four in glibc). One given in the
    /// last round, after this slot's turn, is left: its entry stays, and can
    /// later name a `pthread_t` that is another thread's. No key of Kajo's
    /// has such a destructor.
    private static func threadEnds(_ slot: UnsafeMutableRawPointer?) {
        guard let s = unsafe slot?.assumingMemoryBound(to: Slot.self) else { return }
        let port = unsafe s.pointee.port
        unsafe s.pointee.state.withLock { _ = $0.entries.removeValue(forKey: port) }
        unsafe s.deinitialize(count: 1)
        unsafe s.deallocate()
    }

    /// The entry of the thread `port` was given to, while that thread lives;
    /// nil for any other number.
    func entry(_ port: UInt32) -> PortEntry? {
        unsafe state.withLock { s in s.entries[port].flatMap { $0 == .unmade ? nil : $0 } }
    }

    /// How many entries the table holds (tests).
    var count: Int { unsafe state.withLock { $0.entries.count } }

    // MARK: the broken variant `keyedByThread`

    /// `verify`: the caller is the thread itself, which tells an ended
    /// thread's entry by its clock.
    private func portByThread(_ e: PortEntry, verify: Bool) -> UInt32 {
        unsafe state.withLock { s in
            if let p = s.byThread[e.thread], !verify || s.entries[p]?.clock == e.clock { return p }
            let p = s.take(e)
            s.byThread[e.thread] = p
            return p
        }
    }

    /// What a joiner did after `pthread_join`, and a detacher after
    /// `pthread_detach`. Nothing but under the variant, and only the tests
    /// call it.
    func joined(_ thread: UInt) {
        if unsafe switches.keyedByThread { unsafe state.withLock { _ = $0.byThread.removeValue(forKey: thread) } }
    }
}
