// What the resolving of a binding has read of the heap, a structure's class
// and its layout, is rooted before the library is opened
// (docs/modules/blocking-epoch.md, found by the review's first reading;
// FFI-43). The opening is a blocking region: other workers run, store into
// the class and collect meanwhile, and a region that lets the epoch pass lets
// their collections end, so an entry that no root names is free, and given out
// again, before the library is open. The table would then root the new object
// in the old one's entry and take the old layout for the class's own.
//
// The VM is driven by hand: the resolving Process runs on worker 1, on a
// thread of its own, and is held inside the region by the switch
// `whileOpening`; everything else runs on the test's thread, on worker 2, so
// the order is made and nothing waits for a clock.

import Foundation
import Synchronization
import Testing
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

private let source = """
Class { #name : #ResolveProbe, #superclass : #Object, #classVars : [ 'Kept', 'Why' ] }

{ #category : #a }
ResolveProbe class >> library [
\t<library: ''>
]

{ #category : #a }
ResolveProbe class >> length: s <Pointer[SChg]> max: n <UInt64> ^<UInt64> [
\t"The bytes before the first 0, of a C library every system has."
\t<cfunction: 'strnlen'>
]

{ #category : #a }
ResolveProbe class >> missing: s <Pointer[SChg]> ^<UInt64> [
\t<cfunction: 'kajo_no_such_function'>
]

{ #category : #a }
ResolveProbe class >> prepare [
\t"A layout of this worker's nursery, made as a redefinition makes one."
\tKept := SChg new a: -2; b: 7; yourself.
\tSChg setLayout: {#[12 7 7 13] copy beReadOnly} beReadOnly.
\t^ 0
]

{ #category : #a }
ResolveProbe class >> retype [
\t"The first field an Int32."
\tSChg setLayout: {#[12 5 7 13] copy beReadOnly} beReadOnly.
\t^ 0
]

{ #category : #a }
ResolveProbe class >> length [
\t"What C read, or -1 and why it was not called."
\tWhy := nil.
\t^ [self length: Kept max: 64] on: ForeignError do: [:e | Why := e messageText. -1]
]

{ #category : #a }
ResolveProbe class >> missing [
\tWhy := nil.
\t^ [self missing: Kept] on: ForeignError do: [:e | Why := e messageText. -1]
]

{ #category : #a }
ResolveProbe class >> nowhere [
\tWhy := nil.
\t^ [ResolveNowhere length: Kept] on: ForeignError do: [:e | Why := e messageText. -1]
]

{ #category : #a }
ResolveProbe class >> why [
\t^ Why
]
"""

/// The same binding of a library there is none of.
private let nowhere = """
Class { #name : #ResolveNowhere, #superclass : #Object, #classVars : [ 'Why' ] }

{ #category : #a }
ResolveNowhere class >> library [
\t<library: '/kajo/no/such/library.dylib'>
]

{ #category : #a }
ResolveNowhere class >> length: s <Pointer[SChg]> ^<UInt64> [
\t<cfunction: 'strlen'>
]
"""

private let image: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + structureClasses
        + [("FS.class.st", Array(structureBindingsSource.utf8), nil), ("ResolveProbe.class.st", Array(source.utf8), nil),
           ("ResolveNowhere.class.st", Array(nowhere.utf8), nil)]
    return try! KernelBuild.build(files).image
}()

/// a = -2 as an Int64 and b = 7: eight bytes of 0xFE and 0xFF, then the 7.
private let oldLength: Int64 = 9
/// a = -2 as an Int32: four bytes, then the padding's 0.
private let newLength: Int64 = 4

private final class Driven {
    let img: Image
    let vm: VM
    let probe: Oop
    let structure: Oop

    init(_ switches: ForeignTestSwitches, engine: ForeignEngine = KajoForeign.engine, libraries: [String: [String: UInt]] = [:]) throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 3
        o.foreign = ForeignConfig(engine: engine, libraries: libraries, switches: switches)
        var (vc, oc) = try Headless.configs(o).get()
        // Its stop after a collection would wait for the region.
        vc.young.verify = false
        oc.onVerifyFailure = .record
        img = try Image.load(image: image, config: oc)
        vm = VM(image: img, config: vc)
        probe = img.om.classOop(img.classIndex(named: "ResolveProbe")!)
        structure = img.om.classOop(img.classIndex(named: "SChg")!)
        #expect(vm.hasYoungCollection)
    }

    /// The class's layout, read with no stop.
    var layout: Oop { img.om.load(structure, ForeignStructureClass.layout) }
    var layoutKinds: [UInt8] {
        let b = img.om.load(layout, 0)
        return (0..<Int(img.om.count(of: b))).map { img.om.loadByte(b, $0) }
    }

    func start(_ selector: String) throws -> Oop { try #require(vm.spawn(receiver: probe, selector: selector)) }
    func turn(_ worker: Int) { while vm.runOneSlice(worker: worker) {} }
    func run(_ selector: String, worker: Int = 2) throws -> Oop {
        let p = try start(selector)
        turn(worker)
        defer { vm.release(p) }
        return vm.result(of: p)
    }
    func number(_ selector: String) throws -> Int64 {
        let v = try run(selector)
        return v.isSmallInteger ? v.smallIntegerValue : Int64.min
    }
    func why() throws -> String {
        let v = try run("why")
        guard v.isObject, img.om.isBytes(v) else { return "-" }
        return String(decoding: img.om.bytes(of: v), as: UTF8.self)
    }
    /// The pending roots held now, and those of them the bindings' table counts.
    var roots: (all: Int, table: Int) {
        unsafe (vm.state.pointee.pending.pointee.count, vm.state.pointee.life.foreign.tableRoots.load(ordering: .sequentiallyConsistent))
    }
    func end() {
        vm.terminateAll()
        turn(1)
        // A debug build's look at the way from the reading to the roots
        // (`noStopBegins`) fails as the stop verifier does.
        #expect(vm.counters[.stopVerifierFailures] == 0, "\(img.om.verifierReports.prefix(3))")
        vm.destroy()
        img.destroy()
    }
}

private final class Opening: @unchecked Sendable {
    let entered = Atomic<Bool>(false), goOn = Atomic<Bool>(false), left = Atomic<Bool>(false)
    let collected = Atomic<Bool>(false)
}

/// The ceiling of a wait: a failure of its own.
private func wait(_ what: String, _ cond: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(600)
    while !cond() {
        if Date() > end {
            Issue.record("600 s without: \(what)")
            return false
        }
        usleep(200)
    }
    return true
}

private struct Resolved {
    /// The nursery's collection ended while the opening was held.
    var ended = false
    /// The entry of the layout that was read is free after it.
    var freed = false
    /// The class's new layout that lies in that entry, by how many were made.
    var takenAt: Int? = nil
    var first: Int64 = 0, why = "", second: Int64 = 0
}

/// Worker 1 reads SChg's layout and is held in the region; the class gets
/// another layout, and the nursery of the first is collected. Where that
/// freed its entry, layouts are made until one lies in it. Then the library is
/// opened, C called, and called again.
private func changeWhileTheLibraryOpens(_ switches: ForeignTestSwitches = ForeignTestSwitches()) throws -> Resolved {
    let opening = Opening()
    var sw = switches
    sw.whileOpening = {
        // The first opening alone: a later one has nothing to meet.
        if opening.entered.exchange(true, ordering: .acquiringAndReleasing) { return }
        while !opening.goOn.load(ordering: .acquiring) { usleep(200) }
    }
    let d = try Driven(sw)
    #expect(try d.number("prepare") == 0)
    let old = d.layout
    let call = try d.start("length")
    nonisolated(unsafe) let vm = d.vm
    // Whatever throws below: the threads are let go and waited for, and the
    // VM ends.
    var collecting = false
    defer {
        opening.goOn.store(true, ordering: .releasing)
        if wait("the end of worker 1's thread", { opening.left.load(ordering: .acquiring) }),
           !collecting || wait("the end of the collecting thread", { opening.collected.load(ordering: .acquiring) }) {
            d.vm.release(call)
            d.end()
        }
    }
    Thread {
        while vm.runOneSlice(worker: 1) {}
        opening.left.store(true, ordering: .releasing)
    }.start()
    var r = Resolved()
    if wait("the opening", { opening.entered.load(ordering: .acquiring) }) {
        #expect(try d.number("retype") == 0)
        #expect(d.layout != old)
        // On a thread of its own: it answers when it has ended, and would
        // stand here if the region's worker kept its epoch word.
        collecting = true
        Thread {
            vm.collectYoung(worker: 2)
            opening.collected.store(true, ordering: .releasing)
        }.start()
        r.ended = wait("the end of the collection, the opening held", { opening.collected.load(ordering: .acquiring) })
        if !r.ended {
            opening.goOn.store(true, ordering: .releasing)
            _ = wait("the end of the collection", { opening.collected.load(ordering: .acquiring) })
        }
        #expect(!opening.left.load(ordering: .acquiring) || !r.ended)
        r.freed = EntryState.isFree(d.img.om.stateWord(old.raw))
        var made = 1
        while r.freed && r.takenAt == nil && made < 100_000 {
            #expect(try d.number("retype") == 0)
            made += 1
            if d.layout == old { r.takenAt = made }
        }
    }
    opening.goOn.store(true, ordering: .releasing)
    if wait("the end of the first call", { opening.left.load(ordering: .acquiring) }) {
        let v = d.vm.result(of: call)
        r.first = v.isSmallInteger ? v.smallIntegerValue : Int64.min
        r.why = try d.why()
        #expect(d.layoutKinds == [12, 5, 7, 13])
        r.second = try d.number("length")
    }
    print("foreign resolve roots ended=\(r.ended) freed=\(r.freed) takenAt=\(r.takenAt.map { "\($0)" } ?? "-") first=\(r.first) why=\(r.why) second=\(r.second) old=\(oldLength) new=\(newLength)")
    return r
}

@Suite(.serialized) struct WhatABindingIsResolvedFromIsRooted {
    /// C never reads by the layout the class no longer has: the first call
    /// says the class changed, or packs by the new layout, and so do the
    /// calls after it.
    @Test func aLayoutChangedWhileTheLibraryOpens() throws {
        let r = try changeWhileTheLibraryOpens()
        #expect(r.ended)
        #expect(!r.freed)
        #expect(r.first == newLength || (r.first == -1 && r.why.contains("class changed since")), "\(r.first) \(r.why)")
        #expect(r.second == newLength)
    }

    /// The broken variant (`resolveRootsLate`, the code at ddb6d7d9): the
    /// class's new layout lies in the old one's entry, the two compare equal,
    /// and C reads by the old one from then on.
    @Test func withTheRootsTakenAfterTheOpeningTheOldLayoutIsUsed() throws {
        var sw = ForeignTestSwitches()
        sw.resolveRootsLate = true
        let r = try changeWhileTheLibraryOpens(sw)
        #expect(r.ended && r.freed && r.takenAt != nil)
        #expect(r.first == oldLength && r.second == oldLength)
    }

    /// The roots are the entry's when the binding is resolved, three here
    /// (the method, the class, its layout), and given back wherever it is
    /// refused after they were taken: no such library; no such function, by
    /// name, in a host's table and in a release image's; an engine that cannot prepare the call; a table of
    /// pending roots with room for none, one and two.
    @Test func aRefusedBindingLeavesNoRoot() throws {
        func refused(_ what: String, _ d: Driven, _ selector: String, _ words: String) throws {
            let before = d.roots
            #expect(try d.number(selector) == -1)
            let why = try d.why(), after = d.roots
            print("foreign resolve roots \(what): before=\(before) after=\(after) why=\(why)")
            #expect(why.contains(words), "\(what): \(why)")
            #expect(after == before, "\(what)")
        }
        let d = try Driven(ForeignTestSwitches())
        defer { d.end() }
        #expect(try d.number("prepare") == 0)
        try refused("no function", d, "missing", "no function 'kajo_no_such_function'")
        try refused("no library", d, "nowhere", "no library '/kajo/no/such/library.dylib'")
        // The pending table with `room` places left.
        var taken: [Int] = []
        while true {
            let h = unsafe registerPending(d.vm.state, d.img.nilObject)
            if h < 0 { break }
            taken.append(h)
        }
        for room in 0...2 {
            try refused("room for \(room)", d, "length", "the table of resolved functions is full")
            unsafe unregisterPending(d.vm.state, taken.removeLast())
        }
        // The call itself roots its arguments: the rest of the room back first.
        for h in taken { unsafe unregisterPending(d.vm.state, h) }
        let before = d.roots
        #expect(try d.number("length") == oldLength)
        #expect(d.roots == (before.all + 3, before.table + 3))
        #expect(try d.number("length") == oldLength)
        #expect(d.roots == (before.all + 3, before.table + 3))

        let t = try Driven(ForeignTestSwitches(), libraries: ["": ["other": 1]])
        defer { t.end() }
        #expect(try t.number("prepare") == 0)
        try refused("not in the host's table", t, "length", "no function 'strnlen'")

        // A sealed image looks in its host's table and nowhere else.
        let s = try Driven(ForeignTestSwitches(), libraries: ["another": ["other": 1]])
        defer { s.end() }
        #expect(try s.number("prepare") == 0)
        s.img.seal()
        try refused("not in a release image's table", s, "length", "the function 'strnlen' is not in this app's table")

        let real = KajoForeign.engine
        let none = ForeignEngine(prepare: { _, _, _ in nil }, release: real.release, call: real.call)
        let p = try Driven(ForeignTestSwitches(), engine: none)
        defer { p.end() }
        #expect(try p.number("prepare") == 0)
        try refused("no signature", p, "length", "could not be prepared")
    }
}
