import Synchronization

// The safepoint protocol (docs/modules/workers.md "Safepoint protocol").
// Two counts under the safepoint mutex: `active` (workers inside the VM)
// and `parked` (active workers waiting at a safepoint). A stopper sets the
// flag the polls read, waits until `parked + 1 == active`, works, clears
// the flag, zeroes `parked`, bumps the epoch and broadcasts. A parker waits
// for the epoch to change and does not decrement `parked`: the stopper
// zeroed it (experiments/generational-gc, `backToBackStops...`).

/// The worker starts executing Smalltalk: waits while a stop is in
/// progress, then counts as active. Answers the nanoseconds it waited.
@discardableResult
func enterVM(_ vm: UnsafeMutablePointer<VMState>, _ w: WorkerPointer) -> UInt64 {
    let sp = unsafe vm.pointee.safepoint
    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    var waited: UInt64 = 0
    if unsafe sp.pointee.requested {
        let t0 = nanoseconds()
        while unsafe sp.pointee.requested { unsafe vm.pointee.safepointCond.wait(vm.pointee.safepointLock) }
        waited = nanoseconds() &- t0
    }
    unsafe sp.pointee.active += 1
    // Module 7: inside, owing no round already open.
    unsafe youngEnterLocked(vm, w)
    let epoch = unsafe sp.pointee.epoch
    unsafe vm.pointee.safepointLock.unlock()
    // Module 6: 0, then the relocation epoch, before any heap access.
    unsafe epochEnter(vm, w)
    unsafe noteEpoch(w, epoch)
    unsafe w.pointee.enterWaitNs &+= waited
    unsafe vm.count(.enterWaitNs, waited)
    return waited
}

/// The worker stops executing Smalltalk (idle, or the main thread back in
/// the shell). It holds no Process and no heap reference afterwards, and
/// writes nothing of its own struct until it enters again.
@discardableResult
func leaveVM(_ vm: UnsafeMutablePointer<VMState>, _ w: WorkerPointer) -> UInt64 {
    let t0 = nanoseconds()
    unsafe verifyNothingKept(vm, w)
    unsafe verifyNothingOffered(vm, w)
    // Module 6: no body pointer from here on.
    unsafe epochQuiesce(vm, w)
    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    // Module 7: the rounds it owes are done by proxy, then it is outside.
    unsafe youngLeaveLocked(vm, w)
    unsafe vm.pointee.safepoint.pointee.active -= 1
    unsafe vm.pointee.safepointCond.broadcast()
    unsafe vm.pointee.safepointLock.unlock()
    let waited = nanoseconds() &- t0
    unsafe w.pointee.leaveWaitNs &+= waited
    unsafe vm.count(.leaveWaitNs, waited)
    return waited
}

// MARK: - calling C, part 3: away

/// The broken variants of the away protocol (`ForeignTestSwitches`; the
/// young model's switches): each turns one rule off.
struct AwayRules {
    /// Still counted in `active`: a stop waits for the call (as before
    /// part 3).
    var counted = false
    /// No wait at the door while a stop runs.
    var noDoor = false
    /// No 0 before E at the door (the relocator's rule).
    var noZero = false
    /// No `noteEpoch` at the door: lookup caches and the go-on token as
    /// they were before the call.
    var noFlush = false
    /// The epoch word kept while away (as a blocking region keeps it): a
    /// young collection's eden waits for the call (the start's rule).
    var keepsEpoch = false
    /// Calling C, part 4a: every call the mutex way (part 3's code whole);
    /// `counted` and `keepsEpoch` imply it.
    var mutexWay = false
    /// The fast way's worker-side broken variants.
    var noLoadAfterAway = false
    var noLoadAfterBack = false
    var seam = ForeignAwaySeam()
}

/// A C call goes away (docs/modules/ffi-leave-vm.md, part 3): `w`'s
/// registers are saved (`primitiveSend`) and it holds no body pointer and
/// no hazard slot. Under the safepoint mutex: every round it owes is done
/// by itself, its stack scanned; then it is away (not counted in `active`,
/// acknowledged by proxy with its stack scanned, `inside` still set so a
/// save waits for it), its epoch word quiescent, its call named for the
/// watcher, `terminate` and the close; a stopper waiting for it is woken.
/// From here until `awayEnd` its thread touches nothing of the VM.
///
/// Calling C, part 4a (docs/modules/ffi-call-price.md, docs/models/
/// young-collection.md "the fast way"): while the flag word is 0 (no stop
/// requested, no round open) the call goes the fast way, with no mutex: its
/// epoch word quiescent (release), its record written (release), its word
/// `away` (seq_cst), then the flag loaded (seq_cst). Every stopper and
/// round opener stores the flag (seq_cst) before it reads the word
/// (seq_cst), so of the two at least one sees the other: a stopper that
/// read "inside" is seen by this load, and this worker then takes the
/// mutex, services the rounds it owes and wakes the stopper
/// (`awayAfterFlag`). Not counted in `active`: the stopper subtracts the
/// workers it reads away. Otherwise the mutex way (`awayBeginLocked`, part
/// 3's code), and its word stays "inside". Inlined into the call; its slow
/// parts are one out-of-line call each.
@inline(__always)
func awayBegin(_ vm: VMPointer, _ w: WorkerPointer, _ entry: UnsafeMutableRawPointer?, _ rules: AwayRules) {
    if unsafe rules.mutexWay || vm.pointee.flag.pointee.load(ordering: .relaxed) != 0 {
        unsafe awayBeginLocked(vm, w, entry, rules)
        return
    }
    let i = unsafe w.pointee.index
    let line = unsafe vm.shared(i)
    // No body pointer from here on.
    unsafe epochQuiesce(vm, w)
    let call = unsafe line.pointee.away.load(ordering: .relaxed) &>> 2 &+ 1
    // The record before the word (release each: a reader that reads a new
    // field after its first look at the old word reads the word changed).
    // No clock is read: nothing in the tree reads a call's "since" (part 3
    // wrote it; the mutex way still does), and the read was a call.
    unsafe line.pointee.callEntry.store(UInt(bitPattern: entry), ordering: .releasing)
    unsafe line.pointee.callRecord.store(w.pointee.record, ordering: .releasing)
    unsafe rules.seam.at(.recordWritten, w.pointee.index)
    // The pair: the word (seq_cst), then the flag (seq_cst).
    unsafe line.pointee.away.store(call &<< 2 | AwayWord.away, ordering: .sequentiallyConsistent)
    unsafe rules.seam.at(.awayStored, w.pointee.index)
    if unsafe !rules.noLoadAfterAway && vm.pointee.flag.pointee.load(ordering: .sequentiallyConsistent) != 0 {
        unsafe awayAfterFlag(vm, w)
    }
    unsafe awayRunner(vm, w, rules)
}

/// The fast way's store of "away" met a stop requested or a round open:
/// the rounds the worker owes are done by itself with its stack scanned (a
/// round opened after its word was read away was acknowledged by proxy and
/// is not owed), and a stopper waiting on the condition is woken to count
/// it away. Its word stays "away".
@inline(never)
func awayAfterFlag(_ vm: VMPointer, _ w: WorkerPointer) {
    let sp = unsafe vm.pointee.safepoint
    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    unsafe youngAwayLocked(vm, w)
    if unsafe sp.pointee.requested || sp.pointee.stwWanted > 0 { unsafe vm.pointee.safepointCond.broadcast() }
    unsafe vm.pointee.safepointLock.unlock()
    unsafe vm.count(.foreignAwaySlow)
}

/// Part 4 of part 3: a runner away gives its slot's running place back,
/// and wakes the watcher when work waits beside the call (the follow-up's
/// F2: seq_cst on both sides). Calling C, part 4b (docs/models/run-slots.md):
/// on the fast way the store of the pair is the worker's word, stored
/// "away" seq_cst before this (`awayBegin`); the run slots' count is the
/// mutex way's only, and its readers read the words too (`runnersAway`).
/// Its broken variant `awayCountOnly`: the readers read the count alone,
/// part 4a's readers beside this runner.
@inline(__always)
func awayRunner(_ vm: VMPointer, _ w: WorkerPointer, _ rules: AwayRules) {
    guard let r = unsafe w.pointee.runs, unsafe isRunner(vm, w) else { return }
    let noRecheck = unsafe r.pointee.noRecheck
    let work = unsafe r.pointee.readyAny.load(ordering: .sequentiallyConsistent) != 0
        || (!noRecheck && r.pointee.signalsWatched && vm.pointee.externalHead.pointee.load(ordering: .sequentiallyConsistent) != 0)
    if work, unsafe !r.pointee.watcherAwake.load(ordering: .sequentiallyConsistent) {
        unsafe schedLock(vm)
        if noRecheck { unsafe wakeWatcherLocked(vm, r) } else { unsafe wakeWatcherIfWantedLocked(vm) }
        unsafe schedUnlock(vm)
    }
}

/// Part 3's way out, under the safepoint mutex (the mutex way: a stop or a
/// round asked for, or the test switch `awayMutexWay`).
@inline(never)
func awayBeginLocked(_ vm: VMPointer, _ w: WorkerPointer, _ entry: UnsafeMutableRawPointer?, _ rules: AwayRules) {
    let sp = unsafe vm.pointee.safepoint
    let i = unsafe w.pointee.index
    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    unsafe youngAwayLocked(vm, w)
    // No body pointer from here on (rounds done above advanced the word).
    if !rules.keepsEpoch { unsafe epochQuiesce(vm, w) }
    if !rules.counted { unsafe sp.pointee.active -= 1 }
    unsafe sp.pointee.away[i] = true
    unsafe sp.pointee.awayCount += 1
    unsafe sp.pointee.awaySeq &+= 1
    unsafe sp.pointee.awayCalls[i] = AwayCall(entry: entry, seq: sp.pointee.awaySeq, sinceTicks: ticks(), record: w.pointee.record)
    // Part 4: a runner away gives its slot's running place back.
    let runs = unsafe w.pointee.runs
    let runner = unsafe runs != nil && isRunner(vm, w)
    // seq_cst (the follow-up's F2): the store of one pair whose other side
    // reads it after its own store (the watcher's sleep, `makeReadyLocked`,
    // `pushExternal`); the loads after the unlock are this side's.
    if runner, let r = unsafe runs { unsafe r.pointee.away.wrappingAdd(1, ordering: .sequentiallyConsistent) }
    // Only a stopper waits for `active` to fall (a requested stop) and only
    // a requester waits beside `stwWanted`; with neither, nobody waits for
    // this change (part 6, the price: a broadcast at every call).
    if unsafe sp.pointee.requested || sp.pointee.stwWanted > 0 { unsafe vm.pointee.safepointCond.broadcast() }
    unsafe vm.pointee.safepointLock.unlock()
    // Part 4: work is waiting beside this call (a ready "any" Process, an
    // outside signal nobody drains): the watcher looks, unless it is awake,
    // in which case it looks again before it sleeps (the follow-up's F2).
    if runner, let r = unsafe runs {
        let noRecheck = unsafe r.pointee.noRecheck
        let work = unsafe r.pointee.readyAny.load(ordering: .sequentiallyConsistent) != 0
            || (!noRecheck && r.pointee.signalsWatched && vm.pointee.externalHead.pointee.load(ordering: .sequentiallyConsistent) != 0)
        if work, unsafe !r.pointee.watcherAwake.load(ordering: .sequentiallyConsistent) {
            unsafe schedLock(vm)
            if noRecheck { unsafe wakeWatcherLocked(vm, r) } else { unsafe wakeWatcherIfWantedLocked(vm) }
            unsafe schedUnlock(vm)
        }
    }
}

/// C returned: the door. Under the safepoint mutex: wait while a stop is
/// requested or runs, count in `active` again, no longer away; then the
/// epoch word as `enterVM` stores it (0, E, E) and the lookup caches and
/// the go-on token as a park leaves them (`noteEpoch`). Nothing of the
/// heap is read before it. Answers the nanoseconds it waited at the door.
///
/// Calling C, part 4a: a call that went the fast way comes back the fast
/// way while the flag is 0: its word `back` (seq_cst), the flag (seq_cst);
/// 0: the stop epoch as the last release left it, 0, E, E, the caches, its
/// word `inside` (release). A stopper that read "back" waits for it to be
/// inside and park, or to stand at the door. The flag not 0: the door under
/// the mutex (`awayDoor`), where it is "away" again while a stop is
/// requested.
@inline(__always) @discardableResult
func awayEnd(_ vm: VMPointer, _ w: WorkerPointer, _ rules: AwayRules) -> UInt64 {
    let i = unsafe w.pointee.index
    let line = unsafe vm.shared(i)
    let v = unsafe line.pointee.away.load(ordering: .relaxed)
    if AwayWord.state(v) == AwayWord.inside { return unsafe awayEndLocked(vm, w, rules) }
    let call = v &>> 2
    unsafe line.pointee.away.store(call &<< 2 | AwayWord.back, ordering: .sequentiallyConsistent)
    unsafe rules.seam.at(.backStored, w.pointee.index)
    var waited: UInt64 = 0
    let epoch: UInt64
    let fast = unsafe rules.noLoadAfterBack || vm.pointee.flag.pointee.load(ordering: .sequentiallyConsistent) == 0
    if fast {
        // After the seq_cst load: a stop that ran while the call was out
        // stored its epoch here before it cleared the bit (release).
        epoch = unsafe line.pointee.stopEpoch.load(ordering: .relaxed)
        unsafe rules.seam.at(.fastDoor, w.pointee.index)
    } else {
        (epoch, waited) = unsafe awayDoor(vm, w, call, rules)
    }
    if rules.noZero {
        unsafe epochWake(vm, w, zero: false)
    } else {
        unsafe epochEnter(vm, w)
    }
    if !rules.noFlush { unsafe noteEpoch(w, epoch) }
    if fast { unsafe line.pointee.away.store(call &<< 2 | AwayWord.inside, ordering: .releasing) }
    if unsafe line.pointee.attention.load(ordering: .relaxed) != 0 { unsafe w.pointee.interp.countdown = 1 }
    if waited > 0 {
        unsafe vm.count(.foreignDoorWaits)
        unsafe vm.count(.foreignDoorWaitNs, waited)
    }
    return waited
}

/// The fast way's door, under the safepoint mutex: while a stop is
/// requested the worker is "away" again (a stopper that read "back" waits
/// for it; the broadcast wakes it to count this one) and waits; then
/// "inside". Answers the stop epoch and the nanoseconds it waited.
@inline(never)
func awayDoor(_ vm: VMPointer, _ w: WorkerPointer, _ call: UInt64, _ rules: AwayRules) -> (UInt64, UInt64) {
    let sp = unsafe vm.pointee.safepoint
    let line = unsafe vm.shared(w.pointee.index)
    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    var waited: UInt64 = 0
    if unsafe sp.pointee.requested && !rules.noDoor {
        let t0 = nanoseconds()
        unsafe line.pointee.away.store(call &<< 2 | AwayWord.away, ordering: .sequentiallyConsistent)
        unsafe vm.pointee.safepointCond.broadcast()
        while unsafe sp.pointee.requested { unsafe vm.pointee.safepointCond.wait(vm.pointee.safepointLock) }
        waited = nanoseconds() &- t0
    }
    unsafe line.pointee.away.store(call &<< 2 | AwayWord.inside, ordering: .sequentiallyConsistent)
    let epoch = unsafe sp.pointee.epoch
    unsafe vm.pointee.safepointLock.unlock()
    unsafe vm.count(.foreignDoorSlow)
    return (epoch, waited)
}

/// Part 3's door, under the safepoint mutex (a call that went the mutex
/// way).
@inline(never)
func awayEndLocked(_ vm: VMPointer, _ w: WorkerPointer, _ rules: AwayRules) -> UInt64 {
    let sp = unsafe vm.pointee.safepoint
    let i = unsafe w.pointee.index
    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    var waited: UInt64 = 0
    // Still counted (the start's rule), a stop waits for this worker to
    // park at its next poll: it must not wait for the stop here.
    if unsafe sp.pointee.requested && !rules.noDoor && !rules.counted {
        let t0 = nanoseconds()
        while unsafe sp.pointee.requested { unsafe vm.pointee.safepointCond.wait(vm.pointee.safepointLock) }
        waited = nanoseconds() &- t0
    }
    if !rules.counted { unsafe sp.pointee.active += 1 }
    unsafe sp.pointee.away[i] = false
    unsafe sp.pointee.awayCount -= 1
    unsafe sp.pointee.awayCalls[i] = AwayCall()
    if let r = unsafe w.pointee.runs, unsafe isRunner(vm, w) {
        unsafe r.pointee.away.wrappingSubtract(1, ordering: .sequentiallyConsistent)
    }
    let epoch = unsafe sp.pointee.epoch
    unsafe vm.pointee.safepointLock.unlock()
    if rules.noZero {
        unsafe epochWake(vm, w, zero: false)
    } else {
        unsafe epochEnter(vm, w)
    }
    if !rules.noFlush { unsafe noteEpoch(w, epoch) }
    // Part 5: a terminate or an interrupt asked for while C held the call
    // is taken at the first poll after it (`terminate`'s exit blocks run as
    // soon as C returns), not at the budget check up to `pollEvery` polls
    // later.
    if unsafe vm.shared(i).pointee.attention.load(ordering: .relaxed) != 0 { unsafe w.pointee.interp.countdown = 1 }
    if waited > 0 {
        unsafe vm.count(.foreignDoorWaits)
        unsafe vm.count(.foreignDoorWaitNs, waited)
    }
    return waited
}

/// Calling C, part 3: the calls in C now, by worker (safepoint mutex):
/// worker, the call's number, since when, the record and the entry.
///
/// Calling C, part 4a: and the calls made the fast way, read with no mutex
/// from each worker's word and record: the word (seq_cst), the record
/// (relaxed), an acquire fence, the word again; the reading is taken when
/// both looks name the same call and it is not back inside (four tries,
/// then the worker is passed over: it is making calls back to back, and
/// the next reading finds one). A call's number there is
/// `AwayWord.identity`.
func awayCallsNow(_ vm: VMPointer) -> [(worker: Int, call: AwayCall)] {
    var out: [(Int, AwayCall)] = []
    unsafe vm.pointee.safepointLock.lock()
    for i in unsafe 0..<vm.pointee.workerCount where unsafe vm.pointee.safepoint.pointee.away[i] {
        unsafe out.append((i, vm.pointee.safepoint.pointee.awayCalls[i]))
    }
    let seam = unsafe vm.pointee.safepoint.pointee.fastRules.seam
    unsafe vm.pointee.safepointLock.unlock()
    let secondLook = unsafe !(vm.pointee.config.foreign?.switches.recordNoSecondLook ?? false)
    for i in unsafe 0..<vm.pointee.workerCount {
        if let c = unsafe awayCallFast(vm, i, seam: seam, secondLook: secondLook) { out.append((i, c)) }
    }
    return out
}

/// One worker's fast call, read with no mutex (`awayCallsNow`).
func awayCallFast(_ vm: VMPointer, _ i: Int, seam: ForeignAwaySeam, secondLook: Bool) -> AwayCall? {
    let line = unsafe vm.shared(i)
    for _ in 0..<4 {
        let w1 = unsafe line.pointee.away.load(ordering: .sequentiallyConsistent)
        if AwayWord.state(w1) == AwayWord.inside { return nil }
        seam.at(.readerFirstLook, i)
        let entry = unsafe line.pointee.callEntry.load(ordering: .relaxed)
        let record = unsafe line.pointee.callRecord.load(ordering: .relaxed)
        let call = unsafe AwayCall(entry: UnsafeMutableRawPointer(bitPattern: entry), seq: AwayWord.identity(w1, worker: i),
                                   sinceTicks: 0, record: record)
        if !secondLook { return call }
        atomicMemoryFence(ordering: .acquiring)
        let w2 = unsafe line.pointee.away.load(ordering: .relaxed)
        if w2 &>> 2 == w1 &>> 2 && AwayWord.state(w2) != AwayWord.inside { return call }
    }
    return nil
}

/// At a poll that found the flag set. The registers are saved.
@inline(never)
func park(_ vm: UnsafeMutablePointer<VMState>, _ w: WorkerPointer) {
    // Module 6: the relocator never parks between its CAS and its switch.
    if unsafe w.pointee.inRelocation { unsafe parkWhileRelocating(vm) }
    unsafe verifyNothingKept(vm, w)
    unsafe epochAdvance(vm, w)
    unsafe perturb(vm, w)
    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    unsafe parkLocked(vm, w)
    unsafe vm.pointee.safepointLock.unlock()
}

/// Mutex held: wait out the current stop, if any. `via`: where the parker
/// was (the stop's record names the last one's).
func parkLocked(_ vm: UnsafeMutablePointer<VMState>, _ w: WorkerPointer, via: ParkVia = .poll) {
    let sp = unsafe vm.pointee.safepoint
    unsafe checkMayPark(vm, w)
    guard unsafe sp.pointee.requested else { return }
    let t0 = nanoseconds()
    let epoch = unsafe sp.pointee.epoch
    unsafe sp.pointee.parked += 1
    unsafe w.pointee.startOver.parks &+= 1
    unsafe sp.pointee.lastParker = w.pointee.index
    unsafe sp.pointee.lastParkerVia = via
    if via == .wait { unsafe sp.pointee.parkedFromWaits += 1 }
    unsafe vm.pointee.safepointCond.broadcast()
    var seen = unsafe sp.pointee.phaseSeq
    while unsafe sp.pointee.epoch == epoch {
        // Module 4: join the stop's parallel phase (a scavenge) while it is
        // open. Still parked: the stop verifier counts returns, not this.
        // Module 5's marker (outside the worker table) never joins.
        if unsafe sp.pointee.phaseOpen && sp.pointee.phaseSeq != seen && w.pointee.index < vm.pointee.workerCount {
            seen = unsafe sp.pointee.phaseSeq
            unsafe sp.pointee.parts[sp.pointee.joined] = w.pointee.index
            unsafe sp.pointee.joined += 1
            unsafe vm.pointee.safepointLock.unlock()
            let g0 = nanoseconds()
            unsafe participateInScavenge(vm, w)
            unsafe w.pointee.collectorNs &+= nanoseconds() &- g0
            unsafe vm.pointee.safepointLock.lock()
            unsafe sp.pointee.done += 1
            unsafe vm.pointee.safepointCond.broadcast()
            continue
        }
        unsafe vm.pointee.safepointCond.wait(vm.pointee.safepointLock)
    }
    // Not `parked -= 1`: the stopper zeroed the count when it released
    // the world. Decrementing here, whenever this thread gets to run, let a
    // stop requested right after the previous one count a released worker
    // as parked and work while it ran.
    if unsafe vm.pointee.config.testSwitches.countReleasedAsParked { unsafe sp.pointee.parked -= 1 }
    unsafe sp.pointee.wakeups &+= 1
    let dt = nanoseconds() &- t0
    unsafe w.pointee.parkNs &+= dt
    unsafe vm.count(.parkNs, dt)
    unsafe noteEpoch(w, sp.pointee.epoch)
}

/// A pause happened since this worker last looked: its lookup cache lines
/// are oops, so flush them and have the loop re-derive its bases (module 2).
@inline(__always)
private func noteEpoch(_ w: WorkerPointer, _ epoch: UInt64) {
    if unsafe w.pointee.seenEpoch != epoch {
        unsafe w.pointee.seenEpoch = epoch
        unsafe Machine(state: w.pointer(to: \Worker.interp)!).flushCache()
        unsafe w.pointee.interp.pauses &+= 1
        // The iPhone's speed on `walk`, part 2: the early answer's token
        // (`NativeGoOn`). The test switch `goOnIgnoresStops` is its broken
        // variant.
        if unsafe w.pointee.vm.map({ unsafe !$0.pointee.config.nativeTestSwitches.goOnIgnoresStops }) ?? true {
            unsafe w.pointee.goOn.stops &+= 1
        }
    }
}

/// Calling C, part 4a: the workers a stopper read away the fast way: how
/// many, which (a bit each) and the sum of their calls' numbers (a worker
/// that came back and went away again during the stop changes it).
struct AwayFast {
    var count = 0
    var mask: UInt64 = 0
    var calls: UInt64 = 0
}

/// Mutex held, after the bit's store: each worker's word (seq_cst).
func awayFastLocked(_ vm: VMPointer, backIsAway: Bool) -> AwayFast {
    var a = AwayFast()
    for k in unsafe 0..<vm.pointee.workerCount {
        let v = unsafe vm.shared(k).pointee.away.load(ordering: .sequentiallyConsistent)
        let s = AwayWord.state(v)
        if s == AwayWord.away || (backIsAway && s == AwayWord.back) {
            a.count &+= 1
            if k < 64 { a.mask |= 1 &<< UInt64(k) }
            a.calls &+= v &>> 2
        }
    }
    return a
}

/// The stop verifier: a worker the stop counted away is still in C (away
/// or back, the same call) at its release.
func awayFastCameBack(_ vm: VMPointer, _ a: AwayFast) -> Bool {
    guard a.mask != 0 else { return false }
    var calls: UInt64 = 0
    for k in unsafe 0..<min(vm.pointee.workerCount, 64) where a.mask & (1 &<< UInt64(k)) != 0 {
        let v = unsafe vm.shared(k).pointee.away.load(ordering: .sequentiallyConsistent)
        if AwayWord.state(v) == AwayWord.inside { return true }
        calls &+= v &>> 2
    }
    return calls != a.calls
}

/// What a stop's work gets: the roots, gathered on demand.
@safe struct StopContext {
    let vm: UnsafeMutablePointer<VMState>
    let keeping: [Oop]
    /// From the request to the last park (`StopRecord`).
    var timeToSafepointNs: UInt64 = 0
    /// The final mark on the devices: the stopper's wait before its
    /// request and the collections open when it began, the last parker and
    /// how it came, and when the stop's work began (uptime ns).
    var beforeRequestNs: UInt64 = 0
    var collectionsOpen = 0
    var slowest = -1
    var slowestVia = ParkVia.poll
    var parkedFromWaits = 0
    var workStartNs: UInt64 = 0

    /// Every root outside the object memory's own: live records' Processes
    /// and stacks, the workers' oop registers, ready queues, pending roots,
    /// and what the stopper keeps.
    func roots() -> [Oop] { unsafe gatherRoots(vm, keeping) }
}

/// Stop the world and run `work`. `w` is active and its registers are
/// saved. If another worker is stopping the world, park for that stop;
/// then answer false (`retry: false`, an allocation that tries again
/// first) or stop the world in turn.
///
/// `keeping` is a root of this stop's own work only. Before it the worker may
/// park for another's stop and service rounds, which do not know the list. So
/// an object in it that nothing else holds (no stack, no pending root) is in
/// the worker's kept word before the call (Workers/KeptWord.swift).
@discardableResult
func stopWorld(_ vm: UnsafeMutablePointer<VMState>, _ w: WorkerPointer, retry: Bool, keeping: [Oop] = [],
               _ work: (StopContext) -> Void) -> Bool {
    let sp = unsafe vm.pointee.safepoint
    let t0 = nanoseconds()
    // Module 7 settles module 6's open item: a stopper outside the worker
    // table (module 5's marker at utility, the young collector) runs the
    // stop at user-initiated at least, so the world never waits for a
    // starved stopper; its own QoS comes back after the release.
    let raised = unsafe raiseStopperQoS(vm, w)
    defer { if let q = raised { ThreadPriority.setCurrent(q) } }
    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    let collectionsOpen = unsafe sp.pointee.ycActive
    while true {
        while unsafe sp.pointee.requested {
            unsafe parkLocked(vm, w, via: .stopper)
            if !retry {
                unsafe vm.pointee.safepointLock.unlock()
                return false
            }
        }
        // Module 7: stops and young collections never interleave.
        if unsafe waitForCollectionsLocked(vm, w) { break }
    }
    let tr = nanoseconds()
    // The native tier's core, part 2: no publication takes a stop.
    if unsafe w.pointee.index == vm.pointee.workerCount &+ 2 { unsafe vm.count(.nativePublicationStops) }
    unsafe sp.pointee.requested = true
    unsafe sp.pointee.stopper = w.pointee.index
    unsafe sp.pointee.lastParker = -1
    unsafe sp.pointee.lastParkerVia = .poll
    unsafe sp.pointee.parkedFromWaits = 0
    unsafe sp.pointee.mainOpenedWhileWanted = false
    // Calling C, part 4a: the bit (seq_cst), then the workers' words
    // (seq_cst): a worker that goes away the fast way after this reading
    // sees the bit and wakes this stopper (`awayAfterFlag`). The broken
    // variant `fastStopperLoadsFirst` reads the words first.
    let rules = unsafe sp.pointee.fastRules
    var first = unsafe rules.stopperLoadsFirst ? awayFastLocked(vm, backIsAway: rules.backReadAsAway) : nil
    if first != nil { unsafe rules.seam.at(.stopperBetween, w.pointee.index) }
    unsafe vm.pointee.flag.pointee.bitwiseOr(1, ordering: .sequentiallyConsistent)
    if first == nil { unsafe rules.seam.at(.stopperBetween, w.pointee.index) }
    // Module 7: participants blocked in a wait inside the VM (`waitServicing`:
    // an opener waiting for `stwWanted`, a collector, an eden wait) must wake
    // to park, or the stop waits for them forever.
    unsafe vm.pointee.safepointCond.broadcast()
    // Calling C, part 4a: a worker away the fast way is counted in `active`
    // and not parked: the workers read away are not waited for; one read
    // "back" is (it parks at its next poll, or stands at the door away).
    var awayFast = AwayFast()
    while true {
        awayFast = unsafe first ?? awayFastLocked(vm, backIsAway: rules.backReadAsAway)
        first = nil
        if unsafe sp.pointee.parked + 1 + awayFast.count >= sp.pointee.active { break }
        unsafe rules.seam.at(.stopperWaits, w.pointee.index)
        unsafe vm.pointee.safepointCond.wait(vm.pointee.safepointLock)
    }
    let t1 = nanoseconds()
    let wakeups = unsafe sp.pointee.wakeups
    // Calling C, part 3: no worker comes back from C while a stop runs
    // (the door); the count away is read again at the release.
    let awayAtStop = unsafe sp.pointee.awayCount
    let slowest = unsafe sp.pointee.lastParker
    let slowestVia = unsafe sp.pointee.lastParkerVia
    let fromWaits = unsafe sp.pointee.parkedFromWaits
    unsafe vm.pointee.safepointLock.unlock()

    // The world is stopped. Module 6: pending blocks are freed first, the
    // relocation verifier runs after the work.
    unsafe relocationAtPauseStart(vm)
    work(unsafe StopContext(vm: vm, keeping: keeping, timeToSafepointNs: t1 &- tr, beforeRequestNs: tr &- t0,
                            collectionsOpen: collectionsOpen, slowest: slowest, slowestVia: slowestVia,
                            parkedFromWaits: fromWaits, workStartNs: nanoseconds()))
    unsafe relocationAtPauseEnd(vm)
    if unsafe vm.pointee.config.verifyStops {
        unsafe verifySchedule(vm)
        unsafe verifyInternLockFreeAtStop(vm)
        // The native tier's core, part 2: the bound lines and the markers.
        unsafe verifyNativeAtStop(vm)
    }
    if unsafe vm.pointee.config.verifySymbols { unsafe verifySymbolTableAfterInserts(vm) }
    // A full collection fired ephemerons: signal the finalization
    // Semaphore through the external queue (module 4, ADR 0009 section 1).
    if unsafe vm.pointee.om.takeFinalizationSignal() { unsafe signalFinalization(vm) }

    unsafe lockCounted(vm.pointee.safepointLock, vm, contended: .safepointContended)
    if unsafe vm.pointee.config.verifyStops && sp.pointee.wakeups != wakeups {
        unsafe verifierFailed(vm, .stopVerifierFailures, "a parked worker left its park while the stop's work ran")
    }
    if unsafe vm.pointee.config.verifyStops && (sp.pointee.awayCount < awayAtStop || awayFastCameBack(vm, awayFast)) {
        unsafe verifierFailed(vm, .stopVerifierFailures, "a worker came back from C while the stop's work ran")
    }
    if unsafe vm.pointee.config.verifyStops { unsafe verifyBarrierWordLocked(vm) }
    // Calling C, part 4c's follow-up: no worker outside a call holds an
    // object in its own span slots.
    if unsafe vm.pointee.config.verifyStops, let why = unsafe foreignSpanSlotsStrayLocked(vm) {
        unsafe verifierFailed(vm, .stopVerifierFailures, why)
    }
    // Module 4: a full collection a scavenge requested keeps every poll on
    // its slow path until a worker runs it in a stop of its own.
    // Module 8c: so does a save's hold on the scheduler (every running
    // Process leaves at its next poll).
    // Calling C, part 4a: the new epoch, for every worker's fast door,
    // before the bit is cleared (release): a door that reads the flag 0
    // after this reads the epoch.
    unsafe sp.pointee.epoch &+= 1
    for k in unsafe 0..<vm.pointee.workerCount {
        unsafe vm.shared(k).pointee.stopEpoch.store(sp.pointee.epoch, ordering: .relaxed)
    }
    if unsafe fullCollectionDue(vm) || vm.pointee.saveHold.pointee.load(ordering: .relaxed) {
        unsafe vm.pointee.flag.pointee.bitwiseOr(1, ordering: .releasing)
    } else {
        unsafe vm.pointee.flag.pointee.bitwiseAnd(~1, ordering: .releasing)
    }
    unsafe sp.pointee.requested = false
    unsafe sp.pointee.stopper = -1
    if unsafe !vm.pointee.config.testSwitches.countReleasedAsParked { unsafe sp.pointee.parked = 0 }
    let t2 = nanoseconds()
    let i = unsafe sp.pointee.stopCount
    unsafe sp.pointee.stops[i & (SafepointState.stopLog - 1)] = StopRecord(
        timeToSafepointNs: t1 &- tr, pauseNs: t2 &- tr, slowest: slowest, requester: w.pointee.index, kind: sp.pointee.kind,
        atNs: tr, beforeRequestNs: tr &- t0, collectionsOpen: collectionsOpen, slowestVia: slowestVia,
        parkedFromWaits: fromWaits, words: sp.pointee.words)
    let kind = unsafe sp.pointee.kind
    unsafe sp.pointee.kind = .other
    unsafe sp.pointee.words = 0
    unsafe sp.pointee.stopCount = i &+ 1
    let epoch = unsafe sp.pointee.epoch
    unsafe sp.pointee.progress &+= 1
    unsafe vm.pointee.safepointCond.broadcast()
    unsafe vm.pointee.safepointLock.unlock()
    unsafe noteEpoch(w, epoch)
    // The stopper's own time includes its wait before the request; the
    // counters are the world's (from the request).
    unsafe w.pointee.stopNs &+= t2 &- t0
    unsafe vm.count(.stops)
    unsafe vm.count(.stopNs, t2 &- tr)
    unsafe vm.count(.timeToSafepointNs, t1 &- tr)
    unsafe vm.count(.stopRequestWaitNs, tr &- t0)
    if kind == .intern {
        unsafe vm.count(.internStops)
        unsafe vm.count(.internStopNs, t2 &- tr)
        unsafe vm.count(.internTtspNs, t1 &- tr)
    }
    return true
}

/// The stopper, world stopped, mutex not held: open a parallel phase (a
/// scavenge's copy and sweep), take part, close it and wait for every
/// worker that joined. Answers the participants, the stopper first.
func runParallelPhase(_ vm: UnsafeMutablePointer<VMState>, _ w: WorkerPointer) -> [Int] {
    let sp = unsafe vm.pointee.safepoint
    unsafe vm.pointee.safepointLock.lock()
    unsafe sp.pointee.phaseSeq &+= 1
    unsafe sp.pointee.phaseOpen = true
    unsafe sp.pointee.parts[0] = w.pointee.index
    unsafe sp.pointee.joined = 1
    unsafe sp.pointee.done = 0
    unsafe vm.pointee.safepointCond.broadcast()
    unsafe vm.pointee.safepointLock.unlock()
    unsafe participateInScavenge(vm, w)
    unsafe vm.pointee.safepointLock.lock()
    unsafe sp.pointee.phaseOpen = false
    while unsafe sp.pointee.done < sp.pointee.joined - 1 {
        unsafe vm.pointee.safepointCond.wait(vm.pointee.safepointLock)
    }
    let parts = unsafe (0..<sp.pointee.joined).map { unsafe sp.pointee.parts[$0] }
    unsafe vm.pointee.safepointLock.unlock()
    return parts
}

/// Record what the current stop does (stopper, world stopped).
func markStop(_ vm: UnsafeMutablePointer<VMState>, _ kind: StopKind) {
    unsafe vm.pointee.safepointLock.lock()
    unsafe vm.pointee.safepoint.pointee.kind = kind
    unsafe vm.pointee.safepointLock.unlock()
}

/// The `pointersTo:` follow-up: the slots the current stop's walk compared,
/// for its record (stopper, world stopped).
func noteStopWork(_ vm: UnsafeMutablePointer<VMState>, words: UInt64) {
    unsafe vm.pointee.safepointLock.lock()
    unsafe vm.pointee.safepoint.pointee.words &+= words
    unsafe vm.pointee.safepointLock.unlock()
}

/// World stopped. See `StopContext.roots`.
func gatherRoots(_ vm: UnsafeMutablePointer<VMState>, _ keeping: [Oop]) -> [Oop] {
    var roots = keeping
    let om = unsafe vm.pointee.om
    unsafe vm.pointee.schedLock.lock()
    for q in 0..<(2 * Priority.count * Affinity.count) {
        let v = unsafe Oop(raw: vm.pointee.queues[q])
        if v != .none { roots.append(v) }
    }
    let hw = unsafe vm.pointee.sched.pointee.recordHighWater
    for i in 0..<hw {
        let r = unsafe vm.pointee.records + i
        let p = unsafe r.pointee.process
        if p == .none { continue }
        roots.append(p)
        guard let base = unsafe r.pointee.base else { preconditionFailure("gatherRoots: record \(i) of \(p) has no stack") }
        // A running Process's stack through its worker's saved sp, a
        // suspended one's through the sp saved in it: never both, never
        // a stale one (the worker clears `runningOn` before publishing).
        let top: Int
        if unsafe r.pointee.runningOn >= 0 {
            let wr = unsafe vm.worker(r.pointee.runningOn)
            top = unsafe wr.pointee.interp.regs.sp
            for v in unsafe [wr.pointee.interp.regs.receiver, wr.pointee.interp.regs.method] where v != .none {
                roots.append(v)
            }
        } else {
            top = om.load(p, ProcessLayout.sp).smallIntegerValue.asInt
        }
        for k in 0...top { unsafe roots.append(Oop(raw: base[k])) }
    }
    unsafe vm.pointee.schedLock.unlock()
    // The result register, live between a bottom return and the
    // termination that consumes it (and never at a stop, unless the rule
    // that clears it is broken).
    // What a stop inside a primitive does not see (docs/modules/
    // primitive-stops.md, item 2): the method whose primitive a worker runs
    // has no frame yet; its word holds it (the test switch
    // `primitiveMethodNotARoot` leaves it out: the broken variant).
    let heldIsRoot = unsafe !vm.pointee.config.nativeTestSwitches.primitiveMethodNotARoot
    for k in unsafe 0..<vm.pointee.workerCount {
        let v = unsafe vm.worker(k).pointee.interp.regs.result
        if v != .none { roots.append(v) }
        let p = unsafe vm.worker(k).pointee.primitiveMethod
        if p != 0 && heldIsRoot { roots.append(Oop(raw: p)) }
    }
    // What a worker parked inside an allocation keeps and holds (the test
    // switches `stopIgnoresKept` and `stopIgnoresHeld` leave them out).
    unsafe appendKept(vm, &roots)
    unsafe vm.pointee.pendingLock.lock()
    for i in unsafe 0..<vm.pointee.pending.pointee.highWater {
        let v = unsafe Oop(raw: vm.pointee.pendingSlots[i])
        if v != .none { roots.append(v) }
    }
    unsafe vm.pointee.pendingLock.unlock()
    return roots
}

/// The barrier word's verifier (collectors review, finding 4), at the end
/// of every stop, mutex held: bits 1 and up count the open young
/// collections (none: stops never interleave one) plus the young stress
/// flag `barrierAlwaysOn`; bit 0 is set exactly while a cycle is marking
/// (or under `markingAlwaysOn`). Marking used to store the whole word and
/// erase module 7's count.
func verifyBarrierWordLocked(_ vm: UnsafeMutablePointer<VMState>) {
    let word = unsafe barrierWord(vm.pointee.flag).pointee.load(ordering: .relaxed)
    var count = unsafe UInt32(truncatingIfNeeded: vm.pointee.safepoint.pointee.ycActive)
    if let y = unsafe vm.pointee.young, unsafe y.pointee.config.stress.contains(.barrierAlwaysOn) { count &+= 1 }
    var marking = false
    if let mk = unsafe vm.pointee.marking {
        marking = unsafe mk.phaseNow == .marking || mk.pointee.config.stress.contains(.markingAlwaysOn)
    }
    if word &>> 1 != count || (word & BarrierBits.marking != 0) != marking {
        unsafe verifierFailed(vm, .stopVerifierFailures,
                              "the barrier word is \(word): \(count) young collections and stress, marking \(marking)")
    }
}

/// The schedule verifier: every worker's `current` and every record's
/// `runningOn` name each other. World stopped.
func verifySchedule(_ vm: UnsafeMutablePointer<VMState>) {
    var problems: [String] = []
    unsafe vm.pointee.schedLock.lock()
    for k in unsafe 0..<vm.pointee.workerCount {
        let w = unsafe vm.worker(k)
        let cur = unsafe w.pointee.current
        if cur == .none { continue }
        let ri = unsafe w.pointee.record
        if unsafe ri < 0 || records(vm, ri).pointee.process != cur || records(vm, ri).pointee.runningOn != k {
            problems.append("worker \(k) runs a Process whose record does not name it")
        }
    }
    for i in unsafe 0..<vm.pointee.sched.pointee.recordHighWater {
        let r = unsafe records(vm, i)
        let on = unsafe r.pointee.runningOn
        if unsafe r.pointee.process == .none || on < 0 { continue }
        if unsafe vm.worker(on).pointee.current != r.pointee.process {
            problems.append("record \(i) names worker \(on), which runs another Process")
        }
    }
    unsafe vm.pointee.schedLock.unlock()
    for p in problems { unsafe verifierFailed(vm, .scheduleVerifierFailures, p) }
}

@inline(__always)
func records(_ vm: UnsafeMutablePointer<VMState>, _ i: Int) -> UnsafeMutablePointer<ProcessRecord> {
    unsafe vm.pointee.records + i
}

/// Count a verifier failure; trap in a checked build that traps (module
/// 1's policy).
func verifierFailed(_ vm: UnsafeMutablePointer<VMState>, _ c: Counter, _ report: String) {
    unsafe vm.count(c)
    if unsafe vm.pointee.om.config.onVerifyFailure == .trap { preconditionFailure("kajo verify: \(report)") }
}

extension Int64 {
    var asInt: Int { Int(truncatingIfNeeded: self) }
}

/// A stopper outside the worker table below user-initiated is raised to it
/// for its stop (counted). Answers the QoS to restore, or nil.
private func raiseStopperQoS(_ vm: UnsafeMutablePointer<VMState>, _ w: WorkerPointer) -> ThreadPriority? {
    guard unsafe w.pointee.index >= vm.pointee.workerCount else { return nil }
    let cur = ThreadPriority.current()
    guard cur < .userInitiated else { return nil }
    ThreadPriority.setCurrent(.userInitiated)
    unsafe vm.count(.stopperQoSRaises)
    return cur
}
