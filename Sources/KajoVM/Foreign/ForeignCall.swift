// Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017): the three
// primitives, the table of resolved functions and the launch's stamp.
//
//   173  a binding's own primitive: calls its C function when the function
//        is resolved and every value fits, else fails and the method's body
//        (`^ thisContext foreignCall: {...}`) runs in Kajo;
//   174  `Foreign primResolve:library:addressClass:` resolves a binding's
//        function: true, or the reason as a String;
//   175  `Foreign primWhy:arguments:` answers what is wrong with a call
//        (nil: nothing), and with a nil method whether this VM may call C.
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
/// its prepared signature and its types.
@safe struct ForeignEntry {
    let method: UInt64
    /// The method's pending root (`registerPending`); -1 under the broken
    /// variant `keyNotRooted`.
    let handle: Int
    let function: UnsafeRawPointer
    let signature: UnsafeMutableRawPointer
    let types: ForeignSignature
    /// The class an `ExternalAddress` result is made of.
    let addressClass: UInt64
    let name: String
}

/// The VM's calling-C state, one per VM (held by `VMLife`): what the host
/// handed over, the launch's stamp and the table of resolved functions.
/// The table belongs to the VM and never to the image; its key is the
/// method, and the method's pending root keeps the method alive while the
/// entry holds it, so an entry number freed and given to another method
/// never finds the old function. A forwarding stop rewrites the root; the
/// entry then no longer matches and the method is resolved again.
@safe final class ForeignState: @unchecked Sendable {
    let config: ForeignConfig?
    let stamp: Int64
    private let table: LockedState<[UInt64: ForeignEntry]>

    init(_ config: ForeignConfig?) {
        self.config = config
        // 61 bits, never 0 (0 is the stamp a freed `ExternalBytes` keeps).
        self.stamp = config?.stamp ?? Int64(PlatformFiles.randomWord() >> 3 | 1)
        unsafe table = LockedState.make([:])
    }

    deinit {
        let release = unsafe config?.engine?.release
        unsafe table.withLock { t in
            for e in t.values { unsafe release?(e.signature) }
            t.removeAll()
        }
        unsafe table.free()
    }

    var switches: ForeignTestSwitches { config?.switches ?? ForeignTestSwitches() }

    /// The entry for `method`, if its root still names it.
    func entry(_ vm: VMPointer, _ method: UInt64) -> ForeignEntry? {
        guard let e = unsafe table.withLock({ $0[method] }) else { return nil }
        if e.handle >= 0 && (unsafe vm.pointee.pendingSlots[e.handle]) != method { return nil }
        return e
    }

    /// Put `e` in the table, letting go of an entry its method's root no
    /// longer names (a forward) and of the one it replaces.
    func insert(_ vm: VMPointer, _ e: ForeignEntry) {
        let release = unsafe config?.engine?.release
        var gone: [ForeignEntry] = []
        unsafe table.withLock { t in
            if let old = t[e.method] { gone.append(old) }
            t[e.method] = e
            for (k, x) in t where x.handle >= 0 && k != e.method && (unsafe vm.pointee.pendingSlots[x.handle]) != k {
                gone.append(x)
                t[k] = nil
            }
        }
        for g in gone {
            if g.handle >= 0 { unsafe unregisterPending(vm, g.handle) }
            unsafe release?(g.signature)
        }
    }

    var entryCount: Int { unsafe table.withLock { $0.count } }

    /// The methods the table holds entries for (the tests' look).
    var methodKeys: [UInt64] { unsafe table.withLock { Array($0.keys) } }
}

/// Primitives 173 to 175 (`Primitives.swift` sends them here; out of line,
/// so the dispatch of the other primitives carries none of this).
enum ForeignPrimitives {
    static let table: [(number: Int, selector: String, argc: Int)] = [
        (173, "a binding (<cfunction:>)", -1), (174, "Foreign class primResolve:library:addressClass:", 3),
        (175, "Foreign class primWhy:arguments:", 2),
    ]
}

@inline(never)
func foreignPrimitive(_ n: Int, _ m: Machine, _ c: PrimitiveCall) -> Oop {
    let w = unsafe workerOf(m.state)
    guard let vm = unsafe w.pointee.vm else {
        // A VM with no worker table (a bare interpreter) calls no C.
        if n == 175, c.argc == 2 { return m.newString(Array("this VM calls no C".utf8)) }
        return .none
    }
    let fs = unsafe vm.pointee.life.foreign
    switch n {
    case 173: return unsafe foreignCall(m, vm, w, fs, c)
    case 174:
        guard c.argc == 3 else { return .none }
        if let why = foreignUnavailable(m, fs) { return m.newString(Array(why.utf8)) }
        switch unsafe foreignResolve(m, vm, fs, c.arg0, c.arg1, m.argument(2, of: c)) {
        case .success: return m.trueObject
        case .failure(let why): return m.newString(Array(why.reason.utf8))
        }
    case 175:
        guard c.argc == 2 else { return .none }
        if let why = foreignUnavailable(m, fs) { return m.newString(Array(why.utf8)) }
        if c.arg0 == m.nilObject { return m.nilObject }
        if let why = unsafe foreignWhy(m, vm, fs, c.arg0, c.arg1) { return m.newString(Array(why.utf8)) }
        return m.nilObject
    default: return .none
    }
}

struct ForeignRefusal: Error { let reason: String }

/// Why this VM may not call C, or nil when it may.
func foreignUnavailable(_ m: Machine, _ fs: ForeignState) -> String? {
    if m.om.isReleaseImage { return "a release image calls no C" }
    guard let config = fs.config, config.engine != nil else { return "this host calls no C (it handed the VM no engine)" }
    return config.refusal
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
        for k in 0...n {
            let s = om.load(tarr, k)
            guard s.isObject, m.classIndex(of: s) == WellKnown.symbol, let tn = m.text(s), let t = ForeignType(name: tn) else {
                return .failure(.init(reason: "\(k < n ? "argument \(k + 1)" : "the result") has no C type (\(m.text(s) ?? "?"))"))
            }
            if k < n && !t.isArgument { return .failure(.init(reason: "argument \(k + 1) cannot be \(t.name)")) }
            if k == n && !t.isResult { return .failure(.init(reason: "the result cannot be \(t.name)")) }
            types.append(t)
        }
        return .success((name, ForeignSignature(arguments: Array(types.dropLast()), result: types[n]), n))
    }
    return .failure(.init(reason: "a binding with no cfunction:types: pragma"))
}

/// The library name for this system from a `library:macOS:linux:`
/// pragma's arguments (or one name): the system's own when given, else
/// `lib<name>.dylib` or `lib<name>.so`; a name with a `/` or a `.` as it is;
/// the empty name is the process itself.
func foreignLibraryName(_ m: Machine, _ names: Oop) -> String? {
    var base: String? = nil, mine: String? = nil
    if let s = m.text(names) {
        base = s
    } else if names.isObject, m.classIndex(of: names) == WellKnown.array {
        let n = Int(m.om.count(of: names))
        if n >= 1 { base = m.text(m.om.load(names, 0)) }
        #if os(macOS)
        let at = 1
        #else
        let at = 2
        #endif
        if n > at { mine = m.text(m.om.load(names, at)) }
    }
    if let mine { return mine }
    guard let base else { return nil }
    if base.isEmpty || base.contains("/") || base.contains(".") { return base }
    #if os(macOS)
    return "lib\(base).dylib"
    #else
    return "lib\(base).so"
    #endif
}

func foreignResolve(_ m: Machine, _ vm: VMPointer, _ fs: ForeignState, _ method: Oop, _ names: Oop,
                    _ addressClass: Oop) -> Result<Void, ForeignRefusal> {
    guard let engine = fs.config?.engine else { return .failure(.init(reason: "this host calls no C")) }
    let b: (name: String, types: ForeignSignature, argc: Int)
    switch foreignBinding(m, method) {
    case .success(let x): b = x
    case .failure(let r): return .failure(r)
    }
    if unsafe fs.entry(vm, method.raw) != nil { return .success(()) }
    let om = m.om
    guard om.isBehavior(addressClass) else { return .failure(.init(reason: "no ExternalAddress class")) }
    let aci = om.load(addressClass, ClassLayout.classIndex)
    guard aci.isSmallInteger, aci.smallIntegerValue > 0, aci.smallIntegerValue < Int64(om.classCount) else {
        return .failure(.init(reason: "no ExternalAddress class"))
    }
    let af = om.classFormat(UInt64(aci.smallIntegerValue))
    guard af.kind == .fixed, af.namedSlots >= 2, !af.isSealed else { return .failure(.init(reason: "ExternalAddress is not a class of two named slots")) }
    guard let lib = foreignLibraryName(m, names) else { return .failure(.init(reason: "no library named for \(b.name)")) }
    // A library the host provides is found by the name the pragma gives
    // first, as written.
    let given = m.text(names) ?? (names.isObject && m.classIndex(of: names) == WellKnown.array && m.om.count(of: names) > 0
                                  ? m.text(m.om.load(names, 0)) : nil)
    let fn: UnsafeRawPointer
    if let given, let table = fs.config?.libraries[given] ?? fs.config?.libraries[lib] {
        let lib = given
        guard let f = table[b.name], let p = unsafe UnsafeRawPointer(bitPattern: f) else {
            return .failure(.init(reason: "no function '\(b.name)' in the library '\(lib)'"))
        }
        unsafe fn = p
    } else {
        switch unsafe NativeLoading.librarySymbol(lib, b.name) {
        case .success(let f): unsafe fn = f
        case .failure(.cannotOpen(let why)): return .failure(.init(reason: "no library '\(lib)': \(why)"))
        case .failure(.noSymbol): return .failure(.init(reason: "no function '\(b.name)' in the library '\(lib)'"))
        }
    }
    guard let sig = unsafe engine.prepare(b.types.arguments.map { $0.kind.rawValue }, b.types.result.kind.rawValue) else {
        return .failure(.init(reason: "the C signature of \(b.name) could not be prepared"))
    }
    var handle = -1
    if !fs.switches.keyNotRooted {
        handle = unsafe registerPending(vm, method)
        if handle < 0 {
            unsafe engine.release(sig)
            return .failure(.init(reason: "the table of resolved functions is full"))
        }
    }
    unsafe fs.insert(vm, ForeignEntry(method: method.raw, handle: handle, function: fn, signature: sig, types: b.types,
                                      addressClass: UInt64(aci.smallIntegerValue), name: b.name))
    return .success(())
}

// MARK: - the values

/// Whether `o`'s class is `ci` or one of its subclasses.
func foreignIsKind(_ m: Machine, _ o: Oop, of ci: UInt64) -> Bool {
    guard o.isObject else { return false }
    var cls = m.om.classOop(m.classIndex(of: o))
    let target = m.om.classOop(ci)
    var depth = 0
    while cls.isObject && depth < 10_000 {
        if cls == target { return true }
        cls = m.om.load(cls, ClassLayout.superclass)
        depth += 1
    }
    return false
}

/// Check one argument against its type and make it ready for C, or say
/// why it does not fit. Reads the heap; allocates nothing in it.
func foreignArgument(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ i: Int, _ v: Oop,
                     copy: Bool) -> Result<ForeignArgument, ForeignRefusal> {
    let t = e.types.arguments[i]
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
        guard v.isObject, om.isBytes(v), m.classIndex(of: v) == WellKnown.string || m.classIndex(of: v) == WellKnown.symbol else {
            return no("not a String")
        }
        guard let b = om.bytesIfShort(of: v) else { return no("a String past \(Header.longBytesFrom) bytes") }
        if b.contains(0) { return no("a String with a NUL inside") }
        return foreignBuffer(b, nul: true, copy: copy)
    case .byteArray:
        guard v.isObject, om.isBytes(v), m.classIndex(of: v) == WellKnown.byteArray || m.classIndex(of: v) == WellKnown.string
                || m.classIndex(of: v) == WellKnown.symbol else { return no("not a ByteArray or a String") }
        guard let b = om.bytesIfShort(of: v) else { return no("a byte object past \(Header.longBytesFrom) bytes") }
        if copy && fs.switches.heapPointerPassed {
            return unsafe .success(ForeignArgument(word: UInt64(UInt(bitPattern: om.bytesBase(v)))))
        }
        return foreignBuffer(b, nul: false, copy: copy)
    case .inOutBytes:
        guard v.isObject, om.isBytes(v), m.classIndex(of: v) == WellKnown.byteArray else { return no("not a ByteArray") }
        if om.isReadOnly(v) { return no("a read-only ByteArray") }
        guard let b = om.bytesIfShort(of: v) else { return no("a ByteArray past \(Header.longBytesFrom) bytes") }
        if copy && fs.switches.heapPointerPassed {
            return unsafe .success(ForeignArgument(word: UInt64(UInt(bitPattern: om.bytesBase(v)))))
        }
        return foreignBuffer(b, nul: false, copy: copy)
    case .address:
        if v == m.nilObject { return .success(ForeignArgument(word: 0)) }
        guard foreignIsKind(m, v, of: e.addressClass), !om.isBytes(v), om.count(of: v) >= 2 else { return no("not an ExternalAddress") }
        let a = om.load(v, 0), s = om.load(v, 1)
        guard s.isSmallInteger, s.smallIntegerValue == fs.stamp else { return no("an address of another launch, or freed") }
        guard let (mag, neg, big) = m.foreignInteger(a), !neg, !big else { return no("an ExternalAddress with no address") }
        return .success(ForeignArgument(word: mag))
    case .void:
        return no("Void is not an argument")
    }
}

/// A copy of `b` in C memory (one byte more for a C string's NUL; never
/// empty, so an empty ByteArray is a valid pointer), or no copy for a check.
private func foreignBuffer(_ b: [UInt8], nul: Bool, copy: Bool) -> Result<ForeignArgument, ForeignRefusal> {
    guard copy else { return .success(ForeignArgument()) }
    let n = b.count + (nul ? 1 : 0)
    let p = UnsafeMutableRawPointer.allocate(byteCount: max(n, 1), alignment: 16)
    b.withUnsafeBytes { src in
        if let base = src.baseAddress { unsafe p.copyMemory(from: base, byteCount: b.count) }
    }
    if nul { unsafe p.storeBytes(of: 0, toByteOffset: b.count, as: UInt8.self) }
    return unsafe .success(ForeignArgument(word: UInt64(UInt(bitPattern: p)), buffer: p, count: b.count))
}

/// What is wrong with calling `method` with `args` (an Array), or nil.
func foreignWhy(_ m: Machine, _ vm: VMPointer, _ fs: ForeignState, _ method: Oop, _ args: Oop) -> String? {
    if case .failure(let r) = foreignBinding(m, method) { return r.reason }
    guard let e = unsafe fs.entry(vm, method.raw) else { return "not resolved" }
    guard args.isObject, m.classIndex(of: args) == WellKnown.array else { return "the arguments are not an Array" }
    let n = Int(m.om.count(of: args))
    guard n == e.types.arguments.count else { return "\(n) arguments where \(e.name) takes \(e.types.arguments.count)" }
    for i in 0..<n {
        if case .failure(let r) = foreignArgument(m, fs, e, i, m.om.load(args, i), copy: false) { return r.reason }
    }
    return nil
}

// MARK: - the call

func foreignCall(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ c: PrimitiveCall) -> Oop {
    guard foreignUnavailable(m, fs) == nil, let engine = fs.config?.engine else { return .none }
    // The method the worker runs the primitive of (`primitiveSend`'s word).
    let method = unsafe w.pointee.primitiveMethod
    guard let e = unsafe fs.entry(vm, method), e.types.arguments.count == c.argc else { return .none }
    let argc = c.argc
    return withUnsafeTemporaryAllocation(of: ForeignArgument.self, capacity: max(argc, 1)) { args in
        var made = 0
        defer { for k in 0..<made { unsafe args[k].buffer?.deallocate() } }
        for i in 0..<argc {
            switch foreignArgument(m, fs, e, i, m.argument(i, of: c), copy: true) {
            case .success(let a):
                unsafe (args.baseAddress! + i).initialize(to: a)
                made += 1
            case .failure:
                unsafe vm.count(.foreignRefused)
                return .none
            }
        }
        return withUnsafeTemporaryAllocation(of: UnsafeMutableRawPointer?.self, capacity: max(argc, 1)) { ptrs in
            for i in 0..<argc { unsafe ptrs[i] = UnsafeMutableRawPointer(args.baseAddress! + i) }
            var result: UInt64 = 0
            // The call: every stop waits for it (D3); young rounds run by
            // proxy over this worker's flushed stack. Nothing here touches
            // the heap and no address into it is in `args`.
            unsafe blockingBegin(vm, w)
            unsafe engine.call(e.signature, e.function, &result, ptrs.baseAddress!)
            unsafe blockingEnd(vm, w)
            unsafe vm.count(.foreignCalls)
            // From here nothing fails the primitive.
            for i in 0..<argc where e.types.arguments[i] == .inOutBytes {
                let o = m.argument(i, of: c)
                guard let p = unsafe args[i].buffer, !m.om.isReadOnly(o) else { continue }
                for k in 0..<(unsafe args[i].count) { unsafe checkedStoreByte(m.state, o, k, p.load(fromByteOffset: k, as: UInt8.self)) }
            }
            var answer = fs.switches.answerFails ? Oop.none : foreignAnswer(m, fs, e, result)
            if answer == .none && !m.failed {
                if fs.switches.answerFailsSoftly { return .none }
                m.fail(.outOfMemory)
                answer = .none
            }
            return answer
        }
    }
}

/// The answer of a call from its 8-byte result (libffi widens an integral
/// result narrower than a register to 8 bytes; the bits of the declared
/// width are read and extended here). `.none` when the heap is full.
func foreignAnswer(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ r: UInt64) -> Oop {
    switch e.types.result {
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
        return m.foreignMakeInteger(magnitude: v < 0 ? 0 &- UInt64(bitPattern: v) : UInt64(v), negative: v < 0)
    case .uint64: return m.foreignMakeInteger(magnitude: r, negative: false)
    case .float32: return m.float(Double(Float(bitPattern: UInt32(truncatingIfNeeded: r))))
    case .double: return m.float(Double(bitPattern: r))
    case .cString:
        guard let p = unsafe UnsafePointer<CChar>(bitPattern: UInt(r)) else { return m.nilObject }
        let bytes = unsafe Array(UnsafeBufferPointer(start: UnsafeRawPointer(p).assumingMemoryBound(to: UInt8.self),
                                                     count: Int(strlenBounded(p))))
        return m.newString(isValidUTF8(bytes) ? bytes : repairedUTF8(bytes))
    case .address:
        if r == 0 { return m.nilObject }
        let a = m.foreignMakeInteger(magnitude: r, negative: false)
        if a == .none { return .none }
        let o = m.allocate(e.addressClass, slots: m.om.classFormat(e.addressClass).namedSlots, keeping: a)
        if o == .none { return .none }
        m.store(o, 0, a, .atPut)
        m.store(o, 1, Oop(smallInteger: fs.stamp), .atPut)
        return o
    case .byteArray, .inOutBytes: return m.nilObject
    }
}

/// The length of a C string, read byte by byte up to the most bytes a
/// String may hold.
private func strlenBounded(_ p: UnsafePointer<CChar>) -> UInt {
    var n: UInt = 0
    while unsafe p[Int(n)] != 0 && n < UInt(Header.maxByteLength) { n += 1 }
    return n
}
