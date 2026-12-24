import Synchronization

// The native tier's core, part 3 (docs/modules/native-tier-core.md "Part 3
// as built"; the model: docs/models/native-tier.md, the switches
// `weakBoundList`, `deathNeedsNoFrame`, `epochBeforeReuse` and
// `codeEpochOutsideWrappers`): unbinding, retirement and the code epoch.
//
// Unbinding has two causes, both in a stop. A forward (`becomeForward`,
// through `ObjectMemory.unbindNative`'s hook) and death: a late-bound
// method is no root once published, and the bound list is walked as a
// weak list in the stop that decides death (`nativeDeathPass`): the final
// mark's, after its commit point and the weak slots (the snapshot's own
// test, `isUnmarkedSnapshotEntry`, so a method made and bound while a cycle
// marks stays), and the stop-the-world collector's mark, after its weak
// slots. Either way the line's two words are emptied, the method leaves the
// bound list and its unit's count of live groups falls.
//
// A unit whose count falls to 0 in a stop retires in that stop
// (`retireUnit`), unless it is unit 0 (the trampoline's) or the binding has
// no publisher (a bind at start: its methods stay roots). Retiring takes
// the code epoch E, bumps it, and writes the trap over the unit's range of
// the one resume table: an entry into retired code is a named failure.
//
// The code epoch. Each worker of the table has a word (`codeEpochWords`)
// that holds `codeQuiescent` while none of a unit's code is on its C stack,
// and the E it read just before its current native entry otherwise. The
// driver stores it around every native entry (`codeEpochEnterNative`,
// `codeEpochLeaveNative`, `drive`): those are the only stores, since a
// worker has unit code on its stack exactly between the two. The poll,
// the park, `enterVM` and `leaveVM` of an interpreting worker need none:
// its word is already quiescent there. An entry cannot straddle a stop (no
// poll between the load of E, the word's store and the call), so a worker
// that entered before a retirement's stop stored its word before that stop,
// and one that enters after it reads every line the stop emptied. A
// retired range is given out again (or left to the trap) by the publisher
// only when every word is quiescent or past the retirement's E
// (`serviceRetired`). A worker that never leaves native code is asked to:
// while a reuse waits (`codeEpochWanted`), the native poll wrappers send a
// worker whose word is at or below the wanted epoch back to the driver at
// its next native poll (`nativeEpochWanted`), which stores its word and
// enters again.

/// Why a bound group was unbound.
enum NativeUnbindCause {
    case forward, death
    /// Inlined sends, part 1a: a dependency of the group died or was
    /// forwarded (counted by `nativeDepDeaths` and `nativeDepForward`).
    case depDeath, depForward
    /// `VM.unbindNativeForTest`: counted as neither.
    case test
}

/// The test vehicle's trap: what a retired unit's range of the one resume
/// table holds until a later generation takes the range. Native code that
/// resumed through such an entry would run code the next module frees.
@_cdecl("kajo_native_retired_trap")
func nativeRetiredTrap() {
    fatalError("native: a worker entered the code of a retired unit through its resume range (the trap of the test vehicle)")
}

/// The trap's address (what every entry of a retired range names).
func nativeRetiredTrapAddress() -> UnsafeRawPointer {
    unsafe unsafeBitCast(nativeRetiredTrap as @convention(c) () -> Void, to: UnsafeRawPointer.self)
}

// MARK: - the code epoch on the worker

/// The driver, just before a native entry: E (acquire), then the word
/// (release).
@inline(__always)
func codeEpochEnterNative(_ w: WorkerPointer) {
    guard let word = unsafe w.pointee.nativeTier.codeEpoch, let now = unsafe w.pointee.nativeTier.codeEpochNow else { return }
    let e = unsafe now.pointee.load(ordering: .acquiring)
    unsafe word.pointee.store(e, ordering: .releasing)
}

/// The driver, just after a native entry returned: quiescent (release),
/// after every load of the unit's code and entries.
@inline(__always)
func codeEpochLeaveNative(_ w: WorkerPointer) {
    guard let word = unsafe w.pointee.nativeTier.codeEpoch else { return }
    unsafe word.pointee.store(codeQuiescent, ordering: .releasing)
}

/// A native poll wrapper after a poll that did not leave: a reuse waits for
/// a retirement at or after this worker's word, so native code goes back
/// to the driver, which stores the word anew (counted, `epochLeaves`).
@inline(__always)
func nativeEpochWanted(_ s: StatePointer) -> Bool {
    let w = unsafe workerOf(s)
    guard let wanted = unsafe w.pointee.nativeTier.codeEpochWanted, let word = unsafe w.pointee.nativeTier.codeEpoch else { return false }
    let x = unsafe wanted.pointee.load(ordering: .relaxed)
    guard x != 0, unsafe word.pointee.load(ordering: .relaxed) <= x else { return false }
    unsafe w.pointee.nativeTier.epochLeaves &+= 1
    return true
}

/// The smallest code epoch word of the workers and whose it is.
func smallestCodeEpochWord(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>) -> (word: UInt64, worker: Int) {
    var m = codeQuiescent, k = -1
    for i in unsafe 0..<b.pointee.codeEpochCount {
        let v = unsafe b.pointee.codeEpochWords[i].pointee.load(ordering: .acquiring)
        if v < m { m = v; k = i }
    }
    return (m, k)
}

// MARK: - retirement (in a stop)

/// Retire unit `u`: its last live group was unbound in this stop. World
/// stopped.
func retireUnit(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ u: Int) {
    let e = unsafe b.pointee.codeEpochNow.pointee.load(ordering: .relaxed)
    unsafe b.pointee.lives[u].retiredAt.store(e, ordering: .relaxed)
    unsafe b.pointee.lives[u].retiredStop.store(vm.pointee.safepoint.pointee.epoch, ordering: .relaxed)
    unsafe b.pointee.codeEpochNow.pointee.store(e &+ 1, ordering: .releasing)
    // The trap over the range: an entry into it is a named failure.
    let trap = unsafe b.pointee.trap
    let base = unsafe b.pointee.units[u].base, count = unsafe b.pointee.units[u].count
    for k in 0..<count {
        let entry = unsafe b.pointee.resume + (base + k) * ResumeOffset.stride
        unsafe entry.storeBytes(of: trap, toByteOffset: ResumeOffset.fn, as: UnsafeRawPointer.self)
        unsafe entry.storeBytes(of: UInt32(0), toByteOffset: ResumeOffset.pc, as: UInt32.self)
        unsafe entry.storeBytes(of: UInt32(0), toByteOffset: ResumeOffset.depth, as: UInt32.self)
    }
    unsafe b.pointee.lives[u].state.store(NativeUnitState.retired, ordering: .releasing)
    unsafe vm.count(.nativeUnitsRetired)
    var inside = false
    for i in unsafe 0..<vm.pointee.workerCount where unsafe vm.worker(i).pointee.native.inNative != 0 { inside = true }
    if inside { unsafe vm.count(.nativeRetiredWhileInNative) }
    unsafe wakePublisher(b)
}

/// Unbind entry `i` of the bound list for `cause`: its line emptied (relaxed
/// atomic stores: the world is stopped), the entry gone, its unit's count
/// down, and the unit retired at 0. World stopped.
func unbindBound(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ i: Int, _ cause: NativeUnbindCause) {
    let e = unsafe b.pointee.bound.pointee.entries[i]
    let line = unsafe b.pointee.table + Int(truncatingIfNeeded: e.oop)
    unsafe atomicWord(line).pointee.store(0, ordering: .relaxed)
    unsafe atomicWord(line + 8).pointee.store(0, ordering: .relaxed)
    unsafe b.pointee.bound.pointee.remove(at: i)
    unsafe nativeVerifyEvent(b)
    // Inlined sends, part 1a: a native poll after this stop reads its line.
    unsafe b.pointee.shared.pointee.unbinds.wrappingAdd(1, ordering: .relaxed)
    // Part 1b, step 0, item 1: the method lives on; it is published again
    // only after the code epoch passed this stop.
    if cause == .depDeath || cause == .depForward || cause == .test { unsafe nativeRebindNote(b, e.oop) }
    if cause == .forward { unsafe vm.count(.nativeUnboundForward) } else if cause == .death { unsafe vm.count(.nativeUnboundDeath) }
    var u = -1
    for k in unsafe 0..<b.pointee.made.pointee.load(ordering: .acquiring) where unsafe b.pointee.units[k].holds(e.group) { u = k; break }
    guard u >= 0 else { return }
    let left = unsafe b.pointee.lives[u].groups.wrappingSubtract(1, ordering: .relaxed).newValue
    if left == 0 && u != 0, unsafe b.pointee.publisher != nil,
       unsafe b.pointee.lives[u].state.load(ordering: .relaxed) == NativeUnitState.registered {
        unsafe retireUnit(vm, b, u)
    }
}

/// `becomeForward` frees `o`'s entry: if it is bound, it is unbound by a
/// forward. World stopped. Answers whether it was bound.
@discardableResult
func nativeUnbindForward(_ vm: VMPointer, _ o: UInt64) -> Bool {
    guard let b = unsafe vm.pointee.native else { return false }
    // Inlined sends, part 1a: the groups that name `o` as a dependency.
    unsafe nativeDepForward(vm, b, o)
    // Part 1b, step 0, item 1: `o`'s entry is freed; its key goes.
    unsafe b.pointee.bound.pointee.rebindAfter[o] = nil
    guard let i = unsafe b.pointee.bound.pointee.index[o] else { return false }
    unsafe unbindBound(vm, b, i, .forward)
    return true
}

/// The bound list as a weak list: every bound method `dead` names is
/// unbound by death. With the stop verifiers on, no frame of any Process
/// runs a method this pass unbound (the model's `deathNeedsNoFrame`). The
/// broken variant `nativeDeathKeepsLine` counts the deaths and unbinds
/// nothing (the line survives the method). World stopped. Answers the
/// methods unbound.
@discardableResult
func nativeDeathPass(_ vm: VMPointer, dead: (UInt64) -> Bool) -> [UInt64] {
    guard let b = unsafe vm.pointee.native else { return [] }
    let keep = unsafe vm.pointee.config.nativeTestSwitches.nativeDeathKeepsLine
    var died: [UInt64] = []
    var i = unsafe b.pointee.bound.pointee.entries.count - 1
    while i >= 0 {
        let o = unsafe b.pointee.bound.pointee.entries[i].oop
        if dead(o) {
            died.append(o)
            if keep { unsafe vm.count(.nativeUnboundDeath) } else { unsafe unbindBound(vm, b, i, .death) }
        }
        i -= 1
    }
    // Inlined sends, part 1a (the model's `depDeathUnbinds`): every bound
    // group that names a dead method as a dependency, in this stop, before
    // any entry is swept and given out again.
    unsafe nativeDepDeaths(vm, b, dead: dead)
    // Part 1b, step 0, item 1: a dead method's key goes with it.
    if unsafe !b.pointee.bound.pointee.rebindAfter.isEmpty {
        for k in unsafe Array(b.pointee.bound.pointee.rebindAfter.keys) where dead(k) { unsafe b.pointee.bound.pointee.rebindAfter[k] = nil }
    }
    // Part 2b (docs/modules/native-tier-compile.md; the model's
    // `deathClearsRequest`): the requests' weak list too. A dead method's
    // slot is cleared in the stop that finds it dead, before its entry can
    // be swept and given out again; the publisher drops the request when it
    // reads the slot. The broken variant `nativeDeathLeavesRequest` leaves
    // the slot naming the dead method's entry.
    var cleared = 0
    if unsafe !vm.pointee.config.nativeCompileSwitches.nativeDeathLeavesRequest {
        unsafe b.pointee.requestLock.lock()
        for k in unsafe 0..<b.pointee.queue.pointee.list.oops.count {
            let o = unsafe b.pointee.queue.pointee.list.oops[k]
            if o != 0 && dead(o) { unsafe b.pointee.queue.pointee.list.oops[k] = 0; cleared += 1 }
        }
        unsafe b.pointee.requestLock.unlock()
    }
    // Part 2b, step 3: a death (unbound, or kept by the broken variant) or
    // a cleared slot is an event the verifier checks.
    if !died.isEmpty || cleared > 0 { unsafe nativeVerifyEvent(b) }
    if unsafe !died.isEmpty && vm.pointee.config.verifyStops { unsafe verifyNoFrameOfDead(vm, b, Set(died)) }
    return died
}

/// No frame of any Process runs a method in `dead`. World stopped.
func verifyNoFrameOfDead(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ dead: Set<UInt64>) {
    let om = unsafe vm.pointee.om
    var problems: [String] = []
    unsafe vm.pointee.schedLock.lock()
    for i in unsafe 0..<vm.pointee.sched.pointee.recordHighWater {
        let r = unsafe records(vm, i)
        guard unsafe r.pointee.process != .none, let base = unsafe r.pointee.base else { continue }
        let p = unsafe r.pointee.process
        let on = unsafe r.pointee.runningOn
        var h = unsafe on >= 0 ? vm.worker(on).pointee.interp.regs.hdr : Int(truncatingIfNeeded: om.load(p, ProcessLayout.hdr).smallIntegerValue)
        // The frames the stop's roots hold: up to the saved sp, as
        // `gatherRoots` scans (a frame above it is garbage).
        let top = unsafe on >= 0 ? vm.worker(on).pointee.interp.regs.sp : Int(truncatingIfNeeded: om.load(p, ProcessLayout.sp).smallIntegerValue)
        var frames = 0
        while h > 0 && h + Frame.context <= top && frames < 1 << 20 {
            if dead.contains(unsafe base[h + Frame.method]) {
                problems.append("a frame of record \(i) runs method \(unsafe base[h + Frame.method]), whose line was cleared by death")
            }
            guard let c = unsafe callerHeader(base, h) else { break }
            h = c
            frames += 1
        }
    }
    unsafe vm.pointee.schedLock.unlock()
    for p in problems { unsafe nativeVerifierFailed(vm, b, p) }
}

/// The final mark's stop, after its commit point and its weak slots: the
/// death pass by the snapshot's test. First, what the broken variant
/// `nativeDeathBeforeBound` unbound at the stop's start (before the work
/// bound was known to hold) is checked: every such method must still be
/// unmarked now, or a live method was unbound as dead.
func nativeDeathsAtFinalMark(_ vm: VMPointer, _ mk: MarkingPointer) {
    guard let b = unsafe vm.pointee.native else { return }
    let om = unsafe mk.pointee.om
    let early = unsafe b.pointee.bound.pointee.died
    unsafe b.pointee.bound.pointee.died.removeAll()
    for o in early where unsafe !isUnmarkedSnapshotEntry(mk, om, o) {
        unsafe nativeVerifierFailed(vm, b, "method \(o) was unbound by death before the final mark's bound held, and is marked")
    }
    unsafe nativeDeathPass(vm) { o in unsafe isUnmarkedSnapshotEntry(mk, om, o) }
}

/// The broken variant `nativeDeathBeforeBound`: the death pass at the start
/// of the final mark's stop, before its drain and its bound; what it
/// unbinds is remembered for the check at the commit.
func nativeDeathsBeforeBound(_ vm: VMPointer, _ mk: MarkingPointer) {
    guard let b = unsafe vm.pointee.native, unsafe vm.pointee.config.nativeTestSwitches.nativeDeathBeforeBound else { return }
    let om = unsafe mk.pointee.om
    let died = unsafe nativeDeathPass(vm) { o in unsafe isUnmarkedSnapshotEntry(mk, om, o) }
    unsafe b.pointee.bound.pointee.died += died
}

// MARK: - reuse (the publisher)

/// Release every retired unit whose range the code epoch has passed: its
/// range goes to its next generation (written whole, then registered; a
/// reuse, recorded for the verifier) or stays the trap's; the requests
/// that waited for the range are ready again. A retirement the epoch has
/// not passed sets `codeEpochWanted` and is counted as a wait (its length
/// measured to the release). Never waits itself. The broken variants:
/// `nativeReuseWithoutCodeEpoch` releases at once;
/// `nativeReuseOnStopEpoch` releases once a stop has followed the
/// retirement's (module 6's rule, every pause frees). The publisher only.
func serviceRetired(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ ps: UnsafeMutablePointer<NativePublisher>) {
    let n = unsafe b.pointee.made.pointee.load(ordering: .acquiring)
    let own = unsafe ps.own
    let sw = unsafe vm.pointee.config.nativeTestSwitches
    var wanted: UInt64 = 0
    var once: (word: UInt64, worker: Int)? = nil
    let hook = unsafe ps.pointee.hook
    for u in 0..<n where unsafe b.pointee.lives[u].state.load(ordering: .acquiring) == NativeUnitState.retired {
        // A test's hook between two units (`NativePublishPoint.serviced`).
        defer { if let f = unsafe hook.at { unsafe f(hook.context, NativePublishPoint.serviced.rawValue, UInt64(u)) } }
        let r = unsafe b.pointee.lives[u].retiredAt.load(ordering: .relaxed)
        // Part 3's follow-up: the words are read for this unit, after its
        // state's acquiring load just above. The stop that retired it
        // stored `retired` with a releasing store after every worker
        // parked; a worker that entered native code before that stop
        // stored its word before parking (no poll between the store and
        // the entry), and the park and the stop's release order it before
        // the state's store. So the load above makes every such worker's
        // word (or a later one) visible here, and a worker that enters
        // after the stop reads E past `r`. One reading for the whole loop
        // (the broken variant `nativeReuseOneReading`, 0110a25's code) is
        // stale for a unit a stop retired after it: the publisher's own
        // `enterVM` below waits for exactly such a stop.
        let s: (word: UInt64, worker: Int)
        if sw.nativeReuseOneReading {
            if once == nil { once = unsafe smallestCodeEpochWord(vm, b) }
            s = unsafe once.unsafelyUnwrapped
        } else {
            s = unsafe smallestCodeEpochWord(vm, b)
        }
        var allowed = s.word > r
        if sw.nativeReuseWithoutCodeEpoch {
            allowed = true
        } else if sw.nativeReuseOnStopEpoch {
            unsafe vm.pointee.safepointLock.lock()
            let now = unsafe vm.pointee.safepoint.pointee.epoch
            unsafe vm.pointee.safepointLock.unlock()
            allowed = unsafe now >= b.pointee.lives[u].retiredStop.load(ordering: .relaxed) &+ 2
        }
        if !allowed {
            if wanted == 0 || r < wanted { wanted = r }
            continue
        }
        let range = unsafe b.pointee.units[u].range
        let next = unsafe b.pointee.units[u].next
        let atRunTime = unsafe b.pointee.units[u].atRunTime
        // The range changes hands inside participation, so that no stop (and
        // no verifier) sees it half written: the next generation's entries,
        // its state, the retired unit's state (the Linux gate's random
        // programs read a range half reused as neither the trap's nor a
        // registered unit's).
        let pw = unsafe ps.pointee.worker.unsafelyUnwrapped
        unsafe enterVM(vm, pw)
        // For the verifier: the words again, at the reuse itself (inside
        // participation, after the decision). A word at or below the
        // retirement's E here is a worker that entered before the
        // retirement and is still inside: no later entry can store one.
        let at = unsafe smallestCodeEpochWord(vm, b)
        if atRunTime {
            // Part 2c: a unit made at run time gives its span back to the
            // allocator (the trap stays over it until a later unit takes
            // it); recorded for the verifier as a reuse.
            unsafe own.pointee.compile.spans.give(b.pointee.units[u].base, b.pointee.units[u].count, fromRetired: true)
            unsafe vm.count(.nativeRangesReleased)
            unsafe b.pointee.requestLock.lock()
            unsafe b.pointee.queue.pointee.reuses.append(NativeReuse(unit: -1, from: u, retiredAt: r, smallestWord: s.word, worker: s.worker,
                                                                    wordAtReuse: at.word, workerAtReuse: at.worker))
            unsafe b.pointee.requestLock.unlock()
        } else if next >= 0 {
            unsafe writeUnitEntries(b.pointee.units + next, b.pointee.resume)
            unsafe b.pointee.lives[next].state.store(NativeUnitState.registered, ordering: .releasing)
            unsafe own.pointee.holder[range] = next
            unsafe vm.count(.nativeRangesReused)
            unsafe vm.count(.nativeUnitsRegistered)
            unsafe b.pointee.requestLock.lock()
            unsafe b.pointee.queue.pointee.reuses.append(NativeReuse(unit: next, from: u, retiredAt: r, smallestWord: s.word, worker: s.worker,
                                                                    wordAtReuse: at.word, workerAtReuse: at.worker))
            unsafe b.pointee.requestLock.unlock()
        } else {
            unsafe vm.count(.nativeRangesReleased)
        }
        unsafe b.pointee.lives[u].state.store(NativeUnitState.released, ordering: .releasing)
        unsafe nativeVerifyEvent(b)
        unsafe leaveVM(vm, pw)
        if atRunTime { unsafe handOverRecord(ps) }
        if let waiting = unsafe own.pointee.deferred.removeValue(forKey: range) { unsafe own.pointee.ready += waiting }
    }
    // Part 1b, step 0, item 1: requests that wait for the code epoch.
    let rebind = unsafe nativeRebindService(vm, b, ps)
    if rebind != 0 && (wanted == 0 || rebind < wanted) { wanted = rebind }
    unsafe b.pointee.codeEpochWanted.pointee.store(wanted, ordering: .relaxed)
    let now = nanoseconds()
    if unsafe wanted != 0 && own.pointee.epochWaitStart == 0 {
        unsafe own.pointee.epochWaitStart = now
        unsafe vm.count(.nativeCodeEpochWaits)
    } else if wanted == 0, unsafe own.pointee.epochWaitStart != 0 {
        let dt = unsafe now &- own.pointee.epochWaitStart
        unsafe own.pointee.epochWaitStart = 0
        unsafe vm.count(.nativeCodeEpochWaitNs, dt)
        let longest = unsafe b.pointee.shared
        if unsafe dt > longest.pointee.epochWaitMaxNs.load(ordering: .relaxed) {
            unsafe longest.pointee.epochWaitMaxNs.store(dt, ordering: .relaxed)
        }
    }
}

// MARK: - requests made at run time

/// Part 3: the install primitive (97) put `method` in a class: with late
/// binding, the method and the block methods of its literal frame whose
/// content a unit has (by hash) become requests, each a slot of the weak
/// list (part 2b: no root), queued for the publisher (`nativeRequestsAtRunTime`). One already
/// bound is not asked again. In the install's stop, or anywhere inside the
/// VM.
func nativeRequestAtInstall(_ vm: VMPointer, _ method: Oop) {
    guard let b = unsafe vm.pointee.native, unsafe b.pointee.publisher != nil else { return }
    let om = unsafe vm.pointee.om
    let compiling = unsafe b.pointee.jit != nil
    let hot = unsafe b.pointee.jit?.hot ?? false
    var todo = [method]
    var seen = Set<UInt64>()
    var made: [NativeRequest] = []
    while let m = todo.popLast() {
        guard seen.count < 256, seen.insert(m.raw).inserted, m.isObject, om.classIndex(of: m) == WellKnown.method else { continue }
        let lits = om.load(m, MethodLayout.literals)
        if lits.isObject && om.classIndex(of: lits) == WellKnown.array {
            for i in 0..<Int(om.count(of: lits)) {
                let l = om.load(lits, i)
                if l.isObject && om.classIndex(of: l) == WellKnown.method { todo.append(l) }
            }
        }
        if unsafe nativeGroup(b.pointee.table, m.raw) != nil { continue }
        // Part 2c: with the compile thread every installed method (and its
        // block methods) is asked for by itself; the thread compiles it.
        // Part 3a: `--jit hot` asks for none: an installed method is ticked
        // like any other.
        if compiling && hot { continue }
        if compiling {
            let slot = unsafe takeRequestSlot(b, m.raw)
            made.append(NativeRequest(slot: slot, unit: -1, group: 0, atRunTime: true))
            continue
        }
        guard let h = nativeMethodHash(om, m) else { continue }
        var found: (Int, UnsafeRawPointer)? = nil
        for u in unsafe 0..<b.pointee.generation0 {
            if let g = unsafe b.pointee.units[u].module.group(hash: h) { unsafe found = (u, g); break }
        }
        guard let (u, g) = unsafe found else { continue }
        let slot = unsafe takeRequestSlot(b, m.raw)
        made.append(NativeRequest(slot: slot, unit: u, group: UInt(bitPattern: g), atRunTime: true))
    }
    guard !made.isEmpty else { return }
    unsafe b.pointee.requestLock.lock()
    unsafe b.pointee.queue.pointee.items += made
    unsafe b.pointee.queue.pointee.wake = true
    unsafe b.pointee.requestCond.signal()
    unsafe b.pointee.requestLock.unlock()
    unsafe vm.count(.nativeRequestsAtRunTime, UInt64(made.count))
}
