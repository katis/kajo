import Foundation
import Synchronization
import Testing
import KajoAOT
@testable import KajoVM

// The native tier, compiling in the process, part 3b
// (docs/modules/native-tier-compile.md, "Part 3b: what part 3a left, and the
// entry at a block's `value`"): the interpreter enters compiled code at a
// block's `value` as it does at a send since part 3a. A block's body is a
// method of its own; `activateClosure`'s callers (`specialSend`'s `value`,
// `value:` and `value:value:`, `activationPrimitive` for primitives 80 to 84)
// call `blockEntry` on the new frame, and `enterBoundBlock` decides as the
// send's entry does. Each test binds the block methods of one class at start
// (`hotRuntime(blocksOf:)`, the class's blocks are `<class>>>block[selector]`) and
// leaves its home methods interpreted.

/// One way into a block from interpreted code: `nil way<Name>: n` makes a
/// `<Name>` and sends it `run: n`, which activates its block n times through
/// that way and answers the sum of the block's answers (1 each: n).
struct BlockWay: CustomStringConvertible, Sendable {
    let name: String
    let call: String
    let args: Int
    let body: String
    var description: String { name }

    var source: String {
        """

        class \(name) Object 0
        method UndefinedObject way\(name): temps=0
          push_lit @\(name)
          send basicNew 0
          push_temp 0
          send run: 1
          return_top
        end
        method \(name) run: temps=2
          push_int 0
          store_temp 1
          push_int 0
          store_temp 2
        again:
          push_temp 1
          push_temp 0
          lt
          jump_if_false done
          push_temp 2
          push_closure b 0
        \(call)
          add
          store_temp 2
          push_temp 1
          push_int 1
          add
          store_temp 1
          jump again
        done:
          push_temp 2
          return_top
        block b args=\(args) copied=0 temps=0
        \(body)
          block_return
        end
        """
    }

    /// The special `value`, `value:` and `value:value:` (`specialSend`), the
    /// primitive with three arguments (83) and `valueWithArguments:` (84)
    /// (`activationPrimitive`).
    static let all: [BlockWay] = [
        BlockWay(name: "BWValue", call: "  value", args: 0, body: "  push_int 1"),
        BlockWay(name: "BWValue1", call: "  push_int 1\n  value1", args: 1, body: "  push_temp 0"),
        BlockWay(name: "BWValue2", call: "  push_int 1\n  push_int 0\n  value2", args: 2, body: "  push_temp 0\n  push_temp 1\n  add"),
        BlockWay(name: "BWValue3", call: "  push_int 1\n  push_int 0\n  push_int 0\n  send value:value:value: 3", args: 3,
                 body: "  push_temp 0\n  push_temp 1\n  add\n  push_temp 2\n  add"),
        BlockWay(name: "BWArgs", call: "  push_new_array 1\n  send valueWithArguments: 1", args: 1, body: "  push_int 1"),
    ]
}

/// The primitives the ways and the tests below send (the VM tests' kernel
/// has no BlockClosure methods; `objectmodel.kasm` has its own, used by the
/// ensure test alone).
let blockPrimsSrc = """

method BlockClosure value: temps=0 prim=81
end
method BlockClosure value:value:value: temps=0 prim=83
end
method BlockClosure valueWithArguments: temps=0 prim=84
end
"""

/// `nil viaSend: n` (class BWSend, bound at start with its blocks): `run:`
/// sends `value:` (primitive 81) to its block n times, inside native code:
/// the primitive runs in the VM inside a wrapper, and the entry declines.
/// `nil nlr: n` (class BWNlr): an interpreted home whose block returns
/// non-locally, n times. `nil tv: n` (class BWTv): a block that reads and
/// writes its home's temp vector and a copied value, n times.
/// `nil steppedBlock` steps itself into a block (its own two) whose body
/// sends `leafOne:` (a poll), as `stepped` steps into `plus:` (its own send
/// of `leafOne:` is the frame's first poll, which a fresh step passes).
let blockSrc = entrySrc + blockPrimsSrc + BlockWay.all.map(\.source).joined() + """

class BWSend Object 0
method UndefinedObject viaSend: temps=0
  push_lit @BWSend
  send basicNew 0
  push_temp 0
  send run: 1
  return_top
end
method BWSend run: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
again:
  push_temp 1
  push_temp 0
  lt
  jump_if_false done
  push_temp 2
  push_closure b 0
  push_int 1
  send value: 1
  add
  store_temp 2
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump again
done:
  push_temp 2
  return_top
block b args=1 copied=0 temps=0
  push_temp 0
  block_return
end
class BWNlr Object 0
method UndefinedObject nlr: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
again:
  push_temp 1
  push_temp 0
  lt
  jump_if_false done
  push_temp 2
  push_lit @BWNlr
  send basicNew 0
  send home 0
  add
  store_temp 2
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump again
done:
  push_temp 2
  return_top
end
method BWNlr home temps=0
  push_closure ret 0
  value
  pop
  push_int -1
  return_top
block ret args=0 copied=0 temps=0
  push_int 7
  nonlocal_return
end
class BWTv Object 0
; home: tv := Array new: 1. tv at 0 := 0. c := 3. n times: [tv at 0 := (tv at 0) + c] value. ^tv at 0
method UndefinedObject tv: temps=0
  push_lit @BWTv
  send basicNew 0
  push_temp 0
  send run: 1
  return_top
end
method BWTv run: temps=3
  push_new_array 1
  store_temp 1
  push_int 0
  store_tv_slot 0 1
  push_int 3
  store_temp 2
  push_int 0
  store_temp 3
again:
  push_temp 3
  push_temp 0
  lt
  jump_if_false done
  push_temp 1
  push_temp 2
  push_closure bump 2
  value
  pop
  push_temp 3
  push_int 1
  add
  store_temp 3
  jump again
done:
  push_tv_slot 0 1
  return_top
block bump args=0 copied=2 temps=0
  push_tv_slot 0 0
  push_temp 1
  add
  store_tv_slot 0 0
  push_nil
  block_return
end
method UndefinedObject steppedBlock temps=0
  push_nil
  send activeProcess 0
  push_int 1
  push_this_context
  send primStep:frame: 2
  pop
  push_nil
  push_int 0
  send leafOne: 1
  pop
  push_closure b 0
  push_int 40
  value1
  push_closure c 0
  push_int 0
  value1
  add
  return_top
block b args=1 copied=0 temps=0
  push_nil
  push_temp 0
  send leafOne: 1
  block_return
block c args=1 copied=0 temps=0
  push_nil
  push_temp 0
  send leafOne: 1
  block_return
end
"""

/// An error raised and an `ensure:` run through entered blocks, on the
/// object-model kernel's `ensure:`, `on:do:` and `signal` (ClosureTests'
/// `nested` shape): `[[ExcA new signal] ensure: [global 2 := 1000]] on:
/// ExcA do: [:e | 7]`, answering 7 + global 2 = 1007. Every block of BWEx is
/// bound at start, so the protected block, the raising block, the ensure
/// block and the handler are each entered from interpreted `value`s.
let blockEnsureSrc = kernel("objectmodel") + """

class BWEx Object 0
method UndefinedObject guardedLoop: temps=2
  push_int 0
  store_temp 1
  push_int 0
  store_temp 2
again:
  push_temp 1
  push_temp 0
  lt
  jump_if_false done
  push_temp 2
  push_lit @BWEx
  send basicNew 0
  send guarded 0
  add
  store_temp 2
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump again
done:
  push_temp 2
  return_top
end
method BWEx guarded temps=0
  push_nil
  push_int 2
  push_int 0
  send globalAt:put: 2
  pop
  push_closure body 0
  push_lit @ExcA
  push_closure hand 0
  send on:do: 2
  push_nil
  push_int 2
  send globalAt: 1
  add
  return_top
block body args=0 copied=0 temps=0
  push_closure raise 0
  push_closure mark 0
  send ensure: 1
  block_return
block raise args=0 copied=0 temps=0
  push_lit @ExcA
  send basicNew 0
  send signal 0
  block_return
block mark args=0 copied=0 temps=0
  push_nil
  push_int 2
  push_lit 1000
  send globalAt:put: 2
  block_return
block hand args=1 copied=0 temps=0
  push_int 7
  block_return
end
"""

extension Runtime {
    /// The block methods of `cls` (`isBlockName`), read from the image
    /// before the VM starts.
    func blockMethods(of cls: String) -> [Oop] {
        image.nativeMethodInfos().filter { isBlockName($0.name, of: cls) }.map { Oop(raw: $0.oop) }
    }
}

@Suite struct BlockEntryTests {
    /// A block bound at start is entered from interpreted code through each
    /// way in (`run:` interpreted): the answer right, every activation but
    /// the first few an entry, the send's entry untouched, the native
    /// verifier silent.
    @Test(arguments: BlockWay.all)
    func anInterpretedValueOfABoundBlockEntersItsCode(_ way: BlockWay) throws {
        let rt = try hotRuntime(blockSrc, blocksOf: [way.name], ticks: 1 << 20, calls: 65535)
        let n = 20_000
        let p = rt.spawn("way\(way.name):", [Oop(smallInteger: Int64(n))])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.way.end")
        rt.vm.withWorldStopped {}
        print("block entry way=\(way.name) answer=\(rt.result(p)) blockEntered=\(rt.hot.blockEntered) blockInterpreted=\(rt.hot.blockInterpreted) \(rt.hotLine)")
        #expect(rt.result(p) == Int64(n))
        // Every interpreted activation of the bound block is counted once,
        // entered or left interpreted (a terminate or interrupt waiting).
        #expect(rt.hot.blockEntered + rt.hot.blockInterpreted == UInt64(n) && rt.hot.blockEntered > UInt64(n * 9 / 10),
                "\(way.name): blockEntered=\(rt.hot.blockEntered) blockInterpreted=\(rt.hot.blockInterpreted) \(rt.hotLine)")
        #expect(rt.hot.enteredInsideNative == 0 && rt.hot.enteredWhileStepping == 0)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// The entry off (`KAJO_JIT_ENTRY=0`): the same way runs interpreted, no
    /// block is entered and none is counted.
    @Test func withTheEntryOffNoBlockIsEntered() throws {
        let way = BlockWay.all[1]
        let rt = try hotRuntime(blockSrc, blocksOf: [way.name], ticks: 1 << 20, calls: 65535, entry: false)
        let p = rt.spawn("way\(way.name):", [Oop(smallInteger: 20_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.off.end")
        rt.vm.withWorldStopped {}
        print("block entry-off answer=\(rt.result(p)) \(rt.hotLine)")
        #expect(rt.result(p) == 20_000)
        let h = rt.hot
        #expect(h.blockEntered == 0 && h.blockInterpreted == 0 && h.entered == 0 && h.declinedInNative == 0, "\(h)")
        rt.stop()
    }

    /// Inside native code a block's `value` activates as today: `run:` and
    /// its block bound, the `value:` send's primitive (81) runs in the VM
    /// inside a wrapper, the entry declines there (`declinedInNative`) and
    /// counts no entry; native code goes on in the block's own code. The
    /// broken variant `jitEntryInsideNative` decides the entry inside the
    /// wrapper, and its own count says so.
    func insideNative(broken: Bool) throws -> NativeJitWorkerCounters {
        let rt = try hotRuntime(blockSrc, atStart: ["run:"], blocksOf: ["BWSend"], ticks: 1 << 20, calls: 65535) { c in
            c.nativeCompileSwitches.jitEntryInsideNative = broken
        }
        let p = rt.spawn("viaSend:", [Oop(smallInteger: 20_000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.inNative.end")
        rt.vm.withWorldStopped {}
        print("block in-native broken=\(broken) answer=\(rt.result(p)) entries=\(rt.vm.nativeCounters.entries) \(rt.hotLine) blockEntered=\(rt.hot.blockEntered)")
        #expect(rt.result(p) == 20_000)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        let h = rt.hot
        rt.stop()
        return h
    }

    @Test func insideNativeCodeABlocksValueActivatesAsToday() throws {
        let h = try insideNative(broken: false)
        #expect(h.declinedInNative > 0 && h.enteredInsideNative == 0 && h.blockEntered == 0 && h.blockInterpreted == 0, "\(h)")
    }

    @Test func theBrokenEntryInsideNativeCodeIsCountedThroughABlock() throws {
        let h = try insideNative(broken: true)
        #expect(h.enteredInsideNative > 0, "the broken variant decided no block entry inside native code: \(h)")
    }

    /// A stepped Process steps into a block's frame and stays interpreted
    /// (rule 11): the same step stops as with no native code, the first
    /// `value:` declined while stepping. The broken variant
    /// `jitEntryIgnoresStepping` decides the entry while the Process steps
    /// (the driver refuses it again), and shows as its count.
    func steppedBlock(broken: Bool, native: Bool = true) throws -> (answer: Int64, stepStops: UInt64, h: NativeJitWorkerCounters) {
        let rt = native
            ? try hotRuntime(blockSrc, blocksOf: ["UndefinedObject>>steppedBlock"], ticks: 1 << 20, calls: 65535) { c in c.nativeCompileSwitches.jitEntryIgnoresStepping = broken }
            : try Runtime(blockSrc, background: 1, native: false)
        let p = rt.spawn("steppedBlock")
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.stepped.end")
        rt.vm.withWorldStopped {}
        let r = (rt.result(p), rt.vm.counters[.stepStops], rt.hot)
        print("block stepped native=\(native) broken=\(broken) answer=\(r.0) stepStops=\(r.1) blockEntered=\(r.2.blockEntered) \(rt.hotLine)")
        rt.stop()
        return r
    }

    @Test func aSteppedProcessStepsIntoABlocksFrameAndStaysInterpreted() throws {
        let plain = try steppedBlock(broken: false, native: false)
        let r = try steppedBlock(broken: false)
        #expect(r.answer == 42 && plain.answer == 42)
        #expect(r.h.declinedStepping > 0 && r.h.enteredWhileStepping == 0, "\(r.h)")
        #expect(r.stepStops == plain.stepStops && r.stepStops > 0, "step stops \(r.stepStops), interpreted \(plain.stepStops)")
    }

    @Test func theBrokenEntryWhileSteppingIsCountedThroughABlock() throws {
        let r = try steppedBlock(broken: true)
        #expect(r.answer == 42 && r.h.enteredWhileStepping > 0, "\(r.h)")
    }

    /// The line read again after the activation: a test's hook between the
    /// block's activation and the entry's checks unbinds the block method in
    /// a stop; the entry finds no resume point and the frame runs
    /// interpreted, the answer right.
    @Test func aBlockUnboundBetweenTheActivationAndTheEntryRunsInterpreted() throws {
        let way = BlockWay.all[1]
        let rt = try hotRuntime(blockSrc, blocksOf: [way.name], ticks: 1 << 20, calls: 65535, start: false)
        let block = try #require(rt.blockMethods(of: way.name).first)
        let box = EntryHookBox(rt.vm, block, kind: jitBlockEntryHookKind)
        box.install()
        rt.start()
        let p = rt.spawn("way\(way.name):", [Oop(smallInteger: 1000)])
        if eventually(underThreadSanitizer ? 600 : 120, margin: "blockEntry.unbound.inside", { box.inside.load(ordering: .acquiring) }) {
            _ = rt.vm.unbindNativeForTest([block])
        }
        box.release.store(true, ordering: .releasing)
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.unbound.end")
        rt.vm.setNativeWrapperHook(nil)
        rt.vm.withWorldStopped {}
        print("block unbound-at-entry fired=\(box.fired.load(ordering: .relaxed)) answer=\(rt.result(p)) bound=\(rt.vm.isNativeBound(block)) blockEntered=\(rt.hot.blockEntered) blockInterpreted=\(rt.hot.blockInterpreted) \(rt.hotLine)")
        #expect(box.fired.load(ordering: .relaxed) && rt.result(p) == 1000)
        #expect(rt.hot.declinedNoResume >= 1 && rt.hot.blockInterpreted >= 1 && !rt.vm.isNativeBound(block), "\(rt.hotLine)")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// An entered block returns non-locally through its interpreted home:
    /// `home` interpreted answers 7 from its bound block, n times.
    @Test func anEnteredBlockReturnsNonLocallyThroughItsInterpretedHome() throws {
        let rt = try hotRuntime(blockSrc, blocksOf: ["BWNlr"], ticks: 1 << 20, calls: 65535)
        let p = rt.spawn("nlr:", [Oop(smallInteger: 5000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.nlr.end")
        rt.vm.withWorldStopped {}
        print("block nlr answer=\(rt.result(p)) blockEntered=\(rt.hot.blockEntered) \(rt.hotLine)")
        #expect(rt.result(p) == 7 * 5000)
        #expect(rt.hot.blockEntered > 4000, "\(rt.hotLine)")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// An entered block reads and writes its home's temp vector and reads
    /// its copied value: n bumps of 3 answer 3n.
    @Test func anEnteredBlockReadsAndWritesItsHomesTempVectorAndCopiedValues() throws {
        let rt = try hotRuntime(blockSrc, blocksOf: ["BWTv"], ticks: 1 << 20, calls: 65535)
        let p = rt.spawn("tv:", [Oop(smallInteger: 5000)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.tv.end")
        rt.vm.withWorldStopped {}
        print("block tv answer=\(rt.result(p)) blockEntered=\(rt.hot.blockEntered) \(rt.hotLine)")
        #expect(rt.result(p) == 3 * 5000)
        #expect(rt.hot.blockEntered > 4000, "\(rt.hotLine)")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// An error raised and an `ensure:` run through entered blocks (above):
    /// each round answers 1007, the ensure block ran, the handler answered.
    @Test func anErrorAndAnEnsureRunThroughEnteredBlocks() throws {
        let rt = try hotRuntime(blockEnsureSrc, blocksOf: ["BWEx"], ticks: 1 << 20, calls: 65535)
        let p = rt.spawn("guardedLoop:", [Oop(smallInteger: 500)])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.ensure.end")
        rt.vm.withWorldStopped {}
        print("block ensure answer=\(rt.result(p)) blockEntered=\(rt.hot.blockEntered) \(rt.hotLine)")
        #expect(rt.result(p) == 1007 * 500)
        #expect(rt.hot.blockEntered >= 500, "blockEntered=\(rt.hot.blockEntered) \(rt.hotLine)")
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
    }

    /// `jitNoFlushAfterPublication` through a block: a block bound while
    /// the program runs is entered at its next `value` whether or not the
    /// worker's caches are flushed (a block's activation reads no lookup
    /// cache), where a send's entry needs the flush (part 3a's
    /// `withoutTheFlushABoundMethodInTheCacheIsNeverEntered`). `run:`
    /// interpreted loops on its block until the flag; the block is asked
    /// for and published by the test's own steps.
    func boundWhileRunning(noFlush: Bool) throws -> (answer: Int64, h: NativeJitWorkerCounters) {
        let src = blockSrc + """

        class BWFlag Object 0
        method UndefinedObject flagLoop: temps=0
          push_lit @BWFlag
          send basicNew 0
          push_temp 0
          send run: 1
          return_top
        end
        method BWFlag run: temps=1
          push_int 0
          store_temp 1
        again:
          push_temp 0
          push_int 1
          at
          is_nil
          jump_if_false done
          push_temp 1
          push_closure b 0
          push_int 1
          value1
          add
          store_temp 1
          jump again
        done:
          push_temp 1
          return_top
        block b args=1 copied=0 temps=0
          push_temp 0
          block_return
        end
        """
        let rt = try hotRuntime(src, ticks: 1 << 20, calls: 65535, start: false) { c in c.nativeCompileSwitches.jitNoFlushAfterPublication = noFlush }
        let block = try #require(rt.blockMethods(of: "BWFlag").first)
        rt.start()
        let flag = rt.vm.newArray(1)
        let p = rt.spawn("flagLoop:", [flag])
        _ = eventually(60, margin: "blockEntry.flush.running") { rt.vm.liveProcessCount > 0 }
        #expect(rt.vm.jitAskForTest(block))
        rt.compileAll()
        let bound = eventually(underThreadSanitizer ? 600 : 120, margin: "blockEntry.flush.bound") { rt.vm.isNativeBound(block) }
        // The program runs until a block entry was counted, then the flag
        // (read after a stop, so the workers' counters are whole); a ceiling.
        var entered: UInt64 = 0
        let t0 = now()
        while entered == 0 && now() &- t0 < (underThreadSanitizer ? 600 : 120) * 1_000_000_000 {
            usleep(2000)
            rt.vm.withWorldStopped {}
            entered = rt.vm.nativeJitWorkerCounters.blockEntered
        }
        rt.spawn("raise:", [flag])
        rt.waitAllTerminated(underThreadSanitizer ? 600 : 120, margin: "blockEntry.flush.end")
        rt.vm.withWorldStopped {}
        let r = (rt.result(p), rt.hot)
        print("block bound-while-running noFlush=\(noFlush) bound=\(bound) answer=\(r.0) blockEntered=\(r.1.blockEntered) \(rt.hotLine)")
        #expect(bound)
        #expect(rt.nativeVerifierFailures == 0, "\(rt.nativeMessages)")
        rt.stop()
        return r
    }

    @Test func aBlockBoundWhileTheProgramRunsIsEnteredAtItsNextValue() throws {
        let r = try boundWhileRunning(noFlush: false)
        #expect(r.answer > 0 && r.h.blockEntered > 0, "\(r.h)")
    }

    @Test func withoutTheFlushABlockIsStillEnteredAtItsNextValue() throws {
        let r = try boundWhileRunning(noFlush: true)
        #expect(r.answer > 0 && r.h.flushes == 0 && r.h.blockEntered > 0, "\(r.h)")
    }
}
