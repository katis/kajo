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
}

/// Primitive `n` is about to stop the world: a test's hook (nil but in a
/// test), on the worker's own thread, before `stopWorld` may park for another
/// worker's stop.
@inline(never)
func beforeOwnStop(_ w: WorkerPointer, _ n: Int) {
    guard let hook = unsafe w.pointee.nativeTier.wrapperHook, let f = unsafe hook.pointee.at else { return }
    unsafe f(hook.pointee.context, ownStopHookKind, UInt64(w.pointee.index) << 16 | UInt64(n))
}

extension VMState {
    /// What `check` answers now, for the broken variant alone: nil, and the
    /// caller checks in its stop.
    func checkedBeforeStop<T>(_ check: () -> T) -> T? {
        unsafe config.ownStopSwitches.checksBeforeStop ? check() : nil
    }
}
