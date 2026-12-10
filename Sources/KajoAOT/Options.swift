import KajoVM

// `kajo aot`'s options and the subset rule (AOT 2's lever f), what the
// lowering is told (the Release module, docs/modules/cranelift-release.md;
// since its part 5, docs/modules/cranelift-release-part-5.md, the one
// producer of native code).

package struct AOTOptions: Sendable {
    /// Broken variants (tests only, docs/modules/aot.md): a send that does
    /// not bump `counters.sends`; a backward jump's poll with the operands
    /// left out of the frame.
    package var brokenNoSendCount = false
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
    /// (`--no-split-store-check`). And the float path's two broken
    /// variants (tests only).
    package var lowerFloatPath = true
    package var lowerHotSpecial = true
    package var lowerFuseCompare = true
    package var lowerSplitStoreCheck = true
    package var brokenLowerFloatNoFit = false
    package var brokenLowerFloatNoTag = false
    /// The size part (docs/modules/cranelift-release-size.md): a send in a
    /// lowered cold function is one tail call of a shared helper
    /// (`--no-cold-send-helper`). A size lever: on in the product's
    /// configuration, off under `--full`. And its broken variant (tests
    /// only): the helper does not count the send.
    package var lowerColdSendHelper = true
    package var brokenLowerHelperNoCount = false
    /// Part 5 (docs/modules/cranelift-release-part-5.md): the store table
    /// beside the object (`kajo aot --store-table` writes
    /// `kajo_native.o.stores`, which `native-cc` reads), and the inline
    /// store without its post-store check (tests only: the conflict half's
    /// broken variant).
    package var lowerStoreTable = false
    package var brokenLowerNoConflict = false
    /// Lever f: only the methods the rule names are lowered; the rest run
    /// interpreted (not declined: excluded). The product's configuration
    /// is the methods with a loop and what they send to, a special send of
    /// `=`, `size` or `at:` counting as a send (the product's configuration
    /// on real code, part 2: docs/modules/product-config.md).
    package var subset: AOTSubset? = AOTSubset.product
    /// The native tier's core, part 2 (docs/modules/native-tier-core.md):
    /// the methods lowered into this many units (`--units`), split by hash,
    /// each an object with its own range of the one resume table
    /// (`kajo_native.o`, `kajo_native.1.o`, ...); and every return counting
    /// those that cross units (`--count-unit-returns`, the lowering's
    /// `LOWER_COUNT_UNIT_RETURNS`: the test vehicle's, never the product's).
    package var units = 1
    package var lowerCountUnitReturns = false
    /// The native tier's core, part 3: every unit but unit 0 lowered this
    /// many times over (`--generations`), each later generation with the
    /// same methods and the same range of the one resume table, so that it
    /// can take that range once the unit before it retired (the test
    /// vehicle's reuse of a range); and the methods of the classes named
    /// (`--unit-class`, repeatable) the only ones split over units 1 and
    /// up, every other method in unit 0, so that a program's own methods
    /// can leave their units whole.
    package var generations = 1
    package var unitClasses: [String] = []
    package init() {}
}

extension AOTOptions {
    /// `kajo aot`'s options (and the tests' `KAJO_AOT_OPTIONS`), applied in
    /// order to `base`: `--full` (every method, the cold send helper off),
    /// `--subset loops|callees[,special=<selector>|all]...[,depth=<n>|all]`
    /// `[,no-accessors][,max=<bytes>]` (`AOTSubset.parse`) and
    /// `--no-subset`, and the lowering's `--[no-]float-path`,
    /// `--[no-]hot-special`, `--[no-]fuse-compare`,
    /// `--[no-]split-store-check`, `--[no-]cold-send-helper`. An option of
    /// the producer part 5 removed is refused with `removedRefusal`. Answers the options and the arguments left over,
    /// or the reason an option is wrong.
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
            if let why = removedRefusal(a) { return .failure(AOTOptionError(reason: why)) }
            switch a {
            case "--full":
                o.subset = nil
                o.lowerColdSendHelper = false
            case "--no-subset": o.subset = nil
            case "--subset":
                guard let v = value() else { return .failure(AOTOptionError(reason: AOTSubset.usage)) }
                switch AOTSubset.parse(v) {
                case .success(let r): o.subset = r
                case .failure(let e): return .failure(e)
                }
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
            case "--units":
                guard let v = value(), let n = Int(v), (1...64).contains(n) else {
                    return .failure(AOTOptionError(reason: "--units takes 1 to 64"))
                }
                o.units = n
            case "--count-unit-returns": o.lowerCountUnitReturns = true
            case "--generations":
                guard let v = value(), let n = Int(v), (1...16).contains(n) else {
                    return .failure(AOTOptionError(reason: "--generations takes 1 to 16"))
                }
                o.generations = n
            case "--unit-class":
                guard let v = value(), !v.isEmpty else { return .failure(AOTOptionError(reason: "--unit-class takes a class name")) }
                o.unitClasses.append(v)
            default: rest.append(a)
            }
            i += 1
        }
        return .success((o, rest))
    }

    /// The options of AOT 1 and 2 that only the removed producer had; part 5
    /// removed it. A project generated between AOT 2 and part 4 has a
    /// `scripts/build-native.sh` that passes some of them.
    package static let removedOptions: [String] = [
        "--hot", "--send-helper", "--no-send-helper", "--shared-tails", "--no-shared-tails", "--cold-minsize",
        "--no-cold-minsize", "--return-marker", "--no-inline-stores", "--no-inline-closures",
    ]

    /// The refusal of `--producer` and of an option of the removed
    /// producer, or nil: the line names the two ways on (the script a newer
    /// checkout's `kajo new` writes, or `KAJO_NATIVE=NO`).
    package static func removedRefusal(_ a: String) -> String? {
        let fix = "a project's scripts/build-native.sh that passes it was written by an older kajo new: generate the project again with this checkout's kajo new for the current script, or set KAJO_NATIVE=NO (in project.yml, or on the xcodebuild line) to build the app interpreted"
        if a == "--producer" {
            return "--producer is gone: kajo aot has one producer, the lowering, which writes kajo_native.o; " + fix
        }
        guard removedOptions.contains(a) else { return nil }
        return "\(a) was an option of the C generator, which is gone (docs/modules/cranelift-release-part-5.md); " + fix
    }

    /// The options as `kajo aot` arguments (its `options=` and the tests'
    /// cache keys): what the lowering takes, on or off, and the subset rule
    /// or `--no-subset`.
    package var loweringArguments: [String] {
        var a = [lowerFloatPath ? "--float-path" : "--no-float-path", lowerHotSpecial ? "--hot-special" : "--no-hot-special",
                 lowerFuseCompare ? "--fuse-compare" : "--no-fuse-compare",
                 lowerSplitStoreCheck ? "--split-store-check" : "--no-split-store-check",
                 lowerColdSendHelper ? "--cold-send-helper" : "--no-cold-send-helper"]
        if let r = subset {
            a += ["--subset", r.spelling]
        } else {
            a.append("--no-subset")
        }
        if !lowerVerify { a.append("--no-lower-verify") }
        if units > 1 { a += ["--units", "\(units)"] }
        if lowerCountUnitReturns { a.append("--count-unit-returns") }
        if generations > 1 { a += ["--generations", "\(generations)"] }
        for c in unitClasses { a += ["--unit-class", c] }
        return a
    }
}

package struct AOTOptionError: Error, CustomStringConvertible {
    package let reason: String
    package var description: String { reason }
}

/// Lever f's static rules. A method is kept when it has a backward jump
/// (`loops`), when its selector is sent from a kept method with a loop
/// (`callees`), unless it is a trivial accessor (`noAccessors`) or longer
/// than `maxBytes`; a block method is kept with its home method.
///
/// The product's configuration on real code, part 2 (docs/modules/
/// product-config.md): with `callees`, a special send whose selector is in
/// `specials` counts as a send of that selector (its implementors become
/// callees as a `send`'s do: part 1 found that nine tenths of the product's
/// crossings in the kernel's tests went to the fallbacks of special sends,
/// which the rule never compiled), and callees are followed `depth` levels
/// (1: the methods the looping methods send to, as before; 2: also what
/// those send to; `Int.max`: the closure). A special selector is found by
/// the image's own special-selectors table (`Image.nativeSpecialSelectors`),
/// never by a method's name.
package struct AOTSubset: Sendable, Equatable {
    package var callees = false
    package var noAccessors = false
    package var maxBytes = Int.max
    /// Special selectors (as `Opcode.specialSelector` spells them) whose
    /// special sends count as sends, in `AOTSubset.specialNames`' order.
    package var specials: [String] = []
    /// Levels of callees followed (at least 1; `Int.max` the closure).
    package var depth = 1
    package init(callees: Bool = false, noAccessors: Bool = false, maxBytes: Int = .max, specials: [String] = [],
                 depth: Int = 1) {
        self.callees = callees
        self.noAccessors = noAccessors
        self.maxBytes = maxBytes
        self.specials = AOTSubset.specialNames.filter { specials.contains($0) }
        self.depth = depth
    }

    /// The product's configuration (`kajo aot`'s default since the
    /// product's configuration on real code, part 2): read by the rule
    /// against the rule before it, the kernel's tests 0.906 and the
    /// development image's 0.938 to 0.941 of its time at +1.5 percent of
    /// text on the kernel image.
    package static let product = AOTSubset(callees: true, specials: ["=", "size", "at:"])

    /// Every special send's selector, in the bytecodes' order.
    package static let specialNames: [String] = Opcode.allCases.compactMap(\.specialSelector)

    /// The refusal's line: what `--subset` takes.
    package static let usage = "--subset takes loops or callees[,special=<selector>|all]...[,depth=<n>|all][,no-accessors][,max=<bytes>]"
        + "; special= and depth= need callees, <n> is 1 or more, and <selector> is one of "
        + specialNames.joined(separator: " ")

    /// `--subset`'s value, or the refusal.
    package static func parse(_ v: String) -> Result<AOTSubset, AOTOptionError> {
        var r = AOTSubset()
        var specials = Set<String>()
        var depthGiven = false
        let refused = Result<AOTSubset, AOTOptionError>.failure(AOTOptionError(reason: usage))
        for part in v.split(separator: ",", omittingEmptySubsequences: false) {
            switch part {
            case "loops": break
            case "callees": r.callees = true
            case "no-accessors": r.noAccessors = true
            default:
                if part.hasPrefix("max=") {
                    guard let n = Int(part.dropFirst(4)), n > 0 else { return refused }
                    r.maxBytes = n
                } else if part.hasPrefix("special=") {
                    let s = String(part.dropFirst(8))
                    if s == "all" { specials.formUnion(specialNames) } else if specialNames.contains(s) { specials.insert(s) } else { return refused }
                } else if part.hasPrefix("depth=") {
                    let d = part.dropFirst(6)
                    if d == "all" { r.depth = .max } else if let n = Int(d), n >= 1 { r.depth = n } else { return refused }
                    depthGiven = true
                } else {
                    return refused
                }
            }
        }
        if !r.callees && (!specials.isEmpty || depthGiven) { return refused }
        r.specials = specialNames.filter { specials.contains($0) }
        return .success(r)
    }

    /// The rule as `--subset`'s value (what `parse` reads back).
    package var spelling: String {
        var s = callees ? "callees" : "loops"
        if specials.count == AOTSubset.specialNames.count {
            s += ",special=all"
        } else {
            for x in specials { s += ",special=\(x)" }
        }
        if depth != 1 { s += depth == .max ? ",depth=all" : ",depth=\(depth)" }
        if noAccessors { s += ",no-accessors" }
        if maxBytes != .max { s += ",max=\(maxBytes)" }
        return s
    }

    /// The methods kept, in the input's order. `specialSelectors` is the
    /// image's (`Image.nativeSpecialSelectors`): a special selector's
    /// Symbol by its text.
    package func select(_ infos: [NativeMethodInfo], specialSelectors: [String: UInt64]) -> [NativeMethodInfo] {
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
            // A special send counts as a send of its selector when the rule
            // names it (by the bytecode, the selector's Symbol from the
            // image's table).
            var special: [UInt8: UInt64] = [:]
            for op in Opcode.allCases {
                if let s = op.specialSelector, specials.contains(s), let sel = specialSelectors[s] { special[op.rawValue] = sel }
            }
            var implementors: [UInt64: [Int]] = [:]
            for (k, m) in infos.enumerated() where !m.isBlock { implementors[m.selector, default: []].append(k) }
            func sent(by k: Int, into out: inout Set<UInt64>) {
                for j in [k] + blocks(k) {
                    let m = infos[j]
                    for i in m.instructions {
                        if i.op == .send && i.a < m.literals.count {
                            out.insert(m.literals[i.a])
                        } else if !special.isEmpty, let sel = special[i.op.rawValue] {
                            out.insert(sel)
                        }
                    }
                }
            }
            // Level 1: the implementors of what the looping methods send
            // (the rule before part 2); each further level what the
            // callees of the level before send.
            var frontier = looping
            var followed = Set<UInt64>()
            var level = 0
            while !frontier.isEmpty && level < depth {
                var sel = Set<UInt64>()
                for k in frontier { sent(by: k, into: &sel) }
                var next: [Int] = []
                for s in sel where !followed.contains(s) {
                    followed.insert(s)
                    for c in implementors[s] ?? [] where !keep[c] {
                        for j in [c] + blocks(c) { keep[j] = true }
                        next.append(c)
                    }
                }
                frontier = next
                level += 1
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
