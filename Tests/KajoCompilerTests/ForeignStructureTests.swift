// Calling C, structures, parts 4 and 5 (docs/modules/ffi-structures.md):
// structures from Kajo through the kernel image. Every kind at its extremes
// by value and by pointer, results that need objects made, NULL, structures
// two deep with C's padding, addresses in fields; and every refusal, with
// C's own count showing that nothing was called. Each row runs twice: the
// first call of a binding resolves it and goes through primitive 176, the
// second through 173.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// A structure's class as a Tonel file.
func structureSource(_ name: String, _ fields: [String], superclass: String = "CStruct", methods: String = "") -> (String, [UInt8], String?) {
    let vars = fields.map { "\t\t'\($0)'" }.joined(separator: ",\n")
    let accessors = fields.map { f -> String in
        let n = f.split(separator: " ")[0]
        return "{ #category : #a }\n\(name) >> \(n) [\n\t^ \(n)\n]\n\n{ #category : #a }\n\(name) >> \(n): aValue [\n\t\(n) := aValue\n]\n\n"
    }.joined()
    return ("\(name).class.st", Array("Class {\n\t#name : #\(name),\n\t#superclass : #\(superclass)\(fields.isEmpty ? "" : ",\n\t#instVars : [\n\(vars)\n\t]")\n}\n\n\(accessors)\(methods)".utf8), nil)
}

let structureBindingsSource = """
Class { #name : #FS, #superclass : #Object, #classVars : [ 'Box' ] }

{ #category : #a }
FS class >> library [
\t<library: 'kajo-test'>
]

{ #category : #a }
FS class >> box [
\t^ Box ifNil: [Box := Array new: 8]
]

{ #category : #a }
FS class >> all [
\t"One of every kind, each value its own."
\t^ SAll new i8: -1; u8: 2; i16: -3; u16: 4; i32: -5; u32: 6; i64: -7; u64: 8; f32: 1.5; f64: 2.5; flag: true; address: nil; yourself
]

{ #category : #a }
FS class >> caller: k rounds: rounds [
\t"One of callersUnderStress's callers: each value its own, answers how many came back wrong. It names no class a test removes (SPair)."
\t| wrong d s p q high |
\twrong := 0. high := 9223372036854775807.
\t1 to: rounds do: [:i |
\t\t5 timesRepeat: [Array new: 100].
\t\td := SDeep new x: 1.0e300; yourself. d o tag: k; after: k. d o in a: high - i; b: k.
\t\td := FS deepEcho: d.
\t\td asArray = {k. high - i. k. k. 1.0e300} ifFalse: [wrong := wrong + 1].
\t\ts := FS allExtreme: 2.
\t\t(s i64 = -4611686018427387905 and: [s u64 = 4611686018427387904 and: [s address address = 4096]]) ifFalse: [wrong := wrong + 1].
\t\tp := FS make: 0 b: 0.0 hold: 0.
\t\tFS fill: p a: high - k b: 1.0e300 hold: 0.
\t\tq := FS make: i + k - high b: i / 4.0 hold: 0.
\t\t(p a = (high - k) and: [p b = 1.0e300 and: [q a = (i + k - high) and: [q b = (i / 4.0)]]]) ifFalse: [wrong := wrong + 1]].
\t^ wrong
]

""" + [
    "allEcho: s <SAll> ^<SAll>|kts_all_echo",
    "allLeave: s <Pointer[SAll]> ^<Void>|kts_all_leave",
    "allMove: s <Pointer[SAll]> ^<Void>|kts_all_move",
    "allIsNull: s <Pointer[SAll]> ^<Int32>|kts_all_is_null",
    "allExtreme: n <Int32> ^<SAll>|kts_all_extreme",
    "allAt: n <Int32> ^<Pointer[SAll]>|kts_all_at",
    "deepEcho: s <SDeep> ^<SDeep>|kts_deep_echo",
    "deepMove: s <Pointer[SDeep]> ^<Void>|kts_deep_move",
    "deepAt ^<Pointer[SDeep]>|kts_deep_at",
    "sum: s <SPair> ^<Double>|kts_pair_sum",
    "make: a <Int64> b: b <Double> hold: h <UInt32> ^<SPair>|kts_pair_make",
    "fill: s <Pointer[SPair]> a: a <Int64> b: b <Double> hold: h <UInt32> ^<Void>|kts_pair_fill",
    "pointer: a <Int64> b: b <Double> hold: h <UInt32> ^<Pointer[SPair]>|kts_pair_pointer",
    "sumHeld: s <Pointer[SPair]> hold: h <UInt32> ^<Double>|kts_pair_sum_held",
    "errno: s <SPair> e: e <Int32> ^<Int32>|kts_pair_errno|<errno>",
    "over: s <Pointer[SPair]> ^<Void>|kts_pair_over",
    "bufferSum: s <SBuffer> hold: h <UInt32> ^<UInt64>|kts_buffer_sum",
    "bufferMove: s <Pointer[SBuffer]> by: n <Int64> ^<UInt64>|kts_buffer_move",
    "two: a <SPair> bytes: b <ByteArray> n: n <UInt32> and: c <Pointer[SPair]> d: d <Int32> ^<Double>|kts_two|<length: #n of: #b>",
    "word: s <Pointer[SChg]> ^<UInt64>|kts_word",
    "wordOf: s <Pointer[SHold]> ^<UInt64>|kts_word",
    "keep ^<Void>|kts_keep",
    // Never called: each is refused when it is resolved.
    "untyped: s <SUntyped> ^<Void>|kts_pair_sum",
    "wrongField: s <Pointer[SWrongField]> ^<Void>|kts_pair_sum",
    "empty: s <SEmpty> ^<Void>|kts_pair_sum",
    "itself: s <Pointer[SItself]> ^<Void>|kts_pair_sum",
    "holdsUntyped: s <SHoldsUntyped> ^<Void>|kts_pair_sum",
    "large: s <SLarge> ^<Void>|kts_pair_sum",
    "resultLarge ^<SLarge>|kts_pair_sum",
    "largePointer: s <Pointer[SLarge]> ^<Int32>|kts_all_is_null",
    "limit: s <Pointer[SLimit]> ^<Int32>|kts_all_is_null",
    "limitValue: s <SLimit> ^<Void>|kts_all_leave",
    "noClass: s <SNoSuchClass> ^<Void>|kts_pair_sum",
    "notOne: s <Object> ^<Void>|kts_pair_sum",
    "pointerToNumber: s <Pointer[Int32]> ^<Void>|kts_pair_sum",
    "root: s <CStruct> ^<Void>|kts_pair_sum",
    "resultNoClass ^<Pointer[SNoSuchClass]>|kts_pair_sum",
].map { line -> String in
    let parts = line.split(separator: "|")
    return "{ #category : #calls }\nFS class >> \(parts[0]) [\n\t<cfunction: '\(parts[1])'>\(parts.count > 2 ? "\n\t\(parts[2])" : "")\n]\n\n"
}.joined()

let structureClasses: [(String, [UInt8], String?)] = [
    structureSource("SAll", ["i8 <Int8>", "u8 <UInt8>", "i16 <Int16>", "u16 <UInt16>", "i32 <Int32>", "u32 <UInt32>", "i64 <Int64>", "u64 <UInt64>",
                             "f32 <Float32>", "f64 <Double>", "flag <CBool>", "address <ExternalAddress>"], methods: """
    { #category : #a }
    SAll >> asArray [
    \t^ (1 to: 12) collect: [:i | self instVarAt: i]
    ]
    """),
    structureSource("SInner", ["a <Int64>", "b <Int8>"]),
    structureSource("SOuter", ["tag <Int8>", "in <SInner>", "after <Int8>"]),
    // The fields of a structure superclass come first: x after o.
    structureSource("SDeepRoot", ["o <SOuter>"]),
    structureSource("SDeep", ["x <Double>"], superclass: "SDeepRoot", methods: """
    { #category : #a }
    SDeep >> asArray [
    \t^ {o tag. o in a. o in b. o after. x}
    ]
    """),
    structureSource("SPair", ["a <Int64>", "b <Double>"]),
    structureSource("SPairSub", [], superclass: "SPair"),
    structureSource("SBuffer", ["p <ExternalAddress>", "n <Int64>"]),
    structureSource("SChg", ["a <Int64>", "b <Int64>"]),
    structureSource("SHold", ["in <SChg>"]),
    structureSource("SUntyped", ["a <Int64>", "loose"]),
    structureSource("SWrongField", ["a <Int64>", "s <CString>"]),
    structureSource("SEmpty", []),
    structureSource("SItself", ["a <Int64>", "me <SItself>"]),
    structureSource("SHoldsUntyped", ["u <SUntyped>"]),
    structureSource("SLarge", (1...129).map { "f\($0) <Int64>" }),
    structureSource("SLimit", (1...128).map { "f\($0) <Int64>" }),
]

let structureImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + structureClasses
        + [("FS.class.st", Array(structureBindingsSource.utf8), nil), ("FT.class.st", Array(foreignBindingSource.utf8), nil),
           ("FTMain.class.st", Array(foreignMainSubclassSource.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

func structureShell(_ switches: ForeignTestSwitches = ForeignTestSwitches(), workers: Int = 2, heapMiB: Int = 256, checking: Bool = false,
                    markingStress: String = "", relocationStress: String = "", nurseryStress: String = "", verify: VerificationLevel? = nil, image: [UInt8]? = nil,
                    keep: Int? = nil, nurseryKB: Int? = nil, report: (@Sendable (String) -> Void)? = nil) throws -> ShellVM {
    var o = Headless.Options()
    o.heapMiB = heapMiB
    o.workers = workers
    o.markingStress = markingStress
    o.relocationStress = relocationStress
    o.nurseryStress = nurseryStress
    o.keepSavedImages = keep
    if let nurseryKB { o.nurseryKB = nurseryKB }
    if let verify { o.verify = verify }
    o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary], switches: switches,
                              checking: checking, report: report)
    let vm = try ShellVM(image: image ?? structureImage, options: o, callbacks: TestShell().callbacks)
    vm.start()
    return vm
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignStructureTests {
    /// Run each expression twice and compare; answers what was wrong.
    func check(_ vm: ShellVM, _ rows: [(String, String)], what: String) throws {
        var bad: [String] = []
        for (e, want) in rows {
            for time in ["first", "second"] {
                let got = try fev(vm, e)
                if got != want { bad.append("\(time) \(e): \(got), want \(want)") }
            }
        }
        print("foreign structures \(what): \(rows.count * 2 - bad.count) of \(rows.count * 2) right")
        #expect(bad.isEmpty, "\(bad.joined(separator: "\n"))")
    }

    @Test func everyKindByValueAndByPointer() throws {
        let vm = try structureShell()
        defer { _ = vm.close() }
        let least = "#(-128 0 -32768 0 -2147483648 0 -9223372036854775808 0 -3.5 -1.0e300 false nil)"
        let most = "127 255 32767 65535 2147483647 4294967295 9223372036854775807 18446744073709551615 3.5 1.0e300 true"
        let give = "i8: %0; u8: %1; i16: %2; u16: %3; i32: %4; u32: %5; i64: %6; u64: %7; f32: %8; f64: %9; flag: %10; address: nil; yourself"
        func with(_ v: [String]) -> String {
            var s = give
            for (i, x) in v.enumerated().reversed() { s = s.replacingOccurrences(of: "%\(i)", with: x) }
            return "(SAll new \(s))"
        }
        let low = with(["-128", "0", "-32768", "0", "-2147483648", "0", "-9223372036854775808", "0", "-3.5", "-1.0e300", "false"])
        let high = with(["127", "255", "32767", "65535", "2147483647", "4294967295", "9223372036854775807", "18446744073709551615", "3.5", "1.0e300", "true"])
        try check(vm, [
            ("SAll new asArray", "#(0 0 0 0 0 0 0 0 0.0 0.0 false nil)"),
            ("(FS allEcho: FS all) asArray", "#(-1 2 -3 4 -5 6 -7 8 1.5 2.5 true nil)"),
            ("(FS allEcho: SAll new) asArray", "#(0 0 0 0 0 0 0 0 0.0 0.0 false nil)"),
            ("(FS allEcho: \(low)) asArray", least),
            ("(FS allEcho: \(high)) asArray", "#(\(most) nil)"),
            ("(FS allExtreme: 0) asArray", least),
            ("(FS allExtreme: 1) asArray allButLast", "#(\(most))"),
            ("(FS allExtreme: 1) address address", "18446744073709551615"),
            ("| s | s := FS allExtreme: 2. {s i64. s u64. s f32 isInfinite. s f64 isNaN. s address address. s i64 class name. s u64 class name}",
             "#(-4611686018427387905 4611686018427387904 true true 4096 #LargeNegativeInteger #LargePositiveInteger)"),
            ("(FS allAt: 0) asArray", least),
            ("(FS allAt: 1) asArray allButLast", "#(\(most))"),
            ("FS allAt: -1", "nil"),
            ("| s | s := FS all. FS allLeave: s. s asArray", "#(-1 2 -3 4 -5 6 -7 8 1.5 2.5 true nil)"),
            ("| s | s := \(low). FS allLeave: s. s asArray", least),
            ("| s | s := \(high). FS allLeave: s. s asArray", "#(\(most) nil)"),
            ("| s | s := FS all. FS allMove: s. s asArray allButLast , {s address address}", "#(0 3 -2 5 -4 7 -6 9 2.5 3.5 false 1)"),
            // C's own arithmetic at the edge of the SmallIntegers.
            ("| s | s := FS all. s i64: 4611686018427387903; u64: 4611686018427387903. FS allMove: s. {s i64. s u64}", "#(4611686018427387904 4611686018427387904)"),
            ("FS allIsNull: nil", "1"), ("FS allIsNull: SAll new", "0"),
            // An Integer goes into a float field and comes back a Float.
            ("| s | s := SAll new f32: 3; f64: 4; yourself. FS allLeave: s. {s f32. s f64}", "#(3.0 4.0)"),
            ("(FS allEcho: SAll new) class name", "#SAll"),
        ], what: "values")
        // What C saw of the last echo's neighbours: the padding 0.
        _ = try fev(vm, "FS allEcho: FS all")
        let seen = unsafe UnsafeRawBufferPointer(start: kts_all_seen(), count: MemoryLayout<kts_all>.size)
        let kinds: [UInt8] = [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, 11, 13]
        let shape = try #require(ForeignShape(kinds))
        #expect(shape.size == MemoryLayout<kts_all>.size)
        var covered = Set<Int>()
        for f in shape.fields { for k in 0..<(ForeignShape.numberSize(f.kind) ?? 0) { covered.insert(f.offset + k) } }
        #expect((0..<shape.size).allSatisfy { covered.contains($0) || seen[$0] == 0 }, "padding that is not 0")
    }

    @Test func structuresTwoDeepWithPadding() throws {
        let vm = try structureShell()
        defer { _ = vm.close() }
        let one = "(SDeep new x: 0.5; yourself)", fill = "s o tag: 1; after: 4. s o in a: 9223372036854775806; b: 3. "
        try check(vm, [
            ("SDeep new asArray", "#(0 0 0 0 0.0)"),
            ("| s | s := \(one). \(fill)(FS deepEcho: s) asArray", "#(1 9223372036854775806 3 4 0.5)"),
            ("| s in | s := \(one). \(fill)in := s o in. FS deepMove: s. s asArray , {s o in == in}", "#(2 9223372036854775807 4 5 1.5 true)"),
            ("(FS deepAt) asArray", "#(1 9223372036854775807 3 4 1.0e300)"),
            ("| s | s := FS deepAt. {s class name. s o class name. s o in class name. s o in a class name}", "#(#SDeep #SOuter #SInner #LargePositiveInteger)"),
            // A nil inside is refused, C not called.
            ("| s | s := \(one). s o in: nil. FS deepEcho: s", "error: argument 1 of kts_deep_echo (SDeep): field 2 of SOuter (SInner): nil, where a SInner is declared"),
            ("| s | s := \(one). s o: nil. FS deepMove: s", "error: argument 1 of kts_deep_move (Pointer[SDeep]): field 1 of SDeep (SOuter): nil, where a SOuter is declared"),
            ("| s | s := \(one). s o in: SPair new. FS deepEcho: s", "error: argument 1 of kts_deep_echo (SDeep): field 2 of SOuter (SInner): not a SInner"),
            ("| s | s := \(one). s o in beReadOnly. FS deepMove: s", "error: argument 1 of kts_deep_move (Pointer[SDeep]): field 2 of SOuter (SInner): a read-only SInner"),
            ("| s | s := \(one). s o in beReadOnly. (FS deepEcho: s) o in a", "0"),
        ], what: "nested")
    }

    @Test(.weeklyUnderSanitizer("ForeignStructureTests.tables")) func eachRefusalCallsNothing() throws {
        let vm = try structureShell()
        defer { _ = vm.close() }
        func value(_ why: String) -> String { "error: argument 1 of kts_all_echo (SAll): \(why)" }
        func pointer(_ why: String) -> String { "error: argument 1 of kts_all_leave (Pointer[SAll]): \(why)" }
        var rows: [(String, String)] = [
            ("FS allEcho: nil", value("nil, where a SAll is declared")),
            ("FS allEcho: SPair new", value("not a SAll")), ("FS allEcho: 3", value("not a SAll")), ("FS allEcho: 'x'", value("not a SAll")),
            ("FS allEcho: SAll", value("not a SAll")), ("FS allEcho: (ByteArray new: 96)", value("not a SAll")),
            ("FS sum: SPairSub new", "error: argument 1 of kts_pair_sum (SPair): an instance of a subclass of SPair (only SPair's own are taken)"),
            ("FS sumHeld: SPairSub new hold: 0", "error: argument 1 of kts_pair_sum_held (Pointer[SPair]): an instance of a subclass of SPair (only SPair's own are taken)"),
            ("FS allLeave: SPair new", pointer("not a SAll")),
            ("FS allLeave: SAll new beReadOnly", pointer("a read-only SAll")),
            // The resolve's refusals.
            ("FS untyped: SUntyped new", "error: argument 1: SUntyped is no C structure: the variable loose has no type"),
            ("FS wrongField: nil", "error: argument 1: SWrongField is no C structure: the variable s has the type CString, which is no field's"),
            ("FS empty: SEmpty new", "error: argument 1: SEmpty is no C structure: it has no variables"),
            ("FS itself: nil", "error: argument 1: SItself is no C structure: the variable me: SItself is no C structure: it holds itself"),
            ("FS holdsUntyped: nil", "error: argument 1: SHoldsUntyped is no C structure: the variable u: SUntyped is no C structure: the variable loose has no type"),
            ("FS large: SLarge new", "error: argument 1: SLarge is 1032 bytes, and at most 1024 are passed by value"),
            ("FS resultLarge", "error: the result: SLarge is 1032 bytes, and at most 1024 are passed by value"),
            ("FS noClass: nil", "error: argument 1 has no C type (SNoSuchClass)"),
            ("FS notOne: nil", "error: argument 1 has no C type (Object)"),
            ("FS pointerToNumber: nil", "error: argument 1 has no C type (Int32)"),
            ("FS root: nil", "error: argument 1 has no C type (CStruct)"),
            ("FS resultNoClass", "error: the result has no C type (SNoSuchClass)"),
        ]
        let fields: [(String, String, Int, [(String, String)])] = [
            ("i8", "Int8", 1, [("-129", "out of range"), ("128", "out of range")]), ("u8", "UInt8", 2, [("-1", "out of range"), ("256", "out of range")]),
            ("i16", "Int16", 3, [("-32769", "out of range"), ("32768", "out of range")]), ("u16", "UInt16", 4, [("-1", "out of range"), ("65536", "out of range")]),
            ("i32", "Int32", 5, [("-2147483649", "out of range"), ("2147483648", "out of range")]),
            ("u32", "UInt32", 6, [("-1", "out of range"), ("4294967296", "out of range")]),
            ("i64", "Int64", 7, [("-9223372036854775809", "out of range"), ("9223372036854775808", "out of range")]),
            ("u64", "UInt64", 8, [("-1", "negative"), ("18446744073709551616", "out of range")]),
        ]
        for (name, type, at, edges) in fields {
            for (v, why) in edges + [("1.0", "not an Integer"), ("nil", "not an Integer"), ("'1'", "not an Integer"), ("(1 bitShift: 70)", type == "UInt64" ? "out of range" : "out of range"),
                                     ("(1 bitShift: 70) negated", type == "UInt64" ? "negative" : "out of range")] {
                rows.append(("FS allEcho: (FS all \(name): \(v); yourself)", value("field \(at) of SAll (\(type)): \(why)")))
                rows.append(("FS allLeave: (FS all \(name): \(v); yourself)", pointer("field \(at) of SAll (\(type)): \(why)")))
            }
        }
        for (name, type, at, v, why) in [
            ("f32", "Float32", 9, "'x'", "not a Float"), ("f32", "Float32", 9, "nil", "not a Float"), ("f32", "Float32", 9, "1.0e300", "out of range for Float32"),
            ("f32", "Float32", 9, "16777217", "an Integer that does not convert exactly"), ("f64", "Double", 10, "9007199254740993", "an Integer that does not convert exactly"),
            ("f64", "Double", 10, "true", "not a Float"), ("flag", "CBool", 11, "1", "not true or false"), ("flag", "CBool", 11, "nil", "not true or false"),
            ("address", "ExternalAddress", 12, "4096", "not an ExternalAddress"),
            ("address", "ExternalAddress", 12, "(ExternalAddress basicNew setAddress: 4096 stamp: 1)", "an address of another launch, or freed"),
        ] {
            rows.append(("FS allEcho: (FS all \(name): \(v); yourself)", value("field \(at) of SAll (\(type)): \(why)")))
        }
        kts_calls_reset()
        try check(vm, rows, what: "refusals")
        #expect(kts_calls() == 0, "C was called \(kts_calls()) times")
        // Read-only by value is taken, and by pointer the largest too.
        try check(vm, [("(FS allEcho: FS all beReadOnly) i16", "-3"), ("FS sum: (SPair new a: 2; b: 3.5; yourself) beReadOnly", "5.5"),
                       ("FS largePointer: SLarge new", "0"), ("FS limit: SLimit new", "0"), ("FS limitValue: SLimit new. 7", "7")], what: "taken")
        #expect(kts_calls() == 10)
    }

    /// The numbers' rules are a plain argument's: every value at every
    /// integer and float type, by a binding of one argument and by a field.
    @Test(.weeklyUnderSanitizer("ForeignStructureTests.tables")) func aFieldTakesWhatAnArgumentTakes() throws {
        let vm = try structureShell()
        defer { _ = vm.close() }
        let edges = [7, 8, 15, 16, 31, 32, 53, 62, 63, 64, 70].flatMap { n in ["(1 bitShift: \(n))", "(1 bitShift: \(n)) - 1", "(1 bitShift: \(n)) + 1"] }
        let values = (edges + edges.map { "(\($0)) negated" } + ["0", "1", "-1", "0.0", "1.5", "-0.0", "1.0e38", "1.0e39", "1.0e300", "Float nan", "Float infinity", "nil", "true", "false", "'a'", "#a", "$a"])
        let types = [("i8", "i8"), ("u8", "u8"), ("i16", "i16"), ("u16", "u16"), ("i32", "i32"), ("u32", "u32"), ("i64", "i64"), ("u64", "u64echo"),
                     ("f32", "f32echo"), ("f64", "f64"), ("flag", "bool")]
        let list = "{" + values.map { "[\($0)]" }.joined(separator: ". ") + "}"
        var compared = 0, wrong: [String] = []
        for (field, plain) in types {
            let got = try fev(vm, """
            | bad n | bad := OrderedCollection new. n := 0.
            \(list) do: [:b | | v x y tail |
                v := b value. n := n + 1.
                tail := [:s | s copyFrom: (s indexOf: $:) + 2 to: s scalarCount].
                x := [(FT \(plain): v) printString] on: ForeignError do: [:e | tail value: e messageText].
                y := [(FS allEcho: (SAll new \(field): v; yourself)) \(field) printString] on: ForeignError do: [:e | tail value: (tail value: e messageText)].
                x = y ifFalse: [bad add: v printString , ' argument ' , x , ' field ' , y]].
            {n. bad asArray}
            """)
            compared += values.count
            if got != "#(\(values.count) #())" { wrong.append("\(field): \(got)") }
        }
        print("foreign structures fields as arguments: compared=\(compared) types=\(types.count) wrong=\(wrong.count)")
        #expect(wrong.isEmpty, "\(wrong.joined(separator: "\n"))")
    }

    /// A structure beside a buffer with a length, errno, several structures.
    @Test func besideTheOtherArguments() throws {
        let vm = try structureShell()
        defer { _ = vm.close() }
        let a = "(SPair new a: 1; b: 0.5; yourself)"
        try check(vm, [
            ("| c | c := SPair new a: 10; b: 20.0; yourself. {FS two: \(a) bytes: #[1 2 3] n: 3 and: c d: -2. c a. c b}", "#(35.5 1 0.5)"),
            ("FS two: \(a) bytes: #[1 2 3] n: 2 and: nil d: 0", "4.5"),
            ("FS two: \(a) bytes: #[1 2 3] n: 4 and: nil d: 0", "error: argument 3 of kts_two (the length of argument 2): 4 bytes where the buffer holds 3"),
            ("FS two: \(a) bytes: (ByteSpan on: #[9 1 2 9] from: 2 size: 2) n: 2 and: nil d: 0", "4.5"),
            ("{FS errno: \(a) e: 33. Foreign errno}", "#(1 33)"),
            ("| s | s := \(a). {FS two: s bytes: #[] n: 0 and: s d: 0. s a. s b}", "#(3.0 1 0.5)"),
            ("FS perform: #sum: with: \(a)", "1.5"),
        ], what: "beside others")
    }

    /// An address in a field: C's own, one of an ExternalBytes (kept as the
    /// object it was when C left it, a new one when C moved it), a freed one
    /// refused; and a `free` during a call waits for it.
    @Test func anAddressInAField() throws {
        let vm = try structureShell(workers: 3)
        defer { _ = vm.close() }
        let make = "m := ExternalBytes new: 8. 1 to: 8 do: [:i | m at: i put: i]. s := SBuffer new p: m asExternalAddress; n: 8; yourself. "
        try check(vm, [
            ("| m s | \(make)FS bufferSum: s hold: 0", "36"),
            ("| m s p | \(make)p := s p. {FS bufferMove: s by: 0. s p == p. s p memory == m}", "#(36 true true)"),
            ("| m s p | \(make)p := s p. {FS bufferMove: s by: 2. s p == p. s p address - p address. s n. s p memory. FS bufferSum: s hold: 0}", "#(36 false 2 6 nil 33)"),
            ("| m s | \(make)m free. FS bufferSum: s hold: 0",
             "error: argument 1 of kts_buffer_sum (SBuffer): field 1 of SBuffer (ExternalAddress): an address of freed memory, or outside its ExternalBytes"),
        ], what: "addresses")
        // The structure is dropped and its address too while C holds: only
        // the call keeps the memory, and a free waits for it.
        _ = try fev(vm, "| m s | \(make)FS box at: 1 put: s; at: 2 put: m. 0")
        let p = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("FS box at: 3 put: (FS bufferSum: (FS box at: 1) hold: 1). 0")], main: false))
        let t0 = Date()
        while kt_holding() == 0 && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
        try #require(kt_holding() == 1)
        _ = try fev(vm, "(FS box at: 1) p: nil. FS box at: 1 put: nil. 0")
        let q = try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string("(FS box at: 2) free. FS box at: 4 put: #freed. 0")], main: false))
        // The free has begun (the memory's stamp is taken) and waits.
        #expect(drive(vm, seconds: awayBound, margin: "foreign.structure.freeing") { (try? fev(vm, "((FS box at: 2) instVarAt: 5) stamp")) == "0" })
        for _ in 0..<3 { _ = try fev(vm, "Smalltalk primGarbageCollect. 0") }
        let uses = try fev(vm, "Foreign primUses: ((FS box at: 2) instVarAt: 5)"), freed = try fev(vm, "FS box at: 4")
        kt_release()
        #expect(drive(vm, seconds: awayBound, margin: "foreign.structure.free") { vm.state(of: p) == .terminated && vm.state(of: q) == .terminated })
        vm.release(p)
        vm.release(q)
        let after = try fev(vm, "{FS box at: 3. FS box at: 4. Foreign primUses: ((FS box at: 2) instVarAt: 5)}")
        print("foreign structures free: uses=\(uses) freedWhileHeld=\(freed) after=\(after)")
        #expect(uses == "1" && freed == "nil" && after == "#(36 #freed 0)")
    }

    /// Six callers at once, each with its own values, under a scavenge at
    /// every allocation, so that a caller stops for the others' while it
    /// makes its own objects, an old space alone, and relocation at
    /// every marking cycle: what a call makes ahead and what it writes back
    /// survive the collections its own allocations make.
    @Test(arguments: ["scavenge", "old", "relocation"]) func callersUnderStress(stress: String) throws {
        // By hand (`KAJO_STRUCTURE_HELD_LATE=1`, "scavenge"): the variant
        // `structureHeldLate` damages memory here (an assertion).
        var sw = ForeignTestSwitches()
        sw.structureHeldLate = ProcessInfo.processInfo.environment["KAJO_STRUCTURE_HELD_LATE"] == "1"
        let vm = try structureShell(sw, workers: 6, markingStress: stress == "relocation" ? "cycle" : "",
                                    relocationStress: stress == "relocation" ? "everycycle" : "", nurseryStress: stress == "scavenge" ? "scavenge" : "",
                                    nurseryKB: stress == "old" ? 0 : 256)
        defer { _ = vm.close() }
        // Nothing is compiled here: under a stop at every allocation one
        // expression compiled is 8000 stops, and the callers' text ran out
        // the bound under the address sanitizer.
        let rounds = stress == "scavenge" ? 60 : 300
        // The stress is made: a marking cycle takes the marker's own time,
        // and under the thread sanitizer in a loaded run one cycle took all
        // 300 rounds (the night of 2026-12-27). The callers go again until
        // two cycles are there.
        var wrong: [String] = [], batches = 0
        repeat {
            let ps = try (1...6).map { k in
                try #require(vm.spawn("caller:rounds:", receiver: "FS", arguments: [.int(Int64(k)), .int(Int64(rounds))], main: false))
            }
            #expect(drive(vm, seconds: awayBound, margin: "foreign.structure.stress") { ps.allSatisfy { vm.state(of: $0) == .terminated } })
            wrong += ps.map { p in vm.failure(of: p) ?? String(describing: vm.result(of: p)) }
            ps.forEach { vm.release($0) }
            batches += 1
        } while stress == "relocation" && vm.vm.markingCycleNow < 2 && batches < 20
        let young = vm.vm.youngTotals.collections, cycles = vm.vm.markingCycleNow, stops = vm.vm.counters.stops
        print("foreign structures stress=\(stress) rounds=\(rounds) batches=\(batches) callers=6 wrong=\(wrong) young=\(young) cycles=\(cycles) stops=\(stops)")
        #expect(wrong == Array(repeating: String(describing: Optional(ShellValue.int(0))), count: 6 * batches))
        // The stress was there.
        switch stress {
        case "scavenge": #expect(stops > 1000)
        case "relocation": #expect(cycles >= 2)
        default: break
        }
        #expect(vm.vm.foreignSpanSlotsHeldNow == 0)
    }

    /// The checking mode finds a byte written past a structure by pointer.
    @Test func theCheckingModeGuardsAStructure() throws {
        let lines = ReportLines()
        let vm = try structureShell(checking: true, report: { lines.add($0) })
        defer { _ = vm.close() }
        #expect(try fev(vm, "| s | s := SPair new. FS fill: s a: 3 b: 4.5 hold: 0. {s a. s b. FS sum: s}") == "#(3 4.5 7.5)")
        #expect(lines.all.isEmpty, "\(lines.all)")
        _ = try fev(vm, "FS over: SPair new. 0")
        #expect(lines.all == ["kajo: foreign check: kts_pair_over argument 1 (Pointer[SPair], 16 bytes): 1 byte written after its end (from +0 to +0)"], "\(lines.all)")
    }
}
}

private final class ReportLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ s: String) { lock.withLock { lines.append(s) } }
    var all: [String] { lock.withLock { lines } }
}
