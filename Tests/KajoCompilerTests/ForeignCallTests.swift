// Calling C, part 1 (docs/modules/ffi-call.md): Kajo calls C functions of
// the tests' own C target (Tests/ForeignTestFunctions), handed to the VM as
// the library `kajo-test`, through the kernel image with a binding class
// `FT`. The values at their edges, the narrow results, sixteen arguments,
// exactly once, the copies, a stop that does not wait for a call (part 3), the table, every
// refusal's message. Broken variants are the switches of
// `ForeignTestSwitches`; the ones that damage memory run by hand
// (`KAJO_FOREIGN_BROKEN=heapPointerPassed`).

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// The binding class of the tests: one method per function of
/// `kajo_test_functions`, each with the types its C prototype has.
let foreignBindingSource = """
"The tests' bindings of Tests/ForeignTestFunctions (library kajo-test)."
Class {
\t#name : #FT,
\t#superclass : #Object,
\t#classVars : [
\t\t'Box'
\t]
}

{ #category : #lib }
FT class >> library [
\t<library: 'kajo-test'>
]

{ #category : #lib }
FT class >> box [
\t"Four slots the tests keep objects in between expressions."
\t^ Box ifNil: [Box := Array new: 4]
]

""" + [
    "add3: a <Int64> b: b <Int32> c: c <UInt8> ^<Int64>|kt_add3",
    "mix: x <Double> n: n <Int64> ^<Double>|kt_mix",
    "f32: x <Float32> ^<Float32>|kt_f32",
    "nine: a <Int64> b: b <Int64> c: c <Int64> d: d <Int64> e: e <Int64> f: f <Int64> g: g <Int64> h: h <Int64> i: i <Int64> ^<Int64>|kt_nine",
    "u64: a <UInt64> ^<UInt64>|kt_u64",
    "neg8 ^<Int8>|kt_neg8",
    "max8 ^<UInt8>|kt_max8",
    "str: n <Int32> ^<CString>|kt_str",
    "ptr: p <ExternalAddress> ^<ExternalAddress>|kt_ptr",
    "not: b <CBool> ^<CBool>|kt_not",
    "i8: v <Int8> ^<Int8>|kt_echo_i8",
    "i16: v <Int16> ^<Int16>|kt_echo_i16",
    "i32: v <Int32> ^<Int32>|kt_echo_i32",
    "i64: v <Int64> ^<Int64>|kt_echo_i64",
    "u8: v <UInt8> ^<UInt8>|kt_echo_u8",
    "u16: v <UInt16> ^<UInt16>|kt_echo_u16",
    "u32: v <UInt32> ^<UInt32>|kt_echo_u32",
    "u64echo: v <UInt64> ^<UInt64>|kt_echo_u64",
    "f32echo: v <Float32> ^<Float32>|kt_echo_f32",
    "f64: v <Double> ^<Double>|kt_echo_f64",
    "bool: v <CBool> ^<CBool>|kt_echo_bool",
    "strecho: s <CString> ^<CString>|kt_echo_str",
    "ptrecho: p <ExternalAddress> ^<ExternalAddress>|kt_echo_ptr",
    "strlen: s <CString> ^<UInt64>|kt_strlen",
    "sum: b <ByteArray> n: n <UInt32> ^<UInt64>|kt_sum",
    "addEach: b <InOutBytes> n: n <UInt32> d: d <UInt8> ^<Void>|kt_add_each",
    "s0: a0 <Int64> s1: a1 <Double> s2: a2 <Int32> s3: a3 <Double> s4: a4 <Int64> s5: a5 <Double> s6: a6 <UInt8> s7: a7 <Double> s8: a8 <Int64> s9: a9 <Double> s10: a10 <Int16> s11: a11 <Double> s12: a12 <Int64> s13: a13 <Double> s14: a14 <UInt32> s15: a15 <Double> ^<Double>|kt_sixteen",
    "count ^<UInt64>|kt_count",
    "countNow ^<UInt64>|kt_count_now",
    "countReset ^<Void>|kt_count_reset",
    "countLarge ^<UInt64>|kt_count_large",
    "countStr ^<CString>|kt_count_str",
    "fill: b <InOutBytes> n: n <UInt32> seed: s <UInt8> spin: k <UInt32> ^<UInt32>|kt_fill_check",
    "fill: a <InOutBytes> n: na <UInt32> seed: sa <UInt8> and: b <InOutBytes> n: nb <UInt32> seed: sb <UInt8> ^<UInt32>|kt_fill_check2",
    "check: b <ByteArray> n: n <UInt32> seed: s <UInt8> ^<UInt32>|kt_fill_check_in",
    "staticStr ^<CString>|kt_static_str",
    "badUtf8 ^<CString>|kt_bad_utf8",
    "nullStr ^<CString>|kt_null_str",
    "spin: ms <UInt32> ^<UInt64>|kt_spin_ms",
    "hold ^<Void>|kt_hold",
    "holdFill: b <InOutBytes> n: n <UInt32> seed: s <UInt8> hold: h <UInt32> ^<Void>|kt_hold_fill",
    "holdFillIn: b <ByteArray> n: n <UInt32> seed: s <UInt8> hold: h <UInt32> ^<Void>|kt_hold_fill",
    "holdFound ^<UInt32>|kt_hold_fill_found",
    "holdFoundAfter ^<UInt32>|kt_hold_fill_found_after",
    "holding ^<Int32>|kt_holding",
    "release ^<Void>|kt_release",
    "addEachRO: b <ByteArray> n: n <UInt32> d: d <UInt8> ^<Void>|kt_add_each",
    "lsum: b <ByteArray> n: n <Int64> ^<UInt64>|kt_count_sum|<length: #n of: #b>",
    "over: b <InOutBytes> n: n <UInt32> ^<Void>|kt_over",
    "under: b <InOutBytes> ^<Void>|kt_under",
    "writeRO: b <ByteArray> ^<Void>|kt_write_ro",
    "writeROString: s <CString> ^<Void>|kt_write_ro",
    "lsumInOut: b <InOutBytes> n: n <Int64> ^<UInt64>|kt_count_sum|<length: #n of: #b>",
    "holdAt: p <ExternalAddress> n: n <UInt32> seed: s <UInt8> hold: h <UInt32> ^<Void>|kt_hold_fill|<length: #n of: #p>",
    "lsumAt: b <ExternalAddress> n: n <Int64> ^<UInt64>|kt_count_sum|<length: #n of: #b>",
    "lcell32: b <ByteArray> n: n <InOutBytes> ^<UInt64>|kt_count_cell32|<length: #n of: #b>",
    "lcell64: b <ByteArray> n: n <InOutBytes> ^<UInt64>|kt_count_cell64|<length: #n of: #b>",
    "ltwo: a <ByteArray> na: na <UInt32> b: b <ByteArray> nb: nb <UInt32> ^<UInt64>|kt_count_two|<length: #na of: #a> <length: #nb of: #b>",
    "pipeOpen ^<Int32>|kt_pipe_open",
    "pipeRead ^<Int32>|kt_pipe_read",
    "pipeWrite: b <UInt8> ^<Int32>|kt_pipe_write",
    "pipeReaders ^<Int32>|kt_pipe_readers",
    "pipeClose ^<Void>|kt_pipe_close",
    "sleepUs: us <UInt32> ^<Void>|kt_sleep_us",
    "gate ^<Int32>|kt_gate",
    "missing ^<Void>|kt_no_such_function",
    // Calling C, part 4c (ForeignSpanTests): a span's bytes as C sees them.
    "fnv: b <ByteArray> n: n <UInt32> ^<UInt64>|kt_fnv",
    "fnvAt: b <ExternalAddress> n: n <UInt32> ^<UInt64>|kt_fnv",
    // Calling C, part 4c's follow-up (ForeignSpanSlotTests): five buffers.
    "add5: a <InOutBytes> b: b <InOutBytes> c: c <InOutBytes> d: d <InOutBytes> e: e <InOutBytes> n: n <UInt32> k: k <UInt8> hold: h <UInt32> ^<Void>|kt_add5",
    // Calling C, part 4c (ForeignErrnoTests): functions that set errno.
    "setErrno: e <Int32> ^<Int32>|kt_set_errno|<errno>",
    "setErrnoPlain: e <Int32> ^<Int32>|kt_set_errno",
    "errnoSeen ^<Int32>|kt_errno_seen|<errno>",
    "holdSetErrno: e <Int32> ^<Int32>|kt_hold_set_errno|<errno>",
    "errnoStr: e <Int32> ^<CString>|kt_errno_str|<errno>",
    "fillErrno: b <InOutBytes> n: n <UInt32> e: e <Int32> ^<Void>|kt_fill_errno|<errno>",
    "sumErrno: b <ByteArray> n: n <UInt32> e: e <Int32> ^<UInt64>|kt_sum_errno|<errno>",
    // Calling C, part 4d (ForeignMainWorkerTests): the calling thread.
    "threadId ^<UInt64>|kt_thread_id",
    "isMainThread ^<Int32>|kt_is_main_thread",
    "mainChecked: v <UInt64> ^<UInt64>|kt_main_checked",
    // Calling C, part 4d, revision 1 (ForeignMainThreadTests): bindings
    // marked <mainThread>.
    "mainThreadId ^<UInt64>|kt_thread_id|<mainThread>",
    "mainIsMain ^<Int32>|kt_is_main_thread|<mainThread>",
    "mainCheckedMarked: v <UInt64> ^<UInt64>|kt_main_checked|<mainThread>",
    "mainSetErrno: e <Int32> ^<Int32>|kt_set_errno|<errno> <mainThread>",
    "mainSum: b <ByteArray> n: n <UInt32> ^<UInt64>|kt_sum|<mainThread>",
    "mainLsum: b <ByteArray> n: n <Int64> ^<UInt64>|kt_count_sum|<length: #n of: #b> <mainThread>",
    "mainFnv: b <ByteArray> n: n <UInt32> ^<UInt64>|kt_fnv|<mainThread>",
    "mainHold ^<Void>|kt_hold|<mainThread>",
].map { line -> String in
    let parts = line.split(separator: "|")
    let more = parts.count > 2 ? "\n\t\(parts[2])" : ""
    return "{ #category : #calls }\nFT class >> \(parts[0]) [\n\t<cfunction: '\(parts[1])'>\(more)\n]\n\n"
}.joined()

/// The kernel image with `FT`, one build per test process.
let foreignImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + [("FT.class.st", Array(foreignBindingSource.utf8), nil),
                                                                   ("FTMain.class.st", Array(foreignMainSubclassSource.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

/// Calling C, part 4d: a subclass of FT whose override sends a marked
/// binding through `super`.
let foreignMainSubclassSource = """
Class {
\t#name : #FTMain,
\t#superclass : #FT
}

{ #category : #calls }
FTMain class >> mainCheckedMarked: v [
\t^ (super mainCheckedMarked: v) + 100
]
"""

/// `kajo_test_functions` as the library `kajo-test`.
let foreignTestLibrary: [String: UInt] = {
    var out: [String: UInt] = [:]
    let table = unsafe kajo_test_function_table()!
    var i = 0
    while let name = unsafe table[i].name {
        out[unsafe String(cString: name)] = unsafe UInt(bitPattern: table[i].function)
        i += 1
    }
    return out
}()

/// A shell over the foreign image with the engine and the test library.
func foreignShell(_ switches: ForeignTestSwitches = ForeignTestSwitches(), engine: Bool = true, refusal: String? = nil,
                  workers: Int = 2, stress: String = "", relocationStress: String = "", markingStress: String = "",
                  checking: Bool = false, report: (@Sendable (String) -> Void)? = nil, gc: String = "cm",
                  spareWorkers: Int = 8, keep: Int? = nil, verify: VerificationLevel? = nil,
                  sliceMs: Double? = nil) throws -> ShellVM {
    var o = Headless.Options()
    if let sliceMs { o.sliceMs = sliceMs }
    o.keepSavedImages = keep
    if let verify { o.verify = verify }
    o.heapMiB = 256
    o.workers = workers
    o.stress = stress
    o.relocationStress = relocationStress
    o.markingStress = markingStress
    o.gc = gc
    o.foreign = ForeignConfig(engine: engine ? KajoForeign.engine : nil, refusal: refusal, libraries: ["kajo-test": foreignTestLibrary],
                              switches: switches, checking: checking, report: report, spareWorkers: spareWorkers)
    let vm = try ShellVM(image: foreignImage, options: o, callbacks: TestShell().callbacks)
    vm.start()
    return vm
}

/// Evaluate `expr` and answer its printString, or "error: <messageText>".
func fev(_ vm: ShellVM, _ expr: String) throws -> String {
    let src = "[[\(expr)] value printString] on: Error do: [:e | 'error: ' , e messageText]"
    let r = try run(vm, "evaluate:", on: "Compiler", [.string(src)], main: false)
    guard case .string(let s)? = r else { return "no answer: \(String(describing: r))" }
    return s
}

/// Calling C, part 2: the suites that use the tests' C library's globals
/// (its call count, its hold, its counted frees) run one at a time, as one
/// serialized parent ("tests that take a resource of the whole process are
/// one serialized suite"): `ForeignCallTests`, `ExternalBytesFreeTests`
/// and part 2's `ForeignCopyNeededTests`, `ForeignDirectTests`,
/// `ForeignLengthTests`, `ForeignCheckTests` and `ForeignMemoryTests`.
@Suite(.serialized) enum ForeignCSuites {}

extension ForeignCSuites {
@Suite(.serialized)
struct ForeignCallTests {
    /// Part 1: the ten functions, from Kajo.
    @Test func theTenFunctionsAnswerAsC() throws {
        let vm = try foreignShell()
        defer { _ = vm.close() }
        let rows: [(String, String)] = [
            ("FT add3: 40 b: -3 c: 200", "\(kt_add3(40, -3, 200))"),
            ("FT mix: 2.25 n: 7", "\(kt_mix(2.25, 7))"),
            ("FT f32: 3.5", "\(Double(kt_f32(3.5)))"),
            ("FT nine: 1 b: 2 c: 3 d: 4 e: 5 f: 6 g: 7 h: 8 i: 9", "\(kt_nine(1, 2, 3, 4, 5, 6, 7, 8, 9))"),
            ("FT u64: 5", "\(kt_u64(5))"),
            ("FT neg8", "-1"),
            ("FT max8", "255"),
            ("FT str: 3", "'positive'"),
            ("(FT ptr: nil) printString", "'ExternalAddress 0x8'"),
            ("FT not: true", "false"),
        ]
        var bad: [String] = []
        for (e, want) in rows {
            let got = try fev(vm, e)
            if got != want { bad.append("\(e): \(got), C \(want)") }
        }
        print("foreign ten: \(rows.count - bad.count) of \(rows.count) right")
        #expect(bad.isEmpty, "\(bad)")
    }

    /// The values at their edges: each answer, or each refusal's message.
    @Test func eachValueAtItsEdges() throws {
        let vm = try foreignShell()
        defer { _ = vm.close() }
        func refused(_ arg: Int, _ fn: String, _ type: String, _ why: String) -> String {
            "error: argument \(arg) of \(fn) (\(type)): \(why)"
        }
        let rows: [(String, String)] = [
            ("FT i8: -128", "-128"), ("FT i8: 127", "127"), ("FT i8: 0", "0"), ("FT i8: -1", "-1"),
            ("FT i8: -129", refused(1, "kt_echo_i8", "Int8", "out of range")),
            ("FT i8: 128", refused(1, "kt_echo_i8", "Int8", "out of range")),
            ("FT i8: 'x'", refused(1, "kt_echo_i8", "Int8", "not an Integer")),
            ("FT i8: nil", refused(1, "kt_echo_i8", "Int8", "not an Integer")),
            ("FT i8: 1.0", refused(1, "kt_echo_i8", "Int8", "not an Integer")),
            ("FT u8: 255", "255"), ("FT u8: 0", "0"),
            ("FT u8: 256", refused(1, "kt_echo_u8", "UInt8", "out of range")),
            ("FT u8: -1", refused(1, "kt_echo_u8", "UInt8", "out of range")),
            ("FT i16: -32768", "-32768"), ("FT i16: 32767", "32767"),
            ("FT i16: 32768", refused(1, "kt_echo_i16", "Int16", "out of range")),
            ("FT u16: 65535", "65535"), ("FT u16: 65536", refused(1, "kt_echo_u16", "UInt16", "out of range")),
            ("FT i32: -2147483648", "-2147483648"), ("FT i32: 2147483647", "2147483647"),
            ("FT i32: 2147483648", refused(1, "kt_echo_i32", "Int32", "out of range")),
            ("FT i32: -2147483649", refused(1, "kt_echo_i32", "Int32", "out of range")),
            ("FT u32: 4294967295", "4294967295"), ("FT u32: 4294967296", refused(1, "kt_echo_u32", "UInt32", "out of range")),
            ("FT i64: -9223372036854775808", "-9223372036854775808"), ("FT i64: 9223372036854775807", "9223372036854775807"),
            ("FT i64: 4611686018427387904", "4611686018427387904"), ("FT i64: -4611686018427387905", "-4611686018427387905"),
            ("FT i64: 9223372036854775808", refused(1, "kt_echo_i64", "Int64", "out of range")),
            ("FT i64: -9223372036854775809", refused(1, "kt_echo_i64", "Int64", "out of range")),
            ("FT u64echo: 18446744073709551615", "18446744073709551615"), ("FT u64echo: 0", "0"),
            ("FT u64echo: 9223372036854775808", "9223372036854775808"),
            ("FT u64echo: 18446744073709551616", refused(1, "kt_echo_u64", "UInt64", "out of range")),
            ("FT u64echo: -1", refused(1, "kt_echo_u64", "UInt64", "negative")),
            ("(FT f64: 0.0 * -1.0) = 0.0", "true"), ("FT f64: 1.5", "1.5"), ("FT f64: 3", "3.0"),
            ("(FT f64: Float infinity) isInfinite", "true"),
            ("(FT f64: Float nan) isNaN", "true"),
            ("FT f64: 9007199254740993", refused(1, "kt_echo_f64", "Double", "an Integer that does not convert exactly")),
            ("FT f64: 'x'", refused(1, "kt_echo_f64", "Double", "not a Float")),
            ("FT f32echo: 0.5", "0.5"), ("FT f32echo: 16777216", "16777216.0"),
            ("FT f32echo: 16777217", refused(1, "kt_echo_f32", "Float32", "an Integer that does not convert exactly")),
            ("FT f32echo: 1.0e300", refused(1, "kt_echo_f32", "Float32", "out of range for Float32")),
            ("FT bool: true", "true"), ("FT bool: false", "false"),
            ("FT bool: 1", refused(1, "kt_echo_bool", "CBool", "not true or false")),
            ("FT strlen: 'abc'", "3"), ("FT strlen: ''", "0"), ("FT strlen: nil", "18446744073709551615"),
            ("FT strlen: 'a' , (String with: (Character value: 0)) , 'b'", refused(1, "kt_strlen", "CString", "a String with a NUL inside")),
            ("FT strlen: 3", refused(1, "kt_strlen", "CString", "not a String")),
            ("FT strecho: 'héllo'", "'héllo'"),
            ("FT sum: #[1 2 3] n: 3", "6"), ("FT sum: ByteArray new n: 0", "0"), ("FT sum: 'ab' n: 2", "195"),
            ("FT sum: nil n: 0", refused(1, "kt_sum", "ByteArray", "not a ByteArray or a String")),
            ("| b | b := #[1 2 3] copy. FT addEach: b n: 3 d: 10. b", "#[11 12 13]"),
            ("FT addEach: #[1 2 3] n: 3 d: 1", refused(1, "kt_add_each", "InOutBytes", "a read-only ByteArray")),
            ("FT addEach: 'abc' n: 3 d: 1", refused(1, "kt_add_each", "InOutBytes", "not a ByteArray")),
            ("FT staticStr", "'static'"), ("FT nullStr", "nil"), ("FT badUtf8", "'a\u{FFFD}b'"),
            ("FT neg8", "-1"), ("FT max8", "255"),
            ("FT ptrecho: 3", refused(1, "kt_echo_ptr", "ExternalAddress", "not an ExternalAddress")),
            // An object whose class's chain is walked to its end.
            ("FT ptrecho: #(1 2)", refused(1, "kt_echo_ptr", "ExternalAddress", "not an ExternalAddress")),
            ("FT ptrecho: Object new", refused(1, "kt_echo_ptr", "ExternalAddress", "not an ExternalAddress")),
            ("FT ptrecho: (ExternalAddress basicNew setAddress: 4096 stamp: 1)", refused(1, "kt_echo_ptr", "ExternalAddress", "an address of another launch, or freed")),
            ("FT missing", "error: no function 'kt_no_such_function' in the library 'kajo-test'"),
        ]
        var bad: [String] = []
        for (e, want) in rows {
            let got = try fev(vm, e)
            if got != want { bad.append("\(e) => \(got), want \(want)") }
        }
        _ = try fev(vm, "FT f64: 0.0 * -1.0")
        if kt_last_bits() != (-0.0).bitPattern { bad.append("-0.0 arrived as bits \(String(kt_last_bits(), radix: 16))") }
        print("foreign edges: \(rows.count - bad.count) of \(rows.count) right")
        #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
    }

    /// Sixteen arguments, integers and doubles mixed, arrive in order.
    @Test func sixteenArgumentsArriveInOrder() throws {
        let vm = try foreignShell()
        defer { _ = vm.close() }
        let got = try fev(vm, "FT s0: 1 s1: 2.5 s2: -3 s3: 4.5 s4: 5 s5: 6.5 s6: 7 s7: 8.5 s8: 9 s9: 10.5 s10: -11 s11: 12.5 s12: 13 s13: 14.5 s14: 15 s15: 16.5")
        let v: [Double] = [1, 2.5, -3, 4.5, 5, 6.5, 7, 8.5, 9, 10.5, -11, 12.5, 13, 14.5, 15, 16.5]
        let want = v.enumerated().reduce(0.0) { $0 + $1.element * Double($1.offset + 1) }
        let arrived = (0..<16).map { kt_sixteen_arrived(Int32($0)) }
        #expect(got == "\(want)" && arrived == v, "\(got) \(want) \(arrived)")
    }

    /// A seventeenth argument is refused when the method is compiled, in
    /// the same words by both compilers.
    @Test func aSeventeenthArgumentIsRefusedWhenCompiled() throws {
        let vm = try foreignShell()
        defer { _ = vm.close() }
        let pattern = (0..<17).map { "a\($0): x\($0) <Int8>" }.joined(separator: " ")
        let got = try fev(vm, "FT compile: '\(pattern) ^<Int8> <cfunction: ''kt_neg8''>' classified: #x")
        #expect(got.contains("a binding takes at most 16 arguments"), "\(got)")
    }

    /// The refusals of who may call: no engine, a refusal the host gave.
    @Test func aHostWithNoEngineOrARefusalSaysSo() throws {
        let none = try foreignShell(engine: false)
        let a = try fev(none, "Foreign whyNot")
        let b = try fev(none, "FT neg8")
        _ = none.close()
        let off = try foreignShell(refusal: "this kajo was started with --foreign off")
        let c = try fev(off, "FT neg8")
        _ = off.close()
        #expect(a == "'this host calls no C (it handed the VM no engine)'", "\(a)")
        #expect(b == "error: this host calls no C (it handed the VM no engine)", "\(b)")
        #expect(c == "error: this kajo was started with --foreign off", "\(c)")
    }

    /// Exactly once: a C function that counts its calls, sent a thousand
    /// times under the stress flags that stop, preempt and collect, with an
    /// answer that needs an allocation; the count is the number of sends.
    @Test(arguments: ["", "stop", "preempt", "scavenge"])
    func eachSendCallsOnce(stress: String) throws {
        let vm = try foreignShell(workers: 4, stress: stress)
        defer { _ = vm.close() }
        _ = try fev(vm, "FT countReset")
        // `every` (a collection at every allocation) is left out: the
        // compile of the expression alone outlasts the drive's bound; an
        // allocation that fails is the next test's switch.
        let k = 1000
        let got = try fev(vm, "| n | n := 0. 1 to: \(k) do: [:i | FT countLarge > 0 ifTrue: [n := n + 1]]. 1 to: \(k) do: [:i | FT countStr byteSize = 7 ifTrue: [n := n + 1]]. n")
        let count = try fev(vm, "FT countNow")
        print("foreign once stress=\(stress.isEmpty ? "none" : stress) sends=\(got) calls=\(count)")
        #expect(got == "\(2 * k)" && count == "\(2 * k)", "\(got) \(count)")
    }

    /// Once with no room for the answer: the call is made once and the
    /// Process ends out of memory; the broken variant (the primitive fails
    /// with no error, so the body calls again) calls twice.
    @Test(arguments: [false, true])
    func anAnswerTheHeapCannotHoldEndsTheProcessAfterOneCall(broken: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.answerFails = true
        sw.answerFailsSoftly = broken
        let vm = try foreignShell(sw)
        defer { _ = vm.close() }
        // Resolved first, so the send calls at once and, under the broken
        // variant, its body is not inside the retry guard of a first
        // resolution (Foreign class>>call:receiver:arguments:).
        #expect(try fev(vm, "Foreign primResolve: FT class >> #countStr library: (Foreign libraryOf: FT class >> #countStr) addressClass: ExternalAddress") == "true")
        kt_count_reset()
        let p = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("FT countStr")]))
        #expect(drive(vm) { vm.state(of: p) == .terminated })
        let failure = vm.failure(of: p)
        let answer = vm.result(of: p)
        vm.release(p)
        let calls = kt_count_now()
        print("foreign answer-fails broken=\(broken) calls=\(calls) failure=\(failure ?? "-") answer=\(String(describing: answer))")
        if broken {
            #expect(calls == 2, "the broken variant called \(calls) times")
        } else {
            #expect(calls == 1 && (failure ?? "").contains("outOfMemory"), "\(calls) \(failure ?? "-")")
        }
    }

    /// Calling C, part 3 turned this round: a stop does not wait for a
    /// call. The call is held in C (kt_hold) until the test releases it: a
    /// host stop requested meanwhile from another thread returns within
    /// 200 ms, and its record's time to safepoint is short (part 2's form,
    /// `aStopWaitsForACallAndNamesItsWorker`, asserted it did not return,
    /// and that its record named the calling worker with 200 ms or more).
    @Test func aStopDoesNotWaitForACall() throws {
        let vm = try foreignShell(workers: 2)
        defer { _ = vm.close() }
        let p = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("FT hold. (1 to: 2000) inject: 0 into: [:a :b | a + b]")]))
        let bound: Double = compilerTestsUnderThreadSanitizer ? 600 : 120
        let t0 = Date()
        while kt_holding() == 0 && Date().timeIntervalSince(t0) < bound {
            if vm.runTurn(budgetNs: 2_000_000).slices == 0 { usleep(500) }
        }
        printLargestMargin("foreign.stop.held", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
        try #require(kt_holding() == 1, "the call was not held within \(bound) s")
        let before = vm.vm.stops.count
        let done = DispatchSemaphore(value: 0)
        let th = Thread { vm.vm.inspect { _ in () }; done.signal() }
        th.start()
        let returnedWhileHeld = done.wait(timeout: .now() + 0.2) == .success
        kt_release()
        let returned = returnedWhileHeld || done.wait(timeout: .now() + bound) == .success
        #expect(drive(vm) { vm.state(of: p) == .terminated })
        vm.release(p)
        let stop = vm.vm.stops.dropFirst(before).max { $0.timeToSafepointNs < $1.timeToSafepointNs }
        print("foreign stop-waits returnedWhileHeld=\(returnedWhileHeld) returned=\(returned) slowest=\(stop?.slowest ?? -9) toSafepointMs=\(Double(stop?.timeToSafepointNs ?? 0) / 1e6)")
        #expect(returnedWhileHeld && returned, "the stop did not return while the call was held")
        #expect(stop.map { $0.timeToSafepointNs < 200_000_000 } ?? false)
    }

    /// The table: a binding replaced by another C name calls the new one.
    @Test func aBindingReplacedCallsItsNewFunction() throws {
        let vm = try foreignShell()
        defer { _ = vm.close() }
        let a = try fev(vm, "FT class compile: 'flip ^<Int8> <cfunction: ''kt_neg8''>' classified: #x. FT flip")
        let b = try fev(vm, "FT class compile: 'flip ^<UInt8> <cfunction: ''kt_max8''>' classified: #x. FT flip")
        #expect(a == "-1" && b == "255", "\(a) \(b)")
    }

    /// The table: a binding removed and collected, then new bindings
    /// compiled until one takes the freed entry. The table keeps the removed
    /// method alive (its pending root), so no new binding ever finds the old
    /// function; with the broken variant `keyNotRooted` the entry is freed,
    /// a new binding that takes it finds the old entry and calls the old
    /// function (kt_neg8's -1 where kt_max8's 255 is right).
    func reuseRound(broken: Bool) throws -> (stale: Int, tries: Int, dangling: Int) {
        var sw = ForeignTestSwitches()
        sw.keyNotRooted = broken
        let vm = try foreignShell(sw)
        defer { _ = vm.close() }
        let a = try fev(vm, "FT class compile: 'gone ^<Int8> <cfunction: ''kt_neg8''>' classified: #x. FT gone")
        #expect(a == "-1")
        _ = try fev(vm, "FT class removeSelector: #gone. Smalltalk primGarbageCollect. Smalltalk primGarbageCollect. 0")
        // The state the fault needs, held: a key of the table that names a
        // freed entry (none while the table keeps its methods alive).
        let keys = vm.vm.life.foreign.methodKeys
        let dangling = vm.vm.inspect { om in keys.filter { !om.isUsedReference(Oop(raw: $0)) }.count }
        var stale = 0, tries = 0
        for k in 1...200 {
            tries = k
            let got = try fev(vm, "FT class compile: 'g\(k) ^<UInt8> <cfunction: ''kt_max8''>' classified: #x. FT g\(k)")
            if got != "255" { stale += 1; break }
        }
        print("foreign reuse broken=\(broken) keys=\(keys.count) dangling=\(dangling) stale=\(stale) tries=\(tries)")
        return (stale, tries, dangling)
    }

    @Test func aRemovedBindingsEntryIsNeverFoundByAnother() throws {
        let bodyClock = BodyClock("ForeignCallTests.aRemovedBindingsEntryIsNeverFoundByAnother"); defer { bodyClock.end() }
        let r = try reuseRound(broken: false)
        #expect(r.stale == 0 && r.dangling == 0, "\(r)")
    }

    /// The broken variant: the table names a freed entry, which the next
    /// method to take it would find with the old function. That a new
    /// binding took it within 200 tries is printed, not asserted: entries
    /// are given out from a stash, and none was taken again in the runs so
    /// far (narrower than the brief's line, said in the doc).
    @Test func withTheKeyNotKeptAliveANewBindingFindsTheOldFunction() throws {
        let bodyClock = BodyClock("ForeignCallTests.withTheKeyNotKeptAliveANewBindingFindsTheOldFunction"); defer { bodyClock.end() }
        let r = try reuseRound(broken: true)
        #expect(r.dangling >= 1, "\(r)")
    }

    /// The copies: an InOutBytes buffer moved by young collections while
    /// several workers call: every byte right, back in the right object.
    @Test func theCopiesSurviveCollectionsDuringTheCall() throws {
        // By hand: KAJO_FOREIGN_BROKEN=heapPointerPassed passes the body's
        // address in the heap (it damages memory: never in a gate).
        var sw = ForeignTestSwitches()
        sw.heapPointerPassed = ProcessInfo.processInfo.environment["KAJO_FOREIGN_BROKEN"] == "heapPointerPassed"
        let vm = try foreignShell(sw, workers: 8, stress: "scavenge")
        defer { _ = vm.close() }
        let got = try fev(vm, """
        | done bad sem | bad := 0. done := 0. sem := Semaphore new.
        1 to: 8 do: [:k | [| b | 1 to: 10 do: [:r | b := ByteArray new: 1024. 1 to: b size do: [:i | b at: i put: (r + i - 1) \\\\ 256].
            bad := bad + (FT fill: b n: b size seed: r spin: 20000).
            1 to: b size do: [:i | (b at: i) = ((r + i) \\\\ 256) ifFalse: [bad := bad + 1]]]. sem signal] fork].
        8 timesRepeat: [sem wait]. bad
        """)
        print("foreign copies bad=\(got)")
        #expect(got == "0", "\(got)")
    }
}
}

/// Serving (ADR 0017, 8): a serving `kajo` calls no C unless started with
/// `--foreign on`; `evaluate` of a call says why, and with the flag answers.
@Suite(.serialized)
struct ForeignServeTests {
    func round(_ name: String, _ extra: [String]) throws -> String {
        var got = "-"
        let source = "[(LibZ crc32: 0 bytes: 'abc' length: 3) printString] on: ForeignError do: [:e | e messageText]"
        let r = try serveRound(name, image: kernelImage, extra: extra + ["--jit", "off"]) { c in
            let v = try c.request("evaluate", [("source", .string(source))], timeout: compilerTestsUnderThreadSanitizer ? 300 : 60)
            got = "\(v["value"].map { "\($0)" } ?? "\(v)")"
        }
        print("foreign serve \(name): \(got) exited=\(r.exited) status=\(r.status)")
        #expect(r.started && r.exited && r.status == 0)
        return got
    }

    @Test func aServingTargetCallsNoCWithoutTheFlag() throws {
        let got = try round("foreign-default", [])
        #expect(got.contains("a serving target calls no C unless it was started with --foreign on"), "\(got)")
    }

    @Test func withForeignOnAServingTargetCalls() throws {
        let got = try round("foreign-on", ["--foreign", "on"])
        #expect(got.contains("891568578"), "\(got)")
    }
}
