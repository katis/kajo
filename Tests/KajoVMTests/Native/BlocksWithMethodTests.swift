import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// Inlined sends, part 3, step 4 (docs/modules/inlined-sends.md, "Part 3"; the
// model's `blockAdded`): when the compile thread reads a method's facts it
// adds the block methods of its literal frame, and theirs, to the same batch
// (`NativeJitConfig.blocksWithMethod`, `KAJO_JIT_BLOCKS`), each with a slot of
// the requests' weak list as a request has.

let blocksWithMethodSrc = """

method UndefinedObject bwm: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
again:
  push_temp 2
  push_temp 0
  lt
  jump_if_false done
  push_temp 1
  push_closure outer 0
  push_temp 2
  value1
  add
  store_temp 1
  push_temp 2
  push_int 1
  add
  store_temp 2
  jump again
done:
  push_temp 1
  return_top
block outer args=1 copied=0 temps=0
  push_closure inner 0
  push_temp 0
  value1
  push_int 1
  add
  block_return
block inner args=1 copied=0 temps=0
  push_temp 0
  push_int 2
  mul
  block_return
end
method UndefinedObject bwmOther: temps=0
  push_int 0
  return_top
end
"""

/// A runtime over the source with the blocks added (or not) and the broken
/// variant's switch, the compile thread driven by the test.
func blocksRuntime(blocks: Bool, raw: Bool = false) throws -> Runtime {
    try hotRuntime(retireSrc + blocksWithMethodSrc, ticks: 1 << 30, calls: 65535, thread: false, inline: false,
                   specialSends: false, blocksWithMethod: blocks) { c in
        if raw {
            var s = c.nativeCompileSwitches
            s.jitBlocksAddedRaw = true
            c.nativeCompileSwitches = s
        }
    }
}

extension Runtime {
    /// The block methods of `m`'s literal frame, and theirs, read in a stop.
    func blocksOf(_ m: Oop) -> [Oop] {
        vm.inspect { om -> [Oop] in
            var out: [Oop] = []
            var work = [m]
            while let x = work.popLast() {
                let lits = om.load(x, MethodLayout.literals)
                for i in 0..<Int(om.count(of: lits)) {
                    let l = om.load(lits, i)
                    guard l.isObject, om.classIndex(of: l) == WellKnown.method,
                          om.load(l, MethodLayout.flags).smallIntegerValue & Int64(MethodFlags.block) != 0 else { continue }
                    out.append(l)
                    work.append(l)
                }
            }
            return out
        }
    }
}

@Suite(.serialized)
struct BlocksWithMethodTests {
    /// A method asked for: with the switch its two blocks (the second
    /// inside the first) are bound with it, never asked for themselves; and
    /// the loop's `value:`s on them run in compiled code (no VT_SPECIAL call
    /// of `value:` that ended interpreted). Without it they are unbound and
    /// every `value:` ends interpreted.
    @Test func aBlockNeverAskedForIsBoundWhenItsMethodIs() throws {
        var lines: [String] = []
        for on in [false, true] {
            let rt = try blocksRuntime(blocks: on)
            let m = rt.method("bwm:")
            let blocks = rt.blocksOf(m)
            #expect(blocks.count == 2)
            rt.compileForms("bwm:")
            let bound = blocks.map { rt.vm.isNativeBound($0) }
            let answer = rt.formAnswer("bwm:", [Oop(smallInteger: 100)])
            rt.vm.shutdown()
            let value1 = rt.vm.nativeSlowSpecialCalls(Int(Opcode.value1.rawValue - Opcode.add.rawValue))
            let line = "blocks-with-method on=\(on) blocks=\(blocks.count) bound=\(bound) answer=\(answer) "
                + "added=\(rt.vm.nativeJitRecord?.blocksAdded ?? -1) vtSpecialValue1=\(value1) \(rt.jitLine)"
            lines.append(line)
            print(line)
            if on {
                #expect(bound == [true, true] && line.contains("added=2 "), "\(line)")
                #expect(value1 == 0, "\(line)")
            } else {
                #expect(bound == [false, false] && line.contains("added=0 "), "\(line)")
                // The outer block's `value:`s from the compiled method; the
                // inner one's come from the outer block, interpreted.
                #expect(value1 == 100, "\(line)")
            }
            #expect(answer == "\(Oop(smallInteger: (0..<100).reduce(0) { $0 + 2 * $1 + 1 }).raw)", "\(line)")
            #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
            rt.stop()
        }
    }

    /// The method is forwarded to another while its batch is lowered and
    /// a collection follows: its blocks, which only its literal frame named,
    /// die (a replaced method's copy would share them); each block's slot is
    /// cleared in the death's stop and the publication drops it as dead
    /// (the method's own request, rewritten by the forward, is dropped by
    /// the comparison); nothing is bound for them and the verifier is
    /// silent.
    @Test func aBlockMethodThatDiesBeforeTheBatchPublishesIsDropped() throws {
        let r = try blockDiesRound(raw: false)
        #expect(r.fired && r.dead == 2 && r.failures == 0 && r.line.contains(" published=0 "), "\(r.line)")
    }

    /// `jitBlocksAddedRaw`: the blocks held by their raw oops, which no
    /// stop clears: the publication reads the freed entries and the
    /// verifier says so.
    @Test func withTheBlocksRawADeadBlockIsPublishedFreed() throws {
        let r = try blockDiesRound(raw: true)
        #expect(r.fired && r.failures > 0, "\(r.line)")
    }

    @Test func theDefault() {
        // Calling C, part 1, part 0 a: the confirming block turned them on.
        #expect(NativeJitConfig.blocksWithMethodByDefault == true)
    }
}

func blockDiesRound(raw: Bool) throws -> (fired: Bool, dead: UInt64, failures: UInt64, line: String) {
    let rt = try blocksRuntime(blocks: true, raw: raw)
    let m = rt.method("bwm:")
    let other = rt.method("bwmOther:")
    let hook = JitHook(.lowered, m) {
        #expect(rt.vm.forwardMethods([m], to: [other]), "\(rt.vm.lastForwardRefusal ?? "")")
        rt.vm.collect()
    }
    hook.install(rt.vm)
    #expect(rt.vm.jitAskForTest(m))
    rt.compileAll()
    rt.vm.withWorldStopped {}
    let fired = hook.fired.load(ordering: .relaxed)
    let line = "blocks-with-method death raw=\(raw) fired=\(fired) dead=\(rt.counter(.nativeRequestsDead)) "
        + "dropped=\(rt.counter(.nativeRequestsDropped)) added=\(rt.vm.nativeJitRecord?.blocksAdded ?? -1) "
        + "failures=\(rt.nativeVerifierFailures) \(rt.jitLine)"
    print(line)
    let failures = rt.nativeVerifierFailures, dead = rt.counter(.nativeRequestsDead)
    rt.stop(verifyHeap: !raw)
    return (fired, dead, failures, line)
}
