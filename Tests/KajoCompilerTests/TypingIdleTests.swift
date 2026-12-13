// Typing on an idle Mac under the hot JIT (docs/modules/typing-idle.md):
// step 0a's activity against App Nap, and part 1's per-key record and gap
// lines of `mode=devsession`'s typing.

import Foundation
import Testing
@testable import KajoApp
@testable import KajoShellCore
@testable import KajoVM

@Suite struct TypingIdleTests {
    /// Step 0a: a measuring mode holds an activity against App Nap from its
    /// start; once held it stays held (the token is never ended).
    @MainActor @Test func aMeasuringModeHoldsAnActivityAgainstAppNap() {
        MeasurementActivity.hold()
        #if os(macOS)
        #expect(MeasurementActivity.held)
        MeasurementActivity.hold()
        #expect(MeasurementActivity.held)
        #else
        #expect(!MeasurementActivity.held)
        #endif
    }
}
