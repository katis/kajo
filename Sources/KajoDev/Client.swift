#if canImport(Darwin)
import Darwin
#endif
import Foundation
// Module 9b: the client's half: connect, open a session with the token, send
// requests, wait (bounded) for replies, keep the events. The CLI, MCP and tests
// speak through it; the developer UI (9c) will speak the same protocol from
// Smalltalk. Module 9d: over any transport (`openStream`: a Unix socket,
// TCP, a Bonjour name), the same code the image's `ClientHost` uses.

public struct ProtocolError: Error, CustomStringConvertible, Sendable {
    public let description: String
    public init(_ d: String) { description = d }
}

public final class ProtocolClient: @unchecked Sendable {
    /// The connection (the descriptor module: closed once by the
    /// `Descriptor`, when `close()` was asked and the reader's hold ended).
    private let descriptor: Descriptor
    private let lock = NSLock()
    private let changed = NSCondition()
    private var replies: [String: JSONValue] = [:]  // under changed
    /// The ids `send` waits for (under changed): a reply for any other id
    /// came after its request gave up, or was never asked for, and is
    /// dropped and counted (the third review's small fixes, item 7: it was
    /// kept in `replies` for good).
    private var waiting: Set<String> = []
    private var droppedReplies = 0  // under changed
    private var events: [JSONValue] = []  // under changed
    private var eventCount = 0  // under changed: events ever received
    private var closed = false  // under changed
    private var closing = false  // under changed: close() was called
    private var nextId = 1  // under lock
    /// How many times the descriptor was closed (always 0 or 1; the
    /// review fixes, part 2, item 13: a test reads it; since the
    /// descriptor module the type's own count).
    var descriptorCloses: Int { descriptor.closeCount }
    /// Replies received and not yet taken by a waiting request (the third
    /// review's small fixes, item 7: a test reads it).
    var pendingReplyCount: Int {
        changed.lock()
        defer { changed.unlock() }
        return replies.count
    }
    /// Replies dropped because no request waited for their id any more.
    public var lateReplies: Int {
        changed.lock()
        defer { changed.unlock() }
        return droppedReplies
    }
    /// Lines longer than `lineLimit`, discarded (under changed).
    private var discardedLines = 0
    /// The longest line read (64 MiB, as the image's client and the server
    /// bound theirs); the rest of a longer line is discarded.
    let lineLimit: Int
    private var reader: Thread?
    private var eventHandler: (@Sendable (JSONValue) -> Void)?  // under changed
    /// Called on the reading thread for every event (not replies).
    public var onEvent: (@Sendable (JSONValue) -> Void)? {
        get {
            changed.lock()
            defer { changed.unlock() }
            return eventHandler
        }
        set {
            changed.lock()
            eventHandler = newValue
            changed.unlock()
        }
    }

    /// Connect to a target at `path`: a socket path or, since module 9d,
    /// any `TargetAddress` form (`tcp://host:port`, `bonjour:<name>`).
    public convenience init(path: String, timeout: Double = 10) throws {
        guard let address = TargetAddress.parse(path) else { throw ProtocolError("not a target address: \(path)") }
        try self.init(address: address, timeout: timeout)
    }

    /// Where this client connected.
    public let address: TargetAddress

    /// Inlined sends, part 1b, step 0, item 5: a request whose wait runs
    /// out says where its target stood, for any request and any kind of
    /// target, when the process has named a way to tell (the tests: the
    /// server's counters and each live Process with its frames). The hook
    /// answers a line for an address, or nil; it is called after the
    /// client's own lock is let go, and its line is added to the error.
    public static func setNoReplyContext(_ f: (@Sendable (TargetAddress) -> String?)?) {
        noReplyHook.lock.lock()
        noReplyHook.f = f
        noReplyHook.lock.unlock()
    }

    private final class Hook: @unchecked Sendable {
        let lock = NSLock()
        var f: (@Sendable (TargetAddress) -> String?)?
    }
    private static let noReplyHook = Hook()

    /// The error of a wait that ran out, with where the target stood.
    private func noReply(_ message: String) -> ProtocolError {
        Self.noReplyHook.lock.lock()
        let f = Self.noReplyHook.f
        Self.noReplyHook.lock.unlock()
        guard let f, let s = f(address) else { return ProtocolError(message) }
        return ProtocolError(message + "; where the target stood: " + s)
    }

    public init(address: TargetAddress, timeout: Double = 10, lineLimit: Int = 64 << 20) throws {
        self.address = address
        self.lineLimit = lineLimit
        descriptor = try openStream(address, timeout: timeout, label: "client")
        let t = Thread { [self] in readLoop() }
        t.name = "kajo-client"
        reader = t
        t.start()
    }

    deinit { close() }

    /// The reader: lines bounded by `lineLimit` (a longer one is discarded
    /// to its end and counted, and the requests waiting are answered with
    /// an error rather than left to their timeout: the review fixes, part
    /// 2, item 13). It holds the descriptor for its whole loop: whichever
    /// of it and `close` comes second closes it (the `Descriptor`, once),
    /// so the descriptor is never closed under a `read` and never read
    /// after it is closed.
    private func readLoop() {
        _ = descriptor.whileHeld { readLines() }
        changed.lock()
        closed = true
        changed.broadcast()
        changed.unlock()
    }

    private func readLines() {
        var buffer: [UInt8] = []
        var discarding = false
        var chunk = [UInt8](repeating: 0, count: 65536)
        let limits = { var l = JSONLimits(); l.bytes = 64 << 20; l.stringBytes = 64 << 20; l.depth = 64; l.elements = 1 << 20; return l }()
        func tooLong() {
            changed.lock()
            discardedLines += 1
            changed.broadcast()
            changed.unlock()
        }
        while true {
            guard case .bytes(let n) = descriptor.read(into: &chunk) else { break }
            var start = 0
            for i in 0..<n where chunk[i] == 10 {
                if discarding {
                    discarding = false
                } else if buffer.count + (i - start) > lineLimit {
                    tooLong()
                } else {
                    buffer += chunk[start..<i]
                    if case .success(let v) = parseJSON(buffer, limits: limits) { receive(v) }
                }
                buffer.removeAll(keepingCapacity: true)
                start = i + 1
            }
            if start < n && !discarding {
                if buffer.count + (n - start) > lineLimit {
                    buffer.removeAll()
                    discarding = true
                    tooLong()
                } else {
                    buffer += chunk[start..<n]
                }
            }
        }
    }

    private func receive(_ v: JSONValue) {
        if v["kind"]?.string == "reply" {
            let key = v["id"].map { String(decoding: writeJSON($0), as: UTF8.self) } ?? "null"
            changed.lock()
            if waiting.contains(key) {
                replies[key] = v
                changed.broadcast()
            } else {
                droppedReplies += 1
            }
            changed.unlock()
            return
        }
        changed.lock()
        events.append(v)
        eventCount += 1
        if events.count > 100_000 { events.removeFirst(50_000) }
        changed.broadcast()
        changed.unlock()
        onEvent?(v)
    }

    /// Send a request and wait at most `timeout` seconds for its reply (the
    /// whole reply object: `ok`, `result` or `error`).
    public func send(_ kind: String, _ args: [(String, JSONValue)] = [], timeout: Double = 60) throws -> JSONValue {
        lock.lock()
        let id = nextId
        nextId += 1
        lock.unlock()
        let key = "\(id)"
        changed.lock()
        let discarded = discardedLines
        waiting.insert(key)
        changed.unlock()
        // Whatever ends the wait (the reply, an error, the timeout), the id
        // is no longer waited for and nothing stays under it.
        defer {
            changed.lock()
            waiting.remove(key)
            replies.removeValue(forKey: key)
            changed.unlock()
        }
        try write(DevRequest(id: .int(Int64(id)), kind: kind, arguments: args).line)
        let deadline = Date(timeIntervalSinceNow: timeout)
        var ranOut: String? = nil
        changed.lock()
        while replies[key] == nil {
            if closed {
                changed.unlock()
                throw ProtocolError("the target closed the connection")
            }
            // A line past the limit may have been this reply: answered, not
            // left to the timeout (another request's reply cannot be told
            // from it).
            if discardedLines > discarded {
                changed.unlock()
                throw ProtocolError("a line from the target passed \(lineLimit) bytes and was discarded (it may have been the reply to \(kind))")
            }
            if !changed.wait(until: deadline) && replies[key] == nil {
                ranOut = "no reply to \(kind) within \(timeout) s"
                break
            }
        }
        if let ranOut {
            changed.unlock()
            throw noReply(ranOut)
        }
        let reply = replies.removeValue(forKey: key)!
        changed.unlock()
        return reply
    }

    /// What a quiet-bounded wait for one reply was made of (`send(_:_:quiet:ceiling:)`).
    public struct QuietWait: Sendable {
        public var reply: JSONValue
        /// Seconds from the request to its reply.
        public var total: Double
        /// The longest stretch with no event and no reply from the target.
        public var longestQuiet: Double
        /// Events that arrived while the request waited.
        public var events: Int
    }

    /// `send`, waiting on what the target does instead of on a clock on the
    /// whole request (docs/modules/loop-pin-hot-default.md, step 0b): every
    /// event that arrives from the target while the request waits (a
    /// Transcript line the request's own code writes, any other event) is
    /// activity. The wait fails when no event and no reply came for `quiet`
    /// seconds ("quiet"), or after `ceiling` seconds in all with events
    /// still coming ("ceiling"), each with its own message.
    public func send(_ kind: String, _ args: [(String, JSONValue)] = [], quiet: Double, ceiling: Double) throws -> QuietWait {
        lock.lock()
        let id = nextId
        nextId += 1
        lock.unlock()
        let key = "\(id)"
        changed.lock()
        let discarded = discardedLines
        let events0 = eventCount
        waiting.insert(key)
        changed.unlock()
        defer {
            changed.lock()
            waiting.remove(key)
            replies.removeValue(forKey: key)
            changed.unlock()
        }
        try write(DevRequest(id: .int(Int64(id)), kind: kind, arguments: args).line)
        let t0 = Date()
        let end = Date(timeIntervalSinceNow: ceiling)
        var lastChange = t0, seen = events0, longest = 0.0
        var ranOut: String? = nil
        changed.lock()
        defer { changed.unlock() }
        while replies[key] == nil {
            if closed { throw ProtocolError("the target closed the connection") }
            if discardedLines > discarded {
                throw ProtocolError("a line from the target passed \(lineLimit) bytes and was discarded (it may have been the reply to \(kind))")
            }
            _ = changed.wait(until: min(lastChange.addingTimeInterval(quiet), end))
            let now = Date()
            if eventCount != seen {
                longest = max(longest, now.timeIntervalSince(lastChange))
                seen = eventCount
                lastChange = now
            }
            if replies[key] != nil { break }
            if now.timeIntervalSince(lastChange) >= quiet {
                ranOut = "no reply to \(kind) and no event from the target for \(quiet) s (quiet; \(eventCount - events0) events in \(Int(now.timeIntervalSince(t0).rounded())) s)"
                break
            }
            if now >= end {
                ranOut = "no reply to \(kind) within the ceiling of \(ceiling) s, with \(eventCount - events0) events from the target meanwhile"
                break
            }
        }
        if let ranOut {
            // The hook's line is read with the client's lock let go (the
            // reader takes it to deliver), then taken again for the defer.
            changed.unlock()
            let e = noReply(ranOut)
            changed.lock()
            throw e
        }
        let now = Date()
        longest = max(longest, now.timeIntervalSince(lastChange))
        return QuietWait(reply: replies.removeValue(forKey: key)!, total: now.timeIntervalSince(t0), longestQuiet: longest,
                         events: eventCount - events0)
    }

    /// `send`, answering the result or throwing the error.
    public func request(_ kind: String, _ args: [(String, JSONValue)] = [], timeout: Double = 60) throws -> JSONValue {
        let r = try send(kind, args, timeout: timeout)
        guard r["ok"] == .bool(true) else { throw ProtocolError(r["error"]?.string ?? "an error reply without a message") }
        return r["result"] ?? .null
    }

    /// Open the session: the token the target showed, who this is
    /// (`developer`, `agent:<name>`), and the package changes go to.
    @discardableResult
    public func open(token: String, client: String, package: String? = nil, timeout: Double = 30) throws -> JSONValue {
        var args: [(String, JSONValue)] = [("token", .string(token)), ("client", .string(client))]
        if let package { args.append(("package", .string(package))) }
        return try request("session.open", args, timeout: timeout)
    }

    public func write(_ line: [UInt8]) throws {
        var bytes = line
        bytes.append(10)
        // Under the lock: one line at a time, never interleaved.
        lock.lock()
        defer { lock.unlock() }
        guard case .written = descriptor.write(bytes) else { throw ProtocolError("write: the connection is closed") }
    }

    /// How many events arrived so far (a mark for `events(since:)`).
    public var eventMark: Int {
        changed.lock()
        defer { changed.unlock() }
        return eventCount
    }

    /// The events kept since `mark`.
    public func events(since mark: Int) -> [JSONValue] {
        changed.lock()
        defer { changed.unlock() }
        let n = eventCount - mark
        return n <= 0 ? [] : Array(events.suffix(min(n, events.count)))
    }

    /// Wait at most `timeout` seconds for an event after `mark` that
    /// `matches`.
    public func waitForEvent(since mark: Int, timeout: Double, _ matches: (JSONValue) -> Bool) -> JSONValue? {
        let deadline = Date(timeIntervalSinceNow: timeout)
        changed.lock()
        defer { changed.unlock() }
        while true {
            let n = eventCount - mark
            if n > 0, let e = events.suffix(min(n, events.count)).first(where: matches) { return e }
            if closed { return nil }
            if !changed.wait(until: deadline) { return nil }
        }
    }


    public var isClosed: Bool {
        changed.lock()
        defer { changed.unlock() }
        return closed || closing
    }

    public func close() {
        changed.lock()
        closing = true
        changed.unlock()
        // Once: `deinit` calls this again, and a descriptor shut down or
        // closed twice may by then be someone else's (module 9d found a
        // Bonjour resolver's socket closed under it by a client's deinit);
        // the `Descriptor`'s close is idempotent. Its shutdown makes the
        // reader's `read` return; the number is closed by whichever of the
        // reader's hold and this ends second (the review fixes, part 2,
        // item 13: it was closed after a 1 s wait whether or not the reader
        // had ended, so a reader still in a long parse or an event callback
        // read a closed, possibly reused one).
        descriptor.close()
    }
}
