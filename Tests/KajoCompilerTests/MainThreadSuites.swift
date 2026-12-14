import Foundation
import Synchronization
import Testing

/// Inlined sends, part 2, step 0, item 2 (docs/modules/inlined-sends.md):
/// the forcing seam of the serving test's no-reply. With
/// `KAJO_MAIN_HOLD_S=<s>` (by hand) the serving test says when its
/// `evaluate` starts (`reached`), and `MainThreadHoldTests` holds the main
/// thread for `s` seconds from then: the request's view hop needs a main
/// turn and no main turn runs, as in the tier where another test of the
/// main actor held the main thread.
///
/// The fix: the suites whose tests take the main thread (a test of the main
/// actor that runs a turn loop, an untimed wait or a drive loop on it, or
/// serves through the view hop) run one at a time, as one serialized
/// parent suite ("tests that take a resource of the whole process are one
/// serialized suite"): `AppServingTests`, `AppJitTests`, `JitSetupTests`,
/// `ShellEngineTests`, `TypingIdleTests` and the seam's own
/// `MainThreadHoldTests` are nested in it.
@Suite(.serialized) enum MainThreadSuites {}

enum MainThreadHold {
    static let seconds: Int? = ProcessInfo.processInfo.environment["KAJO_MAIN_HOLD_S"].flatMap { Int($0) }
    static let reached = Atomic<Bool>(false)
}

extension MainThreadSuites {
@Suite @MainActor struct MainThreadHoldTests {
    @Test func theMainThreadIsHeldWhileTheServingTestEvaluatesByHand() async throws {
        guard let s = MainThreadHold.seconds else { return }
        let t0 = Date()
        // Suspended (the main thread free) until the serving test's
        // evaluate starts, at most 120 s.
        while !MainThreadHold.reached.load(ordering: .acquiring) && Date().timeIntervalSince(t0) < 120 {
            try await Task.sleep(for: .milliseconds(5))
        }
        let waited = Date().timeIntervalSince(t0)
        print("main-hold reached=\(MainThreadHold.reached.load(ordering: .acquiring)) waited_s=\(String(format: "%.2f", waited)) holding_s=\(s)")
        // On the main thread: no main turn runs while this loop does.
        let end = Date().addingTimeInterval(Double(s))
        while Date() < end { usleep(1000) }
        print("main-hold released")
    }
}
}  // extension MainThreadSuites
