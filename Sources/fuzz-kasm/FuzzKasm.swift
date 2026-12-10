import Darwin
import KajoAOT
import KajoVM

/// AOT 1 (open question 2): KAJO_FUZZ_AOT=1 runs the native engine's
/// producer over every image an input loads; since the Release module's
/// part 5 (docs/modules/cranelift-release-part-5.md) that is the lowering
/// alone, when its library is built (scripts/lower-build.sh): every method
/// lowered or declined, never a refusal of what the loader took and never
/// a trap.
let fuzzAOT = unsafe getenv("KAJO_FUZZ_AOT") != nil

func generateAll(_ image: Image) {
    guard let library = fuzzLowering else { return }
    let infos = image.nativeMethodInfos()
    var all = AOTOptions()
    all.subset = nil
    switch AOTLowering.object(infos, nilOop: image.nilOop, trueOop: image.trueOop, falseOop: image.falseOop, specialSelectors: image.nativeSpecialSelectors, options: all,
                              to: fuzzLoweredObject, library: library) {
    case .success(let r): precondition(r.methods + r.declined == infos.count)
    case .failure(let e): fatalError("the lowering refused a loaded image: \(e)")
    }
}

/// The lowering's library, when there is one, and the file its object goes to.
/// With the lowering the one producer, KAJO_FUZZ_AOT=1 with no library would run
/// nothing, so it stops at once and says so.
let fuzzLowering: String? = {
    guard fuzzAOT else { return nil }
    guard let l = AOTLowering.libraryPath() else {
        fatalError("KAJO_FUZZ_AOT=1: \(AOTLowering.notFound())")
    }
    return l
}()
let fuzzLoweredObject = "/tmp/kajo-fuzz-lowered-\(getpid()).o"

/// libFuzzer target for the kasm loader (`just fuzz kasm <seconds>`). Built
/// with `-sanitize=fuzzer -DKAJO_LIBFUZZER`, libFuzzer supplies main and
/// calls this; built plainly, `main` below replays or mutates a corpus.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ data: UnsafePointer<UInt8>, _ size: Int) -> CInt {
    let bytes = unsafe Array(UnsafeBufferPointer(start: data, count: size))
    if fuzzAOT { _ = FuzzEntry.kasm(bytes, then: generateAll) } else { _ = FuzzEntry.kasm(bytes) }
    return 0
}

#if !KAJO_LIBFUZZER
@main
struct Replay {
    static func main() {
        exit(FuzzDriver.main(Array(CommandLine.arguments.dropFirst()), entry: { fuzzAOT ? FuzzEntry.kasm($0, then: generateAll) : FuzzEntry.kasm($0) }))
    }
}
#endif
