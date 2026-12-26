// Calling C, part 1 (docs/modules/ffi-call.md, "The C types"): each C type
// a binding may declare, with every check its value meets before the call,
// its place in the argument buffer and its way back. The table is the doc's
// ("As built", the types' table); this file is its code.

/// The kind of a C value as the engine prepares it (`kajo_ffi.h`).
enum ForeignKind: UInt8 {
    case void = 0, sint8, uint8, sint16, uint16, sint32, uint32, sint64, uint64, float, double, pointer
}

/// A declared C type: the name of its Kajo class in the method's pattern.
enum ForeignType: Equatable, Sendable {
    case int8, int16, int32, int64, uint8, uint16, uint32, uint64
    case float32, double, cBool, cString, byteArray, inOutBytes, address, void
    /// Calling C, structures (docs/modules/ffi-structures.md): a structure
    /// by value, and `Pointer[Name]`. Which one is the signature's
    /// (`ForeignSignature.structures`): `init(name:)` answers neither.
    case structure, structurePointer

    init?(name: String) {
        switch name {
        case "Int8": self = .int8
        case "Int16": self = .int16
        case "Int32": self = .int32
        case "Int64": self = .int64
        case "UInt8": self = .uint8
        case "UInt16": self = .uint16
        case "UInt32": self = .uint32
        case "UInt64": self = .uint64
        case "Float32": self = .float32
        case "Double": self = .double
        case "CBool": self = .cBool
        case "CString": self = .cString
        case "ByteArray": self = .byteArray
        case "InOutBytes": self = .inOutBytes
        case "ExternalAddress": self = .address
        case "Void": self = .void
        default: return nil
        }
    }

    var name: String {
        switch self {
        case .int8: "Int8"
        case .int16: "Int16"
        case .int32: "Int32"
        case .int64: "Int64"
        case .uint8: "UInt8"
        case .uint16: "UInt16"
        case .uint32: "UInt32"
        case .uint64: "UInt64"
        case .float32: "Float32"
        case .double: "Double"
        case .cBool: "CBool"
        case .cString: "CString"
        case .byteArray: "ByteArray"
        case .inOutBytes: "InOutBytes"
        case .address: "ExternalAddress"
        case .void: "Void"
        case .structure: "a structure"
        case .structurePointer: "Pointer"
        }
    }

    /// The engine's kind of a value of one byte's kind (a structure by value
    /// has its fields' bytes instead: `foreignKinds`).
    var kind: ForeignKind {
        switch self {
        case .int8: .sint8
        case .int16: .sint16
        case .int32: .sint32
        case .int64: .sint64
        case .uint8, .cBool: .uint8
        case .uint16: .uint16
        case .uint32: .uint32
        case .uint64: .uint64
        case .float32: .float
        case .double: .double
        case .cString, .byteArray, .inOutBytes, .address, .structurePointer: .pointer
        case .void, .structure: .void
        }
    }

    var isArgument: Bool { self != .void }
    var isResult: Bool { self != .byteArray && self != .inOutBytes }

    /// An integer type's range, as Int64 for the signed and the unsigned
    /// below 64 bits; nil for the others (UInt64 is read on its own).
    var range: ClosedRange<Int64>? {
        switch self {
        case .int8: Int64(Int8.min)...Int64(Int8.max)
        case .int16: Int64(Int16.min)...Int64(Int16.max)
        case .int32: Int64(Int32.min)...Int64(Int32.max)
        case .int64: Int64.min...Int64.max
        case .uint8: 0...Int64(UInt8.max)
        case .uint16: 0...Int64(UInt16.max)
        case .uint32: 0...Int64(UInt32.max)
        default: nil
        }
    }
}

/// The most arguments a binding may declare.
let foreignMaxArguments = 16

/// What a resolved function's signature is: its argument types, its result.
struct ForeignSignature: Sendable, Equatable {
    let arguments: [ForeignType]
    let result: ForeignType
    /// Calling C, part 2, part 4: the binding's declared lengths, each a
    /// buffer's argument index and its length's (from 0).
    var lengths: [ForeignLength] = []
    /// Calling C, part 4c: the binding is marked `<errno>` (a pragma of no
    /// argument the compilers keep): its call reads the C library's errno
    /// of its own function, kept for the Process (`Foreign errno`).
    var keepsErrno = false
    /// Calling C, part 4d: the binding is marked `<mainThread>`: called only
    /// on the main worker, on the process's main thread.
    var mainThread = false
    /// Calling C, structures: the class's name of each structure, by value
    /// or by pointer, by its place (the result's is the arguments' count).
    var structures: [Int: String] = [:]

    /// The type at a place as the method's pattern writes it.
    func name(at i: Int) -> String {
        let t = i < arguments.count ? arguments[i] : result
        guard let s = structures[i] else { return t.name }
        return t == .structurePointer ? "Pointer[\(s)]" : s
    }
}

/// A buffer's declared length (`<length: #n of: #buf>`): argument indexes
/// from 0.
struct ForeignLength: Sendable, Equatable {
    let buffer: Int
    let length: Int
}

/// One argument made ready for C: the 8 bytes its slot holds and, for a
/// copied byte argument, the buffer the slot points at (C memory: the
/// call's stack arena, or malloc'd when `owned`, freed after the call) and
/// its byte count.
@safe struct ForeignArgument {
    // Calling C, part 4c's follow-up (docs/modules/ffi-views-errno.md, part
    // 4): the fields in an order that packs them into 72 bytes, the size
    // the struct had before part 4c (its four fields made it 104): the four
    // flags side by side, the root as 4 bytes in their line's padding and
    // the cell as a raw word (0 for none). Part 1's arm with the old size
    // gave back the hot JIT's call price over 308b694 in both runs.
    // `ForeignSpanSlotTests.anArgumentIsSeventyTwoBytes` holds the size.
    var word: UInt64 = 0
    var buffer: UnsafeMutableRawPointer? = nil
    var count = 0
    var owned = false
    /// Passed where it lies (part 3): `word` is the body's address.
    var direct = false
    /// Part 4c, part 2: the argument was a `ByteSpan` (its three slots read
    /// once, in `foreignSpanArgument`).
    var span = false
    /// The checking mode (part 5): whether a copy of what went in follows
    /// the second guard (a `ByteArray` or `CString`); `guardBase` below.
    var pristine = false
    /// Part 4c, part 2: the pending root that holds the object a span names
    /// for the call (-1 until `foreignSpanRoots` takes it, and under the
    /// broken variant `spanNotRooted`); a pending-root index, below the
    /// table's capacity (2^16 by default), so 4 bytes hold it.
    private var root32: Int32 = -1
    var root: Int {
        get { Int(root32) }
        set { root32 = Int32(truncatingIfNeeded: newValue) }
    }
    /// The checking mode (part 5): the allocation the guarded copy is in
    /// (`buffer` is inside it, after the guard).
    var guardBase: UnsafeMutableRawPointer? = nil
    /// Part 6: an address made from an `ExternalBytes`, its memory's cell
    /// (a use of it lasts the call; nil for none, kept as the raw word, 0)
    /// and the bytes left from the address.
    private var cellRaw: UInt64 = 0
    var cell: Oop? {
        get { cellRaw == 0 ? nil : Oop(raw: cellRaw) }
        set { cellRaw = newValue?.raw ?? 0 }
    }
    var left: UInt64 = 0
    /// Calling C, part 4c, part 1 (docs/modules/ffi-views-errno.md): a byte
    /// argument's part, an object, an offset and a count. `object` is the
    /// byte object whose bytes C gets (its raw oop; 0 for an argument that
    /// is no byte object), `offset` the first of them, and `count` how many
    /// (set for a copy and for a buffer passed where it lies alike). Every
    /// later use (the copy in, the length's room, the held list, the copy
    /// back) reads these, never the heap again for them.
    var object: UInt64 = 0
    var offset = 0

    init(word: UInt64 = 0) { self.word = word }
    init(word: UInt64, buffer: UnsafeMutableRawPointer, count: Int, owned: Bool) {
        self.word = word
        unsafe self.buffer = buffer
        self.count = count
        self.owned = owned
    }
    /// Part 4c, part 1: an argument that only names its part (the checks of
    /// primitive 175, which copy nothing).
    init(object: Oop, offset: Int, count: Int) {
        self.object = object.raw
        self.offset = offset
        self.count = count
    }

    /// Free the copy if it was malloc'd.
    func release() {
        if let g = unsafe guardBase { unsafe g.deallocate() } else if owned { unsafe buffer?.deallocate() }
    }
}

extension Machine {
    /// An Integer as a 64-bit two's complement word, read without any
    /// arithmetic before its size is known: a SmallInteger, or a
    /// LargeInteger of at most 8 bytes. `negative` tells the two apart for
    /// the range checks; `tooLarge`, a LargeInteger past 8 bytes. nil for
    /// anything else.
    func foreignInteger(_ v: Oop) -> (magnitude: UInt64, negative: Bool, tooLarge: Bool)? {
        if v.isSmallInteger {
            let x = v.smallIntegerValue
            return x < 0 ? (UInt64(bitPattern: 0 &- x), true, false) : (UInt64(x), false, false)
        }
        guard v.isObject, om.isBytes(v) else { return nil }
        let c = om.classIndex(of: v)
        guard c == WellKnown.largePositiveInteger || c == WellKnown.largeNegativeInteger else { return nil }
        let n = om.count(of: v)
        // Past 8 bytes no C integer holds it (a non-normalized one with
        // leading zeros too: refused, as no arithmetic made it).
        guard n >= 1, n <= 8 else { return (0, c == WellKnown.largeNegativeInteger, true) }
        var mag: UInt64 = 0
        for i in 0..<Int(n) { mag |= UInt64(om.loadByte(v, i)) << (8 * UInt64(i)) }
        return (mag, c == WellKnown.largeNegativeInteger, false)
    }

    /// The integer a C result holds, made in Kajo: a SmallInteger, or a
    /// LargeInteger of 8 bytes (every 64-bit value past SmallInteger's
    /// range has an 8-byte magnitude). `.none` when the heap is full.
    func foreignMakeInteger(magnitude: UInt64, negative: Bool) -> Oop {
        if magnitude <= UInt64(Oop.smallIntegerMax) || (negative && magnitude == UInt64(Oop.smallIntegerMax) + 1) {
            let v = negative ? 0 &- Int64(magnitude) : Int64(magnitude)
            if Oop.fitsSmallInteger(v) { return Oop(smallInteger: v) }
        }
        var bytes = 8
        while bytes > 1 && (magnitude >> (8 * UInt64(bytes - 1))) & 0xFF == 0 { bytes -= 1 }
        let o = allocateBytes(negative ? WellKnown.largeNegativeInteger : WellKnown.largePositiveInteger, count: bytes)
        if o == .none { return .none }
        for i in 0..<bytes { om.storeByte(o, i, UInt8(truncatingIfNeeded: magnitude >> (8 * UInt64(i)))) }
        return o
    }
}
