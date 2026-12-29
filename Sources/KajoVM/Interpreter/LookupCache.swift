// The lookup cache (docs/modules/interpreter.md, "Send and the lookup
// cache"; docs/modules/lookup-step.md): lines of two entries, by class index
// and selector. A line's first entries lie one after another, its second
// ones behind them all, so a send probes the first as if there were no
// second, and so does compiled code (`CACHE_ENTRIES` is the number of
// lines). A lookup that the first entry does not answer goes out of line,
// where the second is looked at before the dictionaries.
//
// An entry is oops: every one is emptied when its worker sees that a stop
// has passed (`Machine.flushCache`).

/// One lookup cache entry: class index, selector, method.
struct CacheEntry {
    var classIndex: UInt64
    var selector: UInt64
    var method: UInt64
}

extension InterpreterState {
    static let cacheLines = 2048
    static let cacheEntries = 2 * cacheLines
}

/// `count` empty entries.
func makeCache(_ count: Int) -> UnsafeMutablePointer<CacheEntry> {
    let cache = UnsafeMutablePointer<CacheEntry>.allocate(capacity: count)
    unsafe cache.initialize(repeating: CacheEntry(classIndex: 0, selector: 0, method: 0), count: count)
    return unsafe cache
}

/// The line of a class and a selector.
@_transparent
func cacheIndex(_ cls: UInt64, _ sel: UInt64) -> Int {
    unsafe Int(truncatingIfNeeded: (sel &>> 4) ^ cls) & (InterpreterState.cacheLines &- 1)
}

/// The method the line that starts at `e` holds for the pair, or 0. Found
/// in the second entry, the two change places: the next send finds it, and
/// the one that leaves the line is the one asked for longer ago.
@inline(__always)
func cacheFind(_ e: UnsafeMutablePointer<CacheEntry>, _ cls: UInt64, _ sel: UInt64) -> UInt64 {
    if unsafe e.pointee.classIndex == cls && e.pointee.selector == sel { return unsafe e.pointee.method }
    let second = unsafe e + InterpreterState.cacheLines
    guard unsafe second.pointee.classIndex == cls && second.pointee.selector == sel else { return 0 }
    let found = unsafe second.pointee
    unsafe second.pointee = e.pointee
    unsafe e.pointee = found
    return found.method
}

/// The pair's method into the line's first entry, what was there into the
/// second. For a pair the line does not hold (`cacheFind` answered 0).
@inline(__always)
func cacheFill(_ e: UnsafeMutablePointer<CacheEntry>, _ cls: UInt64, _ sel: UInt64, _ method: UInt64) {
    unsafe (e + InterpreterState.cacheLines).pointee = e.pointee
    unsafe e.pointee = CacheEntry(classIndex: cls, selector: sel, method: method)
}
