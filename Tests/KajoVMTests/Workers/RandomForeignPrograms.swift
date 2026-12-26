// Calling C, part 3 (docs/modules/ffi-leave-vm.md): the random programs make
// foreign calls. An engine written in Swift stands for C: a call returns at
// once, sleeps, yields, or fills a buffer, by the seed; the buffers are
// copied (16 bytes) or passed where they lie (a run of 40 000 bytes). Every
// configuration, interpreted and under the hot JIT; the model computes the
// same answer. A call goes away: stops, collections and the scheduler go
// on around it, and its worker comes back through the door.

import Foundation
import Synchronization
import Testing
@testable import KajoVM

/// The random programs are generated with foreign steps while this is on
/// (`randomProgram`, `RandomConfig.runtime`).
enum RandomForeign {
    @TaskLocal static var on = false
}

/// The foreign steps' chance per step in percent (`KAJO_RANDOM_FOREIGN`).
let randomForeignPercent = Int(ProcessInfo.processInfo.environment["KAJO_RANDOM_FOREIGN"] ?? "") ?? 12

/// The library `rp`: each function a number the engine dispatches on.
let randomForeignLibrary: [String: UInt] = ["rp_now": 1, "rp_sleep": 2, "rp_yield": 3, "rp_fill": 4]

/// The engine: `rp_now: x` answers x + 1; `rp_sleep: us` sleeps; `rp_yield`
/// yields the thread; `rp_fill: b n: n seed: s` writes byte i (from 0) as
/// (s + i) mod 256. An argument's value is the first word its pointer names
/// (the VM's `ForeignArgument`, as libffi reads it).
let randomForeignEngine = ForeignEngine(prepare: { _, _, _ in
    UnsafeMutableRawPointer.allocate(byteCount: 8, alignment: 8)
}, release: { unsafe $0.deallocate() }, call: { _, function, result, args in
    func arg(_ i: Int) -> UInt64 { unsafe args[i]!.load(as: UInt64.self) }
    switch UInt(bitPattern: function) {
    case 1: unsafe result.storeBytes(of: arg(0) &+ 1, as: UInt64.self)
    // The platform's sleep and yield: a point of the seeded scheduler in its
    // build (SeededVariant's `away...` scenarios), the system's otherwise.
    case 2: Sleep.microseconds(UInt32(truncatingIfNeeded: arg(0)))
    case 3: Sleep.yield()
    case 4:
        guard let p = unsafe UnsafeMutableRawPointer(bitPattern: UInt(arg(0))) else { return }
        let n = Int(arg(1)), seed = UInt8(truncatingIfNeeded: arg(2))
        for i in 0..<n { unsafe p.storeBytes(of: seed &+ UInt8(truncatingIfNeeded: i), toByteOffset: i, as: UInt8.self) }
    default: break
    }
})

/// The bindings, a class `RPC` whose class side has one binding per
/// function, and the address class the resolution asks for.
let randomForeignSource = """
class RPC Object 0
class RPAddr Object 2 fixed
method RPC class rpNow: temps=0 prim=173
  pragma cfunction:types: 'rp_now' #(#Int64,#Int64)
  push_nil
  return_top
end
method RPC class rpSleep: temps=0 prim=173
  pragma cfunction:types: 'rp_sleep' #(#UInt32,#Void)
  push_nil
  return_top
end
method RPC class rpYield temps=0 prim=173
  pragma cfunction:types: 'rp_yield' #(#Void)
  push_nil
  return_top
end
method RPC class rpFill:n:seed: temps=0 prim=173
  pragma cfunction:types: 'rp_fill' #(#InOutBytes,#UInt32,#UInt8,#Void)
  push_nil
  return_top
end

"""

/// The seeded scenarios' loop (SeededVariant `awayNoDoor`, `awayNotScanned`):
/// `nil cLoop: n` calls `rpSleep: 100` then `rpNow: 5` n times and answers
/// 6n; `nil churn: n` allocates n Arrays (another worker's nursery).
let awayScenarioSource = randomForeignSource + """
method UndefinedObject cLoop: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
loop:
  push_temp 1
  push_temp 0
  lt
  jump_if_false done
  push_lit @RPC
  push_int 100
  send rpSleep: 1
  pop
  push_temp 2
  push_lit @RPC
  push_int 5
  send rpNow: 1
  add
  store_temp 2
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump loop
done:
  push_temp 2
  return_top
end

""" + churnSrc

/// One foreign step of task `i` (`randomProgram`'s `ops`): its kasm lines,
/// and what it adds to the task's answer. t1 is the answer, t3 scratch.
func randomForeignStep(_ r: inout SeededRandom) -> (lines: [String], add: Int64) {
    switch r.below(5) {
    case 0:
        let x = Int64(r.below(1000))
        return (["push_temp 1", "push_lit @RPC", "push_lit \(x)", "send rpNow: 1", "add", "store_temp 1"], x + 1)
    case 1:
        return (["push_lit @RPC", "push_lit \(1 + r.below(300))", "send rpSleep: 1", "pop"], 0)
    case 2:
        return (["push_lit @RPC", "send rpYield 0", "pop"], 0)
    default:
        // A copy (16 bytes) or a run passed where it lies (40 000 bytes);
        // the byte at n is (seed + n - 1) mod 256 after the call.
        let n = r.below(2) == 0 ? 16 : 40_000
        let seed = r.below(256)
        return (["push_lit @ByteArray", "push_lit \(n)", "send new: 1", "store_temp 3",
                 "push_lit @RPC", "push_temp 3", "push_lit \(n)", "push_lit \(seed)", "send rpFill:n:seed: 3", "pop",
                 "push_temp 1", "push_temp 3", "push_lit \(n)", "send at: 1", "add", "store_temp 1",
                 "push_nil", "store_temp 3"], Int64((seed + n - 1) % 256))
    }
}

/// One seed with foreign calls: the answer, and the calls made and the door
/// waits counted over the run (or nil when it did not finish).
func runRandomForeign(_ p: RandomProgram, _ config: RandomConfig, hot: Bool) throws -> (answer: Int64?, calls: UInt64, doorWaits: UInt64, spares: UInt64, published: UInt64) {
    let rt = try config.runtime(p, native: hot)
    let refusals = rt.vm.resolveForeignForTest(className: "RPC", selectors: ["rpNow:", "rpSleep:", "rpYield", "rpFill:n:seed:"],
                                               library: "rp", addressClass: "RPAddr")
    if !refusals.isEmpty {
        Issue.record("seed \(p.seed) \(config): the bindings were not resolved: \(refusals)")
        rt.stop()
        return (nil, 0, 0, 0, 0)
    }
    func runRoot(_ what: String) -> Oop? {
        let root = rt.spawn("root")
        if config == .offloadCollection {
            let end = now() + UInt64((underThreadSanitizer ? 600.0 : 120.0) * 1e9)
            while rt.vm.liveProcessCount > 0 && now() < end {
                if rt.vm.runMain(budgetNs: 2_000_000).slices == 0 { usleep(200) }
            }
        }
        guard rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "random.foreign.\(config)") else {
            Issue.record("seed \(p.seed) \(config) \(what): did not finish (stops \(rt.vm.counters.stops), calls \(rt.vm.counters[.foreignCalls]))")
            rt.vm.terminateAll()
            rt.waitAllTerminated(margin: "random.foreign.\(config).afterFailure")
            return nil
        }
        if let e = rt.vm.error(of: root) { Issue.record("seed \(p.seed) \(config) \(what): \(e)") }
        return root
    }
    if hot {
        // As the hot suites: a warm run, its requests ended, the run checked.
        guard runRoot("warm") != nil else { rt.stop(); return (nil, 0, 0, 0, 0) }
        if !eventually(underThreadSanitizer ? 600 : 120, margin: "random.foreign.hot.drained", { rt.vm.nativeRequestSlotsLive == 0 }) {
            Issue.record("seed \(p.seed) \(config): the compile thread did not end the warm run's requests")
        }
    }
    guard let root = runRoot("run") else { rt.stop(); return (nil, 0, 0, 0, 0) }
    let v = rt.vm.result(of: root)
    let c = rt.vm.counters
    rt.stop()
    return (v.isSmallInteger ? v.smallIntegerValue : nil, c[.foreignCalls], c[.foreignDoorWaits], c[.sparesStarted], c[.nativeGroupsPublished])
}

/// Every configuration's seeds with foreign calls (ten a configuration;
/// under the sanitizer three, one in its slow ones: both suites took 52 s
/// alone in a plain build; `KAJO_FOREIGN_SEEDS` overrides).
func randomForeignPrograms(_ config: RandomConfig, hot: Bool) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    let n = Int(ProcessInfo.processInfo.environment["KAJO_FOREIGN_SEEDS"] ?? "")
        ?? (underThreadSanitizer ? ([.stopEveryPoll, .scavengeEveryAllocation, .collectEveryAllocation].contains(config) ? 1 : 3) : 10)
    var failed: [UInt64] = [], calls: UInt64 = 0, doorWaits: UInt64 = 0, spares: UInt64 = 0, published: UInt64 = 0
    try RandomForeign.$on.withValue(true) {
        for k in 0..<n {
            let p = randomProgram(randomSeedBase &+ UInt64(k))
            let r = try runRandomForeign(p, config, hot: hot)
            calls &+= r.calls
            doorWaits &+= r.doorWaits
            spares &+= r.spares
            published &+= r.published
            if r.answer != p.expected {
                failed.append(p.seed)
                Issue.record("seed \(p.seed) \(config)\(hot ? " hot" : ""): answered \(String(describing: r.answer)), the model \(p.expected)")
                if failed.count > 3 { break }
            }
        }
    }
    print("random programs calling C \(config)\(hot ? " hot" : ""): \(n) seeds, failing \(failed), calls=\(calls) doorWaits=\(doorWaits) sparesStarted=\(spares) published=\(published)")
    #expect(calls > 0, "no foreign call was made")
    if hot { #expect(published > 0, "the hot JIT published no code") }
    #expect(failed.isEmpty, "failing seeds: \(failed)")
}

@Test(arguments: RandomConfig.allCases)
func randomProgramsAgreeWithTheirModelCallingC(_ config: RandomConfig) throws {
    let bodyClock = BodyClock("RandomForeignPrograms.randomProgramsAgreeWithTheirModelCallingC.\(config)"); defer { bodyClock.end() }
    try randomForeignPrograms(config, hot: false)
}

@Test(arguments: RandomConfig.allCases)
func randomProgramsAgreeWithTheirModelCallingCUnderTheHotJit(_ config: RandomConfig) throws {
    let bodyClock = BodyClock("RandomForeignPrograms.randomProgramsAgreeWithTheirModelCallingCUnderTheHotJit.\(config)"); defer { bodyClock.end() }
    try NativeTest.$jit.withValue(true) {
        try NativeTest.$jitMode.withValue("hot") {
            try randomForeignPrograms(config, hot: true)
        }
    }
}

/// `awayNotScanned`'s loop: `nil cHold: n` makes a young Array holding 42
/// that only its own frame names, makes the calls of `cLoop:` and answers
/// their sum plus the Array's slot.
let awayHoldSource = """
method UndefinedObject cHold: temps=1
  push_lit @Array
  push_int 4
  send new: 1
  store_temp 1
  push_temp 1
  push_int 1
  push_int 42
  send at:put: 2
  pop
  push_nil
  push_temp 0
  send cLoop: 1
  push_temp 1
  push_int 1
  send at: 1
  add
  return_top
end

"""
