// The native tier, compiling in the process, part 2b
// (docs/modules/native-tier-compile.md "Part 2b"): a request for native
// code does not keep its method alive. The forcing test is the kernel's own
// `KnownFaultsTest>>testARetiredSourceGoesWithItsMethod` with the kernel
// image's methods in three units bound late and the requests made at run
// time held in the queue (`holdRunTimeRequests`), as a compile thread
// seconds long would hold them: the test replaces a method nothing holds,
// collects, and counts the retired sources. A request that held its method
// by a pending root kept the replaced method alive (part 1, item 4: 5 of 5
// with a publication every 1.01 ms).
//
// The units are `kajo aot --units 3` of the kernel image (every method, as
// the native tests' modules are), made by the `kajo` beside this test
// bundle with this checkout's lowering, linked by the compiler driver and
// bound in this process.

import Foundation
import Testing
@testable import KajoVM

private final class KernelUnitsMarker {}

/// The kernel image's units, made once per test process.
private let kernelUnits: Result<[NativeModule], KernelUnitsError> = {
    let dir = Bundle(for: KernelUnitsMarker.self).bundleURL.deletingLastPathComponent()
    let kajo = dir.appendingPathComponent("kajo").path
    guard FileManager.default.isExecutableFile(atPath: kajo) else { return .failure(KernelUnitsError("no kajo beside the test bundle at \(kajo)")) }
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { root.deleteLastPathComponent() }
    let lib = root.appendingPathComponent(".build/lower/release/libkajo_lower.dylib").path
    guard FileManager.default.fileExists(atPath: lib) else { return .failure(KernelUnitsError("no lowering at \(lib): scripts/lower-build.sh")) }
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-kernel-units-\(getpid())")
    try? FileManager.default.removeItem(at: work)
    try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    let img = work.appendingPathComponent("kernel.img")
    do { try Data(kernelImage).write(to: img) } catch { return .failure(KernelUnitsError("\(error)")) }
    func run(_ tool: String, _ args: [String], env: [String: String] = [:]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        var e = ProcessInfo.processInfo.environment
        for (k, v) in env { e[k] = v }
        p.environment = e
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: out, as: UTF8.self))
    }
    let (rc, out) = run(kajo, ["aot", "--units", "3", "--no-subset", img.path, "-o", work.path], env: ["KAJO_LOWER_LIB": lib])
    guard rc == 0 else { return .failure(KernelUnitsError("kajo aot: \(rc) \(out.prefix(500))")) }
    var modules: [NativeModule] = []
    for u in 0..<3 {
        let o = work.appendingPathComponent(u == 0 ? "kajo_native.o" : "kajo_native.\(u).o").path
        let d = work.appendingPathComponent("u\(u).dylib").path
        let (lrc, lout) = run("/usr/bin/xcrun", ["clang", "-shared", "-o", d, o])
        guard lrc == 0 else { return .failure(KernelUnitsError("link of unit \(u): \(lout.prefix(500))")) }
        switch NativeModule.load(dylib: d) {
        case .success(let m): modules.append(m)
        case .failure(let e): return .failure(KernelUnitsError("\(e)"))
        }
    }
    return .success(modules)
}()

struct KernelUnitsError: Error, CustomStringConvertible {
    let description: String
    init(_ s: String) { description = s }
}

/// One run of the kernel's test bound late in three units, the requests
/// made at run time held when `hold`: what `test:` answered (failed and
/// errored tests) and the native event's fields.
func kernelRequestRun(hold: Bool, test: String = "KnownFaultsTest>>testARetiredSourceGoesWithItsMethod")
    throws -> (answer: Int64, native: [String: String], lines: [String]) {
    let units = try kernelUnits.get()
    let lines = Lines()
    var o = Headless.Options()
    o.heapMiB = 256
    o.verify = checkedBuild ? .withoutHeap : .all
    o.native = units[0]
    o.nativeUnits = Array(units.dropFirst())
    o.bindLate = true
    o.nativeSwitches.holdRunTimeRequests = hold
    let r = Headless.test(image: kernelImage, arguments: ["--test", test], options: o) { lines.add($0) }
    let text = lines.all.map { String(decoding: $0, as: UTF8.self) }
    var native: [String: String] = [:]
    if let ev = text.first(where: { $0.contains("\"kind\":\"native\"") }),
       let obj = try? JSONSerialization.jsonObject(with: Data(ev.utf8)) as? [String: Any] {
        for (k, v) in obj { native[k] = "\(v)" }
    }
    switch r {
    case .success(let n): return (n, native, text)
    case .failure(let f): throw KernelUnitsError("\(f)")
    }
}

@Suite(.serialized) struct NativeRequestKernelTests {
    /// The kernel's test with its requests held in the queue: the replaced
    /// method nothing holds dies in the test's collection, its request with
    /// it. Three runs, each must pass.
    @Test func aRetiredSourceGoesWithItsMethodWhileItsRequestWaits() throws {
        for round in 1...3 {
            let r = try kernelRequestRun(hold: true)
            let f = { (k: String) in r.native[k] ?? "-" }
            print("kernel-request round=\(round) hold=1 answer=\(r.answer) requests=\(f("nativeRequests")) atRunTime=\(f("nativeRequestsAtRunTime")) published=\(f("nativeGroupsPublished")) dead=\(f("nativeRequestsDead")) unboundDeath=\(f("nativeUnboundDeath")) verifies=\(f("nativeVerifies")) failures=\(f("nativeVerifierFailures"))")
            if r.answer != 0 {
                for l in r.lines where l.contains("\"fail") || l.contains("Expected") { print("kernel-request failure: \(l.prefix(400))") }
            }
            #expect(r.answer == 0, "round \(round): the kernel's test failed with its requests held")
            #expect(Int(f("nativeRequestsAtRunTime")) ?? 0 > 0, "round \(round): no request was made at run time")
            #expect(f("nativeVerifierFailures") == "0")
        }
    }
}
