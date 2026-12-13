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
    unsafe b.pointee.queue.pointee.depDeclarations.append(NativeDepDeclaration(method: m, slots: slots, oops: deps))
}

/// The publication of method `m`, inside the publisher's participation (no
/// stop between this and the line stores): its declared dependencies, each
/// slot read again. A declaration that is used (published or dropped)
/// leaves the list and frees its slots. The broken variant
/// `publishIgnoresDeps` takes the oops compiled in whatever the slots say.
func publicationDeps(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ m: UInt64) -> NativeDepCheck {
    unsafe b.pointee.requestLock.lock()
    guard let k = unsafe b.pointee.queue.pointee.depDeclarations.firstIndex(where: { $0.method == m }) else {
        unsafe b.pointee.requestLock.unlock()
        return .none
    }
    let decl = unsafe b.pointee.queue.pointee.depDeclarations.remove(at: k)
    var same = true
    for (i, s) in decl.slots.enumerated() where unsafe b.pointee.queue.pointee.list.oops[s] != decl.oops[i] { same = false }
    for s in decl.slots { unsafe b.pointee.queue.pointee.list.release(s) }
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
    unsafe b.pointee.bound.pointee.deps[m] = d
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

extension VM {
    /// Inlined sends, part 1a, the seam (tests): method `m`'s next
    /// publication names `deps` as methods its code runs.
    func declareNativeDependencies(_ m: Oop, _ deps: [Oop]) {
        guard let b = unsafe state.pointee.native else { return }
        unsafe declareNativeDeps(b, method: m.raw, deps: deps.map(\.raw))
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
