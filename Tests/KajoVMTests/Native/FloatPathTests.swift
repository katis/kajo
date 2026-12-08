import Foundation
import Testing
import KajoAOT
@testable import KajoVM

// Part 3 of the Release module, step 2 (docs/modules/cranelift-release-part-3.md,
// Tests): the lowering's inline SmallFloat path against the interpreter's
// (`smallFloatArith`) and the C producer's module, which has none.

private let sweepOps = ["add", "sub", "mul", "div", "lt", "gt", "le", "ge", "eq", "ne"]

/// The SmallFloat literals the float path is taken beside: zeros of both
/// signs, ones, the largest and the smallest SmallFloat magnitudes, values
/// whose products or quotients leave the SmallFloat range, a fraction.
let sweepLiterals: [Double] = {
    var v: [Double] = [0.0, -0.0, 1.0, -1.0, 0.5, 0.999, 0.25, 3.0, 1e-3, 123456.789, 1e30, -1e30, 1e76, -1e76, 1e-76, 2.0]
    v.append(Double(bitPattern: 0x6FFF_FFFF_FFFF_FFFF))   // the largest SmallFloat's neighbourhood (rotated exponent)
    v.append(Double(bitPattern: 0x1000_0000_0000_0001))   // the smallest normal SmallFloat's neighbourhood
    return v.filter { Oop(smallFloat: $0) != nil }
}()

/// The methods: `l<op>_<k>:` (the argument, then literal k, the operation:
/// the literal is a SmallFloat, so the lowering takes the float path with
/// the argument checked) and `c<op>:with:` (the second argument times 1.0,
/// a float-path operation, then the operation with both operands checked).
let sweepSource: String = {
    var s = ""
    for op in sweepOps {
        for (k, d) in sweepLiterals.enumerated() {
            s += "method UndefinedObject l\(op)_\(k): temps=0\n  push_temp 0\n  push_lit \(d)\n  \(op)\n  return_top\nend\n"
        }
        s += "method UndefinedObject c\(op):with: temps=0\n  push_temp 0\n  push_temp 1\n  push_lit 1.0\n  mul\n  \(op)\n  return_top\nend\n"
    }
    return s + runOf(" push_int 0\n return_top")
}()

private struct SweepRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// An operand: an immediate, or a double boxed into the image right before
/// the send that takes it (a boxed Float held across runs has no root).
enum SweepOperand { case oop(Oop), boxed(Double) }

func sweepOperandList() -> [SweepOperand] {
    var doubles = sweepLiterals + [1.5, -2.25, 7.0, 1e-30, 6.02e23, -0.001]
    var rng = SweepRandom(seed: 20261207)
    for _ in 0..<10 { doubles.append(Double(Int64.random(in: -1_000_000...1_000_000, using: &rng)) / 64.0) }
    for _ in 0..<6 {
        let d = Double(bitPattern: UInt64.random(in: 0...UInt64.max, using: &rng))
        if Oop(smallFloat: d) != nil { doubles.append(d) }
    }
    var out: [SweepOperand] = doubles.compactMap { Oop(smallFloat: $0) }.map { .oop($0) }
    out += [1e300, -1e300, 1e-300, Double.infinity, -Double.infinity, Double.nan, 1e78].map { .boxed($0) }
    let ints: [Int64] = [0, 1, -1, 3, -7, 1 << 53, (1 << 53) + 1, -(1 << 53) - 1, Oop.smallIntegerMax, Oop.smallIntegerMin, 1000]
    out += ints.map { .oop(Oop(smallInteger: $0)) }
    return out
}

func sweepDescribe(_ h: Harness, _ r: Result<Oop, VMError>) -> String {
    switch r {
    case .failure(let e): return "error \(e.kind)"
    case .success(let v):
        if v.isSmallFloat { return "sf \(v.smallFloatValue.bitPattern)" }
        if v.isSmallInteger { return "int \(v.smallIntegerValue)" }
        if v == h.image.trueObject { return "true" }
        if v == h.image.falseObject { return "false" }
        if v == h.image.nilObject { return "nil" }
        if let d = h.interpreter.machine.double(v) { return "boxed \(d.bitPattern)" }
        return "other \(v)"
    }
}

/// Every answer of the sweep under one engine: interpreted (nil), or with
/// a module of the given producer and options bound.
func sweepAnswers(_ producer: NativeProducer?, options: AOTOptions = NativeTest.options) throws -> [String] {
    let h = try Harness(sweepSource)
    defer { h.destroy() }
    if let producer {
        let m = producer == .cranelift ? try NativeTest.lowered(for: h.image, options: options)
            : try NativeTest.module(for: h.image, options: options, producer: .c)
        let r = h.interpreter.bind(native: m)
        #expect(r.refused == nil && r.bound == r.methods, "\(producer): \(r)")
    }
    let operands = sweepOperandList()
    func oop(_ o: SweepOperand) -> Oop {
        switch o { case .oop(let v): v; case .boxed(let d): h.interpreter.machine.boxFloat(d) }
    }
    var out: [String] = []
    for op in sweepOps {
        for k in sweepLiterals.indices {
            for x in operands {
                let a = oop(x)
                out.append("l\(op)_\(k) \(a): " + sweepDescribe(h, h.interpreter.run(on: h.stack, receiver: h.image.nilObject, selector: "l\(op)_\(k):", arguments: [a])))
            }
        }
        for x in operands {
            for y in operands {
                let a = oop(x), b = oop(y)
                out.append("c\(op) \(a) \(b): " + sweepDescribe(h, h.interpreter.run(on: h.stack, receiver: h.image.nilObject, selector: "c\(op):with:", arguments: [a, b])))
            }
        }
    }
    return out
}

/// The float sweep: every operation and comparison of the lowering's
/// SmallFloat path over the operand table, interpreted, under the C
/// producer and under the lowering: the same answer (the same immediate,
/// a boxed Float of the same bits, the same error) every time.
@Test func theLoweringsSmallFloatPathAnswersAsTheInterpreter() throws {
    let i = try sweepAnswers(nil)
    let c = try sweepAnswers(.c)
    let k = try sweepAnswers(.cranelift)
    let differ = zip(i, zip(c, k)).filter { $0.0 != $0.1.0 || $0.0 != $0.1.1 }.map { "\($0.0) | C \($0.1.0) | K \($0.1.1)" }
    print("float sweep: \(i.count) answers, \(differ.count) differ")
    #expect(i.count == c.count && i.count == k.count)
    #expect(differ.isEmpty, "\(differ.prefix(10).joined(separator: "\n"))")
}

/// Broken variant: a result encoded with no test that it fits. 1e76 times
/// the literal 1e30 is 1e106, past the SmallFloat range: the interpreter
/// and the C producer answer a boxed Float of its bits, the variant a
/// SmallFloat made of the wrong exponent.
@Test func aFloatResultEncodedWithoutItsFitTestAnswersWrong() throws {
    var o = NativeTest.options
    o.brokenLowerFloatNoFit = true
    let k = try #require(sweepLiterals.firstIndex(of: 1e30))
    let h = try Harness(sweepSource)
    defer { h.destroy() }
    #expect(h.interpreter.bind(native: try NativeTest.lowered(for: h.image, options: o)).refused == nil)
    let a = try #require(Oop(smallFloat: 1e76))
    let got = sweepDescribe(h, h.interpreter.run(on: h.stack, receiver: h.image.nilObject, selector: "lmul_\(k):", arguments: [a]))
    print("broken variant brokenLowerFloatNoFit: 1e76 * 1e30 answered \(got)")
    #expect(got != "boxed \((1e76 * 1e30).bitPattern)" && got.hasPrefix("sf "), "\(got)")
}

/// Broken variant: an operand decoded as a SmallFloat with no test of its
/// tag. The SmallInteger 3 plus the literal 1.0 is 4.0 in the interpreter;
/// the variant decodes 3's tagged word as a double's bits and answers
/// something else.
@Test func aFloatOperandDecodedWithoutItsTagTestAnswersWrong() throws {
    var o = NativeTest.options
    o.brokenLowerFloatNoTag = true
    let k = try #require(sweepLiterals.firstIndex(of: 1.0))
    let h = try Harness(sweepSource)
    defer { h.destroy() }
    #expect(h.interpreter.bind(native: try NativeTest.lowered(for: h.image, options: o)).refused == nil)
    let got = sweepDescribe(h, h.interpreter.run(on: h.stack, receiver: h.image.nilObject, selector: "ladd_\(k):",
                                                arguments: [Oop(smallInteger: 3)]))
    print("broken variant brokenLowerFloatNoTag: 3 + 1.0 answered \(got)")
    #expect(got != "sf \(4.0.bitPattern)", "\(got)")
}

/// The hot function after a special send with no inline path reloads the
/// operands below the top from the frame. `20 + (17 \\\\ 5)` is 22; the
/// broken variant of part 2 (every operand below the top reloaded as the
/// SmallInteger 7) is seen at the new entry too: 7 + 2.
@Test func theHotFunctionAfterASpecialSendReloadsItsOperands() throws {
    let src = """
    method UndefinedObject r: temps=0
      push_int 20
      push_temp 0
      push_int 5
      mod
      add
      return_top
    end
    """ + runOf(" push_int 0\n return_top")
    for broken in [false, true] {
        var o = NativeTest.options
        o.brokenLowerWrongReload = broken
        let h = try Harness(src)
        defer { h.destroy() }
        #expect(h.interpreter.bind(native: try NativeTest.lowered(for: h.image, options: o)).refused == nil)
        let v = try h.value("r:", [17])
        #expect(v == (broken ? 9 : 22), "broken \(broken): \(v)")
    }
}

/// The size part, step 0 (docs/modules/cranelift-release-size.md): the
/// lowering's inline float path counts its answers in the worker's
/// `nativeFloatAnswers`, so that a run says which engine answered. The
/// floats kernel's step (`x * 0.999 + (i * 0.25)`) a thousand times:
/// interpreted, under the C producer and under the lowering with
/// `--no-float-path`, the VM's special send answers all 3000 operations;
/// under the lowering the inline path answers all of them and the VM none.
@Test func theInlineFloatPathCountsItsAnswers() throws {
    let src = """
    method UndefinedObject floats: temps=2
      push_lit 1.0
      store_temp 1
      push_int 0
      store_temp 2
    loop:
      push_temp 2
      push_temp 0
      lt
      jump_if_false done
      push_temp 1
      push_lit 0.999
      mul
      push_temp 2
      push_lit 0.25
      mul
      add
      store_temp 1
      push_temp 2
      push_int 1
      add
      store_temp 2
      jump loop
    done:
      push_temp 1
      return_top
    end
    """ + runOf(" push_int 0\n return_top")
    let n: Int64 = 1000
    var answers: [String] = []
    for (name, producer, floatPath) in [("interpreted", nil, true), ("C", NativeProducer.c, true),
                                        ("lowered --no-float-path", .cranelift, false), ("lowered", .cranelift, true)] as [(String, NativeProducer?, Bool)] {
        let h = try Harness(src)
        defer { h.destroy() }
        if let producer {
            var o = NativeTest.options
            o.lowerFloatPath = floatPath
            let m = producer == .cranelift ? try NativeTest.lowered(for: h.image, options: o)
                : try NativeTest.module(for: h.image, options: o, producer: .c)
            let r = h.interpreter.bind(native: m)
            #expect(r.refused == nil && r.bound == r.methods, "\(name): \(r)")
        }
        let v = try h.run("floats:", [n]).get()
        answers.append(sweepDescribe(h, .success(v)))
        let f = h.interpreter.floatPath
        // Under the lowering's harness the Harness binds a lowered module
        // itself, so "interpreted" is the harness's engine there.
        let harnessInline = nativeHarness && NativeTest.producer == .cranelift && NativeTest.options.lowerFloatPath
        let inline = producer == nil ? harnessInline : producer == .cranelift && floatPath
        print("float-path count \(name): smallFloatAnswers=\(f.smallFloatAnswers) nativeFloatAnswers=\(f.nativeFloatAnswers) answer=\(answers.last!)")
        #expect(f.smallFloatAnswers == (inline ? 0 : UInt64(3 * n)), "\(name)")
        #expect(f.nativeFloatAnswers == (inline ? UInt64(3 * n) : 0), "\(name)")
    }
    #expect(Set(answers).count == 1, "\(answers)")
}
