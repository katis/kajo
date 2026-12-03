import Synchronization

// The VM's own words whose order a protocol argues from
// (docs/modules/seeded-points.md): the ten words part 1's rule took, each
// declared as a `VMWord` where it was an `Atomic`. In the default build a
// `VMWord` is an `Atomic`, the same type under another name, so the code is
// the same byte for byte (the release `kajo`'s code sections compared at the
// module's commits). In the seeded build it is a wrapper of the same size
// whose every non-relaxed operation, every compare-exchange and every
// exchange is a scheduling point (kind `word`) before the operation, as the
// heap words' are (`HeapAtomics.swift`, kind `atomic`). Relaxed loads and
// stores are not points. A word is taken under the rule in part 1: it has a
// non-relaxed operation, and a model in docs/models/ has a step on it or a
// test switch's broken variant acts on it; a counter never.
// `SeededRuleTests.everyCoreAtomicHasARow` keeps every `Atomic` and `VMWord`
// declaration of the core in a table, so a new word is decided, not missed.
//
// The taken words: VMState.epoch (E), WorkerShared.epoch, WorkerShared.hazard0
// and hazard1, VMState.hazardsHeld, YoungState.collecting, YoungState.afterH1,
// YoungState.scanWords, VMState.flag (the flag line, the barrier word in it),
// NurseryState.rem, MarkingState.rootScans.

#if !KAJO_SEEDED
typealias VMWord<Value: AtomicRepresentable> = Atomic<Value>
#else
typealias VMWord<Value: AtomicRepresentable> = SeededVMWord<Value>

/// A taken word in the seeded build: an `Atomic` of the same size. Every
/// operation runs seq_cst: one thread runs at a time, and a stronger
/// ordering adds no behaviour (the heap words' seeded form does the same).
/// `Atomic`'s operations are declared per type, so are these.
struct SeededVMWord<Value: AtomicRepresentable>: ~Copyable {
    let word: Atomic<Value>
    init(_ v: Value) { word = Atomic(v) }
}
extension SeededVMWord where Value == UInt64 {
    func load(ordering: AtomicLoadOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> UInt64 {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.load(ordering: .sequentiallyConsistent)
    }
    func store(_ v: UInt64, ordering: AtomicStoreOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        word.store(v, ordering: .sequentiallyConsistent)
    }
    func exchange(_ v: UInt64, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> UInt64 {
        Seeded.wordPoint(file, line)
        return word.exchange(v, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt64, desired: UInt64, ordering: AtomicUpdateOrdering,
                         _ file: StaticString = #fileID, _ line: UInt = #line) -> (exchanged: Bool, original: UInt64) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt64, desired: UInt64, successOrdering: AtomicUpdateOrdering,
                         failureOrdering: AtomicLoadOrdering, _ file: StaticString = #fileID,
                         _ line: UInt = #line) -> (exchanged: Bool, original: UInt64) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, successOrdering: .sequentiallyConsistent,
                                    failureOrdering: .sequentiallyConsistent)
    }
    @discardableResult
    func wrappingAdd(_ v: UInt64, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: UInt64, newValue: UInt64) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.wrappingAdd(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func wrappingSubtract(_ v: UInt64, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: UInt64, newValue: UInt64) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.wrappingSubtract(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func bitwiseOr(_ v: UInt64, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: UInt64, newValue: UInt64) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.bitwiseOr(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func bitwiseAnd(_ v: UInt64, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: UInt64, newValue: UInt64) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.bitwiseAnd(v, ordering: .sequentiallyConsistent)
    }
}

extension SeededVMWord where Value == Int {
    func load(ordering: AtomicLoadOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> Int {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.load(ordering: .sequentiallyConsistent)
    }
    func store(_ v: Int, ordering: AtomicStoreOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        word.store(v, ordering: .sequentiallyConsistent)
    }
    func exchange(_ v: Int, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> Int {
        Seeded.wordPoint(file, line)
        return word.exchange(v, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: Int, desired: Int, ordering: AtomicUpdateOrdering,
                         _ file: StaticString = #fileID, _ line: UInt = #line) -> (exchanged: Bool, original: Int) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: Int, desired: Int, successOrdering: AtomicUpdateOrdering,
                         failureOrdering: AtomicLoadOrdering, _ file: StaticString = #fileID,
                         _ line: UInt = #line) -> (exchanged: Bool, original: Int) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, successOrdering: .sequentiallyConsistent,
                                    failureOrdering: .sequentiallyConsistent)
    }
    @discardableResult
    func wrappingAdd(_ v: Int, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: Int, newValue: Int) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.wrappingAdd(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func wrappingSubtract(_ v: Int, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: Int, newValue: Int) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.wrappingSubtract(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func bitwiseOr(_ v: Int, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: Int, newValue: Int) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.bitwiseOr(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func bitwiseAnd(_ v: Int, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: Int, newValue: Int) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.bitwiseAnd(v, ordering: .sequentiallyConsistent)
    }
}

extension SeededVMWord where Value == UInt32 {
    func load(ordering: AtomicLoadOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> UInt32 {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.load(ordering: .sequentiallyConsistent)
    }
    func store(_ v: UInt32, ordering: AtomicStoreOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        word.store(v, ordering: .sequentiallyConsistent)
    }
    func exchange(_ v: UInt32, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> UInt32 {
        Seeded.wordPoint(file, line)
        return word.exchange(v, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt32, desired: UInt32, ordering: AtomicUpdateOrdering,
                         _ file: StaticString = #fileID, _ line: UInt = #line) -> (exchanged: Bool, original: UInt32) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt32, desired: UInt32, successOrdering: AtomicUpdateOrdering,
                         failureOrdering: AtomicLoadOrdering, _ file: StaticString = #fileID,
                         _ line: UInt = #line) -> (exchanged: Bool, original: UInt32) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, successOrdering: .sequentiallyConsistent,
                                    failureOrdering: .sequentiallyConsistent)
    }
    @discardableResult
    func wrappingAdd(_ v: UInt32, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: UInt32, newValue: UInt32) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.wrappingAdd(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func wrappingSubtract(_ v: UInt32, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: UInt32, newValue: UInt32) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.wrappingSubtract(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func bitwiseOr(_ v: UInt32, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: UInt32, newValue: UInt32) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.bitwiseOr(v, ordering: .sequentiallyConsistent)
    }
    @discardableResult
    func bitwiseAnd(_ v: UInt32, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID,
              _ line: UInt = #line) -> (oldValue: UInt32, newValue: UInt32) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.bitwiseAnd(v, ordering: .sequentiallyConsistent)
    }
}

extension SeededVMWord where Value == UInt8 {
    func load(ordering: AtomicLoadOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> UInt8 {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.load(ordering: .sequentiallyConsistent)
    }
    func store(_ v: UInt8, ordering: AtomicStoreOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        word.store(v, ordering: .sequentiallyConsistent)
    }
    func exchange(_ v: UInt8, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> UInt8 {
        Seeded.wordPoint(file, line)
        return word.exchange(v, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt8, desired: UInt8, ordering: AtomicUpdateOrdering,
                         _ file: StaticString = #fileID, _ line: UInt = #line) -> (exchanged: Bool, original: UInt8) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: UInt8, desired: UInt8, successOrdering: AtomicUpdateOrdering,
                         failureOrdering: AtomicLoadOrdering, _ file: StaticString = #fileID,
                         _ line: UInt = #line) -> (exchanged: Bool, original: UInt8) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, successOrdering: .sequentiallyConsistent,
                                    failureOrdering: .sequentiallyConsistent)
    }
}

extension SeededVMWord where Value == Bool {
    func load(ordering: AtomicLoadOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> Bool {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        return word.load(ordering: .sequentiallyConsistent)
    }
    func store(_ v: Bool, ordering: AtomicStoreOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) {
        if ordering != .relaxed { Seeded.wordPoint(file, line) }
        word.store(v, ordering: .sequentiallyConsistent)
    }
    func exchange(_ v: Bool, ordering: AtomicUpdateOrdering, _ file: StaticString = #fileID, _ line: UInt = #line) -> Bool {
        Seeded.wordPoint(file, line)
        return word.exchange(v, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: Bool, desired: Bool, ordering: AtomicUpdateOrdering,
                         _ file: StaticString = #fileID, _ line: UInt = #line) -> (exchanged: Bool, original: Bool) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, ordering: .sequentiallyConsistent)
    }
    func compareExchange(expected: Bool, desired: Bool, successOrdering: AtomicUpdateOrdering,
                         failureOrdering: AtomicLoadOrdering, _ file: StaticString = #fileID,
                         _ line: UInt = #line) -> (exchanged: Bool, original: Bool) {
        Seeded.wordPoint(file, line)
        return word.compareExchange(expected: expected, desired: desired, successOrdering: .sequentiallyConsistent,
                                    failureOrdering: .sequentiallyConsistent)
    }
}

/// `YoungHost.swift`'s private `atoms` makes the young per-nursery flags;
/// two of them (`collecting`, `afterH1`) are taken words. In the seeded
/// build this overload makes those two: the call sites choose it by the
/// type their field is declared with, and the default build has none.
func atoms<T: AtomicRepresentable>(_ n: Int, _ v: T) -> UnsafeMutablePointer<SeededVMWord<T>> {
    let p = UnsafeMutablePointer<SeededVMWord<T>>.allocate(capacity: n)
    for i in 0..<n { unsafe (p + i).initialize(to: SeededVMWord(v)) }
    return unsafe p
}
#endif
