// Randomized programs (docs/VERIFICATION.md layer 4): a seed gives a kasm
// program of a root Process and 2 to 6 task Processes that allocate, store,
// load, drop, nest objects, publish them through a global Array, yield,
// signal and wait, with a deterministic join (the root waits on every
// task's exit Semaphore and then sums what they published and answered),
// so the answer does not depend on the schedule. A Swift model of the same
// program computes the expected answer. Every seed runs on one worker, on
// eight, and under each stress flag; answers and heap verifiers must agree.

import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

/// xorshift64*: the generator's only source of choice.
struct SeededRandom {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state >> 12; state ^= state << 25; state ^= state >> 27
        return state &* 0x2545_F491_4F6C_DD1D
    }
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
}

/// A generated program and the answer its model gives.
struct RandomProgram {
    let seed: UInt64
    let source: String
    let expected: Int64
    let tasks: Int
    /// The model's parts of `expected`, a task each: what the task answers
    /// (global 12) and the sum of what it published (global 10; nil: nothing).
    let answers: [Int64]
    let published: [Int64?]
}

private enum ModelValue { case none, int(Int64), object(Int) }

/// The store steps' chance per step in percent (`KAJO_RANDOM_STORES`; 0
/// gives every seed the program it had before part 3, for the store
/// paths' counts before and after).
let randomStorePercent = Int(ProcessInfo.processInfo.environment["KAJO_RANDOM_STORES"] ?? "") ?? 15

/// Part 3, step 2: the float steps' chance per step in percent
/// (`KAJO_RANDOM_FLOATS`; 0 gives every seed its program without them).
let randomFloatPercent = Int(ProcessInfo.processInfo.environment["KAJO_RANDOM_FLOATS"] ?? "") ?? 10

/// Inlined sends, part 2: the special steps' chance per step in percent
/// (`KAJO_RANDOM_SPECIALS`), in the special suite's programs only
/// (`NativeTest.jitSpecial`): `size` and `at:put:` on the task's Array (the
/// forms), `=` and `value` on it (special sends native code makes, to
/// `Object>>=` and `Object>>value`, which those programs define). Every
/// other suite's programs are the ones they had.
let randomSpecialPercent = Int(ProcessInfo.processInfo.environment["KAJO_RANDOM_SPECIALS"] ?? "") ?? 15

/// Generate the program for `seed`. Every task Array has 8 slots.
func randomProgram(_ seed: UInt64) -> RandomProgram {
    var rng = SeededRandom(seed)
    // Part 3 of the Release module, step 0 (review F2): the stores through
    // an accessor (`store_ivar`) and through a block that writes an outer
    // temp (`store_tv_slot`) come from a stream of their own, so every
    // seed's program keeps the steps it had and gains these between them.
    var stores = SeededRandom(seed ^ 0x5354_4F52_4553)
    // Part 3, step 2: float arithmetic and a float comparison (the
    // lowering's SmallFloat path beside a SmallFloat literal), from a
    // stream of their own too. The model computes the same IEEE operations.
    var floats = SeededRandom(seed ^ 0x464C_4F41_5453)
    // Inlined sends, part 2: the special steps, from a stream of their own,
    // in the special suite's programs only.
    var specials = SeededRandom(seed ^ 0x5350_4543_4941_4C53)
    let specialsOn = NativeTest.jitSpecial && randomSpecialPercent > 0
    // Calling C, part 3: the foreign steps, from a stream of their own, in
    // the calling-C suites' programs only (`RandomForeign.on`).
    var foreigns = SeededRandom(seed ^ 0x464F_5245_4947_4E43)
    let foreignOn = RandomForeign.on && randomForeignPercent > 0
    let k = 2 + rng.below(5)
    var objects: [[ModelValue]] = []
    var published: [Int?] = Array(repeating: nil, count: k)
    var answers: [Int64] = Array(repeating: 0, count: k)
    var labels = 0
    func label() -> String { labels += 1; return "L\(labels)" }

    // Signals go to the next task's Semaphore in a task's first half,
    // waits on its own in the second: every signal is issued without
    // depending on a wait, so no schedule deadlocks.
    var signalsTo = Array(repeating: 0, count: k)
    var halves: [(first: [String], second: [String])] = []
    var currents: [Int?] = Array(repeating: nil, count: k)
    // Module 8: the block methods each task's closures run, appended to its
    // method.
    var blocks: [[String]] = Array(repeating: [], count: k)

    func sumTree(_ o: Int) -> Int64 {
        objects[o].reduce(Int64(0)) { s, v in
            switch v {
            case .none: s
            case .int(let x): s &+ x
            case .object(let p): s &+ sumTree(p)
            }
        }
    }

    func ops(_ i: Int, _ n: Int, signals: Bool, waits: Int, acc: inout Int64) -> [String] {
        var out: [String] = []
        var waitsLeft = waits
        var current = currents[i]
        for _ in 0..<n {
            if foreignOn && foreigns.chance(randomForeignPercent) {
                let f = randomForeignStep(&foreigns)
                acc &+= f.add
                out += f.lines
            }
            if stores.chance(randomStorePercent) {
                // The value: an integer, the current object, or a new Array
                // (young, its holder made by the root or promoted).
                let v = Int64(stores.below(201) - 100)
                let kind = stores.below(3)
                let value: String, add: Int64
                switch (kind, current) {
                case (1, let c?): value = "push_temp 2"; add = sumTree(c)
                case (2, _): value = "push_lit @Array\n  push_int 8\n  send new: 1"; add = 0
                default: value = "push_int \(v)"; add = v
                }
                acc &+= add
                if stores.chance(50) {
                    // The task's cell, made by the root (another nursery, or
                    // old): ivar 0 or 1 through its accessor, read back.
                    let slot = stores.below(2)
                    out += ["push_nil", "push_int 14", "send globalAt: 1", "push_int \(i + 1)", "send at: 1", "store_temp 3",
                            "push_temp 3", value, "send \(slot == 0 ? "rset:" : "sset:") 1", "pop",
                            "push_temp 1", "push_nil", "push_temp 3", "send \(slot == 0 ? "rget" : "sget") 0", "send sum: 1", "add",
                            "store_temp 1", "push_nil", "store_temp 3"]
                } else {
                    // A temp vector a block writes, scavenged first a third of
                    // the time (so the holder may be old or a survivor).
                    let b = "b\(blocks[i].count)"
                    blocks[i].append("block \(b) args=1 copied=1 temps=0\n  push_temp 0\n  store_tv_slot 0 1\n  push_nil\n  block_return")
                    out += ["push_new_array 1", "store_temp 3"]
                    if stores.chance(33) { out += ["push_nil", "send scavenge 0", "pop"] }
                    out += ["push_temp 3", "push_closure \(b) 1", value, "value1", "pop",
                            "push_temp 1", "push_nil", "push_temp 3", "push_int 1", "send at: 1", "send sum: 1", "add",
                            "store_temp 1", "push_nil", "store_temp 3"]
                }
            }
            if floats.chance(randomFloatPercent) {
                let v = Int64(floats.below(201) - 100)
                let fs: [Double] = [0.25, 1.5, -2.75, 0.999, 3.0, -0.5]
                let f = fs[floats.below(fs.count)], g = fs[floats.below(fs.count)]
                if floats.chance(50) {
                    // acc += (v * f + g) truncated
                    acc &+= Int64(Double(v) * f + g)
                    out += ["push_temp 1", "push_int \(v)", "push_lit \(f)", "mul", "push_lit \(g)", "add", "send truncated 0", "add",
                            "store_temp 1"]
                } else {
                    // acc += 1 when v * f < g
                    let skip = label()
                    if Double(v) * f < g { acc &+= 1 }
                    out += ["push_int \(v)", "push_lit \(f)", "mul", "push_lit \(g)", "lt", "jump_if_false \(skip)",
                            "push_temp 1", "push_int 1", "add", "store_temp 1", "\(skip):"]
                }
            }
            if specialsOn && specials.chance(randomSpecialPercent), let c = current {
                switch specials.below(4) {
                case 0:  // acc += the Array's size (8), a special `size`
                    acc &+= 8
                    out += ["push_temp 1", "push_temp 2", "size", "add", "store_temp 1"]
                case 1:  // a special `at:put:` of an integer
                    let j = specials.below(8), v = Int64(specials.below(201) - 100)
                    objects[c][j] = .int(v)
                    out += ["push_temp 2", "push_int \(j + 1)", "push_int \(v)", "at_put", "pop"]
                case 2:  // acc += 1 when the Array = itself (Object>>=, sent)
                    let skip = label()
                    acc &+= 1
                    out += ["push_temp 2", "push_temp 2", "eq", "jump_if_false \(skip)", "push_temp 1", "push_int 1", "add",
                            "store_temp 1", "\(skip):"]
                default:  // acc += (the Array value) size (Object>>value, sent)
                    acc &+= 8
                    out += ["push_temp 1", "push_temp 2", "value", "size", "add", "store_temp 1"]
                }
            }
            if waitsLeft > 0 && rng.chance(25) {
                out += ["push_nil", "push_int 11", "send globalAt: 1", "push_int \(i + 1)", "send at: 1", "send wait 0", "pop"]
                waitsLeft -= 1
                continue
            }
            switch rng.below(15) {
            case 0, 1:  // allocate
                objects.append(Array(repeating: .none, count: 8))
                current = objects.count - 1
                out += ["push_lit @Array", "push_int 8", "send new: 1", "store_temp 2"]
            case 2, 3:  // store an integer
                guard let c = current else { continue }
                let j = rng.below(8), v = Int64(rng.below(201) - 100)
                objects[c][j] = .int(v)
                out += ["push_temp 2", "push_int \(j + 1)", "push_int \(v)", "send at:put: 2", "pop"]
            case 4:  // nest: a new Array holding the current one
                guard let c = current else { continue }
                let j = rng.below(8)
                objects.append(Array(repeating: .none, count: 8))
                let n = objects.count - 1
                objects[n][j] = .object(c)
                current = n
                out += ["push_lit @Array", "push_int 8", "send new: 1", "store_temp 3",
                        "push_temp 3", "push_int \(j + 1)", "push_temp 2", "send at:put: 2", "pop",
                        "push_temp 3", "store_temp 2", "push_nil", "store_temp 3"]
            case 5, 6:  // load (one or two levels)
                guard let c = current else { continue }
                let j = rng.below(8)
                switch objects[c][j] {
                case .int(let v):
                    acc &+= v
                    out += ["push_temp 1", "push_temp 2", "push_int \(j + 1)", "send at: 1", "add", "store_temp 1"]
                case .object(let o):
                    guard let k2 = (0..<8).first(where: { if case .int = objects[o][$0] { return true }; return false }),
                          case .int(let v) = objects[o][k2] else { continue }
                    acc &+= v
                    out += ["push_temp 1", "push_temp 2", "push_int \(j + 1)", "send at: 1", "push_int \(k2 + 1)",
                            "send at: 1", "add", "store_temp 1"]
                case .none: continue
                }
            case 7:  // drop
                current = nil
                out += ["push_nil", "store_temp 2"]
            case 8:
                out += ["push_nil", "send yield 0", "pop"]
            case 9:  // a loop of garbage: backward jumps poll
                let n = 1 + rng.below(30), top = label(), end = label()
                out += ["push_int 0", "store_temp 4", "\(top):", "push_temp 4", "push_int \(n)", "lt", "jump_if_false \(end)",
                        "push_lit @Array", "push_int 4", "send new: 1", "pop",
                        "push_temp 4", "push_int 1", "add", "store_temp 4", "jump \(top)", "\(end):"]
            case 10:  // publish through global 10
                guard let c = current else { continue }
                published[i] = c
                out += ["push_nil", "push_int 10", "send globalAt: 1", "push_int \(i + 1)", "push_temp 2", "send at:put: 2", "pop"]
            case 12:  // module 8: acc += [:x | x + v] value: w (a copied value)
                let v = Int64(rng.below(201) - 100), w = Int64(rng.below(201) - 100)
                acc &+= v &+ w
                let b = "b\(blocks[i].count)"
                blocks[i].append("block \(b) args=1 copied=1 temps=0\n  push_temp 0\n  push_temp 1\n  add\n  block_return")
                out += ["push_temp 1", "push_int \(v)", "push_closure \(b) 1", "push_int \(w)", "value1", "add", "store_temp 1"]
            case 11:  // module 10: a large Array (old at birth, a run of two blocks): an integer stored past
                      // the first block and read back, its size, and the current object stored in it and summed
                let n = 4096 + rng.below(4000), j = 4095 + rng.below(n - 4095), v = Int64(rng.below(201) - 100)
                acc &+= v &+ Int64(n)
                out += ["push_lit @Array", "push_lit \(n)", "send new: 1", "store_temp 3",
                        "push_temp 3", "push_lit \(j + 1)", "push_int \(v)", "send at:put: 2", "pop",
                        "push_temp 1", "push_temp 3", "push_lit \(j + 1)", "send at: 1", "add", "store_temp 1",
                        "push_temp 1", "push_temp 3", "size", "add", "store_temp 1"]
                if let c = current {
                    acc &+= sumTree(c)
                    out += ["push_temp 3", "push_lit \(n)", "push_temp 2", "send at:put: 2", "pop",
                            "push_temp 1", "push_nil", "push_temp 3", "push_lit \(n)", "send at: 1", "send sum: 1", "add",
                            "store_temp 1"]
                }
                out += ["push_nil", "store_temp 3"]
                // Large bytes: a ByteArray (past the header's count field in
                // the configurations whose heap can hold one, `longBytesSource`),
                // a byte stored past 2^24 - 8 and at its end, read back.
                let b = Int64(rng.below(256))
                acc &+= b
                out += ["push_temp 1", "push_nil", "push_lit \(b)", "send longBytes: 1", "add", "store_temp 1"]
            case 14:  // Symbol interning without a stop: a name of a small pool every task shares (interned
                      // by several workers at once, dropped, collected and interned again across cycles), or a
                      // name whose Symbol a literal holds; interned from a String and compared by identity with
                      // the same bytes interned again (or the literal): the model knows a Symbol by its bytes
                acc &+= 1
                if rng.chance(30) {
                    let name = "rs\(rng.below(4))"
                    out += ["push_temp 1", "push_nil", "push_lit '\(name)'", "send asSymbol 0", "push_lit #\(name)",
                            "send same:as: 2", "add", "store_temp 1"]
                } else {
                    let name = "rq\(rng.below(6))"
                    out += ["push_temp 1", "push_nil", "push_lit '\(name)'", "send asSymbol 0", "push_lit '\(name)'",
                            "send asSymbol 0", "send same:as: 2", "add", "store_temp 1"]
                }
            case 13:  // module 8: acc += nil nlr: v (a non-local return from a block two frames up)
                let v = Int64(rng.below(201) - 100)
                acc &+= v
                out += ["push_temp 1", "push_nil", "push_int \(v)", "send nlr: 1", "add", "store_temp 1"]
            default:
                guard signals else { continue }
                signalsTo[(i + 1) % k] += 1
                out += ["push_nil", "push_int 11", "send globalAt: 1", "push_int \((i + 1) % k + 1)", "send at: 1",
                        "send signal 0", "pop"]
            }
        }
        for _ in 0..<waitsLeft {
            out += ["push_nil", "push_int 11", "send globalAt: 1", "push_int \(i + 1)", "send at: 1", "send wait 0", "pop"]
        }
        currents[i] = current
        return out
    }

    for i in 0..<k {
        var acc: Int64 = 0
        let first = ops(i, 10 + rng.below(20), signals: true, waits: 0, acc: &acc)
        answers[i] = acc
        halves.append((first, []))
    }
    for i in 0..<k {
        var acc = answers[i]
        halves[i].second = ops(i, 5 + rng.below(20), signals: false, waits: signalsTo[i], acc: &acc)
        answers[i] = acc
    }

    let expected = answers.reduce(0, &+) &+ published.compactMap { $0 }.map(sumTree).reduce(0, &+)

    // t0 = arg, t1 = acc, t2 = current, t3 = scratch, t4 = loop counter
    var src = sumSource
    for i in 0..<k {
        src += "method UndefinedObject task\(i): temps=4\n  push_int 0\n  store_temp 1\n"
        // A scavenge between the halves (module 4): every program scavenges
        // while the other tasks run, whatever its nursery size.
        let scavenge = ["push_nil", "send scavenge 0", "pop"]
        src += (halves[i].first + scavenge + halves[i].second).map { $0.hasSuffix(":") ? $0 : "  \($0)" }.joined(separator: "\n")
        src += "\n  push_nil\n  push_int 12\n  send globalAt: 1\n  push_int \(i + 1)\n  push_temp 1\n  send at:put: 2\n  pop\n"
        src += "  push_temp 1\n  return_top\n"
        src += blocks[i].map { $0 + "\n" }.joined()
        src += "end\n"
    }
    // The root: shared Arrays (10 published, 11 Semaphores, 12 answers,
    // 13 exit Semaphores), fork every task, join, sum.
    var root = ["push_nil", "push_int 10", "push_lit @Array", "push_int \(k)", "send new: 1", "send globalAt:put: 2", "pop",
                "push_nil", "push_int 11", "push_lit @Array", "push_int \(k)", "send new: 1", "send globalAt:put: 2", "pop",
                "push_nil", "push_int 12", "push_lit @Array", "push_int \(k)", "send new: 1", "send globalAt:put: 2", "pop",
                "push_nil", "push_int 13", "push_lit @Array", "push_int \(k)", "send new: 1", "send globalAt:put: 2", "pop",
                "push_nil", "push_int 14", "push_lit @Array", "push_int \(k)", "send new: 1", "send globalAt:put: 2", "pop"]
    for i in 0..<k {
        root += ["push_nil", "push_int 14", "send globalAt: 1", "push_int \(i + 1)", "push_lit @RCell", "send basicNew 0",
                 "send at:put: 2", "pop"]
    }
    for i in 0..<k {
        root += ["push_nil", "push_int 11", "send globalAt: 1", "push_int \(i + 1)", "push_nil", "send newSemaphore 0",
                 "send at:put: 2", "pop",
                 "push_nil", "push_int 13", "send globalAt: 1", "push_int \(i + 1)", "push_nil", "send newSemaphore 0",
                 "send at:put: 2", "pop"]
    }
    for i in 0..<k {
        root += ["push_nil", "push_lit #task\(i):", "push_int \(i)", "push_nil", "push_false",
                 "push_nil", "push_int 13", "send globalAt: 1", "push_int \(i + 1)", "send at: 1",
                 "send fork:with:priority:main:exit: 5", "pop"]
    }
    for i in 0..<k {
        root += ["push_nil", "push_int 13", "send globalAt: 1", "push_int \(i + 1)", "send at: 1", "send wait 0", "pop"]
    }
    root += ["push_int 0", "store_temp 0"]
    for i in 0..<k {
        root += ["push_temp 0", "push_nil", "push_int 12", "send globalAt: 1", "push_int \(i + 1)", "send at: 1", "add",
                 "store_temp 0",
                 "push_temp 0", "push_nil", "push_nil", "push_int 10", "send globalAt: 1", "push_int \(i + 1)", "send at: 1",
                 "send sum: 1", "add", "store_temp 0"]
    }
    root += ["push_temp 0", "return_top"]
    src += "method UndefinedObject root temps=1\n" + root.map { "  \($0)" }.joined(separator: "\n") + "\nend\n"
    if foreignOn { src += randomForeignSource }
    if specialsOn {
        src += "method Object = temps=0\n  push_self\n  push_temp 0\n  identical\n  return_top\nend\n"
        src += "method Object value temps=0\n  push_self\n  return_top\nend\n"
    }
    return RandomProgram(seed: seed, source: src, expected: expected, tasks: k,
                         answers: answers, published: published.map { $0.map(sumTree) })
}

/// `nil sum: x`: x itself for a SmallInteger, 0 for nil, the sum over the
/// 8 slots of an Array. Module 8: `nil nlr: v` answers v by a non-local
/// return from a block evaluated by `apply:`.
private let sumSource = """
method SmallFloat truncated temps=0 prim=70
end
class RCell Object 2
method RCell rset: temps=0
  push_temp 0
  store_ivar 0
  push_self
  return_top
end
method RCell sset: temps=0
  push_temp 0
  store_ivar 1
  push_self
  return_top
end
method RCell rget temps=0
  push_ivar 0
  return_top
end
method RCell sget temps=0
  push_ivar 1
  return_top
end
method String asSymbol temps=0 prim=129
  push_lit @Array
  push_int 1
  send new: 1
  return_top
end
method UndefinedObject same:as: temps=0
  push_temp 0
  push_temp 1
  identical
  jump_if_false no
  push_int 1
  return_top
no:
  push_int 0
  return_top
end
method UndefinedObject nlr: temps=0
  push_nil
  push_temp 0
  push_closure ret 1
  send apply: 1
  pop
  push_int -99
  return_top
block ret args=0 copied=1 temps=0
  push_temp 0
  nonlocal_return
end
method UndefinedObject apply: temps=0
  push_temp 0
  value
  return_top
end
method UndefinedObject sum: temps=2
  push_temp 0
  push_nil
  identical
  jump_if_false notNil
  push_int 0
  return_top
notNil:
  push_temp 0
  send class 0
  push_lit @SmallInteger
  identical
  jump_if_false array
  push_temp 0
  return_top
array:
  push_int 0
  store_temp 2
  push_int 1
  store_temp 1
loop:
  push_temp 1
  push_int 8
  le
  jump_if_false done
  push_temp 2
  push_nil
  push_temp 0
  push_temp 1
  send at: 1
  send sum: 1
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

"""

/// The configurations every seed runs under. Module 3's seven run with the
/// default nursery (4 MiB per worker, N = 2); module 4 adds the oracle
/// without a nursery, tiny nurseries (one worker, every verifier), tiny
/// nurseries that promote everything (eight workers), and a scavenge before
/// every young allocation (eight workers). Module 5 adds a marking cycle at
/// every scavenge (four workers, tiny nurseries, a marker thread, every
/// verifier) and the same with the barrier's flag never cleared, and
/// perturbation reaches the marker. Module 6 adds relocation of every live
/// snapshot block in every such cycle (four workers, tiny nurseries,
/// perturbation reaching the relocator between objects and inside copies).
/// Every answer is the model's, which is also the no-nursery oracle's.
enum RandomConfig: String, CaseIterable, CustomTestStringConvertible {
    case oneWorker, eightWorkers, collectEveryAllocation, tinyEntryChunks, stopEveryPoll, preemptEveryPoll, perturbed
    case noNursery, tinyNurseries, promoteAll, scavengeEveryAllocation
    case cycleEveryScavenge, markingAlwaysOn
    case relocateEveryLiveBlock
    /// Module 7: the stop-the-world scavenge (the oracle; every other
    /// configuration runs the default offload policy), the background
    /// workers' collections of their own nurseries with no main task, the
    /// offload policy with even tasks on the main worker (driven by the test
    /// thread's turns), and a round at every poll; tiny nurseries,
    /// perturbation, the young verifier after every collection.
    case stwScavenge, backgroundCollection, offloadCollection, roundEveryPoll
    /// The promotion reserve's fallback (docs/modules/reserve-and-depth.md):
    /// a heap one block larger than the image, no promotion reserve, no
    /// concurrent marking (only full collections free old space), tiny
    /// nurseries; the stop-the-world scavenge keeps what finds no block,
    /// and a background worker's collection of its own nursery is refused
    /// its promotion room and stops the world for that scavenge.
    case exhaustedReserve, exhaustedReserveOffload
    /// Collectors review, finding 4: the young stress flag `barrierAlwaysOn`
    /// (every store takes the young deletion barrier's slow path) with a
    /// marking cycle at every scavenge, the background workers' young
    /// collections, tiny
    /// nurseries; the stop verifier checks the shared barrier word at every
    /// stop, and the slow path must still be taken.
    case youngBarrierAlwaysOn
    /// Interpreter speed: the programs made without the fusion peephole
    /// (every other configuration runs them fused), eight workers: the
    /// plain bytecodes keep their own runs against the same model.
    case plainBytecodes
    /// Allocation stalls (docs/modules/allocation-stalls.md, part 5): a
    /// heap a few blocks past what the programs keep, tiny nurseries, the
    /// marker thread 16 times slower (`markerSlowdown`), four workers: the
    /// background workers stall for the collector; the stalls over the
    /// configuration's seeds must be above 0 and no fallback unjustified.
    case slowedMarker

    var testDescription: String { rawValue }

    var workers: Int {
        switch self {
        case .oneWorker, .tinyNurseries: 1
        case .cycleEveryScavenge, .markingAlwaysOn, .relocateEveryLiveBlock: 4
        case .backgroundCollection, .offloadCollection, .roundEveryPoll: 4
        case .exhaustedReserve, .exhaustedReserveOffload, .youngBarrierAlwaysOn, .slowedMarker: 4
        default: 8
        }
    }

    /// Large bytes: the configurations whose random programs make byte
    /// objects past the header's count field (16 MiB + 1003 bytes) in their
    /// large-object step, with a heap of 128 MiB to hold a few at once: one
    /// and eight workers (the ordinary paths), a cycle at every scavenge
    /// (marking and the lazy sweep over them) and the background workers'
    /// young collections (module 7 beside them). The others keep the step's ByteArray at 4100
    /// bytes: their heaps (8 MiB, or the exhausted reserve's few blocks)
    /// cannot hold one, and the stress modes (a collection at every
    /// allocation, a stop at every poll) would spend their time zeroing.
    var longBytes: Bool { [.oneWorker, .eightWorkers, .cycleEveryScavenge, .backgroundCollection].contains(self) }

    func runtime(_ p: RandomProgram, native: Bool = false) throws -> Runtime {
        let verify = [.oneWorker, .eightWorkers, .perturbed, .noNursery, .tinyNurseries, .promoteAll,
                      .cycleEveryScavenge, .markingAlwaysOn, .relocateEveryLiveBlock,
                      .stwScavenge, .backgroundCollection, .offloadCollection, .roundEveryPoll,
                      .exhaustedReserve, .exhaustedReserveOffload, .youngBarrierAlwaysOn, .slowedMarker].contains(self)
        let source = (self == .offloadCollection ? mainTasks(p.source) : p.source) + longBytesSource(long: longBytes)
        var stress: StressFlags = []
        if self == .collectEveryAllocation { stress = .collectAtEveryAllocation }
        if self == .tinyEntryChunks { stress = .tinyEntryChunks }
        var switches = TestSwitches()
        switches.noFusion = self == .plainBytecodes
        let exhausted = self == .exhaustedReserve || self == .exhaustedReserveOffload
        let heapBlocks = exhausted ? exhaustedHeap(tasks: p.tasks)
            : self == .slowedMarker ? slowedHeapBlocks + 2 * p.tasks : longBytes ? 4096 : 256
        return try Runtime(source, background: workers, heapBlocks: heapBlocks,
                           reserveBlocks: exhausted ? 0 : nil, stress: stress, verify: verify ? .all : .stops,
                           configure: { c in
                               // Symbol interning without a stop: the
                               // symbol-table verifier at every stop that
                               // follows inserts.
                               c.verifySymbols = true
                               // Calling C, part 3: the engine in Swift and
                               // its library (`RandomForeignPrograms.swift`).
                               if RandomForeign.on {
                                   c.foreign = ForeignConfig(engine: randomForeignEngine, libraries: ["rp": randomForeignLibrary])
                               }
                               // The native tier's core, part 2: late binding,
                               // the publisher thread with no pause between two.
                               if native && NativeTest.lateBinding {
                                   c.nativeBindLate = true
                                   c.nativePublishIntervalUs = 0
                               }
                               // Programs allocate tens of KiB: 512 KiB
                               // nurseries keep the promotion reserve (and
                               // with it each full collection's block walk)
                               // small.
                               c.nursery.bytes = 512 << 10
                               // Part 2c: the compile thread compiles every
                               // method while the program runs.
                               if native && NativeTest.jit, let jit = try? NativeTest.jitConfig(mode: NativeTest.jitMode, ticks: NativeTest.hot ? 1 : 64,
                                                                                                 calls: NativeTest.hot ? 2 : 256,
                                                                                                 inline: NativeTest.jitInline,
                                                                                                 specialForms: NativeTest.jitSpecial,
                                                                                                 specialSends: NativeTest.jitSpecial,
                                                                                                 primForms: NativeTest.jitPart3,
                                                                                                 execForms: NativeTest.jitPart3,
                                                                                                 blocksWithMethod: NativeTest.jitPart3,
                                                                                                 allocForms: NativeTest.jitPart4,
                                                                                                 allocPrims: NativeTest.jitPart4) {
                                   c.nativeJit = jit
                               }
                               switch self {
                               case .stopEveryPoll: c.stress = .stopEveryPoll
                               case .preemptEveryPoll: c.stress = .preemptEveryPoll
                               case .perturbed: c.perturb = Perturbation(seed: p.seed, probability: 0.02, maxSleepUs: 30)
                               case .noNursery: c.nursery.bytes = 0
                               case .tinyNurseries, .promoteAll, .cycleEveryScavenge, .markingAlwaysOn, .relocateEveryLiveBlock:
                                   // Smaller than `tinyNurseries`: these programs
                                   // allocate tens of KiB in all.
                                   c.nursery.bytes = 24 << 10
                                   c.nursery.survivorBytes = 2 << 10
                                   if self == .promoteAll { c.nursery.stress = .promoteAll }
                                   if self == .cycleEveryScavenge { c.marking.stress = .cycleAtEveryScavenge }
                                   if self == .relocateEveryLiveBlock {
                                       c.marking.stress = .cycleAtEveryScavenge
                                       c.relocation.stress = [.relocateEveryLiveBlock, .relocateAtEveryCycle]
                                       c.relocation.cap = 1
                                       c.perturb = Perturbation(seed: p.seed, probability: 0.02, maxSleepUs: 30)
                                   }
                                   if self == .markingAlwaysOn {
                                       c.marking.stress = [.cycleAtEveryScavenge, .markingAlwaysOn]
                                       c.perturb = Perturbation(seed: p.seed, probability: 0.02, maxSleepUs: 30)
                                   }
                               case .scavengeEveryAllocation: c.nursery.stress = .scavengeAtEveryAllocation
                               case .stwScavenge: c.young.mode = .stw
                               case .backgroundCollection, .offloadCollection, .roundEveryPoll:
                                   c.nursery.bytes = 24 << 10
                                   c.nursery.survivorBytes = 2 << 10
                                   c.young.mode = .offload
                                   c.young.verify = true
                                   if self == .roundEveryPoll { c.young.stress = .roundAtEveryPoll }
                                   c.perturb = Perturbation(seed: p.seed, probability: 0.02, maxSleepUs: 30)
                               case .exhaustedReserve, .exhaustedReserveOffload:
                                   c.nursery.bytes = 24 << 10
                                   c.nursery.survivorBytes = 2 << 10
                                   c.nursery.testSwitches.promotionReserveBlocks = 0
                                   c.nursery.stress = .promoteAll
                                   c.marking.enabled = false
                                   c.young.mode = self == .exhaustedReserve ? .stw : .offload
                                   c.young.verify = true
                               case .slowedMarker:
                                   c.nursery.bytes = 24 << 10
                                   c.nursery.survivorBytes = 2 << 10
                                   c.marking.testSwitches.markerSlowdown = 16
                               case .youngBarrierAlwaysOn:
                                   c.nursery.bytes = 24 << 10
                                   c.nursery.survivorBytes = 2 << 10
                                   c.young.mode = .offload
                                   c.young.verify = true
                                   c.young.stress = .barrierAlwaysOn
                                   c.marking.stress = .cycleAtEveryScavenge
                                   c.perturb = Perturbation(seed: p.seed, probability: 0.02, maxSleepUs: 30)
                               default: break
                               }
                           }, switches: switches, after: { img in
                               // Module 8's image ends in a block with pinned
                               // classes and symbols, which no relocation moves:
                               // fill it (and part of the next, as garbage) so
                               // promotions land in blocks a cycle can evacuate.
                               guard self == .relocateEveryLiveBlock else { return }
                               for _ in 0..<80 {
                                   _ = img.om.allocate(img.context, classIndex: WellKnown.array, slots: 62,
                                                       fill: img.nilObject, extraRoots: [])
                               }
                           }, native: native && !NativeTest.lateBinding && !NativeTest.jit,
                           units: native && NativeTest.jit ? { img in [try NativeTest.jitUnit0(for: img)] }
                                : native && NativeTest.lateBinding ? { img in
                               // The native tier's core, part 2: three units,
                               // every group bound late by the publisher
                               // thread while the program runs. Part 3, with the
                               // method-replacing step: the program's helpers in
                               // units 1 and 2, each lowered three times (the
                               // step's retirements take the later ones).
                               NativeTest.replacing
                                   ? try NativeTest.units(for: img, units: 3, generations: 3, assignKey: "random",
                                                          assign: randomUnitOf)
                                   : try NativeTest.units(for: img, units: 3)
                           } : nil)
    }
}

/// Large bytes: `nil longBytes: v` makes a ByteArray of L bytes (16 MiB +
/// 1003, past the header's count field, when `long`; 4100 otherwise),
/// stores v at its end and at byte M (2^24 - 8 + 2 when long, past the
/// count field's sentinel), and answers (b at: L) + (b at: M) - v + (b
/// basicSize - L): v.
func longBytesSource(long: Bool) -> String {
    let L = long ? Int(Header.longBytesFrom) + 1003 : 4100
    let M = long ? Int(Header.longBytesFrom) + 2 : 4000
    return """
    method Object lbSize temps=0 prim=95
      push_nil
      return_top
    end
    method UndefinedObject longBytes: temps=1
      push_lit @ByteArray
      push_lit \(L)
      send new: 1
      store_temp 1
      push_temp 1
      push_lit \(L)
      push_temp 0
      send at:put: 2
      pop
      push_temp 1
      push_lit \(M)
      push_temp 0
      send at:put: 2
      pop
      push_temp 1
      push_lit \(L)
      send at: 1
      push_temp 1
      push_lit \(M)
      send at: 1
      add
      push_temp 0
      sub
      push_temp 1
      send lbSize 0
      push_lit \(L)
      sub
      add
      return_top
    end

    """
}

/// The exhausted-reserve configurations' whole heap for a program of `k`
/// tasks: its live data fits however it lies, its garbage does not. Each
/// task may hold a large Array (a run of two blocks) at once, a run never
/// moves, and a request needs two free blocks side by side. At worst `k` - 1
/// runs lie with one free block in each of the `k` gaps about them, beside
/// the image's block and the block a compaction slides the small objects
/// into: 3`k` blocks and no run. (It was 2`k` + 5, at or under that from
/// five tasks on: a task's `new:` failed, the task ended with that error
/// before it stored its answer, and the root added nil, once in a soak;
/// docs/modules/soak-wrong-answer.md.) One block more is the least that
/// always has a run; the second is for small objects past one block.
func exhaustedHeap(tasks k: Int) -> Int {
    3 * k + exhaustedHeapBlocks
}
let exhaustedHeapBlocks = Int(ProcessInfo.processInfo.environment["KAJO_EXHAUSTED_BLOCKS"] ?? "") ?? 2

/// The slowed-marker configuration's heap: what the programs keep and a
/// little garbage, so old space reaches its soft limit and workers stall.
let slowedHeapBlocks = Int(ProcessInfo.processInfo.environment["KAJO_SLOWED_BLOCKS"] ?? "") ?? 8

/// Even tasks forked with main affinity (`offloadCollection`): the main
/// worker's nursery is the offloaded one.
func mainTasks(_ source: String) -> String {
    var lines = source.components(separatedBy: "\n")
    var i = 0
    while i + 4 < lines.count {
        let t = lines[i].trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("push_lit #task"), let n = Int(t.dropFirst("push_lit #task".count).dropLast()), n % 2 == 0,
           lines[i + 3].trimmingCharacters(in: .whitespaces) == "push_false" {
            lines[i + 3] = lines[i + 3].replacingOccurrences(of: "push_false", with: "push_true")
        }
        i += 1
    }
    return lines.joined(separator: "\n")
}

/// Scavenges seen by the current tiny-nursery configuration's seeds.
final class ScavengeTally: @unchecked Sendable {
    private let lock = NSLock()
    private var n: [String: UInt64] = [:]
    func add(_ c: RandomConfig, _ v: UInt64) { lock.lock(); n[c.rawValue, default: 0] += v; lock.unlock() }
    func take(_ c: RandomConfig) -> UInt64 { lock.lock(); defer { n[c.rawValue] = 0; lock.unlock() }; return n[c.rawValue] ?? 0 }
    /// The sum so far, kept (the exhausted reserve's edge, below).
    func peek(_ c: RandomConfig) -> UInt64 { lock.lock(); defer { lock.unlock() }; return n[c.rawValue] ?? 0 }
}
let randomScavenges = ScavengeTally()
/// Gate reliability (docs/modules/gate-reliability.md, fault C): the native
/// engine's tally, apart from the interpreter's. Both tests run side by side
/// in the random shard, and with one tally keyed by the configuration the
/// first to end emptied the other's sum: the native's slowedMarker read 0 in
/// one loaded sanitizer run in four while its seeds stalled.
let randomScavengesNative = ScavengeTally()

/// Run one program under one configuration: its answer, or nil after
/// recording why not.
@discardableResult
func runRandom(_ p: RandomProgram, _ config: RandomConfig, native: Bool = false) throws -> Int64? {
    let rt = try config.runtime(p, native: native)
    let tally = native ? (NativeTest.hot ? (NativeTest.jitPart4 ? randomScavengesPart4 : NativeTest.jitPart3 ? randomScavengesPart3 : NativeTest.jitSpecial ? randomScavengesSpecial : NativeTest.jitInline ? (NativeTest.replacing ? randomScavengesInlineReplacing : randomScavengesInline)
                                            : NativeTest.replacing ? randomScavengesHotReplacing : randomScavengesHot)
                          : NativeTest.jit ? (NativeTest.replacing ? randomScavengesJitReplacing : randomScavengesJit)
                          : NativeTest.lateBinding ? (NativeTest.replacing ? (NativeTest.dependencies ? randomScavengesDeps : randomScavengesReplacing)
                                                      : randomScavengesLate) : randomScavengesNative)
        : randomScavenges
    // Part 2c: the programs end in a few milliseconds, the compile thread
    // lowers the image's methods in a hundred or more: on even seeds the
    // program starts once every request of the bind has ended (its code
    // published), so compiled code runs; on odd seeds it starts at once,
    // so groups are published while it runs.
    if native && NativeTest.jit && p.seed % 2 == 0 {
        if !eventually(underThreadSanitizer ? 600 : 120, margin: "random.jit.published") { rt.vm.nativeRequestSlotsLive == 0 } {
            Issue.record("seed \(p.seed) \(config): the compile thread did not take every request")
        }
    }
    // Part 3a: under `--jit hot` the program runs once to warm (its workers
    // ask for what they spend their time in; the root makes its globals
    // anew, so a second run answers the same), the compile thread ends every
    // request, and the program runs again with that code published: entries
    // at a send and native code in the run that is checked.
    if native && NativeTest.hot {
        let warm = rt.spawn("root")
        if config == .offloadCollection {
            // Inlined sends, part 4: the main tasks need main turns in the
            // warm run too (no hot suite ran this configuration before; its
            // warm run waited for main tasks no turn ran).
            let end = now() + UInt64((underThreadSanitizer ? 600.0 : 120.0) * 1e9)
            while rt.vm.liveProcessCount > 0 && now() < end {
                if rt.vm.runMain(budgetNs: 2_000_000).slices == 0 { usleep(200) }
            }
        }
        guard rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "random.hot.warm") else {
            Issue.record("seed \(p.seed) \(config): the warm run did not finish")
            rt.vm.terminateAll()
            rt.waitAllTerminated(margin: "random.hot.warm.afterFailure")
            rt.stop()
            return nil
        }
        if let e = rt.vm.error(of: warm) { Issue.record("seed \(p.seed) \(config) warm run: \(e)") }
        if !eventually(underThreadSanitizer ? 600 : 120, margin: "random.hot.drained", { rt.vm.nativeRequestSlotsLive == 0 }) {
            Issue.record("seed \(p.seed) \(config): the compile thread did not end the warm run's requests")
        }
    }
    // Inlined sends, part 1a: the tasks and the root name the helpers as
    // dependencies (declared before the publisher reaches them, or the
    // declaration is never used: counted, `nativeDepGroups`).
    var declared = 0
    if native && NativeTest.lateBinding && NativeTest.replacing && NativeTest.dependencies {
        let helpers = randomHelpers.compactMap { h in rt.image.symbol(h).flatMap { rt.image.lookup(classIndexOf(rt.image.om, rt.image.nilObject.raw), $0) } }
        for name in ["root"] + (0..<p.tasks).map({ "task\($0):" }) + (0..<p.tasks).map({ "task\($0)" }) {
            guard let s = rt.image.symbol(name), let m = rt.image.lookup(classIndexOf(rt.image.om, rt.image.nilObject.raw), s) else { continue }
            rt.vm.declareNativeDependencies(m, helpers)
            declared += 1
        }
    }
    let root = rt.spawn("root")
    // The native tier's core, part 3: the method-replacing step, bound late:
    // while the program runs, a thread replaces its methods by copies (the
    // install's requests) and now and then collects (their deaths, the
    // units' retirements, the ranges' reuse).
    // Inlined sends, part 1a: with dependencies, the replacing step's first
    // round waits until every declaration was used (published or dropped),
    // or the run ended: a round before the publications kills the helpers
    // first and every dependent publication is dropped (all 50 of the
    // first run's).
    let depsUsed: (() -> Bool)? = declared == 0 ? nil : {
        let v = rt.vm.counters
        return v[.nativeDepGroups] + v[.nativeDepPublishDropped] >= UInt64(declared)
    }
    let replacer = native && (NativeTest.lateBinding || NativeTest.jit) && NativeTest.replacing ? RandomReplacer(rt, p, waitFor: depsUsed) : nil
    if config == .offloadCollection {
        // The shell's part: main turns until everything has terminated.
        let end = now() + UInt64((underThreadSanitizer ? 600.0 : 120.0) * 1e9)
        while rt.vm.liveProcessCount > 0 && now() < end {
            if rt.vm.runMain(budgetNs: 2_000_000).slices == 0 { usleep(200) }
        }
    }
    let wait0 = now()
    defer {
        if config == .slowedMarker {
            print("stall-diag random slowedMarker seed=\(p.seed) s=\(String(format: "%.1f", Double(now() &- wait0) / 1e9))")
        }
    }
    guard rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "random.\(config)") else {
        Issue.record("seed \(p.seed) \(config): did not finish (stops \(rt.vm.counters.stops), scavenges \(rt.vm.nurseryCounters.scavenges), collections \(rt.image.om.counters.collections))")
        rt.vm.terminateAll()
        rt.waitAllTerminated(margin: "random.\(config).afterFailure")
        replacer?.finish(config)
        rt.stop()
        return nil
    }
    // The replacing step ends (its thread joined) before anything reads
    // the run or checks the heap.
    replacer?.finish(config)
    if ProcessInfo.processInfo.environment["KAJO_RANDOM_STOPS"] != nil {
        print("seed \(p.seed) \(config): stops \(rt.vm.counters.stops)")
    }
    let v = rt.vm.result(of: root)
    let rootError = rt.vm.error(of: root)
    if let e = rootError { Issue.record("seed \(p.seed) \(config): \(e)") }
    // The soak answered nil once (docs/modules/soak-wrong-answer.md): what
    // the VM holds, beside the model, while it is still there.
    if rootError != nil || !v.isSmallInteger || v.smallIntegerValue != p.expected {
        print(randomFailureReport(rt, p, root: root).map { "\($0) config=\(config) native=\(native)" }.joined(separator: "\n"))
    }
    if native {
        // AOT 1: the native engine bound every method and ran them; under
        // a subset (AOT 2, KAJO_AOT_OPTIONS) the rest run interpreted beside
        // them and are unbound by no match, never refused.
        let r = rt.vm.nativeReport
        let n = rt.vm.nativeCounters
        if NativeTest.jit {
            // Part 2c: every method a request of the compile thread's, the
            // program may end before it published any (counted over the
            // seeds); no publication took a stop and the verifier saw
            // nothing.
            let v = rt.vm.counters
            // Part 3a: `--jit hot` asks for nothing at the bind.
            #expect(r?.refused == nil && ((r?.requests ?? 0) > 0) != NativeTest.hot, "seed \(p.seed) \(config): \(String(describing: r))")
            #expect(v[.nativePublicationStops] == 0 && v[.nativeVerifierFailures] == 0,
                    "seed \(p.seed) \(config): \(v[.nativeVerifierFailures] > 0 ? rt.vm.nativeVerifierMessages.joined(separator: " | ") : "")")
            (NativeTest.hot ? (NativeTest.jitPart4 ? randomPart4 : NativeTest.jitPart3 ? randomPart3 : NativeTest.jitSpecial ? randomSpecial : NativeTest.jitInline ? (NativeTest.replacing ? randomInlineReplacing : randomInline)
                               : NativeTest.replacing ? randomHotReplacing : randomHot)
                : NativeTest.replacing ? randomJitReplacing : randomJit).add(config, published: v[.nativeGroupsPublished],
                                                                             whileRunning: v[.nativePublishedWhileRunning],
                                                                             cross: v[.nativeJitBatches])
            if NativeTest.hot && NativeTest.jitPart4 {
                randomPart4Counts.add(config, rt.vm.nativeJitWorkerCounters)
                randomPart4Words.add(config, rt.vm.nativePart4Words)
            } else if NativeTest.hot && NativeTest.jitPart3 {
                randomPart3Counts.add(config, rt.vm.nativeJitWorkerCounters)
                randomPart3Words.add(config, rt.vm.nativePart3Words, blocksAdded: UInt64(rt.vm.nativeJitRecord?.blocksAdded ?? 0))
            } else if NativeTest.hot && NativeTest.jitSpecial {
                randomSpecialCounts.add(config, rt.vm.nativeJitWorkerCounters)
                randomSpecialWords.add(config, rt.vm.nativeInlined, sites: UInt64(rt.vm.nativeJitRecord?.inlineSites ?? 0),
                                       unbound: v[.nativeDepUnboundDeath] &+ v[.nativeDepUnboundForward])
                randomSpecialForms.add(config, rt.vm.nativeSpecialWords)
            } else if NativeTest.hot && NativeTest.jitInline {
                (NativeTest.replacing ? randomInlineReplacingCounts : randomInlineCounts).add(config, rt.vm.nativeJitWorkerCounters)
                (NativeTest.replacing ? randomInlineReplacingWords : randomInlineWords).add(config, rt.vm.nativeInlined,
                                                                                          sites: UInt64(rt.vm.nativeJitRecord?.inlineSites ?? 0),
                                                                                          unbound: v[.nativeDepUnboundDeath] &+ v[.nativeDepUnboundForward])
            } else if NativeTest.hot { (NativeTest.replacing ? randomHotReplacingCounts : randomHotCounts).add(config, rt.vm.nativeJitWorkerCounters) }
        } else if NativeTest.lateBinding {
            // Late: every match a request, the program may end before the
            // publisher has bound any (counted over the seeds instead); no
            // publication took a stop and the verifier saw nothing.
            let all = (r?.requests ?? 0) + (r?.unboundNoMatch ?? 0) == r?.methods
            #expect(r?.refused == nil && all && (r?.requests ?? 0) > 0, "seed \(p.seed) \(config): \(String(describing: r))")
            let v = rt.vm.counters
            #expect(v[.nativePublicationStops] == 0 && v[.nativeVerifierFailures] == 0,
                    "seed \(p.seed) \(config): \(v[.nativeVerifierFailures] > 0 ? rt.vm.nativeVerifierMessages.joined(separator: " | ") : "")")
            (NativeTest.replacing ? (NativeTest.dependencies ? randomDepsLate : randomReplacingLate) : randomLate).add(config, published: v[.nativeGroupsPublished],
                                                                           whileRunning: v[.nativePublishedWhileRunning],
                                                                           cross: rt.vm.nativeCrossUnitReturns)
        } else {
            let all = NativeTest.options.subset == nil ? r?.bound == r?.methods : (r?.bound ?? 0) + (r?.unboundNoMatch ?? 0) == r?.methods
            #expect(r?.refused == nil && all && (r?.bound ?? 0) > 0, "seed \(p.seed) \(config): \(String(describing: r))")
            #expect(n.entries > 0 && n.nativeSends > 0, "seed \(p.seed) \(config): \(n)")
        }
        (NativeTest.hot ? (NativeTest.jitPart4 ? randomPart4Native : NativeTest.jitPart3 ? randomPart3Native : NativeTest.jitSpecial ? randomSpecialNative : NativeTest.jitInline ? (NativeTest.replacing ? randomInlineReplacingNative : randomInlineNative)
                           : NativeTest.replacing ? randomHotReplacingNative : randomHotNative)
            : NativeTest.jit ? (NativeTest.replacing ? randomJitReplacingNative : randomJitNative)
            : NativeTest.lateBinding ? (NativeTest.replacing ? (NativeTest.dependencies ? randomDepsNative : randomReplacingNative) : randomLateNative)
            : randomNative).add(config, n)
        if NativeTest.lateBinding && NativeTest.replacing && NativeTest.dependencies {
            let v = rt.vm.counters
            randomDepsCounts.add(config, [v[.nativeDepGroups], v[.nativeDepUnboundDeath], v[.nativeDepUnboundForward],
                                          v[.nativeDepPublishDropped], rt.vm.nativePollCounters.leftAfterStop, 0, 0])
        }
        randomHelper.add(HelperTally.key(config), rt.vm.goOnCounters)
    }
    // Module 10: a verifier's report names its seed (an answer can be right
    // while a verifier saw a missed object).
    if rt.image.om.counters.verifierFailures > 0 {
        Issue.record("seed \(p.seed) \(config): \(rt.image.om.verifierReports.prefix(2))")
    }
    // the stress really happened
    let c = rt.vm.counters
    // (Part 3a: under `--jit hot` the program ran twice, its warm run first.)
    #expect(c.forks == UInt64(p.tasks + 1) * (native && NativeTest.hot ? 2 : 1) && c.processErrors == 0)
    // The stop verifiers (every stop's parked count, the barrier word).
    #expect(c.stopVerifierFailures == 0, "seed \(p.seed) \(config)")
    switch config {
    case .stopEveryPoll: #expect(c.stops > 10)
    case .preemptEveryPoll: #expect(c.preemptions > 10)
    case .collectEveryAllocation: #expect(rt.image.om.counters.stressCollections > 10)
    case .noNursery: #expect(!rt.vm.hasNursery)
    case .tinyNurseries, .promoteAll:
        // Module 7: the `scavenge` primitive collects the caller's nursery
        // without stopping the world.
        let yc = rt.vm.youngCounters
        tally.add(config, rt.vm.nurseryCounters.scavenges + yc.collectionsLocal + yc.collectionsOffloaded)
    case .cycleEveryScavenge, .markingAlwaysOn:
        // Cycles started: under ThreadSanitizer with busy loops the
        // utility-QoS marker of ten small programs may finish none (module
        // 7's loaded sanitizer run); the verifier checks every final mark
        // that does run.
        tally.add(config, rt.vm.markingCounters.cycles)
        #expect(rt.vm.markingCounters.missed == 0)
    case .relocateEveryLiveBlock:
        // A selection needs a cycle's final mark, and ten small programs
        // under ThreadSanitizer can end before the utility-QoS marker
        // finishes the cycle their last scavenge started (708e994's gate
        // run): let every cycle started finish before the runtime stops,
        // so each seed's work reaches its selection. A bounded wait on
        // work done, not a time assertion. The counters are read in a stop,
        // so the poll is slow (a host polling every 0.5 ms starves the
        // marker it waits for).
        let started = rt.vm.markingCounters.cycles
        let end = now() + UInt64((underThreadSanitizer ? 600.0 : 120.0) * 1e9)
        while now() < end {
            let m = rt.vm.markingCounters
            if m.cyclesCompleted &+ m.aborts >= started { break }
            usleep(20_000)
        }
        let r = rt.vm.relocationCounters
        if ProcessInfo.processInfo.environment["KAJO_RELOC_DEBUG"] != nil {
            print("RELOC seed \(p.seed) cycles \(rt.vm.markingCounters.cycles) planned \(r.cyclesPlanned) selected \(r.blocksSelected) candidates \(r.candidates) moved \(r.objectsMoved) pinned \(r.skippedPinned) aborted \(r.passesAborted)")
        }
        // Blocks selected and evacuated (every live block of each cycle's
        // snapshot): module 8's image is larger and pinned, so in some runs
        // of 100 seeds every selected block held only pinned image objects
        // and nothing moved (KAJO_RELOC_DEBUG prints both).
        tally.add(config, r.blocksSelected)
        #expect(rt.vm.markingCounters.missed == 0 && r.parksWhileRelocating == 0 && r.verifierFailures == 0)
    case .scavengeEveryAllocation: #expect(rt.vm.nurseryCounters.scavenges > 10)
    case .stwScavenge: #expect(!rt.vm.hasYoungCollection)
    case .exhaustedReserve, .exhaustedReserveOffload:
        tally.add(config, rt.vm.nurseryCounters.exhaustedScavenges)
        // What a stop inside a primitive does not see (docs/modules/
        // primitive-stops.md, item 4): each seed's counts. `exhausted` is
        // the scavenges whose promotion found no block and kept objects in
        // place (only a stop-the-world scavenge counts one); `scavenges`
        // every stop-the-world scavenge; the young collections local and
        // offloaded; the full collections run; old space's blocks in use.
        let nc = rt.vm.nurseryCounters, yc = rt.vm.youngCounters
        print("random-exhausted config=\(config) native=\(native) seed=\(p.seed) tasks=\(p.tasks) exhausted=\(nc.exhaustedScavenges) "
              + "kept=\(nc.keptObjects) scavenges=\(nc.scavenges) ycLocal=\(yc.collectionsLocal) ycOffloaded=\(yc.collectionsOffloaded) "
              + "promoted=\(nc.promotedObjects) fullRun=\(nc.fullCollectionsRun) reclaims=\(nc.reclaimsAroundYoung) "
              + "youngAllocs=\(nc.youngAllocations) blocks=\(rt.image.om.blocksInUse) heap=\(rt.image.om.config.heapBytes / BlockHeap.blockBytes)")
    case .slowedMarker:
        // Stalls started (asserted over the configuration's seeds, not per
        // seed: a small program may not stall), none unjustified.
        tally.add(config, rt.vm.stallLog?.all.count ?? 0)
        // Gate reliability, part 1 (fault C): each seed's stalls, which
        // engine, when (ms of this process), beside each take below.
        print("stall-diag random slowedMarker stalls native=\(native) seed=\(p.seed) stalls=\(rt.vm.stallLog?.all.count ?? 0) at=\(now() / 1_000_000)")
        #expect(rt.vm.markingCounters.unjustifiedFallbacks == 0 && rt.vm.markingCounters.missed == 0,
                "seed \(p.seed): \(fallbackSummary(rt.vm.fallbackLog))")
    case .youngBarrierAlwaysOn:
        // Every store took the young slow path, cycles or not.
        let calls = (0..<(config.workers + 2)).reduce(UInt64(0)) { $0 &+ rt.vm.youngWorkerCounters($1).deletionBarrierCalls }
        #expect(calls > 0, "seed \(p.seed)")
        tally.add(config, rt.vm.markingCounters.cycles)
        #expect(rt.vm.markingCounters.missed == 0)
    case .backgroundCollection, .offloadCollection, .roundEveryPoll:
        let yc = rt.vm.youngCounters
        tally.add(config, yc.collectionsLocal + yc.collectionsOffloaded)
        if ProcessInfo.processInfo.environment["KAJO_RANDOM_DEBUG"] != nil {
            print("seed \(p.seed) \(config): \(yc) scavenges \(rt.vm.nurseryCounters.scavenges) young \(rt.vm.nurseryCounters.youngAllocations)")
        }
        if config == .offloadCollection { #expect(yc.offloadedInline == 0) }
    default: break
    }
    rt.stop()
    return v.isSmallInteger ? v.smallIntegerValue : nil
}

/// A hundred seeds; under ThreadSanitizer, which makes everything 10 to 50
/// times slower and a stop at every poll on eight workers minutes per
/// seed, ten (two with stopEveryPoll).
func randomSeedCount(_ config: RandomConfig) -> Int {
    if let n = Int(ProcessInfo.processInfo.environment["KAJO_SEEDS"] ?? "") { return n }
    return underThreadSanitizer ? (config == .stopEveryPoll || config == .scavengeEveryAllocation ? 2 : 10) : 100
}
let randomSeedBase = UInt64(ProcessInfo.processInfo.environment["KAJO_SEED_BASE"] ?? "") ?? 1

/// What a stop inside a primitive does not see (docs/modules/
/// primitive-stops.md, item 4): the exhausted-reserve configurations assert
/// that a scavenge over their seeds found no block for promotion
/// (`exhaustedScavenges` above 0). Whether a seed reaches that edge depends
/// on how its tasks' promotions fall against its heap of a few blocks, so
/// ten small seeds under the sanitizer can all stay short of it. These two
/// configurations run seeds past their count while no seed has counted one,
/// up to this bound (the plain build's hundred, or the count when it is
/// larger; `KAJO_EXHAUSTED_SEED_BOUND` overrides), and print the seeds they
/// took. The assertion is unchanged.
func randomSeedBound(_ config: RandomConfig, count n: Int) -> Int {
    guard config == .exhaustedReserve || config == .exhaustedReserveOffload else { return n }
    return max(n, Int(ProcessInfo.processInfo.environment["KAJO_EXHAUSTED_SEED_BOUND"] ?? "") ?? 100)
}

/// Part 3a: the hot random programs' entries at a send are few under
/// `stopEveryPoll` (a Process resumed after a stop is entered at the resume,
/// not at a send): in the release soak 0 over ten seeds in 3 runs of 3, 5
/// and 10 over a hundred (part3a/thin/). The hot runs take seeds past their
/// count while none was counted, up to this ceiling
/// (`KAJO_HOT_ENTRY_SEED_BOUND` overrides); the assertion is unchanged.
func hotEntrySeedBound(count n: Int) -> Int {
    max(n, Int(ProcessInfo.processInfo.environment["KAJO_HOT_ENTRY_SEED_BOUND"] ?? "") ?? 300)
}

/// A hundred seeds (KAJO_SEEDS overrides; `just soak` runs a thousand)
/// under every configuration: each answer is the model's.
@Test(arguments: RandomConfig.allCases)
func randomProgramsAgreeWithTheirModel(_ config: RandomConfig) throws {
    // KAJO_RANDOM_ONLY=<configuration> runs one configuration (debugging).
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    if config == .slowedMarker { print("stall-diag random slowedMarker start native=false at=\(now() / 1_000_000)") }
    var failed: [UInt64] = []
    let count = randomSeedCount(config), bound = randomSeedBound(config, count: count)
    var ran = 0
    while ran < count || (ran < bound && randomScavenges.peek(config) == 0) {
        let p = randomProgram(randomSeedBase &+ UInt64(ran))
        ran += 1
        if ProcessInfo.processInfo.environment["KAJO_RANDOM_TRACE"] != nil { print("seed \(p.seed) \(config) starts"); fflush(stdout) }
        let v = try runRandom(p, config)
        if v != p.expected {
            failed.append(p.seed)
            Issue.record("seed \(p.seed) \(config): answered \(String(describing: v)), the model \(p.expected)")
            if failed.count > 3 { break }
        }
    }
    print("random programs \(config): \(ran) seeds from \(randomSeedBase), failing \(failed)")
    if bound > count {
        print("random-exhausted edge config=\(config) native=false seeds=\(ran) count=\(count) bound=\(bound) tally=\(randomScavenges.peek(config))")
        printMargin("random.exhaustedEdge.\(config).interpreter", .ceiling, value: Double(ran), bound: Double(bound), unit: "seeds")
    }
    if [.tinyNurseries, .promoteAll, .cycleEveryScavenge, .markingAlwaysOn, .relocateEveryLiveBlock,
        .backgroundCollection, .offloadCollection, .roundEveryPoll, .exhaustedReserve, .exhaustedReserveOffload,
        .youngBarrierAlwaysOn, .slowedMarker].contains(config) {
        // Small programs: not every seed scavenges (or completes a marking
        // cycle, or moves an object), the configuration must.
        let taken = randomScavenges.take(config)
        if config == .slowedMarker { print("stall-diag random slowedMarker take native=false value=\(taken) at=\(now() / 1_000_000)") }
        #expect(taken > 0)
    }
    #expect(failed.isEmpty, "failing seeds: \(failed)")
}

/// AOT 1: the native engine's counters summed over a configuration's seeds.
final class NativeTally: @unchecked Sendable {
    private let lock = NSLock()
    private var c: [String: NativeCounters] = [:]
    func add(_ k: RandomConfig, _ x: NativeCounters) { lock.lock(); c[k.rawValue, default: NativeCounters()].add(x); lock.unlock() }
    func take(_ k: RandomConfig) -> NativeCounters { lock.lock(); defer { c[k.rawValue] = nil; lock.unlock() }; return c[k.rawValue] ?? NativeCounters() }
}
let randomNative = NativeTally()

/// The iPhone's speed on `walk`, part 2: the primitive helper's counters
/// over a configuration's seeds (`NativeGoOn`), every native run's, kept
/// apart for the three suites that run the same configurations natively
/// (at start, bound late, replacing), which may run side by side.
final class HelperTally: @unchecked Sendable {
    private let lock = NSLock()
    private var c: [String: NativeGoOn] = [:]
    static func key(_ k: RandomConfig) -> String {
        // Inlined sends, part 1b: the inlining suites have keys of their
        // own (they shared the hot suites' and one took the other's tally).
        // Calling C, part 4a, step 0: the suite with dependencies has a key
        // of its own (it shared the replacing suite's `late-replacing`, and
        // the Linux gate's dependencies suite read the replacing suite's
        // take as 0; `TallyRuleTests.everySuiteThatCallsTheHelperHasAKeyOfItsOwn`).
        "\(k.rawValue)-\(NativeTest.hot ? (NativeTest.jitPart4 ? "part4" : NativeTest.jitPart3 ? "part3" : NativeTest.jitSpecial ? "special" : NativeTest.jitInline ? "inline" : "hot") : NativeTest.jit ? "jit" : NativeTest.lateBinding ? "late" : "start")-\(NativeTest.replacing ? "replacing" : "")\(NativeTest.dependencies ? "-dependencies" : "")"
    }
    func add(_ k: String, _ x: NativeGoOn) {
        lock.lock()
        var t = c[k, default: NativeGoOn()]
        t.primCalls &+= x.primCalls; t.primGoOn &+= x.primGoOn; t.sendSlowPrims &+= x.sendSlowPrims
        t.sendSlowGoOn &+= x.sendSlowGoOn; t.primAfterStop &+= x.primAfterStop; t.primOther &+= x.primOther
        c[k] = t
        lock.unlock()
    }
    func take(_ k: String) -> NativeGoOn { lock.lock(); defer { c[k] = nil; lock.unlock() }; return c[k] ?? NativeGoOn() }
}
let randomHelper = HelperTally()

/// AOT 1 (docs/modules/aot.md, Tests): the same programs under the native
/// engine in every configuration, each image's methods lowered, linked and
/// bound (since the Release module's part 5 the lowering is the one
/// producer, and the test of the same programs under it alone went): every answer is the model's, and the engine ran (sends made
/// natively, and in the configurations that preempt, stop or step, the
/// engine switches).
@Test(arguments: RandomConfig.allCases)
func randomProgramsAgreeWithTheirModelNatively(_ config: RandomConfig) throws {
    try nativeRandomPrograms(config, counters: randomNative, scavenges: randomScavengesNative, label: "native")
}

func nativeRandomPrograms(_ config: RandomConfig, counters: NativeTally, scavenges: ScavengeTally,
                          label: String, seeds: Int? = nil, hotEntries: HotTally? = nil, inline: InlineTally? = nil,
                          special: SpecialTally? = nil) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    var failed: [UInt64] = []
    // Each seed's image is lowered and linked: the soak's thousand
    // seeds stay the interpreter's, the native engine runs at most a hundred
    // per configuration (KAJO_NATIVE_SEEDS overrides).
    let n = seeds ?? Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? min(randomSeedCount(config), 100)
    _ = counters.take(config)
    _ = randomHelper.take(HelperTally.key(config))
    let before = scavenges.take(config)
    if config == .slowedMarker { print("stall-diag random slowedMarker start \(label)=true value=\(before) at=\(now() / 1_000_000)") }
    // Item 4 (docs/modules/primitive-stops.md): the native engine's run of
    // the exhausted-reserve configurations is driven to the same edge and
    // asserts the same claim, only where its seeds are not given (the
    // bound-late and replacing runs pass `seeds` and keep their own claims).
    let edge = seeds == nil && (config == .exhaustedReserve || config == .exhaustedReserveOffload)
    // Part 3a: the hot runs take seeds past their count while no entry at
    // a send was counted over the configuration (`hotEntrySeedBound`).
    // Part 3b, step 0b: not under `stopEveryPoll`, whose entries are no
    // longer asserted (below; a forcing test in HotTests holds them).
    let hotEdge = hotEntries != nil && config != .preemptEveryPoll && config != .stopEveryPoll
    // Inlined sends, part 1b: the inlining runs take seeds past their count
    // while no inlined send ran over the configuration (and, with the
    // replacing step, no group was unbound for a dependency), at most
    // `hotEntrySeedBound`; every configuration.
    // Not where every send's poll is due (`preemptEveryPoll`,
    // `stopEveryPoll`): a due poll takes the plain send before the probe,
    // so no inlined body runs there by design.
    // Under `collectEveryAllocation` 300 seeds ran no inlined send (every
    // allocation's stop flushes the caches the probe reads; 1 of 29 seeds
    // ran one in a plain build and 0 of 300 under the sanitizer). Inlined
    // sends, part 3, step 0, item 1: nor is the replacing run's unbinding
    // chased there any more (5 seeds of 300 unbound in a plain build,
    // ~/kajo-scratch/inlining/v3/step0/item1-count.txt; the chase took 94
    // to 258 of 300); `DependencyTests.aDependencyThatDiesInAnAllocations
    // CollectionUnbindsTheGroup` holds that event.
    let inlineEdge = inline != nil && config != .preemptEveryPoll && config != .stopEveryPoll
        && config != .collectEveryAllocation
    // Inlined sends, part 2: the special suite takes seeds past its count
    // while no form answered or no special send was made natively, at most
    // `hotEntrySeedBound`; not where every send's poll is due nor where
    // every allocation collects (the suite's own comment says why).
    let specialEdge = special != nil && config != .preemptEveryPoll && config != .stopEveryPoll && config != .collectEveryAllocation
    func specialShort() -> Bool {
        guard let f = special?.peek(config) else { return false }
        return f.size &+ f.atPut == 0 || f.sends == 0
    }
    let bound = edge ? randomSeedBound(config, count: n) : (hotEdge || inlineEdge || specialEdge) ? hotEntrySeedBound(count: n) : n
    func inlineShort() -> Bool {
        guard let w = inline?.peek(config) else { return false }
        return w.ran == 0 || (NativeTest.replacing && w.unbound == 0)
    }
    var ran = 0
    while ran < n || (ran < bound && (specialEdge ? specialShort() : inlineEdge ? inlineShort() || (hotEdge && hotEntries!.peek(config).entered == 0)
                                      : hotEdge ? hotEntries!.peek(config).entered == 0 : scavenges.peek(config) == 0)) {
        let p = randomProgram(randomSeedBase &+ UInt64(ran))
        ran += 1
        let v = try runRandom(p, config, native: true)
        if v != p.expected {
            failed.append(p.seed)
            Issue.record("seed \(p.seed) \(config) \(label): answered \(String(describing: v)), the model \(p.expected)")
            if failed.count > 3 { break }
        }
    }
    if edge {
        let taken = scavenges.take(config)
        print("random-exhausted edge config=\(config) native=true seeds=\(ran) count=\(n) bound=\(bound) tally=\(taken)")
        // A margin only where the edge can run past the count (the
        // sanitizer's ten): with the plain build's hundred the bound is the
        // count and the line would read 100 of 100.
        if bound > n {
            printMargin("random.exhaustedEdge.\(config).\(label)", .ceiling, value: Double(ran), bound: Double(bound), unit: "seeds")
        }
        #expect(taken > 0)
    }
    if specialEdge {
        let f = special!.peek(config)
        print("random-special edge config=\(config) \(label) seeds=\(ran) count=\(n) bound=\(bound) forms=\(f.size &+ f.atPut) sends=\(f.sends)")
        printMargin("random.specialEdge.\(config).\(label)", .ceiling, value: Double(ran), bound: Double(bound), unit: "seeds")
    } else if inlineEdge {
        let w = inline!.peek(config)
        print("random-inline edge config=\(config) \(label) seeds=\(ran) count=\(n) bound=\(bound) inlined=\(w.ran) unbound=\(w.unbound)")
        printMargin("random.inlineEdge.\(config).\(label)", .ceiling, value: Double(ran), bound: Double(bound), unit: "seeds")
    } else if hotEdge {
        print("random-hot edge config=\(config) \(label) seeds=\(ran) count=\(n) bound=\(bound) entered=\(hotEntries!.peek(config).entered)")
        printMargin("random.hotEntryEdge.\(config).\(label)", .ceiling, value: Double(ran), bound: Double(bound), unit: "seeds")
    }
    let c = counters.take(config)
    // The iPhone's speed on `walk`, part 2: the programs reach the
    // primitive helper (each label's runs alone take the tally: the suites
    // that share it are serialized by configuration).
    let h = randomHelper.take(HelperTally.key(config))
    print("random-helper config=\(config) \(label) primCalls=\(h.primCalls) primGoOn=\(h.primGoOn) sendSlowPrims=\(h.sendSlowPrims) "
          + "sendSlowGoOn=\(h.sendSlowGoOn) primAfterStop=\(h.primAfterStop) primOther=\(h.primOther)")
    #expect(h.primCalls + h.sendSlowPrims > 0, "the random programs never reached the primitive helper")
    // Allocation stalls: the slowed marker's stalls over the seeds, natively too.
    if config == .slowedMarker {
        let taken = scavenges.take(config)
        print("stall-diag random slowedMarker take \(label)=true value=\(taken) at=\(now() / 1_000_000)")
        #expect(taken > 0)
    }
    print("random programs \(config) \(label): \(ran) seeds from \(randomSeedBase), failing \(failed), \(c.named.map { "\($0.name)=\($0.value)" }.joined(separator: " "))")
    // Inlined sends, part 1a: with dependencies under a stop at every
    // budget check, every task's group is unbound by the first round's
    // collection and every poll after a stop leaves, so a native return may
    // never happen (0 in the Linux gate's run, nativeSends 549); sends are
    // still asserted.
    #expect(c.nativeSends > 0 && (c.nativeReturns > 0 || (label == "dependencies" && config == .stopEveryPoll)))
    #expect(failed.isEmpty, "failing seeds: \(failed)")
}

/// The native tier's core, part 3: a method's unit in the random programs
/// bound late: the program's four helpers (what the replacing step
/// replaces) in units 1 and 2, two each; everything else (the tasks and
/// the root, whose frames live as long as the program, every block method,
/// which a copy shares with its original, the kernel's methods) in unit 0.
let randomHelpers = ["same:as:", "apply:", "nlr:", "sum:"]
func randomUnitOf(_ name: String) -> Int? {
    for (k, h) in randomHelpers.enumerated() where name == "UndefinedObject>>" + h { return 1 + k / 2 }
    return 0
}

/// The method-replacing step: up to twenty rounds while the program runs,
/// each replacing every helper of the program (its UndefinedObject methods
/// but the tasks and the root) and collecting, so that a round's old
/// helpers die and their units retire. Its counts are tallied per
/// configuration.
final class RandomReplacer: @unchecked Sendable {
    let rt: Runtime
    let selectors: [String]
    let stop = Atomic<Bool>(false)
    var thread: TestThread? = nil
    var rounds = 0

    init(_ rt: Runtime, _ p: RandomProgram, waitFor: (() -> Bool)? = nil) {
        self.rt = rt
        selectors = randomHelpers
        thread = TestThread { [self] in
            if let waitFor { while !stop.load(ordering: .relaxed) && !waitFor() { usleep(100) } }
            while !stop.load(ordering: .relaxed) && rounds < 20 && !selectors.isEmpty {
                rt.vm.replaceMethods(selectors: selectors)
                rt.vm.collect()
                rounds += 1
                usleep(300)
            }
        }
    }

    func finish(_ config: RandomConfig) {
        stop.store(true, ordering: .relaxed)
        thread?.join()
        let v = rt.vm.counters
        (NativeTest.hot ? (NativeTest.jitInline ? randomInlineReplaced : randomHotReplaced) : NativeTest.jit ? randomJitReplaced : NativeTest.dependencies ? randomDepsReplaced : randomReplaced).add(config, [UInt64(rounds), v[.nativeRequestsAtRunTime], v[.nativeUnboundDeath], v[.nativeUnitsRetired],
                                    NativeTest.jit ? v[.nativeSpansReused] : v[.nativeRangesReused], v[.nativeRetiredWhileInNative],
                                    v[.nativeRequestsDead]])
    }
}

/// The replacing step's counts per configuration: rounds, requests made at
/// run time, unbound by death, units retired, ranges reused, retired with a
/// worker in native code, and (part 2b) requests dropped because their
/// method died before its turn.
final class ReplaceTally: @unchecked Sendable {
    private let lock = NSLock()
    private var c: [String: [UInt64]] = [:]
    func add(_ k: RandomConfig, _ x: [UInt64]) {
        lock.lock()
        let o = c[k.rawValue] ?? Array(repeating: 0, count: x.count)
        c[k.rawValue] = zip(o, x).map { $0 &+ $1 }
        lock.unlock()
    }
    func take(_ k: RandomConfig) -> [UInt64] {
        lock.lock(); defer { c[k.rawValue] = nil; lock.unlock() }
        return c[k.rawValue] ?? Array(repeating: 0, count: 7)
    }
}
let randomReplaced = ReplaceTally()

/// The native tier's core, part 2 (docs/modules/native-tier-core.md): what
/// late binding did over a configuration's seeds.
final class LateTally: @unchecked Sendable {
    private let lock = NSLock()
    private var c: [String: (UInt64, UInt64, UInt64)] = [:]
    func add(_ k: RandomConfig, published: UInt64, whileRunning: UInt64, cross: UInt64) {
        lock.lock()
        let o = c[k.rawValue] ?? (0, 0, 0)
        c[k.rawValue] = (o.0 + published, o.1 + whileRunning, o.2 + cross)
        lock.unlock()
    }
    func take(_ k: RandomConfig) -> (published: UInt64, whileRunning: UInt64, cross: UInt64) {
        lock.lock(); defer { c[k.rawValue] = nil; lock.unlock() }
        let v = c[k.rawValue] ?? (0, 0, 0)
        return (v.0, v.1, v.2)
    }
}
let randomLate = LateTally()
let randomLateNative = NativeTally()
let randomScavengesLate = ScavengeTally()
/// Part 2b, step 0a (docs/modules/native-tier-compile.md): the replacing
/// test's own tallies. With the bound-late test's, keyed by the same
/// configuration and run side by side, the first to start or end emptied
/// the other's counts (decision 98: `published=0` under the sanitizer;
/// forced by `KAJO_RANDOM_TALLY_HOLD`). `TallyRuleTests` holds the rule
/// for every tally of the target.
let randomReplacingLate = LateTally()
let randomReplacingNative = NativeTally()
let randomScavengesReplacing = ScavengeTally()
/// Inlined sends, part 1a: the replacing test with dependencies declared
/// has tallies of its own.
let randomDepsLate = LateTally()
let randomDepsNative = NativeTally()
let randomScavengesDeps = ScavengeTally()
let randomDepsReplaced = ReplaceTally()
/// Groups with dependencies, unbound by a dependency's death and forward,
/// publications dropped for one, native polls that left after a stop.
let randomDepsCounts = ReplaceTally()

/// The native tier's core, part 2: the same programs with each image's
/// methods in three units whose groups the publisher thread binds one at a
/// time while the program runs, in the stress configurations: every answer
/// is the model's, groups were published while workers ran, returns
/// crossed units, no publication took a stop, the native verifier at
/// every stop saw nothing. Thirty seeds a configuration
/// (`KAJO_NATIVE_SEEDS` overrides).
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelBoundLate(_ config: RandomConfig) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomLate.take(config)
    try NativeTest.$lateBinding.withValue(true) {
        try nativeRandomPrograms(config, counters: randomLateNative, scavenges: randomScavengesLate, label: "late",
                                 seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 30)
    }
    TallyHold.lateRan(config)
    let t = randomLate.take(config)
    print("random programs \(config) late: published=\(t.published) whileRunning=\(t.whileRunning) cross=\(t.cross)")
    // Part 2b: under `perturbed` a return rarely crosses units (alone: 0, 0
    // and 4 on 5bdbdae, 0 in 3 runs of 4 on 87652cd and on the head;
    // part2b/thin/). The replacing test's counts filled this tally while
    // the two shared it (step 0a), which hid it. Crossings are asserted in
    // every other configuration and in LateBindingTests.
    #expect(t.published > 0 && t.whileRunning > 0 && (t.cross > 0 || config == .perturbed))
}

/// The native tier's core, part 3: the same with the method-replacing step
/// (`RandomReplacer`): the program's four helpers in units 1 and 2 of
/// three generations, replaced by copies and collected while the program
/// runs, so that their groups are unbound by death, their units retire and
/// their ranges are reused; every answer is the model's and the native
/// verifier at every stop saw nothing. Ten seeds a configuration
/// (`KAJO_NATIVE_SEEDS` overrides); the counts are printed, and the
/// retirements are asserted by RetirementTests.
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelReplacingMethods(_ config: RandomConfig) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    TallyHold.replacingStarts(config)
    _ = randomReplacingLate.take(config)
    _ = randomReplaced.take(config)
    TallyHold.replacingTook(config)
    try NativeTest.$lateBinding.withValue(true) {
        try NativeTest.$replacing.withValue(true) {
            try nativeRandomPrograms(config, counters: randomReplacingNative, scavenges: randomScavengesReplacing, label: "replacing",
                                     seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10)
        }
    }
    let t = randomReplacingLate.take(config)
    let r = randomReplaced.take(config)
    print("random programs \(config) replacing: published=\(t.published) whileRunning=\(t.whileRunning) cross=\(t.cross) replaceRounds=\(r[0]) atRunTime=\(r[1]) unboundDeath=\(r[2]) retired=\(r[3]) reused=\(r[4]) retiredWhileInNative=\(r[5]) dead=\(r[6])")
    #expect(t.published > 0 && r[0] > 0 && r[1] > 0, "the replacing step never ran")
}

/// Inlined sends, part 1a (docs/modules/inlined-sends.md): the replacing
/// test with dependencies declared through the seam: the program's tasks
/// and its root name the four helpers, so each replacing round's
/// collection kills helpers that tasks' groups name, the stop unbinds those
/// groups while workers run them and the workers leave at their next poll;
/// every answer is still the model's and the verifier at every stop saw
/// nothing. Ten seeds a configuration (`KAJO_NATIVE_SEEDS` overrides).
/// Not `perturbed`: its programs end before the publications in most seeds
/// (26 of 50 published, no replacing round in ten seeds, the first run).
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll])
func randomProgramsAgreeWithTheirModelWithDependencies(_ config: RandomConfig) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomDepsLate.take(config)
    _ = randomDepsReplaced.take(config)
    _ = randomDepsCounts.take(config)
    try NativeTest.$lateBinding.withValue(true) {
        try NativeTest.$replacing.withValue(true) {
            try NativeTest.$dependencies.withValue(true) {
                try nativeRandomPrograms(config, counters: randomDepsNative, scavenges: randomScavengesDeps, label: "dependencies",
                                         seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10)
            }
        }
    }
    let t = randomDepsLate.take(config)
    let r = randomDepsReplaced.take(config)
    let d = randomDepsCounts.take(config)
    print("random programs \(config) dependencies: published=\(t.published) replaceRounds=\(r[0]) unboundDeath=\(r[2]) depGroups=\(d[0]) depUnboundDeath=\(d[1]) depUnboundForward=\(d[2]) depDropped=\(d[3]) pollsLeftAfterStop=\(d[4])")
    #expect(t.published > 0 && r[0] > 0, "the replacing step never ran")
    #expect(d[0] > 0, "no group was published with dependencies")
}

/// The native tier, compiling in the process, part 2c
/// (docs/modules/native-tier-compile.md, "Part 2c: the compile thread"):
/// the same programs with the compile thread, which compiles every method
/// of each image into memory while the program runs and publishes it, in
/// the stress configurations: every answer is the model's, groups were
/// published while workers ran, no publication took a stop, the native
/// verifier at every stop saw nothing. Ten seeds a configuration
/// (`KAJO_NATIVE_SEEDS` overrides).
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelUnderTheCompileThread(_ config: RandomConfig) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomJit.take(config)
    try NativeTest.$jit.withValue(true) {
        try nativeRandomPrograms(config, counters: randomJitNative, scavenges: randomScavengesJit, label: "jit",
                                 seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10)
    }
    let t = randomJit.take(config)
    print("random programs \(config) jit: published=\(t.published) whileRunning=\(t.whileRunning) batches=\(t.cross)")
    // While running is printed, not asserted: an odd seed's program can end
    // before the first group (the kernels' gate and JitTests assert it).
    #expect(t.published > 0 && t.cross > 0)
}

/// Part 2c: the same with the method-replacing step beside the compile
/// thread: the program's helpers replaced and collected while it runs, so
/// that each install is a request the thread compiles, units made at run
/// time retire and their spans go back.
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelUnderTheCompileThreadReplacingMethods(_ config: RandomConfig) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomJitReplacing.take(config)
    _ = randomJitReplaced.take(config)
    try NativeTest.$jit.withValue(true) {
        try NativeTest.$replacing.withValue(true) {
            try nativeRandomPrograms(config, counters: randomJitReplacingNative, scavenges: randomScavengesJitReplacing,
                                     label: "jit-replacing",
                                     seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10)
        }
    }
    let t = randomJitReplacing.take(config)
    let r = randomJitReplaced.take(config)
    print("random programs \(config) jit-replacing: published=\(t.published) whileRunning=\(t.whileRunning) batches=\(t.cross) replaceRounds=\(r[0]) atRunTime=\(r[1]) unboundDeath=\(r[2]) retired=\(r[3]) reused=\(r[4]) retiredWhileInNative=\(r[5]) dead=\(r[6])")
    #expect(t.published > 0 && r[0] > 0 && r[1] > 0, "the replacing step never ran")
    // Part 3a, step 0c: `reused` is the spans a later unit took over a
    // retired unit's (`nativeSpansReused`), printed and not asserted: in the
    // VM bundle's load a retired unit's span came back after the run's last
    // batch in 3 configurations of 8 (part3a/runs/vm-suite-1.txt), against
    // 1 to 12 alone. JitTests' `aRetiredUnitsSpanIsTakenByALaterUnit` forces
    // the order and asserts it.
}
/// Part 3a (docs/modules/native-tier-compile.md, "Part 3a: what is hot,
/// and the interpreter's entry"): the same programs under `--jit hot`, with
/// and without the replacing step, in the stress configurations: every
/// answer the model's, no publication took a stop, the native verifier at
/// every stop silent; over a configuration's seeds, entries at a send, ticks
/// and requests from workers each counted above 0. Thresholds of one tick
/// and two calls (a program lasts milliseconds). Ten seeds a configuration
/// (`KAJO_NATIVE_SEEDS` overrides), and past them while no entry was
/// counted (`hotEntrySeedBound`).
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelUnderTheHotJit(_ config: RandomConfig) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomHot.take(config)
    _ = randomHotCounts.take(config)
    try NativeTest.$jit.withValue(true) {
        try NativeTest.$jitMode.withValue("hot") {
            try nativeRandomPrograms(config, counters: randomHotNative, scavenges: randomScavengesHot, label: "hot",
                                     seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10,
                                     hotEntries: randomHotCounts)
        }
    }
    let t = randomHot.take(config)
    let h = randomHotCounts.take(config)
    print("random programs \(config) hot: published=\(t.published) whileRunning=\(t.whileRunning) batches=\(t.cross) ticks=\(h.ticks) requests=\(h.tickRequests + h.callRequests) (ticks \(h.tickRequests), calls \(h.callRequests)) entered=\(h.entered) entryMisses=\(h.entryMisses) declinedInNative=\(h.declinedInNative) flushes=\(h.flushes) boundBlockTicks=\(h.boundBlockTicks) blockEntered=\(h.blockEntered) blockInterpreted=\(h.blockInterpreted)")
    // Under `preemptEveryPoll` a Process is resumed at every second budget
    // check, and the driver enters its bound frames at the resume
    // (`nativeEntries` 9802 over ten seeds, `entryMisses` 0 in part 3a's
    // runs): no interpreted send reached a bound method there. Part 3b,
    // step 0b: nor is it asserted under `stopEveryPoll`, for the same
    // reason (a Process resumed after each stop is entered at the resume and
    // its callers are compiled at a tick of one, so an interpreted send to a
    // bound method is rare: 73 to 285 seeds for one in part 3a's soak runs);
    // `HotTests.anInterpretedSendEntersWithAStopAtEveryPoll` forces it.
    #expect(t.published > 0 && h.ticks > 0 && h.tickRequests + h.callRequests > 0
            && (h.entered > 0 || config == .preemptEveryPoll || config == .stopEveryPoll), "hot: \(h)")
}

/// Part 3a: the same with the method-replacing step beside the hot compile
/// thread (installs are ticked like any other method, not asked for).
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelUnderTheHotJitReplacingMethods(_ config: RandomConfig) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomHotReplacing.take(config)
    _ = randomHotReplaced.take(config)
    _ = randomHotReplacingCounts.take(config)
    try NativeTest.$jit.withValue(true) {
        try NativeTest.$jitMode.withValue("hot") {
            try NativeTest.$replacing.withValue(true) {
                try nativeRandomPrograms(config, counters: randomHotReplacingNative, scavenges: randomScavengesHotReplacing,
                                         label: "hot-replacing",
                                         seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10,
                                         hotEntries: randomHotReplacingCounts)
            }
        }
    }
    let t = randomHotReplacing.take(config)
    let r = randomHotReplaced.take(config)
    let h = randomHotReplacingCounts.take(config)
    print("random programs \(config) hot-replacing: published=\(t.published) whileRunning=\(t.whileRunning) batches=\(t.cross) replaceRounds=\(r[0]) atRunTime=\(r[1]) unboundDeath=\(r[2]) retired=\(r[3]) reused=\(r[4]) ticks=\(h.ticks) requests=\(h.tickRequests + h.callRequests) entered=\(h.entered) flushes=\(h.flushes) blockEntered=\(h.blockEntered) blockInterpreted=\(h.blockInterpreted)")
    #expect(t.published > 0 && r[0] > 0 && h.ticks > 0 && h.tickRequests + h.callRequests > 0
            && (h.entered > 0 || config == .preemptEveryPoll || config == .stopEveryPoll), "hot-replacing: \(h)")
}
/// Inlined sends, part 1b (docs/modules/inlined-sends.md): the random
/// programs under the hot compile thread with inlining on, with and without
/// the replacing step: every answer the model's; over a configuration's
/// seeds inlined sends were run (they send `rget`, `sget`, `rset:` and
/// `sset:` by plain sends), and with the replacing step a group was unbound
/// for a dependency while they ran (the replaced accessors die). Tallies of
/// their own.
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelUnderTheHotJitInlining(_ config: RandomConfig) throws {
    let bodyClock = BodyClock("RandomPrograms.randomProgramsAgreeWithTheirModelUnderTheHotJitInlining.\(config)"); defer { bodyClock.end() }
    try inlineRandom(config, replacing: false)
}

@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelUnderTheHotJitInliningReplacingMethods(_ config: RandomConfig) throws {
    let bodyClock = BodyClock("RandomPrograms.randomProgramsAgreeWithTheirModelUnderTheHotJitInliningReplacingMethods.\(config)"); defer { bodyClock.end() }
    try inlineRandom(config, replacing: true)
}

/// Inlined sends, part 2: the random programs under the hot JIT with the
/// special sends' forms, the special sends native code makes and inlining
/// on, their programs with the special steps, in the configurations part
/// 1b's suites run; tallies of their own. Driven past their ten seeds (to
/// `KAJO_HOT_ENTRY_SEED_BOUND`, 300) until a form answered and a special
/// send was made natively, but where every send's poll is due (the poll
/// takes a special send before its probe, and the VM's fast path) and where
/// every allocation collects (every stop flushes the caches the probe
/// reads): there only the answers are asserted.
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelUnderTheHotJitSpecialSends(_ config: RandomConfig) throws {
    let bodyClock = BodyClock("RandomPrograms.randomProgramsAgreeWithTheirModelUnderTheHotJitSpecialSends.\(config)"); defer { bodyClock.end() }
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomSpecial.take(config)
    _ = randomSpecialCounts.take(config)
    _ = randomSpecialWords.take(config)
    _ = randomSpecialForms.take(config)
    try NativeTest.$jit.withValue(true) {
        try NativeTest.$jitMode.withValue("hot") {
            try NativeTest.$jitInline.withValue(true) {
                try NativeTest.$jitSpecial.withValue(true) {
                    try nativeRandomPrograms(config, counters: randomSpecialNative, scavenges: randomScavengesSpecial, label: "special",
                                             seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10,
                                             hotEntries: randomSpecialCounts, special: randomSpecialForms)
                }
            }
        }
    }
    let t = randomSpecial.take(config)
    let h = randomSpecialCounts.take(config)
    let w = randomSpecialWords.take(config)
    let f = randomSpecialForms.take(config)
    print("random programs \(config) special: published=\(t.published) ticks=\(h.ticks) entered=\(h.entered) sites=\(w.sites) inlined=\(w.ran) formSize=\(f.size) formDivMod=\(f.divMod) formAtPut=\(f.atPut) specialSendsMade=\(f.sends)")
    let due = config == .preemptEveryPoll || config == .stopEveryPoll
    let flushed = config == .collectEveryAllocation
    #expect(t.published > 0, "special: nothing published")
    #expect(due || flushed || (f.size + f.atPut > 0 && f.sends > 0), "special: no form answered or no special send made natively: \(f)")
}

/// Inlined sends, part 3: the random programs under the hot JIT with the
/// part's three switches on (the primitive forms, the exec forms, a method's
/// blocks compiled with it) beside part 2's forms, special sends and
/// inlining, in the configurations part 2's suite runs, its programs with the
/// special steps; tallies of their own. Driven past their ten seeds while no
/// entry at a send was counted, as the hot suites are; the answers, a
/// publication and the part's counters are asserted (the forms and the
/// blocks added only where the programs reach them: printed on every run).
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock])
func randomProgramsAgreeWithTheirModelUnderTheHotJitPart3(_ config: RandomConfig) throws {
    let bodyClock = BodyClock("RandomPrograms.randomProgramsAgreeWithTheirModelUnderTheHotJitPart3.\(config)"); defer { bodyClock.end() }
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomPart3.take(config)
    _ = randomPart3Counts.take(config)
    _ = randomPart3Words.take(config)
    try NativeTest.$jit.withValue(true) {
        try NativeTest.$jitMode.withValue("hot") {
            try NativeTest.$jitInline.withValue(true) {
                try NativeTest.$jitSpecial.withValue(true) {
                    try NativeTest.$jitPart3.withValue(true) {
                        try nativeRandomPrograms(config, counters: randomPart3Native, scavenges: randomScavengesPart3, label: "part3",
                                                 seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10,
                                                 hotEntries: randomPart3Counts)
                    }
                }
            }
        }
    }
    let t = randomPart3.take(config)
    let h = randomPart3Counts.take(config)
    let w = randomPart3Words.take(config)
    print("random programs \(config) part3: published=\(t.published) ticks=\(h.ticks) entered=\(h.entered) primAnswers=\(w.words.prims) "
          + "classOf=\(w.words.classOf) blocksAdded=\(w.blocksAdded)")
    #expect(t.published > 0, "part3: nothing published")
    // The programs make closures, so their methods' blocks are added; they
    // send none of the primitives with a form and no `class`, so the forms'
    // words stay 0 here (PrimFormsTests and ExecFormsTests reach them).
    #expect(w.blocksAdded > 0, "part3: no block was added: \(w)")
}

/// Inlined sends, part 4: the random programs under the hot JIT with the
/// part's two switches on (closures with no home made in compiled code;
/// `basicNew` and `basicNew:` in their activations) beside part 3's and part
/// 2's, in part 3's configurations and those that act at an allocation;
/// tallies of their own. The closures the forms made are asserted above 0
/// where the configuration lets the fast path run and 0 where every
/// nursery's `fastLimit` is 0 (`collectEveryAllocation`,
/// `scavengeEveryAllocation`); the primitives' answers are printed (the
/// programs send `basicNew` to make their objects).
@Test(arguments: [RandomConfig.oneWorker, .eightWorkers, .stopEveryPoll, .preemptEveryPoll, .perturbed,
                  .collectEveryAllocation, .markingAlwaysOn, .relocateEveryLiveBlock,
                  .tinyNurseries, .tinyEntryChunks, .scavengeEveryAllocation, .offloadCollection, .backgroundCollection,
                  .exhaustedReserveOffload])
func randomProgramsAgreeWithTheirModelUnderTheHotJitPart4(_ config: RandomConfig) throws {
    let bodyClock = BodyClock("RandomPrograms.randomProgramsAgreeWithTheirModelUnderTheHotJitPart4.\(config)"); defer { bodyClock.end() }
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    _ = randomPart4.take(config)
    _ = randomPart4Counts.take(config)
    _ = randomPart4Words.take(config)
    try NativeTest.$jit.withValue(true) {
        try NativeTest.$jitMode.withValue("hot") {
            try NativeTest.$jitInline.withValue(true) {
                try NativeTest.$jitSpecial.withValue(true) {
                    try NativeTest.$jitPart3.withValue(true) {
                        try NativeTest.$jitPart4.withValue(true) {
                            try nativeRandomPrograms(config, counters: randomPart4Native, scavenges: randomScavengesPart4, label: "part4",
                                                     seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10,
                                                     hotEntries: randomPart4Counts)
                        }
                    }
                }
            }
        }
    }
    let t = randomPart4.take(config)
    let h = randomPart4Counts.take(config)
    let w = randomPart4Words.take(config)
    print("random programs \(config) part4: published=\(t.published) ticks=\(h.ticks) entered=\(h.entered) closures=\(w.closures) "
          + "basicNew=\(w.basicNew) basicNewSize=\(w.basicNewSize)")
    #expect(t.published > 0, "part4: nothing published")
    if config == .collectEveryAllocation || config == .scavengeEveryAllocation {
        #expect(w.closures == 0 && w.basicNew == 0 && w.basicNewSize == 0, "part4: a form allocated with fastLimit 0: \(w)")
    } else {
        #expect(w.closures > 0, "part4: no closure made in compiled code: \(w)")
    }
}

let randomPart4 = LateTally()
let randomPart4Native = NativeTally()
let randomScavengesPart4 = ScavengeTally()
let randomPart4Counts = HotTally()
let randomPart4Words = Part4Tally()

/// Inlined sends, part 4: the part's words (`Worker.part4`), by
/// configuration, added after each seed's run.
final class Part4Tally: @unchecked Sendable {
    private let lock = NSLock()
    private var by: [RandomConfig: NativePart4Words] = [:]
    func add(_ k: RandomConfig, _ w: NativePart4Words) {
        lock.withLock {
            var x = by[k, default: NativePart4Words()]
            x.closures &+= w.closures; x.basicNew &+= w.basicNew; x.basicNewSize &+= w.basicNewSize
            by[k] = x
        }
    }
    func take(_ k: RandomConfig) -> NativePart4Words { lock.withLock { by.removeValue(forKey: k) ?? NativePart4Words() } }
}

let randomPart3 = LateTally()
let randomPart3Native = NativeTally()
let randomScavengesPart3 = ScavengeTally()
let randomPart3Counts = HotTally()
let randomPart3Words = Part3Tally()

/// Inlined sends, part 3: the part's words (`Worker.part3`) and the blocks
/// added to batches, by configuration, added after each seed's run.
final class Part3Tally: @unchecked Sendable {
    struct Sum { var words = NativePart3Words(), blocksAdded: UInt64 = 0 }
    private let lock = NSLock()
    private var by: [RandomConfig: Sum] = [:]
    func add(_ k: RandomConfig, _ w: NativePart3Words, blocksAdded: UInt64) {
        lock.withLock {
            var x = by[k, default: Sum()]
            x.words.byteAt &+= w.byteAt; x.words.slotAt &+= w.slotAt; x.words.byteSize &+= w.byteSize
            x.words.bitAnd &+= w.bitAnd; x.words.identityHash &+= w.identityHash; x.words.scalarAt &+= w.scalarAt
            x.words.scalarSize &+= w.scalarSize; x.words.classOf &+= w.classOf
            x.blocksAdded &+= blocksAdded
            by[k] = x
        }
    }
    func take(_ k: RandomConfig) -> Sum { lock.withLock { by.removeValue(forKey: k) ?? Sum() } }
}

let randomSpecial = LateTally()
let randomSpecialNative = NativeTally()
let randomScavengesSpecial = ScavengeTally()
let randomSpecialCounts = HotTally()
let randomSpecialWords = InlineTally()
let randomSpecialForms = SpecialTally()

/// Inlined sends, part 2: the special suite's forms' answers and special
/// sends made natively, by configuration (the workers' `Worker.special`
/// words, added after each seed's run).
final class SpecialTally: @unchecked Sendable {
    private let lock = NSLock()
    private var by: [RandomConfig: NativeSpecialWords] = [:]
    func add(_ k: RandomConfig, _ w: NativeSpecialWords) {
        lock.withLock {
            var x = by[k, default: NativeSpecialWords()]
            x.size &+= w.size; x.divMod &+= w.divMod; x.atPut &+= w.atPut; x.sends &+= w.sends
            by[k] = x
        }
    }
    func take(_ k: RandomConfig) -> NativeSpecialWords { lock.withLock { by.removeValue(forKey: k) ?? NativeSpecialWords() } }
    func peek(_ k: RandomConfig) -> NativeSpecialWords { lock.withLock { by[k] ?? NativeSpecialWords() } }
}

private func inlineRandom(_ config: RandomConfig, replacing: Bool) throws {
    if let only = ProcessInfo.processInfo.environment["KAJO_RANDOM_ONLY"], only != config.rawValue { return }
    let words = replacing ? randomInlineReplacingWords : randomInlineWords
    _ = (replacing ? randomInlineReplacing : randomInline).take(config)
    _ = (replacing ? randomInlineReplacingCounts : randomInlineCounts).take(config)
    _ = words.take(config)
    _ = randomInlineReplaced.take(config)
    try NativeTest.$jit.withValue(true) {
        try NativeTest.$jitMode.withValue("hot") {
            try NativeTest.$jitInline.withValue(true) {
                try NativeTest.$replacing.withValue(replacing) {
                    try nativeRandomPrograms(config, counters: replacing ? randomInlineReplacingNative : randomInlineNative,
                                             scavenges: replacing ? randomScavengesInlineReplacing : randomScavengesInline,
                                             label: replacing ? "inline-replacing" : "inline",
                                             seeds: Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "") ?? 10,
                                             hotEntries: replacing ? randomInlineReplacingCounts : randomInlineCounts,
                                             inline: words)
                }
            }
        }
    }
    let t = (replacing ? randomInlineReplacing : randomInline).take(config)
    let h = (replacing ? randomInlineReplacingCounts : randomInlineCounts).take(config)
    let w = words.take(config)
    let r = replacing ? randomInlineReplaced.take(config) : []
    print("random programs \(config) inline\(replacing ? "-replacing" : ""): published=\(t.published) ticks=\(h.ticks) entered=\(h.entered) sites=\(w.sites) inlined=\(w.ran) plain=\(w.plain) depUnbound=\(w.unbound) replaceRounds=\(r.first ?? 0)")
    // Where every send's poll is due (`preemptEveryPoll`, `stopEveryPoll`)
    // the poll takes the plain send before the probe: no inlined body runs
    // by design, and only the answers are asserted.
    let due = config == .preemptEveryPoll || config == .stopEveryPoll
    let flushed = config == .collectEveryAllocation
    #expect(t.published > 0 && (w.ran > 0 || due || flushed), "inline\(replacing ? "-replacing" : ""): no inlined send ran: sites \(w.sites)")
    // Part 3, step 0, item 1: not asserted where every allocation collects
    // (a forcing test in DependencyTests holds it).
    if replacing { #expect(w.unbound > 0 || due || flushed, "no group was unbound for a dependency: \(w)") }
}

let randomInline = LateTally()
let randomInlineNative = NativeTally()
let randomScavengesInline = ScavengeTally()
let randomInlineCounts = HotTally()
let randomInlineWords = InlineTally()
let randomInlineReplacing = LateTally()
let randomInlineReplacingNative = NativeTally()
let randomScavengesInlineReplacing = ScavengeTally()
let randomInlineReplacingCounts = HotTally()
let randomInlineReplacingWords = InlineTally()
let randomInlineReplaced = ReplaceTally()

/// Part 1b: inlined sends run, plain ones at inlined sites, sites compiled
/// and groups unbound for a dependency, over a configuration's seeds.
final class InlineTally: @unchecked Sendable {
    struct Sum { var ran: UInt64 = 0, plain: UInt64 = 0, sites: UInt64 = 0, unbound: UInt64 = 0 }
    private let lock = NSLock()
    private var c: [String: Sum] = [:]
    func add(_ k: RandomConfig, _ w: NativeInlineWords, sites: UInt64, unbound: UInt64) {
        lock.lock()
        var o = c[k.rawValue] ?? Sum()
        o.ran &+= w.ran; o.plain &+= w.plain; o.sites &+= sites; o.unbound &+= unbound
        c[k.rawValue] = o
        lock.unlock()
    }
    func take(_ k: RandomConfig) -> Sum {
        lock.lock(); defer { c[k.rawValue] = nil; lock.unlock() }
        return c[k.rawValue] ?? Sum()
    }
    func peek(_ k: RandomConfig) -> Sum {
        lock.lock(); defer { lock.unlock() }
        return c[k.rawValue] ?? Sum()
    }
}

let randomHot = LateTally()
let randomHotNative = NativeTally()
let randomScavengesHot = ScavengeTally()
let randomHotReplacing = LateTally()
let randomHotReplacingNative = NativeTally()
let randomScavengesHotReplacing = ScavengeTally()
let randomHotReplaced = ReplaceTally()
let randomHotCounts = HotTally()
let randomHotReplacingCounts = HotTally()

/// Part 3a: the workers' counters over a configuration's seeds.
final class HotTally: @unchecked Sendable {
    private let lock = NSLock()
    private var c: [String: NativeJitWorkerCounters] = [:]
    func add(_ k: RandomConfig, _ x: NativeJitWorkerCounters) {
        lock.lock()
        var o = c[k.rawValue] ?? NativeJitWorkerCounters()
        o.ticks &+= x.ticks; o.tickRequests &+= x.tickRequests; o.calls &+= x.calls; o.callRequests &+= x.callRequests
        o.entered &+= x.entered; o.entryMisses &+= x.entryMisses; o.declinedInNative &+= x.declinedInNative; o.flushes &+= x.flushes
        o.boundBlockTicks &+= x.boundBlockTicks
        o.blockEntered &+= x.blockEntered; o.blockInterpreted &+= x.blockInterpreted
        c[k.rawValue] = o
        lock.unlock()
    }
    func take(_ k: RandomConfig) -> NativeJitWorkerCounters {
        lock.lock(); defer { c[k.rawValue] = nil; lock.unlock() }
        return c[k.rawValue] ?? NativeJitWorkerCounters()
    }
    func peek(_ k: RandomConfig) -> NativeJitWorkerCounters {
        lock.lock(); defer { lock.unlock() }
        return c[k.rawValue] ?? NativeJitWorkerCounters()
    }
}

let randomJit = LateTally()
let randomJitNative = NativeTally()
let randomScavengesJit = ScavengeTally()
let randomJitReplacing = LateTally()
let randomJitReplacingNative = NativeTally()
let randomScavengesJitReplacing = ScavengeTally()
let randomJitReplaced = ReplaceTally()

/// The native tier, compiling in the process, part 2b, step 0a
/// (docs/modules/native-tier-compile.md): a hold that puts the replacing
/// test's start inside the bound-late test's run, by hand
/// (`KAJO_RANDOM_TALLY_HOLD=<configuration>`, both tests selected, the
/// configuration's seeds few). The bound-late test, its seeds run and its
/// counts added, waits until the replacing test of the same configuration
/// has taken its keys at its start; the replacing test waits until the
/// bound-late test's seeds have run. With one tally a configuration for the
/// two tests, the bound-late test then reads what the replacing test's
/// start left (decision 98: `published=0`).
enum TallyHold {
    static let late = Atomic<Bool>(false)
    static let took = Atomic<Bool>(false)
    static func on(_ c: RandomConfig) -> Bool { ProcessInfo.processInfo.environment["KAJO_RANDOM_TALLY_HOLD"] == c.rawValue }
    static func wait(_ what: String, _ flag: borrowing Atomic<Bool>) {
        let bound = underThreadSanitizer ? 1200.0 : 600.0
        let t0 = now()
        let ok = eventually(bound) { flag.load(ordering: .acquiring) }
        print("tally-hold \(what) held=\(ok) s=\(String(format: "%.2f", Double(now() &- t0) / 1e9))")
        if !ok { Issue.record("the tally hold waited \(bound) s for \(what)") }
    }
    static func lateRan(_ c: RandomConfig) {
        guard on(c) else { return }
        late.store(true, ordering: .releasing)
        wait("the replacing test's start", took)
    }
    static func replacingStarts(_ c: RandomConfig) {
        guard on(c) else { return }
        wait("the bound-late test's seeds", late)
    }
    static func replacingTook(_ c: RandomConfig) {
        guard on(c) else { return }
        took.store(true, ordering: .releasing)
    }
}

/// The generator is deterministic.
@Test func randomProgramsAreDeterministic() {
    #expect(randomProgram(42).source == randomProgram(42).source)
    #expect(randomProgram(42).source != randomProgram(43).source)
}

// MARK: - module 8c: snapshot mode

/// The random programs saved mid-run: the n-th slow poll (VM wide) saves
/// the image with every Process in it (`VMConfig.snapshotAtPoll`), the run
/// goes on to its end, and the saved image is loaded into a fresh VM (with
/// a different worker count) and resumed to its end. Both answers must be
/// the model's: the main oracle of module 8c. With the stress flags the
/// saving and the resumed VM stop the world at every poll, collect at
/// every allocation, or preempt at every poll.
enum SnapshotMode: String, CaseIterable, CustomTestStringConvertible {
    case eightWorkers, oneWorker, stopEveryPoll, collectEveryAllocation, preemptEveryPoll, perturbed
    var testDescription: String { rawValue }

    var workers: (save: Int, resume: Int) {
        switch self {
        case .oneWorker: (1, 3)
        case .eightWorkers, .perturbed: (8, 2)
        default: (4, 1)
        }
    }

    func configure(_ c: inout VMConfig, _ seed: UInt64) {
        c.nursery.bytes = 512 << 10
        switch self {
        case .stopEveryPoll: c.stress = .stopEveryPoll
        case .preemptEveryPoll: c.stress = .preemptEveryPoll
        case .perturbed: c.perturb = Perturbation(seed: seed, probability: 0.02, maxSleepUs: 30)
        default: break
        }
    }

    var stress: StressFlags { self == .collectEveryAllocation ? .collectAtEveryAllocation : [] }
    /// Every verifier at every collection, except where every poll or
    /// allocation collects (as `RandomConfig` does).
    var verify: Bool { self != .stopEveryPoll && self != .collectEveryAllocation }
}

/// The slow poll a seed saves at: early enough that most programs are
/// still running (a program polls slowly every 64 polls, at every poll
/// under the stress flags).
func snapshotPoll(_ p: RandomProgram, _ mode: SnapshotMode) -> Int {
    let range = [.stopEveryPoll, .preemptEveryPoll].contains(mode) ? 400 : [.oneWorker, .collectEveryAllocation].contains(mode) ? 6 : 12
    return 1 + Int(p.seed &* 0x9E37_79B9 % UInt64(range))
}

/// One program in snapshot mode: the saving run's answer, the resumed
/// run's (nil when the poll came after the program's end, so nothing was
/// saved).
func runRandomSnapshot(_ p: RandomProgram, _ mode: SnapshotMode, saveNative: Bool = false,
                       resumeNative: Bool = false) throws -> (saved: Int64?, resumed: Int64?, didSave: Bool) {
    let n = snapshotPoll(p, mode)
    let rt = try Runtime(p.source + longBytesSource(long: false) + snapshotSrc, background: mode.workers.save, heapBlocks: 256, stress: mode.stress,
                         verify: mode.verify ? .all : .stops, configure: { c in
                             mode.configure(&c, p.seed)
                             c.snapshotAtPoll = n
                         }, native: saveNative)
    let root = rt.spawn("root")
    guard rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "random.snapshot.\(mode)") else {
        Issue.record("seed \(p.seed) \(mode): the saving run did not finish")
        rt.vm.terminateAll()
        rt.waitAllTerminated(margin: "random.snapshot.\(mode).afterFailure")
        rt.stop()
        return (nil, nil, false)
    }
    let a = rt.vm.result(of: root)
    if let e = rt.vm.error(of: root) { Issue.record("seed \(p.seed) \(mode): \(e)") }
    let rootId = processId(rt, root)
    let images = rt.vm.takeSavedImages()
    rt.stop()
    let saved = a.isSmallInteger ? a.smallIntegerValue : nil
    guard let bytes = images.first else { return (saved, nil, false) }
    let r = try Resumed(bytes, background: mode.workers.resume, heapBlocks: 256, stress: mode.stress,
                        verify: mode.verify, configure: { c in mode.configure(&c, p.seed &+ 1) }, native: resumeNative)
    guard r.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "random.snapshot.\(mode).resumed") else {
        Issue.record("seed \(p.seed) \(mode): the resumed run did not finish")
        r.vm.terminateAll()
        r.waitAllTerminated(margin: "random.snapshot.\(mode).resumed.afterFailure")
        r.stop()
        return (saved, nil, true)
    }
    var resumed: Int64? = nil
    if let q = r.process(id: rootId) {
        if let e = r.vm.error(of: q) { Issue.record("seed \(p.seed) \(mode) resumed: \(e)") }
        resumed = r.result(q)
    } else {
        Issue.record("seed \(p.seed) \(mode): the root was not saved")
    }
    r.stop()
    return (saved, resumed, true)
}

/// A hundred seeds per mode (KAJO_SEEDS overrides; `just soak` runs a
/// thousand): both runs answer the model's, and most seeds really saved.
@Test(arguments: SnapshotMode.allCases)
func randomProgramsResumeFromASnapshot(_ mode: SnapshotMode) throws {
    let count = Int(ProcessInfo.processInfo.environment["KAJO_SEEDS"] ?? "")
        ?? (underThreadSanitizer ? ([.stopEveryPoll, .collectEveryAllocation].contains(mode) ? 2 : 10) : 100)
    var failed: [UInt64] = []
    var saves = 0
    let t0 = now()
    for s in 0..<UInt64(count) {
        let p = randomProgram(randomSeedBase &+ s)
        let (a, b, didSave) = try runRandomSnapshot(p, mode)
        if didSave { saves += 1 }
        if a != p.expected || (didSave && b != p.expected) {
            failed.append(p.seed)
            Issue.record("seed \(p.seed) \(mode): saved run \(String(describing: a)), resumed \(String(describing: b)), the model \(p.expected)")
            if failed.count > 3 { break }
        }
    }
    print("random programs resumed \(mode): \(count) seeds from \(randomSeedBase), \(saves) saved, failing \(failed), \(Double(now() - t0) / 1e9) s")
    #expect(saves * 2 > count, "only \(saves) of \(count) seeds saved")
    #expect(failed.isEmpty, "failing seeds: \(failed)")
}

/// AOT 1: saved mid-run under one engine and resumed under the other, both
/// ways (the saved stacks carry no native marker; the loader's rules hold).
@Test(arguments: SnapshotMode.allCases, [true, false])
func randomProgramsResumeAcrossEngines(_ mode: SnapshotMode, _ savedNatively: Bool) throws {
    let count = Int(ProcessInfo.processInfo.environment["KAJO_NATIVE_SEEDS"] ?? "")
        ?? (underThreadSanitizer ? ([.stopEveryPoll, .collectEveryAllocation].contains(mode) ? 2 : 6) : 40)
    var failed: [UInt64] = []
    var saves = 0
    for s in 0..<UInt64(count) {
        let p = randomProgram(randomSeedBase &+ s)
        let (a, b, didSave) = try runRandomSnapshot(p, mode, saveNative: savedNatively, resumeNative: !savedNatively)
        if didSave { saves += 1 }
        if a != p.expected || (didSave && b != p.expected) {
            failed.append(p.seed)
            Issue.record("seed \(p.seed) \(mode) saved \(savedNatively ? "natively" : "interpreted"): saved run \(String(describing: a)), resumed \(String(describing: b)), the model \(p.expected)")
            if failed.count > 3 { break }
        }
    }
    print("random programs resumed across engines \(mode) saved \(savedNatively ? "natively" : "interpreted"): \(count) seeds, \(saves) saved, failing \(failed)")
    #expect(saves * 2 > count, "only \(saves) of \(count) seeds saved")
    #expect(failed.isEmpty, "failing seeds: \(failed)")
}

/// Part 3 of the Release module, step 0 (docs/modules/cranelift-release-part-3.md,
/// review F2): the lowering's inline store with a broken variant, over the
/// random programs' seeds in one configuration, until a seed's run records
/// a verifier failure or a wrong answer (at most `seeds`). Answers the seed
/// found, the first verifier report and the store paths' counts.
func brokenLoweredStore(_ config: RandomConfig, _ broken: AOTOptions, seeds: Int) throws -> (seed: UInt64?, report: String, counters: NativeCounters) {
    var total = NativeCounters()
    for s in 0..<UInt64(seeds) {
        let p = randomProgram(randomSeedBase &+ s)
        let (failures, report, answer, c) = try NativeTest.$optionsOverride.withValue(broken) {
            let rt = try config.runtime(p, native: true)
            let root = rt.spawn("root")
            _ = rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "random.brokenStore.\(config)")
            let v = rt.vm.result(of: root)
            let r = (rt.image.om.counters.verifierFailures, rt.image.om.verifierReports.first ?? "-",
                     v.isSmallInteger ? v.smallIntegerValue : nil, rt.vm.nativeCounters)
            rt.stop(verifyHeap: false)
            return r
        }
        total.add(c)
        if failures > 0 || answer != p.expected {
            return (p.seed, "failures=\(failures) answer=\(String(describing: answer)) model=\(p.expected) \(report)", total)
        }
    }
    return (nil, "-", total)
}

/// Broken variants of the lowering's inline store, by hand
/// (`KAJO_BROKEN_LOWER_STORE=no-remember|plain-store`,
/// `KAJO_BROKEN_LOWER_CONFIG=<configuration>`, eightWorkers by default):
/// the random programs under the variant until a seed fails. The remember
/// left out leaves a young object named by a holder of another nursery
/// unremembered; its scavenge frees the object under the holder, and the
/// next collection traps on the free entry ("marking a reference to a
/// free entry") before any verifier reports; under the background workers'
/// collections (`KAJO_BROKEN_LOWER_CONFIG=backgroundCollection`) the young
/// verifier names the unremembered holder first when the run is alone, and
/// the trap came first once in the suite's load, so the variant cannot live
/// in the suite: a trap ends the test process. The plain store is a
/// data race with the relocator by construction, which no seed was
/// expected to show; `native-cc` checks the instructions instead.
@Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_BROKEN_LOWER_STORE"] != nil))
func aLoweredStoreWithABrokenVariantByHand() throws {
    let env = ProcessInfo.processInfo.environment
    let which = env["KAJO_BROKEN_LOWER_STORE"] ?? ""
    let config = RandomConfig(rawValue: env["KAJO_BROKEN_LOWER_CONFIG"] ?? "eightWorkers") ?? .eightWorkers
    var o = NativeTest.options
    switch which {
    case "no-remember": o.brokenLowerNoRemember = true
    case "plain-store": o.brokenLowerPlainStore = true
    default: Issue.record("KAJO_BROKEN_LOWER_STORE: no-remember or plain-store, not \(which)"); return
    }
    let seeds = Int(env["KAJO_SEEDS"] ?? "") ?? 100
    let (seed, report, c) = try brokenLoweredStore(config, o, seeds: seeds)
    print("broken variant \(which) \(config): seed \(String(describing: seed)) \(report) nativeStoreBarriers=\(c.storeBarriers) nativeStoreConflicts=\(c.storeConflicts) nativeRemembers=\(c.remembers)")
    #expect(seed != nil, "the broken variant passed \(seeds) seeds")
}
