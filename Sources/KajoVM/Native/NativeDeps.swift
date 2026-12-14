import Synchronization

// Inlined sends, part 1a (docs/modules/inlined-sends.md, "Part 1a: the
// protocol"; the model: docs/models/native-tier.md, "Part 1a of inlined
// sends", the configuration `dependency` and the rules
// `pollRechecksAfterStop`, `depDeathUnbinds`, `depForwardUnbinds` and
// `publishChecksDeps`): a bound group's code may name methods besides its
// own (the dependencies of code that runs a callee's body inlined). The VM
// keeps, per bound group, the dependencies and their hashes at the
// publication (`NativeBoundList.deps`), and:
//
//  - a publication reads each dependency's slot of the requests' weak list
//    again inside its participation and drops the request when one no
//    longer names the method that was compiled in (a death cleared it, a
//    forward rewrote it): `publicationDeps`;
//  - the stop that finds a dependency dead unbinds every bound group that
//    names it, before any entry is reused (`nativeDeathPass`), and the
//    stop that forwards a dependency does the same (`nativeUnbindForward`);
//  - a native poll after a stop leaves for the driver when the frame's line
//    is empty or a group was unbound since the worker last looked
//    (`nativePollMustLeave`), so no worker runs an unbound group's code
//    past a stop; the driver reads the line again;
//  - the verifier checks every dependency names a live method of its
//    recorded hash, and that none a stop found dead or forwarded is still
//    named.
//
// No inlined code exists in this part: a test declares dependencies for a
// method's next publication (`VM.declareNativeDependencies`), the vehicle
// of part 2 of the tier's core.

/// The declared dependencies of method `m` (the seam), as the publication
/// finds them: none declared, every slot naming what was compiled in (the
/// oops and their hashes now), or one slot no longer naming it.
enum NativeDepCheck {
    case none
    case ok(NativeDeps)
    case stale
}

/// Declare that `m`'s next publication names `deps` (tests): each
/// dependency gets a slot of the requests' weak list. Under `requestLock`.
func declareNativeDeps(_ b: UnsafeMutablePointer<NativeBinding>, method m: UInt64, deps: [UInt64]) {
    unsafe b.pointee.requestLock.lock()
    defer { unsafe b.pointee.requestLock.unlock() }
    var slots: [Int] = []
    for d in deps { slots.append(unsafe b.pointee.queue.pointee.list.take(d)) }
    let ms = unsafe b.pointee.queue.pointee.list.take(m)
    unsafe b.pointee.queue.pointee.depDeclarations.append(NativeDepDeclaration(methodSlot: ms, slots: slots, oops: deps))
}

/// The publication of method `m`, inside the publisher's participation (no
/// stop between this and the line stores): its declared dependencies, each
/// slot read again. A declaration that is used (published or dropped)
/// leaves the list and frees its slots. The broken variant
/// `publishIgnoresDeps` takes the oops compiled in whatever the slots say.
func publicationDeps(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ m: UInt64,
                     compiled: [NativeReqDep] = []) -> NativeDepCheck {
    unsafe b.pointee.requestLock.lock()
    let decl: NativeDepDeclaration
    if !compiled.isEmpty {
        // Part 1b: the callees compiled into the group, by the slots their
        // guesses took (the batch frees them after its publications).
        decl = NativeDepDeclaration(methodSlot: -1, slots: compiled.map(\.slot), oops: compiled.map(\.oop))
    } else {
        guard let k = unsafe b.pointee.queue.pointee.depDeclarations.firstIndex(where: {
            unsafe b.pointee.queue.pointee.list.oops[$0.methodSlot] == m
        }) else {
            unsafe b.pointee.requestLock.unlock()
            return .none
        }
        decl = unsafe b.pointee.queue.pointee.depDeclarations.remove(at: k)
    }
    var same = true
    for (i, s) in decl.slots.enumerated() where unsafe b.pointee.queue.pointee.list.oops[s] != decl.oops[i] { same = false }
    if decl.methodSlot >= 0 {
        // The seam's declaration is used: its slots go (the request's are
        // the batch's, freed after its publications).
        unsafe b.pointee.queue.pointee.list.release(decl.methodSlot)
        for s in decl.slots { unsafe b.pointee.queue.pointee.list.release(s) }
    }
    unsafe b.pointee.requestLock.unlock()
    if unsafe !same && !vm.pointee.config.nativeDepSwitches.publishIgnoresDeps { return .stale }
    let om = unsafe vm.pointee.om
    var hashes: [(UInt64, UInt64)] = []
    for d in decl.oops {
        let named = om.isUsedReference(Oop(raw: d)) && om.classIndex(of: Oop(raw: d)) == WellKnown.method
        hashes.append(named ? nativeMethodHash(om, Oop(raw: d)) ?? (0, 0) : (0, 0))
    }
    return .ok(NativeDeps(oops: decl.oops, hashes: hashes))
}

/// After the line stores of a publication: the group's dependencies into
/// the bound list's side table. Inside the publisher's participation.
func recordNativeDeps(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ m: UInt64, _ check: NativeDepCheck) {
    guard case .ok(let d) = check else { return }
    unsafe b.pointee.bound.pointee.recordDeps(m, d)
    unsafe vm.count(.nativeDepGroups)
}

/// The stop that finds the methods `dead` names dead: every bound group
/// that names one as a dependency is unbound (`depDeathKeepsGroup`, the
/// broken variant: counted and kept). The dead dependencies are left for the
/// verifier at the end of the stop. World stopped. Answers the bound
/// methods unbound.
@discardableResult
func nativeDepDeaths(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, dead: (UInt64) -> Bool) -> Int {
    let list = unsafe b.pointee.bound
    guard unsafe !list.pointee.deps.isEmpty else { return 0 }
    let keep = unsafe vm.pointee.config.nativeDepSwitches.depDeathKeepsGroup
    // Part 1b, step 0, item 2: the groups' dependencies walked group by
    // group (2.7 µs for 3560 groups of four in a release build, where the
    // index's 14 240 keys took 11 µs: step0/item2-measure-release.txt); a
    // forward reads the index.
    var hit: [UInt64] = []
    for (m, d) in unsafe list.pointee.deps {
        let gone = d.oops.filter(dead)
        if gone.isEmpty { continue }
        hit.append(m)
        unsafe list.pointee.depsGone += gone
    }
    for m in hit {
        unsafe vm.count(.nativeDepUnboundDeath)
        if !keep, let i = unsafe list.pointee.index[m] { unsafe unbindBound(vm, b, i, .depDeath) }
    }
    if !hit.isEmpty { unsafe nativeVerifyEvent(b) }
    return hit.count
}

/// A forward of `f` (`becomeForward`'s source): every bound group that names
/// it as a dependency is unbound (`depForwardKeepsGroup`: counted and kept).
/// World stopped. Answers the groups unbound.
@discardableResult
func nativeDepForward(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ f: UInt64) -> Int {
    let list = unsafe b.pointee.bound
    guard unsafe !list.pointee.deps.isEmpty else { return 0 }
    let hit = unsafe list.pointee.dependents(of: f)
    if hit.isEmpty { return 0 }
    let keep = unsafe vm.pointee.config.nativeDepSwitches.depForwardKeepsGroup
    unsafe list.pointee.depsGone.append(f)
    for m in hit {
        unsafe vm.count(.nativeDepUnboundForward)
        if !keep, let i = unsafe list.pointee.index[m] { unsafe unbindBound(vm, b, i, .depForward) }
    }
    unsafe nativeVerifyEvent(b)
    return hit.count
}

/// The verifier's checks of the dependencies (in `verifyNativeNow`, at a
/// stop): every recorded group is bound; every dependency names a live
/// CompiledMethod of the hash recorded at its publication; none a stop
/// found dead or forwarded is still named. The list of those is emptied.
func verifyNativeDeps(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ problems: inout [String]) {
    let om = unsafe vm.pointee.om
    let list = unsafe b.pointee.bound
    let gone = Set(unsafe list.pointee.depsGone)
    unsafe list.pointee.depsGone.removeAll()
    // Part 1b, step 0, item 1: a bound method whose unbinding's E is still
    // remembered was published without the code epoch's wait.
    for (m, n) in unsafe list.pointee.inlineSites where unsafe list.pointee.deps[m] == nil {
        problems.append("method \(m) has \(n) inlined sends and no dependency recorded")
    }
    for (m, e) in unsafe list.pointee.rebindAfter where unsafe list.pointee.index[m] != nil {
        problems.append("method \(m) was published again before the code epoch passed the stop that unbound it (E \(e))")
    }
    // Part 1b, step 0, item 2: the index agrees with the side table.
    var pairs = 0
    for (o, ms) in unsafe list.pointee.depIndex {
        for m in ms {
            pairs += 1
            if unsafe !(list.pointee.deps[m]?.oops.contains(o) ?? false) {
                problems.append("the dependencies' index names method \(m) for dependency \(o), which its group does not name")
            }
        }
    }
    let recorded = unsafe list.pointee.deps.values.reduce(0) { $0 + Set($1.oops).count }
    if pairs != recorded { problems.append("the dependencies' index holds \(pairs) pairs, the groups name \(recorded)") }
    for (m, d) in unsafe list.pointee.deps {
        if unsafe list.pointee.index[m] == nil { problems.append("method \(m) has dependencies recorded and is not bound"); continue }
        for (k, o) in d.oops.enumerated() {
            if gone.contains(o) {
                problems.append("the group of method \(m) names dependency \(o), which died or was forwarded in this stop")
                continue
            }
            let s = om.stateWord(o)
            guard !EntryState.isFree(s), om.headerWord(o) != 0, Header(raw: om.headerWord(o)).classIndex == WellKnown.method else {
                problems.append("the group of method \(m) names dependency \(o), an entry that holds no method (state \(s))")
                continue
            }
            let h = nativeMethodHash(om, Oop(raw: o))
            if h == nil || h! != d.hashes[k] {
                problems.append("the group of method \(m) names dependency \(o), whose hash is not the one its publication recorded")
            }
        }
    }
}

/// A native poll wrapper, after `pollSlow` did not leave: after a stop
/// (`goOn.stops` moved since the driver's native entry) native code leaves
/// for the driver when the frame's method has no group or a group was
/// unbound since this worker last looked (`NativeUnitsShared.unbinds`
/// against its own copy); the driver reads the line again. The registers
/// are saved. The broken variant `pollIgnoresUnbinding` goes on (counted).
@inline(never)
func nativePollMustLeave(_ s: StatePointer, _ hdr: NP) -> Bool {
    let w = unsafe workerOf(s)
    guard unsafe w.pointee.goOn.stops != w.pointee.goOn.checked, let vm = unsafe w.pointee.vm,
          let b = unsafe vm.pointee.native, let table = unsafe w.pointee.native.table else { return false }
    let u = unsafe b.pointee.shared.pointee.unbinds.load(ordering: .relaxed)
    let bound = unsafe nativeGroup(table, hdr.pointee) != nil
    if unsafe bound && u == w.pointee.nativePoll.unbindsSeen { return false }
    unsafe w.pointee.nativePoll.unbindsSeen = u
    if unsafe vm.pointee.config.nativeDepSwitches.pollIgnoresUnbinding {
        unsafe vm.count(.nativePollsIgnoredUnbinding)
        return false
    }
    unsafe vm.count(.nativePollsLeftAfterStop)
    return true
}

// MARK: - part 1b, step 0, item 1: no republication before the code epoch
//
// The polls leave after a stop that unbound a group (above). Every other
// wrapper returns through `nativeContinue`, which goes on inline in the code
// the worker is in whenever the frame's line names any group, and adds no
// check (decision 92: one load and compare there cost `st-closures` a
// quarter of its cycles). So the rule is at the publication (the model's
// `republishAfterCodeEpoch`): the stop that unbinds a method for a
// dependency, or by the seam, remembers the code epoch E of that stop for
// the method and moves E on (`nativeRebindNote`); a publication of the
// method, inside its participation, waits until every worker's code epoch
// word is past E (`nativeRebindWait`), as a retired range is not given out
// before it; meanwhile the request is deferred (`NativePublisherOwn.
// rebindDeferred`), the workers are asked to leave native code at their next
// poll (`codeEpochWanted`), and `serviceRetired` makes it ready again. A
// worker that was inside a wrapper at that stop therefore comes back to an
// empty line and leaves native code; one that enters after the stop reads
// the line the stop emptied. A death or forward of the method cuts its key.

/// The stop that unbinds method `m` for a dependency or by the seam. World
/// stopped.
func nativeRebindNote(_ b: UnsafeMutablePointer<NativeBinding>, _ m: UInt64) {
    let e = unsafe b.pointee.codeEpochNow.pointee.load(ordering: .relaxed)
    unsafe b.pointee.bound.pointee.rebindAfter[m] = e
    unsafe b.pointee.codeEpochNow.pointee.store(e &+ 1, ordering: .releasing)
}

/// Inside the publisher's participation: the E method `m` must wait past,
/// or nil when it need not (no unbinding remembered, or the code epoch
/// passed it: the key is cut). The broken variant `republishBeforeCodeEpoch`
/// answers nil and keeps the key, which the verifier reports.
func nativeRebindWait(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ m: UInt64) -> UInt64? {
    guard let e = unsafe b.pointee.bound.pointee.rebindAfter[m] else { return nil }
    if unsafe smallestCodeEpochWord(vm, b).word > e {
        unsafe b.pointee.bound.pointee.rebindAfter[m] = nil
        return nil
    }
    if unsafe vm.pointee.config.nativeDepSwitches.republishBeforeCodeEpoch { return nil }
    return e
}

/// A request deferred until the code epoch passes `e` (the publisher only).
func nativeRebindDefer(_ vm: VMPointer, _ ps: UnsafeMutablePointer<NativePublisher>, _ rq: NativeRequest, _ e: UInt64) {
    unsafe ps.pointee.own.pointee.rebindDeferred.append((rq, e))
    unsafe vm.count(.nativeRebindDeferred)
}

/// `serviceRetired`'s part: the deferred requests whose E the code epoch
/// passed are ready again; answers the smallest E still waited for (0:
/// none). The publisher only, outside participation (the words are atomics).
func nativeRebindService(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ ps: UnsafeMutablePointer<NativePublisher>) -> UInt64 {
    let own = unsafe ps.pointee.own
    guard unsafe !own.pointee.rebindDeferred.isEmpty else { return 0 }
    let s = unsafe smallestCodeEpochWord(vm, b).word
    var wanted: UInt64 = 0
    var keep: [(rq: NativeRequest, after: UInt64)] = []
    for d in unsafe own.pointee.rebindDeferred {
        if s > d.after {
            unsafe own.pointee.ready.append(d.rq)
        } else {
            keep.append(d)
            if wanted == 0 || d.after < wanted { wanted = d.after }
        }
    }
    unsafe own.pointee.rebindDeferred = keep
    return wanted
}

extension VM {
    /// Inlined sends, part 1a, the seam (tests): method `m`'s next
    /// publication names `deps` as methods its code runs.
    func declareNativeDependencies(_ m: Oop, _ deps: [Oop]) {
        guard let b = unsafe state.pointee.native else { return }
        unsafe declareNativeDeps(b, method: m.raw, deps: deps.map(\.raw))
    }

    /// Part 1b, step 0, item 2 (by hand, `DepIndexMeasureTests`): the
    /// dependencies' walks timed in one host stop over a side table of
    /// `groups` made-up bound methods of `each` distinct made-up
    /// dependencies, cut again before the stop ends: the death pass's walk
    /// (`nativeDepDeaths`, nothing dead), `rounds` times; and `forwards`
    /// lookups of a forwarded dependency's dependents, by the index and by
    /// part 1a's scan. Nanoseconds.
    func measureDepWalks(groups: Int, each: Int, forwards: Int, rounds: Int) -> (death: [UInt64], deathScan: [UInt64], index: UInt64, scan: UInt64) {
        var out: (death: [UInt64], deathScan: [UInt64], index: UInt64, scan: UInt64) = ([], [], 0, 0)
        withWorldStopped {
            guard let b = unsafe state.pointee.native else { return }
            let list = unsafe b.pointee.bound
            let mBase: UInt64 = 0xF000_0000_0000, dBase: UInt64 = 0xE000_0000_0000
            for i in 0..<groups {
                let oops = (0..<each).map { dBase + UInt64(i * each + $0) * 16 }
                unsafe list.pointee.recordDeps(mBase + UInt64(i) * 16, NativeDeps(oops: oops, hashes: oops.map { _ in (0, 0) }))
            }
            for _ in 0..<rounds {
                // The death pass's walk (group by group) and the same walk
                // over the index's keys, the form that was tried first.
                let t0 = nanoseconds()
                unsafe nativeDepDeaths(state, b) { _ in false }
                out.death.append(nanoseconds() &- t0)
                let t1 = nanoseconds()
                var hit = 0
                for (o, ms) in unsafe list.pointee.depIndex where o == 0 { hit += ms.count }
                out.deathScan.append(nanoseconds() &- t1)
                precondition(hit == 0)
            }
            var n = 0
            var t0 = nanoseconds()
            for k in 0..<forwards { n &+= unsafe list.pointee.dependents(of: dBase + UInt64(k * each) * 16).count }
            out.index = nanoseconds() &- t0
            t0 = nanoseconds()
            for k in 0..<forwards { n &+= unsafe list.pointee.dependentsByScan(of: dBase + UInt64(k * each) * 16).count }
            out.scan = nanoseconds() &- t0
            precondition(n == 2 * min(forwards, groups))
            for i in 0..<groups { unsafe list.pointee.cutDeps(mBase + UInt64(i) * 16) }
        }
        return out
    }

    /// The bound methods whose groups name `d` as a dependency, read in a
    /// host stop (tests).
    func nativeDependents(of d: Oop) -> [Oop] {
        var out: [Oop] = []
        withWorldStopped {
            guard let b = unsafe state.pointee.native else { return }
            out = unsafe b.pointee.bound.pointee.dependents(of: d.raw).map { Oop(raw: $0) }
        }
        return out
    }
}
