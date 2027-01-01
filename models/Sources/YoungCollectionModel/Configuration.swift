// What the explorer runs: the objects, the workers' programs, the old-space
// collector's steps, and the protocol switches. docs/models/young-collection.md.

/// Where an instruction finds an object: a global root (an old object the
/// configuration marks as a root) or a register of the worker.
public enum Ref: Hashable, Sendable {
    case root(Int)
    case reg(Int)
}

/// One worker instruction. Each is a short sequence of model steps (see
/// `YoungCollection.swift`); a worker holds no body pointer between
/// instructions, as the interpreter holds none between bytecodes.
public enum Instruction: Hashable, Sendable {
    /// `push_ivar` into a register: `reg := from.slot`.
    case load(reg: Int, from: Ref, slot: Int)
    /// `store_ivar` (the interpreter's store): barrier word (relaxed); with a
    /// barrier on, the young deletion barrier and the snoop; the store
    /// (seq_cst) and the post-store check's reload (seq_cst); the insertion
    /// barrier (`remember`). `value` is a register, or nil for nil.
    case store(into: Ref, slot: Int, value: Int?)
    /// The same store from `primArrayCopy`: under a hazard slot, a relaxed
    /// store and no post-store check, then the same barriers.
    case copyStore(into: Ref, slot: Int, value: Int?)
    /// The register dies (a pop, a return).
    case drop(reg: Int)
    /// A safepoint: service every round owed, then advance the epoch word.
    case poll
    /// Allocate into entry `object` (if it is free) and put it in `reg`;
    /// slot 0 initialised from register `slotFrom` with a plain store and no
    /// barrier (amendment 13). In offload, the worker's new eden half.
    case alloc(reg: Int, object: Int, slotFrom: Int?)
    /// Offload: the owner's eden half is full: open its collection, flip to
    /// the other half and queue the collection for the collector thread.
    case flip
    /// Local: the owner's eden is full: collect its own nursery.
    case collect
    /// Offload: the owner waits until its nursery's collection is done (the
    /// wait at the start of its next flip).
    case waitDone
    /// A primitive that takes a raw body pointer, enters a blocking region,
    /// and reads through the pointer at the end (`slowPeek:`).
    case blockingLoad(reg: Int, from: Ref, slot: Int)
    /// A blocking region of a host call (docs/modules/blocking-epoch.md;
    /// `blockingBegin`, the call, `blockingEnd`): owed rounds first, then in
    /// one mutex step blocking (acknowledged by proxy, its stack scanned)
    /// and its epoch word quiescent; the call, which returns as
    /// `returnsAfter` says; then one mutex step, and the word as `enterVM`
    /// stores it: 0 (seq_cst), E (seq_cst), the word (release). Unlike a
    /// worker away in C it is still counted by a stop. `through`: the region
    /// takes a pointer into the object's body once it has begun and reads
    /// slot 0 through it when the call has returned, as `slowPeek:` does;
    /// such a region keeps its word.
    case region(returnsAfter: CallReturn, through: Ref?)
    /// `leaveVM` and `enterVM`.
    case leave, enter
    /// Calling C, part 3 (docs/modules/ffi-leave-vm.md): a C call that goes
    /// away. Leaving (one mutex step): owed rounds first, then away (not
    /// counted by a stop, acknowledged by proxy with its stack scanned),
    /// epoch word quiescent; the registers (its Process's stack) stay. The
    /// call holds no body pointer. Coming back (the door, one mutex step):
    /// waits while a stop runs, then counted again, its lookup cache
    /// flushed if a stop ran meanwhile; then epoch 0 (seq_cst), E
    /// (seq_cst), epoch E (release). `returnsAfter` says when C returns.
    case call(returnsAfter: CallReturn)
    /// A lookup cache line filled from a slot: `cache := from.slot`. The
    /// cache is no root (the interpreter's lines are oops no stop scans).
    case cacheFill(from: Ref, slot: Int)
    /// A send that hits the cache line: uses the object the line names.
    case cacheUse
    /// What a worker keeps (docs/modules/kept-across-stops.md): an
    /// allocation that finds no room, given the object in register
    /// `keeping` to keep. The register is dropped at its start: only a local
    /// of the VM's own code names the object, and the worker's kept word is
    /// set to it. The worker waits while a stop is wanted or a collection is
    /// open (parking, servicing the rounds it owes), then goes on with the
    /// object in the register again and the word cleared.
    case slowAllocate(keeping: Int)
    /// What a worker offers (docs/modules/start-over-bound.md): a primitive
    /// whose allocation parked starts over, and the object made, in register
    /// `offering`, is offered to its next round. The register is dropped and
    /// no local names the object: the worker's offered word alone does. The
    /// worker may wait before the next round takes it (the polls in which 130
    /// and 131 check a long object), as `slowAllocate` waits; then the round
    /// takes it, into the register again, and the word is cleared.
    case offer(offering: Int)
    /// A slice ends and the worker takes the next Process at once: no slow
    /// poll and no wait between (docs/modules/epoch-progress.md; `runSlice`
    /// after `runSlice`). The slice's own polls see the attention word, so a
    /// round the worker owes is serviced first. Then on from instruction
    /// `then` while nursery `whileCollecting`'s collection is not done, and
    /// past this instruction once it is: a loop, the first of the model.
    case slice(then: Int, whileCollecting: Int)
}

/// When a C call returns (`Instruction.call`).
public enum CallReturn: Hashable, Sendable {
    /// At any time.
    case any
    /// Only once the old-space collector has stopped the world at least
    /// once: C waits for something another Process does after a stop (two
    /// Processes that meet in C).
    case stop
    /// Only once nursery `k`'s collection is done.
    case collectionDone(Int)
}

/// The abstract old-space collector's steps (claim 5).
public enum OldSpaceStep: Hashable, Sendable {
    /// The initial-mark pause: the snapshot (used entries not in a young log)
    /// and the marks (snapshot entries reachable at the pause).
    case snapshot
    /// The lazy sweep: every unmarked snapshot entry is freed, one per step.
    case sweep
    /// A full stop-the-world collection: every used, unreachable entry that
    /// is not young is freed.
    case fullCollection
    /// Calling C, part 3: a promote-all (every young entry becomes old) in
    /// a stop.
    case promoteAll
    /// What a worker keeps: a scavenge in a stop: every young entry that
    /// neither the stop's roots nor an old object leads to is freed.
    case scavenge
    /// Calling C, part 3: a one-way forward in a stop: every slot and every
    /// word the stop owns (the registers: a parked or away worker's stack
    /// and its held words, `primitiveMethod` among them) that names `from`
    /// names `to`; `from`'s entry is freed.
    case forward(from: Int, to: Int)
    /// What a worker offers: an instance walk in a stop (primitives 167 to
    /// 170) answers every old object there is but those being built.
    case walk
}

public enum Generation: Hashable, Sendable {
    case free, old
    case young(Int)
}

public struct ObjectSpec: Sendable {
    public var name: String
    public var generation: Generation
    /// Initial slot contents (object indices, nil for nil).
    public var slots: [Int?]
    /// A global root (only old objects; see "Choices").
    public var root: Bool
    /// Nurseries whose remembered set holds this object at the start (the
    /// membership bit set and the object on the nursery's carried list).
    public var rememberedFor: [Int]

    public init(_ name: String, _ generation: Generation, slots: [Int?] = [], root: Bool = false, rememberedFor: [Int] = []) {
        self.name = name
        self.generation = generation
        self.slots = slots
        self.root = root
        self.rememberedFor = rememberedFor
    }
}

public enum Mode: Sendable {
    /// Every worker collects its own nursery (SPEC Part 1); worker n owns
    /// nursery n. Since the main worker always offloads (docs/modules/
    /// main-offload.md) these are background workers: no worker is the main
    /// worker, and none may open a collection while a stop is wanted.
    case local
    /// Worker 0 is the main worker: it flips and a collector thread C
    /// collects its nursery 0 (SPEC Part 2); any other worker collects its
    /// own nursery, as a background worker does.
    case offload
}

/// When marking stops (claim 3).
public enum Termination: Sendable {
    /// SPEC step 4: drain rounds until one copies nothing.
    case afterARoundThatCopiesNothing
    /// Negative: no drain round; stop after T1.
    case afterT1
    /// Probe: exactly one drain round, whatever it copied.
    case afterOneDrainRound
}

public struct Configuration: Sendable {
    public var name: String
    public var mode: Mode
    public var nurseries: Int
    public var objects: [ObjectSpec]
    public var workerNames: [String]
    /// Initial registers per worker (object indices or nil).
    public var registers: [[Int?]]
    /// One program per worker. A worker still in the VM at its end leaves.
    public var programs: [[Instruction]]
    public var oldSpace: [OldSpaceStep] = []
    /// Model raw body pointers and eden reuse (claim 4): loads take a body
    /// pointer from the offset word and read through it in a later step.
    public var bodyPointers = false
    /// Memory-model switch: no store buffers.
    public var sequentiallyConsistent = false
    /// Check claim 3 when marking stops. A violation ends its path, so a
    /// negative test that wants to reach the free itself (claim 1) turns
    /// this off; the claim-3 check finds the same object earlier.
    public var terminationCheck = true

    // The protocol's rules, each on by default and turned off by one test.
    /// H0, a round that only turns the barrier on, completes before H1 scans
    /// any stack (SPEC "Ordering and soundness" 4). Claim 2.
    public var barrierOnRound = true
    /// Claim 3.
    public var termination = Termination.afterARoundThatCopiesNothing
    /// The order of `remember`'s load of the remembered word (seq_cst in the
    /// code). Claim 6.
    public var rememberLoadOrder = Order.seqCst
    /// The interpreter store's post-store check reloads the offset word with
    /// seq_cst between the store and the barrier (ADR 0007). Claim 6: with
    /// it, the model orders the store before the remembered-word load
    /// whatever that load's order; see the doc.
    public var postStoreReload = true
    /// Offload: at T1 scan the owner's new-half objects allocated before its
    /// H1 acknowledgement (amendment 7a). Claim 7.
    public var newHalfScan = true
    /// Offload: a store of a Y value into a new-half holder of the same
    /// nursery remembers the holder (amendment 7b). Claim 7.
    public var snoop = true
    /// The old eden (and survivor-from) is reused only after every epoch
    /// word passed the collection's epoch. Claim 4.
    public var epochRule = true
    /// A worker in a blocking region keeps its epoch word (else it publishes
    /// quiescent, as outside the VM). Claim 4.
    public var blockingRegionsKeepEpoch = true
    /// A host call's region (`Instruction.region`) that holds no body
    /// pointer is quiescent for the epoch. Off: it keeps its word, the code
    /// at 58b7f830. Deadlock with a call that waits for the collection.
    public var regionsLetTheEpochPass = true
    /// A round acknowledges a worker in such a region by proxy with its
    /// stack scanned. Off: with no scan. Claim 3 at the decision to stop
    /// marking, and claim 1 at the sweep where `terminationCheck` is off.
    public var regionScannedByProxy = true
    /// Such a region's end stores 0 (seq_cst) before it loads E.
    public var regionZeroBeforeE = true
    /// A control for claim 4, never a rule: a region that holds a body
    /// pointer is quiescent too.
    public var regionsPassUnderAPointer = false
    /// A worker waiting inside the VM is quiescent for the epoch
    /// (amendment 14). Claim 4.
    public var waitersAreQuiescent = true
    /// Deferred entry frees belong to their nursery: the snapshot excludes
    /// them and a full collection leaves them used (amendment 17). Claim 5.
    public var deferredEntriesBelongToTheirNursery = true
    /// The final mark on the devices (docs/modules/final-mark.md): worker 0
    /// is the main worker, whose flip or collect waits for a stop only once
    /// it is requested; while O merely wants one (`stwWanted`) it may open
    /// one collection, and O then waits for that one too. Off: module 7's
    /// rule, every opener waits while a stop is wanted. Liveness only: O
    /// still stops only once no collection is open.
    public var mainOpensWhileWanted = true

    // Calling C, part 3 (docs/modules/ffi-leave-vm.md): a call that goes
    // away. The stop is a request, a stop, its work and its release, each a
    // step, so that a worker can come back while it runs (`stepped`; the
    // configurations before this part keep the one-step stop).
    public var steppedStops = false
    /// A worker away in C is not counted by a stop. Off: a stop waits for
    /// it, as before this part. No deadlock or claim 9.
    public var awayNotCounted = true
    /// A round acknowledges an away worker by proxy with its stack scanned
    /// (the blocking mark). Off: by proxy as if it were outside, no scan.
    /// Claim 1.
    public var awayScannedByProxy = true
    /// An away worker's epoch word is quiescent. Off: it keeps the word it
    /// had (as a region that holds a body pointer does). Deadlock with a collection C waits
    /// for.
    public var awayIsQuiescent = true
    /// Coming back waits at the door while a stop runs. Claim 9.
    public var awayWaitsAtDoor = true
    /// Coming back stores 0 (seq_cst) before it loads E. Claim 4.
    public var awayZeroBeforeE = true
    /// Coming back flushes the lookup cache when a stop ran meanwhile, as a
    /// park does (`noteEpoch`). Claim 1.
    public var awayFlushesCaches = true
    /// Leaving services the rounds the worker owes first (`youngAwayLocked`).
    /// Off: it goes away owing them (the follow-up's F7).
    public var awayServicesOwedRounds = true

    // Calling C, part 4a (docs/modules/ffi-call-price.md): the fast way.
    // Each worker has a word W (its call's number times 4, plus 0 inside, 1
    // away, 2 coming back) and the flag word (bit 0 a stop requested, bits
    // 1.. twice the rounds open) is in memory. Leaving: epoch quiescent
    // (release), W := away (seq_cst), the flag (seq_cst): 0, it is in C with
    // no mutex; else the slow way under the mutex (owed rounds serviced).
    // Coming back: W := back (seq_cst), the flag (seq_cst): 0, the cache
    // flushed if a stop ran, 0, E, E, W := inside; else the door under the
    // mutex (W := away while a stop is requested, then inside). A stopper
    // stores the flag's bit (seq_cst) and then reads W: away is not counted,
    // back is waited for. A round's opener stores the flag's count (seq_cst)
    // and then reads W: away is acknowledged by proxy with its stack
    // scanned, back is counted.
    public var fastAway = false
    /// The worker loads the flag after its store of "away" (off: it goes).
    public var fastLeaveLoadsFlag = true
    /// The worker loads the flag after its store of "back" (off: it goes).
    public var fastBackLoadsFlag = true
    /// The order of the worker's stores of W ("away" and "back").
    public var fastWorkerStoreOrder = Order.seqCst
    /// The stopper reads W after its store of the flag (off: before it).
    public var fastStopperLoadsAfterStore = true
    /// The order of the stopper's store of the flag's bit.
    public var fastStopperStoreOrder = Order.seqCst
    /// The opener reads W after its store of the flag (off: before it).
    public var fastOpenerLoadsAfterStore = true
    /// The order of the opener's store of the flag's count.
    public var fastOpenerStoreOrder = Order.seqCst
    /// "Back" is not read as "away" by a stopper or an opener (off: it is).
    public var fastBackIsNotAway = true
    /// A reader thread R (the old-space thread's slot) reads worker 0's call
    /// record: W, the record, W again (claim 10).
    public var recordReader = false
    /// The reader's second look at W (off: it takes the record as read).
    public var recordSecondLook = true
    /// The order of the record's store, before W := away.
    public var recordStoreOrder = Order.release

    // What a worker keeps while it waits (docs/modules/kept-across-stops.md).
    /// A stop's roots hold every worker's kept word. Claim 1.
    public var stopReadsKept = true
    /// A worker's H1 acknowledgement scans its kept word with its stack.
    /// Claim 1 (and 3).
    public var roundReadsKept = true
    /// A forwarding stop rewrites a kept word that names the forwarded
    /// object. Claim 1.
    public var forwardRewritesKept = true
    /// The worker goes on with what its kept word names, not with the local
    /// it had before the wait. Claim 1, when a stop forwarded the object.
    public var keptReadBack = true

    // What a worker offers (docs/modules/start-over-bound.md).
    /// A stop's roots hold every worker's offered word. Claim 1.
    public var stopReadsOffered = true
    /// A worker's H1 acknowledgement scans its offered word. Claim 1.
    public var roundReadsOffered = true
    /// A forwarding stop rewrites an offered word. Claim 1.
    public var forwardRewritesOffered = true
    /// A walk leaves out what an offered word names. Claim 11.
    public var walkSkipsOffered = true

    // A worker's word moves while it runs (docs/modules/epoch-progress.md).
    /// A slice's start moves the worker's epoch word, as a slow poll does.
    /// Off: a worker whose slices are short keeps the word it had. Livelock
    /// (`fairCycles`).
    public var sliceMovesEpoch = true
    /// A control for claim 4, never a rule: the word moves where a primitive
    /// has taken a body pointer in a blocking region and not yet read
    /// through it.
    public var epochMovesUnderAPointer = false

    public init(name: String, mode: Mode, nurseries: Int, objects: [ObjectSpec], workerNames: [String],
                registers: [[Int?]], programs: [[Instruction]], oldSpace: [OldSpaceStep] = []) {
        self.name = name
        self.mode = mode
        self.nurseries = nurseries
        self.objects = objects
        self.workerNames = workerNames
        self.registers = registers
        self.programs = programs.map { program in
            var inside = true
            for i in program {
                if i == .leave { inside = false }
                if i == .enter { inside = true }
            }
            return inside ? program + [.leave] : program
        }
        self.oldSpace = oldSpace
        // The main worker always offloads: only worker 0 flips, and only in
        // `offload`; there it never collects its own nursery.
        for (w, program) in programs.enumerated() {
            for i in program {
                precondition(i != .flip && i != .waitDone || (mode == .offload && w == 0), "\(name): worker \(w) flips in \(mode)")
                precondition(i != .collect || !(mode == .offload && w == 0), "\(name): the main worker collects its own nursery")
            }
        }
    }

    var workers: Int { programs.count }
    var maxSlots: Int { max(1, objects.map(\.slots.count).max() ?? 1) }
    var maxRegisters: Int { max(1, registers.map(\.count).max() ?? 1) }

    func objectIndex(_ name: String) -> Int {
        objects.firstIndex { $0.name == name }!
    }
}

// MARK: - the configurations

extension Configuration {
    /// Local collection by W of its nursery 0 while A and B run: SPEC
    /// "Ordering and soundness" point 4's interleaving (claim 2) and a
    /// deletion record that only a drain round publishes (claim 3).
    ///
    /// G is an old global whose slot holds X (young in nursery 0); G is in
    /// nursery 0's remembered set. A acknowledges, loads X from G, and holds
    /// it; B overwrites G's slot with nil between two polls.
    public static var local: Configuration {
        Configuration(
            name: "local", mode: .local, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true, rememberedFor: [0]),
                ObjectSpec("X", .young(0)),
            ],
            workerNames: ["W", "A", "B"],
            registers: [[], [nil], []],
            programs: [
                [.collect],
                [.poll, .load(reg: 0, from: .root(0), slot: 0), .poll, .drop(reg: 0)],
                [.poll, .poll, .store(into: .root(0), slot: 0, value: nil), .poll],
            ])
    }

    /// Local collection with a chain G -> X -> Z, where A takes X and then
    /// Z while B cuts both edges, the second after it acknowledged the first
    /// drain round: only a second drain round publishes that record. Claim 3
    /// with a termination rule that stops after one drain round.
    public static var chain: Configuration {
        Configuration(
            name: "chain", mode: .local, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true, rememberedFor: [0]),
                ObjectSpec("X", .young(0), slots: [2]),
                ObjectSpec("Z", .young(0)),
            ],
            workerNames: ["W", "A", "B"],
            registers: [[], [nil, nil], [nil]],
            programs: [
                [.collect],
                [.poll, .poll, .load(reg: 0, from: .root(0), slot: 0), .load(reg: 1, from: .reg(0), slot: 0),
                 .poll, .poll],
                [.poll, .poll, .load(reg: 0, from: .root(0), slot: 0), .store(into: .root(0), slot: 0, value: nil),
                 .poll, .store(into: .reg(0), slot: 0, value: nil), .poll],
            ])
    }

    /// Two local collections of nursery 0 while M stores X into the old
    /// remembered holder G (SPEC "Ordering and soundness" point 2): G must
    /// still be remembered at the second collection, which only it can
    /// keep X alive for. A reads G meanwhile. Claim 6. `copyStore` swaps
    /// M's store for the `primArrayCopy` store.
    public static func remembered(copyStore: Bool = false) -> Configuration {
        let store: Instruction = copyStore
            ? .copyStore(into: .root(0), slot: 0, value: 0)
            : .store(into: .root(0), slot: 0, value: 0)
        return Configuration(
            name: copyStore ? "remembered, arrayCopy store" : "remembered", mode: .local, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [nil], root: true, rememberedFor: [0]),
                ObjectSpec("X", .young(0)),
            ],
            workerNames: ["W", "M", "A"],
            registers: [[], [1], [nil]],
            programs: [
                [.collect, .collect],
                [.poll, .poll, store, .drop(reg: 0)],
                [.poll, .load(reg: 0, from: .root(0), slot: 0), .poll, .drop(reg: 0)],
            ])
    }

    /// Offload: W flips nursery 0 to the collector thread C, allocates N in
    /// its new eden half, stores X (young, in Y) into N, publishes N in the
    /// old global G and drops both. A loads N from G and X from N, then cuts
    /// N's slot. N is not in Y and not remembered by the cross-nursery
    /// barrier (same nursery): only the new-half scan, the snoop, or a
    /// deletion record keeps X. Claim 7. `initialising` puts X into N with
    /// the allocation's own (unbarriered) initialising store instead.
    public static func newHalf(initialising: Bool = false) -> Configuration {
        let fill: [Instruction] = initialising
            ? [.alloc(reg: 1, object: 2, slotFrom: 0)]
            : [.alloc(reg: 1, object: 2, slotFrom: nil), .store(into: .reg(1), slot: 0, value: 0)]
        return Configuration(
            name: initialising ? "new half, initialising store" : "new half", mode: .offload, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [nil], root: true),
                ObjectSpec("X", .young(0)),
                ObjectSpec("N", .free, slots: [nil]),
            ],
            workerNames: ["W", "A"],
            registers: [[1, nil], [nil, nil]],
            programs: [
                [.flip] + fill + [.store(into: .root(0), slot: 0, value: 1), .drop(reg: 0), .drop(reg: 1), .poll, .poll],
                [.poll, .load(reg: 0, from: .root(0), slot: 0), .load(reg: 1, from: .reg(0), slot: 0),
                 .store(into: .reg(0), slot: 0, value: nil), .poll, .poll],
            ])
    }

    /// Offload with body pointers: M reads Q (young, in Y, reachable from
    /// the old global G) through a raw body pointer, first in one
    /// instruction and then inside a blocking region, leaves and re-enters
    /// the VM and reads it again; W flips and waits for the collection
    /// (quiescent). The old eden is reused once the epoch rule allows it.
    /// Claim 4.
    public static var epochs: Configuration {
        var c = Configuration(
            name: "epochs", mode: .offload, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true, rememberedFor: [0]),
                ObjectSpec("Q", .young(0), slots: [nil]),
            ],
            workerNames: ["W", "M"],
            registers: [[], [nil, nil]],
            programs: [
                [.flip, .waitDone],
                [.load(reg: 0, from: .root(0), slot: 0), .load(reg: 1, from: .reg(0), slot: 0), .poll,
                 .blockingLoad(reg: 1, from: .reg(0), slot: 0), .leave, .enter,
                 .load(reg: 0, from: .root(0), slot: 0), .load(reg: 1, from: .reg(0), slot: 0)],
            ])
        c.bodyPointers = true
        return c
    }

    /// Each of `loopers` runs short slices until nursery 0's collection is
    /// done, and in each reads Q (young, in Y) through a body pointer, once
    /// in one instruction and once inside a blocking region (whose rounds
    /// are acknowledged by proxy, so that the epoch rule alone keeps the
    /// body): no slow poll but for a round, no wait. W collects nursery 0 itself
    /// (`local`), or flips and waits while C collects it (`offload`). Claim
    /// 4, and no livelock (docs/modules/epoch-progress.md).
    public static func shortSlices(_ mode: Mode, loopers: Int = 1) -> Configuration {
        var c = Configuration(
            name: "short slices, \(mode), \(loopers) looping", mode: mode, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true, rememberedFor: [0]),
                ObjectSpec("Q", .young(0), slots: [nil]),
            ],
            workerNames: ["W", "M", "N"].dropLast(2 - loopers),
            registers: [[]] + Array(repeating: [nil, nil], count: loopers),
            programs: [mode == .local ? [.collect] : [.flip, .waitDone]]
                + Array(repeating: [.load(reg: 0, from: .root(0), slot: 0), .load(reg: 1, from: .reg(0), slot: 0),
                                    .blockingLoad(reg: 1, from: .reg(0), slot: 0),
                                    .slice(then: 0, whileCollecting: 0)], count: loopers))
        c.bodyPointers = true
        return c
    }

    /// A host call's blocking region beside a collection
    /// (docs/modules/blocking-epoch.md). M takes Q (young in nursery 0, in
    /// Y) from the global G and cuts G's slot, so that only its own stack
    /// holds Q; it stands in the region, comes back and reads Q through a
    /// body pointer. W collects nursery 0 itself (`local`, a background
    /// worker's), or flips and waits while C collects it (`offload`).
    /// `peeks`: the region holds a pointer into Q's body across the call.
    public static func region(_ mode: Mode, returnsAfter: CallReturn = .any, peeks: Bool = false) -> Configuration {
        var c = Configuration(
            name: "region, \(mode)" + (peeks ? ", holding a pointer" : "") + returns(returnsAfter), mode: mode, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true, rememberedFor: [0]),
                ObjectSpec("Q", .young(0), slots: [nil]),
            ],
            workerNames: ["W", "M"],
            registers: [[], [nil, nil]],
            programs: [
                mode == .local ? [.collect] : [.flip, .waitDone],
                [.load(reg: 0, from: .root(0), slot: 0), .store(into: .root(0), slot: 0, value: nil),
                 .region(returnsAfter: returnsAfter, through: peeks ? .reg(0) : nil), .load(reg: 1, from: .reg(0), slot: 0)],
            ])
        c.bodyPointers = true
        return c
    }

    /// The main worker in a host call's region, as the shell's and the
    /// views' calls are: M, worker 0, flips its nursery with Q in it and
    /// stands in the region while C collects it; B, a background worker,
    /// collects its own nursery beside it, so two collections want M's word.
    public static func mainRegion(returnsAfter: CallReturn = .any) -> Configuration {
        var c = Configuration(
            name: "main region" + returns(returnsAfter), mode: .offload, nurseries: 2,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true, rememberedFor: [0]),
                ObjectSpec("Q", .young(0), slots: [nil]),
            ],
            workerNames: ["M", "B"],
            registers: [[nil, nil], []],
            programs: [
                [.load(reg: 0, from: .root(0), slot: 0), .store(into: .root(0), slot: 0, value: nil),
                 .flip, .region(returnsAfter: returnsAfter, through: nil), .load(reg: 1, from: .reg(0), slot: 0), .waitDone],
                [.collect],
            ])
        c.bodyPointers = true
        return c
    }

    /// A host call's region beside a stop: O takes its snapshot and sweeps
    /// while M may stand in the region and W collects nursery 0. A region is
    /// counted by a stop.
    public static func regionBesideAStop(returnsAfter: CallReturn = .any) -> Configuration {
        var c = region(.local, returnsAfter: returnsAfter)
        c.name = "region beside a stop" + returns(returnsAfter)
        c.oldSpace = [.snapshot, .sweep]
        c.steppedStops = true
        return c
    }

    private static func returns(_ r: CallReturn) -> String {
        switch r {
        case .any: ""
        case .stop: ", returns after a stop"
        case let .collectionDone(k): ", returns after nursery \(k)'s collection"
        }
    }

    /// Two nurseries collected locally and overlapping, and an old-space
    /// collector: SPEC amendment 17. H (young in nursery 0) holds Y (young in
    /// nursery 1) and is in nursery 1's remembered set; H is dead. Nursery
    /// 0's collection defers H's free; nursery 1's collection may re-arm H,
    /// so the free waits for nursery 0's second collection, after which W0
    /// allocates into H's entry. O takes a snapshot and sweeps (or runs a
    /// full collection) in between. Claim 5.
    public static func ownership(_ oldSpace: [OldSpaceStep]) -> Configuration {
        Configuration(
            name: oldSpace == [.fullCollection] ? "ownership, full collection" : "ownership, snapshot and sweep",
            mode: .local, nurseries: 2,
            objects: [
                ObjectSpec("H", .young(0), slots: [1], rememberedFor: [1]),
                ObjectSpec("Y", .young(1)),
            ],
            workerNames: ["W0", "W1"],
            registers: [[nil], [1]],
            programs: [
                [.collect, .collect, .alloc(reg: 0, object: 0, slotFrom: nil)],
                [.collect],
            ],
            oldSpace: oldSpace)
    }

    /// Calling C, part 3: M takes Q (young in nursery 0, in Y) from the
    /// global G, cuts G's slot so that only its own stack holds Q, goes to
    /// C, comes back and reads Q through a body pointer; W flips nursery 0
    /// (C collects it) and waits for it. While M is away its stack is
    /// scanned by proxy (claim 1); it comes back during the collection and
    /// its epoch word is quiescent across the call (claim 4).
    /// `returnsAfter: .collectionDone(0)`: C returns only once the
    /// collection is done (the call waits for something the collection
    /// lets happen).
    public static func away(returnsAfter: CallReturn = .any) -> Configuration {
        var c = Configuration(
            name: returnsAfter == .any ? "away" : "away, returns after the collection", mode: .offload, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true, rememberedFor: [0]),
                ObjectSpec("Q", .young(0), slots: [nil]),
            ],
            workerNames: ["W", "M"],
            registers: [[], [nil, nil]],
            programs: [
                [.flip, .waitDone],
                [.load(reg: 0, from: .root(0), slot: 0), .store(into: .root(0), slot: 0, value: nil),
                 .call(returnsAfter: returnsAfter), .load(reg: 1, from: .reg(0), slot: 0)],
            ])
        c.bodyPointers = true
        return c
    }

    /// Calling C, part 4d (docs/modules/ffi-main-thread.md): the main
    /// worker makes the call. M is worker 0, the one that flips (offload):
    /// it takes Q (young in its own nursery 0, in Y) from the global G, cuts
    /// G's slot so that only its own stack holds Q, and goes to C, after its
    /// flip (`flipFirst`: C collects M's nursery while M is away, and M
    /// waits for done after it came back) or before it (the flip and the
    /// wait after the call). B, a background worker, allocates into its own
    /// nursery meanwhile. `returnsAfter: .collectionDone(0)` needs the flip
    /// first: the call returns only once C collected M's nursery.
    public static func mainAway(flipFirst: Bool = true, returnsAfter: CallReturn = .any) -> Configuration {
        precondition(flipFirst || returnsAfter == .any)
        let take: [Instruction] = [.load(reg: 0, from: .root(0), slot: 0), .store(into: .root(0), slot: 0, value: nil)]
        let after: Instruction = .load(reg: 1, from: .reg(0), slot: 0)
        let m: [Instruction] = flipFirst
            ? take + [.flip, .call(returnsAfter: returnsAfter), after, .waitDone]
            : take + [.call(returnsAfter: returnsAfter), .flip, .waitDone, after]
        var c = Configuration(
            name: "main away" + (flipFirst ? ", after its flip" : ", before its flip")
                + (returnsAfter == .any ? "" : ", returns after the collection"),
            mode: .offload, nurseries: 2,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true, rememberedFor: [0]),
                ObjectSpec("Q", .young(0), slots: [nil]),
                ObjectSpec("N", .free, slots: [nil]),
            ],
            workerNames: ["M", "B"],
            registers: [[nil, nil], [nil]],
            programs: [m, [.alloc(reg: 0, object: 2, slotFrom: nil)]])
        c.bodyPointers = true
        return c
    }

    /// Calling C, part 3: M fills its lookup cache with K from the global
    /// G and cuts G's slot (K is then unreachable: a cache is no root),
    /// holds X in a register (its stack, or the word a primitive holds its
    /// method in), and goes to C, which returns only once O has stopped the
    /// world. O promotes all, forwards X to Y and runs a full collection,
    /// each in a stop of four steps. After it comes back M uses its cache
    /// line and reads through its register. Claims 1 and 9, and no
    /// deadlock.
    public static var awayAcrossStops: Configuration {
        var c = Configuration(
            name: "away across stops", mode: .local, nurseries: 1,
            objects: [
                ObjectSpec("G", .old, slots: [1], root: true),
                ObjectSpec("K", .old),
                ObjectSpec("X", .old, slots: [nil]),
                ObjectSpec("Y", .old, slots: [nil], root: true),
                ObjectSpec("Z", .young(0)),
            ],
            workerNames: ["M"],
            registers: [[2, 4]],
            programs: [
                [.cacheFill(from: .root(0), slot: 0), .store(into: .root(0), slot: 0, value: nil),
                 .call(returnsAfter: .stop), .cacheUse, .load(reg: 0, from: .reg(0), slot: 0)],
            ],
            oldSpace: [.promoteAll, .forward(from: 2, to: 3), .fullCollection])
        c.steppedStops = true
        return c
    }

    /// Calling C, part 4a: M makes two calls the fast way while R reads
    /// its call's record once, at any moment: a reading R takes is of one
    /// call, whole (claim 10).
    public static var awayRecord: Configuration {
        var c = Configuration(
            name: "away record", mode: .local, nurseries: 1,
            objects: [ObjectSpec("G", .old, root: true)],
            workerNames: ["M"],
            registers: [[]],
            programs: [[.call(returnsAfter: .any), .call(returnsAfter: .any)]])
        c.fastAway = true
        c.recordReader = true
        return c
    }

    /// Calling C, part 4a: a configuration of part 3 with the fast way.
    public func fast() -> Configuration {
        var c = self
        c.name = name + ", the fast way"
        c.fastAway = true
        return c
    }

    /// Calling C, part 4a: `awayAcrossStops` with a call that returns at
    /// any time, so that M can come back before, during and after each of
    /// O's three stops (the stopper's pair is reached only so).
    public static var awayBesideStops: Configuration {
        var c = awayAcrossStops
        c.name = "away beside stops"
        c.programs[0][2] = .call(returnsAfter: .any)
        return c
    }

    private static func stops(_ steps: [OldSpaceStep]) -> String {
        steps.map { ", \(String(describing: $0))" }.joined()
    }

    /// What a worker keeps: M's allocation keeps K, which only a local of
    /// the VM names, while O stops the world; then M reads K. K is young
    /// (the arguments' Array of a Message) or old (a large String).
    public static func keptAcrossStops(_ oldSpace: [OldSpaceStep], old: Bool = false) -> Configuration {
        var c = Configuration(
            name: "kept across stops, K \(old ? "old" : "young")" + stops(oldSpace), mode: .local, nurseries: 1,
            objects: [
                ObjectSpec("K", old ? .old : .young(0), slots: [nil]),
                ObjectSpec("Y", .old, slots: [nil], root: true),
            ],
            workerNames: ["M"],
            registers: [[0]],
            programs: [[.slowAllocate(keeping: 0), .load(reg: 0, from: .reg(0), slot: 0)]],
            oldSpace: oldSpace)
        c.steppedStops = true
        return c
    }

    /// What a worker keeps: M, the main worker, flips its eden with K in it
    /// and its allocation then waits for the collection of its own nursery
    /// before its own stop (`waitForCollectionsLocked`), servicing C's
    /// rounds: its H1 acknowledgement is what must name K. O's stops come
    /// before, during and after it.
    public static func keptAcrossRounds(_ oldSpace: [OldSpaceStep] = []) -> Configuration {
        var c = Configuration(
            name: "kept across rounds" + stops(oldSpace), mode: .offload, nurseries: 1,
            objects: [ObjectSpec("K", .young(0), slots: [nil])],
            workerNames: ["M"],
            registers: [[0]],
            programs: [[.flip, .slowAllocate(keeping: 0), .load(reg: 0, from: .reg(0), slot: 0)]],
            oldSpace: oldSpace)
        c.steppedStops = true
        return c
    }

    /// What a worker offers: M's primitive starts over with K offered while O
    /// stops the world; the next round takes K and reads through it. K is the
    /// Array of a structure's call and X an object made ahead that only K
    /// names; both young, or both old.
    public static func offeredAcrossStops(_ oldSpace: [OldSpaceStep], old: Bool = false) -> Configuration {
        let g = old ? Generation.old : .young(0)
        var c = Configuration(
            name: "offered across stops, K \(old ? "old" : "young")" + stops(oldSpace), mode: .local, nurseries: 1,
            objects: [
                ObjectSpec("K", g, slots: [1]),
                ObjectSpec("X", g, slots: [nil]),
                ObjectSpec("Y", .old, slots: [nil], root: true),
            ],
            workerNames: ["M"],
            registers: [[0]],
            programs: [[.offer(offering: 0), .load(reg: 0, from: .reg(0), slot: 0), .load(reg: 0, from: .reg(0), slot: 0)]],
            oldSpace: oldSpace)
        c.steppedStops = true
        return c
    }

    /// What a worker offers, across the rounds of its own nursery's
    /// collection: as `keptAcrossRounds`, the offered word in place of the kept.
    public static func offeredAcrossRounds(_ oldSpace: [OldSpaceStep] = []) -> Configuration {
        var c = Configuration(
            name: "offered across rounds" + stops(oldSpace), mode: .offload, nurseries: 1,
            objects: [ObjectSpec("K", .young(0), slots: [1]), ObjectSpec("X", .young(0), slots: [nil])],
            workerNames: ["M"],
            registers: [[0]],
            programs: [[.flip, .offer(offering: 0), .load(reg: 0, from: .reg(0), slot: 0), .load(reg: 0, from: .reg(0), slot: 0)]],
            oldSpace: oldSpace)
        c.steppedStops = true
        return c
    }

    /// `ownership` with nursery 0 the main worker's, offloaded: W0 flips
    /// (C collects nursery 0) where the local form collects, waits for each
    /// collection to be done as the next flip does, and then allocates into
    /// H's entry in its new half; W1 collects nursery 1 as a background
    /// worker. The main worker always offloads (docs/modules/
    /// main-offload.md): this is the configuration in which worker 0 is the
    /// main worker and may open one collection while O wants its stop
    /// (`mainOpensWhileWanted`); in the local form no worker is main. Claim
    /// 5.
    public static func ownershipOffloaded(_ oldSpace: [OldSpaceStep]) -> Configuration {
        Configuration(
            name: oldSpace == [.fullCollection] ? "ownership offloaded, full collection" : "ownership offloaded, snapshot and sweep",
            mode: .offload, nurseries: 2,
            objects: [
                ObjectSpec("H", .young(0), slots: [1], rememberedFor: [1]),
                ObjectSpec("Y", .young(1)),
            ],
            workerNames: ["W0", "W1"],
            registers: [[nil], [1]],
            programs: [
                [.flip, .waitDone, .flip, .waitDone, .alloc(reg: 0, object: 0, slotFrom: nil)],
                [.collect],
            ],
            oldSpace: oldSpace)
    }
}
