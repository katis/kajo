import Foundation
import KajoApp
import KajoAppDevelopment
import KajoVM

/// Typing on an idle Mac under the hot JIT, part 1 (docs/modules/
/// typing-idle.md): a record of each key of `mode=devsession`'s typing and
/// a line for each frame gap of the window, kept in memory during the
/// window (arrays reserved before it) and written after it to a file beside
/// the row (`keys-<tag>-<run>.txt` in `outdir`), never to the console.
/// `keyrecords=0` turns them off.
///
/// What a key's record holds, each read on the main thread:
///  - its times (uptime ns): `t0` read before the key is typed, `ret` when
///    `typeKey` returned (the key event's whole synchronous handling, the
///    event turn inside it), `col` when the image's `setStyles` call for it
///    reached the host, `draw` the text view's first draw after `col`;
///  - the main thread's turns that overlap [t0, col] (`ShellRuntime.onTurn`
///    gives each after it ran: its kind and `ShellTurn`);
///  - the main thread's CPU, cycles and instructions on each core kind over
///    [t0, col] (`ThreadCounts`, the kernel's per-thread counters);
///  - worker 0's counters and the VM's atomic words over [t0, col]
///    (`ShellVM.mainWorkerSample`, read with no stop; why that is sound is
///    said there) with the compile thread's CPU from the kernel;
///  - the frames missed between this key's `t0` and the next key's, with
///    the first long gap's two timestamps.
@MainActor final class KeyRecorder {
    struct Key {
        var t0: UInt64 = 0, ret: UInt64 = 0, col: UInt64 = 0, draw: UInt64 = 0
        var before = ShellMainSample(), at = ShellMainSample()
        var thBefore = ThreadCounts(), thAt = ThreadCounts()
    }
    struct TurnRecord {
        let start: UInt64, end: UInt64
        let kind: TurnKind
        let turn: ShellTurn
    }
    struct ViewRecord {
        let at: UInt64
        let name: String
    }

    let sample: () -> ShellMainSample
    let thread: () -> ThreadCounts
    var keys: [Key] = []
    var turns: [TurnRecord] = []
    var views: [ViewRecord] = []
    /// Keys not coloured yet start at `firstUncoloured`; coloured keys not
    /// drawn yet at `firstUndrawn` (the existing measurement's rule: one
    /// `setStyles` colours every key typed before it, one draw shows every
    /// key coloured before it).
    var firstUncoloured = 0
    var firstUndrawn = 0

    init(keys capacity: Int, sample: @escaping () -> ShellMainSample, thread: @escaping () -> ThreadCounts) {
        self.sample = sample
        self.thread = thread
        keys.reserveCapacity(capacity + 1)
        turns.reserveCapacity(40_000)
        views.reserveCapacity(4_000)
    }

    /// Before a key is typed: its counters, then its `t0` (the reads are
    /// outside the key's time).
    func keyStart() {
        var k = Key()
        k.before = sample()
        k.thBefore = thread()
        k.t0 = ShellVM.now()
        keys.append(k)
    }

    /// `typeKey` returned (or refused: the key is dropped, as the existing
    /// measurement drops it).
    func keyReturned(typed: Bool) {
        guard !keys.isEmpty else { return }
        if !typed { keys.removeLast(); return }
        keys[keys.count - 1].ret = ShellVM.now()
    }

    /// The typed view's `setStyles` reached the host at `now`: every key not
    /// coloured yet is coloured now; their counters are read after `now`.
    func coloured(_ now: UInt64) {
        guard firstUncoloured < keys.count else { return }
        let s = sample(), th = thread()
        for i in firstUncoloured..<keys.count {
            keys[i].col = now
            keys[i].at = s
            keys[i].thAt = th
        }
        firstUncoloured = keys.count
    }

    /// The typed view drew at `now`: every key coloured and not drawn is on
    /// the screen.
    func drawn(_ now: UInt64) {
        while firstUndrawn < firstUncoloured {
            keys[firstUndrawn].draw = now
            firstUndrawn += 1
        }
    }

    /// A main turn ended now (`onTurn`).
    func turn(_ t: ShellTurn, _ kind: TurnKind, end: UInt64) {
        turns.append(TurnRecord(start: end &- t.ns, end: end, kind: kind, turn: t))
    }

    /// A view call reached the host at `at`.
    func view(_ name: String, at: UInt64) {
        views.append(ViewRecord(at: at, name: name))
    }

    // MARK: the file

    /// One frame gap of the window over 1.5 nominal intervals.
    struct Gap: Equatable {
        let from: Double, to: Double
        let missed: Int
    }

    /// The window's long gaps, edges included as `FrameAccount` counts them.
    static func gaps(frames: [Double], start: Double, end: Double, nominalHz: Double) -> [Gap] {
        let nominal = 1 / nominalHz
        let points = [start] + frames.filter { $0 >= start && $0 <= end } + [end]
        var out: [Gap] = []
        for i in 1..<points.count {
            let g = points[i] - points[i - 1]
            if g > 1.5 * nominal { out.append(Gap(from: points[i - 1], to: points[i], missed: max(0, Int((g / nominal).rounded()) - 1))) }
        }
        return out
    }

    /// The record's lines: a header, a `key` line a key, a `gap` line a gap.
    /// Times are ms from the window's start (`startS`, uptime seconds).
    func lines(frames: [Double], startS: Double, endS: Double, nominalHz: Double, header: String) -> [String] {
        let w0 = startS
        func ms(_ ns: UInt64) -> String { ns == 0 ? "-" : f3(Double(ns) / 1e6 - w0 * 1e3) }
        func msS(_ s: Double) -> String { f3((s - w0) * 1e3) }
        func dur(_ a: UInt64, _ b: UInt64) -> String { a == 0 || b == 0 || b < a ? "-" : f3(Double(b - a) / 1e6) }
        let gs = KeyRecorder.gaps(frames: frames, start: startS, end: endS, nominalHz: nominalHz)
        var out = ["# keyrecords " + header + " keys=\(keys.count) turns=\(turns.count) views=\(views.count) gaps=\(gs.count)"]
        let nominal = 1 / nominalHz
        for (i, k) in keys.enumerated() {
            let next = i + 1 < keys.count ? Double(keys[i + 1].t0) / 1e9 : endS
            let a = Double(k.t0) / 1e9
            let mine = gs.filter { $0.from >= a && $0.from < next }
            let colEnd = k.col == 0 ? k.ret : k.col
            let ts = turns.filter { $0.end > k.t0 && $0.start < colEnd }
            var tn: UInt64 = 0, tc: UInt64 = 0, ew: UInt64 = 0, lw: UInt64 = 0, park: UInt64 = 0, stop: UInt64 = 0, young: UInt64 = 0
            var slices = 0, pre = false
            for t in ts {
                tn &+= t.turn.ns; tc &+= t.turn.cpuNs; ew &+= t.turn.enterWaitNs; lw &+= t.turn.leaveWaitNs
                park &+= t.turn.parkNs; stop &+= t.turn.stopNs; young &+= t.turn.youngNs
                slices += t.turn.slices
                if t.turn.preempted { pre = true }
            }
            let colTurn = k.col == 0 ? -1 : (ts.firstIndex { $0.start <= k.col && k.col <= $0.end } ?? -1)
            let kinds = ts.isEmpty ? "-" : ts.map { $0.kind == .event ? "e" : $0.kind == .tick ? "t" : "w" }.joined()
            let first = ts.first
            let b = k.before, c = k.at
            func d(_ x: UInt64, _ y: UInt64) -> UInt64 { y >= x ? y - x : 0 }
            let th = k.thAt.since(k.thBefore)
            var l = "key i=\(i) t0=\(ms(k.t0)) ret=\(ms(k.ret)) col=\(ms(k.col)) draw=\(ms(k.draw))"
            l += " col_ms=\(dur(k.t0, k.col)) draw_ms=\(dur(k.t0, k.draw)) ret_ms=\(dur(k.t0, k.ret))"
            l += " turns=\(ts.count) kinds=\(kinds) col_turn=\(colTurn)"
            l += " first_start=\(first.map { ms($0.start) } ?? "-") first_end=\(first.map { ms($0.end) } ?? "-")"
            l += " first_preempted=\(first.map { $0.turn.preempted ? 1 : 0 } ?? 0) first_slices=\(first?.turn.slices ?? 0)"
            l += " turn_ns=\(tn) turn_cpu_ns=\(tc) enter_wait_ns=\(ew) leave_wait_ns=\(lw) park_ns=\(park) stop_ns=\(stop) young_ns=\(young)"
            l += " slices=\(slices) preempted=\(pre ? 1 : 0)"
            l += " th_ok=\(th.ok && k.col != 0 ? 1 : 0) th_p_ns=\(th.pCpuNs) th_e_ns=\(th.eCpuNs) th_p_cyc=\(th.pCycles) th_e_cyc=\(th.eCycles)"
            l += " th_p_ins=\(th.pInstr) th_e_ins=\(th.eInstr)"
            l += " jit=\(c.jit ? 1 : 0) sends=\(d(b.sends, c.sends)) cache_misses=\(d(b.cacheMisses, c.cacheMisses)) cache_flushes=\(d(b.cacheFlushes, c.cacheFlushes))"
            l += " flushes=\(d(b.flushes, c.flushes)) entry_misses=\(d(b.entryMisses, c.entryMisses)) entered=\(d(b.entered, c.entered))"
            l += " block_entered=\(d(b.blockEntered, c.blockEntered)) block_interp=\(d(b.blockInterpreted, c.blockInterpreted))"
            l += " dec_native=\(d(b.declinedInNative, c.declinedInNative)) dec_step=\(d(b.declinedStepping, c.declinedStepping))"
            l += " dec_intr=\(d(b.declinedInterrupt, c.declinedInterrupt)) dec_host=\(d(b.declinedHost, c.declinedHost))"
            l += " dec_noresume=\(d(b.declinedNoResume, c.declinedNoResume)) dec_other=\(d(b.declinedOther, c.declinedOther))"
            l += " ticks=\(d(b.ticks, c.ticks)) calls=\(d(b.calls, c.calls))"
            l += " n_entries=\(d(b.nativeEntries, c.nativeEntries)) to_interp=\(d(b.toInterpreterUnbound, c.toInterpreterUnbound))"
            l += " to_native_poll=\(d(b.toNativeAtPoll, c.toNativeAtPoll)) to_native_ret=\(d(b.toNativeAtReturn, c.toNativeAtReturn))"
            l += " n_sends=\(d(b.nativeSends, c.nativeSends)) slow_calls=\(d(b.slowCalls, c.slowCalls))"
            l += " pub0=\(b.published) pub=\(d(b.published, c.published)) groups=\(d(b.groupsPublished, c.groupsPublished))"
            l += " sp_cont=\(d(b.safepointContended, c.safepointContended)) sched_cont=\(d(b.schedContended, c.schedContended))"
            l += " cc_cpu_ns=\(d(b.compileCpuNs, c.compileCpuNs)) cc_run0=\(b.compileRunning ? 1 : 0) cc_run1=\(c.compileRunning ? 1 : 0)"
            l += " missed_next=\(mine.reduce(0) { $0 + $1.missed }) gaps_next=\(mine.count)"
            l += " gap_from=\(mine.first.map { msS($0.from) } ?? "-") gap_to=\(mine.first.map { msS($0.to) } ?? "-")"
            out.append(l)
        }
        for (n, g) in gs.enumerated() {
            let toNs = UInt64(g.to * 1e9), fromNs = UInt64(g.from * 1e9)
            // The frame that did not come was due one nominal interval after
            // the gap's start: the turn and the key that held the main thread
            // then, if any.
            let dueNs = UInt64((g.from + nominal) * 1e9)
            let lastTurn = turns.last { $0.start < toNs }
            let inTurn = turns.contains { $0.start <= dueNs && dueNs <= $0.end }
            let lastView = views.last { $0.at < toNs }
            let key = keys.lastIndex { Double($0.t0) / 1e9 <= g.from }
            let inKey = keys.contains { $0.ret != 0 && $0.t0 <= dueNs && dueNs <= $0.ret }
            let turnsIn = turns.filter { $0.end > fromNs && $0.start < toNs }.count
            var l = "gap n=\(n) from=\(msS(g.from)) to=\(msS(g.to)) ms=\(f3((g.to - g.from) * 1e3)) missed=\(g.missed)"
            l += " key=\(key.map(String.init) ?? "-") due_in_key=\(inKey ? 1 : 0) due_in_turn=\(inTurn ? 1 : 0) turns_in=\(turnsIn)"
            if let t = lastTurn {
                l += " last_turn_kind=\(t.kind.rawValue) last_turn_start=\(ms(t.start)) last_turn_end=\(ms(t.end)) last_turn_preempted=\(t.turn.preempted ? 1 : 0)"
            } else {
                l += " last_turn_kind=- last_turn_start=- last_turn_end=- last_turn_preempted=0"
            }
            l += " last_view=\(lastView?.name ?? "-") last_view_at=\(lastView.map { ms($0.at) } ?? "-")"
            out.append(l)
        }
        return out
    }
}
