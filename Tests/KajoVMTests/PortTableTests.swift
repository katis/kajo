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

/// A thread made through a table as `PlatformThread.create` makes one, and
/// joined with the raw `pthread_join`, as every joiner now does.
private final class TableThread: @unchecked Sendable {
    let clock = nextClock.wrappingAdd(1, ordering: .relaxed).newValue
    private(set) var thread: TestThread! = nil
    /// What the creator was answered.
    private(set) var port: UInt32 = 0
    var bits: UInt { threadBits(thread.tid!) }
    var entry: PortEntry { PortEntry(thread: bits, clock: clock) }

    /// `first` runs before the thread's first act at the table; `body` is
    /// given a look at the thread's own port; `made` runs in the creator
    /// between the making and its note.
    init(_ table: PortTable, first: @escaping () -> Void = {}, made: (TableThread) -> Void = { _ in },
         _ body: @escaping (_ look: () -> UInt32) -> Void) {
        let clock = self.clock
        port = unsafe table.create { p in
            thread = TestThread {
                let me = PortEntry(thread: threadBits(pthread_self()), clock: clock)
                first()
                unsafe table.begin(p, me)
                body { unsafe table.port(me) }
            }
            made(self)
            return entry
        }
    }
    func join() { thread.join() }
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
        defer { unsafe t.free() }
        for round in 1...rounds {
            let a = TableThread(t) { _ = $0() }
            a.join()
            let looked = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var first: UInt32 = 0, second: UInt32 = 0
            let b = TableThread(t) { look in
                first = look()
                looked.signal()
                go.wait()
                second = look()
            }
            looked.wait()
            unsafe t.joined(a.bits)
            go.signal()
            let same = a.bits == b.bits
            b.join()
            if !same { continue }
            print("port table late join: keyed=\(keyed) round=\(round) A=\(a.port) B first=\(first) second=\(second)")
            #expect(first != 0)
            if keyed {
                #expect(first != second, "the broken variant kept port \(first)")
            } else {
                #expect(first == second, "a live thread's port went from \(first) to \(second)")
            }
            return
        }
        Issue.record("no thread got the pthread_t of the one before it in \(rounds) rounds: nothing shown")
    }

    /// Rule 2, and rule 3 from the moment `create` returns. The thread
    /// before has ended, joined by a raw `pthread_join`, and the new one,
    /// with the same `pthread_t`, is held before its first act.
    @Test(arguments: [false, true]) func aCreatorIsAnsweredTheThreadsOwnPort(keyed: Bool) {
        let t = table(keyed: keyed)
        defer { unsafe t.free() }
        for round in 1...rounds {
            // What A read of itself: under the variant A's own creator may
            // have been answered the thread before A.
            nonisolated(unsafe) var before: UInt32 = 0, own: UInt32 = 0
            let a = TableThread(t) { before = $0() }
            a.join()
            let go = DispatchSemaphore(value: 0)
            let b = TableThread(t, first: { go.wait() }) { own = $0() }
            let entry = unsafe t.entry(b.port)
            let same = a.bits == b.bits
            go.signal()
            b.join()
            if !same { continue }
            print("port table creator: keyed=\(keyed) round=\(round) A=\(before) B's creator=\(b.port) B=\(own) "
                  + "entry=\(entry.map { "\($0.clock)" } ?? "none") B's clock=\(b.clock) A's=\(a.clock)")
            if keyed {
                #expect(b.port == before && own != b.port && entry?.clock == a.clock, "the broken variant answered B's own port")
            } else {
                #expect(b.port == own && own != before)
                #expect(entry == b.entry, "the port's entry when create returned")
            }
            return
        }
        Issue.record("no thread got the pthread_t of the one before it in \(rounds) rounds: nothing shown")
    }

    /// Rule 3: while a thread lives its port's entry is its own; after it
    /// has ended there is none, and the table holds nothing for it. A
    /// thread the table made, and one it did not, each joined raw.
    @Test(arguments: [false, true]) func aPortNamesItsThreadOrNothing(keyed: Bool) {
        let t = table(keyed: keyed)
        defer { unsafe t.free() }
        let made = 20
        var alive = 0, after = 0
        for i in 0..<made {
            let looked = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var port: UInt32 = 0
            nonisolated(unsafe) var me = PortEntry.unmade
            let body = { (look: () -> UInt32) in
                port = look()
                looked.signal()
                go.wait()
            }
            let join: () -> Void
            if i % 2 == 0 {
                let a = TableThread(t, body)
                me = a.entry
                join = a.join
            } else {
                let clock = nextClock.wrappingAdd(1, ordering: .relaxed).newValue
                let a = TestThread {
                    me = PortEntry(thread: threadBits(pthread_self()), clock: clock)
                    body { unsafe t.port(me) }
                }
                join = a.join
            }
            looked.wait()
            if unsafe t.entry(port) == me { alive += 1 }
            go.signal()
            join()
            if unsafe t.entry(port) != nil { after += 1 }
        }
        let left = unsafe t.count
        print("port table entries: keyed=\(keyed) threads=\(made) own while alive=\(alive) named after the end=\(after) left=\(left)")
        #expect(alive == made)
        if keyed {
            #expect(after == made && left == made, "the broken variant took an entry out")
        } else {
            #expect(after == 0 && left == 0)
        }
    }

    /// Rule 3, the creator late: the thread has ended before its creator
    /// writes what it knows of it. The entry does not come back.
    @Test(arguments: [false, true]) func aCreatorDoesNotNoteAThreadThatHasEnded(broken: Bool) {
        var s = PortTableTestSwitches()
        s.notesAnEndedThread = broken
        let t = unsafe PortTable.make(s)
        defer { unsafe t.free() }
        nonisolated(unsafe) var own: UInt32 = 0
        let a = TableThread(t, made: { $0.join() }) { own = $0() }
        let entry = unsafe t.entry(a.port), left = unsafe t.count
        print("port table late creator: broken=\(broken) creator=\(a.port) own=\(own) entry=\(entry == nil ? "none" : "there") left=\(left)")
        #expect(a.port == own && own != 0)
        if broken {
            #expect(entry != nil && left == 1, "the broken variant left the entry out")
        } else {
            #expect(entry == nil && left == 0)
        }
    }

    /// A thread that could not be made leaves nothing, and its creator is
    /// answered 0.
    @Test func aThreadThatWasNotMadeHasNoPort() {
        let t = table(keyed: false)
        defer { unsafe t.free() }
        nonisolated(unsafe) var given: UInt32 = 0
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
        nonisolated(unsafe) var first: UInt32 = 0, second: UInt32 = 0
        let a = TableThread(t) { look in
            first = look()
            looked.signal()
            go.wait()
            second = look()
            looked.signal()
            go.wait()
        }
        // Never joined, so its closure is kept for good.
        _ = Unmanaged.passRetained(a)
        looked.wait()
        let me = a.entry
        pthread_detach(a.thread.tid!)
        unsafe t.joined(me.thread)
        go.signal()
        looked.wait()
        let entry = unsafe t.entry(first)
        print("port table detach: keyed=\(keyed) creator=\(a.port) first=\(first) second=\(second) entry=\(entry == me ? "its own" : "not its own")")
        #expect(a.port == first && first != 0)
        if keyed {
            #expect(first != second, "the broken variant kept port \(first)")
            go.signal()  // the variant's entries never go; the table is left
        } else {
            #expect(first == second, "a detached thread's port went from \(first) to \(second)")
            #expect(entry == me)
            go.signal()
            let ended = eventually(120, margin: "portTable.detachedEnd") { unsafe t.entry(first) == nil }
            let left = unsafe t.count
            #expect(ended && left == 0, "the entry of a detached thread that ended: \(left) left")
            if ended { unsafe t.free() }
        }
    }

    /// Rule 5, with nothing held: threads that make and join threads side
    /// by side. Each thread made reads one port however often it looks, its
    /// creator was answered that port, no two threads had one, and nothing
    /// is left.
    @Test func portsAreGivenOnceWhileThreadsComeAndGo() {
        let t = table(keyed: false)
        defer { unsafe t.free() }
        let makers = 8, each = 200
        let changed = Atomic<Int>(0), wrong = Atomic<Int>(0), given = Mutex<[UInt32]>([])
        let ts = (0..<makers).map { _ in
            TestThread {
                for _ in 0..<each {
                    nonisolated(unsafe) var own: UInt32 = 0
                    let a = TableThread(t) { look in
                        own = look()
                        for _ in 0..<100 where look() != own { changed.wrappingAdd(1, ordering: .relaxed) }
                    }
                    a.join()
                    if a.port != own { wrong.wrappingAdd(1, ordering: .relaxed) }
                    given.withLock { $0.append(own) }
                }
            }
        }
        for m in ts { m.join() }
        let ports = given.withLock { $0 }.sorted(), left = unsafe t.count
        print("port table churn: threads=\(ports.count) ports=\(ports.first ?? 0)...\(ports.last ?? 0) distinct=\(Set(ports).count) "
              + "changed=\(changed.load(ordering: .relaxed)) creator wrong=\(wrong.load(ordering: .relaxed)) left=\(left)")
        #expect(ports == Array(1...UInt32(makers * each)))
        #expect(changed.load(ordering: .relaxed) == 0 && wrong.load(ordering: .relaxed) == 0 && left == 0)
    }
}
