// The seeded scheduler's rule (docs/modules/seeded-scheduler.md, part 7):
// its code is compiled only with -DKAJO_SEEDED. This test reads every
// file of Sources/KajoVM and of Tests/KajoVMTests/Seeded/: outside a
// `#if KAJO_SEEDED` block (or inside the `#else` of one, or inside an
// `#if !KAJO_SEEDED` block) no code names the scheduler (`Seeded...`,
// `seeded...`). Comments and string literals are removed first. A planted
// violation is found.

import Foundation
import Testing

private let seededRepo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().path

/// The lines of `text` that the default build compiles and that name the
/// seeded scheduler, as "line: text".
func seededNamesInDefaultBuild(_ text: String) -> [String] {
    var found: [String] = []
    // Each frame: does the default build skip this branch?
    var frames: [(cond: String, inElse: Bool)] = []
    func skipped() -> Bool {
        frames.contains { ($0.cond == "KAJO_SEEDED" && !$0.inElse) || ($0.cond == "!KAJO_SEEDED" && $0.inElse) }
    }
    var inBlockComment = false
    for (i, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        var line = String(raw)
        if inBlockComment {
            guard let e = line.range(of: "*/") else { continue }
            line = String(line[e.upperBound...])
            inBlockComment = false
        }
        while let s = line.range(of: "/*") {
            if let e = line.range(of: "*/", range: s.upperBound..<line.endIndex) {
                line.removeSubrange(s.lowerBound..<e.upperBound)
            } else {
                line = String(line[..<s.lowerBound])
                inBlockComment = true
            }
        }
        if let c = line.range(of: "//") { line = String(line[..<c.lowerBound]) }
        line = line.replacing(/"(?:\\.|[^"\\])*"/, with: "\"\"")
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#if ") {
            frames.append((String(t.dropFirst(4)).trimmingCharacters(in: .whitespaces), false))
            continue
        }
        if t.hasPrefix("#elseif") || t == "#else" {
            if !frames.isEmpty { frames[frames.count - 1].inElse = true }
            continue
        }
        if t == "#endif" {
            if !frames.isEmpty { frames.removeLast() }
            continue
        }
        if skipped() { continue }
        // No `\b` after the name: Swift's default word boundaries (UAX 29)
        // join `Seeded.isScheduled` into one word, so a trailing `\b`
        // matched nothing.
        if line.firstMatch(of: /\b(?:Seeded|seeded[A-Z])\w*/) != nil { found.append("\(i + 1): \(t)") }
    }
    return found
}

@Suite struct SeededRuleTests {
    @Test func theSeededSchedulerIsCompiledOnlyUnderItsFlag() throws {
        var files = 0, findings: [String] = []
        for dir in ["Sources/KajoVM", "Tests/KajoVMTests/Seeded"] {
            let base = seededRepo + "/" + dir
            for rel in FileManager.default.enumerator(atPath: base)?.compactMap({ $0 as? String }) ?? [] where rel.hasSuffix(".swift") {
                files += 1
                let text = try String(contentsOfFile: base + "/" + rel, encoding: .utf8)
                for f in seededNamesInDefaultBuild(text) { findings.append("\(dir)/\(rel):\(f)") }
            }
        }
        print("seeded-rule files=\(files) findings=\(findings.count)")
        #expect(files > 120)
        for f in findings { Issue.record("\(f): the seeded scheduler named outside #if KAJO_SEEDED") }
    }

    @Test func aPlantedNameIsFound() {
        let src = """
        #if KAJO_SEEDED
        let a = Seeded.isScheduled
        #else
        let b = Seeded.isScheduled
        #endif
        #if !KAJO_SEEDED
        let c = seededRefuses("x")
        #else
        let d = SeededThread.current()
        #endif
        // Seeded in a comment, "Seeded" in a string
        let e = "Seeded"
        func f() { seededWait() }
        """
        #expect(seededNamesInDefaultBuild(src) == ["4: let b = Seeded.isScheduled", "7: let c = seededRefuses(\"\")",
                                                  "13: func f() { seededWait() }"])
    }
}

// MARK: - the VM words' rule (docs/modules/seeded-points.md)

/// Every stored property of the core (outside the platform module,
/// `HeapAtomics.swift` and the seam itself, `Workers/VMWords.swift`) declared as an `Atomic`, a `VMWord` or a pointer to
/// one, with part 1's decision: a point (declared `VMWord`: the seeded
/// build makes its non-relaxed operations, compare-exchanges and exchanges
/// scheduling points) or not, and why. A new declaration without a row
/// fails, as does a taken word declared `Atomic` or a word not taken
/// declared `VMWord`.
enum CoreWordRow: Equatable {
    case point
    case notPoint(String)
}

let coreWordTable: [String: CoreWordRow] = [
    // taken (part 1's rule: a non-relaxed operation, and a model step on it
    // or a test switch acting on it)
    "VMState.flag": .point, "VMState.epoch": .point, "VMState.hazardsHeld": .point,
    "WorkerShared.hazard0": .point, "WorkerShared.hazard1": .point, "WorkerShared.epoch": .point,
    // Calling C, part 4a: the worker's word, one side of the fast way's
    // two store-then-load pairs (the young model's `awayWord`).
    "WorkerShared.away": .point,
    "RelocationShared.epoch": .point, "RelocationShared.hazardsHeld": .point,
    "YoungShared.collecting": .point, "YoungShared.afterH1": .point, "YoungShared.scanWords": .point,
    "NurseryShared.rem": .point, "Scavenger.rem": .point,
    "MarkingShared.barrier": .point, "MarkingShared.rootScans": .point,
    "InterpreterState.safepointFlag": .point,
    // The native tier's core, part 2: the units registered (the broken
    // order `publishLineBeforeUnit` acts on it; docs/models/native-tier.md's
    // `write unit`).
    "NativeUnitsShared.live": .point,
    // Part 3: a unit's state (registered by the publisher, retired in a
    // stop, released by the publisher; the model's `retire` and `reuse`),
    // the code epoch E and each worker's code epoch word (the model's
    // `epochBeforeReuse` and `codeEpochOutsideWrappers`; the broken variants
    // `nativeReuseWithoutCodeEpoch` and `nativeReuseOnStopEpoch` act on
    // them), carried by the binding and the worker.
    "NativeUnitLife.state": .point,
    "NativeBinding.codeEpochNow": .point, "NativeBinding.codeEpochWords": .point,
    "NativeTierWorker.codeEpoch": .point, "NativeTierWorker.codeEpochNow": .point,
    // Calling C, part 2, part 7: the table's generation, which a worker's
    // line of its last binding compares (relaxed: bumped under the table's
    // lock or in a stop; the broken variant `cacheIgnoresGeneration` reads
    // it not at all).
    "ForeignState.generation": .notPoint("relaxed only"),
    // The resume list's follow-up: the pending roots the calling-C table
    // holds, which `VM.isQuiescent` does not count.
    "ForeignEntry.retired": .notPoint("calling C, structures: stored true once, under the table's lock, before an entry's roots are given back; read by a call that holds the entry, after which its layouts are compared; no model, no switch"),
    "ForeignState.tableRoots": .notPoint("the resume list's follow-up: seq_cst add after a binding's root is registered and subtract before one is given back, read under the pending lock by isQuiescent; no model, no switch"),
    // not taken
    "VMState.externalHead": .notPoint("no model, no switch"),
    "VMState.counters": .notPoint("counters"),
    "VMState.saveHold": .notPoint("relaxed only"),
    "VMState.slowPolls": .notPoint("a counter"),
    "WorkerShared.attention": .notPoint("no model, no switch"),
    "WorkerShared.qos": .notPoint("telemetry"),
    "WorkerShared.machThread": .notPoint("telemetry"),
    "WorkerShared.started": .notPoint("no model, no switch"),
    "YoungShared.roundSerial": .notPoint("no model step (rounds are mutex steps), no switch"),
    "YoungShared.afterT1": .notPoint("relaxed only"),
    "YoungShared.done": .notPoint("a mutex step in the model, no switch"),
    "YoungShared.seq": .notPoint("relaxed only"),
    "YoungShared.ranges": .notPoint("relaxed only"),
    "YoungShared.shutdown": .notPoint("relaxed only"),
    "YoungShared.collectorWaits": .notPoint("a counter"),
    "YoungShared.collectorMachThread": .notPoint("telemetry"),
    "YoungShared.promotedBytes": .notPoint("a counter"),
    "YoungShared.promotedObjects": .notPoint("a counter"),
    "YoungShared.weakOnlyCopies": .notPoint("a counter"),
    "YoungShared.peekGate": .notPoint("a test instrument"),
    "YoungShared.peekHeld": .notPoint("a test instrument"),
    "NurseryShared.taskNext": .notPoint("relaxed only"),
    "NurseryShared.sweepNext": .notPoint("relaxed only"),
    "NurseryShared.inCopy": .notPoint("no model, no switch"),
    "NurseryShared.idle": .notPoint("no model, no switch"),
    "NurseryShared.copyEnd": .notPoint("a relaxed maximum"),
    "NurseryShared.poolCount": .notPoint("no model, no switch"),
    "NurseryShared.fullRequested": .notPoint("relaxed only"),
    "NurseryShared.fullRequestInfo": .notPoint("relaxed only"),
    "EntryBitmap.words": .notPoint("the old map: no model, no switch"),
    "MarkingShared.phase": .notPoint("no model, no switch"),
    "MarkingShared.cycle": .notPoint("no model, no switch"),
    "MarkingShared.wantUserInitiated": .notPoint("relaxed only"),
    "MarkingShared.markerWaits": .notPoint("a counter"),
    "MarkingShared.qosNow": .notPoint("telemetry"),
    "MarkingShared.stopping": .notPoint("relaxed only"),
    "MarkingShared.slowdown": .notPoint("a test knob"),
    "MarkingShared.machThread": .notPoint("telemetry"),
    "MarkingShared.rootScanStats": .notPoint("counters"),
    "ShellBridge.stopsForDebugger": .notPoint("the host's setting"),
    "ShellBridge.failAllocations": .notPoint("a test knob of the host"),
    "ShellBridge.anyRegistrationPasses": .notPoint("a test knob of the host"),
    "ShellVM.closed": .notPoint("the host's"),
    "NativeUnitsShared.shutdown": .notPoint("relaxed only"),
    "NativeUnitsShared.epochWaitMaxNs": .notPoint("the publishing thread's number for the reports: relaxed, one writer"),
    "NativePublisherOwner.thread": .notPoint("a check of who uses the publishing thread's own state (docs/modules/jit-report-race.md): relaxed, no protocol reads it"),
    "NativePublisherMisuse.state": .notPoint("a failure's message: taken once by a compare-exchange, stored releasing once its words are written; no protocol reads it"),
    "NativePublisherMisuse.owner": .notPoint("a failure's message, as NativePublisherMisuse.state"),
    "NativePublisherMisuse.caller": .notPoint("a failure's message, as NativePublisherMisuse.state"),
    "NativePublisherMisuse.who": .notPoint("a failure's message, as NativePublisherMisuse.state"),
    "NativeUnitsShared.unbinds": .notPoint("inlined sends, part 1a: relaxed only, bumped in a stop and read by a worker's poll after it lived through the stop (the stop's mutex orders them)"),
    // Calling C, part 3 (docs/modules/ffi-leave-vm.md): the run slots.
    "WorkerShared.exited": .notPoint("calling C, part 3, the follow-up: stored once (release) when a worker's thread leaves its loop, read (acquire) by shutdown before it joins"),
    "RunSlots.holders": .notPoint("calling C, part 3: written under the scheduler lock only; read relaxed at a budget check as a hint (a late leave costs one slice)"),
    "RunSlots.away": .notPoint("calling C, part 3: seq_cst read-modify-writes by the worker going to C and coming back (under the safepoint mutex the mutex way, with none the fast way since part 4a); read relaxed as a hint by the budget check and seq_cst by the dequeue"),
    "WorkerShared.callEntry": .notPoint("calling C, part 4a: the call's record, release stores before the worker's word, read relaxed between two looks at it"),
    "WorkerShared.callRecord": .notPoint("calling C, part 4a: the call's record, release stores before the worker's word, read relaxed between two looks at it"),
    "WorkerShared.stopEpoch": .notPoint("calling C, part 4a: stored relaxed at a stop's release before the flag's release read-modify-write, read relaxed after the fast door's seq_cst flag load"),
    "WorkerShared.foreignCalls": .notPoint("calling C, part 4b: a worker's count of its own calls, bumped relaxed by its own thread, summed relaxed by VM.counters; no protocol reads it"),
    "WorkerShared.foreignDirect": .notPoint("calling C, part 4c's follow-up: a worker's count of its own buffers passed where they lie, as foreignCalls"),
    "WorkerShared.foreignCopied": .notPoint("calling C, part 4c's follow-up: a worker's count of its own buffers copied, as foreignCalls"),
    "WorkerShared.foreignSpans": .notPoint("calling C, part 4c's follow-up: a worker's count of its own spans passed, as foreignCalls"),
    "WorkerShared.foreignErrnoCalls": .notPoint("calling C, part 4c's follow-up: a worker's count of its own errno calls, as foreignCalls"),
    "RunSlots.readyAny": .notPoint("calling C, part 3: written under the scheduler lock; read relaxed by awayBegin as a hint to wake the watcher, which reads it again under the lock"),
    "RunSlots.watcherAwake": .notPoint("calling C, part 3: written under the scheduler lock; read relaxed as a hint"),
    "RunSlots.watcherQoS": .notPoint("telemetry"),
    "RunSlots.maxRunning": .notPoint("a test's counter"),
    "NativeUnitsShared.published": .notPoint("part 3a: relaxed only, a hint to flush lookup caches; a stale cache costs an entry, never a fault"),
    "NativeUnitLife.groups": .notPoint("relaxed only: raised inside participation, lowered in stops"),
    "NativeUnitLife.retiredAt": .notPoint("relaxed only: written in the retirement's stop"),
    "NativeUnitLife.retiredStop": .notPoint("relaxed only: a broken variant's reading"),
    "NativeBinding.codeEpochWanted": .notPoint("relaxed only: a request to leave native code"),
    "NativeBinding.verifyEvents": .notPoint("relaxed only: bumped inside participation or in a stop, read in a stop"),
    "NativeBinding.made": .notPoint("part 2c: written by the compile thread alone, a releasing store inside its participation after the unit's entries and state; read acquiring in stops (a stop cannot fall between the writes)"),
    "NativeTierWorker.codeEpochWanted": .notPoint("relaxed only: a request to leave native code"),
    // The native tier, compiling in the process, part 2a: the host's once
    // flag of code compiled into memory, set at the VM's end after its
    // threads were joined; nothing of a VM's protocol.
    "NativeCodeOwner.ended": .notPoint("the host's once flag at the VM's end"),
]

/// The declarations of `text`: "Type.field" and whether it is declared
/// `VMWord` (else `Atomic`). A stored property is a `let` or `var` at four
/// spaces inside a type declared at the left margin; comments and strings
/// are removed first.
func coreWordDeclarations(_ text: String) -> [(key: String, vmWord: Bool)] {
    var out: [(String, Bool)] = []
    var current: String? = nil
    var inBlockComment = false
    for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
        var line = String(raw)
        if inBlockComment {
            guard let e = line.range(of: "*/") else { continue }
            line = String(line[e.upperBound...])
            inBlockComment = false
        }
        if let s = line.range(of: "/*") {
            if let e = line.range(of: "*/", range: s.upperBound..<line.endIndex) { line.removeSubrange(s.lowerBound..<e.upperBound) } else {
                line = String(line[..<s.lowerBound]); inBlockComment = true
            }
        }
        if let c = line.range(of: "//") { line = String(line[..<c.lowerBound]) }
        line = line.replacing(/"(?:\\.|[^"\\])*"/, with: "\"\"")
        if let f = line.first, f != " " && f != "#" && f != "}" {
            let t = line.firstMatch(of: /^(?:@\w+ |public |package |private |fileprivate |internal |final )*(?:struct|class|enum|actor) (\w+)/)
            current = t.map { String($0.1) }
            continue
        }
        guard let type = current,
              let m = line.firstMatch(of: /^    (?:public |package |private |fileprivate |internal |nonisolated\(unsafe\) )*(?:let|var) (\w+)(.*)$/)
        else { continue }
        let rest = String(m.2)
        let vm = rest.contains("VMWord<"), at = rest.contains("Atomic<") || rest.contains("= Atomic(")
        if vm || at { out.append(("\(type).\(m.1)", vm)) }
    }
    return out
}

/// The table's problems over `decls`.
func coreWordProblems(_ decls: [(key: String, vmWord: Bool)], table: [String: CoreWordRow]) -> [String] {
    var problems: [String] = []
    for d in decls {
        switch table[d.key] {
        case nil: problems.append("\(d.key): no row")
        case .point: if !d.vmWord { problems.append("\(d.key): taken but declared Atomic") }
        case .notPoint: if d.vmWord { problems.append("\(d.key): declared VMWord but not taken") }
        }
    }
    let keys = Set(decls.map(\.key))
    for k in table.keys where !keys.contains(k) { problems.append("\(k): a row with no such declaration") }
    return problems.sorted()
}

@Suite struct CoreWordRuleTests {
    @Test func everyCoreAtomicHasARow() throws {
        var decls: [(key: String, vmWord: Bool)] = []
        let base = seededRepo + "/Sources/KajoVM"
        var files = 0
        for rel in FileManager.default.enumerator(atPath: base)?.compactMap({ $0 as? String }) ?? []
        where rel.hasSuffix(".swift") && !rel.hasPrefix("Platform/") && rel != "ObjectMemory/HeapAtomics.swift"
            && rel != "Workers/VMWords.swift" {
            files += 1
            decls += coreWordDeclarations(try String(contentsOfFile: base + "/" + rel, encoding: .utf8))
        }
        let problems = coreWordProblems(decls, table: coreWordTable)
        print("core-words files=\(files) declarations=\(decls.count) points=\(decls.filter(\.vmWord).count) problems=\(problems.count)")
        #expect(decls.count > 50)
        for p in problems { Issue.record("\(p)") }
    }

    /// Each form the scan must find, and what it must not.
    @Test func thePlantedDeclarationsAreFound() {
        let src = """
        @unsafe struct A {
            let x: UnsafeMutablePointer<Atomic<UInt64>>
            let y = Atomic<Int>(0)
            private let z = Atomic<Bool>(false)
            let w: UnsafeMutablePointer<VMWord<UInt32>>
            let v = VMWord<UInt64>(1)
            // let c: Atomic<Int> in a comment
            let s = "Atomic<Int> in a string"
            func f() {
                let local = Atomic<Int>(0)
            }
        }
        final class B {
            private let closed = Atomic<Bool>(false)
        }
        func g() -> UnsafeMutablePointer<Atomic<UInt32>> {
            let p = UnsafeMutablePointer<Atomic<UInt32>>.allocate(capacity: 1)
        }
        """
        let decls = coreWordDeclarations(src)
        #expect(decls.map(\.key) == ["A.x", "A.y", "A.z", "A.w", "A.v", "B.closed"], "\(decls)")
        let table: [String: CoreWordRow] = ["A.x": .point, "A.y": .notPoint("r"), "A.w": .notPoint("r"), "A.v": .point,
                                            "B.closed": .notPoint("r"), "A.gone": .point]
        #expect(coreWordProblems(decls, table: table) == [
            "A.gone: a row with no such declaration", "A.w: declared VMWord but not taken",
            "A.x: taken but declared Atomic", "A.z: no row",
        ])
    }
}
