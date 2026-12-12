// Serving under the JIT (docs/modules/jit-serving.md, step 1): what the
// tests of a serving target read of its native engine, to show that a
// protocol operation met compiled code (a test that passes interpreted
// proves nothing there). Internal: only a test that imports KajoVM
// `@testable` sees it. Everything is read inside one host stop, where every
// worker, the compile thread included, is parked or outside the VM, so the
// workers' own counters and the bound list are still.

/// One look at a VM's native engine.
struct ShellNativeLook: Sendable {
    /// `Class>>selector` of every method bound (by the compile thread or a
    /// module), in the bound list's order.
    var bound: [String] = []
    /// The workers' part 3a and 3b counters, summed: entries at a send
    /// (`entered`), at a block (`blockEntered`), ticks, requests.
    var jit = NativeJitWorkerCounters()
    /// The workers' native engine counters, summed: native sends, the
    /// interpreter leaving for native code at a poll, entries.
    var native = NativeCounters()
    /// Groups the compile thread (or a late binding) published.
    var groupsPublished: UInt64 = 0
    /// Methods unbound because they died (a final mark's or a full
    /// collection's death pass) or were forwarded.
    var unboundDeath: UInt64 = 0
    var unboundForward: UInt64 = 0
    /// Native return markers on each Process's stack, by Process id: a
    /// context word that holds one, or a Context whose marker field does (a
    /// frame activated above a native caller, or a native frame's Context).
    var markers: [Int64: Int] = [:]
    /// Each Process's place, by id, for a failure's message: the worker it
    /// runs on (-1: none), its affinity (1: main), its state, and the method
    /// of its top frame.
    var places: [Int64: String] = [:]
    /// Whether each Process that is on a worker in the look runs inside
    /// native code, by id: its worker's code epoch word is not quiescent
    /// (the word is stored around the driver's native entry only, so it
    /// says that this Process's own frames run compiled code, which no
    /// other Process's evaluate can make true; the Mac apps' module, step
    /// 0a). A Process on no worker has no entry.
    var inside: [Int64: Bool] = [:]

    func isBound(_ name: String) -> Bool { bound.contains(name) }
}

extension ShellVM {
    /// The native engine as it stands, read in a host stop.
    func nativeLook() -> ShellNativeLook {
        var look = ShellNativeLook()
        let om = image.om
        vm.withWorldStopped {
            let s = unsafe vm.state
            if let b = unsafe s.pointee.native {
                for e in unsafe b.pointee.bound.pointee.entries {
                    look.bound.append(image.methodName(Oop(raw: e.oop)) ?? "?")
                }
            }
            look.jit = unsafe nativeJitWorkerTotals(s)
            look.native = vm.nativeCounters
            let v = vm.counters
            look.groupsPublished = v[.nativeGroupsPublished]
            look.unboundDeath = v[.nativeUnboundDeath]
            look.unboundForward = v[.nativeUnboundForward]
            unsafe schedLock(s)
            for i in unsafe 0..<s.pointee.sched.pointee.recordHighWater {
                let r = unsafe records(s, i)
                let p = unsafe r.pointee.process
                guard p != .none, let base = unsafe r.pointee.base else { continue }
                let id = om.load(p, ProcessLayout.id)
                guard id.isSmallInteger else { continue }
                // A Process on a worker in a host stop is parked at a poll
                // with its registers in the worker; one off its worker has
                // them in its object.
                let w = unsafe r.pointee.runningOn
                var h = unsafe w >= 0 ? s.worker(w).pointee.interp.regs.hdr : intSlot(om, p, ProcessLayout.hdr)
                let top = unsafe w >= 0 ? s.worker(w).pointee.interp.regs.sp : intSlot(om, p, ProcessLayout.sp)
                var n = 0
                var guardCount = 0
                while h > 0 && h + Frame.context <= top && guardCount < 100_000 {
                    guardCount += 1
                    let cw = unsafe base[h + Frame.context]
                    if cw & 1 != 0 && untagged(cw) >= nativeMarkerBase {
                        n += 1
                    } else if cw & Oop.objectTagMask == 0, cw != 0, om.classIndex(of: Oop(raw: cw)) == WellKnown.context {
                        let mk = om.load(Oop(raw: cw), ContextLayout.marker)
                        if mk.isSmallInteger && mk.smallIntegerValue >= Int64(nativeMarkerBase) { n += 1 }
                    }
                    guard let c = unsafe callerHeader(base, h), c < h else { break }
                    h = c
                }
                if n > 0 { look.markers[id.smallIntegerValue] = n }
                if w >= 0 { look.inside[id.smallIntegerValue] = vm.nativeCodeEpochWord(worker: Int(w)) != codeQuiescent }
                let th = unsafe w >= 0 ? s.worker(w).pointee.interp.regs.hdr : intSlot(om, p, ProcessLayout.hdr)
                let meth = unsafe th > 0 ? Oop(raw: base[th + Frame.method]) : Oop.none
                look.places[id.smallIntegerValue] = "worker=\(w) affinity=\(om.load(p, ProcessLayout.affinity).smallIntegerValue) state=\(om.load(p, ProcessLayout.state).smallIntegerValue) top=\(image.methodName(meth) ?? "-")"
            }
            unsafe schedUnlock(s)
        }
        return look
    }
}
