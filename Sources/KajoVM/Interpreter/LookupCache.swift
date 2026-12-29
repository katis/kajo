// The lookup cache (docs/modules/interpreter.md, "Send and the lookup
// cache"; docs/modules/lookup-step.md): lines of two entries, by class index
// and selector. A line's first entries lie one after another, its second
// ones behind them all, so a send probes the first as if there were no
// second, and so does compiled code (`CACHE_ENTRIES` is the number of
// lines). A lookup that the first entry does not answer goes out of line,
// where the second is looked at before the dictionaries.
//
// An entry is oops: none may be found once its worker has seen that a stop
// has passed (`Machine.flushCache`), or an old method runs. Behind a cache's
// entries lie its notes, a bit a line: every new pair enters through
// `cacheFill`, which sets the line's bit, and an emptying empties the lines
// whose bit is set. The exchange in `cacheFind` writes a line's two entries
// too, with no note: it moves what is inside a line already noted. Compiled
// code reads the entries and writes none.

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

/// The words of a cache's notes, a bit a line.
private let cacheNoteWords = unsafe InterpreterState.cacheLines / 64

@inline(__always)
private func cacheNotes(_ cache: UnsafeMutablePointer<CacheEntry>, _ entries: Int) -> UnsafeMutablePointer<UInt64> {
    unsafe UnsafeMutableRawPointer(cache + entries).assumingMemoryBound(to: UInt64.self)
}

/// An empty cache of `entries` entries, the interpreter's `cacheEntries` or
/// native code's own `cacheLines` (one a line), and its notes behind them.
func makeCache(_ entries: Int) -> UnsafeMutablePointer<CacheEntry> {
    let bytes = entries * MemoryLayout<CacheEntry>.stride + cacheNoteWords * 8
    let raw = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16)
    unsafe Bytes.set(raw, 0, bytes)
    _ = unsafe (raw + entries * MemoryLayout<CacheEntry>.stride).bindMemory(to: UInt64.self, capacity: cacheNoteWords)
    return unsafe raw.bindMemory(to: CacheEntry.self, capacity: entries)
}

/// Release what `makeCache` made.
func destroyCache(_ cache: UnsafeMutablePointer<CacheEntry>) { unsafe UnsafeMutableRawPointer(cache).deallocate() }

/// The line of a class and a selector.
@_transparent
func cacheIndex(_ cls: UInt64, _ sel: UInt64) -> Int {
    unsafe Int(truncatingIfNeeded: (sel &>> 4) ^ cls) & (InterpreterState.cacheLines &- 1)
}

/// The method the line that starts at `e` holds for the pair, or 0. Found
/// in the second entry, the two change places: the next send finds it, and
/// the one that leaves the line is the one asked for longer ago. The
/// exchange notes nothing: both entries are of one line, and an entry that
/// is there was put there by `cacheFill`, which noted the line, with no
/// emptying since.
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

/// The pair's method into the first entry of its line `line` and the line
/// noted; what was there goes into the second entry where a line has two.
/// For a pair the line does not hold. `entries`: the cache's size
/// (`makeCache`). `unnoted`: the broken variant
/// (`TestSwitches.fillsNotNoted`).
@inline(__always)
func cacheFill(_ cache: UnsafeMutablePointer<CacheEntry>, _ entries: Int, _ line: Int, _ cls: UInt64, _ sel: UInt64,
               _ method: UInt64, unnoted: Bool = false) {
    if !unnoted { unsafe cacheNotes(cache, entries)[line &>> 6] |= 1 &<< UInt64(line & 63) }
    if unsafe entries == InterpreterState.cacheEntries { unsafe cache[line + InterpreterState.cacheLines] = cache[line] }
    unsafe cache[line] = CacheEntry(classIndex: cls, selector: sel, method: method)
}

/// Empty the lines filled since the last emptying: one after another, or
/// past half of them the whole at once (docs/modules/lookup-step.md, "The
/// emptying"). `keepSecond`: the broken variant
/// (`TestSwitches.flushKeepsSecondEntries`).
@inline(never)
func cacheEmpty(_ cache: UnsafeMutablePointer<CacheEntry>, _ entries: Int, keepSecond: Bool = false) {
    let notes = unsafe cacheNotes(cache, entries), lines = unsafe InterpreterState.cacheLines
    var filled = 0
    for w in 0..<cacheNoteWords { unsafe filled &+= notes[w].nonzeroBitCount }
    if filled == 0 { return }
    let two = entries > lines && !keepSecond
    if filled > lines / 2 {
        unsafe Bytes.set(cache, 0, (two ? entries : lines) * MemoryLayout<CacheEntry>.stride)
        unsafe Bytes.set(notes, 0, cacheNoteWords * 8)
        return
    }
    let empty = CacheEntry(classIndex: 0, selector: 0, method: 0)
    for w in 0..<cacheNoteWords {
        var bits = unsafe notes[w]
        if bits == 0 { continue }
        unsafe notes[w] = 0
        while bits != 0 {
            let line = w &<< 6 | bits.trailingZeroBitCount
            bits &= bits &- 1
            unsafe cache[line] = empty
            if two { unsafe cache[line &+ lines] = empty }
        }
    }
}

/// Every entry and every note of the cache is zero: the whole compared
/// with itself a word on. What a debug build asserts after each emptying.
func cacheIsEmpty(_ cache: UnsafeMutablePointer<CacheEntry>, _ entries: Int) -> Bool {
    let raw = UnsafeRawPointer(cache), bytes = entries * MemoryLayout<CacheEntry>.stride + cacheNoteWords * 8
    return unsafe raw.load(as: UInt64.self) == 0 && Bytes.compare(raw, raw + 8, bytes - 8) == 0
}
