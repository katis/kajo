// Livelock: a search for a run that goes on for ever and never finishes
// although every thread that could take a step takes one. The explorer
// (`Explorer.swift`) checks safety and deadlock, and a thread that spins
// always has a step, so a wait that only the spinning thread could end is
// neither (docs/models/young-collection.md, "2026-12-31").
//
// Weak fairness, thread by thread: a run is unfair when some thread could
// take a step from some moment on without a break and never does. In a finite
// graph a run that never ends stays, from some moment on, in one strongly
// connected component. A component holds a fair run exactly when each thread
// either takes a step inside it or has no step in one of its states: the run
// that goes round all of the component is then fair, and any other component
// must be left. So one pass over the components decides it.

import Foundation

public protocol FairModel: ExplorableModel {
    /// The steps of `successors`, each with the thread that takes it. A
    /// store buffer's drain is a thread of its own per buffer: a buffered
    /// store becomes visible in the end.
    func threadSteps(_ s: State) -> [(thread: Int, step: Transition<State, Claim>)]
    var fairThreads: Int { get }
}

public struct FairCycleReport: Sendable, CustomStringConvertible {
    public var states: Int
    public var transitions: Int
    /// Components with a step inside them (a cycle, or a step that changes
    /// nothing).
    public var cycles: Int
    /// Those that a fair run can stay in for ever.
    public var fairCycles: Int
    /// The shortest way into one, and the steps inside it.
    public var steps: [String] = []
    public var inside: [String] = []
    public var seconds: Double

    public var description: String {
        var s = "\(states) states, \(transitions) transitions, \(cycles) cycles, \(fairCycles) that a fair run never leaves, "
            + String(format: "%.2f s", seconds)
        if fairCycles > 0 {
            s += "\nlivelock:\n"
            for (i, l) in steps.enumerated() { s += "  \(i + 1). \(l)\n" }
            s += "  and then for ever:\n"
            for l in inside { s += "  - \(l)\n" }
        }
        return s
    }
}

/// Every state is kept with its steps: for configurations of some hundred
/// thousand states. A step that violates a claim is the explorer's to report
/// and is not followed here.
public func fairCycles<M: FairModel>(_ model: M) -> FairCycleReport {
    let start = Date()
    var states = [model.initialState()]
    var parent = [-1]
    var index = [model.fingerprint(states[0]): 0]
    var out: [[(thread: Int, next: Int)]] = []
    var transitions = 0
    var head = 0
    while head < states.count {
        var mine: [(thread: Int, next: Int)] = []
        for (t, step) in model.threadSteps(states[head]) where step.violation == nil {
            transitions += 1
            let f = model.fingerprint(step.next)
            if let j = index[f] {
                mine.append((t, j))
            } else {
                index[f] = states.count
                mine.append((t, states.count))
                states.append(step.next)
                parent.append(head)
            }
        }
        out.append(mine)
        head += 1
    }

    // Tarjan's components, without recursion.
    let n = states.count
    var number = [Int](repeating: -1, count: n), low = [Int](repeating: 0, count: n)
    var component = [Int](repeating: -1, count: n), position = [Int](repeating: 0, count: n)
    var stack: [Int] = [], components = 0, counter = 0
    // The breadth-first search numbers every state after its parent, and
    // every state is reached from state 0.
    var call = [0]
    while let v = call.last {
        if number[v] < 0 {
            number[v] = counter
            low[v] = counter
            counter += 1
            stack.append(v)
        }
        if position[v] < out[v].count {
            let u = out[v][position[v]].next
            position[v] += 1
            if number[u] < 0 { call.append(u) } else if component[u] < 0 { low[v] = min(low[v], number[u]) }
            continue
        }
        call.removeLast()
        if let p = call.last { low[p] = min(low[p], low[v]) }
        if low[v] == number[v] {
            while let u = stack.popLast() {
                component[u] = components
                if u == v { break }
            }
            components += 1
        }
    }

    var takes = [Set<Int>](repeating: [], count: components)
    var stops = [Set<Int>](repeating: [], count: components)
    let threads = Set(0..<model.fairThreads)
    for v in 0..<n {
        for (t, u) in out[v] where component[u] == component[v] { takes[component[v]].insert(t) }
        stops[component[v]].formUnion(threads.subtracting(out[v].map(\.thread)))
    }
    let cyclic = (0..<components).filter { !takes[$0].isEmpty }
    let fair = cyclic.filter { takes[$0].union(stops[$0]) == threads }
    var report = FairCycleReport(states: n, transitions: transitions, cycles: cyclic.count, fairCycles: fair.count,
                                 seconds: Date().timeIntervalSince(start))
    if !fair.isEmpty {
        let set = Set(fair)
        let first = (0..<n).first { set.contains(component[$0]) }!
        var path = [first]
        while parent[path.last!] >= 0 { path.append(parent[path.last!]) }
        path.reverse()
        report.steps = zip(path, path.dropFirst()).map { a, b in
            model.successors(states[a], labels: true).first { $0.next == states[b] }!.label
        }
        var seen = Set<String>()
        for v in 0..<n where component[v] == component[first] {
            for step in model.successors(states[v], labels: true) where step.violation == nil {
                if let u = index[model.fingerprint(step.next)], component[u] == component[v], seen.insert(step.label).inserted {
                    report.inside.append(step.label)
                }
            }
        }
    }
    return report
}
