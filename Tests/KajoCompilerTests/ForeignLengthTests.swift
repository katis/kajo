// Calling C, part 2, part 4 (docs/modules/ffi-buffers.md): a binding says
// which argument is the length of which buffer (`<length: #n of: #buf>`),
// and the primitive checks before the call that 0 <= n <= the buffer's
// bytes. Each refusal is a ForeignError and the C function is not called
// (counted in C, `kt_count_now`). The edges: one past, equal, zero,
// negative, a LargeInteger; a cell of 4 bytes and of 8 (C's own integer,
// zlib's way), one of 5; an `InOutBytes` buffer; two buffers with two
// lengths; through 176 and through super. Both compilers refuse each wrong
// form in the same words.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// One call: its answer or `error: <reason>`, and the C calls it made.
private func lengthCall(_ vm: ShellVM, _ expr: String) throws -> (String, UInt64) {
    kt_count_reset()
    let r = try fev(vm, "| b c | b := ByteArray new: 10. 1 to: 10 do: [:i | b at: i put: i]. \(expr)")
    return (r, kt_count_now())
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignLengthTests {
    @Test func aLengthIsCheckedBeforeTheCallAndARefusalCallsNothing() throws {
        let vm = try followupShell()
        defer { _ = vm.close() }
        // [expression, the answer or a piece of the refusal, calls]
        let cases: [(String, String, UInt64)] = [
            ("FT lsum: b n: 10", "55", 1),
            ("FT lsum: b n: 11", "11 bytes where the buffer holds 10", 0),
            ("FT lsum: b n: 0", "0", 1),
            ("FT lsum: b n: -1", "a negative length", 0),
            ("FT lsum: b n: (1 bitShift: 62)", "4611686018427387904 bytes where the buffer holds 10", 0),
            ("FT lsum: b n: (1 bitShift: 70)", "out of range", 0),
            ("FT lsum: b n: 10. FT lsum: b n: 11", "11 bytes where", 1),
            ("FT lsumInOut: b n: 10", "55", 1),
            ("FT lsumInOut: b n: 11", "11 bytes where the buffer holds 10", 0),
            ("c := ByteArray new: 4. c at: 1 put: 10. FT lcell32: b n: c", "55", 1),
            ("c := ByteArray new: 4. c at: 1 put: 11. FT lcell32: b n: c", "11 bytes where the buffer holds 10", 0),
            ("c := ByteArray new: 8. c at: 1 put: 10. FT lcell64: b n: c", "55", 1),
            ("c := ByteArray new: 8. c at: 2 put: 1. FT lcell64: b n: c", "256 bytes where the buffer holds 10", 0),
            ("c := ByteArray new: 8. c at: 8 put: 255. FT lcell64: b n: c", "more than any buffer holds", 0),
            ("c := ByteArray new: 5. c at: 1 put: 3. FT lcell32: b n: c", "a cell of 5 bytes", 0),
            ("FT ltwo: b na: 10 b: (b copyFrom: 1 to: 5) nb: 5", "70", 1),
            ("FT ltwo: b na: 10 b: (b copyFrom: 1 to: 5) nb: 6", "argument 4 of kt_count_two (the length of argument 3): 6 bytes where the buffer holds 5", 0),
            ("FT ltwo: b na: 11 b: (b copyFrom: 1 to: 5) nb: 5", "argument 2 of kt_count_two (the length of argument 1): 11 bytes", 0),
            ("FT lsum: b n: 10. Foreign primCall: FT class >> #lsum:n: arguments: {b. 11}", "11 bytes where the buffer holds 10", 1),
            ("Foreign primCall: FT class >> #lsum:n: arguments: {b. 10}", "55", 1),
            ("FTSub lsum: b n: 11", "11 bytes where the buffer holds 10", 0),
            ("FTSub lsum: b n: 10", "55", 1),
        ]
        var bad: [String] = []
        for (expr, want, calls) in cases {
            let (got, n) = try lengthCall(vm, expr)
            let ok = (want.first?.isNumber == true && !want.contains(" ") ? got == want : got.contains(want)) && n == calls
            print("foreign length expr=\(expr) got=\(got) calls=\(n)")
            if !ok { bad.append("\(expr) => \(got), \(n) calls (want \(want), \(calls))") }
        }
        #expect(bad.isEmpty, "\(bad)")
    }

    /// The length C reads is the length that was checked: a cell that other
    /// Processes write while it is passed (10, and 11 for a buffer of 10)
    /// reaches C with 10 or not at all. Before the main session's fix the
    /// cell was copied for C and then read again from the heap for the
    /// check, so C was called with 11 (the count is C's own, `kt_cell_past`,
    /// and it reads nothing then).
    @Test func theLengthThatIsCheckedIsTheOneCReads() throws {
        let bodyClock = BodyClock("ForeignLengthTests.theLengthThatIsCheckedIsTheOneCReads"); defer { bodyClock.end() }
        let vm = try followupShell(workers: 4)
        defer { _ = vm.close() }
        kt_cell_limit(10)
        // Until both answers were seen this often, so the writers ran
        // beside the calls however the cores are shared. The time is not
        // part of it: a refusal is about 1 ms in a debug build (20 000 of
        // them were 21 s alone and past a 30 s clock beside twelve loops),
        // and the wait's bound is for a hang.
        let each = 2_000
        let r = try fevLong(vm, """
        | b c stop refused called sem calls | b := ByteArray new: 10. 1 to: 10 do: [:i | b at: i put: i]. c := ByteArray new: 4. c at: 1 put: 10.
        FT lcell32: b n: c. stop := false. refused := 0. called := 0. sem := Semaphore new. calls := 0.
        1 to: 2 do: [:k | [[stop] whileFalse: [c at: 1 put: 11. c at: 1 put: 10]. sem signal] fork].
        [(called < \(each) or: [refused < \(each)]) and: [calls < \(each * 200)]] whileTrue: [calls := calls + 1.
            [FT lcell32: b n: c. called := called + 1] on: ForeignError do: [:e | refused := refused + 1]].
        stop := true. sem wait. sem wait. called printString , ' ' , refused printString
        """, margin: "foreign.lengthRace")
        let past = kt_cell_past()
        print("foreign length race called-refused=\(r) past=\(past)")
        #expect(past == 0, "C was called \(past) times with a length past the buffer (\(r))")
        let parts = r.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        #expect(parts.count == 2 && parts[0] >= each && parts[1] >= each, "the writers were not seen: \(r)")
    }

    /// The broken variant `lengthsNotChecked`: a length past its buffer
    /// reaches C (counted there; the test's C function reads a copy with
    /// room past the bytes, so nothing is damaged at these sizes).
    @Test func withTheLengthsNotCheckedCIsCalledPastTheBuffer() throws {
        var sw = ForeignTestSwitches()
        sw.lengthsNotChecked = true
        let vm = try foreignShell(sw)
        defer { _ = vm.close() }
        _ = try lengthCall(vm, "FT lsum: b n: 10")
        let (got, calls) = try lengthCall(vm, "FT lsum: b n: 11")
        print("foreign length broken got=\(got) calls=\(calls)")
        #expect(calls == 1 && !got.contains("error"), "\(got), \(calls) calls")
    }

    /// Both compilers refuse each wrong form of the pragma, and in the
    /// same words; the corpus compares what they accept.
    @Test func bothCompilersRefuseAWrongLengthInTheSameWords() throws {
        let sources: [(String, String)] = [
            ("f ^<Void> <cfunction: 'f' length: 3>", "cfunction: is a pragma of its own"),
            ("f <cfunction: 'f' lengths: #(1 2)> ^ 1", "cfunction: is a pragma of its own"),
            ("f <length: #n of: #b> ^ 1", "length:of: belongs to a binding"),
            ("f: b <ByteArray> n: n <UInt32> ^<Void> <cfunction: 'f'> <length: 'n' of: #b>", "length:of: takes two argument names as Symbols"),
            ("f: b <ByteArray> n: n <UInt32> ^<Void> <cfunction: 'f'> <length: #m of: #b>", "length:of: names arguments of the binding"),
            ("f: b <ByteArray> n: n <UInt32> ^<Void> <cfunction: 'f'> <length: #b of: #b>", "length:of: names two arguments"),
            ("f: b <CString> n: n <UInt32> ^<Void> <cfunction: 'f'> <length: #n of: #b>",
             "length:of:'s buffer is a ByteArray, an InOutBytes or an ExternalAddress"),
            ("f: b <ByteArray> n: n <Double> ^<Void> <cfunction: 'f'> <length: #n of: #b>", "length:of:'s length is an integer type or an InOutBytes"),
            ("f: b <ByteArray> n: n <UInt32> m: m <UInt32> ^<Void> <cfunction: 'f'> <length: #n of: #b> <length: #m of: #b>",
             "a buffer has one length"),
        ]
        let vm = try foreignShell()
        defer { _ = vm.close() }
        var bad: [String] = []
        for (src, want) in sources {
            var swiftWords = "accepted"
            do { _ = try compileMethod(Array(src.utf8), file: "length", in: CompilerAgreement.context(classNames: [])) }
            catch { swiftWords = "\(error)" }
            let q = src.replacingOccurrences(of: "'", with: "''")
            // fev answers a printString: a String's quotes doubled.
            let kernelWords = try fev(vm, "[Compiler compile: '\(q)' in: Object. 'accepted'] on: CompileError do: [:e | e messageText]")
                .replacingOccurrences(of: "''", with: "'")
            print("foreign length-rule source=\(src) swift=\(swiftWords) kernel=\(kernelWords)")
            if !swiftWords.contains(want) || !kernelWords.contains(want) { bad.append("\(src): swift \(swiftWords) kernel \(kernelWords)") }
        }
        #expect(bad.isEmpty, "\(bad)")
    }
}
}
