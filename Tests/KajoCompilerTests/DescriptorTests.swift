// A descriptor that closes once (docs/modules/descriptor.md): the type's
// rule (close(2) exactly once and never under an operation; an operation
// after close is a refusal with no system call; a dropped descriptor is
// closed and counted), position 5's forcing test (a stopped server's accept
// loop and a new server's connection), and the test that reads the sources
// for a system call on a raw number outside the type.
//
// These tests cannot fail on the starting commit, which has no such type
// (but position 5's, which can and did: 30 of 30). Their evidence is the
// broken variants run by hand (the doc's "As built").

import Darwin
import Foundation
import Synchronization
import Testing
@testable import KajoDev
@testable import KajoVM

/// A raw TCP connection to loopback `port` (SO_NOSIGPIPE: a write to a
/// connection the server closed fails, not SIGPIPE).
private func rawConnect(_ port: Int) -> Int32 {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    var a = sockaddr_in()
    a.sin_family = sa_family_t(AF_INET)
    a.sin_port = in_port_t(UInt16(port).bigEndian)
    a.sin_addr.s_addr = inet_addr("127.0.0.1")
    let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
    #expect(r == 0, "connect: \(String(cString: strerror(errno)))")
    return fd
}

/// Whether `fd` was ended by its peer (a read answers 0 or an error) now,
/// without waiting.
private func endedByPeer(_ fd: Int32) -> Bool {
    var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    guard poll(&p, 1, 0) > 0 else { return false }
    var b = [UInt8](repeating: 0, count: 64)
    return read(fd, &b, b.count) <= 0
}

/// A connected pair whose ends set SO_NOSIGPIPE.
private func pair(_ label: String) throws -> (Descriptor, Descriptor) {
    let p = try #require(Descriptor.pair(label: label))
    p.0.setOption(SOL_SOCKET, SO_NOSIGPIPE, 1)
    p.1.setOption(SOL_SOCKET, SO_NOSIGPIPE, 1)
    return p
}

/// A listening loopback TCP socket (port chosen by the system).
private func listening(_ label: String) throws -> Descriptor {
    let d = try #require(Descriptor.listeningSocket(AF_INET, SOCK_STREAM, label: label))
    let ok = d.withNumber("bind") { n -> Bool in
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = UInt32(0x7f00_0001).bigEndian
        let b = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(n, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        return b == 0 && listen(n, 16) == 0
    }
    #expect(ok == true)
    return d
}

/// Waits (a deadline printed through printMargin) until `done` holds.
private func until(_ name: String, seconds: Double, _ done: () -> Bool) -> Bool {
    let t0 = ShellVM.now()
    var held = done()
    while !held && Double(ShellVM.now() - t0) / 1e9 < seconds {
        usleep(1000)
        held = done()
    }
    printLargestMargin("descriptor.\(name)", .deadline, value: Double(ShellVM.now() - t0) / 1e9, bound: seconds)
    return held
}

/// One thread of its own (never the global queue: under the sanitizer and
/// a full suite its threads may not come).
private func onThread(_ name: String, _ body: @escaping @Sendable () -> Void) -> DispatchSemaphore {
    let done = DispatchSemaphore(value: 0)
    let t = Thread {
        body()
        done.signal()
    }
    t.name = name
    t.start()
    return done
}

@Suite(.serialized) struct DescriptorTests {
    /// Two threads close the same descriptor at once, 200 rounds: close(2)
    /// ran once and exactly one `close()` answered that it was the first.
    @Test func closeTwiceFromTwoThreadsClosesOnce() throws {
        for round in 0..<200 {
            let (a, b) = try pair("descriptor.twice.\(round)")
            let go = DispatchSemaphore(value: 0)
            let firsts = Atomic<Int>(0)
            let done = (0..<2).map { _ in
                onThread("descriptor-close") {
                    go.wait()
                    if a.close() { firsts.add(1, ordering: .relaxed) }
                }
            }
            go.signal()
            go.signal()
            for d in done { #expect(d.wait(timeout: .now() + 120) == .success) }
            #expect(a.closeCount == 1, "round \(round): close(2) ran \(a.closeCount) times")
            #expect(firsts.load(ordering: .relaxed) == 1, "round \(round): \(firsts.load(ordering: .relaxed)) closes answered first")
            #expect(!a.close() && a.closeCount == 1)
            b.close()
            #expect(Descriptor.leaked("descriptor.twice.\(round).0") == 0)
        }
    }

    /// A thread blocked in a read: `close()` makes it return (the end, not
    /// the refusal: it was inside the read), and the number is closed once,
    /// after the read left.
    @Test func closeWhileBlockedInAReadEndsTheReadThenCloses() throws {
        let (a, b) = try pair("descriptor.blocked")
        defer { b.close() }
        let answer = Mutex<Descriptor.Read?>(nil)
        let inRead = DispatchSemaphore(value: 0)
        a.inWindow = { op in if op == "read" { inRead.signal() } }
        let done = onThread("descriptor-reader") {
            var chunk = [UInt8](repeating: 0, count: 64)
            let r = a.read(into: &chunk)
            answer.withLock { $0 = r }
        }
        #expect(inRead.wait(timeout: .now() + 120) == .success)
        usleep(50_000)  // into the read's own wait
        #expect(a.close())
        #expect(done.wait(timeout: .now() + 120) == .success, "the read did not return after close")
        let r = answer.withLock { $0 }
        #expect(r == .end(errno: 0), "the read answered \(String(describing: r))")
        #expect(a.closeCount == 1)
        var chunk = [UInt8](repeating: 0, count: 8)
        #expect(a.read(into: &chunk) == .refused)
    }

    /// An operation held inside its system call's window (the test switch)
    /// while `close()` is asked: `close()` returns at once, the number stays
    /// open while the operation holds it (64 sockets opened in the window,
    /// none gets the number), and close(2) is made once, when it leaves.
    /// The same for a listening socket's `accept`, which `close()` wakes
    /// through its pipe (position 5 at the type).
    @Test func closeUnderAnOperationWaitsForItToLeave() throws {
        for op in ["read", "accept"] {
            let d: Descriptor
            var peer: Descriptor? = nil
            if op == "read" {
                let p = try pair("descriptor.inflight.read")
                d = p.0
                peer = p.1
            } else {
                d = try listening("descriptor.inflight.accept")
            }
            let number = d.numberForTests
            let entered = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            d.inWindow = { o in
                if o == op {
                    entered.signal()
                    release.wait()
                }
            }
            let answered = Mutex<String>("")
            let done = onThread("descriptor-inflight") {
                if op == "read" {
                    var chunk = [UInt8](repeating: 0, count: 64)
                    let r = d.read(into: &chunk)
                    answered.withLock { $0 = "\(r)" }
                } else {
                    if case .refused = d.accept(label: "descriptor.inflight.accepted") { answered.withLock { $0 = "refused" } } else { answered.withLock { $0 = "not refused" } }
                }
            }
            #expect(entered.wait(timeout: .now() + 120) == .success, "\(op): never entered its window")
            #expect(d.close())
            let closesInWindow = d.closeCount
            // Make the freed number hostile: anything opened now that got it
            // would be written, read or closed by the operation.
            var opened: [Int32] = []
            for _ in 0..<64 {
                let s = socket(AF_INET, SOCK_STREAM, 0)
                if s >= 0 { opened.append(s) }
            }
            let reused = opened.contains(number)
            release.signal()
            #expect(done.wait(timeout: .now() + 120) == .success, "\(op): the operation did not return after close")
            let closesAfter = d.closeCount
            for s in opened { close(s) }
            #expect(closesInWindow == 0 && !reused && closesAfter == 1,
                    "\(op): closes in the window \(closesInWindow) (want 0), the number reused by a socket opened in the window \(reused) (want false), closes after it left \(closesAfter) (want 1), it answered \(answered.withLock { $0 })")
            if op == "accept" { #expect(answered.withLock { $0 } == "refused") }
            peer?.close()
        }
    }

    /// Every operation after `close()` answers the refusal and makes no
    /// system call (the type's count of calls does not move).
    @Test func anOperationAfterCloseIsRefusedWithNoSystemCall() throws {
        let (a, b) = try pair("descriptor.after")
        defer { b.close() }
        var chunk = [UInt8](repeating: 0, count: 8)
        #expect(a.write([1, 2, 3]) == .written(3))
        #expect(b.read(into: &chunk) == .bytes(3))
        #expect(a.close())
        let calls = a.systemCalls
        #expect(a.read(into: &chunk) == .refused)
        #expect(a.write([1]) == .refused)
        #expect(a.waitReadable(ms: 0) == nil)
        #expect(a.waitWritable(ms: 0) == nil)
        #expect(!a.shutdown())
        #expect(!a.setOption(SOL_SOCKET, SO_NOSIGPIPE, 1))
        #expect(a.withNumber("fcntl") { _ in 1 } == nil)
        #expect(a.whileHeld { 1 } == nil)
        if case .refused = a.accept(label: "descriptor.after.accepted") {} else { Issue.record("accept after close was not refused") }
        #expect(a.systemCalls == calls, "system calls after close: \(a.systemCalls - calls) (want 0)")
        #expect(a.closeCount == 1)
    }

    /// A descriptor dropped without `close()` is closed by its last
    /// reference and counted under its label; closed ones are not.
    @Test func aDroppedDescriptorIsClosedAndCounted() throws {
        do {
            let (a, b) = try pair("descriptor.dropped")
            #expect(a.write([7]) == .written(1))
            _ = b
        }
        #expect(Descriptor.leaked("descriptor.dropped.0") == 1)
        #expect(Descriptor.leaked("descriptor.dropped.1") == 1)
        do {
            let (a, b) = try pair("descriptor.closed")
            a.close()
            b.close()
        }
        #expect(Descriptor.leaked("descriptor.closed.0") == 0)
        #expect(Descriptor.leaked("descriptor.closed.1") == 0)
    }

    /// A hold (a reader's loop) defers the close(2) to its end; `close()`
    /// meanwhile refuses the next operation inside it.
    @Test func aHoldClosesWhenItEnds() throws {
        let (a, b) = try pair("descriptor.hold")
        defer { b.close() }
        let r = a.whileHeld { () -> (Int, Descriptor.Read) in
            a.close()
            var chunk = [UInt8](repeating: 0, count: 8)
            return (a.closeCount, a.read(into: &chunk))
        }
        #expect(r?.0 == 0, "closed under the hold")
        #expect(r?.1 == .refused)
        #expect(a.closeCount == 1)
    }

    /// The product's descriptors are all closed by their owners: a session
    /// over TCP and one over a Unix socket opened and closed, then no label
    /// the product uses counts a descriptor dropped without `close()`
    /// (counted process-wide, so a leak by any test of the process fails it).
    @Test func noProductDescriptorIsDroppedWithoutAClose() throws {
        let t = try TCPTarget()
        do {
            let c = try t.client()
            try c.open(token: t.target.server.token, client: "developer", timeout: 60, margin: #function)
            #expect(try c.eval("3 + 4")["value"] == .string("7"))
            c.close()
        }
        t.close()
        for label in ["server.listen", "server.connection", "client", "client-host.connection"] {
            #expect(Descriptor.leaked(label) == 0, "\(label): \(Descriptor.leaked(label)) dropped without close (\(Descriptor.leakedByLabel))")
        }
    }

    /// Position 5: server A's accept loop, held by the test switch between
    /// taking its listening socket and its `accept`; A stops; server B is
    /// made; the hold is released; a raw client connects to B; then B starts.
    /// On the starting commit with the switch the stopped loop accepted on
    /// B's number (it had A's) and closed the client's connection: 30 of 30
    /// rounds (~/kajo-scratch/descriptor/part1/force-start-*.txt).
    @Test func aStoppedServersAcceptLoopNeverTakesANewServersConnection() throws {
        var faults = 0
        for round in 0..<10 {
            let a = try ProtocolServer(tcpPort: 0, loopbackOnly: true, post: { _, _ in })
            let entered = DispatchSemaphore(value: 0)
            let release = DispatchSemaphore(value: 0)
            a.beforeAccept = {
                entered.signal()
                release.wait()
            }
            let aNumber = a.listeningNumberForTests
            a.start()
            #expect(entered.wait(timeout: .now() + 120) == .success, "round \(round): the accept loop never reached the switch")
            a.stop()
            let b = try ProtocolServer(tcpPort: 0, loopbackOnly: true, post: { _, _ in })
            let bNumber = b.listeningNumberForTests
            release.signal()
            let client = rawConnect(try #require(b.port))
            // The old loop ended once it had taken a connection (or found
            // its number gone); this one at once.
            let loopEnded = until("aStoppedServersAcceptLoop.oldLoopEnds", seconds: 120) { a.acceptLoopEnded }
            b.start()
            var accepted = 0
            var ended = false
            _ = until("aStoppedServersAcceptLoop.clientSettles", seconds: 120) {
                accepted = b.acceptedCount
                ended = endedByPeer(client)
                return accepted > 0 || ended
            }
            let fault = ended && accepted == 0
            if fault { faults += 1 }
            print("descriptor-force round=\(round) fault=\(fault ? 1 : 0) sameNumber=\(aNumber == bNumber ? 1 : 0) clientEnded=\(ended ? 1 : 0) bAccepted=\(accepted) oldLoopEnded=\(loopEnded ? 1 : 0)")
            #expect(!fault, "round \(round): the stopped server's accept loop took and closed the new server's connection (client ended \(ended), B accepted \(accepted), same number \(aNumber == bNumber), old loop ended \(loopEnded))")
            #expect(loopEnded && accepted == 1, "round \(round): old loop ended \(loopEnded) (want true), B accepted \(accepted) (want 1), client ended \(ended)")
            close(client)
            b.stop()
        }
        print("descriptor-force faults=\(faults) of 10")
    }
}

// MARK: - the rule, read from the sources

/// The system calls that take a descriptor first, with their argument
/// counts (a method of the same name with another count, or with labels, is
/// not one of them).
let descriptorSystemCalls: [String: Int] = [
    "close": 1, "shutdown": 2, "read": 3, "write": 3, "poll": 3, "accept": 3, "recv": 4, "send": 4,
]

/// Lines (file and the line's text, trimmed) that may call one of them on a
/// raw number outside `Descriptor.swift`, each with why: a number that
/// lives in one function with its close beside its open, or dns_sd's.
let descriptorExemptions: [String: String] = [
    "KajoDev/Server.swift: defer { close(fd) }":
        "ProtocolServer.answers: a probe's socket, opened, connected and closed in one function",
    "KajoDev/Transport.swift: let n = unsafe poll(&p, 1, left)":
        "BonjourResolver: dns_sd's own socket (DNSServiceRefSockFD), closed by DNSServiceRefDeallocate",
    "KajoAppDevelopment/Serving.swift: let n = bytes.withUnsafeBytes { unsafe write(fd, $0.baseAddress! + off, bytes.count - off) }":
        "PairingTokenStore: the token's temporary file, opened, written and closed in one function",
    "KajoAppDevelopment/Serving.swift: let closed = close(fd) == 0":
        "PairingTokenStore: the same file's close, beside its open",
]

/// The top-level arguments of the call whose `(` ends just before `from`.
private func callArguments(_ line: [Character], from: Int) -> [String] {
    var depth = 1, i = from, current = "", parts: [String] = []
    while i < line.count && depth > 0 {
        let c = line[i]
        if "([{".contains(c) { depth += 1 } else if ")]}".contains(c) { depth -= 1 }
        if depth == 1 && c == "," {
            parts.append(current)
            current = ""
        } else if depth > 0 {
            current.append(c)
        }
        i += 1
    }
    parts.append(current)
    let trimmed = parts.map { $0.trimmingCharacters(in: .whitespaces) }
    return trimmed == [""] ? [] : trimmed
}

/// What the rule finds in one file's text: a call of a descriptor system
/// call on a raw number (a bare call, or `Darwin.`, with the system call's
/// argument count and no labels; a declaration `func close(` is not one),
/// and a stored or local number (`let`/`var` of a name with fd in it typed
/// `Int32`). Each finding is the line's text, trimmed. Comments are cut at
/// `//`.
func descriptorRuleFindings(_ text: String) -> [String] {
    let call = /(?:Darwin\.)?(close|shutdown|read|write|poll|accept|recv|send)\(/
    let stored = /\b(?:let|var)\s+[A-Za-z_]*(?:fd|FD|Fd)[A-Za-z0-9_]*\s*:\s*Int32\b/
    var out: [String] = []
    for raw in text.components(separatedBy: "\n") {
        let code = raw.components(separatedBy: "//")[0]
        var found = code.firstMatch(of: stored) != nil
        for m in code.matches(of: call) where !found {
            let before = code[code.startIndex..<m.range.lowerBound]
            // A method call (`x.close(`) or a longer name (`fclose(`).
            if let c = before.last, c.isLetter || c.isNumber || c == "_" || c == "." { continue }
            if before.firstMatch(of: /func\s+$/) != nil { continue }
            let chars = Array(code)
            let end = code.distance(from: code.startIndex, to: m.range.upperBound)
            let args = callArguments(chars, from: end)
            let labelled = args.contains { $0.firstMatch(of: /^[A-Za-z_][A-Za-z0-9_]*\s*:/) != nil }
            if args.count == descriptorSystemCalls[String(m.output.1)] && !labelled { found = true }
        }
        if found { out.append(raw.trimmingCharacters(in: .whitespaces)) }
    }
    return out
}

private let descriptorSourcesRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Sources").path

@Suite struct DescriptorRuleTests {
    /// In `Sources/KajoDev` and `Sources/KajoAppDevelopment`, no call of
    /// `close`, `shutdown`, `read`, `write`, `poll`, `accept`, `recv` or
    /// `send` on a raw number and no number kept in an `Int32` outside
    /// `Descriptor.swift`, but the exempt lines, each with its reason; an
    /// exemption that no longer occurs fails too.
    @Test func noSystemCallOnARawNumberOutsideTheType() throws {
        var found: [String] = []
        var files = 0
        for dir in ["KajoDev", "KajoAppDevelopment"] {
            let names = try FileManager.default.contentsOfDirectory(atPath: descriptorSourcesRoot + "/" + dir).filter { $0.hasSuffix(".swift") }.sorted()
            for name in names where name != "Descriptor.swift" {
                files += 1
                let text = try String(contentsOfFile: descriptorSourcesRoot + "/\(dir)/\(name)", encoding: .utf8)
                found += descriptorRuleFindings(text).map { "\(dir)/\(name): \($0)" }
            }
        }
        #expect(files > 10, "the scan read \(files) files")
        for f in found where descriptorExemptions[f] == nil {
            Issue.record("\(f): a system call on a raw number, or a number in an Int32, outside Descriptor.swift: make it a Descriptor or list it in descriptorExemptions with why")
        }
        for e in descriptorExemptions.keys.sorted() where !found.contains(e) {
            Issue.record("\(e): listed in descriptorExemptions but not found")
        }
        print("descriptor-rule files=\(files) findings=\(found.count) exempt=\(descriptorExemptions.count)")
    }

    /// The scan itself: a planted read on a raw number and a stored number
    /// are found; a method of the same name, a declaration and a call
    /// through the type are not.
    @Test func thePlantedViolationsAreFound() {
        let planted = """
            private var fd: Int32 = -1  // under lock
                let n = unsafe read(fd, &chunk, chunk.count)
                shutdown(f, SHUT_RDWR)
                if f >= 0 { Darwin.close(f) }
                func close() {
                func write(_ f: Int32, _ line: [UInt8]) {
                conn.send(line, tag: tag)
                try write(DevRequest(id: .int(1), kind: "x", arguments: []).line)
                descriptor.close()
                guard case .bytes(let n) = d.read(into: &chunk) else { break }
                send(errorReply(id: .null, "x"))
                // close(fd) in a comment
            """
        let found = descriptorRuleFindings(planted)
        #expect(found == [
            "private var fd: Int32 = -1  // under lock",
            "let n = unsafe read(fd, &chunk, chunk.count)",
            "shutdown(f, SHUT_RDWR)",
            "if f >= 0 { Darwin.close(f) }",
        ], "\(found)")
    }
}
