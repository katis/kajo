// A serving `kajo`'s end (`serveTarget` in main.swift): its last line, and
// since calling C, part 4d (docs/modules/ffi-main-thread.md, step 1), the end
// made from a signal's watcher thread when the main worker is held in C.
// Here and not in main.swift: functions there are the main actor's, and the
// watcher's thread calls these.

import Foundation
import KajoDev
import KajoVM

/// Close the target, print what a serving `kajo` prints at its end, exit 0.
func serveEnd(_ target: DevTarget) -> Never {
    let engine = target.vm.engine
    let closed = target.close()
    if closed.undeliveredSignals > 0 {
        FileHandle.standardError.write("kajo: closed with \(closed.undeliveredSignals) signals undelivered (\(closed))\n".data(using: .utf8)!)
    }
    // Serving under the JIT, step 1: the end line, the engine and, under a
    // compile thread, its counters, read after the close joined it.
    print(serveEndLine(engine: engine, closed))
    unsafe fflush(stdout)
    jitStoppedLine(closed.nativeField("jitStopped"))
    exit(0)
}

/// A serving `kajo`'s last line (docs/modules/jit-serving.md, step 1): the
/// engine and, under a compile thread, what it did: methods lowered, groups
/// published, entries into compiled code at a send and at a block, the
/// code's bytes, the thread's CPU, and why compiling stopped (`-`: it did
/// not). With a module or code compiled before the start, its native sends.
func serveEndLine(engine: String, _ closed: ShellCloseReport) -> String {
    let jitNames = ["jitLowered", "nativeGroupsPublished", "jitEntered", "jitBlockEntered", "jitCodeBytes", "jitCpuMs", "jitStopped"]
    let names = engine.hasPrefix("jit-") ? jitNames : closed.nativeFields.isEmpty ? [] : ["nativeBound", "nativeSends"]
    return (["kajo: end engine=\(engine)"] + names.map { "\($0)=\(closed.nativeField($0) ?? "-")" }).joined(separator: " ")
}

/// Calling C, part 4d: who makes a serving `kajo`'s end, once.
final class ServeEnding: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    private var watching = false
    /// The first signal starts one watcher; true for it only.
    func watch() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if watching { return false }
        watching = true
        return true
    }
    /// The end is this caller's when nobody claimed it and `why` answers a
    /// reason (read under the lock, before the claim).
    func claim(when why: () -> String?) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed, let w = why() else { return nil }
        claimed = true
        return w
    }
}
