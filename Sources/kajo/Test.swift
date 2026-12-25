import Foundation
import KajoCompiler
import KajoVM

/// `kajo test`: the event stream on stdout as it happens (one JSON object
/// per line), then a human summary on stderr and JUnit XML, both derived
/// from the same events.
func runTests(_ args: [String]) -> Never {
    var imagePath: String? = nil
    var arguments: [String] = []
    var junit: String? = nil
    var listing = false
    var savesArgument: String? = nil
    var options = Headless.Options()
    var compile = CompileRequest()
    var jit = JitRequest()
    var foreign = ForeignRequest()
    var i = 0
    func value() -> String {
        i += 1
        guard i < args.count else { fail("\(args[i - 1]) needs a value\n\(usage)") }
        return args[i]
    }
    while i < args.count {
        switch args[i] {
        case "--filter": arguments += ["--filter", value()]
        case "--tag": arguments += ["--tag", value()]
        // Gate speed (docs/modules/gate-speed.md, change 1): exact names
        // (each --test adds one) and the listing without a run.
        case "--test": arguments += ["--test", value()]
        case "--list": arguments += ["--list"]; listing = true
        case "--junit": junit = value()
        case "--workers": options.workers = Int(value()) ?? 0
        case "--heap": options.heapMiB = Int(value()) ?? 0
        case "--gc": options.gc = value()
        case "--young": options.young = value()
        // A strict timer for a Delay (docs/modules/strict-delay-timer.md).
        case "--delay-timer": options.delayTimer = value()
        case "--sources": options.sourcesDirectory = value()
        case "--saves": savesArgument = value()
        case "--native":
            // The native tier's core, part 2: given again, another unit.
            if options.native == nil { options.native = loadNative(value()) } else { options.nativeUnits.append(loadNative(value())) }
        case "--bind-late": options.bindLate = true
        case "--bind-late-us": options.bindLateUs = Int(value()) ?? 0
        // The native tier, compiling in the process, part 2a.
        case "--compile": compile.take(value())
        case "--compile-verify": compile.verify = true
        // The native tier, compiling in the process, part 2c.
        // Step 3 of docs/modules/loop-pin-hot-default.md: `off` names the
        // interpreter; with none of --jit, --compile, --native and
        // --bind-late the hot JIT is the default on macOS.
        case "--jit": jit.take(value())
        case "--foreign": foreign.take(value())
        // The third review's small fixes, item 1: the heap verifiers at
        // every pause (off by default here, above).
        case "--verify": options.verify = .all
        case "--no-verify": options.verify = .withoutHeap
        case "--verify-level":
            let v = value()
            guard let l = VerificationLevel(name: v) else { fail("--verify-level: off, stops or all, not \(v)") }
            options.verify = l
        case let a where a.hasPrefix("--"): fail("unknown option \(a)\n\(usage)")
        default: imagePath = args[i]
        }
        i += 1
    }
    let bytes: [UInt8]
    if let imagePath {
        guard let data = FileManager.default.contents(atPath: imagePath) else { fail("cannot read \(imagePath)") }
        bytes = [UInt8](data)
    } else {
        do {
            let r = try KernelBuild.build(kernel: KernelBuild.sources(in: ["kernel"]), others: [])
            for w in r.warnings { FileHandle.standardError.write((w + "\n").data(using: .utf8)!) }
            bytes = r.image
        } catch {
            fail("kajo test: building kernel/: \(error)", 2)
        }
    }
    refuseJitOff(jit, compile: compile, options: options)
    options.saves = commandLineSaves(savesArgument)
    options.foreign = foreign.config(serving: false)
    if jit.mode != nil { jitBeforeStart(jit, compile: compile, files: [], image: bytes, options: &options) }
    // Step 3 of docs/modules/loop-pin-hot-default.md: with no engine named,
    // the hot JIT on macOS when it can be had, else the interpreter (a
    // listing runs nothing and takes no default).
    let byDefault = listing ? JitDefault() : jitByDefault(jit, compile: compile, image: bytes, options: &options)
    compileBeforeStart(compile, files: [], image: bytes, options: &options)
    let collector = EventCollector()
    let outcome = Headless.test(image: bytes, arguments: arguments, options: options) { collector.add($0) }
    // The engine after the run: the JIT's second half ran in the test run's
    // own load and may have fallen back there (docs/modules/jit-setup.md).
    // Where an image may be saved, step 0c: a second half still asked for
    // after the run never ran (the host made no VM: the image did not
    // load), so no engine ran and the summary says so.
    let engine: String
    if let a = options.jitAfterLoad, a.state == .asked {
        engine = "engine=none jit=\(a.mode) jitState=never-ran"
    } else {
        engine = "engine=\(engineName(options))" + (byDefault.fallback.map { " fallback=\($0)" } ?? "")
    }
    options.nativeCode?.end()
    let events = collector.events
    let report = TestReport(events)
    if listing {
        let total = report.events.first { $0["kind"] as? String == "run.listed" }?["total"] as? Int ?? 0
        FileHandle.standardError.write("kajo test: \(total) tests listed\n".data(using: .utf8)!)
        switch outcome {
        case .success(let n): exit(n == 0 ? 0 : 1)
        case .failure(let f): fail("kajo test: \(f)", 2)
        }
    }
    FileHandle.standardError.write(report.summary.data(using: .utf8)!)
    // The third review's small fixes, item 1: what the run checked, from
    // the gc summary (the verifier runs counted by the object memory).
    let summary = report.events.last { $0["kind"] as? String == "gc" && $0["collection"] as? String == "summary" }
    let verifies = summary?["verifies"] as? Int
    // The third review's small fixes, part 2, item 4: the weak-only copies
    // beside the young collections' promotions.
    let weakOnly = summary?["weakOnlyCopies"] as? Int, promoted = summary?["ycPromoted"] as? Int
    FileHandle.standardError.write("kajo test: \(engine) verify=\(options.level.name) verifies=\(verifies.map(String.init) ?? "-") weakOnlyCopies=\(weakOnly.map(String.init) ?? "-") ycPromoted=\(promoted.map(String.init) ?? "-")\n".data(using: .utf8)!)
    // The known faults, part 1: how late the VM's Delays fired.
    // Since the strict timer, the form the Delays' timers were armed in first.
    let delays = "delayTimer=\(summary?["delayTimer"] as? String ?? "-") " + ["delaysFired", "delayLateMaxUs", "delaysLate10ms", "delaysLate100ms"]
        .map { "\($0)=\((summary?[$0] as? Int).map(String.init) ?? "-")" }.joined(separator: " ")
    FileHandle.standardError.write("kajo test: \(delays)\n".data(using: .utf8)!)
    // Calling C (parts 1 and 2): the calls, refusals, byte arguments passed
    // where they lie and copied, and what the checking mode found.
    let foreignFields = ["foreignCalls", "foreignRefused", "foreignDirect", "foreignCopied", "foreignFindings", "foreignSpans", "foreignErrnoCalls"]
        .map { "\($0)=\((summary?[$0] as? Int).map(String.init) ?? "-")" }.joined(separator: " ")
    FileHandle.standardError.write("kajo test: foreign=\((summary?["foreignChecking"] as? Bool) == true ? "check" : "-") \(foreignFields)\n".data(using: .utf8)!)
    // AOT 1: the native engine's counts (bound, interpreted, declined, switches).
    for e in events where e.starts(with: Array("{\"v\":1,\"kind\":\"native\"".utf8)) {
        FileHandle.standardError.write(Data(Array("native: ".utf8) + e + [10]))
        if let r = String(bytes: e, encoding: .utf8), let at = r.range(of: "\"jitStopped\":\"") {
            jitStoppedLine(String(r[at.upperBound...].prefix { $0 != "\"" }))
        }
    }
    if Headless.isReleaseImage(bytes) == true { FileHandle.standardError.write("kajo test: a release image\n".data(using: .utf8)!) }
    memoryLine("kajo test")
    let failed = report.failed, errored = report.errored
    if let junit {
        guard FileManager.default.createFile(atPath: junit, contents: report.junitXML.data(using: .utf8)) else {
            fail("cannot write \(junit)", 2)
        }
    }
    switch outcome {
    case .success(let n): exit(n == 0 && failed + errored == 0 ? 0 : 1)
    case .failure(let f): fail("kajo test: \(f)", 2)
    }
}

/// Writes each event to stdout as it arrives and keeps it for the summary.
final class EventCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [[UInt8]] = []

    func add(_ line: [UInt8]) {
        lock.lock()
        defer { lock.unlock() }
        FileHandle.standardOutput.write(Data(line + [10]))
        lines.append(line)
    }

    var events: [[UInt8]] {
        lock.lock()
        defer { lock.unlock() }
        return lines
    }
}

