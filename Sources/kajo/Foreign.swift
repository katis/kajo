import Foundation
import KajoForeign
import KajoVM

// Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017, 8): who may call.
// `kajo run` and `kajo test` hand the VM the engine and allow it on a
// development image (a release image is refused by the VM itself); a
// serving `kajo run --protocol` hands it refused unless started with
// `--foreign on`; `--foreign off` refuses it anywhere.

/// The value of `--foreign`, nil when not given. Calling C, part 2, part
/// 5: `check` allows calls as `on` does and copies every byte argument
/// between guards, comparing a ByteArray's copy after the call; each
/// finding is one line on standard error, counted (`foreignFindings`).
struct ForeignRequest {
    var on: Bool? = nil
    var checking = false
    mutating func take(_ v: String) {
        switch v {
        case "on": on = true
        case "off": on = false
        case "check": on = true; checking = true
        default: fail("kajo: --foreign takes on, off or check, not \(v)", 2)
        }
    }

    /// What the host hands for a run that serves (`serving`) or not.
    func config(serving: Bool) -> ForeignConfig {
        if on == false { return ForeignConfig(engine: KajoForeign.engine, refusal: "this kajo was started with --foreign off") }
        if serving && on != true {
            return ForeignConfig(engine: KajoForeign.engine,
                                 refusal: "a serving target calls no C unless it was started with --foreign on")
        }
        guard checking else { return ForeignConfig(engine: KajoForeign.engine) }
        return ForeignConfig(engine: KajoForeign.engine, checking: true) { line in
            FileHandle.standardError.write((line + "\n").data(using: .utf8)!)
        }
    }
}
