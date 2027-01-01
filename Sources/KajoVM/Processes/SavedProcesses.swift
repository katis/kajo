import Synchronization

// Module 8c: Processes saved in the image (docs/modules/image-processes.md).
//
// The save. A Process sends `snapshot:` (primitive 142), or a test's VM
// reaches the n-th slow poll (`VMConfig.snapshotAtPoll`). The saver holds
// the scheduler: no worker dequeues a Process, and every poll reaches its
// slow path (the flag's bit 0 is kept set, as module 4 keeps it for a due
// full collection), where a running Process leaves its worker as a
// preemption does: at the back of its ready queue with module 3's saved-pc
// conventions, so its registers in its Process object are exact. The saver
// waits, servicing rounds and parking in other stops (module 7's
// `waitServicing`), until no other worker that runs Processes is inside the
// VM, then stops the world. In the stop (module 8a's method-install stop is
// the model: every other worker parked, each holding no Process) it checks
// that no record but its own runs, drains the external signals, collects
// (module 1's promote-all first), copies every live Process's stack words
// `[0, sp]` into Arrays of at most one block, fills the scheduler state
// (special object 8: `SavedScheduler`), writes the saver's Process as
// ready (after the primitive with `true` pushed, or at its poll rewound as
// a preemption), every saved Process's record slot as -1, takes module 1's
// snapshot, puts every slot it changed back, releases the hold and lets
// the world go. The running system answers false.
//
// The load. `verifyImage` checks the saved Processes all or nothing
// (`SavedProcessRules.swift`); a VM over such an image installs them before
// any worker starts (`installSavedProcesses`): a record and a malloc'ed
// stack each (large enough for every frame on it), the words copied back,
// the ready queues and the finalization Semaphore from the scheduler
// state, the next id; special object 8 is set back to nil.

/// How the Process that saves resumes in the image.
enum SaverForm {
    /// After the primitive's send: its receiver and `argc` arguments
    /// replaced by `true`.
    case primitive(argc: Int)
    /// At the poll it is in, as a preemption (the pc rewound by `rewind`).
    case poll(rewind: Int)
}

/// Images a VM saved for its host (a `snapshot: nil`, a poll trigger): the
/// last `keep` (8 unless the host says), taken by the host, or dropped when
/// it keeps none and claimed none; and the host's saver for a named save
/// (docs/modules/image-save-path.md), nil where it gives no place to save.
final class SavedImages: Sendable {
    /// `tokens`: the host's own saves in flight (inlined sends, part 1a,
    /// step 0; decision 110's leftover): a token the host's save Process
    /// passes to the primitive in place of a name, and the image it made,
    /// which no other Process's `snapshot: nil` can take.
    private struct Held {
        var images: [[UInt8]] = [], keep = SavedImages.kept, saver: ImageSaver? = nil
        var tokens: [Int64: [UInt8]] = [:], pending: Set<Int64> = [], next: Int64 = 0
    }
    private let held = Mutex(Held())
    static let kept = 8

    /// False when the bytes were dropped.
    func add(_ b: [UInt8]) -> Bool {
        held.withLock { h in
            let room = h.keep
            if room == 0 { return false }
            h.images.append(b)
            if h.images.count > room { h.images.removeFirst(h.images.count - room) }
            return true
        }
    }

    func take() -> [[UInt8]] { held.withLock { h in defer { h.images = [] }; return h.images } }
    /// The host's own save: a token for its Process to pass to the save
    /// primitive; the image comes back through `take(token:)` only.
    func claim() -> Int64 {
        held.withLock { h in
            h.next += 1
            // A SmallInteger no program reads from anywhere: a random high
            // part and a count.
            let t = (Int64.random(in: 1..<(1 << 40)) << 16) | (h.next & 0xFFFF)
            h.pending.insert(t)
            return t
        }
    }
    func isClaimed(_ t: Int64) -> Bool { held.withLock { $0.pending.contains(t) } }
    /// False when no host save waits for this token.
    func deliver(_ t: Int64, _ b: [UInt8]) -> Bool {
        held.withLock { h in
            guard h.pending.contains(t) else { return false }
            h.tokens[t] = b
            return true
        }
    }
    /// The token's image (nil when none came) and the token's end.
    func take(token t: Int64) -> [UInt8]? {
        held.withLock { h in
            h.pending.remove(t)
            return h.tokens.removeValue(forKey: t)
        }
    }
    func setHost(saver: ImageSaver?, keep: Int?) { held.withLock { $0.saver = saver; if let keep { $0.keep = max(0, keep) } } }
    var saver: ImageSaver? { held.withLock { $0.saver } }
}

// MARK: - the save

/// Save the image with every Process in it, from worker `w` (its Process
/// running, its registers saved, at a primitive or a poll). Answers the
/// bytes, or nil when another save holds the scheduler or the heap cannot
/// hold the saved stacks. The running system continues as it was.
func saveImageWithProcesses(_ vm: VMPointer, _ w: WorkerPointer, _ form: SaverForm) -> [UInt8]? {
    unsafe schedLock(vm)
    if unsafe vm.pointee.sched.pointee.saveHold {
        unsafe schedUnlock(vm)
        unsafe vm.count(.snapshotsRefused)
        return nil
    }
    unsafe vm.pointee.sched.pointee.saveHold = true
    unsafe vm.pointee.saveHold.pointee.store(true, ordering: .relaxed)
    unsafe schedUnlock(vm)
    // Every poll takes its slow path while the hold lasts (module 4 keeps
    // the bit for a due full collection the same way); the stop that ends
    // the hold clears it.
    unsafe vm.pointee.flag.pointee.bitwiseOr(1, ordering: .relaxed)
    var bytes: [UInt8]? = nil
    var finished = false
    while !finished {
        // Until no other worker that runs Processes is inside the VM: each
        // leaves once its Process left at a poll and nothing is dequeued.
        unsafe vm.pointee.safepointLock.lock()
        unsafe waitServicing(vm, w) { unsafe otherRunnersInside(vm, w) }
        unsafe vm.pointee.safepointLock.unlock()
        unsafe stopWorld(vm, w, retry: true) { stop in
            // Entering workers hold no Process (nothing is dequeued), so this
            // holds once they are out; checked here, in the stop, all the same.
            if unsafe anotherProcessRuns(vm, w) {
                unsafe vm.count(.snapshotRetries)
                return
            }
            let t0 = nanoseconds()
            bytes = unsafe saveInStop(vm, w, stop, form)
            unsafe vm.count(.snapshotNs, nanoseconds() &- t0)
            unsafe schedLock(vm)
            unsafe vm.pointee.sched.pointee.saveHold = false
            unsafe vm.pointee.saveHold.pointee.store(false, ordering: .relaxed)
            unsafe schedUnlock(vm)
            finished = true
        }
    }
    // Idle workers wait untimed for ready Processes: the release is a
    // transition they wait on, signalled under the scheduler lock.
    unsafe schedLock(vm)
    unsafe vm.pointee.schedCond.broadcast()
    // Calling C, part 3, the follow-up: with every runner away in C the
    // ready Processes the hold kept are the watcher's.
    unsafe wakeWatcherIfWantedLocked(vm)
    let main = unsafe anyReadyLocked(vm, main: true)
    unsafe schedUnlock(vm)
    unsafe wake(vm, w, main)
    unsafe vm.count(bytes == nil ? .snapshotsRefused : .snapshots)
    return bytes
}

/// Safepoint mutex held: a worker other than `w` that runs Processes (the
/// main and background workers; the host worker never does) is inside.
func otherRunnersInside(_ vm: VMPointer, _ w: WorkerPointer) -> Bool {
    let me = unsafe w.pointee.index
    for i in unsafe 0..<(vm.pointee.workerCount - 1) where i != me {
        if unsafe vm.pointee.safepoint.pointee.inside[i] { return true }
    }
    return false
}

/// World stopped: a record other than `w`'s runs on a worker.
private func anotherProcessRuns(_ vm: VMPointer, _ w: WorkerPointer) -> Bool {
    unsafe schedLock(vm)
    defer { unsafe schedUnlock(vm) }
    let mine = unsafe w.pointee.record
    for i in unsafe 0..<vm.pointee.sched.pointee.recordHighWater where i != mine {
        let r = unsafe records(vm, i)
        if unsafe r.pointee.process != .none && r.pointee.runningOn >= 0 { return true }
    }
    return false
}

/// World stopped: a record has an interrupt or a terminate request that
/// has not run yet (counted `snapshotsRefusedPending`).
private func pendingInterrupts(_ vm: VMPointer) -> Bool {
    unsafe schedLock(vm)
    defer { unsafe schedUnlock(vm) }
    for i in unsafe 0..<vm.pointee.sched.pointee.recordHighWater {
        let r = unsafe records(vm, i)
        if unsafe r.pointee.process != .none && (r.pointee.interrupt != 0 || r.pointee.terminateRequested) {
            unsafe vm.count(.snapshotsRefusedPending)
            return true
        }
    }
    return false
}

/// One live Process as the stop found it.
private struct LiveProcess {
    let process: Oop
    let record: Int
    /// Words `[0, top]` are saved.
    let top: Int
    /// The saver's own Process (running on `w`).
    let isSaver: Bool
}

/// The save itself, world stopped, no other Process running.
private func saveInStop(_ vm: VMPointer, _ w: WorkerPointer, _ stop: StopContext, _ form: SaverForm) -> [UInt8]? {
    let om = unsafe vm.pointee.om
    let image = unsafe vm.pointee.image
    let nilObj = unsafe vm.pointee.nilObject
    let special = image.specialObjects
    guard om.count(of: special) > UInt64(SpecialObjects.scheduler) else { return nil }  // a version 1 image
    // The review fixes (item 24, interpreter.F5): an interrupt (a suspend, a
    // step's stop, a terminate's unwinding) or a terminate request still
    // pending lives in the host's record only, which the image does not
    // hold: saved, the Process would resume as if nothing was asked. The
    // save is refused (as one that finds the heap full is) until each has
    // run; the kernel's snapshot: says so and may try again.
    if unsafe pendingInterrupts(vm) { return nil }
    // Signals land before the save, in both systems.
    if unsafe externalPending(vm) { unsafe drainExternal(vm, w) }
    // Garbage stays out of the image; the snapshot needs nothing young
    // (module 1's collection promotes everything first). After it no cycle
    // runs and nothing is young until the world goes: the stores below are
    // plain.
    om.collect(extraRoots: stop.roots())
    let roots = stop.roots()
    let me = unsafe w.pointee.current
    let regs = unsafe w.pointee.interp.regs
    var live: [LiveProcess] = []
    var queueWords = [Oop](repeating: nilObj, count: 2 * Priority.count * Affinity.count)
    unsafe schedLock(vm)
    for i in unsafe 0..<vm.pointee.sched.pointee.recordHighWater {
        let r = unsafe records(vm, i)
        let p = unsafe r.pointee.process
        if p == .none { continue }
        if p == me {
            let top: Int
            switch form {
            case .primitive(let argc): top = regs.sp - argc
            case .poll: top = regs.sp
            }
            live.append(LiveProcess(process: p, record: i, top: top, isSaver: true))
        } else {
            live.append(LiveProcess(process: p, record: i, top: intSlot(om, p, ProcessLayout.sp), isSaver: false))
        }
    }
    for q in 0..<queueWords.count {
        let v = unsafe vm.pointee.queues[q]
        if v != 0 { queueWords[q] = Oop(raw: v) }
    }
    let nextId = unsafe vm.pointee.sched.pointee.nextId
    unsafe schedUnlock(vm)
    unsafe vm.pointee.pendingLock.lock()
    let finalization = unsafe vm.pointee.finalization.pointee.semaphore
    unsafe vm.pointee.pendingLock.unlock()

    // The scheduler state, hung from special object 8 at once (a root), so
    // a collection an allocation below runs keeps everything built so far.
    let ctx = unsafe w.pointee.interp.context
    func array(_ n: Int) -> Oop? { om.allocate(ctx, classIndex: WellKnown.array, slots: n, fill: nilObj, extraRoots: roots) }
    guard let state = array(SavedScheduler.size) else { return nil }
    om.store(special, SpecialObjects.scheduler, state)
    defer { om.store(special, SpecialObjects.scheduler, nilObj) }
    guard let queues = array(queueWords.count) else { return nil }
    om.store(state, SavedScheduler.queues, queues)
    om.store(state, SavedScheduler.finalization, finalization == .none ? nilObj : finalization)
    om.store(state, SavedScheduler.nextId, Oop(smallInteger: nextId))
    let chunks = (live.count + SavedScheduler.pairsPerChunk - 1) / SavedScheduler.pairsPerChunk
    guard chunks <= Header.maxSlots, let list = array(chunks) else { return nil }
    om.store(state, SavedScheduler.processes, list)
    let trueObj = image.trueObject
    // The slots the image sees differently, set now and put back after the
    // snapshot (below).
    var restore: [(Oop, Int, Oop)] = []
    func patch(_ o: Oop, _ i: Int, _ v: Oop) {
        restore.append((o, i, om.load(o, i)))
        om.store(o, i, v)
    }
    for c in 0..<chunks {
        let pairs = min(SavedScheduler.pairsPerChunk, live.count - c * SavedScheduler.pairsPerChunk)
        guard let lc = array(2 * pairs) else { return nil }
        om.store(list, c, lc)
        for k in 0..<pairs {
            let lp = live[c * SavedScheduler.pairsPerChunk + k]
            // The world is stopped and no Process runs: the stack is still.
            let base = unsafe records(vm, lp.record).pointee.base.unsafelyUnwrapped
            let n = lp.top + 1
            // AOT 1 (open question 1): native return markers name this
            // binary's resume table and are never saved. A context word
            // holding one is saved empty, a Context's marker field 0; the
            // resumed Process finds its native code again at its first
            // poll or return.
            var stripped = Set<Int>()
            var h = lp.isSaver ? regs.hdr : intSlot(om, lp.process, ProcessLayout.hdr)
            while h > 0 && h + Frame.context < n {
                let cw = unsafe base[h + Frame.context]
                if cw & 1 != 0 && untagged(cw) >= nativeMarkerBase {
                    stripped.insert(h + Frame.context)
                } else if cw & Oop.objectTagMask == 0, cw != 0, om.classIndex(of: Oop(raw: cw)) == WellKnown.context {
                    let mk = om.load(Oop(raw: cw), ContextLayout.marker)
                    if mk.isSmallInteger && mk.smallIntegerValue >= Int64(nativeMarkerBase) {
                        patch(Oop(raw: cw), ContextLayout.marker, Oop(smallInteger: 0))
                    }
                }
                guard let c = unsafe callerHeader(base, h) else { break }
                h = c
            }
            let stackChunks = (n + SavedScheduler.chunkWords - 1) / SavedScheduler.chunkWords
            guard stackChunks <= Header.maxSlots, let stack = array(stackChunks) else { return nil }
            om.store(lc, 2 * k, lp.process)
            om.store(lc, 2 * k + 1, stack)
            for j in 0..<stackChunks {
                let from = j * SavedScheduler.chunkWords
                let count = min(SavedScheduler.chunkWords, n - from)
                guard let ch = array(count) else { return nil }
                om.store(stack, j, ch)
                for i in 0..<count {
                    om.store(ch, i, stripped.contains(from + i) ? Oop(raw: Frame.emptyContext) : Oop(raw: unsafe base[from + i]))
                }
            }
            if lp.isSaver, case .primitive = form {
                // The primitive's answer in the image: true.
                let last = om.load(stack, stackChunks - 1)
                om.store(last, Int(om.count(of: last)) - 1, trueObj)
            }
        }
    }

    // Every saved Process's record is -1; the saver is ready, its
    // registers the resume point, at the back of its ready queue.
    for lp in live { patch(lp.process, ProcessLayout.record, Oop(smallInteger: -1)) }
    if me != .none, let lp = live.first(where: { $0.isSaver }) {
        let pc: Int
        switch form {
        case .primitive: pc = regs.pc
        case .poll(let rewind): pc = regs.pc &- rewind
        }
        if regs.hdr == 0 {
            // At the bottom of the Process: no frame (see the loader's rule).
            patch(me, ProcessLayout.pc, Oop(smallInteger: 0))
        } else {
            patch(me, ProcessLayout.pc, Oop(smallInteger: Int64(pc)))
        }
        patch(me, ProcessLayout.sp, Oop(smallInteger: Int64(lp.top)))
        patch(me, ProcessLayout.fp, Oop(smallInteger: Int64(regs.fp)))
        patch(me, ProcessLayout.hdr, Oop(smallInteger: Int64(regs.hdr)))
        patch(me, ProcessLayout.state, Oop(smallInteger: ProcessState.ready.rawValue))
        let q = queueIndex(main: intSlot(om, me, ProcessLayout.affinity) == Affinity.main,
                           priority: intSlot(om, me, ProcessLayout.priority))
        let tailAt = Priority.count * Affinity.count + q
        if queueWords[q] == nilObj {
            queueWords[q] = me
        } else {
            patch(queueWords[tailAt], ProcessLayout.next, me)
        }
        queueWords[tailAt] = me
        if case .primitive = form { om.store(state, SavedScheduler.saver, me) }
    }
    for (i, v) in queueWords.enumerated() { om.store(queues, i, v) }
    let snap = om.trySnapshot()
    for (o, i, v) in restore.reversed() { om.store(o, i, v) }
    guard let snap else { return nil }
    return image.encodedImage(snapshot: snap)
}

// MARK: - primitive 142

/// `Smalltalk primSnapshot: aNameOrNil` (primitive 142): save the image with
/// every Process in it, under the name in the host's folder (the host's
/// saver writes it), or, for nil, to the VM's host (`VM.takeSavedImages`).
/// Answers false here; the image resumes this Process after the send with
/// true. A name the rule refuses (`ImageSaveName`), a host with no folder
/// and a write the host refused answer the reason as a String, the first
/// two before anything is saved (docs/modules/image-save-path.md). Fails
/// outside a VM, when another save is in progress or the stacks do not fit
/// the heap. With no argument (`Smalltalk primSaveDirectory`): the host's
/// folder as a String, or nil where it gives none.
func savePrimitive(_ m: Machine, _ c: PrimitiveCall) -> Oop {
    let w = unsafe workerOf(m.state)
    guard let vm = unsafe w.pointee.vm, unsafe w.pointee.current != .none else { return .none }
    let held = unsafe vm.pointee.savedImages
    if c.argc == 0 { return held.saver?.folder.map { m.newString(Array($0.utf8)) } ?? m.nilObject }
    guard c.argc == 1 else { return .none }
    var name: String? = nil, saver: ImageSaver? = nil, why: String? = nil, token: Int64? = nil
    if c.arg0.isSmallInteger && held.isClaimed(c.arg0.smallIntegerValue) {
        // The host's own save (`ShellVM.snapshot(to:)`): its token.
        token = c.arg0.smallIntegerValue
    } else if c.arg0 != m.nilObject {
        let ci = c.arg0.isObject && m.om.isBytes(c.arg0) ? m.classIndex(of: c.arg0) : 0
        if ci != WellKnown.string && ci != WellKnown.symbol {
            why = "the name is not a String or a Symbol"
        } else if let b = m.om.bytesIfShort(of: c.arg0) {
            why = ImageSaveName.refusal(b)
            name = String(decoding: b, as: UTF8.self)
        } else {
            why = "the name is longer than \(ImageSaveName.maxBytes) bytes"
        }
        saver = held.saver
        if why == nil && saver == nil { why = "this host gives no place to save" }
    }
    if let why {
        unsafe vm.count(.savesRefused)
        return m.goingOn { m.newString(Array(why.utf8)) }
    }
    guard let bytes = unsafe saveImageWithProcesses(vm, w, .primitive(argc: c.argc)) else { return .none }
    if let token {
        if !held.deliver(token, bytes) { unsafe vm.count(.savesDropped) }
    } else if let name, let saver {
        // A long write touches no heap object: a blocking region for module
        // 7's rounds. No address, and no oop used after it: the bytes and
        // the name are Swift's, the image was made in a stop that is over,
        // and what follows makes its answer new.
        unsafe blockingBegin(vm, w, holdsBody: false)
        let answer = saver.save(name: name, bytes: bytes)
        unsafe blockingEnd(vm, w, holdsBody: false)
        if case .refused(let r) = answer {
            unsafe vm.count(.savesRefused)
            return m.goingOn { m.newString(Array(r.utf8)) }  // the image was made
        }
        unsafe vm.count(.savesWritten)
    } else if !held.add(bytes) {
        unsafe vm.count(.savesDropped)
    }
    return m.falseObject
}

// MARK: - the poll trigger (tests, `kajo run --snapshot-at`)

/// At a slow poll with `VMConfig.snapshotAtPoll` set: the n-th one (VM
/// wide) saves, its Process saved as preempted at this poll. Registers saved.
/// Out of line: the save's Swift arrays stay out of `pollSlow` (ARC).
@inline(never)
func snapshotAtPoll(_ vm: VMPointer, _ w: WorkerPointer, rewind: Int) {
    let n = unsafe vm.pointee.slowPolls.pointee.wrappingAdd(1, ordering: .relaxed).newValue
    guard unsafe n == vm.pointee.config.snapshotAtPoll else { return }
    if let b = unsafe saveImageWithProcesses(vm, w, .poll(rewind: rewind)), unsafe !vm.pointee.savedImages.add(b) { unsafe vm.count(.savesDropped) }
}

// MARK: - the resume

/// The number of saved Processes in a verified image.
func savedProcessCount(_ image: Image) -> Int {
    let om = image.om
    let state = image.savedScheduler
    if state == image.nilObject { return 0 }
    let list = om.load(state, SavedScheduler.processes)
    return (0..<Int(om.count(of: list))).reduce(0) { $0 + Int(om.count(of: om.load(list, $1))) / 2 }
}

/// Install a verified image's saved Processes into a VM no worker runs
/// yet, from the host worker `w` inside the VM: records, stacks, ready
/// queues, the finalization Semaphore, the next id. Answers the Processes
/// (in list order) and the saver (nil if none).
func installSavedProcesses(_ vm: VMPointer, _ w: WorkerPointer) -> (processes: [Oop], saver: Oop) {
    let image = unsafe vm.pointee.image
    let om = image.om
    let nilObj = image.nilObject
    let state = image.savedScheduler
    if state == nilObj { return ([], nilObj) }
    var installed: [Oop] = []
    let list = om.load(state, SavedScheduler.processes)
    unsafe schedLock(vm)
    for c in 0..<Int(om.count(of: list)) {
        let lc = om.load(list, c)
        for k in 0..<Int(om.count(of: lc) / 2) {
            let p = om.load(lc, 2 * k), stack = om.load(lc, 2 * k + 1)
            let sp = intSlot(om, p, ProcessLayout.sp)
            let n = sp + 1
            func word(_ i: Int) -> Oop {
                om.load(om.load(stack, i / SavedScheduler.chunkWords), i % SavedScheduler.chunkWords)
            }
            var words = unsafe vm.pointee.config.stackWords
            let needed = requiredStackWords(om, p, sp: sp, word)
            while words < needed { words *= 2 }
            let base = UnsafeMutablePointer<UInt64>.allocate(capacity: words)  // only [0, sp] is ever read
            for i in 0..<n { unsafe base[i] = word(i).raw }
            var ri = unsafe vm.pointee.sched.pointee.recordFree
            if ri >= 0 {
                unsafe vm.pointee.sched.pointee.recordFree = records(vm, ri).pointee.nextFree
            } else {
                ri = unsafe vm.pointee.sched.pointee.recordHighWater
                precondition(unsafe ri < vm.pointee.config.recordCapacity, "installSavedProcesses: no record left")
                unsafe vm.pointee.sched.pointee.recordHighWater += 1
            }
            unsafe records(vm, ri).pointee = ProcessRecord(process: p, base: base, end: base + words)
            if intSlot(om, p, ProcessLayout.state) == Int(ProcessState.ready.rawValue) {
                unsafe records(vm, ri).pointee.runnableSince = ticks()
            }
            if intSlot(om, p, ProcessLayout.state) == Int(ProcessState.waiting.rawValue) {
                unsafe records(vm, ri).pointee.waitSendLength = savedWaitSendLength(om, p, nilObject: nilObj, word)
            }
            unsafe youngNewRecordLocked(vm, ri)
            unsafe setIntSlot(w, p, ProcessLayout.record, ri)
            unsafe vm.pointee.sched.pointee.liveProcesses += 1
            installed.append(p)
        }
    }
    let queues = om.load(state, SavedScheduler.queues)
    for q in 0..<(2 * Priority.count * Affinity.count) {
        let v = om.load(queues, q)
        unsafe vm.pointee.queues[q] = v == nilObj ? 0 : v.raw
    }
    unsafe vm.pointee.sched.pointee.nextId = max(unsafe vm.pointee.sched.pointee.nextId,
                                                 om.load(state, SavedScheduler.nextId).smallIntegerValue)
    unsafe schedUnlock(vm)
    let saver = om.load(state, SavedScheduler.saver)
    let fin = om.load(state, SavedScheduler.finalization)
    if fin != nilObj {
        let h = unsafe registerPending(vm, fin)
        precondition(h >= 0, "installSavedProcesses: the pending-root table is full")
        unsafe vm.pointee.pendingLock.lock()
        unsafe vm.pointee.finalization.pointee = FinalizationState(semaphore: fin, handle: h)
        unsafe vm.pointee.pendingLock.unlock()
        // Ephemerons queued before the save: their signal was not saved.
        if om.finalizationQueueCount > 0 { unsafe pushExternal(vm, fin, handle: nil) }  // inside VM.init
    }
    // The chunks are garbage from here on.
    unsafe clearingStore(w, image.specialObjects, SpecialObjects.scheduler, nilObj)
    unsafe vm.count(.processesResumed, UInt64(installed.count))
    return (installed, saver)
}

/// The review fixes, part 2, item 19: the length of the `wait` send a
/// Process saved while waiting stands after, as `waitSemaphore` records it
/// for a live one, so a debug stop of a resumed waiter rewinds to the send
/// and proceeding waits again (part 1's item 3). The top frame's method is
/// decoded (the loader verified it already, against the depth at this
/// pc); the instruction that ends at the saved pc is the send when it is a
/// send of no argument, else 0 (the stop is after the send, as before).
/// No image format change: the length is the instruction's, read here.
private func savedWaitSendLength(_ om: ObjectMemory, _ p: Oop, nilObject: Oop, _ word: (Int) -> Oop) -> Int {
    let pc = intSlot(om, p, ProcessLayout.pc), hdr = intSlot(om, p, ProcessLayout.hdr)
    guard pc > 0, hdr > 0 else { return 0 }
    let m = word(hdr + Frame.method)
    guard m.isObject, om.isUsedReference(m), om.classIndex(of: m) == WellKnown.method else { return 0 }
    let mc = om.load(m, MethodLayout.methodClass)
    guard mc.isObject, om.isBehavior(mc) else { return 0 }
    let ci = om.load(mc, ClassLayout.classIndex)
    guard ci.isSmallInteger, ci.smallIntegerValue > 0 else { return 0 }
    var code: VerifiedCode? = nil
    guard verifyHeapMethod(om, m, classIndex: UInt64(ci.smallIntegerValue), nilObject: nilObject, traced: { code = $0 }) == nil,
          let v = code, let i = v.instructions.first(where: { $0.offset + $0.length == pc }),
          i.op == .send || i.op == .sendSuper, i.b == 0 else { return 0 }
    return i.length
}

/// Words a resumed stack needs: past sp, and past every frame's deepest
/// operand (module 2's activation check: a frame's method may push
/// `maxStack` words and a doesNotUnderstand: one more), with module 3's
/// headroom. The frames are verified.
private func requiredStackWords(_ om: ObjectMemory, _ p: Oop, sp: Int, _ word: (Int) -> Oop) -> Int {
    var need = sp + 64
    func extent(_ m: Oop, hdr: Int) -> Int {
        hdr + Frame.headerWords + Int(om.load(m, MethodLayout.maxStack).smallIntegerValue) + 8
    }
    let pc = intSlot(om, p, ProcessLayout.pc), hdr = intSlot(om, p, ProcessLayout.hdr)
    if pc < 0 {
        let m = word(0)
        need = max(need, sp + Int(om.load(m, MethodLayout.temps).smallIntegerValue) + extent(m, hdr: 0))
        return need
    }
    var h = hdr
    while h > 0 {
        need = max(need, extent(word(h + Frame.method), hdr: h))
        if word(h + Frame.callerFP) == Oop(smallInteger: 0) { break }
        h = Int(word(h + Frame.callerHdr).smallIntegerValue)
    }
    return need
}
