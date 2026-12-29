// AOT 1 (docs/modules/aot.md): what the generator and the binding share.
//
// - The layout constants native code is generated against: offsets of
//   the worker's fields the native code reads (computed here from the Swift
//   declarations, never written by hand), the header and tag masks, the
//   well-known class indices, the frame layout, the cache geometry. Their
//   hash is the module's layout hash: a module built against another build
//   of the VM is refused whole at bind.
// - The content hash of a method (rule 10): everything the generator folds
//   into a method's code. Both sides compute it with `nativeMethodHash`.
// - The method facts the generator emits from (`NativeMethodInfo`): the
//   plain instructions with the verifier's traced depth before each.

/// The interface's version: the descriptor's and the vtable's shape. A module of another version is refused
/// whole. 2 since the native tier's core, part 2 (docs/modules/native-tier-core.md): the descriptor ends with
/// its unit's resume base and number, a group record with its unit. 3 since the iPhone's speed on `walk`, part
/// 2 (docs/modules/iphone-walk.md): a primitive method's activation tail-calls `k_prim`, which calls the
/// vtable's slot 14 (VT_PRIM, `nativePrimitive`), and `k_send_rest` takes the answer "go on" from VT_SEND_SLOW.
/// 4 since part 3a of docs/modules/native-tier-compile.md: `W_CACHE` names native
/// code's own lookup cache (`Worker.nativeCache`, at the worker's end).
/// (The layout hash moved with it, so every older module is refused at the bind.)
/// 5 since inlined sends, part 1b (docs/modules/inlined-sends.md): the vtable's slot 15
/// (VT_INLINE_OUT, `nativeInlineOut`) and the worker's words `W_NINLINE` and
/// `W_NINLINE_PLAIN` (at the worker's end) in the layout constants.
/// 6 since inlined sends, part 2: the class indexes of ByteArray, Float and
/// the two LargeIntegers, the long-bytes sentinel, and the worker's words
/// `W_NFORM_SIZE`, `W_NFORM_DIVMOD`, `W_NFORM_ATPUT` and `W_NSPECIAL_SENDS`
/// (`Worker.special`, at the worker's end) in the layout constants.
/// 7 since inlined sends, part 3, step 2: the class indexes of String and
/// Symbol, the Character tag, and the worker's words `W_NPRIM_*` and
/// `W_NEXEC_CLASSOF` (`Worker.part3`, at the worker's end).
/// 8 since inlined sends, part 3, step 3: the class table's storage reached
/// from the worker (`W_OM_SHARED`, `SHARED_GC`, `GC_CLASS_TABLE`).
/// 9 since inlined sends, part 4: the worker's young allocation state
/// (`W_YOUNG`, `NurseryAlloc`'s and its stash's words `NA_*`), the back
/// reference's shift, the largest small object, a closure's home slot, the
/// class formats and the class count (`GC_CLASS_FORMATS`,
/// `GC_CLASS_COUNT`), a class's index slot and the format's fields, and
/// the worker's words `W_NALLOC_*` (`Worker.part4`).
package let nativeFormatVersion: UInt64 = 9

/// A native return marker is a SmallInteger `nativeMarkerBase + index` in a
/// frame's context word (or a Context's marker field): the caller resumes
/// natively. `index` is an index of the one resume table; nothing reads it
/// (the driver finds the resume point through the frame's method again),
/// and the verifier at every stop checks it names a registered unit's range
/// (the native tier's core, part 2). 1 to 3 are `FrameMarker`'s.
package let nativeMarkerBase = 4

/// The descriptor's magic word: "KAJONATV" little-endian.
package let nativeModuleMagic: UInt64 = 0x5654_414E_4F4A_414B

package enum NativeLayout {
    /// Every layout constant the lowering's facts carry, in a fixed order.
    package static let constants: [(name: String, value: UInt64)] = {
        func off(_ k: PartialKeyPath<Worker>) -> UInt64 { UInt64(unsafe MemoryLayout<Worker>.offset(of: k)!) }
        let nativeAt = unsafe off(\Worker.native)
        let outAt = nativeAt + UInt64(unsafe MemoryLayout<NativeWorkerState>.offset(of: \NativeWorkerState.out)!)
        let countersAt = nativeAt + UInt64(unsafe MemoryLayout<NativeWorkerState>.offset(of: \NativeWorkerState.counters)!)
        return unsafe [
            ("FORMAT_VERSION", nativeFormatVersion),
            ("W_COUNTDOWN", off(\Worker.interp.countdown)),
            ("W_FLAG", off(\Worker.interp.safepointFlag)),
            ("FLAG_BARRIER_WORD", UInt64(barrierWordIndex)),
            ("W_SENDS", off(\Worker.interp.counters.sends)),
            ("W_CACHE", off(\Worker.nativeCache)),
            ("W_STACKBASE", off(\Worker.interp.stackBase)),
            ("W_STACKEND", off(\Worker.interp.stackEnd)),
            ("W_TABLE", off(\Worker.interp.om.table)),
            ("W_HEAP", off(\Worker.interp.om.heapBase)),
            ("W_NTAB", nativeAt + UInt64(unsafe MemoryLayout<NativeWorkerState>.offset(of: \NativeWorkerState.table)!)),
            ("W_VT", nativeAt + UInt64(unsafe MemoryLayout<NativeWorkerState>.offset(of: \NativeWorkerState.vt)!)),
            // The native tier's core, part 2: the one resume table's address
            // (part 1's position 3, arm W) and the count of returns that
            // crossed units (the lowering's `LOWER_COUNT_UNIT_RETURNS`).
            ("W_RESUME", nativeAt + UInt64(unsafe MemoryLayout<NativeWorkerState>.offset(of: \NativeWorkerState.resume)!)),
            ("W_NCROSS", off(\Worker.nativeTier.crossUnitReturns)),
            ("W_OUT_FP", outAt + UInt64(unsafe MemoryLayout<NativeOut>.offset(of: \NativeOut.fp)!)),
            ("W_OUT_HDR", outAt + UInt64(unsafe MemoryLayout<NativeOut>.offset(of: \NativeOut.hdr)!)),
            ("W_OUT_V", outAt + UInt64(unsafe MemoryLayout<NativeOut>.offset(of: \NativeOut.v)!)),
            ("W_OUT_PC", outAt + UInt64(unsafe MemoryLayout<NativeOut>.offset(of: \NativeOut.pc)!)),
            ("W_NSENDS", countersAt + UInt64(MemoryLayout<NativeCounters>.offset(of: \NativeCounters.nativeSends)!)),
            ("W_NRETURNS", countersAt + UInt64(MemoryLayout<NativeCounters>.offset(of: \NativeCounters.nativeReturns)!)),
            // The lines: compiled code probes a line's first entry alone.
            ("CACHE_ENTRIES", UInt64(InterpreterState.cacheLines)),
            ("CACHE_STRIDE", UInt64(MemoryLayout<CacheEntry>.stride)),
            ("CACHE_CLS", UInt64(MemoryLayout<CacheEntry>.offset(of: \CacheEntry.classIndex)!)),
            ("CACHE_SEL", UInt64(MemoryLayout<CacheEntry>.offset(of: \CacheEntry.selector)!)),
            ("CACHE_METHOD", UInt64(MemoryLayout<CacheEntry>.offset(of: \CacheEntry.method)!)),
            ("HDR_CLASS_MASK", Header.classMask),
            ("HDR_COUNT_MASK", Header.countMask),
            ("HDR_COUNT_SHIFT", Header.countShift),
            ("HDR_BYTES_BIT", Header.bytesBit),
            ("HDR_READONLY_BIT", Header.readOnlyBit),
            ("HDR_YOUNG_BIT", Header.youngBit),
            ("HDR_YOUNG_NURSERY_MASK", Header.youngNurseryMask),
            ("ENTRY_RELOCATING_BIT", EntryState.relocatingBit),
            ("SITE_STORE_IVAR", UInt64(BarrierSite.storeIvar.rawValue)),
            ("SITE_STORE_TEMP_VECTOR", UInt64(BarrierSite.storeTempVector.rawValue)),
            ("OOP_TAG_MASK", Oop.objectTagMask),
            ("CLS_SMALLINTEGER", WellKnown.smallInteger),
            ("CLS_SMALLFLOAT", WellKnown.smallFloat),
            ("CLS_CHARACTER", WellKnown.character),
            ("CLS_ARRAY", WellKnown.array),
            ("CLS_BLOCKCLOSURE", WellKnown.blockClosure),
            ("CLOSURE_METHOD", UInt64(ClosureLayout.method)),
            ("CLOSURE_RECEIVER", UInt64(ClosureLayout.receiver)),
            ("CLOSURE_SIZE", UInt64(ClosureLayout.size)),
            ("W_CLOSURE_ACTIVATIONS", off(\Worker.interp.counters.closureActivations)),
            ("W_NFLOATS", off(\Worker.floatPath.nativeFloatAnswers)),
            ("FRAME_METHOD", UInt64(Frame.method)),
            ("FRAME_CALLER_PC", UInt64(Frame.callerPC)),
            ("FRAME_CALLER_FP", UInt64(Frame.callerFP)),
            ("FRAME_CALLER_HDR", UInt64(Frame.callerHdr)),
            ("FRAME_CONTEXT", UInt64(Frame.context)),
            ("FRAME_HEADER_WORDS", UInt64(Frame.headerWords)),
            ("EMPTY_CONTEXT", Frame.emptyContext),
            ("MARKER_BASE", UInt64(nativeMarkerBase)),
            ("NTAB_STRIDE", 16),
            ("SPECIAL_SELECTORS", UInt64(specialSelectorNames.count)),
            // The iPhone's speed on `walk`, part 2: the primitives that hand
            // over a frame (closure `value`s, the `perform:` family) keep
            // VT_INVOKE; every other primitive method's activation is `k_prim`.
            ("ACT_PRIM_FIRST", UInt64(ActivationPrimitive.first)),
            ("ACT_PRIM_LAST", UInt64(ActivationPrimitive.last)),
            // Inlined sends, part 1b: the worker's counts of inlined sends
            // run and of sends at an inlined site that took the plain way.
            ("W_NINLINE", off(\Worker.inlined.ran)),
            ("W_NINLINE_PLAIN", off(\Worker.inlined.plain)),
            // Inlined sends, part 2: what the special sends' forms and the
            // special sends native code makes read and bump.
            ("CLS_BYTEARRAY", WellKnown.byteArray),
            ("CLS_FLOAT", WellKnown.float),
            ("CLS_LARGEPOSITIVEINTEGER", WellKnown.largePositiveInteger),
            ("CLS_LARGENEGATIVEINTEGER", WellKnown.largeNegativeInteger),
            ("HDR_LONG_BYTES_FROM", Header.longBytesFrom),
            ("W_NFORM_SIZE", off(\Worker.special.size)),
            ("W_NFORM_DIVMOD", off(\Worker.special.divMod)),
            ("W_NFORM_ATPUT", off(\Worker.special.atPut)),
            ("W_NSPECIAL_SENDS", off(\Worker.special.sends)),
            // Inlined sends, part 3, step 2: what the primitive methods'
            // forms read and bump.
            ("CLS_STRING", WellKnown.string),
            ("CLS_SYMBOL", WellKnown.symbol),
            ("CHAR_TAG", Oop.characterTag),
            ("W_NPRIM_BYTEAT", off(\Worker.part3.byteAt)),
            ("W_NPRIM_SLOTAT", off(\Worker.part3.slotAt)),
            ("W_NPRIM_BYTESIZE", off(\Worker.part3.byteSize)),
            ("W_NPRIM_BITAND", off(\Worker.part3.bitAnd)),
            ("W_NPRIM_IDHASH", off(\Worker.part3.identityHash)),
            ("W_NPRIM_SCALARAT", off(\Worker.part3.scalarAt)),
            ("W_NPRIM_SCALARSIZE", off(\Worker.part3.scalarSize)),
            ("W_NEXEC_CLASSOF", off(\Worker.part3.classOf)),
            // Step 3: `class_of`'s way to the class table's storage, loaded
            // again at every use (docs/modules/inlined-sends.md, "Step 3: the
            // class table's writers").
            ("W_OM_SHARED", off(\Worker.interp.om.shared)),
            ("SHARED_GC", UInt64(MemoryLayout<MemoryShared>.offset(of: \MemoryShared.gc)!)),
            ("GC_CLASS_TABLE", UInt64(MemoryLayout<CollectorState>.offset(of: \CollectorState.classTable)!
                                      + RawArray<UInt64>.storageOffset)),
            // Inlined sends, part 4: what the allocation forms read and
            // bump (docs/modules/inlined-sends.md, "Step 2: the allocation's
            // words"). Offsets from the declarations, never by hand.
            ("W_YOUNG", off(\Worker.interp.young)),
            ("NA_TOP", UInt64(MemoryLayout<NurseryAlloc>.offset(of: \NurseryAlloc.top)!)),
            ("NA_END", UInt64(MemoryLayout<NurseryAlloc>.offset(of: \NurseryAlloc.end)!)),
            ("NA_FASTLIMIT", UInt64(MemoryLayout<NurseryAlloc>.offset(of: \NurseryAlloc.fastLimit)!)),
            ("NA_YOUNGMARK", UInt64(MemoryLayout<NurseryAlloc>.offset(of: \NurseryAlloc.youngMark)!)),
            ("NA_STASH_BASE", UInt64(MemoryLayout<NurseryAlloc>.offset(of: \NurseryAlloc.stash)!
                                     + MemoryLayout<EntryStash>.offset(of: \EntryStash.base)!)),
            ("NA_STASH_NEXT", UInt64(MemoryLayout<NurseryAlloc>.offset(of: \NurseryAlloc.stash)!
                                     + MemoryLayout<EntryStash>.offset(of: \EntryStash.next)!)),
            ("NA_STASH_COUNT", UInt64(MemoryLayout<NurseryAlloc>.offset(of: \NurseryAlloc.stash)!
                                      + MemoryLayout<EntryStash>.offset(of: \EntryStash.count)!)),
            ("BACKREF_WORDS_SHIFT", BackRef.wordsShift),
            ("HDR_MAX_SLOTS", UInt64(Header.maxSlots)),
            ("CLOSURE_HOME", UInt64(ClosureLayout.home)),
            ("GC_CLASS_FORMATS", UInt64(MemoryLayout<CollectorState>.offset(of: \CollectorState.classFormats)!
                                        + RawArray<UInt64>.storageOffset)),
            ("GC_CLASS_COUNT", UInt64(MemoryLayout<CollectorState>.offset(of: \CollectorState.classTable)!
                                      + RawArray<UInt64>.countOffset)),
            ("CLASS_INDEX_SLOT", UInt64(ClassLayout.classIndex)),
            ("FMT_NAMED_MASK", ClassFormat.namedMask),
            ("FMT_KIND_SHIFT", ClassFormat.kindShift),
            ("FMT_SEALED_BIT", ClassFormat.sealedBit),
            ("FMT_BEHAVIORS_BIT", ClassFormat.behaviorsBit),
            ("W_NALLOC_CLOSURE", off(\Worker.part4.closures)),
            ("W_NALLOC_BASICNEW", off(\Worker.part4.basicNew)),
            ("W_NALLOC_BASICNEWN", off(\Worker.part4.basicNewSize)),
            // The closure form reads the block method from the frame's
            // method at run time and tests its `needsHome` (the method hash
            // covers no block literal).
            ("METHOD_LITERALS", UInt64(MethodLayout.literals)),
            ("METHOD_FLAGS", UInt64(MethodLayout.flags)),
            ("MFLAG_NEEDS_HOME", UInt64(MethodFlags.needsHome)),
        ]
    }()

    /// The size part, step 0 (docs/modules/cranelift-release-size.md): the
    /// worker's word the lowering's inline SmallFloat path bumps
    /// (`FloatPathCounters.nativeFloatAnswers`), `W_NFLOATS` in its facts.
    /// Among `constants` since the Release module's part 5
    /// (docs/modules/cranelift-release-part-5.md), so the layout hash covers
    /// it and every module made before is refused at bind.
    package static var floatAnswersOffset: UInt64 {
        unsafe UInt64(MemoryLayout<Worker>.offset(of: \Worker.floatPath.nativeFloatAnswers)!)
    }

    /// The layout hash: SHA-256 of the constants' names and values.
    package static let hash: (UInt64, UInt64) = hash(of: constants)

    /// The hash of any list of constants (the tests' seam: a changed
    /// constant changes the hash).
    package static func hash(of constants: [(name: String, value: UInt64)]) -> (UInt64, UInt64) {
        var bytes: [UInt8] = []
        for (n, v) in constants {
            bytes += Array(n.utf8) + [0]
            for i in 0..<8 { bytes.append(UInt8(truncatingIfNeeded: v >> (8 * UInt64(i)))) }
        }
        return nativeDigest(bytes)
    }
}

/// SHA-256 of `bytes`, its first 128 bits as two words.
package func nativeDigest(_ bytes: [UInt8]) -> (UInt64, UInt64) {
    let out = Digest.sha256(bytes)
    func word(_ at: Int) -> UInt64 { (0..<8).reduce(UInt64(0)) { $0 | UInt64(out[at + $1]) << (8 * UInt64($1)) } }
    return (word(0), word(8))
}

/// One plain instruction of a method as the generator reads it.
package struct NativeInstruction: Sendable {
    package let op: Opcode
    package let offset: Int
    /// Bytes, an `ext` prefix included.
    package let length: Int
    package let a: Int
    package let b: Int
    /// Written with the `ext` prefix (the first operand past a byte).
    package let extended: Bool
    /// The verifier's traced operand depth before it, -1 when no path
    /// reaches it.
    package let depth: Int
}

/// A CompiledMethod (or block method) as the generator reads it.
package struct NativeMethodInfo: Sendable {
    package let oop: UInt64
    package let name: String
    package let argc: Int
    package let temps: Int
    package let maxStack: Int
    package let flags: Int64
    package let primitive: Int
    package let copied: Int
    package let codeLength: Int
    package let instructions: [NativeInstruction]
    /// The literal frame's raw words.
    package let literals: [UInt64]
    package let hash: (UInt64, UInt64)
    /// Inlined sends, part 4: the literal indexes of the block methods a
    /// `push_closure` makes whose flags have `needsHome` (the facts'
    /// `bhome` line).
    package var homeLiterals: [Int] = []
    /// The method's selector (raw; nil's for a block method). AOT 2's
    /// subset rules read it; the generated code does not.
    package var selector: UInt64 = 0
    package var isBlock: Bool { flags & MethodFlags.block != 0 }
}

/// Inlined sends, part 4: the literal indexes of `instrs`' `push_closure`
/// block methods whose flags have `needsHome`, sorted, each once.
func nativeHomeLiterals(_ om: ObjectMemory, _ lits: Oop, _ instrs: [NativeInstruction]) -> [Int] {
    var out = Set<Int>()
    let n = Int(om.count(of: lits))
    for i in instrs where i.op == .pushClosure && i.a < n {
        let b = om.load(lits, i.a)
        guard b.isObject else { continue }
        let fl = om.load(b, MethodLayout.flags)
        if fl.isSmallInteger && fl.smallIntegerValue & MethodFlags.needsHome != 0 { out.insert(i.a) }
    }
    return out.sorted()
}

/// The plain bytecodes of a method (fused first bytes put back), decoded.
func plainInstructions(_ bytes: [UInt8]) -> (plain: [UInt8], instructions: [DecodedInstruction])? {
    var plain = bytes
    var out: [DecodedInstruction] = []
    var off = 0
    while off < plain.count {
        guard let d = decodeInstruction(plain, at: off) else { return nil }
        if d.fused != nil { plain[off] = d.op.rawValue }
        out.append(d)
        off += d.length
    }
    return (plain, out)
}

/// Rule 10's hash of a method: its plain bytecodes, argument, temp and
/// copied counts, stack maximum, flags, primitive, literal count, and every
/// literal the generated code folds (`push_lit` values and `send`
/// selectors, by index). nil when the bytecodes do not decode (never for a
/// verified method).
func nativeMethodHash(_ om: ObjectMemory, _ method: Oop) -> (UInt64, UInt64)? {
    let bc = om.load(method, MethodLayout.bytecodes), lits = om.load(method, MethodLayout.literals)
    guard let (plain, instrs) = plainInstructions(om.bytes(of: bc)) else { return nil }
    let n = Int(om.count(of: lits))
    var folded: [(Int, UInt64)] = []
    for i in instrs where i.op == .pushLiteral || i.op == .send {
        guard i.a < n else { return nil }
        folded.append((i.a, om.load(lits, i.a).raw))
    }
    func int(_ i: Int) -> UInt64 { om.load(method, i).raw }
    return nativeContentHash(plain: plain, header: [int(MethodLayout.argc), int(MethodLayout.temps), int(MethodLayout.maxStack),
                                                    int(MethodLayout.flags), int(MethodLayout.primitive), int(MethodLayout.copied)],
                             literalCount: n, folded: folded)
}

func nativeContentHash(plain: [UInt8], header: [UInt64], literalCount: Int, folded: [(Int, UInt64)]) -> (UInt64, UInt64) {
    var bytes: [UInt8] = []
    func put(_ v: UInt64) { for i in 0..<8 { bytes.append(UInt8(truncatingIfNeeded: v >> (8 * UInt64(i)))) } }
    put(nativeFormatVersion)
    put(UInt64(plain.count))
    bytes += plain
    for h in header { put(h) }
    put(UInt64(literalCount))
    put(UInt64(folded.count))
    for (i, v) in folded {
        put(UInt64(i))
        put(v)
    }
    return nativeDigest(bytes)
}

extension Image {
    /// Every CompiledMethod and block method of the image, with what the
    /// generator needs (AOT 1). The image as loaded: nothing young, no VM.
    /// Methods whose verifier does not trace are left out (none in a loaded
    /// image: the loader verified each).
    package func nativeMethodInfos() -> [NativeMethodInfo] {
        var methods: [Oop] = []
        var classes = [Bool](repeating: false, count: Int(WellKnown.method) + 1)
        classes[Int(WellKnown.method)] = true
        om.walkInstances(of: classes) { methods.append($0); return true }
        var out: [NativeMethodInfo] = []
        out.reserveCapacity(methods.count)
        for m in methods {
            guard let info = nativeMethodInfo(m) else { continue }
            out.append(info)
        }
        return out
    }

    func nativeMethodInfo(_ m: Oop) -> NativeMethodInfo? {
        guard let hash = nativeMethodHash(om, m) else { return nil }
        let mc = om.load(m, MethodLayout.methodClass)
        let ci = om.load(mc, ClassLayout.classIndex)
        guard ci.isSmallInteger else { return nil }
        var traced: VerifiedCode? = nil
        guard verifyHeapMethod(om, m, classIndex: UInt64(ci.smallIntegerValue), nilObject: nilObject, traced: { traced = $0 }) == nil,
              let v = traced, v.depths.count == v.instructions.count else { return nil }
        func int(_ i: Int) -> Int { Int(om.load(m, i).smallIntegerValue) }
        let lits = om.load(m, MethodLayout.literals)
        let literals = (0..<Int(om.count(of: lits))).map { om.load(lits, $0).raw }
        let bytes = om.bytes(of: om.load(m, MethodLayout.bytecodes))
        var instrs: [NativeInstruction] = []
        for (k, d) in v.instructions.enumerated() {
            instrs.append(NativeInstruction(op: d.op, offset: d.offset, length: d.length, a: d.a, b: d.b,
                                            extended: d.length > d.op.length, depth: v.depths[k]))
        }
        var info = NativeMethodInfo(oop: m.raw, name: methodName(m) ?? "a block of \(className(UInt64(ci.smallIntegerValue)) ?? "?")",
                                    argc: int(MethodLayout.argc), temps: int(MethodLayout.temps), maxStack: int(MethodLayout.maxStack),
                                    flags: Int64(int(MethodLayout.flags)), primitive: int(MethodLayout.primitive),
                                    copied: int(MethodLayout.copied), codeLength: bytes.count, instructions: instrs,
                                    literals: literals, hash: hash, selector: om.load(m, MethodLayout.selector).raw)
        info.homeLiterals = nativeHomeLiterals(om, lits, instrs)
        return info
    }
}
