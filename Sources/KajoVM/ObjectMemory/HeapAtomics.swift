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
//    A new plain access to a slot, a state word, a header word or a mark
//    byte names its case here, in the same commit.

/// The word at `p` (8-byte aligned, inside the heap, the entry table or a
/// side table) as an atomic.
@_transparent
func atomicWord(_ p: UnsafeMutableRawPointer) -> UnsafeMutablePointer<Atomic<UInt64>> {
    unsafe p.assumingMemoryBound(to: Atomic<UInt64>.self)
}

/// The byte at `p` as an atomic (byte bodies' checked stores, the mark map).
@_transparent
func atomicByte(_ p: UnsafeMutableRawPointer) -> UnsafeMutablePointer<Atomic<UInt8>> {
    unsafe p.assumingMemoryBound(to: Atomic<UInt8>.self)
}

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
