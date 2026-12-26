// Calling C, structures (docs/modules/ffi-structures.md): a C structure as
// bytes, and its layout by C's rule. Read when a binding is resolved, never
// on a call's path.

/// The bytes of a kind past `ForeignKind`'s: a structure opens, its fields'
/// kinds follow, it closes; a field may be a fixed array, its count in two
/// bytes (the low one first) and then its element's kind. The engine takes
/// these (`kajo_ffi.h`). `bool` is a class's layout's own (a `CBool` field,
/// true or false in Kajo): C's kind for it is `uint8`, which is what the
/// engine is told.
enum ForeignStructureKind {
    static let open: UInt8 = 12
    static let close: UInt8 = 13
    static let array: UInt8 = 14
    static let bool: UInt8 = 15
    /// How deep structures and arrays may lie in each other.
    static let maxDepth = 8
    /// The most bytes a layout is read of: a field is a byte or more, so it
    /// bounds the fields and the size (8 bytes each) of a structure by
    /// pointer.
    static let maxBytes = 4096
    /// The largest structure passed by value (`KAJO_FFI_MAX_STRUCTURE`).
    static let maxByValue = 1024
}

/// A structure's shape: its fields in order, each at the next multiple of
/// its own alignment, the size a multiple of the largest alignment: C's rule,
/// the same on Apple's systems and Linux for these kinds.
struct ForeignShape: Equatable, Sendable {
    struct Field: Equatable, Sendable {
        /// The kind of a number (or of an array's innermost element), or
        /// `ForeignStructureKind.open` for a structure.
        var kind: UInt8
        var offset: Int
        /// The elements side by side: 1, or an array's (arrays of arrays
        /// multiplied).
        var count = 1
        /// The structure when `kind` is `open`: one.
        var inner: [ForeignShape] = []
        /// Its own kind's place in the bytes read.
        var bytes = 0..<0
    }
    var fields: [Field] = []
    var size = 0
    var alignment = 1

    /// The bytes one element of a number's kind takes, nil for no number.
    static func numberSize(_ kind: UInt8) -> Int? {
        switch kind {
        case 1, 2, ForeignStructureKind.bool: 1
        case 3, 4: 2
        case 5, 6, 9: 4
        case 7, 8, 10, 11: 8
        default: nil
        }
    }

    /// The shape of `bytes`, one whole structure from its `open` to its
    /// `close`; nil when they are not well formed (or too many, or too
    /// deep). `bytes` can be anything: they come from an object Smalltalk
    /// can write.
    init?(_ bytes: [UInt8]) {
        guard bytes.count <= ForeignStructureKind.maxBytes, bytes.first == ForeignStructureKind.open else { return nil }
        var at = 1
        guard let s = ForeignShape.read(bytes, &at, depth: 1), at == bytes.count else { return nil }
        self = s
    }
    private init() {}

    /// The fields after an `open`, to its `close`.
    private static func read(_ b: [UInt8], _ at: inout Int, depth: Int) -> ForeignShape? {
        guard depth <= ForeignStructureKind.maxDepth else { return nil }
        var out = ForeignShape()
        while at < b.count, b[at] != ForeignStructureKind.close {
            let start = at
            var level = depth, count = 1
            while at < b.count, b[at] == ForeignStructureKind.array {
                guard level < ForeignStructureKind.maxDepth, at + 2 < b.count else { return nil }
                let n = Int(b[at + 1]) | Int(b[at + 2]) << 8
                // No product past 2^16 x 2^16: refused before it can grow.
                guard n > 0, count <= 0xFFFF else { return nil }
                count *= n
                at += 3
                level += 1
            }
            guard at < b.count else { return nil }
            let kind = b[at]
            at += 1
            var f = Field(kind: kind, offset: 0, count: count)
            let each: Int, alignment: Int
            if let n = numberSize(kind) {
                each = n
                alignment = n
            } else if kind == ForeignStructureKind.open, let s = read(b, &at, depth: level + 1) {
                each = s.size
                alignment = s.alignment
                f.inner = [s]
            } else {
                return nil
            }
            f.offset = roundUp(out.size, alignment)
            f.bytes = start..<at
            guard count <= 1 << 24, each <= 1 << 24 else { return nil }
            out.size = f.offset + each * count
            guard out.size <= 1 << 24 else { return nil }
            out.alignment = max(out.alignment, alignment)
            out.fields.append(f)
        }
        guard at < b.count, !out.fields.isEmpty else { return nil }
        at += 1
        out.size = roundUp(out.size, out.alignment)
        return out
    }

    private static func roundUp(_ n: Int, _ a: Int) -> Int { (n + a - 1) / a * a }
}
