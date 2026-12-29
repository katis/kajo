// Symbol interning without a stop (docs/modules/symbol-interning.md): the
// suspected hole of the brief, the uniqueness, growth and re-interning
// tests, the method-cache test and the broken variants.

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif
import Synchronization
import Testing
@testable import KajoVM

let symbolInterningSrc = weakMarkingSrc + "\n" + """
method String asSymbol temps=0 prim=129
  push_nil
  return_top
end
method UndefinedObject internDrop: temps=0
  push_temp 0
  send asSymbol 0
  push_nil
  identical
  jump_if_false made
  push_int 1
  return_top
made:
  push_int 0
  return_top
end
"""

func internRuntime(_ src: String = symbolInterningSrc, background: Int = 1, _ change: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try Runtime(src, background: background, heapBlocks: 2048, start: false, configure: { c in
        c.nursery.bytes = 1024 * 1024
        c.nursery.age = 1
        c.marking.enabled = true
        c.marking.markerThread = false
        change(&c)
    })
}

extension Runtime {
    /// The host worker interns `s` by the slow path alone, as a worker
    /// whose lock-free lookup missed just before another worker's insert of
    /// the same bytes landed, and stores the answer into slot `i` of
    /// `holder` (a program's `H x: aString asSymbol`), holding it nowhere
    /// else.
    @discardableResult
    func internSlowInto(_ s: String, _ holder: Oop, _ i: Int) -> Oop {
        let str = vm.newString(s)
        return vm.host { w in
            let m = vm.machine(w)
            let sym = m.internSlow(str, m.om.byteObjectHash(str))
            if sym != .none { m.store(holder, i, sym, .instVarAtPut) }
            return sym
        }
    }
}

/// The brief's suspected hole: a worker's lookup misses, another worker
/// interns the same bytes and drops the Symbol, a scavenge with an initial
/// mark comes, and the first worker's second lookup (in the intern stop
/// before this module, under the lock since) finds the Symbol, a snapshot
/// entry held only by the bucket's weak slot, and hands it on. Stored into
/// an already scanned holder and dropped, it is swept under the holder
/// unless the second lookup keeps it alive.
private func secondLookupDuringMarking(keepAlive: Bool) throws -> (missed: UInt64, alive: Bool) {
    let rt = try internRuntime { c in c.testSwitches.internNoKeepAlive = !keepAlive }
    #expect(rt.runInt("internDrop:", oop: rt.vm.newString("zzHole")) == 0)  // made and dropped
    rt.run("mkWeakH")
    rt.scavenge()
    let h = rt.global(13)
    rt.vm.startCycle()
    _ = rt.vm.markStep(10_000_000)  // H, the table and the bucket scanned; the Symbol not marked
    let sym = rt.internSlowInto("zzHole", h, 0)  // the second lookup finds it
    _ = rt.vm.markStep(10_000_000)
    rt.vm.finalMark()
    let missed = rt.marking.missed
    if missed > 0 {
        rt.stop(verifyHeap: false)
        return (missed, false)
    }
    rt.vm.sweep()
    rt.scavenge()
    let alive = rt.vm.inspect { $0.isUsedReference(sym) } && rt.slot(h, 0) == sym
    rt.stop(verifyHeap: alive)
    return (missed, alive)
}

@Test func aSymbolTheSecondLookupFindsDuringMarkingIsKeptAlive() throws {
    let (missed, alive) = try secondLookupDuringMarking(keepAlive: true)
    #expect(missed == 0 && alive, "missed \(missed)")
    let (missedOff, aliveOff) = try secondLookupDuringMarking(keepAlive: false)
    #expect(missedOff > 0 || !aliveOff)
    print("broken variant internNoKeepAlive: the final mark missed \(missedOff), the Symbol alive \(aliveOff)")
}

// MARK: - part 3: uniqueness, re-interning, growth, the cache, the variants

let internAllSrc = symbolInterningSrc + "\n" + """
; nil internAll: strings -- an Array of the Symbols of the Strings
method UndefinedObject internAll: temps=3
  push_temp 0
  size
  push_int 1
  add
  store_temp 1
  push_lit @Array
  push_temp 1
  push_int 1
  sub
  send new: 1
  store_temp 2
  push_int 1
  store_temp 3
top:
  push_temp 3
  push_temp 1
  lt
  jump_if_false done
  push_temp 2
  push_temp 3
  push_temp 0
  push_temp 3
  send at: 1
  send asSymbol 0
  send at:put: 2
  pop
  push_temp 3
  push_int 1
  add
  store_temp 3
  jump top
done:
  push_temp 2
  return_top
end
; nil internAll: strings arrivals: a index: i -- the start gate: marks slot
; i of a, spins until every slot of a is marked (the last Process to
; arrive opens the gate for all), then interns the strings
method UndefinedObject internAll:arrivals:index: temps=1
  push_temp 1
  push_temp 2
  push_int 1
  send at:put: 2
  pop
again:
  push_int 1
  store_temp 3
check:
  push_temp 3
  push_temp 1
  size
  gt
  jump_if_true go
  push_temp 1
  push_temp 3
  send at: 1
  push_nil
  identical
  jump_if_true again
  push_temp 3
  push_int 1
  add
  store_temp 3
  jump check
go:
  push_nil
  push_temp 0
  send internAll: 1
  return_top
end
"""

/// `processes` Processes each intern `names` (each from its own Strings)
/// at once; answers each Process's Symbols, in `names` order. With `gate`
/// every Process waits at a start gate until all have arrived, so they
/// begin interning together instead of in the order they were spawned: a
/// round is then a race for the same bytes from its first name on (the
/// interning tests' drive, docs/modules/interning-tests.md).
private func internConcurrently(_ rt: Runtime, _ names: [String], processes: Int, gate: Bool = false) -> [[Oop]] {
    let arrivals = gate ? rt.vm.newArray(processes) : .none
    let ps = (0..<processes).map { i in
        gate ? rt.spawn("internAll:arrivals:index:", [rt.vm.newStringArray(names), arrivals, int(Int64(i + 1))])
             : rt.spawn("internAll:", [rt.vm.newStringArray(names)])
    }
    // A result is read only from a Process that answered (an unfinished
    // one's slot is nil: reading it as the Array trapped a debug build
    // under the sanitizer and twelve loops, `tsan-load` on b478aaf).
    guard rt.waitAllTerminated(underThreadSanitizer ? 3000 : 600) else {
        return ps.map { _ in Array(repeating: rt.image.nilObject, count: names.count) }
    }
    let out = ps.map { p -> [Oop] in
        let a = rt.vm.result(of: p)
        return rt.vm.inspect { om in (0..<names.count).map { om.load(a, $0) } }
    }
    for p in ps { rt.vm.release(p) }
    return out
}

/// Every answer has the bytes asked for, and every pair of answers for
/// the same bytes is the same object. Answers the number of bytes that
/// came back as more than one Symbol.
private func duplicates(_ rt: Runtime, _ names: [String], _ answers: [[Oop]]) -> Int {
    var dup = 0
    let wrong = rt.vm.inspect { om -> [String] in
        var out: [String] = []
        for (i, name) in names.enumerated() {
            let set = Set(answers.map { $0[i] })
            if set.count > 1 { dup += 1 }
            for s in set where !(s.isObject && om.header(s).classIndex == WellKnown.symbol && om.sameBytes(s, Array(name.utf8))) {
                out.append(name)
            }
        }
        return out
    }
    #expect(wrong.isEmpty, "answers that are not the Symbol of their bytes: \(wrong.prefix(5))")
    return dup
}

func internSymbolsRuntime(background: Int = 7, noSecondLookup: Bool = false, marker: Bool = true, slowAllocation: Bool = false,
                          _ change: (inout VMConfig) -> Void = { _ in }) throws -> Runtime {
    try Runtime(internAllSrc, background: background, heapBlocks: 4096, configure: { c in
        c.verifySymbols = true
        c.marking.enabled = true
        c.marking.markerThread = marker
        c.testSwitches.internNoSecondLookup = noSecondLookup
        c.testSwitches.internSlowAllocation = slowAllocation
        change(&c)
    })
}

/// N workers intern the same bytes and different bytes at once (rule 1).
/// Rounds go on until the race was seen: a second lookup found a Symbol
/// another worker had inserted after this one's miss (`foundUnderLock`),
/// at most 40 rounds. Every answer for the same bytes is one object, and
/// the symbol-table verifier ran and found nothing. Each round starts its
/// Processes at a gate, so the race is driven, not waited for (spawned one
/// after another they were in step only by chance and the weekly of
/// 2026-11-16 saw no race in 40 rounds).
@Test(arguments: [false, true])
func workersInterningTheSameBytesAtOnceGetOneSymbol(slowAllocation: Bool) throws {
    let t0 = now()
    let rt = try internSymbolsRuntime(slowAllocation: slowAllocation)
    var round = 0
    repeat {
        let names = (0..<300).map { "u\(round)_\($0)" } + (0..<100).map { "v\(round)_\($0 % 7)_\($0)" }
        let answers = internConcurrently(rt, names, processes: 8, gate: true)
        #expect(duplicates(rt, names, answers) == 0, "round \(round)")
        round += 1
    } while rt.vm.internCounters.foundUnderLock == 0 && round < 40
    let ic = rt.vm.internCounters
    #expect(ic.foundUnderLock > 0, "no round saw two workers race for the same bytes in \(round) rounds")
    if slowAllocation { #expect(ic.slowAllocations > 0 && ic.inserted > 0) }
    print("same bytes at once (slow allocation \(slowAllocation)): \(round) rounds, \(ic.inserted) inserted, \(ic.foundUnderLock) found under the lock, "
          + "\(ic.madeForNothing) made for nothing, \(ic.slowAllocations) made outside the lock, "
          + "\(rt.vm.counters[.internContended]) contended, longest hold \(ic.longestHoldNs) ns")
    _ = rt.vm.scavenge()
    #expect(rt.vm.internCounters.verifies > 0)
    #expect(rt.vm.counters[.symbolVerifierFailures] == 0, "\(rt.image.om.verifierReports.prefix(3))")
    #expect(rt.vm.counters[.internStops] == 0)
    rt.stop()
    print("same bytes at once (slow allocation \(slowAllocation)): body \(Double(now() - t0) / 1e9) s")
}

/// The broken variant: without the second lookup two workers that both
/// missed insert two Symbols of the same bytes; the duplicates come back to
/// the Processes and the symbol-table verifier reports them. The rounds
/// start at a gate, as above.
@Test func withoutTheSecondLookupTwoSymbolsOfTheSameBytesAppear() throws {
    let t0 = now()
    let rt = try internSymbolsRuntime(noSecondLookup: true)
    var round = 0, dup = 0
    repeat {
        let names = (0..<300).map { "d\(round)_\($0)" }
        dup += duplicates(rt, names, internConcurrently(rt, names, processes: 8, gate: true))
        round += 1
    } while dup == 0 && round < 40
    #expect(dup > 0, "no duplicate in \(round) rounds")
    _ = rt.vm.scavenge()
    print("broken variant internNoSecondLookup: \(dup) byte sequences answered by two Symbols in \(round) rounds; "
          + "\(rt.vm.counters[.symbolVerifierFailures]) verifier failures, first: \(rt.image.om.verifierReports.first ?? "-")")
    #expect(rt.vm.counters[.symbolVerifierFailures] > 0)
    #expect(rt.image.om.verifierReports.contains { $0.contains("two Symbols in the table") })
    rt.stop(verifyHeap: false)
    print("broken variant internNoSecondLookup: body \(Double(now() - t0) / 1e9) s")
}

/// Symbols dropped, collected and interned again across marking cycles:
/// odd rounds intern while a cycle marks (the keep-alive paths), even
/// rounds between cycles; every cycle frees the previous round's Symbols
/// (nothing holds them) and the next round makes new ones. Uniqueness
/// holds in every round and the verifiers find nothing.
@Test(arguments: [false, true])
func symbolsDroppedCollectedAndInternedAgainStayUnique(slowAllocation: Bool) throws {
    let rt = try internSymbolsRuntime(background: 3, marker: false, slowAllocation: slowAllocation)
    let names = (0..<200).map { "again\($0)" }
    var previous: [Oop] = []
    var renewed = 0
    for round in 0..<6 {
        if round % 2 == 1 { rt.vm.startCycle(); _ = rt.vm.markStep(1000) }
        let answers = internConcurrently(rt, names, processes: 4)
        #expect(duplicates(rt, names, answers) == 0, "round \(round)")
        if round % 2 == 1 { rt.finishCycle() } else { rt.vm.startCycle(); rt.finishCycle() }
        if !previous.isEmpty { renewed += zip(previous, answers[0]).filter { $0 != $1 }.count }
        previous = answers[0]
    }
    // Rounds after a cycle that freed the previous Symbols made new ones.
    #expect(renewed > 0)
    #expect(rt.marking.missed == 0)
    #expect(rt.vm.counters[.symbolVerifierFailures] == 0, "\(rt.image.om.verifierReports.prefix(3))")
    rt.stop()
}

/// A bucket grown through every size to 4095 Symbols, and the one past it:
/// primitive 129 fails (the method's fallback answers nil here; the
/// kernel's `asSymbol` reports `primitiveFailed`), a value and not a trap.
/// Filling one bucket is quadratic (every insert scans it), and a debug
/// build under ThreadSanitizer and twelve loops did not finish in 600 s
/// (`tsan-load` on b478aaf): under the sanitizer the bucket is grown to
/// 64 (4, 8, 16, 32, 64) and the refusal is left to every other build.
@Test func aBucketGrowsThroughEverySizeAndTheOnePastItIsRefused() throws {
    // The verifier runs once at the end, not at every stop of 4095 inserts
    // (O(Symbols) each: 369 s under the sanitizer with it on).
    let rt = try internSymbolsRuntime(background: 1, marker: false) { $0.verifySymbols = false }
    let table = rt.image.symbolTable
    func bucket(_ s: String) -> Int { Int(truncatingIfNeeded: utf8Hash(s.utf8)) & (SymbolTable.buckets - 1) }
    let b = bucket("fill0")
    let used = rt.vm.inspect { om -> Int in
        let k = om.load(table, b)
        return k == rt.image.nilObject ? 0 : (0..<Int(om.count(of: k))).filter { om.load(k, $0) != rt.image.nilObject }.count
    }
    let full = !underThreadSanitizer
    let need = full ? SymbolTable.maxBucket - used + 1 : max(0, 64 - used)
    // About 4 million candidates: hashed from a byte buffer, not Strings
    // (a debug build spent 30 s making them).
    var names: [String] = []
    var i = 0
    var buf: [UInt8] = Array("fill".utf8)
    while names.count < need {
        buf.removeSubrange(4...)
        var d = i, digits: [UInt8] = []
        repeat { digits.append(UInt8(48 + d % 10)); d /= 10 } while d > 0
        buf.append(contentsOf: digits.reversed())
        if Int(truncatingIfNeeded: utf8Hash(buf)) & (SymbolTable.buckets - 1) == b { names.append(String(decoding: buf, as: UTF8.self)) }
        i += 1
    }
    let growths0 = rt.vm.internCounters.growths
    let answers = internConcurrently(rt, names, processes: 1)[0]
    let size = rt.vm.inspect { om in Int(om.count(of: om.load(table, b))) }
    if full {
        #expect(answers.dropLast().allSatisfy { $0 != rt.image.nilObject })
        #expect(answers.last == rt.image.nilObject, "the Symbol past a full bucket of 4095")
        #expect(size == SymbolTable.maxBucket)
    } else {
        #expect(answers.allSatisfy { $0 != rt.image.nilObject })
        #expect(size >= 64)
    }
    // 4, 8, ..., 2048, 4095 from wherever the bucket stood.
    #expect(rt.vm.internCounters.growths > growths0)
    let problems = rt.vm.inspect { $0.verifySymbolTable(table) }
    #expect(problems.isEmpty, "\(problems.prefix(3))")
    rt.stop()
}

let lookupCountSrc = internAllSrc + "\n" + """
method UndefinedObject lookup: temps=0 prim=135
  push_nil
  return_top
end
; nil countFound: aString arrivals: a index: i done: d ceiling: c -- marks
; slot i of a (it has arrived), then looks aString up until slot 1 of d is
; set (the insert is over). Answers how many lookups found a Symbol and
; leaves the lookups it made in slot i of a; while it looks the slot is one
; more than the lookups made so far, for who waits on them. A reader that makes c lookups
; with d still unset answers -1 - found: the hang's end, a failed check.
method UndefinedObject countFound:arrivals:index:done:ceiling: temps=3
  push_int 0
  store_temp 5
  push_int 0
  store_temp 6
  push_temp 1
  push_temp 2
  push_int 1
  send at:put: 2
  pop
top:
  push_temp 3
  push_int 1
  send at: 1
  push_nil
  identical
  jump_if_false over
  push_temp 6
  push_temp 4
  lt
  jump_if_false ceiling
  push_nil
  push_temp 0
  send lookup: 1
  push_nil
  identical
  jump_if_false hit
  jump next
hit:
  push_temp 5
  push_int 1
  add
  store_temp 5
next:
  push_temp 6
  push_int 1
  add
  store_temp 6
  push_temp 1
  push_temp 2
  push_temp 6
  push_int 1
  add
  send at:put: 2
  pop
  jump top
over:
  push_temp 5
  store_temp 7
  jump out
ceiling:
  push_int 0
  push_temp 5
  sub
  push_int 1
  sub
  store_temp 7
out:
  push_temp 1
  push_temp 2
  push_temp 6
  send at:put: 2
  pop
  push_temp 7
  return_top
end
; nil internAll: strings after: a thenMark: d -- spins until every slot of a
; is marked (every reader has arrived), interns the strings, then sets slot
; 1 of d (the insert is over)
method UndefinedObject internAll:after:thenMark: temps=1
again:
  push_int 1
  store_temp 3
check:
  push_temp 3
  push_temp 1
  size
  gt
  jump_if_true go
  push_temp 1
  push_temp 3
  send at: 1
  push_nil
  identical
  jump_if_true again
  push_temp 3
  push_int 1
  add
  store_temp 3
  jump check
go:
  push_nil
  push_temp 0
  send internAll: 1
  push_temp 2
  push_int 1
  push_int 1
  send at:put: 2
  pop
  return_top
end
"""

/// What the six readers of one round read.
private struct LookupRound {
    /// Lookups of six NUL bytes that answered a Symbol.
    let found: Int64
    /// Lookups the readers made, all of them across the insert.
    let lookups: Int64
    /// Readers that reached their ceiling with the insert not over.
    let atCeiling: Int
}

/// Holds the broken insert between its store and its fill until a reader has
/// made a whole lookup since the store, which its slot of the arrivals says:
/// two more than at the store, since the first may have begun before it.
private final class FillHold: @unchecked Sendable {
    static let ceilingUs = 120_000_000
    private let vm: VM, om: ObjectMemory, arrivals: Oop, readers: Int
    private let hook: UnsafeMutablePointer<NativeWrapperHook>
    /// What the hold ended with: "" until it ran.
    private let said = Mutex<(line: String, looked: Bool)>(("", false))
    var line: String { said.withLock { $0.line } }
    var looked: Bool { said.withLock { $0.looked } }

    init(_ vm: VM, _ om: ObjectMemory, arrivals: Oop, readers: Int) {
        self.vm = vm
        self.om = om
        self.arrivals = arrivals
        self.readers = readers
        hook = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        hook.initialize(to: NativeWrapperHook())
        unsafe hook.pointee.context = Unmanaged.passUnretained(self).toOpaque()
        unsafe hook.pointee.at = { ctx, k, v in
            guard k == internHoldHookKind else { return }
            unsafe Unmanaged<FillHold>.fromOpaque(ctx!).takeUnretainedValue().hold(seconds: Double(v) / 1e6)
        }
        vm.setNativeWrapperHook(hook)
    }

    /// On the inserter's own thread, inside the VM. It cannot park: it holds
    /// the intern lock. No stop is asked for in this test; one would park the
    /// readers, and the ceiling's line says whether there was one.
    private func hold(seconds: Double) {
        func slots() -> [Int64] { (0..<readers).map { om.load(arrivals, $0).smallIntegerValue } }
        let before = slots(), t0 = now()
        let looked = eventually(seconds, margin: "symbol.fill.looked") { zip(slots(), before).contains { $0 >= $1 + 2 } }
        let stop = unsafe vm.state.pointee.flag.pointee.load(ordering: .relaxed) & 1 != 0
        said.withLock { $0 = ("held \(Double(now() - t0) / 1e6) ms looked=\(looked) slots=\(before) to \(slots()) stopAsked=\(stop)", looked) }
    }

    func remove() {
        vm.setNativeWrapperHook(nil)
        hook.deallocate()
    }
}

private func environmentInt(_ name: String) -> Int64? {
    guard let v = getenv(name) else { return nil }
    return Int64(String(cString: v))
}

/// Rule 2: a lookup never reads a Symbol that is not whole. Readers look up
/// six NUL bytes, which no Symbol has, in the bucket where a seventh
/// Process inserts six other bytes. In the broken variant the insert stores
/// the Symbol before filling it and is held between the two until a reader has
/// looked (`FillHold`): a lock-free lookup compares the zero fill and answers
/// a Symbol for bytes nobody interned. It used to sleep 20 ms there, and a
/// loaded gate read 0: no reader had looked in them (2026-12-28).
///
/// The order is the test's (docs/decisions/76-weekly-1207-failures.md: the
/// readers used to make a fixed 300 000 lookups, 12 ms in a release build,
/// of which the test slept 5 before it spawned the inserter; a late
/// inserter found no reader looking). Each reader marks its arrival and
/// looks up until the inserter says its insert is over; the inserter waits
/// for every reader's mark first. So every reader's loop begins before the
/// insert and ends after it, whatever the build's speed and the load.
/// `KAJO_INTERN_LOOKUP_DELAY_US`, by hand: a sleep before the inserter is
/// spawned, the condition under which the old helper read 0 (200 000: 10
/// rounds of 10). `KAJO_INTERN_LOOKUP_CEILING`, by hand: the readers'
/// ceiling (1000 must fail the test with the ceiling's message).
private func lookupsDuringAnInsert(publishBeforeFill: Bool) throws -> LookupRound {
    let rt = try Runtime(lookupCountSrc, background: 7, heapBlocks: 4096, configure: { c in
        c.testSwitches.internPublishBeforeFill = publishBeforeFill
        c.testSwitches.internPauseUs = FillHold.ceilingUs
    })
    func bucket(_ b: [UInt8]) -> Int { Int(truncatingIfNeeded: utf8Hash(b)) & (SymbolTable.buckets - 1) }
    let zeros = [UInt8](repeating: 0, count: 6)
    var i = 0
    while bucket(Array(String(format: "q%05d", i).utf8)) != bucket(zeros) { i += 1 }
    let name = String(format: "q%05d", i)
    let z = rt.vm.newString(String(decoding: zeros, as: UTF8.self))
    let readerCount = 6
    let arrivals = rt.vm.newArray(readerCount)
    let done = rt.vm.newArray(1)
    let fill = publishBeforeFill ? FillHold(rt.vm, rt.image.om, arrivals: arrivals, readers: readerCount) : nil
    // A hang's end, not a size, and under the wait's 600 s in each build: a
    // lookup takes 40 ns in a release build (16 s for the ceiling) and 30
    // microseconds in a checked one (30 s), where a round needs about a
    // hundred lookups a reader.
    let ceiling = environmentInt("KAJO_INTERN_LOOKUP_CEILING") ?? (checkedBuild || underThreadSanitizer ? 1_000_000 : 400_000_000)
    let readers = (0..<readerCount).map { r in
        rt.spawn("countFound:arrivals:index:done:ceiling:", [z, arrivals, int(Int64(r + 1)), done, int(ceiling)])
    }
    if let delay = environmentInt("KAJO_INTERN_LOOKUP_DELAY_US"), delay > 0 { usleep(UInt32(truncatingIfNeeded: delay)) }
    let inserter = rt.spawn("internAll:after:thenMark:", [rt.vm.newStringArray([name]), arrivals, done])
    // A wait that ran out, or a reader with no answer, is a failed check
    // already recorded: nothing is summed from it.
    let ended = rt.waitAllTerminated(600)
    if let fill {
        print("intern-lookup fill \(fill.line)")
        if ended && !fill.looked {
            Issue.record("no reader made a lookup between the broken insert's store and its fill in \(FillHold.ceilingUs / 1_000_000) s: \(fill.line)")
        }
        if ended { fill.remove() }
    }
    let answers = ended ? readers.map { rt.result($0) } : []
    if !ended || answers.contains(Int64.min) {
        rt.stop(verifyHeap: false)
        return LookupRound(found: 0, lookups: 0, atCeiling: readerCount)
    }
    let lookups = rt.vm.inspect { om in (0..<readerCount).map { om.load(arrivals, $0).smallIntegerValue } }.reduce(0, +)
    let atCeiling = answers.filter { $0 < 0 }.count
    let found = answers.map { $0 < 0 ? -1 - $0 : $0 }.reduce(0, +)
    if atCeiling > 0 {
        Issue.record("\(atCeiling) of \(readerCount) readers made \(ceiling) lookups and the insert was not over (publishBeforeFill \(publishBeforeFill))")
    }
    for p in readers + [inserter, arrivals, done] { rt.vm.release(p) }
    rt.stop(verifyHeap: !publishBeforeFill)
    return LookupRound(found: found, lookups: lookups, atCeiling: atCeiling)
}

@Test func aLookupNeverReadsASymbolBeforeItIsWhole() throws {
    let whole = try lookupsDuringAnInsert(publishBeforeFill: false)
    #expect(whole.found == 0)
    #expect(whole.lookups > 0, "no reader looked across the insert")
    print("intern-lookup variant=whole found=\(whole.found) lookups=\(whole.lookups) atCeiling=\(whole.atCeiling)")
    // The broken variant is a data race by construction (bytes written
    // while readers compare them): skipped under the sanitizer only.
    if !underThreadSanitizer {
        let broken = try lookupsDuringAnInsert(publishBeforeFill: true)
        #expect(broken.found > 0)
        print("broken variant internPublishBeforeFill: \(broken.found) lookups of six NUL bytes answered a Symbol"
              + " (of \(broken.lookups) across the insert)")
    }
}

/// By hand (`KAJO_INTERN_LOOKUP_ROUNDS=<n>`, with `KAJO_INTERN_LOOKUP_DELAY_US`):
/// the broken variant n times, a line a round. The evidence of the order's
/// fix: found is above 0 at every delay.
@Test(.enabled(if: environmentInt("KAJO_INTERN_LOOKUP_ROUNDS") != nil))
func theBrokenInsertIsSeenWhateverTheDelayByHand() throws {
    for round in 1...Int(environmentInt("KAJO_INTERN_LOOKUP_ROUNDS") ?? 1) {
        let r = try lookupsDuringAnInsert(publishBeforeFill: true)
        print("intern-lookup round=\(round) delay_us=\(environmentInt("KAJO_INTERN_LOOKUP_DELAY_US") ?? 0) found=\(r.found)"
              + " lookups=\(r.lookups) atCeiling=\(r.atCeiling)")
        #expect(r.found > 0 && r.atCeiling == 0)
    }
}

/// Rule 8, the method cache: a line names a selector by its entry. A
/// Symbol's entry is freed only by the old-space sweep, applied at a pause
/// every worker notes (each flushes its cache when it next looks), so no
/// line can name a freed and reused entry. A line is planted on worker 1
/// for a Symbol nothing holds; after the cycle that frees it, worker 1's
/// first slice has flushed the line, and the bytes interned again are a
/// new Symbol whose `perform:` does not find the planted method. `second`:
/// planted in the line's second entry.
@Test(arguments: [false, true])
func aSelectorCollectedAndInternedAgainFindsNoStaleLine(second: Bool) throws {
    let rt = try internRuntime(internAllSrc + "\n" + """
    method UndefinedObject zzPlanted temps=0
      push_int 66
      return_top
    end
    method Object perform: temps=0 prim=86
      push_int -2
      return_top
    end
    method UndefinedObject doesNotUnderstand: temps=0
      push_int -1
      return_top
    end
    method UndefinedObject performIt: temps=0
      push_nil
      push_temp 0
      send asSymbol 0
      send perform: 1
      return_top
    end
    """)
    #expect(rt.runInt("internDrop:", oop: rt.vm.newString("zzGone")) == 0)
    let goneString = rt.vm.newString("zzGone"), plantedString = rt.vm.newString("zzPlanted")
    let gone = rt.vm.host { w in rt.vm.machine(w).intern(goneString) }
    let planted = rt.vm.host { w -> Oop in
        let m = rt.vm.machine(w)
        let sel = m.intern(plantedString)
        return rt.image.lookup(classIndexOf(m.om, rt.image.nilObject.raw), sel) ?? .none
    }
    try #require(planted != .none)
    let line = rt.vm.host { _ -> Int in
        let w = rt.vm.state.worker(1)
        let cls = classIndexOf(rt.image.om, rt.image.nilObject.raw)
        let i = cacheIndex(cls, gone.raw), cache = w.pointee.interp.cache
        cacheFill(cache, InterpreterState.cacheEntries, i, cls, gone.raw, planted.raw)
        // A pair no send asks for, over it: the planted one moves to the second entry.
        if second { cacheFill(cache, InterpreterState.cacheEntries, i, UInt64(Header.maxClassIndex), gone.raw, planted.raw) }
        let at = i + (second ? InterpreterState.cacheLines : 0)
        precondition(cache[at].classIndex == cls && cache[at].selector == gone.raw)
        return at
    }
    rt.vm.startCycle()
    rt.finishCycle()
    #expect(rt.vm.inspect { !$0.isUsedReference(gone) || $0.header(gone).classIndex != WellKnown.symbol })
    #expect(rt.runInt("performIt:", oop: rt.vm.newString("zzGone")) == -1)  // not 66
    let still = rt.vm.host { _ in rt.vm.state.worker(1).pointee.interp.cache[line].selector == gone.raw }
    #expect(!still, "worker 1's line for the freed Symbol survived the pause")
    rt.stop()
}
