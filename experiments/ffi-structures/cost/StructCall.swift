// Calling C, structures: the experiment, piece 3. Compiled into a scratch
// copy of the KajoVM module, beside its files, none of them changed
// (scripts/cost-build.sh). The product's call (`foreignCallMade`,
// Foreign/ForeignCall.swift at aa386dc2) with a structure as one more kind
// of argument and of result, called from a loop in Swift inside the VM. Its
// parts for buffers held in place, spans, lengths and `ExternalBytes` keep
// their tests here and end the process if one is ever taken: no call below
// takes one. Throwaway; in neither way A nor B is this a design.

/// A structure's layout as a call would read it: no array, no class.
@safe struct TrialStructure {
    let classIndex: UInt64
    let size: Int
    let count: Int
    /// Slot k's kind (`ForeignKind`) and offset.
    let fields: UnsafeMutablePointer<(kind: UInt8, offset: Int32)>
    /// Passed by value, or by pointer (and then unpacked after the call).
    let byValue: Bool
}
typealias TrialStructurePointer = UnsafePointer<TrialStructure>

@inline(never) private func notHere() -> Never { fatalError("a part of the call the trial left out") }

/// A slot's value written at `p` as `kind`, every check the product makes
/// of an argument of that type; false: it does not fit.
@inline(__always)
private func trialPut(_ m: Machine, _ v: Oop, _ kind: UInt8, _ p: UnsafeMutableRawPointer) -> Bool {
    switch kind {
    case 9, 10:
        let d: Double
        if let f = m.double(v) { d = f } else {
            guard let (mag, neg, big) = m.foreignInteger(v), !big, let x = Double(exactly: mag), UInt64(exactly: x) == mag else { return false }
            d = neg ? -x : x
        }
        if kind == 10 { unsafe p.storeBytes(of: d, as: Double.self); return true }
        let f = Float(d)
        if d.isFinite && !f.isFinite { return false }
        unsafe p.storeBytes(of: f, as: Float.self)
        return true
    default:
        guard let (mag, neg, big) = m.foreignInteger(v), !big else { return false }
        if kind == 8 {
            guard !neg || mag == 0 else { return false }
            unsafe p.storeBytes(of: mag, as: UInt64.self)
            return true
        }
        guard mag <= UInt64(Int64.max) || (neg && mag == 1 << 63) else { return false }
        let x = neg ? Int64(bitPattern: 0 &- mag) : Int64(mag)
        switch kind {
        case 1: guard let y = Int8(exactly: x) else { return false }; unsafe p.storeBytes(of: y, as: Int8.self)
        case 2: guard let y = UInt8(exactly: x) else { return false }; unsafe p.storeBytes(of: y, as: UInt8.self)
        case 3: guard let y = Int16(exactly: x) else { return false }; unsafe p.storeBytes(of: y, as: Int16.self)
        case 4: guard let y = UInt16(exactly: x) else { return false }; unsafe p.storeBytes(of: y, as: UInt16.self)
        case 5: guard let y = Int32(exactly: x) else { return false }; unsafe p.storeBytes(of: y, as: Int32.self)
        case 6: guard let y = UInt32(exactly: x) else { return false }; unsafe p.storeBytes(of: y, as: UInt32.self)
        case 7: unsafe p.storeBytes(of: x, as: Int64.self)
        default: return false
        }
        return true
    }
}

/// The value C has at `p`, made in Kajo; `.none` when the heap is full.
@inline(__always)
private func trialGet(_ m: Machine, _ kind: UInt8, _ p: UnsafeRawPointer) -> Oop {
    switch kind {
    case 1: return Oop(smallInteger: Int64(unsafe p.load(as: Int8.self)))
    case 2: return Oop(smallInteger: Int64(unsafe p.load(as: UInt8.self)))
    case 3: return Oop(smallInteger: Int64(unsafe p.load(as: Int16.self)))
    case 4: return Oop(smallInteger: Int64(unsafe p.load(as: UInt16.self)))
    case 5: return Oop(smallInteger: Int64(unsafe p.load(as: Int32.self)))
    case 6: return Oop(smallInteger: Int64(unsafe p.load(as: UInt32.self)))
    case 7:
        let v = unsafe p.load(as: Int64.self)
        return m.foreignMakeInteger(magnitude: v < 0 ? 0 &- UInt64(bitPattern: v) : UInt64(v), negative: v < 0)
    case 8: return m.foreignMakeInteger(magnitude: unsafe p.load(as: UInt64.self), negative: false)
    case 9: return m.float(Double(unsafe p.load(as: Float.self)))
    default: return m.float(unsafe p.load(as: Double.self))
    }
}

/// A's way in: the object's variables into C's layout.
@inline(never)
func trialPack(_ m: Machine, _ o: Oop, _ s: TrialStructurePointer, _ p: UnsafeMutableRawPointer) -> Bool {
    let om = m.om
    guard o.isObject, unsafe m.classIndex(of: o) == s.pointee.classIndex else { return false }
    // The padding too: C sees no byte of an earlier call.
    unsafe p.initializeMemory(as: UInt64.self, repeating: 0, count: (s.pointee.size + 7) >> 3)
    let f = unsafe s.pointee.fields
    for k in 0..<(unsafe s.pointee.count) {
        guard unsafe trialPut(m, om.load(o, k), f[k].kind, p + Int(f[k].offset)) else { return false }
    }
    return true
}

/// A's way out. The object is read again from its root for every variable: an
/// answer that allocates can run a collection. False: the heap is full.
@inline(never)
func trialUnpack(_ m: Machine, _ object: () -> Oop, _ s: TrialStructurePointer, _ p: UnsafeRawPointer) -> Bool {
    let f = unsafe s.pointee.fields
    guard unsafe !m.om.isReadOnly(object()), m.classIndex(of: object()) == s.pointee.classIndex else { return true }
    for k in 0..<(unsafe s.pointee.count) {
        let v = unsafe trialGet(m, f[k].kind, p + Int(f[k].offset))
        if v == .none { return false }
        m.store(object(), k, v, .atPut)
    }
    return true
}

/// B's field read: the view's bytes (slot 1), the offset checked against
/// their size, the value made.
@inline(never)
func trialFieldRead(_ m: Machine, _ view: Oop, _ kind: UInt8, _ offset: Int, _ size: Int) -> Oop {
    let om = m.om
    guard view.isObject, !om.isBytes(view), om.count(of: view) >= 1 else { return .none }
    let b = om.load(view, 0)
    guard b.isObject, om.isBytes(b), UInt64(offset + size) <= om.count(of: b) else { return .none }
    // A field never crosses a word: its offset is a multiple of its size.
    var w = om.wordAtomic(atOffset: om.stateWord(b.raw) &+ 8 &+ UInt64(offset & ~7)) >> (8 * UInt64(offset & 7))
    return unsafe withUnsafePointer(to: &w) { unsafe trialGet(m, kind, UnsafeRawPointer($0)) }
}

/// B's field write.
@inline(never)
func trialFieldWrite(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ view: Oop, _ kind: UInt8, _ offset: Int, _ size: Int, _ v: Oop) -> Bool {
    let om = m.om
    guard view.isObject, !om.isBytes(view), om.count(of: view) >= 1 else { return false }
    let b = om.load(view, 0)
    guard b.isObject, om.isBytes(b), !om.isReadOnly(b), UInt64(offset + size) <= om.count(of: b) else { return false }
    var word: UInt64 = 0
    return unsafe withUnsafeMutablePointer(to: &word) { p in
        guard unsafe trialPut(m, v, kind, UnsafeMutableRawPointer(p)) else { return false }
        unsafe foreignCopyBack(vm, w, om, b, offset, UnsafeMutableRawPointer(p), size)
        return true
    }
}

/// `foreignCallMade` with `structures[i]` for an argument that is one, and
/// `answers` for a structure result.
@inline(never)
func trialCallMade(_ m: Machine, _ vm: VMPointer, _ w: WorkerPointer, _ fs: ForeignState, _ e: ForeignEntry,
                   _ structures: UnsafePointer<TrialStructurePointer?>, answers: TrialStructurePointer?, value: (Int) -> Oop) -> Oop {
    let argc = e.argc
    return withUnsafeTemporaryAllocation(byteCount: foreignArenaBytes, alignment: 16) { arenaBytes in
    var arena = unsafe ForeignArena(base: arenaBytes.baseAddress!)
    return withUnsafeTemporaryAllocation(of: ForeignArgument.self, capacity: max(argc, 1)) { args in
        var made = 0
        defer { for k in 0..<made { unsafe args[k].release() } }
        var direct = false, cell = false, buffers = false, spans = false, packed = false
        for i in 0..<argc {
            if let s = unsafe structures[i] {
                let (p, owned) = unsafe arena.take((s.pointee.size + 15) & ~15)
                let a = unsafe ForeignArgument(word: UInt64(UInt(bitPattern: p)), buffer: p, count: s.pointee.size, owned: owned)
                unsafe (args.baseAddress! + i).initialize(to: a)
                made += 1
                guard unsafe trialPack(m, value(i), s, p) else {
                    unsafe vm.count(.foreignRefused)
                    return .none
                }
                packed = true
                continue
            }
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
        if e.hasLengths, !fs.switches.lengthsNotChecked { notHere() }
        let uses = cell && !fs.switches.usesNotCounted
        if uses { notHere() }
        if spans { notHere() }
        return withUnsafeTemporaryAllocation(of: UnsafeMutableRawPointer?.self, capacity: max(argc, 1)) { ptrs in
            for i in 0..<argc {
                // A structure by value is its bytes; by pointer, the word.
                if let s = unsafe structures[i], unsafe s.pointee.byValue { unsafe ptrs[i] = args[i].buffer } else {
                    unsafe ptrs[i] = UnsafeMutableRawPointer(args.baseAddress! + i)
                }
            }
            var result: UInt64 = 0
            // A structure result's room, from the same arena.
            var room: UnsafeMutableRawPointer? = nil
            if let answers = unsafe answers { unsafe room = arena.take((answers.pointee.size + 15) & ~15).0 }
            var err: Int32 = 0
            let me = unsafe w.pointee.index
            if direct { notHere() }
            unsafe awayBegin(vm, w, Unmanaged.passUnretained(e).toOpaque(), fs.awayRules)
            if let h = fs.afterAway { h(me) }
            if e.keepsErrno && !fs.switches.errnoAfterDoor {
                unsafe fs.engineCallErrno?(e.signature, e.function, &result, ptrs.baseAddress!, &err)
            } else if let room = unsafe room {
                unsafe fs.engineCall?(e.signature, e.function, room, ptrs.baseAddress!)
            } else {
                unsafe fs.engineCall?(e.signature, e.function, &result, ptrs.baseAddress!)
            }
            if let h = fs.beforeDoor { h(me) }
            unsafe awayEnd(vm, w, fs.awayRules)
            if e.keepsErrno && !fs.switches.errnoAfterDoor { notHere() }
            unsafe vm.shared(me).pointee.foreignCalls.wrappingAdd(1, ordering: .relaxed)
            if spans || buffers { notHere() }
            var full = false
            for i in 0..<argc where unsafe e.kinds[i] == .inOutBytes { notHere() }
            if packed {
                for i in 0..<argc {
                    guard let s = unsafe structures[i], unsafe !s.pointee.byValue else { continue }
                    if unsafe !trialUnpack(m, { value(i) }, s, args[i].buffer!) { full = true }
                }
            }
            var answer: Oop
            if full { answer = .none } else if let answers = unsafe answers, let room = unsafe room {
                let o = unsafe m.allocate(answers.pointee.classIndex, slots: answers.pointee.count)
                answer = o
                if o != .none {
                    // Its values are immediates here (the trial's are small);
                    // a build would root it while it fills it.
                    if unsafe !trialUnpack(m, { o }, answers, room) { answer = .none }
                }
            } else {
                answer = fs.switches.answerFails ? Oop.none : foreignAnswer(m, fs, e, result)
            }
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

/// One function to call: its address, a prepared signature over the seam,
/// the arguments' names as a binding writes them (a structure's is any type
/// the call never reads) and the structures.
public struct TrialRow: @unchecked Sendable {
    public enum Value: Sendable { case integer(Int64), double(Double), structure(String) }
    public let name: String, function: UnsafeMutableRawPointer, signature: UnsafeMutableRawPointer
    public let values: [Value]
    public let byValue: Bool
    /// The result's class, for a structure result.
    public let answers: String?
    public init(_ name: String, _ function: UnsafeMutableRawPointer, _ signature: UnsafeMutableRawPointer, _ values: [Value],
                byValue: Bool = false, answers: String? = nil) {
        self.name = name
        unsafe self.function = function
        unsafe self.signature = signature
        self.values = values
        self.byValue = byValue
        self.answers = answers
    }
}

/// Run the trial over an image that has the structures' classes and `CostC`
/// (../cost/smalltalk). `structures`: a class's fields, kind and offset, and
/// size. Answers its lines.
public func structureCostTrial(image bytes: [UInt8], engine: ForeignEngine, rows: [TrialRow],
                               structures: [String: (size: Int, fields: [(UInt8, Int)])], product: (function: String, address: UInt),
                               iterations n: Int, rounds: Int) -> [String] {
    var options = Headless.Options()
    options.workers = 1
    options.foreign = ForeignConfig(engine: engine, libraries: ["cost-trial": [product.function: product.address]])
    guard case .success(let (vc, config)) = Headless.configs(options), let image = try? Image.load(image: bytes, config: config) else { return ["the image did not load"] }
    let vm = VM(image: image, config: vc)
    defer { vm.shutdown(); vm.destroy(); image.destroy() }
    vm.start()
    var out: [String] = []
    out += vm.resolveForeignForTest(className: "CostC", selectors: [product.function + ":b:c:d:"], library: "cost-trial", addressClass: "ExternalAddress")
    unsafe vm.host { w in
        let m = unsafe vm.machine(w), state = unsafe vm.state, om = m.om
        let fs = unsafe state.pointee.life.foreign
        var roots: [Int] = []
        func root(_ o: Oop) -> Int { let h = unsafe registerPending(state, o); roots.append(h); return h }
        func at(_ h: Int) -> Oop { unsafe Oop(raw: state.pointee.pendingSlots[h]) }
        defer { for h in roots { unsafe unregisterPending(state, h) } }
        func layout(_ name: String, byValue: Bool) -> TrialStructurePointer {
            let d = structures[name]!, f = UnsafeMutablePointer<(kind: UInt8, offset: Int32)>.allocate(capacity: d.fields.count)
            for (k, x) in d.fields.enumerated() { unsafe (f + k).initialize(to: (x.0, Int32(x.1))) }
            let s = UnsafeMutablePointer<TrialStructure>.allocate(capacity: 1)
            unsafe s.initialize(to: TrialStructure(classIndex: image.classIndex(named: name)!, size: d.size, count: d.fields.count, fields: f, byValue: byValue))
            return UnsafePointer(s)
        }
        func instance(_ name: String) -> Int {
            let d = structures[name]!, h = root(m.allocate(image.classIndex(named: name)!, slots: d.fields.count))
            for (k, x) in d.fields.enumerated() { m.store(at(h), k, x.0 >= 9 ? m.float(Double(k) + 0.5) : Oop(smallInteger: Int64(k + 1)), .atPut) }
            return h
        }
        struct Arm { let name: String, run: () -> Bool, check: () -> String }
        var arms: [Arm] = []
        for r in rows {
            var handles: [Int] = [], types: [ForeignType] = []
            let ss = UnsafeMutablePointer<TrialStructurePointer?>.allocate(capacity: 16)
            unsafe ss.initialize(repeating: nil, count: 16)
            for (i, v) in r.values.enumerated() {
                switch v {
                case .integer(let x): handles.append(root(Oop(smallInteger: x))); types.append(x == 2 ? .int32 : .int64)
                case .double(let d): handles.append(root(m.float(d))); types.append(.double)
                case .structure(let c): handles.append(instance(c)); types.append(.address); unsafe ss[i] = layout(c, byValue: r.byValue)
                }
            }
            let e = unsafe ForeignEntry(method: 0, handle: -1, function: UnsafeRawPointer(r.function), signature: r.signature,
                                        types: ForeignSignature(arguments: types, result: r.answers == nil ? .int64 : .void), addressClass: 0, name: r.name)
            let answers = r.answers.map { layout($0, byValue: false) }
            let slots = unsafe state.pointee.pendingSlots, h = handles, hp = UnsafeMutablePointer<Int>.allocate(capacity: 16)
            for (i, x) in h.enumerated() { unsafe (hp + i).initialize(to: x) }
            var calls = 0
            arms.append(Arm(name: r.name, run: {
                for _ in 0..<n where unsafe trialCallMade(m, state, w, fs, e, ss, answers: answers, value: { unsafe Oop(raw: slots[hp[$0]]) }) == .none { return false }
                calls += n
                return true
            }, check: {
                // By pointer: every variable is one more a call.
                guard case .structure(let c)? = r.values.first, !r.byValue else { return "" }
                let d = structures[c]!
                for (k, x) in d.fields.enumerated() {
                    let v = om.load(at(h[0]), k)
                    let ok = x.0 >= 9 ? m.double(v) == Double(k) + 0.5 + Double(calls) : v == Oop(smallInteger: Int64(k + 1 + calls))
                    if !ok { return "\(r.name): variable \(k + 1) is WRONG after \(calls) calls" }
                }
                return "\(r.name): \(d.fields.count) variables right after \(calls) calls"
            }))
        }
        // The product's own call by method, the values in an Array.
        let sel = try! image.intern(product.function + ":b:c:d:")
        let method = root(image.lookup(image.metaclassIndex(of: image.classIndex(named: "CostC")!), sel)!)
        let array = root(m.allocate(WellKnown.array, slots: 4))
        for k in 0..<4 { m.store(at(array), k, Oop(smallInteger: Int64(k + 1)), .atPut) }
        arms.append(Arm(name: "product-by-method", run: {
            for _ in 0..<n where unsafe foreignCallByMethod(m, state, w, fs, at(method), at(array)) == .none { return false }
            return true
        }, check: { "" }))
        // Pack and unpack alone; B's field alone.
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: 256, alignment: 16)
        for c in structures.keys.sorted() {
            let s = layout(c, byValue: false), o = instance(c)
            arms.append(Arm(name: "pack-\(c)", run: { for _ in 0..<n where unsafe !trialPack(m, at(o), s, buffer) { return false }; return true }, check: { "" }))
            arms.append(Arm(name: "unpack-\(c)", run: {
                guard unsafe trialPack(m, at(o), s, buffer) else { return false }
                for _ in 0..<n where unsafe !trialUnpack(m, { at(o) }, s, buffer) { return false }
                return true
            }, check: { "" }))
        }
        let view = root(m.allocate(image.classIndex(named: "CostView")!, slots: 1)), body = m.allocateBytes(WellKnown.byteArray, count: 32)
        m.store(at(view), 0, body, .atPut)
        for (name, kind, offset, size, v) in [("Int64", UInt8(7), 8, 8, Oop(smallInteger: 77)), ("Int32", 5, 12, 4, Oop(smallInteger: -7)), ("Double", 10, 24, 8, m.float(2.5))] {
            arms.append(Arm(name: "field-write-\(name)", run: { for _ in 0..<n where unsafe !trialFieldWrite(m, state, w, at(view), kind, offset, size, v) { return false }; return true }, check: { "" }))
            arms.append(Arm(name: "field-read-\(name)", run: { for _ in 0..<n where unsafe trialFieldRead(m, at(view), kind, offset, size) != v { return false }; return true }, check: { "" }))
        }
        for r in 0...rounds {
            for j in 0..<arms.count {
                let a = arms[(j + r) % arms.count], t = Clock.uptimeNs()
                let ok = a.run(), ns = Double(Clock.uptimeNs() - t) / Double(n)
                // Round 0 warms up.
                if r > 0 || !ok { out.append("round=\(r) arm=\(a.name) ns=\(ok ? unsafe String(format: "%.2f", ns) : "FAILED")") }
            }
        }
        out += arms.map { $0.check() }.filter { !$0.isEmpty }
    }
    return out
}
