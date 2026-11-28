
// The final mark on the devices (docs/modules/final-mark.md): what each
// final mark's record carries beside its phases, read by the stopper
// outside the stop (the thermal state, and its own CPU by core type before
// the request) and once more at the end of the stop's work. Out of line and
// apart from the marker's loop: Foundation's object and the syscall stay
// off every path `just arc-check` covers.

/// What the stopper of a final mark knows before it requests the stop.
struct FinalMarkContext: Sendable {
    var thermal: UInt8 = 0
    var qos: UInt32 = 0
    var core = CoreTime()

    @inline(never)
    static func take() -> FinalMarkContext {
        FinalMarkContext(thermal: thermalStateNow(), qos: ThreadPriority.currentRaw(), core: CoreTime.now())
    }
}
