// The port table (docs/modules/port-table-linux.md; docs/INVARIANTS.md,
// PLAT-5): a thread's port is its own for its life. The table's logic is
// one type on both systems (`Platform/PortTable.swift`), which only Linux's
// threads use, so these tests run it on the Mac too, each on a table of its
// own. Each rule runs beside the broken variant that breaks it: the table
// as it was (`keyedByThread`), found by `pthread_t`, with an entry taken out
// by the joiner after the join. The product's own `PlatformThread` is tested
// on both systems in `PlatformTests`.
//
// A thread is held at a semaphore, so the order is made and not waited for.
// "The same `pthread_t`" is the system's to give: rounds run until it does.
//
// The test's own waits have a ceiling (`reached`): one that runs out records
// how far the order got, lets the held threads go and ends the test. It
// joins no thread then and frees neither the thread's closure nor the table,
// which a blocked thread may still use. A held thread's wait for its turn
// has no bound: every way out of a test signals it. One hang is left: a
// thread blocked in the slot's destructor, after its last act here, holds
// its joiner.

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Foundation
import Synchronization
import Testing
@testable import KajoVM

private func threadBits(_ t: pthread_t) -> UInt {
    #if canImport(Darwin)
    UInt(bitPattern: t)
    #else
    UInt(t)
    #endif
}

/// Stands in for a thread's CPU clock: no two threads have one.
private let nextClock = Atomic<Int32>(1)

/// The ceiling of a wait for another thread, `eventually`'s in the tests of
/// threads that end: a wait takes microseconds, and minutes only when the
/// awaited thread is blocked.
let heldThreadBound = 120

/// Wait until another thread signals `s`. False, and an issue that says what
/// did not come, when it has not within the bound.
func reached(_ s: DispatchSemaphore, _ what: String, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
    if s.wait(timeout: .now() + .seconds(heldThreadBound)) == .success { return true }
    Issue.record("not within \(heldThreadBound) s: \(what)", sourceLocation: sourceLocation)
    return false
}

/// The ports a thread read of itself. Atomics: the test may read them while
/// the thread is blocked, and the thread sanitizer needs no lock or
/// semaphore to be seen (on Linux it does not see `Synchronization.Mutex`).
final class SeenPorts: Sendable {
    private let a = Atomic<UInt32>(0), b = Atomic<UInt32>(0)
    var first: UInt32 {
        get { a.load(ordering: .acquiring) }
        set { a.store(newValue, ordering: .releasing) }
    }
    var second: UInt32 {
        get { b.load(ordering: .acquiring) }
        set { b.store(newValue, ordering: .releasing) }
    }
}

/// A thread made through a table as `PlatformThread.create` makes one, and
/// joined with the raw `pthread_join`, as every joiner now does.
private final class TableThread: @unchecked Sendable {
    let clock = nextClock.wrappingAdd(1, ordering: .relaxed).newValue
    private(set) var thread: TestThread! = nil
    /// What the creator was answered.
    private(set) var port: UInt32 = 0
    /// Signalled as the thread's last act but the end.
    private let done = DispatchSemaphore(value: 0)
    var bits: UInt { threadBits(thread.tid!) }
    var entry: PortEntry { PortEntry(thread: bits, clock: clock) }

    /// `first` runs before the thread's first act at the table; `body` is
    /// given a look at the thread's own port; `made` runs in the creator
    /// between the making and its note.
    init(_ table: PortTable, first: @escaping () -> Void = {}, made: (TableThread) -> Void = { _ in },
         _ body: @escaping (_ look: () -> UInt32) -> Void) {
        let clock = self.clock, done = self.done
        port = unsafe table.create { p in
            thread = TestThread {
                let me = PortEntry(thread: threadBits(pthread_self()), clock: clock)
                first()
                unsafe table.begin(p, me)
                body { unsafe table.port(me) }
                done.signal()
            }
            made(self)
            return entry
        }
    }
    /// Never joined: what the thread uses is kept for good.
    func leave() { _ = Unmanaged.passRetained(self) }
    /// Joined, or left when it has not got to its end within the bound
    /// (`what` nil: no issue, for a caller that is not the test's thread).
    func join(_ what: String?, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
        let ended = what.map { reached(done, $0, sourceLocation: sourceLocation) }
            ?? (done.wait(timeout: .now() + .seconds(heldThreadBound)) == .success)
        if ended { thread.join() } else { leave() }
        return ended
    }
}

private let rounds = 100_000

/// `keyedByThread` or the product's table.
private func table(keyed: Bool) -> PortTable {
    var s = PortTableTestSwitches()
    s.keyedByThread = keyed
    return unsafe PortTable.make(s)
}

@Suite struct PortTableTests {
    /// Rule 1. A joiner is held between its `pthread_join` and what it did
    /// to the table after it; the next thread has the same `pthread_t` and
    /// reads its port before and after that second step.
    @Test(arguments: [false, true]) func aThreadKeepsItsPortWhenTheOneBeforeItIsJoinedLate(keyed: Bool) {
        let t = table(keyed: keyed)
        for round in 1...rounds {
            let a = TableThread(t) { _ = $0() }
            guard a.join("A reads its port and ends (round \(round))") else { return }
            let looked = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
            let seen = SeenPorts()
            let b = TableThread(t) { look in
                seen.first = look()
                looked.signal()
                go.wait()
                seen.second = look()
            }
            let firstLook = reached(looked, "A was joined; B's first look (round \(round))")
            if firstLook { unsafe t.joined(a.bits) }
            go.signal()
            guard firstLook else { return b.leave() }
            guard b.join("B looked once, A's late step was made; B's second look and end (round \(round))") else { return }
            if a.bits != b.bits { continue }
            let first = seen.first, second = seen.second
            print("port table late join: keyed=\(keyed) round=\(round) A=\(a.port) B first=\(first) second=\(second)")
            #expect(first != 0)
            if keyed {
                #expect(first != second, "the broken variant kept port \(first)")
            } else {
                #expect(first == second, "a live thread's port went from \(first) to \(second)")
            }
            return unsafe t.free()
        }
        Issue.record("no thread got the pthread_t of the one before it in \(rounds) rounds: nothing shown")
    }

    /// Rule 2, and rule 3 from the moment `create` returns. The thread
    /// before has ended, joined by a raw `pthread_join`, and the new one,
    /// with the same `pthread_t`, is held before its first act.
    @Test(arguments: [false, true]) func aCreatorIsAnsweredTheThreadsOwnPort(keyed: Bool) {
        let t = table(keyed: keyed)
        for round in 1...rounds {
            // What A read of itself: under the variant A's own creator may
            // have been answered the thread before A.
            let ofA = SeenPorts(), ofB = SeenPorts()
            let a = TableThread(t) { ofA.first = $0() }
            guard a.join("A reads its port and ends (round \(round))") else { return }
            let go = DispatchSemaphore(value: 0)
            let b = TableThread(t, first: { go.wait() }) { ofB.first = $0() }
            let entry = unsafe t.entry(b.port)
            go.signal()
            guard b.join("B was made and let go; its first act, its look and its end (round \(round))") else { return }
            if a.bits != b.bits { continue }
            let before = ofA.first, own = ofB.first
            print("port table creator: keyed=\(keyed) round=\(round) A=\(before) B's creator=\(b.port) B=\(own) "
                  + "entry=\(entry.map { "\($0.clock)" } ?? "none") B's clock=\(b.clock) A's=\(a.clock)")
            if keyed {
                #expect(b.port == before && own != b.port && entry?.clock == a.clock, "the broken variant answered B's own port")
            } else {
                #expect(b.port == own && own != before)
                #expect(entry == b.entry, "the port's entry when create returned")
            }
            return unsafe t.free()
        }
        Issue.record("no thread got the pthread_t of the one before it in \(rounds) rounds: nothing shown")
    }

    /// Rule 3: while a thread lives its port's entry is its own; after it
    /// has ended there is none, and the table holds nothing for it. A
    /// thread the table made, and one it did not, each joined raw.
    @Test(arguments: [false, true]) func aPortNamesItsThreadOrNothing(keyed: Bool) {
        let t = table(keyed: keyed)
        let made = 20
        var alive = 0, after = 0
        for i in 0..<made {
            let looked = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
            let seen = SeenPorts()
            let body = { (look: () -> UInt32) in
                seen.first = look()
                looked.signal()
                go.wait()
            }
            let me: PortEntry, join: () -> Bool, leave: () -> Void
            if i % 2 == 0 {
                let a = TableThread(t, body)
                me = a.entry
                join = { a.join("thread \(i), let go; its end") }
                leave = a.leave
            } else {
                let clock = nextClock.wrappingAdd(1, ordering: .relaxed).newValue
                let a = TestThread {
                    let me = PortEntry(thread: threadBits(pthread_self()), clock: clock)
                    body { unsafe t.port(me) }
                }
                me = PortEntry(thread: threadBits(a.tid!), clock: clock)
                // Nothing of the table is left for it to do but its end.
                join = { a.join(); return true }
                leave = { _ = Unmanaged.passRetained(a) }
            }
            guard reached(looked, "thread \(i) of \(made), \(i % 2 == 0 ? "made by the table" : "foreign"); its first look") else {
                go.signal()
                return leave()
            }
            if unsafe t.entry(seen.first) == me { alive += 1 }
            go.signal()
            guard join() else { return }
            if unsafe t.entry(seen.first) != nil { after += 1 }
        }
        let left = unsafe t.count
        print("port table entries: keyed=\(keyed) threads=\(made) own while alive=\(alive) named after the end=\(after) left=\(left)")
        #expect(alive == made)
        if keyed {
            #expect(after == made && left == made, "the broken variant took an entry out")
        } else {
            #expect(after == 0 && left == 0)
        }
        unsafe t.free()
    }

    /// Rule 3, the creator late: the thread has ended before its creator
    /// writes what it knows of it. The entry does not come back.
    @Test(arguments: [false, true]) func aCreatorDoesNotNoteAThreadThatHasEnded(broken: Bool) {
        var s = PortTableTestSwitches()
        s.notesAnEndedThread = broken
        let t = unsafe PortTable.make(s)
        let seen = SeenPorts()
        var joined = false
        let a = TableThread(t, made: { joined = $0.join("the thread was made; its look and its end, before its creator's note") }) {
            seen.first = $0()
        }
        guard joined else { return }
        let entry = unsafe t.entry(a.port), left = unsafe t.count, own = seen.first
        print("port table late creator: broken=\(broken) creator=\(a.port) own=\(own) entry=\(entry == nil ? "none" : "there") left=\(left)")
        #expect(a.port == own && own != 0)
        if broken {
            #expect(entry != nil && left == 1, "the broken variant left the entry out")
        } else {
            #expect(entry == nil && left == 0)
        }
        unsafe t.free()
    }

    /// A thread that could not be made leaves nothing, and its creator is
    /// answered 0.
    @Test func aThreadThatWasNotMadeHasNoPort() {
        let t = table(keyed: false)
        defer { unsafe t.free() }
        var given: UInt32 = 0
        let port = unsafe t.create { given = $0; return nil }
        #expect(given == 1 && port == 0)
        let left = unsafe t.count
        #expect(unsafe t.entry(given) == nil)
        #expect(left == 0)
    }

    /// Rule 4: a detached thread that still runs keeps its port and its
    /// entry; both go when it ends.
    @Test(arguments: [false, true]) func aDetachedThreadKeepsItsPortUntilItEnds(keyed: Bool) {
        let t = table(keyed: keyed)
        let looked = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
        let seen = SeenPorts()
        let a = TableThread(t) { look in
            seen.first = look()
            looked.signal()
            go.wait()
            seen.second = look()
            looked.signal()
            go.wait()
        }
        a.leave()
        // Both turns, on every way out: a signal too many holds nobody.
        defer { go.signal(); go.signal() }
        guard reached(looked, "the thread's first look") else { return }
        let me = a.entry
        pthread_detach(a.thread.tid!)
        unsafe t.joined(me.thread)
        go.signal()
        guard reached(looked, "the thread looked once and was detached; its second look") else { return }
        let first = seen.first, second = seen.second
        let entry = unsafe t.entry(first)
        print("port table detach: keyed=\(keyed) creator=\(a.port) first=\(first) second=\(second) entry=\(entry == me ? "its own" : "not its own")")
        #expect(a.port == first && first != 0)
        if keyed {
            // The variant's entries never go, so its end is not waited for;
            // the table is left.
            #expect(first != second, "the broken variant kept port \(first)")
            return
        }
        #expect(first == second, "a detached thread's port went from \(first) to \(second)")
        #expect(entry == me)
        // A port that changed is failure enough: its entry may never go, and
        // the wait below would only run to its ceiling.
        guard first == second, entry == me else { return }
        go.signal()
        let ended = eventually(Double(heldThreadBound), margin: "portTable.detachedEnd") { unsafe t.entry(first) == nil }
        let left = unsafe t.count
        #expect(ended && left == 0, "the entry of a detached thread that ended: \(left) left")
        if ended { unsafe t.free() }
    }

    /// Rule 5, with nothing held: threads that make and join threads side
    /// by side. Each thread made reads one port however often it looks, its
    /// creator was answered that port, no two threads had one, and nothing
    /// is left.
    @Test func portsAreGivenOnceWhileThreadsComeAndGo() {
        /// What one maker saw, its own until it is joined.
        final class Maker: @unchecked Sendable {
            var ports: [UInt32] = []
            var changed = 0, wrong = 0, stuck = false
            let done = DispatchSemaphore(value: 0)
            var thread: TestThread! = nil
        }
        let t = table(keyed: false)
        let each = 200
        let makers = (0..<8).map { _ in Maker() }
        for m in makers {
            m.thread = TestThread { [unowned m] in
                for _ in 0..<each where !m.stuck {
                    let seen = SeenPorts()
                    let a = TableThread(t) { look in
                        let own = look()
                        seen.first = own
                        // A look that differs, or the port again.
                        var other = own
                        for _ in 0..<100 { let p = look(); if p != own { other = p } }
                        seen.second = other
                    }
                    guard a.join(nil) else { m.stuck = true; break }
                    if seen.second != seen.first { m.changed += 1 }
                    if a.port != seen.first { m.wrong += 1 }
                    m.ports.append(seen.first)
                }
                m.done.signal()
            }
        }
        // Each is joined before a field of it is read. One that is not done
        // is kept for good, with the table.
        for (i, m) in makers.enumerated() {
            guard reached(m.done, "maker \(i) of \(makers.count), its \(each) threads made and joined") else {
                for m in makers { _ = Unmanaged.passRetained(m) }
                return
            }
            m.thread.join()
        }
        let stuck = makers.filter(\.stuck).count
        let ports = makers.flatMap(\.ports).sorted(), left = unsafe t.count
        let changed = makers.reduce(0) { $0 + $1.changed }, wrong = makers.reduce(0) { $0 + $1.wrong }
        print("port table churn: threads=\(ports.count) ports=\(ports.first ?? 0)...\(ports.last ?? 0) distinct=\(Set(ports).count) "
              + "changed=\(changed) creator wrong=\(wrong) left=\(left)")
        #expect(stuck == 0, "\(stuck) makers made a thread that did not end within \(heldThreadBound) s")
        #expect(ports == Array(1...UInt32(makers.count * each)))
        #expect(changed == 0 && wrong == 0 && left == 0)
        if stuck == 0 { unsafe t.free() }
    }
}
