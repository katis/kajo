import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

// Position 5 of docs/modules/size-read-before-allocation.md: what a C call
// answers is made with a slot count read before the allocation. The kernel's
// image, the stop-the-world young mode and no marking, no stress flag: the
// only stops are allocations' own and the redefinition's. The held worker
// parks at the hook for the stops before the redefinition's.

private func quoted(_ b: [UInt8]) -> String { String(decoding: b, as: UTF8.self).replacingOccurrences(of: "'", with: "''") }

/// An address class of the test's own (primitive 174 takes any with two slots),
/// which nothing in the kernel names and so can lose one.
private func smallAddress(_ ivars: [String]) -> String {
    "Class { #name : #SmallAddress, #superclass : #Object, #instVars : [ \(ivars.map { "'\($0)'" }.joined(separator: ", ")) ], #category : #Tests }\n"
}

/// Answers how many calls answered nil: C gives the address 8 each time.
private let small = """
{ #category : #a }
SizeProbe class >> smallAddresses [
\t| last nils m i |
\tnils := 0.
\tm := FT class >> #ptr:.
\t(Foreign primResolve: m library: (Foreign libraryOf: m) addressClass: SmallAddress) == true ifFalse: [^ 'not resolved'].
\ti := 1.
\t[i <= 20000 or: [Changed isNil and: [i <= 200000]]] whileTrue: [Array new: ((i * 2654435761 bitShift: -9) bitAnd: 63). last := {FT ptr: nil. last}. (last at: 1) isNil ifTrue: [nils := nils + 1]. i := i + 1].
\tKept := last.
\t^ nils
]


"""

/// Each loop allocates the same sizes every time round, so the same object
/// meets every full eden; the third makes an Array of another, scattered size
/// each time. Which object meets one is chance even so, and in a gate the
/// address met none in 20 000 rounds (2026-12-28): each loop goes on until the
/// class has changed, ten times as many rounds at most.
private let probe: [UInt8] = {
    let old = try! String(contentsOfFile: kernelDirectory + "/Foreign/ExternalAddress.class.st", encoding: .utf8)
    let address = old.replacingOccurrences(of: "\t\t'memory'\n", with: "\t\t'memory',\n\t\t'more'\n")
    precondition(address != old)
    let all = structureClasses.first { $0.0 == "SAll.class.st" }!.1
    let more = String(decoding: all, as: UTF8.self).replacingOccurrences(of: "\t\t'address <ExternalAddress>'\n", with: "\t\t'address <ExternalAddress>',\n\t\t'more <Int64>'\n")
    precondition(more.utf8.count > all.count)
    func change(_ name: String, _ text: String) -> String {
        "{ #category : #a }\nSizeProbe class >> \(name) [\n\t^ [Smalltalk readTonel: '\(quoted(Array(text.utf8)))'. Changed := true. 'done'] on: Error do: [:e | e messageText]\n]\n\n"
    }
    func loop(_ name: String, _ setup: String, _ call: String, times: Int = 20000) -> String {
        """
        { #category : #a }
        SizeProbe class >> \(name) [
        \t| last p refused i |
        \trefused := 0.
        \tp := \(setup).
        \ti := 1.
        \t[i <= \(times) or: [Changed isNil and: [i <= \(10 * times)]]] whileTrue: [last := {[\(call)] on: ForeignError do: [:e | refused := refused + 1. nil]. last}. i := i + 1].
        \tKept := last.
        \t^ refused
        ]


        """
    }
    return Array(("Class { #name : #SizeProbe, #superclass : #Object, #classVars : [ 'Kept', 'Changed' ] }\n\n"
        + loop("addresses", "(ExternalBytes new: 8) asExternalAddress", "FT ptrecho: p")
        + loop("structures", "FS all", "FS allEcho: p")
        + loop("structuresWithAddress", "FS all address: (ExternalBytes new: 8) asExternalAddress; yourself", "Array new: ((i * 2654435761 bitShift: -9) bitAnd: 63). FS allEcho: p")
        + small + change("fewerSmall", smallAddress(["address"]))
        + change("moreAddress", address) + change("moreAll", more)).utf8)
}()

private let sizeForeignImage: [UInt8] = {
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + structureClasses
        + [("FS.class.st", Array(structureBindingsSource.utf8), nil), ("FT.class.st", Array(foreignBindingSource.utf8), nil),
           ("FTMain.class.st", Array(foreignMainSubclassSource.utf8), nil), ("SizeProbe.class.st", probe, nil),
           ("SmallAddress.class.st", Array(smallAddress(["address", "stamp"]).utf8), nil)]
    return try! KernelBuild.build(files).image
}()

/// A wait for `done` on the VM's own progress, never on the clock alone (as
/// KajoVMTests' `waitAllTerminatedOnProgress`): its stops, slices,
/// preemptions and terminations and its calls of C and their refusals, all
/// atomic reads. Only a VM that makes none of them for `quiet` seconds, or
/// one still making them at the ceiling, ends it unmet. It prints the two
/// margins.
private func waitOnProgress(_ vm: VM, _ name: String, _ done: () -> Bool) -> (met: Bool, waited: Double) {
    let quiet = compilerTestsUnderThreadSanitizer ? 600.0 : 120.0, ceiling = compilerTestsUnderThreadSanitizer ? 3600.0 : 1800.0
    func words() -> [UInt64] {
        let c = vm.counters
        return [c[.stops], c[.slices], c[.preemptions], c[.terminations], c[.foreignCalls], c[.foreignRefused]]
    }
    let t0 = Date()
    var last = words(), lastChange = t0, longest = 0.0, met = false
    while true {
        if done() { met = true; break }
        let t = Date(), now = words()
        if now != last { last = now; lastChange = t }
        longest = max(longest, t.timeIntervalSince(lastChange))
        if t.timeIntervalSince(lastChange) > quiet || t.timeIntervalSince(t0) > ceiling { break }
        usleep(2000)
    }
    let waited = Date().timeIntervalSince(t0)
    printMargin(name + ".quiet", .quiet, value: longest, bound: quiet)
    printMargin(name, .deadline, value: waited, bound: ceiling)
    return (met, waited)
}

/// Not buffered: a run that hangs says where.
private func trace(_ s: String) { FileHandle.standardError.write(Data("size-read trace \(s)\n".utf8)) }

private final class Held: @unchecked Sendable {
    let fired = Atomic<Bool>(false), redefines = Atomic<Bool>(false), worker = Atomic<Int>(-1), before = Atomic<Int>(0), met = Atomic<Bool>(false)
    let cls: UInt64, vm: VM
    init(_ vm: VM, _ cls: UInt64) { self.vm = vm; self.cls = cls }
    var requested: Bool {
        unsafe vm.state.pointee.safepointLock.lock()
        defer { unsafe vm.state.pointee.safepointLock.unlock() }
        return unsafe vm.state.pointee.safepoint.pointee.requested
    }
    func wait(_ k: Int) {
        worker.store(k, ordering: .releasing)
        defer { trace("let go met=\(met.load(ordering: .acquiring)) before=\(before.load(ordering: .relaxed))") }
        // The redefinition must come: the bound is one only a hang reaches
        // (its Process compiles a class under whatever the build and the
        // load make of it).
        let t0 = Date(), bound = compilerTestsUnderThreadSanitizer ? 1800.0 : 600.0
        while Date().timeIntervalSince(t0) < bound {
            if redefines.load(ordering: .acquiring) {
                if requested { met.store(true, ordering: .releasing); return }
            } else if requested {
                // As the slow way's own waits park: a poll's `park` checks
                // that nothing is kept, and an allocation keeps an object.
                unsafe vm.state.pointee.safepointLock.lock()
                unsafe parkLocked(vm.state, vm.state.worker(k), via: .wait)
                unsafe vm.state.pointee.safepointLock.unlock()
                before.wrappingAdd(1, ordering: .relaxed)
            }
            usleep(100)
        }
    }
}

@Suite(.serialized)
struct SizeReadForeignTests {
    @Test(arguments: [["addresses", "moreAddress", "ExternalAddress", "ExternalAddress"], ["structures", "moreAll", "SAll", "SAll"],
                      ["structuresWithAddress", "moreAddress", "ExternalAddress", "ExternalAddress"],
                      ["smallAddresses", "fewerSmall", "SmallAddress", "SmallAddress"]])
    func anAnswerOfCBesideARedefinition(_ a: [String]) throws {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        o.nurseryKB = 256
        o.young = "stw"
        o.gc = "stw"
        o.relocation = "off"
        o.verify = .stops
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: ["kajo-test": foreignTestLibrary])
        let (vc, c) = try Headless.configs(o).get()
        trace("\(a[0]) load")
        let img = try Image.load(image: sizeForeignImage, config: c)
        let vm = VM(image: img, config: vc)
        let driver = img.om.classOop(img.classIndex(named: "SizeProbe")!), cls = img.classIndex(named: a[2])!
        let held = Held(vm, cls)
        var hook = NativeWrapperHook()
        unsafe hook.context = Unmanaged.passUnretained(held).toOpaque()
        unsafe hook.at = { ctx, k, v in
            let me = unsafe Unmanaged<Held>.fromOpaque(ctx!).takeUnretainedValue()
            if k == ownStopHookKind && v & 0xFFFF == 146 { me.redefines.store(true, ordering: .releasing) }
            guard k == allocationWaitHookKind, v & 0xFFFF_FFFF == me.cls, !me.fired.exchange(true, ordering: .acquiringAndReleasing) else { return }
            me.wait(Int(v >> 32))
        }
        let p = UnsafeMutablePointer<NativeWrapperHook>.allocate(capacity: 1)
        unsafe p.initialize(to: hook)
        trace("start")
        vm.start()
        vm.setNativeWrapperHook(p)
        let first = try #require(vm.spawn(receiver: driver, selector: a[0]))
        func ended(_ p: Oop) -> Bool { vm.state(of: p) == .terminated }
        _ = waitOnProgress(vm, "sizeRead.foreign.\(a[0]).inside") { held.worker.load(ordering: .acquiring) >= 0 || ended(first) }
        trace("inside \(held.worker.load(ordering: .acquiring))")
        let inside = held.worker.load(ordering: .acquiring)
        let slotsBefore = img.om.classFormat(cls).namedSlots
        let second = try #require(vm.spawn(receiver: driver, selector: a[1]))
        trace("second spawned")
        // The first Process's calls and their refusals take as long as the
        // build and the load make them: alone under the sanitizer the four
        // cases took 432 s, and in the night of 2026-12-29, under its load,
        // a wait of 240 s here ended with the calls still going (1,688
        // answered of 20,000). The wait is on the VM's progress, and the
        // line says its seconds.
        let wait = waitOnProgress(vm, "sizeRead.foreign.\(a[0])") { ended(first) && ended(second) }
        let both = wait.met
        trace("both ended \(both) met=\(held.met.load(ordering: .acquiring)) before=\(held.before.load(ordering: .relaxed)) redefines=\(held.redefines.load(ordering: .acquiring))")
        vm.setNativeWrapperHook(nil)
        // Before `inspect`: these enter the VM themselves.
        func text(_ p: Oop) -> String {
            if let e = vm.error(of: p) { return "error \(e)" }
            let v = vm.result(of: p)
            return vm.inspect { om in
                v.isSmallInteger ? "\(v.smallIntegerValue)" : v.isObject && om.isBytes(v) ? String(decoding: om.bytes(of: v), as: UTF8.self) : "\(v)"
            }
        }
        let refused = text(first), change = text(second)
        let line: String = vm.inspect { om in
            let slots = om.classFormat(cls).namedSlots
            let counts = om.allInstances(of: cls).map { Int(om.count(of: $0)) }
            return "size-read C \(a[0]) \(a[1]) ended=\(both) waited=\(String(format: "%.1f", wait.waited)) inside=\(inside) met=\(held.met.load(ordering: .acquiring)) stopsBefore=\(held.before.load(ordering: .relaxed)) refused=\(refused) change=\(change) \(a[2]) slots=\(slotsBefore) to \(slots) instances=\(counts.count) wrong=\(counts.filter { $0 != slots })"
        }
        print(line)
        #expect(both && held.met.load(ordering: .acquiring) && line.contains("change=done"), "the order was not made: \(line)")
        #expect(line.hasSuffix("wrong=[]"), "\(line)")
        // The address class lost its second slot: C has been called and there
        // is no object to answer, so nil, from the call that waited on.
        if a[0] == "smallAddresses" { #expect((Int(refused) ?? 0) > 0 && line.contains("slots=2 to 1"), "\(line)") }
        vm.release(first)
        vm.release(second)
        vm.shutdown()
        vm.destroy()
        img.destroy()
        p.deallocate()
    }
}
