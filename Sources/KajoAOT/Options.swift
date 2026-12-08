import KajoVM

// What the producers of native code share (the Release module's part 5,
// docs/modules/cranelift-release-part-5.md, step 4): `kajo aot`'s options
// with their parsing, and the subset rule (AOT 2's lever f). Moved here
// from Generator.swift unchanged.

/// Generator variants kept for measurement (docs/modules/aot.md, part 1:
/// the return candidates).
package struct AOTOptions: Sendable {
    /// Native returns find the caller's resume function by a lookup (the
    /// caller's method, its group, the group's resume index at the caller
    /// pc; the default, part 1's measurement), or by a marker the native
    /// caller writes in the callee's context word (`--return-marker`).
    package var returnByLookup = true
    /// Groups per C file.
    package var groupsPerFile = 150
    /// Broken variants (tests only, docs/modules/aot.md): a send that does
    /// not bump `counters.sends`; a backward jump's poll with the operands
    /// left in C locals.
    package var brokenNoSendCount = false
    /// Part 3, step 1: `store_ivar` and the temp-vector slots inline.
    package var inlineStores = true
    /// Part 3, step 2: a closure's `value`, `value:`, `value:value:`
    /// activated natively (a block group's activation), and the pc after
    /// each a hot resume function.
    package var inlineClosures = true
    package var brokenNoFlushAtPoll = false
    /// The Release module's part 2 (docs/modules/cranelift-release.md): the
    /// lowering's own switches (`AOTLowering.flags`). Cranelift's verifier,
    /// and two broken variants of the lowering's shape (tests only): a
    /// special send's slow path that flushes the SmallInteger 7 for every
    /// operand, and a function entry that takes 7 for every operand below
    /// the top.
    package var lowerVerify = true
    package var brokenLowerWrongFlush = false
    package var brokenLowerWrongReload = false
    /// Part 3, step 0 (docs/modules/cranelift-release-part-3.md, review
    /// F2): the lowering's inline store as a plain store, and its young
    /// barrier with the remember left out (tests only).
    package var brokenLowerPlainStore = false
    package var brokenLowerNoRemember = false
    /// Part 3, step 2 (docs/modules/cranelift-release-part-3.md, the
    /// choice): the lowering's code shapes, on by default and in `--full`
    /// (they are not size levers): the SmallFloat path (`--no-float-path`),
    /// a hot function after the special sends with no inline path
    /// (`--no-hot-special`), a comparison and its conditional jump as one
    /// branch (`--no-fuse-compare`), the post-store check as two branches
    /// (`--no-split-store-check`). The C generator has none of them and
    /// `kajo aot` refuses them for it. And the float path's two broken
    /// variants (tests only).
    package var lowerFloatPath = true
    package var lowerHotSpecial = true
    package var lowerFuseCompare = true
    package var lowerSplitStoreCheck = true
    package var brokenLowerFloatNoFit = false
    package var brokenLowerFloatNoTag = false
    /// The size part (docs/modules/cranelift-release-size.md): a send in a
    /// lowered cold function is one tail call of a shared helper
    /// (`--no-cold-send-helper`). A size lever: on in the lowering's product
    /// configuration, off under `--full`. And its broken variant (tests
    /// only): the helper does not count the send.
    package var lowerColdSendHelper = true
    package var brokenLowerHelperNoCount = false
    /// AOT 2 (docs/modules/aot-product.md), part 1's size levers.
    /// Which pcs get a hot resume function (lever b): every one AOT 1
    /// chose, the entry and backward-jump targets, the entry alone, or
    /// none (the cold function is entered at every pc).
    package var hot: HotForm = .all
    // AOT 2's defaults are the product's configuration, part 1's rule's
    // choice (docs/modules/aot-product.md): the send helper, the cold
    // functions for size and the subset of loops and their callees.
    // `--full` is AOT 1's configuration.
    /// Lever c: a send is one tail call of a shared helper (the poll, the
    /// count, the cache probe, the native activation or the VM's send).
    package var sendHelper = true
    /// Lever d: every slow path's continuation (`KOUT`, `KGO`'s tail) is
    /// one tail call of a shared helper.
    package var sharedTails = false
    /// Lever f: only the methods the rule names are generated; the rest
    /// run interpreted (not declined: `AOTOutput.excluded`).
    package var subset: AOTSubset? = AOTSubset(callees: true)
    /// Lever a, per function: the cold functions
    /// compiled for size (`minsize, cold`), the hot ones and
    /// the activations at the file's flag.
    package var coldMinsize = true
    package init() {}
}

extension AOTOptions {
    /// `kajo aot`'s options (and the tests' `KAJO_AOT_OPTIONS`), applied in
    /// order to `base`: `--full` (AOT 1's configuration: every hot
    /// function, sends and tails inline, every method), `--hot
    /// all|entry-loops|entry|none`, `--send-helper` and `--no-send-helper`,
    /// `--shared-tails` and `--no-shared-tails`, `--subset
    /// loops|callees[,no-accessors][,max=<bytes>]` and `--no-subset`, and
    /// AOT 1's measurement switches `--return-marker`, `--no-inline-stores`,
    /// `--no-inline-closures`. Answers the options and the arguments left
    /// over, or the reason an option is wrong.
    package static func parse(_ args: [String], base: AOTOptions = AOTOptions()) -> Result<(AOTOptions, [String]), AOTOptionError> {
        var o = base
        var rest: [String] = []
        var i = 0
        while i < args.count {
            let a = args[i]
            func value() -> String? {
                i += 1
                return i < args.count ? args[i] : nil
            }
            switch a {
            case "--full":
                o.hot = .all
                o.sendHelper = false
                o.sharedTails = false
                o.subset = nil
                o.coldMinsize = false
                o.lowerColdSendHelper = false
            case "--hot":
                guard let v = value(), let h = HotForm(rawValue: v) else { return .failure(AOTOptionError(reason: "--hot takes all, entry-loops, entry or none")) }
                o.hot = h
            case "--send-helper": o.sendHelper = true
            case "--no-send-helper": o.sendHelper = false
            case "--shared-tails": o.sharedTails = true
            case "--no-shared-tails": o.sharedTails = false
            case "--no-subset": o.subset = nil
            case "--cold-minsize": o.coldMinsize = true
            case "--no-cold-minsize": o.coldMinsize = false
            case "--subset":
                guard let v = value() else { return .failure(AOTOptionError(reason: "--subset takes loops or callees[,no-accessors][,max=<bytes>]")) }
                var r = AOTSubset()
                for part in v.split(separator: ",") {
                    switch part {
                    case "loops": break
                    case "callees": r.callees = true
                    case "no-accessors": r.noAccessors = true
                    default:
                        guard part.hasPrefix("max="), let n = Int(part.dropFirst(4)), n > 0 else {
                            return .failure(AOTOptionError(reason: "--subset takes loops or callees[,no-accessors][,max=<bytes>]"))
                        }
                        r.maxBytes = n
                    }
                }
                o.subset = r
            case "--return-marker": o.returnByLookup = false
            case "--no-inline-stores": o.inlineStores = false
            case "--no-inline-closures": o.inlineClosures = false
            case "--float-path": o.lowerFloatPath = true
            case "--no-float-path": o.lowerFloatPath = false
            case "--hot-special": o.lowerHotSpecial = true
            case "--no-hot-special": o.lowerHotSpecial = false
            case "--fuse-compare": o.lowerFuseCompare = true
            case "--no-fuse-compare": o.lowerFuseCompare = false
            case "--split-store-check": o.lowerSplitStoreCheck = true
            case "--no-split-store-check": o.lowerSplitStoreCheck = false
            case "--cold-send-helper": o.lowerColdSendHelper = true
            case "--no-cold-send-helper": o.lowerColdSendHelper = false
            default: rest.append(a)
            }
            i += 1
        }
        return .success((o, rest))
    }

    /// The options as `kajo aot` arguments (the cache keys and the reports).
    package var arguments: [String] {
        var a = ["--hot", hot.rawValue, sendHelper ? "--send-helper" : "--no-send-helper",
                 sharedTails ? "--shared-tails" : "--no-shared-tails", coldMinsize ? "--cold-minsize" : "--no-cold-minsize"]
        if let r = subset {
            a += ["--subset", (r.callees ? ["callees"] : ["loops"]) .joined() + (r.noAccessors ? ",no-accessors" : "") + (r.maxBytes == .max ? "" : ",max=\(r.maxBytes)")]
        }
        return a
    }

    /// Part 3: the lowering's options as `kajo aot --producer cranelift`
    /// arguments (its `options=` and the tests' cache keys): what it takes,
    /// on or off, and the subset rule or `--no-subset`.
    package var loweringArguments: [String] {
        var a = [lowerFloatPath ? "--float-path" : "--no-float-path", lowerHotSpecial ? "--hot-special" : "--no-hot-special",
                 lowerFuseCompare ? "--fuse-compare" : "--no-fuse-compare",
                 lowerSplitStoreCheck ? "--split-store-check" : "--no-split-store-check",
                 lowerColdSendHelper ? "--cold-send-helper" : "--no-cold-send-helper"]
        if let r = subset {
            a += ["--subset", (r.callees ? ["callees"] : ["loops"]).joined() + (r.noAccessors ? ",no-accessors" : "") + (r.maxBytes == .max ? "" : ",max=\(r.maxBytes)")]
        } else {
            a.append("--no-subset")
        }
        if !lowerVerify { a.append("--no-lower-verify") }
        return a
    }
}

package struct AOTOptionError: Error, CustomStringConvertible {
    package let reason: String
    package var description: String { reason }
}

package enum HotForm: String, Sendable, CaseIterable {
    case all, entryLoops = "entry-loops", entry, none
}

/// Lever f's static rules. A method is kept when it has a backward jump
/// (`loops`), when its selector is sent from a kept method with a loop
/// (`callees`), unless it is a trivial accessor (`noAccessors`) or longer
/// than `maxBytes`; a block method is kept with its home method.
package struct AOTSubset: Sendable {
    package var callees = false
    package var noAccessors = false
    package var maxBytes = Int.max
    package init(callees: Bool = false, noAccessors: Bool = false, maxBytes: Int = .max) {
        self.callees = callees
        self.noAccessors = noAccessors
        self.maxBytes = maxBytes
    }

    /// The methods kept, in the input's order.
    package func select(_ infos: [NativeMethodInfo]) -> [NativeMethodInfo] {
        var byOop: [UInt64: Int] = [:]
        for (k, m) in infos.enumerated() { byOop[m.oop] = k }
        // A method's block methods (literals that are block methods), transitively.
        func blocks(_ k: Int) -> [Int] {
            var out: [Int] = [], work = [k]
            while let j = work.popLast() {
                for l in infos[j].literals {
                    if let b = byOop[l], infos[b].isBlock, !out.contains(b) { out.append(b); work.append(b) }
                }
            }
            return out
        }
        func loops(_ m: NativeMethodInfo) -> Bool { m.instructions.contains { $0.op.isJump && $0.a < 0 } }
        var keep = [Bool](repeating: false, count: infos.count)
        var looping: [Int] = []
        for (k, m) in infos.enumerated() where !m.isBlock {
            let family = [k] + blocks(k)
            if family.contains(where: { loops(infos[$0]) }) { looping.append(k); for j in family { keep[j] = true } }
        }
        if callees {
            var sent = Set<UInt64>()
            for k in looping {
                for j in [k] + blocks(k) {
                    let m = infos[j]
                    for i in m.instructions where i.op == .send && i.a < m.literals.count { sent.insert(m.literals[i.a]) }
                }
            }
            for (k, m) in infos.enumerated() where !m.isBlock && sent.contains(m.selector) {
                for j in [k] + blocks(k) { keep[j] = true }
            }
        }
        func accessor(_ m: NativeMethodInfo) -> Bool {
            guard m.primitive == 0, m.instructions.count <= 2 else { return false }
            let ops = m.instructions.map(\.op)
            if ops == [.returnSelf] { return true }
            guard ops.count == 2, ops[1] == .returnTop else { return false }
            switch ops[0] {
            case .pushIvar, .pushSelf, .pushLiteral, .pushNil, .pushTrue, .pushFalse, .pushInt, .pushTemp: return true
            default: return false
            }
        }
        return infos.enumerated().compactMap { k, m in
            guard keep[k] else { return nil }
            if noAccessors && accessor(m) { return nil }
            if m.codeLength > maxBytes { return nil }
            return m
        }
    }
}
