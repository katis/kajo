#if canImport(Darwin)
import Darwin
#endif
import Foundation; import KajoVM
// Module 9b: a headless development target (`kajo run <image> --protocol
// <socket>`): the image in a `ShellVM` with no views, its protocol Process
// started (`DevProtocol start`), the transport on the socket, and the main
// worker turned on the calling thread until `stop`. The token is printed by
// the caller; nothing here writes it anywhere.

public final class DevTarget: @unchecked Sendable {
    public let vm: ShellVM
    public let server: ProtocolServer
    /// Module 9d: the Bonjour advertisement of a TCP target.
    public private(set) var advertiser: BonjourAdvertiser?
    private let wake = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var stopping = false

    public struct Failure: Error, CustomStringConvertible {
        public let description: String
    }

    /// Open the image and the socket and start serving. `onLine` sees every
    /// line the kernel emits (replies and events) before the transport
    /// routes it (kajo run prints the transcript and the stops).
    public convenience init(image: [UInt8], options: Headless.Options = Headless.Options(), socket path: String,
                            token: String = ProtocolServer.makeToken(), onLine: (@Sendable ([UInt8]) -> Void)? = nil) throws {
        try self.init(image: image, options: options, listen: .unix(path), token: token, onLine: onLine)
    }

    /// Where a target listens (module 9d): a Unix socket, or TCP on a port
    /// (0: any) on every interface, advertised with Bonjour under `name`
    /// (nil: this machine's), or on loopback only and advertised there.
    public enum Listen: Sendable {
        case unix(String)
        case tcp(port: Int, loopbackOnly: Bool, advertise: Bool, name: String?)
    }

    public init(image: [UInt8], options: Headless.Options = Headless.Options(), listen: Listen,
                token: String = ProtocolServer.makeToken(), onLine: (@Sendable ([UInt8]) -> Void)? = nil) throws {
        if Headless.isReleaseImage(image) == true { throw Failure(description: "a release image serves no development protocol") }
        let box = ServerBox()
        let w = wake
        // A serving target is a host a debugger can still come to: an
        // unhandled error stops its Process (the development answers).
        var options = options
        options.stopsForDebugger = true
        var callbacks = ShellCallbacks()
        // KAJO_BROKEN_TARGET_WAIT (by hand; the Mac apps' module, step 0c):
        // `nowake` drops the wake a ready main-affine Process sends, `timed`
        // puts the 20 ms bound back. Read once, here.
        let broken = ProcessInfo.processInfo.environment["KAJO_BROKEN_TARGET_WAIT"]
        brokenTimedWait = broken == "timed"
        if broken == "nowake" { callbacks.wakeMain = {} } else { callbacks.wakeMain = { w.signal() } }
        callbacks.events = { line in
            onLine?(line)
            box.server?.deliver(line)
        }
        do {
            vm = try ShellVM(image: image, options: options, callbacks: callbacks)
        } catch {
            throw Failure(description: "\(error)")
        }
        // Serving under the JIT (docs/modules/jit-serving.md): the engine is
        // the host's fact, said to the image before it serves (primitive
        // 172, `session.open`'s `engine`).
        vm.engine = options.engine
        let shell = vm
        do {
            switch listen {
            case .unix(let path):
                server = try ProtocolServer(path: path, token: token) { conn, json in shell.postRequest(connection: conn, json: json) }
            case .tcp(let port, let loopbackOnly, _, _):
                server = try ProtocolServer(tcpPort: port, loopbackOnly: loopbackOnly, token: token) { conn, json in shell.postRequest(connection: conn, json: json) }
            }
        } catch {
            vm.close()
            throw Failure(description: "\(error)")
        }
        box.server = server
        vm.openProtocol()
        vm.start()
        guard let p = vm.spawn("start", receiver: "DevProtocol") else {
            server.stop()
            vm.close()
            throw Failure(description: "the image has no DevProtocol (build it from this kernel)")
        }
        vm.waitUntilTerminated(p)
        let started = vm.result(of: p)
        vm.release(p)
        guard started == .bool(true) else {
            server.stop()
            vm.close()
            throw Failure(description: "DevProtocol start answered \(started.map { "\($0)" } ?? "nothing")")
        }
        server.start()
        if case .tcp(_, let loopbackOnly, true, let name) = listen, let port = server.port {
            advertiser = try? BonjourAdvertiser(name: name, port: port, txt: [("image", "kajo-run"), ("protocol", "1"), ("kernel", KajoVM.version)],
                                                loopbackOnly: loopbackOnly) { _, _ in }
        }
    }

    /// Turn the main worker until `stop` (main-affine Processes, a stopped
    /// one included, get turns).
    ///
    /// The Mac apps' module, step 0c: the wait between turns is untimed.
    /// A turn is needed for one of these reasons, and each signals `wake`:
    /// a main-affine Process became ready on another thread, a spawn from
    /// the host, a Semaphore signalled from outside or a Delay of a main
    /// Process included (the VM's `wakeMain` hook: `makeReadyLocked`
    /// answers true for a main-affine Process and `wake` calls the hook
    /// from any worker but the main one; an external signal with no
    /// background worker calls it from `pushExternal`); `stop()`; and work
    /// left by the last turn (a turn that ran a slice or was preempted
    /// leaves the queue unread, so the loop turns again before it waits;
    /// only a turn that found no main-affine Process ready waits). A
    /// headless target has no frame account and no stuck check, so nothing
    /// is due on a clock. Before, the wait was bounded at 20 ms, and an
    /// idle serving `kajo` woke about 37 times a second.
    public func run() {
        while true {
            lock.lock()
            let s = stopping
            lock.unlock()
            if s { break }
            let t = vm.runTurn(budgetNs: 4_000_000)
            lock.lock()
            counts.turns += 1
            let idle = t.slices == 0 && !t.preempted
            if idle { counts.emptyTurns += 1 }
            if idle && !stopping { counts.waits += 1 }
            let wait = idle && !stopping
            lock.unlock()
            if wait {
                if brokenTimedWait { _ = wake.wait(timeout: .now() + .milliseconds(20)) } else { wake.wait() }
            }
        }
    }

    /// The broken variant `timed` (KAJO_BROKEN_TARGET_WAIT=timed): the
    /// start's 20 ms bound on the wait.
    private let brokenTimedWait: Bool

    /// What `run` did (the Mac apps' module, step 0c): turns, the turns
    /// that found no main-affine Process ready, and the untimed waits it
    /// entered after them.
    public struct RunCounts: Sendable, Equatable {
        public var turns = 0
        public var emptyTurns = 0
        public var waits = 0
    }
    private var counts = RunCounts()
    public var runCounts: RunCounts {
        lock.lock()
        defer { lock.unlock() }
        return counts
    }

    /// From any thread: `run` returns.
    public func stop() {
        lock.lock()
        stopping = true
        lock.unlock()
        wake.signal()
    }

    /// Close the socket and the VM (after `run` returned, or instead of it):
    /// the VM is freed at once (docs/modules/shell-close.md), and the
    /// answer says what was left undelivered. Idempotent.
    @discardableResult
    public func close() -> ShellCloseReport {
        advertiser?.stop()
        server.stop()
        return vm.close()
    }
}

final class ServerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var s: ProtocolServer?
    var server: ProtocolServer? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return s
        }
        set {
            lock.lock()
            s = newValue
            lock.unlock()
        }
    }
}
