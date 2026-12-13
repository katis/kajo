import Foundation

/// Typing on an idle Mac, step 0a (docs/modules/typing-idle.md): the
/// measuring modes (`mode=devsession`, `mode=scenario`) hold an activity
/// against App Nap from the mode's start until the process exits, as
/// AGENTS.md says measurement modes do. Before this only `FrameWindow` (an
/// app's `kajo-frames=`) held one; the shells' modes held the display
/// assertion alone (`MacShell.swift`'s `main` and `AppKitHost`'s link).
/// The options are `FrameWindow`'s. Held for the process's life: the
/// token is never ended, and `finish` exits. On iOS there is no App Nap and
/// nothing is held.
@MainActor enum MeasurementActivity {
    private static var token: NSObjectProtocol?

    /// Whether this process holds the activity (once taken, for its life).
    static var held: Bool { token != nil }

    static func hold() {
        #if os(macOS)
        guard token == nil else { return }
        token = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated, .latencyCritical],
                                                      reason: "Kajo shell measurement")
        #endif
    }
}
