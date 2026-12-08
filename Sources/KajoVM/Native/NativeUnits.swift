import Synchronization

// The native tier's core, part 2 (docs/modules/native-tier-core.md "Part 2:
// units and publication"; the model: docs/models/native-tier.md): units of
// native code and the publication of a group while workers run.
//
// A unit is one module (one batch of compiled groups, Native/NativeBinding.swift)
// with its range of the one resume table. Unit 0 is the trampoline unit:
// registered at the bind, before any worker runs, never retired; the driver
// enters every unit's code through its `kajo_enter`.
//
// Publishing a group, by the publisher (the publisher thread, or a test
// calling `VM.publishNativeNext`), for one request:
//
//   1. the request: a pending root on the method from the bind on, where its
//      hash was read (`bindNative`);
//   2. the unit's resume entries, written whole into its range, then the
//      count of units registered (`NativeUnitsShared.live`, a releasing
//      store); outside participation, as the model allows;
//   3. the publisher becomes a participant (`enterVM` with a worker of its
//      own, index workerCount + 2, outside the worker table: no epoch word,
//      no rounds; it reads only method bodies, which are pinned for good);
//   4. the method's content hash computed again and compared with the
//      group's (every publication: no method epoch, part 1's position 8);
//      a mismatch drops the request (its root released);
//   5. `line.group`, then `line.activate`, each a releasing store (the model:
//      release is enough, and the order is a choice);
//   6. the bound list gains the method, its pending root now the bound
//      list's (bound methods stay roots in this part);
//   7. `leaveVM`: its unlock of the safepoint mutex orders the line stores
//      before every later stop's work (part 1, item 3); no fence is added.
//
// No lock (but the pending table's, for the request's oop and a dropped
// request's release) and no stop in a publication: the run line's
// `nativePublicationStops` counts the stops the publisher requested, 0.
//
// What part 3 adds is marked "part 3" where it goes: the unit's count of
// live groups at a publication and at an unbind (`unbindNative`), the bound
// list processed as a weak list in the final mark's stop, retirement and a
// code epoch before a range is given out again.

/// A unit: its module and its range `[base, base + count)` of the one
/// resume table; its groups (sorted by hash).
@unsafe struct NativeUnit {
    let module: NativeModule
    let base: Int
    let count: Int
    let groups: UnsafeRawPointer?
    let groupCount: Int

    /// Whether `g` is one of this unit's group records.
    func holds(_ g: UInt) -> Bool {
        guard let first = unsafe groups.map({ UInt(bitPattern: $0) }) else { return false }
        return unsafe g >= first && g < first + UInt(groupCount * GroupOffset.stride) && (g - first) % UInt(GroupOffset.stride) == 0
    }
}

/// The units registered: `live` units, unit 0 first, have their resume
/// entries written. Written by the publisher alone (a releasing store after
/// the entries), read by the verifier at a stop (acquiring). A seeded point
/// (`VMWord`): the broken order `publishLineBeforeUnit` acts on it.
struct NativeUnitsShared: ~Copyable {
    let live: VMWord<Int>
    /// The publisher thread is asked to end (the VM's shutdown).
    let shutdown: Atomic<Bool>
    init() {
        live = VMWord(0)
        shutdown = Atomic(false)
    }
}

/// One method of the bound list: the oop whose line was written (a bind at
/// start: the method, a registry root; late: the method the request's
/// pending root named at the publication), its group, the pending root that
/// holds it (-1: a registry root), and whether the verifier has hashed it.
struct NativeBound {
    var oop: UInt64
    let group: UInt
    let handle: Int
    var verified: Bool
}

/// The bound list: appended by the publisher inside participation, read by
/// the verifier at stops and by the host after the publisher ended.
struct NativeBoundList {
    var entries: [NativeBound] = []
}

/// A request: a method held by the pending root `handle` (its oop is the
/// root's value, which a forwarding stop rewrites), its unit and group.
struct NativeRequest {
    let handle: Int
    let unit: Int
    let group: UInt
}

/// The order the publisher takes the requests in.
enum NativeRequestOrder: Sendable {
    /// One request of each unit in turn: every unit is registered early and
    /// returns cross units from the first publications on.
    case roundRobin
    /// Unit by unit.
    case byUnit

    func arrange(_ perUnit: [[NativeRequest]]) -> [NativeRequest] {
        switch self {
        case .byUnit: return perUnit.flatMap { $0 }
        case .roundRobin:
            var out: [NativeRequest] = []
            let n = perUnit.map(\.count).max() ?? 0
            for i in 0..<n { for u in perUnit where i < u.count { out.append(u[i]) } }
            return out
        }
    }
}

/// Where a test's hook is called, with the request's method (raw oop).
enum NativePublishPoint: Int32 {
    /// Before the publisher becomes a participant.
    case requested = 0
    /// After the hash comparison matched, before the line stores (inside
    /// participation unless `publishOutsideParticipation`).
    case compared = 1
    /// `publishLineBeforeUnit`: after the line stores and `leaveVM`, before
    /// the unit's entries.
    case lined = 2
}

/// A test's hook at the publisher's points (C convention: it runs on the
/// publisher's thread and builds no closure in a main-actor context).
@unsafe struct NativePublishHook: @unchecked Sendable {
    var context: UnsafeMutableRawPointer? = nil
    var at: (@convention(c) (UnsafeMutableRawPointer?, Int32, UInt64) -> Void)? = nil
}

/// The publisher's state. Written before the publisher thread starts (the
/// worker, the interval, a test's hook) or by the host alone (`thread`);
/// the cursor the publishing thread moves is an allocation of its own, so
/// no two threads write one struct (ThreadSanitizer read the host's read of
/// `thread` at shutdown against the publisher's `next += 1` as a Swift
/// access race when both were fields here).
@unsafe struct NativePublisher {
    let requests: [NativeRequest]
    /// The next request: the publishing thread's alone.
    let next: UnsafeMutablePointer<Int>
    /// Its worker: a VM participant outside the worker table (index
    /// workerCount + 2), made at `VM.init`.
    var worker: WorkerPointer? = nil
    var thread: PlatformThread? = nil
    var hook = unsafe NativePublishHook()
    /// Microseconds between two publications of the publisher thread.
    var intervalUs = 0

    init(requests: [NativeRequest]) {
        unsafe self.requests = requests
        unsafe next = .allocate(capacity: 1)
        unsafe next.initialize(to: 0)
    }
}

/// Write unit `u`'s resume entries into its range of the one table (plain
/// stores: nothing can read them before a line names one of its groups,
/// which a releasing store publishes afterwards).
func writeUnitEntries(_ u: UnsafeMutablePointer<NativeUnit>, _ resume: UnsafeMutableRawPointer) {
    guard unsafe u.pointee.count > 0, let from = unsafe u.pointee.module.pointer(ModuleOffset.resume) else { return }
    unsafe (resume + u.pointee.base * ResumeOffset.stride).copyMemory(from: from, byteCount: u.pointee.count * ResumeOffset.stride)
}

/// Register units up to `unit`, in order: their entries, then the count.
private func registerUnits(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, upTo unit: Int) {
    var live = unsafe b.pointee.shared.pointee.live.load(ordering: .relaxed)
    while live <= unit {
        unsafe writeUnitEntries(b.pointee.units + live, b.pointee.resume)
        live += 1
        unsafe b.pointee.shared.pointee.live.store(live, ordering: .releasing)
        unsafe vm.count(.nativeUnitsRegistered)
    }
}

/// What one publication did.
enum NativePublishOutcome: Equatable {
    case published, dropped, none
}

/// The participants other than the publisher inside the VM now (a lock
/// read of `active`, for the counter that says a publication happened
/// while workers ran).
private func othersInside(_ vm: VMPointer, publisherInside: Bool) -> Int {
    unsafe vm.pointee.safepointLock.lock()
    let n = unsafe vm.pointee.safepoint.pointee.active
    unsafe vm.pointee.safepointLock.unlock()
    return n - (publisherInside ? 1 : 0)
}

/// The value of pending root `h` (the request's method, as a forwarding
/// stop left it).
private func pendingValue(_ vm: VMPointer, _ h: Int) -> UInt64 {
    unsafe vm.pointee.pendingLock.lock()
    let v = unsafe vm.pointee.pendingSlots[h]
    unsafe vm.pointee.pendingLock.unlock()
    return v
}

/// Publish the next request's group (steps 2 to 7 above). The caller is
/// the one thread that publishes; never a worker, never inside the VM.
func publishNext(_ vm: VMPointer) -> NativePublishOutcome {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher,
          unsafe ps.pointee.next.pointee < ps.pointee.requests.count else { return .none }
    let rq = unsafe ps.pointee.requests[ps.pointee.next.pointee]
    unsafe ps.pointee.next.pointee += 1
    let sw = unsafe vm.pointee.config.testSwitches
    let hook = unsafe ps.pointee.hook
    func at(_ p: NativePublishPoint, _ m: UInt64) { if let f = unsafe hook.at { unsafe f(hook.context, p.rawValue, m) } }
    if !sw.publishLineBeforeUnit { unsafe registerUnits(vm, b, upTo: rq.unit) }
    at(.requested, unsafe pendingValue(vm, rq.handle))
    let pw = unsafe ps.pointee.worker.unsafelyUnwrapped
    let inside = !sw.publishOutsideParticipation
    if inside { unsafe enterVM(vm, pw) }
    let running = unsafe othersInside(vm, publisherInside: inside) > 0
    let m = unsafe pendingValue(vm, rq.handle)
    let g = unsafe UnsafeRawPointer(bitPattern: rq.group).unsafelyUnwrapped
    if !sw.publishWithoutRecheck {
        unsafe vm.count(.nativeHashCompared)
        let h = unsafe nativeMethodHash(vm.pointee.om, Oop(raw: m))
        let want = unsafe (g.load(fromByteOffset: GroupOffset.h0, as: UInt64.self), g.load(fromByteOffset: GroupOffset.h1, as: UInt64.self))
        if h == nil || h! != want {
            if inside { unsafe leaveVM(vm, pw) }
            unsafe unregisterPending(vm, rq.handle)
            unsafe vm.count(.nativeRequestsDropped)
            return .dropped
        }
    }
    at(.compared, m)
    let line = unsafe b.pointee.table + Int(truncatingIfNeeded: m)
    unsafe atomicWord(line + 8).pointee.store(UInt64(rq.group), ordering: .releasing)
    unsafe atomicWord(line).pointee.store(g.load(fromByteOffset: GroupOffset.activate, as: UInt64.self), ordering: .releasing)
    // Part 3: the unit's count of live groups rises here.
    unsafe b.pointee.bound.pointee.entries.append(NativeBound(oop: m, group: rq.group, handle: rq.handle, verified: false))
    unsafe vm.count(.nativeGroupsPublished)
    if running { unsafe vm.count(.nativePublishedWhileRunning) }
    if inside { unsafe leaveVM(vm, pw) }
    if sw.publishLineBeforeUnit {
        // The broken order: the unit's entries after the line is findable
        // (and after the publisher left, so a stop can fall between).
        at(.lined, m)
        unsafe registerUnits(vm, b, upTo: rq.unit)
    }
    return .published
}

/// The publisher thread: waits until a worker is inside the VM (bounded:
/// 10 s, then it publishes anyway), then publishes every request, one at a
/// time, `intervalUs` apart, until the requests run out or the VM shuts
/// down.
func publisherLoop(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher else { return }
    let sh = unsafe b.pointee.shared
    let t0 = nanoseconds()
    while unsafe !sh.pointee.shutdown.load(ordering: .relaxed) && othersInside(vm, publisherInside: false) == 0
            && nanoseconds() &- t0 < 10_000_000_000 {
        Sleep.microseconds(50)
    }
    let gap = unsafe ps.pointee.intervalUs
    while unsafe !sh.pointee.shutdown.load(ordering: .relaxed) {
        if unsafe publishNext(vm) == .none { break }
        if gap > 0 { Sleep.microseconds(UInt32(gap)) }
    }
}

/// Start the publisher thread (`VM.start`, with late binding and
/// `VMConfig.nativePublisherThread`).
func startPublisherThread(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher else { return }
    let (t, rc) = unsafe PlatformThread.create(priority: .userInitiated, arg: UnsafeMutableRawPointer(vm)) { arg in
        let vm = unsafe arg.assumingMemoryBound(to: VMState.self)
        unsafe publisherLoop(vm)
        return nil
    }
    precondition(rc == 0, "pthread_create failed: \(rc)")
    unsafe ps.pointee.thread = t
}

/// Ask the publisher thread to end and join it (`VM.shutdown`).
func stopPublisherThread(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher, let t = unsafe ps.pointee.thread else { return }
    unsafe b.pointee.shared.pointee.shutdown.store(true, ordering: .relaxed)
    unsafe t.join()
    unsafe ps.pointee.thread = nil
}

// MARK: - the verifier at every stop

/// The world stopped: every bound line names a group of a registered unit
/// whose `activate` is the line's, on an entry that holds a CompiledMethod
/// whose hash is the group's (hashed once per bound method); and every
/// native marker in a Process's stack is an index of a registered unit's
/// range. Each failure is counted (`nativeVerifierFailures`) and traps in
/// a build that traps.
func verifyNativeAtStop(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native else { return }
    let om = unsafe vm.pointee.om
    let live = unsafe b.pointee.shared.pointee.live.load(ordering: .acquiring)
    var problems: [String] = []
    func unitOf(_ g: UInt) -> Int? {
        for u in 0..<live where unsafe b.pointee.units[u].holds(g) { return u }
        return nil
    }
    let list = unsafe b.pointee.bound
    for i in unsafe 0..<list.pointee.entries.count {
        let e = unsafe list.pointee.entries[i]
        let line = unsafe b.pointee.table + Int(truncatingIfNeeded: e.oop)
        let g = unsafe UInt(atomicWord(line + 8).pointee.load(ordering: .relaxed))
        let a = unsafe atomicWord(line).pointee.load(ordering: .relaxed)
        if g == 0 && a == 0 { continue }  // forwarded since (`unbindNative`)
        let what = "the bound line of entry \(e.oop)"
        guard g != 0 && a != 0 else { problems.append("\(what) is half written (activate \(a), group \(g))"); continue }
        guard let u = unitOf(g) else { problems.append("\(what) names a group of no registered unit (\(live) registered)"); continue }
        // Two publications wrote one line: a request whose method a forward
        // replaced was published without its comparison.
        if g != e.group { problems.append("\(what) names a group other than the one its publication wrote (unit \(u))") }
        let gp = unsafe UnsafeRawPointer(bitPattern: g).unsafelyUnwrapped
        if unsafe a != gp.load(fromByteOffset: GroupOffset.activate, as: UInt64.self) {
            problems.append("\(what) has an activate that is not its group's (unit \(u))")
        }
        let s = om.stateWord(e.oop)
        guard !EntryState.isFree(s), om.headerWord(e.oop) != 0,
              Header(raw: om.headerWord(e.oop)).classIndex == WellKnown.method else {
            problems.append("\(what) is on an entry that holds no method (state \(s), unit \(u))")
            continue
        }
        if !e.verified {
            let h = nativeMethodHash(om, Oop(raw: e.oop))
            let want = unsafe (gp.load(fromByteOffset: GroupOffset.h0, as: UInt64.self), gp.load(fromByteOffset: GroupOffset.h1, as: UInt64.self))
            if h == nil || h! != want {
                problems.append("\(what) names a group of another hash: the method's code is another method's (unit \(u))")
            } else {
                unsafe list.pointee.entries[i].verified = true
            }
        }
    }
    // Markers: every Process with a stack, its frames from the saved header.
    unsafe vm.pointee.schedLock.lock()
    for i in unsafe 0..<vm.pointee.sched.pointee.recordHighWater {
        let r = unsafe records(vm, i)
        guard unsafe r.pointee.process != .none, let base = unsafe r.pointee.base else { continue }
        let p = unsafe r.pointee.process
        let on = unsafe r.pointee.runningOn
        let hdr0 = unsafe on >= 0 ? vm.worker(on).pointee.interp.regs.hdr : Int(truncatingIfNeeded: om.load(p, ProcessLayout.hdr).smallIntegerValue)
        let top = unsafe on >= 0 ? vm.worker(on).pointee.interp.regs.sp : Int(truncatingIfNeeded: om.load(p, ProcessLayout.sp).smallIntegerValue)
        var h = hdr0
        var frames = 0
        while h > 0 && h + Frame.context <= top && frames < 1 << 20 {
            let cw = unsafe base[h + Frame.context]
            if cw & 1 != 0 && untagged(cw) >= nativeMarkerBase {
                let ix = untagged(cw) - nativeMarkerBase
                var ok = false
                for u in 0..<live where unsafe ix >= b.pointee.units[u].base && ix < b.pointee.units[u].base + b.pointee.units[u].count {
                    ok = true
                }
                if !ok { problems.append("a native marker \(ix) in a frame of record \(i) names no registered unit's range") }
            }
            guard let c = unsafe callerHeader(base, h) else { break }
            h = c
            frames += 1
        }
    }
    unsafe vm.pointee.schedLock.unlock()
    unsafe vm.count(.nativeVerifies)
    for p in problems { unsafe verifierFailed(vm, .nativeVerifierFailures, "native: " + p) }
}
