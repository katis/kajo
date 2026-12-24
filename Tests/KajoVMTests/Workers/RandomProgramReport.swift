// What a random program's VM holds when its root ended with an error or a
// wrong answer (docs/modules/soak-wrong-answer.md, item 1): read before the
// VM is closed, printed only then. The soak said once that the root added
// nil and not which task's slot it was, nor whether that task had ended with
// an error of its own, which leaves the same nil.

import Testing
@testable import KajoVM

/// The report's lines. The program names every place itself: the root adds
/// twice a task, first the task's slot of global 12 (its answer), then the
/// sum of its slot of global 10 (what it published), so the n-th `add` of
/// the root's bytecodes names both.
func randomFailureReport(_ rt: Runtime, _ p: RandomProgram, root: Oop) -> [String] {
    let error = rt.vm.error(of: root)
    let byProcess = unsafe rt.vm.state.pointee.errors.withLock { $0.byProcess }
    let c = rt.vm.counters
    return rt.vm.inspect { om in
        let img = rt.image
        func isClass(_ o: Oop, _ cls: UInt64) -> Bool { o.isObject && om.isUsedReference(o) && om.classIndex(of: o) == cls }
        func name(_ o: Oop) -> String { o == img.nilObject ? "nil" : o.isSmallInteger ? "\(o.smallIntegerValue)"
            : !o.isObject ? "\(o)" : !om.isUsedReference(o) ? "a free entry \(o)" : "one \(img.className(om.classIndex(of: o)) ?? "?")" }
        /// Slot `i` (0-based) of the Array in global `g`; nil when there is none.
        func slot(_ g: Int, _ i: Int) -> Oop? {
            let a = om.load(img.globals, g - 1)
            guard isClass(a, WellKnown.array), i < Int(om.count(of: a)) else { return nil }
            return om.load(a, i)
        }
        /// `nil sum: o` as the program computes it, or what stopped it.
        var visits = 0
        func sum(_ o: Oop) -> (Int64, String?) {
            visits += 1
            if visits > 100_000 { return (0, "more than 100000 objects") }
            if o == img.nilObject { return (0, nil) }
            if o.isSmallInteger { return (o.smallIntegerValue, nil) }
            guard isClass(o, WellKnown.array), om.count(of: o) >= 8 else { return (0, "it holds \(name(o))") }
            var total: Int64 = 0
            for i in 0..<8 {
                let (v, bad) = sum(om.load(o, i))
                if let bad { return (total, bad) }
                total &+= v
            }
            return (total, nil)
        }

        // Which add the root stopped at, by its own bytecodes.
        var place = "the root ended with no error"
        if let error {
            place = "pc \(error.pc) of \(error.method ?? "?") is none of the root's adds"
            if error.method == "UndefinedObject>>root", let s = img.symbol("root"),
               let m = img.lookup(om.classIndex(of: img.nilObject), s) {
                let bytes = om.bytes(of: om.load(m, MethodLayout.bytecodes))
                var at = 0, adds = 0
                while let i = decodeInstruction(bytes, at: at) {
                    if i.op == .add {
                        if at == error.pc {
                            place = "pc \(at) is the root's add \(adds + 1) of \(2 * p.tasks): task \(adds / 2)'s "
                                + (adds % 2 == 0 ? "slot of global 12 (its answer)" : "sum of global 10 (what it published)")
                        }
                        adds += 1
                    }
                    at += i.length
                }
            }
        }

        // The root forks the tasks in order and nothing else forks, so a
        // task's Process id is the root's and its number. The program keeps
        // no reference to a task's Process: its object is read if it was
        // promoted and no sweep has freed it; the error log keeps every id.
        let rootId = om.load(root, ProcessLayout.id).smallIntegerValue
        var processes: [Int64: Oop] = [:]
        var classes = [Bool](repeating: false, count: Int(WellKnown.process) + 1)
        classes[Int(WellKnown.process)] = true
        om.walkInstances(of: classes) { q in
            let id = om.load(q, ProcessLayout.id)
            if id.isSmallInteger { processes[id.smallIntegerValue] = q }
            return true
        }
        var live = Set<Int64>()
        let records = unsafe rt.vm.state.pointee.sched.pointee.recordHighWater
        for i in 0..<records {
            let q = unsafe rt.vm.state.pointee.records[i].process
            if q != .none { live.insert(om.load(q, ProcessLayout.id).smallIntegerValue) }
        }

        var out = ["random-failure seed=\(p.seed) tasks=\(p.tasks) \(place)"]
        for i in 0..<p.tasks {
            let id = rootId + 1 + Int64(i)
            var ended = live.contains(id) ? "has not ended" : "ended"
            if let e = byProcess[id] { ended += " with an error: \(e)" }
            else if let q = processes[id] { ended += ", its Process answered \(name(om.load(q, ProcessLayout.result)))" }
            else { ended += " with no error, its Process is no longer in old space" }
            let answer = slot(12, i).map(name) ?? "no slot"
            var published = "no slot"
            if let o = slot(10, i) {
                let (v, bad) = sum(o)
                published = name(o) + (bad.map { ", no sum: \($0)" } ?? ", sum \(v)")
            }
            var exit = "no Semaphore"
            if let s = slot(13, i), isClass(s, WellKnown.semaphore) {
                exit = "excess \(name(om.load(s, SemaphoreLayout.excessSignals)))"
                    + (om.load(s, SemaphoreLayout.firstWaiter) == img.nilObject ? "" : ", with a waiter")
            }
            out.append("random-failure seed=\(p.seed) task \(i): \(ended); global 12: \(answer), the model \(p.answers[i]); "
                       + "global 10: \(published), the model \(p.published[i].map { "an Array, sum \($0)" } ?? "nil"); exit Semaphore: \(exit)")
        }
        let f = om.fallbackSnapshot, l = om.largeObjectCounters
        out.append("random-failure seed=\(p.seed) processErrors=\(c.processErrors) forks=\(c.forks) blocks=\(f.blocksInUse) "
                   + "softLimit=\(f.softLimitBlocks) largeAllocations=\(l.allocations) largeFailures=\(l.failures) "
                   + "lastLargeFailure=\(f.lastLargeFailure) (1: past the limit, 2: no run) collections=\(om.counters.collections)")
        return out
    }
}

/// The planted faults: a task that does not store its answer, one that
/// stores a wrong one, and one that ends with an error before it stores
/// (the same nil in the root's hands as the first).
enum PlantedTaskFault: CaseIterable {
    case noStore, wrongStore, error

    /// `p` with the fault in task `i`; nil when the store was not found once.
    func plant(_ p: RandomProgram, task i: Int) -> RandomProgram? {
        let store = "  push_nil\n  push_int 12\n  send globalAt: 1\n  push_int \(i + 1)\n  push_temp 1\n  send at:put: 2\n  pop\n"
        let parts = p.source.components(separatedBy: store)
        guard parts.count == 2 else { return nil }
        let instead = switch self {
        case .noStore: ""
        case .wrongStore: store.replacingOccurrences(of: "push_temp 1", with: "push_int 7")
        case .error: "  push_nil\n  push_int 1\n  add\n  pop\n" + store
        }
        return RandomProgram(seed: p.seed, source: parts.joined(separator: instead), expected: p.expected, tasks: p.tasks,
                             answers: p.answers, published: p.published)
    }
}

@Test(arguments: PlantedTaskFault.allCases)
func aFailedProgramSaysWhichTaskAndWhy(_ fault: PlantedTaskFault) throws {
    let p = randomProgram(489), task = 2
    let planted = try #require(fault.plant(p, task: task))
    let rt = try RandomConfig.exhaustedReserveOffload.runtime(planted)
    let root = rt.spawn("root")
    #expect(rt.waitAllTerminated(underThreadSanitizer ? 600 : 120))
    let lines = randomFailureReport(rt, planted, root: root)
    print(lines.map { "planted \(fault): \($0)" }.joined(separator: "\n"))
    #expect(lines.count == p.tasks + 2)
    let first = lines[0], own = lines[1 + task]
    if fault == .wrongStore {
        #expect(rt.vm.error(of: root) == nil && first.contains("the root ended with no error"), "\(first)")
        #expect(own.contains("global 12: 7, the model \(p.answers[task])"), "\(own)")
    } else {
        #expect(first.contains("is the root's add \(2 * task + 1) of \(2 * p.tasks): task \(task)'s slot of global 12"), "\(first)")
        #expect(own.contains("global 12: nil, the model \(p.answers[task])"), "\(own)")
    }
    // The two that leave nil are told apart.
    #expect(own.contains("ended with an error: doesNotUnderstand #+") == (fault == .error), "\(own)")
    // Every other line agrees with the model, and no Semaphore has a signal left.
    for i in 0..<p.tasks {
        let l = lines[1 + i]
        #expect(l.contains("exit Semaphore: excess 0") && !l.contains("has not ended"), "\(l)")
        if i != task { #expect(l.contains("global 12: \(p.answers[i]), the model \(p.answers[i]);"), "\(l)") }
        #expect(l.contains(p.published[i].map { "sum \($0), the model an Array, sum \($0);" } ?? "nil, sum 0, the model nil;"), "\(l)")
    }
    rt.stop()
}

/// The whole path: `runRandom` prints the report itself, and says nothing of
/// the kind for the program without the fault.
@Test func aFailedProgramIsReportedByItsRun() throws {
    let p = randomProgram(489)
    let planted = try #require(PlantedTaskFault.noStore.plant(p, task: 2))
    #expect(try runRandom(p, .eightWorkers) == p.expected)
    withKnownIssue { try runRandom(planted, .eightWorkers) }
}

/// Old space's blocks, lowest first: `R`/`r` a run's head and the rest of it,
/// `o` an ordinary block in use, `.` a free one.
private func blockMap(_ rt: Runtime) -> String {
    rt.vm.inspect { om in
        let h = om.heap
        return String((0..<h.blockCount).map { b in
            !h.isInUse(b) ? "." : h.kind(b) == BlockKind.head ? "R" : h.kind(b) == BlockKind.continuation ? "r" : "o"
        })
    }
}

/// The exhausted-reserve heap holds what its programs may hold at once
/// (`exhaustedHeap`): with every task but one keeping its large Array, laid
/// so that single blocks lie between them, the last task's request finds a
/// run. Runs never move, so free blocks that lie apart are no run, whatever
/// their number.
@Test(arguments: 2...6)
func theExhaustedHeapHasARunForTheLastTask(_ tasks: Int) throws {
    let p = RandomProgram(seed: 0, source: """
    method UndefinedObject root temps=1
      push_lit @Array
      push_lit 5000
      send new: 1
      size
      return_top
    end

    """, expected: 5000, tasks: tasks, answers: [], published: [])
    let rt = try RandomConfig.exhaustedReserveOffload.runtime(p)
    // The block of small live objects, then a free block and a run in turns.
    _ = rt.vm.newArray(3000)
    var singles: [Oop] = []
    for _ in 1..<tasks {
        singles.append(rt.vm.newArray(4000))
        _ = rt.vm.newArray(5000)
    }
    let before = blockMap(rt)
    for s in singles { rt.vm.release(s) }
    let root = rt.spawn("root")
    #expect(rt.waitAllTerminated(underThreadSanitizer ? 600 : 120))
    let error = rt.vm.error(of: root)
    print("exhausted heap tasks=\(tasks) before \(before) after \(blockMap(rt)) error \(error.map(String.init(describing:)) ?? "none")")
    #expect(error == nil && rt.vm.result(of: root) == Oop(smallInteger: 5000))
    rt.stop()
}
