import Foundation
import Synchronization
import Testing
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoVM
@testable import KajoShellCore
@testable import KajoAppDevelopment

/// The review fixes, part 2 (docs/modules/review-fixes.md "As built (part
/// 2)"): the protocol's net under every request (item 1).
@Suite(.serialized) struct ReviewFixesPart2ProtocolTests {
    /// Item 1 (kernel.F6): a request whose Process a VMError ends (a stack
    /// overflow, which ends a Process without unwinding) is answered with
    /// an error within a bound, and the target serves on. On 18e274f no
    /// reply came.
    @Test func aRequestEndedByAVMErrorIsAnswered() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        let r = try s.send("evaluate", [("source", .string("| b | b := nil. b := [:n | (b value: n + 1) + 1]. b value: 0"))],
                           timeout: compilerTestsUnderThreadSanitizer ? 600 : 120)
        #expect(r["ok"] == .bool(false))
        #expect(r["error"]?.string?.contains("ended without a reply") == true, "\(r)")
        #expect(try s.eval("3 + 4")["value"] == .string("7"))
    }

    /// Item 1: a request whose Process another Process terminates is
    /// answered (run:'s ensure: block). On 18e274f no reply came.
    @Test func aRequestWhoseProcessIsTerminatedIsAnswered() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        let source = "| me | me := ProcessorScheduler activeProcess. [(Delay forMilliseconds: 200) wait. me terminate] forkAt: 1. (Delay forSeconds: 600) wait. 1"
        let r = try s.send("evaluate", [("source", .string(source))], timeout: compilerTestsUnderThreadSanitizer ? 600 : 120)
        #expect(r["ok"] == .bool(false))
        #expect(r["error"]?.string?.contains("ended without a reply") == true, "\(r)")
        #expect(try s.eval("3 + 4")["value"] == .string("7"))
    }

    /// Item 1: a chain of 20 000 unary sends over the protocol is a reply
    /// (compiled, or refused), never a stack overflow or a lost request.
    ///
    /// Serving under the JIT, step 0a (docs/modules/jit-serving.md): the
    /// wait is on what the target does, not a clock on the whole reply. The
    /// target emits nothing while it compiles, but its compiling Process
    /// runs out its budget slice after slice (the VM's `preemptions`), so
    /// the wait fails when that counter stands still for `quiet` seconds or
    /// after `ceiling` in all, saying where it stood. The reply's time is
    /// printed beside the workers' CPU over it: alone under the loaded
    /// sanitizer 156 s with 149 s of CPU (the compile itself), and the
    /// gates' 714 to 1016 s were the shards beside it. Forced by hand:
    /// KAJO_LONG_CHAIN_SENDS (the chain's length) and KAJO_LONG_CHAIN_BOUND
    /// (the quiet bound, seconds; on the start the same number was the
    /// clock, ~/kajo-scratch/jit-serving/step0/a-seam.diff).
    @Test func aLongChainOverTheProtocolIsAReply() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        let env = ProcessInfo.processInfo.environment
        let n = env["KAJO_LONG_CHAIN_SENDS"].flatMap { Int($0) } ?? 20_000
        let source = "foo ^ 1" + String(repeating: " abs", count: n)
        let quiet = env["KAJO_LONG_CHAIN_BOUND"].flatMap { Double($0) } ?? (compilerTestsUnderThreadSanitizer ? 300 : 60)
        let ceiling: Double = compilerTestsUnderThreadSanitizer ? 3600 : 1200
        let vm = t.target.vm.vm
        let cpu0 = vm.workerCPUNanoseconds().reduce(0, +)
        let w = try sendWatching(s, "method.compile", [("className", .string("SampleCounter")), ("source", .string(source))],
                                 quiet: quiet, ceiling: ceiling) { vm.counters[.preemptions] }
        let cpu = Double(vm.workerCPUNanoseconds().reduce(0, +) - cpu0) / 1e9
        print("long-chain sends=\(n) total=\(f1(w.total)) workerCpu=\(f1(cpu)) longestQuiet=\(f1(w.longestQuiet)) progress=\(w.progress)")
        printMargin("protocol.method.compile.aLongChainOverTheProtocolIsAReply.quiet", .quiet, value: w.longestQuiet, bound: quiet)
        printMargin("protocol.method.compile.aLongChainOverTheProtocolIsAReply.total", .deadline, value: w.total, bound: ceiling)
        guard let r = w.reply else {
            Issue.record("method.compile of \(n) sends: \(w.failure ?? "no reply")")
            return
        }
        #expect(r["ok"] != nil, "\(r)")
        #expect(try s.eval("3 + 4")["value"] == .string("7"))
    }
}

/// The compilers' comparison over sources (items 2, 5, 6): one probe per
/// test over the project's kernel image.
func agreement(_ sources: [String]) throws -> [(String, String)] {
    let probe = try KernelCompilerProbe(image: projectImage, className: CompilerAgreement.className)
    let ctx = CompilerAgreement.context(classNames: probe.classNames)
    var out: [(String, String)] = []
    for s in sources {
        if let d = CompilerAgreement.compare(Array(s.utf8), probe: probe, context: ctx) { out.append((s, d)) }
    }
    return out
}

/// Item 2 (kernel.F7): one identifier rule. U+00D7, U+00B7, U+2192,
/// U+1F600, U+00A0, a combining mark (U+0301) and a non-ASCII digit
/// (U+0663), each at the start and inside an identifier, and two letters
/// for contrast (U+00E9, U+03BB): both compilers accept and refuse alike.
/// On 18e274f the kernel's scanner took every non-separator scalar above
/// 127 as a letter and accepted what the bootstrap refuses.
@Test func bothCompilersFollowOneIdentifierRule() throws {
    var sources: [String] = []
    for s in ["\u{D7}", "\u{B7}", "\u{2192}", "\u{1F600}", "\u{A0}", "\u{301}", "\u{663}", "\u{E9}", "\u{3BB}"] {
        for id in ["\(s)x", "x\(s)y", "x\(s)"] {
            sources.append("f | \(id) | \(id) := 3. ^ \(id)")
            sources.append("\(id) ^ 1")
            sources.append("f ^ #\(id)")
        }
    }
    let d = try agreement(sources)
    #expect(d.isEmpty, "\(d.count) disagree, the first: \(d.first.map { "\($0.0): \($0.1)" } ?? "")")
    // The rule itself, as primitive 171 answers it.
    #expect(IdentifierRule.classify(0xE9) == 1 && IdentifierRule.classify(0x663) == 2 && IdentifierRule.classify(0xD7) == 0)
    #expect(IdentifierRule.classify(0x5F) == 1 && IdentifierRule.classify(0x30) == 2 && IdentifierRule.classify(0xD800) == 0)
}

/// Item 3 (kernel.F8): the bootstrap's Tonel reader finds the body's `[`
/// outside a comment in the pattern, as the kernel's does
/// (TonelTest>>testACommentInAPatternKeepsItsBrackets): the method reads
/// back as it was written. On 18e274f the comment's `[` was taken for the
/// body and the file was refused.
@Test func aCommentInAPatternKeepsItsBrackets() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("KajoVMTests/Fixtures/fuzz/syntax/pattern-comment.class.st")
    let text = try [UInt8](Data(contentsOf: url))
    let c = try readTonel(text, file: "pattern-comment.class.st")
    #expect(c.methods.count == 2)
    #expect(String(decoding: c.methods[0].source, as: UTF8.self) == "at: i \"index in [1, size]\" put: v\n\t^ v\n")
    #expect(String(decoding: c.methods[1].source, as: UTF8.self) == "foo\n\t^ 1\n")
    #expect(FuzzSyntax.run(text))
}

/// Item 5 (kernel.F14): every count a bytecode encodes, at its limit and
/// one past it, refused alike by both compilers (the make primitive's
/// verifier and bound behind the kernel's): a keyword send of 255 and 256
/// arguments, a block copying 255 and 256 values, 32 760 and 32 763 bytes
/// of bytecode, 4095 and 4096 literals (the source map counts). On
/// 18e274f the kernel's generator wrapped or raised a generic Error.
///
/// Gate speed (docs/modules/gate-speed.md, change 5): one case per limit,
/// run at the same time, each with a probe VM of its own; each case makes
/// the test's two assertions (the bootstrap accepts or refuses as listed,
/// the two compilers agree) and prints its time.
struct EncodingLimitCase: CustomTestStringConvertible, Sendable {
    let name: String
    let source: String
    let accepted: Bool
    var testDescription: String { name }
}

let encodingLimitCases: [EncodingLimitCase] = {
    func keywordSend(_ n: Int) -> String { "f ^ self " + (1...n).map { "k\($0): 1" }.joined(separator: " ") }
    func copying(_ n: Int) -> String {
        // temps a block reads and nothing assigns: copied, not in a vector
        "f | " + (1...n).map { "t\($0)" }.joined(separator: " ") + " | ^ [" + (1...n).map { "t\($0)" }.joined(separator: ". ") + "]"
    }
    func chain(_ k: Int) -> String { "f ^ 1" + String(repeating: " abs", count: k) }
    func selectors(_ n: Int) -> String { "f " + (1...n).map { "self s\($0)" }.joined(separator: ". ") }
    // The big pairs (a method of 32 760 bytes, 4094 selectors) take minutes
    // in the Smalltalk compiler under ThreadSanitizer: the small ones there.
    let all = [EncodingLimitCase(name: "keywordSend255", source: keywordSend(255), accepted: true),
               EncodingLimitCase(name: "keywordSend256", source: keywordSend(256), accepted: false),
               EncodingLimitCase(name: "copying255", source: copying(255), accepted: true),
               EncodingLimitCase(name: "copying256", source: copying(256), accepted: false),
               EncodingLimitCase(name: "chain10919", source: chain(10_919), accepted: true),
               EncodingLimitCase(name: "chain10920", source: chain(10_920), accepted: false),
               EncodingLimitCase(name: "selectors4094", source: selectors(4094), accepted: true),
               EncodingLimitCase(name: "selectors4095", source: selectors(4095), accepted: false)]
    return compilerTestsUnderThreadSanitizer ? Array(all.prefix(4)) : all
}()

@Test(arguments: encodingLimitCases)
func bothCompilersRefuseAtEveryEncodingLimit(_ limit: EncodingLimitCase) throws {
    let t0 = Date()
    let ctx0 = CompilerAgreement.context(classNames: Set(["Object"]))
    let accepted = (try? compileMethod(Array(limit.source.utf8), file: "limits", in: ctx0)) != nil
    #expect(accepted == limit.accepted, "\(limit.name): the bootstrap \(accepted ? "accepted" : "refused")")
    let d = try agreement([limit.source])
    #expect(d.isEmpty, "\(limit.name): \(d.count) disagree: \(d.map { "\($0.0.prefix(40))…: \($0.1.prefix(200))" })")
    print("encoding limit \(limit.name): \(String(format: "%.1f", Date().timeIntervalSince(t0))) s")
}

/// Item 6 (kernel.F15): the compilers' corpus, methods that exercise each
/// construct at and past its limits beyond the kernel's own methods
/// (literals at the SmallInteger boundary, every inlining decision with
/// SmallInteger and LargeInteger operands, the primitive pragma's rules,
/// names and scoping, nesting 31 to 33, 254 to 257 temps, block arities,
/// malformed sources), compiled by both compilers and compared bytecode
/// for bytecode in the plain form and refusal for refusal. On 18e274f the
/// kernel's compiler inlined a LargeInteger step, missed a LargeInteger
/// limit's hidden temp and accepted `<primitive: 0>` and two primitives.
@Test func bothCompilersAgreeOnTheCorpus() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/compiler-corpus/corpus.txt")
    var text = try String(contentsOf: url, encoding: .utf8)
    if text.hasSuffix("\n") { text.removeLast() }
    let sources = text.components(separatedBy: "\n\u{1E}\n")
    #expect(sources.count >= 150)
    let d = try agreement(sources)
    #expect(d.isEmpty, "\(d.count) of \(sources.count) disagree: \(d.map { "\($0.0.prefix(60)) => \($0.1.prefix(160))" }.joined(separator: " | "))")
}

/// Item 12 (tools.F6): the `sudo` line Install Command Line Tool shows
/// quotes every path, so an app under a path with a space or an apostrophe
/// gives a line that pastes: run through `sh` with `sudo` replaced by a
/// printer, each path is one word, as it was. On 18e274f the directory and
/// the link were unquoted.
@Test func theSudoLineQuotesItsPaths() throws {
    let fm = FileManager.default
    let d = fm.temporaryDirectory.appendingPathComponent("kajo-sudo-\(getpid())/Joni's Apps").path
    defer { try? fm.removeItem(atPath: (d as NSString).deletingLastPathComponent) }
    let cli = d + "/Kajo.app/Contents/Helpers/kajo"
    try fm.createDirectory(atPath: (cli as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    fm.createFile(atPath: cli, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
    let bin = d + "/no such bin"
    guard case .needsPermission(let command) = CommandLineTool.install(cli: cli, into: bin) else { Issue.record("no command"); return }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "sudo() { printf '[%s]\\n' \"$@\"; }; " + command]
    let out = Pipe()
    p.standardOutput = out
    try p.run()
    p.waitUntilExit()
    let words = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
    #expect(words == ["[mkdir]", "[-p]", "[\(bin)]", "[ln]", "[-sf]", "[\(cli)]", "[\(bin)/kajo]"], "\(words)")
}

/// Item 12 (tools.F6): eight launches installing one version at once never
/// label a complete checkout incomplete: each answers copied or present,
/// one complete checkout is left and nothing is moved aside. On 18e274f a
/// launch that found the folder another had just completed moved it aside.
@Test func concurrentInstallsLeaveOneCompleteCheckout() throws {
    let fm = FileManager.default
    let d = fm.temporaryDirectory.appendingPathComponent("kajo-install-race-\(getpid())").path
    defer { try? fm.removeItem(atPath: d) }
    let from = d + "/bundle/Kajo-0.9"
    for k in 0..<40 {
        try fm.createDirectory(atPath: from + "/dir\(k)", withIntermediateDirectories: true)
        fm.createFile(atPath: from + "/dir\(k)/f", contents: Data(repeating: UInt8(k), count: 8192))
    }
    for round in 0..<10 {
        let to = d + "/support/\(round)"
        let results = Mutex<[CheckoutInstall]>([])
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            let r = CheckoutInstaller.install(from: from, to: to)
            results.withLock { $0.append(r) }
        }
        let rs = results.withLock { $0 }
        #expect(rs.allSatisfy { if case .failed = $0 { return false }; return true }, "\(rs)")
        #expect(fm.fileExists(atPath: to + "/" + CheckoutInstaller.marker))
        let aside = try fm.contentsOfDirectory(atPath: d + "/support").filter { $0.hasPrefix("\(round).incomplete-") || $0.hasPrefix("\(round).partial-") }
        #expect(aside.isEmpty, "round \(round): \(aside)")
    }
}

/// A Unix socket that accepts one connection, writes `bytes` to it (after
/// the client's first line when `afterLine`) and holds it open until
/// `stop` (item 13's targets).
final class HoldingTarget: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var conn: Int32 = -1
    let path: String

    init(path: String, bytes: [UInt8], afterLine: Bool = false) throws {
        self.path = path
        unlink(path)
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = ProtocolServer.address(path)
        let r = withUnsafePointer(to: &addr) {
            unsafe $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard r == 0, listen(s, 1) == 0 else { throw ProtocolError("holding target: bind") }
        fd = s
        let t = Thread { [self] in
            let c = accept(s, nil, nil)
            guard c >= 0 else { return }
            var one: Int32 = 1
            _ = unsafe setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            lock.lock()
            conn = c
            lock.unlock()
            if afterLine {
                var one = [UInt8](repeating: 0, count: 1)
                while unsafe read(c, &one, 1) == 1 && one[0] != 10 {}
            }
            var off = 0
            while off < bytes.count {
                let n = bytes.withUnsafeBytes { unsafe write(c, $0.baseAddress! + off, min(65536, bytes.count - off)) }
                if n <= 0 { break }
                off += n
            }
        }
        t.start()
    }

    func stop() {
        lock.lock()
        let c = conn
        lock.unlock()
        if c >= 0 { close(c) }
        shutdown(fd, SHUT_RDWR)
        close(fd)
        unlink(path)
    }
}

/// Item 13 (primitives.F8): a line from the target past the client's limit
/// (64 MiB, as the image's client and the server bound theirs) is
/// discarded to its end and the request waiting is answered with an error
/// at once, not left to grow the buffer until its timeout. On 18e274f the
/// client buffered the whole line and waited out the timeout.
@Test func aLineThatPassesTheClientsLimitIsAnAnswer() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-long-\(getpid()).sock").path
    let t = try HoldingTarget(path: path, bytes: [UInt8](repeating: 120, count: (64 << 20) + 4096) + [10])
    defer { t.stop() }
    let c = try ProtocolClient(path: path)
    defer { c.close() }
    let t0 = Date()
    #expect(throws: ProtocolError.self) { _ = try c.send("evaluate", [("source", .string("1"))], timeout: 120) }
    #expect(Date().timeIntervalSince(t0) < 100, "the request waited for its timeout")
}

/// Item 13: the client's descriptor is closed once, by whichever of its
/// reader and `close` ends second: a `close` while the reader is inside an
/// event's callback returns without closing it under the reader, and the
/// reader closes it when it ends. On 18e274f `close` closed it after 1 s
/// whether or not the reader had ended (the counter is the fix's).
@Test func theClientsDescriptorIsClosedOnceByWhoeverEndsLast() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-close-\(getpid()).sock").path
    // The target sends the event after the client's first line, so the
    // callback is set before the event can arrive.
    let t = try HoldingTarget(path: path, bytes: Array(#"{"v":1,"kind":"log","text":"x"}"#.utf8) + [10], afterLine: true)
    defer { t.stop() }
    let c = try ProtocolClient(path: path)
    let inCallback = DispatchSemaphore(value: 0)
    let seenInCallback = Mutex<Int>(-1)
    c.onEvent = { [c] _ in
        inCallback.signal()
        Thread.sleep(forTimeInterval: 1.5)
        seenInCallback.withLock { $0 = c.descriptorCloses }
    }
    try c.write(Array("{}".utf8))
    #expect(inCallback.wait(timeout: .now() + 60) == .success)
    let t0 = Date()
    c.close()
    #expect(Date().timeIntervalSince(t0) < 1.0, "close waited for the reader")
    let end = Date(timeIntervalSinceNow: 60)
    while c.descriptorCloses == 0 && Date() < end { usleep(10_000) }
    #expect(seenInCallback.withLock { $0 } == 0, "the descriptor was closed under the reader")
    #expect(c.descriptorCloses == 1)
    c.close()
    #expect(c.descriptorCloses == 1)
}

/// Item 14 (the primitives report's note): the token store answers a new
/// token only when it was written whole and renamed into place, otherwise
/// the old one stands and the error says why; a token file anyone else
/// could read, or a link in its place, is replaced by a new token. The
/// assertions compare tokens and read lengths and modes, and print no
/// token (each comparison is a Bool). On 18e274f renew answered a token it
/// had not written, and load kept a token from a file of mode 0644.
@Test func theTokenStoreKeepsOnlyWhatItWroteAndRefusesAWideMode() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("kajo-token-\(getpid())").path
    try? fm.removeItem(atPath: dir)
    defer { _ = chmod(dir, 0o700); try? fm.removeItem(atPath: dir) }
    let store = PairingTokenStore(directory: dir)
    let first = store.load()
    #expect(first.utf8.count == 20)
    #expect(Bool(store.load() == first))
    #expect((try fm.attributesOfItem(atPath: store.path)[.posixPermissions] as? Int) == 0o600)
    // A directory that refuses the new file: renew throws, the old stands.
    #expect(chmod(dir, 0o500) == 0)
    #expect(throws: PairingTokenStore.StoreError.self) { _ = try store.renew() }
    #expect(chmod(dir, 0o700) == 0)
    #expect(Bool(store.load() == first))
    // A mode wider than 0600: replaced by a new token, written 0600.
    #expect(chmod(store.path, 0o644) == 0)
    let second = store.load()
    #expect(Bool(second != first) && second.utf8.count == 20)
    #expect((try fm.attributesOfItem(atPath: store.path)[.posixPermissions] as? Int) == 0o600)
    #expect(Bool(store.load() == second))
    // A link in the file's place: replaced, the link's target untouched.
    let elsewhere = dir + "/elsewhere"
    try Data(second.utf8).write(to: URL(fileURLWithPath: elsewhere))
    #expect(chmod(elsewhere, 0o600) == 0)
    try fm.removeItem(atPath: store.path)
    try fm.createSymbolicLink(atPath: store.path, withDestinationPath: elsewhere)
    let third = store.load()
    #expect(Bool(third != second))
    #expect((try fm.attributesOfItem(atPath: store.path)[.type] as? FileAttributeType) == .typeRegular)
    #expect(Bool(String(decoding: try Data(contentsOf: URL(fileURLWithPath: elsewhere)), as: UTF8.self) == second))
}

/// Item 15 (the primitives report's note): a reply's `line` event carries
/// the time the line was read, before its files are written: a reply whose
/// file write fails posts the failure (timed when it happened) after the
/// line was read, so the line's time is the earlier. On 18e274f the line
/// was timed after the writes.
@Test func aReplysLineIsTimedWhenItWasRead() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-time-\(getpid()).sock").path
    let project = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-time-project-\(getpid())").path
    try FileManager.default.createDirectory(atPath: project, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: project) }
    let events = Mutex<[ShellEvent]>([])
    let host = ClientHost()
    host.setSink { e in events.withLock { $0.append(e) } }
    host.addTarget(ClientHost.Target(name: "t", path: path, token: "t"))
    let reply = #"{"v":1,"kind":"reply","id":"x","ok":true,"result":{"files":[{"path":"../Outside.class.st","text":"x"}]}}"#
    let listener = try FakeTarget(path: path, lines: [reply])
    defer { listener.stop() }
    // The project directory (2026-11-11): the host's, never the image's.
    _ = try host.setProject(project, for: "t").get()
    let conn = try #require(host.callback(ViewCall(op: "connect", handle: 0, arguments: [.string(path), .string("developer"), .nil]))?.int)
    let end = ShellVM.now() + 30_000_000_000
    while ShellVM.now() < end && !events.withLock({ $0.contains { $0.kind == .lost } }) { usleep(2000) }
    let lines = events.withLock { $0 }.filter { $0.kind == .line && $0.target == Int(conn) }
    let failure = try #require(lines.first { $0.value.string?.contains("client.error") == true })
    let line = try #require(lines.first { $0.value.string?.contains("\"reply\"") == true })
    #expect(line.timeNs <= failure.timeNs, "the reply's line was timed after its file writes")
    host.closeAll()
}

/// Item 16 (the primitives report's note, traced in the doc): a signal the
/// shell queues for the event Semaphore holds that Semaphore by a pending
/// root until a worker drains it, so a re-registration that drops the old
/// Semaphore's own root cannot let it be collected, its entry reused by
/// another Semaphore and that one signalled. On 18e274f the queued signal
/// held no root (the count did not move). Counted on a VM not started, so
/// no worker drains between the post and the count.
@Test func aQueuedShellSignalRootsItsSemaphoreUntilItIsDrained() throws {
    // A VM not started: no worker drains, so the queued signal's root is
    // there to count (with a worker the drain can come before the count).
    let shell = TestShell()
    var o = Headless.Options()
    o.heapMiB = 256
    o.workers = 1
    let vm = try ShellVM(image: shellImage, options: o, callbacks: shell.callbacks)
    defer { vm.close() }
    let sem = try #require(vm.image.om.allocate(vm.image.context, classIndex: WellKnown.semaphore, slots: SemaphoreLayout.size,
                                                 fill: vm.image.nilObject))
    vm.image.om.store(sem, SemaphoreLayout.excessSignals, Oop(smallInteger: 0))
    let h = unsafe registerPending(vm.vm.state, sem)
    #expect(h >= 0)
    let (old, owed) = vm.bridge.register(sem, handle: h)
    #expect(old < 0 && owed == 0)
    let base = vm.vm.pendingRootCount
    vm.post(ShellEvent(kind: .line, target: 0, value: .string("x"), timeNs: ShellVM.now()))
    #expect(vm.vm.pendingRootCount == base + 1, "the queued signal holds no root")
    vm.post(ShellEvent(kind: .line, target: 0, value: .string("y"), timeNs: ShellVM.now()))
    #expect(vm.vm.pendingRootCount == base + 2)
}

/// Item 18, part 1's tests owed: the accept loop's failure path through an
/// injected `accept` result (EMFILE three times, not the process's
/// descriptor limit lowered): the failures are counted and waited out and
/// the next connection is served.
@Test func theAcceptLoopWaitsOutInjectedFailures() throws {
    let t = try TCPTarget()
    defer { t.close() }
    t.target.server.injectAcceptFailures(3)
    let c1 = try t.client()
    defer { c1.close() }
    try c1.open(token: t.target.server.token, client: "developer", timeout: 60, margin: #function)
    let c2 = try t.client()
    defer { c2.close() }
    try c2.open(token: t.target.server.token, client: "developer", timeout: 60)
    #expect(try c2.eval("3 + 4")["value"] == .string("7"))
    #expect(t.target.server.stats.values.acceptFailures == 3)
}

/// Item 18: the client side of part 1's item 5 (`ClientConnection`): eight
/// threads sending while the connection is released; no write block runs
/// after the descriptor is closed, and a send after the release is
/// refused (20 rounds).
@Test func noClientWriteRunsAfterItsConnectionIsReleased() throws {
    for round in 0..<20 {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-cw-\(getpid())-\(round).sock").path
        let t = try HoldingTarget(path: path, bytes: [])
        defer { t.stop() }
        let c = ClientConnection(id: round, address: .unix(path), project: nil)
        #expect(c.connect() == nil)
        c.open(Array(#"{"v":1,"id":"session","kind":"session.open","args":{}}"#.utf8))
        // Threads of their own, never the global queue: under the sanitizer
        // and the full suite its threads did not come within 60 s (a wait
        // for a global queue is a wait for its threads, not a bound).
        let go = DispatchSemaphore(value: 0)
        let done = DispatchSemaphore(value: 0)
        for _ in 0..<8 {
            Thread {
                go.wait()
                for _ in 0..<200 { _ = c.send(Array(#"{"v":1,"id":1,"kind":"evaluate","args":{"source":"1"}}"#.utf8)) }
                done.signal()
            }.start()
        }
        for _ in 0..<8 { go.signal() }
        usleep(500)
        c.release()
        var finished = 0
        for _ in 0..<8 where done.wait(timeout: .now() + 600) == .success { finished += 1 }
        #expect(finished == 8)
        #expect(!c.send(Array("{}".utf8)))
        #expect(c.lateWriteCount == 0, "round \(round)")
    }
}

/// Item 18: primitive 154's put-back on its own (part 1 tested it through
/// 160's): an event the image cannot allocate is put back at the queue's
/// head and the next take answers it.
@Test func anEventTheImageCannotAllocateIsNotLost() throws {
    let shell = TestShell()
    let vm = try openShell(shell, workers: 1)
    defer { vm.close() }
    _ = try run(vm, "evaluate:", on: "Compiler", [.string("UIEventLoop eventSemaphore: Semaphore new. nil")])
    vm.post(ShellEvent(kind: .line, target: 0, value: .string("kept"), timeNs: ShellVM.now()))
    vm.bridge.failAllocations.store(1, ordering: .relaxed)
    #expect(try run(vm, "evaluate:", on: "Compiler", [.string("UIEventLoop nextEvent isNil")]) == .bool(true))
    #expect(vm.bridge.failAllocations.load(ordering: .relaxed) == 0)
    #expect(try run(vm, "evaluate:", on: "Compiler", [.string("UIEventLoop nextEvent at: 3")]) == .string("kept"))
}

/// A request's wait on a progress counter the test reads from the target
/// (serving under the JIT, step 0a): the request is sent on a thread of its
/// own with `ceiling` as its timeout; this thread reads `progress` every
/// quarter second and gives up when it stood still for `quiet` seconds,
/// closing the client so the sending thread returns. Answers the reply (nil
/// when the wait failed, with `failure` saying where it stood).
struct WatchedReply {
    var reply: JSONValue?
    var total: Double
    var longestQuiet: Double
    var progress: UInt64
    var failure: String?
}

final class WatchedBox: @unchecked Sendable {
    let lock = NSLock()
    var reply: JSONValue?
    var error: String?
    var done = false
}

func sendWatching(_ s: ProtocolClient, _ kind: String, _ args: [(String, JSONValue)], quiet: Double, ceiling: Double,
                  progress: () -> UInt64) throws -> WatchedReply {
    let box = WatchedBox()
    let ended = DispatchSemaphore(value: 0)
    let sendArgs = args
    let th = Thread {
        do {
            let r = try s.send(kind, sendArgs, timeout: ceiling)
            box.lock.lock(); box.reply = r; box.done = true; box.lock.unlock()
        } catch {
            box.lock.lock(); box.error = "\(error)"; box.done = true; box.lock.unlock()
        }
        ended.signal()
    }
    th.name = "kajo-test-watched-send"
    let t0 = Date()
    th.start()
    var last = progress(), lastChange = t0, longest = 0.0, failure: String? = nil
    while ended.wait(timeout: .now() + 0.25) == .timedOut {
        let now = Date(), p = progress()
        if p != last {
            longest = max(longest, now.timeIntervalSince(lastChange))
            last = p
            lastChange = now
        }
        if now.timeIntervalSince(lastChange) >= quiet {
            failure = "no reply to \(kind) and the progress counter still for \(quiet) s (at \(last), \(f1(now.timeIntervalSince(t0))) s in)"
            s.close()
            _ = ended.wait(timeout: .now() + 60)
            break
        }
    }
    let now = Date()
    longest = max(longest, now.timeIntervalSince(lastChange))
    box.lock.lock(); defer { box.lock.unlock() }
    if failure == nil, box.reply == nil { failure = box.error ?? "the sending thread ended with no reply" }
    return WatchedReply(reply: failure == nil ? box.reply : nil, total: now.timeIntervalSince(t0), longestQuiet: longest,
                        progress: last, failure: failure)
}

/// `x` with one decimal.
func f1(_ x: Double) -> String { String(format: "%.1f", x) }
