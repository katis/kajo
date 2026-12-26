import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoVM

// Calling C, part 1, part 1 (docs/modules/ffi-call.md): libffi in the
// package. The engine a host hands the VM (KajoForeign over CFFI) calls ten
// functions of the tests' C target from Swift, with no VM: the experiment's
// ten as far as part 1 went (no variadic function; structures are
// `ForeignStructureSeamTests`), on
// the Mac and on Linux.

/// A function of `kajo_test_functions` by name.
private func function(_ name: String) throws -> UnsafeRawPointer {
    let table = try #require(unsafe kajo_test_function_table())
    var i = 0
    while let n = unsafe table[i].name {
        if unsafe String(cString: n) == name { return try #require(unsafe UnsafeRawPointer(table[i].function)) }
        i += 1
    }
    throw ForeignEngineTestError.missing(name)
}

private enum ForeignEngineTestError: Error { case missing(String), unprepared(String) }

/// Call `name` with `args` (each 8-byte word) of `kinds`, answering the
/// 8-byte result.
private func call(_ name: String, _ kinds: [ForeignKind], _ result: ForeignKind, _ args: [UInt64]) throws -> UInt64 {
    let e = KajoForeign.engine
    guard let sig = unsafe e.prepare(kinds.map(\.rawValue), [result.rawValue], []) else { throw ForeignEngineTestError.unprepared(name) }
    defer { unsafe e.release(sig) }
    let f = try function(name)
    var words = args
    var out: UInt64 = 0
    words.withUnsafeMutableBufferPointer { w in
        var ptrs: [UnsafeMutableRawPointer?] = (0..<w.count).map { unsafe UnsafeMutableRawPointer(w.baseAddress! + $0) }
        ptrs.withUnsafeMutableBufferPointer { p in unsafe e.call(sig, f, &out, p.baseAddress!) }
    }
    return out
}

@Suite struct ForeignEngineTests {
    @Test func tenFunctionsThroughTheEngineAnswerAsCalledDirectly() throws {
        var bad: [String] = []
        func check(_ what: String, _ got: Bool) { if !got { bad.append(what) } }
        check("add3", Int64(bitPattern: try call("kt_add3", [.sint64, .sint32, .uint8], .sint64,
                                                [40, UInt64(bitPattern: -3), 200])) == kt_add3(40, -3, 200))
        check("mix", Double(bitPattern: try call("kt_mix", [.double, .sint64], .double, [(2.25).bitPattern, 7])) == kt_mix(2.25, 7))
        check("f32", Float(bitPattern: UInt32(truncatingIfNeeded: try call("kt_f32", [.float], .float,
                                                                             [UInt64(Float(3.5).bitPattern)]))) == kt_f32(3.5))
        check("nine", Int64(bitPattern: try call("kt_nine", Array(repeating: .sint64, count: 9), .sint64, (1...9).map { UInt64($0) }))
              == kt_nine(1, 2, 3, 4, 5, 6, 7, 8, 9))
        check("u64", try call("kt_u64", [.uint64], .uint64, [5]) == kt_u64(5))
        check("neg8", Int8(truncatingIfNeeded: try call("kt_neg8", [], .sint8, [])) == -1)
        check("max8", UInt8(truncatingIfNeeded: try call("kt_max8", [], .uint8, [])) == 255)
        let s = try call("kt_str", [.sint32], .pointer, [3])
        check("str", unsafe String(cString: try #require(UnsafePointer<CChar>(bitPattern: UInt(s)))) == "positive")
        check("ptr", try call("kt_ptr", [.pointer], .pointer, [4096]) == 4104)
        check("not", UInt8(truncatingIfNeeded: try call("kt_not", [.uint8], .uint8, [1])) == 0)
        print("foreign engine: \(10 - bad.count) of 10 right")
        #expect(bad.isEmpty, "\(bad)")
    }

    /// A signature past sixteen arguments, or of an unknown kind, is not
    /// prepared.
    @Test func aSignaturePastSixteenOrOfNoKindIsRefused() {
        let e = KajoForeign.engine
        #expect(unsafe e.prepare(Array(repeating: ForeignKind.sint64.rawValue, count: 17), [ForeignKind.void.rawValue], []) == nil)
        #expect(unsafe e.prepare([99], [ForeignKind.void.rawValue], []) == nil)
        #expect(unsafe e.prepare([ForeignKind.void.rawValue], [ForeignKind.void.rawValue], []) == nil)
        let ok = unsafe e.prepare(Array(repeating: ForeignKind.sint64.rawValue, count: 16), [ForeignKind.void.rawValue], [])
        #expect(ok != nil)
        if let ok { unsafe e.release(ok) }
    }
}
