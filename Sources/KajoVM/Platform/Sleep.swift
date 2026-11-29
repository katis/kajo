#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif // Sleep: see the comment at the end of this file.
#if !KAJO_SEEDED
enum Sleep {
    /// Sleep the calling thread for about `us` microseconds.
    @_transparent static func microseconds(_ us: UInt32) { _ = usleep(us) }
    /// Give the processor to another runnable thread.
    @_transparent static func yield() { _ = sched_yield() }
}
#endif

// Sleep (docs/modules/foundations.md): a short sleep and a yield of the
// processor. Neither is a wait on a condition; every wait inside the VM is
// a `PlatformCondition` wait a stop can reach (AGENTS.md). The same calls
// on both systems (docs/modules/linux.md).
