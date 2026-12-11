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
// forward), where no worker that could hold it runs.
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
    /// Interpreted activations of a bound block method (a closure's
    /// `value` in the interpreter enters nothing in this part), counted at
    /// budget checks whose frame is such a block (a sample, not a count of
    /// activations).
    var boundBlockTicks: UInt64 = 0
    /// The first entry at a send, nanoseconds since the VM's start (0:
    /// none).
    var firstEntryNs: UInt64 = 0
}

/// A worker's own part 3a state (`Worker.jit`), written by its thread only
/// while it runs; read after it ended.
struct NativeJitWorker {
    let hot: UnsafeMutablePointer<NativeHotEntry>
    /// `--jit hot`: ticks and calls are counted.
    let ticksOn: Bool
    let tickThreshold: UInt32
    let callThreshold: UInt16
    /// The entry at a send is on (step 3).
    let entryOn: Bool
    /// The publications this worker's caches have seen.
    var published: UInt64 = 0
    /// Step 3: the bound method `lookupMiss` found for the send that is
    /// about to call `doesNotUnderstand`, and its selector (0: none).
    var pendingMethod: UInt64 = 0
    var pendingSelector: UInt64 = 0
    /// The VM's start, for `firstEntryNs`.
    var startNs: UInt64 = 0
    var counters = NativeJitWorkerCounters()
}

/// Attach a worker's part 3a state (`attachNative`, with `--jit`): its
/// table, and with the entry on a lookup cache of native code's own
/// (`Worker.nativeCache`, the facts' `W_CACHE`).
func attachJit(_ w: WorkerPointer, _ jit: NativeJitConfig) {
    let hot = UnsafeMutablePointer<NativeHotEntry>.allocate(capacity: nativeHotEntries)
    unsafe hot.initialize(repeating: NativeHotEntry(), count: nativeHotEntries)
    let j = UnsafeMutablePointer<NativeJitWorker>.allocate(capacity: 1)
    unsafe j.initialize(to: NativeJitWorker(hot: hot, ticksOn: jit.hot, tickThreshold: UInt32(jit.ticks),
                                            callThreshold: UInt16(jit.calls), entryOn: jit.entry, startNs: nanoseconds()))
    unsafe w.pointee.jit = j
}

/// Release what `attachJit` allocated (`Worker.destroy`).
func detachJit(_ w: WorkerPointer) {
    if let j = unsafe w.pointee.jit {
        unsafe j.pointee.hot.deallocate()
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
        unsafe Machine(state: s).flushCache()
        unsafe j.pointee.counters.flushes &+= 1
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
    unsafe jitCount(vm, b, j, m, call: false)
}

/// `nativeContinue`'s part 3a (`--jit hot`): native code left for method
/// `m`'s frame, which has no code: a call counted (out of line).
@inline(never)
func jitCallOut(_ s: StatePointer, _ j: UnsafeMutablePointer<NativeJitWorker>, _ m: UInt64) {
    let w = unsafe workerOf(s)
    guard let vm = unsafe w.pointee.vm, let b = unsafe vm.pointee.native, m != 0,
          unsafe nativeGroup(b.pointee.table, m) == nil else { return }
    unsafe jitCount(vm, b, j, m, call: true)
}

/// A tick or a call for `m` in the worker's table; at its threshold, once,
/// a request.
@inline(__always)
private func jitCount(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ j: UnsafeMutablePointer<NativeJitWorker>,
                      _ m: UInt64, call: Bool) {
    let e = unsafe j.pointee.hot + Int(truncatingIfNeeded: (m &>> 4) & UInt64(nativeHotEntries &- 1))
    if unsafe e.pointee.method != m { unsafe e.pointee = NativeHotEntry(method: m) }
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
    guard reached, unsafe e.pointee.asked == 0 else { return }
    unsafe e.pointee.asked = 1
    if unsafe jitAsk(vm, b, m) {
        if call { unsafe j.pointee.counters.callRequests &+= 1 } else { unsafe j.pointee.counters.tickRequests &+= 1 }
    } else {
        unsafe j.pointee.counters.refused &+= 1
    }
}

/// A worker's request for method `m` (alive: its frame runs, or native code
/// just left for it): a slot of the weak list, the queue, the wake, under
/// `requestLock`, with no allocation (the room was reserved at the bind).
/// False when there is no room. The broken variant `jitRequestNoSlot`
/// queues the raw oop: no slot, so no stop clears or rewrites it.
func jitAsk(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ m: UInt64) -> Bool {
    let noSlot = unsafe vm.pointee.config.nativeCompileSwitches.jitRequestNoSlot
    let q = unsafe b.pointee.queue
    unsafe b.pointee.requestLock.lock()
    guard unsafe q.pointee.items.count < q.pointee.items.capacity,
          unsafe noSlot || !q.pointee.list.free.isEmpty || q.pointee.list.oops.count < q.pointee.list.oops.capacity else {
        unsafe b.pointee.requestLock.unlock()
        return false
    }
    let slot = unsafe noSlot ? -1 : q.pointee.list.take(m)
    if unsafe q.pointee.items.isEmpty { unsafe q.pointee.firstAt = nanoseconds() }
    unsafe q.pointee.items.append(NativeRequest(slot: slot, unit: -1, group: 0, atRunTime: true, raw: noSlot ? m : 0))
    unsafe q.pointee.wake = true
    unsafe b.pointee.requestCond.signal()
    unsafe b.pointee.requestLock.unlock()
    return true
}

/// The run line's part 3a fields (`--jit`; after the workers ended).
func nativeHotReport(_ vm: VMPointer, _ jit: NativeJitConfig, _ c: NativeCompileOwn) -> [(String, String)] {
    let t = unsafe nativeJitWorkerTotals(vm)
    func ms(_ ns: UInt64) -> String { String(Double(Int((Double(ns) / 1e5).rounded())) / 10) }
    let first = c.firstPublishedNs > c.startNs ? c.firstPublishedNs &- c.startNs : 0
    let declined = t.declinedInNative &+ t.declinedStepping &+ t.declinedInterrupt &+ t.declinedHost &+ t.declinedNoResume &+ t.declinedOther
    return [("jitTicks", "\(jit.hot ? jit.ticks : 0)"), ("jitCalls", "\(jit.hot ? jit.calls : 0)"),
            ("jitEntry", jit.entry ? "1" : "0"), ("jitGatherUs", "\(jit.gatherUs)"),
            ("jitTicksTaken", "\(t.ticks)"), ("jitTickRequests", "\(t.tickRequests)"),
            ("jitCallsTaken", "\(t.calls)"), ("jitCallRequests", "\(t.callRequests)"),
            ("jitRequestsRefused", "\(t.refused)"),
            ("jitDuplicates", "\(unsafe vm.pointee.counters[Counter.nativeJitDuplicates.rawValue].load(ordering: .relaxed))"),
            ("jitGatherWaits", "\(c.gatherWaits)"), ("jitFlushes", "\(t.flushes)"),
            ("jitEntryMisses", "\(t.entryMisses)"), ("jitEntered", "\(t.entered)"), ("jitEntryDeclined", "\(declined)"),
            ("jitDeclinedInNative", "\(t.declinedInNative)"), ("jitDeclinedStepping", "\(t.declinedStepping)"),
            ("jitDeclinedInterrupt", "\(t.declinedInterrupt)"), ("jitDeclinedHost", "\(t.declinedHost)"),
            ("jitDeclinedNoResume", "\(t.declinedNoResume)"), ("jitDeclinedOther", "\(t.declinedOther)"),
            ("jitBoundBlockTicks", "\(t.boundBlockTicks)"),
            ("jitToFirstPublishedMs", ms(first)), ("jitToFirstEntryMs", t.firstEntryNs == 0 ? "-" : ms(t.firstEntryNs))]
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
        if c.firstEntryNs != 0 && (t.firstEntryNs == 0 || c.firstEntryNs < t.firstEntryNs) { t.firstEntryNs = c.firstEntryNs }
    }
    return t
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
    /// Part 3a, tests only: whether `m` has a line now (read under a stop's
    /// guarantee by a test that has stopped its workers, or as a hint).
    func isNativeBound(_ m: Oop) -> Bool {
        guard let b = unsafe state.pointee.native else { return false }
        return unsafe nativeGroup(b.pointee.table, m.raw) != nil
    }
}
