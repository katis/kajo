// Calling C, structures (docs/modules/ffi-structures.md, position 3; the
// review of 2026-12-26): what a change of a structure's class shows to a
// call beside it. The class itself tells when its layout is put: the test's
// SChg overrides `setLayout:` on its class side, so what is there between
// the steps of a change is read at that step and by no clock.

import Foundation
import Testing
import ForeignTestFunctions
@testable import KajoCompiler
@testable import KajoVM

private func quoted(_ s: (String, [UInt8], String?)) -> String {
    "'" + String(decoding: s.1, as: UTF8.self).replacingOccurrences(of: "'", with: "''") + "'"
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignStructureChangeTests {
    /// A structure's class removed and defined again under its name: the
    /// bindings resolved with the old one take the class that has the name
    /// now, and between the two they are refused.
    @Test func aClassRemovedAndDefinedAgain() throws {
        let vm = try structureShell()
        defer { _ = vm.close() }
        let sum = "FS sum: ((Smalltalk classNamed: 'SPair') new a: 1; b: 0.5; yourself)"
        let make = "| r | r := FS make: 3 b: 1.5 hold: 0. {r class name. r class == (Smalltalk classNamed: 'SPair')}"
        for _ in 0..<2 { #expect(try fev(vm, sum) == "1.5"); #expect(try fev(vm, make) == "#(#SPair true)") }
        for name in ["SPairSub", "SPair"] {
            let r = try fev(vm, "Smalltalk removeClass: (Smalltalk classNamed: '\(name)'). 0")
            print("foreign structures removed \(name): \(r)")
            #expect(r == "0")
        }
        #expect(try fev(vm, make) == "error: the result has no C type (SPair)")
        #expect(try fev(vm, "Smalltalk readTonel: \(quoted(structureSource("SPair", ["a <Int64>", "b <Double>"]))). 0") == "0")
        for _ in 0..<3 {
            let s = try fev(vm, sum), m = try fev(vm, make)
            print("foreign structures defined again: sum=\(s) make=\(m)")
            #expect(s == "1.5" && m == "#(#SPair true)")
        }
    }

    /// One file that takes a variable away and retypes the one left: the
    /// layouts put meanwhile are none and the file's, never the new
    /// variables with the old types.
    @Test func noLayoutNobodyWroteIsPut() throws {
        let vm = try structureShell()
        defer { _ = vm.close() }
        let watch = """
        { #category : #a }
        SChg class >> setLayout: x [
        \tsuper setLayout: x.
        \t(FS box at: 6) add: (x isArray ifTrue: [x first asArray] ifFalse: [x isNil ifTrue: [#none] ifFalse: [#reason]])
        ]
        """
        _ = try fev(vm, "FS box at: 6 put: OrderedCollection new. 0")
        func load(_ fields: [String]) throws { #expect(try fev(vm, "Smalltalk readTonel: \(quoted(structureSource("SChg", fields, methods: watch))). 0") == "0") }
        try load(["a <Int64>", "b <Int64>"])
        for (fields, want) in [(["b <Int32>"], "#(#none #(12 5 13))"), (["a <Int8>", "b <Int64>"], "#(#none #(12 1 7 13))"), (["a <Int64>"], "#(#none #(12 7 13))"),
                               (["a <Int32>"], "#(#(12 5 13))")] {
            _ = try fev(vm, "FS box at: 6 put: OrderedCollection new. 0")
            try load(fields)
            let got = try fev(vm, "(FS box at: 6) asArray")
            print("foreign structures layouts put for \(fields): \(got)")
            #expect(got == want, "\(fields): \(got)")
        }
    }

    /// Another Process that makes the layouts again stands at the registry's
    /// lock from the moment the class has none: it is let in when the change
    /// is whole. Read by the changing Process just before the new layout is
    /// put, the class changed already: a call is refused there.
    @Test func anotherDefinerIsLetInAfterTheChange() throws {
        let vm = try structureShell(workers: 3)
        defer { _ = vm.close() }
        let watch = """
        { #category : #a }
        SChg class >> setLayout: x [
        \t| b me |
        \tme := ProcessorScheduler activeProcess.
        \t(x isNil and: [(FS box at: 5) == #arm]) ifTrue: [
        \t\tFS box at: 5 put: me.
        \t\tb := [CStruct refreshLayouts. FS box at: 7 put: #refreshed] fork.
        \t\t[b state = #waiting] whileFalse: [ProcessorScheduler yield]].
        \t(x notNil and: [(FS box at: 5) == me]) ifTrue: [
        \t\tFS box at: 5 put: nil.
        \t\tFS box at: 6 put: ([(FS word: (FS box at: 1)) printString] on: ForeignError do: [:e | #refused])].
        \tsuper setLayout: x
        ]
        """
        func load(_ fields: [String]) throws -> String { try fev(vm, "Smalltalk readTonel: \(quoted(structureSource("SChg", fields, methods: watch))). 0") }
        #expect(try load(["a <Int64>", "b <Int32>"]) == "0")
        #expect(try fev(vm, "FS box at: 1 put: (SChg new a: 5; b: -1; yourself). FS word: (FS box at: 1)") == "5")
        _ = try fev(vm, "FS box at: 5 put: #arm. 0")
        #expect(try load(["b <Int32>", "a <Int64>"]) == "0")
        #expect(drive(vm, seconds: awayBound, margin: "foreign.structure.refreshed") { (try? fev(vm, "FS box at: 7")) == "#refreshed" })
        let between = try fev(vm, "FS box at: 6"), after = try fev(vm, "FS word: (FS box at: 1)")
        print("foreign structures another definer: between=\(between) after=\(after)")
        #expect(between == "#refused" && after == "4294967295")
    }
}
}
