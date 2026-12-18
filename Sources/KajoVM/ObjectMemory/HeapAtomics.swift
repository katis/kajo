import Synchronization

// The heap words' atomics (docs/modules/foundations.md, part 5): the one
// file of the core that binds raw memory to `Atomic` (`PlatformRuleTests`
// keeps it so). Every atomic access to a word of the heap, the entry table
// or the mark map goes through `atomicWord` or `atomicByte`; the accessors
// that use them (`ObjectMemory.stateWord`, `headerWord`, `load`, `store`,
// `storeChecked`, ..., `Scavenger.headerAtomic`, `scanWords`,
// `initializeObject`, `markAtomic`, `primSlowPeek`) name their ordering
// and why at their own declaration.
//
// The rule.
//
// 1. What Swift promises and what it does not. `Atomic<UInt64>` has the
//    size, stride and alignment of `UInt64`, and `Atomic<UInt8>` of
//    `UInt8` (`PlatformRuleTests.anAtomicIsLaidOutAsItsInteger`). No Swift
//    document says that memory bound to `UInt64` and used as plain
//    integers in one place may be used as `Atomic<UInt64>` in another;
//    Rust says it for `AtomicU64::from_ptr`, C for `_Atomic` objects
//    accessed through a plain pointer it does not either. What the core
//    relies on is what the compilers emit, and the gate checks that:
//    `just arc-check` compiles the probes below and asserts their
//    instructions (a plain `ldr` and `str` for relaxed, `ldapr` for
//    acquiring, `ldar` and `stlr` for seq_cst, `cas`/`casal` for the
//    compare-exchanges, `ldset`/`ldclr` for the bit operations, the
//    post-store check's `stlr` directly followed by `ldar`), and no call,
//    on the toolchain first on PATH and on Xcode's. A toolchain that
//    compiles one differently fails the gate before anything runs on it.
//    The iOS target has no LSE (the triple's base CPU): there the
//    read-modify-writes are `ldxr`/`stxr` loops and acquiring loads `ldar`
//    (foundations part 1, both toolchains); not checked by the gate, which
//    builds for the Mac.
//
// 2. Orderings, by accessor:
//    - Relaxed loads and stores of slots, state words, header words and
//      mark bytes (`load`, `store`, `stateWord`, `headerWord`,
//      `wordAtomic`, `setWordAtomic`, `loadAtomic`, `loadByte`,
//      `storeByte`, `markRelaxed`, `initializeObject`, `scanWords`): a
//      word another thread may write at the same time (the marker, the
//      relocator, a young collector) is read and written as an atomic for
//      ThreadSanitizer and for the C++ memory model, and on arm64 it is
//      the same `ldr`/`str`. Their ordering comes from elsewhere: the
//      address dependency on the state word just loaded (the relocation
//      model's RCU argument), and the stops.
//    - The post-store check (`storeChecked`, `storeByteChecked`): the
//      slot's store and the state word's reload are both seq_cst, each
//      on its own (docs/models/relocation.md: either weakened loses the
//      store); `storeSlot` and `storeByte(atState:)`, the slow path's
//      redo and the hazard primitive's stores, are seq_cst because a
//      barrier's seq_cst load follows them (the young-collection model).
//    - Calling C's copies of a byte argument (calling C, part 2, part 2;
//      `foreignCopyIn`, `foreignCopyBack`): in, relaxed word loads through
//      the state word just loaded (a body that moves is read whole from the
//      copy it left, kept until this worker's epoch passes); back, relaxed
//      word stores and seq_cst byte stores under a hazard slot held for the
//      loop, which keeps the relocator and the young collectors from moving
//      the body (no post-store check, as primitive 38's copy).
//    - The compare-exchanges on a state word (RELOCATING, the switch) and
//      on a header word (a young collector's claim) take the orderings
//      their protocols' models state, at their call sites.
//
// 3. Plain (non-atomic) accesses to the same memory happen only where no
//    other thread can reach the word at that time:
//    - with the world stopped: `setStateWord` and `setHeaderWord`
//      (ObjectMemory.swift), the full collector's slot fills
//      (Collector.swift), compaction's moves (Compaction.swift), the
//      snapshot's copy out (Snapshot.swift, under the save's stop), the
//      parallel scavenge's copies into its own to-space and its sweep
//      (Nursery/Scavenge.swift; each body claimed by one participant
//      first), the mark map's clears (`clearMarks`, the collector's);
//    - before the memory is published: the snapshot loader's copy in
//      (before any thread of the VM runs), a body being built by its
//      allocator, a frame's words on the stack of the Process running it
//      (Frames.swift's move; stacks are read by other threads only at a
//      stop or in a blocking region the owner entered first);
//    - byte bodies (`LongBytes.swift`'s polled fill and move, the String
//      primitives through `bytesBase`): no collector reads a byte body's
//      contents, and large objects never move.
//    - a run's byte body handed to C for a call's length (calling C, part
//      2, part 3, `foreignDirect`): C reads and writes it plainly; the
//      object is held by the call's root, a run is never young, relocated
//      or compacted, is freed only when nothing holds it (the root does),
//      and a `become:`, forward or reshape that names it is refused while C
//      holds it (calling C, part 3: no stop waits for a call any more;
//      docs/modules/ffi-leave-vm.md, the table of part 2).
//      Another Process that writes the same object meanwhile races with C
//      as two threads of a C program do.
//    - the native method-to-native table's lines (the native tier's core,
//      part 2): plain stores at a bind at start, before any worker runs
//      (`bindNative`); everywhere else they are atomics (the publisher's
//      releasing stores, the readers' acquiring loads in `nativeGroup`, the
//      unbind's relaxed stores in a stop), and generated code reads them
//      with plain loads it orders by address dependency
//      (docs/models/native-tier.md).
//    A new plain access to a slot, a state word, a header word or a mark
//    byte names its case here, in the same commit.
#if !KAJO_SEEDED
typealias HeapWordRef = UnsafeMutablePointer<Atomic<UInt64>>; typealias HeapByteRef = UnsafeMutablePointer<Atomic<UInt8>>
/// The word at `p` (8-byte aligned, inside the heap, the entry table or a side table) as an atomic.
@_transparent
func atomicWord(_ p: UnsafeMutableRawPointer) -> HeapWordRef {
    unsafe p.assumingMemoryBound(to: Atomic<UInt64>.self)
}

/// The byte at `p` as an atomic (byte bodies' checked stores, the mark map).
@_transparent
func atomicByte(_ p: UnsafeMutableRawPointer) -> HeapByteRef {
    unsafe p.assumingMemoryBound(to: Atomic<UInt8>.self)
}
#endif
// MARK: - probes

// One function per operation the core makes on a heap word, each through
// the accessors above, never called. `just arc-check` (scripts/
// check-hot-path-arc.sh) disassembles each in its `-enable-testing` build
// and asserts its instructions; a plain release build strips them.

@inline(never) func atomicProbeLoadRelaxed(_ p: UnsafeMutableRawPointer) -> UInt64 { unsafe atomicWord(p).pointee.load(ordering: .relaxed) }
@inline(never) func atomicProbeLoadAcquiring(_ p: UnsafeMutableRawPointer) -> UInt64 { unsafe atomicWord(p).pointee.load(ordering: .acquiring) }
@inline(never) func atomicProbeLoadSeqCst(_ p: UnsafeMutableRawPointer) -> UInt64 { unsafe atomicWord(p).pointee.load(ordering: .sequentiallyConsistent) }
@inline(never) func atomicProbeStoreRelaxed(_ p: UnsafeMutableRawPointer, _ v: UInt64) { unsafe atomicWord(p).pointee.store(v, ordering: .relaxed) }
@inline(never) func atomicProbeStoreReleasing(_ p: UnsafeMutableRawPointer, _ v: UInt64) { unsafe atomicWord(p).pointee.store(v, ordering: .releasing) }
@inline(never) func atomicProbeStoreSeqCst(_ p: UnsafeMutableRawPointer, _ v: UInt64) { unsafe atomicWord(p).pointee.store(v, ordering: .sequentiallyConsistent) }
@inline(never) func atomicProbeByteLoadRelaxed(_ p: UnsafeMutableRawPointer) -> UInt8 { unsafe atomicByte(p).pointee.load(ordering: .relaxed) }
@inline(never) func atomicProbeByteStoreRelaxed(_ p: UnsafeMutableRawPointer, _ v: UInt8) { unsafe atomicByte(p).pointee.store(v, ordering: .relaxed) }
@inline(never) func atomicProbeByteStoreSeqCst(_ p: UnsafeMutableRawPointer, _ v: UInt8) { unsafe atomicByte(p).pointee.store(v, ordering: .sequentiallyConsistent) }
@inline(never) func atomicProbeCASAcqRel(_ p: UnsafeMutableRawPointer, _ e: UInt64, _ v: UInt64) -> Bool {
    unsafe atomicWord(p).pointee.compareExchange(expected: e, desired: v, ordering: .acquiringAndReleasing).exchanged
}
@inline(never) func atomicProbeCASSeqCst(_ p: UnsafeMutableRawPointer, _ e: UInt64, _ v: UInt64) -> Bool {
    unsafe atomicWord(p).pointee.compareExchange(expected: e, desired: v, ordering: .sequentiallyConsistent).exchanged
}
@inline(never) func atomicProbeCASRelaxed(_ p: UnsafeMutableRawPointer, _ e: UInt64, _ v: UInt64) -> Bool {
    unsafe atomicWord(p).pointee.compareExchange(expected: e, desired: v, ordering: .relaxed).exchanged
}
@inline(never) func atomicProbeOrRelaxed(_ p: UnsafeMutableRawPointer, _ v: UInt64) -> UInt64 {
    unsafe atomicWord(p).pointee.bitwiseOr(v, ordering: .relaxed).oldValue
}
@inline(never) func atomicProbeAndRelaxed(_ p: UnsafeMutableRawPointer, _ v: UInt64) -> UInt64 {
    unsafe atomicWord(p).pointee.bitwiseAnd(v, ordering: .relaxed).oldValue
}
/// The post-store check's shape: a seq_cst store, then a seq_cst load of
/// another word.
@inline(never) func atomicProbePostStore(_ slot: UnsafeMutableRawPointer, _ state: UnsafeMutableRawPointer, _ v: UInt64) -> UInt64 {
    unsafe atomicWord(slot).pointee.store(v, ordering: .sequentiallyConsistent)
    return unsafe atomicWord(state).pointee.load(ordering: .sequentiallyConsistent)
}
#if KAJO_SEEDED

// The seeded build (docs/modules/seeded-scheduler.md, part 4): the same two
// bindings answer a reference that makes every non-relaxed operation on a
// heap word, and every compare-exchange, a scheduling point before the
// operation itself (open question 2). Relaxed loads and stores are not
// points. A thread outside any schedule (or a run with `atomicPoints`
// off) does the operation alone. Every operation runs seq_cst here: one
// thread runs at a time, and a stronger ordering adds no behaviour.

typealias HeapWordRef = SeededHeapWord; typealias HeapByteRef = SeededHeapByte

@_transparent
func atomicWord(_ p: UnsafeMutableRawPointer) -> HeapWordRef {
    unsafe SeededHeapWord(p: p.assumingMemoryBound(to: Atomic<UInt64>.self))
}

@_transparent
func atomicByte(_ p: UnsafeMutableRawPointer) -> HeapByteRef {
    unsafe SeededHeapByte(p: p.assumingMemoryBound(to: Atomic<UInt8>.self))
}

@unsafe struct SeededHeapWord {
    let p: UnsafeMutablePointer<Atomic<UInt64>>
    var pointee: SeededHeapWord { unsafe self }
    subscript(_ i: Int) -> SeededHeapWord { unsafe SeededHeapWord(p: p + i) }
    func load(ordering: AtomicLoadOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> UInt64 {
        if ordering != .relaxed { Seeded.atomicPoint(file, line) }
        return unsafe p.pointee.load(ordering: .sequentiallyConsistent)
    }
    func store(_ v: UInt64, ordering: AtomicStoreOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) {
        if ordering != .relaxed { Seeded.atomicPoint(file, line) }
        unsafe p.pointee.store(v, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt64, desired: UInt64, ordering: AtomicUpdateOrdering,
                         _ file: StaticString = #fileID, _ line: UInt = #line) -> (exchanged: Bool, original: UInt64) {
        Seeded.atomicPoint(file, line)
        return unsafe p.pointee.compareExchange(expected: expected, desired: desired, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt64, desired: UInt64, successOrdering: AtomicUpdateOrdering,
                         failureOrdering: AtomicLoadOrdering, _ file: StaticString = #fileID,
                         _ line: UInt = #line) -> (exchanged: Bool, original: UInt64) {
        Seeded.atomicPoint(file, line)
        return unsafe p.pointee.compareExchange(expected: expected, desired: desired, successOrdering: .sequentiallyConsistent,
                                                failureOrdering: .sequentiallyConsistent)
    }
    @discardableResult
    func bitwiseOr(_ v: UInt64, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
                   _ line: UInt = #line) -> (oldValue: UInt64, newValue: UInt64) {
        if ordering != .relaxed { Seeded.atomicPoint(file, line) }
        return unsafe p.pointee.bitwiseOr(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func bitwiseAnd(_ v: UInt64, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
                    _ line: UInt = #line) -> (oldValue: UInt64, newValue: UInt64) {
        if ordering != .relaxed { Seeded.atomicPoint(file, line) }
        return unsafe p.pointee.bitwiseAnd(v, ordering: .sequentiallyConsistent)
    }
}

@unsafe struct SeededHeapByte {
    let p: UnsafeMutablePointer<Atomic<UInt8>>
    var pointee: SeededHeapByte { unsafe self }
    func load(ordering: AtomicLoadOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> UInt8 {
        if ordering != .relaxed { Seeded.atomicPoint(file, line) }
        return unsafe p.pointee.load(ordering: .sequentiallyConsistent)
    }
    func store(_ v: UInt8, ordering: AtomicStoreOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) {
        if ordering != .relaxed { Seeded.atomicPoint(file, line) }
        unsafe p.pointee.store(v, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt8, desired: UInt8, ordering: AtomicUpdateOrdering,
                         _ file: StaticString = #fileID, _ line: UInt = #line) -> (exchanged: Bool, original: UInt8) {
        Seeded.atomicPoint(file, line)
        return unsafe p.pointee.compareExchange(expected: expected, desired: desired, ordering: .sequentiallyConsistent)
    }
}
#endif
