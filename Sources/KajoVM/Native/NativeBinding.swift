import Synchronization

// AOT 1 (docs/modules/aot.md, rule 10): binding a compiled module to an
// image by content.
//
// A module is one descriptor its object defines (`kajo_native_module`):
//
//     struct KModule {                        offset
//         u64 magic, version;                 0, 8
//         u64 layout0, layout1;               16, 24   the layout hash
//         u64 nilOop, trueOop, falseOop;      32..48   folded into the code
//         u64 groupCount; const KGroup *groups;        56, 64 (sorted by hash)
//         u64 resumeCount; const KResume *resume;      72, 80
//         void (*enter)(KS*, KF*, u64 *fp, u64 *hdr, u64 v, u64 pc);   88
//         u64 methodsGenerated, methodsDeclined;       96, 104
//         u64 resumeBase, unit;                        112, 120 (version 2)
//     };
//     struct KGroup  { u64 h0, h1; KF *activate; KF *cold;
//                      const int32_t *rx; const int16_t *depth; u64 codeLen;
//                      u64 unit; };                                               64 bytes
//     struct KResume { KF *fn; uint32_t pc, depth; };                             16 bytes
//
// The native tier's core, part 2 (docs/modules/native-tier-core.md): a
// module is a unit, one batch of compiled groups whose resume points are
// the range `[resumeBase, resumeBase + resumeCount)` of the one resume table
// of the process. Its `rx` tables hold indexes of that table, and the
// generated code reads the table's address from the worker (`W_RESUME`), so
// a callee in one unit returns into a caller in another. The VM copies a
// unit's `KResume` entries into its range before any of its groups becomes
// findable. Several units bind in one VM (`VMConfig.nativeUnits`), at start
// or one group at a time while workers run (`VMConfig.nativeBindLate`,
// Native/NativeUnits.swift); the first is the trampoline unit, whose
// `kajo_enter` the driver calls for every unit and which is never retired.
//
// At bind every CompiledMethod of the image (block methods included) is
// hashed (`nativeMethodHash`) and looked up; a match fills the method's
// line of the method-to-native table (16 bytes per object-table entry,
// indexed by the method's oop, which is its entry offset: `{activate,
// group}`), and the method is registered as a root so its entry is never
// freed and reused under the binding (`becomeForward` clears a forwarded
// method's line). No match is not an error: the method runs interpreted.

// The lowering (lower/src/lib.rs) writes these records with offsets of its
// own (`MOD_*`, `GROUP_*`, `RESUME_*`), mirrored by hand: no hash covers
// them and nothing asserts them at a build. The fixture
// `lower/record-offsets.txt` names each offset, and a test on each side reads
// it: the lowering's `the_records_offsets_are_the_fixtures` writes a group
// record and a descriptor with its writer's functions and reads them back at
// the fixture's offsets, and `NativeLayoutTests.theRecordOffsetsAreTheFixtures`
// compares these enums with it (inlined sends, part 1a, step 0; the C
// generator's `_Static_assert`s, which this comment used to describe, went
// with it in the Release module's part 5). What ties a module to them at a
// bind is the interface version.
package enum ModuleOffset {
    package static let magic = 0, version = 8, layout0 = 16, layout1 = 24, nilOop = 32, trueOop = 40, falseOop = 48
    package static let groupCount = 56, groups = 64, resumeCount = 72, resume = 80, enter = 88
    package static let generated = 96, declined = 104
    /// The native tier's core, part 2: the unit's first index of the one
    /// resume table and its number (the lowering's `RESUME_BASE`, `UNIT`).
    package static let resumeBase = 112, unit = 120
    package static let size = 128
}

package enum GroupOffset {
    package static let h0 = 0, h1 = 8, activate = 16, cold = 24, rx = 32, depth = 40, codeLen = 48
    /// The native tier's core, part 2: the unit the group was made in.
    package static let unit = 56
    package static let stride = 64
}

package enum ResumeOffset {
    package static let fn = 0, pc = 8, depth = 12
    package static let stride = 16
}

/// A compiled module: its descriptor, from a `dlopen`ed dylib (tests,
/// `kajo run --native`) or linked into the app (the shells).
@safe public struct NativeModule: @unchecked Sendable {
    let descriptor: UnsafeRawPointer

    /// A descriptor linked into the binary (its symbol's address).
    public init(descriptor: UnsafeRawPointer) { unsafe self.descriptor = descriptor }

    /// `dlopen` the dylib at `path` and take its descriptor. The library
    /// stays loaded for the process's life (its code may be on any stack).
    public static func load(dylib path: String) -> Result<NativeModule, NativeBindError> {
        switch unsafe NativeLoading.open(path, symbol: "kajo_native_module") {
        case .failure(.cannotOpen(let why)): return .failure(.cannotLoad(why))
        case .failure(.noSymbol): return .failure(.cannotLoad("\(path): no kajo_native_module"))
        case .success(let d): return .success(unsafe NativeModule(descriptor: d))
        }
    }

    /// AOT 2 (docs/modules/aot-product.md): the module linked into the
    /// process's main executable, found by the section the generator emits
    /// (`__DATA_CONST,__kajo_native`, one pointer to the descriptor), or nil
    /// when the executable has none (a Debug build, the module off). No
    /// symbol is looked up and no file opened: the module is code of the
    /// signed binary.
    public static func linkedInMainImage() -> NativeModule? {
        guard let section = unsafe NativeLoading.mainImageSection("__DATA_CONST", "__kajo_native"), unsafe section.1 >= 8 else { return nil }
        guard let d = unsafe section.0.load(as: UnsafeRawPointer?.self) else { return nil }
        return unsafe NativeModule(descriptor: d)
    }

    func word(_ off: Int) -> UInt64 { unsafe descriptor.load(fromByteOffset: off, as: UInt64.self) }
    func pointer(_ off: Int) -> UnsafeRawPointer? { unsafe descriptor.load(fromByteOffset: off, as: UnsafeRawPointer?.self) }

    /// How many methods the generator wrote and declined (its report).
    public var methodsGenerated: UInt64 { word(ModuleOffset.generated) }
    public var methodsDeclined: UInt64 { word(ModuleOffset.declined) }

    /// The native tier's core, part 2: the unit's range of the one resume
    /// table and its number.
    var resumeBase: Int { Int(truncatingIfNeeded: word(ModuleOffset.resumeBase)) }
    var resumeCount: Int { Int(truncatingIfNeeded: word(ModuleOffset.resumeCount)) }
    var unitNumber: UInt64 { word(ModuleOffset.unit) }
}

public enum NativeBindError: Error, Equatable, CustomStringConvertible, Sendable {
    case cannotLoad(String)
    case refused(String)

    public var description: String {
        switch self {
        case .cannotLoad(let s): "cannot load the native module: \(s)"
        case .refused(let s): "native module refused: \(s)"
        }
    }
}

/// What a bind did, for the run line and the tests.
public struct NativeBindReport: Sendable, Equatable {
    public var methods = 0
    public var bound = 0
    /// Methods with no group of their hash (changed since the generation,
    /// made at run time, or never generated), and methods whose hash could
    /// not be computed.
    public var unboundNoMatch = 0
    public var unboundUnreadable = 0
    /// Distinct groups the bound methods use (two methods of equal content
    /// share one).
    public var groupsUsed = 0
    public var bindNs: UInt64 = 0
    /// The native tier's core, part 2: requests made for late binding (each
    /// a method whose hash a unit has; part 2b: a slot of the weak list).
    public var requests = 0
    /// Set when the module was refused whole (nothing bound).
    public var refused: String? = nil
}

/// The VM's binding, in raw memory beside the VM state. Nothing in it
/// changes after the bind but `report` (the host's, read after the
/// publisher ended); what late binding changes lives in sub-states of its
/// own (`bound`, `shared`, `publisher`; Native/NativeUnits.swift), one per
/// writer, so no two threads write one struct (AGENTS.md).
@unsafe struct NativeBinding {
    /// Unit 0 (the trampoline unit).
    let module: NativeModule
    /// Every unit, unit 0 first (`unitCount` of them).
    let units: UnsafeMutablePointer<NativeUnit>
    let unitCount: Int
    let table: UnsafeMutableRawPointer
    let tableBytes: Int
    /// The one resume table of the process, reserved once, never moved.
    let resume: UnsafeMutableRawPointer
    let resumeBytes: Int
    /// The driver's trampoline: unit 0's `kajo_enter`.
    let enter: UnsafeRawPointer
    let vt: UnsafeMutablePointer<UnsafeRawPointer?>
    var report: NativeBindReport
    /// The bound methods' roots of a bind at start, removed when the
    /// binding goes.
    var roots: [RootHandle]
    /// The units registered (their resume entries written), the bound list
    /// and, with late binding, the publisher's own state.
    let shared: UnsafeMutablePointer<NativeUnitsShared>
    let bound: UnsafeMutablePointer<NativeBoundList>
    let publisher: UnsafeMutablePointer<NativePublisher>?
    /// Part 3 (Native/NativeRetirement.swift): the units of generation 0
    /// (the first `generation0` units; the rest are later generations of
    /// units 1 and up, `--generations`), each unit's life, the code epoch E
    /// and the retirement epoch a reuse waits for, each worker's code epoch
    /// word (`codeEpochCount` of them, nil pointers without late binding),
    /// and the requests made at run time with the lock and the condition
    /// beside them (`requestLock`, never held across `enterVM`).
    let generation0: Int
    let lives: UnsafeMutablePointer<NativeUnitLife>
    let codeEpochNow: UnsafeMutablePointer<VMWord<UInt64>>
    let codeEpochWanted: UnsafeMutablePointer<Atomic<UInt64>>
    let codeEpochWords: UnsafeMutablePointer<UnsafeMutablePointer<VMWord<UInt64>>>
    let codeEpochCount: Int
    let queue: UnsafeMutablePointer<NativeRequestQueue>
    /// The trap's address, taken once at the bind: on Linux two conversions
    /// of the function to a C pointer gave two addresses (the Linux gate's
    /// random programs read a retired range as not the trap's).
    let trap: UnsafeRawPointer
    let requestLock: PlatformMutex
    let requestCond: PlatformCondition
    /// The native tier, compiling in the process, part 2c (Native/
    /// NativeCompile.swift): the unit slots reserved at the bind (the bind's
    /// units and `NativeJitConfig.unitCapacity` more with `--jit`), the
    /// slots in use (the bind's units, then each unit the compile thread
    /// registered: written by it alone with a releasing store inside its
    /// participation after the unit's entries and state, read by the stops
    /// and the verifier), and what the compile thread compiles (nil: none).
    let unitCapacity: Int
    let made: UnsafeMutablePointer<Atomic<Int>>
    let jit: NativeJitConfig?
    /// Part 2b, step 3 (docs/modules/native-tier-compile.md, decision 88's
    /// question 1): the events the native verifier checks, counted: a
    /// publication, an unbind (a forward, a death, the test's seam), a
    /// retirement, a reuse or release of a range, a death or a forward that
    /// changed a request's slot. Bumped where they happen (relaxed: each
    /// inside participation or in a stop, both ordered before the next
    /// stop's work by the safepoint mutex); `verifyNativeAtStop` runs its
    /// checks only when the count moved since its last run.
    let verifyEvents: UnsafeMutablePointer<Atomic<UInt64>>
}

/// Part 2b, step 3: one event the native verifier checks happened.
@inline(__always)
func nativeVerifyEvent(_ b: UnsafeMutablePointer<NativeBinding>) {
    unsafe b.pointee.verifyEvents.pointee.wrappingAdd(1, ordering: .relaxed)
}

typealias NativeEnter = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutablePointer<UInt64>,
                                        UnsafeMutablePointer<UInt64>, UInt64, UInt64) -> Void

extension NativeModule {
    /// The module's own refusal, before any method is looked at: its magic,
    /// version, layout hash and the nil, true and false it folded.
    func refusal(image: Image) -> String? {
        if word(ModuleOffset.magic) != nativeModuleMagic { return "not a Kajo native module" }
        if word(ModuleOffset.version) != nativeFormatVersion {
            return "interface version \(word(ModuleOffset.version)), this VM's is \(nativeFormatVersion)"
        }
        let l = NativeLayout.hash
        if word(ModuleOffset.layout0) != l.0 || word(ModuleOffset.layout1) != l.1 { return "its layout hash is not this VM's build" }
        if word(ModuleOffset.nilOop) != image.nilObject.raw || word(ModuleOffset.trueOop) != image.trueObject.raw
            || word(ModuleOffset.falseOop) != image.falseObject.raw {
            return "it was generated for an image whose nil, true or false differ"
        }
        if unsafe pointer(ModuleOffset.enter) == nil { return "no entry trampoline" }
        if resumeBase < 0 || resumeCount < 0 || resumeBase > nativeResumeCapacity - resumeCount {
            return "its resume range \(resumeBase) + \(resumeCount) is outside the table's \(nativeResumeCapacity) entries"
        }
        return nil
    }

    var groupCount: Int { Int(word(ModuleOffset.groupCount)) }
    func group(_ i: Int) -> UnsafeRawPointer { unsafe pointer(ModuleOffset.groups).unsafelyUnwrapped + i * GroupOffset.stride }

    /// The group whose hash is `h`, by binary search (the generator sorts
    /// them by `h0`, then `h1`).
    func group(hash h: (UInt64, UInt64)) -> UnsafeRawPointer? {
        var lo = 0, hi = groupCount
        while lo < hi {
            let mid = (lo + hi) / 2
            let g = unsafe group(mid)
            let a = unsafe (g.load(fromByteOffset: GroupOffset.h0, as: UInt64.self), g.load(fromByteOffset: GroupOffset.h1, as: UInt64.self))
            if a == h { return unsafe g }
            if a.0 < h.0 || (a.0 == h.0 && a.1 < h.1) { lo = mid + 1 } else { hi = mid }
        }
        return nil
    }
}

/// The one resume table's entries: reserved for this many (16 bytes each,
/// 64 MiB of address space, touched only where units write).
let nativeResumeCapacity = 1 << 22

/// Bind `units` (unit 0 first) to the image's methods: the VM's (before
/// any worker starts, nothing young) or a standalone interpreter's.
/// Answers the binding, or nil with the refusal in the report. With `late`
/// (the native tier's core, part 2) nothing is bound here: unit 0's resume
/// entries are written (it holds the trampoline), every method whose hash a
/// unit has becomes a request, a slot of the requests' weak list (part 2b:
/// no root), and the
/// publisher binds them one group at a time while workers run
/// (Native/NativeUnits.swift). Without it every unit is registered and
/// every match bound now, its method a root, as AOT 1 did for one module.
func bindNative(_ image: Image, _ units: [NativeModule], late: Bool = false, vm: VMPointer? = nil,
                requestOrder: NativeRequestOrder = .roundRobin, workers: Int = 0,
                jit: NativeJitConfig? = nil) -> (NativeBinding?, NativeBindReport) {
    let t0 = Clock.uptimeNs()
    var report = NativeBindReport()
    precondition(!units.isEmpty, "a binding has a unit")
    precondition(unsafe !late || vm != nil, "late binding needs the VM's pending roots")
    precondition(unsafe jit == nil || (vm != nil && !late), "the compile thread is a VM's, with its units bound at start")
    for (u, module) in units.enumerated() {
        if let r = module.refusal(image: image) {
            report.refused = units.count == 1 ? r : "unit \(u): \(r)"
            return (nil, report)
        }
    }
    // Part 3: a later generation (`kajo aot --generations`) has exactly
    // the range of a unit before it, other than unit 0's, and comes after
    // every unit of generation 0; it binds only late.
    var rangeOf = Array(0..<units.count)
    var generation0 = units.count
    func sameUnit(_ a: NativeModule, _ b: NativeModule) -> Bool {
        guard a.resumeBase == b.resumeBase && a.resumeCount == b.resumeCount && a.groupCount == b.groupCount else { return false }
        for i in 0..<a.groupCount {
            let ga = unsafe a.group(i), gb = unsafe b.group(i)
            if unsafe ga.load(fromByteOffset: GroupOffset.h0, as: UInt64.self) != gb.load(fromByteOffset: GroupOffset.h0, as: UInt64.self)
                || ga.load(fromByteOffset: GroupOffset.h1, as: UInt64.self) != gb.load(fromByteOffset: GroupOffset.h1, as: UInt64.self) {
                return false
            }
        }
        return a.groupCount > 0
    }
    for u in 1..<max(1, units.count) {
        if let first = (1..<u).first(where: { sameUnit(units[$0], units[u]) }) {
            rangeOf[u] = rangeOf[first]
            if generation0 == units.count { generation0 = u }
        } else if generation0 != units.count && units[u].groupCount > 0 {
            report.refused = "unit \(u) is of generation 0 after a later generation's unit \(generation0)"
            return (nil, report)
        }
    }
    if generation0 < units.count && !late {
        report.refused = "units \(generation0) and up are later generations, which bind only late (--bind-late)"
        return (nil, report)
    }
    // The units' ranges of the one table are disjoint (a later generation's
    // is its range's own).
    let byBase = units.enumerated().filter { rangeOf[$0.offset] == $0.offset }.sorted { $0.element.resumeBase < $1.element.resumeBase }
    for k in 1..<max(1, byBase.count) where byBase[k - 1].element.resumeBase + byBase[k - 1].element.resumeCount > byBase[k].element.resumeBase {
        report.refused = "the resume ranges of units \(byBase[k - 1].offset) and \(byBase[k].offset) overlap"
        return (nil, report)
    }
    let om = image.om
    let bytes = Int(om.entryCapacity) * 16
    let resumeBytes = nativeResumeCapacity * ResumeOffset.stride
    guard let table = unsafe try? VirtualMemory.reserve(bytes) else {
        report.refused = "cannot reserve the method table"
        return (nil, report)
    }
    guard let resume = unsafe try? VirtualMemory.reserve(resumeBytes) else {
        unsafe VirtualMemory.release(table, bytes)
        report.refused = "cannot reserve the resume table"
        return (nil, report)
    }
    // Part 2c: room for the units the compile thread makes.
    let capacity = units.count + (jit?.unitCapacity ?? 0)
    let unitTable = UnsafeMutablePointer<NativeUnit>.allocate(capacity: capacity)
    for (u, module) in units.enumerated() {
        var nu = unsafe NativeUnit(module: module, base: module.resumeBase, count: module.resumeCount,
                                   groups: module.pointer(ModuleOffset.groups), groupCount: module.groupCount)
        unsafe nu.range = rangeOf[u]
        unsafe nu.next = (u + 1..<units.count).first { rangeOf[$0] == rangeOf[u] } ?? -1
        unsafe (unitTable + u).initialize(to: nu)
    }
    let lives = UnsafeMutablePointer<NativeUnitLife>.allocate(capacity: capacity)
    for u in 0..<capacity { unsafe (lives + u).initialize(to: NativeUnitLife()) }
    let shared = UnsafeMutablePointer<NativeUnitsShared>.allocate(capacity: 1)
    unsafe shared.initialize(to: NativeUnitsShared())
    // Unit 0 holds the trampoline: registered now, before any worker runs,
    // and never retired. Bound at start, every unit is.
    for u in 0..<(late ? 1 : units.count) {
        unsafe writeUnitEntries(unitTable + u, resume)
        unsafe lives[u].state.store(NativeUnitState.registered, ordering: .releasing)
    }
    unsafe shared.pointee.live.store(late ? 1 : units.count, ordering: .releasing)
    var methods: [Oop] = []
    var classes = [Bool](repeating: false, count: Int(WellKnown.method) + 1)
    classes[Int(WellKnown.method)] = true
    om.walkInstances(of: classes) { methods.append($0); return true }
    var used = Set<UInt>()
    var roots: [RootHandle] = []
    let bound = UnsafeMutablePointer<NativeBoundList>.allocate(capacity: 1)
    unsafe bound.initialize(to: NativeBoundList())
    var requests: [[NativeRequest]] = Array(repeating: [], count: units.count)
    var jitRequests: [NativeRequest] = []
    // Part 2b: the requests' weak list lives in the queue, made before them.
    let queue = UnsafeMutablePointer<NativeRequestQueue>.allocate(capacity: 1)
    unsafe queue.initialize(to: NativeRequestQueue())
    // Part 3a: room for workers' requests, so that one made on the poll's
    // path never allocates (`jitAsk`; a request that finds none is refused).
    if jit != nil {
        unsafe queue.pointee.items.reserveCapacity(nativeHotRequestRoom)
        unsafe queue.pointee.list.free.reserveCapacity(nativeHotRequestRoom)
    }
    for m in methods {
        report.methods += 1
        guard let h = nativeMethodHash(om, m) else {
            report.unboundUnreadable += 1
            continue
        }
        var found: (Int, UnsafeRawPointer)? = nil
        for u in 0..<generation0 {
            if let g = unsafe units[u].group(hash: h) { unsafe found = (u, g); break }
        }
        guard let (u, g) = unsafe found else {
            report.unboundNoMatch += 1
            // Part 2c: a method the compile thread is to compile (every one,
            // or the subset `--jit product` chose by content) is a request
            // naming the method only, a slot of the weak list.
            if let jit, !jit.hot, jit.chosen?.contains(NativeHashKey(h)) ?? true {
                let slot = unsafe queue.pointee.list.take(m.raw)
                jitRequests.append(NativeRequest(slot: slot, unit: -1, group: 0))
                report.requests += 1
            }
            continue
        }
        if late {
            // Part 2b: a slot of the weak list, not a pending root (no thread
            // but this one exists yet: no lock).
            let slot = unsafe queue.pointee.list.take(m.raw)
            requests[u].append(NativeRequest(slot: slot, unit: u, group: UInt(bitPattern: g)))
            report.requests += 1
            continue
        }
        let line = unsafe table + Int(truncatingIfNeeded: m.raw)
        unsafe line.storeBytes(of: g.load(fromByteOffset: GroupOffset.activate, as: UInt64.self), as: UInt64.self)
        unsafe line.storeBytes(of: UInt64(UInt(bitPattern: g)), toByteOffset: 8, as: UInt64.self)
        roots.append(om.addRoot(m))
        // Hashed just now: the verifier at every stop need not again.
        unsafe bound.pointee.append(NativeBound(oop: m.raw, group: UInt(bitPattern: g), handle: -1, verified: true))
        unsafe lives[u].groups.wrappingAdd(1, ordering: .relaxed)
        used.insert(UInt(bitPattern: g))
        report.bound += 1
    }
    report.groupsUsed = used.count
    var publisher: UnsafeMutablePointer<NativePublisher>? = nil
    if late {
        let p = UnsafeMutablePointer<NativePublisher>.allocate(capacity: 1)
        unsafe p.initialize(to: NativePublisher(requests: requestOrder.arrange(Array(requests.prefix(generation0))), ranges: units.count))
        unsafe publisher = p
    } else if jit != nil {
        // Part 2c: the compile thread is the publisher; its spans start past
        // every range of the bind's units.
        let p = UnsafeMutablePointer<NativePublisher>.allocate(capacity: 1)
        unsafe p.initialize(to: NativePublisher(requests: jitRequests, ranges: units.count))
        unsafe p.pointee.own.pointee.compile.spans.high = units.map { $0.resumeBase + $0.resumeCount }.max() ?? 0
        unsafe publisher = p
    }
    // Part 3: the code epoch and each worker's word (late binding only: a
    // bind at start retires nothing).
    let codeEpochNow = unsafe lined(VMWord<UInt64>(1))
    let codeEpochWanted = unsafe lined(Atomic<UInt64>(0))
    let count = late || jit != nil ? workers : 0
    let words = UnsafeMutablePointer<UnsafeMutablePointer<VMWord<UInt64>>>.allocate(capacity: max(1, count))
    for i in 0..<count { unsafe words[i] = lined(VMWord<UInt64>(codeQuiescent)) }
    unsafe om.gc.pointee.nativeTable = table
    // Part 3a: the list's room counts the bind's requests and the workers'.
    if jit != nil { unsafe queue.pointee.list.oops.reserveCapacity(queue.pointee.list.oops.count + nativeHotRequestRoom) }
    report.bindNs = Clock.uptimeNs() &- t0
    let vt = unsafe makeNativeInterface(primitiveNoSave: vm.map { unsafe $0.pointee.config.nativeTestSwitches.primitiveHelperNoSave } ?? false,
                                        tally: jit?.tally ?? false)
    let enter = unsafe units[0].pointer(ModuleOffset.enter).unsafelyUnwrapped
    return (unsafe NativeBinding(module: units[0], units: unitTable, unitCount: units.count, table: table, tableBytes: bytes,
                                 resume: resume, resumeBytes: resumeBytes, enter: enter, vt: vt, report: report, roots: roots,
                                 shared: shared, bound: bound, publisher: publisher, generation0: generation0, lives: lives,
                                 codeEpochNow: codeEpochNow, codeEpochWanted: codeEpochWanted, codeEpochWords: words,
                                 codeEpochCount: count, queue: queue, trap: nativeRetiredTrapAddress(),
                                 requestLock: makeMutex(), requestCond: makeCond(), unitCapacity: capacity,
                                 made: lined(Atomic<Int>(units.count)), jit: jit,
                                 verifyEvents: lined(Atomic<UInt64>(1))), report)
}

/// A worker runs the binding's native code from now on.
func attachNative(_ w: WorkerPointer, _ b: UnsafeMutablePointer<NativeBinding>) {
    unsafe w.pointee.native.table = b.pointee.table
    unsafe w.pointee.native.vt = UnsafeRawPointer(b.pointee.vt)
    unsafe w.pointee.native.resume = b.pointee.resume
    unsafe w.pointee.nativeTier.enter = b.pointee.enter
    // Part 3: the code epoch (late binding: a word for each worker of the
    // table).
    let i = unsafe w.pointee.index
    if unsafe i < b.pointee.codeEpochCount {
        unsafe w.pointee.nativeTier.codeEpoch = b.pointee.codeEpochWords[i]
        unsafe w.pointee.nativeTier.codeEpochNow = b.pointee.codeEpochNow
        unsafe w.pointee.nativeTier.codeEpochWanted = b.pointee.codeEpochWanted
    }
    // Part 3a: with the compile thread, the worker's table of hot methods
    // and (the entry on) native code's own lookup cache.
    if let jit = unsafe b.pointee.jit { unsafe attachJit(w, jit) }
}

/// Release a binding: its roots, its tables, its interface table. The
/// workers are gone or no longer run (the VM's end, a standalone
/// interpreter's destroy). Requests are slots of the weak list in the
/// queue, which goes with the binding.
func unbindNative(_ image: Image, _ b: NativeBinding) {
    let om = image.om
    for r in unsafe b.roots { om.removeRoot(r) }
    if unsafe om.gc.pointee.nativeTable == b.table { unsafe om.gc.pointee.nativeTable = nil }
    unsafe VirtualMemory.release(b.table, b.tableBytes)
    unsafe VirtualMemory.release(b.resume, b.resumeBytes)
    unsafe b.vt.deallocate()
    unsafe b.units.deinitialize(count: b.made.pointee.load(ordering: .acquiring))
    unsafe b.units.deallocate()
    unsafe b.shared.deinitialize(count: 1)
    unsafe b.shared.deallocate()
    unsafe b.bound.deinitialize(count: 1)
    unsafe b.bound.deallocate()
    if let p = unsafe b.publisher {
        // Part 2c: the arenas of the units the compile thread made, now that
        // no thread can run their code.
        if let jit = unsafe b.jit { unsafe releaseCompiledUnits(jit, &p.pointee.own.pointee.compile) }
        unsafe p.pointee.own.deinitialize(count: 1)
        unsafe p.pointee.own.deallocate()
        unsafe p.deinitialize(count: 1)
        unsafe p.deallocate()
    }
    if unsafe om.gc.pointee.nativeTable == nil {
        unsafe om.gc.pointee.nativeUnbound = nil
        unsafe om.gc.pointee.nativeDeaths = nil
    }
    unsafe b.lives.deinitialize(count: b.unitCapacity)
    unsafe b.lives.deallocate()
    unsafe unlined(b.made)
    unsafe unlined(b.codeEpochNow)
    unsafe unlined(b.codeEpochWanted)
    for i in unsafe 0..<b.codeEpochCount { unsafe unlined(b.codeEpochWords[i]) }
    unsafe b.codeEpochWords.deallocate()
    unsafe b.queue.deinitialize(count: 1)
    unsafe b.queue.deallocate()
    unsafe freeMutex(b.requestLock)
    unsafe freeCond(b.requestCond)
    unsafe unlined(b.verifyEvents)
}

/// The binding's line of the method-to-native table for `method`, or nil.
/// The native tier's core, part 2: an acquiring load, paired with the
/// publisher's releasing store of the group (Native/NativeUnits.swift), so
/// the group record, its unit's resume entries and the line's `activate`
/// that this thread reads next are the published ones (for
/// ThreadSanitizer as for the memory model; the generated code relies on
/// the address dependency instead, docs/models/native-tier.md).
@inline(__always)
func nativeGroup(_ table: UnsafeMutableRawPointer, _ method: UInt64) -> UnsafeRawPointer? {
    let v = unsafe atomicWord(table + Int(truncatingIfNeeded: method) + 8).pointee.load(ordering: .acquiring)
    return unsafe UnsafeRawPointer(bitPattern: UInt(v))
}

extension ObjectMemory {
    /// `becomeForward` frees its sources' entries: a forwarded method's
    /// line in the method-to-native table goes with it (a reshape forwards
    /// a class's methods to their recompiled versions; the running-frame
    /// rule keeps them off every stack). World stopped.
    ///
    /// The native tier's core, part 2: relaxed atomic stores (the world is
    /// stopped; the lines are atomics everywhere else), `activate` first.
    /// Nothing empties a line outside a stop: the publisher's line stores
    /// happen before every stop's work through the safepoint mutex it
    /// leaves by (docs/modules/native-tier-core.md, part 1, item 3). Part 3
    /// puts the unit's count of live groups here.
    func unbindNative(_ o: Oop) {
        guard let t = unsafe gc.pointee.nativeTable else { return }
        // Part 3: a bound method leaves the bound list and its unit's count
        // falls (`nativeUnbindForward`, through the VM's hook).
        if let h = unsafe gc.pointee.nativeUnbound { h(o.raw) }
        unsafe atomicWord(t + Int(truncatingIfNeeded: o.raw)).pointee.store(0, ordering: .relaxed)
        unsafe atomicWord(t + Int(truncatingIfNeeded: o.raw) + 8).pointee.store(0, ordering: .relaxed)
    }
}

/// The address of `symbol` in the process's main executable, nil when it
/// exports none: the lowering linked into the distributed `kajo` (the
/// Release module's part 4, docs/modules/cranelift-release-part-4.md).
package func nativeMainImageSymbol(_ symbol: String) -> UnsafeRawPointer? {
    unsafe NativeLoading.mainImageSymbol(symbol)
}

/// The address of `symbol` in the library at `path`, opened for the
/// process's life: the lowering's library, which `kajo aot` loads when
/// asked and nothing links (Sources/KajoAOT/Lowering.swift,
/// docs/modules/cranelift-release.md).
package func nativeLibrarySymbol(_ path: String, _ symbol: String) -> Result<UnsafeRawPointer, NativeBindError> {
    switch unsafe NativeLoading.open(path, symbol: symbol) {
    case .success(let p): return unsafe .success(p)
    case .failure(.cannotOpen(let why)): return unsafe .failure(.cannotLoad(why))
    case .failure(.noSymbol): return unsafe .failure(.cannotLoad("\(path): no \(symbol)"))
    }
}
