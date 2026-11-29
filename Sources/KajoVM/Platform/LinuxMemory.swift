#if canImport(Glibc)
import Glibc
import Synchronization

// Memory on Linux (docs/modules/linux.md): the same reservations as
// Memory.swift's Darwin forms. The double mapping of ADR 0007 is a POSIX
// shared memory object (`shm_open`, unlinked at once, sized with
// `ftruncate`) mapped twice with `MAP_FIXED` over one anonymous
// reservation; its descriptor is closed once both mappings exist, so
// nothing is held but the mappings (`MemoryObject` is 0). No C target is
// needed (`memfd_create` is behind `_GNU_SOURCE`; open question 1).

/// The handle of the memory object a double mapping maps twice: nothing on
/// Linux (0), the same four bytes as Darwin's port.
typealias MemoryObject = UInt32

enum VirtualMemory {
    /// Distance between the heap and its alias (ADR 0007).
    static let aliasDistance: UInt64 = 1 << 32

    /// Names of the shared memory objects: unique in the process.
    private static let objects = Atomic<UInt64>(0)

    /// `mmap` and `munmap` (ThreadSanitizer intercepts them, as on Darwin).
    static func reserve(_ bytes: Int, probe: ReservationProbe? = nil) throws(ObjectMemoryError) -> UnsafeMutableRawPointer {
        if probe?.refuses() == true { throw .reservationFailed("mmap \(bytes) bytes: refused by the test probe") }
        let p = unsafe mmap(nil, bytes, PROT_READ | PROT_WRITE, MAP_ANONYMOUS | MAP_PRIVATE | MAP_NORESERVE, -1, 0)
        guard let p = unsafe p, unsafe p != MAP_FAILED else {
            throw .reservationFailed("mmap \(bytes) bytes: \(errno)")
        }
        unsafe probe?.reserved(p, bytes)
        return unsafe p
    }

    static func release(_ p: UnsafeMutableRawPointer, _ bytes: Int, probe: ReservationProbe? = nil) {
        _ = unsafe munmap(p, bytes)
        unsafe probe?.released(p)
    }

    /// Reserve `aliasDistance + bytes` and map one shared memory object of
    /// `bytes` at the start and again at `+ aliasDistance`.
    ///
    /// ThreadSanitizer cannot see that the two mappings alias: it intercepts
    /// each `mmap` and shadows each range apart, so an access through the
    /// alias and one through the base are different addresses to it, as on
    /// Darwin. Any protocol that uses the alias (module 6's RELOCATING
    /// state) is covered by tests and its ordering argument only (AGENTS.md).
    static func reserveTwice(_ bytes: Int, probe: ReservationProbe? = nil) throws(ObjectMemoryError) -> (UnsafeMutableRawPointer, MemoryObject) {
        precondition(bytes > 0 && UInt64(bytes) <= aliasDistance)
        if probe?.refuses() == true { throw .reservationFailed("mmap alias range: refused by the test probe") }
        let total = Int(aliasDistance) + bytes
        let range = unsafe mmap(nil, total, PROT_READ | PROT_WRITE, MAP_ANONYMOUS | MAP_PRIVATE | MAP_NORESERVE, -1, 0)
        guard let range = unsafe range, unsafe range != MAP_FAILED else { throw .reservationFailed("mmap alias range: \(errno)") }
        let name = "/kajo-heap-\(getpid())-\(objects.wrappingAdd(1, ordering: .relaxed).newValue)"
        let fd = unsafe shm_open(name, O_RDWR | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else {
            let e = errno
            _ = unsafe munmap(range, total)
            throw .reservationFailed("shm_open: \(e)")
        }
        _ = unsafe shm_unlink(name)
        defer { _ = Glibc.close(fd) }
        guard ftruncate(fd, off_t(bytes)) == 0 else {
            let e = errno
            _ = unsafe munmap(range, total)
            throw .reservationFailed("ftruncate: \(e)")
        }
        for unsafe at in unsafe [range, range + Int(aliasDistance)] {
            let m = unsafe mmap(at, bytes, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_FIXED, fd, 0)
            guard let m = unsafe m, unsafe m == at else {
                let e = errno
                _ = unsafe munmap(range, total)
                throw .reservationFailed("mmap alias: \(e)")
            }
        }
        unsafe probe?.reserved(range, bytes)
        return (unsafe range, 0)
    }

    static func releaseTwice(_ p: UnsafeMutableRawPointer, _ bytes: Int, _ entry: MemoryObject, probe: ReservationProbe? = nil) {
        _ = unsafe munmap(p, Int(aliasDistance) + bytes)
        unsafe probe?.released(p)
    }

    /// The pages of `[p, p + bytes)` hold nothing worth keeping.
    /// `MADV_FREE` works on private anonymous pages only; the shared heap
    /// refuses it (`EINVAL`) and takes `MADV_REMOVE`, which frees the
    /// object's pages (they read as zero).
    static func adviseFree(_ p: UnsafeMutableRawPointer, _ bytes: Int) {
        if unsafe madvise(p, bytes, MADV_FREE) != 0 { _ = unsafe madvise(p, bytes, MADV_REMOVE) }
    }
}

/// The C library's byte operations (Memory.swift's `Bytes`).
enum Bytes {
    @_transparent static func set(_ p: UnsafeMutableRawPointer, _ value: Int32, _ n: Int) { unsafe _ = memset(p, value, n) }
    @_transparent static func copy(_ dst: UnsafeMutableRawPointer, _ src: UnsafeRawPointer, _ n: Int) { unsafe _ = memcpy(dst, src, n) }
    @_transparent static func move(_ dst: UnsafeMutableRawPointer, _ src: UnsafeRawPointer, _ n: Int) { unsafe _ = memmove(dst, src, n) }
    @_transparent static func compare(_ a: UnsafeRawPointer, _ b: UnsafeRawPointer, _ n: Int) -> Int32 { unsafe memcmp(a, b, n) }
}

/// The C heap, for the raw arrays that grow in place (`realloc`).
enum CHeap {
    @_transparent static func reallocate(_ p: UnsafeMutableRawPointer?, _ bytes: Int) -> UnsafeMutableRawPointer? {
        unsafe realloc(p, bytes)
    }
    @_transparent static func free(_ p: UnsafeMutableRawPointer?) { unsafe Glibc.free(p) }
}
#endif
