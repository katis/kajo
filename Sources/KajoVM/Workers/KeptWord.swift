// What a worker keeps while it waits (docs/modules/kept-across-stops.md;
// the model: docs/models/young-collection.md, "what a worker keeps"). An
// allocation that finds no room may be given one object that only a local of
// the VM names (`keeping:`). Its worker may park for another worker's stop,
// wait for the young collections before its own, or acknowledge a round, all
// before the allocation ends. The worker's kept word (`Worker.kept`) names
// the object for all three: a root of every stop (`gatherRoots`) and of the
// worker's own round acknowledgements (`scanOwnStack`).
//
// The word is set by the slow allocations (`allocateYoungSlow`,
// `allocateOld`) and by `collectOwnNursery`, which a large allocation calls
// too. One object is enough: every other object a primitive gives a stop is
// on its Process's stack or in the pending table.

/// The broken variants (behind `NativeTierConfig`'s one reference, so that
/// no offset of `VMConfig` moves). Never set outside tests.
struct KeptTestSwitches: Sendable {
    /// A stop's roots leave the word out, as before the module.
    var stopIgnoresKept = false
    /// A forwarding stop leaves the word naming the entry it freed.
    var forwardLeavesKept = false
    /// The slow allocations do not set the word; `collectOwnNursery` alone
    /// does, as before the module: the worker's own stop waits for the young
    /// collections with nothing kept.
    var allocationSetsNoKept = false
    /// The word is not cleared when the allocation ends.
    var keptLeftSet = false
}

/// `w` keeps `held` from here until `endKeeping`, which gets this answer:
/// the word as it was. An allocation inside another's keeps the same object.
func beginKeeping(_ w: WorkerPointer, _ held: Oop) -> UInt64 {
    let before = unsafe w.pointee.kept
    if held != .none { unsafe w.pointee.kept = held.raw }
    return before
}

/// Put the word back to what `beginKeeping` found. When something was kept
/// already the word is left alone if it names it still or a forwarding stop
/// has rewritten it since: `before` may then name a freed entry.
func endKeeping(_ vm: VMPointer, _ w: WorkerPointer, _ held: Oop, _ before: UInt64) {
    if held == .none || before == held.raw { return }
    if unsafe vm.pointee.config.keptSwitches.keptLeftSet { return }
    unsafe w.pointee.kept = before
}

/// `beginKeeping` for the slow allocations.
func beginAllocationKeeping(_ vm: VMPointer, _ w: WorkerPointer, _ held: Oop) -> UInt64 {
    if held != .none, unsafe vm.pointee.config.keptSwitches.allocationSetsNoKept { return held.raw }
    return unsafe beginKeeping(w, held)
}

/// World stopped: what the workers keep, appended to a stop's roots.
func appendKept(_ vm: VMPointer, _ roots: inout [Oop]) {
    if unsafe vm.pointee.config.keptSwitches.stopIgnoresKept { return }
    for k in unsafe 0..<vm.pointee.workerCount {
        let v = unsafe vm.worker(k).pointee.kept
        if v == 0 { continue }
        roots.append(Oop(raw: v))
        unsafe vm.count(.keptRoots)
    }
}

/// World stopped, a forwarding stop (`map`: from, to): a kept word that names
/// a forwarded object follows it, or the next stop would take a freed entry
/// as a root. Answers the words rewritten. The allocation's caller goes on
/// with its own local and does not read the word back: the product forwards
/// methods only (`redefine`), and no allocation keeps a method. A forward of
/// other objects would need the callers to read it back (the model's rule
/// `keptReadBack`).
func forwardKept(_ vm: VMPointer, _ map: [UInt64: UInt64]) -> Int {
    if unsafe vm.pointee.config.keptSwitches.forwardLeavesKept { return 0 }
    var n = 0
    for k in unsafe 0..<vm.pointee.workerCount {
        if let t = unsafe map[vm.worker(k).pointee.kept] {
            unsafe vm.worker(k).pointee.kept = t
            n += 1
        }
    }
    return n
}

/// The stop verifier, on `w`'s own thread at a poll's park and at `leaveVM`,
/// where no allocation is in progress: the word is 0. (A stop cannot check
/// it: a worker parked inside a slow allocation has it set rightly.)
@inline(__always)
func verifyNothingKept(_ vm: VMPointer, _ w: WorkerPointer) {
    if unsafe w.pointee.kept != 0 && vm.pointee.config.verifyStops { unsafe keptLeftSet(vm) }
}

@inline(never)
private func keptLeftSet(_ vm: VMPointer) {
    unsafe verifierFailed(vm, .stopVerifierFailures, "a worker keeps an object outside an allocation")
}
