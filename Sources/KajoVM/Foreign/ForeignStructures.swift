import Synchronization

// Calling C, structures (docs/modules/ffi-structures.md): a structure is an
// ordinary object whose variables are packed into C memory before a call and
// unpacked after it.
//
// A structure's class keeps its layout in a class-side variable
// (`ForeignStructureClass`): an Array of the fields' kinds as bytes and,
// after them, the class of each nested structure, or a String that says why
// the class is no structure. Smalltalk can write that variable, so nothing
// in it is trusted: when a binding is resolved it is read, checked against
// the class's shape and copied (`foreignStructureLayouts`), and the copy is
// the entry's own (`ForeignStructurePlan`). Whatever is written there, the
// VM reads and writes only the variables of an object whose class and
// number of variables it has just compared, and only the bytes of the
// call's own memory (or, for a result by pointer, those C pointed at).
//
// A binding with no structure runs none of this and has no test for it.

/// Where a structure's class keeps its layout: the first class-side
/// variable, which `CStruct` declares.
enum ForeignStructureClass {
    static let layout = ClassLayout.size
}

// MARK: - what an entry knows

/// One field of a structure: a number (`type`), or a nested structure
/// (`inner` is its place in the plan, -1 otherwise). A field's place among
/// its structure's fields is its variable's index.
struct ForeignStructureField {
    var type: ForeignType
    var inner: Int32
    var offset: Int32
}

/// One structure, as declared in one place of one binding.
struct ForeignStructure {
    var classIndex: UInt64
    /// Its fields: from `first`, `count` of them, as many as its instances
    /// have variables.
    var first: Int32
    var count: Int32
    var size: Int32
    /// How many objects are made ahead for writing its fields back.
    var ahead: Int32
}

/// A class whose layout the plan was made from, and that layout: compared at
/// every call.
struct ForeignStructureGuard {
    var cls: UInt64
    var layout: UInt64
    var slots: Int32
    /// The class's index, its own for as long as the root keeps the class.
    var classIndex: UInt32
    var clsRoot: Int32 = -1
    var layoutRoot: Int32 = -1
}

/// An object made before C is called: an instance of `classIndex` with
/// `slots` variables, or 8 bytes (`slots` -1).
struct ForeignAhead {
    var classIndex: UInt64
    var slots: Int32
}

/// What a call reads of its binding's structures: plain memory of the
/// entry's, freed with it.
@safe struct ForeignStructurePlan {
    let structures: UnsafeMutableBufferPointer<ForeignStructure>
    let fields: UnsafeMutableBufferPointer<ForeignStructureField>
    let guards: UnsafeMutableBufferPointer<ForeignStructureGuard>
    let ahead: UnsafeMutableBufferPointer<ForeignAhead>
    /// Each argument's structure, then the result's; -1 for none.
    let places: UnsafeMutableBufferPointer<Int32>
    /// How many address fields the arguments have: each may name memory of
    /// an `ExternalBytes`, whose cell is held for the call.
    let addresses: Int
    /// The room the result needs.
    let resultBytes: Int
    /// Whether the call writes into an instance: an argument by pointer, or
    /// a structure as the result.
    let writes: Bool

    func free() {
        unsafe structures.deallocate()
        unsafe fields.deallocate()
        unsafe guards.deallocate()
        unsafe ahead.deallocate()
        unsafe places.deallocate()
    }

    func giveBackRoots(_ vm: VMPointer, _ fs: ForeignState) {
        for unsafe g in unsafe guards {
            unsafe fs.giveBackRoot(vm, Int(g.clsRoot))
            unsafe fs.giveBackRoot(vm, Int(g.layoutRoot))
        }
    }
}

/// Whether every structure's class still has the layout the entry was made
/// from: the class's variable names the very Array it was read from, which
/// a root has kept since before the binding's library was opened (so no other
/// Array has its oop: FFI-43), and the class's instances
/// have as many variables, by the class's own variable and by the VM's format
/// of it, which is sealed when the class was removed. The kernel puts a new
/// Array there whenever a structure or one nested in it changes, so a changed
/// class never meets an old layout, on any worker, whatever its line holds;
/// that a class removed by the primitive alone does not is the format's.
///
/// `roots`: the roots are compared too, for the table's look-ups (under its
/// lock: an entry's roots are given back only once it is out of the table):
/// a stop that forwards the class or the Array rewrites them. A call from a
/// worker's line needs no look at them: a forward moves the generation, so
/// the line is stale and the table is asked.
@inline(never)
func foreignStructuresCurrent(_ vm: VMPointer, _ fs: ForeignState, _ e: ForeignEntry, roots: Bool = false) -> Bool {
    if fs.switches.structureNeverStale { return true }
    guard let plan = unsafe e.structures else { return true }
    if e.retired.load(ordering: .sequentiallyConsistent) { return false }
    let om = unsafe vm.pointee.om
    for unsafe g in unsafe plan.pointee.guards {
        if roots, unsafe vm.pointee.pendingSlots[Int(g.clsRoot)] != g.cls || vm.pointee.pendingSlots[Int(g.layoutRoot)] != g.layout { return false }
        let c = Oop(raw: g.cls)
        guard om.count(of: c) > UInt64(ForeignStructureClass.layout), om.load(c, ForeignStructureClass.layout).raw == g.layout else { return false }
        let size = om.load(c, ClassLayout.instSize)
        guard size.isSmallInteger, size.smallIntegerValue == Int64(g.slots) else { return false }
        let format = om.classFormat(UInt64(g.classIndex))
        guard !format.isSealed, format.namedSlots == Int(g.slots) else { return false }
    }
    return true
}

// MARK: - resolving

/// The structures of a binding as read when it is resolved.
struct ForeignStructureLayouts {
    var structures: [ForeignStructure] = []
    var fields: [ForeignStructureField] = []
    var guards: [ForeignStructureGuard] = []
    var ahead: [ForeignAhead] = []
    /// By place: the structure's number, and its kinds as the engine's bytes.
    var places: [Int32] = []
    var kinds: [Int: [UInt8]] = [:]
    var addresses = 0
    var resultBytes = 8
    var writes = false

    /// Root every class and layout read; false when the pending table is
    /// full (`giveBackRoots` then gives back those taken). Until then only
    /// the heap names them: no safepoint may lie between the reading and
    /// this (`foreignResolve` says what of that is checked).
    mutating func takeRoots(_ vm: VMPointer, _ fs: ForeignState) -> Bool {
        for i in guards.indices {
            guards[i].clsRoot = Int32(truncatingIfNeeded: unsafe fs.takeRoot(vm, Oop(raw: guards[i].cls)))
            guards[i].layoutRoot = Int32(truncatingIfNeeded: unsafe fs.takeRoot(vm, Oop(raw: guards[i].layout)))
            if guards[i].clsRoot < 0 || guards[i].layoutRoot < 0 { return false }
        }
        return true
    }

    /// The binding is refused: the roots taken, given back.
    func giveBackRoots(_ vm: VMPointer, _ fs: ForeignState) {
        for g in guards {
            unsafe fs.giveBackRoot(vm, Int(g.clsRoot))
            unsafe fs.giveBackRoot(vm, Int(g.layoutRoot))
        }
    }

    /// The entry's own copy, with the roots taken.
    func plan() -> UnsafeMutablePointer<ForeignStructurePlan> {
        func copy<T>(_ a: [T]) -> UnsafeMutableBufferPointer<T> {
            let p = UnsafeMutableBufferPointer<T>.allocate(capacity: a.count)
            unsafe _ = p.initialize(from: a)
            return unsafe p
        }
        let p = unsafe ForeignStructurePlan(structures: copy(structures), fields: copy(fields), guards: copy(guards), ahead: copy(ahead),
                                            places: copy(places), addresses: addresses, resultBytes: resultBytes, writes: writes)
        let out = UnsafeMutablePointer<ForeignStructurePlan>.allocate(capacity: 1)
        unsafe out.initialize(to: p)
        return unsafe out
    }
}

/// The engine's bytes of a signature and its structures' sizes.
func foreignKinds(_ types: ForeignSignature, _ layouts: ForeignStructureLayouts?) -> (arguments: [UInt8], result: [UInt8], sizes: [Int64]) {
    func bytes(_ i: Int, _ t: ForeignType) -> [UInt8] { t == .structure ? layouts?.kinds[i] ?? [] : [t.kind.rawValue] }
    let all = types.arguments + [types.result]
    var sizes: [Int64] = []
    for (i, t) in all.enumerated() where t == .structure {
        if let l = layouts { sizes.append(Int64(l.structures[Int(l.places[i])].size)) }
    }
    return (types.arguments.enumerated().flatMap { bytes($0.offset, $0.element) }, bytes(types.arguments.count, types.result), sizes)
}

/// The type of a field from its kind in a class's layout.
private func foreignFieldType(_ kind: UInt8) -> ForeignType? {
    switch kind {
    case ForeignKind.sint8.rawValue: .int8
    case ForeignKind.uint8.rawValue: .uint8
    case ForeignKind.sint16.rawValue: .int16
    case ForeignKind.uint16.rawValue: .uint16
    case ForeignKind.sint32.rawValue: .int32
    case ForeignKind.uint32.rawValue: .uint32
    case ForeignKind.sint64.rawValue: .int64
    case ForeignKind.uint64.rawValue: .uint64
    case ForeignKind.float.rawValue: .float32
    case ForeignKind.double.rawValue: .double
    case ForeignKind.pointer.rawValue: .address
    case ForeignStructureKind.bool: .cBool
    case ForeignStructureKind.open: .structure
    default: nil
    }
}

/// Every structure `types` names, read from the classes `classes` holds (an
/// Array with one element a place, nil where the kernel knows no structure
/// of that name). Allocates nothing in the heap.
func foreignStructureLayouts(_ m: Machine, _ types: ForeignSignature, _ classes: Oop?) -> Result<ForeignStructureLayouts, ForeignRefusal> {
    let om = m.om, n = types.arguments.count
    var out = ForeignStructureLayouts()
    out.places = Array(repeating: -1, count: n + 1)
    let given = classes.map { $0.isObject && m.classIndex(of: $0) == WellKnown.array && om.count(of: $0) == UInt64(n + 1) } ?? false
    for (i, name) in types.structures.sorted(by: { $0.key < $1.key }) {
        let place = i < n ? "argument \(i + 1)" : "the result", t = i < n ? types.arguments[i] : types.result
        guard given, let c = classes.map({ om.load($0, i) }), c != m.nilObject else {
            return .failure(.init(reason: "\(place) has no C type (\(name))"))
        }
        let read: (at: Int, bytes: [UInt8])
        switch foreignReadStructure(m, c, into: &out, depth: 1) {
        case .success(let r): read = r
        case .failure(let r): return .failure(.init(reason: "\(place): \(r.reason)"))
        }
        guard m.text(om.load(c, ClassLayout.name)) == name else { return .failure(.init(reason: "\(place): the class given is not \(name)")) }
        let size = Int(out.structures[read.at].size)
        out.places[i] = Int32(read.at)
        if t == .structure {
            if size > ForeignStructureKind.maxByValue {
                return .failure(.init(reason: "\(place): \(name) is \(size) bytes, and at most \(ForeignStructureKind.maxByValue) are passed by value"))
            }
            out.kinds[i] = read.bytes.map { $0 == ForeignStructureKind.bool ? ForeignKind.uint8.rawValue : $0 }
        }
        if i < n { out.addresses += out.count(read.at) { $0.type == .address } }
        if i == n || t == .structurePointer {
            out.writes = true
            out.makeAhead(read.at, whole: i == n)
        }
        if i == n && t == .structure { out.resultBytes = max(16, (size + 7) & ~7) }
    }
    if out.ahead.count + out.addresses > Header.maxSlots {
        return .failure(.init(reason: "structures of more fields than a call can write back"))
    }
    return .success(out)
}

private extension ForeignStructureLayouts {
    /// The fields of structure `s` and of those nested in it that `which`
    /// chooses.
    func count(_ s: Int, _ which: (ForeignStructureField) -> Bool) -> Int {
        let st = structures[s]
        return fields[Int(st.first)..<Int(st.first + st.count)].reduce(0) { $0 + (which($1) ? 1 : 0) + ($1.inner >= 0 ? count(Int($1.inner), which) : 0) }
    }

    /// The objects writing `s` back may need, in the order `foreignUnpack`
    /// meets them: `whole`, the instances too (a result).
    mutating func makeAhead(_ s: Int, whole: Bool) {
        let st = structures[s]
        if whole { ahead.append(ForeignAhead(classIndex: st.classIndex, slots: st.count)) }
        for k in Int(st.first)..<Int(st.first + st.count) {
            if fields[k].inner >= 0 {
                makeAhead(Int(fields[k].inner), whole: whole)
            } else {
                ahead += foreignFieldAhead(fields[k].type)
            }
        }
    }
}

/// What a field of `type` may need when it is written back: an integer past
/// the SmallIntegers is a LargeInteger of 8 bytes, of either sign for an
/// Int64; a float past the SmallFloats is a boxed Float; an address is an
/// ExternalAddress (`classIndex` 0: the entry's) and its number.
private func foreignFieldAhead(_ type: ForeignType) -> [ForeignAhead] {
    let positive = ForeignAhead(classIndex: WellKnown.largePositiveInteger, slots: -1)
    return switch type {
    case .int64: [positive, ForeignAhead(classIndex: WellKnown.largeNegativeInteger, slots: -1)]
    case .uint64: [positive]
    case .float32, .double: [ForeignAhead(classIndex: WellKnown.float, slots: -1)]
    case .address: [ForeignAhead(classIndex: 0, slots: 0), positive]
    default: []
    }
}

/// How many of them: `foreignUnpack` counts as `makeAhead` does.
@inline(__always)
private func foreignFieldAheadCount(_ type: ForeignType) -> Int {
    switch type {
    case .int64, .address: 2
    case .uint64, .float32, .double: 1
    default: 0
    }
}

/// Read the layout of the class `c`, and of those nested in it, into `out`.
/// Everything read is checked: `c` is a class of plain instances that are
/// not sealed, its variable holds an Array whose first element is a short
/// ByteArray, the bytes are one well-formed structure with as many fields as
/// the instances have variables, and a nested structure's class says the
/// same bytes of itself. The answer's bytes are the class's.
private func foreignReadStructure(_ m: Machine, _ c: Oop, into out: inout ForeignStructureLayouts, depth: Int)
    -> Result<(at: Int, bytes: [UInt8]), ForeignRefusal> {
    let om = m.om
    func no(_ why: String) -> Result<(at: Int, bytes: [UInt8]), ForeignRefusal> { .failure(.init(reason: why)) }
    guard depth <= ForeignStructureKind.maxDepth else { return no("structures more than \(ForeignStructureKind.maxDepth) deep") }
    guard om.isBehavior(c), !om.isBytes(c), om.count(of: c) > UInt64(ForeignStructureClass.layout), m.classIndex(of: c) != WellKnown.metaclass else {
        return no("not a structure's class")
    }
    let name = m.text(om.load(c, ClassLayout.name)) ?? "?"
    let x = om.load(c, ClassLayout.classIndex)
    guard x.isSmallInteger, x.smallIntegerValue > 0, x.smallIntegerValue < Int64(om.classCount),
          om.classOop(UInt64(x.smallIntegerValue)) == c else { return no("\(name) is not in the image") }
    let index = UInt64(x.smallIntegerValue)
    let layout = om.load(c, ForeignStructureClass.layout)
    if let why = m.text(layout) { return no(why) }
    if layout == m.nilObject { return no("\(name) has no layout (a class below CStruct gets one when it is defined)") }
    let bad = no("the layout of \(name) is not one")
    guard layout.isObject, m.classIndex(of: layout) == WellKnown.array, !om.header(layout).isLarge, om.count(of: layout) >= 1 else { return bad }
    let bytes = om.load(layout, 0)
    guard bytes.isObject, m.classIndex(of: bytes) == WellKnown.byteArray, om.isBytes(bytes),
          om.count(of: bytes) <= UInt64(ForeignStructureKind.maxBytes) else { return bad }
    let b = (0..<Int(om.count(of: bytes))).map { om.loadByte(bytes, $0) }
    guard let shape = ForeignShape(b) else { return bad }
    let format = om.classFormat(index)
    guard format.kind == .fixed, !format.isSealed, !format.isSpecial else { return no("\(name)'s instances are not plain objects") }
    guard shape.fields.count == format.namedSlots else {
        return no("the layout of \(name) names \(shape.fields.count) fields and its instances have \(format.namedSlots) variables")
    }
    let nested = shape.fields.filter { $0.kind == ForeignStructureKind.open }.count
    guard om.count(of: layout) == UInt64(1 + nested) else { return bad }
    // The structure's place first, then its fields' side by side, then the
    // nested ones'.
    let at = out.structures.count, first = out.fields.count
    out.structures.append(ForeignStructure(classIndex: index, first: Int32(first), count: Int32(shape.fields.count), size: Int32(shape.size), ahead: 0))
    for f in shape.fields {
        guard f.count == 1, b[f.bytes.lowerBound] != ForeignStructureKind.array, let t = foreignFieldType(f.kind) else {
            return no("\(name) has an array as a field, which no class declares yet")
        }
        out.fields.append(ForeignStructureField(type: t, inner: -1, offset: Int32(f.offset)))
    }
    if !out.guards.contains(where: { $0.cls == c.raw }) {
        out.guards.append(ForeignStructureGuard(cls: c.raw, layout: layout.raw, slots: Int32(format.namedSlots), classIndex: UInt32(index)))
    }
    var k = 0
    for (i, f) in shape.fields.enumerated() where f.kind == ForeignStructureKind.open {
        k += 1
        switch foreignReadStructure(m, om.load(layout, k), into: &out, depth: depth + 1) {
        case .success(let inner):
            guard inner.bytes == Array(b[f.bytes]) else {
                return no("the layout of \(name) does not fit its field \(i + 1)'s structure")
            }
            out.fields[first + i].inner = Int32(inner.at)
        case .failure(let r): return .failure(r)
        }
    }
    out.structures[at].ahead = Int32(out.count(at) { foreignFieldAheadCount($0.type) >= 1 } + out.count(at) { foreignFieldAheadCount($0.type) == 2 })
    return .success((at, b))
}

/// A stop that reshapes the instances of `classes` is refused while a call
/// in C will write into one: an argument by pointer, or the instance made
/// for its result (docs/modules/ffi-structures.md). Read from the calls
/// themselves, so a call takes no lock and keeps no list for it. World
/// stopped: a worker in C stays there or stands at its door.
func foreignStructureHeldRefusal(_ vm: VMPointer, _ om: ObjectMemory, _ classes: [UInt64]) -> String? {
    for (_, call) in unsafe awayCallsNow(vm) {
        guard let p = unsafe call.entry else { continue }
        let e = unsafe Unmanaged<ForeignEntry>.fromOpaque(p).takeUnretainedValue()
        guard let plan = unsafe e.structures, unsafe plan.pointee.writes else { continue }
        if unsafe plan.pointee.structures.contains(where: { classes.contains($0.classIndex) }) {
            return "C holds an instance in a call of \(e.name) (calling C: try again when the call has returned)"
        }
    }
    return nil
}

// MARK: - before the call

/// Why a structure was not packed: the reason, the structure in the plan and
/// its field (from 0; -1, the object itself). Plain values: the words are
/// made only when somebody asks (`foreignFaultText`).
struct ForeignPackFault {
    enum Reason: UInt8 {
        case none, isNil, otherClass, subclass, shape, readOnly
        case notInteger, outOfRange, negative, notExact, notFloat, tooLargeForFloat32, notBoolean
        case notAddress, otherLaunch, noAddress, memory
    }
    var reason = Reason.none
    var structure = 0
    var field = -1
}

private func foreignFaultText(_ m: Machine, _ plan: UnsafeMutablePointer<ForeignStructurePlan>, _ f: ForeignPackFault) -> String {
    func name(_ s: Int) -> String {
        m.text(m.om.load(m.om.classOop(unsafe plan.pointee.structures[s].classIndex), ClassLayout.name)) ?? "?"
    }
    let holder = name(f.structure)
    let field = f.field < 0 ? nil : unsafe plan.pointee.fields[Int(plan.pointee.structures[f.structure].first) + f.field]
    // The class the object at fault was to have.
    let declared = field.map { $0.inner >= 0 ? name(Int($0.inner)) : $0.type.name } ?? holder
    let why = switch f.reason {
    case .none: ""
    case .isNil: "nil, where a \(declared) is declared"
    case .otherClass: "not a \(declared)"
    case .subclass: "an instance of a subclass of \(declared) (only \(declared)'s own are taken)"
    case .shape: "a \(declared) of another shape"
    case .readOnly: "a read-only \(declared)"
    case .notInteger: "not an Integer"
    case .outOfRange: "out of range"
    case .negative: "negative"
    case .notExact: "an Integer that does not convert exactly"
    case .notFloat: "not a Float"
    case .tooLargeForFloat32: "out of range for Float32"
    case .notBoolean: "not true or false"
    case .notAddress: "not an ExternalAddress"
    case .otherLaunch: "an address of another launch, or freed"
    case .noAddress: "an ExternalAddress with no address"
    case .memory: "an address of freed memory, or outside its ExternalBytes"
    }
    return field == nil ? why : "field \(f.field + 1) of \(holder) (\(declared)): \(why)"
}

/// A structure's object as this plan reads and writes it: of the class
/// itself, with as many variables. After this no index of the plan's leaves
/// the object.
@inline(__always)
private func foreignFits(_ om: ObjectMemory, _ o: Oop, _ st: ForeignStructure) -> Bool {
    guard o.isObject else { return false }
    let h = om.header(o)
    return h.classIndex == st.classIndex && !om.isBytes(o) && om.count(of: o) == UInt64(st.count)
}

/// A number's C bits from its value in Kajo, by `foreignArgument`'s rules
/// (a test compares the two over every type's edges). Reads the heap, makes
/// nothing.
@inline(__always)
private func foreignNumber(_ m: Machine, _ t: ForeignType, _ v: Oop, _ why: inout ForeignPackFault.Reason) -> UInt64 {
    switch t {
    case .float32, .double:
        var d: Double
        if let f = m.double(v) {
            d = f
        } else if let (mag, neg, big) = m.foreignInteger(v) {
            guard !big, let x = Double(exactly: mag) else { why = .notExact; return 0 }
            d = neg ? -x : x
            if t == .float32 {
                guard let f = Float(exactly: d) else { why = .notExact; return 0 }
                d = Double(f)
            }
        } else {
            why = .notFloat
            return 0
        }
        if t == .double { return d.bitPattern }
        let f = Float(d)
        if d.isFinite && !f.isFinite { why = .tooLargeForFloat32; return 0 }
        return UInt64(f.bitPattern)
    case .cBool:
        if v == m.trueObject { return 1 }
        if v != m.falseObject { why = .notBoolean }
        return 0
    default:
        guard let (mag, neg, big) = m.foreignInteger(v) else { why = .notInteger; return 0 }
        if t == .uint64 {
            if neg && (big || mag != 0) { why = .negative; return 0 }
            if big { why = .outOfRange; return 0 }
            return mag
        }
        let bits: UInt64 = switch t {
        case .int8, .uint8: 8
        case .int16, .uint16: 16
        case .int32, .uint32: 32
        default: 64
        }
        // The largest magnitude of each sign.
        let signed = t == .int8 || t == .int16 || t == .int32 || t == .int64
        let most = signed ? (neg ? UInt64(1) &<< (bits &- 1) : (UInt64(1) &<< (bits &- 1)) &- 1) : (neg ? 0 : UInt64.max &>> (64 &- bits))
        if big || mag > most { why = .outOfRange; return 0 }
        return neg ? 0 &- mag : mag
    }
}

/// Pack the object `o` as structure `s` into `into` (its bytes, zeroed), or
/// only check it (nil). `back`: C's changes will be written into it, so it
/// must take them. The cell of each `ExternalBytes` an address field names
/// is stored in `hold` after the objects made ahead. Makes nothing in the
/// heap; false and `fault` when a value does not fit, C then not called.
private func foreignPack(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ plan: UnsafeMutablePointer<ForeignStructurePlan>, _ s: Int,
                         _ o: Oop, into: UnsafeMutableRawPointer?, back: Bool, hold: Oop, _ cells: inout ForeignFieldCells,
                         _ fault: inout ForeignPackFault) -> Bool {
    let om = m.om, st = unsafe plan.pointee.structures[s]
    func no(_ r: ForeignPackFault.Reason, _ field: Int = -1) -> Bool {
        fault = ForeignPackFault(reason: r, structure: s, field: field)
        return false
    }
    if !foreignFits(om, o, st) {
        if o == m.nilObject { return no(.isNil) }
        if o.isObject && m.classIndex(of: o) == st.classIndex { return no(.shape) }
        return no(foreignIsKind(m, o, of: st.classIndex) ? .subclass : .otherClass)
    }
    if back && om.isReadOnly(o) { return no(.readOnly) }
    let first = Int(st.first)
    for i in 0..<Int(st.count) {
        let f = unsafe plan.pointee.fields[first &+ i], v = om.load(o, i)
        let at = unsafe into.map { unsafe $0 + Int(f.offset) }
        var word: UInt64 = 0
        switch f.type {
        case .structure:
            guard unsafe foreignPack(m, fs, e, plan, Int(f.inner), v, into: at, back: back, hold: hold, &cells, &fault) else {
                // What is wrong with the nested object itself is said of
                // the field that names it.
                return fault.field < 0 ? no(fault.reason, i) : false
            }
            continue
        case .address:
            if v != m.nilObject {
                guard foreignIsKind(m, v, of: e.addressClass), !om.isBytes(v), om.count(of: v) >= 2 else { return no(.notAddress, i) }
                let stamp = om.load(v, 1)
                guard stamp.isSmallInteger, stamp.smallIntegerValue == fs.stamp else { return no(.otherLaunch, i) }
                guard let (mag, neg, big) = m.foreignInteger(om.load(v, 0)), !neg, !big else { return no(.noAddress, i) }
                word = mag
                guard case .success(let memory) = foreignMemory(m, fs, e, v, mag) else { return no(.memory, i) }
                if let memory, hold != .none {
                    unsafe m.store(hold, plan.pointee.ahead.count &+ cells.count, memory.cell, .atPut)
                    unsafe cells.at.storeBytes(of: memory.cell.raw, toByteOffset: cells.count &* 8, as: UInt64.self)
                    cells.count &+= 1
                }
            }
        default:
            var why = ForeignPackFault.Reason.none
            word = foreignNumber(m, f.type, v, &why)
            if why != .none { return no(why, i) }
        }
        guard let p = unsafe at else { continue }
        switch f.type {
        case .int8, .uint8, .cBool: unsafe p.storeBytes(of: UInt8(truncatingIfNeeded: word), as: UInt8.self)
        case .int16, .uint16: unsafe p.storeBytes(of: UInt16(truncatingIfNeeded: word), as: UInt16.self)
        case .int32, .uint32, .float32: unsafe p.storeBytes(of: UInt32(truncatingIfNeeded: word), as: UInt32.self)
        default: unsafe p.storeBytes(of: word, as: UInt64.self)
        }
    }
    return true
}

/// The cells of the `ExternalBytes` a call's address fields name, in the
/// call's own memory (room for the plan's `addresses`), which no Process can
/// write. The Array made ahead names them too, to hold them.
@safe struct ForeignFieldCells {
    var at: UnsafeMutableRawPointer
    var count = 0
}

/// A structure argument: checked, and with an arena packed into the call's
/// memory (under the checking mode, by pointer, between guards).
@inline(never)
func foreignStructureArgument(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ i: Int, _ v: Oop, arena: ForeignArenaPointer?,
                              hold: Oop, cells: inout ForeignFieldCells) -> Result<ForeignArgument, ForeignRefusal> {
    guard let plan = unsafe e.structures else { return .failure(.init(reason: "no structure")) }
    let s = Int(unsafe plan.pointee.places[i]), pointer = unsafe e.kinds[i] == .structurePointer
    if pointer && v == m.nilObject { return .success(ForeignArgument(word: 0)) }
    var fault = ForeignPackFault()
    guard let a = unsafe arena else {
        if unsafe foreignPack(m, fs, e, plan, s, v, into: nil, back: pointer, hold: hold, &cells, &fault) { return .success(ForeignArgument()) }
        return .failure(.init(reason: "argument \(i + 1) of \(e.name) (\(e.types.name(at: i))): \(unsafe foreignFaultText(m, plan, fault))"))
    }
    let size = Int(unsafe plan.pointee.structures[s].size)
    var arg: ForeignArgument
    if pointer && fs.checking {
        arg = foreignGuarded(size)
    } else {
        let room = (size &+ 7) & ~7
        let (p, owned) = unsafe a.pointee.take(room)
        unsafe Bytes.set(p, 0, room)
        arg = unsafe ForeignArgument(word: UInt64(UInt(bitPattern: p)), buffer: p, count: size, owned: owned)
    }
    guard unsafe foreignPack(m, fs, e, plan, s, v, into: arg.buffer, back: pointer, hold: hold, &cells, &fault) else {
        arg.release()
        // A call's refusal has no words: primitive 175 makes them when asked.
        return .failure(ForeignRefusal(reason: ""))
    }
    return .success(arg)
}

/// What a call answers and writes back, made before C is called: an Array
/// with the objects `ahead` names, in its order, and room after them for the
/// cells its address fields name. Held by `root` (`foreignHoldRoot`) from
/// the moment it is made: an allocation's own `keeping` holds its object in
/// a stop this worker makes and not in one it parks for while it allocates.
/// `.none`, C not to be called: the heap is full (`Machine.failed`: the
/// Process ends), no root is left, or the primitive starts over.
///
/// It starts over at most once for all of them (Workers/StartOver.swift): an
/// allocation here that parked goes on, and when the last is made and one had
/// parked, the Array with all of them is offered. The next round takes it and
/// makes only what no longer fits. Starting over for each would make the
/// earlier ones again each time, and never end in a heap with no room for that.
///
/// What a park can change is looked at again: the numbers and the Array have a
/// size nothing changes; a planned instance is made only after the layouts
/// were compared since the last park, with no wait between (and one that parks
/// in its own wait is not placed when its class changed there, `.readsAgain`);
/// an address's slot count is read as it is made (`allocateInstanceNow`).
/// No walk answers the Array while the call has it (`pendingBuildingObjects`).
@inline(never)
private func foreignMakeAhead(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ e: ForeignEntry,
                              _ plan: UnsafeMutablePointer<ForeignStructurePlan>, _ root: inout Int) -> Oop {
    let n = unsafe plan.pointee.ahead.count, room = unsafe n &+ plan.pointee.addresses
    let parks = unsafe w.pointee.startOver.parks, way = unsafe w.pointee.startOver.way
    // Not after C (a broken variant makes them there).
    let sw = m.startOverSwitches, once = way == .startsOver && !sw.eachStartsOver && !sw.placesAfterPark
    if once { unsafe w.pointee.startOver.way = .goesOn }
    var looked = parks
    defer { unsafe w.pointee.startOver.way = way }
    var hold = once ? m.takeOffer(WellKnown.array, count: room, bytes: false) : .none
    let taken = hold != .none
    if !taken { hold = m.allocate(WellKnown.array, slots: room) }
    if hold == .none { return .none }
    let late = fs.switches.structureHeldLate
    if !late {
        root = unsafe foreignHoldRoot(vm, w, hold, seen: sw.walkSeesAhead)
        if root < 0 { return .none }
    }
    unsafe fs.awayRules.seam.at(.structureMaking, w.pointee.index)
    for i in 0..<n {
        let a = unsafe plan.pointee.ahead[i]
        if taken && (sw.aheadNotChecked || foreignFitsAhead(m, e, a, m.om.load(hold, i))) { continue }
        let o: Oop
        if a.slots < 0 {
            o = foreignAllocateEight(m, a.classIndex, keeping: hold)
        } else if a.classIndex == 0 && once {
            o = m.allocateInstanceNow(e.addressClass, keeping: hold)
        } else if a.classIndex == 0 {
            o = m.allocate(e.addressClass, slots: m.om.classFormat(e.addressClass).namedSlots, keeping: hold)
        } else if once {
            if unsafe w.pointee.startOver.parks != looked, !sw.plannedNotLooked {
                if unsafe !foreignStructuresCurrent(vm, fs, e) { return m.startOver() }
                looked = unsafe w.pointee.startOver.parks
                m.sizesReadFromHere()
            }
            o = m.allocateCounted(a.classIndex, slots: Int(a.slots), keeping: hold)
        } else {
            o = m.allocate(a.classIndex, slots: Int(a.slots), keeping: hold)
        }
        if o == .none { return .none }
        if !late {
            hold = unsafe foreignHoldNow(m, vm, root, room)
            // Not reached while no walk answers the Array.
            if hold == .none { return once ? m.startOver() : .none }
        }
        m.store(hold, i, o, .atPut)
    }
    if late {
        root = unsafe foreignHoldRoot(vm, w, hold, seen: sw.walkSeesAhead)
        if root < 0 { return .none }
    }
    if once, unsafe w.pointee.startOver.parks != parks || (sw.everySlowWay && w.pointee.startOver.rounds == 0) { return m.startOver(offering: hold) }
    return hold
}

/// `o`, which an earlier round made ahead for `a`, is still what `a` asks for.
private func foreignFitsAhead(_ m: Machine, _ e: ForeignEntry, _ a: ForeignAhead, _ o: Oop) -> Bool {
    guard o.isObject else { return false }
    let cls = a.classIndex == 0 ? e.addressClass : a.classIndex
    guard m.om.classIndex(of: o) == cls, m.om.isBytes(o) == (a.slots < 0) else { return false }
    let count = a.slots < 0 ? 8 : a.classIndex == 0 ? m.om.classFormat(cls).namedSlots : Int(a.slots)
    return Int(m.om.count(of: o)) == count
}

/// The Array of what was made ahead as its root names it now: an Array
/// still, with at least `room` slots; else `.none`. No walk answers it, so no
/// Process can have exchanged it: checked, not leaned on.
private func foreignHoldNow(_ m: Machine, _ vm: VMPointer, _ root: Int, _ room: Int) -> Oop {
    let hold = Oop(raw: unsafe foreignRootNow(vm, root))
    guard hold.isObject, m.classIndex(of: hold) == WellKnown.array, m.om.count(of: hold) >= UInt64(room) else { return .none }
    return hold
}

/// `Machine.allocateBytes` of 8 bytes, `keep` a root of a collection it makes.
@inline(__always)
private func foreignAllocateEight(_ m: Machine, _ cls: UInt64, keeping keep: Oop) -> Oop {
    if let y = unsafe m.state.pointee.young {
        let o = unsafe tryAllocateYoungBytes(y, m.om, classIndex: cls, count: 8)
        if o != .none { return o }
    }
    return m.checkedAnswer(m.allocateSlow(cls, count: 8, bytes: true, keeping: keep))
}

// MARK: - after the call

/// Object `i` of those made ahead, when it is still what was made there (the
/// walks answer the objects, not their Array: a Process that found one while C
/// ran could have exchanged it for another).
@inline(__always)
private func foreignTake(_ om: ObjectMemory, _ hold: Oop, _ i: Int, _ classIndex: UInt64, count: UInt64) -> Oop {
    guard hold != .none else { return .none }
    let o = om.load(hold, i)
    guard o.isObject, om.classIndex(of: o) == classIndex, om.count(of: o) == count else { return .none }
    return o
}

/// Write the 8 bytes of a number into one of the byte objects made ahead.
/// A checked store: it was held across the call, and across the waits of the
/// allocations after it, so an old one may be relocating.
private func foreignFill(_ m: Machine, _ hold: Oop, _ i: Int, _ classIndex: UInt64, _ bits: UInt64) -> Oop {
    let o = foreignTake(m.om, hold, i, classIndex, count: 8)
    if o == .none { return o }
    if m.startOverSwitches.aheadStoredRaw {
        for k in 0..<8 { m.om.storeByte(o, k, UInt8(truncatingIfNeeded: bits &>> (8 &* UInt64(k)))) }
    } else {
        unsafe checkedStoreWord(m.state, o, 0, bits.littleEndian)
    }
    return o
}

/// Unpack structure `s` from C's bytes at `from` into the object `o`, which
/// fits it (`foreignFits`). `next` is the first object made ahead for it and
/// is moved past them. `whole`: `o` was made for this call, and its nested
/// objects lie ahead too; otherwise a nested structure's fields go into the
/// object the variable names now, and nowhere when it is no such object.
/// Makes nothing and cannot fail.
private func foreignUnpack(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ plan: UnsafeMutablePointer<ForeignStructurePlan>, _ s: Int,
                           _ o: Oop, from: UnsafeRawPointer, hold: Oop, _ next: inout Int, whole: Bool) {
    let om = m.om, st = unsafe plan.pointee.structures[s], first = Int(st.first)
    for i in 0..<Int(st.count) {
        let f = unsafe plan.pointee.fields[first &+ i], p = unsafe from + Int(f.offset)
        let v: Oop
        switch f.type {
        case .int8: unsafe v = Oop(smallInteger: Int64(p.loadUnaligned(as: Int8.self)))
        case .uint8: unsafe v = Oop(smallInteger: Int64(p.loadUnaligned(as: UInt8.self)))
        case .int16: unsafe v = Oop(smallInteger: Int64(p.loadUnaligned(as: Int16.self)))
        case .uint16: unsafe v = Oop(smallInteger: Int64(p.loadUnaligned(as: UInt16.self)))
        case .int32: unsafe v = Oop(smallInteger: Int64(p.loadUnaligned(as: Int32.self)))
        case .uint32: unsafe v = Oop(smallInteger: Int64(p.loadUnaligned(as: UInt32.self)))
        case .cBool: unsafe v = m.boolean(p.loadUnaligned(as: UInt8.self) != 0)
        case .int64:
            let x = unsafe p.loadUnaligned(as: Int64.self)
            if Oop.fitsSmallInteger(x) {
                v = Oop(smallInteger: x)
            } else if x < 0 {
                v = foreignFill(m, hold, next &+ 1, WellKnown.largeNegativeInteger, 0 &- UInt64(bitPattern: x))
            } else {
                v = foreignFill(m, hold, next, WellKnown.largePositiveInteger, UInt64(x))
            }
        case .uint64:
            let x = unsafe p.loadUnaligned(as: UInt64.self)
            v = x <= UInt64(Oop.smallIntegerMax) ? Oop(smallInteger: Int64(x)) : foreignFill(m, hold, next, WellKnown.largePositiveInteger, x)
        case .float32, .double:
            let d = unsafe f.type == .double ? p.loadUnaligned(as: Double.self) : Double(p.loadUnaligned(as: Float.self))
            v = Oop(smallFloat: d) ?? foreignFill(m, hold, next, WellKnown.float, d.bitPattern)
        case .address:
            v = foreignUnpackAddress(m, fs, e, unsafe p.loadUnaligned(as: UInt64.self), was: whole ? .none : om.load(o, i), hold: hold, next)
        case .structure:
            let inner = Int(f.inner), it = unsafe plan.pointee.structures[inner]
            var into = whole ? foreignTake(om, hold, next, it.classIndex, count: UInt64(it.count)) : om.load(o, i)
            if whole {
                next &+= 1
                m.store(o, i, into == .none ? m.nilObject : into, .atPut)
            }
            if !foreignFits(om, into, it) || om.isReadOnly(into) { into = .none }
            if into == .none {
                // Its share of what was made ahead is passed over.
                next &+= Int(it.ahead) &+ (whole ? unsafe foreignInstances(plan, inner) : 0)
            } else {
                unsafe foreignUnpack(m, fs, e, plan, inner, into, from: p, hold: hold, &next, whole: whole)
            }
            continue
        default: v = m.nilObject
        }
        next &+= foreignFieldAheadCount(f.type)
        m.store(o, i, v == .none ? m.nilObject : v, .atPut)
    }
}

/// The structures nested in `s`: the instances a result makes below it.
private func foreignInstances(_ plan: UnsafeMutablePointer<ForeignStructurePlan>, _ s: Int) -> Int {
    let st = unsafe plan.pointee.structures[s]
    var n = 0
    for k in Int(st.first)..<Int(st.first + st.count) {
        let inner = unsafe plan.pointee.fields[k].inner
        if inner >= 0 { n &+= 1 &+ (unsafe foreignInstances(plan, Int(inner))) }
    }
    return n
}

/// An address field after the call: nil for NULL; the object that was there
/// (`was`) when C left the address as it was, so an address made from an
/// `ExternalBytes` keeps its memory; else the ExternalAddress made ahead.
private func foreignUnpackAddress(_ m: Machine, _ fs: ForeignState, _ e: ForeignEntry, _ a: UInt64, was: Oop, hold: Oop, _ next: Int) -> Oop {
    let om = m.om
    if a == 0 { return m.nilObject }
    if was != .none, was != m.nilObject, foreignIsKind(m, was, of: e.addressClass), !om.isBytes(was), om.count(of: was) >= 2,
       om.load(was, 1) == Oop(smallInteger: fs.stamp), let (mag, neg, big) = m.foreignInteger(om.load(was, 0)), !neg, !big, mag == a {
        return was
    }
    guard hold != .none else { return m.nilObject }
    let o = om.load(hold, next)
    guard o.isObject, om.classIndex(of: o) == e.addressClass, !om.isBytes(o), om.count(of: o) >= 2 else { return m.nilObject }
    let n = a <= UInt64(Oop.smallIntegerMax) ? Oop(smallInteger: Int64(a)) : foreignFill(m, hold, next &+ 1, WellKnown.largePositiveInteger, a)
    if n == .none { return m.nilObject }
    m.store(o, 0, n, .atPut)
    m.store(o, 1, Oop(smallInteger: fs.stamp), .atPut)
    return o
}

// MARK: - the call

/// A call of a binding with a structure, for primitives 173 and 176: as
/// `foreignCallMade`, with the structures packed before it and unpacked
/// after it. In order: the layouts compared; what the answer and the fields
/// written back may need made (which may collect, so before anything of the
/// arguments is read); the layouts compared again; every argument checked
/// and packed. Each of these can refuse, C not called. After C nothing is
/// made for a structure and nothing can fail.
@inline(never)
func foreignCallStructured(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ e: ForeignEntry,
                           value: (Int) -> Oop) -> Oop {
    guard let plan = unsafe e.structures, unsafe foreignStructuresCurrent(vm, fs, e) else { return .none }
    var hold = Oop.none, root = -1
    defer { unsafe foreignHoldRelease(vm, w, fs, root) }
    if unsafe plan.pointee.ahead.count &+ plan.pointee.addresses > 0 && !fs.switches.structureMadeAfter {
        hold = unsafe foreignMakeAhead(m, vm, w, fs, e, plan, &root)
        if hold == .none { return .none }
        if !fs.switches.structureComparedOnce, unsafe !foreignStructuresCurrent(vm, fs, e) { return .none }
    }
    let argc = e.argc
    return withUnsafeTemporaryAllocation(byteCount: foreignArenaBytes, alignment: 16) { arenaBytes in
    var arena = unsafe ForeignArena(base: arenaBytes.baseAddress!)
    return withUnsafeTemporaryAllocation(of: ForeignArgument.self, capacity: max(argc, 1)) { args in
    return withUnsafeTemporaryAllocation(of: UnsafeMutableRawPointer?.self, capacity: max(argc, 1)) { ptrs in
        var made = 0
        defer { for k in 0..<made { unsafe args[k].release() } }
        var direct = false, cell = false, spans = false
        let addresses = unsafe plan.pointee.addresses
        let (cellsAt, cellsOwned): (UnsafeMutableRawPointer, Bool) = unsafe addresses > 0 ? arena.take(addresses &* 8) : (UnsafeMutableRawPointer(bitPattern: 8)!, false)
        defer { if cellsOwned { unsafe cellsAt.deallocate() } }
        var cells = unsafe ForeignFieldCells(at: cellsAt)
        for i in 0..<argc {
            let v = value(i)
            let r = unsafe plan.pointee.places[i] >= 0 ? foreignStructureArgument(m, fs, e, i, v, arena: &arena, hold: hold, cells: &cells)
                : foreignArgument(m, fs, e, i, v, arena: &arena)
            guard case .success(let a) = r else {
                unsafe vm.count(.foreignRefused)
                return .none
            }
            if a.direct { direct = true }
            if a.cell != nil { cell = true }
            if a.span { spans = true }
            unsafe (args.baseAddress! + i).initialize(to: a)
            made += 1
            // A structure by value: its bytes; anything else: its word.
            unsafe ptrs[i] = e.kinds[i] == .structure ? a.buffer : UnsafeMutableRawPointer(args.baseAddress! + i)
        }
        if e.hasLengths, !fs.switches.lengthsNotChecked, unsafe foreignLengthsRefused(m, fs, e, args, value) {
            unsafe vm.count(.foreignRefused)
            return .none
        }
        // The uses of `ExternalBytes`' memory, an argument's and a field's.
        let uses = (cell || cells.count > 0) && !fs.switches.usesNotCounted
        if uses, unsafe !foreignStructureUses(m, fs, args, argc, cells.at, cells.count, begin: true) {
            unsafe vm.count(.foreignRefused)
            return .none
        }
        // Held for the call: each span's object.
        if spans, unsafe !foreignSpanRoots(vm, w, fs, args, argc) {
            if uses { unsafe _ = foreignStructureUses(m, fs, args, argc, cells.at, cells.count, begin: false) }
            unsafe vm.count(.foreignRefused)
            return .none
        }
        var word: UInt64 = 0, err: Int32 = 0
        let byValue = e.result == .structure
        let (room, roomOwned): (UnsafeMutableRawPointer, Bool) = unsafe byValue ? arena.take(plan.pointee.resultBytes) : (UnsafeMutableRawPointer(bitPattern: 8)!, false)
        defer { if roomOwned { unsafe room.deallocate() } }
        if byValue {
            unsafe foreignAcross(vm, w, fs, e, args, argc, direct: direct, value, room, ptrs.baseAddress!, &err)
        } else {
            unsafe foreignAcross(vm, w, fs, e, args, argc, direct: direct, value, &word, ptrs.baseAddress!, &err)
        }
        // From here nothing fails the primitive.
        if spans { unsafe foreignCountSpans(vm, w.pointee.index, args, argc) }
        unsafe foreignCountBuffers(vm, fs, e, w.pointee.index, args, argc)
        unsafe foreignBuffersBack(m, vm, w, e, args, argc, value)
        if root >= 0 {
            hold = unsafe foreignHoldNow(m, vm, root, plan.pointee.ahead.count &+ plan.pointee.addresses)
        } else if unsafe fs.switches.structureMadeAfter && plan.pointee.ahead.count > 0 {
            // The broken variant: made now, C called.
            hold = fs.switches.answerFails ? .none : m.goingOn { unsafe foreignMakeAhead(m, vm, w, fs, e, plan, &root) }
            if hold == .none && !m.failed { m.fail(.outOfMemory) }
        }
        var next = 0
        for i in 0..<argc where unsafe e.kinds[i] == .structurePointer {
            let s = Int(unsafe plan.pointee.places[i]), st = unsafe plan.pointee.structures[s], o = value(i)
            // The object as its root names it now, checked again: a stop may
            // have run during the call (`foreignBuffersBack`).
            if let p = unsafe args[i].buffer, foreignFits(m.om, o, st), !m.om.isReadOnly(o) {
                unsafe foreignUnpack(m, fs, e, plan, s, o, from: UnsafeRawPointer(p), hold: hold, &next, whole: false)
            } else {
                next &+= Int(st.ahead)
            }
        }
        var answer = Oop.none
        let back: UnsafeRawPointer? = unsafe byValue ? UnsafeRawPointer(room) : e.result == .structurePointer ? UnsafeRawPointer(bitPattern: UInt(word)) : nil
        if byValue || e.result == .structurePointer {
            answer = m.nilObject
            let s = Int(unsafe plan.pointee.places[argc]), st = unsafe plan.pointee.structures[s]
            let o = foreignTake(m.om, hold, next, st.classIndex, count: UInt64(st.count))
            if let back = unsafe back, o != .none {
                next &+= 1
                unsafe foreignUnpack(m, fs, e, plan, s, o, from: back, hold: hold, &next, whole: true)
                answer = o
            }
        }
        if uses { unsafe _ = foreignStructureUses(m, fs, args, argc, cells.at, cells.count, begin: false) }
        if spans { unsafe foreignSpanRootsRelease(vm, w, fs, args, argc) }
        if m.failed { return .none }
        if answer == .none {
            // A plain result, as `foreignCallMade` answers it.
            answer = fs.switches.answerFails ? .none : foreignAnswer(m, fs, e, word)
            if answer == .none && !m.failed {
                if fs.switches.answerFailsSoftly { return .none }
                m.fail(.outOfMemory)
            }
        }
        if e.keepsErrno && fs.switches.errnoAfterDoor { unsafe foreignKeepErrno(vm, w, Environment.errnoNow) }
        return answer
    }
    }
    }
}

/// Begin or end a use of each argument's and each address field's memory
/// (`foreignBeginUses`); out of line, for a call that names some. False: a
/// memory was freed, and no use began.
@inline(never)
private func foreignStructureUses(_ m: Machine, _ fs: ForeignState, _ args: UnsafeMutableBufferPointer<ForeignArgument>, _ argc: Int,
                                  _ fields: UnsafeMutableRawPointer, _ count: Int, begin: Bool) -> Bool {
    var cells: [Oop] = []
    for i in 0..<argc { if let c = unsafe args[i].cell { cells.append(c) } }
    for k in 0..<count { cells.append(Oop(raw: unsafe fields.load(fromByteOffset: k &* 8, as: UInt64.self))) }
    if begin { return fs.beginUses(m, cells) }
    fs.endUses(cells)
    return true
}

/// Hold the Array of what is made ahead: in the worker's own slot after its
/// spans' (`foreignOwnSlots`), with no lock and by the rule
/// `foreignSpanRoots` states; a pending root when the VM reserved none. -1
/// when that table is full. Unlike a span's, the slot is held while the
/// primitive allocates, so the stop verifier lets it be while the worker
/// runs a primitive (`foreignSpanSlotsStrayLocked`).
@inline(__always)
private func foreignHoldRoot(_ vm: VMPointer, _ w: WorkerPointer, _ hold: Oop, seen: Bool) -> Int {
    let base = unsafe w.pointee.foreignSpanBase
    if base < 0 { return unsafe registerPending(vm, hold, building: !seen) }
    let h = base &+ foreignSpanSlots
    unsafe atomicWord(UnsafeMutableRawPointer(vm.pointee.pendingSlots))[h].store(hold.raw, ordering: .sequentiallyConsistent)
    return h
}

@inline(__always)
private func foreignHoldRelease(_ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ h: Int) {
    if h < 0 || fs.switches.spanSlotKept { return }
    if unsafe w.pointee.foreignSpanBase < 0 {
        unsafe unregisterPending(vm, h)
    } else {
        unsafe atomicWord(UnsafeMutableRawPointer(vm.pointee.pendingSlots))[h].store(0, ordering: .sequentiallyConsistent)
    }
}
