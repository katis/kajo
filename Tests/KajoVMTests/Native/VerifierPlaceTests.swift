import Foundation
import Testing
import KajoAOT
@testable import KajoVM

// The native tier, compiling in the process, part 2b, step 3
// (docs/modules/native-tier-compile.md; decision 88's question 1): the
// native verifier runs at a stop only when an event it checks happened
// since its last run (a publication, an unbind, a retirement, a reuse, a
// request's slot changed); the test switch `nativeVerifyEveryStop` runs it
// at every stop, as before the part.

/// The verifier's runs after each of: every request published and a stop,
/// two empty stops, an unbind (in its own stop) and one more empty stop.
func verifierRuns(everyStop: Bool) throws -> [UInt64] {
    let rt = try retireRuntime(units: 3, generations: 1, assign: ringAssign, assignKey: "ring", start: false) { c in
        c.nativeCompileSwitches.nativeVerifyEveryStop = everyStop
    }
    var runs: [UInt64] = []
    rt.publishAll()
    rt.vm.withWorldStopped {}
    runs.append(rt.counter(.nativeVerifies))
    rt.vm.withWorldStopped {}
    rt.vm.withWorldStopped {}
    runs.append(rt.counter(.nativeVerifies))
    #expect(rt.vm.unbindNativeForTest([rt.method("f0:")]) == 1)
    runs.append(rt.counter(.nativeVerifies))
    rt.vm.withWorldStopped {}
    runs.append(rt.counter(.nativeVerifies))
    print("verifier-place everyStop=\(everyStop) runs=\(runs) stops=\(rt.vm.counters.stops) failures=\(rt.nativeVerifierFailures)")
    #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
    rt.stop()
    return runs
}

/// After the publications' stop the verifier has run; two stops with no
/// event add no run; the unbind's stop adds one; the stop after it none.
@Test func theNativeVerifierRunsOnlyAtStopsThatFollowAnEvent() throws {
    let r = try verifierRuns(everyStop: false)
    #expect(r[0] >= 1 && r[1] == r[0] && r[2] == r[1] + 1 && r[3] == r[2], "\(r)")
}

/// The test switch: every stop runs it.
@Test func withTheSwitchTheNativeVerifierRunsAtEveryStop() throws {
    let r = try verifierRuns(everyStop: true)
    #expect(r[1] == r[0] + 2 && r[3] == r[2] + 1, "\(r)")
}
