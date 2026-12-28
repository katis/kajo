// A primitive that checks its arguments and stops the world
// (docs/modules/install-in-the-stop.md). `stopWorld` with `retry` may park
// for another worker's stop first, and that stop can be a class change. So
// what a primitive checks and then relies on in its stop it checks there:
// a class's registration, seal and shape, a method against them, an object's
// read-only bit. Before the stop it reads only what no stop and no other
// Process changes: its argument count, an immediate, the class of a Symbol,
// the release flag.
//
// The receiver and the arguments need no reading back: they lie on the
// Process's stack until the primitive answers, and no forwarding stop names
// an object on a stack (the running-frame rule, LiveClasses.swift).

/// The broken variants (behind `NativeTierConfig`'s one reference, so that
/// no offset of `VMConfig` moves). Never set outside tests.
struct OwnStopTestSwitches: Sendable {
    /// 8, 97, 98, 143, 167 and 168 make their checks before their stop and
    /// do not look again in it, as before the module.
    var checksBeforeStop = false
    /// `redefine` does not hold the earlier versions of methods while it
    /// allocates their stubs.
    var versionsNotHeld = false
    /// `redefine` leaves a version alone that a root of its stop names, as
    /// before the module: neither forwarded nor refused.
    var rootedVersionsSkipped = false
    /// `redefine` forwards a method that a worker's `kept` or result
    /// register names.
    var copiesForwarded = false
    /// 97 and 98 take a removed class for any sealed one.
    var removedClassTakesMethods = false
}

/// Primitive `n` is about to stop the world: a test's hook (nil but in a
/// test), on the worker's own thread, before `stopWorld` may park for another
/// worker's stop.
@inline(never)
func beforeOwnStop(_ w: WorkerPointer, _ n: Int) {
    guard let hook = unsafe w.pointee.nativeTier.wrapperHook, let f = unsafe hook.pointee.at else { return }
    unsafe f(hook.pointee.context, ownStopHookKind, UInt64(w.pointee.index) << 16 | UInt64(n))
}

/// The slow way of an allocation of a `cls` found no room and may wait next:
/// a test's hook (nil but in a test), on the worker's own thread.
@inline(never)
func beforeAllocationWait(_ w: WorkerPointer, _ cls: UInt64) {
    guard let hook = unsafe w.pointee.nativeTier.wrapperHook, let f = unsafe hook.pointee.at else { return }
    unsafe f(hook.pointee.context, allocationWaitHookKind, UInt64(w.pointee.index) << 32 | cls)
}

/// The broken variant `internPublishBeforeFill` alone: a test holds the insert
/// here until a reader has looked, `ceiling` microseconds at most.
@inline(never)
func holdBeforeFill(_ w: WorkerPointer, _ ceiling: Int) {
    guard let hook = unsafe w.pointee.nativeTier.wrapperHook, let f = unsafe hook.pointee.at else { return }
    unsafe f(hook.pointee.context, internHoldHookKind, UInt64(ceiling))
}

extension Machine {
    /// The broken variants (none outside a VM).
    var ownStopSwitches: OwnStopTestSwitches {
        unsafe workerOf(state).pointee.vm.map { unsafe $0.pointee.config.ownStopSwitches } ?? OwnStopTestSwitches()
    }
}

/// World stopped: why `redefine` may not forward `methods` (nil: it may).
/// A forward rewrites every other place that can name a method, and its
/// reader goes on with what the place names then (the pending table,
/// `held`, `primitiveMethod`; docs/modules/install-in-the-stop.md has the
/// table). Not these two: the result register is not rewritten, and an
/// allocation goes on with its own copy of the object it keeps. Nothing in
/// the product puts a method in either.
func copiedMethodRefusal(_ vm: VMPointer, _ methods: [Oop]) -> String? {
    if unsafe vm.pointee.config.ownStopSwitches.copiesForwarded { return nil }
    let set = Set(methods.map(\.raw))
    for k in unsafe 0..<vm.pointee.workerCount {
        let kept = unsafe vm.worker(k).pointee.kept, result = unsafe vm.worker(k).pointee.interp.regs.result
        if set.contains(kept) || set.contains(result.raw) { return "a worker holds a method that is replaced: try again" }
    }
    return nil
}

extension VMState {
    /// What `check` answers now, for the broken variant alone: nil, and the
    /// caller checks in its stop.
    func checkedBeforeStop<T>(_ check: () -> T) -> T? {
        unsafe config.ownStopSwitches.checksBeforeStop ? check() : nil
    }
}
