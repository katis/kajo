import Synchronization

/// Why a Process left a worker (the worker's `leave`).
enum LeaveReason: UInt8, Sendable {
    case none
    /// Its budget or slice ran out: at the back of its ready queue.
    case preempted
    /// It yielded, waits on a Semaphore, hopped to main or detached: queued
    /// or waiting, its registers saved.
    case suspended
    /// It terminated itself, or a terminate request was honoured.
    case terminated
}

/// One OS thread that runs Smalltalk (or the shell's main thread in a turn,
/// or the host on the host worker). One 128-byte aligned allocation padded
/// to whole 128-byte lines; `interp` is at offset 0, so the interpreter's
/// state pointer is the worker pointer (`workerOf`). Only its own thread
/// writes it, and only while it is inside the VM; a stopper reads the
/// registers of parked workers.
@unsafe struct Worker {
    var interp: InterpreterState
    let index: Int
    let isMain: Bool
    /// nil for module 2's standalone interpreter.
    let vm: UnsafeMutablePointer<VMState>?
    /// A few nil words the registers point at once the Process is gone.
    let dummy: UnsafeMutablePointer<UInt64>
    /// The Process it runs, `.none` between Processes.
    var current = Oop.none
    /// Its record index, -1 between Processes.
    var record = -1
    var leave = LeaveReason.none
    /// Mach ticks: the running Process is preempted at the first budget
    /// check at or after it.
    var deadline: UInt64 = .max
    var pollEvery: Int
    var minPriority = 0
    /// No poll of the current slice has run yet: `preemptEveryPoll` lets
    /// the first one pass, or a Process resumed at a send would be
    /// preempted at that send again and never progress.
    var freshSlice = false
    /// Module 9b: the interrupt the dequeue took from the Process's record
    /// (`InterruptKind`), run when the slice resumes it.
    var interrupt = 0
    /// Wait time, kept apart from work time (AGENTS.md): parked in someone
    /// else's stop, stopping the world itself, entering and leaving.
    var parkNs: UInt64 = 0
    var stopNs: UInt64 = 0
    var enterWaitNs: UInt64 = 0
    var leaveWaitNs: UInt64 = 0
    /// Module 4: time spent in scavenges' parallel phases while parked.
    var collectorNs: UInt64 = 0
    /// The stop epoch whose pause this worker's lookup cache has seen.
    var seenEpoch: UInt64 = 0
    /// Module 6: this worker's post-store checks and hazard slots.
    var relocation = RelocationMutatorCounters()
    /// Module 6: the relocator (the marker worker) is between its CAS and
    /// its switch or revert; a park there would deadlock (checked builds
    /// trap, every build counts it).
    var inRelocation = false
    /// The one object this worker's slow allocation keeps (`keeping:`),
    /// which only a local of the VM names, or 0. Set and cleared by
    /// `allocateYoungSlow`, `allocateOld` and `collectOwnNursery`; read
    /// by every stop (`gatherRoots`) and by this worker's round
    /// acknowledgements (`scanOwnStack`); rewritten by a forwarding stop
    /// (Workers/KeptWord.swift).
    var kept: UInt64 = 0
    /// Perturbation generator state (xorshift).
    var rng: UInt64
    var thread: PlatformThread? = nil
    /// AOT 1: the native engine's state (Native/NativeState.swift), last so
    /// no offset the interpreter reads moves.
    var native = unsafe NativeWorkerState()
    /// The third review's small fixes, part 2, item 2: special sends and
    /// float primitives answered by the SmallFloat path with no save
    /// (`smallFloatArith`), and entries of the LargeInteger tier
    /// (`largeArith`, which builds `BigInt`s: Swift arrays). After
    /// `native`, so no offset the interpreter or a native module reads
    /// moves.
    var floatPath = FloatPathCounters()
    /// The native tier's core, part 2: the trampoline and the count of
    /// returns that crossed units (Native/NativeState.swift). Last, so no
    /// offset the interpreter or a native module reads moves.
    var nativeTier = unsafe NativeTierWorker()
    /// What a stop inside a primitive does not see (docs/modules/
    /// primitive-stops.md, item 2): the method whose primitive this worker
    /// runs in `primitiveSend` (the interpreter's send and VT_INVOKE), 0
    /// otherwise. No frame of it exists meanwhile, so it is a root of every
    /// stop (`gatherRoots`) and a forwarding stop rewrites it
    /// (`forwardPendingRoots`). Last, so no offset the interpreter or a
    /// native module reads moves.
    var primitiveMethod: UInt64 = 0
    /// The iPhone's speed on `walk`, part 2 (docs/modules/iphone-walk.md):
    /// what tells a native wrapper that nothing has stepped, forwarded,
    /// unbound or retired the frame native code runs since that frame was
    /// last checked, and the primitive helper's counters (`NativeGoOn`).
    /// Last, so no offset the interpreter or a native module reads moves.
    var goOn = NativeGoOn()
    /// The native tier, compiling in the process, part 3a (Native/
    /// NativeHot.swift): native code's lookup cache (the interpreter's own,
    /// `interp.cache`, until the entry at a send gives it one of its own);
    /// and the worker's table of hot methods and its counters (nil without
    /// `--jit`). Last, so no offset the interpreter reads moves.
    var nativeCache: UnsafeMutablePointer<CacheEntry>? = nil
    var jit: UnsafeMutablePointer<NativeJitWorker>? = nil
    /// Inlined sends, part 1a (docs/modules/inlined-sends.md): the native
    /// polls' and the store halves' ways out of a group a stop unbound.
    /// Last, so no offset the interpreter or a native module reads moves.
    var nativePoll = NativePollWord()
    /// Inlined sends, part 1b: the words inlined code bumps (`W_NINLINE`,
    /// `W_NINLINE_PLAIN`). Last, so no offset the interpreter or a native
    /// module reads moves.
    var inlined = NativeInlineWords()
    /// Inlined sends, part 2 (docs/modules/inlined-sends.md): the words the
    /// special sends' inline forms and the special sends native code makes
    /// bump (`W_NFORM_SIZE`, `W_NFORM_DIVMOD`, `W_NFORM_ATPUT`,
    /// `W_NSPECIAL_SENDS`). Last, so no offset the interpreter or a native
    /// module reads moves.
    var special = NativeSpecialWords()
    /// Inlined sends, part 3 (docs/modules/inlined-sends.md): the words the
    /// primitive methods' forms and the exec forms bump (`W_NPRIM_*`,
    /// `W_NEXEC_CLASSOF`). Last, so no offset the interpreter or a native
    /// module reads moves.
    var part3 = NativePart3Words()
    /// Inlined sends, part 4 (docs/modules/inlined-sends.md): the words the
    /// allocation forms bump (`W_NALLOC_*`). Last, so no offset the
    /// interpreter or a native module reads moves.
    var part4 = NativePart4Words()
    /// Calling C, part 2, part 7 (Foreign/ForeignCall.swift): the line of
    /// the last binding this worker called. Last, so no offset the
    /// interpreter or a native module reads moves.
    var foreignCache = ForeignCacheLine()
    /// Calling C, part 3, part 4 (`Workers/Spares.swift`): the VM's run
    /// slots and watcher, nil in a VM with no spare workers. Written once
    /// before any worker runs. Last, so no offset the interpreter or a
    /// native module reads moves.
    var runs: UnsafePointer<RunSlots>? = nil
    /// Calling C, part 4b (docs/modules/ffi-parallel-calls.md): the VM's
    /// calling-C state (`VMLife.foreign`, a `ForeignState`), unretained, so
    /// that a call reaches it with no reference count on an object every
    /// worker shares. Written once, before any worker runs (`VM.init`),
    /// nil in a worker with no VM. Its lifetime: the state is a `let` of
    /// the VM's `VMLife`, which the VM holds until `destroy` and which
    /// outlives it in any `VMRef`; every worker's thread is joined (or, a
    /// call left in C, its worker kept) before `destroy` frees anything,
    /// and nothing reads this pointer outside a worker's turn, so no
    /// reader holds it past the state's end. Last, so no offset the
    /// interpreter or a native module reads moves.
    var foreign: UnsafeMutableRawPointer? = nil
    /// Calling C, part 4c's follow-up (docs/modules/ffi-views-errno.md):
    /// the first of this worker's own pending-root slots
    /// (`foreignSpanSlots` of them), where a call holds the objects its
    /// spans name with no lock; -1 when the VM reserved none (no calling-C
    /// state, or no room in the table). Written once in `VM.init`, before
    /// any worker runs; the slots are never on the free list and never in
    /// the pending count. Last, so no offset the interpreter or a native
    /// module reads moves.
    var foreignSpanBase = -1
    /// What a worker keeps across a stop (Workers/KeptWord.swift): the
    /// object `doesNotUnderstand` (the selector) or `createProcess` (the
    /// method) holds across the allocations it makes, or 0; a root and
    /// rewritten as `kept` is. Last, so no offset the interpreter or a native
    /// module reads moves.
    var held: UInt64 = 0
    /// A primitive whose allocation parked starts over (Workers/
    /// StartOver.swift): read and written by this worker's thread alone.
    /// Last, so no offset the interpreter or a native module reads moves.
    var startOver = StartOverWords()

    static let bytes = unsafe (MemoryLayout<Worker>.size + 127) & ~127
}

typealias WorkerPointer = UnsafeMutablePointer<Worker>

/// The iPhone's speed on `walk`, part 2 (docs/modules/iphone-walk.md): the
/// early answer's token and the primitive helper's counters, on the worker
/// and written by its own thread only.
///
/// `stops` is bumped whenever this worker lives through a stop (`noteEpoch`:
/// it parked in one, ran one, or entered the VM after one) and whenever a
/// step mode is set for its Process (primitive 158). Unbinding (a forward,
/// a death) and retirement happen only in stops, and a step begins only
/// through primitive 158, so while `stops` equals `checked` nothing has
/// changed what native code may continue since `checked` was taken at the
/// driver's native entry, which checked the frame (`nativeResume`, the
/// stepping check). Within one native entry native code reaches a frame
/// only by a native activation (the callee's line read then), a native
/// return (the caller's line read then) or a function `nativeContinue`
/// answered after its full check, so with no stop since the entry the frame
/// it runs is bound with the code that runs it. After a stop the helper
/// leaves every answer to `nativeContinue` until the next entry: a refresh
/// in `nativeContinue` itself (a load and a compare of these words) cost
/// `st-closures` a quarter of its cycles at equal instructions in part 2's
/// real-build run, so there is none.
struct NativeGoOn: Sendable, Equatable {
    var stops: UInt64 = 0
    var checked: UInt64 = UInt64.max
    /// VT_PRIM's calls (a primitive method's activation, `k_prim`) and the
    /// times it answered "go on" with no `nativeContinue`; the same for a
    /// primitive method with no native code found by VT_SEND_SLOW.
    var primCalls: UInt64 = 0
    var primGoOn: UInt64 = 0
    var sendSlowPrims: UInt64 = 0
    var sendSlowGoOn: UInt64 = 0
    /// The ways the helper went to `nativeContinue` instead: a stop or a
    /// step since the last check (`stops` moved), or any outcome but a
    /// plain success in the same frame (a failure, a suspension, an error).
    var primAfterStop: UInt64 = 0
    var primOther: UInt64 = 0
}

/// Inlined sends, part 1a (`VM.nativePollCounters`): `coldNoGroup`, a
/// store's slow half that found no group for the frame's method and left
/// for the driver (step 0); the polls' ways out after a stop.
struct NativePollCounters: Sendable, Equatable {
    var coldNoGroup: UInt64 = 0
    /// Native polls after a stop that left for the driver
    /// (`nativePollMustLeave`), and those the broken variant
    /// `pollIgnoresUnbinding` let go on. The three are VM counters
    /// (`Counter`), atomic, so a test reads them while workers run; the
    /// sanitizer reported this struct's fields read so.
    var leftAfterStop: UInt64 = 0
    var ignored: UInt64 = 0
}

/// Inlined sends, part 1a (`Worker.nativePoll`): what only the worker's own
/// thread reads and writes.
struct NativePollWord: Sendable, Equatable {
    /// `NativeUnitsShared.unbinds` as this worker's polls last read it.
    var unbindsSeen: UInt64 = 0
}

/// Inlined sends, part 1b (`Worker.inlined`, the worker's last field): the
/// words inlined code bumps (the facts' `W_NINLINE` and `W_NINLINE_PLAIN`):
/// inlined sends run, and sends at an inlined site that took the plain way
/// (a miss, another method, no room). Read after the worker ended.
struct NativeInlineWords: Sendable, Equatable {
    var ran: UInt64 = 0
    var plain: UInt64 = 0
}

/// Inlined sends, part 3 (`Worker.part3`): each primitive form's answers
/// (step 2) and the `class_of` form's (step 3), bumped by compiled code.
struct NativePart3Words: Sendable, Equatable {
    var byteAt: UInt64 = 0
    var slotAt: UInt64 = 0
    var byteSize: UInt64 = 0
    var bitAnd: UInt64 = 0
    var identityHash: UInt64 = 0
    var scalarAt: UInt64 = 0
    var scalarSize: UInt64 = 0
    var classOf: UInt64 = 0
    var prims: UInt64 { byteAt &+ slotAt &+ byteSize &+ bitAnd &+ identityHash &+ scalarAt &+ scalarSize }
}

/// Inlined sends, part 4 (`Worker.part4`): the closures compiled code made
/// (step 3), and the objects primitives 4 and 3 made in their activations
/// (step 4), bumped by compiled code.
struct NativePart4Words: Sendable, Equatable {
    var closures: UInt64 = 0
    var basicNew: UInt64 = 0
    var basicNewSize: UInt64 = 0
}

/// Inlined sends, part 2 (`Worker.special`, the worker's last field): the
/// answers each special send's inline form gave (`size`, `//` and `\\`,
/// `at:put:`) and the special sends native code made itself (step 2).
/// Read after the worker ended.
struct NativeSpecialWords: Sendable, Equatable {
    var size: UInt64 = 0
    var divMod: UInt64 = 0
    var atPut: UInt64 = 0
    var sends: UInt64 = 0
}

/// The third review's small fixes, part 2, item 2 (`Worker.floatPath`).
struct FloatPathCounters: Sendable, Equatable {
    var smallFloatAnswers: UInt64 = 0
    var largeArithCalls: UInt64 = 0
    /// The size part, step 0 (docs/modules/cranelift-release-size.md): the
    /// answers the lowering's inline SmallFloat path gave, bumped by native
    /// code at `NativeLayout.floatAnswersOffset` (the facts' `W_NFLOATS`).
    /// Last, so that no offset the interpreter or a C module reads moves.
    var nativeFloatAnswers: UInt64 = 0
}

/// The worker an interpreter state belongs to: the same address.
@_transparent
func workerOf(_ s: StatePointer) -> WorkerPointer {
    unsafe UnsafeMutableRawPointer(s).assumingMemoryBound(to: Worker.self)
}

extension Worker {
    /// Allocate a worker over `image` with its own lookup cache and
    /// allocation context. `flag` is the safepoint flag its polls read.
    static func make(image: Image, vm: UnsafeMutablePointer<VMState>?, index: Int, isMain: Bool,
                     flag: UnsafeMutablePointer<VMWord<UInt32>>, pollEvery: Int, seed: UInt64) -> WorkerPointer {
        unsafe precondition(MemoryLayout<Worker>.offset(of: \Worker.interp) == 0, "the interpreter state is the worker's first field")
        let raw = unsafe UnsafeMutableRawPointer.allocate(byteCount: Worker.bytes, alignment: 128)
        let special = UnsafeMutablePointer<UInt64>.allocate(capacity: image.specialSelectors.count)
        for (i, s) in image.specialSelectors.enumerated() { unsafe special[i] = s.raw }
        let cache = unsafe UnsafeMutablePointer<CacheEntry>.allocate(capacity: InterpreterState.cacheEntries)
        unsafe cache.initialize(repeating: CacheEntry(classIndex: 0, selector: 0, method: 0), count: InterpreterState.cacheEntries)
        let leave = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        unsafe leave.initialize(to: 0xFF)
        precondition(Opcode(rawValue: 0xFF) == nil, "the leave code must not be an opcode")
        let dummy = UnsafeMutablePointer<UInt64>.allocate(capacity: 16)
        unsafe dummy.initialize(repeating: image.nilObject.raw, count: 16)
        let om = image.om
        let w = unsafe raw.bindMemory(to: Worker.self, capacity: 1)
        var interp = unsafe InterpreterState(
            om: om, context: om.makeContext(), nilObject: image.nilObject, trueObject: image.trueObject,
            falseObject: image.falseObject, globals: image.globals, doesNotUnderstand: image.doesNotUnderstand,
            specialSelectors: special, cache: cache, safepointFlag: flag, leaveCode: leave,
            collectAtEveryAllocation: om.config.stress.contains(.collectAtEveryAllocation),
            stackBase: dummy, stackEnd: dummy + 16)
        unsafe interp.countdown = pollEvery
        unsafe interp.symbolTable = image.symbolTable
        unsafe w.initialize(to: Worker(interp: interp, index: index, isMain: isMain, vm: vm, dummy: dummy,
                                       pollEvery: pollEvery, rng: seed | 1))
        unsafe w.pointee.nativeCache = cache
        return unsafe w
    }

    /// Release a worker made by `make` (its thread, if any, has joined).
    static func destroy(_ w: WorkerPointer) {
        unsafe detachJit(w)
        let s = unsafe w.pointee.interp
        unsafe s.om.destroyContext(s.context)
        unsafe s.specialSelectors.deallocate()
        unsafe s.cache.deallocate()
        unsafe s.leaveCode.deallocate()
        unsafe w.pointee.dummy.deallocate()
        unsafe w.deinitialize(count: 1)
        unsafe UnsafeMutableRawPointer(w).deallocate()
    }
}
