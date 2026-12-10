import Foundation
import KajoAOT
import KajoVM

// The native tier, compiling in the process, part 2a
// (docs/modules/native-tier-compile.md): `kajo run --compile all|product`
// and `kajo test --compile all|product` lower the image's methods into
// memory of this process before the program starts (Sources/KajoAOT/
// Memory.swift) and hand the VM the module and its owner, which the VM
// ends at its end. A refused or full region is one line on the standard
// error, `compileRefused=` on the run line, and the run goes on
// interpreted; every other failure stops `kajo` with its line.
//
// Two environment variables reach the region for a run by hand:
// KAJO_COMPILE_REGION_MIB, a region of that many MiB of its own in place
// of the process's 1024 (a small one fills); KAJO_COMPILE_REFUSE=1, the
// test seam's region whose mapping is refused as a hardened process's is.

/// What `--compile` and `--compile-verify` asked for.
struct CompileRequest {
    var mode: CompileMode? = nil
    var verify = false

    /// `--compile <value>`: the mode, or the option's line and exit 2.
    mutating func take(_ value: String) {
        switch CompileMode.parse(value) {
        case .success(let m): mode = m
        case .failure(let e): fail("kajo: \(e.reason)")
        }
    }
}

/// Compile before the start, as `request` asks, the image of `files` or
/// `image`; sets `options.native`, `options.nativeCode` and the run
/// line's fields. Nothing when no mode was asked for.
func compileBeforeStart(_ request: CompileRequest, files: [(path: String, text: String)], image bytes: [UInt8]?,
                        serving: Bool = false, options: inout Headless.Options) {
    guard let mode = request.mode else { return }
    if let why = CompileMode.refusal(native: options.native != nil, serving: serving,
                                     releaseImage: bytes.map { Headless.isReleaseImage($0) == true } ?? false) {
        fail("kajo: \(why)", why.contains("release image") ? 1 : 2)
    }
    let t0 = Date()
    let image: Image
    switch Headless.imageForNative(files: files, image: bytes) {
    case .success(let im): image = im
    case .failure(let f): fail("kajo: --compile: \(f)", 1)
    }
    let infos = image.nativeMethodInfos()
    let (n, t, f, specials) = (image.nilOop, image.trueOop, image.falseOop, image.nativeSpecialSelectors)
    image.close()
    let imageMs = Date().timeIntervalSince(t0) * 1000
    let env = ProcessInfo.processInfo.environment
    var region: CodeRegion? = nil
    let refuse = env["KAJO_COMPILE_REFUSE"] == "1"
    if let mib = env["KAJO_COMPILE_REGION_MIB"].flatMap({ Int($0) }) ?? (refuse ? 1024 : nil) {
        guard let r = CodeRegion.make(bytes: mib << 20, refuse: refuse) else {
            fail("kajo: --compile: KAJO_COMPILE_REGION_MIB: a region of 1 to 2048 MiB (and the lowering built), not \(mib)")
        }
        region = r
    }
    let (module, owner, report) = AOTLowering.memory(infos, nilOop: n, trueOop: t, falseOop: f, specialSelectors: specials,
                                                     options: mode.options, verify: request.verify, region: region)
    options.nativeCompileReport = AOTLowering.compileFields(mode, report, imageMs: imageMs)
    for d in report.declinedReasons { FileHandle.standardError.write("declined: \(d)\n".data(using: .utf8)!) }
    if let cause = report.cause {
        guard cause.goesOn else { fail("kajo: --compile: \(report.message)", 1) }
        FileHandle.standardError.write("kajo: --compile: \(report.message); the run goes on interpreted\n".data(using: .utf8)!)
        return
    }
    options.native = module
    options.nativeCode = owner
}
