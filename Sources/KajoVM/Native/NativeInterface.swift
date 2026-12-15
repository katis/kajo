// AOT 1 (docs/modules/aot.md): the interface native code calls the VM
// through, and the driver above both engines.
//
// Every wrapper is a C-callable function of scalars: the worker, the pc as
// a bytecode offset, the registers sp, fp and hdr as pointers, and the
// instruction's operands. It turns the pc into the bytecode pointer the
// VM's slow paths take (from the frame's method, read now), runs the very
// slow path the dispatch loop runs for that instruction, and answers where
// native code goes on (`nativeContinue`):
//
//   - nil: return to the driver. The state stopped running (the Process
//     left, returned or failed), or the next frame is not native (its
//     method has no binding, its pc is no resume point, its depth is not
//     the traced one there); then the registers are saved for the
//     interpreter.
//   - `nativeCont` (1): the same frame at the expected pc with the traced
//     depth: native code goes on inline, re-reading its operands from the
//     frame.
//   - a function: tail-call it with the frame, the top of its operands
//     and the pc in the worker's `native.out` (rule 6: native code takes
//     fp, hdr and the value from what the VM answered).
//
// Nothing here allocates a Swift object or retains one (`just arc-check`).

/// The answer "go on inline".
var nativeCont: UnsafeRawPointer {
    @inline(__always) get { unsafe UnsafeRawPointer(bitPattern: 1).unsafelyUnwrapped }
}

typealias NP = UnsafeMutablePointer<UInt64>
typealias NativeAnswer = UnsafeRawPointer?

@_transparent
func nState(_ w: UnsafeMutableRawPointer) -> StatePointer { unsafe w.assumingMemoryBound(to: InterpreterState.self) }

/// The running method's bytecodes base for a frame header.
@inline(__always)
func nCode(_ s: StatePointer, _ hdr: NP) -> UnsafePointer<UInt8> {
    let om = unsafe s.pointee.om
    return unsafe om.bytesBase(om.load(Oop(raw: hdr.pointee), MethodLayout.bytecodes))
}

// MARK: - where to go on

/// The resume function and pc for registers `r` of a frame, or nil when
/// native code cannot continue it: no binding, a pc that is not a resume
/// point of the method's group, an operand depth other than the traced
/// one. `entry` answers the pc the function takes.
@inline(__always)
func nativeResume(_ s: StatePointer, _ r: Regs) -> (fn: UnsafeRawPointer, pc: UInt64)? {
    let w = unsafe workerOf(s)
    guard let table = unsafe w.pointee.native.table, unsafe r.hdr != s.pointee.stackBase,
          unsafe r.pc != UnsafePointer(s.pointee.leaveCode) else { return nil }
    guard let g = unsafe nativeGroup(table, r.hdr.pointee) else { return nil }
    let pc = unsafe r.pc - r.code
    guard pc >= 0, unsafe pc < Int(g.load(fromByteOffset: GroupOffset.codeLen, as: UInt64.self)) else { return nil }
    let depths = unsafe g.load(fromByteOffset: GroupOffset.depth, as: UnsafePointer<Int16>.self)
    guard unsafe Int(depths[pc]) == r.sp - r.hdr - (Frame.headerWords - 1) else { return nil }
    let rx = unsafe g.load(fromByteOffset: GroupOffset.rx, as: UnsafePointer<Int32>.self)
    let i = unsafe rx[pc]
    if i >= 0 {
        // The native tier's core, part 2: the one resume table (`i` is an
        // index of it, in the range of the group's unit).
        let e = unsafe w.pointee.native.resume.unsafelyUnwrapped + Int(i) * ResumeOffset.stride
        return unsafe (e.load(fromByteOffset: ResumeOffset.fn, as: UnsafeRawPointer.self),
                       UInt64(e.load(fromByteOffset: ResumeOffset.pc, as: UInt32.self)))
    }
    return unsafe (g.load(fromByteOffset: GroupOffset.cold, as: UnsafeRawPointer.self), UInt64(pc))
}

/// Rule 11: a Process that steps runs interpreted (an interrupt is run by
/// `runSlice` before the driver starts, and delivered at polls).
@inline(__always)
func nativeStepping(_ s: StatePointer) -> Bool {
    let w = unsafe workerOf(s)
    guard let vm = unsafe w.pointee.vm, unsafe w.pointee.record >= 0 else { return false }
    return unsafe records(vm, w.pointee.record).pointee.stepMode != 0
}

/// Where native code goes on after a slow path answered `r`, from a frame
/// whose header index was `h0` and whose next instruction was at
/// `expected`. Marks a frame the slow path activated directly above the
/// native one (its return then resumes the caller natively, as a native
/// send's frame does).
@inline(never)
func nativeContinue(_ s: StatePointer, _ r: Regs, _ h0: Int, _ expected: UInt64) -> NativeAnswer {
    if unsafe s.pointee.exit != .running { return nil }
    let w = unsafe workerOf(s)
    unsafe w.pointee.native.counters.slowCalls &+= 1
    if unsafe r.pc == UnsafePointer(s.pointee.leaveCode) { return nil }  // saved by whoever left
    let base = unsafe s.pointee.stackBase
    if unsafe nativeStepping(s) {
        unsafe save(s, r.pc, r.sp, r.fp, r.hdr)
        unsafe w.pointee.native.counters.toInterpreterStepping &+= 1
        return nil
    }
    guard let (fn, pc) = unsafe nativeResume(s, r) else {
        // An interpreted frame the slow path activated above this one (its return leaves for the driver); part 3a: a call.
        unsafe markCaller(s, r, h0)
        if let j = unsafe w.pointee.jit, unsafe r.hdr - base > h0 { unsafe jitCallOut(s, j, r.hdr.pointee) }
        unsafe save(s, r.pc, r.sp, r.fp, r.hdr)
        unsafe w.pointee.native.counters.toInterpreterUnbound &+= 1
        return nil
    }
    // No refresh of the early answer's token here (`NativeGoOn`): a load
    // and a compare of its words cost `st-closures` a quarter of its cycles
    // at equal instructions (part 2's real-build run); the driver refreshes.
    if unsafe r.hdr - base == h0 && UInt64(r.pc - r.code) == expected { return unsafe nativeCont }
    unsafe w.pointee.native.out = NativeOut(fp: r.fp, hdr: r.hdr, v: r.sp.pointee, pc: pc)
    unsafe w.pointee.native.counters.resumes &+= 1
    return unsafe fn
}

/// A frame the VM activated with an empty context word directly above the
/// native frame at header `h0`, for a method with no native code, gets the
/// native marker of its caller's resume point (when the caller's group has
/// one there and the caller's depth after the return will be the traced
/// one): its return in the interpreter then leaves for the driver
/// (`returnSlow`), which resumes the caller natively. A native callee needs
/// none: a native return finds its caller's resume function by lookup.
@inline(__always)
func markCaller(_ s: StatePointer, _ r: Regs, _ h0: Int) {
    let base = unsafe s.pointee.stackBase
    guard unsafe r.hdr - base > h0, unsafe r.hdr[Frame.context] == Frame.emptyContext,
          unsafe r.hdr[Frame.callerHdr] == tagged(h0), h0 > 0,
          let table = unsafe workerOf(s).pointee.native.table,
          unsafe nativeGroup(table, r.hdr[Frame.method]) == nil,
          let g = unsafe nativeGroup(table, base[h0]) else { return }
    let pc = unsafe untagged(r.hdr[Frame.callerPC])
    guard pc >= 0, unsafe pc < Int(g.load(fromByteOffset: GroupOffset.codeLen, as: UInt64.self)) else { return }
    let i = unsafe g.load(fromByteOffset: GroupOffset.rx, as: UnsafePointer<Int32>.self)[pc]
    let d = unsafe g.load(fromByteOffset: GroupOffset.depth, as: UnsafePointer<Int16>.self)[pc]
    guard i >= 0, unsafe Int(d) == (r.fp - base) - h0 - (Frame.headerWords - 1) else { return }
    unsafe r.hdr[Frame.context] = tagged(nativeMarkerBase &+ Int(i))
    unsafe workerOf(s).pointee.native.counters.markersSet &+= 1
}

// MARK: - the wrappers

/// Poll at a send (`pc` after it, `len` its length): the countdown ran out
/// or the flag is set. `nativeCont`: go on with the send, unpolled.
func nativePollSend(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ len: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    unsafe flushForPoll(s, nCode(s, hdr) + Int(pc), sp, fp, hdr)
    if unsafe pollSlow(s, rewind: Int(len)) { return nil }
    if unsafe nativeStepping(s) {
        // Rule 11: the interpreter runs the send again, polled.
        unsafe s.pointee.regs.pc &-= Int(len)
        unsafe workerOf(s).pointee.native.counters.toInterpreterStepping &+= 1
        return nil
    }
    // The native tier's core, part 3: a reuse waits for this worker's code
    // epoch: back to the driver, which stores it and runs the send again.
    if unsafe nativeEpochWanted(s) {
        unsafe s.pointee.regs.pc &-= Int(len)
        return nil
    }
    // Inlined sends, part 1a: after a stop that unbound a group (or with
    // the frame's line empty), back to the driver, which reads the line
    // and runs the send again.
    if unsafe nativePollMustLeave(s, hdr) {
        unsafe s.pointee.regs.pc &-= Int(len)
        return nil
    }
    // The frame stays as it was (a poll moves no frame): the send goes on.
    // Its registers here are the send's own (the pc after it, its operands
    // still on the stack), which no resume point has: never resolved.
    _ = h0
    return unsafe nativeCont
}

/// The bit of a VT_POLL_JUMP pc with which generated code asks to leave at
/// once (the lowering's `LEAVE_BIT`): inlined sends, part 1a, step 0, the
/// way out of a store's slow half when the frame's line has no group.
let nativeLeaveBit: UInt64 = 1 << 62

/// Poll at a backward jump (`pc` its target). With `nativeLeaveBit` in
/// `pc`: no poll, the registers saved at `pc` and the driver left for, as a
/// failed `nativeResume` does (`continue_cold` found no group).
func nativePollJump(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP) -> NativeAnswer {
    let s = unsafe nState(w)
    if pc & nativeLeaveBit != 0 {
        unsafe save(s, nCode(s, hdr) + Int(pc & ~nativeLeaveBit), sp, fp, hdr)
        if let vm = unsafe workerOf(s).pointee.vm { unsafe vm.count(.nativeColdNoGroup) }
        return nil
    }
    let h0 = unsafe hdr - s.pointee.stackBase
    unsafe flushForPoll(s, nCode(s, hdr) + Int(pc), sp, fp, hdr)
    if unsafe pollSlow(s, rewind: 0) { return nil }
    if unsafe nativeStepping(s) {
        unsafe workerOf(s).pointee.native.counters.toInterpreterStepping &+= 1
        return nil
    }
    // Part 3: as at a send (the registers are the jump target's).
    if unsafe nativeEpochWanted(s) { return nil }
    // Inlined sends, part 1a: as at a send.
    if unsafe nativePollMustLeave(s, hdr) { return nil }
    _ = h0
    return unsafe nativeCont
}

/// A lookup cache miss: the full lookup, the line filled; 0 when nothing
/// understands the selector. No pause. Part 3a: native code's cache.
func nativeLookup(_ w: UnsafeMutableRawPointer, _ cls: UInt64, _ sel: UInt64) -> UInt64 {
    unsafe lookupForNative(nState(w), cls, sel)
}

/// `doesNotUnderstand:` for the send that ended at `pc`.
func nativeDNU(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ sel: UInt64,
               _ argcLen: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    let r = unsafe doesNotUnderstand(s, nCode(s, hdr) + Int(pc), sp, fp, hdr, sel, Int(argcLen & 0xFF), Int(argcLen >> 8))
    return unsafe nativeContinue(s, r, h0, pc)
}

/// A send found `method` with no native code, or a primitive: the VM's
/// own invoke (primitive, activation primitive, or an interpreted frame).
func nativeInvoke(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ method: UInt64,
                  _ argcLen: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    let r = unsafe invoke(s, s.pointee.om, regsAt(s, nCode(s, hdr) + Int(pc), sp, fp, hdr), method, Int(argcLen & 0xFF),
                          Int(argcLen >> 8))
    if let hook = unsafe workerOf(s).pointee.nativeTier.wrapperHook { unsafe nativeWrapperHookAt(s, r, hook, .invoke, method) }
    return unsafe nativeContinue(s, r, h0, pc)
}

/// Part 3: a test's hook inside a wrapper (out of line: the tests only).
/// The registers the slow path answered are saved first, so the hook may
/// park the worker for a stop as a poll would.
@inline(never)
func nativeWrapperHookAt(_ s: StatePointer, _ r: Regs, _ hook: UnsafeMutablePointer<NativeWrapperHook>, _ kind: NativeWrapperKind,
                         _ method: UInt64) {
    if unsafe s.pointee.exit == .running && r.pc != UnsafePointer(s.pointee.leaveCode) { unsafe save(s, r.pc, r.sp, r.fp, r.hdr) }
    if let f = unsafe hook.pointee.at { unsafe f(hook.pointee.context, kind.rawValue, method) }
}

/// A native send that found no line in the lookup cache, or a method with
/// no native code or a primitive (`method` 0 when nothing understands it): the
/// VM's own send from the instruction that ended at `pc` (the count and
/// the poll done): the lookup, `doesNotUnderstand:`, the invoke. Never
/// answers `nativeCont`: the continuation at `pc` is the resume function
/// after the send.
func nativeSendSlow(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ sel: UInt64,
                    _ argcLen: UInt64, _ method: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    let argc = Int(argcLen & 0xFF), length = Int(argcLen >> 8)
    let code = unsafe nCode(s, hdr) + Int(pc)
    var m = method
    let om = unsafe s.pointee.om
    if m == 0 {
        m = unsafe lookupForNative(s, classIndexOf(om, (sp - argc).pointee), sel)
        if m == 0 {
            return unsafe nativeContinue(s, doesNotUnderstand(s, code, sp, fp, hdr, sel, argc, length), h0, UInt64.max)
        }
    }
    // The iPhone's speed on `walk`, part 2: a primitive method with no
    // native code runs as VT_PRIM runs one (`k_send_rest` takes the answer
    // "go on" at the send's resume point); the activation primitives hand
    // over a frame and go through `invoke`.
    let prim = untagged(om.loadAtomic(bodyOffset: om.stateWord(m), MethodLayout.primitive))
    if prim != 0 && (prim < ActivationPrimitive.first || prim > ActivationPrimitive.last) {
        unsafe workerOf(s).pointee.goOn.sendSlowPrims &+= 1; if let j = unsafe workerOf(s).pointee.jit { unsafe jitPrimCallOut(s, j, m) }
        return unsafe nativePrimitiveSend(s, code, sp, fp, hdr, m, prim, argc, length, pc, h0, viaSendSlow: true)
    }
    let r = unsafe invoke(s, om, regsAt(s, code, sp, fp, hdr), m, argc, length)
    return unsafe nativeContinue(s, r, h0, UInt64.max)
}

/// The iPhone's speed on `walk`, part 2 (docs/modules/iphone-walk.md):
/// VT_PRIM, from `k_prim`, the shared half of a primitive method's
/// activation (`pc` after the send, `sp` its top operand, `x` the
/// primitive's number << 16 | the send's length << 8 | argc). The VM's own
/// `primitiveSend` runs the primitive with every rule it keeps (the
/// registers saved first, the method held, a failure with and without
/// bytecodes, a suspension, a refused store, an exhausted heap); no
/// `regsAt`, no `invoke`, and on a plain success in the same frame no
/// `nativeContinue`.
func nativePrimitive(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ method: UInt64,
                     _ x: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    unsafe workerOf(s).pointee.goOn.primCalls &+= 1
    return unsafe nativePrimitiveSend(s, nCode(s, hdr) + Int(pc), sp, fp, hdr, method, Int(truncatingIfNeeded: x &>> 16),
                                      Int(x & 0xFF), Int((x &>> 8) & 0xFF), pc, h0, viaSendSlow: false)
}

/// `primitiveSend` for a native send that ended at `pc` (`code` its
/// pointer), then the answer. "Go on" with no `nativeContinue` when the
/// primitive answered in the same frame at `pc`, the Process still runs,
/// and no stop and no step came since the frame was checked (`NativeGoOn`:
/// that is what makes the caller's resume point the one native code may
/// take). Anything else is `nativeContinue`'s to decide.
@inline(__always)
func nativePrimitiveSend(_ s: StatePointer, _ code: UnsafePointer<UInt8>, _ sp: NP, _ fp: NP, _ hdr: NP, _ method: UInt64,
                         _ prim: Int, _ argc: Int, _ length: Int, _ pc: UInt64, _ h0: Int, viaSendSlow: Bool) -> NativeAnswer {
    let w = unsafe workerOf(s)
    let r = unsafe primitiveSend(s, code, sp, fp, hdr, method, prim &<< 8 | argc, length)
    if let hook = unsafe w.pointee.nativeTier.wrapperHook { unsafe nativeWrapperHookAt(s, r, hook, .invoke, method) }
    if unsafe s.pointee.exit == .running && r.hdr == hdr && r.pc != UnsafePointer(s.pointee.leaveCode)
        && UInt64(r.pc - r.code) == pc {
        if unsafe w.pointee.goOn.stops == w.pointee.goOn.checked {
            if viaSendSlow { unsafe w.pointee.goOn.sendSlowGoOn &+= 1 } else { unsafe w.pointee.goOn.primGoOn &+= 1 }
            return unsafe nativeCont
        }
        unsafe w.pointee.goOn.primAfterStop &+= 1
    } else {
        unsafe w.pointee.goOn.primOther &+= 1
    }
    return unsafe nativeContinue(s, r, h0, pc)
}

/// The broken variant `primitiveHelperNoSave` (by hand): VT_PRIM runs the
/// primitive with no save of the registers and no hold of its method (part
/// 1's cheating arm Hn). A failure goes the VM's way, through `invoke`.
func nativePrimitiveNoSave(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ method: UInt64,
                           _ x: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    let prim = Int(truncatingIfNeeded: x &>> 16), argc = Int(x & 0xFF), length = Int((x &>> 8) & 0xFF)
    unsafe workerOf(s).pointee.goOn.primCalls &+= 1
    unsafe s.pointee.counters.primitiveCalls &+= 1
    unsafe s.pointee.sendLength = length
    unsafe s.pointee.readOnlyFailure = .none
    let m = unsafe Machine(state: s)
    let call = unsafe PrimitiveCall(receiver: Oop(raw: (sp - argc).pointee), argc: argc,
                                    arg0: argc > 0 ? Oop(raw: (sp - argc + 1).pointee) : .none,
                                    arg1: argc > 1 ? Oop(raw: (sp - argc + 2).pointee) : .none)
    let result = primitive(prim, m, call)
    if unsafe result != .none && s.pointee.exit == .running && s.pointee.readOnlyFailure == .none {
        unsafe (sp - argc).pointee = result.raw
        return unsafe nativeCont
    }
    unsafe s.pointee.counters.primitiveCalls &-= 1
    let r = unsafe invoke(s, s.pointee.om, regsAt(s, nCode(s, hdr) + Int(pc), sp, fp, hdr), method, argc, length)
    return unsafe nativeContinue(s, r, h0, pc)
}

/// A special send whose inline fast path did not apply (`pc` after it).
func nativeSpecial(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ special: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    // Part 3: the block method of a closure receiver, for a test's hook
    // (before the send: it pops the receiver).
    var block: UInt64 = 0
    if unsafe workerOf(s).pointee.nativeTier.wrapperHook != nil {
        let om = unsafe s.pointee.om
        let rcv = unsafe Oop(raw: (sp - Int(special & 0xFF)).pointee)
        if rcv.isObject && om.classIndex(of: rcv) == WellKnown.blockClosure { block = om.load(rcv, ClosureLayout.method).raw }
    }
    let r = unsafe specialSend(s, nCode(s, hdr) + Int(pc), sp, fp, hdr, Int(special))
    if let hook = unsafe workerOf(s).pointee.nativeTier.wrapperHook { unsafe nativeWrapperHookAt(s, r, hook, .special, block) }
    return unsafe nativeContinue(s, r, h0, pc)
}

/// The instruction that starts at `pc`, run by the VM's own out-of-line
/// code for it, exactly as the dispatch loop calls it.
func nativeExec(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    let p = unsafe nCode(s, hdr) + Int(pc)
    let r: Regs
    var length = 1
    switch unsafe Opcode.decode(p.pointee)?.base {
    case .ext?:
        let next = unsafe Opcode.decode(p[2])?.base
        length = 2 &+ (next?.length ?? 0)
        r = unsafe extendedInstruction(s, p + 1, sp, fp, hdr)
    case .sendSuper?:
        length = 3
        r = unsafe superSend(s, p + 3, sp, fp, hdr, Int(p[1]), Int(p[2]), 3)
    case .pushClosure?:
        length = 3
        r = unsafe pushClosure(s, p + 3, sp, fp, hdr, Int(p[1]), Int(p[2]))
    case .pushNewArray?:
        length = 2
        r = unsafe pushNewArray(s, p + 2, sp, fp, hdr, Int(p[1]))
    case .nonlocalReturn?:
        r = unsafe nonLocalReturn(s, p + 1, sp, fp, hdr)
    case .storeIvar?:
        length = 2
        let n = unsafe Int(p[1])
        let rcv = unsafe fp.pointee
        let om = unsafe s.pointee.om
        if !canStore(om, rcv, n) {
            r = unsafe storeRefused(s, p + 2, sp, fp, hdr, rcv, n, 2, .storeIvar)
        } else {
            unsafe storeWithBarrier(s, om, Oop(raw: rcv), n, Oop(raw: sp.pointee), .storeIvar)
            return unsafe nativeCont
        }
    case .pushTempVectorSlot?, .storeTempVectorSlot?:
        length = 3
        r = unsafe v1Instruction(s, p + 1, sp, fp, hdr)
    case .ne?, .notIdentical?, .at?, .size?, .classOf?, .isNil?, .notNil?, .pushThisContext?:
        r = unsafe v1Instruction(s, p + 1, sp, fp, hdr)
    case let op? where op.rawValue >= Opcode.add.rawValue && op.rawValue <= Opcode.notNil.rawValue:
        // The special sends are contiguous from `add`, in selector order.
        r = unsafe specialSend(s, p + 1, sp, fp, hdr, Int(op.rawValue &- Opcode.add.rawValue) &<< 8 | op.specialArgc)
    case _?:
        r = unsafe failAt(s, p + 1, sp, fp, hdr, 1, .invalidBytecode, 0, fp.pointee)
    case nil:
        r = unsafe failAt(s, p + 1, sp, fp, hdr, 1, .invalidBytecode, 0, fp.pointee)
    }
    return unsafe nativeContinue(s, r, h0, pc &+ UInt64(length))
}

/// A return whose context word is not a native marker (`pc` after the
/// return instruction): the VM's return, `returnSlow` included.
func nativeReturn(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ v: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    let r = unsafe doReturn(s, s.pointee.om, regsAt(s, nCode(s, hdr) + Int(pc), sp, fp, hdr), v)
    return unsafe nativeContinue(s, r, h0, UInt64.max)
}

/// An error at the instruction of `kindLen & 0xFF` bytes that ended at
/// `pc`: kind 0 an invalid slot access, 1 a non-Boolean jump.
func nativeFail(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ kindLen: UInt64,
                _ value: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let kind: VMError.Kind = kindLen >> 8 == 1 ? .mustBeBoolean : .invalidSlotAccess
    _ = unsafe failAt(s, nCode(s, hdr) + Int(pc), sp, fp, hdr, Int(kindLen & 0xFF), kind, 0, value)
    return nil
}

/// A native activation found no room for the frame (`pc`, `sp`, `fp` and
/// `hdr` the caller's after its send): the VM's own stack overflow, which
/// grows the stack and activates the method interpreted-style, or fails.
func nativeOverflow(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ method: UInt64,
                    _ len: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let h0 = unsafe hdr - s.pointee.stackBase
    let r = unsafe stackOverflow(s, nCode(s, hdr) + Int(pc), sp, fp, hdr, method, Int(len))
    if let hook = unsafe workerOf(s).pointee.nativeTier.wrapperHook { unsafe nativeWrapperHookAt(s, r, hook, .overflow, method) }
    return unsafe nativeContinue(s, r, h0, pc)
}

/// AOT 1, part 3: the out-of-line halves of the generated code's inline
/// store (which restates `storeWithBarrier` beside it): the store through
/// the barriers while the flag word is set, the post-store check's
/// conflict (which stores again), the young barrier's remember. No frame
/// changes; nothing native code holds is affected.
func nativeStoreBarriers(_ w: UnsafeMutableRawPointer, _ o: UInt64, _ i: UInt64, _ v: UInt64, _ site: UInt64) {
    let s = unsafe nState(w)
    unsafe workerOf(s).pointee.native.counters.storeBarriers &+= 1
    unsafe storeWithBarriers(s, o, Int(i), v, UInt8(truncatingIfNeeded: site))
    if let hook = unsafe workerOf(s).pointee.nativeTier.wrapperHook { unsafe storeHalfHookAt(hook, o) }
}

func nativeStoreConflict(_ w: UnsafeMutableRawPointer, _ o: UInt64, _ i: UInt64, _ v: UInt64, _ site: UInt64) {
    let s = unsafe nState(w)
    unsafe workerOf(s).pointee.native.counters.storeConflicts &+= 1
    unsafe storeConflict(s, o, Int(i), v, UInt8(truncatingIfNeeded: site))
    if let hook = unsafe workerOf(s).pointee.nativeTier.wrapperHook { unsafe storeHalfHookAt(hook, o) }
}

func nativeRemember(_ w: UnsafeMutableRawPointer, _ o: UInt64, _ hv: UInt64, _ site: UInt64) {
    let s = unsafe nState(w)
    unsafe workerOf(s).pointee.native.counters.remembers &+= 1
    unsafe rememberSlow(s, Oop(raw: o), hv, UInt8(truncatingIfNeeded: site))
    if let hook = unsafe workerOf(s).pointee.nativeTier.wrapperHook { unsafe storeHalfHookAt(hook, o) }
}

/// Inlined sends, part 1a, step 0: a test's hook after a store's slow half
/// (`storeHalfHookKind`, the object stored into), before generated code goes
/// on in the frame's cold function (`continue_cold`). The store halves take
/// no registers, so none are saved: a hook that parks for a stop leaves the
/// worker's last saved registers (its driver entry's, an older frame of the
/// same stack) as the stop's view. The tests only.
@inline(never)
func storeHalfHookAt(_ hook: UnsafeMutablePointer<NativeWrapperHook>, _ o: UInt64) {
    if let f = unsafe hook.pointee.at { unsafe f(hook.pointee.context, storeHalfHookKind, o) }
}

/// Inlined sends, part 1b (docs/modules/inlined-sends.md; ADR 0016): VT15,
/// the way out of an inlined body. The callee's frame is written (`fp`,
/// `hdr` its own, its caller's pc the send's next, `pc` the callee's
/// instruction the inline form did not take, `sp` its top operand); the VM
/// continues it with the caller's frame as the frame native code was in
/// (`nativeContinue`): in the callee's own code when it has a group (its
/// cold function at any pc), else interpreted, the callee's return finding
/// the caller natively through the marker `markCaller` sets. Never "go on".
/// A test's hook (kind `inlineOut`, the callee) runs first, the registers
/// saved, so a stop there sees the callee's frame.
func nativeInlineOut(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ cause: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    if let vm = unsafe workerOf(s).pointee.vm {
        let c: Counter
        switch cause {
        case 1: c = .nativeInlineOutRead
        case 2: c = .nativeInlineOutStore
        case 3: c = .nativeInlineOutBarriers
        case 4: c = .nativeInlineOutConflict
        case 5: c = .nativeInlineOutRemember
        case 6: c = .nativeInlineOutArith
        default: c = .nativeInlineOutJump
        }
        unsafe vm.count(c)
    }
    let h0 = unsafe untagged(hdr[Frame.callerHdr])
    let r = unsafe regsAt(s, nCode(s, hdr) + Int(pc), sp, fp, hdr)
    if let hook = unsafe workerOf(s).pointee.nativeTier.wrapperHook { unsafe nativeWrapperHookAt(s, r, hook, .inlineOut, hdr[Frame.method]) }
    return unsafe nativeContinue(s, r, h0, UInt64.max)
}

// MARK: - inlined sends, part 2, step 0: the counted wrappers

// The tally of the calls into the VM (`NativeSlowTally`, `KAJO_JIT_TALLY=1`)
// is counted by wrappers of their own, which the interface table holds in
// place of the plain ones only when the tally was asked for
// (`makeNativeInterface(tally:)`): with it off the wrappers are the start's,
// instruction for instruction. The rule's first block found a count in the
// plain wrappers cost about 3 ns a call, and the second a test of the
// tally's pointer there still cost st-closures about 30 percent of its
// cycles at equal instructions in a plain release build (59.6 million `\\`
// calls through VT_SPECIAL with the forms off).

/// VT_SPECIAL counted: by the special selector's index and the receiver's
/// kind (read before the send pops it), then the plain wrapper.
func nativeSpecialCounted(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ special: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let key = NativeSlowTally.special &+ (Int(truncatingIfNeeded: special &>> 8) % NativeSlowTally.specials) &* 6
        &+ (unsafe (sp - Int(special & 0xFF)).pointee & Oop.objectTagMask != 0 ? 3 : 0)
    let a = unsafe nativeSpecial(w, pc, sp, fp, hdr, special)
    if let t = unsafe nativeSlowTally(s) { unsafe nativeSlowCount(t, key, a) }
    return unsafe a
}

/// VT_EXEC counted: by the instruction's first byte; part 4, step 1: a
/// plain `push_closure` and `push_new_array` split (`NativeSlowTally.alloc`).
func nativeExecCounted(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP) -> NativeAnswer {
    let s = unsafe nState(w)
    let code = unsafe nCode(s, hdr) + Int(pc)
    let key = unsafe NativeSlowTally.exec &+ Int(code.pointee) &* 3
    if let t = unsafe nativeSlowTally(s) { unsafe nativeAllocSplitExec(s, t, code, sp, fp, hdr) }
    let a = unsafe nativeExec(w, pc, sp, fp, hdr)
    if let t = unsafe nativeSlowTally(s) { unsafe nativeSlowCount(t, key, a) }
    return unsafe a
}

/// Part 4, step 1: what a plain `push_closure` or `push_new_array` at
/// `code` is about to make, counted before the VM makes it.
func nativeAllocSplitExec(_ s: StatePointer, _ t: UnsafeMutablePointer<UInt64>, _ code: UnsafePointer<UInt8>, _ sp: NP, _ fp: NP,
                          _ hdr: NP) {
    typealias T = NativeSlowTally
    let om = unsafe s.pointee.om
    switch unsafe Opcode.decode(code.pointee)?.base {
    case .pushNewArray?:
        let n = unsafe Int(code[1])
        let b = T.newArrayBuckets.firstIndex { n <= $0 } ?? T.newArrayBuckets.count
        unsafe t[T.newArray &+ b] &+= 1
    case .pushClosure?:
        let lit = unsafe Int(code[1]), copied = unsafe Int(code[2])
        let method = unsafe Oop(raw: hdr[Frame.method])
        let block = om.load(om.load(method, MethodLayout.literals), lit)
        var home = 0
        if methodFlags(om, block.raw) & MethodFlags.needsHome != 0 {
            if methodFlags(om, method.raw) & MethodFlags.block != 0 { home = 1 }
            else { home = unsafe hdr[Frame.context] & Oop.objectTagMask == 0 ? 2 : 3 }
        }
        unsafe t[T.closureHome &+ home] &+= 1
        unsafe t[T.closureCopied &+ min(copied, 8)] &+= 1
        let mark = unsafe s.pointee.young?.pointee.youngMark ?? 0
        // The receiver and each copied value, counted when young in another
        // nursery. A plain loop: a nested function that bumped a captured
        // count made Xcode's optimizing build say the count's branch will
        // never be executed (new-check's frameworks, 2026-12-15).
        var foreign = 0
        for i in -1..<copied {
            let v = unsafe i < 0 ? fp.pointee : (sp - copied + 1 + i).pointee
            guard v & Oop.objectTagMask == 0 else { continue }
            let h = om.header(Oop(raw: v)).raw
            if h & Header.youngBit != 0 && (h ^ mark) & Header.youngNurseryMask != 0 { foreign &+= 1 }
        }
        if foreign > 0 { unsafe t[T.closureForeign] &+= 1; unsafe t[T.closureForeignValues] &+= UInt64(foreign) }
        if foreign == 0 && home == 0 && mark != 0 { unsafe t[T.closureEligible] &+= 1 }
    default:
        break
    }
}

/// Part 4, step 1: what primitive 3 or 4 is about to be asked (the
/// receiver at `sp - argc`), counted before it runs.
func nativeAllocSplitPrim(_ s: StatePointer, _ t: UnsafeMutablePointer<UInt64>, _ prim: Int, _ argc: Int, _ sp: NP) {
    typealias T = NativeSlowTally
    guard prim == 3 || prim == 4 else { return }
    let om = unsafe s.pointee.om
    let cls = unsafe Oop(raw: (sp - argc).pointee)
    let kindBase = prim == 3 ? T.p3Kind : T.p4Kind
    guard om.isBehavior(cls) else { unsafe t[kindBase &+ 7] &+= 1; return }
    let index = om.load(cls, ClassLayout.classIndex)
    guard index.isSmallInteger, index.smallIntegerValue > 0, index.smallIntegerValue < Int64(om.classCount) else {
        unsafe t[kindBase &+ 7] &+= 1
        return
    }
    let ci = UInt64(index.smallIntegerValue)
    let f = om.classFormat(ci)
    let kind = Int(truncatingIfNeeded: (f.raw & ClassFormat.kindMask) &>> ClassFormat.kindShift)
    unsafe t[kindBase &+ min(kind, 6)] &+= 1
    if ci < UInt64(T.allocClasses) { unsafe t[(prim == 3 ? T.p3Class : T.p4Class) &+ Int(ci)] &+= 1 }
    if prim == 3, argc == 1 {
        let n = unsafe Oop(raw: sp.pointee)
        if n.isSmallInteger, n.smallIntegerValue >= 0, n.smallIntegerValue < 1 << 31 {
            let k = Int(n.smallIntegerValue)
            let bytes = f.kind.isPointers ? (Int(f.namedSlots) &+ k) &* 8 : k &* f.kind.elementBytes
            let b = T.p3ByteBuckets.firstIndex { bytes <= $0 } ?? T.p3ByteBuckets.count
            unsafe t[T.p3Bytes &+ b] &+= 1
        }
    }
}

/// VT_PRIM counted: by the primitive's number (`x >> 16`).
func nativePrimitiveCounted(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ method: UInt64,
                            _ x: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    let prim = Int(truncatingIfNeeded: x &>> 16)
    if let t = unsafe nativeSlowTally(s) { unsafe nativeAllocSplitPrim(s, t, prim, Int(x & 0xFF), sp) }
    let a = unsafe nativePrimitive(w, pc, sp, fp, hdr, method, x)
    if let t = unsafe nativeSlowTally(s) { unsafe nativeSlowCount(t, NativeSlowTally.prim &+ min(max(prim, 0), NativeSlowTally.prims &- 1) &* 3, a) }
    return unsafe a
}

/// VT_SEND_SLOW counted: a primitive method the send found (not an
/// activation primitive), by its number; a send whose method the VM looks
/// up itself (`method` 0) is not counted.
func nativeSendSlowCounted(_ w: UnsafeMutableRawPointer, _ pc: UInt64, _ sp: NP, _ fp: NP, _ hdr: NP, _ sel: UInt64,
                           _ argcLen: UInt64, _ method: UInt64) -> NativeAnswer {
    let s = unsafe nState(w)
    var prim = 0
    if method != 0 {
        let om = unsafe s.pointee.om
        prim = untagged(om.loadAtomic(bodyOffset: om.stateWord(method), MethodLayout.primitive))
        if prim >= ActivationPrimitive.first && prim <= ActivationPrimitive.last { prim = 0 }
    }
    if prim != 0, let t = unsafe nativeSlowTally(s) { unsafe nativeAllocSplitPrim(s, t, prim, Int(argcLen & 0xFF), sp) }
    let a = unsafe nativeSendSlow(w, pc, sp, fp, hdr, sel, argcLen, method)
    if prim != 0, let t = unsafe nativeSlowTally(s) { unsafe nativeSlowCount(t, NativeSlowTally.prim &+ min(prim, NativeSlowTally.prims &- 1) &* 3, a) }
    return unsafe a
}

/// The interface table the generated code calls through, in the order its
/// prelude declares (`KVT`). Inlined sends, part 2, step 0: with `tally`
/// the counted wrappers in slots 5, 6, 10 and 14.
func makeNativeInterface(primitiveNoSave: Bool = false, tally: Bool = false) -> UnsafeMutablePointer<UnsafeRawPointer?> {
    typealias Fn6 = @convention(c) (UnsafeMutableRawPointer, UInt64, NP, NP, NP, UInt64) -> NativeAnswer
    typealias Fn5 = @convention(c) (UnsafeMutableRawPointer, UInt64, NP, NP, NP) -> NativeAnswer
    typealias Fn7 = @convention(c) (UnsafeMutableRawPointer, UInt64, NP, NP, NP, UInt64, UInt64) -> NativeAnswer
    typealias Lookup = @convention(c) (UnsafeMutableRawPointer, UInt64, UInt64) -> UInt64
    typealias Fn8 = @convention(c) (UnsafeMutableRawPointer, UInt64, NP, NP, NP, UInt64, UInt64, UInt64) -> NativeAnswer
    let t = UnsafeMutablePointer<UnsafeRawPointer?>.allocate(capacity: 16)
    unsafe t.initialize(repeating: nil, count: 16)
    unsafe t[0] = unsafeBitCast(nativePollSend as Fn6, to: UnsafeRawPointer.self)
    unsafe t[1] = unsafeBitCast(nativePollJump as Fn5, to: UnsafeRawPointer.self)
    unsafe t[2] = unsafeBitCast(nativeLookup as Lookup, to: UnsafeRawPointer.self)
    unsafe t[3] = unsafeBitCast(nativeDNU as Fn7, to: UnsafeRawPointer.self)
    unsafe t[4] = unsafeBitCast(nativeInvoke as Fn7, to: UnsafeRawPointer.self)
    unsafe t[5] = unsafeBitCast(nativeSpecial as Fn6, to: UnsafeRawPointer.self)
    unsafe t[6] = unsafeBitCast(nativeExec as Fn5, to: UnsafeRawPointer.self)
    unsafe t[7] = unsafeBitCast(nativeReturn as Fn6, to: UnsafeRawPointer.self)
    unsafe t[8] = unsafeBitCast(nativeFail as Fn7, to: UnsafeRawPointer.self)
    unsafe t[9] = unsafeBitCast(nativeOverflow as Fn7, to: UnsafeRawPointer.self)
    unsafe t[10] = unsafeBitCast(nativeSendSlow as Fn8, to: UnsafeRawPointer.self)
    typealias Store = @convention(c) (UnsafeMutableRawPointer, UInt64, UInt64, UInt64, UInt64) -> Void
    typealias Remember = @convention(c) (UnsafeMutableRawPointer, UInt64, UInt64, UInt64) -> Void
    unsafe t[11] = unsafeBitCast(nativeStoreBarriers as Store, to: UnsafeRawPointer.self)
    unsafe t[12] = unsafeBitCast(nativeStoreConflict as Store, to: UnsafeRawPointer.self)
    unsafe t[13] = unsafeBitCast(nativeRemember as Remember, to: UnsafeRawPointer.self)
    // The iPhone's speed on `walk`, part 2: VT_PRIM (interface version 3).
    unsafe t[14] = primitiveNoSave ? unsafeBitCast(nativePrimitiveNoSave as Fn7, to: UnsafeRawPointer.self)
        : unsafeBitCast(nativePrimitive as Fn7, to: UnsafeRawPointer.self)
    // Inlined sends, part 1b: VT_INLINE_OUT (interface version 5).
    unsafe t[15] = unsafeBitCast(nativeInlineOut as Fn6, to: UnsafeRawPointer.self)
    if tally {
        unsafe t[5] = unsafeBitCast(nativeSpecialCounted as Fn6, to: UnsafeRawPointer.self)
        unsafe t[6] = unsafeBitCast(nativeExecCounted as Fn5, to: UnsafeRawPointer.self)
        unsafe t[10] = unsafeBitCast(nativeSendSlowCounted as Fn8, to: UnsafeRawPointer.self)
        if !primitiveNoSave { unsafe t[14] = unsafeBitCast(nativePrimitiveCounted as Fn7, to: UnsafeRawPointer.self) }
    }
    return unsafe t
}

// MARK: - the driver

/// The driver (rule 5): above both engines, it runs the registers `start`
/// until the state stops running. With no module bound it is `interpret`.
/// Native code runs while the frame it continues is a resume point of a
/// bound method; the interpreter runs everything else, and leaves for
/// native code at a `pollSlow` or a `returnSlow` into a marked frame
/// (`native.switchToNative`). Neither engine calls the other.
@inline(never)
func drive(_ s: StatePointer, _ start: Regs) {
    let w = unsafe workerOf(s)
    guard unsafe w.pointee.native.table != nil else {
        unsafe interpret(s, start)
        return
    }
    var r = start
    unsafe w.pointee.native.switchToNative = false
    while unsafe s.pointee.exit == .running {
        if unsafe !nativeStepping(s), let (fn, pc) = unsafe nativeResume(s, r) {
            // The native tier's core, part 2: the trampoline unit's
            // `kajo_enter`, whichever unit `fn` is in.
            let enter = unsafe unsafeBitCast(w.pointee.nativeTier.enter.unsafelyUnwrapped, to: NativeEnter.self)
            unsafe w.pointee.native.counters.entries &+= 1
            unsafe w.pointee.native.inNative = 1
            // Part 3: the code epoch word, the only place it is stored
            // (Native/NativeRetirement.swift): E before the entry,
            // quiescent after it. No poll between the two loads of the
            // line and the call, so an entry never straddles a stop.
            unsafe codeEpochEnterNative(w)
            // The iPhone's speed on `walk`, part 2: the frame was checked
            // just now (`NativeGoOn`).
            unsafe w.pointee.goOn.checked = w.pointee.goOn.stops
            unsafe enter(UnsafeMutableRawPointer(s), fn, r.fp, r.hdr, r.sp.pointee, pc)
            unsafe codeEpochLeaveNative(w)
            unsafe w.pointee.native.inNative = 0
            if unsafe s.pointee.exit != .running { return }
            r = unsafe restore(s)
            continue
        }
        unsafe interpret(s, r)
        if unsafe s.pointee.exit == .running && w.pointee.native.switchToNative {
            unsafe w.pointee.native.switchToNative = false
            r = unsafe restore(s)
            continue
        }
        return
    }
}

/// `pollSlow`'s switch (rule 8, decided where a slow path already runs):
/// the interpreter, at a budget check, leaves for native code when the
/// frame's method is bound and the rewound pc is a resume point. The
/// registers are saved. Answers true when it left (the callers leave the
/// loop as for a Process that left).
@inline(never)
func interpreterLeavesForNative(_ s: StatePointer, rewind: Int) -> Bool {
    let w = unsafe workerOf(s)
    guard unsafe w.pointee.native.table != nil, unsafe w.pointee.native.inNative == 0, unsafe !nativeStepping(s),
          unsafe s.pointee.regs.hdr > 0 else { return false }
    var r = unsafe restore(s)
    unsafe r.pc -= rewind
    guard unsafe nativeResume(s, r) != nil else { return false }
    unsafe s.pointee.regs.pc &-= rewind
    unsafe w.pointee.native.switchToNative = true
    unsafe w.pointee.native.counters.toNativeAtPoll &+= 1
    return true
}

/// `returnSlow`'s switch: a frame a native caller marked returned in the
/// interpreter (`r` the caller's registers, the value pushed). With native
/// code running (a wrapper's return) the answer is the caller's registers;
/// in the interpreter they are saved and the loop leaves for the driver.
@inline(never)
func interpreterReturnsToNative(_ s: StatePointer, _ r: Regs) -> Regs {
    let w = unsafe workerOf(s)
    guard unsafe w.pointee.native.table != nil, unsafe w.pointee.native.inNative == 0 else { return r }
    unsafe save(s, r.pc, r.sp, r.fp, r.hdr)
    unsafe w.pointee.native.switchToNative = true
    unsafe w.pointee.native.counters.toNativeAtReturn &+= 1
    return unsafe leaving(s, r)
}
