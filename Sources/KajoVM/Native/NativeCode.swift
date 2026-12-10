import Synchronization

// The native tier, compiling in the process, part 2a
// (docs/modules/native-tier-compile.md, "The machinery in parts"): code
// compiled into memory of the process before the program starts binds
// through the descriptor a module file binds through (`NativeModule`), and
// its memory is owned by the host that compiled it (Sources/KajoAOT,
// `AOTLowering.memory`). The VM is handed the owner with the module
// (`VMConfig.nativeCodeOwner`) and ends it in `VM.destroy`, after
// `shutdown` joined every thread that could run the code: the one free of
// this part. Nothing is compiled, published, unbound or freed while
// workers run.

/// The owner of code compiled into memory: `end` gives the code's memory
/// back, once. Only when no thread can run the code any more.
public final class NativeCodeOwner: Sendable {
    private let ended = Atomic<Bool>(false)
    private let release: @Sendable () -> Void

    public init(release: @escaping @Sendable () -> Void) { self.release = release }

    /// Give the code's memory back; true the first time, false after.
    @discardableResult
    public func end() -> Bool {
        guard !ended.exchange(true, ordering: .acquiringAndReleasing) else { return false }
        release()
        return true
    }

    public var isEnded: Bool { ended.load(ordering: .acquiring) }
}
