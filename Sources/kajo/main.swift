import Foundation
import KajoCompiler
import KajoDev
import KajoGenerator
import KajoAOT
import KajoVM

let usage = """
usage: kajo run <file.kasm>... [--workers N] [--heap MiB] [--entries N]
                [--stress every,tiny,oneblock,preempt,stop,tinynursery,promoteall,scavenge]
                [--slice-ms 5] [--nursery KiB] [--survivor KiB] [--age N] [--verify|--no-verify|--verify-level off|stops|all]
                [--gc cm|stw] [--stress cycle,alwayson,neverapply] [--floor 0.6]
                [--safety 2] [--escalate-below 0.25] [--sweep-stop-words n|-1] [--entry-rate on|off] [--reloc on|off]
                [--stalls on|off] [--marker-slowdown N] [--stall-reloc plain|reserve|skip]
                [--stress everyblock,everycycle] [--reloc-threshold 0.5]
                [--reloc-cap 0.5] [--sample-ms N] [--young stw|offload]
                [--stress everyhalf,everypoll,barrieron] [--main-ms N|-1 --main-alloc N --main-work N]
                [--snapshot-at N --snapshot-to out.img] [--saves dir] [--sources dir] [--delay-timer now|strict|percent]
       kajo run <image.img> [the options above]
       kajo run <image.img> --protocol <socket>|tcp[:port] [--name <Bonjour name>] [the options above]
       kajo build-image [-o kernel.img] [--no-init] [--release] [--with <dir>]... [<dir or file.st>...]   (default: kernel/)
       kajo seal <in.img> <out.img>
       kajo test [image.img] [--filter pattern] [--tag tag] [--test Class>>selector]... [--list] [--junit path] [--workers N] [--heap MiB] [--saves dir] [--sources dir] [--verify|--no-verify|--verify-level off|stops|all] [--delay-timer now|strict|percent] [--jit off]
       kajo new <Name> --bundle-id <id> --kajo <checkout> [--team <id>] [--directory <dir>] [--platforms macOS,iOS] [--no-native]
       kajo aot <file.kasm>...|<image.img> -o <dir> [--target <triple>]
                [--no-float-path] [--no-hot-special] [--no-fuse-compare] [--no-split-store-check] [--no-cold-send-helper] (cranelift)
       kajo run ... --native <module.dylib> [--native <unit.dylib>]... [--bind-late [--bind-late-us <n>]]
       kajo run|test ... --compile all|product [--compile-verify]
       kajo run|test ... --jit all|product|hot|off [--native <unit 0.dylib>]
       kajo run|test ... --foreign on|off|check
       kajo version
\(clientUsage)

run: loads the kasm files in order into a fresh image (or loads an image),
runs one Process per worker sending run: i of: workers to nil (to the
image's entry point), and prints one key=value line: the sum of their
answers, the run time, the counters, per-worker QoS and the stops.
--snapshot-at N saves the image with every Process in it at the run's N-th
slow poll to --snapshot-to (not with --protocol). An image with saved Processes is resumed
instead: its Processes run until nothing can happen without the host, and
the checksum is the sum of what those that ended answered. --sources dir
opens a directory to Smalltalk's file primitives (Smalltalk writeTonel:,
readTonelFile:): they read and write under it and nowhere else; without
it they fail.

foreign (run, test, run --protocol): a method with a <cfunction: 'name'>
pragma calls that C function (docs/modules/ffi-call.md). kajo run and
kajo test allow it on a development image; a serving kajo (--protocol)
only with --foreign on; --foreign off refuses it anywhere; a release image
never calls C. --foreign check allows calls as on does and copies every
byte argument between guards of known bytes, a ByteArray's copy compared
after the call: each byte C wrote outside its buffer, or into one it may
only read, is one line on standard error and counted (foreignFindings);
the call's answer stands.

saves (run, test, run --protocol): a program saves its image with
Smalltalk snapshot: 'name', where name is a file name and never a path
(1 to 255 bytes of UTF-8, no / and no control character, not starting
with .). The image is written into the save folder and nowhere else:
--saves dir (read as the system reads a path), else the
user's data folder, ~/Library/Application Support/kajo-cli/Images on the
Mac, $XDG_DATA_HOME/kajo/images or ~/.local/share/kajo/images on Linux.
The folder is made on the first save. Anything else is refused with its
reason as an Error; a default folder that cannot be had never stops a run
and refuses a name with its reason; Smalltalk saveDirectory answers the
folder.
Smalltalk snapshot: nil hands the image to kajo (--snapshot-to).

build-image: compiles Tonel class files (a directory's *.st) with the
bootstrap compiler into a verified image. --with <dir> (repeatable) adds a
package directory to kernel/ (or to the directories named): a development
image is kernel/ --with tools (module 9c), each class recording its
package.

run --protocol: a development target (module 9b): the image serves the
development protocol on the Unix socket until interrupted, prints the
socket and the pairing token a client opens its session with, and prints
the Transcript and every stopped Process on stderr. Release images refuse.
--protocol tcp[:port] (module 9d) serves on TCP instead, on every
interface, advertised with Bonjour as _kajo-dev._tcp (--name, or this
Mac's name), and prints the port and the addresses with the token. --release marks it a release
image: Smalltalk cannot make, install or remove methods in it. Since
serving under the JIT, --jit hot|all|product serves under the compile
thread (not with --compile or --snapshot-at), a line `kajo: engine=<e>`
comes before the address line, session.open's answer carries the engine,
and the last line on stdout is `kajo: end engine=<e>` with the compile
thread's counters. On macOS, with none of --jit, --compile, --native and
--bind-late, a serving kajo runs as --jit hot when the lowering is found;
when it cannot compile it serves interpreted, one line on stderr says why
and the engine line says fallback=<word>. --jit off names the
interpreter; on Linux the default is the interpreter.

new (module 11a, 11b): writes a Kajo app project into <dir> (default
./<Name>, which must be empty or absent): an xcodegen spec with
<Name>-macOS and <Name>-iOS (or the one --platforms names) over one Tonel
directory (src/, the package <Name> with the class <Name>App and its
test), the Swift the targets run, the Info.plists (only Debug's name the
local network), the build phase that makes a development image (Debug) or
a release image (Release) with the checkout's prebuilt kajo, and the Xcode
project when xcodegen is found. --kajo names a Kajo distribution checkout
(Prebuilt/ with the Release frameworks and kajo; the Kajo app copies its
own to Application Support, scripts/dist.sh makes one). A Release build
compiles the sealed image's methods to native code linked into the app
(the project's KAJO_NATIVE setting, YES by default since the
native-by-default follow-up); --no-native writes NO, and the app's methods
run interpreted (--native, the default, is accepted). The setting can be
changed in the project, or with KAJO_NATIVE=NO on an xcodebuild line,
without generating the project again.

aot (AOT 1, AOT 2, the Release module): reads an image (or the kasm files
`run` would load) and lowers its methods into one object file,
<dir>/kajo_native.o, with the lowering (linked into the distributed kajo;
else its library from lower/, built by scripts/lower-build.sh, found by
KAJO_LOWER_LIB, beside kajo or under .build/lower/release). Link the object
into a dylib and pass it to `run --native` (or `test --native`), or into a
static library an app links. The defaults are the product's configuration:
methods with a loop and the methods they send to, a special send of =,
size or at: counted as a send (--subset callees,special==,special=size,
special=at:; the rest run
interpreted, named in excluded.txt), a send in a cold function through one
shared helper. --full: every method, every send inline. --subset
loops|callees[,special=<selector>|all]...[,depth=<n>|all][,no-accessors]
[,max=<bytes>] (special=: a special send of that selector counts as a
send; depth=: how many levels of callees, all for the closure),
--no-subset; the code shapes
--[no-]float-path, --[no-]hot-special, --[no-]fuse-compare,
--[no-]split-store-check, and --[no-]cold-send-helper. --target names what
the object is for, as clang spells it (this machine by default;
arm64-apple-macos15.0, arm64-apple-ios18.0 for a device,
arm64-apple-ios18.0-simulator). Cranelift's own verifier checks every
function it is given (--no-lower-verify turns it off). --store-table also
writes <dir>/kajo_native.o.stores: a row per store range of each function
with its purpose (1 the Process's frame, 2 the worker's state, 3 the heap),
which native-cc checks the object's stores against. Since the Release
module's part 5 it is the one producer; the options of the other one and
--producer are refused with a line. --units <n> (the native tier's
core, part 2) splits the methods by hash into n units, each its own object
(kajo_native.o, kajo_native.1.o, ...) with its own range of the one resume
table; give each dylib to `run --native` in order (the first holds the
trampoline), with --bind-late to bind their groups one at a time while the
program runs (--bind-late-us the microseconds between two). With
--count-unit-returns every generated return counts the returns into a
caller of another unit (nativeCrossUnitReturns on the run line): the test
vehicle's, never the product's. --generations <g> (part 3) lowers every
unit but the first g - 1 more times with the same range of the table
(files after the n units); bound late, a later generation takes its range
once the unit before it retired and every worker's code epoch passed it.
--unit-class <Class> (repeatable) puts the methods of the classes named,
and only those, in units 1 and up.
A method whose bytecodes changed since runs interpreted.

run --compile, test --compile (the native tier, compiling in the process,
part 2a): before the program starts, the lowering compiles the image's
methods into memory of this process, every method (all, kajo aot --full's
options) or the product's subset rule (product, kajo aot's defaults), and
the VM binds that code at start as it binds a module given with --native.
Cranelift's verifier is off unless --compile-verify. Not with --native or
--protocol; a release image refuses it. A code region the system refuses (a
hardened kajo without the allow-jit entitlement) or a full one is one line,
compileRefused= on the run line, and the run goes on interpreted. The run
line and the test's native event carry the compile's fields (compile=,
compileMethods=, compileCodeBytes=, compileLowerMs= and the rest).

seal: loads an image (every loader check), marks it a release image and
saves it to <out.img>. Nothing clears the mark.

test: runs the image's TestCases (built from kernel/ when no image is given)
and writes the NDJSON event stream on stdout, a summary on stderr, and JUnit
XML with --junit. Exit status 0 when every test passed, 1 otherwise. On
macOS, with none of --jit, --compile, --native and --bind-late, the tests
run under the hot JIT (as --jit hot) when the image is a development image
and the lowering is found with this kajo's memory front; otherwise they run
interpreted, and every reason but a release image says why in one line.
--jit off names the interpreter. On Linux and other systems the default is
the interpreter. The summary's engine= says what ran them (interpreter,
jit-hot, jit-all, jit-product, compiled, module) and fallback= why a
default fell back; run's line ends with engine= too, and run stays
interpreted unless an engine is named.
"""

func fail(_ message: String, _ code: Int32 = 2) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(code)
}

var args = Array(CommandLine.arguments.dropFirst())
guard let command = args.first else { fail(usage) }
args.removeFirst()

switch command {
case "version", "--version":
    print("kajo \(KajoVM.version)")
case "run":
    var options = Headless.Options()
    var compile = CompileRequest()
    var jit = JitRequest()
    var foreign = ForeignRequest()
    var paths: [String] = []
    var protocolSocket: String? = nil
    var savesArgument: String? = nil
    var serviceName: String? = nil
    var i = 0
    func value() -> String {
        i += 1
        guard i < args.count else { fail("\(args[i - 1]) needs a value\n\(usage)") }
        return args[i]
    }
    while i < args.count {
        switch args[i] {
        case "--workers": options.workers = Int(value()) ?? 0
        case "--heap": options.heapMiB = Int(value()) ?? 0
        case "--entries": options.entries = Int(value()) ?? 0
        case "--stress":
            let v = value().split(separator: ",")
            options.stress = v.filter { ["every", "tiny", "oneblock", "all"].contains($0) }.joined(separator: ",")
            options.vmStress = v.filter { ["preempt", "stop"].contains($0) }.joined(separator: ",")
            options.nurseryStress = v.filter { ["tinynursery", "promoteall", "scavenge"].contains($0) }.joined(separator: ",")
            options.markingStress = v.filter { ["cycle", "alwayson", "neverapply"].contains($0) }.joined(separator: ",")
            options.relocationStress = v.filter { ["everyblock", "everycycle"].contains($0) }.joined(separator: ",")
            options.youngStress = v.filter { ["everyhalf", "everypoll", "barrieron"].contains($0) }.joined(separator: ",")
        case "--nursery": options.nurseryKB = Int(value()) ?? -1
        case "--survivor": options.survivorKB = Int(value()) ?? -1
        case "--age": options.age = Int(value()) ?? 0
        case "--slice-ms": options.sliceMs = Double(value()) ?? 5
        case "--verify": options.verify = .all
        case "--no-verify": options.verify = .withoutHeap
        case "--verify-level":
            let v = value()
            guard let l = VerificationLevel(name: v) else { fail("--verify-level: off, stops or all, not \(v)") }
            options.verify = l
        case "--gc": options.gc = value()
        case "--floor": options.floor = Double(value()) ?? 0.6
        case "--safety": options.safetyFactor = Double(value()) ?? 2
        case "--escalate-below": options.escalateBelow = Double(value()) ?? 0.25
        case "--sweep-stop-words": options.sweepStopWords = Int(value())
        case "--entry-rate": options.entryRateRule = value() != "off"
        case "--marker-slowdown": options.markerSlowdown = Int(value()) ?? 1
        case "--stall-reloc": options.stallRelocation = ["plain": 0, "reserve": 1, "skip": 2][value()] ?? 1
        case "--stalls": options.stalls = value() != "off"
        case "--reloc": options.relocation = value()
        case "--reloc-threshold": options.relocationThreshold = Double(value()) ?? 0.5
        case "--reloc-cap": options.relocationCap = Double(value()) ?? 0.5
        case "--sample-ms": options.sampleMs = Int(value()) ?? 0
        case "--young": options.young = value()
        // A strict timer for a Delay (docs/modules/strict-delay-timer.md).
        case "--delay-timer": options.delayTimer = value()
        case "--main-ms": options.mainMs = Int(value()) ?? 0
        case "--main-alloc": options.mainAlloc = Int(value()) ?? 0
        case "--main-work": options.mainWork = Int(value()) ?? 0
        case "--snapshot-at": options.snapshotAt = Int(value()) ?? 0
        case "--snapshot-to": options.snapshotTo = value()
        case "--sources": options.sourcesDirectory = value()
        case "--saves": savesArgument = value()
        case "--protocol": protocolSocket = value()
        case "--name": serviceName = value()
        case "--native":
            // The native tier's core, part 2: given again, another unit.
            if options.native == nil { options.native = loadNative(value()) } else { options.nativeUnits.append(loadNative(value())) }
        case "--bind-late": options.bindLate = true
        case "--bind-late-us": options.bindLateUs = Int(value()) ?? 0
        // The native tier, compiling in the process, part 2a.
        case "--compile": compile.take(value())
        case "--compile-verify": compile.verify = true
        // The native tier, compiling in the process, part 2c.
        case "--jit": jit.take(value())
        case "--foreign": foreign.take(value())
        case let a where a.hasPrefix("--"): fail("unknown option \(a)\n\(usage)")
        default: paths.append(args[i])
        }
        i += 1
    }
    if paths.isEmpty { fail(usage) }
    refuseJitOff(jit, compile: compile, options: options)
    options.foreign = foreign.config(serving: protocolSocket != nil)
    options.saves = commandLineSaves(savesArgument)
    if let socket = protocolSocket {
        // Serving under the JIT, step 0d (docs/modules/jit-serving.md): a
        // serving target takes no poll trigger (it reached nothing before
        // and said nothing); it saves through `Smalltalk snapshot:`.
        if options.snapshotAt != 0 || options.snapshotTo != nil {
            fail("kajo: --snapshot-at does not serve: a serving kajo saves only through Smalltalk snapshot: (--snapshot-at and --snapshot-to are kajo run's without --protocol)", 2)
        }
        if compile.mode != nil { compileBeforeStart(compile, files: [], image: nil, serving: true, options: &options) }
        guard paths.count == 1, let data = FileManager.default.contents(atPath: paths[0]), Headless.isImage([UInt8](data)) else {
            fail("--protocol serves an image")
        }
        // Serving under the JIT, step 1 (docs/modules/jit-serving.md): the
        // image is read first, then the JIT's set-up, as for kajo run.
        let bytes = [UInt8](data)
        if jit.mode != nil { jitBeforeStart(jit, compile: compile, files: [], image: bytes, options: &options) }
        // Step 2: with no engine named, the hot JIT on macOS when it can be
        // had, else the interpreter and a line that says why (a release
        // image is the target's own refusal, with no line about engines).
        let byDefault = jitByDefault(jit, compile: compile, image: bytes, serving: true, options: &options)
        serveTarget(image: bytes, options: options, socket: socket, name: serviceName, fallback: byDefault)
    }
    var files: [(path: String, text: String)] = []
    var imageBytes: [UInt8]? = nil
    for p in paths {
        guard let data = FileManager.default.contents(atPath: p) else { fail("cannot read \(p)") }
        if Headless.isImage([UInt8](data)) {
            guard paths.count == 1 else { fail("an image runs alone") }
            imageBytes = [UInt8](data)
            break
        }
        guard let text = String(data: data, encoding: .utf8) else { fail("cannot read \(p)") }
        files.append((p, text))
    }
    // The Transcript on stderr, a line per event.
    options.events = { line in
        if let t = transcriptText(ofLine: line) { FileHandle.standardError.write((t + "\n").data(using: .utf8)!) }
    }
    if jit.mode != nil { jitBeforeStart(jit, compile: compile, files: files, image: imageBytes, options: &options) }
    compileBeforeStart(compile, files: files, image: imageBytes, options: &options)
    let outcome = imageBytes.map { Headless.run(image: $0, options: options) } ?? Headless.run(files, options: options)
    // The VM ended the code's owner at its end; a run that made no VM did not.
    options.nativeCode?.end()
    switch outcome.checksum {
    case .success(let checksum):
        let counters = outcome.counters.map { "\($0.name)=\($0.value)" }.joined(separator: " ")
        let report = outcome.report.map { "\($0.name)=\($0.value)" }.joined(separator: " ")
        // Step 3 of docs/modules/loop-pin-hot-default.md: the engine, last.
        print("checksum=\(checksum) ms=\(oneDecimal(outcome.milliseconds)) workers=\(options.workers) \(counters) \(report) engine=\(engineName(options))")
        jitStoppedLine(outcome.report.first { $0.name == "jitStopped" }?.value)
    case .failure(let f):
        fail("kajo: \(f)", 1)
    }
case "build-image":
    var out = "kernel.img"
    var dirs: [String] = []
    var with: [String] = []
    var options = KernelBuild.Options()
    var i = 0
    while i < args.count {
        switch args[i] {
        case "-o":
            i += 1
            guard i < args.count else { fail(usage) }
            out = args[i]
        case "--with":
            i += 1
            guard i < args.count else { fail(usage) }
            with.append(args[i])
        case "--no-init": options.initialize = false
        case "--release": options.release = true
        case "--heap":
            i += 1
            guard i < args.count, let n = Int(args[i]) else { fail(usage) }
            options.heapMiB = n
        case let a where a.hasPrefix("-"): fail("unknown option \(a)\n\(usage)")
        default: dirs.append(args[i])
        }
        i += 1
    }
    if dirs.isEmpty { dirs = ["kernel"] }
    dirs += with
    do {
        let t0 = Date()
        let r = try KernelBuild.build(KernelBuild.sources(in: dirs), options: options)
        for w in r.warnings { FileHandle.standardError.write((w + "\n").data(using: .utf8)!) }
        guard FileManager.default.createFile(atPath: out, contents: Data(r.image)) else { fail("cannot write \(out)") }
        print("\(out): \(r.classes) classes, \(r.methods) methods, \(r.image.count) bytes, \(Int((Date().timeIntervalSince(t0) * 1000).rounded())) ms\(options.release ? ", release image" : "")")
    } catch {
        fail("kajo build-image: \(error)", 1)
    }
case "new":
    let parsed: NewArguments
    switch NewArguments.parse(args) {
    case .success(let a): parsed = a
    case .failure(let r): fail(r.showUsage ? "\(r.message)\n\(usage)" : r.message)
    }
    var spec = parsed.spec
    let path = parsed.checkout, directory = parsed.directory
    guard !spec.name.isEmpty, !spec.bundleIdentifier.isEmpty else { fail(usage) }
    guard let p = path else { fail("kajo new: where Kajo comes from: --kajo <checkout>") }
    // A relative checkout is taken from the current directory.
    spec.kajo = .path(p.hasPrefix("/") ? p : (FileManager.default.currentDirectoryPath as NSString).appendingPathComponent(p))
    if let r = AppProjectGenerator.check(spec) ?? AppProjectGenerator.checkCheckout(spec.kajo) { fail("kajo new: \(r)", 1) }
    let dir: String
    switch AppProjectGenerator.resolve(directory ?? spec.name, base: FileManager.default.currentDirectoryPath) {
    case .success(let d): dir = d
    case .failure(let r): fail("kajo new: \(r)", 1)
    }
    switch AppProjectGenerator.write(spec, into: dir) {
    case .success(let files):
        print("\(dir): \(files.count) files")
        do {
            // The Kajo app's, when this kajo is its Contents/Helpers/kajo.
            let bundled = ((CommandLine.arguments[0] as NSString).resolvingSymlinksInPath as NSString).deletingLastPathComponent + "/../Resources/xcodegen/bin/xcodegen"
            print(try AppProjectGenerator.generateXcodeProject(in: dir, xcodegen: bundled) ? "\(dir)/\(spec.name).xcodeproj" : "no xcodegen on PATH: run `xcodegen generate` in \(dir)")
        } catch {
            fail("kajo new: \(error)", 1)
        }
    case .failure(let r): fail("kajo new: \(r)", 1)
    }
case "aot":
    runAOT(args)
case "seal":
    guard args.count == 2 else { fail(usage) }
    guard let data = FileManager.default.contents(atPath: args[0]) else { fail("cannot read \(args[0])") }
    switch Headless.seal(image: [UInt8](data)) {
    case .success(let b):
        guard FileManager.default.createFile(atPath: args[1], contents: Data(b)) else { fail("cannot write \(args[1])") }
        print("\(args[1]): release image, \(b.count) bytes")
    case .failure(let f):
        fail("kajo seal: \(f)", 1)
    }
case "test":
    if args.contains("--target") { exit(runClientCommand("test", args)) }
    runTests(args)
case "eval", "compile", "browse", "debug", "request", "mcp":
    exit(runClientCommand(command, args))
default:
    fail(usage)
}

/// AOT 1: `--native <dylib>`.
func loadNative(_ path: String) -> NativeModule {
    switch NativeModule.load(dylib: path) {
    case .success(let m): return m
    case .failure(let e): fail("kajo: \(e)")
    }
}

/// AOT 1: `kajo aot <inputs> -o <dir>`; since the Release module's part 5
/// (docs/modules/cranelift-release-part-5.md) the lowering is its one
/// producer.
func runAOT(_ args: [String]) {
    var out: String? = nil
    var paths: [String] = []
    var options: AOTOptions
    let rest: [String]
    switch AOTOptions.parse(args) {
    case .success(let (o, r)):
        options = o
        rest = r
    case .failure(let why): fail("kajo aot: \(why.reason)")
    }
    var triple = AOTLowering.hostTriple
    var i = 0
    while i < rest.count {
        if rest[i] == "-o" {
            i += 1
            guard i < rest.count else { fail(usage) }
            out = rest[i]
        } else if rest[i] == "--target" {
            i += 1
            guard i < rest.count else { fail(usage) }
            triple = rest[i]
        } else if rest[i] == "--no-lower-verify" {
            options.lowerVerify = false
        } else if rest[i] == "--store-table" {
            options.lowerStoreTable = true
        } else if rest[i].hasPrefix("-") {
            fail("unknown option \(rest[i])\n\(usage)")
        } else {
            paths.append(rest[i])
        }
        i += 1
    }
    guard let dir = out, !paths.isEmpty else { fail(usage) }
    var files: [(path: String, text: String)] = []
    var imageBytes: [UInt8]? = nil
    for p in paths {
        guard let data = FileManager.default.contents(atPath: p) else { fail("cannot read \(p)") }
        if Headless.isImage([UInt8](data)) {
            guard paths.count == 1 else { fail("an image is generated from alone") }
            imageBytes = [UInt8](data)
            break
        }
        guard let text = String(data: data, encoding: .utf8) else { fail("cannot read \(p)") }
        files.append((p, text))
    }
    let t0 = Date()
    let image: Image
    switch Headless.imageForNative(files: files, image: imageBytes) {
    case .success(let im): image = im
    case .failure(let f): fail("kajo aot: \(f)", 1)
    }
    defer { image.close() }
    let infos = image.nativeMethodInfos()
    let t1 = Date()
    do {
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    } catch {
        fail("kajo aot: cannot create \(dir)", 1)
    }
    // The native tier's core, part 2: several units, one object each.
    if options.units > 1 {
        switch AOTLowering.units(infos, nilOop: image.nilOop, trueOop: image.trueOop, falseOop: image.falseOop, specialSelectors: image.nativeSpecialSelectors,
                                 options: options, triple: triple, directory: dir) {
        case .failure(let e): fail("kajo aot: \(e)", 1)
        case .success(let us):
            for (u, (path, r)) in us.enumerated() {
                for d in r.declinedReasons { FileHandle.standardError.write("declined: \(d)\n".data(using: .utf8)!) }
                print("\(path): unit \(u) of \(us.count): target=\(triple) options=\(options.loweringArguments.joined(separator: "_")) methods=\(r.methods) groups=\(r.groups) declined=\(r.declined) excluded=\(r.excluded) resumePoints=\(r.resumePoints) functions=\(r.functions) bytes=\(r.objectBytes) lowerMs=\((r.lowerMs * 10).rounded() / 10) lowering=\(r.from)")
            }
            let total = us.reduce(0) { $0 + $1.report.methods }, excluded = us[0].report.excluded
            let declined = us.reduce(0) { $0 + $1.report.declined }
            print("\(dir): \(us.count) files: target=\(triple) methods=\(total) declined=\(declined) excluded=\(excluded) units=\(us.count) generateMs=\(Int(Date().timeIntervalSince(t1) * 1000))")
        }
        return
    }
    let object = (dir as NSString).appendingPathComponent("kajo_native.o")
    switch AOTLowering.object(infos, nilOop: image.nilOop, trueOop: image.trueOop, falseOop: image.falseOop, specialSelectors: image.nativeSpecialSelectors,
                              options: options, triple: triple, to: object) {
    case .failure(let e): fail("kajo aot: \(e)", 1)
    case .success(let r):
        for d in r.declinedReasons { FileHandle.standardError.write("declined: \(d)\n".data(using: .utf8)!) }
        if !r.excludedNames.isEmpty {
            let path = (dir as NSString).appendingPathComponent("excluded.txt")
            guard FileManager.default.createFile(atPath: path, contents: Data((r.excludedNames.joined(separator: "\n") + "\n").utf8)) else {
                fail("kajo aot: cannot write \(path)", 1)
            }
        }
        print("\(dir): 1 file: target=\(triple) options=\(options.loweringArguments.joined(separator: "_")) methods=\(r.methods) groups=\(r.groups) declined=\(r.declined) excluded=\(r.excluded) resumePoints=\(r.resumePoints) functions=\(r.functions) bytes=\(r.objectBytes) readMs=\(Int(t1.timeIntervalSince(t0) * 1000)) factsMs=\((r.readMs * 10).rounded() / 10) lowerMs=\((r.lowerMs * 10).rounded() / 10) generateMs=\(Int(Date().timeIntervalSince(t1) * 1000)) lowering=\(r.from)")
    }
}

/// `kajo run <image> --protocol <socket>`: serve until SIGINT or SIGTERM.
func serveTarget(image: [UInt8], options: Headless.Options, socket: String, name: String?, fallback byDefault: JitDefault? = nil) -> Never {
    let target: DevTarget
    var listen = DevTarget.Listen.unix(socket)
    if socket == "tcp" || socket.hasPrefix("tcp:") {
        guard let port = Int(socket == "tcp" ? "0" : String(socket.dropFirst(4))), (0...65535).contains(port) else { fail("--protocol tcp:<port>") }
        listen = .tcp(port: port, loopbackOnly: false, advertise: true, name: name)
    }
    do {
        target = try DevTarget(image: image, options: options, listen: listen) { line in
            // The Transcript (a stopped Process prints its line there) on stderr.
            if let t = transcriptText(ofLine: line) { FileHandle.standardError.write((t + "\n").data(using: .utf8)!) }
        }
    } catch {
        fail("kajo run: \(error)", 1)
    }
    // The signals and their sources are set before the address and token
    // lines (docs/modules/primitive-stops.md, item 3): a client that read
    // the token can send SIGTERM at once, and before, the default action
    // killed a target that had not reached these lines yet.
    signal(SIGINT, SIG_IGN)
    signal(SIGTERM, SIG_IGN)
    // Serving under the JIT, step 1: the engine, a line of its own before
    // the address line (every reader of this output takes the address and
    // token lines by their prefix).
    // The default's word is read after the target made its VM: the JIT's
    // second half ran in its load (docs/modules/jit-setup.md, step 1).
    print("kajo: engine=\(target.vm.engine)" + (byDefault?.fallback.map { " fallback=\($0)" } ?? ""))
    // Calling C, part 4d (docs/modules/ffi-main-thread.md, step 1): this
    // thread turns the main worker, and a main-affine Process's C call
    // holds it in C, where `run` cannot see the stop. A signal then waits
    // two seconds for `run` to return; if it has not and the main worker is
    // in C, the end is made from another thread: the close gives up on the
    // call by name after its bound and keeps the VM, and the process exits.
    // Whichever comes first ends (`ending`); the other never returns.
    let ending = ServeEnding()
    func end() -> Never {
        let engine = target.vm.engine
        let closed = target.close()
        if closed.undeliveredSignals > 0 {
            FileHandle.standardError.write("kajo: closed with \(closed.undeliveredSignals) signals undelivered (\(closed))\n".data(using: .utf8)!)
        }
        // Serving under the JIT, step 1: the end line, the engine and, under a
        // compile thread, its counters, read after the close joined it.
        print(serveEndLine(engine: engine, closed))
        unsafe fflush(stdout)
        jitStoppedLine(closed.nativeField("jitStopped"))
        exit(0)
    }
    let waitsForC = ProcessInfo.processInfo.environment["KAJO_SERVE_BROKEN"] == "waitsForC"
    let sources = [SIGINT, SIGTERM].map { sig -> DispatchSourceSignal in
        let s = DispatchSource.makeSignalSource(signal: sig, queue: .global())
        s.setEventHandler {
            target.stop()
            guard !waitsForC, ending.watch() else { return }
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: 2)
                guard let name = ending.claim(when: { target.vm.mainWorkerCall }) else { return }
                FileHandle.standardError.write("kajo: the main worker is in the C function \(name): ending without it\n".data(using: .utf8)!)
                end()
            }
        }
        s.resume()
        return s
    }
    if let port = target.server.port {
        print("kajo: development protocol on tcp port \(port): \(localAddresses().map { $0.contains(":") ? "tcp://[\($0)]:\(port)" : "tcp://\($0):\(port)" }.joined(separator: " "))")
    } else {
        print("kajo: development protocol on \(socket)")
    }
    print("kajo: token \(target.server.token)")
    // C's stdout is a global the strict memory safety check calls unsafe:
    // the one unsafe construct of this target (the review fixes, part 2,
    // item 12).
    unsafe fflush(stdout)
    // The sources must outlive `run`: a resumed source whose last
    // reference is dropped never fires, on Linux and on Darwin alike, and
    // `_ = sources` after `run` let the optimizer release them at once; on
    // Linux the target then ignored SIGTERM and SIGINT
    // (docs/modules/linux-small-faults.md, part 1). The test's hold
    // (docs/modules/primitive-stops.md, item 3; off unless set) is inside,
    // so a signal during it finds the sources alive.
    withExtendedLifetime(sources) {
        if let ms = ProcessInfo.processInfo.environment["KAJO_SERVE_HOLD_MS"].flatMap({ Double($0) }) { Thread.sleep(forTimeInterval: ms / 1000) }
        target.run()
    }
    // A shell-close answer: a line only when signals were left undelivered
    // (a request or an event that came after the last drain); Delays still
    // pending are a sleeping Process's normal state and say nothing.
    // Part 4d: unless the end is already being made from another thread.
    guard ending.claim(when: { "run" }) != nil else { while true { Thread.sleep(forTimeInterval: 60) } }
    end()
}

/// Calling C, part 4d: who makes a serving `kajo`'s end, once.
final class ServeEnding: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    private var watching = false
    /// The first signal starts one watcher; true for it only.
    func watch() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if watching { return false }
        watching = true
        return true
    }
    /// The end is this caller's when nobody claimed it and `why` answers a
    /// reason (read under the lock, before the claim).
    func claim(when why: () -> String?) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed, let w = why() else { return nil }
        claimed = true
        return w
    }
}

/// A serving `kajo`'s last line (docs/modules/jit-serving.md, step 1): the
/// engine and, under a compile thread, what it did: methods lowered, groups
/// published, entries into compiled code at a send and at a block, the
/// code's bytes, the thread's CPU, and why compiling stopped (`-`: it did
/// not). With a module or code compiled before the start, its native sends.
func serveEndLine(engine: String, _ closed: ShellCloseReport) -> String {
    let jitNames = ["jitLowered", "nativeGroupsPublished", "jitEntered", "jitBlockEntered", "jitCodeBytes", "jitCpuMs", "jitStopped"]
    let names = engine.hasPrefix("jit-") ? jitNames : closed.nativeFields.isEmpty ? [] : ["nativeBound", "nativeSends"]
    return (["kajo: end engine=\(engine)"] + names.map { "\($0)=\(closed.nativeField($0) ?? "-")" }).joined(separator: " ")
}

/// `x` with one decimal, as `%.1f` wrote it (String(format:) takes C
/// varargs, which strict memory safety calls unsafe).
func oneDecimal(_ x: Double) -> String {
    let n = Int((x * 10).rounded())
    return "\(n < 0 && n > -10 ? "-" : "")\(n / 10).\(abs(n % 10))"
}
