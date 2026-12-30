// The platform module's own types on both systems (docs/modules/linux.md,
// "Tests"): the mutex and the condition, the timed wait running out and
// being signalled, thread creation and join, the thread's port and its CPU
// time, the clock going forward, the double mapping (a store through one
// address read through the other), and SHA-256 (fixed vectors on both
// systems; the Swift form against CommonCrypto's `CC_SHA256` on the Mac).

#if canImport(CommonCrypto)
import CommonCrypto
#endif
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Dispatch
import Synchronization
import Testing
@testable import KajoVM

private struct Waiting {
    let m: PlatformMutex
    let c: PlatformCondition
    let flag: UnsafeMutablePointer<Atomic<Int>>
}

/// A `PlatformThread` that looks at its own port twice, each look and its
/// end after one turn. Its waits for a turn have no bound: a test gives all
/// three on every way out (`release`). The test's waits have `reached`'s
/// ceiling; after one that ran out nothing is joined, and this object, kept
/// for good from the start of the thread, is still there for it.
private final class HeldThread: @unchecked Sendable {
    let seen = SeenPorts()
    private let turns = DispatchSemaphore(value: 0), looked = DispatchSemaphore(value: 0)
    private let done = DispatchSemaphore(value: 0)

    func start() -> PlatformThread? {
        unsafe PlatformThread.create(priority: .utility, arg: Unmanaged.passRetained(self).toOpaque()) { arg in
            let me = unsafe Unmanaged<HeldThread>.fromOpaque(arg).takeUnretainedValue()
            me.turns.wait()
            me.seen.first = ThisThread.port()
            me.looked.signal()
            me.turns.wait()
            me.seen.second = ThisThread.port()
            me.looked.signal()
            me.turns.wait()
            me.done.signal()
            return nil
        }.0
    }
    /// One turn, and the wait for the look it lets the thread make.
    func look(_ what: String, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
        turns.signal()
        return reached(looked, what, sourceLocation: sourceLocation)
    }
    /// Every turn there can be: a signal too many holds nobody.
    func release() { for _ in 0..<3 { turns.signal() } }
    /// Let go and got to its end, so that a join does not block.
    func ends(_ what: String, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
        release()
        return reached(done, what, sourceLocation: sourceLocation)
    }
}

@Suite struct PlatformTests {
    /// The clock goes forward, ticks convert to nanoseconds and back, and
    /// the thread's CPU time grows while it spins.
    @Test func theClockGoesForward() {
        let t0 = ticks(), n0 = nanoseconds(), c0 = Clock.threadCPUNs()
        var x: UInt64 = 0
        while Clock.threadCPUNs() &- c0 < 5_000_000 { x &+= 1 }
        let t1 = ticks(), n1 = nanoseconds()
        #expect(x > 0)
        #expect(t1 > t0 && n1 > n0)
        #expect(ticksToNs(t1 &- t0) >= 4_000_000, "ticks \(t1 &- t0) = \(ticksToNs(t1 &- t0)) ns")
        let ns: UInt64 = 123_456_789
        let back = ticksToNs(nsToTicks(ns))
        #expect(back <= ns && ns - back < 1000, "\(ns) ns -> \(nsToTicks(ns)) ticks -> \(back) ns")
        #expect(Clock.wallNs() > 1_700_000_000 * 1_000_000_000)
    }

    /// A timed wait with nobody to signal runs out; one that is signalled
    /// returns before its bound.
    @Test func aTimedWaitRunsOutAndIsSignalled() {
        let m = makeMutex(), c = makeCond()
        defer { unsafe freeMutex(m); unsafe freeCond(c) }
        // Runs out: 20 ms with nobody signalling.
        let a = Clock.uptimeNs()
        unsafe m.lock()
        unsafe c.wait(m, relativeNs: 20_000_000)
        unsafe m.unlock()
        let waited = Clock.uptimeNs() &- a
        #expect(waited >= 19_000_000, "a 20 ms timed wait returned after \(waited) ns")

        // Signalled: a thread sets the flag and signals; the wait's bound is
        // 120 s and the wait ends long before it.
        let flag = UnsafeMutablePointer<Atomic<Int>>.allocate(capacity: 1)
        unsafe flag.initialize(to: Atomic(0))
        defer { unsafe flag.deallocate() }
        let w = UnsafeMutablePointer<Waiting>.allocate(capacity: 1)
        unsafe w.initialize(to: Waiting(m: m, c: c, flag: flag))
        defer { unsafe w.deallocate() }
        let b = Clock.uptimeNs()
        let (t, rc) = unsafe PlatformThread.create(priority: .default, arg: UnsafeMutableRawPointer(w)) { arg in
            let s = unsafe arg.assumingMemoryBound(to: Waiting.self).pointee
            unsafe s.m.lock()
            unsafe s.flag.pointee.store(1, ordering: .relaxed)
            unsafe s.c.signal()
            unsafe s.m.unlock()
            return nil
        }
        #expect(rc == 0)
        unsafe m.lock()
        while unsafe flag.pointee.load(ordering: .relaxed) == 0 && Clock.uptimeNs() &- b < 120_000_000_000 {
            unsafe c.wait(m, relativeNs: 120_000_000_000)
        }
        unsafe m.unlock()
        let took = Clock.uptimeNs() &- b
        unsafe t?.join()
        #expect(unsafe flag.pointee.load(ordering: .relaxed) == 1)
        #expect(took < 60_000_000_000, "the signalled wait took \(took) ns")
    }

    /// Threads are made at a priority, answer it, have a port other threads
    /// read their CPU time by, and are joined.
    @Test func threadsAreMadeJoinedAndSampled() {
        let out = UnsafeMutablePointer<(port: UInt32, priority: UInt32, cpu: UInt64)>.allocate(capacity: 1)
        unsafe out.initialize(to: (0, 0, 0))
        defer { unsafe out.deallocate() }
        let (t, rc) = unsafe PlatformThread.create(priority: .utility, arg: UnsafeMutableRawPointer(out)) { arg in
            let o = unsafe arg.assumingMemoryBound(to: (port: UInt32, priority: UInt32, cpu: UInt64).self)
            let c0 = Clock.threadCPUNs()
            var x: UInt64 = 0
            while Clock.threadCPUNs() &- c0 < 20_000_000 { x &+= 1 }
            unsafe o.pointee = (ThisThread.port(), ThreadPriority.currentRaw(), x)
            return nil
        }
        #expect(rc == 0)
        let port = unsafe t?.port ?? 0
        #expect(port != 0)
        unsafe t?.join()
        #expect(unsafe out.pointee.port == port, "the thread's own port \(unsafe out.pointee.port), its creator's \(port)")
        #expect(unsafe out.pointee.priority == ThreadPriority.utility.rawValue)
        #expect(ThisThread.port() != 0 && ThisThread.port() != port)
        #expect(ThreadTelemetry.sample(port: ThisThread.port()) != nil)
    }

    /// PLAT-5 through the product's own threads: a thread that starts after
    /// one with the same `pthread_t` was joined raw reads one port, its
    /// creator was answered that port, and its CPU time is read by it while
    /// it lives. On Linux the port names nothing after the join; on the Mac
    /// the kernel may give the number again. Linux before 2026-12-30: the
    /// creator is answered the ended thread's port.
    @Test func aCreatorsPortIsTheThreadsOwnAfterARawJoin() throws {
        for round in 1...100_000 {
            let before = HeldThread()
            let a = unsafe try #require(before.start())
            guard before.ends("the thread before: two looks and its end (round \(round))") else { return }
            unsafe pthread_join(a.raw, nil)
            let held = HeldThread()
            let b = unsafe try #require(held.start())
            defer { held.release() }
            let answered = unsafe b.port, same = unsafe a.raw == b.raw
            guard held.look("the thread's first look (round \(round))") else { return }
            let alive = ThreadTelemetry.sample(port: answered)
            guard held.look("the thread's second look (round \(round))"),
                  held.ends("the thread's end after two looks (round \(round))") else { return }
            unsafe b.join()
            if !same { continue }
            let first = held.seen.first, second = held.seen.second
            let after = unsafe PlatformThread.fromPort(first) != nil || ThreadTelemetry.sample(port: first) != nil
            print("platform port raw join: round=\(round) before=\(before.seen.first) creator=\(answered) thread=\(first), \(second) "
                  + "sampled=\(alive != nil) named after the join=\(after)")
            #expect(first != 0 && answered == first && second == first)
            #expect(alive != nil)
            if onLinux { #expect(!after, "port \(first) names a thread after its thread was joined") }
            return
        }
        Issue.record("no thread got the pthread_t of the one before it in 100000 rounds: nothing shown")
    }

    #if !KAJO_SEEDED
    /// PLAT-5: a thread detached while it runs keeps its port, which reads
    /// its CPU time until it ends (the seeded build's detach joins).
    @Test func aDetachedThreadsPortStaysItsOwn() throws {
        let held = HeldThread()
        let t = unsafe try #require(held.start())
        defer { held.release() }
        let answered = unsafe t.port
        guard held.look("the thread's first look, before its detach") else { return }
        unsafe t.detach()
        guard held.look("the thread was detached; its second look") else { return }
        let first = held.seen.first, second = held.seen.second
        let alive = ThreadTelemetry.sample(port: first)
        print("platform port detach: creator=\(answered) thread=\(first), \(second) sampled=\(alive != nil)")
        #expect(first != 0 && answered == first && second == first)
        #expect(alive != nil)
        held.release()
        if onLinux {
            #expect(eventually(Double(heldThreadBound), margin: "platform.detachedEnd") { unsafe PlatformThread.fromPort(first) == nil },
                    "port \(first) names a thread after its detached thread ended")
        }
    }
    #endif

    /// The double mapping of ADR 0007: a word stored through the heap is
    /// read through its alias, and the other way round.
    @Test func theDoubleMappingAliases() throws {
        let bytes = 64 * 1024
        let (p, entry) = try unsafe VirtualMemory.reserveTwice(bytes)
        defer { unsafe VirtualMemory.releaseTwice(p, bytes, entry) }
        let alias = unsafe p + Int(VirtualMemory.aliasDistance)
        for off in [0, 8, 4096, 16_384, bytes - 8] {
            unsafe p.storeBytes(of: UInt64(0xA5A5_0000) &+ UInt64(off), toByteOffset: off, as: UInt64.self)
            #expect(unsafe alias.load(fromByteOffset: off, as: UInt64.self) == UInt64(0xA5A5_0000) &+ UInt64(off))
            unsafe alias.storeBytes(of: UInt64(off), toByteOffset: off, as: UInt64.self)
            #expect(unsafe p.load(fromByteOffset: off, as: UInt64.self) == UInt64(off))
        }
    }

    /// SHA-256 of the standard vectors (FIPS 180-4's examples and the
    /// empty input), by the Swift form and by `Digest`.
    @Test func sha256MatchesTheFixedVectors() {
        let vectors: [(String, String)] = [
            ("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
            ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
            ("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq",
             "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"),
            (String(repeating: "a", count: 1_000_000), "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"),
        ]
        for (input, want) in vectors {
            let hex = { (b: [UInt8]) in b.map { String($0, radix: 16).count == 1 ? "0" + String($0, radix: 16) : String($0, radix: 16) }.joined() }
            #expect(hex(SHA256.hash(Array(input.utf8))) == want, "length \(input.utf8.count)")
            #expect(hex(Digest.sha256(Array(input.utf8))) == want, "length \(input.utf8.count)")
        }
    }

    #if canImport(CommonCrypto)
    /// The Swift form against CommonCrypto on a thousand seeded inputs of
    /// lengths 0 to 999 (every padding case).
    @Test func sha256MatchesCommonCrypto() {
        var rng: UInt64 = 0x9E37_79B9_7F4A_7C15
        for n in 0..<1000 {
            var input = [UInt8](repeating: 0, count: n)
            for i in 0..<n {
                rng ^= rng << 13; rng ^= rng >> 7; rng ^= rng << 17
                input[i] = UInt8(truncatingIfNeeded: rng)
            }
            var cc = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
            input.withUnsafeBufferPointer { b in
                cc.withUnsafeMutableBufferPointer { o in _ = unsafe CC_SHA256(b.baseAddress, CC_LONG(b.count), o.baseAddress) }
            }
            #expect(SHA256.hash(input) == cc, "input \(n)")
        }
    }
    #endif
}
