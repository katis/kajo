// Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017): what a host
// hands the VM so that a Kajo method whose primitive is 173 calls a C
// function, and the VM's own state for it.
//
// The VM core holds no C code (ADR 0017, 6): it checks and copies the
// values, opens libraries through the platform module and keeps the table
// of resolved functions; preparing a signature and making the call are the
// host's (`KajoForeign.engine`, over libffi). A host that hands nothing has
// a VM that calls no C: every app.

/// The two questions the VM asks a host about a call: prepare a signature
/// for argument kinds and a result kind (`ForeignKind`'s raw values),
/// answering an opaque signature or nil; and make a call with a signature,
/// a function, an 8-byte result buffer and one pointer to each argument's
/// value. `release` frees a signature `prepare` made.
@safe public struct ForeignEngine: Sendable {
    public let prepare: @Sendable (_ kinds: [UInt8], _ result: UInt8) -> UnsafeMutableRawPointer?
    public let release: @Sendable (_ signature: UnsafeMutableRawPointer) -> Void
    public let call: @Sendable (_ signature: UnsafeMutableRawPointer, _ function: UnsafeRawPointer,
                                _ result: UnsafeMutableRawPointer, _ arguments: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Void

    public init(prepare: @escaping @Sendable ([UInt8], UInt8) -> UnsafeMutableRawPointer?,
                release: @escaping @Sendable (UnsafeMutableRawPointer) -> Void,
                call: @escaping @Sendable (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer,
                                           UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Void) {
        unsafe self.prepare = prepare
        unsafe self.release = release
        unsafe self.call = call
    }
}

/// The test switches of calling C (each with its row in `SwitchTableTests`).
public struct ForeignTestSwitches: Sendable, Equatable {
    /// Every answer of a call is made as if the heap had no room for it
    /// (the exactly-once test holds the state rather than filling a heap).
    public var answerFails = false
    /// The broken variant of "nothing after the call fails the primitive":
    /// an answer the heap has no room for fails the primitive with no
    /// error, so the method's body runs and calls again.
    public var answerFailsSoftly = false
    /// The broken variant of the table's key: a resolved function's method
    /// is not kept alive by the table, so an entry freed and taken by
    /// another method finds the old function.
    public var keyNotRooted = false
    /// The broken variant of the copies: a byte argument is passed as the
    /// address of its body in the heap (no copy), which a young collection
    /// or a relocation can move during the call.
    public var heapPointerPassed = false
    /// The broken variant of part 3's rule (calling C, part 2): every byte
    /// object that is not read-only is passed where it lies, a short one
    /// too, which the relocator and the young collectors can move.
    public var directForAny = false
    /// The broken variant of part 6's rule: a call on an `ExternalBytes`'
    /// memory is not counted as a use, so a free does not wait for it.
    public var usesNotCounted = false
    /// The broken variant of part 7's line: a worker uses its line whenever
    /// the method matches, at any generation.
    public var cacheIgnoresGeneration = false
    /// The broken variant of part 4's rule: a declared length is not
    /// checked before the call.
    public var lengthsNotChecked = false
    public init() {}
}

/// What a host hands the VM for calling C (one reference in
/// `NativeTierConfig`, the options' class for such things: no struct the
/// hot path reads grows). `engine` nil: the VM calls no C. `refusal`: why
/// this host calls no C though it carries the engine (`--foreign off`, a
/// target serving without `--foreign on`); nil when it may.
public final class ForeignConfig: Sendable {
    public let engine: ForeignEngine?
    public let refusal: String?
    /// The launch's stamp, made by the host when the VM starts (nil: the
    /// VM draws one). An `ExternalAddress` of another stamp is refused.
    public let stamp: Int64?
    /// Libraries the host provides by name, each a table of symbols and
    /// their addresses (the tests' `kajo-test`): looked up before the
    /// system's loader.
    public let libraries: [String: [String: UInt]]
    public let switches: ForeignTestSwitches
    /// Calling C, part 2, part 5: the checking mode (`--foreign check`).
    /// Every byte argument is copied whatever its size, between guards of
    /// known bytes, and a `ByteArray` or `CString` argument's copy is
    /// compared after the call with what went in; each finding is a line
    /// handed to `report` and counted (`foreignFindings`), and never fails
    /// the call, which has run.
    public let checking: Bool
    public let report: (@Sendable (String) -> Void)?

    public init(engine: ForeignEngine?, refusal: String? = nil, stamp: Int64? = nil,
                libraries: [String: [String: UInt]] = [:], switches: ForeignTestSwitches = ForeignTestSwitches(),
                checking: Bool = false, report: (@Sendable (String) -> Void)? = nil) {
        self.engine = engine
        self.refusal = refusal
        self.stamp = stamp
        self.libraries = libraries
        self.switches = switches
        self.checking = checking
        self.report = report
    }
}

extension VMConfig {
    /// Calling C (`ForeignConfig`), behind `nativeTier`'s one reference.
    var foreign: ForeignConfig? {
        get { nativeTier?.foreign }
        set { nativeTier = NativeTierConfig(nativeTier, foreign: newValue) }
    }
}
