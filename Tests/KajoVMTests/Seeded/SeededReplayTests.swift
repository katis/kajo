#if KAJO_SEEDED
// Replaying a seed by hand (docs/modules/seeded-scheduler.md, "Replaying a
// seed"): KAJO_SEEDED_REPLAY names one run, the test runs it once and
// prints its line, its report or failures, and its last steps.
//   KAJO_SEEDED_REPLAY="variant=hazardRule seed=70 broken=1"
//   KAJO_SEEDED_REPLAY="program=3 config=oneWorker schedule=5"
//   KAJO_SEEDED_REPLAY="toy=lostWakeup seed=5 broken=1"
// Compiled only in the seeded build.

import Foundation
import Testing
@testable import KajoVM

@Suite struct SeededReplayTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_SEEDED_REPLAY"] != nil))
    func replay() throws {
        let spec = ProcessInfo.processInfo.environment["KAJO_SEEDED_REPLAY"] ?? ""
        var f: [String: String] = [:]
        for part in spec.split(separator: " ") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { f[kv[0]] = kv[1] }
        }
        let broken = f["broken"] == "1"
        if let name = f["variant"], let seed = UInt64(f["seed"] ?? "") {
            let v = try #require(SeededVariant(rawValue: name), "no variant \(name)")
            let o = v.run(seed: seed, broken: broken)
            print("seeded replay variant=\(name) broken=\(broken) \(o.line) verdict=\(verdict(o)) numbers=\(o.value?.numbers ?? [:])")
            print(o.failure ?? o.trace)
        } else if let program = UInt64(f["program"] ?? ""), let name = f["config"], let schedule = UInt64(f["schedule"] ?? "") {
            let c = try #require(RandomConfig(rawValue: name), "no configuration \(name)")
            let o = seededRandom(program: program, c, schedule: schedule)
            print("seeded replay program=\(program) config=\(name) schedule=\(schedule) \(o.line) failures=\(o.value?.failures ?? [])")
            print(o.failure ?? o.trace)
        } else if let name = f["toy"], let seed = UInt64(f["seed"] ?? "") {
            let t = try #require(Toy(rawValue: name), "no toy \(name)")
            let (o, ok) = t.run(seed: seed, broken: broken)
            print("seeded replay toy=\(name) broken=\(broken) \(o.line) ok=\(ok)")
            print(o.failure ?? o.trace)
        } else {
            Issue.record("KAJO_SEEDED_REPLAY: \(spec): want variant= seed= [broken=1], program= config= schedule=, or toy= seed= [broken=1]")
        }
    }
}
#endif
