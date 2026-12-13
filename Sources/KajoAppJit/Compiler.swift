import Foundation
import KajoAOT
import KajoApp
import KajoVM

// The Mac apps under the hot JIT, part A (docs/modules/mac-apps-jit.md,
// step 1): the compiler a Mac host hands to KajoApp. A library of its own,
// linked by the Mac shell (the Kajo app) and, since part B
// (docs/modules/mac-apps-jit-part-b.md), by a generated app's Debug build on
// the Mac: KajoApp and KajoShellCore do not depend on KajoAOT, so the iOS
// shell and every Release and iOS build of a generated app carry nothing of
// it. The set-up is `JitSetups.make` (Sources/KajoAOT/Jit.swift), the one
// `kajo` and its tests use; the lowering is the one linked into the app (or
// `KAJO_LOWER_LIB`, or a library beside the executable or under a `.build`
// directory, as `AOTLowering.entry` looks).
//
// The environment's seams reach it as they reach `kajo`'s default:
// KAJO_LOWER_LIB naming no file (no lowering), KAJO_COMPILE_REFUSE=1 (a
// refused region), KAJO_JIT_DEFAULT_SEAM=interface|full (another interface,
// a full region), and the settings KAJO_JIT_TICKS, KAJO_JIT_CALLS,
// KAJO_JIT_GATHER_US, KAJO_JIT_BATCH, KAJO_JIT_HOLD_US, KAJO_JIT_ENTRY.

public enum KajoAppJit {
    /// The compile thread in the process, set up by `JitSetups.make`.
    public static let compiler = AppJit { mode, image, files, environment in
        // KAJO_LOWER_LIB as the handed-in environment has it (the lookup
        // itself reads the process's): a file, else no lowering.
        let library = environment["KAJO_LOWER_LIB"].flatMap { $0.isEmpty ? nil : $0 }
        if let library, !FileManager.default.fileExists(atPath: library) {
            return .refused(word: "no-lowering", line: "no lowering was found (KAJO_LOWER_LIB names \(library), which does not exist)")
        }
        switch JitSetups.make(mode: mode, image: image, files: files, environment: environment,
                              seam: environment["KAJO_JIT_DEFAULT_SEAM"], library: library) {
        case .success(let setup):
            return .ready(AppJitSetup({ setup.apply(to: &$0) }, refusal: { setup.refusal.map { ($0.word, $0.line) } }))
        case .failure(let r):
            return .refused(word: r.word, line: r.line)
        }
    }
}
