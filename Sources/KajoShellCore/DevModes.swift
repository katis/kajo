import Darwin
import Dispatch
import Foundation
import KajoDev
import KajoApp
import KajoAppDevelopment
import KajoVM

// Module 9c (docs/modules/developer-ui.md): the developer UI in the macOS
// shell. `mode=dev` opens the tools on a development image that serves its
// own protocol (the local target); `mode=devsession` runs the scripted
// session or the typing measurement on the display and prints one result
// line. Both are binding code: the tools are the image's (`DevTools`,
// `DevSessionBench`), the shell owns the sockets, the display link and the
// key events it synthesizes for the measurement.

/// The socket a development image serves on (the temporary directory: the
/// path must fit `sun_path`).
func devSocketPath(_ options: LaunchOptions) -> String {
    options.string("protocol", FileManager.default.temporaryDirectory.appendingPathComponent("kajo-dev-\(getpid()).sock").path)
}

/// `mode=dev [image=path] [protocol=socket] [project=dir] [workers=N]
/// [heap=MiB]`: the development image (the bundled `dev.img` by default)
/// serving the protocol, and its tools opened on it: Kajo develops Kajo.
/// With `project=`, the files of every change the tools make to the local
/// target are written there (`just tools` passes the repository's
/// `tools/`): the host sets it in its client transport before the tools
/// open, and the image never names a directory (the project directory,
/// docs/modules/project-directory.md). Runs until the app quits.
/// The Mac apps under the hot JIT (docs/modules/mac-apps-jit.md): `jit=`
/// names the engine (with none, `hotByDefault`: the hot JIT on the Mac
/// since the rule's fourth reading); `quit=1` or `quit-after-ms=<n>` end it.
@MainActor public final class DevMode {
    let options: LaunchOptions
    let platform: ShellPlatform
    var runtime: ShellRuntime?
    var server: ProtocolServer?
    /// The Kajo app's remembered project directories (the product mode
    /// sets it before `start`); the scripted modes remember nothing.
    var projectMemory: ProjectMemory?

    let pairing: PairingPresenter?

    public init(_ options: LaunchOptions, platform: ShellPlatform, pairing: PairingPresenter? = nil) {
        self.pairing = pairing
        self.options = options
        self.platform = platform
    }

    /// Whether the Kajo app and `mode=dev` take the hot JIT when no `jit=`
    /// is given. Part A's rule (docs/modules/mac-apps-jit.md, decision 108)
    /// and its second run (decision 109) read no; its third run read NO on
    /// one row that could not run in any engine (decision 112), and the
    /// fourth reading, under the rule's addendum
    /// (`~/kajo-scratch/typing-idle/default/rule-addendum.txt`, typing
    /// beside the storm without the wait, guarded by each key's core kind),
    /// read YES (docs/modules/typing-idle.md, "The default's rule, fourth
    /// reading"). So on the Mac the developer UI runs the hot JIT by
    /// default; `jit=off` names the interpreter, and a default that cannot
    /// compile falls back with its line. The iOS shell carries no compiler,
    /// so its default stays the interpreter. The measuring modes name their
    /// engine and are not changed by this.
    #if os(macOS)
    public static let hotByDefault = true
    #else
    public static let hotByDefault = false
    #endif

    /// Where an image may be saved (docs/modules/image-save-path.md): the
    /// iOS shell's own modes (the developer UI, the demo) save into its
    /// container's `Library/Application Support/Images`; on the Mac the
    /// Kajo app's product mode passes its folder as `saves=`, and any other
    /// launch gives none unless `saves=` names one.
    nonisolated static var saveHost: SaveHost {
        #if os(iOS)
        return .iosApp
        #else
        return .measuring
        #endif
    }

    public func start(resources: ShellResources = .main) {
        var o = Headless.Options()
        o.workers = options.int("workers", 2)
        o.heapMiB = options.int("heap", 512)
        // The developer UI serves its own protocol: errors stop for the
        // debugger from before the image resumes (the development answers).
        o.stopsForDebugger = true
        // The developer UI runs for days: the collectors' logs keep the last
        // records only (their sums cover the whole run).
        o.logCapacity = options.int("logs", Headless.Options.appLogCapacity)
        do {
            // The Mac apps under the hot JIT (docs/modules/mac-apps-jit.md):
            // the developer UI's default engine is `hotByDefault`'s (the
            // hot JIT on the Mac, by the rule's fourth reading); `jit=`
            // names another.
            let rt = try makeShellRuntime(imagePath: options.string("image", resources.devImage), options: o, platform: platform,
                                       events: devTranscriptSink(), pairing: pairing, launch: options,
                                       hotByDefault: DevMode.hotByDefault, saveHost: DevMode.saveHost)
            runtime = rt
            rt.clientHost?.readTargetsFile()
            rt.start()
            rt.ticking = false
            guard let s = try rt.serveProtocol(socket: devSocketPath(options)) else {
                platform.showStatus("dev: the image serves no protocol (a release image?)")
                return
            }
            server = s
            if let h = rt.clientHost {
                for l in setHostProjects(h, target: "local", directory: options["project"], memory: projectMemory) { Output.shared.emit(l) }
            }
            guard let p = rt.vm.spawn("openLocal:", receiver: "DevTools", arguments: [.string(s.path)], main: true, priority: 2) else {
                platform.showStatus("dev: the image has no DevTools (build it with --with tools)")
                return
            }
            let end = ShellVM.now() + 10_000_000_000
            while rt.vm.state(of: p) != .terminated && ShellVM.now() < end { rt.turn(.wake) }
            rt.vm.release(p)
            LaunchTrace.step("tools-opened")
            // The first frame after the tools' window (kajo-launch-report).
            LaunchReport.armShell(build: options["product"] == "1" ? "product" : "dev", runtime: rt)
            platform.showStatus("dev: protocol \(s.path) token \(s.token)")
            // What `session.open` answers a client of this image for its
            // engine (primitive 172 through `DevProtocol hostEngine`).
            var sessionEngine = "-"
            if let q = rt.vm.spawn("hostEngine", receiver: "DevProtocol") {
                let end = ShellVM.now() + 10_000_000_000
                while rt.vm.state(of: q) != .terminated && ShellVM.now() < end { rt.turn(.wake) }
                if case .string(let e)? = rt.vm.result(of: q) { sessionEngine = e }
                rt.vm.release(q)
            }
            Output.shared.emit(resultLine("dev", options, "opened=1 protocol=\(s.path) session_engine=\(sessionEngine)"))
            // The Mac apps under the hot JIT: `quit=1` (the gates' check of
            // the default, and the quits while compiling) ends the app once
            // the tools are open and the line is out; `quit-after-ms=<n>`
            // after n ms of running.
            if options["quit"] == "1" { finish(0) }
            if let ms = options["quit-after-ms"].flatMap({ Int($0) }) {
                // The line at the quit says where the compile thread stood.
                let o = options
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(ms)) {
                    Output.shared.emit(resultLine("dev", o, "quitting=1"))
                    finish(0)
                }
            }
        } catch {
            platform.showStatus("dev: \(error)")
        }
    }
}

/// The project directory (docs/modules/project-directory.md, part 2): a
/// host's launch argument for `target` (`project=`) and, in the product
/// mode, the remembered directories, set in its client transport through
/// the one setter; the lines say what was set or refused, for the console.
public func setHostProjects(_ host: ClientHost, target: String, directory: String?, memory: ProjectMemory?) -> [String] {
    var lines: [String] = []
    if let directory {
        switch host.setProject(directory, for: target) {
        case .success(let d): lines.append("project target=\(target) dir=\(d)")
        case .failure(let why): lines.append("project=refused target=\(target) why=\(why.description.replacingOccurrences(of: " ", with: "_"))")
        }
    }
    if let memory { lines += host.useProjectMemory(memory) }
    return lines
}

/// Transcript lines to the results (the console) as they come.
nonisolated func devTranscriptSink() -> @Sendable ([UInt8]) -> Void {
    { bytes in
        guard let t = transcriptText(ofLine: bytes) else { return }
        Output.shared.emit("transcript: " + t)
    }
}

/// `mode=devsession [classes=2000|0] [load=storm|none] [typing=N] [rate=20]
/// [workers=N] [timeout=180]`: the scripted session (`DevSessionBench
/// start:package:`) on the development image with 2000 classes (classes=0:
/// the plain one), or with `typing=N` the typing measurement: N keys typed
/// into a browser's source pane at `rate` per second, each timed from the
/// key event to the first time the text view draws after the image coloured
/// the change. With `load=storm` the image runs 9a's storm scenario on its
/// background workers meanwhile. The frames are the display link's across
/// the whole session; one result line at the end.
///
/// The discoverability follow-up: `session=instances` (local target only)
/// runs `DevSessionBench startInstances:` instead of the session; the
/// pointersTo: follow-up's `session=pointers` runs `startPointers:`.
///
/// Module 9d: `target=<name|address> [targets=<file>] [project=<dir>]
/// [package=Kernel]` runs the session against another target (the phone)
/// instead of the image's own socket: the client transport reads the
/// targets file (the token stays in it) and browses Bonjour; the image
/// does not serve. `project=` is the target's project directory, set in
/// the host's transport (the project directory, 2026-11-11). The session's dropped link is the shell's: the bench's
/// transcript line `devsession: drop` closes every client socket as a
/// link that died would.
@MainActor public final class DevSessionMode {
    let options: LaunchOptions
    let platform: ShellPlatform
    var runtime: ShellRuntime!
    var server: ProtocolServer?
    let typing: Int
    let rate: Int
    let load: String
    let target: String?
    let hostBox = HostBox()
    var frameTimes: [Double] = []
    var startTs = 0.0
    var finished = false
    var maxTurnNs: UInt64 = 0
    var maxTurn: ShellTurn?
    var longTurns = 0
    var turns = 0
    var preempted = 0
    var viewCalls = 0
    /// The Mac apps under the hot JIT, step 2: the main thread's time in
    /// turns over the session (its busy fraction) and the process's usage.
    var turnNsTotal: UInt64 = 0
    var usage0 = ProcessUsage()
    /// The hot JIT's set-up, step 2b (docs/modules/jit-setup.md): what tells
    /// a stop from a flush from a compile in the session. The compile
    /// thread's and the workers' counters at the window's start (nil
    /// interpreted), and each turn's end and length (for each named step's
    /// own longest turn), read at the window's ends only.
    var jit0: ShellJitWindow?
    var turnEnds: [(endNs: UInt64, ns: UInt64)] = []
    var viewNs: [String: (n: Int, total: UInt64, max: UInt64)] = [:]

    // typing
    var typeHandle = 0
    var typed = 0
    var typeTimer: DispatchSourceTimer?
    var pending: [(t0: UInt64, coloured: Bool)] = []
    var typingLatencies: [Double] = []
    var colourLatencies: [Double] = []
    var typingStart = 0.0
    var typingEnd = 0.0
    /// Typing on an idle Mac, part 1 (docs/modules/typing-idle.md): each
    /// key's record and the window's gap lines (KeyRecorder), written after
    /// the window to a file beside the row; `keyrecords=0` turns it off.
    var keyRecorder: KeyRecorder?

    let pairing: PairingPresenter?

    public init(_ options: LaunchOptions, platform: ShellPlatform, pairing: PairingPresenter? = nil) {
        self.pairing = pairing
        self.options = options
        self.platform = platform
        typing = options.int("typing", 0)
        rate = max(1, options.int("rate", 20))
        load = options.string("load", "none")
        target = options["target"]
    }

    public func start(resources: ShellResources = .main) {
        // Typing on an idle Mac, step 0a: a measuring mode holds an
        // activity against App Nap from its start (MeasurementActivity).
        MeasurementActivity.hold()
        var o = Headless.Options()
        o.workers = options.int("workers", 5)
        o.heapMiB = options.int("heap", 1024)
        // A developer's session (the development answers: a host a
        // debugger can come to).
        o.stopsForDebugger = true
        o.nurseryKB = options.int("nursery", 4096)
        let classes = options.int("classes", 2000)
        let image = options.string("image", classes > 0 ? resources.dev2000Image : resources.devImage)
        do {
            runtime = try makeShellRuntime(imagePath: image, options: o, platform: platform, events: sessionSink(), pairing: pairing,
                                           launch: options)
        } catch {
            Output.shared.emit(resultLine("devsession", options, "FAILED=1 error=\("\(error)".replacingOccurrences(of: " ", with: "_"))"))
            finish(2)
        }
        runtime.start()
        if let h = runtime.clientHost { hostBox.set(h) }
        if target == nil {
            do { server = try runtime.serveProtocol(socket: devSocketPath(options)) } catch {}
            guard server != nil else {
                Output.shared.emit(resultLine("devsession", options, "FAILED=1 error=protocol"))
                finish(2)
            }
        } else {
            runtime.clientHost?.readTargetsFile(options.string("targets", NSHomeDirectory() + "/.kajo/targets"))
            runtime.clientHost?.startBrowsing()
        }
        // The project directory: `project=` is the session's target's,
        // set in the host's transport; the bench names none.
        if let h = runtime.clientHost {
            for l in setHostProjects(h, target: target ?? "local", directory: options["project"], memory: nil) { Output.shared.emit(l) }
        }
        runtime.onTurn = { [unowned self] t, kind in
            self.turns += 1
            if !self.finished && self.startTs > 0 {
                let end = ShellVM.now()
                self.turnNsTotal &+= t.ns
                self.turnEnds.append((end, t.ns))
                self.keyRecorder?.turn(t, kind, end: end)
            }
            if t.preempted { self.preempted += 1 }
            if t.ns > self.maxTurnNs { self.maxTurnNs = t.ns; self.maxTurn = t }
            if t.ns > 8_333_333 { self.longTurns += 1 }
        }
        runtime.onView = { [unowned self] c in self.noteView(c) }
        runtime.onViewDone = { [unowned self] c, ns in
            let key = c.op == "call" ? (c.arguments.first?.string ?? "call") : c.op == "create" ? "create." + (c.arguments.first?.string ?? "") : c.op
            var v = self.viewNs[key] ?? (0, 0, 0)
            v.n += 1
            v.total &+= ns
            v.max = max(v.max, ns)
            self.viewNs[key] = v
        }
        platform.textDrawn = { [unowned self] h in self.drawn(h) }
        if load != "none", let l = runtime.vm.spawn("startLoad:workers:", receiver: "ShellBench", arguments: [.string(load), .int(Int64(o.workers))]) {
            runtime.vm.waitUntilTerminated(l)
            runtime.vm.release(l)
        }
        runtime.ticking = true
        if typing > 0 && options.string("keyrecords", "1") != "0" {
            let vm = runtime.vm, tid = Telemetry.threadID()
            keyRecorder = KeyRecorder(keys: typing, sample: { vm.mainWorkerSample() }, thread: { ThreadCounts.of(tid) })
        }
        jit0 = runtime.vm.jitWindow()
        usage0 = ProcessUsage.now()
        startTs = Double(ShellVM.now()) / 1e9
        platform.startDisplayLink { [unowned self] ts, _ in
            if !self.finished && ts >= self.startTs { self.frameTimes.append(ts) }
            self.runtime.tick(timestamp: ts)
        }
        var selector = "start:package:"
        var args: [ShellValue] = [.string(server?.path ?? "")]
        if typing == 0 { args.append(.string(classes > 0 ? "Generated" : "Tools")) } else { (selector, args) = DevSessionMode.typingCall(options, socket: server?.path ?? "") }
        // The discoverability follow-up: `session=instances` on the local
        // target, the bar's instance checks and a Workspace evaluating
        // `String allInstances: 100000` ten times, each a step whose frames
        // are counted (`steps_ms_missed`).
        if target == nil && typing == 0 && options["session"] == "instances" {
            selector = "startInstances:"
            args = [.string(server?.path ?? "")]
        }
        // The pointersTo: follow-up: `session=pointers` on the local target,
        // the bar's pointer checks, `nil pointerCount` once and a window's
        // `pointersTo: 100000` ten times, each a step whose frames are
        // counted.
        if target == nil && typing == 0 && options["session"] == "pointers" {
            selector = "startPointers:"
            args = [.string(server?.path ?? "")]
        }
        if let target {
            selector = "startRemote:package:"
            args = [.string(target), .string(options.string("package", "Kernel"))]
            // Module 11a: `session=app`: the tools against a running app,
            // one method of its class changed (its source read from the
            // file `source=`) and `probe=` evaluated until it answers
            // `expect=`.
            if options["session"] == "app" {
                let source = options["source"].flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? ""
                selector = "startApp:package:class:selector:source:probe:expect:"
                args = [.string(target), .string(options.string("package", "Sample")), .string(options.string("appclass", "SampleApp")),
                        .string(options.string("selector", "pressed")), .string(source), .string(options.string("probe", "")),
                        .string(options.string("expect", ""))]
            }
        }
        guard let p = runtime.vm.spawn(selector, receiver: "DevSessionBench", arguments: args, main: true, priority: 2) else {
            Output.shared.emit(resultLine("devsession", options, "FAILED=1 error=spawn"))
            finish(2)
        }
        runtime.vm.release(p)
        platform.showStatus("devsession \(options.summary) protocol \(server?.path ?? target ?? "-")")
        let timeout = options.double("timeout", 180)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { MainActor.assumeIsolated { self.end(nil, "timeout") } }
    }

    /// The bench's transcript lines: `devsession: type <handle>` starts the
    /// typing, `devsession: done <json>` ends the session.
    nonisolated func sessionSink() -> @Sendable ([UInt8]) -> Void {
        { bytes in
            guard let t = transcriptText(ofLine: bytes) else { return }
            Output.shared.emit("transcript: " + t)
            if t == "devsession: drop" {
                // The dropped link: every client socket ends now, before
                // the bench's next request (this runs inside its turn).
                self.hostBox.get()?.dropConnections()
            } else if t.hasPrefix("devsession: type ") {
                let h = Int(t.dropFirst("devsession: type ".count).trimmingCharacters(in: .whitespaces)) ?? 0
                DispatchQueue.main.async { MainActor.assumeIsolated { self.startTyping(h) } }
            } else if t.hasPrefix("devsession: done ") {
                let json = String(t.dropFirst("devsession: done ".count))
                DispatchQueue.main.async { MainActor.assumeIsolated { self.end(json, nil) } }
            }
        }
    }

    func noteView(_ c: ViewCall) {
        viewCalls += 1
        if let r = keyRecorder, !finished, startTs > 0 {
            r.view(c.op == "call" ? (c.arguments.first?.string ?? "call") : c.op, at: ShellVM.now())
        }
        guard c.handle == typeHandle, typeHandle != 0, c.op == "call", c.arguments.first == .string("setStyles") else { return }
        let now = ShellVM.now()
        for i in pending.indices where !pending[i].coloured {
            pending[i].coloured = true
            colourLatencies.append(Double(now &- pending[i].t0) / 1e6)
        }
        keyRecorder?.coloured(now)
    }

    func drawn(_ h: Int) {
        guard h == typeHandle, !pending.isEmpty else { return }
        let now = ShellVM.now()
        keyRecorder?.drawn(now)
        // Every key whose change the image coloured is on the screen with
        // this draw; one not coloured yet waits for a later one.
        var left: [(t0: UInt64, coloured: Bool)] = []
        for p in pending {
            if p.coloured { typingLatencies.append(Double(now &- p.t0) / 1e6) } else { left.append(p) }
        }
        pending = left
    }

    func startTyping(_ h: Int) {
        guard typeHandle == 0 else { return }
        typeHandle = h
        typingStart = Double(ShellVM.now()) / 1e9
        let keys = Array("abc ")
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now() + 0.5, repeating: .nanoseconds(typingIntervalNs), leeway: .nanoseconds(0))
        t.setEventHandler { [unowned self] in
            MainActor.assumeIsolated {
                if self.typed >= self.typing {
                    self.typeTimer?.cancel()
                    self.typingEnd = Double(ShellVM.now()) / 1e9
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { MainActor.assumeIsolated { self.end(nil, nil) } }
                    return
                }
                // Part 1's record reads its counters before the key's t0.
                self.keyRecorder?.keyStart()
                let t0 = ShellVM.now()
                self.pending.append((t0, false))
                let ok = self.platform.typeKey(self.typeHandle, String(keys[self.typed % keys.count]))
                if !ok { self.pending.removeLast() }
                self.keyRecorder?.keyReturned(typed: ok)
                self.typed += 1
            }
        }
        t.resume()
        typeTimer = t
    }

    /// The bench's typing call. Typing on an idle Mac, part 1 (docs/modules/
    /// typing-idle.md): `typewait=diagnostics` types only once the diagnostics
    /// request the class's selection sent has its reply (the type checker's
    /// first check of the image done; the bench writes `devsession: checked`
    /// first); without it the typing starts as before.
    nonisolated static func typingCall(_ options: LaunchOptions, socket: String) -> (selector: String, arguments: [ShellValue]) {
        if options["typewait"] == "diagnostics" { return ("startTyping:afterDiagnostics:", [.string(socket), .bool(true)]) }
        return ("startTyping:", [.string(socket)])
    }

    /// The typing timer's interval: `1e9 / rate` ns (50 ms at the default
    /// rate=20), or `typing-interval-us=<n>` (the hot JIT's set-up, step 2a:
    /// an interval that is no multiple of a frame, so that successive keys
    /// fall at phases that walk through the frame; the default stays).
    var typingIntervalNs: Int {
        options["typing-interval-us"].flatMap { Int($0) }.map { max(1000, $0) * 1000 } ?? 1_000_000_000 / rate
    }

    func end(_ json: String?, _ failure: String?) {
        if finished { return }
        finished = true
        let endTs = Double(ShellVM.now()) / 1e9
        let stops = runtime.vm.pauses
        let jit1 = runtime.vm.jitWindow()
        platform.stopDisplayLink()
        typeTimer?.cancel()
        let nominal = Double(platform.maximumFramesPerSecond)
        let fa = FrameAccount(timestamps: frameTimes.filter { $0 <= endTs }, start: startTs, end: endTs, nominalHz: nominal)
        var line = "target=\(target == nil ? "local" : "remote") classes=\(options.int("classes", 2000)) load=\(load) workers=\(options.int("workers", 5)) typing=\(typing)"
        line += " seconds=\(f3(endTs - startTs)) nominal_hz=\(f2(nominal)) frames=\(fa.frames) expected=\(fa.expected) missed=\(fa.missed) drops=\(fa.drops)"
        line += " gap_p99_ms=\(f3(fa.gapP99Ms)) gap_max_ms=\(f3(fa.gapMaxMs)) turns=\(turns) preempted_turns=\(preempted) max_turn_ms=\(f3(Double(maxTurnNs) / 1e6)) view_calls=\(viewCalls)"
        // The Mac apps under the hot JIT, step 2: the main thread's busy
        // fraction (its turns' time over the session) and the process's CPU
        // and wake-ups over the session.
        line += " main_busy_frac=\(f3(endTs > startTs ? Double(turnNsTotal) / 1e9 / (endTs - startTs) : 0))" + ProcessUsage.now().fields(since: usage0)
        // The longest turn: what stopped it from ending at its budget.
        if let t = maxTurn {
            func ms(_ ns: UInt64) -> String { f1(Double(ns) / 1e6) }
            line += " long_turns=\(longTurns) max_turn_cpu_ms=\(ms(t.cpuNs)) max_turn_park_ms=\(ms(t.parkNs)) max_turn_stop_ms=\(ms(t.stopNs)) max_turn_young_ms=\(ms(t.youngNs)) max_turn_collector_ms=\(ms(t.collectorNs)) max_turn_wait_ms=\(ms(t.enterWaitNs &+ t.leaveWaitNs)) max_turn_slices=\(t.slices)"
        }
        if typing > 0 {
            if typingEnd > typingStart {
                let tw = FrameAccount(timestamps: frameTimes.filter { $0 >= typingStart && $0 <= typingEnd }, start: typingStart, end: typingEnd, nominalHz: nominal)
                line += " typing_frames=\(tw.frames) typing_missed=\(tw.missed)"
            }
            line += " typed=\(typed) type_n=\(typingLatencies.count) type_p50_ms=\(f3(percentile(typingLatencies, 0.5))) type_p99_ms=\(f3(percentile(typingLatencies, 0.99))) type_max_ms=\(f3(typingLatencies.max() ?? 0))"
            line += " colour_p50_ms=\(f3(percentile(colourLatencies, 0.5))) colour_p99_ms=\(f3(percentile(colourLatencies, 0.99)))"
            line += " type_interval_us=\(typingIntervalNs / 1000)"
        }
        // The hot JIT's set-up, step 2b: the stops inside the window by
        // kind (count and longest), and under a compile thread what it and
        // the workers did inside the window.
        let (w0, w1) = (UInt64(startTs * 1e9), UInt64(endTs * 1e9))
        var byKind: [String: (n: Int, max: UInt64)] = [:]
        for p in stops where p.atNs >= w0 && p.atNs <= w1 {
            var k = byKind[p.kind] ?? (0, 0)
            k.n += 1
            k.max = max(k.max, p.pauseNs)
            byKind[p.kind] = k
        }
        line += " stops_window=" + (byKind.isEmpty ? "-" : byKind.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value.n):\(f2(Double($0.value.max) / 1e6))" }.joined(separator: ","))
        if let a = jit0, let b = jit1 {
            func d(_ x: UInt64, _ y: UInt64) -> UInt64 { y >= x ? y - x : 0 }
            line += " jitw_flushes_main=\(d(a.flushesMain, b.flushesMain)) jitw_flushes=\(d(a.flushes, b.flushes))"
            line += " jitw_entered_main=\(d(a.enteredMain, b.enteredMain)) jitw_entered=\(d(a.entered, b.entered))"
            line += " jitw_declined_main=\(d(a.declinedMain, b.declinedMain)) jitw_declined=\(d(a.declined, b.declined))"
            line += " jitw_ticks_main=\(d(a.ticksMain, b.ticksMain)) jitw_lowered=\(d(a.lowered, b.lowered)) jitw_groups=\(d(a.groups, b.groups))"
            line += " jitw_cpu_ms=\(f1(Double(d(a.compileCpuNs, b.compileCpuNs)) / 1e6))"
        }
        // The slowest view ops (AppKit's time inside the hop): op:count:total_ms:max_ms.
        let slow = viewNs.sorted { $0.value.max > $1.value.max }.prefix(8)
        line += " view_slowest=" + slow.map { "\($0.key):\($0.value.n):\(f1(Double($0.value.total) / 1e6)):\(f1(Double($0.value.max) / 1e6))" }.joined(separator: ",")
        let total = viewNs.values.reduce(UInt64(0)) { $0 &+ $1.total }
        line += " view_total_ms=\(f1(Double(total) / 1e6))"
        // The third review's small fixes, part 2, item 4: the weak-only
        // copies of the session beside the young collections' promotions.
        for (k, v) in runtime.vm.collectorReport(seconds: 1) where k == "weakOnlyCopies" || k == "ycPromoted" {
            line += " gc_\(k)=\(v)"
        }
        if let failure { line += " FAILED=1 error=\(failure)" }
        if let json {
            // Each step's frames missed: its start is on the image's clock
            // (`Smalltalk microsecondClock`, the uptime clock the display
            // link's timestamps count too).
            if let d = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any], let steps = d["steps"] as? [[Any]] {
                var parts: [String] = [], turnParts: [String] = []
                for st in steps where st.count >= 3 {
                    guard let name = st[0] as? String, let us = (st[1] as? NSNumber)?.doubleValue, let at = (st[2] as? NSNumber)?.doubleValue else { continue }
                    let a = at / 1e6, b = a + us / 1e6
                    let w = FrameAccount(timestamps: frameTimes.filter { $0 >= a && $0 <= b }, start: a, end: b, nominalHz: nominal)
                    parts.append("\(name):\(f1(us / 1000)):\(w.missed)")
                    // Step 2b: the step's own longest main turn (a turn
                    // that ended inside the step).
                    let (ta, tb) = (UInt64(a * 1e9), UInt64(b * 1e9))
                    let longest = turnEnds.filter { $0.endNs >= ta && $0.endNs <= tb }.map(\.ns).max() ?? 0
                    turnParts.append("\(name):\(f2(Double(longest) / 1e6))")
                }
                line += " steps_ms_missed=" + parts.joined(separator: ",")
                line += " steps_max_turn_ms=" + turnParts.joined(separator: ",")
            }
            line += " session=" + json.replacingOccurrences(of: " ", with: "_")
        }
        runtime.stopProtocol()
        // Part 1: the records' file beside the row, and its fields after
        // every field the row had (the row's existing fields do not move).
        var after = ""
        if let r = keyRecorder {
            let name = "keys-\(options.string("tag", "-"))-\(options.int("run", 1)).txt"
            let dir = (Output.shared.filePath as NSString).deletingLastPathComponent
            let header = "tag=\(options.string("tag", "-")) run=\(options.int("run", 1)) start_s=\(startTs) end_s=\(endTs) typing_start_s=\(typingStart) typing_end_s=\(typingEnd) nominal_hz=\(f2(nominal)) type_interval_us=\(typingIntervalNs / 1000) engine=\(runtime.engine)"
            let lines = r.lines(frames: frameTimes.filter { $0 <= endTs }, startS: startTs, endS: endTs, nominalHz: nominal, header: header)
            let path = (dir as NSString).appendingPathComponent(name)
            let ok = FileManager.default.createFile(atPath: path, contents: Data((lines.joined(separator: "\n") + "\n").utf8))
            after = " keys_file=\(ok ? name : "FAILED") keys_n=\(r.keys.count) keys_gaps=\(lines.filter { $0.hasPrefix("gap ") }.count)"
        }
        Output.shared.emit(resultLine("devsession", options, line) + after)
        finish(failure == nil ? 0 : 2)
    }
}

/// The client transport, for a sink built before the runtime (module 9d).
final class HostBox: @unchecked Sendable {
    private let lock = NSLock()
    private var host: ClientHost?
    func set(_ h: ClientHost) {
        lock.lock()
        host = h
        lock.unlock()
    }
    func get() -> ClientHost? {
        lock.lock()
        defer { lock.unlock() }
        return host
    }
}
