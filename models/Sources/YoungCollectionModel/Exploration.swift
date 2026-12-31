// The young-collection model on the shared explorer and memory model.

@_exported import ModelKit

public typealias Trace = ModelKit.Trace<Claim>
public typealias Report = ModelKit.Report<Claim>

public func explore(_ config: Configuration, stopAtFirstViolation: Bool = false) -> Report {
    exploreModel(Model(config), stopAtFirstViolation: stopAtFirstViolation)
}

/// Livelock (docs/modules/epoch-progress.md): can a run in which every thread
/// that has a step takes one go on for ever and never finish?
public func exploreFairCycles(_ config: Configuration) -> FairCycleReport { fairCycles(Model(config)) }

extension Model: FairModel {
    /// The workers, C, O (or R), then each thread's store buffer.
    var fairThreads: Int { 2 * (config.workers + 2) }

    func threadSteps(_ s: State) -> [(thread: Int, step: Step)] {
        var out: [(thread: Int, step: Step)] = []
        func by(_ t: Int) -> Emit { { _, next, v in out.append((t, Step(label: "", next: next, violation: v))) } }
        for w in 0..<config.workers { workerSteps(s, w, by(w)) }
        collectorThreadSteps(s, by(collectorThread))
        if config.recordReader { readerSteps(s, by(oldSpaceThread)) } else { oldSpaceSteps(s, by(oldSpaceThread)) }
        for t in s.memory.buffers.indices { drainSteps(s, t, by(config.workers + 2 + t)) }
        return out
    }
}
