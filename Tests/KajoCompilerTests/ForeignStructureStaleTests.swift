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
ChgProbe class >> prepare [
\t"The class's layout with its first field an Int32, for retypeNow."
\tKept := SChg new a: -2; b: 7; yourself.
\tHolder := {#[12 5 7 13] copy beReadOnly} beReadOnly.
\t^ 0
]

{ #category : #a }
ChgProbe class >> retypeNow [
\t"What a change of a type does to the class, a store: it stops nothing."
\tSChg setLayout: Holder.
\t^ 0
]

{ #category : #a }
ChgProbe class >> made [
\t^ (FS make: 3 b: 0.5 hold: 0) a
]

{ #category : #a }
ChgProbe class >> collect [
\tSmalltalk primGarbageCollect.
\t^ 0
]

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
        // The stop verifier in every build: a release build's level is
        // off, and `theVerifierStillReportsTheFifthSlot` reads its count
        // (the night of 2026-12-27, `test-release`).
        o.verify = Swift.max(VerificationLevel.build, .stops)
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

/// Something done on worker 1, inside a call that has made the Array of what
/// it needs and nothing else yet (`AwaySeamPoint.structureMaking`).
private final class Making: @unchecked Sendable {
    var act: (() -> Void)? = nil
    var seam: ForeignAwaySeam {
        ForeignAwaySeam(hook: { ctx, who, point in
            guard point == AwaySeamPoint.structureMaking.rawValue, who == 1 else { return }
            let m = Unmanaged<Making>.fromOpaque(ctx!).takeUnretainedValue(), act = m.act
            m.act = nil
            act?()
        }, context: UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()))
    }
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignStructureStaleTests {
    static let as64: Int64 = 0xFFFF_FFFF_FFFE, as32: Int64 = 0xFFFF_FFFE

    /// Worker 1's line holds the binding, resolved and used; worker 2
    /// changes the class; worker 1's next calls.
    @Test(.weeklyUnderSanitizer("ForeignStructureStaleTests.changes")) func aChangedClassNeverMeetsTheOldLayout() throws {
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

    /// The class changes while the call makes its objects, after the first
    /// comparison: worker 1 stands in the call, and worker 2, on a thread
    /// of its own, retypes the field (a store, which stops nothing). The
    /// call packs by the new type. The broken variant compares once and
    /// packs by the old one.
    @Test(arguments: [false, true]) func aClassThatChangesWhileTheCallMakesItsObjects(comparedOnce: Bool) throws {
        let making = Making()
        var sw = ForeignTestSwitches()
        sw.structureComparedOnce = comparedOnce
        sw.awaySeam = making.seam
        let t = try Stepped(sw)
        defer { t.end() }
        #expect(try t.answer("prepare") == 0)
        #expect(try t.answer("word") == Self.as64 && t.answer("word") == Self.as64)
        #expect(try t.answer("prepare") == 0)
        nonisolated(unsafe) let vm = t.vm
        nonisolated(unsafe) let probe = t.probe
        nonisolated(unsafe) var acted = 0, p: Oop? = nil
        making.act = {
            let done = DispatchSemaphore(value: 0)
            Thread {
                // Spawned here, so that worker 1 has not run it already.
                p = vm.spawn(receiver: probe, selector: "retypeNow")
                for _ in 0..<200_000 where vm.runOneSlice(worker: 2) {}
                done.signal()
            }.start()
            if done.wait(timeout: .now() + awayBound) == .success { acted += 1 }
        }
        let resolved = vm.life.foreign.retiredCount
        let got = try t.answer("word")
        let changer = try #require(p), ended = vm.state(of: changer) == .terminated, again = vm.life.foreign.retiredCount - resolved
        vm.release(changer)
        print("foreign structures compared after the making comparedOnce=\(comparedOnce) acted=\(acted) changed=\(ended) resolvedAgain=\(again) word=\(got)")
        // The call had passed its first comparison: only the second can
        // send it back to be resolved again.
        #expect(acted == 1 && ended && again == (comparedOnce ? 0 : 1))
        #expect(got == (comparedOnce ? Self.as64 : Self.as32))
        withExtendedLifetime(making) {}
    }

    /// While a call makes its objects their Array is in the worker's own
    /// slot; the broken variant puts it there when all are made.
    @Test(arguments: [false, true]) func whatIsMadeAheadIsHeldFromTheStart(late: Bool) throws {
        let making = Making()
        var sw = ForeignTestSwitches()
        sw.structureHeldLate = late
        sw.awaySeam = making.seam
        let t = try Stepped(sw)
        defer { t.end() }
        #expect(try t.answer("made") == 3)
        nonisolated(unsafe) let vm = t.vm
        nonisolated(unsafe) var during = -1
        making.act = { during = vm.foreignSpanSlotsHeldNow }
        #expect(try t.answer("made") == 3)
        print("foreign structures held from the start late=\(late) slotsWhileMaking=\(during) after=\(vm.foreignSpanSlotsHeldNow)")
        #expect(during == (late ? 0 : 1) && vm.foreignSpanSlotsHeldNow == 0)
        withExtendedLifetime(making) {}
    }

    /// The stop verifier lets the slot be while its worker runs a primitive,
    /// and no longer: left holding after the call (`spanSlotKept`), it is
    /// reported at the next stop.
    @Test(arguments: [false, true]) func theVerifierStillReportsTheFifthSlot(kept: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.spanSlotKept = kept
        let t = try Stepped(sw)
        defer { t.end() }
        #expect(try t.answer("made") == 3 && t.answer("made") == 3)
        let before = t.vm.counters[.stopVerifierFailures]
        #expect(try t.answer("collect", worker: 2) == 0)
        let after = t.vm.counters[.stopVerifierFailures]
        print("foreign structures fifth slot kept=\(kept) held=\(t.vm.foreignSpanSlotsHeldNow) stopVerifierFailures=\(before)->\(after)")
        #expect((after > before) == kept)
        #expect(t.vm.foreignSpanSlotsHeldNow == (kept ? 1 : 0))
    }

    /// Four callers in loops while a fifth Process changes the class. What
    /// is looked at is the word C read: each version of the class gives one
    /// (its first 8 bytes, every variable 0 but b, -1), so a call is refused
    /// or gives a word some whole version gives. A version is a file that
    /// changes variables and types at once. Then the changes are over, and
    /// each caller's last call, from the line it holds, gives the last
    /// version's. With no staleness (the broken variant) that last word is
    /// not the last version's.
    @Test(arguments: [false, true]) func callersWhileTheClassChanges(neverStale: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.structureNeverStale = neverStale
        let vm = try structureShell(sw, workers: 5, verify: .stops)
        defer { _ = vm.close() }
        let versions: [(fields: [String], word: String)] = [
            (["a <Int64>", "b <Int64>"], "0"), (["b <Int32>"], "4294967295"), (["a <Int8>", "b <Int64>"], "0"), (["a <Int32>", "b <Int32>"], "18446744069414584320")]
        // Slots 1 to 4 the callers' {answers. refusals. a wrong word or 0.
        // the last word}, 5 the changes done.
        let caller = { (k: Int) in """
        | n r w v one | n := r := w := 0. FS box at: \(k) put: #begun.
        one := [[FS word: (SChg new b: -1; yourself)] on: Error do: [:e | (e isKindOf: ForeignError) ifTrue: [nil] ifFalse: [e messageText]]].
        [(FS box at: 5) isNil] whileTrue: [
            v := one value.
            v isNil ifTrue: [r := r + 1] ifFalse: [(#(0 4294967295 18446744069414584320) includes: v) ifTrue: [n := n + 1] ifFalse: [w := v]]].
        FS box at: \(k) put: {n. r. w. one value}
        """ }
        let ps = try (1...4).map { k in try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(caller(k))], main: false)) }
        #expect(drive(vm, seconds: awayBound, margin: "foreign.structure.callers.begun") { (try? fev(vm, "((1 to: 4) allSatisfy: [:k | (FS box at: k) == #begun])")) == "true" })
        var refused = 0
        for k in 1...(neverStale ? 1 : 9) {
            // A change is refused while C holds an instance; tried again.
            for _ in 0..<1000 {
                let r = try fev(vm, "Smalltalk readTonel: '\(changed(versions[k % 4].fields).replacingOccurrences(of: "'", with: "''"))'. 0")
                if r == "0" { break }
                #expect(r.contains("C holds an instance") || r.contains("runs"), "\(r)")
                refused += 1
            }
        }
        // The last version is the fourth: another word than the first's.
        for k in 1...3 { _ = try fev(vm, "Smalltalk readTonel: '\(changed(versions[k].fields).replacingOccurrences(of: "'", with: "''"))'. 0") }
        _ = try fev(vm, "FS box at: 5 put: 1. 0")
        #expect(drive(vm, seconds: awayBound, margin: "foreign.structure.callers.end") { ps.allSatisfy { vm.state(of: $0) == .terminated } })
        ps.forEach { vm.release($0) }
        let got = try fev(vm, "FS box copyFrom: 1 to: 4")
        let wrong = try fev(vm, "((1 to: 4) detect: [:k | ((FS box at: k) at: 3) ~= 0] ifNone: [0])"), some = try fev(vm, "(1 to: 4) allSatisfy: [:k | (FS box at: k) first > 0]")
        let last = try fev(vm, "(1 to: 4) allSatisfy: [:k | (FS box at: k) last = \(versions[3].word)]")
        print("foreign structures callers neverStale=\(neverStale): \(got) changesRefused=\(refused) wrong=\(wrong) last=\(last)")
        #expect(some == "true", "\(got)")
        if neverStale { #expect(last == "false", "\(got)") } else { #expect(wrong == "0" && last == "true", "\(got)") }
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
