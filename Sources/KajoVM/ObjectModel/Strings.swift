import Synchronization


// The VM side of the one String (ADR 0009 section 8, kernel.md "String"):
// a String is a byte object of valid UTF-8, a Symbol an interned one.
// Positions are 1-based byte offsets valid only at scalar boundaries;
// there is no `at:put:` on a String or a Symbol (primitive 2 refuses them),
// so a String stays valid from its creation (validated or built from valid
// pieces) on. The primitives: byte comparison and equality, hashing,
// concatenation, decoding the scalar at an offset, boundary checks,
// counting scalars, copying a boundary-aligned range, encoding a
// Character into a byte buffer (a WriteStream's), interning, building a
// String from bytes (validating, or repairing with U+FFFD), byte access
// for the `utf8` view, substring search.

/// UTF-8 decoding of one scalar from `byte(i)`, `n` bytes in all. nil when
/// `i` is not the start of a well-formed scalar.
@inline(__always)
func decodeScalar(_ n: Int, _ i: Int, _ byte: (Int) -> UInt8) -> (scalar: UInt32, length: Int)? {
    guard i >= 0, i < n else { return nil }
    let b0 = byte(i)
    if b0 < 0x80 { return (UInt32(b0), 1) }
    let len: Int, min: UInt32
    var v: UInt32
    switch b0 {
    case 0xC2...0xDF: len = 2; v = UInt32(b0 & 0x1F); min = 0x80
    case 0xE0...0xEF: len = 3; v = UInt32(b0 & 0x0F); min = 0x800
    case 0xF0...0xF4: len = 4; v = UInt32(b0 & 0x07); min = 0x10000
    default: return nil
    }
    guard i + len <= n else { return nil }
    for k in 1..<len {
        let b = byte(i + k)
        guard b & 0xC0 == 0x80 else { return nil }
        v = v << 6 | UInt32(b & 0x3F)
    }
    guard v >= min, Oop.isScalar(UInt64(v)) else { return nil }
    return (v, len)
}

func encodeScalarBytes(_ v: UInt32) -> [UInt8] {
    switch v {
    case 0..<0x80: return [UInt8(v)]
    case 0x80..<0x800: return [UInt8(0xC0 | v >> 6), UInt8(0x80 | v & 0x3F)]
    case 0x800..<0x10000: return [UInt8(0xE0 | v >> 12), UInt8(0x80 | v >> 6 & 0x3F), UInt8(0x80 | v & 0x3F)]
    default: return [UInt8(0xF0 | v >> 18), UInt8(0x80 | v >> 12 & 0x3F), UInt8(0x80 | v >> 6 & 0x3F), UInt8(0x80 | v & 0x3F)]
    }
}

/// The bytes are well-formed UTF-8.
func isValidUTF8(_ b: [UInt8]) -> Bool {
    var i = 0
    while i < b.count {
        guard let (_, len) = decodeScalar(b.count, i, { b[$0] }) else { return false }
        i += len
    }
    return true
}

/// Each ill-formed sequence replaced by U+FFFD (the maximal-subpart rule,
/// as Swift's `String(decoding:as:)`).
func repairedUTF8(_ b: [UInt8]) -> [UInt8] {
    String(decoding: b, as: UTF8.self).utf8.map { $0 }
}

extension Machine {
    func isText(_ o: Oop) -> Bool {
        guard o.isObject else { return false }
        let c = om.classIndex(of: o)
        return (c == WellKnown.string || c == WellKnown.symbol) && om.isBytes(o)
    }

    /// Any byte object, text or not (primitives 121 and 122 since the
    /// collections-speed module: a ByteArray's equality and hash).
    @inline(__always)
    func isByteObject(_ o: Oop) -> Bool {
        o.isObject && om.isBytes(o)
    }

    /// A new String of `n` bytes, zeroed (the caller fills it with valid
    /// UTF-8 before anything else can see it). Module 10: past a block it
    /// is a large object; large bytes: up to `Header.maxByteLength`.
    @inline(__always)
    func newString(count n: Int) -> Oop {
        guard n <= Header.maxByteLength else { return .none }
        return allocateAny(WellKnown.string, count: n, bytes: true)
    }

    /// Copy `n` bytes of `src` from `i` into the fresh `dst` at `j`.
    @inline(__always)
    func copyBytes(_ src: Oop, _ i: Int, into dst: Oop, _ j: Int, _ n: Int) {
        var k = 0
        while k < n {
            om.storeByte(dst, j &+ k, om.loadByte(src, i &+ k))
            k &+= 1
        }
    }

    /// 0-based offset `i` is a scalar boundary of text `o` (the end counts).
    func isBoundary(_ o: Oop, _ i: Int) -> Bool {
        let n = Int(om.count(of: o))
        guard i >= 0, i <= n else { return false }
        if om.config.testSwitches.noBoundaryCheck { return true }
        return i == n || om.loadByte(o, i) & 0xC0 != 0x80
    }

    /// The bytes of `o` are well-formed UTF-8 (read in place).
    func isValidUTF8(_ o: Oop) -> Bool {
        let n = Int(om.count(of: o))
        var i = 0
        while i < n {
            guard let (_, len) = decodeScalar(n, i, { om.loadByte(o, $0) }) else { return false }
            i &+= len
        }
        return true
    }

    /// The Symbol with the bytes of text `o`, interned if new: the lookup
    /// reads the table without a lock and compares bytes in place; a miss
    /// makes the Symbol and inserts it under the intern lock, looked up
    /// again there, so two workers never intern the same bytes twice
    /// (`internSlow`; before this module, in a stop).
    func intern(_ o: Oop) -> Oop {
        if om.classIndex(of: o) == WellKnown.symbol { return o }
        let h = om.byteObjectHash(o)
        let found = om.symbolLookupSlot(unsafe state.pointee.symbolTable, hash: h) { om.sameBytes($0, o) }
        if found.symbol != .none {
            unsafe weakReadBarrier(state, found.bucket, found.slot, found.symbol)
            return found.symbol
        }
        return internSlow(o, h)
    }

    /// Symbol interning without a stop (docs/modules/symbol-interning.md,
    /// part 2; the model in docs/models/symbol-interning.md). The lock-free
    /// lookup missed. A bucket with no hole is grown first. Then under the
    /// intern lock, a critical section with no poll, stall or park in it:
    /// the bytes are looked up again (a hit goes through the keep-alive
    /// barrier), else the Symbol is made by the allocation fast path (a
    /// bump in this worker's old context, no poll), filled, pinned for good
    /// and made read-only, and stored into a hole of its bucket (a release
    /// fence, then the store's own seq_cst store and post-store check). When
    /// the fast path has no room the lock is let go and the Symbol is made
    /// whole outside it through `allocateOld` (a poll, the allocation
    /// stalls; `o` held), then the lock is taken again and the bytes looked
    /// up again; a Symbol made for nothing becomes a String nobody saw. Part
    /// 4: making the Symbol before the lock (the brief's candidate) made
    /// 137 000 Symbols for nothing a run when eight workers intern the same
    /// bytes at once. Answers `.none` (the primitive fails and the kernel
    /// reports it, as before) when the heap has no room, or the bucket is
    /// at `SymbolTable.maxBucket` with no hole after a collection (the
    /// known faults, item 2: `bucketAtLargest`).
    @inline(never)
    func internSlow(_ o: Oop, _ h: Int64) -> Oop {
        let vm = unsafe workerOf(state).pointee.vm
        let sw = unsafe vm.map { unsafe $0.pointee.config.testSwitches } ?? VMTestSwitches()
        let table = unsafe state.pointee.symbolTable
        let ctx = unsafe state.pointee.context
        let n = Int(om.count(of: o))
        var sym = Oop.none
        while true {
            if om.symbolSlot(table, hash: h) == nil {
                // A hint read without the lock; the growth checks under it.
                if sym != .none { discardSymbol(sym); sym = .none }
                switch unsafe growBucket(vm, table, h, keeping: o, max: sw.symbolBucketMax ?? SymbolTable.maxBucket) {
                case .grown: break
                case .noRoom: return .none
                case .atLargest:
                    if sw.symbolFullFailsAtOnce { return .none }
                    let round = beginAllocationRound(WellKnown.symbol)  // and ends an offer
                    guard let vm = unsafe vm, unsafe bucketAtLargest(vm, table, h, keeping: o) else { return .none }
                    // It waits as an allocation does, and `h` and `n` were
                    // read before it (Workers/StartOver.swift).
                    if mustStartOver(round) { return startOver() }
                }
                continue
            }
            let t0 = unsafe internLock(vm)
            if !sw.internNoSecondLookup {
                let f = om.symbolLookupSlot(table, hash: h) { om.sameBytes($0, o) }
                if f.symbol != .none {
                    if !sw.internNoKeepAlive { unsafe keepAliveRead(state, f.bucket, f.slot, f.symbol) }
                    unsafe internUnlock(vm, t0) { s in
                        if sym != .none { unsafe s.pointee.madeForNothing &+= 1 }
                        unsafe s.pointee.foundUnderLock &+= 1
                    }
                    if sym != .none { discardSymbol(sym) }
                    return f.symbol
                }
            }
            guard let (b, i) = om.symbolSlot(table, hash: h) else {
                // Filled since the hint: let go, grow, again.
                unsafe internUnlock(vm, t0) { unsafe $0.pointee.bucketFilled &+= 1 }
                continue
            }
            if sym == .none && n <= Header.maxBytes && !sw.internSlowAllocation {
                sym = om.tryAllocateAny(ctx, classIndex: WellKnown.symbol, count: n, isBytes: true, fill: nilObject)
                if sym != .none { makeWhole(sym, o, n, sw) }
            }
            if sym == .none {
                // No room in the fast path: let go and make it outside.
                unsafe internUnlock(vm, t0) { unsafe $0.pointee.slowAllocations &+= 1 }
                sym = checkedAnswer(allocateOld(WellKnown.symbol, count: n, bytes: true, keeping: o, softFailure: true))
                if sym == .none { return .none }
                makeWhole(sym, o, n, sw)
                continue
            }
            if sw.internPublishBeforeFill {
                store(b, i, sym, .symbolTable)
                if sw.internPauseUs > 0 { Sleep.microseconds(UInt32(truncatingIfNeeded: sw.internPauseUs)) }
                copyBytes(o, 0, into: sym, 0, n)
            } else {
                atomicMemoryFence(ordering: .releasing)
                store(b, i, sym, .symbolTable)
            }
            unsafe internUnlock(vm, t0) { unsafe $0.pointee.inserted &+= 1 }
            unsafe state.pointee.counters.symbolsInterned &+= 1
            return sym
        }
    }

    /// A Symbol just allocated, which no other thread can see: its bytes
    /// (not yet in the broken variant that publishes first), pinned for
    /// good, read-only.
    @inline(__always)
    private func makeWhole(_ sym: Oop, _ o: Oop, _ n: Int, _ sw: VMTestSwitches) {
        if !sw.internPublishBeforeFill { copyBytes(o, 0, into: sym, 0, n) }
        om.pinForGood(sym)
        om.setReadOnly(sym, true)
    }

    enum BucketGrowth { case grown, noRoom, atLargest }

    /// Replace the full bucket of hash `h` by one twice its size: allocated
    /// (old, nil) before the lock, filled and published under it if the
    /// table still names the bucket measured, thrown away otherwise. The
    /// copy reads weak slots and hands their Symbols on to a bucket born
    /// after any snapshot (the final mark never nils its slots): every read
    /// goes through the keep-alive barrier. False: no room, or the bucket
    /// is at its largest (`max`, `SymbolTable.maxBucket` but in a test).
    private func growBucket(_ vm: UnsafeMutablePointer<VMState>?, _ table: Oop, _ h: Int64, keeping o: Oop,
                            max: Int) -> BucketGrowth {
        let j = Int(truncatingIfNeeded: h) & (SymbolTable.buckets &- 1)
        let old = om.load(table, j)
        let k = old == nilObject ? 0 : Int(om.count(of: old))
        guard let size = SymbolTable.grownBucketSize(k, max: max) else { return .atLargest }
        let nb = checkedAnswer(allocateOld(WellKnown.weakArray, count: size, bytes: false, keeping: o, softFailure: true))
        if nb == .none { return .noRoom }
        let t0 = unsafe internLock(vm)
        if om.load(table, j) != old {
            unsafe internUnlock(vm, t0) { unsafe $0.pointee.growthRetries &+= 1 }
            return .grown
        }
        for x in 0..<k {
            let v = om.load(old, x)
            unsafe keepAliveRead(state, old, x, v)
            store(nb, x, v, .symbolTable)
        }
        atomicMemoryFence(ordering: .releasing)
        store(table, j, nb, .symbolTable)
        unsafe internUnlock(vm, t0) { unsafe $0.pointee.growths &+= 1 }
        return .grown
    }

    /// The known faults, item 2: the bucket of hash `h` is at its largest
    /// and has no hole. Its dead Symbols' weak slots become holes only when
    /// a collection has marked, and a Symbol is old at birth, so a program
    /// that interns and drops millions of them starts no cycle by itself
    /// (eight workers each interning a million failed every `asSymbol`
    /// after 4.0 million with `cycles=0` on 7ba9643). Outside the intern
    /// lock, nothing of the insert held but `o` (no Symbol made yet): a
    /// background worker stalls for the collector until the bucket has a
    /// hole (the allocation stalls' rule, resource `symbols`: it starts a
    /// cycle when none runs); a stall that a cycle justified, the main and
    /// the host worker, and a VM with no marker thread take one full
    /// collection, a counted fallback of cause `symbols`. True: look again
    /// (other workers may take the holes first: then the bucket is full
    /// again and this runs again, each time with progress made). False: the
    /// bucket had no hole in the stop right after a full collection, a
    /// table full of live Symbols, and the primitive fails as before.
    @inline(never)
    private func bucketAtLargest(_ vm: VMPointer, _ table: Oop, _ h: Int64, keeping o: Oop) -> Bool {
        let w = unsafe workerOf(state)
        unsafe beforeAllocationWait(w, WellKnown.symbol)
        let hole = { om.symbolSlot(table, hash: h) != nil }
        let outcome = unsafe stallForCollector(vm, w, .symbols, held: o, available: hole)
        if outcome == .available { return true }
        defer { if outcome == .justified { unsafe stallFallbackDone(vm, w) } }
        var stillFull = false
        unsafe stopWorld(vm, w, retry: true, keeping: [o]) { stop in
            if hole() {
                if let mk = unsafe vm.pointee.marking { unsafe mk.pointee.log.pointee.counters.fallbacksAvoided &+= 1 }
                return
            }
            unsafe noteFullCollection(vm, .symbols, requester: fallbackRequester(vm, w), worker: w.pointee.index)
            unsafe fullCollection(vm, stop)
            stillFull = !hole()
        }
        return !stillFull
    }

    /// Take the intern lock (none without a VM: one thread). Answers the
    /// time it was taken.
    @inline(__always)
    private func internLock(_ vm: UnsafeMutablePointer<VMState>?) -> UInt64 {
        guard let vm = unsafe vm else { return 0 }
        unsafe lockCounted(vm.pointee.internLock, vm, contended: .internContended, waitNs: .internWaitNs)
        return nanoseconds()
    }

    /// Count (under the lock) and let it go.
    @inline(__always)
    private func internUnlock(_ vm: UnsafeMutablePointer<VMState>?, _ t0: UInt64,
                              _ count: (UnsafeMutablePointer<InternState>) -> Void) {
        guard let vm = unsafe vm else { return }
        let s = unsafe vm.pointee.intern
        unsafe count(s)
        let dt = nanoseconds() &- t0
        unsafe s.pointee.holds &+= 1
        unsafe s.pointee.holdNs &+= dt
        if unsafe dt > s.pointee.longestHoldNs { unsafe s.pointee.longestHoldNs = dt }
        unsafe vm.pointee.internLock.unlock()
    }

    /// A Symbol made for nothing, which no other thread has seen and no
    /// poll has passed since it was made: it becomes a String (its header
    /// written by the allocating worker before the oop escapes), so no
    /// instance walk can ever answer a second Symbol of the same bytes.
    func discardSymbol(_ sym: Oop) {
        let h = unsafe om.headerAtomic(sym.raw)
        let w = unsafe h.pointee.load(ordering: .relaxed)
        unsafe h.pointee.store(w & ~Header.classMask | WellKnown.string, ordering: .relaxed)
    }

    /// A String of the bytes of `o` with each ill-formed sequence replaced by
    /// U+FFFD. Cold: through a Swift String.
    @inline(never)
    func repairedString(_ o: Oop) -> Oop {
        let fixed = repairedUTF8(om.bytes(of: o))
        let r = newString(count: fixed.count)
        if r == .none { return .none }
        for (i, b) in fixed.enumerated() { om.storeByte(r, i, b) }
        return r
    }
}

/// UTF-8 of scalar `v` into the bytes of `o` from 0-based `i` (room checked
/// by the caller): the byte count.
@inline(__always)
func encodeScalar(_ v: UInt32, into store: (Int, UInt8) -> Void) -> Int {
    switch v {
    case 0..<0x80:
        store(0, UInt8(v))
        return 1
    case 0x80..<0x800:
        store(0, UInt8(0xC0 | v >> 6)); store(1, UInt8(0x80 | v & 0x3F))
        return 2
    case 0x800..<0x10000:
        store(0, UInt8(0xE0 | v >> 12)); store(1, UInt8(0x80 | v >> 6 & 0x3F)); store(2, UInt8(0x80 | v & 0x3F))
        return 3
    default:
        store(0, UInt8(0xF0 | v >> 18)); store(1, UInt8(0x80 | v >> 12 & 0x3F)); store(2, UInt8(0x80 | v >> 6 & 0x3F))
        store(3, UInt8(0x80 | v & 0x3F))
        return 4
    }
}

@inline(__always)
func scalarByteCount(_ v: UInt32) -> Int { v < 0x80 ? 1 : v < 0x800 ? 2 : v < 0x10000 ? 3 : 4 }

/// Strings and bytes (primitives 120 to 136). No Swift arrays: every byte
/// is read and written in the heap (`just arc-check` checks this function
/// has no retain or release), except repairing invalid input and making a
/// new Symbol, which are out of line.
@inline(never)
func stringPrimitive(_ n: Int, _ m: Machine, _ c: PrimitiveCall) -> Oop {
    let om = m.om
    let r = c.receiver
    switch n {
    case 121:
        // Collections speed: any two byte objects (a ByteArray's `=` as a
        // String's); the kernel keeps the class check.
        guard c.argc == 1, m.isByteObject(r), m.isByteObject(c.arg0) else { return .none }
        // Large bytes: past a chunk, polled (`LongBytes.swift`).
        if Swift.min(om.count(of: r), om.count(of: c.arg0)) > UInt64(ByteWork.chunk) {
            return m.sameBytesLong(r, c.arg0).map { m.boolean($0) } ?? .none
        }
        return m.boolean(om.sameBytes(r, c.arg0))
    case 120:
        guard c.argc == 1, m.isText(r), m.isText(c.arg0) else { return .none }
        // Large bytes: past a chunk, polled (`LongBytes.swift`).
        let a = Int(om.count(of: r)), b = Int(om.count(of: c.arg0))
        if Swift.min(a, b) > ByteWork.chunk {
            return m.compareBytesLong(r, c.arg0).map { Oop(smallInteger: $0) } ?? .none
        }
        var i = 0
        while i < a && i < b {
            let x = om.loadByte(r, i), y = om.loadByte(c.arg0, i)
            if x != y { return Oop(smallInteger: x < y ? -1 : 1) }
            i &+= 1
        }
        return Oop(smallInteger: a < b ? -1 : a == b ? 0 : 1)
    case 122:
        // Collections speed: any byte object (a ByteArray's `hash`).
        guard c.argc == 0, m.isByteObject(r) else { return .none }
        if om.count(of: r) > UInt64(ByteWork.chunk) { return m.byteHashLong(r).map { Oop(smallInteger: $0) } ?? .none }
        return Oop(smallInteger: om.byteObjectHash(r))
    case 123:
        guard c.argc == 1, m.isText(r), m.isText(c.arg0) else { return .none }
        let a = Int(om.count(of: r)), b = Int(om.count(of: c.arg0))
        let s = m.newString(count: a + b)
        if s == .none { return .none }
        // The receiver's copy may poll, and `b` was read before it: the
        // argument is compared too, before it is copied.
        let argument = a > ByteWork.chunk ? BodySeen(om, c.arg0) : nil
        guard m.fillFresh(s, 0, from: r, 0, a) else { return .none }
        if let argument, !argument.holds(m, c.arg0), !m.startOverSwitches.argumentNotCompared {
            m.startOverAfterPoll(s, whole: true)
            return .none
        }
        guard m.fillFresh(s, a, from: c.arg0, 0, b) else { return .none }
        return s
    case 124, 136:
        guard c.argc == 1, m.isText(r), c.arg0.isSmallInteger else { return .none }
        let i = Int(truncatingIfNeeded: c.arg0.smallIntegerValue) &- 1
        let count = Int(om.count(of: r))
        guard let (v, len) = decodeScalar(count, i, { om.loadByte(r, $0) }) else {
            // Broken variant: an offset inside a scalar answers its
            // continuation byte as a Character.
            if om.config.testSwitches.noBoundaryCheck && i >= 0 && i < count {
                return n == 124 ? Oop(character: UInt32(om.loadByte(r, i))) : Oop(smallInteger: 1)
            }
            return .none
        }
        return n == 124 ? Oop(character: v) : Oop(smallInteger: Int64(len))
    case 125:
        guard c.argc == 1, m.isText(r), c.arg0.isSmallInteger else { return .none }
        return m.boolean(m.isBoundary(r, Int(truncatingIfNeeded: c.arg0.smallIntegerValue) &- 1))
    case 126:
        guard c.argc == 0, m.isText(r) else { return .none }
        if om.count(of: r) > UInt64(ByteWork.chunk) { return m.scalarCountLong(r).map { Oop(smallInteger: $0) } ?? .none }
        var k: Int64 = 0
        for i in 0..<Int(om.count(of: r)) where om.loadByte(r, i) & 0xC0 != 0x80 { k &+= 1 }
        return Oop(smallInteger: k)
    case 127:
        guard c.argc == 2, m.isText(r), c.arg0.isSmallInteger, c.arg1.isSmallInteger else { return .none }
        // [a, b) 0-based
        let a = Int(truncatingIfNeeded: c.arg0.smallIntegerValue) &- 1, b = Int(truncatingIfNeeded: c.arg1.smallIntegerValue)
        guard a >= 0, b >= a, b <= Int(om.count(of: r)), m.isBoundary(r, a), m.isBoundary(r, b) else { return .none }
        let s = m.newString(count: b - a)
        if s == .none { return .none }
        guard m.fillFresh(s, 0, from: r, a, b - a) else { return .none }
        return s
    case 128:
        // aByteArray encode: aCharacter at: offset -> bytes written
        guard c.argc == 2, r.isObject, om.classIndex(of: r) == WellKnown.byteArray, c.arg0.isCharacter, c.arg1.isSmallInteger
        else { return .none }
        let v = c.arg0.characterValue
        let i = Int(truncatingIfNeeded: c.arg1.smallIntegerValue) &- 1
        guard i >= 0, i + scalarByteCount(v) <= Int(om.count(of: r)) else { return .none }
        if om.isReadOnly(r) { return m.refuseReadOnly(r, at: c.arg1, value: c.arg0) }
        let st = unsafe m.state
        let k = encodeScalar(v) { j, b in unsafe checkedStoreByte(st, r, i &+ j, b) }
        return Oop(smallInteger: Int64(k))
    case 129:
        // Large bytes: no Symbol is long (its bytes would be hashed and
        // copied in a stop); the kernel reports the failure.
        guard c.argc == 0, m.isText(r), !om.header(r).isLongBytes else { return .none }
        return m.intern(r)
    case 130, 131:
        guard c.argc == 0, r.isObject, om.isBytes(r) else { return .none }
        let long = om.header(r).isLongBytes
        let valid = long ? m.isValidUTF8Long(r) : m.isValidUTF8(r)
        guard let valid else {
            // Changed in a poll of the check: nothing is made yet.
            m.startOverAfterPoll()
            return .none
        }
        if valid {
            // The check of a long one polls; the count is read after it.
            m.sizesReadFromHere()
            let count = Int(om.count(of: r))
            let s = m.newString(count: count)
            if s == .none { return .none }
            guard m.fillFresh(s, 0, from: r, 0, count) else { return .none }
            return s
        }
        // Large bytes: repairing goes through Swift arrays, unpolled: not
        // for a long object.
        return n == 131 && !long ? m.repairedString(r) : .none
    case 132:
        guard c.argc == 1, r.isObject, om.isBytes(r), c.arg0.isSmallInteger else { return .none }
        let i = c.arg0.smallIntegerValue
        guard i >= 1, i <= Int64(om.count(of: r)) else { return .none }
        return Oop(smallInteger: Int64(om.loadByte(r, Int(i - 1))))
    case 133:
        guard c.argc == 0, r.isObject, om.isBytes(r) else { return .none }
        return Oop(smallInteger: Int64(om.count(of: r)))
    case 134:
        guard c.argc == 2, m.isText(r), m.isText(c.arg0), c.arg1.isSmallInteger else { return .none }
        let start = Int(truncatingIfNeeded: c.arg1.smallIntegerValue) &- 1
        guard m.isBoundary(r, start) else { return .none }
        let hay = Int(om.count(of: r)), k = Int(om.count(of: c.arg0))
        if hay > ByteWork.chunk { return m.indexOfLong(r, c.arg0, from: start).map { Oop(smallInteger: $0) } ?? .none }
        var i = start
        while i + k <= hay {
            var j = 0
            while j < k && om.loadByte(r, i &+ j) == om.loadByte(c.arg0, j) { j &+= 1 }
            if j == k { return Oop(smallInteger: Int64(i + 1)) }
            i &+= 1
        }
        return Oop(smallInteger: 0)
    case 135:
        guard c.argc == 1, m.isText(c.arg0) else { return .none }
        if om.header(c.arg0).isLongBytes { return m.nilObject }  // no Symbol is long (129)
        let t = c.arg0
        let f = om.symbolLookupSlot(unsafe m.state.pointee.symbolTable, hash: om.byteObjectHash(t)) { om.sameBytes($0, t) }
        if f.symbol == .none { return m.nilObject }
        unsafe weakReadBarrier(m.state, f.bucket, f.slot, f.symbol)
        return f.symbol
    default:
        return .none
    }
}
