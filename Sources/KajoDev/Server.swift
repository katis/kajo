#if canImport(Darwin)
import Darwin
#endif
import Foundation; import KajoVM; import Synchronization

// Module 9b: the target's half of the transport (docs/modules/development-protocol.md,
// "Transport"): a Unix-domain socket the host opens (`kajo run --protocol`,
// the macOS shell), a pairing token the first message must present, one
// session per connection. The host owns the socket; the image owns the
// meaning: every checked request goes into the VM's inbox
// (`ShellVM.postRequest`) and the kernel's replies and events come back
// through `deliver`, replies to their connection, events to every session.
//
// Each connection has a reading thread and a serial writing queue; a
// client that stops reading is dropped once 64 MiB wait for it. The token
// lives in this object's memory only: nothing here writes it to a file.
//
// Module 9d (docs/modules/phone-transport.md): the same server listens on
// TCP as well (the iOS shell's `protocol=tcp`), one accept loop, the same
// reader, the same first-line token rule, and limits for a network where
// every host may try the token: three failed `session.open` close a
// connection, and ten failures within a minute make the listener refuse
// every connection for a minute (`status` says so, the phone shows it).
// The token can be replaced (the phone's "new token"), which ends every
// session.

/// The text of `errno`.
func errnoText() -> String { unsafe String(cString: strerror(errno)) }

public final class ProtocolServer: @unchecked Sendable, CustomReflectable {
    /// Reflection (a test's failure message, a debugger's dump) never shows
    /// the token.
    public var customMirror: Mirror { Mirror(self, children: ["path": path]) }

    /// Where a client on this machine reaches the server: the socket's
    /// path, or `tcp://127.0.0.1:<port>`.
    public let path: String
    /// The TCP port (nil on a Unix socket).
    public let port: Int?
    private var currentToken: String  // under lock
    /// The token a session must present (it changes with `replaceToken`).
    public var token: String {
        lock.lock()
        defer { lock.unlock() }
        return currentToken
    }
    private let post: @Sendable (Int, [UInt8]) -> Void
    private let lock = NSLock()
    /// The listening socket (the descriptor module: the accept loop's
    /// `accept` is an operation of it, so `stop()`'s close wakes it and the
    /// number is closed only after it left: a stopped server's loop can no
    /// longer accept on a number a newer server was given).
    private let listener: Descriptor
    private var connections: [Int: Connection] = [:]  // under lock
    private var nextConnection = 1  // under lock
    private var stopped = false  // under lock
    private var acceptThread: Thread?

    /// Module 9d: the limits on failed pairings (set before `start`).
    public struct Limits: Sendable {
        /// Failed `session.open` requests after which a connection closes.
        public var attemptsPerConnection = 3
        /// Failures (a wrong token, or a first request that is not
        /// `session.open`) within `windowNs` that stop the listener ...
        public var failuresPerWindow = 10
        public var windowNs: UInt64 = 60_000_000_000
        /// ... for this long: every connection is closed as it comes.
        public var pauseNs: UInt64 = 60_000_000_000
        /// The review fixes (item 4, primitives.F2): a connection that has
        /// not opened a session (presented the token) is bounded. At most
        /// this many at once (a new one closes the oldest unpaired one) ...
        public var unpairedConnections = 8
        /// ... each closed once it has sent this many bytes before its
        /// `session.open` line ends ...
        public var unpairedBytes = 4096
        /// ... or once this long has passed since it was accepted without
        /// a session opened.
        public var unpairedNs: UInt64 = 5_000_000_000
        public init() {}
    }
    private var currentLimits = Limits()  // under lock
    /// Tests (the review fixes, part 2, item 18): this many of the accept
    /// loop's next `accept` calls fail with EMFILE without being made, so
    /// the failure path is run without lowering the process's descriptor
    /// limit.
    private var injectedAcceptFailures = 0  // under lock
    func injectAcceptFailures(_ n: Int) {
        lock.lock()
        injectedAcceptFailures = n
        lock.unlock()
    }
    private var currentClock: @Sendable () -> UInt64 = { ShellVM.now() }  // under lock
    public var limits: Limits {
        get { lock.lock(); defer { lock.unlock() }; return currentLimits }
        set { lock.lock(); currentLimits = newValue; lock.unlock() }
    }
    /// The clock the limits count with (a test's own, to see a minute pass).
    public var clock: @Sendable () -> UInt64 {
        get { lock.lock(); defer { lock.unlock() }; return currentClock }
        set { lock.lock(); currentClock = newValue; lock.unlock() }
    }
    private var failureTimes: [UInt64] = []  // under lock
    private var refusingUntil: UInt64 = 0  // under lock
    /// Called when the listener starts or stops refusing (true: refusing,
    /// with the failures that made it): the phone says so on its screen.
    private var refusingAction: (@Sendable (Bool, Int) -> Void)?  // under lock
    public var onRefusing: (@Sendable (Bool, Int) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return refusingAction }
        set { lock.lock(); refusingAction = newValue; lock.unlock() }
    }
    /// What the server did, for result lines and tests (never the token).
    public let stats = ServerStats()

    /// A short random token: 20 letters and digits (about 100 bits).
    public static func makeToken() -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        var bytes = [UInt8](repeating: 0, count: 20)
        unsafe arc4random_buf(&bytes, bytes.count)
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    /// Listen on `path` (a stale socket file there is replaced; a socket
    /// someone answers on, or any other file, is refused). `post` hands a
    /// checked request to the VM: the connection and the canonical JSON.
    public init(path: String, token: String = ProtocolServer.makeToken(),
                post: @escaping @Sendable (Int, [UInt8]) -> Void) throws {
        self.path = path
        self.port = nil
        self.currentToken = token
        self.post = post
        guard path.utf8.count < 104 else { throw Failure(description: "the socket path is longer than 103 bytes") }
        var st = stat()
        if unsafe lstat(path, &st) == 0 {
            guard st.st_mode & S_IFMT == S_IFSOCK else { throw Failure(description: "\(path) exists and is not a socket") }
            if ProtocolServer.answers(path) { throw Failure(description: "\(path) is in use") }
            unsafe unlink(path)
        }
        guard let d = Descriptor.listeningSocket(AF_UNIX, SOCK_STREAM, label: "server.listen") else {
            throw Failure(description: "socket: \(errnoText())")
        }
        var addr = ProtocolServer.address(path)
        let e = d.withNumber("bind") { fd -> Int32 in
            let bound = withUnsafePointer(to: &addr) {
                unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            // The socket file is the user's only (before anyone may connect:
            // `listen` comes after; the process-wide umask is not touched).
            guard bound == 0, unsafe chmod(path, 0o600) == 0, listen(fd, 16) == 0 else { return errno }
            return 0
        } ?? EBADF
        guard e == 0 else {
            d.close()
            throw Failure(description: "bind \(path): \(unsafe String(cString: strerror(e)))")
        }
        listener = d
    }

    /// Module 9d: listen on TCP `port` (0: the system picks; `port` then
    /// says which), on every interface (IPv6 and IPv4) or on loopback only.
    public init(tcpPort: Int, loopbackOnly: Bool = false, token: String = ProtocolServer.makeToken(),
                post: @escaping @Sendable (Int, [UInt8]) -> Void) throws {
        guard (0...65535).contains(tcpPort) else { throw Failure(description: "a TCP port is 0 to 65535") }
        self.currentToken = token
        self.post = post
        // Every interface: one IPv6 socket that takes IPv4 too. Loopback
        // only: IPv4's 127.0.0.1 (a client resolving localhost tries ::1,
        // then this).
        guard let d = Descriptor.listeningSocket(loopbackOnly ? AF_INET : AF_INET6, SOCK_STREAM, label: "server.listen") else {
            throw Failure(description: "socket: \(errnoText())")
        }
        if !loopbackOnly { d.setOption(IPPROTO_IPV6, IPV6_V6ONLY, 0) }
        d.setOption(SOL_SOCKET, SO_REUSEADDR, 1)
        let (e, chosen) = d.withNumber("bind") { fd -> (Int32, Int) in
        var bound: Int32 = -1
        var chosen = 0
        if loopbackOnly {
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = UInt16(tcpPort).bigEndian
            addr.sin_addr.s_addr = UInt32(0x7f00_0001).bigEndian
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            bound = withUnsafeMutablePointer(to: &addr) {
                unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { p -> Int32 in
                    guard unsafe bind(fd, p, len) == 0 else { return -1 }
                    return unsafe getsockname(fd, p, &len)
                }
            }
            chosen = Int(UInt16(bigEndian: addr.sin_port))
        } else {
            var addr = sockaddr_in6()
            addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            addr.sin6_family = sa_family_t(AF_INET6)
            addr.sin6_port = UInt16(tcpPort).bigEndian
            addr.sin6_addr = in6addr_any
            var len = socklen_t(MemoryLayout<sockaddr_in6>.size)
            bound = withUnsafeMutablePointer(to: &addr) {
                unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { p -> Int32 in
                    guard unsafe bind(fd, p, len) == 0 else { return -1 }
                    return unsafe getsockname(fd, p, &len)
                }
            }
            chosen = Int(UInt16(bigEndian: addr.sin6_port))
        }
        guard bound == 0, listen(fd, 16) == 0 else { return (errno, 0) }
        return (0, chosen)
        } ?? (EBADF, 0)
        guard e == 0 else {
            d.close()
            throw Failure(description: "listen on TCP port \(tcpPort): \(unsafe String(cString: strerror(e)))")
        }
        let p = chosen
        port = p
        path = "tcp://127.0.0.1:\(p)"
        listener = d
    }

    static func address(_ path: String) -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { p in
            for (i, b) in bytes.enumerated() where i < p.count - 1 { unsafe p[i] = b }
        }
        return addr
    }

    /// Whether something accepts connections on `path`.
    static func answers(_ path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = address(path)
        return withUnsafePointer(to: &addr) {
            unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
    }

    /// Accept connections on a thread of its own.
    public func start() {
        let t = Thread { [self] in acceptLoop() }
        t.name = "kajo-protocol-accept"
        acceptThread = t
        t.start()
    }

    /// The review fixes (item 4, primitives.F2): only a closed listener
    /// ends the loop. Any other `accept` failure (out of descriptors,
    /// `EMFILE`/`ENFILE`; a connection reset in the backlog,
    /// `ECONNABORTED`; `EAGAIN`, `ENOBUFS`) is counted and waited out, 10 ms
    /// doubling to 100 ms, and the loop goes on: a peer that drives the
    /// process out of descriptors no longer ends the service for good.
    static let acceptBackoffNs: (first: UInt64, max: UInt64) = (10_000_000, 100_000_000)

    /// Tests (the descriptor module, position 5): called once inside the
    /// accept loop's next `accept`, after it took the listening socket and
    /// before its system call (the listening descriptor's window). Part 1
    /// forced the fault with the same switch on 2024f93, where it sat
    /// between reading `listenFD` and `accept`.
    private var beforeAcceptHook: (@Sendable () -> Void)?  // under lock
    var beforeAccept: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return beforeAcceptHook }
        set {
            lock.lock()
            beforeAcceptHook = newValue
            lock.unlock()
            guard newValue != nil else {
                listener.inWindow = nil
                return
            }
            let hook: @Sendable (String) -> Void = { [weak self] op in
                guard op == "accept", let self else { return }
                self.lock.lock()
                let h = self.beforeAcceptHook
                self.beforeAcceptHook = nil
                self.lock.unlock()
                h?()
            }
            listener.inWindow = hook
        }
    }
    /// Tests: the listening number, to compare with another server's.
    var listeningNumberForTests: Int32 { listener.numberForTests }
    private let loopEnded = Atomic<Bool>(false)
    /// Tests: the accept loop returned.
    var acceptLoopEnded: Bool { loopEnded.load(ordering: .acquiring) }

    private func acceptLoop() {
        defer { loopEnded.store(true, ordering: .releasing) }
        var backoff = ProtocolServer.acceptBackoffNs.first
        while true {
            lock.lock()
            let injected = injectedAcceptFailures > 0
            if injected { injectedAcceptFailures -= 1 }
            let gone = stopped
            lock.unlock()
            if gone { return }
            let accepted: Descriptor
            switch injected ? .failed(errno: EMFILE) : listener.accept(label: "server.connection") {
            case .refused:
                // `stop()` closed the listener.
                return
            case .failed:
                lock.lock()
                let gone = stopped
                lock.unlock()
                if gone { return }
                stats.add(\.acceptFailures)
                usleep(UInt32(backoff / 1000))
                backoff = min(backoff * 2, ProtocolServer.acceptBackoffNs.max)
                continue
            case .accepted(let d):
                accepted = d
            }
            backoff = ProtocolServer.acceptBackoffNs.first
            configureStream(accepted, tcp: port != nil)
            lock.lock()
            if stopped {
                lock.unlock()
                accepted.close()
                return
            }
            var pauseEnded: (@Sendable (Bool, Int) -> Void)?
            if refusing(&pauseEnded) {
                lock.unlock()
                stats.add(\.refusedConnections)
                accepted.close()
                continue
            }
            let id = nextConnection
            nextConnection += 1
            let conn = Connection(id: id, descriptor: accepted, stats: stats, accepted: currentClock())
            // At most `unpairedConnections` without a session: the oldest
            // unpaired one makes room.
            let unpaired = connections.values.filter { !$0.wasOpened }.sorted { $0.id < $1.id }
            let evict = unpaired.count >= currentLimits.unpairedConnections ? unpaired.first : nil
            connections[id] = conn
            lock.unlock()
            pauseEnded?(false, 0)
            if let evict {
                stats.add(\.unpairedClosed)
                evict.close()
            }
            let t = Thread { [self] in readLoop(conn) }
            t.name = "kajo-protocol-\(id)"
            t.start()
        }
    }

    /// The connection's reading thread. It holds the descriptor for its
    /// whole loop, so the number is closed (by the descriptor, once) only
    /// after the loop ends and `close()` was asked.
    private func readLoop(_ conn: Connection) {
        _ = conn.descriptor.whileHeld { readLines(conn) }
        lock.lock()
        connections[conn.id] = nil
        lock.unlock()
        // The review fixes (item 6, primitives.F4): the image hears the end
        // of every session it was told of, whoever ended the connection (the
        // client, a new token, a dropped link, the backlog rule, `stop`):
        // only this reader posts it, once, after its loop ends.
        if conn.wasOpened {
            stats.add(\.posted)
            post(conn.id, DevRequest(id: .null, kind: "session.close", arguments: []).canonical)
        }
        conn.close()
        conn.finish()
    }

    private func readLines(_ conn: Connection) {
        var buffer: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 65536)
        var discarding = false
        var unpairedBytes = 0
        reading: while true {
            // Before its session opens, a connection waits for its bytes no
            // longer than the limit since it was accepted (item 4).
            if !conn.wasOpened {
                let now = clock()
                let deadline = conn.accepted &+ limits.unpairedNs
                // nil: the connection was closed meanwhile (its end, not the
                // limit's, as a read of a shut socket answered before).
                guard let readable = now >= deadline ? false : conn.readable(withinNs: deadline &- now) else { break }
                if !readable {
                    stats.add(\.unpairedClosed)
                    break
                }
            }
            guard case .bytes(let n) = conn.descriptor.read(into: &chunk) else { break }
            // When the bytes arrived (a request's service time starts here).
            let readNs = ShellVM.now()
            let unpairedLimit = conn.wasOpened ? Int.max : limits.unpairedBytes
            var start = 0
            for i in 0..<n where chunk[i] == 10 {
                // Before its session opens, a connection sends at most the
                // limit, newlines included (item 4).
                if !conn.wasOpened {
                    unpairedBytes += i + 1 - start
                    if unpairedBytes > unpairedLimit {
                        stats.add(\.unpairedClosed)
                        break reading
                    }
                }
                buffer += chunk[start..<i]
                start = i + 1
                if discarding {
                    discarding = false
                    conn.send(errorReply(id: .null, "malformed request: longer than \(RequestLimits.lineBytes) bytes"))
                } else if !handle(conn, buffer, readNs) {
                    break reading
                }
                buffer.removeAll(keepingCapacity: true)
            }
            if !conn.wasOpened && start < n {
                unpairedBytes += n - start
                if unpairedBytes > limits.unpairedBytes {
                    stats.add(\.unpairedClosed)
                    break reading
                }
            }
            if start < n { buffer += chunk[start..<n] }
            if buffer.count > RequestLimits.lineBytes {
                discarding = true
                buffer.removeAll()
            }
        }
    }

    /// One line from a connection. False ends the connection.
    private func handle(_ conn: Connection, _ line: [UInt8], _ readNs: UInt64) -> Bool {
        if line.allSatisfy({ $0 == 32 || $0 == 9 || $0 == 13 }) { return true }
        stats.add(\.linesRead)
        let request: DevRequest
        switch parseRequest(line) {
        case .success(let r): request = r
        case .failure(let refusal):
            conn.send(errorReply(id: refusal.id, refusal.message))
            return conn.isOpen
        }
        if !conn.isOpen {
            // No session without the token: the first request opens one.
            // Module 9d: a wrong token is a failed attempt, three close the
            // connection; a first request that is not session.open closes it
            // at once (9b); both count towards the listener's limit.
            guard request.kind == "session.open" else {
                noteFailure()
                conn.send(errorReply(id: request.id, "no session without the token: the first request is session.open with the token the target showed"))
                return false
            }
            guard let t = request["token"]?.string, ProtocolServer.same(t, token) else {
                noteFailure()
                conn.failedOpens += 1
                conn.send(errorReply(id: request.id, "no session without the token: the first request is session.open with the token the target showed"))
                return conn.failedOpens < limits.attemptsPerConnection
            }
            guard let client = request["client"]?.string, isClientName(client) else {
                conn.send(errorReply(id: request.id, "session.open needs a client: developer or agent:<name>"))
                return false
            }
            var args: [(String, JSONValue)] = [("client", .string(client))]
            if let p = request["package"], p != .null {
                guard let ps = p.string, isPackageName(ps) else {
                    conn.send(errorReply(id: request.id, "a package name is a letter, then letters, digits and -"))
                    return false
                }
                args.append(("package", .string(ps)))
            }
            conn.isOpen = true
            stats.add(\.sessions)
            stats.add(\.posted)
            post(conn.id, DevRequest(id: request.id, kind: "session.open", arguments: args).canonical)
            return true
        }
        if request.kind == "session.open" || request.kind == "session.close" {
            conn.send(errorReply(id: request.id, "\(request.kind) is the transport's"))
            return true
        }
        // The image takes a request as one String (module 10: a large
        // object up to 16 MiB - 1 bytes, 9c's one heap block lifted); a
        // longer one is refused here, not dropped.
        let canonical = request.canonical
        guard canonical.count <= RequestLimits.imageBytes else {
            conn.send(errorReply(id: request.id, "a request longer than \(RequestLimits.imageBytes) bytes: the image takes a request as one String"))
            return true
        }
        stats.add(\.requests)
        if case .int(let i) = request.id { stats.noteReceived(conn.id, i, request.kind, readNs) }
        stats.add(\.posted)
        post(conn.id, canonical)
        return true
    }

    /// Under lock: whether the listener refuses now. The caller that finds
    /// a pause over is handed the report of its end in `ended` and makes
    /// it after it unlocks, on its own thread, as `noteFailure` reports the
    /// pause's start. (It went to a global queue until the review fixes'
    /// gate run: under ThreadSanitizer and twelve busy loops the queue's
    /// thread did not run it in 120 s. The callback must not block: the
    /// accept loop is one of the callers.)
    private func refusing(_ ended: inout (@Sendable (Bool, Int) -> Void)?) -> Bool {
        guard refusingUntil != 0 else { return false }
        if currentClock() < refusingUntil { return true }
        refusingUntil = 0
        failureTimes.removeAll()
        ended = refusingAction
        return false
    }

    /// A failed pairing: the tenth within the window stops the listener.
    private func noteFailure() {
        stats.add(\.failedOpens)
        lock.lock()
        let now = currentClock()
        let l = currentLimits
        failureTimes.append(now)
        failureTimes.removeAll { now &- $0 > l.windowNs }
        var started = false
        if refusingUntil == 0 && failureTimes.count >= l.failuresPerWindow {
            refusingUntil = now &+ l.pauseNs
            started = true
        }
        let n = failureTimes.count
        let r = refusingAction
        lock.unlock()
        if started { r?(true, n) }
    }

    /// Whether the listener refuses connections now.
    public var isRefusing: Bool {
        lock.lock()
        var pauseEnded: (@Sendable (Bool, Int) -> Void)?
        let r = refusing(&pauseEnded)
        lock.unlock()
        pauseEnded?(false, 0)
        return r
    }

    /// Module 9d: a new token (the phone's button). Every connection ends:
    /// a session opened with the old token is over.
    public func replaceToken(_ t: String = ProtocolServer.makeToken()) {
        lock.lock()
        currentToken = t
        let all = Array(connections.values)
        lock.unlock()
        for c in all { c.close() }
    }

    /// Module 9d: end every connection as a dropped link would (the
    /// measurement's dropped link; tests).
    public func dropConnections() {
        lock.lock()
        let all = Array(connections.values)
        lock.unlock()
        for c in all { c.close() }
    }

    /// Constant time in the length of the expected token.
    static func same(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var d = UInt8(x.count == y.count ? 0 : 1)
        for i in 0..<y.count { d |= (i < x.count ? x[i] : 0) ^ y[i] }
        return d == 0
    }

    /// A line the kernel emitted (`ShellCallbacks.events`, any VM thread):
    /// a reply goes to its connection, anything else to every session.
    public func deliver(_ line: [UInt8]) {
        let t0 = ShellVM.now()
        defer { stats.noteDeliver(ShellVM.now() &- t0) }
        let prefix = Array("{\"v\":1,\"kind\":\"reply\",\"conn\":".utf8)
        if line.count > prefix.count, Array(line[0..<prefix.count]) == prefix {
            var i = prefix.count, conn = 0
            while i < line.count, (48...57).contains(line[i]), conn < 1 << 40 {
                conn = conn * 10 + Int(line[i] - 48)
                i += 1
            }
            // `,"id":<integer>` follows: the request's record (its service
            // time in the target, for the link measurement).
            var tag: (Int, Int64)? = nil
            let idKey = Array(",\"id\":".utf8)
            if i + idKey.count < line.count, Array(line[i..<i + idKey.count]) == idKey {
                var j = i + idKey.count, v: Int64 = 0, digits = 0
                let negative = line[j] == 45
                if negative { j += 1 }
                while j < line.count, (48...57).contains(line[j]), digits < 18 {
                    v = v * 10 + Int64(line[j] - 48)
                    j += 1
                    digits += 1
                }
                if digits > 0 {
                    tag = (conn, negative ? -v : v)
                    stats.noteDelivered(conn, negative ? -v : v, t0)
                }
            }
            lock.lock()
            let c = connections[conn]
            lock.unlock()
            c?.send(line, tag: tag)
            return
        }
        lock.lock()
        let open = connections.values.filter(\.isOpen)
        lock.unlock()
        for c in open { c.send(line) }
    }

    /// Connections accepted so far (tests: pace connects so the listen
    /// backlog never overflows).
    var acceptedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return nextConnection - 1
    }

    public var sessionCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return connections.values.filter(\.isOpen).count
    }

    /// Stop accepting, close every connection, remove the socket file.
    public func stop() {
        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        stopped = true
        let all = Array(connections.values)
        connections = [:]
        lock.unlock()
        // Wakes the accept loop's `accept` (a `shutdown` of a listening
        // socket does not, on Darwin: part 1's probe); the number is closed
        // once that `accept` has left.
        listener.close()
        for c in all { c.close() }
        if port == nil { unsafe unlink(path) }
    }

    deinit { stop() }
}

/// One client's socket: its writes in order on a serial queue.
///
/// The review fixes (item 5, primitives.F3): a write is enqueued under the
/// same lock that reads `closed`, and `close` sets `closed` and enqueues the
/// descriptor's close under it too, so no write can be queued behind the
/// close: the queued writes go out first. The descriptor module: the number
/// is the `Descriptor`'s, closed once by it when both the close block has
/// run and the reader's hold has ended, so never under a write or the
/// reader's own `read`. A write block the descriptor refuses (it ran after
/// the close) counts a late write (`lateWrites`, which must stay 0) and
/// writes nothing.
final class Connection: @unchecked Sendable {
    let id: Int
    let descriptor: Descriptor
    let stats: ServerStats
    /// When it was accepted (the server's clock).
    let accepted: UInt64
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var open = false  // under lock: the session was opened
    private var pending = 0  // under lock: bytes queued
    private var closed = false  // under lock: close() was called (no write is queued after it)
    /// Failed session.open requests (the reading thread's own).
    var failedOpens = 0
    /// Tests: a sleep between the `closed` check and the enqueue of a
    /// write (the window the old code had, now inside the lock).
    static let sendWindowUs = Atomic<UInt32>(0)

    init(id: Int, descriptor: Descriptor, stats: ServerStats, accepted: UInt64 = 0) {
        self.id = id
        self.descriptor = descriptor
        self.stats = stats
        self.accepted = accepted
        queue = DispatchQueue(label: "kajo-protocol-write-\(id)")
    }

    /// The session was opened (true from then on, closed or not).
    var wasOpened: Bool {
        lock.lock()
        defer { lock.unlock() }
        return open
    }

    /// Whether bytes (or the end) arrive within `ns`; nil once the
    /// descriptor's close was asked.
    func readable(withinNs ns: UInt64) -> Bool? {
        descriptor.waitReadable(ms: Int32(min(ns / 1_000_000 + 1, UInt64(Int32.max))))
    }

    var isOpen: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return open && !closed
        }
        set {
            lock.lock()
            open = newValue
            lock.unlock()
        }
    }

    /// `tag` (connection, request id): the reply whose write completes the
    /// request's record in `stats`.
    func send(_ line: [UInt8], tag: (Int, Int64)? = nil) {
        lock.lock()
        if closed || pending > 64 << 20 {
            let drop = !closed
            lock.unlock()
            if drop { close() }
            return
        }
        pending += line.count + 1
        let now = pending
        let window = Connection.sendWindowUs.load(ordering: .relaxed)
        if window > 0 { usleep(window) }
        queue.async { [self] in
            var bytes = line
            bytes.append(10)
            let off: Int
            switch descriptor.write(bytes) {
            case .refused:
                stats.add(\.lateWrites)
                return
            case .written(let n): off = n
            case .failed(let n, _): off = n
            }
            stats.noteWritten(off)
            if let tag { stats.noteReplyWritten(tag.0, tag.1, ShellVM.now()) }
            lock.lock()
            pending -= bytes.count
            lock.unlock()
        }
        lock.unlock()
        stats.notePending(now)
    }

    func close() {
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        closed = true
        // After the queued writes (a refusal's reply goes out first); the
        // descriptor's close ends the reader's `read` with its shutdown.
        queue.async { [self] in descriptor.close() }
        lock.unlock()
    }

    /// The reading thread's last step: every queued block has run.
    func finish() {
        queue.sync {}
    }
}

/// What a server did (module 9d's measurements and tests).
public final class ServerStats: @unchecked Sendable {
    public struct Values: Sendable {
        public var sessions = 0
        public var requests = 0
        public var failedOpens = 0
        public var refusedConnections = 0
        /// Bytes written to clients, the most ever queued for one, and the
        /// time `deliver` took on the VM thread that emitted a line (the
        /// writer never blocks it: the socket is the writing queue's).
        public var bytesWritten = 0
        public var maxPendingBytes = 0
        public var delivers = 0
        public var deliverTotalNs: UInt64 = 0
        public var deliverMaxNs: UInt64 = 0
        /// The review fixes: `accept` failures waited out (item 4),
        /// connections closed for the unpaired limits (item 4), and write
        /// blocks that ran after their connection's shutdown (item 5: must
        /// stay 0).
        public var acceptFailures = 0
        public var unpairedClosed = 0
        public var lateWrites = 0
        /// Inlined sends, part 1a, step 0 (decision 114's leftover): lines
        /// read from connections and lines handed to the image (sessions
        /// opened and closed, requests), so that a client's wait that ran
        /// out can say where the target stood.
        public var linesRead = 0
        public var posted = 0
        public init() {}
    }
    private let lock = NSLock()
    private var v = Values()  // under lock

    public var values: Values {
        lock.lock()
        defer { lock.unlock() }
        return v
    }

    func add(_ k: WritableKeyPath<Values, Int>) {
        lock.lock()
        v[keyPath: k] += 1
        lock.unlock()
    }

    func notePending(_ n: Int) {
        lock.lock()
        v.maxPendingBytes = max(v.maxPendingBytes, n)
        lock.unlock()
    }

    func noteWritten(_ n: Int) {
        lock.lock()
        v.bytesWritten += n
        lock.unlock()
    }

    func noteDeliver(_ ns: UInt64) {
        lock.lock()
        v.delivers += 1
        v.deliverTotalNs &+= ns
        v.deliverMaxNs = max(v.deliverMaxNs, ns)
        lock.unlock()
    }

    /// One request with an integer id, on the uptime clock: when its bytes
    /// were read, when the kernel's reply reached `deliver`, when the writer
    /// finished writing it (0: not yet). The devices' link measurement
    /// compares these with the client's round trip of the same id. At most
    /// `recordCapacity` are kept (the first ones; `recordsDropped` counts
    /// the rest).
    public struct RequestRecord: Sendable {
        public let connection: Int
        public let id: Int64
        public let kind: String
        public let readNs: UInt64
        public var deliveredNs: UInt64 = 0
        public var writtenNs: UInt64 = 0
    }
    private struct RecordKey: Hashable { let connection: Int; let id: Int64 }
    public static let recordCapacity = 20_000
    private var records: [RequestRecord] = []  // under lock
    private var recordIndex: [RecordKey: Int] = [:]  // under lock: the open ones
    private var dropped = 0  // under lock

    public var requestRecords: (records: [RequestRecord], dropped: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (records, dropped)
    }

    func noteReceived(_ connection: Int, _ id: Int64, _ kind: String, _ ns: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        guard records.count < ServerStats.recordCapacity else { dropped += 1; return }
        recordIndex[RecordKey(connection: connection, id: id)] = records.count
        records.append(RequestRecord(connection: connection, id: id, kind: kind, readNs: ns))
    }

    func noteDelivered(_ connection: Int, _ id: Int64, _ ns: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        if let i = recordIndex[RecordKey(connection: connection, id: id)], records[i].deliveredNs == 0 { records[i].deliveredNs = ns }
    }

    func noteReplyWritten(_ connection: Int, _ id: Int64, _ ns: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        let k = RecordKey(connection: connection, id: id)
        if let i = recordIndex[k] {
            records[i].writtenNs = ns
            recordIndex[k] = nil
        }
    }
}
