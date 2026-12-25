// Calling C, structures: the experiment, piece 1. Each structure through the
// seam's bytes and libffi against the same function called from C.
import StructureTrial

private func call(_ fn: UnsafeMutableRawPointer?, _ args: [UInt8], _ result: [UInt8], _ values: [UnsafeMutableRawPointer?],
                  into out: UnsafeMutableRawPointer) -> Bool {
    guard let sig = trial_prepare(args, args.count, result, result.count) else { return false }
    defer { trial_release(sig) }
    var v = values
    trial_call(sig, fn, out, &v)
    return true
}

/// One shape of `c` through the seam, its structure told as `kinds`; nil
/// when the seam refuses it or the caller's bytes changed.
private func through(_ c: trial_case, _ kinds: [UInt8], _ shape: Int, _ seed: UInt64) -> UInt64? {
    // 64 bytes behind each structure hold a pattern that must stay.
    let room = c.size + 64
    let s = UnsafeMutableRawPointer.allocate(byteCount: room, alignment: 16), t = UnsafeMutableRawPointer.allocate(byteCount: room, alignment: 16)
    let out = UnsafeMutableRawPointer.allocate(byteCount: room, alignment: 16)
    defer { s.deallocate(); t.deallocate(); out.deallocate() }
    for p in [s, t, out] { p.initializeMemory(as: UInt8.self, repeating: 0xA7, count: room) }
    c.fill(s, seed)
    c.fill(t, seed &+ 1)
    let before = (0..<c.size).map { s.load(fromByteOffset: $0, as: UInt8.self) }
    let fn = [c.functions.0, c.functions.1, c.functions.2, c.functions.3, c.functions.4][shape]
    var word = seed, a = Int32(truncatingIfNeeded: seed), d = Double(seed) / 7, b = Int8(truncatingIfNeeded: seed)
    var ints: [Int64] = [1, -2, 3, -4, 5, -6, Int64(bitPattern: seed)], floats = [0.5, -1.5, 2.5, -3.5, 4.5, -5.5, Double(seed) / 7]
    let ok: Bool = withUnsafeMutablePointer(to: &word) { pw in
        withUnsafeMutablePointer(to: &a) { pa in withUnsafeMutablePointer(to: &d) { pd in withUnsafeMutablePointer(to: &b) { pb in
            ints.withUnsafeMutableBufferPointer { pi in floats.withUnsafeMutableBufferPointer { pf in
                switch shape {
                case 0, 4: return call(fn, kinds, [8], [s], into: out)
                case 1: return call(fn, [8], kinds, [.init(pw)], into: out)
                case 2: return call(fn, [5] + kinds + [10] + kinds + [1], kinds, [.init(pa), s, .init(pd), t, .init(pb)], into: out)
                default:
                    let v: [UnsafeMutableRawPointer?] = (0..<7).map { .init(pi.baseAddress! + $0) } + (0..<7).map { .init(pf.baseAddress! + $0) } + [s, .init(pa)]
                    return call(fn, [UInt8](repeating: 7, count: 7) + [UInt8](repeating: 10, count: 7) + kinds + [5], [8], v, into: out)
                }
            } }
        } } }
    }
    guard ok, before == (0..<c.size).map({ s.load(fromByteOffset: $0, as: UInt8.self) }) else { return nil }
    let isStructure = shape == 1 || shape == 2
    let end = isStructure ? max(c.size, 8) : 8
    for i in end..<max(end, room) where out.load(fromByteOffset: i, as: UInt8.self) != 0xA7 { return nil }
    return isStructure ? c.fold(out) : out.load(as: UInt64.self)
}

private let shapes = ["in", "out", "through", "late", "changes"]

/// Every line of the trial, the last one `structures right=N of=M ...`.
func structureTrialLines() -> [String] {
    var lines: [String] = [], right = 0, all = 0, layouts = 0
    var n: Int32 = 0
    let cases = trial_cases(&n)!
    for i in 0..<Int(n) {
        let c = cases[i]
        let kinds = [UInt8](UnsafeBufferPointer(start: c.kinds, count: c.kinds_bytes))
        var said: [String] = []
        for shape in 0..<5 {
            all += 1
            // Ten seeds a shape.
            let good = (0..<10).allSatisfy { k in
                let seed = UInt64(k) &* 0x1234_5678_9ABC_DEF1 &+ 77
                return through(c, kinds, shape, seed) == c.direct(Int32(shape), seed)
            }
            if good { right += 1 }
            said.append("\(shapes[shape])=\(good ? "right" : "WRONG")")
        }
        // The size three ways: C's, the kinds' layout, libffi's own.
        let l = Layout(kinds: kinds)
        let sig = trial_prepare(kinds, kinds.count, [0], 1)
        let same = l?.size == c.size && l?.alignment == c.alignment && sig != nil && trial_size(sig, 0) == c.size && trial_alignment(sig, 0) == c.alignment
        if same { layouts += 1 }
        lines.append("\(String(cString: c.name)) size=\(c.size) kinds=\(c.kinds_bytes)B signature=\(sig == nil ? 0 : trial_memory(sig))B \(said.joined(separator: " ")) layout=\(same ? "same" : "DIFFERS")")
        trial_release(sig)
    }

    // The C library's own: div and ldiv.
    var i32: [Int32] = [0, 0], a: Int32 = -17, b: Int32 = 5, got32: [Int32] = [0, 0]
    trial_direct_div(a, b, &i32)
    _ = call(trial_div(), [5, 5], [12, 5, 5, 13], [.init(&a), .init(&b)], into: &got32)
    var i64: [Int64] = [0, 0], x: Int64 = -1_000_000_000_007, y: Int64 = 10, got64: [Int64] = [0, 0]
    trial_direct_ldiv(Int(x), Int(y), &i64)
    _ = call(trial_ldiv(), [7, 7], [12, 7, 7, 13], [.init(&x), .init(&y)], into: &got64)
    all += 2
    right += (got32 == i32 ? 1 : 0) + (got64 == i64 ? 1 : 0)
    lines.append("div(-17, 5)=\(got32) from C \(i32); ldiv(-1000000000007, 10)=\(got64) from C \(i64)")

    // Told wrongly, a structure must read wrong: the comparison can see it.
    func named(_ s: String) -> trial_case { (0..<Int(n)).map { cases[$0] }.first { String(cString: $0.name) == s }! }
    var broken: [String] = []
    for (name, what, kinds) in [("f64x2", "doubles-as-Int64", [12, 7, 7, 13] as [UInt8]), ("i64x2", "Int64-as-doubles", [12, 10, 10, 13]),
                                ("f32_i32", "both-as-Float32", [12, 9, 9, 13]), ("nested_tail", "flattened", [12, 7, 1, 1, 13]),
                                ("rect", "flattened", [12, 10, 10, 10, 10, 13]), ("nested_small", "flattened", [12, 1, 3, 1, 5, 13])] {
        let c = named(name)
        // Another size is another way of passing it (a pointer, past 16
        // bytes): the call reads a number as an address and the process
        // ends (tried, 2026-12-25), so it is said and not called.
        let size = Layout(kinds: kinds)!.size
        guard size == c.size else {
            broken.append("\(name)/\(what): \(size) bytes where C has \(c.size), not called")
            continue
        }
        let wrong = (0..<5).filter { through(c, kinds, $0, 77) != c.direct(Int32($0), 77) }.map { shapes[$0] }
        broken.append("\(name)/\(what): \(wrong.isEmpty ? "still right" : "wrong in " + wrong.joined(separator: ","))")
    }
    lines += broken.map { "told wrongly " + $0 }

    // Bytes that are no kind are refused before libffi sees them.
    let bad: [(String, [UInt8])] = [
        ("no END", [12, 5]), ("empty", [12, 13]), ("void field", [12, 0, 13]), ("END alone", [13]), ("array alone", [14, 2, 0, 5]),
        ("array of 0", [12, 14, 0, 0, 5, 13]), ("array cut", [12, 14, 2]), ("array with no element", [12, 14, 2, 0, 13]),
        ("kind 15", [15]), ("kind 15 inside", [12, 15, 13]), ("nine deep", [UInt8](repeating: 12, count: 9) + [5] + [UInt8](repeating: 13, count: 9)),
        ("array past the limit", [12, 14, 255, 255, 5, 13]), ("arrays multiplied", [12, 14, 0, 16, 14, 0, 16, 5, 13]),
        ("17 arguments", [UInt8](repeating: 5, count: 17)), ("void argument", [0]),
    ]
    let refused = bad.filter { trial_prepare($0.1, $0.1.count, [0], 1) == nil }
    lines.append("refused \(refused.count) of \(bad.count)\(refused.count == bad.count ? "" : " NOT " + bad.filter { b in !refused.contains { $0.0 == b.0 } }.map(\.0).joined(separator: ","))")
    lines.append("structures right=\(right) of=\(all) layouts=\(layouts) of=\(n) refused=\(refused.count) of=\(bad.count)")
    return lines
}

/// Random bytes given to the seam (under the address sanitizer): it answers
/// a signature exactly when the layout reader can read them, or a limit stops it.
func seamRandomBytes(_ rounds: Int) -> String {
    var g = SystemRandomNumberGenerator(), made = 0, disagree = 0
    for _ in 0..<rounds {
        let k = [12] + (0..<Int.random(in: 0...14, using: &g)).map { _ in UInt8([1, 5, 7, 9, 10, 12, 13, 13, 13, 14, 2, 0, 15].randomElement(using: &g)!) }
        let sig = trial_prepare(k, k.count, [0], 1)
        if let sig {
            made += 1
            if trial_nargs(sig) == 1, let l = Layout(kinds: k), l.size != trial_size(sig, 0) || l.alignment != trial_alignment(sig, 0) { disagree += 1 }
            if trial_nargs(sig) == 1, Layout(kinds: k) == nil { disagree += 1 }
            trial_release(sig)
        }
    }
    return "random rounds=\(rounds) prepared=\(made) disagreeing=\(disagree)"
}
