import Foundation
@testable import KajoDev
@testable import KajoVM
import Testing

// Calling C from apps, part 3, step 0b (docs/modules/ffi-apps.md): an image
// saved while a serving target ran requests, served again. The new host
// numbers its connections from 1 as the old one did, so a request Process
// that went on in the resumed image could answer a new client with an old
// client's reply. A reply goes out only for the registration its request
// came under, and the resumed image ends the requests it was saved with.
//
// The old client is connection 2 and its held request has id 2; the new
// client is made connection 2 too. A reply for an id nobody waits for is
// counted by the client (`lateReplies`).

private func requestDirectory(_ tag: String) -> String {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-resumedrequest-\(tag)-\(getpid())-\(UInt32.random(in: 0...UInt32.max))").path
    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
    return URL(fileURLWithPath: d).resolvingSymlinksInPath().path
}

/// Poll `done` at most `bound` seconds (progress of another thread or
/// Process that must come); a wait that runs out says so.
private func waitUntil(_ what: String, bound: Double = 120, _ done: () throws -> Bool) rethrows -> Bool {
    let t0 = Date()
    while Date().timeIntervalSince(t0) < bound {
        if try done() {
            printMargin("resumedRequest.\(what)", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
            return true
        }
        usleep(2000)
    }
    printMargin("resumedRequest.\(what)", .deadline, value: Date().timeIntervalSince(t0), bound: bound)
    print("resumed-request: gave up waiting for \(what)")
    return false
}

/// `source` in a Process of its own, not through the protocol: its value.
private func outside(_ t: RunningTarget, _ source: String, _ what: String) -> ShellValue? {
    let vm = t.target.vm
    guard let p = vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(source)], main: false) else { return nil }
    defer { vm.release(p) }
    guard waitUntil(what, { vm.state(of: p) == .terminated }) else { return nil }
    return vm.result(of: p)
}

/// What a call on a thread of its own answered.
private final class Answer: @unchecked Sendable {
    private let lock = NSLock()
    private var got: Result<JSONValue, any Error>?
    var value: Result<JSONValue, any Error>? {
        lock.lock()
        defer { lock.unlock() }
        return got
    }
    init(_ body: @escaping @Sendable () throws -> JSONValue) {
        let t = Thread { [self] in
            let r = Result { try body() }
            lock.lock()
            got = r
            lock.unlock()
        }
        t.start()
    }
    var text: String? { if case .success(let v)? = value { return v["value"]?.string }; return nil }
}

/// The class the scenarios meet in. `Box`: 1 the Semaphore the held request
/// waits on, 2 the one the hook waits on (nil: it does not wait), 3 the held
/// request's Process, 4 what its ensure: block left, 5 a mark.
private func defineProbe(_ s: ProtocolClient) throws {
    _ = try s.request("class.define", [("name", .string("ResumedRequestProbe")), ("superclass", .string("Object")),
                                       ("classVariables", .string("Box"))])
    let methods = [
        "box\n\t^ Box",
        "fresh\n\tBox := Array new: 6.\n\tBox at: 1 put: Semaphore new.\n\t^ true",
        // Told before DevProtocol: what runs until the gate opens runs in the
        // resumed image before the protocol's own hook.
        "resumeAfterSnapshot\n\t(Box at: 2) ifNotNil: [:gate | gate wait]",
        "tellMeFirst\n\tSmalltalk leaveResumeList: DevProtocol.\n\tSmalltalk joinResumeList: self.\n\tSmalltalk joinResumeList: DevProtocol.\n\t^ true",
        "hold\n\tBox at: 3 put: ProcessorScheduler activeProcess.\n\t[(Box at: 1) wait] ensure: [Box at: 4 put: 'unwound'].\n\t^ 'the old answer'",
        "letGo\n\t| p |\n\tp := Box at: 3.\n\t(Box at: 1) signal.\n\t[p isTerminated] whileFalse: [(Delay forMilliseconds: 1) wait].\n\t^ true",
    ]
    for m in methods {
        _ = try s.request("method.compile", [("className", .string("ResumedRequestProbe")), ("source", .string(m)),
                                             ("side", .string("class")), ("category", .string("scenarios"))])
    }
    _ = try s.eval("ResumedRequestProbe fresh")
}

private func savedFile(_ path: String) -> [UInt8]? {
    var bytes: [UInt8]?
    _ = waitUntil("file") {
        guard let b = FileManager.default.contents(atPath: path), !b.isEmpty else { return false }
        bytes = [UInt8](b)
        return true
    }
    return bytes
}

/// A target in which connection 2's request 2 waits in `hold`, saved there.
/// On the saving side the request is let go and answered: the reply path
/// works there.
private func imageWithAHeldRequest(_ tag: String, gated: Bool) throws -> [UInt8] {
    let d = requestDirectory(tag)
    defer { try? FileManager.default.removeItem(atPath: d) }
    let t = try RunningTarget { $0.saves = ImageFolder(d) }
    defer { t.close() }
    let s = try t.session()
    defer { s.close() }
    try defineProbe(s)
    if gated { _ = try s.eval("ResumedRequestProbe tellMeFirst. ResumedRequestProbe box at: 2 put: Semaphore new. true") }
    let old = try t.session("agent:old")
    defer { old.close() }
    let held = Answer { try old.eval("ResumedRequestProbe hold") }
    #expect(try waitUntil("held", { try s.eval("(ResumedRequestProbe box at: 3) notNil and: [(ResumedRequestProbe box at: 3) state == #waiting]")["value"] == .string("true") }))
    _ = try s.eval("[Smalltalk snapshot: 'held.img'] fork. true")
    let image = try #require(savedFile(d + "/held.img"))
    _ = try s.eval("ResumedRequestProbe letGo")
    #expect(waitUntil("oldAnswer") { held.value != nil })
    #expect(held.text == "'the old answer'", "the saving side: \(String(describing: held.value))")
    return image
}

/// Two connections of a served image, the second one connection 2, both
/// accepted and no session open.
private func twoConnections(_ t: RunningTarget) throws -> (ProtocolClient, ProtocolClient) {
    let one = try ProtocolClient(path: t.path)
    #expect(waitUntil("firstAccepted") { t.target.server.acceptedCount == 1 })
    let two = try ProtocolClient(path: t.path)
    #expect(waitUntil("secondAccepted") { t.target.server.acceptedCount == 2 })
    return (one, two)
}

extension MainThreadSuites {
@Suite(.serialized) struct ResumedRequestTests {
    /// The held request answers before the resumed image told its protocol
    /// of the new host: the hook stands at the gate, the new client on the
    /// old one's connection number waits for its session, and the old
    /// Process is let go and runs to its end.
    @Test func anOldRequestsReplyBeforeTheHookReachesNoNewClient() throws {
        let late = try replyBeforeTheHook()
        #expect(late == 0, "the new client was sent \(late) of the old client's replies")
    }

    private func replyBeforeTheHook(_ configure: (RunningTarget) -> Void = { _ in }) throws -> Int {
        let image = try imageWithAHeldRequest("gate", gated: true)
        let t = try RunningTarget(image)
        defer { t.close() }
        configure(t)
        let (one, two) = try twoConnections(t)
        defer { one.close(); two.close() }
        let token = t.target.server.token
        let opened = Answer { try two.open(token: token, client: "agent:new", package: "Sample", timeout: 300) }
        #expect(waitUntil("openQueued") { t.target.vm.queuedRequests == 1 })
        // The old Process runs to its end; its reply, if one went out, was
        // handed to the transport before this answers.
        #expect(outside(t, "ResumedRequestProbe letGo", "letGo") == .bool(true))
        #expect(opened.value == nil, "the session opened before the hook ran: the order is not the test's")
        _ = outside(t, "(ResumedRequestProbe box at: 2) signal. true", "gateOpened")
        #expect(waitUntil("opened") { opened.value != nil })
        if case .failure(let e)? = opened.value { Issue.record("session.open: \(e)") }
        let v = try two.eval("3 + 4")
        print("resumed-request before the hook: late=\(two.lateReplies) eval=\(v)")
        #expect(v["value"] == .string("7"), "\(v)")
        return two.lateReplies
    }

    /// The resumed image ends the held request: its Process unwinds (its
    /// ensure: block ran) and is terminated once the list was told, and the
    /// new client on its connection hears nothing of it.
    @Test func aResumedImageEndsTheRequestItWasSavedWith() throws {
        let image = try imageWithAHeldRequest("ended", gated: false)
        let t = try RunningTarget(image)
        defer { t.close() }
        let (one, two) = try twoConnections(t)
        defer { one.close(); two.close() }
        try two.open(token: t.target.server.token, client: "agent:new", package: "Sample", timeout: 300)
        #expect(outside(t, "(Smalltalk waitUntilResumed: 0) > 0", "resumed") == .bool(true))
        let state = try two.eval("(ResumedRequestProbe box at: 3) state")["value"]?.string
        let left = try two.eval("ResumedRequestProbe box at: 4")["value"]?.string
        print("resumed-request ended: state=\(state ?? "nil") left=\(left ?? "nil") late=\(two.lateReplies)")
        #expect(state == "#terminated" && left == "'unwound'", "the held request's Process: \(state ?? "nil"), its ensure: block: \(left ?? "nil")")
        #expect(two.lateReplies == 0)
    }

    /// A request that saves the image goes on in the resumed one (it tells
    /// the resume list) and answers nobody there.
    @Test func aRequestThatSavesGoesOnAndAnswersNobody() throws {
        let d = requestDirectory("own")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let t = try RunningTarget { $0.saves = ImageFolder(d) }
        let s = try t.session()
        try defineProbe(s)
        let old = try t.session("agent:old")
        let a = try old.eval("(Smalltalk snapshot: 'own.img') ifTrue: [ResumedRequestProbe box at: 5 put: 'went on']. 'saved'")
        #expect(a["value"] == .string("'saved'"))
        let image = savedFile(d + "/own.img")
        old.close()
        s.close()
        t.close()
        let t2 = try RunningTarget(try #require(image))
        defer { t2.close() }
        let (one, two) = try twoConnections(t2)
        defer { one.close(); two.close() }
        try two.open(token: t2.target.server.token, client: "agent:new", package: "Sample", timeout: 300)
        #expect(try waitUntil("wentOn", { try two.eval("ResumedRequestProbe box at: 5")["value"] == .string("'went on'") }))
        #expect(two.lateReplies == 0)
    }

    /// The image is saved while the protocol Process itself stands inside a
    /// request it took (its lock is held by the saving Process): the
    /// resumed image does not go on with that request for the new client.
    @Test func aRequestTheProtocolProcessWasTakingIsNotAnsweredToANewClient() throws {
        let d = requestDirectory("taking")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let t = try RunningTarget { $0.saves = ImageFolder(d) }
        let s = try t.session()
        try defineProbe(s)
        _ = try s.eval("ResumedRequestProbe tellMeFirst. ResumedRequestProbe box at: 2 put: Semaphore new. true")
        let old = try t.session("agent:old")
        func taken() -> UInt64 { t.target.vm.counters.first { $0.name == "protocolRequests" }?.value ?? 0 }
        _ = try s.eval("""
        | p |
        p := ProcessorScheduler primAllProcesses detect: [:x | x notNil and: [DevProtocol isProtocolProcess: x]].
        [(ResumedRequestProbe box at: 1) wait.
        DevProtocol critical: [
            ResumedRequestProbe box at: 5 put: 'locked'.
            (ResumedRequestProbe box at: 1) wait.
            [p state == #waiting] whileFalse: [(Delay forMilliseconds: 1) wait].
            Smalltalk snapshot: 'taking.img']] fork.
        true
        """)
        // The lock is taken once this request was answered (its own reply
        // needs it), and before the old client's is sent.
        #expect(outside(t, "(ResumedRequestProbe box at: 1) signal. [(ResumedRequestProbe box at: 5) isNil] whileTrue: [(Delay forMilliseconds: 1) wait]. true", "locked") == .bool(true))
        let before = taken()
        let held = Answer { try old.eval("6 * 7") }
        #expect(waitUntil("taken") { taken() == before + 1 })
        _ = outside(t, "(ResumedRequestProbe box at: 1) signal. true", "go")
        let image = savedFile(d + "/taking.img")
        #expect(waitUntil("answered") { held.value != nil })
        #expect(held.text == "42", "the saving side: \(String(describing: held.value))")
        old.close()
        s.close()
        t.close()
        let t2 = try RunningTarget(try #require(image))
        defer { t2.close() }
        let (one, two) = try twoConnections(t2)
        defer { one.close(); two.close() }
        // The new client waits for its session on the old one's connection
        // number when the hook runs and the lock is let go.
        let token = t2.target.server.token
        let opened = Answer { try two.open(token: token, client: "agent:new", package: "Sample", timeout: 300) }
        #expect(waitUntil("openQueued") { t2.target.vm.queuedRequests == 1 })
        _ = outside(t2, "(ResumedRequestProbe box at: 2) signal. true", "gateOpened")
        #expect(waitUntil("opened") { opened.value != nil })
        if case .failure(let e)? = opened.value { Issue.record("session.open: \(e)") }
        let v = try two.eval("3 + 4")
        print("resumed-request taking: late=\(two.lateReplies) eval=\(v)")
        #expect(two.lateReplies == 0, "the new client was sent the answer to a request the old image was taking")
        #expect(v["value"] == .string("7"))
    }

    /// The host's start can run before the resumed image tells its list (an
    /// image saved while it did not serve): the hook then finds this
    /// host's own serving, and its sessions stay.
    @Test func theHookLeavesAServingOfThisHostAlone() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        defer { s.close() }
        #expect(outside(t, "DevProtocol resumeAfterSnapshot. true", "toldLate") == .bool(true))
        let v = try s.send("evaluate", [("source", .string("3 + 4"))])
        #expect(v["ok"] == .bool(true), "\(v)")
    }

    /// The rule's broken variant (`ShellBridge.anyRegistrationPasses`): a
    /// reply is sent on whatever registration it names, and the old
    /// request's reaches the new client.
    @Test func withAnyRegistrationTheOldReplyReachesTheNewClient() throws {
        let late = try replyBeforeTheHook { $0.target.vm.bridge.anyRegistrationPasses.store(true, ordering: .relaxed) }
        #expect(late == 1, "the broken variant sent \(late) old replies")
    }

    /// A request whose Process stands at an error was answered when it
    /// stopped; the resumed image keeps the stop for the debugger.
    @Test func aStoppedRequestStaysStopped() throws {
        let d = requestDirectory("stopped")
        defer { try? FileManager.default.removeItem(atPath: d) }
        let t = try RunningTarget { $0.saves = ImageFolder(d) }
        let s = try t.session()
        let (p, _) = try s.stopIn("nil noSuchMessageAtAll")
        _ = try s.eval("[Smalltalk snapshot: 'stopped.img'] fork. true")
        let image = savedFile(d + "/stopped.img")
        s.close()
        t.close()
        let t2 = try RunningTarget(try #require(image))
        defer { t2.close() }
        let s2 = try t2.session()
        defer { s2.close() }
        #expect(outside(t2, "(Smalltalk waitUntilResumed: 0) > 0", "resumed") == .bool(true))
        let list = try s2.request("process.list").array ?? []
        #expect(list.contains { $0["process"] == p && $0["stopped"] == .string("error") }, "\(list)")
    }
}
}  // extension MainThreadSuites
