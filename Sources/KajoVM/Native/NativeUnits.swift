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
//   1. the request: a slot of the requests' weak list naming the method
//      from the bind on, where its hash was read (`bindNative`; part 2b of
//      docs/modules/native-tier-compile.md: no pending root);
//   2. the unit's resume entries, written whole into its range, then the
//      count of units registered (`NativeUnitsShared.live`, a releasing
//      store); outside participation, as the model allows;
//   3. the publisher becomes a participant (`enterVM` with a worker of its
//      own, index workerCount + 2, outside the worker table: no epoch word,
//      no rounds; it reads only method bodies, which are pinned for good);
//   4. the method's content hash computed again and compared with the
//      group's (every publication: no method epoch, part 1's position 8);
//      a mismatch drops the request; part 2b: the method is the slot's,
//      read here, inside participation, and a cleared slot (the method
//      died) drops the request as dead (`nativeRequestsDead`);
//   5. `line.group`, then `line.activate`, each a releasing store (the model:
//      release is enough, and the order is a choice);
//   6. the bound list gains the method and its slot is freed (part 3: a
//      late-bound method is no root; the list is a weak list);
//   7. `leaveVM`: its unlock of the safepoint mutex orders the line stores
//      before every later stop's work (part 1, item 3); no fence is added.
//
// No lock (but `requestLock`, briefly, for the request's slot) and no stop
// in a publication: the run line's
// `nativePublicationStops` counts the stops the publisher requested, 0.
//
// Part 3 (docs/modules/native-tier-core.md "Part 3 as built";
// Native/NativeRetirement.swift): a late-bound method is no root once it is
// published (part 2b: and before, its request holds it weakly); a unit counts its live
// groups (`NativeUnitLife.groups`: raised at step 6 inside participation,
// lowered in the stop that unbinds a group, by a forward or by death); a
// unit whose count falls to 0 in a stop retires in that stop; and the
// publisher gives a retired unit's range to the unit's next generation, or
// leaves it to the trap, only after the code epoch passed the retirement.
// A publication checks under participation that its unit is still
// registered (a stop may have retired it since the publisher chose it).
// Requests made at run time (an install of a method whose content a unit
// has, `nativeRequestAtInstall`) join a queue under `requestLock`.

/// A unit: its module and its range `[base, base + count)` of the one
/// resume table; its groups (sorted by hash).
@unsafe struct NativeUnit {
    let module: NativeModule
    let base: Int
    let count: Int
    let groups: UnsafeRawPointer?
    let groupCount: Int
    /// Part 3: the unit of generation 0 whose range this one shares (itself
    /// for a unit of generation 0), and the next generation of that range
    /// after this one (-1: none). Set at the bind, never changed.
    var range = 0
    var next = -1
    /// Part 2c: made at run time by the compile thread (its own span, no
    /// next generation: its span goes back to the allocator).
    var atRunTime = false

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
    /// Part 3a (Native/NativeHot.swift): groups published so far, bumped
    /// after each publication's line stores; a worker whose copy is behind
    /// flushes its own lookup caches at its next budget check. A hint: a
    /// stale cache costs an entry, never a fault.
    let published: Atomic<UInt64>
    /// Inlined sends, part 1a (docs/modules/inlined-sends.md): groups
    /// unbound so far, bumped in the stop that unbinds (`unbindBound`). A
    /// native poll after a stop compares it with the worker's own copy
    /// (`NativePollCounters.unbindsSeen`) and leaves for the driver when it
    /// moved or the frame's line is empty.
    let unbinds: Atomic<UInt64>
    /// The longest wait for the code epoch so far, nanoseconds: stored by
    /// the publishing thread alone, read by a host at any time (a report).
    let epochWaitMaxNs: Atomic<UInt64>
    init() {
        live = VMWord(0)
        shutdown = Atomic(false)
        published = Atomic(0)
        unbinds = Atomic(0)
        epochWaitMaxNs = Atomic(0)
    }
}

/// Part 3: a unit's states (`NativeUnitLife.state`).
enum NativeUnitState {
    /// Its entries not written (a later generation before its range is free).
    static let unregistered = 0
    /// Its entries written: its groups may be published.
    static let registered = 1
    /// Retired in the stop that emptied its last line: its range holds the
    /// trap, and the code epoch has not yet passed the retirement.
    static let retired = 2
    /// The code epoch passed: its range given to its next generation, or
    /// left to the trap.
    static let released = 3
}

/// Part 3: one unit's life. `state` is written by the publisher (registered,
/// released) and in stops (retired), read by both and by the verifier; a
/// protocol word (`VMWord`). `groups` is raised by the publisher inside
/// participation and lowered in stops; `retiredAt` and `retiredStop` are
/// written in the retirement's stop.
struct NativeUnitLife: ~Copyable {
    let state: VMWord<Int>
    let groups: Atomic<Int>
    /// The code epoch E at the retirement.
    let retiredAt: Atomic<UInt64>
    /// The stop epoch at the retirement (the broken variant that reuses on
    /// module 6's rule, every pause frees, reads it).
    let retiredStop: Atomic<UInt64>
    init() {
        state = VMWord(NativeUnitState.unregistered)
        groups = Atomic(0)
        retiredAt = Atomic(0)
        retiredStop = Atomic(0)
    }
}

/// One method of the bound list: the oop whose line was written (a bind at
/// start: the method, a registry root; late: the method the request's slot
/// named at the publication), its group, a handle no longer used (-1), and
/// whether the verifier has hashed it.
struct NativeBound {
    var oop: UInt64
    let group: UInt
    let handle: Int
    var verified: Bool
}

/// The bound list: appended by the publisher inside participation, read by
/// the verifier at stops and by the host after the publisher ended.
///
/// Part 3: `index` finds a method's entry (an unbind by a forward); the list
/// loses a method when it is unbound, by a forward or by death; `died` is
/// what the death pass of the broken variant `nativeDeathBeforeBound`
/// unbound before the final mark's bound held, checked when it does.
struct NativeBoundList {
    var entries: [NativeBound] = []
    var index: [UInt64: Int] = [:]
    var died: [UInt64] = []
    /// The native verifier's last messages (`nativeVerifierFailed`).
    var messages: [String] = []
    /// Part 2b, step 3: the event count (`NativeBinding.verifyEvents`) at
    /// the verifier's last run; written by the verifier, in a stop.
    var verifiedAt: UInt64 = 0
    /// Inlined sends, part 1a (docs/modules/inlined-sends.md; the model's
    /// `dependency`): the methods a bound group's code names besides its
    /// own, by the bound method's oop, each with the hash it had at the
    /// publication. A raw side table: oops as numbers, held by nothing (a
    /// dependency's death or forward unbinds the group in that stop). Written
    /// at a publication inside the publisher's participation, with the line;
    /// read and cut in stops.
    var deps: [UInt64: NativeDeps] = [:]
    /// Dependencies a stop found dead or forwarded, for the verifier at the
    /// end of that stop: no bound group may still name one.
    var depsGone: [UInt64] = []
    /// Inlined sends, part 1b, step 0, item 2: the index from a dependency
    /// to the bound methods whose groups name it, written and cut with
    /// `deps` (`recordDeps`, `remove(at:)`): a forward and a death pass read
    /// it in place of a scan of every group's dependencies.
    var depIndex: [UInt64: [UInt64]] = [:]
    /// Inlined sends, part 1b, step 0, item 1 (the model's
    /// `republishAfterCodeEpoch`): a method whose group was unbound for a
    /// dependency or by the seam, by its oop, and the code epoch E of that
    /// stop. It is published again only once every worker's code epoch word
    /// is past E (`nativeRebindWait`). Written in stops and by the publisher
    /// inside its participation; a key whose method died or was forwarded
    /// is cut in that stop.
    var rebindAfter: [UInt64: UInt64] = [:]
    /// Inlined sends, part 1b: the sites the lowering inlined into a bound
    /// method's group (its report), for the verifier: a group with inlined
    /// sends and no dependency recorded is a failure.
    var inlineSites: [UInt64: Int] = [:]

    /// The bound methods whose groups name `d` (the index).
    func dependents(of d: UInt64) -> [UInt64] {
        depIndex[d] ?? []
    }

    /// The bound methods whose groups name `d`, by a scan of every group's
    /// dependencies (part 1a's form; the index's measurement compares it).
    func dependentsByScan(of d: UInt64) -> [UInt64] {
        deps.compactMap { $0.value.oops.contains(d) ? $0.key : nil }
    }

    /// Record method `m`'s group's dependencies and index them.
    mutating func recordDeps(_ m: UInt64, _ d: NativeDeps) {
        if deps[m] != nil { cutDeps(m) }
        deps[m] = d
        for o in d.oops where !(depIndex[o]?.contains(m) ?? false) { depIndex[o, default: []].append(m) }
    }

    /// Cut method `m`'s dependencies and their index entries.
    mutating func cutDeps(_ m: UInt64) {
        guard let d = deps.removeValue(forKey: m) else { return }
        for o in d.oops {
            depIndex[o]?.removeAll { $0 == m }
            if depIndex[o]?.isEmpty ?? false { depIndex[o] = nil }
        }
    }

    mutating func append(_ b: NativeBound) {
        index[b.oop] = entries.count
        entries.append(b)
    }

    /// Remove entry `i` (the last takes its place).
    mutating func remove(at i: Int) {
        let gone = entries[i].oop
        let last = entries.count - 1
        if i != last {
            entries[i] = entries[last]
            index[entries[i].oop] = i
        }
        entries.removeLast()
        index[gone] = nil
        cutDeps(gone)
        inlineSites[gone] = nil
    }
}

/// Inlined sends, part 1a: what a bound group's code names besides its own
/// method, and each one's content hash at the publication.
struct NativeDeps {
    var oops: [UInt64]
    var hashes: [(UInt64, UInt64)]
}

/// Inlined sends, part 1a: dependencies declared for a method's next
/// publication (the test seam `VM.declareNativeDependencies`, in place of
/// inlined code): the method's oop at the declaration, the request slots
/// that name each dependency (the requests' weak list: a death clears one,
/// a forward rewrites it) and the oop each named then (what was compiled
/// in). Under `requestLock`.
struct NativeDepDeclaration {
    /// Part 1b: the declared method by a slot of the weak list (no raw oop
    /// across a stop); -1 for the callees a request carries.
    let methodSlot: Int
    let slots: [Int]
    let oops: [UInt64]
}

/// A request: a method named by `slot` of the requests' weak list
/// (`NativeRequestList`; part 2b of docs/modules/native-tier-compile.md:
/// no root holds it, a death stop clears the slot, a forwarding stop
/// rewrites it), its unit and group. Part 3: `atRunTime` for a request an
/// install made; its unit is the range's generation 0, and the publisher
/// chooses the generation.
struct NativeRequest {
    let slot: Int
    let unit: Int
    let group: UInt
    var atRunTime = false
    /// The range holder a run-time request was deferred past (-1: none):
    /// once another unit holds the range, the request goes into it.
    var waitedPast = -1
    /// Part 3a's broken variant `jitRequestNoSlot`: the method's raw oop
    /// (slot -1). 0 otherwise.
    var raw: UInt64 = 0
    /// Inlined sends, part 1b: the slots of the requests' weak list that
    /// name the callees the asking worker guessed for the method's plain
    /// sends (-1: none), at most four, taken with the request under
    /// `requestLock` (no allocation there); the compile thread reads them at
    /// the facts' read and frees them, keeping those whose callee was
    /// compiled in as the group's dependencies (`deps`) until the batch's
    /// publications end.
    var g0 = -1, g1 = -1, g2 = -1, g3 = -1
    var deps: [NativeReqDep] = []

    var guessSlots: [Int] { [g0, g1, g2, g3].filter { $0 >= 0 } }
    mutating func setGuess(_ i: Int, _ s: Int) {
        switch i {
        case 0: g0 = s
        case 1: g1 = s
        case 2: g2 = s
        default: g3 = s
        }
    }
    mutating func clearGuesses() { (g0, g1, g2, g3) = (-1, -1, -1, -1) }
}

/// Inlined sends, part 1b: a callee compiled into a group, by the slot of
/// the requests' weak list that named it and the oop it named then.
struct NativeReqDep {
    let slot: Int
    let oop: UInt64
}

/// Part 3: one reuse of a range, for the verifier at the next stop: the
/// unit that took it, the one it was taken from, the retirement's code
/// epoch and the smallest code epoch word a worker had when the range was
/// given (`codeQuiescent` when none was inside native code).
struct NativeReuse {
    let unit: Int
    let from: Int
    let retiredAt: UInt64
    let smallestWord: UInt64
    let worker: Int
    /// Part 3's follow-up: the smallest word read again at the reuse itself
    /// (inside participation), and whose it is.
    let wordAtReuse: UInt64
    let workerAtReuse: Int
}

/// Part 2b (docs/modules/native-tier-compile.md; the model's
/// `weakRequest`): the requests' methods, a weak list. A slot holds a
/// method's oop from its request until the request ends (published,
/// dropped, or no unit takes it), 0 once a death stop cleared it. No root
/// holds the method: a method that dies before its turn is never bound.
/// Who reads and writes it, each under `requestLock`: the bind (before any
/// worker runs) and an install (`nativeRequestAtInstall`, in its stop or
/// inside the VM) take a slot; the publisher reads it only inside its
/// participation (`publishNext`, after `enterVM`) and frees it with the
/// request; the death pass clears a dead method's slot and the forwarding
/// stop rewrites a forwarded method's (`nativeForwardRequests`), both with
/// the world stopped; the verifier at a stop reads every slot.
struct NativeRequestList {
    var oops: [UInt64] = []
    var free: [Int] = []
    /// Slots in use (cleared ones among them).
    var live = 0

    mutating func take(_ m: UInt64) -> Int {
        live += 1
        if let s = free.popLast() { oops[s] = m; return s }
        oops.append(m)
        return oops.count - 1
    }

    mutating func release(_ s: Int) {
        oops[s] = 0
        free.append(s)
        live -= 1
    }
}

/// Part 3: what the publisher and the stops share under `requestLock`: the
/// requests made at run time, the reuses the verifier has not read, and
/// whether a retirement or the shutdown wants the publisher awake. Part 2b:
/// the requests' weak list.
struct NativeRequestQueue {
    var items: [NativeRequest] = []
    var reuses: [NativeReuse] = []
    var wake = false
    var list = NativeRequestList()
    /// Inlined sends, part 1a: dependencies declared for methods' next
    /// publications (the test seam).
    var depDeclarations: [NativeDepDeclaration] = []
    /// Part 3a: when the oldest request now queued was queued (the compile
    /// thread gathers for `NativeJitConfig.gatherUs` after it).
    var firstAt: UInt64 = 0
}

/// Part 3: the publisher thread's own state (only the publishing thread
/// reads or writes it while it lives: `NativePublisherOwner`): the next
/// request of the bind's, the unit that holds each range now, the requests
/// made at run time that wait for a range's next generation, and the start
/// of the current wait for the code epoch.
struct NativePublisherOwn {
    var next = 0
    var holder: [Int] = []
    var deferred: [Int: [NativeRequest]] = [:]
    var ready: [NativeRequest] = []
    var epochWaitStart: UInt64 = 0
    /// Inlined sends, part 1b, step 0, item 1: requests deferred until the
    /// code epoch passed the stop that unbound their method (the E each
    /// waits past); `serviceRetired` makes them ready again.
    var rebindDeferred: [(rq: NativeRequest, after: UInt64)] = []
    /// Part 2c: the compile thread's own state (Native/NativeCompile.swift).
    var compile = NativeCompileOwn()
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
    /// Before the publisher becomes a participant. Part 2b: the value is the
    /// request's slot as read under `requestLock` for the test to compare
    /// (0 when a death cleared it); the publisher never uses it.
    case requested = 0
    /// After the hash comparison matched, before the line stores (inside
    /// participation unless `publishOutsideParticipation`).
    case compared = 1
    /// `publishLineBeforeUnit`: after the line stores and `leaveVM`, before
    /// the unit's entries.
    case lined = 2
    /// Part 3's follow-up: `serviceRetired`, after a retired unit's range
    /// was handled (given out, left to the trap, or left to wait), before
    /// the next unit's state is read; outside participation. The value is
    /// the unit's index, not a method.
    case serviced = 3
    /// Part 2c: the compile thread, for each request of a batch before it
    /// enters to read the facts (outside participation); the value is the
    /// slot's method as read under `requestLock`.
    case factsRequested = 4
    /// Part 2c: the compile thread after the batch's lowering, before each
    /// method's publication (outside participation); the value is the
    /// method whose facts were read.
    case lowered = 5
}

/// A test's hook at the publisher's points (C convention: it runs on the
/// publisher's thread and builds no closure in a main-actor context).
@unsafe struct NativePublishHook: @unchecked Sendable {
    var context: UnsafeMutableRawPointer? = nil
    var at: (@convention(c) (UnsafeMutableRawPointer?, Int32, UInt64) -> Void)? = nil
}

/// Whose the publishing thread's own state is now
/// (docs/modules/jit-report-race.md). While that thread lives no other
/// thread reads or copies the state: a host stop does not park the compile
/// thread outside the VM, where it writes most of its record, so a stop is
/// no permission to read it. A host reads `NativePublisher.handed` and the
/// atomics of `NativeUnitsShared`. The one way to the state, `own` on the
/// publisher's pointer, asks here. ThreadSanitizer is no substitute: it does
/// not see the copy of a whole struct that holds references (the compiler's
/// outlined copy carries no instrumentation).
struct NativePublisherOwner: ~Copyable {
    /// The publishing thread's port; `starting` from before the thread is
    /// made until it runs; 0 when there is none (before the start, after the
    /// join, a test that drives the steps on its own thread).
    let thread = Atomic<UInt64>(0)
    static let starting = UInt64.max

    /// The calling thread may use the state.
    var mayUse: Bool {
        let t = thread.load(ordering: .relaxed)
        return t == 0 || t == UInt64(ThisThread.port())
    }
}

/// One use of the publishing thread's own state that the check refused, in
/// words: what the owner word read just after the check, the calling
/// thread's port, and what the caller is. Kept with no lock, since the
/// caller may be inside the VM or hold any of its locks, and since the
/// binding's list of messages is written inside participations and stops
/// only. The first `kept` of a VM are kept; `VM.nativeVerifierMessages` puts
/// them into text.
struct NativePublisherMisuse: ~Copyable {
    static let kept = 4
    static let free: UInt32 = 0, taken: UInt32 = 1, written: UInt32 = 2
    /// Taken by the caller that writes the three words, then stored
    /// `written` (releasing; the reader's load acquires).
    let state = Atomic<UInt32>(NativePublisherMisuse.free)
    let owner = Atomic<UInt64>(0)
    let caller = Atomic<UInt32>(0)
    /// A worker's index, or one of the three below.
    let who = Atomic<Int>(0)
    static let neither = -1, mainThread = -2, publishingThread = -3

    /// The failure's text (`docs/INVARIANTS.md`, NAT-15).
    static func text(owner: UInt64, caller: UInt32, who: Int) -> String {
        let word = owner == 0 ? "none" : owner == NativePublisherOwner.starting ? "starting" : "port \(owner)"
        let name = switch who {
        case neither: "neither a worker of the VM nor the main thread"
        case mainThread: "the process's main thread"
        case publishingThread: "the publishing thread itself, whose port changed"
        default: "worker \(who) of the VM"
        }
        return "the publishing thread's own state used by another thread while it lives: the owner word reads \(word), "
            + "the caller's port is \(caller), the caller is \(name)"
    }
}

/// The publisher's state. Written before the publisher thread starts (the
/// worker, the interval, a test's hook) or by the host alone (`thread`);
/// the cursor the publishing thread moves is an allocation of its own, so
/// no two threads write one struct (ThreadSanitizer read the host's read of
/// `thread` at shutdown against the publisher's `next += 1` as a Swift
/// access race when both were fields here).
@unsafe struct NativePublisher {
    let requests: [NativeRequest]
    /// The next request and the rest of the publishing thread's own state,
    /// reached through `own` on the publisher's pointer (below) only.
    fileprivate let ownState: UnsafeMutablePointer<NativePublisherOwn>
    let owner: UnsafeMutablePointer<NativePublisherOwner>
    /// The uses the check refused (`NativePublisherMisuse.kept` of them).
    fileprivate let misuses: UnsafeMutablePointer<NativePublisherMisuse>
    fileprivate let vm: VMPointer?
    /// The compile thread's record as it last handed it over
    /// (`handOverRecord`), for any thread. The lock is a leaf: it is held
    /// for one assignment or one copy, never across a safepoint, a
    /// participation, a wait or the lowering, and nothing is taken under it.
    /// The compile thread takes it holding no lock and outside the VM; a
    /// host takes it inside its stop or with none.
    let handed: LockedState<NativeCompileRecord>
    /// Its worker: a VM participant outside the worker table (index
    /// workerCount + 2), made at `VM.init`.
    var worker: WorkerPointer? = nil
    var thread: PlatformThread? = nil
    var hook = unsafe NativePublishHook()
    /// Microseconds between two publications of the publisher thread.
    var intervalUs = 0

    init(requests: [NativeRequest], ranges: Int, vm: VMPointer?) {
        unsafe self.requests = requests
        unsafe self.vm = vm
        unsafe ownState = .allocate(capacity: 1)
        var o = NativePublisherOwn()
        o.holder = Array(0..<ranges)
        unsafe ownState.initialize(to: o)
        unsafe owner = .allocate(capacity: 1)
        unsafe owner.initialize(to: NativePublisherOwner())
        unsafe misuses = .allocate(capacity: NativePublisherMisuse.kept)
        for i in 0..<NativePublisherMisuse.kept { unsafe (misuses + i).initialize(to: NativePublisherMisuse()) }
        unsafe handed = .make(NativeCompileRecord())
    }

    /// Free what `init` allocated (no publishing thread lives).
    func free() {
        unsafe ownState.deinitialize(count: 1)
        unsafe ownState.deallocate()
        unsafe owner.deinitialize(count: 1)
        unsafe owner.deallocate()
        unsafe misuses.deinitialize(count: NativePublisherMisuse.kept)
        unsafe misuses.deallocate()
        unsafe handed.free()
    }
}

extension UnsafeMutablePointer where Pointee == NativePublisher {
    /// The publishing thread's own state, for that thread alone while it
    /// lives (`NativePublisherOwner`): any other caller is a native verifier
    /// failure (counted; a trap in a build that traps). On the pointer, so
    /// that only the fields read here are loaded, never `thread`, which the
    /// host writes.
    var own: UnsafeMutablePointer<NativePublisherOwn> {
        if unsafe !pointee.owner.pointee.mayUse { unsafe publisherStateMisused(self) }
        return unsafe pointee.ownState
    }

    /// The texts of the refused uses that were kept, the first one first
    /// (any thread).
    var misuseMessages: [String] {
        var out: [String] = []
        for i in 0..<NativePublisherMisuse.kept {
            let m = unsafe pointee.misuses + i
            guard unsafe m.pointee.state.load(ordering: .acquiring) == NativePublisherMisuse.written else { continue }
            out.append(unsafe NativePublisherMisuse.text(owner: m.pointee.owner.load(ordering: .relaxed),
                                                         caller: m.pointee.caller.load(ordering: .relaxed),
                                                         who: m.pointee.who.load(ordering: .relaxed)))
        }
        return out
    }
}

/// The check refused the calling thread: say who it is, keep it, count it.
/// Takes no lock of the VM (`NativePublisherMisuse`).
@inline(never)
private func publisherStateMisused(_ ps: UnsafeMutablePointer<NativePublisher>) {
    let owner = unsafe ps.pointee.owner.pointee.thread.load(ordering: .relaxed)
    let caller = ThisThread.port()
    var who = NativePublisherMisuse.neither
    if owner != 0 && owner != NativePublisherOwner.starting && ThisThread.hasPort(UInt32(truncatingIfNeeded: owner)) {
        who = NativePublisherMisuse.publishingThread
    } else if ThisThread.isMain {
        who = NativePublisherMisuse.mainThread
    } else if let vm = unsafe ps.pointee.vm {
        for i in unsafe 0..<vm.pointee.workerCount {
            // 0: a worker with no thread of its own (the main worker, the
            // host's), or one that has not run yet.
            let port = unsafe vm.shared(i).pointee.machThread.load(ordering: .relaxed)
            if port != 0 && ThisThread.hasPort(port) { who = i; break }
        }
    }
    for i in 0..<NativePublisherMisuse.kept {
        let m = unsafe ps.pointee.misuses + i
        guard unsafe m.pointee.state.compareExchange(expected: NativePublisherMisuse.free, desired: NativePublisherMisuse.taken,
                                                     ordering: .relaxed).exchanged else { continue }
        unsafe m.pointee.owner.store(owner, ordering: .relaxed)
        unsafe m.pointee.caller.store(caller, ordering: .relaxed)
        unsafe m.pointee.who.store(who, ordering: .relaxed)
        unsafe m.pointee.state.store(NativePublisherMisuse.written, ordering: .releasing)
        break
    }
    let what = NativePublisherMisuse.text(owner: owner, caller: caller, who: who)
    guard let vm = unsafe ps.pointee.vm else { preconditionFailure("kajo verify: native: \(what)") }
    unsafe verifierFailed(vm, .nativeVerifierFailures, "native: " + what)
}

/// Write unit `u`'s resume entries into its range of the one table (plain
/// stores: nothing can read them before a line names one of its groups,
/// which a releasing store publishes afterwards).
func writeUnitEntries(_ u: UnsafeMutablePointer<NativeUnit>, _ resume: UnsafeMutableRawPointer) {
    guard unsafe u.pointee.count > 0, let from = unsafe u.pointee.module.pointer(ModuleOffset.resume) else { return }
    unsafe (resume + u.pointee.base * ResumeOffset.stride).copyMemory(from: from, byteCount: u.pointee.count * ResumeOffset.stride)
}

/// Register units of generation 0 up to `unit`, in order: their entries,
/// then each one's state and the count.
private func registerUnits(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, upTo unit: Int) {
    var live = unsafe b.pointee.shared.pointee.live.load(ordering: .relaxed)
    while unsafe live <= unit && live < b.pointee.generation0 {
        unsafe writeUnitEntries(b.pointee.units + live, b.pointee.resume)
        unsafe b.pointee.lives[live].state.store(NativeUnitState.registered, ordering: .releasing)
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

/// Part 2b: a slot of the requests' weak list for method `m`.
func takeRequestSlot(_ b: UnsafeMutablePointer<NativeBinding>, _ m: UInt64) -> Int {
    unsafe b.pointee.requestLock.lock()
    defer { unsafe b.pointee.requestLock.unlock() }
    return unsafe b.pointee.queue.pointee.list.take(m)
}

/// Part 3a: what request `rq` names now: its slot's method, or the raw oop
/// of the broken variant `jitRequestNoSlot` (slot -1).
func requestMethod(_ b: UnsafeMutablePointer<NativeBinding>, _ rq: NativeRequest) -> UInt64 {
    rq.slot < 0 ? rq.raw : unsafe requestMethod(b, rq.slot)
}

/// Part 2b: what slot `s` names now (0: cleared by a death). The publisher
/// calls it only inside its participation, so no stop falls between the
/// read and the publication (the model's `readRequestInside`).
func requestMethod(_ b: UnsafeMutablePointer<NativeBinding>, _ s: Int) -> UInt64 {
    unsafe b.pointee.requestLock.lock()
    defer { unsafe b.pointee.requestLock.unlock() }
    return unsafe b.pointee.queue.pointee.list.oops[s]
}

/// Part 1b: a request ended before its guesses were read: its slot and its
/// guesses' slots are free.
func releaseRequest(_ b: UnsafeMutablePointer<NativeBinding>, _ rq: NativeRequest) {
    unsafe releaseRequestSlot(b, rq.slot)
    for s in rq.guessSlots { unsafe releaseRequestSlot(b, s) }
}

/// Part 2b: the request ended; its slot is free (part 3a: none for the
/// broken variant's raw request, slot -1).
func releaseRequestSlot(_ b: UnsafeMutablePointer<NativeBinding>, _ s: Int) {
    guard s >= 0 else { return }
    unsafe b.pointee.requestLock.lock()
    unsafe b.pointee.queue.pointee.list.release(s)
    unsafe b.pointee.requestLock.unlock()
}

/// Part 2b: the forwarding stop rewrites every slot that names a method of
/// `map`'s to the method it is forwarded to, as `forwardPendingRoots`
/// rewrites a pending root (the publisher's comparison then decides: the
/// new method's content is the group's, or the request is dropped). The
/// broken variant `nativeForwardLeavesRequest` leaves them. World stopped.
/// Answers the slots rewritten.
@discardableResult
func nativeForwardRequests(_ vm: VMPointer, _ map: [UInt64: UInt64]) -> Int {
    guard let b = unsafe vm.pointee.native, unsafe !vm.pointee.config.nativeCompileSwitches.nativeForwardLeavesRequest else { return 0 }
    var n = 0
    unsafe b.pointee.requestLock.lock()
    for i in unsafe 0..<b.pointee.queue.pointee.list.oops.count {
        if let t = unsafe map[b.pointee.queue.pointee.list.oops[i]] {
            unsafe b.pointee.queue.pointee.list.oops[i] = t
            n += 1
        }
    }
    unsafe b.pointee.requestLock.unlock()
    if n > 0 { unsafe nativeVerifyEvent(b) }
    return n
}

/// Part 2b: whether `m` names a CompiledMethod's entry (not free, a method's
/// header): the publisher's check of what a slot gave it, and the
/// verifier's of every slot.
func requestNamesAMethod(_ om: ObjectMemory, _ m: UInt64) -> Bool {
    let s = om.stateWord(m)
    return !EntryState.isFree(s) && om.headerWord(m) != 0 && Header(raw: om.headerWord(m)).classIndex == WellKnown.method
}

/// Part 3: the next request: a run-time request a reuse made ready again,
/// the bind's next, or the next made at run time.
func takeRequest(_ b: UnsafeMutablePointer<NativeBinding>, _ ps: UnsafeMutablePointer<NativePublisher>, hold: Bool = false) -> NativeRequest? {
    let own = unsafe ps.own
    if unsafe !own.pointee.ready.isEmpty { return unsafe own.pointee.ready.removeFirst() }
    if unsafe own.pointee.next < ps.pointee.requests.count {
        let rq = unsafe ps.pointee.requests[own.pointee.next]
        unsafe own.pointee.next += 1
        return rq
    }
    // Part 2b's forcing seam (`holdRunTimeRequests`): run-time requests wait.
    if hold { return nil }
    unsafe b.pointee.requestLock.lock()
    defer { unsafe b.pointee.requestLock.unlock() }
    guard unsafe !b.pointee.queue.pointee.items.isEmpty else { return nil }
    return unsafe b.pointee.queue.pointee.items.removeFirst()
}

/// Part 3: where request `rq` goes now: a registered unit and its group of
/// the request's content; later (its range's next generation is to take
/// it: the range holder is retired, or the request was made at run time
/// and a later generation exists); or nowhere (its range retired with no
/// later generation).
private enum NativeTarget {
    case unit(Int, UInt)
    case later(Int, Int)
    case nowhere
}

private func resolve(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ ps: UnsafeMutablePointer<NativePublisher>,
                     _ rq: NativeRequest) -> NativeTarget {
    let sw = unsafe vm.pointee.config.testSwitches
    let r = unsafe b.pointee.units[rq.unit].range
    let h = unsafe ps.own.pointee.holder[r]
    if unsafe !sw.publishLineBeforeUnit && h < b.pointee.generation0 { unsafe registerUnits(vm, b, upTo: h) }
    let st = unsafe b.pointee.lives[h].state.load(ordering: .acquiring)
    let next = unsafe b.pointee.units[h].next
    switch st {
    case NativeUnitState.registered:
        // A request made at run time waits for the range's next generation
        // (code compiled later goes into a later unit, as the next module's
        // compiler would make a new one), unless a later generation took the
        // range since it waited, or the holder has no live group (a unit
        // retires only when a stop empties its last line, so an empty one
        // would keep its range, and every request waiting for it, for good).
        let live = unsafe b.pointee.lives[h].groups.load(ordering: .relaxed)
        if rq.atRunTime && next >= 0 && live > 0 && (rq.waitedPast < 0 || rq.waitedPast == h) { return .later(r, h) }
    case NativeUnitState.unregistered:
        // The broken order `publishLineBeforeUnit` only.
        break
    default:
        return next >= 0 ? .later(r, h) : .nowhere
    }
    if h == rq.unit { return .unit(h, rq.group) }
    let g = unsafe UnsafeRawPointer(bitPattern: rq.group).unsafelyUnwrapped
    let hash = unsafe (g.load(fromByteOffset: GroupOffset.h0, as: UInt64.self), g.load(fromByteOffset: GroupOffset.h1, as: UInt64.self))
    guard let found = unsafe b.pointee.units[h].module.group(hash: hash) else { return .nowhere }
    return unsafe .unit(h, UInt(bitPattern: found))
}

/// Publish the next request's group (steps 2 to 7 above). The caller is
/// the one thread that publishes; never a worker, never inside the VM.
/// Part 3: retired ranges whose code epoch passed are released first
/// (`serviceRetired`, which does not wait).
func publishNext(_ vm: VMPointer) -> NativePublishOutcome {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher else { return .none }
    unsafe serviceRetired(vm, b, ps)
    let sw = unsafe vm.pointee.config.testSwitches
    let hook = unsafe ps.pointee.hook
    func at(_ p: NativePublishPoint, _ m: UInt64) { if let f = unsafe hook.at { unsafe f(hook.context, p.rawValue, m) } }
    while true {
        guard let rq = unsafe takeRequest(b, ps, hold: vm.pointee.config.nativeCompileSwitches.holdRunTimeRequests) else { return .none }
        let target = unsafe resolve(vm, b, ps, rq)
        let unit: Int, group: UInt
        switch target {
        case .later(let r, let h):
            var w = rq
            w.waitedPast = h
            unsafe ps.own.pointee.deferred[r, default: []].append(w)
            unsafe vm.count(.nativeRequestsDeferred)
            continue
        case .nowhere:
            unsafe releaseRequestSlot(b, rq.slot)
            unsafe vm.count(.nativeRequestsNoUnit)
            return .dropped
        case .unit(let u, let g):
            unit = u
            group = g
        }
        // Part 2b: the slot's value for the test's hook, read under the lock;
        // the publisher reads it again inside participation and uses that.
        // The broken variant `nativeRequestReadOutside` uses this reading.
        let early = unsafe requestMethod(b, rq.slot)
        at(.requested, early)
        let pw = unsafe ps.pointee.worker.unsafelyUnwrapped
        let inside = !sw.publishOutsideParticipation
        if inside { unsafe enterVM(vm, pw) }
        // Part 3: the unit is still registered (a stop since `resolve` may
        // have retired it: its last line emptied). No stop falls between
        // this check and the line stores, the publisher being a participant.
        let st = unsafe b.pointee.lives[unit].state.load(ordering: .acquiring)
        if st != NativeUnitState.registered && !(sw.publishLineBeforeUnit && st == NativeUnitState.unregistered) {
            if inside { unsafe leaveVM(vm, pw) }
            let r = unsafe b.pointee.units[unit].range
            unsafe ps.own.pointee.deferred[r, default: []].append(rq)
            unsafe vm.count(.nativeRequestsDeferred)
            continue
        }
        let running = unsafe othersInside(vm, publisherInside: inside) > 0
        // Part 2b: the request's method, read inside participation. A slot a
        // death cleared is a dead request: dropped and counted. One that
        // names no method's entry is the fault the model's rules keep out (a
        // death that left the slot, a forward that did not rewrite it, a
        // reading from before the participation): a verifier failure, and
        // the request is dropped without reading the entry further.
        let m = unsafe vm.pointee.config.nativeCompileSwitches.nativeRequestReadOutside ? early : requestMethod(b, rq.slot)
        if m == 0 {
            if inside { unsafe leaveVM(vm, pw) }
            unsafe releaseRequestSlot(b, rq.slot)
            unsafe vm.count(.nativeRequestsDead)
            return .dropped
        }
        if unsafe !requestNamesAMethod(vm.pointee.om, m) {
            unsafe nativeVerifierFailed(vm, b, "the publisher's request names entry \(m), which holds no method (a freed entry read)")
            if inside { unsafe leaveVM(vm, pw) }
            unsafe releaseRequestSlot(b, rq.slot)
            unsafe vm.count(.nativeRequestsDropped)
            return .dropped
        }
        // Part 3: a method asked for twice (installed twice) is bound once
        // (a recheck too: the broken variant without one skips it).
        if unsafe !sw.publishWithoutRecheck && nativeGroup(b.pointee.table, m) != nil {
            if inside { unsafe leaveVM(vm, pw) }
            unsafe releaseRequestSlot(b, rq.slot)
            unsafe vm.count(.nativeRequestsAlreadyBound)
            return .dropped
        }
        // Inlined sends, part 1b, step 0, item 1: not again before the code
        // epoch passed the stop that unbound it.
        if inside, let e = unsafe nativeRebindWait(vm, b, m) {
            unsafe leaveVM(vm, pw)
            unsafe nativeRebindDefer(vm, ps, rq, e)
            return .dropped
        }
        let g = unsafe UnsafeRawPointer(bitPattern: group).unsafelyUnwrapped
        if !sw.publishWithoutRecheck {
            unsafe vm.count(.nativeHashCompared)
            let h = unsafe nativeMethodHash(vm.pointee.om, Oop(raw: m))
            let want = unsafe (g.load(fromByteOffset: GroupOffset.h0, as: UInt64.self), g.load(fromByteOffset: GroupOffset.h1, as: UInt64.self))
            if h == nil || h! != want {
                if inside { unsafe leaveVM(vm, pw) }
                unsafe releaseRequestSlot(b, rq.slot)
                unsafe vm.count(.nativeRequestsDropped)
                return .dropped
            }
        }
        // Inlined sends, part 1a: the dependencies' slots read again.
        let deps = unsafe publicationDeps(vm, b, m)
        if case .stale = deps {
            if inside { unsafe leaveVM(vm, pw) }
            unsafe releaseRequestSlot(b, rq.slot)
            unsafe vm.count(.nativeDepPublishDropped)
            return .dropped
        }
        at(.compared, m)
        let line = unsafe b.pointee.table + Int(truncatingIfNeeded: m)
        unsafe atomicWord(line + 8).pointee.store(UInt64(group), ordering: .releasing)
        unsafe atomicWord(line).pointee.store(g.load(fromByteOffset: GroupOffset.activate, as: UInt64.self), ordering: .releasing)
        // Part 3: the unit's count of live groups rises; the bound list holds
        // the method weakly (its pending root goes: a bound method is no
        // root, and dies in an old-space cycle like any other object).
        unsafe b.pointee.lives[unit].groups.wrappingAdd(1, ordering: .relaxed)
        unsafe b.pointee.bound.pointee.append(NativeBound(oop: m, group: group, handle: -1, verified: false))
        unsafe recordNativeDeps(vm, b, m, deps)
        unsafe nativeVerifyEvent(b)
        unsafe releaseRequestSlot(b, rq.slot)
        unsafe vm.count(.nativeGroupsPublished)
        if running { unsafe vm.count(.nativePublishedWhileRunning) }
        if inside { unsafe leaveVM(vm, pw) }
        if sw.publishLineBeforeUnit {
            // The broken order: the unit's entries after the line is findable
            // (and after the publisher left, so a stop can fall between).
            at(.lined, m)
            unsafe registerUnits(vm, b, upTo: unit)
        }
        return .published
    }
}

/// The publisher thread: waits until a worker is inside the VM (bounded:
/// 10 s, then it publishes anyway), then publishes every request, one at a
/// time, `intervalUs` apart, until the VM shuts down. Part 3: it lives until
/// the shutdown, since requests come at run time and retirements want
/// their ranges released; with nothing to do it waits untimed on
/// `requestCond` (a request, a retirement or the shutdown signals it), and
/// 100 µs at a time only while a retirement waits for the code epoch.
func publisherLoop(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native, unsafe b.pointee.publisher != nil else { return }
    let sh = unsafe b.pointee.shared
    let t0 = nanoseconds()
    while unsafe !sh.pointee.shutdown.load(ordering: .relaxed) && othersInside(vm, publisherInside: false) == 0
            && nanoseconds() &- t0 < 10_000_000_000 {
        Sleep.microseconds(50)
    }
    let gap = unsafe b.pointee.publisher.unsafelyUnwrapped.pointee.intervalUs
    while unsafe !sh.pointee.shutdown.load(ordering: .relaxed) {
        if unsafe publishNext(vm) != .none {
            if gap > 0 { Sleep.microseconds(UInt32(gap)) }
            continue
        }
        let waiting = unsafe b.pointee.codeEpochWanted.pointee.load(ordering: .relaxed) != 0
        unsafe b.pointee.requestLock.lock()
        if unsafe !b.pointee.queue.pointee.wake && b.pointee.queue.pointee.items.isEmpty
            && !sh.pointee.shutdown.load(ordering: .relaxed) {
            if waiting {
                unsafe b.pointee.requestCond.wait(b.pointee.requestLock, relativeNs: 100_000)
            } else {
                unsafe b.pointee.requestCond.wait(b.pointee.requestLock)
            }
        }
        unsafe b.pointee.queue.pointee.wake = false
        unsafe b.pointee.requestLock.unlock()
    }
}

/// Start the publisher thread (`VM.start`, with late binding and
/// `VMConfig.nativePublisherThread`).
func startPublisherThread(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher else { return }
    unsafe ps.pointee.owner.pointee.thread.store(NativePublisherOwner.starting, ordering: .relaxed)
    let (t, rc) = unsafe PlatformThread.create(priority: .userInitiated, arg: UnsafeMutableRawPointer(vm)) { arg in
        let vm = unsafe arg.assumingMemoryBound(to: VMState.self)
        unsafe ownPublisherState(vm)
        unsafe publisherLoop(vm)
        return nil
    }
    precondition(rc == 0, "pthread_create failed: \(rc)")
    unsafe ps.pointee.thread = t
}

/// The publishing thread's first act: its own state is its own.
func ownPublisherState(_ vm: VMPointer) {
    guard let ps = unsafe vm.pointee.native?.pointee.publisher else { return }
    unsafe ps.pointee.owner.pointee.thread.store(UInt64(ThisThread.port()), ordering: .relaxed)
}

/// Ask the publisher thread to end and join it (`VM.shutdown`).
func stopPublisherThread(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher, let t = unsafe ps.pointee.thread else { return }
    unsafe b.pointee.shared.pointee.shutdown.store(true, ordering: .relaxed)
    unsafe wakePublisher(b)
    unsafe t.join()
    unsafe ps.pointee.owner.pointee.thread.store(0, ordering: .relaxed)
    unsafe ps.pointee.thread = nil
}

/// Part 3: wake the publisher (a request, a retirement, the shutdown).
func wakePublisher(_ b: UnsafeMutablePointer<NativeBinding>) {
    unsafe b.pointee.requestLock.lock()
    unsafe b.pointee.queue.pointee.wake = true
    unsafe b.pointee.requestCond.signal()
    unsafe b.pointee.requestLock.unlock()
}

// MARK: - the verifier after events

/// Part 2b, step 3 (docs/modules/native-tier-compile.md; decision 88's
/// question 1): at a stop, with the stop verifiers on, the native checks
/// run only when an event they check happened since their last run
/// (`NativeBinding.verifyEvents`: a publication, an unbind, a retirement, a
/// reuse, a request's slot changed by a death or a forward); the stop that
/// does the event is one of them, its work being before the check. What
/// is lost: a native marker set by a send between two events is checked at
/// the next event's stop, not at the stops between. The test switch
/// `nativeVerifyEveryStop` runs them at every stop (no option of the
/// product does). World stopped.
func verifyNativeAtStop(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native else { return }
    let e = unsafe b.pointee.verifyEvents.pointee.load(ordering: .relaxed)
    if unsafe e == b.pointee.bound.pointee.verifiedAt && !vm.pointee.config.nativeCompileSwitches.nativeVerifyEveryStop { return }
    unsafe b.pointee.bound.pointee.verifiedAt = e
    let t0 = nanoseconds()
    unsafe verifyNativeNow(vm, b)
    unsafe vm.count(.nativeVerifyNs, nanoseconds() &- t0)
}

/// The world stopped: every bound line names a group of a registered unit
/// whose `activate` is the line's, on an entry that holds a CompiledMethod
/// whose hash is the group's (hashed once per bound method); and every
/// native marker in a Process's stack is an index of a registered unit's
/// range. Part 3: no bound line names a retired unit, and no bound entry
/// has an empty line (an unbind removes it); each unit's count of live
/// groups is the bound list's count of its groups; every retired unit
/// awaiting its epoch has a requester (the binding's publisher); a range no
/// registered unit holds is the trap's, entry by entry; and every range
/// given out since the last stop was past its code epoch. Each failure is
/// counted (`nativeVerifierFailures`), kept in the binding's last messages
/// and traps in a build that traps.
func verifyNativeNow(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>) {
    let om = unsafe vm.pointee.om
    // Part 2c: the units in slots now (the bind's and those made since).
    let n = unsafe b.pointee.made.pointee.load(ordering: .acquiring)
    var problems: [String] = []
    var states: [Int] = []
    for u in 0..<n { states.append(unsafe b.pointee.lives[u].state.load(ordering: .acquiring)) }
    func unitOf(_ g: UInt) -> Int? {
        for u in 0..<n where unsafe b.pointee.units[u].holds(g) { return u }
        return nil
    }
    var perUnit = [Int](repeating: 0, count: n)
    let list = unsafe b.pointee.bound
    for i in unsafe 0..<list.pointee.entries.count {
        let e = unsafe list.pointee.entries[i]
        let line = unsafe b.pointee.table + Int(truncatingIfNeeded: e.oop)
        let g = unsafe UInt(atomicWord(line + 8).pointee.load(ordering: .relaxed))
        let a = unsafe atomicWord(line).pointee.load(ordering: .relaxed)
        let what = "the bound line of entry \(e.oop)"
        if g == 0 && a == 0 { problems.append("\(what) is empty: unbound without leaving the bound list"); continue }
        guard g != 0 && a != 0 else { problems.append("\(what) is half written (activate \(a), group \(g))"); continue }
        guard let u = unitOf(g), states[u] == NativeUnitState.registered else {
            if let u = unitOf(g), states[u] == NativeUnitState.retired || states[u] == NativeUnitState.released {
                problems.append("\(what) names a group of unit \(u), which is retired")
            } else {
                problems.append("\(what) names a group of no registered unit")
            }
            continue
        }
        perUnit[u] += 1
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
    // Part 3: the units' counts, the retired ones' requester and their
    // ranges, the reuses since the last stop.
    for u in 0..<n where unsafe b.pointee.lives[u].groups.load(ordering: .relaxed) != perUnit[u] {
        problems.append("unit \(u) counts \(unsafe b.pointee.lives[u].groups.load(ordering: .relaxed)) live groups, the bound list \(perUnit[u])")
    }
    for u in 0..<n where unsafe states[u] == NativeUnitState.retired && b.pointee.publisher == nil {
        problems.append("unit \(u) is retired and awaits its code epoch with no publisher to release its range")
    }
    // Part 2c: the spans registered units hold, sorted, for a retired unit
    // made at run time whose span a later unit took in part or whole.
    let held = (0..<n).filter { states[$0] == NativeUnitState.registered }
        .map { unsafe (b.pointee.units[$0].base, b.pointee.units[$0].count) }.filter { $0.1 > 0 }.sorted { $0.0 < $1.0 }
    func heldByRegistered(_ ix: Int) -> Bool {
        var lo = 0, hi = held.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if held[mid].0 + held[mid].1 <= ix { lo = mid + 1 } else { hi = mid }
        }
        return lo < held.count && held[lo].0 <= ix
    }
    for u in 0..<n where states[u] == NativeUnitState.retired || states[u] == NativeUnitState.released {
        let r = unsafe b.pointee.units[u].range
        // The range's holder now: a registered unit of the same range.
        if (0..<n).contains(where: { unsafe b.pointee.units[$0].range == r && states[$0] == NativeUnitState.registered }) { continue }
        let base = unsafe b.pointee.units[u].base, count = unsafe b.pointee.units[u].count
        for k in 0..<count where unsafe !(b.pointee.units[u].atRunTime && heldByRegistered(base + k)) {
            let e = unsafe b.pointee.resume + (base + k) * ResumeOffset.stride
            if unsafe e.load(fromByteOffset: ResumeOffset.fn, as: UInt.self) != UInt(bitPattern: b.pointee.trap) {
                problems.append("the range of retired unit \(u) holds a resume entry that is not the trap (index \(base + k))")
                break
            }
        }
    }
    unsafe b.pointee.requestLock.lock()
    let reuses = unsafe b.pointee.queue.pointee.reuses
    unsafe b.pointee.queue.pointee.reuses.removeAll()
    // Part 2b: every slot of the requests' weak list in use names a
    // method's entry or is cleared (a death clears, a forward rewrites).
    let slots = unsafe b.pointee.queue.pointee.list.oops
    unsafe b.pointee.requestLock.unlock()
    for (k, o) in slots.enumerated() where o != 0 && !requestNamesAMethod(om, o) {
        problems.append("request slot \(k) names entry \(o), which holds no method")
    }
    // What the reuse checks can see. The first compares the reading the
    // publisher decided by with the retirement's E: it finds a decision
    // made against the words (the switches `nativeReuseWithoutCodeEpoch`,
    // `nativeReuseOnStopEpoch`), but not a reading that was stale, since a
    // stale reading of a quiescent worker passes it. The second (part 3's
    // follow-up) reads the words themselves again at the reuse, inside the
    // publisher's participation: a word at or below E there is a worker
    // that entered before the retirement and is still inside, whatever the
    // decision read (`nativeReuseOneReading`). Neither sees a worker that
    // was inside at the decision and left before the reuse: that reuse was
    // wrong by its reading and is safe by its time, and the first check
    // names it.
    for r in reuses where r.smallestWord <= r.retiredAt {
        problems.append("the range of unit \(r.from) (retired at code epoch \(r.retiredAt)) was given to \(r.unit < 0 ? "the span allocator" : "unit \(r.unit)") while worker \(r.worker)'s code epoch word read \(r.smallestWord)")
    }
    for r in reuses where r.wordAtReuse <= r.retiredAt {
        problems.append("the range of unit \(r.from) (retired at code epoch \(r.retiredAt)) was given to \(r.unit < 0 ? "the span allocator" : "unit \(r.unit)") with worker \(r.workerAtReuse) inside its code: its code epoch word read \(r.wordAtReuse) at the reuse")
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
                // Part 3's follow-up: a marker is a flag (`returnSlow` takes
                // any marker to the driver, which reads the caller's line
                // again; generated code never indexes the table by one), so
                // a frame marked before its caller's unit retired keeps a
                // marker into a retired or released range, and that is no
                // fault. The check is that the index is inside some unit's
                // range (part 2 required a registered unit's, which a
                // seeded run of two retirements under a running ring read
                // as a failure: part3-followup/runs/seeded-replay-71.txt).
                let ix = untagged(cw) - nativeMarkerBase
                var ok = false
                for u in 0..<n where unsafe states[u] != NativeUnitState.unregistered
                    && ix >= b.pointee.units[u].base && ix < b.pointee.units[u].base + b.pointee.units[u].count {
                    ok = true
                }
                if !ok { problems.append("a native marker \(ix) in a frame of record \(i) names no unit's range") }
            }
            guard let c = unsafe callerHeader(base, h) else { break }
            h = c
            frames += 1
        }
    }
    unsafe vm.pointee.schedLock.unlock()
    unsafe vm.count(.nativeVerifies)
    // Inlined sends, part 1a: the groups' dependencies.
    unsafe verifyNativeDeps(vm, b, &problems)
    for p in problems { unsafe nativeVerifierFailed(vm, b, p) }
}

/// Part 3: a native verifier's failure: counted, its message kept (the last
/// sixteen, `VM.nativeVerifierMessages`), and a trap in a build that traps.
func nativeVerifierFailed(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ p: String) {
    unsafe b.pointee.bound.pointee.messages.append(p)
    if unsafe b.pointee.bound.pointee.messages.count > 16 { unsafe b.pointee.bound.pointee.messages.removeFirst() }
    unsafe verifierFailed(vm, .nativeVerifierFailures, "native: " + p)
}
