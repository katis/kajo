// Calling C, part 2, part 5 (docs/modules/ffi-buffers.md): the checking
// mode (`--foreign check`). Every byte argument is copied between guards of
// known bytes and a ByteArray's (or CString's) copy is compared after the
// call: a C function that writes one byte past its buffer, one before it,
// and one that writes into a buffer the binding declares `ByteArray` are
// each found, named and counted, and called once (counted in C); the
// answer stands. A clean program (every size of part 2's copies) finds
// nothing. Outside the mode no line is written.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

private final class Lines2: Sendable {
    private let lines = Mutex<[String]>([])
    func add(_ s: String) { lines.withLock { $0.append(s) } }
    var all: [String] { lines.withLock { $0 } }
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignCheckTests {
    @Test func aWriteOutsideABufferOrIntoAReadOnlyOneIsFoundNamedAndCountedOnce() throws {
        let lines = Lines2()
        let vm = try foreignShell(checking: true, report: { lines.add($0) })
        defer { _ = vm.close() }
        // [expression, a piece of the line, the byte the line names]
        let cases: [(String, String)] = [
            ("FT over: (ByteArray new: 10) n: 10", "kt_over argument 1 (InOutBytes, 10 bytes): 1 byte written after its end (from +0 to +0)"),
            ("FT over: (ByteArray new: 40000) n: 40000", "kt_over argument 1 (InOutBytes, 40000 bytes): 1 byte written after its end (from +0 to +0)"),
            ("FT under: (ByteArray new: 10)", "kt_under argument 1 (InOutBytes, 10 bytes): 1 byte written before its start (from -1 to -1)"),
            ("FT writeRO: #[1 2 3] copy", "kt_write_ro argument 1 (ByteArray, 3 bytes): 1 byte written into it, which C may only read (the first at 0)"),
            ("FT writeROString: 'abc' copy", "kt_write_ro argument 1 (CString, 3 bytes): 1 byte written into it, which C may only read (the first at 0)"),
        ]
        var bad: [String] = []
        for (expr, want) in cases {
            kt_count_reset()
            let before = lines.all.count
            let f0 = vm.vm.counters[.foreignFindings]
            let r = try fev(vm, "\(expr). 7")
            let new = Array(lines.all.dropFirst(before))
            let counted = vm.vm.counters[.foreignFindings] - f0
            print("foreign check expr=\(expr) answer=\(r) calls=\(kt_count_now()) counted=\(counted) lines=\(new)")
            if r != "7" || kt_count_now() != 1 || counted != 1 || new.count != 1 || !(new.first ?? "").contains(want) {
                bad.append("\(expr): answer \(r) calls \(kt_count_now()) counted \(counted) lines \(new)")
            }
        }
        #expect(bad.isEmpty, "\(bad)")
    }

    /// A clean program finds nothing: part 2's copies at every size, in
    /// and back, under the mode; and the mode copies a run too.
    @Test func aCleanProgramFindsNothing() throws {
        let lines = Lines2()
        let vm = try foreignShell(checking: true, report: { lines.add($0) })
        defer { _ = vm.close() }
        let d0 = vm.vm.counters[.foreignDirect]
        let got = try fevLong(vm, foreignCopyExpression(foreignStressSizes + [40_000]), margin: "foreign.check.clean")
        let findings = vm.vm.counters[.foreignFindings], direct = vm.vm.counters[.foreignDirect] - d0
        print("foreign check clean bad=\(got) findings=\(findings) direct=\(direct) lines=\(lines.all.prefix(3))")
        #expect(got == "0" && findings == 0 && lines.all.isEmpty && direct == 0)
    }

    /// Outside the mode nothing is checked or written, and a run goes
    /// where it lies.
    @Test func outsideTheModeNothingIsChecked() throws {
        let lines = Lines2()
        let vm = try foreignShell(checking: false, report: { lines.add($0) })
        defer { _ = vm.close() }
        let got = try fev(vm, "| b | b := ByteArray new: 40000. FT fill: b n: 40000 seed: 0 spin: 0")
        #expect(lines.all.isEmpty && vm.vm.counters[.foreignFindings] == 0 && vm.vm.counters[.foreignDirect] == 1, "\(got)")
    }
}
}
