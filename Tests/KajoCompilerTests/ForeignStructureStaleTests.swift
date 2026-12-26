// Calling C, structures (docs/modules/ffi-structures.md, position 3): a
// structure's class that changes under a resolved binding. The VM is driven
// by hand (as `ForeignCacheTests`), so the change runs on worker 2 while
// worker 1's line holds the binding: its next call packs by the new layout
// or is refused. The broken variant `structureNeverStale` packs by the old
// one. Then the same with four callers running freely, and the class's
// layout variable overwritten with whatever Smalltalk can put there.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// SChg with these fields, as `Smalltalk readTonel:` takes it.
private func changed(_ fields: [String]) -> String {
    String(decoding: structureSource("SChg", fields).1, as: UTF8.self)
}

private let changes: [(name: String, fields: [String])] = [
    ("retyped", ["a <Int32>", "b <Int64>"]), ("added", ["z <Int64>", "a <Int64>", "b <Int64>"]), ("removed", ["b <Int64>"]),
    ("swapped", ["b <Int64>", "a <Int64>"]), ("replaced", ["c <Int64>", "b <Int64>"]), ("untyped", ["a", "b <Int64>"]), ("same", ["a <Int64>", "b <Int64>"]),
]

private let probeSource = """
Class { #name : #ChgProbe, #superclass : #Object, #classVars : [ 'Kept', 'Holder', 'Why' ] }

{ #category : #a }
ChgProbe class >> make [
\tKept := SChg new a: -2; b: 7; yourself.
\tHolder := SHold new in: Kept; yourself.
\t^ 0
]

{ #category : #a }
ChgProbe class >> word [
\t"The low 48 bits of the first 8 bytes C read, or -1 and why C was not called."
\tWhy := nil.
\t^ [(FS word: Kept) bitAnd: 16rFFFFFFFFFFFF] on: ForeignError do: [:e | Why := e messageText. -1]
]

{ #category : #a }
ChgProbe class >> wordOf [
\tWhy := nil.
\t^ [(FS wordOf: Holder) bitAnd: 16rFFFFFFFFFFFF] on: ForeignError do: [:e | Why := e messageText. -1]
]

{ #category : #a }
ChgProbe class >> first: n [
\t"The variable that comes first set to n."
\tKept instVarAt: 1 put: n.
\t^ 0
]

{ #category : #a }
ChgProbe class >> first5 [ ^ self first: 5 ]

{ #category : #a }
ChgProbe class >> why [
\t^ Why
]

""" + changes.map { "{ #category : #a }\nChgProbe class >> \($0.name) [\n\tSmalltalk readTonel: '\(changed($0.fields).replacingOccurrences(of: "'", with: "''"))'.\n\t^ 0\n]\n\n" }.joined()

private let staleImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + structureClasses
        + [("FS.class.st", Array(structureBindingsSource.utf8), nil), ("ChgProbe.class.st", Array(probeSource.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

private final class Stepped {
    let img: Image
    let vm: VM
    let probe: Oop

    init(_ switches: ForeignTestSwitches) throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 3
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: switches)
        let (vc, c) = try Headless.configs(o).get()
        var oc = c
        oc.onVerifyFailure = .record
        img = try Image.load(image: staleImage, config: oc)
        vm = VM(image: img, config: vc)
        probe = img.om.classOop(img.classIndex(named: "ChgProbe")!)
    }

    func run(_ selector: String, worker: Int) throws -> Oop {
        let p = try #require(vm.spawn(receiver: probe, selector: selector))
        for _ in 0..<200_000 where vm.runOneSlice(worker: worker) {}
        defer { vm.release(p) }
        #expect(vm.state(of: p) == .terminated, "\(selector): \(vm.error(of: p).map { "\($0)" } ?? "-")")
        return vm.result(of: p)
    }

    func answer(_ selector: String, worker: Int = 1) throws -> Int64 {
        let v = try run(selector, worker: worker)
        return v.isSmallInteger ? v.smallIntegerValue : Int64.min
    }

    func why() throws -> String {
        let v = try run("why", worker: 2)
        guard v.isObject, img.om.isBytes(v) else { return "-" }
        return String(decoding: (0..<Int(img.om.count(of: v))).map { img.om.loadByte(v, $0) }, as: UTF8.self)
    }

    var line: ForeignCacheLine { vm.inspect { _ in unsafe vm.state.worker(1).pointee.foreignCache } }

    func end() {
        vm.terminateAll()
        for _ in 0..<200_000 where vm.runOneSlice(worker: 1) {}
        #expect(img.om.counters.verifierFailures == 0)
        vm.destroy()
        img.destroy()
    }
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignStructureStaleTests {
    static let as64: Int64 = 0xFFFF_FFFF_FFFE, as32: Int64 = 0xFFFF_FFFE

    /// Worker 1's line holds the binding, resolved and used; worker 2
    /// changes the class; worker 1's next calls.
    @Test func aChangedClassNeverMeetsTheOldLayout() throws {
        for selector in ["word", "wordOf"] {
            for (change, then) in [("retyped", Self.as32), ("added", -1), ("removed", 7), ("swapped", 7), ("replaced", -1), ("untyped", -1), ("same", Self.as64)] as [(String, Int64)] {
                let t = try Stepped(ForeignTestSwitches())
                defer { t.end() }
                #expect(try t.answer("make") == 0)
                #expect(try t.answer(selector) == Self.as64)
                #expect(try t.answer(selector) == Self.as64)
                let hits = t.line.hits
                #expect(try t.answer(selector) == Self.as64)
                #expect(t.line.hits == hits + 1, "worker 1's line does not hold the binding")
                #expect(try t.answer(change, worker: 2) == 0)
                kts_calls_reset()
                let first = try t.answer(selector), calls = kts_calls(), why = try t.why(), second = try t.answer(selector)
                print("foreign structures stale \(selector) \(change): first=\(first) second=\(second) calls=\(calls) why=\(why)")
                #expect(first == then && second == then && calls == (then == -1 ? 0 : 1), "\(selector) \(change): \(first) \(second), want \(then)")
                switch change {
                case "added", "replaced":
                    #expect(why.hasSuffix("field 1 of SChg (Int64): not an Integer"), "\(why)")
                    #expect(try t.answer("first5", worker: 2) == 0)
                    #expect(try t.answer(selector) == 5)
                case "untyped": #expect(why.contains("SChg is no C structure: the variable a has no type"), "\(why)")
                default: break
                }
            }
        }
    }

    /// The broken variant: the retyped field goes to C as it was declared
    /// when the binding was resolved, and a removed one leaves the binding
    /// refusing for ever.
    @Test func withNoStalenessTheOldLayoutIsUsed() throws {
        var sw = ForeignTestSwitches()
        sw.structureNeverStale = true
        for (change, then) in [("retyped", Self.as64), ("removed", -1)] {
            let t = try Stepped(sw)
            defer { t.end() }
            _ = try t.answer("make")
            _ = try t.answer("word")
            #expect(try t.answer("word") == Self.as64)
            _ = try t.answer(change, worker: 2)
            let got = try t.answer("word")
            print("foreign structures stale broken \(change): \(got)")
            #expect(got == then)
        }
    }

    /// Four callers in loops while a fifth Process changes the class twelve
    /// times: every answer is one the object could have at that moment, and
    /// nothing else goes wrong. The callers end when the changes are done.
    @Test func callersWhileTheClassChanges() throws {
        let vm = try structureShell(workers: 5, verify: .stops)
        defer { _ = vm.close() }
        // Slots 1 to 4 the callers' {answers. refusals. wrong}, 5 done.
        let caller = { (k: Int) in """
        | s n r w v | s := SChg new. n := r := w := 0. FS box at: \(k) put: #begun.
        [(FS box at: 5) isNil] whileTrue: [
            s := SChg new. s instVarAt: s class instSize put: 7.
            v := [FS word: s. s instVarAt: s class instSize] on: Error do: [:e | (e isKindOf: ForeignError) ifTrue: [nil] ifFalse: [e messageText]].
            v = 7 ifTrue: [n := n + 1] ifFalse: [v isNil ifTrue: [r := r + 1] ifFalse: [w := v]]].
        FS box at: \(k) put: {n. r. w}
        """ }
        let ps = try (1...4).map { k in try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(caller(k))], main: false)) }
        #expect(drive(vm, seconds: awayBound, margin: "foreign.structure.callers.begun") { (try? fev(vm, "((1 to: 4) allSatisfy: [:k | (FS box at: k) == #begun])")) == "true" })
        let texts = [changes[0].fields, changes[1].fields, changes[6].fields, changes[2].fields].map { "'\(changed($0).replacingOccurrences(of: "'", with: "''"))'" }
        var refused = 0
        for k in 0..<12 {
            // A change is refused while C holds an instance; tried again.
            for _ in 0..<1000 {
                let r = try fev(vm, "Smalltalk readTonel: \(texts[k % 4]). 0")
                if r == "0" { break }
                #expect(r.contains("C holds an instance") || r.contains("runs"), "\(r)")
                refused += 1
            }
        }
        _ = try fev(vm, "FS box at: 5 put: 1. 0")
        #expect(drive(vm, seconds: awayBound, margin: "foreign.structure.callers.end") { ps.allSatisfy { vm.state(of: $0) == .terminated } })
        ps.forEach { vm.release($0) }
        let got = try fev(vm, "(FS box copyFrom: 1 to: 4)")
        let sums = try fev(vm, "{(FS box copyFrom: 1 to: 4) inject: 0 into: [:a :e | a + e first]. (FS box copyFrom: 1 to: 4) allSatisfy: [:e | e last = 0]}")
        print("foreign structures callers: \(got) changesRefused=\(refused) sums=\(sums)")
        #expect(sums.hasSuffix(" true)") && !sums.hasPrefix("#(0 "), "\(got)")
    }

    /// Whatever Smalltalk writes into the variable is refused when the
    /// binding is resolved, with C not called; and a layout changed in
    /// place after that changes nothing (the VM has its own copy).
    @Test func aLayoutOverwrittenIsRefused() throws {
        let vm = try structureShell()
        defer { _ = vm.close() }
        let one = "FS word: (FS box at: 1)"
        _ = try fev(vm, "FS box at: 1 put: (SChg new a: 5; b: 6; yourself). FS box at: 2 put: (SChg new a: 1; b: 1; yourself). 0")
        #expect(try fev(vm, one) == "5")
        let no = "error: argument 1: the layout of SChg is not one"
        let rows: [(String, String)] = [
            ("3", no), ("#()", no), ("#(1)", no), ("{'x'}", no), ("FS box at: 1", no), ("SChg", no), ("#[12 7 7 13]", no), ("{SChg}", no), ("1.5", no),
            ("nil", "error: argument 1: SChg has no layout (a class below CStruct gets one when it is defined)"),
            ("'said so'", "error: argument 1: said so"),
            ("{#[]}", no), ("{#[13]}", no), ("{#[12 13]}", no), ("{#[12 7 7]}", no), ("{#[12 7 7 13 13]}", no), ("{#[12 7 99 13]}", no),
            ("{#[12 7 13]}", "error: argument 1: the layout of SChg names 1 fields and its instances have 2 variables"),
            ("{#[12 7 7 7 13]}", "error: argument 1: the layout of SChg names 3 fields and its instances have 2 variables"),
            ("{(ByteArray new: 4094 withAll: 7) , #[]}", no),
            ("{#[12] , (ByteArray new: 4094 withAll: 7) , #[13]}", "error: argument 1: the layout of SChg names 4094 fields and its instances have 2 variables"),
            ("{#[12] , (ByteArray new: 5000 withAll: 7) , #[13]}", no), ("{ByteArray new: 100000}", no), ("Array new: 100000", no),
            ("{#[12 7 7 13]. SChg}", no), ("{#[12 12 7 13 7 13]}", no),
            ("{#[12 12 7 13 7 13]. nil}", "error: argument 1: not a structure's class"),
            ("{#[12 12 7 13 7 13]. 3}", "error: argument 1: not a structure's class"),
            ("{#[12 12 7 13 7 13]. SChg class}", "error: argument 1: not a structure's class"),
            ("{#[12 12 7 13 7 13]. SPair}", "error: argument 1: the layout of SChg does not fit its field 1's structure"),
            ("{#[12 12 7 10 13 7 13]. Object}", "error: argument 1: not a structure's class"),
            ("{#[12 12 7 13 7 13]. SChg}", "error: argument 1: structures more than 8 deep"),
            ("{#[12 7 14 2 0 7 13]}", "error: argument 1: SChg has an array as a field, which no class declares yet"),
        ]
        kts_calls_reset()
        var bad: [String] = []
        for (v, want) in rows {
            for time in 1...2 {
                let got = try fev(vm, "SChg setLayout: (\(v)). \(one)")
                if got != want { bad.append("\(v) (\(time)): \(got), want \(want)") }
            }
        }
        // A class with no such variable, handed to the primitive itself.
        let direct = try fev(vm, "Foreign primResolve: FS class >> #word: library: 'kajo-test' addressClass: ExternalAddress spanClass: ByteSpan structures: {Object. nil}")
        let short = try fev(vm, "Foreign primResolve: FS class >> #word: library: 'kajo-test' addressClass: ExternalAddress spanClass: ByteSpan structures: {SPair}")
        let other = try fev(vm, "Foreign primResolve: FS class >> #word: library: 'kajo-test' addressClass: ExternalAddress spanClass: ByteSpan structures: {SPair. nil}")
        print("foreign structures garbage: rows=\(rows.count * 2) wrong=\(bad.count) calls=\(kts_calls()) direct=\(direct) short=\(short) other=\(other)")
        #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
        #expect(kts_calls() == 0)
        #expect(direct == "'argument 1: not a structure''s class'" && short == "'argument 1 has no C type (SChg)'" && other == "'argument 1: the class given is not SChg'")
        // Other kinds of the same number: C gets wrong values, and no more.
        #expect(try fev(vm, "SChg setLayout: {#[12 5 5 13]}. FS word: (FS box at: 2)") == "4294967297")
        #expect(try fev(vm, "CStruct refreshLayouts. \(one)") == "5")
        #expect(try fev(vm, "\(one)") == "5")
        #expect(try fev(vm, "[SChg layout first at: 2 put: 1. 0] on: Error do: [:e | #refused]") == "#refused")
        #expect(try fev(vm, "| b | b := SChg layout first beWritable. 1 to: b size do: [:i | b at: i put: 99]. \(one)") == "5")
    }
}
}
