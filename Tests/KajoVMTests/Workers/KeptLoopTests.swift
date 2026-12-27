import Foundation
import Testing
@testable import KajoVM

// What a worker keeps across a stop, met by a program and not made by a hook
// (docs/modules/kept-across-stops.md, "With no stress flag"): six Processes
// send a message nothing understands and compare what the handler answers,
// while the host stops the world. Before the fix a release build ended with
// signal 11 within ten stops; the broken variant does (by hand:
// KAJO_KEPT_LOOP_BROKEN=1).
//
// The sizes matter. The Array of three arguments is 32 bytes and the Message
// 24. The pair, 56 bytes, leaves 40 of the 64 KB nursery's 48 KB eden: the
// Array always fits and the Message never does, so every full eden is met
// with an Array kept. With two arguments (24 and 24) the pair divides the
// eden, and none is.

private let keptLoopSrc = """
method Message arguments temps=0
  push_ivar 1
  return_top
end
method UndefinedObject doesNotUnderstand: temps=0
  push_temp 0
  send arguments 0
  return_top
end
; Answers -1 after n sends, or the first i whose arguments were wrong.
method UndefinedObject loop: temps=1
  push_int 1
  store_temp 1
next:
  push_temp 1
  push_temp 0
  le
  jump_if_false done
  push_nil
  push_temp 1
  push_int 42
  push_int 43
  send zork:with:with: 3
  push_int 1
  send at: 1
  push_temp 1
  eq
  jump_if_false wrong
  push_temp 1
  push_int 1
  add
  store_temp 1
  jump next
wrong:
  push_temp 1
  return_top
done:
  push_int -1
  return_top
end
"""

/// Rounds of six Processes until three of the host's stops found a worker that
/// keeps an object, forty rounds at most. A stop comes after the young collections have opened six
/// rounds more (two collections), so the edens fill between stops.
private func keptLoop(_ stop: KeptStop, _ configure: (inout KeptTestSwitches) -> Void = { _ in }) throws {
    let sends: Int64 = 20_000
    let rt = try Runtime(keptLoopSrc, background: 6, configure: { c in
        c.nursery.bytes = 64 << 10
        configure(&c.keptSwitches)
    }, native: false)
    let vm = rt.vm.state
    let y = try #require(unsafe vm.pointee.young)
    #expect(unsafe vm.pointee.nursery!.pointee.config.edenBytes % 56 == 40, "the eden's size: the Array would meet the full eden")
    func opened() -> UInt64 { UInt64(unsafe y.pointee.roundSerial.pointee.load(ordering: .acquiring)) }
    var rounds = 0, stops = 0, met = 0, quiet = false, answers: [String] = [], wrong = 0
    while met < 3 && rounds < 40 && wrong == 0 && !quiet {
        rounds += 1
        let ps = (0..<6).map { _ in rt.spawn("loop:", [Oop(smallInteger: sends)]) }
        while rt.vm.liveProcessCount > 0 {
            let from = opened()
            quiet = !eventually(underThreadSanitizer ? 600 : 120) { opened() >= from + 6 || rt.vm.liveProcessCount == 0 }
            #expect(!quiet, "no collection and no Process ended: \(rt.vm.liveProcessCount) live after \(stops) stops")
            if quiet { break }
            unsafe rt.vm.host { w in
                _ = unsafe stopWorld(vm, w, retry: true) { s in
                    if unsafe (0..<vm.pointee.workerCount).contains(where: { unsafe vm.worker($0).pointee.kept != 0 }) { met += 1 }
                    if stop == .full { unsafe fullCollection(vm, s) } else { unsafe youngPause(vm, w, s, full: false) }
                }
            }
            stops += 1
        }
        answers = ps.map { rt.vm.result(of: $0) }.map { $0.isSmallInteger ? "\($0.smallIntegerValue)" : "\($0)" }
        wrong += answers.filter { $0 != "-1" }.count
        for p in ps where rt.vm.error(of: p) != nil { print("kept-loop error: \(String(describing: rt.vm.error(of: p)))") }
    }
    let kept = rt.vm.counters[.keptRoots]
    print("kept-loop stop=\(stop) rounds=\(rounds) sends=6x\(sends) stops=\(stops) metAKeptObject=\(met) keptRoots=\(kept) wrong=\(wrong) last=\(answers)")
    #expect(met >= 3, "three stops did not meet a kept object")
    #expect(wrong == 0)
    rt.stop()
}

@Suite(.serialized)
struct KeptLoopTests {
    @Test(arguments: [KeptStop.full, .scavenge])
    func threeArgumentsAreWholeUnderRealStops(_ stop: KeptStop) throws { try keptLoop(stop) }

    /// By hand: a wrong answer, an assertion (a debug build) or signal 11.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["KAJO_KEPT_LOOP_BROKEN"] != nil))
    func theBrokenVariantByHand() throws { try keptLoop(.full) { $0.stopIgnoresKept = true } }
}
