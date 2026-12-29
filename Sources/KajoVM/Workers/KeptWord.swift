// What a worker holds while it waits, that only a local of the VM names
// (docs/modules/kept-across-stops.md; the model: docs/models/
// young-collection.md, "what a worker keeps"). Its worker may park for
// another worker's stop, wait for the young collections before its own, or
// acknowledge a round. Two words of the worker name such objects for all
// three: roots of every stop (`gatherRoots`) and of the worker's own round
// acknowledgements (`scanOwnStack`), rewritten by a forwarding stop.
//
// `Worker.kept`: the object one allocation keeps (`keeping:`). Set by the
// slow allocations (`allocateYoungSlow`, `allocateOld`) and by
// `collectOwnNursery`, which `startCycleAfterLargeAllocation` calls for a new
// large object after its allocation has ended.
//
// `Worker.held`: an object one function of the VM holds across allocations
// it makes itself, and reads back after them. The selector in
// `doesNotUnderstand` (a `perform:` has shifted the arguments over its stack
// slot, and the symbol table is weak); the method in `createProcess` (only
// its class's dictionary names it, and another worker can replace it).
//
// `StartOverWords.offered`, a third word, is held between the rounds of a
// primitive that starts over (Workers/StartOver.swift; the model: "what a
// worker offers"). It is read and rewritten where the two are: by stops
// (`appendKept`), rounds (`scanOwnStack`) and forwards (`forwardKept`); and
// the instance walks leave out what it names (`pendingBuildingObjects`).
//
// Every other object a primitive uses after a wait is on its Process's
// stack, in the pending table or reachable from one that is: the module's
// doc has the table ("The sweep").

/// The broken variants (behind `NativeTierConfig`'s one reference, so that
/// no offset of `VMConfig` moves). Never set outside tests.
struct KeptTestSwitches: Sendable {
    /// A stop's roots leave the kept word out, as before the module.
    var stopIgnoresKept = false
    /// A forwarding stop leaves both words naming the entry it freed.
    var forwardLeavesKept = false
    /// The slow allocations do not set the word; `collectOwnNursery` alone
    /// does, as before the module: the worker's own stop waits for the young
    /// collections with nothing kept.
    var allocationSetsNoKept = false
    /// The word is not cleared when the allocation ends.
    var keptLeftSet = false
    /// A stop's roots leave the held word out, as before it existed.
    var stopIgnoresHeld = false
    /// `createProcess` goes on with its local, not with the held word.
    var heldNotReadBack = false
}

/// `w` keeps `held` until `endKeeping`, which gets this answer: whether this
/// call set the word. A word that is not 0 is left alone: it was set for this
/// same object by the slow allocation this call is inside (nothing nests two
/// different ones), and a forwarding stop may have rewritten it since, so
/// that `held` names a freed entry.
func beginKeeping(_ w: WorkerPointer, _ held: Oop) -> Bool {
    if unsafe held == .none || w.pointee.kept != 0 { return false }
    unsafe w.pointee.kept = held.raw
    return true
}

func endKeeping(_ vm: VMPointer, _ w: WorkerPointer, _ mine: Bool) {
    if !mine { return }
    if unsafe vm.pointee.config.keptSwitches.keptLeftSet { return }
    unsafe w.pointee.kept = 0
}

/// `beginKeeping` for the slow allocations, none of which is inside another:
/// the word is 0 here (checked under `verifyStops`).
func beginAllocationKeeping(_ vm: VMPointer, _ w: WorkerPointer, _ held: Oop) -> Bool {
    if unsafe w.pointee.kept != 0 && vm.pointee.config.verifyStops { unsafe keptLeftSet(vm) }
    if held != .none, unsafe vm.pointee.config.keptSwitches.allocationSetsNoKept { return false }
    return unsafe beginKeeping(w, held)
}

/// World stopped: what the workers keep, hold and offer, appended to a
/// stop's roots.
func appendKept(_ vm: VMPointer, _ roots: inout [Oop]) {
    let switches = unsafe vm.pointee.config.keptSwitches, noOffers = unsafe vm.pointee.config.startOverSwitches.stopIgnoresOffered
    for k in unsafe 0..<vm.pointee.workerCount {
        let kept = unsafe vm.worker(k).pointee.kept, held = unsafe vm.worker(k).pointee.held
        if kept != 0 && !switches.stopIgnoresKept {
            roots.append(Oop(raw: kept))
            unsafe vm.count(.keptRoots)
        }
        if held != 0 && !switches.stopIgnoresHeld { roots.append(Oop(raw: held)) }
        let offered = unsafe vm.worker(k).pointee.startOver.offered
        if offered != 0 && !noOffers { roots.append(Oop(raw: offered)) }
    }
}

/// World stopped, a forwarding stop (`map`: from, to): a word that names a
/// forwarded object follows it, or the next stop would take a freed entry as
/// a root. Answers the words rewritten.
///
/// The product forwards methods only (`redefine`). `createProcess` holds one
/// and reads the word back. An allocation's caller goes on with its own local
/// and the allocation's own stop with its own list (`keep`), both stale after
/// a forward of the object kept: no allocation keeps a method. A forward of
/// other objects would need both to read the word back (the model's rule
/// `keptReadBack`). An offer has no local beside it: the next round reads the
/// word.
func forwardKept(_ vm: VMPointer, _ map: [UInt64: UInt64]) -> Int {
    var n = 0
    if unsafe !vm.pointee.config.startOverSwitches.forwardLeavesOffered {
        for k in unsafe 0..<vm.pointee.workerCount {
            if let t = unsafe map[vm.worker(k).pointee.startOver.offered] {
                unsafe vm.worker(k).pointee.startOver.offered = t
                n += 1
            }
        }
    }
    if unsafe vm.pointee.config.keptSwitches.forwardLeavesKept { return n }
    for k in unsafe 0..<vm.pointee.workerCount {
        if let t = unsafe map[vm.worker(k).pointee.kept] {
            unsafe vm.worker(k).pointee.kept = t
            n += 1
        }
        if let t = unsafe map[vm.worker(k).pointee.held] {
            unsafe vm.worker(k).pointee.held = t
            n += 1
        }
    }
    return n
}

/// The stop verifier, on `w`'s own thread at `park` (a poll's, never the wait
/// inside an allocation) and at `leaveVM`: both words are 0. (A stop cannot
/// check it: a worker parked inside a slow allocation has them set rightly.)
@inline(__always)
func verifyNothingKept(_ vm: VMPointer, _ w: WorkerPointer) {
    if unsafe w.pointee.kept | w.pointee.held != 0 && vm.pointee.config.verifyStops { unsafe keptLeftSet(vm) }
}

/// At `leaveVM`: no primitive runs, so none offers. (Not at `park`: 130 and
/// 131 poll with an offer.)
@inline(__always)
func verifyNothingOffered(_ vm: VMPointer, _ w: WorkerPointer) {
    if unsafe w.pointee.startOver.offered != 0 && vm.pointee.config.verifyStops {
        unsafe verifierFailed(vm, .stopVerifierFailures, "a worker offers an object outside a primitive")
    }
}

@inline(never)
private func keptLeftSet(_ vm: VMPointer) {
    unsafe verifierFailed(vm, .stopVerifierFailures, "a worker keeps an object outside an allocation")
}
