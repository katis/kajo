// Calling C, part 4c, part 2 (docs/modules/ffi-views-errno.md): a
// `ByteSpan`, a part of a byte object, where a binding takes the object.
// C sees exactly the part, copied or where it lies; an `InOutBytes` part is
// all C writes and all that goes back; bytes around the part written during
// the call survive the copy back; the object is held by the VM for the
// call, whatever another Process stores into the span meanwhile; a declared
// length is checked against the span's size; every refusal is a value with
// its reason and calls nothing. Each runs interpreted and under the hot JIT.
// Broken variants: `spanWholeWords` (in the suite), `spanLengthOfObject`
// (in the suite), `spanNotRooted` (by hand: `KAJO_SPAN_NOT_ROOTED=1`).

import Foundation
import Testing
import ForeignTestFunctions
import KajoAOT
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// A subclass of `ByteSpan` (refused: a span is of exactly the class) and
/// the probes the tests run, as methods, so the hot JIT compiles them.
let spanProbeSource = """
Class { #name : #FTSpanSub, #superclass : #ByteSpan }

"""

let spanProbeClassSource = """
Class { #name : #FTSpanProbe, #superclass : #Object }

{ #category : #probes }
FTSpanProbe class >> objects [
\t"A small ByteArray (copied), a large one (where it lies), a String, a Symbol and a large String."
\t| small big ws str bigStr |
\tsmall := ByteArray new: 2048. 1 to: 2048 do: [:i | small at: i put: (i * 13 + 5) \\\\ 256].
\tbig := ByteArray new: 40000. 1 to: 40000 do: [:i | big at: i put: (i * 7 + 3) \\\\ 256].
\tws := WriteStream on: String new. 1 to: 1100 do: [:i | ws nextPut: (Character value: 33 + (i * 11 \\\\ 90))]. str := ws contents.
\tws := WriteStream on: String new. 1 to: 40000 do: [:i | ws nextPut: (Character value: 33 + (i * 3 \\\\ 90))]. bigStr := ws contents.
\t^ {small. big. str. str asSymbol. bigStr}
]

{ #category : #probes }
FTSpanProbe class >> spans: objects [
\t"Every span of the test, each with C's hash of the bytes copied out of it in Kajo (made once: the copies are the slow part)."
\t| out |
\tout := OrderedCollection new.
\tobjects do: [:o |
\t\t#(1 2 8 9 10) do: [:s |
\t\t\t#(0 1 7 8 9 1023 1024 1025) do: [:z | | sp |
\t\t\t\tsp := ByteSpan on: o from: s size: z.
\t\t\t\tout add: {sp. z. FT fnv: sp asByteArray n: z}]]].
\t^ out asArray
]

{ #category : #probes }
FTSpanProbe class >> sees: spans [
\t"How many spans C read otherwise than the bytes copied out of them in Kajo."
\t| bad |
\tbad := 0.
\tspans do: [:x | (FT fnv: (x at: 1) n: (x at: 2)) = (x at: 3) ifFalse: [bad := bad + 1]].
\t^ bad
]

{ #category : #probes }
FTSpanProbe class >> inOut: n start: s size: z [
\t"An InOutBytes span: C adds 3 to each byte of it; the answer is how many bytes of the object are not what they should be."
\t| b bad |
\tb := ByteArray new: n. 1 to: n do: [:i | b at: i put: i \\\\ 200].
\tFT addEach: (ByteSpan on: b from: s size: z) n: z d: 3.
\tbad := 0.
\t1 to: n do: [:i | (b at: i) = ((i between: s and: s + z - 1) ifTrue: [i \\\\ 200 + 3] ifFalse: [i \\\\ 200]) ifFalse: [bad := bad + 1]].
\t^ bad
]
"""

/// The kernel image with `FT`, a subclass of ByteSpan and the probes.
let spanImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + [
        ("FT.class.st", Array(foreignBindingSource.utf8), nil), ("FTSpanSub.class.st", Array(spanProbeSource.utf8), nil),
        ("FTSpanProbe.class.st", Array(spanProbeClassSource.utf8), nil),
    ]
    return try! KernelBuild.build(files).image
}()

/// A shell over the span image, interpreted or under the hot JIT.
func spanShell(_ switches: ForeignTestSwitches = ForeignTestSwitches(), hot: Bool, workers: Int = 2, checking: Bool = false,
               report: (@Sendable (String) -> Void)? = nil, image: [UInt8] = spanImage, stress: String = "") throws -> ShellVM {
    var o = Headless.Options()
    o.heapMiB = 256
    o.workers = workers
    o.stress = stress
    o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary],
                              switches: switches, checking: checking, report: report)
    if hot {
        switch JitSetups.make(mode: "hot", image: image, environment: jitServeSettings, library: checkoutLowerLibrary) {
        case .success(let setup): setup.apply(to: &o)
        case .failure(let f): throw ShellError.options("the hot JIT's set-up: \(f.word)")
        }
    }
    let vm = try ShellVM(image: image, options: o, callbacks: TestShell().callbacks)
    vm.start()
    return vm
}

let spanEngines = [false, true]


extension ForeignCSuites {
@Suite(.serialized) struct ForeignSpanTests {
    func spawnRaw(_ vm: ShellVM, _ expr: String) throws -> ShellProcess {
        try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false))
    }

    func held(_ margin: String) -> Bool {
        let t0 = Date()
        while kt_holding() == 0 && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
        printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
        return kt_holding() == 1
    }

    /// C sees exactly the span's bytes: ByteArray, String, Symbol, small
    /// (copied) and large (where it lies), starts 1, 2, 8, 9, 10, sizes 0,
    /// 1, 7, 8, 9, 1023, 1024, 1025; ten rounds of the calls, so the probe runs compiled
    /// under the hot JIT. Through 173 and once through 176.
    @Test(arguments: spanEngines)
    func cSeesExactlyTheSpansBytes(hot: Bool) throws {
        let vm = try spanShell(hot: hot)
        defer { _ = vm.close() }
        let c0 = vm.vm.counters
        // The spans and their copies' hashes are made once (that part is
        // a fixed amount of Kajo work: under the loaded sanitizer the first
        // form, a copy in every round, ran past `fev`'s 30 s), then each
        // span goes to C in ten rounds. The made spans' own C calls (200,
        // each over a copied ByteArray) are counted before the rounds.
        let made = try fevLong(vm, "FT box at: 1 put: (FTSpanProbe spans: FTSpanProbe objects). (FT box at: 1) size", margin: "foreign.span.sees.made")
        let c1 = vm.vm.counters
        let bad = try fevLong(vm, "| t bad | t := FT box at: 1. bad := 0. 10 timesRepeat: [bad := bad + (FTSpanProbe sees: t)]. bad", margin: "foreign.span.sees.rounds")
        let c = vm.vm.counters
        let spans = c[.foreignSpans] &- c1[.foreignSpans], direct = c[.foreignDirect] &- c1[.foreignDirect]
        #expect(made == "200", Comment(rawValue: made))
        _ = c0
        let by176 = try fev(vm, """
        | b sp | b := ByteArray new: 20. 1 to: 20 do: [:i | b at: i put: i].
        sp := ByteSpan on: b from: 3 size: 9.
        (FT fnv: (b copyFrom: 3 to: 11) n: 9) = (Foreign primCall: FT class >> #fnv:n: arguments: {sp. 9})
        """)
        print("foreign span sees hot=\(hot) bad=\(bad) spans=\(spans) direct=\(direct) by176=\(by176)")
        #expect(bad == "0")
        #expect(spans >= 10 * 5 * 5 * 8, "spans counted \(spans)")
        #expect(direct >= 10 * 2 * 5 * 8, "spans passed where they lie \(direct)")
        #expect(by176 == "true")
    }

    /// An `InOutBytes` span: C writes every byte of the span, and the bytes
    /// before and after it are as they were; small and large.
    @Test(arguments: spanEngines)
    func anInOutSpanWritesOnlyItsPart(hot: Bool) throws {
        let vm = try spanShell(hot: hot)
        defer { _ = vm.close() }
        var bad: [String] = []
        for (n, s, z) in [(16, 1, 16), (16, 4, 5), (16, 9, 8), (64, 2, 7), (64, 10, 0), (2048, 3, 1025), (40000, 5, 30001), (40000, 9, 8)] {
            let r = try fevLong(vm, "| bad | bad := 0. 3 timesRepeat: [bad := bad + (FTSpanProbe inOut: \(n) start: \(s) size: \(z))]. bad", margin: "foreign.span.inout")
            if r != "0" { bad.append("n=\(n) start=\(s) size=\(z): \(r)") }
        }
        print("foreign span inout hot=\(hot) bad=\(bad)")
        #expect(bad.isEmpty, "\(bad)")
    }

    /// C is held in a call of a small `InOutBytes` span (copied) while
    /// another Process writes the bytes on both sides of it; the copy back
    /// writes the span only, so both writes survive. The broken variant
    /// (`spanWholeWords`: the copy made and given back by whole words) puts
    /// the neighbours back as they were read before the call.
    @Test(arguments: [false, true], spanEngines)
    func neighboursWrittenDuringTheCallSurviveTheCopyBack(broken: Bool, hot: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.spanWholeWords = broken
        let vm = try spanShell(sw, hot: hot, workers: 3)
        defer { _ = vm.close() }
        _ = try fev(vm, "| b | b := ByteArray new: 16. FT box at: 1 put: b; at: 2 put: (ByteSpan on: b from: 4 size: 4). 0")
        let p = try spawnRaw(vm, "FT holdFill: (FT box at: 2) n: 4 seed: 7 hold: 1. 0")
        try #require(held("foreign.span.neighbours.held"))
        _ = try fev(vm, "(FT box at: 1) at: 3 put: 201; at: 8 put: 202. 0")
        kt_release()
        #expect(drive(vm, seconds: awayBound, margin: "foreign.span.neighbours.end") { vm.state(of: p) == .terminated })
        vm.release(p)
        let bytes = try fev(vm, "(FT box at: 1) asArray")
        print("foreign span neighbours broken=\(broken) hot=\(hot) bytes=\(bytes)")
        // Bytes 4 to 7 are the span (one word of the body holds bytes 1 to
        // 8, so the broken copy back takes both neighbours with it).
        let want = "#(0 0 201 7 8 9 10 202 0 0 0 0 0 0 0 0)"
        if broken { #expect(bytes != want, "the broken copy back kept the neighbours: \(bytes)") } else { #expect(bytes == want, Comment(rawValue: bytes)) }
    }

    /// The span's `bytes` slot stored into during the call: the bytes go
    /// back to the object the call was made with, which the VM held for the
    /// call (nothing else names it but a weak slot) through two full
    /// collections; the new object is untouched.
    @Test(arguments: spanEngines)
    func theObjectACallWasMadeWithIsHeldWhateverTheSpanSays(hot: Bool) throws {
        try slotStoredDuringTheCall(notRooted: false, hot: hot)
    }

    /// By hand (`KAJO_SPAN_NOT_ROOTED=1`): the broken variant
    /// `spanNotRooted`, whose copy back may write a freed entry (a verifier
    /// failure, a trap or the weak slot emptied).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SPAN_NOT_ROOTED"] == "1"))
    func theObjectNotHeldByHand() throws {
        try slotStoredDuringTheCall(notRooted: true, hot: false)
    }

    func slotStoredDuringTheCall(notRooted: Bool, hot: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.spanNotRooted = notRooted
        let vm = try spanShell(sw, hot: hot, workers: 3)
        defer { _ = vm.close() }
        _ = try fev(vm, """
        | b w | b := ByteArray new: 16. w := WeakArray new: 1. w at: 1 put: b.
        FT box at: 2 put: (ByteSpan on: b from: 4 size: 5); at: 3 put: w. 0
        """)
        // The Process that made the call reads the weak slot right after it
        // (no collection can finish between the two): after the call the
        // object is held by nothing.
        let p = try spawnRaw(vm, "FT holdFill: (FT box at: 2) n: 5 seed: 7 hold: 1. FT box at: 4 put: ((FT box at: 3) at: 1). 0")
        try #require(held("foreign.span.slot.held"))
        let other = try fev(vm, """
        (FT box at: 2) instVarAt: 1 put: (ByteArray new: 16). Smalltalk garbageCollect. Smalltalk garbageCollect.
        ((FT box at: 3) at: 1) isNil
        """)
        kt_release()
        #expect(drive(vm, seconds: awayBound, margin: "foreign.span.slot.end") { vm.state(of: p) == .terminated })
        vm.release(p)
        let first = try fev(vm, "| b | b := FT box at: 4. b isNil ifTrue: ['gone'] ifFalse: [b asArray]")
        let second = try fev(vm, "(FT box at: 2) bytes asArray")
        print("foreign span slot notRooted=\(notRooted) hot=\(hot) goneDuringCall=\(other) first=\(first) second=\(second)")
        #expect(other == "false", "the object was let go of during the call")
        #expect(first == "#(0 0 0 7 8 9 10 11 0 0 0 0 0 0 0 0)", Comment(rawValue: first))
        #expect(second == "#(0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0)", Comment(rawValue: second))
    }

    /// A declared length past the span's size is refused before C is called,
    /// though the object behind is longer; the broken variant
    /// (`spanLengthOfObject`: the object's count) calls C.
    @Test(arguments: [false, true], spanEngines)
    func aLengthIsCheckedAgainstTheSpansSize(broken: Bool, hot: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.spanLengthOfObject = broken
        let vm = try spanShell(sw, hot: hot)
        defer { _ = vm.close() }
        var rows: [String] = []
        for (expr, calls) in [("FT lsum: sp n: 10", 1), ("FT lsum: sp n: 11", broken ? 1 : 0), ("FT lsum: sp n: 0", 1),
                              ("FT lsumInOut: sp n: 11", broken ? 1 : 0), ("FT lsumAt: (ByteSpan on: e from: 5 size: 10) n: 11", 0),
                              ("FT lsumAt: (ByteSpan on: e from: 5 size: 10) n: 10", 1)] {
            kt_count_reset()
            let r = try fev(vm, """
            | b sp e | b := ByteArray new: 100. 1 to: 100 do: [:i | b at: i put: i]. sp := ByteSpan on: b from: 3 size: 10.
            e := ExternalBytes new: 64. e replaceFrom: 1 to: 64 with: (b copyFrom: 1 to: 64) startingAt: 1.
            [\(expr)] ensure: [e free]
            """)
            rows.append("\(expr) => \(r) calls=\(kt_count_now())")
            if kt_count_now() != UInt64(calls) { Issue.record("\(expr): \(kt_count_now()) calls (\(r)), want \(calls)") }
            if !broken && calls == 0 { #expect(r.contains("11 bytes where the buffer holds 10"), Comment(rawValue: r)) }
            if calls == 1 && expr.hasSuffix("n: 10") && !expr.contains("lsumAt") { #expect(r == "75", Comment(rawValue: r)) }
        }
        print("foreign span length broken=\(broken) hot=\(hot) \(rows)")
    }

    /// A span over a large object held by C: `become:` of the object is
    /// refused while held, of the span itself it is not; the object is
    /// listed as held (primitive 180).
    @Test(arguments: spanEngines)
    func becomeOfASpansObjectIsRefusedWhileHeld(hot: Bool) throws {
        let vm = try spanShell(hot: hot, workers: 3)
        defer { _ = vm.close() }
        _ = try fev(vm, "| b | b := ByteArray new: 40000. FT box at: 1 put: b; at: 2 put: (ByteSpan on: b from: 101 size: 1000). 0")
        let p = try spawnRaw(vm, "FT holdFill: (FT box at: 2) n: 1000 seed: 5 hold: 1. 0")
        try #require(held("foreign.span.become.held"))
        let heldObject = try fev(vm, "Foreign primHeld: (FT box at: 1)")
        let heldSpan = try fev(vm, "Foreign primHeld: (FT box at: 2)")
        let one = try fev(vm, "[(FT box at: 1) become: (ByteArray new: 3). 'done'] on: Error do: [:e | e messageText]")
        let two = try fev(vm, "[(FT box at: 2) become: (ByteSpan on: #[1 2 3] from: 1 size: 2). 'done'] on: Error do: [:e | e messageText]")
        kt_release()
        #expect(drive(vm, seconds: awayBound, margin: "foreign.span.become.end") { vm.state(of: p) == .terminated })
        vm.release(p)
        let wrong = try fev(vm, "| b bad | b := FT box at: 1. bad := 0. 1 to: 1000 do: [:i | (b at: 100 + i) = ((5 + i - 1) \\\\ 256) ifFalse: [bad := bad + 1]]. (b at: 100) + (b at: 1101) + bad")
        print("foreign span become hot=\(hot) heldObject=\(heldObject) heldSpan=\(heldSpan) one=\(one) two=\(two) wrong=\(wrong)")
        #expect(heldObject == "true" && heldSpan == "false")
        #expect(one.contains("C holds the body"), Comment(rawValue: one))
        #expect(two == "'done'", Comment(rawValue: two))
        #expect(wrong == "0", Comment(rawValue: wrong))
    }

    /// A span over an `ExternalBytes`: the address is the part's, its size
    /// the bytes left, and a free waits for the call (the call is a use of
    /// the memory while it lasts).
    @Test(arguments: spanEngines)
    func aSpanOfExternalBytesIsItsPart(hot: Bool) throws {
        let vm = try spanShell(hot: hot, workers: 3)
        defer { _ = vm.close() }
        let same = try fev(vm, """
        | e b | e := ExternalBytes new: 64. b := ByteArray new: 64. 1 to: 64 do: [:i | b at: i put: i * 3 \\\\ 256].
        e replaceFrom: 1 to: 64 with: b startingAt: 1. FT box at: 1 put: e.
        (FT fnvAt: (ByteSpan on: e from: 9 size: 10) n: 10) = (FT fnv: (b copyFrom: 9 to: 18) n: 10)
        """)
        let p = try spawnRaw(vm, "FT holdAt: (ByteSpan on: (FT box at: 1) from: 33 size: 8) n: 8 seed: 50 hold: 1. 0")
        try #require(held("foreign.span.external.held"))
        let uses = try fev(vm, "Foreign primUses: ((FT box at: 1) instVarAt: 5)")
        kt_release()
        #expect(drive(vm, seconds: awayBound, margin: "foreign.span.external.end") { vm.state(of: p) == .terminated })
        vm.release(p)
        let after = try fev(vm, "| e r | e := FT box at: 1. r := (e copyFrom: 32 to: 41) asArray. e free. r")
        print("foreign span external hot=\(hot) same=\(same) uses=\(uses) after=\(after)")
        #expect(same == "true")
        #expect(uses == "1")
        #expect(after == "#(96 50 51 52 53 54 55 56 57 123)", Comment(rawValue: after))
    }

    /// Every refusal is a value with its reason, and C is not called: the
    /// start and the size at minVal, maxVal, -1, 0 and one past the end, not
    /// SmallIntegers; the object nil, a span, of another class, read-only
    /// where `InOutBytes`; a subclass of `ByteSpan`; slots stored by
    /// `instVarAt:put:`; a span where `CString` is declared. Through 173
    /// and the reason through 175.
    @Test(arguments: spanEngines)
    func everyRefusalIsAValueAndCallsNothing(hot: Bool) throws {
        let vm = try spanShell(hot: hot)
        defer { _ = vm.close() }
        let minV = Int64(Oop.smallIntegerMin), maxV = Int64(Oop.smallIntegerMax)
        func span(_ b: String, _ s: String, _ z: String) -> String { "(ByteSpan basicNew setBytes: \(b) start: \(s) size: \(z))" }
        let b = "(ByteArray new: 10)"
        let rows: [(String, String)] = [
            ("FT lsum: \(span(b, "\(minV)", "1")) n: 1", "start \(minV) is before 1"),
            ("FT lsum: \(span(b, "\(maxV)", "1")) n: 1", "past the end of its bytes (start \(maxV), size 1, of 10 bytes)"),
            ("FT lsum: \(span(b, "-1", "1")) n: 1", "start -1 is before 1"),
            ("FT lsum: \(span(b, "0", "1")) n: 1", "start 0 is before 1"),
            ("FT lsum: \(span(b, "12", "0")) n: 0", "past the end of its bytes (start 12, size 0, of 10 bytes)"),
            ("FT lsum: \(span(b, "1", "\(minV)")) n: 0", "size \(minV) is negative"),
            ("FT lsum: \(span(b, "1", "\(maxV)")) n: 0", "past the end of its bytes (start 1, size \(maxV), of 10 bytes)"),
            ("FT lsum: \(span(b, "1", "-1")) n: 0", "size -1 is negative"),
            ("FT lsum: \(span(b, "1", "11")) n: 0", "past the end of its bytes (start 1, size 11, of 10 bytes)"),
            ("FT lsum: \(span(b, "2", "10")) n: 0", "past the end of its bytes (start 2, size 10, of 10 bytes)"),
            ("FT lsum: \(span(b, "(1 bitShift: 70)", "1")) n: 0", "start is not a SmallInteger"),
            ("FT lsum: \(span(b, "1", "1.5")) n: 0", "size is not a SmallInteger"),
            ("FT lsum: \(span(b, "nil", "1")) n: 0", "start is not a SmallInteger"),
            ("FT lsum: \(span("nil", "1", "0")) n: 0", "a ByteSpan over nil"),
            ("FT lsum: \(span(span(b, "1", "1"), "1", "0")) n: 0", "a ByteSpan over a ByteSpan"),
            ("FT lsum: \(span("(1 bitShift: 100)", "1", "1")) n: 0", "not a ByteArray or a String"),
            ("FT lsum: \(span("(Array new: 3)", "1", "1")) n: 0", "not a byte object"),
            ("FT lsumInOut: \(span("((ByteArray new: 3) beReadOnly)", "1", "1")) n: 0", "a read-only ByteArray"),
            ("FT lsumInOut: \(span("'abc' copy", "1", "1")) n: 0", "not a ByteArray"),
            ("FT lsum: (FTSpanSub basicNew setBytes: \(b) start: 1 size: 1) n: 0", "not a ByteArray or a String"),
            ("| sp | sp := ByteSpan on: \(b) from: 1 size: 3. sp instVarAt: 3 put: 99. FT lsum: sp n: 0", "past the end of its bytes (start 1, size 99, of 10 bytes)"),
            ("| sp | sp := ByteSpan on: \(b) from: 1 size: 3. sp instVarAt: 2 put: #a. FT lsum: sp n: 0", "start is not a SmallInteger"),
            ("FT strlen: (ByteSpan on: 'abc' from: 1 size: 2)", "a ByteSpan, where a CString is declared"),
            ("FT lsumAt: \(span("(ExternalAddress new)", "1", "0")) n: 0", "not an ExternalBytes"),
        ]
        var bad: [String] = []
        for (expr, want) in rows {
            kt_count_reset()
            let r = try fev(vm, expr)
            let why: String
            if expr.hasPrefix("FT lsum: (") || expr.hasPrefix("FT lsumInOut: (") {
                // The same value asked of primitive 175 (no call made there).
                let sel = expr.hasPrefix("FT lsumInOut:") ? "#lsumInOut:n:" : "#lsum:n:"
                let arg = String(expr.dropFirst(expr.hasPrefix("FT lsumInOut:") ? 14 : 9).dropLast(5))
                why = try fev(vm, "Foreign primWhy: FT class >> \(sel) arguments: {\(arg). 0}")
            } else { why = "-" }
            let ok = r.hasPrefix("error: ") && r.contains(want) && kt_count_now() == 0 && (why == "-" || why.contains(want))
            print("foreign span refusal hot=\(hot) expr=\(expr) got=\(r) why=\(why) calls=\(kt_count_now())")
            if !ok { bad.append("\(expr) => \(r) / \(why), \(kt_count_now()) calls (want \(want))") }
        }
        #expect(bad.isEmpty, "\(bad)")
    }

    /// The checking mode finds a write one byte before and one byte past a
    /// span, small and large; the object's bytes around the span are
    /// untouched (the copy took them).
    @Test(arguments: spanEngines)
    func theCheckingModeFindsAWriteBesideASpan(hot: Bool) throws {
        let lines = LineBox()
        let vm = try spanShell(hot: hot, checking: true, report: { lines.add($0) })
        defer { _ = vm.close() }
        var rows: [String] = []
        for n in [64, 40000] {
            let r = try fev(vm, """
            | b | b := ByteArray new: \(n). FT over: (ByteSpan on: b from: 9 size: 8) n: 8. FT under: (ByteSpan on: b from: 9 size: 8).
            (b at: 8) + (b at: 17)
            """)
            rows.append("n=\(n) r=\(r)")
            #expect(r == "0", Comment(rawValue: r))
        }
        let found = lines.all
        print("foreign span check hot=\(hot) \(rows) lines=\(found)")
        #expect(found.filter { $0.contains("written after its end") }.count == 2, "\(found)")
        #expect(found.filter { $0.contains("written before its start") }.count == 2, "\(found)")
    }

    /// The type checker reads a span where `ByteArray`, `InOutBytes` and
    /// `ExternalAddress` take it, and not where `Int32` does (the type
    /// checker's own test is `TypeCheckerTest>>testABindingTakesASpanWhereItTakesABuffer`).
    @Test func theTypeCheckerTakesASpanWhereABufferIsDeclared() throws {
        let vm = try spanShell(hot: false)
        defer { _ = vm.close() }
        let r = try fev(vm, "{ByteArray foreignTakes includes: #ByteSpan. InOutBytes foreignTakes includes: #ByteSpan. ExternalAddress foreignTakes includes: #ByteSpan. Int32 foreignTakes includes: #ByteSpan}")
        print("foreign span types \(r)")
        #expect(r == "#(true true true false)", Comment(rawValue: r))
    }
}
}

/// Lines a report closure was handed (the checking mode's findings).
final class LineBox: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    func add(_ s: String) { lock.lock(); lines.append(s); lock.unlock() }
    var all: [String] { lock.lock(); defer { lock.unlock() }; return lines }
}
