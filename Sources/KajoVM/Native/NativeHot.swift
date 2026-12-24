import Synchronization

// The native tier, compiling in the process, part 3a (docs/modules/
// native-tier-compile.md, "Part 3a: what is hot, and the interpreter's
// entry"; the model: docs/models/native-tier.md, "Part 3a of the compiling
// module").
//
// What is hot. `kajo run|test --jit hot` asks for nothing at the bind. A
// worker asks for the methods it spends its time in, told two ways, and
// nothing of it is in the dispatch loop:
//
//   - ticks: at a budget check (`pollSlow`, every `pollEvery` polls, a
//     call the loop already makes), after everything it does and only when
//     the Process stays, the frame's method gets a tick when it has no line
//     (`jitBudgetCheck`). At `NativeJitConfig.ticks` ticks the worker asks.
//     A budget check comes every 1024 sends and backward jumps of both
//     engines, so a method is asked for after about 64 x 1024 of its own.
//   - calls: where native code leaves for a method with no code
//     (`nativeContinue`'s unbound answer), that method gets a call
//     (`jitCallOut`); at `NativeJitConfig.calls` the worker asks. A method
//     with no send and no loop is never the frame at a budget check (part
//     1's sampler had this fault), and this is where it is seen.
//
// The table. Each worker has its own: `nativeHotEntries` lines of
// (method, ticks, calls, asked), direct mapped by the method's oop, behind
// the worker's last field (`Worker.jit`), so that no offset the interpreter
// or a module reads moves. A key is a number: it is compared, never
// followed, so a stale key (a method that died and whose entry another
// method took) only miscounts. A collision replaces the line. `asked`
// marks what the worker asked for, so it asks once; two workers may still
// ask for one method, and a batch lowers a method once (`compileBatch`).
//
// A request from a worker (`jitAsk`) is an install's: a slot of the
// requests' weak list under `requestLock`, the queue, the wake, so a death
// clears it and a forward rewrites it while it waits (the model's
// `requestHasSlot`). Nothing on the poll's path allocates: the list's and
// the queue's arrays were given room for `nativeHotRequestRoom` requests at
// the bind, and a request that finds no room is refused and counted.
//
// The lock order. `requestLock` is a leaf: nothing is taken while it is
// held, and a holder never polls, parks, waits for a stop or compiles. A
// worker takes it in `jitAsk` holding no other lock (the end of
// `pollSlow`, after its own `schedLock` was let go; a native wrapper's
// `nativeContinue`). Stops take it inside the stop (the death pass, the
// forward), where no worker that could hold it runs. The lock of the
// compile thread's handed-over record (`NativePublisher.handed`) is a leaf
// too: the thread takes it outside the VM holding no lock, a host inside
// its stop or with none, each for one assignment or copy.
//
// The flush. A method bound while a worker holds it in its lookup cache
// stays interpreted for that worker until the cache is flushed, and the
// caches are flushed at pauses only. So every publication bumps
// `NativeUnitsShared.published`, and a worker whose copy is behind flushes
// its own caches at its next budget check (every `--jit` mode). Nobody
// writes another worker's cache.

/// The lines of a worker's table (direct mapped by method oop).
let nativeHotEntries = 512

/// Room in the requests' list and queue a worker's request may take
/// without an allocation (reserved at the bind with `--jit`).
let nativeHotRequestRoom = 16384

/// One line of a worker's table.
struct NativeHotEntry {
    var method: UInt64 = 0
    var ticks: UInt32 = 0
    var calls: UInt16 = 0
    var asked: UInt16 = 0
}

/// What a worker did of part 3a, by its own thread (summed for the run
/// line after the workers ended).
struct NativeJitWorkerCounters: Sendable, Equatable {
    /// Ticks taken, and requests they made.
    var ticks: UInt64 = 0
    var tickRequests: UInt64 = 0
    /// Calls counted where native code left for an unbound method, and the
    /// requests they made.
    var calls: UInt64 = 0
    var callRequests: UInt64 = 0
    /// Requests refused for want of room (no allocation on the poll's path).
    var refused: UInt64 = 0
    /// Budget checks that found a publication since the last and flushed
    /// the worker's caches.
    var flushes: UInt64 = 0
    /// The interpreter's entry (step 3): sends whose miss found a bound
    /// method, entries made, and entries declined by reason.
    var entryMisses: UInt64 = 0
    var entered: UInt64 = 0
    var declinedInNative: UInt64 = 0
    var declinedStepping: UInt64 = 0
    var declinedInterrupt: UInt64 = 0
    var declinedHost: UInt64 = 0
    var declinedNoResume: UInt64 = 0
    var declinedOther: UInt64 = 0
    /// The broken variants' own counts: entries decided inside native code
    /// (`jitEntryInsideNative`) and while the Process stepped
    /// (`jitEntryIgnoresStepping`); 0 but in their tests.
    var enteredInsideNative: UInt64 = 0
    var enteredWhileStepping: UInt64 = 0
    /// Interpreted activations of a bound block method (a closure's
    /// `value` in the interpreter enters nothing in this part), counted at
    /// budget checks whose frame is such a block (a sample, not a count of
    /// activations).
    var boundBlockTicks: UInt64 = 0
    /// A line taken over by another method (two methods on one line replace
    /// each other's counts), and ticks or calls counted on a line that had
    /// already asked for its method, which still had no code (a request
    /// queued, or refused, declined or dropped: a line asks once for good).
    /// Of `calls`, those counted at a primitive method with no code that
    /// native code sent to (`jitPrimCallOut`).
    var primCalls: UInt64 = 0
    var lineEvictions: UInt64 = 0
    var pastAsked: UInt64 = 0
    /// Part 3b: the entry at a block's `value` (`enterBoundBlock`): blocks
    /// entered, and interpreted activations of a block method that has code
    /// and that the entry left interpreted (declined but inside native code,
    /// where native code goes on in the block's code itself). Counted in the
    /// out-of-line part only.
    var blockEntered: UInt64 = 0
    var blockInterpreted: UInt64 = 0
    /// The first entry at a send, nanoseconds since the VM's start (0:
    /// none).
    var firstEntryNs: UInt64 = 0
}

/// A worker's own part 3a state (`Worker.jit`), written by its thread only
/// while it runs; read after it ended.
@unsafe struct NativeJitWorker {
    let hot: UnsafeMutablePointer<NativeHotEntry>
    /// `--jit hot`: ticks and calls are counted.
    let ticksOn: Bool
    let tickThreshold: UInt32
    let callThreshold: UInt16
    /// The entry at a send is on (step 3).
    let entryOn: Bool
    /// Inlined sends, part 1b: a request carries the worker's guesses.
    let guessOn: Bool
    /// Inlined sends, part 2, step 2: with the special sends native code
    /// makes (and inlining), the guesses name the selectors of the method's
    /// special sends too.
    var specialGuessOn = false
    /// The publications this worker's caches have seen.
    var published: UInt64 = 0
    /// Step 3: the bound method `lookupMiss` found for the send that is
    /// about to call `doesNotUnderstand`, and its selector (0: none).
    var pendingMethod: UInt64 = 0
    var pendingSelector: UInt64 = 0
    /// The VM's start, for `firstEntryNs`.
    var startNs: UInt64 = 0
    var counters = NativeJitWorkerCounters()
    /// Inlined sends, part 2, step 0 (docs/modules/inlined-sends.md): the
    /// calls into the VM by special selector, by instruction and by
    /// primitive, and their outcomes (`NativeSlowTally`; nil until
    /// `attachJit` allocates it).
    var slow: UnsafeMutablePointer<UInt64>? = nil
}

/// Inlined sends, part 2, step 0, item 1: the layout of a worker's tally of
/// its calls into the VM (`NativeJitWorker.slow`), counted in the wrappers
/// only, by the worker's own thread, never on a path native code runs
/// inline. Each key has three words: the answers "go on", a function and
/// nil (`nativeSlowOutcome`).
///
/// - `special`: VT_SPECIAL (`nativeSpecial`, the special sends whose inline
///   path did not apply, `k_block_fallback`'s too) by the special selector's
///   index and by its receiver: an object (0) or an immediate (1).
/// - `exec`: VT_EXEC (`nativeExec`) by the instruction's first byte.
/// - `prim`: the primitive helper (VT_PRIM, and VT_SEND_SLOW's primitive
///   methods) by the primitive's number (512 and up counted at 511).
enum NativeSlowTally {
    static let specials = 23
    static let special = 0
    static let exec = specials * 2 * 3
    static let prim = exec + 256 * 3
    static let prims = 512
    /// Inlined sends, part 4, step 1: the allocations' split (one word a
    /// key, counted before the VM runs the instruction or the primitive):
    /// `push_closure` by its home (none; the enclosing closure's; a Context
    /// the frame has; a Context to make) and by its copied count (0 to 7,
    /// 8 and more); closures with a value young in another nursery and the
    /// values; closures with no home and every value an immediate, old or
    /// young in this worker's nursery; `push_new_array` by size; primitives
    /// 3 and 4 by the class's kind (the six kinds, then refused before the
    /// kind), primitive 3's body bytes, and by class index (up to
    /// `allocClasses`).
    static let alloc = prim + prims * 3
    static let closureHome = alloc
    static let closureCopied = alloc + 4
    static let closureForeign = alloc + 13
    static let closureForeignValues = alloc + 14
    static let closureEligible = alloc + 15
    static let newArray = alloc + 16
    static let newArrayBuckets = [0, 1, 2, 3, 4, 8, 16, 32, 64, 128, 255]
    static let p3Kind = alloc + 28
    static let p4Kind = alloc + 36
    static let p3Bytes = alloc + 44
    static let p3ByteBuckets = [0, 64, 512, 8184, 32760]
    static let allocClasses = 8192
    static let p3Class = alloc + 50
    static let p4Class = p3Class + allocClasses
    static let words = p4Class + allocClasses
}

/// The outcome's word of a wrapper's answer: 0 "go on", 1 a function, 2 nil.
@inline(__always)
func nativeSlowOutcome(_ a: NativeAnswer) -> Int {
    guard let p = unsafe a else { return 2 }
    return unsafe p == nativeCont ? 0 : 1
}

/// The worker's tally, or nil: none without `--jit`, and none unless it
/// was asked for (`NativeJitConfig.tally`, `KAJO_JIT_TALLY=1`). The rule's
/// first block found the tally on every call cost about 3 ns a call into
/// the VM (`st-closures` 1.116 of the start with every switch off), so a
/// wrapper pays one test of this when it is off.
@inline(__always)
func nativeSlowTally(_ s: StatePointer) -> UnsafeMutablePointer<UInt64>? {
    guard let j = unsafe workerOf(s).pointee.jit else { return nil }
    return unsafe j.pointee.slow
}

/// Count one call into the VM at key `at` (a `NativeSlowTally` offset)
/// with its answer, in the tally `t`.
@inline(__always)
func nativeSlowCount(_ t: UnsafeMutablePointer<UInt64>, _ at: Int, _ a: NativeAnswer) {
    unsafe t[at &+ nativeSlowOutcome(a)] &+= 1
}

/// Inlined sends, part 2: the workers' `Worker.special` words summed.
func nativeSpecialTotals(_ vm: VMPointer) -> NativeSpecialWords {
    var w = NativeSpecialWords()
    for i in unsafe 0..<vm.pointee.workerCount {
        let s = unsafe vm.pointee.workers[i].pointee.special
        w.size &+= s.size; w.divMod &+= s.divMod; w.atPut &+= s.atPut; w.sends &+= s.sends
    }
    return w
}

/// Inlined sends, part 3: the workers' `Worker.part3` words summed.
func nativePart3Totals(_ vm: VMPointer) -> NativePart3Words {
    var w = NativePart3Words()
    for i in unsafe 0..<vm.pointee.workerCount {
        let s = unsafe vm.pointee.workers[i].pointee.part3
        w.byteAt &+= s.byteAt; w.slotAt &+= s.slotAt; w.byteSize &+= s.byteSize; w.bitAnd &+= s.bitAnd
        w.identityHash &+= s.identityHash; w.scalarAt &+= s.scalarAt; w.scalarSize &+= s.scalarSize; w.classOf &+= s.classOf
    }
    return w
}

/// Inlined sends, part 2: the run line's fields of the forms and the
/// special sends (`--jit`): the two switches, each form's answers, and the
/// special sends native code made.
func nativeSpecialReport(_ vm: VMPointer, _ jit: NativeJitConfig) -> [(String, String)] {
    let w = unsafe nativeSpecialTotals(vm)
    let part3 = unsafe nativePart3Report(vm, jit)
    return [("jitSpecialForms", jit.specialForms ? "1" : "0"), ("jitSpecialSends", jit.specialSends ? "1" : "0"),
            ("jitFormSize", "\(w.size)"), ("jitFormDivMod", "\(w.divMod)"), ("jitFormAtPut", "\(w.atPut)"),
            ("jitSpecialSendsMade", "\(w.sends)")] + part3
}

/// Inlined sends, part 3: the run line's fields of the part's switches and
/// each form's answers (`jitPrimForms` the switch, `jitPrimAnswers` their
/// sum, then by primitive).
func nativePart3Report(_ vm: VMPointer, _ jit: NativeJitConfig) -> [(String, String)] {
    let w = unsafe nativePart3Totals(vm)
    let part4 = unsafe nativePart4Report(vm, jit)
    return [("jitPrimForms", jit.primForms ? "1" : "0"), ("jitExecForms", jit.execForms ? "1" : "0"),
            ("jitExecClassOf", "\(w.classOf)"), ("jitPrimAnswers", "\(w.prims)"),
            ("jitPrimByteAt", "\(w.byteAt)"), ("jitPrimSlotAt", "\(w.slotAt)"), ("jitPrimByteSize", "\(w.byteSize)"),
            ("jitPrimBitAnd", "\(w.bitAnd)"), ("jitPrimIdentityHash", "\(w.identityHash)"),
            ("jitPrimScalarAt", "\(w.scalarAt)"), ("jitPrimScalarSize", "\(w.scalarSize)")] + part4
}

/// Part 4, tests only (`VM.youngAllocWords`): a worker's allocation words
/// and the entry its next allocation takes (0: none left).
struct YoungAllocWords: Equatable, Sendable {
    var top: UInt64, end: UInt64, fastLimit: UInt64, youngMark: UInt64
    var next: Int, count: Int
    var nextEntry: UInt64
}

/// Inlined sends, part 4: the workers' `Worker.part4` words summed.
func nativePart4Totals(_ vm: VMPointer) -> NativePart4Words {
    var w = NativePart4Words()
    for i in unsafe 0..<vm.pointee.workerCount {
        let s = unsafe vm.pointee.workers[i].pointee.part4
        w.closures &+= s.closures; w.basicNew &+= s.basicNew; w.basicNewSize &+= s.basicNewSize
    }
    return w
}

/// Inlined sends, part 4: the run line's fields of the part's two switches
/// and the forms' allocations.
func nativePart4Report(_ vm: VMPointer, _ jit: NativeJitConfig) -> [(String, String)] {
    let w = unsafe nativePart4Totals(vm)
    return [("jitAllocForms", jit.allocForms ? "1" : "0"), ("jitAllocPrims", jit.allocPrims ? "1" : "0"),
            ("jitAllocClosures", "\(w.closures)"), ("jitAllocBasicNew", "\(w.basicNew)"),
            ("jitAllocBasicNewSize", "\(w.basicNewSize)")]
}

/// The run line's three fields of the tally (after the workers ended):
/// `jitSlowSpecial` (`<mnemonic>.obj|imm`), `jitSlowExec` (`<mnemonic>`)
/// and `jitSlowPrim` (`p<n>`), each entry `name:calls/goOn/fn/nil`, by
/// calls, the largest first; `-` for none.
func nativeSlowReport(_ vm: VMPointer) -> [(String, String)] {
    var sum = [UInt64](repeating: 0, count: NativeSlowTally.words)
    var any = false
    for i in unsafe 0..<vm.pointee.workerCount where unsafe vm.pointee.workers[i].pointee.jit?.pointee.slow != nil { any = true }
    if !any { return [("jitSlowSpecial", "-"), ("jitSlowExec", "-"), ("jitSlowPrim", "-"), ("jitSlowAlloc", "-")] }
    for i in unsafe 0..<vm.pointee.workerCount {
        guard let j = unsafe vm.pointee.workers[i].pointee.jit, let t = unsafe j.pointee.slow else { continue }
        for k in 0..<NativeSlowTally.words { sum[k] &+= unsafe t[k] }
    }
    func entries(_ base: Int, _ n: Int, _ name: (Int) -> String) -> String {
        var e: [(String, UInt64, UInt64, UInt64, UInt64)] = []
        for k in 0..<n {
            let g = sum[base + 3 * k], f = sum[base + 3 * k + 1], z = sum[base + 3 * k + 2]
            let c = g &+ f &+ z
            if c > 0 { e.append((name(k), c, g, f, z)) }
        }
        e.sort { $0.1 > $1.1 || ($0.1 == $1.1 && $0.0 < $1.0) }
        return e.isEmpty ? "-" : e.map { "\($0.0):\($0.1)/\($0.2)/\($0.3)/\($0.4)" }.joined(separator: ",")
    }
    func op(_ b: Int) -> String { Opcode(rawValue: UInt8(b)).map { $0.mnemonic } ?? "op\(b)" }
    let add = Int(Opcode.add.rawValue)
    return [("jitSlowSpecial", entries(NativeSlowTally.special, NativeSlowTally.specials * 2) { k in
                "\(op(add + k / 2)).\(k % 2 == 0 ? "obj" : "imm")" }),
            ("jitSlowExec", entries(NativeSlowTally.exec, 256, op)),
            ("jitSlowPrim", entries(NativeSlowTally.prim, NativeSlowTally.prims) { "p\($0)" }),
            ("jitSlowAlloc", unsafe nativeAllocSplit(vm, sum))]
}

/// Inlined sends, part 4, step 1: the allocations' split of the tally as
/// one field (`NativeSlowTally.alloc`), `;`-separated parts of
/// `name:count` entries; the classes as `index:count`, the ten largest.
func nativeAllocSplit(_ vm: VMPointer, _ sum: [UInt64]) -> String {
    typealias T = NativeSlowTally
    func part(_ name: String, _ base: Int, _ names: [String]) -> String {
        name + "=" + names.enumerated().map { "\($0.element):\(sum[base + $0.offset])" }.joined(separator: ",")
    }
    func buckets(_ b: [Int]) -> [String] {
        var out: [String] = []
        var lo = 0
        for (i, hi) in b.enumerated() {
            out.append(lo == hi ? "\(hi)" : "\(lo)-\(hi)")
            lo = hi + 1
            if i == b.count - 1 { out.append(">\(hi)") }
        }
        return out
    }
    func classes(_ base: Int) -> String {
        var e: [(Int, UInt64)] = []
        for c in 0..<T.allocClasses where sum[base + c] > 0 { e.append((c, sum[base + c])) }
        e.sort { $0.1 > $1.1 }
        return e.prefix(10).map { "\($0.0):\($0.1)" }.joined(separator: ",")
    }
    let kinds = ["fixed", "variable", "bytes", "words16", "words32", "words64", "other", "refused"]
    return [part("closureHome", T.closureHome, ["none", "enclosing", "context", "make"]),
            part("closureCopied", T.closureCopied, ["0", "1", "2", "3", "4", "5", "6", "7", "8+"]),
            "closureForeign=\(sum[T.closureForeign]),values:\(sum[T.closureForeignValues])",
            "closureEligible=\(sum[T.closureEligible])",
            part("newArray", T.newArray, buckets(T.newArrayBuckets)),
            part("p3Kind", T.p3Kind, kinds), part("p4Kind", T.p4Kind, kinds),
            part("p3Bytes", T.p3Bytes, buckets(T.p3ByteBuckets)),
            "p3Class=" + classes(T.p3Class), "p4Class=" + classes(T.p4Class)].joined(separator: ";")
}

/// Attach a worker's part 3a state (`attachNative`, with `--jit`): its
/// table, and with the entry on a lookup cache of native code's own
/// (`Worker.nativeCache`, the facts' `W_CACHE`).
func attachJit(_ w: WorkerPointer, _ jit: NativeJitConfig) {
    let hot = UnsafeMutablePointer<NativeHotEntry>.allocate(capacity: nativeHotEntries)
    unsafe hot.initialize(repeating: NativeHotEntry(), count: nativeHotEntries)
    let j = UnsafeMutablePointer<NativeJitWorker>.allocate(capacity: 1)
    unsafe j.initialize(to: NativeJitWorker(hot: hot, ticksOn: jit.hot, tickThreshold: UInt32(jit.ticks),
                                            callThreshold: UInt16(jit.calls), entryOn: jit.entry, guessOn: jit.inline,
                                            startNs: nanoseconds()))
    if jit.tally {
        let slow = UnsafeMutablePointer<UInt64>.allocate(capacity: NativeSlowTally.words)
        unsafe slow.initialize(repeating: 0, count: NativeSlowTally.words)
        unsafe j.pointee.slow = slow
    }
    unsafe j.pointee.specialGuessOn = jit.inline && jit.specialSends
    unsafe w.pointee.jit = j
    if jit.entry {
        let cache = unsafe UnsafeMutablePointer<CacheEntry>.allocate(capacity: InterpreterState.cacheEntries)
        unsafe cache.initialize(repeating: CacheEntry(classIndex: 0, selector: 0, method: 0), count: InterpreterState.cacheEntries)
        unsafe w.pointee.nativeCache = cache
    }
}

/// Release what `attachJit` allocated (`Worker.destroy`).
func detachJit(_ w: WorkerPointer) {
    if let j = unsafe w.pointee.jit {
        unsafe j.pointee.hot.deallocate()
        unsafe j.pointee.slow?.deallocate()
        unsafe j.deinitialize(count: 1)
        unsafe j.deallocate()
        unsafe w.pointee.jit = nil
    }
    if let c = unsafe w.pointee.nativeCache, unsafe c != w.pointee.interp.cache {
        unsafe c.deallocate()
        unsafe w.pointee.nativeCache = w.pointee.interp.cache
    }
}

/// `pollSlow`'s part 3a, at a budget check after everything it did, the
/// Process staying on this worker (out of line; `--jit` only). The flush
/// after a publication, then a tick for the frame's method when it has no
/// line (`--jit hot`). The registers are saved.
@inline(never)
func jitBudgetCheck(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>) {
    let w = unsafe workerOf(s)
    guard let vm = unsafe w.pointee.vm, let b = unsafe vm.pointee.native else { return }
    let pub = unsafe b.pointee.shared.pointee.published.load(ordering: .relaxed)
    if unsafe pub != j.pointee.published {
        unsafe j.pointee.published = pub
        unsafe vm.count(.nativeJitPublicationsSeen)
        if unsafe !vm.pointee.config.nativeCompileSwitches.jitNoFlushAfterPublication {
            unsafe Machine(state: s).flushCache()
            unsafe j.pointee.counters.flushes &+= 1
        }
    }
    guard unsafe j.pointee.ticksOn, unsafe w.pointee.native.inNative == 0, unsafe s.pointee.regs.hdr > 0,
          unsafe !nativeStepping(s) else { return }
    let m = unsafe s.pointee.regs.method.raw
    guard m != 0, unsafe nativeGroup(b.pointee.table, m) == nil else {
        // A bound block method's frame here runs interpreted (a closure's
        // `value` from the interpreter enters nothing in this part).
        if m != 0, unsafe methodFlags(s.pointee.om, m) & MethodFlags.block != 0 { unsafe j.pointee.counters.boundBlockTicks &+= 1 }
        return
    }
    unsafe jitCount(s, vm, b, j, m, call: false)
}

/// `nativeContinue`'s part 3a (`--jit hot`): native code called method
/// `m`, which has no code (its frame above the native one; a return into an
/// unbound caller is not a call): a call counted (out of line).
@inline(never)
func jitCallOut(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>, _ m: UInt64) {
    let w = unsafe workerOf(s)
    guard let vm = unsafe w.pointee.vm, let b = unsafe vm.pointee.native, m != 0,
          unsafe nativeGroup(b.pointee.table, m) == nil else { return }
    unsafe jitCount(s, vm, b, j, m, call: true)
}

/// `nativeSendSlow`'s part 3a (`--jit hot`): native code sent to primitive
/// method `m`, which has no code, and runs its primitive in the VM
/// ("go on" at the send's resume point, so `nativeContinue`'s unbound
/// answer never sees it): a call counted, as `jitCallOut` counts one (out
/// of line).
@inline(never)
func jitPrimCallOut(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>, _ m: UInt64) {
    guard unsafe j.pointee.ticksOn else { return }
    let w = unsafe workerOf(s)
    guard let vm = unsafe w.pointee.vm, let b = unsafe vm.pointee.native,
          unsafe nativeGroup(b.pointee.table, m) == nil else { return }
    unsafe j.pointee.counters.primCalls &+= 1
    unsafe jitCount(s, vm, b, j, m, call: true)
}

/// A tick or a call for `m` in the worker's table; at its threshold, once,
/// a request.
@inline(__always)
private func jitCount(_ s: StatePointer, _ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ j: UnsafeMutablePointer<NativeJitWorker>,
                      _ m: UInt64, call: Bool) {
    let e = unsafe j.pointee.hot + Int(truncatingIfNeeded: (m &>> 4) & UInt64(nativeHotEntries &- 1))
    if unsafe e.pointee.method != m {
        if unsafe e.pointee.method != 0 { unsafe j.pointee.counters.lineEvictions &+= 1 }
        unsafe e.pointee = NativeHotEntry(method: m)
    }
    let reached: Bool
    if call {
        unsafe j.pointee.counters.calls &+= 1
        if unsafe e.pointee.calls < UInt16.max { unsafe e.pointee.calls &+= 1 }
        reached = unsafe e.pointee.calls >= j.pointee.callThreshold
    } else {
        unsafe j.pointee.counters.ticks &+= 1
        if unsafe e.pointee.ticks < UInt32.max { unsafe e.pointee.ticks &+= 1 }
        reached = unsafe e.pointee.ticks >= j.pointee.tickThreshold
    }
    guard reached else { return }
    guard unsafe e.pointee.asked == 0 else { unsafe j.pointee.counters.pastAsked &+= 1; return }
    unsafe e.pointee.asked = 1
    // Inlined sends, part 1b: the callees this worker's caches name for the
    // method's plain sends travel with the request.
    var g: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    var n = 0
    if unsafe j.pointee.guessOn {
        n = withUnsafeMutableBytes(of: &g) { unsafe jitGuesses(s, m, $0.baseAddress!.assumingMemoryBound(to: UInt64.self)) }
    }
    if withUnsafeBytes(of: &g, { unsafe jitAsk(vm, b, m, guesses: $0.baseAddress!.assumingMemoryBound(to: UInt64.self), count: n) }) {
        if call { unsafe j.pointee.counters.callRequests &+= 1 } else { unsafe j.pointee.counters.tickRequests &+= 1 }
    } else {
        unsafe j.pointee.counters.refused &+= 1
    }
}

/// A worker's request for method `m` (alive: its frame runs, or native code
/// just left for it): a slot of the weak list, the queue, the wake, under
/// `requestLock`, with no allocation (the room was reserved at the bind).
/// False when there is no room. The broken variant `jitRequestNoSlot`
/// queues the raw oop: no slot, so no stop clears or rewrites it. Inlined
/// sends, part 1b: `count` guesses at `guesses`, each a slot of its own.
func jitAsk(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ m: UInt64,
            guesses: UnsafePointer<UInt64>? = nil, count: Int = 0) -> Bool {
    let noSlot = unsafe vm.pointee.config.nativeCompileSwitches.jitRequestNoSlot
    let q = unsafe b.pointee.queue
    let g = noSlot ? 0 : count
    unsafe b.pointee.requestLock.lock()
    let room = unsafe q.pointee.list.free.count + (q.pointee.list.oops.capacity - q.pointee.list.oops.count)
    guard unsafe q.pointee.items.count < q.pointee.items.capacity, noSlot || room >= 1 + g else {
        unsafe b.pointee.requestLock.unlock()
        return false
    }
    let slot = unsafe noSlot ? -1 : q.pointee.list.take(m)
    var rq = NativeRequest(slot: slot, unit: -1, group: 0, atRunTime: true, raw: noSlot ? m : 0)
    if let guesses = unsafe guesses {
        for i in 0..<g { unsafe rq.setGuess(i, q.pointee.list.take(guesses[i])) }
    }
    if unsafe q.pointee.items.isEmpty { unsafe q.pointee.firstAt = nanoseconds() }
    unsafe q.pointee.items.append(rq)
    unsafe q.pointee.wake = true
    unsafe b.pointee.requestCond.signal()
    unsafe b.pointee.requestLock.unlock()
    return true
}

/// Inlined sends, part 1b (docs/modules/inlined-sends.md, "Candidates"):
/// the guesses for method `m`'s plain sends from this worker's two lookup
/// caches (the interpreter's and native code's, `cacheEntries` lines each,
/// one pass over each): for each of the method's first 16 distinct plain
/// send selectors, the method every line of that selector names when it is
/// exactly one (one class seen, or several that share the method); at most
/// four into `out`, never `m` itself. Read on the asking worker's thread,
/// inside the VM, before `requestLock`; no allocation (the poll's path).
/// The method's bytecodes and literal frame are pinned for good. Answers
/// how many.
@inline(never)
func jitGuesses(_ s: StatePointer, _ m: UInt64, _ out: UnsafeMutablePointer<UInt64>) -> Int {
    let om = unsafe s.pointee.om
    let mo = Oop(raw: m)
    guard om.isUsedReference(mo), om.classIndex(of: mo) == WellKnown.method else { return 0 }
    let code = om.load(mo, MethodLayout.bytecodes), lits = om.load(mo, MethodLayout.literals)
    guard code.isObject, lits.isObject else { return 0 }
    let n = Int(om.count(of: code)), nl = Int(om.count(of: lits))
    let p = unsafe om.bytesBase(code)
    let specials = unsafe workerOf(s).pointee.jit.map { unsafe $0.pointee.specialGuessOn } ?? false
    return withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 32) { buf -> Int in
        // 16 selectors, then the method each names (0 none yet, max many).
        let sel = buf.baseAddress!
        var k = 0, pc = 0
        while pc < n && k < 16 {
            guard let op = unsafe Opcode.decode(p[pc])?.base else { break }
            var len = op.length
            if op == .ext {
                guard pc + 2 < n, let nx = unsafe Opcode.decode(p[pc + 2])?.base else { break }
                len = 2 + nx.length
            } else if specials, op.rawValue >= Opcode.add.rawValue, op.rawValue <= Opcode.notNil.rawValue,
                      op != .identical, op != .notIdentical, op != .classOf, op != .isNil, op != .notNil {
                // Part 2, step 2: a special send's selector (the worker's
                // own copy of the image's table).
                let x = unsafe s.pointee.specialSelectors[Int(op.rawValue &- Opcode.add.rawValue)]
                var seen = false
                for j in 0..<k where unsafe sel[j] == x { seen = true }
                if !seen && x != 0 {
                    unsafe sel[k] = x
                    unsafe sel[16 + k] = 0
                    k += 1
                }
            } else if op == .send && pc + 2 < n {
                let lit = unsafe Int(p[pc + 1])
                if lit < nl {
                    let x = om.load(lits, lit).raw
                    var seen = false
                    for j in 0..<k where unsafe sel[j] == x { seen = true }
                    if !seen {
                        unsafe sel[k] = x
                        unsafe sel[16 + k] = 0
                        k += 1
                    }
                }
            }
            pc += max(len, 1)
        }
        guard k > 0 else { return 0 }
        func scan(_ cache: UnsafeMutablePointer<CacheEntry>) {
            // The count read in an expression that is unsafe on every
            // toolchain (the cache pointer beside it).
            let lines = unsafe (InterpreterState.cacheEntries, cache).0
            for line in 0..<lines {
                let e = unsafe cache[line]
                guard e.selector != 0, e.method != 0 else { continue }
                for j in 0..<k where unsafe sel[j] == e.selector {
                    let now = unsafe sel[16 + j]
                    if now == 0 { unsafe sel[16 + j] = e.method } else if now != e.method { unsafe sel[16 + j] = UInt64.max }
                }
            }
        }
        unsafe scan(s.pointee.cache)
        if let nc = unsafe workerOf(s).pointee.nativeCache, unsafe nc != s.pointee.cache { unsafe scan(nc) }
        var g = 0
        for j in 0..<k where g < 4 {
            let c = unsafe sel[16 + j]
            if c != 0 && c != UInt64.max && c != m {
                unsafe out[g] = c
                g += 1
            }
        }
        return g
    }
}

/// The run line's part 3a fields (`--jit`; after the workers ended, or in a
/// host stop), `c` the compile thread's record as it handed it over.
func nativeHotReport(_ vm: VMPointer, _ jit: NativeJitConfig, _ c: NativeCompileRecord) -> [(String, String)] {
    let t = unsafe nativeJitWorkerTotals(vm)
    let inline = unsafe nativeInlineReport(vm, jit, c)
    let slow = unsafe nativeSlowReport(vm) + nativeSpecialReport(vm, jit)
    func ms(_ ns: UInt64) -> String { String(Double(Int((Double(ns) / 1e5).rounded())) / 10) }
    let first = c.firstPublishedNs > c.startNs ? c.firstPublishedNs &- c.startNs : 0
    let declined = t.declinedInNative &+ t.declinedStepping &+ t.declinedInterrupt &+ t.declinedHost &+ t.declinedNoResume &+ t.declinedOther
    return [("jitTicks", "\(jit.hot ? jit.ticks : 0)"), ("jitCalls", "\(jit.hot ? jit.calls : 0)"),
            ("jitEntry", jit.entry ? "1" : "0"), ("jitGatherUs", "\(jit.gatherUs)"),
            ("jitTicksTaken", "\(t.ticks)"), ("jitTickRequests", "\(t.tickRequests)"),
            ("jitCallsTaken", "\(t.calls)"), ("jitPrimCallsTaken", "\(t.primCalls)"), ("jitCallRequests", "\(t.callRequests)"),
            ("jitRequestsRefused", "\(t.refused)"),
            ("jitDuplicates", "\(unsafe vm.pointee.counters[Counter.nativeJitDuplicates.rawValue].load(ordering: .relaxed))"),
            ("jitGatherWaits", "\(c.gatherWaits)"), ("jitFlushes", "\(t.flushes)"),
            ("jitEntryMisses", "\(t.entryMisses)"), ("jitEntered", "\(t.entered)"), ("jitEntryDeclined", "\(declined)"),
            ("jitDeclinedInNative", "\(t.declinedInNative)"), ("jitDeclinedStepping", "\(t.declinedStepping)"),
            ("jitDeclinedInterrupt", "\(t.declinedInterrupt)"), ("jitDeclinedHost", "\(t.declinedHost)"),
            ("jitDeclinedNoResume", "\(t.declinedNoResume)"), ("jitDeclinedOther", "\(t.declinedOther)"),
            ("jitBoundBlockTicks", "\(t.boundBlockTicks)"),
            ("jitBlockEntered", "\(t.blockEntered)"), ("jitBlockInterpreted", "\(t.blockInterpreted)"),
            ("jitLineEvictions", "\(t.lineEvictions)"), ("jitPastAsked", "\(t.pastAsked)"),
            ("jitToFirstPublishedMs", ms(first)), ("jitToFirstEntryMs", t.firstEntryNs == 0 ? "-" : ms(t.firstEntryNs))]
        + inline + slow
}

/// Inlined sends, part 1b: the run line's fields (`--jit`; after the
/// workers ended): inlining on, guesses read, sites compiled with a guess,
/// groups with inlined code, guesses not inlined by reason, inlined sends
/// run, sends at an inlined site that took the plain way, ways out by
/// cause.
func nativeInlineReport(_ vm: VMPointer, _ jit: NativeJitConfig, _ c: NativeCompileRecord) -> [(String, String)] {
    var ran: UInt64 = 0, plain: UInt64 = 0
    for i in unsafe 0..<vm.pointee.workerCount {
        unsafe ran &+= vm.pointee.workers[i].pointee.inlined.ran
        unsafe plain &+= vm.pointee.workers[i].pointee.inlined.plain
    }
    func v(_ k: Counter) -> String { "\(unsafe vm.pointee.counters[k.rawValue].load(ordering: .relaxed))" }
    let not = c.inlineNot.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")
    return [("jitBlocks", jit.blocksWithMethod ? "1" : "0"), ("jitBlocksAdded", "\(c.blocksAdded)"),
            ("jitInline", jit.inline ? "1" : "0"), ("jitInlineGuesses", "\(c.inlineGuesses)"),
            ("jitInlineSites", "\(c.inlineSites)"), ("jitInlineGroups", "\(c.inlineGroups)"),
            ("jitInlineNot", not.isEmpty ? "-" : not), ("jitInlined", "\(ran)"), ("jitInlinePlain", "\(plain)"),
            ("jitInlineOutRead", v(.nativeInlineOutRead)), ("jitInlineOutStore", v(.nativeInlineOutStore)),
            ("jitInlineOutBarriers", v(.nativeInlineOutBarriers)), ("jitInlineOutConflict", v(.nativeInlineOutConflict)),
            ("jitInlineOutRemember", v(.nativeInlineOutRemember)), ("jitInlineOutArith", v(.nativeInlineOutArith)),
            ("jitInlineOutJump", v(.nativeInlineOutJump))]
}

/// The workers' part 3a counters, summed (after the workers ended).
func nativeJitWorkerTotals(_ vm: VMPointer) -> NativeJitWorkerCounters {
    var t = NativeJitWorkerCounters()
    for i in unsafe 0..<vm.pointee.workerCount {
        guard let j = unsafe vm.pointee.workers[i].pointee.jit else { continue }
        let c = unsafe j.pointee.counters
        t.ticks &+= c.ticks; t.tickRequests &+= c.tickRequests; t.calls &+= c.calls; t.callRequests &+= c.callRequests
        t.refused &+= c.refused; t.flushes &+= c.flushes; t.entryMisses &+= c.entryMisses; t.entered &+= c.entered
        t.declinedInNative &+= c.declinedInNative; t.declinedStepping &+= c.declinedStepping
        t.declinedInterrupt &+= c.declinedInterrupt; t.declinedHost &+= c.declinedHost
        t.declinedNoResume &+= c.declinedNoResume; t.declinedOther &+= c.declinedOther
        t.boundBlockTicks &+= c.boundBlockTicks
        t.lineEvictions &+= c.lineEvictions; t.pastAsked &+= c.pastAsked; t.primCalls &+= c.primCalls
        t.blockEntered &+= c.blockEntered; t.blockInterpreted &+= c.blockInterpreted
        t.enteredInsideNative &+= c.enteredInsideNative; t.enteredWhileStepping &+= c.enteredWhileStepping
        if c.firstEntryNs != 0 && (t.firstEntryNs == 0 || c.firstEntryNs < t.firstEntryNs) { t.firstEntryNs = c.firstEntryNs }
    }
    return t
}

// MARK: - the interpreter's entry (step 3)
//
// Under `--jit` (every mode; `KAJO_JIT_ENTRY=0` off) the interpreter enters
// compiled code at a send to a bound method, through the lookup cache's
// miss (decision 97's form M2), with `interpret` itself unchanged:
//
//   - native code has a lookup cache of its own (`Worker.nativeCache`, the
//     facts' `W_CACHE`), so a bound method with no primitive never enters
//     the interpreter's cache and an interpreted send to it misses;
//   - the miss (`lookupMiss`, a call the loop already makes) finds the
//     method through native code's cache and, when it is bound and has no
//     primitive, leaves it in the worker's pending word and answers 0; the
//     send then calls `doesNotUnderstand` (the loop's other call), which
//     takes the pending method first (its selector compared) and enters it
//     (`enterBoundSend`): the VM's own `activate`, then the entry's checks,
//     then the loop leaves for the driver (`switchToNative`), which reads
//     the line again (`nativeResume`) and enters at pc 0 with the code
//     epoch stored and the early answer's token taken, as at a poll;
//   - inside native code's slow paths (a wrapper's `send`: `perform:`, a
//     special send's fallback, a super send) the miss answers the method
//     itself and the send activates it inline: `nativeContinue` then finds
//     its resume point at pc 0 (M2's one line against M);
//   - every other caller of the lookup (`isSelectorOf`, `markedSend`, the
//     handler lookup of `doesNotUnderstand`) calls `lookupPlain`, which
//     answers the method and never the pending 0.
//
// With the entry off (no `--jit`, or `KAJO_JIT_ENTRY=0`) `Worker.nativeCache`
// is the interpreter's cache, `Worker.jit` is nil or its `entryOn` false,
// and `lookupMiss` takes the path it took before part 3a after one test of
// the worker's `jit` word: the counters of the entry read 0 and a module
// bound at start makes the fixture's native sends.

/// The hook's kind in `enterBoundSend`, after the activation and before the
/// entry's checks (the registers saved), so that a test can run a stop that
/// unbinds the method there: the driver reads the line again.
let jitEntryHookKind: Int32 = 6

/// Part 3a: the interpreter's miss with the entry on (`lookupMiss`, out of
/// line): native code's cache, else the full lookup; a bound method with no
/// primitive is left pending and the answer is 0, or (inside native code)
/// the method itself; anything else fills the interpreter's cache.
@inline(never)
func lookupMissEntry(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>, _ cls: UInt64, _ sel: UInt64) -> UInt64 {
    let w = unsafe workerOf(s)
    let m = unsafe lookupNative(s, cls, sel)
    if m == 0 { return 0 }
    if let table = unsafe w.pointee.native.table, unsafe enterable(s, table, m) {
        unsafe j.pointee.counters.entryMisses &+= 1
        if unsafe w.pointee.native.inNative != 0
            && !(w.pointee.vm?.pointee.config.nativeCompileSwitches.jitEntryInsideNative ?? false) {
            // Inside a wrapper: the send activates it inline, and
            // `nativeContinue` finds its resume point at pc 0.
            unsafe j.pointee.counters.declinedInNative &+= 1
            return m
        }
        unsafe j.pointee.pendingMethod = m
        unsafe j.pointee.pendingSelector = sel
        return 0
    }
    unsafe fillInterp(s, cls, sel, m)
    return m
}

/// Part 3a: a lookup for a caller that is not the interpreter's send: the
/// method, never the entry's 0, and never a bound method in the
/// interpreter's cache while the entry is on.
@inline(never)
func lookupPlain(_ s: StatePointer, _ cls: UInt64, _ sel: UInt64) -> UInt64 {
    let w = unsafe workerOf(s)
    guard let j = unsafe w.pointee.jit, unsafe j.pointee.entryOn else { return unsafe lookupMiss(s, cls, sel) }
    let m = unsafe lookupNative(s, cls, sel)
    if m != 0, let table = unsafe w.pointee.native.table, unsafe !enterable(s, table, m) { unsafe fillInterp(s, cls, sel, m) }
    return m
}

/// Part 3a: native code's lookup (VT_LOOKUP, `nativeSendSlow`): the cache
/// `W_CACHE` names, which is the interpreter's own with the entry off.
@inline(never)
func lookupForNative(_ s: StatePointer, _ cls: UInt64, _ sel: UInt64) -> UInt64 {
    if let j = unsafe workerOf(s).pointee.jit, unsafe j.pointee.entryOn { return unsafe lookupNative(s, cls, sel) }
    return unsafe lookupMiss(s, cls, sel)
}

/// Part 3a: native code's own cache probed, else the full lookup filling
/// it (`W_CACHE`'s cache).
@inline(never)
func lookupNative(_ s: StatePointer, _ cls: UInt64, _ sel: UInt64) -> UInt64 {
    let nc = unsafe workerOf(s).pointee.nativeCache.unsafelyUnwrapped
    let e = unsafe nc + (Int(truncatingIfNeeded: (sel &>> 4) ^ cls) & (InterpreterState.cacheEntries &- 1))
    if unsafe e.pointee.classIndex == cls && e.pointee.selector == sel { return unsafe e.pointee.method }
    unsafe s.pointee.counters.cacheMisses &+= 1
    let m = unsafe lookupMethod(s.pointee.om, nilObject: s.pointee.nilObject, classIndex: cls, selector: Oop(raw: sel))
    if m == .none { return 0 }
    unsafe e.pointee = CacheEntry(classIndex: cls, selector: sel, method: m.raw)
    return m.raw
}

@inline(__always)
func fillInterp(_ s: StatePointer, _ cls: UInt64, _ sel: UInt64, _ m: UInt64) {
    let e = unsafe s.pointee.cache + (Int(truncatingIfNeeded: (sel &>> 4) ^ cls) & (InterpreterState.cacheEntries &- 1))
    unsafe e.pointee = CacheEntry(classIndex: cls, selector: sel, method: m)
}

/// Bound (a line) and no primitive.
@inline(__always)
func enterable(_ s: StatePointer, _ table: UnsafeMutableRawPointer, _ m: UInt64) -> Bool {
    let om = unsafe s.pointee.om
    return unsafe nativeGroup(table, m) != nil && om.loadAtomic(bodyOffset: om.stateWord(m), MethodLayout.primitive) == tagged(0)
}

/// Part 3a: `doesNotUnderstand`'s first step: the bound method the send's
/// miss left pending, entered when its selector is the send's; nil for the
/// ordinary `doesNotUnderstand:`.
@inline(never)
func jitTakePending(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>, _ pc: UnsafePointer<UInt8>,
                    _ sp: UnsafeMutablePointer<UInt64>, _ fp: UnsafeMutablePointer<UInt64>, _ hdr: UnsafeMutablePointer<UInt64>,
                    _ sel: UInt64, _ argc: Int, _ length: Int) -> Regs? {
    let m = unsafe j.pointee.pendingMethod
    unsafe j.pointee.pendingMethod = 0
    guard unsafe j.pointee.pendingSelector == sel else { return nil }
    return unsafe enterBoundSend(s, j, pc, sp, fp, hdr, m, argc, length)
}

/// Part 3a: activate the bound `method` for the send that ended at `pc`
/// with the VM's own `activate`, then leave for the driver when native code
/// may take the new frame. Each check has a reason, a counter and a test
/// (HotTests): the Process runs; the activation pushed the method's frame
/// at pc 0 (not the stack-overflow error); the worker is not inside native
/// code (a wrapper activates inline); the caller is not the host's frame
/// (the driver's rule; no send runs from the host's frame in a VM, a
/// Process's first activation being `invoke`); the Process does not step
/// (rule 11); no terminate or interrupt waits for this worker's next
/// budget check; `nativeResume` finds the line and a resume point at pc 0
/// with the traced depth. The driver then reads the line again and stores
/// the code epoch before it enters, as at a poll; the early answer's token
/// is the driver's too.
@inline(never)
func enterBoundSend(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>, _ pc: UnsafePointer<UInt8>,
                    _ sp: UnsafeMutablePointer<UInt64>, _ fp: UnsafeMutablePointer<UInt64>, _ hdr: UnsafeMutablePointer<UInt64>,
                    _ method: UInt64, _ argc: Int, _ length: Int) -> Regs {
    let w = unsafe workerOf(s)
    let om = unsafe s.pointee.om
    let out = unsafe activate(s, om, regsAt(s, pc, sp, fp, hdr), method, argc, length)
    let leave = unsafe UnsafePointer(s.pointee.leaveCode)
    guard unsafe s.pointee.exit == .running, unsafe out.pc != leave, unsafe out.pc == out.code,
          unsafe out.hdr != s.pointee.stackBase, unsafe out.hdr[Frame.method] == method else {
        unsafe j.pointee.counters.declinedOther &+= 1
        return out
    }
    let sw = unsafe w.pointee.vm.map { unsafe $0.pointee.config.nativeCompileSwitches } ?? NativeCompileTestSwitches()
    // A test's hook (nil but in that test): the registers saved, so it may
    // park the worker for a stop that unbinds the method.
    if let hook = unsafe w.pointee.nativeTier.wrapperHook, let f = unsafe hook.pointee.at {
        unsafe save(s, out.pc, out.sp, out.fp, out.hdr)
        unsafe f(hook.pointee.context, jitEntryHookKind, method)
        let r = unsafe restore(s)
        return unsafe enterDecide(s, j, w, r, hdr, sw, block: false)
    }
    return unsafe enterDecide(s, j, w, out, hdr, sw, block: false)
}

/// The entry's checks on the new frame `out` over the caller's header
/// `callerHdr` (above). `block`: the frame is a closure's (part 3b,
/// `enterBoundBlock`): its entries and the activations it leaves
/// interpreted are counted apart from the sends'.
@inline(__always)
private func enterDecide(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>, _ w: WorkerPointer, _ out: Regs,
                         _ callerHdr: UnsafeMutablePointer<UInt64>, _ sw: NativeCompileTestSwitches, block: Bool) -> Regs {
    if unsafe w.pointee.native.inNative != 0 {
        if !sw.jitEntryInsideNative {
            unsafe j.pointee.counters.declinedInNative &+= 1
            return out
        }
        // The broken variant: the entry decided inside a wrapper.
        unsafe j.pointee.counters.enteredInsideNative &+= 1
    }
    // Past this point a declined block stays interpreted.
    if block { unsafe j.pointee.counters.blockInterpreted &+= 1 }
    if unsafe callerHdr == s.pointee.stackBase {
        unsafe j.pointee.counters.declinedHost &+= 1
        return out
    }
    if unsafe nativeStepping(s) {
        if !sw.jitEntryIgnoresStepping {
            unsafe j.pointee.counters.declinedStepping &+= 1
            return out
        }
        // The broken variant: the entry decided while the Process steps
        // (the driver refuses it again: rule 11 is the driver's too).
        unsafe j.pointee.counters.enteredWhileStepping &+= 1
    }
    if let vm = unsafe w.pointee.vm, unsafe vm.shared(w.pointee.index).pointee.attention.load(ordering: .relaxed) != 0 {
        unsafe j.pointee.counters.declinedInterrupt &+= 1
        return out
    }
    guard unsafe nativeResume(s, out) != nil else {
        unsafe j.pointee.counters.declinedNoResume &+= 1
        return out
    }
    unsafe save(s, out.pc, out.sp, out.fp, out.hdr)
    unsafe w.pointee.native.switchToNative = true
    if block {
        unsafe j.pointee.counters.blockInterpreted &-= 1
        unsafe j.pointee.counters.blockEntered &+= 1
    } else {
        unsafe j.pointee.counters.entered &+= 1
    }
    if unsafe j.pointee.counters.firstEntryNs == 0 { unsafe j.pointee.counters.firstEntryNs = nanoseconds() &- j.pointee.startNs }
    return unsafe leaving(s, out)
}

// MARK: - the entry at a block's `value` (part 3b)
//
// A block's body is a method of its own, activated at its first bytecode by
// `activateClosure`, which the interpreter reaches only from out-of-line
// functions: `specialSend`'s `value`, `value:` and `value:value:` (through
// `specialFastPath`), `activationPrimitive` for primitives 80 to 83 and
// `valueWithArguments:` (84), and through either of them `stackOverflow`'s
// retry after a stack growth (its activation returns to them). Each of
// those calls `blockEntry` on what the activation answered: with the entry
// on, one load of `Worker.jit` and of its `entryOn`, then the out-of-line
// `enterBoundBlock`; with no `--jit` or `KAJO_JIT_ENTRY=0`, that one test and
// today's path. `interpret` is unchanged. The frame is a method's frame, so
// what decides the entry is the send's `enterDecide`: not inside native code,
// not stepping, no terminate or interrupt waiting, the method's line read
// after the activation (`nativeResume`); then the loop leaves for the driver,
// which reads the line again and enters at pc 0. The entry is the model's
// resume step taken from an interpreted activation, as the send's is
// (docs/models/native-tier.md, `entryRead`).

/// The hook's kind in `enterBoundBlock`, after the activation and before
/// the entry's checks (the registers saved), as `jitEntryHookKind`.
let jitBlockEntryHookKind: Int32 = 7

/// Part 3b: the entry's check after a closure's activation (`out`; also
/// any answer `activateClosure` gave, a stack overflow's error or a
/// leaving register set among them, which go back as they came).
@inline(__always)
func blockEntry(_ s: StatePointer, _ out: Regs) -> Regs {
    if let j = unsafe workerOf(s).pointee.jit, unsafe j.pointee.entryOn { return unsafe enterBoundBlock(s, j, out) }
    return out
}

/// Part 3b: the entry at a block's `value` (above): a closure's frame at pc
/// 0 whose method has a line is entered when `enterDecide` allows it. Any
/// other answer of the activation (an error, a leave, an unbound block)
/// goes back unchanged and is not counted.
@inline(never)
func enterBoundBlock(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>, _ out: Regs) -> Regs {
    let w = unsafe workerOf(s)
    let base = unsafe s.pointee.stackBase
    guard unsafe s.pointee.exit == .running, unsafe out.pc != UnsafePointer(s.pointee.leaveCode), unsafe out.pc == out.code,
          unsafe out.hdr != base, let table = unsafe w.pointee.native.table else { return out }
    let method = unsafe out.hdr[Frame.method]
    guard unsafe nativeGroup(table, method) != nil else { return out }
    let callerHdr = unsafe base + untagged(out.hdr[Frame.callerHdr])
    let sw = unsafe w.pointee.vm.map { unsafe $0.pointee.config.nativeCompileSwitches } ?? NativeCompileTestSwitches()
    // A test's hook (nil but in that test), as in `enterBoundSend`.
    if let hook = unsafe w.pointee.nativeTier.wrapperHook, let f = unsafe hook.pointee.at {
        unsafe save(s, out.pc, out.sp, out.fp, out.hdr)
        unsafe f(hook.pointee.context, jitBlockEntryHookKind, method)
        let r = unsafe restore(s)
        return unsafe enterDecide(s, j, w, r, callerHdr, sw, block: true)
    }
    return unsafe enterDecide(s, j, w, out, callerHdr, sw, block: true)
}

extension VM {
    /// Part 3a: the workers' counters, summed (read after they ended, or
    /// with the world stopped).
    var nativeJitWorkerCounters: NativeJitWorkerCounters { unsafe nativeJitWorkerTotals(state) }
    /// Part 3a, tests only: a worker's request for `m` (as `jitAsk` makes
    /// one), from the host's thread; false with no compile thread or no room.
    func jitAskForTest(_ m: Oop) -> Bool {
        guard let b = unsafe state.pointee.native, unsafe b.pointee.jit != nil else { return false }
        return unsafe jitAsk(state, b, m.raw)
    }
    /// Part 1b: the workers' inlined sends run and sends at an inlined site
    /// that took the plain way (read after they ended, or as a hint).
    var nativeInlined: NativeInlineWords {
        var w = NativeInlineWords()
        for i in unsafe 0..<state.pointee.workerCount {
            unsafe w.ran &+= state.pointee.workers[i].pointee.inlined.ran
            unsafe w.plain &+= state.pointee.workers[i].pointee.inlined.plain
        }
        return w
    }

    /// Inlined sends, part 2: the workers' special words summed (after
    /// they ended, or as a reading while they run).
    var nativeSpecialWords: NativeSpecialWords { unsafe nativeSpecialTotals(state) }
    var nativePart3Words: NativePart3Words { unsafe nativePart3Totals(state) }
    var nativePart4Words: NativePart4Words { unsafe nativePart4Totals(state) }
    /// Part 4, tests only: worker `i`'s young allocation words (`young` nil:
    /// nil). Read with no stop: the test drives the worker itself
    /// (`runOneSlice`) or the worker idles.
    func youngAllocWords(worker i: Int) -> YoungAllocWords? {
        guard let a = unsafe state.pointee.workers[i].pointee.interp.young else { return nil }
        return unsafe YoungAllocWords(top: a.pointee.top, end: a.pointee.end, fastLimit: a.pointee.fastLimit,
                                      youngMark: a.pointee.youngMark, next: a.pointee.stash.next, count: a.pointee.stash.count,
                                      nextEntry: a.pointee.stash.next < a.pointee.stash.count
                                        ? UInt64(a.pointee.stash.base.unsafelyUnwrapped[a.pointee.stash.next]) &<< 4 : 0)
    }
    /// Part 4, tests only: set worker `i`'s `end`, stash `count` or
    /// `fastLimit` (the edges of the allocation's three tests), on the
    /// test's thread while the worker does not run; the test puts them back.
    func setYoungAllocForTest(worker i: Int, end: UInt64? = nil, count: Int? = nil, fastLimit: UInt64? = nil) {
        guard let a = unsafe state.pointee.workers[i].pointee.interp.young else { return }
        if let end { unsafe a.pointee.end = end }
        if let count { unsafe a.pointee.stash.count = count }
        if let fastLimit { unsafe a.pointee.fastLimit = fastLimit }
    }

    /// Inlined sends, part 2, step 0: the workers' calls of VT_SPECIAL for
    /// the special selector `index` (both kinds of receiver, every outcome),
    /// read after the workers ended.
    func nativeSlowSpecialCalls(_ index: Int) -> UInt64 {
        var n: UInt64 = 0
        for i in unsafe 0..<state.pointee.workerCount {
            guard let j = unsafe state.pointee.workers[i].pointee.jit, let t = unsafe j.pointee.slow else { continue }
            for k in 0..<6 { n &+= unsafe t[NativeSlowTally.special &+ index &* 6 &+ k] }
        }
        return n
    }
    /// Inlined sends, part 3: the workers' calls of the primitive helper for
    /// the primitive `n`, and of VT_EXEC for the opcode byte `op` (every
    /// outcome), read after the workers ended.
    func nativeSlowPrimCalls(_ n: Int) -> UInt64 { nativeSlowSum(NativeSlowTally.prim &+ n &* 3) }
    func nativeSlowExecCalls(_ op: Int) -> UInt64 { nativeSlowSum(NativeSlowTally.exec &+ op &* 3) }
    /// Part 4, step 1, tests only: one word of the tally summed over the
    /// workers (`NativeSlowTally.alloc`'s keys).
    func nativeSlowWord(_ at: Int) -> UInt64 {
        var n: UInt64 = 0
        for i in unsafe 0..<state.pointee.workerCount {
            guard let j = unsafe state.pointee.workers[i].pointee.jit, let t = unsafe j.pointee.slow else { continue }
            n &+= unsafe t[at]
        }
        return n
    }
    private func nativeSlowSum(_ at: Int) -> UInt64 {
        var n: UInt64 = 0
        for i in unsafe 0..<state.pointee.workerCount {
            guard let j = unsafe state.pointee.workers[i].pointee.jit, let t = unsafe j.pointee.slow else { continue }
            for k in 0..<3 { n &+= unsafe t[at &+ k] }
        }
        return n
    }
    /// Part 1b, tests only: a request for `m` with `guesses` as its
    /// callees, as a worker's `jitCount` makes one.
    func jitAskForTest(_ m: Oop, guesses: [Oop]) -> Bool {
        guard let b = unsafe state.pointee.native, unsafe b.pointee.jit != nil else { return false }
        let g = Array(guesses.prefix(4).map(\.raw))
        return g.withUnsafeBufferPointer { unsafe jitAsk(state, b, m.raw, guesses: $0.baseAddress, count: g.count) }
    }
    /// Part 3a, tests only: whether `m` has a line now (read under a stop's
    /// guarantee by a test that has stopped its workers, or as a hint).
    func isNativeBound(_ m: Oop) -> Bool {
        guard let b = unsafe state.pointee.native else { return false }
        return unsafe nativeGroup(b.pointee.table, m.raw) != nil
    }
}

/// Part 3a: native code's own lookup cache cleared (`flushCache`, at every
/// pause and after a publication; out of line).
@inline(never)
func flushNativeCache(_ nc: UnsafeMutablePointer<CacheEntry>) {
    unsafe Bytes.set(nc, 0, InterpreterState.cacheEntries * MemoryLayout<CacheEntry>.stride)
}
