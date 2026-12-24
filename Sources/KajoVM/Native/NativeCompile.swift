import Synchronization

// The native tier, compiling in the process, part 2c (docs/modules/
// native-tier-compile.md, "Part 2c: the compile thread"; the model:
// docs/models/native-tier.md, "Part 2c of the compiling module").
//
// `kajo run|test --jit all|product` starts a program interpreted, and a
// thread of the VM compiles its methods into memory of the process while it
// runs. The thread is the publisher of the core's protocol (decisions 87 to
// 89 and 99): a participant outside the worker table (index workerCount +
// 2), the one thread that publishes. For a batch it
//
//   1. takes up to `NativeJitConfig.batch` requests (each a slot of the
//      requests' weak list naming a method only);
//   2. enters the VM and reads each method's facts from the running heap
//      (`liveNativeMethodInfo`), the method taken from its slot inside the
//      participation, a poll between two methods (nothing of the heap is
//      held across it); and leaves;
//   3. takes a span of the one resume table from its allocator
//      (`NativeSpans`: first fit, else the high-water mark), as many entries
//      as the batch's instructions (a bound the lowering's resume points
//      never pass), and lowers the facts into memory with the repository's
//      own lowering (`kajo_lower_memory`, an arena of the region the unit
//      owns until the VM's end), outside the VM with no lock held; the
//      span's tail past the unit's resume count goes back at once;
//   4. publishes each group by the core's steps (`publishCompiled`): inside
//      a participation, the request's slot read again, the method's hash
//      compared again with the group's, and before the first line store of
//      the unit its entries written into its span and the unit registered
//      in the next unit slot (so a unit none of whose groups was published
//      is never registered: its span goes back and its slot is not used).
//
// A unit made at run time has its own span, no next generation and no
// holder: when it retires (a stop emptied its last line) the publisher
// gives its span back to the allocator after the code epoch passed the
// retirement (`serviceRetired`), where a module file's unit gives its range
// to its next generation. Its code and tables stay mapped until the VM's end
// (part 2d gives them out again).
//
// What the facts reader reads: the method and the objects made and pinned
// for good with it (its bytecodes, its literal frame, its block methods),
// never a Symbol's or a class's body. Those may be relocated, and the
// publisher keeps no epoch word, so a block the relocator evacuated could be
// freed under its read (the brief's starting position read "inside a
// participation" as enough; it is not, docs/modules/native-tier-compile.md
// "Part 2c as built"). A send's arity is the instruction's own operand, a
// closure's literal is a block method (pinned), the instance-variable range
// is not checked again (the method was verified when it was made); the name
// is the method's oop.
//
// Waits. The thread waits untimed on `requestCond` with nothing to do; a
// request (the bind's are there at start; an install's signals), a
// retirement (`retireUnit` signals), the shutdown (`stopPublisherThread`
// signals) wake it, each under `requestLock`. While a retired unit waits
// for the code epoch it waits 100 µs at a time, as the vehicle's publisher
// does. `requestLock` is never held across a wait for a stop or across a
// compile.

/// A method's content hash as a set's key (the subset `--jit product`
/// chose, by content: the image's file and the running heap name the same
/// methods by hash).
package struct NativeHashKey: Hashable, Sendable {
    package let h0: UInt64
    package let h1: UInt64
    package init(_ h: (UInt64, UInt64)) { (h0, h1) = h }
}

/// What the compile thread compiles and with what (kajo's `--jit`), behind
/// `VMConfig.nativeTier` (a class: no offset of `VMConfig` moves).
@safe package final class NativeJitConfig: @unchecked Sendable {
    /// `all` or `product`, for the run line.
    package let mode: String
    /// The methods to compile at start by content (`product`: the subset
    /// rule's choice); nil: every method. An install's method is asked for
    /// whatever this says.
    package let chosen: Set<NativeHashKey>?
    /// The lowering's flags (`LOWER_*`; `kajo aot`'s options).
    package let flags: UInt64
    /// Requests a batch takes at most.
    package let batch: Int
    /// Unit slots reserved at the bind for units made at run time.
    package let unitCapacity: Int
    /// The lowering's memory front: `kajo_lower_memory` and
    /// `kajo_lower_memory_release`, and the region (nil: the process's).
    let lower: UnsafeRawPointer
    let release: UnsafeRawPointer
    let region: UnsafeRawPointer?
    /// A test's hold before each batch's lowering, microseconds (the time
    /// to a safepoint with the compile thread measured, a VM ended
    /// mid-batch).
    package let holdUs: Int
    /// Part 3a (Native/NativeHot.swift): `hot` asks for nothing at the bind
    /// and lets workers ask for what they spend their time in: a method
    /// whose frame `ticks` budget checks found with no line, or that native
    /// code left for `calls` times with no code. The interpreter enters
    /// compiled code at a send (`entry`, every mode; `KAJO_JIT_ENTRY=0` off).
    /// The compile thread gathers requests for `gatherUs` after the first
    /// before it takes a batch that is not full.
    package let hot: Bool
    package let ticks: Int
    package let calls: Int
    package let entry: Bool
    package let gatherUs: Int
    /// Inlined sends, part 1b (docs/modules/inlined-sends.md): workers guess
    /// callees for the methods they ask for and the lowering inlines the
    /// eligible ones (`LOWER_INLINE`, set here only; `KAJO_JIT_INLINE=0`
    /// off, `=1` on, unset `inlineByDefault`). `inlineFlags`: more lowering
    /// flags with it (the tests' broken variants).
    package let inline: Bool
    package let inlineFlags: UInt64
    /// The default under `--jit`: off by part 1b's rule
    /// (~/kajo-scratch/inlining/v1/rule.txt), on since part 2b's
    /// (~/kajo-scratch/inlining/v2/part2b/rule.txt, below).
    package static let inlineByDefault = true
    /// Inlined sends, part 2 (docs/modules/inlined-sends.md): the special
    /// sends' inline forms (`LOWER_SPECIAL_FORMS`; `KAJO_JIT_SPECIAL_FORMS`)
    /// and the special sends native code makes itself
    /// (`LOWER_SPECIAL_SENDS`; `KAJO_JIT_SPECIAL_SENDS`), set here only;
    /// with `inline` a worker's guesses also name the selectors of its
    /// special sends. The defaults are decided by the part's rule
    /// (~/kajo-scratch/inlining/v2/rule.txt).
    package let specialForms: Bool
    package let specialSends: Bool
    /// The rule's reading of 2026-12-14 (run3 on b9b14a4,
    /// ~/kajo-scratch/inlining/v2/part2/rule/read3.txt): the forms pass
    /// every clause and are on; the special sends (with or without
    /// inlining) failed P3 on st-sends and stayed off. Part 2b made a
    /// special site's slow block one tail call of `k_special_send`, and its
    /// rule's reading of 2026-12-15 (on 7d11f80,
    /// ~/kajo-scratch/inlining/v2/part2b/rule/read.txt) passes the special
    /// sends with and without inlining and names both on: the forms, the
    /// special sends and inlining are the default.
    package static let specialFormsByDefault = true
    package static let specialSendsByDefault = true
    /// Inlined sends, part 2, step 0: the workers' tally of their calls
    /// into the VM (`NativeSlowTally`), by hand (`KAJO_JIT_TALLY=1`) and in
    /// the tests; off by default (it cost about 3 ns a call).
    package let tally: Bool
    /// Inlined sends, part 3 (docs/modules/inlined-sends.md): the
    /// primitive methods' forms (`LOWER_PRIM_FORMS`; `KAJO_JIT_PRIM_FORMS`,
    /// step 2), set here only. On since the part's rule
    /// (~/kajo-scratch/inlining/v3/rule.txt; its reading of 2026-12-15 on
    /// 760bf9c, rule/read2.txt) named it with the exec forms.
    package let primForms: Bool
    package static let primFormsByDefault = true
    /// Step 3: `class_of` in compiled code and a hot pc after
    /// `push_closure` and `push_new_array` (`LOWER_EXEC_FORMS`;
    /// `KAJO_JIT_EXEC_FORMS`). On by the same reading.
    package let execForms: Bool
    package static let execFormsByDefault = true
    /// Step 4: when the compile thread reads a method's facts it adds the
    /// block methods of its literal frame, and theirs, to the same batch,
    /// each with a slot of the requests' weak list as a request has
    /// (`KAJO_JIT_BLOCKS`). Off: the rule's block run again on 760bf9c (the
    /// code changed after its first block, rule/read2.txt) named PE, the
    /// fewer switches within the bound of PEB on K and T. Part 4's rule
    /// (~/kajo-scratch/inlining/v4/rule.txt) named ANB on ea52a3f and,
    /// run again on the fixed closure form (99306a3, rule/read2.txt with
    /// the pooled second block of change 3, run3.txt), AN: off again.
    /// Calling C, part 1, part 0 a (docs/modules/ffi-call.md): one
    /// confirming block under ~/kajo-scratch/ffi/call/rule-blocks.txt on
    /// 843ea98 (blocks/read.txt: G 0.9838, C 1.0013 at most, F 0.9993 and
    /// 0.9982, R and Q held): on.
    package let blocksWithMethod: Bool
    package static let blocksWithMethodByDefault = true
    /// Inlined sends, part 4 (docs/modules/inlined-sends.md): a closure
    /// whose block needs no home made in compiled code (`LOWER_ALLOC_FORMS`;
    /// `KAJO_JIT_ALLOC_FORMS`, step 3), and primitives 4 and 3 of a fixed or
    /// variable class in their activation (`LOWER_ALLOC_PRIMS`;
    /// `KAJO_JIT_ALLOC_PRIMS`, step 4). On since the part's rule
    /// (~/kajo-scratch/inlining/v4/rule.txt) named AN on 99306a3 (rule/
    /// read2.txt and the pooled second block of change 3): both, and not
    /// part 3's blocks.
    package let allocForms: Bool
    package static let allocFormsByDefault = true
    package let allocPrims: Bool
    package static let allocPrimsByDefault = true

    package init(mode: String, chosen: Set<NativeHashKey>?, flags: UInt64, batch: Int = 32, unitCapacity: Int = 16384,
                 lower: UnsafeRawPointer, release: UnsafeRawPointer, region: UnsafeRawPointer? = nil, holdUs: Int = 0,
                 ticks: Int = 64, calls: Int = 256, entry: Bool = true, gatherUs: Int = 2000,
                 inline: Bool = NativeJitConfig.inlineByDefault, inlineFlags: UInt64 = 0,
                 specialForms: Bool = NativeJitConfig.specialFormsByDefault,
                 specialSends: Bool = NativeJitConfig.specialSendsByDefault, tally: Bool = false,
                 primForms: Bool = NativeJitConfig.primFormsByDefault,
                 execForms: Bool = NativeJitConfig.execFormsByDefault,
                 blocksWithMethod: Bool = NativeJitConfig.blocksWithMethodByDefault,
                 allocForms: Bool = NativeJitConfig.allocFormsByDefault,
                 allocPrims: Bool = NativeJitConfig.allocPrimsByDefault) {
        self.mode = mode
        self.chosen = chosen
        self.flags = flags
        self.batch = max(1, batch)
        self.unitCapacity = max(1, unitCapacity)
        unsafe self.lower = lower
        unsafe self.release = release
        unsafe self.region = region
        self.holdUs = holdUs
        self.hot = mode == "hot"
        self.ticks = max(1, min(ticks, 1 << 30))
        self.calls = max(1, min(calls, 65535))
        self.entry = entry
        self.gatherUs = max(0, gatherUs)
        self.inline = inline
        self.inlineFlags = inlineFlags
        self.specialForms = specialForms
        self.specialSends = specialSends
        self.tally = tally
        self.primForms = primForms
        self.execForms = execForms
        self.blocksWithMethod = blocksWithMethod
        self.allocForms = allocForms
        self.allocPrims = allocPrims
    }
}

/// Inlined sends, part 1b: the lowering's flag (`LOWER_INLINE` in
/// `lower/src/lib.rs`; both sides' tests name the value).
package let nativeLowerInline: UInt64 = 262144

/// Inlined sends, part 2: the lowering's flags `LOWER_SPECIAL_FORMS` and
/// `LOWER_SPECIAL_SENDS` and the broken variants' (both sides' tests name
/// the values).
package let nativeLowerSpecialForms: UInt64 = 1 << 23
package let nativeLowerSpecialSends: UInt64 = 1 << 24
package let nativeLowerBrokenFormNoBounds: UInt64 = 1 << 25
package let nativeLowerBrokenFormNoReadOnly: UInt64 = 1 << 26
package let nativeLowerBrokenFormNoCheck: UInt64 = 1 << 27
package let nativeLowerBrokenFormTruncDiv: UInt64 = 1 << 28
package let nativeLowerBrokenSendWrongSelector: UInt64 = 1 << 29
package let nativeLowerBrokenSendWrongArgc: UInt64 = 1 << 30
package let nativeLowerBrokenSendNumber: UInt64 = 1 << 31
/// Inlined sends, part 3, step 0: the twin of `LOWER_BROKEN_PLAIN_STORE`
/// for the `at:put:` form's and an inlined body's heap stores
/// (`LOWER_BROKEN_FORM_PLAIN_STORE`; the store table's test).
package let nativeLowerBrokenFormPlainStore: UInt64 = 1 << 32
/// Inlined sends, part 3, step 2: `LOWER_PRIM_FORMS` and its broken
/// variants (the upper bound left out, the long-object test left out,
/// `slotAt:` with the barrier word ignored).
package let nativeLowerPrimForms: UInt64 = 1 << 33
/// Step 3: `LOWER_EXEC_FORMS`.
package let nativeLowerExecForms: UInt64 = 1 << 34
package let nativeLowerBrokenPrimNoBounds: UInt64 = 1 << 35
package let nativeLowerBrokenPrimNoLong: UInt64 = 1 << 36
package let nativeLowerBrokenPrimNoBarrier: UInt64 = 1 << 37
/// Inlined sends, part 4: `LOWER_ALLOC_FORMS`, `LOWER_ALLOC_PRIMS` and
/// their broken variants (both sides' tests name the values).
package let nativeLowerAllocForms: UInt64 = 1 << 38
package let nativeLowerAllocPrims: UInt64 = 1 << 39
package let nativeLowerBrokenAllocNoNext: UInt64 = 1 << 40
package let nativeLowerBrokenAllocNoBackref: UInt64 = 1 << 41
package let nativeLowerBrokenAllocNoEnd: UInt64 = 1 << 42
package let nativeLowerBrokenAllocNoFastLimit: UInt64 = 1 << 43
package let nativeLowerBrokenAllocNoYoungMark: UInt64 = 1 << 44
package let nativeLowerBrokenAllocStateFirst: UInt64 = 1 << 45
package let nativeLowerBrokenAllocNoValueTest: UInt64 = 1 << 46
/// Calling C, part 1, part 0 b: `LOWER_BROKEN_ALLOC_FIXED_ANY_SIZE`.
package let nativeLowerBrokenAllocFixedAnySize: UInt64 = 1 << 47

/// The resume table's spans not held by any unit: first fit, else the
/// high-water mark. The publisher's alone.
struct NativeSpans {
    /// Free spans, sorted by base, none adjacent.
    var free: [(base: Int, count: Int)] = []
    var high = 0
    var given = 0
    var givenBack = 0
    /// Part 3a, step 0c: the entries a retired unit gave back that no later
    /// unit has taken yet, and the spans a later unit took that overlap
    /// them (a retired unit's span in a later unit's hands; the run line's
    /// `nativeSpansReused`).
    var retired: [(base: Int, count: Int)] = []
    var reusedFromRetired = 0

    /// A span of `n` entries, or nil when the table has no room.
    mutating func take(_ n: Int, capacity: Int) -> Int? {
        if let i = free.firstIndex(where: { $0.count >= n }) {
            let base = free[i].base
            if free[i].count == n { free.remove(at: i) } else { free[i] = (base + n, free[i].count - n) }
            given += 1
            noteTaken(base, n)
            return base
        }
        guard high + n <= capacity else { return nil }
        high += n
        given += 1
        noteTaken(high - n, n)
        return high - n
    }

    /// Part 3a, step 0c: a span taken over entries a retired unit gave back
    /// is counted once, and those entries are no longer the retired unit's.
    private mutating func noteTaken(_ base: Int, _ n: Int) {
        guard !retired.isEmpty else { return }
        var hit = false
        var kept: [(base: Int, count: Int)] = []
        for r in retired {
            let lo = max(r.base, base), hi = min(r.base + r.count, base + n)
            if lo < hi {
                hit = true
                if r.base < lo { kept.append((r.base, lo - r.base)) }
                if hi < r.base + r.count { kept.append((hi, r.base + r.count - hi)) }
            } else {
                kept.append(r)
            }
        }
        retired = kept
        if hit { reusedFromRetired += 1 }
    }

    /// `n` entries from `base` back, merged with their neighbours. Part 3a:
    /// `fromRetired` for a retired unit's span (`serviceRetired`).
    mutating func give(_ base: Int, _ n: Int, fromRetired: Bool) {
        guard n > 0 else { return }
        if fromRetired { retired.append((base, n)) }
        give(base, n)
    }

    /// `n` entries from `base` back, merged with their neighbours.
    mutating func give(_ base: Int, _ n: Int) {
        guard n > 0 else { return }
        givenBack += 1
        var i = free.firstIndex { $0.base > base } ?? free.count
        free.insert((base, n), at: i)
        if i + 1 < free.count && free[i].base + free[i].count == free[i + 1].base {
            free[i].count += free[i + 1].count
            free.remove(at: i + 1)
        }
        if i > 0 && free[i - 1].base + free[i - 1].count == free[i].base {
            free[i - 1].count += free[i].count
            free.remove(at: i)
            i -= 1
        }
        // The tail at the high-water mark goes back to it.
        if let last = free.last, last.base + last.count == high {
            high = last.base
            free.removeLast()
        }
    }
}

/// What the run line and a running host's reports say of the compile thread
/// (docs/modules/jit-report-race.md). The thread writes its own copy
/// (`NativeCompileOwn.record`) and hands copies over whole
/// (`handOverRecord`); every reader takes the one handed over last
/// (`compileRecord`).
struct NativeCompileRecord: Sendable {
    /// The line that says why compiling stopped (a full or refused region,
    /// no span, no unit slot); nil while it compiles.
    var stopped: String? = nil
    var stoppedCause = ""
    var batches = 0
    var methodsRead = 0
    var lowered = 0
    var declined = 0
    var failed = 0
    var unreadable = 0
    var batchesFailed = 0
    var unpublished = 0
    /// Part 3a: the gathering waits.
    var gatherWaits = 0
    /// The span allocator's numbers (`NativeSpans`), as of the hand-over.
    var spansGiven = 0
    var spansGivenBack = 0
    var spanHigh = 0
    var codeBytes = 0
    var dataBytes = 0
    var regionBytes = 0
    var regionCodeHigh = 0
    var regionDataHigh = 0
    var cpuNs: UInt64 = 0
    var factsNs: UInt64 = 0
    var lowerNs: UInt64 = 0
    var insideMaxNs: UInt64 = 0
    var insideNs: UInt64 = 0
    var lastPublishedNs: UInt64 = 0
    /// Part 3a: the first publication (the time to the first code).
    var firstPublishedNs: UInt64 = 0
    var startNs: UInt64 = 0
    var declinedReasons: [String] = []
    /// Inlined sends, part 1b: guesses read at the facts' read, sites
    /// compiled with a guess (inlined), groups with inlined code, and the
    /// guesses not inlined by the lowering's reason.
    var inlineGuesses = 0
    var inlineSites = 0
    var inlineGroups = 0
    var inlineNot: [String: Int] = [:]
    /// Inlined sends, part 3, step 4: block methods added to a batch with
    /// the method whose literal frame named them.
    var blocksAdded = 0
}

/// The compile thread's own state (in `NativePublisherOwn`): its spans, the
/// arenas of the units it made (released at the VM's end) and its record
/// as it writes it.
struct NativeCompileOwn {
    var spans = NativeSpans()
    var handles: [UInt] = []
    var record = NativeCompileRecord()
    /// The QoS to restore after a participation (raised for it).
    var restore: UInt32? = nil
}

/// The compile thread hands its record over, outside the VM and holding no
/// lock: at its start, once a batch is lowered and counted and before its
/// first group is published (whoever sees a group published reads the
/// batch that made it), at every batch's end, when it stops compiling, when
/// a retired unit's span came back, and at its own end (so after the join
/// the record handed over is all of it).
func handOverRecord(_ ps: UnsafeMutablePointer<NativePublisher>) {
    let own = unsafe ps.own
    unsafe own.pointee.compile.record.spansGiven = own.pointee.compile.spans.given
    unsafe own.pointee.compile.record.spansGivenBack = own.pointee.compile.spans.givenBack
    unsafe own.pointee.compile.record.spanHigh = own.pointee.compile.spans.high
    var r = unsafe own.pointee.compile.record
    // Swapped, so that the record it replaces is freed after the lock.
    unsafe ps.pointee.handed.withLock { swap(&$0, &r) }
}

/// The compile thread's record for a reader on any thread, in a stop or
/// not: the one handed over last. The broken variant reads the thread's own.
func compileRecord(_ vm: VMPointer, _ ps: UnsafeMutablePointer<NativePublisher>) -> NativeCompileRecord {
    if unsafe vm.pointee.config.nativeCompileSwitches.jitReportReadsOwn { return unsafe ps.own.pointee.compile.record }
    return unsafe ps.pointee.handed.withLock { $0 }
}

// MARK: - the facts from the running heap

/// One method's facts read from a running heap: what `Image.nativeMethodInfo`
/// reads of an image file, from the method and the objects pinned for good
/// with it only (above). The name is the method's oop. nil when the method's
/// shape is not one the make primitive makes (never for a made method).
func liveNativeMethodInfo(_ om: ObjectMemory, _ m: Oop) -> NativeMethodInfo? {
    guard let hash = nativeMethodHash(om, m) else { return nil }
    func int(_ i: Int) -> Int? {
        let v = om.load(m, i)
        return v.isSmallInteger && v.smallIntegerValue >= 0 && v.smallIntegerValue < 1 << 20 ? Int(v.smallIntegerValue) : nil
    }
    guard let argc = int(MethodLayout.argc), let temps = int(MethodLayout.temps), let maxStack = int(MethodLayout.maxStack),
          let prim = int(MethodLayout.primitive), let flagsI = int(MethodLayout.flags), let copied = int(MethodLayout.copied)
    else { return nil }
    let flags = Int64(flagsI)
    let isBlock = flags & MethodFlags.block != 0
    let lits = om.load(m, MethodLayout.literals)
    let bytes = om.bytes(of: om.load(m, MethodLayout.bytecodes))
    let n = Int(om.count(of: lits))
    guard let (_, decoded) = plainInstructions(bytes) else { return nil }
    // The literals' kinds from the instructions that use them: a send's
    // literal is a selector of the send's own argument count, a closure's a
    // block method (pinned for good with the method).
    var kinds: [Int: LiteralInfo] = [:]
    for d in decoded where d.a < n {
        switch d.op {
        case .send, .sendSuper: kinds[d.a] = .selector(arity: d.b)
        case .pushClosure:
            let l = om.load(lits, d.a)
            let fl = om.load(l, MethodLayout.flags), cp = om.load(l, MethodLayout.copied), a = om.load(l, MethodLayout.argc)
            guard fl.isSmallInteger, cp.isSmallInteger, a.isSmallInteger else { return nil }
            kinds[d.a] = .block(args: Int(a.smallIntegerValue), copied: Int(cp.smallIntegerValue),
                                needsHome: fl.smallIntegerValue & MethodFlags.needsHome != 0)
        default: break
        }
    }
    let shape = CodeShape(argc: argc, addressableTemps: isBlock ? argc + temps - 1 : argc + temps, literalCount: n,
                          isBlock: isBlock, needsHome: flags & MethodFlags.needsHome != 0, ivarRange: 0..<(1 << 20),
                          maxStackLimit: LoaderLimits().maxStack)
    guard let v = try? verifyBytecodes(bytes, shape, literal: { kinds[$0] ?? .other }),
          v.maxStack <= maxStack, v.depths.count == v.instructions.count else { return nil }
    let literals = (0..<n).map { om.load(lits, $0).raw }
    var instrs: [NativeInstruction] = []
    instrs.reserveCapacity(v.instructions.count)
    for (k, d) in v.instructions.enumerated() {
        instrs.append(NativeInstruction(op: d.op, offset: d.offset, length: d.length, a: d.a, b: d.b,
                                        extended: d.length > d.op.length, depth: v.depths[k]))
    }
    var info = NativeMethodInfo(oop: m.raw, name: "m\(m.raw)", argc: argc, temps: temps, maxStack: maxStack, flags: flags,
                                primitive: prim, copied: copied, codeLength: bytes.count, instructions: instrs, literals: literals,
                                hash: hash, selector: om.load(m, MethodLayout.selector).raw)
    info.homeLiterals = kinds.compactMap { k, v in if case .block(_, _, true) = v { return k } else { return nil } }.sorted()
    return info
}

/// The facts' format version the lowering reads (`FACTS_VERSION` in
/// `lower/src/lib.rs`). 3 since inlined sends, part 1b: a method may carry
/// its guessed callees (`inline` ... `iend`). 4 since inlined sends,
/// part 2: the special selectors' oops (`SPECIAL_SEL_<index>`) and the
/// constants of interface version 6. 5 since inlined sends, part 3, step 2:
/// the constants of interface version 7 (`CLS_STRING`, `CLS_SYMBOL`,
/// `CHAR_TAG`, the worker's `W_NPRIM_*` and `W_NEXEC_CLASSOF`). 6 since
/// step 3: `W_OM_SHARED`, `SHARED_GC` and `GC_CLASS_TABLE` (interface 8).
/// 7 since inlined sends, part 4: a method's `bhome` line (the literal
/// indexes of its block methods that need a home) and the constants of
/// interface version 9.
package let nativeFactsVersion = 7

/// The facts as the lowering reads them: a version line, the layout
/// constants (so the layout hash stays this side's), the unit's first index
/// of the one resume table and its number, the three oops the code folds,
/// the opcodes it tells apart by number, and every method with its literals
/// and plain instructions. `kajo aot`'s object file and the compile thread
/// write their text here, one function for both.
package func nativeFactsText(_ infos: [NativeMethodInfo], nilOop: UInt64, trueOop: UInt64, falseOop: UInt64,
                             resumeBase: Int = 0, unit: Int = 0, inlines: [UInt64: [NativeMethodInfo]] = [:],
                             specials: [UInt64] = []) -> String {
    var d = "kajo-facts \(nativeFactsVersion)\n"
    d.reserveCapacity(infos.count * 700 + 4096)
    for (n, v) in NativeLayout.constants { d += "const \(n) \(v)\n" }
    // The native tier's core, part 2: the unit's first index of the one
    // resume table and its number (not layout: not in the hash).
    d += "const RESUME_BASE \(resumeBase)\nconst UNIT \(unit)\n"
    d += "const LAYOUT_HASH0 \(NativeLayout.hash.0)\nconst LAYOUT_HASH1 \(NativeLayout.hash.1)\n"
    d += "const NILV \(nilOop)\nconst TRUEV \(trueOop)\nconst FALSEV \(falseOop)\n"
    d += "const OP_ADD \(Opcode.add.rawValue)\nconst OP_NOTNIL \(Opcode.notNil.rawValue)\nconst OP_VALUE \(Opcode.value.rawValue)\n"
    d += "const MAGIC \(nativeModuleMagic)\n"
    // Inlined sends, part 2: the special selectors' Symbols by index (the
    // image's table; not layout), which the special sends native code makes
    // probe its cache with. 0 where none is given (`kajo aot`, which never
    // sets the flag that reads them).
    for i in 0..<specialSelectorNames.count { d += "const SPECIAL_SEL_\(i) \(i < specials.count ? specials[i] : 0)\n" }
    for m in infos {
        let name = String(m.name.map { $0.isWhitespace ? "_" : $0 })
        d += "method \(m.oop) \(m.argc) \(m.temps) \(m.maxStack) \(m.flags) \(m.primitive) \(m.copied) \(m.codeLength) \(m.hash.0) \(m.hash.1) \(m.isBlock ? 1 : 0) \(m.selector) \(name)\n"
        d += "lits" + m.literals.map { " \($0)" }.joined() + "\n"
        d += "bhome" + m.homeLiterals.map { " \($0)" }.joined() + "\n"
        for i in m.instructions {
            d += "ins \(i.op.rawValue) \(i.op.mnemonic) \(i.offset) \(i.length) \(i.a) \(i.b) \(i.extended ? 1 : 0) \(i.depth) \(i.op.isJump ? 1 : 0) \(i.op.specialArgc)\n"
        }
        // Inlined sends, part 1b: the callees a worker guessed for the
        // method's plain sends (the lowering decides which it inlines).
        for c in inlines[m.oop] ?? [] {
            d += "inline \(c.oop) \(c.argc) \(c.temps) \(c.maxStack) \(c.flags) \(c.primitive) \(c.codeLength) \(c.selector) \(c.isBlock ? 1 : 0)\n"
            d += "ilits" + c.literals.map { " \($0)" }.joined() + "\n"
            for i in c.instructions {
                d += "iins \(i.op.rawValue) \(i.op.mnemonic) \(i.offset) \(i.length) \(i.a) \(i.b) \(i.extended ? 1 : 0) \(i.depth) \(i.op.isJump ? 1 : 0) \(i.op.specialArgc)\n"
            }
            d += "iend\n"
        }
        d += "end\n"
    }
    return d
}

// MARK: - the compile thread

/// Why the lowering made no code (`lower/src/memory.rs`, `CAUSE_*`).
private func causeName(_ c: UInt64) -> String {
    switch c {
    case 1: "refused"
    case 2: "full"
    case 3: "facts"
    default: "lowering"
    }
}

/// What one lowering answered: the code's handle and descriptor, or the
/// cause and the reason; the declines and the report's numbers.
private struct Lowered {
    var handle: UInt = 0
    /// The descriptor's address, 0 when none.
    var descriptor: UInt = 0
    var cause = ""
    var message = ""
    var declined: [String] = []
    var codeBytes = 0, dataBytes = 0, regionBytes = 0, regionCodeHigh = 0, regionDataHigh = 0
}

/// `text` lowered into memory through the configured front.
private func lowerIntoMemory(_ jit: NativeJitConfig, _ text: String, inline: Bool) -> Lowered {
    typealias MemoryFn = @convention(c) (UnsafePointer<UInt8>?, Int, UInt64, UnsafeRawPointer?, UnsafeMutableRawPointer,
                                         UnsafeMutablePointer<UInt8>, Int) -> UnsafeMutableRawPointer?
    let report = UnsafeMutableRawPointer.allocate(byteCount: 17 * 8, alignment: 8)
    let message = UnsafeMutablePointer<UInt8>.allocate(capacity: 1 << 16)
    defer {
        unsafe report.deallocate()
        unsafe message.deallocate()
    }
    unsafe report.initializeMemory(as: UInt8.self, repeating: 0, count: 17 * 8)
    unsafe message.initialize(repeating: 0, count: 1 << 16)
    let lower = unsafe unsafeBitCast(jit.lower, to: MemoryFn.self)
    let bytes = Array(text.utf8)
    let handle = bytes.withUnsafeBufferPointer { b in
        unsafe lower(b.baseAddress, b.count, jit.flags | (inline ? nativeLowerInline : 0) | jit.inlineFlags
                     | (jit.specialForms ? nativeLowerSpecialForms : 0) | (jit.specialSends ? nativeLowerSpecialSends : 0)
                     | (jit.primForms ? nativeLowerPrimForms : 0) | (jit.execForms ? nativeLowerExecForms : 0)
                     | (jit.allocForms ? nativeLowerAllocForms : 0) | (jit.allocPrims ? nativeLowerAllocPrims : 0),
                     jit.region, report, message, 1 << 16)
    }
    func word(_ i: Int) -> Int { Int(truncatingIfNeeded: unsafe report.load(fromByteOffset: i * 8, as: UInt64.self)) }
    var out = Lowered()
    out.codeBytes = word(6); out.dataBytes = word(7)
    out.regionBytes = word(10); out.regionCodeHigh = word(11); out.regionDataHigh = word(12)
    let said = unsafe String(cString: message)
    if let h = unsafe handle, word(0) != 0 {
        out.handle = UInt(bitPattern: h)
        out.descriptor = UInt(truncatingIfNeeded: word(0))
        out.declined = said.split(separator: "\n").map(String.init)
    } else {
        out.cause = causeName(UInt64(word(9)))
        out.message = said.isEmpty ? "the lowering answered no code" : said
    }
    return out
}

/// Release the arenas of every unit the compile thread made (the VM's end,
/// after every thread was joined and the binding released).
func releaseCompiledUnits(_ jit: NativeJitConfig, _ own: inout NativeCompileOwn) {
    typealias ReleaseFn = @convention(c) (UnsafeMutableRawPointer?) -> Void
    let release = unsafe unsafeBitCast(jit.release, to: ReleaseFn.self)
    for h in own.handles { unsafe release(UnsafeMutableRawPointer(bitPattern: h)) }
    own.handles.removeAll()
}

/// The compile thread's loop: service retirements, take a batch, compile
/// and publish it; with nothing to do, wait untimed on `requestCond`.
func compileLoop(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher, unsafe b.pointee.jit != nil else { return }
    let sh = unsafe b.pointee.shared
    let own = unsafe ps.own
    let c0 = Clock.threadCPUNs()
    while unsafe !sh.pointee.shutdown.load(ordering: .relaxed) {
        // Part 3a: with requests coming a few at a time (`--jit hot`), a
        // batch that is not full waits for more until `gatherUs` passed
        // since its first request: a timed wait only while a request is
        // pending; with none the wait below is untimed.
        if unsafe gatherWait(vm, b) { continue }
        if unsafe compileStep(vm) { continue }
        let waiting = unsafe b.pointee.codeEpochWanted.pointee.load(ordering: .relaxed) != 0
        unsafe b.pointee.requestLock.lock()
        if unsafe !b.pointee.queue.pointee.wake && b.pointee.queue.pointee.items.isEmpty
            && !sh.pointee.shutdown.load(ordering: .relaxed) {
            if waiting {
                unsafe b.pointee.requestCond.wait(b.pointee.requestLock, relativeNs: 100_000)
            } else {
                unsafe b.pointee.requestCond.wait(b.pointee.requestLock)
            }
        }
        unsafe b.pointee.queue.pointee.wake = false
        unsafe b.pointee.requestLock.unlock()
    }
    unsafe own.pointee.compile.record.cpuNs = Clock.threadCPUNs() &- c0
    unsafe handOverRecord(ps)
}

/// Part 3a: wait while fewer requests than a batch are queued and the first
/// of them is younger than `gatherUs` (timed, under `requestLock`; a
/// request, a retirement and the shutdown each signal). Answers whether it
/// waited. Not with requests of the bind's left, nor a test's hold.
private func gatherWait(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>) -> Bool {
    guard let jit = unsafe b.pointee.jit, jit.hot, jit.gatherUs > 0, let ps = unsafe b.pointee.publisher,
          unsafe ps.own.pointee.ready.isEmpty else { return false }
    unsafe b.pointee.requestLock.lock()
    defer { unsafe b.pointee.requestLock.unlock() }
    let n = unsafe b.pointee.queue.pointee.items.count
    guard n > 0 && n < jit.batch, unsafe !b.pointee.shared.pointee.shutdown.load(ordering: .relaxed) else { return false }
    let age = unsafe nanoseconds() &- b.pointee.queue.pointee.firstAt
    let limit = UInt64(jit.gatherUs) &* 1000
    guard age < limit else { return false }
    unsafe b.pointee.requestCond.wait(b.pointee.requestLock, relativeNs: limit &- age)
    unsafe ps.own.pointee.compile.record.gatherWaits += 1
    return true
}

/// One step of the compile thread: the retired units serviced, then one
/// batch taken, compiled and published. Answers whether it took a batch.
/// The thread's loop, or a test on its own thread when no compile thread
/// runs (`VM.compileNativeNext`).
func compileStep(_ vm: VMPointer) -> Bool {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher, let jit = unsafe b.pointee.jit else { return false }
    let own = unsafe ps.own
    unsafe serviceRetired(vm, b, ps)
    var batch: [NativeRequest] = []
    let hold = unsafe vm.pointee.config.nativeCompileSwitches.holdRunTimeRequests
    while batch.count < jit.batch, let rq = unsafe takeRequest(b, ps, hold: hold) { batch.append(rq) }
    guard !batch.isEmpty else { return false }
    if unsafe own.pointee.compile.record.stopped != nil {
        // Compiling stopped (a full or refused region, no span, no slot): a
        // request's slot is freed and the program goes on.
        for rq in batch { unsafe releaseRequest(b, rq) }
        unsafe vm.count(.nativeJitRequestsAfterStop, UInt64(batch.count))
    } else {
        unsafe compileBatch(vm, b, ps, jit, batch)
    }
    return true
}

/// Start the compile thread (`VM.start`, with `--jit`): utility QoS while
/// it lowers (the brief; a stop it is the last parker of is measured).
func startCompileThread(_ vm: VMPointer) {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher, unsafe b.pointee.jit != nil else { return }
    unsafe ps.own.pointee.compile.record.startNs = nanoseconds()
    unsafe handOverRecord(ps)
    unsafe ps.pointee.owner.pointee.thread.store(NativePublisherOwner.starting, ordering: .relaxed)
    let (t, rc) = unsafe PlatformThread.create(priority: .utility, arg: UnsafeMutableRawPointer(vm)) { arg in
        let vm = unsafe arg.assumingMemoryBound(to: VMState.self)
        unsafe ownPublisherState(vm)
        unsafe compileLoop(vm)
        return nil
    }
    precondition(rc == 0, "pthread_create failed: \(rc)")
    unsafe ps.pointee.thread = t
}

/// Enter the VM as the publisher, timing the participation. The thread
/// lowers at utility QoS; for the length of a participation it runs at
/// user-initiated (counted, `nativeJitRaises`), since a stop waits for it
/// to park: under twelve busy loops at utility the compile thread was the
/// last parker of the stops with the longest times to a safepoint
/// (9.6 and 13.9 ms where the median read 0.01; part 2c's measurement,
/// docs/modules/native-tier-compile.record.md "Part 2c as built").
private func enterTimed(_ vm: VMPointer, _ pw: WorkerPointer, _ own: UnsafeMutablePointer<NativePublisherOwn>) -> UInt64 {
    let cur = ThreadPriority.current()
    if cur < .userInitiated {
        ThreadPriority.setCurrent(.userInitiated)
        unsafe own.pointee.compile.restore = cur.rawValue
        unsafe vm.count(.nativeJitRaises)
    }
    unsafe enterVM(vm, pw)
    return nanoseconds()
}

private func leaveTimed(_ vm: VMPointer, _ pw: WorkerPointer, _ own: UnsafeMutablePointer<NativePublisherOwn>, since t: UInt64) {
    let dt = nanoseconds() &- t
    unsafe own.pointee.compile.record.insideNs &+= dt
    if unsafe dt > own.pointee.compile.record.insideMaxNs { unsafe own.pointee.compile.record.insideMaxNs = dt }
    unsafe leaveVM(vm, pw)
    if let r = unsafe own.pointee.compile.restore {
        ThreadPriority.setCurrent(ThreadPriority(rawValue: r))
        unsafe own.pointee.compile.restore = nil
    }
}

/// Stop compiling with a line (the run goes on; requests are dropped).
private func stopCompiling(_ vm: VMPointer, _ ps: UnsafeMutablePointer<NativePublisher>, cause: String, _ why: String) {
    let own = unsafe ps.own
    guard unsafe own.pointee.compile.record.stopped == nil else { return }
    unsafe own.pointee.compile.record.stopped = why
    unsafe own.pointee.compile.record.stoppedCause = cause
    unsafe handOverRecord(ps)
    unsafe vm.count(.nativeJitStopped)
}

/// One batch: the facts, the lowering, the publication (above).
func compileBatch(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ ps: UnsafeMutablePointer<NativePublisher>,
                  _ jit: NativeJitConfig, _ batch: [NativeRequest]) {
    let own = unsafe ps.own
    let pw = unsafe ps.pointee.worker.unsafelyUnwrapped
    let om = unsafe vm.pointee.om
    let csw = unsafe vm.pointee.config.nativeCompileSwitches
    let hook = unsafe ps.pointee.hook
    func at(_ p: NativePublishPoint, _ m: UInt64) { if let f = unsafe hook.at { unsafe f(hook.context, p.rawValue, m) } }
    unsafe own.pointee.compile.record.batches += 1
    unsafe vm.count(.nativeJitBatches)
    defer { unsafe handOverRecord(ps) }
    // 1. The facts. The broken variant reads every slot and every method's
    // facts outside a participation (a stop can fall between the slot and
    // the entry's bytes).
    let tf = nanoseconds()
    var infos: [NativeMethodInfo] = []
    var reqs: [NativeRequest] = []
    let outside = csw.jitFactsReadOutside
    var early: [UInt64] = []
    // Part 1b: the callees each method's request guessed, by the method.
    var candidates: [UInt64: [(slot: Int, info: NativeMethodInfo)]] = [:]
    // Part 3a: a method asked for twice (two workers, or a worker and an
    // install) is lowered once; the later request's slot is freed.
    var seen = Set<UInt64>()
    for rq in batch {
        let m = unsafe requestMethod(b, rq)
        early.append(m)
        at(.factsRequested, m)
    }
    let t = unsafe outside ? 0 : enterTimed(vm, pw, own)
    for (i, rq) in batch.enumerated() {
        if unsafe !outside && i > 0 && vm.pointee.flag.pointee.load(ordering: .relaxed) & 1 != 0 {
            // A poll between two methods: nothing of the heap is held.
            unsafe park(vm, pw)
        }
        let m = unsafe outside ? early[i] : requestMethod(b, rq)
        if m == 0 {
            unsafe releaseRequest(b, rq)
            unsafe vm.count(.nativeRequestsDead)
            continue
        }
        if !requestNamesAMethod(om, m) {
            unsafe nativeVerifierFailed(vm, b, "the compile thread's request names entry \(m), which holds no method (a freed entry read for the facts)")
            unsafe releaseRequest(b, rq)
            unsafe vm.count(.nativeRequestsDropped)
            continue
        }
        if unsafe nativeGroup(b.pointee.table, m) != nil {
            unsafe releaseRequest(b, rq)
            unsafe vm.count(.nativeRequestsAlreadyBound)
            continue
        }
        // Part 1b, step 0, item 1: no lowering while it must wait (the
        // guesses go; the request comes back with none).
        if !outside, let e = unsafe nativeRebindWait(vm, b, m) {
            var w = rq
            for s in rq.guessSlots { unsafe releaseRequestSlot(b, s) }
            w.clearGuesses()
            unsafe nativeRebindDefer(vm, ps, w, e)
            continue
        }
        if !seen.insert(m).inserted {
            unsafe releaseRequest(b, rq)
            unsafe vm.count(.nativeJitDuplicates)
            continue
        }
        guard let info = liveNativeMethodInfo(om, Oop(raw: m)) else {
            unsafe own.pointee.compile.record.unreadable += 1
            unsafe releaseRequest(b, rq)
            continue
        }
        // Inlined sends, part 1b: each guess's callee, read from its slot
        // inside this participation (a death cleared it, a forward rewrote
        // it), with its facts; a cleared slot or no method's entry is no
        // callee, and its slot goes now.
        var cands: [(slot: Int, info: NativeMethodInfo)] = []
        for gs in rq.guessSlots {
            let g = unsafe outside ? 0 : requestMethod(b, gs)
            if g != 0, requestNamesAMethod(om, g), let gi = liveNativeMethodInfo(om, Oop(raw: g)) {
                cands.append((gs, gi))
            } else {
                unsafe releaseRequestSlot(b, gs)
            }
        }
        unsafe own.pointee.compile.record.inlineGuesses += cands.count
        if !cands.isEmpty { candidates[m] = cands }
        var kept = rq
        kept.clearGuesses()
        infos.append(info)
        reqs.append(kept)
        // Inlined sends, part 3, step 4: the block methods of the literal
        // frame, and theirs, read here, inside the participation, from a
        // method the request's slot named (so each is alive), each given a
        // slot of the weak list as a request has, which a death clears and
        // a forward rewrites until the publication reads it again. The
        // broken variant `jitBlocksAddedRaw` keeps the raw oop instead.
        if jit.blocksWithMethod && !outside {
            var work = info.literals
            while let l = work.popLast() {
                guard l != 0, Oop(raw: l).isObject, requestNamesAMethod(om, l),
                      unsafe nativeGroup(b.pointee.table, l) == nil, !seen.contains(l),
                      let bi = liveNativeMethodInfo(om, Oop(raw: l)), bi.isBlock else { continue }
                seen.insert(l)
                if csw.jitBlocksAddedRaw {
                    reqs.append(NativeRequest(slot: -1, unit: -1, group: 0, atRunTime: true, raw: l))
                } else {
                    reqs.append(NativeRequest(slot: unsafe takeRequestSlot(b, l), unit: -1, group: 0, atRunTime: true))
                }
                infos.append(bi)
                unsafe own.pointee.compile.record.blocksAdded += 1
                work.append(contentsOf: bi.literals)
            }
        }
    }
    if !outside { unsafe leaveTimed(vm, pw, own, since: t) }
    unsafe own.pointee.compile.record.factsNs &+= nanoseconds() &- tf
    unsafe own.pointee.compile.record.methodsRead += infos.count
    // Part 1b: the guesses' slots of a batch that is not published.
    func dropCandidates() { for (_, cs) in candidates { for c in cs { unsafe releaseRequestSlot(b, c.slot) } } }
    guard !infos.isEmpty else { dropCandidates(); return }
    func dropAll() {
        for rq in reqs { unsafe releaseRequestSlot(b, rq.slot) }
        dropCandidates()
    }
    // 2. A span and a unit slot.
    let bound = infos.reduce(1) { $0 + $1.instructions.count }
    let u = unsafe b.pointee.made.pointee.load(ordering: .relaxed)
    guard unsafe u < b.pointee.unitCapacity else {
        unsafe stopCompiling(vm, ps, cause: "slots", "every one of the \(b.pointee.unitCapacity) unit slots is used")
        dropAll()
        return
    }
    let reusedBefore = unsafe own.pointee.compile.spans.reusedFromRetired
    guard let base = unsafe own.pointee.compile.spans.take(bound, capacity: nativeResumeCapacity) else {
        unsafe stopCompiling(vm, ps, cause: "spans", "the resume table has no span of \(bound) entries left")
        dropAll()
        return
    }
    if unsafe own.pointee.compile.spans.reusedFromRetired != reusedBefore { unsafe vm.count(.nativeSpansReused) }
    // 3. The lowering, outside the VM with no lock held.
    if jit.holdUs > 0 { Sleep.microseconds(UInt32(min(jit.holdUs, 10_000_000))) }
    let text = unsafe nativeFactsText(infos, nilOop: vm.pointee.image.nilObject.raw, trueOop: vm.pointee.image.trueObject.raw,
                                      falseOop: vm.pointee.image.falseObject.raw, resumeBase: base, unit: u,
                                      inlines: candidates.mapValues { $0.map(\.info) },
                                      specials: vm.pointee.image.specialSelectors.map(\.raw))
    let tl = nanoseconds()
    let l = lowerIntoMemory(jit, text, inline: jit.inline)
    unsafe own.pointee.compile.record.lowerNs &+= nanoseconds() &- tl
    unsafe own.pointee.compile.record.regionBytes = max(own.pointee.compile.record.regionBytes, l.regionBytes)
    unsafe own.pointee.compile.record.regionCodeHigh = max(own.pointee.compile.record.regionCodeHigh, l.regionCodeHigh)
    unsafe own.pointee.compile.record.regionDataHigh = max(own.pointee.compile.record.regionDataHigh, l.regionDataHigh)
    guard let d = unsafe UnsafeRawPointer(bitPattern: l.descriptor) else {
        unsafe own.pointee.compile.spans.give(base, bound)
        dropAll()
        if l.cause == "full" || l.cause == "refused" {
            unsafe stopCompiling(vm, ps, cause: l.cause, l.message)
        } else {
            unsafe own.pointee.compile.record.batchesFailed += 1
            unsafe own.pointee.compile.record.declinedReasons.append("a batch of \(infos.count): \(l.message)")
        }
        return
    }
    unsafe own.pointee.compile.handles.append(l.handle)
    unsafe own.pointee.compile.record.codeBytes += l.codeBytes
    unsafe own.pointee.compile.record.dataBytes += l.dataBytes
    let module = unsafe NativeModule(descriptor: d)
    unsafe own.pointee.compile.record.lowered += Int(module.methodsGenerated)
    unsafe own.pointee.compile.record.declined += Int(module.methodsDeclined)
    unsafe own.pointee.compile.record.failed += l.declined.filter { $0.contains(": the lowering failed:") }.count
    if unsafe own.pointee.compile.record.declinedReasons.count < 64 {
        unsafe own.pointee.compile.record.declinedReasons += l.declined.filter { !$0.hasPrefix("inline") }.prefix(8)
    }
    // Part 1b: what the lowering inlined into each group (by its hash) and
    // why it did not inline the other guesses. A group's dependencies are
    // the callees compiled into it, whichever request of the batch carried
    // the guess (two methods of one content share a group); their slots are
    // kept for the publication's read, every other guess's slot goes now.
    var inlinedBy: [NativeHashKey: (oops: Set<UInt64>, sites: Int)] = [:]
    for line in l.declined {
        let f = line.split(separator: " ")
        guard f.count == 5, let h0 = UInt64(f[1]), let h1 = UInt64(f[2]), let o = UInt64(f[3]) else { continue }
        let key = NativeHashKey((h0, h1))
        if f[0] == "inline:" {
            let n = Int(f[4]) ?? 0
            inlinedBy[key, default: ([], 0)].oops.insert(o)
            inlinedBy[key, default: ([], 0)].sites += n
            unsafe own.pointee.compile.record.inlineSites += n
        } else if f[0] == "inline-no:" {
            unsafe own.pointee.compile.record.inlineNot[String(f[4]), default: 0] += 1
        }
    }
    unsafe own.pointee.compile.record.inlineGroups += inlinedBy.count
    var groupDeps: [NativeHashKey: [NativeReqDep]] = [:]
    var keptSlots: [Int] = []
    for info in infos {
        let key = NativeHashKey(info.hash)
        for c in candidates[info.oop] ?? [] {
            if let x = inlinedBy[key], x.oops.contains(c.info.oop), !(groupDeps[key]?.contains { $0.oop == c.info.oop } ?? false) {
                groupDeps[key, default: []].append(NativeReqDep(slot: c.slot, oop: c.info.oop))
                keptSlots.append(c.slot)
            } else {
                unsafe releaseRequestSlot(b, c.slot)
            }
        }
    }
    candidates = [:]
    defer { for s in keptSlots { unsafe releaseRequestSlot(b, s) } }
    unsafe vm.count(.nativeJitMethodsLowered, module.methodsGenerated)
    guard module.resumeBase == base && module.resumeCount <= bound && module.refusal(image: unsafe vm.pointee.image) == nil else {
        unsafe nativeVerifierFailed(vm, b, "unit \(u) came back with resume range \(module.resumeBase) + \(module.resumeCount), asked \(base) + \(bound)")
        unsafe own.pointee.compile.spans.give(base, bound)
        dropAll()
        return
    }
    // The span's tail past the unit's resume points goes back now.
    unsafe own.pointee.compile.spans.give(base + module.resumeCount, bound - module.resumeCount)
    var nu = unsafe NativeUnit(module: module, base: base, count: module.resumeCount, groups: module.pointer(ModuleOffset.groups),
                               groupCount: module.groupCount)
    unsafe nu.range = u
    unsafe nu.atRunTime = true
    unsafe (b.pointee.units + u).initialize(to: nu)
    // 4. The publication, method by method; the lowering's numbers first.
    unsafe handOverRecord(ps)
    var registered = false
    for (info, rq) in zip(infos, reqs) {
        at(.lowered, info.oop)
        guard let g = unsafe module.group(hash: info.hash) else {
            // Declined by the lowering (its reason is in the report).
            unsafe releaseRequestSlot(b, rq.slot)
            continue
        }
        let key = NativeHashKey(info.hash)
        var withDeps = rq
        withDeps.deps = groupDeps[key] ?? []
        if unsafe publishCompiled(vm, b, ps, withDeps, unit: u, group: UInt(bitPattern: g), registered: &registered,
                                  inlineSites: inlinedBy[key]?.sites ?? 0) == .published {
            unsafe own.pointee.compile.record.lastPublishedNs = nanoseconds()
        }
    }
    if !registered {
        // No group published: never registered, its slot not used, its span
        // back now (no line ever named it).
        unsafe (b.pointee.units + u).deinitialize(count: 1)
        unsafe own.pointee.compile.spans.give(base, module.resumeCount)
        unsafe own.pointee.compile.record.unpublished += 1
        unsafe vm.count(.nativeJitUnitsUnpublished)
    }
}

/// Publish request `rq`'s method into group `group` of unit `u`, made at
/// run time, by the core's steps (`publishNext`'s, for a group the request
/// did not name): inside a participation the slot read again, the method
/// checked, the hash compared again, the unit registered before its first
/// line store, the line stored with two releasing stores, the bound list.
func publishCompiled(_ vm: VMPointer, _ b: UnsafeMutablePointer<NativeBinding>, _ ps: UnsafeMutablePointer<NativePublisher>,
                     _ rq: NativeRequest, unit u: Int, group: UInt, registered: inout Bool, inlineSites: Int = 0) -> NativePublishOutcome {
    let sw = unsafe vm.pointee.config.testSwitches
    let pw = unsafe ps.pointee.worker.unsafelyUnwrapped
    let own = unsafe ps.own
    let t = unsafe enterTimed(vm, pw, own)
    func out(_ o: NativePublishOutcome) -> NativePublishOutcome {
        unsafe leaveTimed(vm, pw, own, since: t)
        return o
    }
    let running = unsafe othersInsideCount(vm) > 1
    // A unit made at run time can retire while its batch is still being
    // published: a stop unbound the groups published so far (a death, a
    // forward) and its count fell to 0. A later group of the batch then
    // goes to a later unit: the request back in the queue (found by the
    // random programs that replace methods under `stopEveryPoll`; the
    // model's unit holds one group and cannot show it). The broken variant
    // `jitPublishIntoRetired` publishes into the retired unit.
    let intoRetired = unsafe vm.pointee.config.nativeCompileSwitches.jitPublishIntoRetired
    let unitState = unsafe b.pointee.lives[u].state.load(ordering: .acquiring)
    if registered && !intoRetired && unitState != NativeUnitState.registered {
        var back = rq
        back.deps = []
        unsafe b.pointee.requestLock.lock()
        unsafe b.pointee.queue.pointee.items.append(back)
        unsafe b.pointee.requestLock.unlock()
        unsafe vm.count(.nativeRequestsDeferred)
        return out(.dropped)
    }
    let m = unsafe requestMethod(b, rq)
    if m == 0 {
        unsafe releaseRequestSlot(b, rq.slot)
        unsafe vm.count(.nativeRequestsDead)
        return out(.dropped)
    }
    if unsafe !requestNamesAMethod(vm.pointee.om, m) {
        unsafe nativeVerifierFailed(vm, b, "the publisher's request names entry \(m), which holds no method (a freed entry read)")
        unsafe releaseRequestSlot(b, rq.slot)
        unsafe vm.count(.nativeRequestsDropped)
        return out(.dropped)
    }
    if unsafe !sw.publishWithoutRecheck && nativeGroup(b.pointee.table, m) != nil {
        unsafe releaseRequestSlot(b, rq.slot)
        unsafe vm.count(.nativeRequestsAlreadyBound)
        return out(.dropped)
    }
    // Inlined sends, part 1b, step 0, item 1: not again before the code
    // epoch passed the stop that unbound it (before the dependencies' read,
    // which uses their declaration).
    if let e = unsafe nativeRebindWait(vm, b, m) {
        var back = rq
        back.deps = []
        unsafe nativeRebindDefer(vm, ps, back, e)
        return out(.dropped)
    }
    let g = unsafe UnsafeRawPointer(bitPattern: group).unsafelyUnwrapped
    if !sw.publishWithoutRecheck {
        unsafe vm.count(.nativeHashCompared)
        let h = unsafe nativeMethodHash(vm.pointee.om, Oop(raw: m))
        let want = unsafe (g.load(fromByteOffset: GroupOffset.h0, as: UInt64.self), g.load(fromByteOffset: GroupOffset.h1, as: UInt64.self))
        if h == nil || h! != want {
            unsafe releaseRequestSlot(b, rq.slot)
            unsafe vm.count(.nativeRequestsDropped)
            return out(.dropped)
        }
    }
    // Inlined sends, part 1a: the dependencies' slots read again (part 1b:
    // the callees compiled in, from the request; else the seam's).
    let deps = unsafe publicationDeps(vm, b, m, compiled: rq.deps)
    if case .stale = deps {
        unsafe releaseRequestSlot(b, rq.slot)
        unsafe vm.count(.nativeDepPublishDropped)
        return out(.dropped)
    }
    // The unit's entries into its span and its registration, before the
    // first line that names one of its groups (the broken order
    // `publishLineBeforeUnit`: after the line and the participation).
    func register() {
        unsafe writeUnitEntries(b.pointee.units + u, b.pointee.resume)
        unsafe b.pointee.lives[u].state.store(NativeUnitState.registered, ordering: .releasing)
        unsafe b.pointee.made.pointee.store(u + 1, ordering: .releasing)
        unsafe vm.count(.nativeUnitsRegistered)
        registered = true
    }
    if !registered && !sw.publishLineBeforeUnit { register() }
    let line = unsafe b.pointee.table + Int(truncatingIfNeeded: m)
    unsafe atomicWord(line + 8).pointee.store(UInt64(group), ordering: .releasing)
    unsafe atomicWord(line).pointee.store(g.load(fromByteOffset: GroupOffset.activate, as: UInt64.self), ordering: .releasing)
    unsafe b.pointee.lives[u].groups.wrappingAdd(1, ordering: .relaxed)
    unsafe b.pointee.bound.pointee.append(NativeBound(oop: m, group: group, handle: -1, verified: false))
    unsafe recordNativeDeps(vm, b, m, deps)
    if inlineSites > 0 { unsafe b.pointee.bound.pointee.inlineSites[m] = inlineSites }
    unsafe nativeVerifyEvent(b)
    // Part 3a: workers flush their lookup caches at their next budget check
    // (a method in a cache from before is not entered at a send).
    unsafe b.pointee.shared.pointee.published.wrappingAdd(1, ordering: .relaxed)
    if unsafe own.pointee.compile.record.firstPublishedNs == 0 { unsafe own.pointee.compile.record.firstPublishedNs = nanoseconds() }
    unsafe releaseRequestSlot(b, rq.slot)
    unsafe vm.count(.nativeGroupsPublished)
    if running { unsafe vm.count(.nativePublishedWhileRunning) }
    if !registered && sw.publishLineBeforeUnit {
        unsafe leaveTimed(vm, pw, own, since: t)
        let hook = unsafe ps.pointee.hook
        if let f = unsafe hook.at { unsafe f(hook.context, NativePublishPoint.lined.rawValue, m) }
        unsafe enterVM(vm, pw)
        register()
        unsafe leaveVM(vm, pw)
        return .published
    }
    return out(.published)
}

/// The participants inside the VM now (the publisher among them when it is).
func othersInsideCount(_ vm: VMPointer) -> Int {
    unsafe vm.pointee.safepointLock.lock()
    let n = unsafe vm.pointee.safepoint.pointee.active
    unsafe vm.pointee.safepointLock.unlock()
    return n
}

/// The run line's fields of the compile thread (`jit=` and the rest): its
/// record as handed over last, whole after the thread ended; while it lives,
/// from a host stop (the workers' counters beside it are plain words).
func nativeJitReport(_ vm: VMPointer) -> [(String, String)] {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher, let jit = unsafe b.pointee.jit else { return [] }
    let c = unsafe compileRecord(vm, ps)
    func ms(_ ns: UInt64) -> String { String(Double(Int((Double(ns) / 1e5).rounded())) / 10) }
    let toLast = c.lastPublishedNs > c.startNs ? c.lastPublishedNs &- c.startNs : 0
    let hot = unsafe nativeHotReport(vm, jit, c)
    return [("jit", jit.mode), ("jitBatch", "\(jit.batch)"), ("jitBatches", "\(c.batches)"), ("jitMethodsRead", "\(c.methodsRead)"),
            ("jitLowered", "\(c.lowered)"), ("jitDeclined", "\(c.declined)"), ("jitFailed", "\(c.failed)"),
            ("jitUnreadable", "\(c.unreadable)"), ("jitBatchesFailed", "\(c.batchesFailed)"),
            ("jitUnitsUnpublished", "\(c.unpublished)"), ("jitSpans", "\(c.spansGiven)"), ("jitSpansGivenBack", "\(c.spansGivenBack)"),
            ("jitSpanHigh", "\(c.spanHigh)"), ("jitCodeBytes", "\(c.codeBytes)"), ("jitDataBytes", "\(c.dataBytes)"),
            ("jitRegionBytes", "\(c.regionBytes)"), ("jitRegionCodeHigh", "\(c.regionCodeHigh)"),
            ("jitRegionDataHigh", "\(c.regionDataHigh)"), ("jitCpuMs", ms(c.cpuNs)), ("jitFactsMs", ms(c.factsNs)),
            ("jitLowerMs", ms(c.lowerNs)), ("jitInsideMs", ms(c.insideNs)), ("jitInsideMaxMs", ms(c.insideMaxNs)),
            ("jitToLastPublishedMs", ms(toLast)), ("jitStopped", c.stopped == nil ? "-" : c.stoppedCause),
            ("jitRaises", "\(unsafe vm.pointee.counters[Counter.nativeJitRaises.rawValue].load(ordering: .relaxed))")]
            + hot
}

/// Why compiling stopped, for the host's line; nil while it compiled.
func nativeJitStoppedLine(_ vm: VMPointer) -> String? {
    guard let b = unsafe vm.pointee.native, let ps = unsafe b.pointee.publisher else { return nil }
    return unsafe compileRecord(vm, ps).stopped
}

extension VM {
    /// Part 2c: the compile thread's run-line fields (`nativeJitReport`).
    var nativeJitFields: [(String, String)] {
        var f = unsafe nativeJitReport(state)
        guard !f.isEmpty else { return f }
        // The stops the compile thread was the last parker of, and their
        // times to a safepoint (the brief's QoS question).
        let n = unsafe state.pointee.workerCount
        let all = stops
        let mine = all.filter { $0.slowest == n + 2 }.map(\.timeToSafepointNs).sorted()
        let every = all.map(\.timeToSafepointNs).sorted()
        func ms(_ ns: UInt64) -> String { String(Double(Int((Double(ns) / 1e3).rounded())) / 1000) }
        f += [("jitLastParkerStops", "\(mine.count)"),
              ("jitLastParkerTtspP50Ms", mine.isEmpty ? "-" : ms(mine[mine.count / 2])),
              ("jitLastParkerTtspMaxMs", mine.last.map(ms) ?? "-"),
              ("jitStopsSeen", "\(every.count)"), ("jitStopsTtspP50Ms", every.isEmpty ? "-" : ms(every[every.count / 2])),
              ("jitStopsTtspMaxMs", every.last.map(ms) ?? "-")]
        return f
    }
    /// Part 2c: why compiling stopped (a full or refused region, no span,
    /// no slot), nil while it compiled.
    package var nativeJitStopped: String? { unsafe nativeJitStoppedLine(state) }
    /// Part 2c, tests only: one step of the compile thread on this thread
    /// (no compile thread runs: `nativePublisherThread` off). Never from a
    /// worker, never inside the VM.
    func compileNativeNext() -> Bool { unsafe compileStep(state) }
    /// Part 2c: the requests' slots in use (requests not yet ended), read
    /// under `requestLock`: 0 once the compile thread has taken every one.
    var nativeRequestSlotsLive: Int {
        guard let b = unsafe state.pointee.native else { return 0 }
        unsafe b.pointee.requestLock.lock()
        defer { unsafe b.pointee.requestLock.unlock() }
        return unsafe b.pointee.queue.pointee.list.live
    }
    /// Part 2c: the compile thread's numbers for the tests, as handed over.
    var nativeJitRecord: NativeCompileRecord? {
        guard let b = unsafe state.pointee.native, let ps = unsafe b.pointee.publisher, unsafe b.pointee.jit != nil else { return nil }
        return unsafe compileRecord(state, ps)
    }
}
