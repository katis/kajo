/// How nurseries are collected (docs/modules/young-collection.md, ADR 0008).
/// The main worker always offloads (docs/modules/main-offload.md): no mode
/// lets the main thread collect a nursery.
enum YoungMode: UInt8, Sendable, CaseIterable {
    /// Module 4's stop-the-world scavenge of every nursery: the oracle.
    case stw
    /// The policy: the main worker's nursery (two eden halves) is collected
    /// by the young collector thread while the main worker runs on in the
    /// other half; background workers (and the host) collect locally.
    case offload

    init?(name: String) {
        switch name {
        case "stw": self = .stw
        case "offload": self = .offload
        default: return nil
        }
    }

    var name: String {
        switch self {
        case .stw: "stw"
        case .offload: "offload"
        }
    }

    /// The one line an option that takes a mode name answers for a name
    /// that is none (`kajo run --young`, `kajo test --young`, the shells'
    /// `young=`): the modes that exist.
    static func refusal(_ name: String) -> String {
        "--young: " + allCases.map(\.name).joined(separator: " or ") + ", not \(name)"
    }
}

/// Young collection's configuration. Part of `VMConfig`; fixed once the VM
/// exists. Needs a nursery whose region is mapped twice
/// (`ObjectMemoryConfig.nurseryRegionBytes`); without one, or without a
/// nursery, the mode is `stw`.
struct YoungConfig: Sendable {
    var mode = YoungMode.offload
    /// Offload: the young collector thread is started with the VM. Off (or
    /// before `VM.start`), an offloaded nursery is collected by its owner
    /// right after its flip (tests that drive workers from one thread): the
    /// single-thread test configuration, the one place the main worker
    /// collects its own nursery (docs/modules/main-offload.md, open question
    /// 2). No command line, shell or app turns it off.
    var collectorThread = true
    /// The collector thread's QoS (ADR 0008's device policy: user-initiated;
    /// the marker at utility, module 5).
    var collectorQoS = ThreadPriority.userInitiated
    /// The young verifier at a stop after every `verifyEvery`-th collection.
    /// Off by default even in checked builds: a heap walk at a stop after
    /// every collection starves long kernels (the lesson module 6 recorded
    /// for its verifier); the young-collection tests, the random programs'
    /// young configurations and the shared-objects test turn it on.
    /// `VerificationLevel.apply` sets it at `all` (`kajo run --verify`,
    /// `kajo test` in a checked build).
    var verify = false
    var verifyEvery = 1
    var stress: YoungStress = []
    var testSwitches = YoungTestSwitches()

    init() {}
}

/// Stress flags (docs/VERIFICATION.md layer 3).
struct YoungStress: OptionSet, Sendable {
    let rawValue: UInt8
    /// Offload: 64 KiB eden halves, so the offloaded nursery is collected
    /// every time 64 KiB fill.
    static let collectAtEveryHalf = YoungStress(rawValue: 1)
    /// While a collection runs its collector opens a drain round after every
    /// 16 objects it copies: every poll of every participant services a
    /// round.
    static let roundAtEveryPoll = YoungStress(rawValue: 2)
    /// The flag word's young bits are never clear: every pointer store
    /// takes the barrier's slow path with the young deletion check, as
    /// while a collection runs (the barrier's cost with a collection
    /// running, measured without one).
    static let barrierAlwaysOn = YoungStress(rawValue: 4)

    init(rawValue: UInt8) { self.rawValue = rawValue }

    /// `everyhalf`, `everypoll`, `barrieron`, comma separated.
    init(parsing s: String) {
        var f: YoungStress = []
        for part in s.split(separator: ",") {
            switch part {
            case "everyhalf": f.insert(.collectAtEveryHalf)
            case "everypoll": f.insert(.roundAtEveryPoll)
            case "barrieron": f.insert(.barrierAlwaysOn)
            default: break
            }
        }
        self = f
    }
}

/// A test hook: called by a collector with (context, nursery, point).
/// Points: 0 before H0, 1 after H1 (before T1), 3 after T1's work (before
/// the drain rounds), 2 after the entry sweep (before the epoch rule).
typealias YoungHook = @convention(c) (UnsafeMutableRawPointer?, Int, Int) -> Void

/// Switches that turn a rule off so a test can show the rule matters
/// (docs/modules/young-collection.md "Tests"). Never set outside tests.
@safe struct YoungTestSwitches: @unchecked Sendable {
    /// The final mark on the devices: the main worker's opener waits for a
    /// wanted stop like every other opener, as module 7 built it.
    var mainWaitsForWantedStops = false
    /// The barrier records the young value a store overwrites while its
    /// nursery is collected.
    var youngDeletionBarrier = true
    /// Drain rounds after T1 until one copies nothing (off: none).
    var secondHandshake = true
    /// The barrier remembers a young holder of another nursery (off: old
    /// holders only, module 4's rule).
    var crossNurseryBarrier = true
    /// A participant scans its stack at its H1 acknowledgement (and a
    /// resumer a parked Process's).
    var handshakeStackScan = true
    /// The old eden and survivor-from are reused, and deferred entries
    /// freed, only after every participant's epoch passed the collection's.
    var epochRule = true
    /// Holders a collection keeps stay in its nursery's remembered set
    /// (off: forgotten after one collection).
    var carryHolders = true
    /// Offload: the owner's new-half objects allocated before its H1
    /// acknowledgement are scanned at T1.
    var newHalfScan = true
    /// A dead remembered holder's free belongs to its nursery (off: the
    /// initial mark's snapshot includes deferred entries and a pause frees
    /// them without telling their nursery, the experiment's bug).
    var deferredOwnership = true
    /// The wake from a quiescent wait stores epoch 0 before it loads the
    /// global epoch, as `enterVM` does (the model's finding 3).
    var quiescentWakeZero = true
    /// The array copy primitive's stores are seq_cst (off: relaxed, the
    /// remembered word loaded before the store is visible: the model's
    /// finding 1, with the store buffer replaced by a hook).
    var arrayCopyOrdering = true
    /// The initial mark scans every nursery's young bodies as roots (off:
    /// module 5's lost object comes back).
    var youngRoots = true
    /// The main worker always offloads, the broken variant: worker 0 takes
    /// the owner's local path (it collects its own nursery on its own
    /// thread) although the collector thread runs. The main-thread verifier counts every such collection
    /// (`youngOnMainFailures`, docs/modules/main-offload.md).
    var mainCollectsItsOwnNursery = false
    /// A slice's start leaves the worker's epoch word as it was, the broken
    /// variant (docs/modules/epoch-progress.md): a worker whose slices are
    /// all short keeps every young collection from ending.
    var sliceKeepsEpoch = false
    /// A blocking region keeps its worker's epoch word, the broken variant
    /// (docs/modules/blocking-epoch.md): a host call that lasts holds up
    /// every other worker's young collection and the relocator's frees.
    var regionKeepsEpoch = false
    /// A region's end stores the epoch with no 0 before it, the broken
    /// variant (`enterVM`'s rule at a region's way back).
    var regionBackSkipsZero = false
    var hook: YoungHook? = nil
    var hookContext: UnsafeMutableRawPointer? = nil

    init() {}
}
