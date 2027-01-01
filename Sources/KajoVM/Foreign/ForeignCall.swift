import Synchronization

// Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017): the three
// primitives, the table of resolved functions and the launch's stamp.
//
//   173  a binding's own primitive: calls its C function when the function
//        is resolved and every value fits, else fails and the method's body
//        (`^ thisContext foreignCall: {...}`) runs in Kajo;
//   174  `Foreign primResolve:library:addressClass:` resolves a binding's
//        function: true, or the reason as a String;
//   175  `Foreign primWhy:arguments:` answers what is wrong with a call
//        (nil: nothing), and with a nil method whether this VM may call C;
//   176  `Foreign primCall:arguments:` (the follow-up) calls a resolved
//        binding by the method itself, with its arguments in an Array:
//        the body of a binding whose primitive did not answer, so a binding
//        reached through super, `perform:` or a selector another class
//        overrides calls the method it was, never a lookup's;
//   177  `Foreign primTake: anAddress` (the follow-up) sets an address's
//        stamp to 0 and answers the stamp it had, in one step under the
//        state's lock that every taker takes: of two takers of one address
//        (two senders of `ExternalBytes>>free`, or one and the finalizer)
//        exactly one gets the stamp, and the primitive has no poll, so no
//        termination lands between the read and the write.
//
// Exactly once (the doc's table of a call's steps): every check, every
// copy into C memory and the lookup are made before the call, and each
// may fail the primitive, which then has called nothing. After the call
// nothing fails the primitive: the copies back cannot fail, and an answer
// the heap has no room for records out of memory, which ends the Process
// (`Workers/Run.swift`: a VM error terminates it, never resumes the
// send), so the body never runs after a call.

/// A resolved function: the method it was resolved for, the pending root
/// that keeps that method alive while the entry holds it, the function,
/// its prepared signature and its types. Calling C, part 2, part 7: an
/// object, so a worker's line (`Worker.foreignCache`) can name it with no
/// copy and no count; the table and its retired list hold every entry it
/// ever published until the VM's end, so a line never names a freed one.
@safe final class ForeignEntry {
    let method: UInt64
    /// The method's pending root (`registerPending`); -1 under the broken
    /// variant `keyNotRooted`.
    let handle: Int
    let function: UnsafeRawPointer
    let signature: UnsafeMutableRawPointer
    let types: ForeignSignature
    /// The class an `ExternalAddress` result is made of.
    let addressClass: UInt64
    /// Calling C, part 4c (docs/modules/ffi-views-errno.md): the class of a
    /// `ByteSpan` (handed to primitive 174 as the address class is), 0 when
    /// none was: no argument is then read as a span.
    let spanClass: UInt64
    /// Calling C, part 4c: the binding is marked `<errno>` (a plain field,
    /// as `result`: a call reads no array of the entry).
    let keepsErrno: Bool
    /// Calling C, part 4d: the binding is marked `<mainThread>`.
    let mainThread: Bool
    /// Part 4d: the argument count primitive 173's paths compare with the
    /// send's: `argc`, or -1 for a marked binding, so that a marked call
    /// leaves at the compare it already makes, for `foreignCallMarked`, which
    /// checks the mark. A plain call's path gains no test for it.
    let callArgc: Int
    let name: String
    /// Calling C, part 4b (docs/modules/ffi-parallel-calls.md): what a call
    /// reads of `types`, as plain fields, so that a call reads no array of
    /// the entry (an array read through a class every caller shares was a
    /// reference count on it at every call): the arguments' count and
    /// types, whether any length is declared, the result's type. `kinds`
    /// is this entry's own memory, made here and freed by its deinit; the
    /// entry lives until the VM's end (the table or its retired list holds
    /// it), so no call can read it freed.
    let argc: Int
    let kinds: UnsafeMutablePointer<ForeignType>
    let hasLengths: Bool
    let result: ForeignType
    /// Calling C, structures (docs/modules/ffi-structures.md): what a call
    /// reads of the binding's structures, this entry's own memory as
    /// `kinds` is; nil for a binding with none. A binding with one has
    /// `callArgc` -1, as a marked one has, so a plain call has no test for
    /// it. The roots of its classes and layouts are given back with
    /// `handle`.
    let structures: UnsafeMutablePointer<ForeignStructurePlan>?
    /// The table let go of this entry: its structures' roots are given back,
    /// so what it knows of them can no longer be compared.
    let retired = Atomic<Bool>(false)

    init(method: UInt64, handle: Int, function: UnsafeRawPointer, signature: UnsafeMutableRawPointer, types: ForeignSignature,
         addressClass: UInt64, spanClass: UInt64 = 0, structures: UnsafeMutablePointer<ForeignStructurePlan>? = nil, name: String) {
        self.method = method
        self.handle = handle
        unsafe self.function = function
        unsafe self.signature = signature
        self.types = types
        self.addressClass = addressClass
        self.spanClass = spanClass
        self.keepsErrno = types.keepsErrno
        self.mainThread = types.mainThread
        callArgc = unsafe types.mainThread || structures != nil ? -1 : types.arguments.count
        self.name = name
        argc = types.arguments.count
        let k = UnsafeMutablePointer<ForeignType>.allocate(capacity: Swift.max(1, types.arguments.count))
        for (i, t) in types.arguments.enumerated() { unsafe (k + i).initialize(to: t) }
        unsafe kinds = k
        hasLengths = !types.lengths.isEmpty
        result = types.result
        unsafe self.structures = structures
    }

    deinit {
        if let s = unsafe structures {
            unsafe s.pointee.free()
            unsafe s.deinitialize(count: 1)
            unsafe s.deallocate()
        }
        unsafe kinds.deinitialize(count: argc)
        unsafe kinds.deallocate()
    }
}

/// Calling C, part 2, part 7: a worker's line of the last binding it called
/// (its last field), written by its own thread only: the method, the
/// table's generation when the line was filled, and the entry (unretained:
/// the table keeps every entry it published until the VM's end).
@safe struct ForeignCacheLine {
    var method: UInt64 = 0
    var generation: UInt64 = 0
    var entry: UnsafeMutableRawPointer? = nil
    /// Calls that used the line, and look-ups that filled it.
    var hits: UInt64 = 0
    var fills: UInt64 = 0
}

/// The table and the entries it let go of (the follow-up's item 2).
struct ForeignTable {
    var entries: [UInt64: ForeignEntry] = [:]
    /// Entries let go of because their method was forwarded: their roots
    /// are given back at once, their signatures only at the VM's end. A
    /// call may still use such an entry (calling C, part 3: a forward is a
    /// stop, and no stop waits for a call in C). The call holds no
    /// reference of its own (since calling C, part 4b, step 3: the worker's
    /// line names the entry unretained, used guaranteed): this list keeps
    /// the entry, and the entry's signature and function stay until the
    /// VM's end, so the call goes on with the function it was given.
    var retired: [ForeignEntry] = []
}

/// The VM's calling-C state, one per VM (held by `VMLife`): what the host
/// handed over, the launch's stamp and the table of resolved functions.
/// The table belongs to the VM and never to the image; its key is the
/// method, and the method's pending root keeps the method alive while the
/// entry holds it, so an entry number freed and given to another method
/// never finds the old function. A forwarding stop rewrites the root; the
/// entry then no longer matches and the method is resolved again.
///
/// Where a prepared signature is freed, and why no worker is inside a call
/// with it (the follow-up's item 2; the doc lists them too):
///   - the loser of two resolutions of one method frees its own signature,
///     which it never put in the table, so nobody else has read it;
///   - `deinit`, at the VM's end, frees the table's and the retired ones:
///     no worker runs any more.
/// Nothing else frees one: an entry whose root still names its method is
/// never replaced, and an entry of a forwarded method is retired, not freed.
@safe final class ForeignState: @unchecked Sendable {
    let config: ForeignConfig?
    let stamp: Int64
    private let table: LockedState<ForeignTable>
    /// Calling C, part 2, part 7: bumped by every insert (under the table's
    /// lock) and every forwarding stop (`forwardPendingRoots`, world
    /// stopped); a worker's line filled at another generation is stale.
    /// Relaxed: a forward's bump is seen by every worker after the stop
    /// releases it; an insert's needs no order (a line for another method
    /// stays right).
    let generation = Atomic<UInt64>(1)

    /// Calling C, part 4b: whether this VM may call C (the host handed an
    /// engine and no refusal; what a release image may call is decided when
    /// a binding is resolved), and
    /// the engine's call. A call reads both through this state used
    /// unretained (`Worker.foreign`), as `let`s of it: no copy of the
    /// engine (three closures) and no reference count of the host's config.
    let mayCall: Bool
    let engineCall: (@Sendable (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer,
                                UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Void)?

    init(_ config: ForeignConfig?) {
        self.config = config
        self.mayCall = config?.engine != nil && config?.refusal == nil
        unsafe self.engineCall = config?.engine?.call
        unsafe self.engineCallErrno = config?.engine?.callErrno
        self.switches = config?.switches ?? ForeignTestSwitches()
        self.awayRules = switches.awayRules
        self.afterAway = switches.afterAway
        self.beforeDoor = switches.beforeDoor
        self.checking = config?.checking == true
        // 61 bits, never 0 (0 is the stamp a freed `ExternalBytes` keeps).
        self.stamp = config?.stamp ?? Int64(PlatformFiles.randomWord() >> 3 | 1)
        unsafe table = LockedState.make(ForeignTable())
    }

    deinit {
        let release = unsafe config?.engine?.release
        unsafe table.withLock { t in
            for e in t.entries.values { unsafe release?(e.signature) }
            for e in t.retired { unsafe release?(e.signature) }
            t.entries.removeAll()
            t.retired.removeAll()
        }
        unsafe table.free()
        unsafe takeLock.free()
        unsafe heldLock.free()
    }

    /// Calling C, part 3: the away protocol's rules (the broken variants
    /// off by default) and the tests' two hooks, read once at the VM's
    /// start (a call reads them; a copy of `switches` would retain its
    /// closures on every call).
    let awayRules: AwayRules
    let afterAway: (@Sendable (Int) -> Void)?
    let beforeDoor: (@Sendable (Int) -> Void)?

    /// Calling C, part 3, position 5: the bodies C holds directly, by
    /// worker, listed before the call goes away and given back after the
    /// door; a stop reads them (`become:`, a forward and a reshape refuse
    /// a held body). Under its own lock: only calls with a direct buffer
    /// take it.
    private let heldLock = unsafe LockedState.make([Int: [UInt64]]())
    func hold(_ worker: Int, _ bodies: [UInt64]) { unsafe heldLock.withLock { $0[worker] = bodies } }
    func unhold(_ worker: Int) { unsafe heldLock.withLock { $0[worker] = nil } }
    /// Every body C holds now (a stop asks, with the world stopped).
    func heldBodies() -> Set<UInt64> { unsafe heldLock.withLock { Set($0.values.joined()) } }

    /// The checking mode (part 5), read once at the VM's start (part 7: a
    /// call reads it several times).
    let checking: Bool

    /// The entry for `method`, if its root still names it.
    func entry(_ vm: VMPointer, _ method: UInt64) -> ForeignEntry? {
        // Compared under the lock: a replaced entry leaves the table before
        // its roots are given back.
        unsafe table.withLock { t in
            guard let e = t.entries[method], unsafe isCurrent(vm, method, e) else { return nil }
            return e
        }
    }

    /// Whether `e` is still what its method and its structures are: the
    /// root names the method, and (calling C, structures) each structure's
    /// class has the layout the entry was made from.
    private func isCurrent(_ vm: VMPointer, _ method: UInt64, _ e: ForeignEntry) -> Bool {
        if e.handle >= 0 && (unsafe vm.pointee.pendingSlots[e.handle]) != method { return false }
        return unsafe e.structures == nil || foreignStructuresCurrent(vm, self, e, roots: true)
    }

    /// Put `e` in the table unless an entry for its method whose root still
    /// names the method is there (another worker resolved it first: `e`
    /// loses, its root and its signature are given back here, and nobody
    /// has read them). Entries whose roots no longer name their methods (a
    /// forward), the replaced one among them, are retired: their roots
    /// given back, their signatures kept until the VM's end.
    func insert(_ vm: VMPointer, _ e: ForeignEntry) {
        var gone: [ForeignEntry] = []
        generation.wrappingAdd(1, ordering: .relaxed)
        let won = unsafe table.withLock { t -> Bool in
            if let old = t.entries[e.method], unsafe isCurrent(vm, e.method, old) { return false }
            if let old = t.entries[e.method] { gone.append(old) }
            t.entries[e.method] = e
            for (k, x) in t.entries where k != e.method && (unsafe !isCurrent(vm, k, x)) {
                gone.append(x)
                t.entries[k] = nil
            }
            for g in gone { g.retired.store(true, ordering: .sequentiallyConsistent) }
            t.retired.append(contentsOf: gone)
            return true
        }
        for g in gone { unsafe giveBackRoots(vm, g) }
        if !won {
            unsafe giveBackRoots(vm, e)
            unsafe config?.engine?.release(e.signature)
        }
    }

    /// Primitive 177's lock: one taker of a stamp at a time. Calling C,
    /// part 2, part 6: it also guards the calls in progress on each
    /// `ExternalBytes`' memory, keyed by the cell whose stamp `free` takes,
    /// so a use begins only while the stamp is there and a free that took
    /// it waits until no use is left.
    private let takeLock = unsafe LockedState.make([UInt64: Int]())
    func take(_ body: () -> Oop) -> Oop { unsafe takeLock.withLock { _ in body() } }

    /// Begin a use of each cell's memory (part 6): false, and none begun,
    /// when any cell's stamp was taken.
    func beginUses(_ m: Machine, _ cells: [Oop]) -> Bool {
        unsafe takeLock.withLock { uses in
            for c in cells {
                let s = m.om.load(c, 1)
                guard s.isSmallInteger, s.smallIntegerValue != 0 else { return false }
            }
            for c in cells { uses[c.raw, default: 0] += 1 }
            return true
        }
    }

    func endUses(_ cells: [Oop]) {
        unsafe takeLock.withLock { uses in
            for c in cells {
                let n = (uses[c.raw] ?? 1) - 1
                uses[c.raw] = n > 0 ? n : nil
            }
        }
    }

    /// Primitive 178: the calls in progress on a cell's memory.
    func uses(of cell: Oop) -> Int { unsafe takeLock.withLock { $0[cell.raw] ?? 0 } }

    var entryCount: Int { unsafe table.withLock { $0.entries.count } }

    /// The entries let go of and kept until the VM's end.
    var retiredCount: Int { unsafe table.withLock { $0.retired.count } }

    /// The methods the table holds entries for (the tests' look).
    var methodKeys: [UInt64] { unsafe table.withLock { Array($0.entries.keys) } }

    /// Calling C, part 4c: the engine's call for a binding marked `<errno>`
    /// (nil: the engine reads no errno; such a binding is not resolved).
    let engineCallErrno: (@Sendable (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer,
                                     UnsafeMutablePointer<UnsafeMutableRawPointer?>, UnsafeMutablePointer<Int32>) -> Void)?

    /// The resume list's follow-up (docs/modules/resume-list.md): the
    /// pending roots this table's bindings hold now, a root that keeps a
    /// resolved binding's method alive and says nothing about whether
    /// anything can still happen. `VM.isQuiescent` does not count them.
    /// Bumped right after `foreignResolve` registers a binding's root and
    /// taken down right before `giveBackRoot` unregisters one, so that read
    /// under the pending lock it is never more than the table's roots the
    /// pending count holds (it can be fewer for a moment, which reads "not
    /// quiescent"). Not on a call's path: a binding is resolved once.
    let tableRoots = Atomic<Int>(0)

    /// The host's test switches, read once at the VM's start (part 7: a
    /// call reads them several times). They lie inline and grow with every
    /// new switch, so they are the state's last stored field: a new switch
    /// moves no field a call loads (docs/modules/ffi-apps.md, part 3, step
    /// 0a; `ForeignStateLayoutTests`). A new field goes before them.
    let switches: ForeignTestSwitches

    /// Give back every root of an entry: its method's and its structures'.
    func giveBackRoots(_ vm: VMPointer, _ e: ForeignEntry) {
        unsafe giveBackRoot(vm, e.handle)
        if let s = unsafe e.structures { unsafe s.pointee.giveBackRoots(vm, self) }
    }

    /// A pending root for an entry, counted in `tableRoots` after it is
    /// registered (the resume list's follow-up: a reading never subtracts
    /// a root the pending count lacks); -1 when the table is full.
    func takeRoot(_ vm: VMPointer, _ o: Oop) -> Int {
        let h = unsafe registerPending(vm, o)
        if h >= 0 { tableRoots.wrappingAdd(1, ordering: .sequentiallyConsistent) }
        return h
    }

    /// Give back a binding's root and take it off `tableRoots` first.
    func giveBackRoot(_ vm: VMPointer, _ handle: Int) {
        guard handle >= 0 else { return }
        tableRoots.wrappingSubtract(1, ordering: .sequentiallyConsistent)
        unsafe unregisterPending(vm, handle)
    }
}

/// Primitives 173 to 175 (`Primitives.swift` sends them here; out of line,
/// so the dispatch of the other primitives carries none of this).
enum ForeignPrimitives {
    static let table: [(number: Int, selector: String, argc: Int)] = [
        (173, "a binding (<cfunction:>)", -1), (174, "Foreign class primResolve:library:addressClass:", 3),
        (175, "Foreign class primWhy:arguments:", 2), (176, "Foreign class primCall:arguments:", 2),
        (177, "Foreign class primTake:", 1), (178, "Foreign class primUses:", 1),
        (179, "Foreign class primCallOf:", 1), (180, "Foreign class primHeld:", 1),
        (181, "Foreign class errno", 0),
    ]
}

@inline(never)
func foreignPrimitive(_ n: Int, _ m: Machine, _ c: PrimitiveCall) -> Oop {
    let w = unsafe workerOf(m.state)
    // Calling C, part 4b (docs/modules/ffi-parallel-calls.md): a binding's
    // call reaches the VM's calling-C state through the worker, unretained
    // (`Worker.foreign` says why it lives): no reference count on an object
    // every worker shares. The other primitives are rare and take it as
    // before.
    if n == 173, let vm = unsafe w.pointee.vm, let p = unsafe w.pointee.foreign {
        let r = unsafe Unmanaged<ForeignState>.fromOpaque(p)._withUnsafeGuaranteedRef { fs in unsafe foreignCall(m, vm, w, fs, c) }
        // Part 4d, step 1: a call on the main worker counts against its
        // turn, as a view call does: one test of the worker's own flag here,
        // after the call's function has returned (inside it the test cost
        // the call 13 instructions of register pressure).
        if unsafe w.pointee.isMain { unsafe foreignMainAfterCall(w) }
        return r
    }
    return unsafe foreignPrimitiveRare(n, m, c, w)
}

/// The primitives of calling C but a binding's call (174 to 180), and a
/// call on a worker with no VM state: out of line, so that the call's own
/// function holds none of their reference counting (`just arc-check`, 6).
@inline(never)
func foreignPrimitiveRare(_ n: Int, _ m: Machine, _ c: PrimitiveCall, _ w: WorkerPointer) -> Oop {
    guard let vm = unsafe w.pointee.vm else {
        // A VM with no worker table (a bare interpreter) calls no C.
        if n == 175, c.argc == 2 { return m.newString(Array("this VM calls no C".utf8)) }
        return .none
    }
    let fs = unsafe vm.pointee.life.foreign
    switch n {
    case 173: return unsafe foreignCall(m, vm, w, fs, c)
    case 176:
        guard c.argc == 2 else { return .none }
        let r = unsafe foreignCallByMethod(m, vm, w, fs, c.arg0, c.arg1)
        if unsafe w.pointee.isMain { unsafe foreignMainAfterCall(w) }
        return r
    case 177:
        guard c.argc == 1 else { return .none }
        let a = c.arg0
        // Not a sealed class's instance, as `instVarAt:put:`: slot 1 of a Process is its state.
        guard a.isObject, !m.om.isSealed(m.classIndex(of: a)), !m.om.isBytes(a), m.om.count(of: a) >= 2, !m.om.isReadOnly(a) else { return .none }
        return fs.take { () -> Oop in
            let s = m.om.load(a, 1)
            guard s.isSmallInteger, s.smallIntegerValue != 0 else { return Oop(smallInteger: 0) }
            m.store(a, 1, Oop(smallInteger: 0), .atPut)
            return s
        }
    case 179:
        // Calling C, part 3: the C function a Process is in a call of now
        // (a String), or nil. Any object answers (nil for a non-Process).
        guard c.argc == 1 else { return .none }
        guard let name = unsafe foreignCallOf(m, vm, c.arg0) else { return m.nilObject }
        return m.newString(Array(name.utf8))
    case 180:
        // Calling C, part 3: whether C holds the object's body in a call now.
        guard c.argc == 1 else { return .none }
        return m.boolean(unsafe foreignHolds(vm, c.arg0))
    case 181:
        // Calling C, part 4c: the errno the running Process's last call of
        // a binding marked <errno> left (its record's; 0 before any).
        guard c.argc == 0 else { return .none }
        let ri = unsafe w.pointee.record
        guard ri >= 0 else { return Oop(smallInteger: 0) }
        return Oop(smallInteger: Int64(unsafe records(vm, ri).pointee.foreignErrno))
    case 178:
        guard c.argc == 1 else { return .none }
        // A read of the VM's table: any object, an integer too, answers.
        return Oop(smallInteger: Int64(fs.uses(of: c.arg0)))
    case 174:
        // Calling C, part 4c: a fourth argument, the class of a ByteSpan
        // (`primResolve:library:addressClass:spanClass:`); with three, no
        // span is read.
        // Structures: a fifth, an Array with each argument's structure class
        // and the result's, nil where none is declared.
        guard c.argc >= 3, c.argc <= 5 else { return .none }
        if let why = foreignUnavailable(m, fs) { return m.newString(Array(why.utf8)) }
        switch unsafe foreignResolve(m, vm, w, fs, c.arg0, c.arg1, m.argument(2, of: c), c.argc >= 4 ? m.argument(3, of: c) : nil,
                                     structures: c.argc == 5 ? m.argument(4, of: c) : nil) {
        case .success: return m.trueObject
        // The table and its libraries were looked at, and may have changed.
        case .failure(let why): return m.goingOn { m.newString(Array(why.reason.utf8)) }
        }
    case 175:
        guard c.argc == 2 else { return .none }
        if let why = foreignUnavailable(m, fs) { return m.newString(Array(why.utf8)) }
        if c.arg0 == m.nilObject { return m.nilObject }
        if let why = unsafe foreignWhy(m, vm, w, fs, c.arg0, c.arg1) { return m.newString(Array(why.utf8)) }
        return m.nilObject
    default: return .none
    }
}

struct ForeignRefusal: Error { let reason: String }

/// Why this VM may not call C, or nil when it may.
/// Calling C from apps, part 3: a host's own words need no engine, and a
/// release image calls C only through the table its host handed.
func foreignUnavailable(_ m: Machine, _ fs: ForeignState) -> String? {
    if let config = fs.config, config.engine == nil, let why = config.refusal { return why }
    if foreignTableOnly(m, fs), fs.config?.engine == nil || fs.config?.libraries.isEmpty == true { return "a release image calls no C" }
    guard let config = fs.config, config.engine != nil else { return "this host calls no C (it handed the VM no engine)" }
    return config.refusal
}

/// Calling C from apps, part 3 (docs/modules/ffi-apps.md): whether a
/// function is found in the host's table and nowhere else: a release image.
func foreignTableOnly(_ m: Machine, _ fs: ForeignState) -> Bool {
    m.om.isReleaseImage && !fs.switches.releaseFindsByName
}

// MARK: - resolving

/// The `cfunction:types:` pragma of `method`: the C name and the types, or
/// why the method is not a binding.
func foreignBinding(_ m: Machine, _ method: Oop) -> Result<(name: String, types: ForeignSignature, argc: Int), ForeignRefusal> {
    let om = m.om
    guard method.isObject, m.classIndex(of: method) == WellKnown.method else { return .failure(.init(reason: "not a method")) }
    let prim = om.load(method, MethodLayout.primitive)
    guard prim.isSmallInteger, prim.smallIntegerValue == 173 else { return .failure(.init(reason: "not a binding (its primitive is not 173)")) }
    let argc = om.load(method, MethodLayout.argc)
    guard argc.isSmallInteger, argc.smallIntegerValue >= 0, argc.smallIntegerValue <= Int64(foreignMaxArguments) else {
        return .failure(.init(reason: "a binding takes at most \(foreignMaxArguments) arguments"))
    }
    let lits = om.load(method, MethodLayout.literals)
    guard lits.isObject, m.classIndex(of: lits) == WellKnown.array else { return .failure(.init(reason: "a binding with no pragma")) }
    for i in 0..<Int(om.count(of: lits)) {
        let p = om.load(lits, i)
        guard p.isObject, m.classIndex(of: p) == WellKnown.pragma, m.text(om.load(p, PragmaLayout.selector)) == "cfunction:types:" else { continue }
        let args = om.load(p, PragmaLayout.arguments)
        guard args.isObject, m.classIndex(of: args) == WellKnown.array, om.count(of: args) == 2,
              let name = m.text(om.load(args, 0)), !name.isEmpty else {
            return .failure(.init(reason: "a cfunction:types: pragma with no C name"))
        }
        let tarr = om.load(args, 1)
        let n = Int(argc.smallIntegerValue)
        guard tarr.isObject, m.classIndex(of: tarr) == WellKnown.array, om.count(of: tarr) == UInt64(n + 1) else {
            return .failure(.init(reason: "a cfunction:types: pragma whose types do not match the arguments"))
        }
        var types: [ForeignType] = []
        // Structures: a name that is no C type's may be a structure's class,
        // by its place; whether it is one is asked when it is resolved.
        var structures: [Int: String] = [:]
        for k in 0...n {
            let s = om.load(tarr, k)
            guard s.isObject, m.classIndex(of: s) == WellKnown.symbol, let tn = m.text(s) else {
                return .failure(.init(reason: "\(k < n ? "argument \(k + 1)" : "the result") has no C type (\(m.text(s) ?? "?"))"))
            }
            let t: ForeignType
            if let plain = ForeignType(name: tn) {
                t = plain
            } else if tn.hasPrefix("Pointer["), tn.hasSuffix("]") {
                t = .structurePointer
                structures[k] = String(tn.dropFirst(8).dropLast())
            } else {
                t = .structure
                structures[k] = tn
            }
            if k < n && !t.isArgument { return .failure(.init(reason: "argument \(k + 1) cannot be \(t.name)")) }
            if k == n && !t.isResult { return .failure(.init(reason: "the result cannot be \(t.name)")) }
            types.append(t)
        }
        switch foreignLengths(m, lits, Array(types.dropLast())) {
        case .success(let lengths):
            var sig = ForeignSignature(arguments: Array(types.dropLast()), result: types[n], lengths: lengths)
            sig.structures = structures
            // Part 4c: a pragma `errno` of no argument (the compilers keep
            // it as written; the make primitive checks a pragma's shape only).
            for j in 0..<Int(om.count(of: lits)) {
                let q = om.load(lits, j)
                guard q.isObject, m.classIndex(of: q) == WellKnown.pragma else { continue }
                // Part 4d: `mainThread` likewise.
                switch m.text(om.load(q, PragmaLayout.selector)) {
                case "errno": sig.keepsErrno = true
                case "mainThread": sig.mainThread = true
                default: break
                }
            }
            return .success((name, sig, n))
        case .failure(let r): return .failure(r)
        }
    }
    return .failure(.init(reason: "a binding with no cfunction:types: pragma"))
}

/// Calling C, part 2, part 4: the `cfunction:lengths:` pragma the compilers
/// keep (the C name, then an Array of argument indexes from 1, a buffer's
/// then its length's), read again as the compilers' rule states it: the method came
/// through the make primitive, and a pragma's contents are not verified
/// there, so a pair that does not fit is a refusal, never trusted.
func foreignLengths(_ m: Machine, _ lits: Oop, _ args: [ForeignType]) -> Result<[ForeignLength], ForeignRefusal> {
    let om = m.om
    for i in 0..<Int(om.count(of: lits)) {
        let p = om.load(lits, i)
        guard p.isObject, m.classIndex(of: p) == WellKnown.pragma, m.text(om.load(p, PragmaLayout.selector)) == "cfunction:lengths:" else { continue }
        let no = Result<[ForeignLength], ForeignRefusal>.failure(.init(reason: "a cfunction:lengths: pragma that does not fit the binding"))
        let pargs = om.load(p, PragmaLayout.arguments)
        guard pargs.isObject, m.classIndex(of: pargs) == WellKnown.array, om.count(of: pargs) == 2 else { return no }
        let pairs = om.load(pargs, 1)
        guard pairs.isObject, m.classIndex(of: pairs) == WellKnown.array, om.count(of: pairs) % 2 == 0 else { return no }
        var out: [ForeignLength] = []
        var k = 0
        while k < Int(om.count(of: pairs)) {
            let b = om.load(pairs, k), l = om.load(pairs, k + 1)
            guard b.isSmallInteger, l.isSmallInteger, b.smallIntegerValue >= 1, l.smallIntegerValue >= 1,
                  b.smallIntegerValue <= Int64(args.count), l.smallIntegerValue <= Int64(args.count), b != l else { return no }
            let bi = Int(b.smallIntegerValue) - 1, li = Int(l.smallIntegerValue) - 1
            guard [.byteArray, .inOutBytes, .address].contains(args[bi]),
                  args[li].range != nil || args[li] == .uint64 || args[li] == .inOutBytes,
                  !out.contains(where: { $0.buffer == bi }) else { return no }
            out.append(ForeignLength(buffer: bi, length: li))
            k += 2
        }
        return .success(out)
    }
    return .success([])
}

/// Calling C, part 2, part 4: each declared length checked before the
/// call, every argument already checked: 0 <= n <= the buffer's bytes. n
/// is the length argument's value, or the C integer of 4 or 8 bytes an
/// `InOutBytes` cell holds (its size decides which; little-endian, as C
/// reads it on both systems). What is checked is what C gets, the argument
/// already made ready (`argument`): an integer's word, the copy of a cell
/// and the bytes left that its address was checked with, never the heap
/// read a second time, where another Process may have written since. (With
/// no copy made, `foreignWhy`'s, the cell is read from `value`.) A buffer
/// that is an `ExternalAddress` is checked when it was made from an
/// `ExternalBytes` (part 6). The reason, or nil when every length fits.
///
/// Part 4c: a span's room is its size (`count`, as made); with
/// `spanObjectRoom` (the broken variant `spanLengthOfObject`) the whole
/// byte object it names.
func foreignLengthRefusal(_ m: Machine, _ e: ForeignEntry, spanObjectRoom: Bool = false, argument: (Int) -> ForeignArgument,
                          value: (Int) -> Oop) -> String? {
    let om = m.om
    for l in e.types.lengths {
        let la = argument(l.length), ba = argument(l.buffer)
        func no(_ why: String) -> String { "argument \(l.length + 1) of \(e.name) (the length of argument \(l.buffer + 1)): \(why)" }
        var n: UInt64 = 0
        switch e.types.arguments[l.length] {
        case .inOutBytes:
            let lv = value(l.length)
            guard lv.isObject, om.isBytes(lv) else { return no("not a ByteArray") }
            let size = om.count(of: lv)
            guard size == 4 || size == 8 else { return no("a cell of \(size) bytes, where C's length is 4 or 8") }
            let copy = unsafe la.buffer
            for k in 0..<Int(size) {
                let byte = unsafe copy?.load(fromByteOffset: k, as: UInt8.self) ?? om.loadByte(lv, k)
                n |= UInt64(byte) << (8 * UInt64(k))
            }
            if n > UInt64(Int64.max) { return no("\(n) bytes, more than any buffer holds") }
        case .uint64:
            n = la.word
        default:
            if Int64(bitPattern: la.word) < 0 { return no("a negative length") }
            n = la.word
        }
        let room: UInt64
        switch e.types.arguments[l.buffer] {
        case .byteArray, .inOutBytes:
            // Part 4c, part 1: the part C gets, as the argument was made
            // (its count), never the object's whole count read again.
            guard ba.object != 0 else { continue }
            // The broken variant of part 4c: the whole object a span names.
            room = ba.span && spanObjectRoom ? om.count(of: Oop(raw: ba.object)) : UInt64(ba.count)
        default:
            // Part 6: an address made from an ExternalBytes, the bytes left
            // in it; another address, nothing known, nothing checked.
            guard ba.cell != nil else { continue }
            room = ba.left
        }
        if n > room { return no("\(n) bytes where the buffer holds \(room)") }
    }
    return nil
}

/// The library name for this system from a `library:macOS:linux:`
/// pragma's arguments (or one name), as `foreignLibraryFile` reads them.
func foreignLibraryName(_ m: Machine, _ names: Oop) -> String? {
    if let s = m.text(names) { return foreignLibraryFile([s]) }
    guard names.isObject, m.classIndex(of: names) == WellKnown.array else { return nil }
    return foreignLibraryFile((0..<Int(min(m.om.count(of: names), 3))).map { m.text(m.om.load(names, $0)) })
}

/// A system Kajo runs on, as a library's pragma names files for it: a value,
/// because an app's build asks for its target's on the Mac it runs on.
package enum ForeignSystem: Sendable, Equatable, CaseIterable {
    case macOS
    /// The iPhone, the iPad and their simulator.
    case iOS
    case linux

    package static var running: ForeignSystem {
        #if os(macOS)
        .macOS
        #elseif canImport(Darwin)
        .iOS
        #else
        .linux
        #endif
    }

    /// The system a compiler's target names (`arm64-apple-ios18.0-simulator`),
    /// nil when Kajo has no app or `kajo` there.
    package init?(target: String) {
        if target.contains("-apple-macos") {
            self = .macOS
        } else if target.contains("-apple-ios") {
            self = .iOS
        } else if target.contains("-linux") {
            self = .linux
        } else {
            return nil
        }
    }
}

/// The file `system` is asked for, from the pragma's arguments as text (nil:
/// not a String): the system's own name when given, else `lib<name>.dylib`
/// or `lib<name>.so`; a name with a `/` or a `.` as it is; the empty name is
/// the process itself. The VM's look and the build's list of an image's
/// bindings (`Image.foreignBindings`) both read it here.
func foreignLibraryFile(_ names: [String?], on system: ForeignSystem = .running) -> String? {
    // Every Apple system takes the Mac's name: the pragma has none for iOS
    // of its own, and the system's libraries have the same names there.
    let apple = system != .linux
    let at = apple ? 1 : 2
    if names.count > at, let mine = names[at] { return mine }
    guard let first = names.first, let base = first else { return nil }
    if base.isEmpty || base.contains("/") || base.contains(".") { return base }
    return "lib\(base)" + (apple ? ".dylib" : ".so")
}

func foreignResolve(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ method: Oop, _ names: Oop,
                    _ addressClass: Oop, _ spanClass: Oop? = nil, structures: Oop? = nil) -> Result<Void, ForeignRefusal> {
    guard let engine = fs.config?.engine else { return .failure(.init(reason: "this host calls no C")) }
    let b: (name: String, types: ForeignSignature, argc: Int)
    switch foreignBinding(m, method) {
    case .success(let x): b = x
    case .failure(let r): return .failure(r)
    }
    if unsafe fs.entry(vm, method.raw) != nil { return .success(()) }
    // Part 4c: a binding marked <errno> needs an engine that reads it.
    if b.types.keepsErrno, unsafe engine.callErrno == nil {
        return .failure(.init(reason: "\(b.name) is marked <errno> and this host's engine reads no errno"))
    }
    // Part 4d (starting position 4): a binding marked <mainThread> needs a
    // host that turns a main worker (one that set `wakeMain`); refused
    // before any library is looked up.
    if b.types.mainThread, unsafe vm.pointee.hooks.wakeMain == nil {
        return .failure(.init(reason: foreignNoMainWorker(b.name)))
    }
    let om = m.om
    guard om.isBehavior(addressClass) else { return .failure(.init(reason: "no ExternalAddress class")) }
    let aci = om.load(addressClass, ClassLayout.classIndex)
    guard aci.isSmallInteger, aci.smallIntegerValue > 0, aci.smallIntegerValue < Int64(om.classCount) else {
        return .failure(.init(reason: "no ExternalAddress class"))
    }
    let af = om.classFormat(UInt64(aci.smallIntegerValue))
    guard af.kind == .fixed, af.namedSlots >= 2, !af.isSealed else { return .failure(.init(reason: "ExternalAddress is not a class of two named slots")) }
    // Part 4c: the span's class, a fixed class of three named slots that is
    // not sealed (its instances' slots are read by index: bytes, start, size).
    var sci: UInt64 = 0
    if let spanClass {
        let bad = Result<Void, ForeignRefusal>.failure(.init(reason: "ByteSpan is not a class of three named slots"))
        guard om.isBehavior(spanClass) else { return bad }
        let x = om.load(spanClass, ClassLayout.classIndex)
        guard x.isSmallInteger, x.smallIntegerValue > 0, x.smallIntegerValue < Int64(om.classCount) else { return bad }
        let f = om.classFormat(UInt64(x.smallIntegerValue))
        guard f.kind == .fixed, f.namedSlots == 3, !f.isSealed else { return bad }
        sci = UInt64(x.smallIntegerValue)
    }
    // Structures: each class's layout read, checked and copied, before any
    // library is looked up.
    // No stop from the reading of the layouts to their rooting (below): a
    // debug build fails at a place between that may park.
    m.noStopBegins()
    var layouts: ForeignStructureLayouts? = nil
    if !b.types.structures.isEmpty {
        switch foreignStructureLayouts(m, b.types, structures) {
        case .success(let l): layouts = l
        case .failure(let r):
            m.noStopEnds()
            return .failure(r)
        }
    }
    guard let lib = foreignLibraryName(m, names) else {
        m.noStopEnds()
        return .failure(.init(reason: "no library named for \(b.name)"))
    }
    // A library the host provides is found by the name the pragma gives
    // first, as written.
    let given = m.text(names) ?? (names.isObject && m.classIndex(of: names) == WellKnown.array && m.om.count(of: names) > 0
                                  ? m.text(m.om.load(names, 0)) : nil)
    // What the entry will name of the heap is rooted here, before the library
    // is opened: the method, and the structures' classes and their layouts,
    // whose oops `layouts` carries in a Swift array no scan reads. The opening
    // lets other workers' young collections run and end: an entry nothing
    // named then would be free and given out again, and the roots taken
    // after it would keep another object under the old one's oop
    // (docs/modules/blocking-epoch.md, FFI-43). There is no safepoint
    // between the reading above and this, so a round this worker
    // acknowledges later finds the roots, and what it read after one the
    // deletion barrier keeps. `noStopBegins` holds the part of that a stop
    // or an allocation's slow way would break, in a debug build; that
    // nothing between services a round alone (`serviceRounds`, which it does
    // not see) is by reading. Every refusal below gives the roots back.
    var handle = -1
    func takeRoots() -> Bool {
        if !fs.switches.keyNotRooted {
            handle = unsafe fs.takeRoot(vm, method)
            if handle < 0 { return false }
        }
        return unsafe layouts?.takeRoots(vm, fs) ?? true
    }
    func refuse(_ why: String) -> Result<Void, ForeignRefusal> {
        unsafe layouts?.giveBackRoots(vm, fs)
        unsafe fs.giveBackRoot(vm, handle)
        return .failure(.init(reason: why))
    }
    let full = "the table of resolved functions is full"
    let late = fs.switches.resolveRootsLate
    let rooted = late || takeRoots()
    m.noStopEnds()
    if !rooted { return refuse(full) }
    let fn: UnsafeRawPointer
    if foreignTableOnly(m, fs) {
        // Calling C from apps, part 3: a release image calls the functions
        // its app's build bound and no other. No library is opened and no
        // symbol looked up, whatever names the running program made.
        guard let f = fs.config?.libraries[lib]?[b.name], let p = unsafe UnsafeRawPointer(bitPattern: f) else {
            return refuse("the function '\(b.name)'\(lib.isEmpty ? "" : " of the library '\(lib)'") is not in this app's table")
        }
        unsafe fn = p
    } else if let given, let table = fs.config?.libraries[given] ?? fs.config?.libraries[lib] {
        let lib = given
        guard let f = table[b.name], let p = unsafe UnsafeRawPointer(bitPattern: f) else {
            return refuse("no function '\(b.name)' in the library '\(lib)'")
        }
        unsafe fn = p
    } else {
        // The follow-up's item 5: a library can be slow to open, so the
        // opening is a blocking region: young rounds go on without this
        // worker. A stop still waits for it, so nothing is forwarded or
        // reshaped meanwhile. It holds no address; the oops it holds
        // (`method`, and the classes and layouts in `layouts`) are rooted
        // above. `names`, `addressClass` and `spanClass` are not read after
        // it: `lib` is a Swift string, `aci` and `sci` are class indices.
        unsafe blockingBegin(vm, w, holdsBody: false)
        fs.switches.whileOpening?()
        let found = unsafe NativeLoading.librarySymbol(lib, b.name)
        unsafe blockingEnd(vm, w, holdsBody: false)
        switch unsafe found {
        case .success(let f): unsafe fn = f
        case .failure(.cannotOpen(let why)): return refuse("no library '\(lib)': \(why)")
        case .failure(.noSymbol): return refuse("no function '\(b.name)' in the library '\(lib)'")
        }
    }
    let kinds = foreignKinds(b.types, layouts)
    guard let sig = unsafe engine.prepare(kinds.arguments, kinds.result, kinds.sizes) else {
        return refuse("the C signature of \(b.name) could not be prepared")
    }
    if late, !takeRoots() {
        unsafe engine.release(sig)
        return refuse(full)
    }
    // The roots are the entry's from here on.
    let plan = unsafe layouts?.plan()
    unsafe fs.insert(vm, ForeignEntry(method: method.raw, handle: handle, function: fn, signature: sig, types: b.types,
                                      addressClass: UInt64(aci.smallIntegerValue), spanClass: sci, structures: plan, name: b.name))
    return .success(())
}

// MARK: - the values

/// Whether `o`'s class is `ci` or one of its subclasses.
func foreignIsKind(_ m: Machine, _ o: Oop, of ci: UInt64) -> Bool {
    guard o.isObject else { return false }
    var cls = m.om.classOop(m.classIndex(of: o))
    let target = m.om.classOop(ci)
    var depth = 0
    // The chain ends at nil, an object with no slot to read.
    while cls.isObject && cls != m.nilObject && depth < 10_000 {
        if cls == target { return true }
        cls = m.om.load(cls, ClassLayout.superclass)
        depth += 1
    }
    return false
}

/// Check one argument against its type and make it ready for C, or say
/// why it does not fit. Reads the heap; allocates nothing in it.
func foreignArgument(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ i: Int, _ v: Oop,
                     arena: ForeignArenaPointer?) -> Result<ForeignArgument, ForeignRefusal> {
    let t = unsafe e.kinds[i]
    let om = m.om
    func no(_ why: String) -> Result<ForeignArgument, ForeignRefusal> {
        .failure(.init(reason: "argument \(i + 1) of \(e.name) (\(t.name)): \(why)"))
    }
    switch t {
    case .int8, .int16, .int32, .int64, .uint8, .uint16, .uint32, .uint64:
        guard let (mag, neg, big) = m.foreignInteger(v) else { return no("not an Integer") }
        if big { return no(neg && t == .uint64 ? "negative" : "out of range") }
        if t == .uint64 {
            guard !neg || mag == 0 else { return no("negative") }
            return .success(ForeignArgument(word: mag))
        }
        // The magnitude first, before any arithmetic on it.
        let r = t.range!
        if neg {
            guard mag <= UInt64(bitPattern: Int64.min), Int64(bitPattern: 0 &- mag) >= r.lowerBound else { return no("out of range") }
            return .success(ForeignArgument(word: 0 &- mag))
        }
        guard mag <= UInt64(r.upperBound) else { return no("out of range") }
        return .success(ForeignArgument(word: mag))
    case .float32, .double:
        var d: Double
        if let f = m.double(v) {
            d = f
        } else if let (mag, neg, big) = m.foreignInteger(v) {
            guard !big else { return no("an Integer that does not convert exactly") }
            // An Integer only when it converts exactly.
            guard let x = Double(exactly: mag), UInt64(exactly: x) == mag else { return no("an Integer that does not convert exactly") }
            d = neg ? -x : x
            if t == .float32 {
                guard let f = Float(exactly: d) else { return no("an Integer that does not convert exactly") }
                d = Double(f)
            }
        } else {
            return no("not a Float")
        }
        if t == .float32 {
            let f = Float(d)
            if d.isFinite && !f.isFinite { return no("out of range for Float32") }
            return .success(ForeignArgument(word: UInt64(f.bitPattern)))
        }
        return .success(ForeignArgument(word: d.bitPattern))
    case .cBool:
        if v == m.trueObject { return .success(ForeignArgument(word: 1)) }
        if v == m.falseObject { return .success(ForeignArgument(word: 0)) }
        return no("not true or false")
    case .cString:
        if v == m.nilObject { return .success(ForeignArgument(word: 0)) }
        if e.spanClass != 0, v.isObject, m.classIndex(of: v) == e.spanClass { return no("a ByteSpan, where a CString is declared") }
        guard v.isObject, om.isBytes(v), m.classIndex(of: v) == WellKnown.string || m.classIndex(of: v) == WellKnown.symbol else {
            return no("not a String")
        }
        if om.header(v).isLongBytes { return no("a String past \(Header.longBytesFrom) bytes") }
        let n = Int(om.count(of: v))
        guard let a = unsafe arena else {
            for k in 0..<n where om.loadByte(v, k) == 0 { return no("a String with a NUL inside") }
            return .success(ForeignArgument())
        }
        let arg = fs.checking ? foreignCopyChecked(om, v, 0, n, nul: true, pristine: true)
            : unsafe foreignCopyIn(om, v, 0, n, nul: true, a)
        if unsafe foreignHasNul(arg.buffer!, n) {
            arg.release()
            return no("a String with a NUL inside")
        }
        return .success(arg)
    case .byteArray:
        // Part 4c: a span of exactly the class 174 was handed (one compare
        // more on a buffer argument; none on any other type).
        if e.spanClass != 0, v.isObject, m.classIndex(of: v) == e.spanClass {
            return unsafe foreignSpanArgument(m, fs, e, i, t, v, arena: arena)
        }
        guard v.isObject, om.isBytes(v), m.classIndex(of: v) == WellKnown.byteArray || m.classIndex(of: v) == WellKnown.string
                || m.classIndex(of: v) == WellKnown.symbol else { return no("not a ByteArray or a String") }
        let h = om.header(v)
        let direct = (h.isLarge || fs.switches.directForAny) && !om.isReadOnly(v)
        if !direct && h.isLongBytes {
            return no("a read-only byte object past \(Header.longBytesFrom) bytes (one is copied, and past that refused)")
        }
        // Part 4c, part 1: the whole object, offset 0 (a span names a part).
        let n = Int(om.count(of: v))
        guard let a = unsafe arena else { return .success(ForeignArgument(object: v, offset: 0, count: n)) }
        if fs.checking { return .success(foreignCopyChecked(om, v, 0, n, nul: false, pristine: true)) }
        if direct { return .success(foreignDirect(om, v, 0, n)) }
        if fs.switches.heapPointerPassed {
            return unsafe .success(ForeignArgument(word: UInt64(UInt(bitPattern: om.bytesBase(v)))))
        }
        return unsafe .success(foreignCopyIn(om, v, 0, n, nul: false, a))
    case .inOutBytes:
        if e.spanClass != 0, v.isObject, m.classIndex(of: v) == e.spanClass {
            return unsafe foreignSpanArgument(m, fs, e, i, t, v, arena: arena)
        }
        guard v.isObject, om.isBytes(v), m.classIndex(of: v) == WellKnown.byteArray else { return no("not a ByteArray") }
        if om.isReadOnly(v) { return no("a read-only ByteArray") }
        let n = Int(om.count(of: v))
        guard let a = unsafe arena else { return .success(ForeignArgument(object: v, offset: 0, count: n)) }
        if fs.checking { return .success(foreignCopyChecked(om, v, 0, n, nul: false, pristine: false)) }
        if om.header(v).isLarge || fs.switches.directForAny { return .success(foreignDirect(om, v, 0, n)) }
        if fs.switches.heapPointerPassed {
            return unsafe .success(ForeignArgument(word: UInt64(UInt(bitPattern: om.bytesBase(v)))))
        }
        return unsafe .success(foreignCopyIn(om, v, 0, n, nul: false, a))
    case .address:
        if v == m.nilObject { return .success(ForeignArgument(word: 0)) }
        if e.spanClass != 0, v.isObject, m.classIndex(of: v) == e.spanClass {
            return unsafe foreignSpanArgument(m, fs, e, i, t, v, arena: arena)
        }
        guard foreignIsKind(m, v, of: e.addressClass), !om.isBytes(v), om.count(of: v) >= 2 else { return no("not an ExternalAddress") }
        let a = om.load(v, 0), s = om.load(v, 1)
        guard s.isSmallInteger, s.smallIntegerValue == fs.stamp else { return no("an address of another launch, or freed") }
        guard let (mag, neg, big) = m.foreignInteger(a), !neg, !big else { return no("an ExternalAddress with no address") }
        var arg = ForeignArgument(word: mag)
        switch foreignMemory(m, fs, e, v, mag) {
        case .failure(let r): return no(r.reason)
        case .success(let mem):
            if let mem {
                arg.cell = mem.cell
                arg.left = mem.left
            }
        }
        return .success(arg)
    case .structure, .structurePointer:
        // With no memory given: the checks alone (primitive 175). A call
        // with a structure makes its own (`foreignCallStructured`).
        var cells = unsafe ForeignFieldCells(at: UnsafeMutableRawPointer(bitPattern: 8)!)  // no Array, none written
        return unsafe foreignStructureArgument(m, fs, e, i, v, arena: arena, hold: .none, cells: &cells)
    case .void:
        return no("Void is not an argument")
    }
}

/// Calling C, part 4c, part 2 (docs/modules/ffi-views-errno.md): a
/// `ByteSpan` where a `ByteArray`, an `InOutBytes` or an `ExternalAddress`
/// is declared. Its three slots are read here once, and nothing after reads
/// the span again: `b` (slot 1, the object) is checked here and is the
/// argument's `object` (the root `foreignSpanRoots` takes, the copy in, the
/// address, the held list and the copy back use it); `s` and `z` (slots 2
/// and 3, the start from 1 and the size) are checked one by one before any
/// arithmetic and become the argument's `offset` (s - 1) and `count` (z),
/// which the copy in, the length's room and the copy back read. The
/// primitive is the boundary: the kernel's checks of `ByteSpan` are a
/// convenience. Out of line: a call with no span carries none of it.
@inline(never)
func foreignSpanArgument(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ i: Int, _ t: ForeignType, _ v: Oop,
                         arena: ForeignArenaPointer?) -> Result<ForeignArgument, ForeignRefusal> {
    let om = m.om
    func no(_ why: String) -> Result<ForeignArgument, ForeignRefusal> {
        .failure(.init(reason: "argument \(i + 1) of \(e.name) (\(t.name)): \(why)"))
    }
    guard !om.isBytes(v), om.count(of: v) >= 3 else { return no("a ByteSpan of another shape") }
    let b = om.load(v, 0), st = om.load(v, 1), sz = om.load(v, 2)
    guard st.isSmallInteger else { return no("a ByteSpan whose start is not a SmallInteger") }
    guard sz.isSmallInteger else { return no("a ByteSpan whose size is not a SmallInteger") }
    let s = st.smallIntegerValue, z = sz.smallIntegerValue
    guard s >= 1 else { return no("a ByteSpan whose start \(s) is before 1") }
    guard z >= 0 else { return no("a ByteSpan whose size \(z) is negative") }
    if b == m.nilObject { return no("a ByteSpan over nil") }
    if b.isObject, m.classIndex(of: b) == e.spanClass { return no("a ByteSpan over a ByteSpan") }
    // Both are 0 or more now; `s - 1` cannot overflow, and the end is
    // checked as `z <= n - (s - 1)` once `s - 1 <= n` holds.
    let off = s &- 1
    func fits(_ n: UInt64) -> Bool { UInt64(off) <= n && UInt64(z) <= n &- UInt64(off) }
    func past(_ n: UInt64) -> Result<ForeignArgument, ForeignRefusal> {
        no("a ByteSpan past the end of its bytes (start \(s), size \(z), of \(n) bytes)")
    }
    switch t {
    case .byteArray, .inOutBytes:
        guard b.isObject, om.isBytes(b) else { return no("a ByteSpan over an object that is not a byte object") }
        let ci = m.classIndex(of: b)
        if t == .byteArray {
            guard ci == WellKnown.byteArray || ci == WellKnown.string || ci == WellKnown.symbol else {
                return no("a ByteSpan over a byte object that is not a ByteArray or a String")
            }
        } else {
            guard ci == WellKnown.byteArray else { return no("a ByteSpan over a byte object that is not a ByteArray") }
            if om.isReadOnly(b) { return no("a ByteSpan over a read-only ByteArray") }
        }
        let n = om.count(of: b)
        guard fits(n) else { return past(n) }
        let offset = Int(off), count = Int(z)
        let h = om.header(b)
        let direct = (h.isLarge || fs.switches.directForAny) && !om.isReadOnly(b)
        if !direct && h.isLongBytes {
            return no("a ByteSpan over a read-only byte object past \(Header.longBytesFrom) bytes (one is copied, and past that refused)")
        }
        var a: ForeignArgument
        if let ar = unsafe arena {
            if fs.checking {
                a = foreignCopyChecked(om, b, offset, count, nul: false, pristine: t == .byteArray)
            } else if direct {
                a = foreignDirect(om, b, offset, count)
            } else if fs.switches.spanWholeWords {
                // The broken variant: whole words from the first the span
                // touches to its last, and C given the span's byte in them.
                let lo = offset & ~7, hi = Swift.min((offset &+ count &+ 7) & ~7, Int(n))
                a = unsafe foreignCopyIn(om, b, lo, hi &- lo, nul: false, ar)
                a.word &+= UInt64(offset &- lo)
            } else {
                a = unsafe foreignCopyIn(om, b, offset, count, nul: false, ar)
            }
        } else {
            a = ForeignArgument(object: b, offset: offset, count: count)
        }
        a.span = true
        return .success(a)
    case .address:
        // An ExternalBytes of this launch (its slots: address, stamp,
        // memory, size, cell), the part's address and the span's size as
        // the bytes left.
        guard foreignIsKind(m, b, of: e.addressClass), !om.isBytes(b), om.count(of: b) >= 5 else {
            return no("a ByteSpan over an object that is not an ExternalBytes")
        }
        let bs = om.load(b, 1)
        guard bs.isSmallInteger, bs.smallIntegerValue == fs.stamp else { return no("a ByteSpan over an ExternalBytes of another launch, or freed") }
        guard let (base, neg, big) = m.foreignInteger(om.load(b, 0)), !neg, !big else { return no("a ByteSpan over an ExternalBytes with no address") }
        switch foreignMemory(m, fs, e, b, base) {
        case .failure(let r): return no(r.reason)
        case .success(let mem):
            guard let mem else { return no("a ByteSpan over an ExternalBytes that names no memory") }
            guard fits(mem.left) else { return past(mem.left) }
            var a = ForeignArgument(word: base &+ UInt64(off))
            a.cell = mem.cell
            a.left = UInt64(z)
            a.object = b.raw
            a.offset = Int(off)
            a.count = Int(z)
            a.span = true
            return .success(a)
        }
    default:
        return no("a ByteSpan, where \(t.name) is declared")
    }
}

/// Part 4c's follow-up: how many pending-root slots a worker owns for the
/// objects of its calls' spans (the brief's open question 1: 4; a call
/// with more spans takes ordinary pending roots for the rest).
let foreignSpanSlots = 4

/// Structures: the slot after them holds what a call made before C for what
/// it answers and writes back (`foreignMakeAhead`), under the same rules.
let foreignOwnSlots = foreignSpanSlots + 1

/// Part 4c, part 2: each span's object held by a pending root for the call
/// (another Process may store into the span's slot meanwhile, and no stop
/// waits for a call in C), taken after every argument was made and checked
/// and before the call goes away, so the ways out before the call took
/// none. False, with none kept, when the pending table is full. Out of
/// line: only a call with a span comes here.
///
/// Part 4c's follow-up (docs/modules/ffi-views-errno.md, "The follow-up as
/// built"): the first `foreignSpanSlots` spans of a call are held in the
/// worker's own slots, with no lock (part 1: the pending lock, taken twice
/// a call by every caller, kept eight callers of a span at 30 times one
/// caller's time). Each store is seq_cst and is made here, before
/// `awayBegin`, while the worker is inside the VM: no stop runs until the
/// worker parks or is away, and its store of away (or the mutex-way
/// `awayBegin`'s mutex) follows this store, so a stop's `gatherRoots` and a
/// forward read the object; a young collection's `globalRoots` reads the
/// slot relaxed while the worker runs and sees 0 or the object, as it saw
/// before or after a `registerPending` under the lock. A slot past the
/// fourth is an ordinary pending root, as before. The slots of a call are
/// its own: the worker makes one call at a time and no poll comes between
/// here and the release.
@inline(never)
func foreignSpanRoots(_ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ args: UnsafeMutableBufferPointer<ForeignArgument>,
                      _ argc: Int) -> Bool {
    if fs.switches.spanNotRooted { return true }
    let base = unsafe w.pointee.foreignSpanBase
    var mine = 0
    for i in 0..<argc where unsafe args[i].span {
        if base >= 0 && mine < foreignSpanSlots && !fs.switches.spanSlotsUnused {
            let h = base &+ mine
            unsafe atomicWord(UnsafeMutableRawPointer(vm.pointee.pendingSlots))[h].store(args[i].object, ordering: .sequentiallyConsistent)
            unsafe args[i].root = h
            mine &+= 1
            continue
        }
        let h = unsafe registerPending(vm, Oop(raw: args[i].object))
        if h < 0 {
            unsafe foreignSpanRootsRelease(vm, w, fs, args, argc)
            return false
        }
        unsafe args[i].root = h
    }
    return true
}

/// The roots `foreignSpanRoots` took, given back (on every way out of a
/// call that took them: the call made, through the defer after the copies
/// back and the answer, or a root that could not be taken). A worker's own
/// slot is cleared with a seq_cst store, after `awayEnd`: the worker is
/// past its door, which waits out any stop, so no stop reads the slot
/// between the call and here (and the copy back read the slot's object
/// first: a forward in the call rewrote it). The broken variant
/// `spanSlotKept` leaves the slot holding its object; the stop verifier
/// fails at the next stop.
@inline(never)
func foreignSpanRootsRelease(_ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ args: UnsafeMutableBufferPointer<ForeignArgument>,
                             _ argc: Int) {
    let base = unsafe w.pointee.foreignSpanBase
    for i in 0..<argc where unsafe args[i].root >= 0 {
        let h = unsafe args[i].root
        if base >= 0 && h >= base && h < base &+ foreignSpanSlots {
            if !fs.switches.spanSlotKept {
                unsafe atomicWord(UnsafeMutableRawPointer(vm.pointee.pendingSlots))[h].store(0, ordering: .sequentiallyConsistent)
            }
        } else {
            unsafe unregisterPending(vm, h)
        }
        unsafe args[i].root = -1
    }
}

/// A span's root as it names its object now (after the door: a forward
/// during the call rewrote it), read as it was stored.
@inline(__always)
func foreignRootNow(_ vm: VMPointer, _ h: Int) -> UInt64 {
    unsafe atomicWord(UnsafeMutableRawPointer(vm.pointee.pendingSlots))[h].load(ordering: .sequentiallyConsistent)
}

/// A slot read relaxed: by the counts and the stop verifier, which need
/// the value and no order (and in the seeded build a relaxed load is no
/// scheduling point, so the verifier moves no seeded schedule).
@inline(__always)
func foreignRootPeek(_ vm: VMPointer, _ h: Int) -> UInt64 {
    unsafe atomicWord(UnsafeMutableRawPointer(vm.pointee.pendingSlots))[h].load(ordering: .relaxed)
}

/// Part 4c's follow-up: the workers' own span slots that hold an object
/// now (each read relaxed: a snapshot): what `pendingRootCount` and `isQuiescent` add
/// to the pending count, so a span held in C counts as its root did.
func foreignSpanSlotsHeld(_ vm: VMPointer) -> Int {
    var n = 0
    for k in unsafe 0..<vm.pointee.workerCount {
        let base = unsafe vm.worker(k).pointee.foreignSpanBase
        if base < 0 { continue }
        for j in 0..<foreignOwnSlots where unsafe foreignRootPeek(vm, base &+ j) != 0 { n &+= 1 }
    }
    return n
}

/// Part 4c's follow-up, the stop verifier: a worker that is not in a call
/// (not away the mutex way, its word not away or back the lock-free way)
/// holds nothing in its own span slots. Called in a stop, under the
/// safepoint mutex.
func foreignSpanSlotsStrayLocked(_ vm: VMPointer) -> String? {
    for k in unsafe 0..<vm.pointee.workerCount {
        let base = unsafe vm.worker(k).pointee.foreignSpanBase
        if base < 0 { continue }
        if unsafe vm.pointee.safepoint.pointee.away[k] { continue }
        // Relaxed: in a stop, under the safepoint mutex, every worker parked
        // or away; the word and the slots are read for their values (and a
        // relaxed load is no seeded scheduling point).
        if AwayWord.state(unsafe vm.shared(k).pointee.away.load(ordering: .relaxed)) != AwayWord.inside { continue }
        // Structures: the last slot is held while its primitive allocates.
        let own = unsafe vm.worker(k).pointee.primitiveMethod == 0 ? foreignOwnSlots : foreignSpanSlots
        for j in 0..<own where unsafe foreignRootPeek(vm, base &+ j) != 0 {
            return "worker \(k)'s span slot \(j) holds an object outside a call"
        }
    }
    return nil
}

/// Calling C, part 2, part 2: the small copy. `n` bytes of the byte object
/// `o` copied once, heap to C memory, by words: the body read through the
/// state word just loaded, each word a relaxed atomic load as the
/// relocator's and the young collectors' copies read it (a body that moves
/// meanwhile is read whole from the copy it left: the old body stays until
/// this worker's epoch word passes, and this primitive does not poll). The
/// last word is read whole (a body is whole words) and stored whole into
/// the copy, whose room is rounded up to words. The room is the call's
/// stack arena while it lasts, else malloc'd (`ForeignArena`); one byte more
/// for a C string's NUL, and never empty, so an empty ByteArray is a valid
/// pointer.
///
/// Calling C, part 4c, part 1: an object, an offset and a count. The bytes
/// `offset ..< offset + n` of `o` (the caller checked them inside it) are
/// the copy's; `foreignReadPart` reads them.
func foreignCopyIn(_ om: ObjectMemory, _ o: Oop, _ offset: Int, _ n: Int, nul: Bool, _ a: ForeignArenaPointer) -> ForeignArgument {
    let room = (n &+ (nul ? 1 : 0) &+ 7) & ~7
    let (p, owned) = unsafe a.pointee.take(room == 0 ? 8 : room)
    unsafe foreignReadPart(om, o, offset, n, into: p)
    if nul { unsafe p.storeBytes(of: 0, toByteOffset: n, as: UInt8.self) }
    var arg = unsafe ForeignArgument(word: UInt64(UInt(bitPattern: p)), buffer: p, count: n, owned: owned)
    arg.object = o.raw
    arg.offset = offset
    return arg
}

/// Calling C, part 4c, part 1: the bytes `offset ..< offset + n` of the
/// byte object `o` into `d` (room for whole words: `(n + 7) / 8` of them),
/// read by words as the copies always read a body (each word a relaxed
/// atomic load from the state word just loaded). At offset 0 the loop is
/// the one the copies had; at another offset each word of the copy is
/// made of two words of the body, and no word past the part's last is
/// read (the body ends at its last whole word). The bytes of the last word
/// past `n` are 0: the copy holds nothing of the object outside the part.
@inline(__always)
func foreignReadPart(_ om: ObjectMemory, _ o: Oop, _ offset: Int, _ n: Int, into p: UnsafeMutableRawPointer) {
    let words = (n &+ 7) &>> 3
    let base = om.stateWord(o.raw) &+ 8
    let d = unsafe p.assumingMemoryBound(to: UInt64.self)
    let sh = UInt64(offset & 7) &<< 3
    if sh == 0 {
        let start = base &+ UInt64(offset)
        var k = 0
        while k < words {
            unsafe d[k] = om.wordAtomic(atOffset: start &+ UInt64(k &<< 3))
            k &+= 1
        }
    } else if n > 0 {
        let first = offset &>> 3, last = (offset &+ n &- 1) &>> 3
        var cur = om.wordAtomic(atOffset: base &+ UInt64(first &<< 3))
        var k = 0
        while k < words {
            let at = first &+ k &+ 1
            let next = at <= last ? om.wordAtomic(atOffset: base &+ UInt64(at &<< 3)) : 0
            unsafe d[k] = (cur &>> sh) | (next &<< (64 &- sh))
            cur = next
            k &+= 1
        }
    }
    let tail = n & 7
    if tail != 0 {
        let k = words &- 1
        unsafe d[k] = d[k] & ((UInt64(1) &<< UInt64(tail &<< 3)) &- 1)
    }
}

/// Calling C, part 2, part 3: a byte object that is a run, passed where it
/// lies: its body's address, nothing copied in or back. A run is never
/// young, never relocated, and never compacted (compaction pins live
/// runs); it is freed only in a stop, and the object is held for the call
/// by the sender's stack (173) or a pending root (176). Since calling C,
/// part 3, stops run during a call: the body is listed as held for the
/// call, and `become:`, a forward and a reshape that name it are refused
/// (`foreignHeldRefusal`). The tables: docs/modules/ffi-buffers.md "Part
/// 3" and docs/modules/ffi-leave-vm.md "Part 2".
///
/// Calling C, part 4c, part 1: the part `offset ..< offset + n`, its first
/// byte's address; what is held is the object (`object`).
func foreignDirect(_ om: ObjectMemory, _ v: Oop, _ offset: Int, _ n: Int) -> ForeignArgument {
    var a = unsafe ForeignArgument(word: UInt64(UInt(bitPattern: om.bytesBase(v))) &+ UInt64(offset))
    a.direct = true
    a.object = v.raw
    a.offset = offset
    a.count = n
    return a
}

/// Calling C, part 2, part 6: an address knows its memory. Slot 2 of an
/// `ExternalAddress` is the `ExternalBytes` it was made from, or nil for
/// one C gave. For one made from an `ExternalBytes` (its slots: address,
/// stamp, memory, size, cell), answers that memory's cell (whose stamp
/// `free` takes) and the bytes left from the address to its end; refused
/// when the memory was freed or the address lies outside it. nil for an
/// address with no memory: nothing is known of it.
func foreignMemory(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ v: Oop, _ address: UInt64)
    -> Result<(cell: Oop, left: UInt64)?, ForeignRefusal> {
    let om = m.om
    guard om.count(of: v) >= 3 else { return .success(nil) }
    let mem = om.load(v, 2)
    if mem == m.nilObject { return .success(nil) }
    let bad = Result<(cell: Oop, left: UInt64)?, ForeignRefusal>.failure(.init(reason: "an ExternalAddress whose memory is not an ExternalBytes"))
    guard foreignIsKind(m, mem, of: e.addressClass), !om.isBytes(mem), om.count(of: mem) >= 5 else { return bad }
    let cell = om.load(mem, 4)
    guard foreignIsKind(m, cell, of: e.addressClass), !om.isBytes(cell), om.count(of: cell) >= 2 else { return bad }
    let ms = om.load(mem, 1), cs = om.load(cell, 1)
    guard ms.isSmallInteger, ms.smallIntegerValue == fs.stamp, cs.isSmallInteger, cs.smallIntegerValue == fs.stamp else {
        return .failure(.init(reason: "an address of freed memory"))
    }
    guard let (base, bneg, bbig) = m.foreignInteger(om.load(mem, 0)), !bneg, !bbig,
          let (size, sneg, sbig) = m.foreignInteger(om.load(mem, 3)), !sneg, !sbig,
          base <= UInt64.max - size else { return bad }
    guard address >= base, address - base <= size else { return .failure(.init(reason: "an address outside its ExternalBytes")) }
    return .success((cell, size - (address - base)))
}

/// The checking mode's guards (part 5): this many bytes of a known pattern
/// before and after a checked copy.
let foreignGuardBytes = 64

/// The guard's byte at `k`: a pattern a stray write is unlikely to repeat.
@inline(__always)
func foreignGuardByte(_ k: Int) -> UInt8 { UInt8(truncatingIfNeeded: 0xA5 &+ k &* 37) }

/// Calling C, part 2, part 5: the checking mode's copy of a byte argument,
/// whatever its size, malloc'd: a guard, the bytes (one more for a C
/// string's NUL), a second guard right after them, and when `pristine` a
/// copy of what went in, for the comparison after the call. The bytes are
/// read as `foreignCopyIn` reads them (part 4c, part 1: the part
/// `offset ..< offset + n` of `o`).
func foreignCopyChecked(_ om: ObjectMemory, _ o: Oop, _ offset: Int, _ n: Int, nul: Bool, pristine: Bool) -> ForeignArgument {
    let g = foreignGuardBytes, room = n &+ (nul ? 1 : 0)
    let words = (n &+ 7) &>> 3
    let total = g &+ max(room, words &<< 3) &+ g &+ (pristine ? n : 0)
    let base = UnsafeMutableRawPointer.allocate(byteCount: max(total, 1), alignment: 16)
    let data = unsafe base + g
    unsafe foreignReadPart(om, o, offset, n, into: data)
    if nul { unsafe data.storeBytes(of: 0, toByteOffset: n, as: UInt8.self) }
    for j in 0..<g {
        unsafe base.storeBytes(of: foreignGuardByte(j), toByteOffset: j, as: UInt8.self)
        unsafe data.storeBytes(of: foreignGuardByte(j), toByteOffset: room &+ j, as: UInt8.self)
    }
    if pristine {
        let p = unsafe data + (room &+ g)
        for j in 0..<n { unsafe p.storeBytes(of: data.load(fromByteOffset: j, as: UInt8.self), toByteOffset: j, as: UInt8.self) }
    }
    var a = unsafe ForeignArgument(word: UInt64(UInt(bitPattern: data)), buffer: data, count: n, owned: false)
    unsafe a.guardBase = base
    a.pristine = pristine
    a.object = o.raw
    a.offset = offset
    return a
}

/// The checking mode's memory for a structure by pointer: `n` bytes of 0
/// between guards, as `foreignCopyChecked` lays a buffer out.
func foreignGuarded(_ n: Int) -> ForeignArgument {
    let g = foreignGuardBytes
    let base = UnsafeMutableRawPointer.allocate(byteCount: g &+ n &+ g, alignment: 16)
    let data = unsafe base + g
    unsafe Bytes.set(data, 0, n)
    for j in 0..<g {
        unsafe base.storeBytes(of: foreignGuardByte(j), toByteOffset: j, as: UInt8.self)
        unsafe data.storeBytes(of: foreignGuardByte(j), toByteOffset: n &+ j, as: UInt8.self)
    }
    var a = unsafe ForeignArgument(word: UInt64(UInt(bitPattern: data)), buffer: data, count: n, owned: false)
    unsafe a.guardBase = base
    return a
}

/// After a checked call (part 5): what C wrote outside a checked copy, or
/// into one it may only read. Each finding is one line handed to the host
/// and counted; nothing fails the primitive, the call has run.
func foreignCheckAfter(_ vm: VMPointer, _ fs: ForeignState, _ e: ForeignEntry, _ i: Int, _ a: ForeignArgument) {
    guard let base = unsafe a.guardBase, let data = unsafe a.buffer else { return }
    let g = foreignGuardBytes, n = a.count
    let room = n &+ (e.types.arguments[i] == .cString ? 1 : 0)
    let what = "\(e.name) argument \(i + 1) (\(e.types.name(at: i)), \(n) bytes)"
    func found(_ line: String) {
        unsafe vm.count(.foreignFindings)
        fs.config?.report?("kajo: foreign check: \(what): \(line)")
    }
    var before: [Int] = [], after: [Int] = []
    for j in 0..<g {
        if unsafe base.load(fromByteOffset: j, as: UInt8.self) != foreignGuardByte(j) { before.append(j &- g) }
        if unsafe data.load(fromByteOffset: room &+ j, as: UInt8.self) != foreignGuardByte(j) { after.append(j) }
    }
    if !before.isEmpty { found("\(before.count) byte\(before.count == 1 ? "" : "s") written before its start (from \(before.first!) to \(before.last!))") }
    if !after.isEmpty { found("\(after.count) byte\(after.count == 1 ? "" : "s") written after its end (from +\(after.first!) to +\(after.last!))") }
    if a.pristine {
        let p = unsafe data + (room &+ g)
        var changed = 0, first = -1
        for j in 0..<n where unsafe data.load(fromByteOffset: j, as: UInt8.self) != p.load(fromByteOffset: j, as: UInt8.self) {
            changed &+= 1
            if first < 0 { first = j }
        }
        if changed > 0 { found("\(changed) byte\(changed == 1 ? "" : "s") written into it, which C may only read (the first at \(first))") }
    }
}

/// Whether the `n` bytes at `p` hold a 0.
func foreignHasNul(_ p: UnsafeMutableRawPointer, _ n: Int) -> Bool {
    let b = unsafe p.assumingMemoryBound(to: UInt8.self)
    var k = 0
    while k < n {
        if unsafe b[k] == 0 { return true }
        k &+= 1
    }
    return false
}

/// The copy back of an `InOutBytes` (part 2): `n` bytes from C memory into
/// the byte object `o`, by words, under hazard slot 0 held for this loop
/// only. Under the hazard neither the relocator nor a young collector moves
/// the body (both check the slots after their CAS and wait), so no
/// post-store check is needed (as primitive 38's copy); whole words first,
/// each a relaxed atomic store, then the last bytes one by one, so the
/// padding past the object's last byte is never written. The hazard's
/// releasing store orders them before any collector's copy that follows.
///
/// Calling C, part 4c, part 1: into the part `offset ..< offset + n` of
/// `o` (the caller checked it inside `o`'s bytes). No byte outside the part
/// is written: a whole word is stored only where every byte of it is in
/// the part, and the bytes before the first such word and after the last
/// one go one by one. At offset 0 this is the loop it was.
func foreignCopyBack(_ vm: VMPointer, _ w: WorkerPointer, _ om: ObjectMemory, _ o: Oop, _ offset: Int,
                     _ p: UnsafeMutableRawPointer, _ n: Int) {
    let sw = unsafe hazardAcquire(vm, w, 0, o)
    let base = sw &+ 8
    let end = offset &+ n
    var b = offset
    while b < end && b & 7 != 0 {
        unsafe om.storeByte(atState: sw, b, p.load(fromByteOffset: b &- offset, as: UInt8.self))
        b &+= 1
    }
    while b &+ 8 <= end {
        unsafe om.setWordAtomic(atOffset: base &+ UInt64(b), p.loadUnaligned(fromByteOffset: b &- offset, as: UInt64.self))
        b &+= 8
    }
    while b < end {
        unsafe om.storeByte(atState: sw, b, p.load(fromByteOffset: b &- offset, as: UInt8.self))
        b &+= 1
    }
    unsafe hazardRelease(vm, w, 0)
}

/// The C memory a call's copies live in (part 2): the call's own stack
/// arena of `foreignArenaBytes` while it lasts (Swift keeps a temporary
/// allocation of 1024 bytes or less on the stack, more it mallocs:
/// `~/kajo-scratch/ffi/buffers/part2/stack2.txt`), then malloc for each
/// copy that does not fit, freed after the call.
@safe struct ForeignArena {
    let base: UnsafeMutableRawPointer
    var used = 0

    mutating func take(_ bytes: Int) -> (UnsafeMutableRawPointer, owned: Bool) {
        if used &+ bytes <= foreignArenaBytes {
            let p = unsafe base + used
            used &+= bytes
            return unsafe (p, false)
        }
        return (UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16), true)
    }
}
typealias ForeignArenaPointer = UnsafeMutablePointer<ForeignArena>

/// The stack arena's size: Swift's own bound for a temporary on the stack.
let foreignArenaBytes = 1024

/// What is wrong with calling `method` with `args` (an Array), or nil.
func foreignWhy(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ method: Oop, _ args: Oop) -> String? {
    switch foreignBinding(m, method) {
    case .failure(let r): return r.reason
    case .success(let b):
        // Part 4d: a marked binding in a host that turns no main worker,
        // said before it is resolved.
        if b.types.mainThread, unsafe vm.pointee.hooks.wakeMain == nil { return foreignNoMainWorker(b.name) }
    }
    guard let e = unsafe fs.entry(vm, method.raw) else { return "not resolved, or a structure's class changed since" }
    // Part 4d: a marked binding off the main worker or its thread.
    if e.mainThread, let why = unsafe foreignMainRefusal(fs, w, e) { return why }
    guard args.isObject, m.classIndex(of: args) == WellKnown.array else { return "the arguments are not an Array" }
    let n = Int(m.om.count(of: args))
    guard n == e.types.arguments.count else { return "\(n) arguments where \(e.name) takes \(e.types.arguments.count)" }
    var made: [ForeignArgument] = []
    for i in 0..<n {
        switch foreignArgument(m, fs, e, i, m.om.load(args, i), arena: nil) {
        case .success(let a): made.append(a)
        case .failure(let r): return r.reason
        }
    }
    return foreignLengthRefusal(m, e, spanObjectRoom: fs.switches.spanLengthOfObject, argument: { made[$0] }, value: { m.om.load(args, $0) })
}

// MARK: - the call

func foreignCall(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ c: PrimitiveCall) -> Oop {
    // As `foreignUnavailable`, from plain fields (part 4b).
    // A release image needs no test here: its bindings were resolved
    // through its app's table or are not resolved.
    guard fs.mayCall else { return .none }
    // The method the worker runs the primitive of (`primitiveSend`'s word).
    let method = unsafe w.pointee.primitiveMethod
    // Part 7: the worker's line, when it names this method at the table's
    // generation (the generation read before a look-up fills the line).
    let gen = fs.generation.load(ordering: .relaxed)
    let line = unsafe w.pointee.foreignCache
    if line.method == method, line.generation == gen || fs.switches.cacheIgnoresGeneration, let p = unsafe line.entry {
        unsafe w.pointee.foreignCache.hits &+= 1
        // Part 4b: the entry used unretained for the call. The table and its
        // retired list keep every entry they published until the VM's end,
        // so the line never names a freed one and no reference of the call's
        // own is needed (the entry is shared by every caller of the binding:
        // a count on it was a write of one line by every caller).
        return unsafe Unmanaged<ForeignEntry>.fromOpaque(p)._withUnsafeGuaranteedRef { e in
            guard e.callArgc == c.argc else { return unsafe foreignCallMarked(m, vm, w, fs, e, c) }
            // The arguments are on the sender's stack, a root of every stop,
            // read before the call and, for the copies back, after it.
            return unsafe foreignCallMade(m, vm, w, fs, e, value: { m.argument($0, of: c) })
        }
    }
    return unsafe foreignCallLookingUp(m, vm, w, fs, c, method: method, generation: gen)
}

/// A call whose worker's line does not name its binding: the table looked
/// up (a reference of the call's own to the entry it found), the line
/// filled, the call made. Out of line (`just arc-check`, 6).
@inline(never)
func foreignCallLookingUp(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ c: PrimitiveCall,
                          method: UInt64, generation gen: UInt64) -> Oop {
    let line = unsafe w.pointee.foreignCache
    guard let x = unsafe fs.entry(vm, method) else { return .none }
    unsafe w.pointee.foreignCache = ForeignCacheLine(method: method, generation: gen, entry: Unmanaged.passUnretained(x).toOpaque(),
                                                     hits: line.hits, fills: line.fills &+ 1)
    guard x.callArgc == c.argc else { return unsafe foreignCallMarked(m, vm, w, fs, x, c) }
    return unsafe foreignCallMade(m, vm, w, fs, x, value: { m.argument($0, of: c) })
}

/// Part 4d: primitive 173 for an entry whose `callArgc` did not match the
/// send: a marked binding (its `callArgc` is -1) is checked here and then
/// called as any binding, one with a structure (-1 too) is called its own
/// way; anything else fails as before. Out of line, on
/// the compare's failing branch, so a plain call's path is the start's.
@inline(never)
func foreignCallMarked(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ e: ForeignEntry,
                       _ c: PrimitiveCall) -> Oop {
    guard e.argc == c.argc else { return .none }
    if e.mainThread, unsafe foreignMainRefusal(fs, w, e) != nil { return .none }
    if unsafe e.structures != nil { return unsafe foreignCallStructured(m, vm, w, fs, e, value: { m.argument($0, of: c) }) }
    return unsafe foreignCallMade(m, vm, w, fs, e, value: { m.argument($0, of: c) })
}

/// Primitive 176, `Foreign primCall: aMethod arguments: anArray`: the
/// binding `aMethod` called with the values of `anArray`, each slot read
/// once before any check (another Process may write the Array during the
/// call); an `InOutBytes` value is held by a pending root for the call, a
/// root of every stop that a forward rewrites, and its bytes are copied
/// back into the object that root names after the call. Fails, having
/// called nothing, as 173 does.
func foreignCallByMethod(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ method: Oop, _ array: Oop) -> Oop {
    guard foreignUnavailable(m, fs) == nil else { return .none }
    guard method.isObject, array.isObject, m.classIndex(of: array) == WellKnown.array else { return .none }
    guard let e = unsafe fs.entry(vm, method.raw) else { return .none }
    // Part 4d (revision 1): a binding marked <mainThread> is called only on
    // the main worker, on the process's main thread; refused before any root
    // is taken and before anything of the call has an effect (primitive 175
    // then says why).
    if e.mainThread, unsafe foreignMainRefusal(fs, w, e) != nil { return .none }
    let n = e.types.arguments.count
    guard m.om.count(of: array) == UInt64(n) else { return .none }
    var values: [Oop] = []
    values.reserveCapacity(n)
    for i in 0..<n { values.append(m.om.load(array, i)) }
    var handles: [Int] = Array(repeating: -1, count: n)
    defer { for h in handles where h >= 0 { unsafe unregisterPending(vm, h) } }
    // Every argument that is an object is held for the call (calling C,
    // part 3, position 4: an InOutBytes for its copy back, a byte object
    // passed where it lies, an ExternalAddress and the ExternalBytes it
    // names): another Process may overwrite the Array's slot during the
    // call, and no stop waits for the call any more.
    for i in 0..<n where values[i].isObject && (!fs.switches.rootOnlyBuffers || e.types.arguments[i] == .inOutBytes
        || e.types.arguments[i] == .byteArray && m.om.isBytes(values[i]) && m.om.header(values[i]).isLarge) {
        let h = unsafe registerPending(vm, values[i])
        if h < 0 { return .none }
        handles[i] = h
    }
    if unsafe e.structures != nil {
        return unsafe foreignCallStructured(m, vm, w, fs, e, value: { i in
            handles[i] >= 0 ? Oop(raw: unsafe vm.pointee.pendingSlots[handles[i]]) : values[i]
        })
    }
    return unsafe foreignCallMade(m, vm, w, fs, e, value: { i in
        handles[i] >= 0 ? Oop(raw: unsafe vm.pointee.pendingSlots[handles[i]]) : values[i]
    })
}

/// The call itself, for both primitives: every check and copy into C
/// memory, the call in a blocking region, the copies back and the answer.
/// `value(i)` is the i-th argument; it is read before the call for the
/// checks and copies, and again after it, for an `InOutBytes`, to find the
/// object its bytes go back into.
private func foreignCallMade(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState,
                             _ e: ForeignEntry, value: (Int) -> Oop) -> Oop {
    // Part 4b: the entry's plain fields (no array of it is read on a call).
    let argc = e.argc
    return withUnsafeTemporaryAllocation(byteCount: foreignArenaBytes, alignment: 16) { arenaBytes in
    var arena = unsafe ForeignArena(base: arenaBytes.baseAddress!)
    return withUnsafeTemporaryAllocation(of: ForeignArgument.self, capacity: max(argc, 1)) { args in
        var made = 0
        defer { for k in 0..<made { unsafe args[k].release() } }
        // Part 4b: whether any argument is a buffer C holds where it lies or
        // an address of an `ExternalBytes`; only such a call takes a lock or
        // makes a list (`foreignBuffersBegin`), out of line.
        var direct = false, cell = false, buffers = false, spans = false
        for i in 0..<argc {
            switch unsafe foreignArgument(m, fs, e, i, value(i), arena: &arena) {
            case .success(let a):
                if a.direct { direct = true }
                if a.cell != nil { cell = true }
                if a.span { spans = true }
                if unsafe a.direct || a.buffer != nil { buffers = true }
                unsafe (args.baseAddress! + i).initialize(to: a)
                made += 1
            case .failure:
                unsafe vm.count(.foreignRefused)
                return .none
            }
        }
        if e.hasLengths, !fs.switches.lengthsNotChecked, unsafe foreignLengthsRefused(m, fs, e, args, value) {
            unsafe vm.count(.foreignRefused)
            return .none
        }
        // Part 6: a use of each ExternalBytes' memory begins, under the lock
        // that takes its stamp, or nothing is called (a free took it).
        let uses = cell && !fs.switches.usesNotCounted
        if uses, unsafe !foreignBeginUses(m, fs, args, argc) {
            unsafe vm.count(.foreignRefused)
            return .none
        }
        defer { if uses { unsafe foreignEndUses(fs, args, argc) } }
        // Part 4c, part 2: each span's object held for the call. Every way
        // out above took none; from here the only way out is the call made,
        // and the roots are given back after the copies back (part 4c's
        // follow-up: before the answer, which may allocate and so stop, so
        // that no stop finds a worker outside a call holding its own slot).
        if spans, unsafe !foreignSpanRoots(vm, w, fs, args, argc) {
            unsafe vm.count(.foreignRefused)
            return .none
        }
        return withUnsafeTemporaryAllocation(of: UnsafeMutableRawPointer?.self, capacity: max(argc, 1)) { ptrs in
            for i in 0..<argc { unsafe ptrs[i] = UnsafeMutableRawPointer(args.baseAddress! + i) }
            var result: UInt64 = 0
            // Part 4c: the errno of a binding marked <errno>, written by the
            // engine's call in C right after the function (a local on this
            // thread's stack, as `result`).
            var err: Int32 = 0
            unsafe foreignAcross(vm, w, fs, e, args, argc, direct: direct, value, &result, ptrs.baseAddress!, &err)
            // From here nothing fails the primitive.
            // Part 4c's follow-up: the worker's own counts, on its own line
            // (a word of the VM's counters every caller wrote was what kept
            // eight callers of a buffer from going faster than one).
            if spans { unsafe foreignCountSpans(vm, w.pointee.index, args, argc) }
            if buffers { unsafe foreignCountBuffers(vm, fs, e, w.pointee.index, args, argc) }
            unsafe foreignBuffersBack(m, vm, w, e, args, argc, value)
            // Part 4c's follow-up: the spans' roots given back, after the
            // door and the copies back, before the answer. The only way out
            // of a call that took them is through here (the call made: the
            // answer and its soft failure both come after; a root that could
            // not be taken was given back by `foreignSpanRoots` itself).
            if spans { unsafe foreignSpanRootsRelease(vm, w, fs, args, argc) }
            var answer = fs.switches.answerFails ? Oop.none : foreignAnswer(m, fs, e, result)
            // The broken variant: errno read here, after the door, the report,
            // the copies back and the answer.
            if e.keepsErrno && fs.switches.errnoAfterDoor { unsafe foreignKeepErrno(vm, w, Environment.errnoNow) }
            if answer == .none && !m.failed {
                if fs.switches.answerFailsSoftly { return .none }
                m.fail(.outOfMemory)
                answer = .none
            }
            return answer
        }
    }
    }
}

/// The way across, for every call: the direct buffers listed as held, away,
/// the engine's call, the door, the errno kept, the buffers unlisted, the
/// call counted. One place, compiled into each caller (`foreignCallMade`,
/// `foreignCallStructured`): what surrounds the call differs between them,
/// the order here does not.
@inline(__always)
func foreignAcross(_ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ e: ForeignEntry,
                   _ args: UnsafeMutableBufferPointer<ForeignArgument>, _ argc: Int, direct: Bool, _ value: (Int) -> Oop,
                   _ result: UnsafeMutableRawPointer, _ ptrs: UnsafeMutablePointer<UnsafeMutableRawPointer?>,
                   _ err: UnsafeMutablePointer<Int32>) {
    // Calling C, part 3 (docs/modules/ffi-leave-vm.md): the call goes
    // away. No stop waits for it; young rounds acknowledge it by
    // proxy over its flushed stack; its epoch word is quiescent.
    // Nothing here touches the heap and no address into it is in
    // `args` but a run's (a direct buffer: listed as held, so that a
    // stop refuses to exchange, forward or reshape it). The door
    // (`awayEnd`) waits out a stop and stores 0, E, E before the
    // copies back read the heap again.
    let me = unsafe w.pointee.index
    if direct { unsafe foreignHold(fs, me, args, argc, value) }
    unsafe awayBegin(vm, w, Unmanaged.passUnretained(e).toOpaque(), fs.awayRules)
    if let h = fs.afterAway { h(me) }
    // Part 4b: the engine's call, a `let` of the state (no copy of
    // the engine).
    if e.keepsErrno && !fs.switches.errnoAfterDoor {
        unsafe fs.engineCallErrno?(e.signature, e.function, result, ptrs, err)
    } else {
        unsafe fs.engineCall?(e.signature, e.function, result, ptrs)
    }
    if let h = fs.beforeDoor { h(me) }
    unsafe awayEnd(vm, w, fs.awayRules)
    // Part 4c: the number kept for the Process now running here (the
    // one that made the call: no poll since it was sent).
    if e.keepsErrno && !fs.switches.errnoAfterDoor { unsafe foreignKeepErrno(vm, w, err.pointee) }
    if direct { fs.unhold(me) }
    // Part 4b: the worker's own count, on its own line.
    unsafe vm.shared(me).pointee.foreignCalls.wrappingAdd(1, ordering: .relaxed)
}

/// After the call: each `InOutBytes` copy back into its object.
@inline(__always)
func foreignBuffersBack(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ e: ForeignEntry,
                        _ args: UnsafeMutableBufferPointer<ForeignArgument>, _ argc: Int, _ value: (Int) -> Oop) {
    for i in 0..<argc where unsafe e.kinds[i] == .inOutBytes {
        // Part 4c: a span's object as its root names it now (the
        // span's slot may name another object since; the bytes go
        // back to the one the call was made with), or under the
        // broken variant the oop read before the call.
        let o = unsafe args[i].span ? (args[i].root >= 0 ? Oop(raw: foreignRootNow(vm, args[i].root)) : Oop(raw: args[i].object))
            : value(i)
        // The object read before the call, as its root names it now
        // (calling C, part 3: a stop may have run during the call; a
        // `become:` swaps bodies under oops, so the root's oop may
        // name another body now: it is checked again here, a byte
        // object still, short, writable, and nothing is written when
        // it is not).
        guard let p = unsafe args[i].buffer, o.isObject, m.om.isBytes(o), !m.om.isReadOnly(o),
              !m.om.header(o).isLongBytes else { continue }
        // Part 4c, part 1: into the part the copy was made of, as
        // much of it as the object holds now.
        let at = unsafe args[i].offset, has = Int(m.om.count(of: o))
        guard at <= has else { continue }
        unsafe foreignCopyBack(vm, w, m.om, o, at, p, min(unsafe args[i].count, has &- at))
    }
}

/// Calling C, part 4d (revision 1): why a binding marked `<mainThread>`
/// may not be called by this worker now, nil when it may: off the main
/// worker (the helper `ProcessorScheduler onMainDo:` is the way), or on a
/// main worker turned by a thread that is not the process's main thread
/// and does not stand in for it.
@inline(never)
func foreignMainRefusal(_ fs: ForeignState, _ w: WorkerPointer, _ e: ForeignEntry) -> String? {
    if fs.switches.mainThreadNotChecked { return nil }
    guard unsafe w.pointee.isMain else {
        return "\(e.name) is marked <mainThread> and is called on the main worker only: send it inside ProcessorScheduler onMainDo: [...]"
    }
    if fs.switches.mainThreadThreadNotChecked || fs.config?.mainThreadStandsIn == true || ThisThread.isMain { return nil }
    return "\(e.name) is marked <mainThread> and this host turns its main worker on a thread that is not the process's main thread"
}

/// Part 4d (starting position 4): a marked binding in a host that turns no
/// main worker.
func foreignNoMainWorker(_ name: String) -> String {
    "\(name) is marked <mainThread> and this host turns no main worker (kajo run, kajo test)"
}

/// Calling C, part 4d (docs/modules/ffi-main-thread.md, step 1): after a
/// C call on the main worker, past the turn's deadline the next poll checks
/// it (primitive 150's rule), so a loop of calls ends its turn at the first
/// poll after the call that passed the deadline.
@inline(never)
func foreignMainAfterCall(_ w: WorkerPointer) {
    // The switch read through the worker's unretained state (no count on it).
    if let p = unsafe w.pointee.foreign,
       unsafe Unmanaged<ForeignState>.fromOpaque(p)._withUnsafeGuaranteedRef({ $0.switches.noDeadlineAfterCall }) { return }
    if unsafe ticks() >= w.pointee.deadline { unsafe w.pointee.interp.countdown = 1 }
}

/// Part 4c, part 3: the errno of a call of a binding marked `<errno>`,
/// kept in the record of the Process the worker runs (its own call: no poll
/// came between the send and here), and counted.
@inline(never)
func foreignKeepErrno(_ vm: VMPointer, _ w: WorkerPointer, _ err: Int32) {
    let ri = unsafe w.pointee.record
    if ri >= 0 { unsafe records(vm, ri).pointee.foreignErrno = err }
    // Part 4c's follow-up: on the worker's own line.
    unsafe vm.shared(w.pointee.index).pointee.foreignErrnoCalls.wrappingAdd(1, ordering: .relaxed)
}

/// The buffers of a call made, counted (part 4c's follow-up: by the worker
/// `me` on its own line, out of line as the spans' count is, so that a call
/// with no buffer carries none of it), and the checking mode's look at
/// each guarded copy.
@inline(never)
func foreignCountBuffers(_ vm: VMPointer, _ fs: ForeignState, _ e: ForeignEntry, _ me: Int,
                                 _ args: UnsafeMutableBufferPointer<ForeignArgument>, _ argc: Int) {
    let mine = unsafe vm.shared(me)
    for i in 0..<argc where unsafe args[i].direct || args[i].buffer != nil {
        if unsafe args[i].direct {
            unsafe mine.pointee.foreignDirect.wrappingAdd(1, ordering: .relaxed)
        } else {
            unsafe mine.pointee.foreignCopied.wrappingAdd(1, ordering: .relaxed)
        }
        if unsafe args[i].guardBase != nil { unsafe foreignCheckAfter(vm, fs, e, i, args[i]) }
    }
}

/// Part 4c: the spans of a call made, counted (part 4c's follow-up: by the
/// worker `me` on its own line).
@inline(never)
func foreignCountSpans(_ vm: VMPointer, _ me: Int, _ args: UnsafeMutableBufferPointer<ForeignArgument>, _ argc: Int) {
    let mine = unsafe vm.shared(me)
    for i in 0..<argc where unsafe args[i].span { unsafe mine.pointee.foreignSpans.wrappingAdd(1, ordering: .relaxed) }
}

/// Part 4 (part 4b: out of line, for a binding with a declared length
/// only): whether a declared length does not fit (`foreignLengthRefusal`).
@inline(never)
func foreignLengthsRefused(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ args: UnsafeMutableBufferPointer<ForeignArgument>,
                                   _ value: (Int) -> Oop) -> Bool {
    foreignLengthRefusal(m, e, spanObjectRoom: fs.switches.spanLengthOfObject, argument: { unsafe args[$0] }, value: value) != nil
}

/// Part 6 (part 4b: out of line, for a call with an `ExternalBytes`'
/// address only): begin a use of each argument's memory cell.
@inline(never)
private func foreignBeginUses(_ m: Machine, _ fs: ForeignState, _ args: UnsafeMutableBufferPointer<ForeignArgument>, _ argc: Int) -> Bool {
    var cells: [Oop] = []
    for i in 0..<argc { if let c = unsafe args[i].cell { cells.append(c) } }
    return fs.beginUses(m, cells)
}

/// The uses `foreignBeginUses` began, ended.
@inline(never)
private func foreignEndUses(_ fs: ForeignState, _ args: UnsafeMutableBufferPointer<ForeignArgument>, _ argc: Int) {
    var cells: [Oop] = []
    for i in 0..<argc { if let c = unsafe args[i].cell { cells.append(c) } }
    fs.endUses(cells)
}

/// Part 3's held bodies (part 4b: out of line, for a call with a buffer
/// passed where it lies only).
@inline(never)
func foreignHold(_ fs: ForeignState, _ me: Int, _ args: UnsafeMutableBufferPointer<ForeignArgument>, _ argc: Int,
                         _ value: (Int) -> Oop) {
    var held: [UInt64] = []
    // Part 4c, part 1: the object each part is of (`object`), as made.
    for i in 0..<argc where unsafe args[i].direct { held.append(unsafe args[i].object) }
    fs.hold(me, held)
}

/// The answer of a call from its 8-byte result (libffi widens an integral
/// result narrower than a register to 8 bytes; the bits of the declared
/// width are read and extended here). `.none` when the heap is full. The call
/// has been made, so an allocation here that parks never starts the primitive
/// over (`goingOn`, Workers/StartOver.swift).
func foreignAnswer(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ r: UInt64) -> Oop {
    switch e.result {
    case .void: return m.nilObject
    case .int8: return Oop(smallInteger: Int64(Int8(truncatingIfNeeded: r)))
    case .int16: return Oop(smallInteger: Int64(Int16(truncatingIfNeeded: r)))
    case .int32: return Oop(smallInteger: Int64(Int32(truncatingIfNeeded: r)))
    case .uint8: return Oop(smallInteger: Int64(UInt8(truncatingIfNeeded: r)))
    case .uint16: return Oop(smallInteger: Int64(UInt16(truncatingIfNeeded: r)))
    case .uint32: return Oop(smallInteger: Int64(UInt32(truncatingIfNeeded: r)))
    case .cBool: return m.boolean(UInt8(truncatingIfNeeded: r) != 0)
    case .int64:
        let v = Int64(bitPattern: r)
        if Oop.fitsSmallInteger(v) { return Oop(smallInteger: v) }
        return m.goingOn { m.foreignMakeInteger(magnitude: v < 0 ? 0 &- UInt64(bitPattern: v) : UInt64(v), negative: v < 0) }
    case .uint64:
        if r <= UInt64(Oop.smallIntegerMax) { return Oop(smallInteger: Int64(r)) }
        return m.goingOn { m.foreignMakeInteger(magnitude: r, negative: false) }
    case .float32:
        let d = Double(Float(bitPattern: UInt32(truncatingIfNeeded: r)))
        return Oop(smallFloat: d) ?? m.goingOn { m.boxFloat(d) }
    case .double:
        let d = Double(bitPattern: r)
        return Oop(smallFloat: d) ?? m.goingOn { m.boxFloat(d) }
    case .cString:
        guard let p = unsafe UnsafePointer<CChar>(bitPattern: UInt(r)) else { return m.nilObject }
        let bytes = unsafe Array(UnsafeBufferPointer(start: UnsafeRawPointer(p).assumingMemoryBound(to: UInt8.self),
                                                     count: Int(strlenBounded(p))))
        let text = isValidUTF8(bytes) ? bytes : repairedUTF8(bytes)
        return m.goingOn { m.newString(text) }
    case .address:
        if r == 0 { return m.nilObject }
        let a = m.goingOn { m.foreignMakeInteger(magnitude: r, negative: false) }
        if a == .none { return .none }
        let o = m.allocateInstanceNow(e.addressClass, keeping: a)
        if o == .none { return .none }
        // The class had two slots when the binding was resolved. A class
        // change since may have left it fewer: C has been called and no object
        // can hold the address, so nil, as `foreignUnpackAddress` answers.
        guard m.om.count(of: o) >= 2 else { return m.nilObject }
        m.store(o, 0, a, .atPut)
        m.store(o, 1, Oop(smallInteger: fs.stamp), .atPut)
        return o
    // A structure's is `foreignAnswerStructure`'s.
    case .byteArray, .inOutBytes, .structure, .structurePointer: return m.nilObject
    }
}

/// The length of a C string, read byte by byte up to the most bytes a
/// String may hold.
private func strlenBounded(_ p: UnsafePointer<CChar>) -> UInt {
    var n: UInt = 0
    while unsafe p[Int(n)] != 0 && n < UInt(Header.maxByteLength) { n += 1 }
    return n
}

// MARK: - calling C, part 3: bodies C holds

/// Calling C, part 3, position 5, world stopped: why a stop that exchanges
/// or forwards `objects`, or reshapes the instances of `classes`, is
/// refused because C holds one of the bodies directly (nil: it is not).
/// Counted (`foreignHeldRefused`).
func foreignHeldRefusal(_ vm: VMPointer, _ om: ObjectMemory, objects: [Oop], classes: [UInt64] = []) -> String? {
    let fs = unsafe vm.pointee.life.foreign
    if fs.switches.heldNotRefused { return nil }
    // Structures: no class whose instance a call in C will write.
    if !classes.isEmpty, let why = unsafe foreignStructureHeldRefusal(vm, om, classes) {
        unsafe vm.count(.foreignHeldRefused)
        return why
    }
    let held = fs.heldBodies()
    if held.isEmpty { return nil }
    for o in objects where held.contains(o.raw) {
        unsafe vm.count(.foreignHeldRefused)
        return "C holds the body of \(o) in a call (calling C: try again when the call has returned)"
    }
    if !classes.isEmpty {
        for b in held where classes.contains(om.classIndex(of: Oop(raw: b))) {
            unsafe vm.count(.foreignHeldRefused)
            return "C holds the body of an instance (\(Oop(raw: b))) in a call (calling C: try again when the call has returned)"
        }
    }
    return nil
}

/// Primitive 180, `Foreign primHeld: anObject`: whether C holds its body
/// in a call now (the reason a `become:` gives when it is refused).
func foreignHolds(_ vm: VMPointer, _ o: Oop) -> Bool {
    unsafe vm.pointee.life.foreign.heldBodies().contains(o.raw)
}

/// Primitive 179: the name of the C function `p` (a Process) is in a call
/// of now, or nil (not a Process, not running, not in a call). Read under
/// the safepoint mutex, where the call's worker wrote it.
func foreignCallOf(_ m: Machine, _ vm: VMPointer, _ p: Oop) -> String? {
    guard p.isObject, m.classIndex(of: p) == WellKnown.process else { return nil }
    let r = m.om.load(p, ProcessLayout.record)
    guard r.isSmallInteger else { return nil }
    let ri = Int(truncatingIfNeeded: r.smallIntegerValue)
    for (_, call) in unsafe awayCallsNow(vm) where call.record == ri {
        guard let e = unsafe call.entry else { return "?" }
        return unsafe Unmanaged<ForeignEntry>.fromOpaque(e).takeUnretainedValue().name
    }
    return nil
}

extension VM {
    /// Calling C, part 3, tests (the random programs' bindings, which kasm
    /// cannot resolve itself): resolve each class-side binding `selector`
    /// of class `className` in the host's `library`, with `addressClass`
    /// the class of an address result, as primitive 174 does. Answers the
    /// refusals (none: every one resolved). Before any Process runs.
    func resolveForeignForTest(className: String, selectors: [String], library: String, addressClass: String,
                               spanClass: String? = nil) -> [String] {
        guard let ci = image.classIndex(named: className), let aci = image.classIndex(named: addressClass) else {
            return ["no class \(className) or \(addressClass)"]
        }
        let sci = spanClass.flatMap { image.classIndex(named: $0) }
        if spanClass != nil && sci == nil { return ["no class \(spanClass!)"] }
        return unsafe host { w -> [String] in
            let m = unsafe machine(w)
            let fs = unsafe state.pointee.life.foreign
            var out: [String] = []
            for s in selectors {
                guard let sel = try? image.intern(s), let method = image.lookup(image.metaclassIndex(of: ci), sel) else {
                    out.append("no method \(className) class>>\(s)")
                    continue
                }
                let names = m.newString(Array(library.utf8))
                if case .failure(let r) = unsafe foreignResolve(m, state, w, fs, method, names, image.om.classOop(aci),
                                                                 sci.map { image.om.classOop($0) }) {
                    out.append("\(s): \(r.reason)")
                }
            }
            return out
        }
    }
}
