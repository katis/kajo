#if canImport(Glibc)
import Foundation
import Glibc

// KajoDev on Linux (docs/modules/linux.md, part 1's KajoDev rule): the
// Unix socket and TCP stay, Bonjour does not. The protocol code's lines are
// the Mac's; what Linux names differently is named here, and only here:
//
// - `Darwin.close`, `Darwin.read` and the rest: the protocol code qualifies
//   the system calls whose names its own types also use (`Descriptor`'s
//   `close()`, `read(into:)`, `write(_:)`). On Linux `Darwin` names this
//   enum of forwarders to Glibc. Its `write` sends with `MSG_NOSIGNAL` (a
//   socket closed at the other end answers EPIPE instead of raising
//   SIGPIPE), falling back to a plain write for what is not a socket (the
//   listening socket's wake pipe).
// - `SO_NOSIGPIPE`, Darwin's per-socket "no SIGPIPE", has no Linux form:
//   here it is an option number no socket has, so the one
//   `setOption(SOL_SOCKET, SO_NOSIGPIPE, 1)` fails and changes nothing; the
//   `MSG_NOSIGNAL` above is the Linux form of the rule.
// - `TCP_KEEPALIVE` (Darwin: idle seconds before the first probe) is
//   Linux's `TCP_KEEPIDLE`; `SOCK_STREAM`, `SHUT_RDWR`, `IPPROTO_TCP`,
//   `IPPROTO_IPV6`, `IFF_UP` and `IFF_LOOPBACK` are `Int32`s as on Darwin;
//   `sockaddr_in` and `sockaddr_in6` have no length field, so setting one
//   does nothing.
// - Bonjour (dns_sd and Network.framework) is not on Linux: resolving a
//   Bonjour name and advertising throw "Bonjour is not on this platform";
//   the browser sees no service.

enum Darwin {
    static func socket(_ domain: Int32, _ type: Int32, _ proto: Int32) -> Int32 { Glibc.socket(domain, type, proto) }
    @discardableResult static func close(_ fd: Int32) -> Int32 { Glibc.close(fd) }
    static func read(_ fd: Int32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int { unsafe Glibc.read(fd, p, n) }
    static func write(_ fd: Int32, _ p: UnsafeRawPointer, _ n: Int) -> Int {
        let r = unsafe Glibc.send(fd, p, n, Int32(MSG_NOSIGNAL))
        if r < 0 && errno == ENOTSOCK { return unsafe Glibc.write(fd, p, n) }
        return r
    }
    static func poll(_ fds: UnsafeMutablePointer<pollfd>, _ n: nfds_t, _ ms: Int32) -> Int32 { unsafe Glibc.poll(fds, n, ms) }
    @safe static func accept(_ fd: Int32, _ a: UnsafeMutablePointer<sockaddr>?, _ l: UnsafeMutablePointer<socklen_t>?) -> Int32 {
        unsafe Glibc.accept(fd, a, l)
    }
    @discardableResult static func shutdown(_ fd: Int32, _ how: Int32) -> Int32 { Glibc.shutdown(fd, how) }
    static func setsockopt(_ fd: Int32, _ level: Int32, _ name: Int32, _ v: UnsafeRawPointer, _ l: socklen_t) -> Int32 {
        unsafe Glibc.setsockopt(fd, level, name, v, l)
    }
    static func connect(_ fd: Int32, _ a: UnsafePointer<sockaddr>, _ l: socklen_t) -> Int32 { unsafe Glibc.connect(fd, a, l) }
}

let SOCK_STREAM = Int32(Glibc.SOCK_STREAM.rawValue)
let SO_NOSIGPIPE: Int32 = -1
let TCP_KEEPALIVE = TCP_KEEPIDLE
let SHUT_RDWR = Int32(Glibc.SHUT_RDWR)
let IPPROTO_TCP = Int32(Glibc.IPPROTO_TCP)
let IPPROTO_IPV6 = Int32(Glibc.IPPROTO_IPV6)
let IFF_UP = Int32(Glibc.IFF_UP)
let IFF_LOOPBACK = Int32(Glibc.IFF_LOOPBACK)

extension sockaddr_in {
    /// Linux's `sockaddr_in` has no length field.
    var sin_len: UInt8 {
        get { UInt8(MemoryLayout<sockaddr_in>.size) }
        set {}
    }
}

extension sockaddr_in6 {
    /// Linux's `sockaddr_in6` has no length field.
    var sin6_len: UInt8 {
        get { UInt8(MemoryLayout<sockaddr_in6>.size) }
        set {}
    }
}

/// The refusal every Bonjour call answers on Linux.
private let noBonjour = "Bonjour is not on this platform"

enum BonjourResolver {
    static func resolve(_ name: String, timeout: Double) throws -> (host: String, port: Int, txt: [(String, String)]) {
        throw ProtocolError(noBonjour)
    }
}

public final class BonjourAdvertiser: @unchecked Sendable {
    public init(name: String?, port: Int, txt: [(String, String)], loopbackOnly: Bool = false,
                registered: @escaping @Sendable (String?, Int32) -> Void) throws {
        throw ProtocolError(noBonjour)
    }

    public func stop() {}
}

public final class BonjourBrowser: @unchecked Sendable {
    public init(changed: @escaping @Sendable () -> Void) {}

    /// No service is ever seen on Linux.
    public var services: [(name: String, txt: [(String, String)])] { [] }

    public func stop() {}
}
#endif
