// Calling C, structures: the experiment. A structure's layout from its kind's
// bytes (trial_seam.h), by C's rule: each field at the next multiple of its
// alignment, the size a multiple of the largest. No structure is known here
// but by its kinds. Throwaway.

struct Layout: Equatable {
    var size = 0
    var alignment = 1
    /// The structure's own fields: where each lies and how big it is.
    var fields: [(offset: Int, size: Int)] = []
    /// Every number inside it, nested ones and an array's elements too.
    var leaves: [(offset: Int, kind: UInt8)] = []

    static func == (a: Layout, b: Layout) -> Bool {
        a.size == b.size && a.alignment == b.alignment && a.fields.map(\.offset) == b.fields.map(\.offset)
            && a.leaves.map(\.offset) == b.leaves.map(\.offset)
    }

    /// The layout of a kind (a structure's, or a scalar's), nil when the
    /// bytes are not one whole kind.
    init?(kinds: [UInt8]) {
        var at = 0
        guard let l = Layout.read(kinds, &at), at == kinds.count else { return nil }
        self = l
    }
    private init() {}

    static func scalarSize(_ kind: UInt8) -> Int? {
        switch kind {
        case 1, 2: 1
        case 3, 4: 2
        case 5, 6, 9: 4
        case 7, 8, 10, 11: 8
        default: nil
        }
    }

    private static func read(_ k: [UInt8], _ at: inout Int) -> Layout? {
        guard at < k.count else { return nil }
        let kind = k[at]
        at += 1
        var out = Layout()
        if let n = scalarSize(kind) {
            out.size = n
            out.alignment = n
            out.leaves = [(0, kind)]
            return out
        }
        switch kind {
        case 12:
            while at < k.count, k[at] != 13 {
                guard let f = read(k, &at) else { return nil }
                let o = (out.size + f.alignment - 1) / f.alignment * f.alignment
                out.fields.append((o, f.size))
                out.leaves += f.leaves.map { (o + $0.offset, $0.kind) }
                out.size = o + f.size
                out.alignment = max(out.alignment, f.alignment)
            }
            guard at < k.count, !out.fields.isEmpty else { return nil }
            at += 1
            out.size = (out.size + out.alignment - 1) / out.alignment * out.alignment
            return out
        case 14:
            guard at + 2 <= k.count else { return nil }
            let n = Int(k[at]) | Int(k[at + 1]) << 8
            at += 2
            guard n > 0, let e = read(k, &at) else { return nil }
            out.size = n * e.size
            out.alignment = e.alignment
            for i in 0..<n { out.leaves += e.leaves.map { (i * e.size + $0.offset, $0.kind) } }
            return out
        default: return nil
        }
    }
}
