#if canImport(Darwin)
import Darwin
#endif
import Foundation; import Synchronization
// A descriptor that closes once (docs/modules/descriptor.md). A file
// descriptor is a number the system hands out and takes back: once it is
// closed, the next `socket` or `open` in the process may get the same
// number, and a read, a write or a second close on the old one lands on
// someone else's socket or file (module 9d's Bonjour resolver, the second
// review's primitives.F3 and F8, the accept loop of a stopped server).
//
// `Descriptor` owns one number, and the number never leaves this file:
// every system call on it is a method here, or a closure `withNumber`
// runs inside an operation. The rule it keeps:
//
//   - An operation enters under the lock, refused (a value, no system call)
//     once `close()` was asked; it runs its system call with the lock let
//     go and leaves under the lock.
//   - `close()` is idempotent. The first one marks the descriptor closing
//     and makes every blocked operation return: `shutdown` on a connected
//     socket; on a listening socket, which `shutdown` does not wake on
//     Darwin (ENOTCONN; part 1's probe), a byte on a pipe its `accept`
//     polls beside the number.
//   - `close(2)` is made exactly once, by whichever of `close()` and the
//     last operation in flight leaves second, so never while an operation
//     holds the number.
//   - A descriptor nobody closed is closed when its last reference goes,
//     and counted (`leaked`): a test that owns every descriptor it made
//     asserts its count is 0.
//
// The state is one lock's (a final class: a reading thread, a write queue
// and whoever closes share it; a non-copyable struct cannot be captured by
// their escaping closures, and a close in `deinit` alone would make the
// time of the close depend on which block still holds a reference).
// Network code outside this file holds a `Descriptor` wherever a number
// is stored in a property or crosses a thread
// (`DescriptorTests.noSystemCallOnARawNumberOutsideTheType` reads the
// sources).

public final class Descriptor: @unchecked Sendable, CustomStringConvertible {
    /// What an operation answers after `close()` was asked: no system call
    /// was made.
    public struct Closed: Error, CustomStringConvertible, Sendable {
        public let operation: String
        public let label: String
        public var description: String { "\(operation) on \(label) after close" }
    }

    /// A read: bytes (more than 0), the end (0 or an error, with errno), or
    /// the refusal.
    public enum Read: Equatable, Sendable {
        case bytes(Int)
        case end(errno: Int32)
        case refused
    }

    /// A whole write: every byte written, or how many before the failure
    /// (with errno), or the refusal.
    public enum Write: Equatable, Sendable {
        case written(Int)
        case failed(written: Int, errno: Int32)
        case refused
    }

    /// An accept: a connected descriptor, a failure (errno), or the refusal.
    public enum Accept: Sendable {
        case accepted(Descriptor)
        case failed(errno: Int32)
        case refused
    }

    /// What the descriptor is (a test's failure line, a refusal's text).
    public let label: String
    private let lock = NSLock()
    private let number: Int32
    /// Listening sockets only: a pipe `close()` writes to, polled by
    /// `accept` beside the number.
    private let wakeRead: Int32
    private let wakeWrite: Int32
    private var inFlight = 0  // under lock: operations between enter and leave
    private var closeAsked = false  // under lock
    private var closed = false  // under lock: close(2) was made
    private var closes = 0  // under lock: close(2) calls (0 or 1)
    private var calls = 0  // under lock: system calls made on the number
    private var windowHook: (@Sendable (String) -> Void)?  // under lock

    /// Take ownership of `number` (just made by `socket`, `accept` or
    /// `socketpair`; nothing else may close it).
    public convenience init(adopting number: Int32, label: String) {
        self.init(number, label: label, wake: (-1, -1))
    }

    private init(_ number: Int32, label: String, wake: (Int32, Int32)) {
        precondition(number >= 0, "Descriptor(adopting: \(number))")
        self.number = number
        self.label = label
        wakeRead = wake.0
        wakeWrite = wake.1
    }

    /// A new socket (`socket(domain, type, proto)`), or nil with errno set.
    public static func socket(_ domain: Int32, _ type: Int32, _ proto: Int32 = 0, label: String) -> Descriptor? {
        let s = Darwin.socket(domain, type, proto)
        guard s >= 0 else { return nil }
        return Descriptor(adopting: s, label: label)
    }

    /// A new socket that will listen (`bind` and `listen` through
    /// `withNumber`): its `accept` polls the number beside a pipe that
    /// `close()` writes to, and accepts without blocking (a connection
    /// reset between the poll and the accept answers EAGAIN, not a wait).
    /// nil with errno set when the socket or the pipe cannot be made.
    public static func listeningSocket(_ domain: Int32, _ type: Int32, label: String) -> Descriptor? {
        var p: [Int32] = [-1, -1]
        guard unsafe pipe(&p) == 0 else { return nil }
        let s = Darwin.socket(domain, type, 0)
        guard s >= 0 else {
            let e = errno
            Darwin.close(p[0])
            Darwin.close(p[1])
            errno = e
            return nil
        }
        for f in [p[0], p[1]] { _ = fcntl(f, F_SETFD, FD_CLOEXEC) }
        _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK)
        return Descriptor(s, label: label, wake: (p[0], p[1]))
    }

    /// A connected pair (`socketpair(AF_UNIX, SOCK_STREAM)`): tests.
    public static func pair(label: String) -> (Descriptor, Descriptor)? {
        var p: [Int32] = [-1, -1]
        guard unsafe socketpair(AF_UNIX, SOCK_STREAM, 0, &p) == 0 else { return nil }
        return (Descriptor(adopting: p[0], label: label + ".0"), Descriptor(adopting: p[1], label: label + ".1"))
    }

    deinit {
        // No operation can be in flight: each holds `self`.
        if !closed {
            Descriptor.noteLeak(label)
            closeNumber()
        }
    }

    public var description: String { "Descriptor(\(label))" }

    // MARK: the rule

    /// Under the lock: enter (true), or false when close was asked; the
    /// test switch to call inside the window.
    private func enter(counted: Bool) -> (entered: Bool, hook: (@Sendable (String) -> Void)?) {
        lock.lock()
        defer { lock.unlock() }
        if closeAsked { return (false, nil) }
        inFlight += 1
        if counted { calls += 1 }
        return (true, windowHook)
    }

    /// Under the lock: leave; the last one out after a close makes the
    /// close(2).
    private func leave() {
        lock.lock()
        inFlight -= 1
        let last = closeAsked && inFlight == 0 && !closed
        if last { closed = true; closes += 1 }
        lock.unlock()
        if last { closeNumber() }
    }

    /// One operation: `body` runs with the number, the lock let go.
    @inline(__always)
    private func operation<T>(_ op: String, _ body: (Int32) -> T) -> T? {
        let (entered, hook) = enter(counted: true)
        guard entered else { return nil }
        defer { leave() }
        hook?(op)
        return body(number)
    }

    /// The only close(2) of the number (and of the wake pipe).
    private func closeNumber() {
        Darwin.close(number)
        if wakeRead >= 0 { Darwin.close(wakeRead) }
        if wakeWrite >= 0 { Darwin.close(wakeWrite) }
    }

    /// Close: the first call marks the descriptor closing, wakes every
    /// blocked operation and, when none is in flight, closes the number;
    /// otherwise the last operation to leave closes it. Later calls do
    /// nothing. Answers whether this call was the first.
    @discardableResult
    public func close() -> Bool {
        lock.lock()
        if closeAsked {
            lock.unlock()
            return false
        }
        closeAsked = true
        inFlight += 1  // the wake below is an operation of its own
        let hook = windowHook
        lock.unlock()
        hook?("close")
        if wakeWrite >= 0 {
            var b: UInt8 = 1
            _ = unsafe Darwin.write(wakeWrite, &b, 1)
        } else {
            _ = Darwin.shutdown(number, SHUT_RDWR)
        }
        leave()
        return true
    }

    // MARK: operations

    /// One `read` into `buffer` (EINTR is retried).
    public func read(into buffer: inout [UInt8]) -> Read {
        operation("read") { n -> Read in
            while true {
                let r = buffer.withUnsafeMutableBytes { unsafe Darwin.read(n, $0.baseAddress!, $0.count) }
                if r > 0 { return .bytes(r) }
                let e = r < 0 ? errno : 0
                if e == EINTR { continue }
                return .end(errno: e)
            }
        } ?? .refused
    }

    /// Write every byte of `bytes` (EINTR is retried; a failure ends the
    /// write with what was written).
    public func write(_ bytes: [UInt8]) -> Write {
        operation("write") { n -> Write in
            var off = 0
            while off < bytes.count {
                let r = bytes.withUnsafeBytes { unsafe Darwin.write(n, $0.baseAddress! + off, bytes.count - off) }
                if r < 0 && errno == EINTR { continue }
                if r <= 0 { return .failed(written: off, errno: r < 0 ? errno : 0) }
                off += r
            }
            return .written(off)
        } ?? .refused
    }

    /// Whether bytes (or the end) arrive within `ms` milliseconds (`poll`
    /// for POLLIN; EINTR is retried). nil: refused.
    public func waitReadable(ms: Int32) -> Bool? {
        operation("poll") { n -> Bool in
            var p = pollfd(fd: n, events: Int16(POLLIN), revents: 0)
            while true {
                let r = unsafe Darwin.poll(&p, 1, ms)
                if r < 0 && errno == EINTR { continue }
                return r > 0
            }
        }
    }

    /// Whether the socket becomes writable within `ms` milliseconds (a
    /// non-blocking connect's end). nil: refused.
    public func waitWritable(ms: Int32) -> Bool? {
        operation("poll") { n -> Bool in
            var p = pollfd(fd: n, events: Int16(POLLOUT), revents: 0)
            while true {
                let r = unsafe Darwin.poll(&p, 1, ms)
                if r < 0 && errno == EINTR { continue }
                return r == 1
            }
        }
    }

    /// The next connection of a listening socket, waiting (untimed) until
    /// one comes or `close()` is asked; the connection is a descriptor of
    /// its own (blocking, labelled `label`).
    public func accept(label: String) -> Accept {
        operation("accept") { n -> Accept in
            var p = [pollfd(fd: n, events: Int16(POLLIN), revents: 0),
                     pollfd(fd: wakeRead, events: Int16(POLLIN), revents: 0)]
            while true {
                let r = unsafe Darwin.poll(&p, wakeRead >= 0 ? 2 : 1, -1)
                if r < 0 {
                    let e = errno
                    if e == EINTR { continue }
                    return .failed(errno: e)
                }
                if wakeRead >= 0 && p[1].revents != 0 { return .refused }
                if p[0].revents == 0 { continue }
                let c = Darwin.accept(n, nil, nil)
                if c < 0 {
                    let e = errno
                    if e == EINTR || e == EAGAIN || e == EWOULDBLOCK { continue }
                    return .failed(errno: e)
                }
                // BSD hands the listening socket's O_NONBLOCK to the new one.
                let flags = fcntl(c, F_GETFL)
                _ = fcntl(c, F_SETFL, flags & ~O_NONBLOCK)
                return .accepted(Descriptor(adopting: c, label: label))
            }
        } ?? .refused
    }

    /// `shutdown(SHUT_RDWR)`: the socket ends as a link that died would
    /// (writes fail, a blocked read returns), the number stays open. False:
    /// refused.
    @discardableResult
    public func shutdown() -> Bool {
        operation("shutdown") { n in _ = Darwin.shutdown(n, SHUT_RDWR) } != nil
    }

    /// `setsockopt` of one Int32 value. False: refused or failed.
    @discardableResult
    public func setOption(_ level: Int32, _ name: Int32, _ value: Int32) -> Bool {
        operation("setsockopt") { n -> Bool in
            var v = value
            return unsafe Darwin.setsockopt(n, level, name, &v, socklen_t(MemoryLayout<Int32>.size)) == 0
        } ?? false
    }

    /// Any other system call on the number (`bind`, `listen`, `connect`,
    /// `fcntl`, `getsockopt`), inside an operation: the number must not
    /// leave `body`. nil: refused.
    public func withNumber<T>(_ op: String, _ body: (Int32) -> T) -> T? {
        operation(op, body)
    }

    /// Hold the descriptor for the whole of `body` (a reader's loop): a
    /// `close()` meanwhile wakes its operations and refuses the next ones,
    /// and the number is closed when `body` ends. nil: refused at once.
    public func whileHeld<T>(_ body: () -> T) -> T? {
        guard enter(counted: false).entered else { return nil }
        defer { leave() }
        return body()
    }

    // MARK: what it did (tests)

    /// close(2) calls made on the number: 0 or 1.
    public var closeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return closes
    }

    /// Whether `close()` was asked.
    public var isClosing: Bool {
        lock.lock()
        defer { lock.unlock() }
        return closeAsked
    }

    /// Operations that entered (each made its system call): a refused one
    /// is not counted.
    var systemCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    /// Tests (position 5, the in-flight test): called inside every
    /// operation's window, after it entered and before its system call,
    /// with the operation's name ("read", "accept", ...).
    var inWindow: (@Sendable (String) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return windowHook }
        set { lock.lock(); windowHook = newValue; lock.unlock() }
    }

    /// Tests only: the number, to compare with what other sockets got. Never
    /// passed to a system call.
    var numberForTests: Int32 { number }

    // MARK: leaks

    private static let leaks = Mutex<[String: Int]>([:])

    private static func noteLeak(_ label: String) {
        leaks.withLock { $0[label, default: 0] += 1 }
    }

    /// Descriptors with `label` dropped without `close()` (closed by their
    /// `deinit`).
    public static func leaked(_ label: String) -> Int { leaks.withLock { $0[label] ?? 0 } }

    /// Every label's count.
    public static var leakedByLabel: [String: Int] { leaks.withLock { $0 } }
}
