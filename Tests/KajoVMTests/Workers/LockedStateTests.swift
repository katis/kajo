// The lock type (docs/modules/foundations.md, part 6): `LockedState` keeps
// mutual exclusion under contention, and its condition wait hands the state
// back in. Under ThreadSanitizer the same tests must report nothing. The
// broken variant (the lock left out of `withLock`) is run by hand from a
// copy: `KAJO_BROKEN_LOCKED_STATE`, recorded in the doc.

import Synchronization
import Testing
@testable import KajoVM

/// What the threads share: the lock under test, the rounds, a start gate.
private struct Counting {
    var count = 0
    var ready = false
    var value = 0
}

private struct Shared {
    let locked: LockedState<Counting>
    let cond: PlatformCondition
    let rounds: Int
    let started: UnsafeMutablePointer<Atomic<Int>>
    let threads: Int
}

@Suite struct LockedStateTests {
    /// Eight threads, released together, each adding 1 a hundred thousand
    /// times through `withLock`: the count comes out exact.
    @Test func eightThreadsCountExactly() {
        let threads = 8, rounds = 100_000
        let started = UnsafeMutablePointer<Atomic<Int>>.allocate(capacity: 1)
        unsafe started.initialize(to: Atomic(0))
        let shared = UnsafeMutablePointer<Shared>.allocate(capacity: 1)
        unsafe shared.initialize(to: Shared(locked: LockedState.make(Counting()), cond: makeCond(), rounds: rounds,
                                            started: started, threads: threads))
        var made: [PlatformThread] = []
        for _ in 0..<threads {
            let (t, rc) = unsafe PlatformThread.create(priority: .userInitiated, arg: UnsafeMutableRawPointer(shared)) { arg in
                let s = unsafe arg.assumingMemoryBound(to: Shared.self).pointee
                // A gate: every thread starts adding only when all exist.
                unsafe s.started.pointee.wrappingAdd(1, ordering: .relaxed)
                while unsafe s.started.pointee.load(ordering: .relaxed) < s.threads { Sleep.yield() }
                for _ in 0..<s.rounds { unsafe s.locked.withLock { $0.count += 1 } }
                return nil
            }
            #expect(rc == 0)
            if let t = unsafe t { unsafe made.append(t) }
        }
        for t in unsafe made { unsafe t.join() }
        let count = unsafe shared.pointee.locked.withLock { $0.count }
        print("locked-state count=\(count) expected=\(threads * rounds)")
        #expect(count == threads * rounds)
        unsafe shared.pointee.locked.free()
        unsafe freeCond(shared.pointee.cond)
        unsafe shared.deallocate()
        unsafe started.deallocate()
    }

    /// A thread waits on the condition until the state says ready; the
    /// test thread sets it and the value under the lock and broadcasts; the
    /// waiter sees both.
    @Test func aWaitOnTheConditionSeesTheStateItWaitedFor() {
        let started = UnsafeMutablePointer<Atomic<Int>>.allocate(capacity: 1)
        unsafe started.initialize(to: Atomic(0))
        let shared = UnsafeMutablePointer<Shared>.allocate(capacity: 1)
        unsafe shared.initialize(to: Shared(locked: LockedState.make(Counting()), cond: makeCond(), rounds: 0,
                                            started: started, threads: 1))
        let (t, rc) = unsafe PlatformThread.create(priority: .userInitiated, arg: UnsafeMutableRawPointer(shared)) { arg in
            let s = unsafe arg.assumingMemoryBound(to: Shared.self).pointee
            let seen = unsafe s.locked.withLock(waitingOn: s.cond, until: { $0.ready }) { st -> Int in
                st.count = st.value + 1
                return st.value
            }
            unsafe s.started.pointee.store(seen, ordering: .releasing)
            return nil
        }
        #expect(rc == 0)
        unsafe shared.pointee.locked.withLock { st in
            st.value = 41
            st.ready = true
        }
        unsafe shared.pointee.cond.broadcast()
        if let t = unsafe t { unsafe t.join() }
        let (count, seen) = unsafe (shared.pointee.locked.withLock { $0.count }, started.pointee.load(ordering: .acquiring))
        print("locked-state wait seen=\(seen) count=\(count)")
        #expect(seen == 41 && count == 42)
        unsafe shared.pointee.locked.free()
        unsafe freeCond(shared.pointee.cond)
        unsafe shared.deallocate()
        unsafe started.deallocate()
    }
}
