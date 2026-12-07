import Darwin
import KajoAOT
import KajoVM

/// AOT 1 (open question 2): KAJO_FUZZ_AOT=1 runs the generator over every
/// image an input loads: it emits or declines, never traps.
let fuzzAOT = unsafe getenv("KAJO_FUZZ_AOT") != nil

func generateAll(_ image: Image) {
    let o = AOTGenerator.generate(image.nativeMethodInfos(), nilOop: image.nilOop, trueOop: image.trueOop, falseOop: image.falseOop)
    // AOT 2: the default is the product's subset, which may leave every
    // method of a small image to the interpreter (excluded, not declined).
    precondition(o.methods + o.declined.count + o.excluded == image.nativeMethodInfos().count)
    // The Release module's part 2 (docs/modules/cranelift-release.md): the
    // second producer over the same image, when its library is built
    // (scripts/lower-build.sh): every method lowered or declined, never a
    // refusal of what the loader took and never a trap.
    guard let library = fuzzLowering else { return }
    let infos = image.nativeMethodInfos()
    var all = AOTOptions()
    all.subset = nil
    switch AOTLowering.object(infos, nilOop: image.nilOop, trueOop: image.trueOop, falseOop: image.falseOop, options: all,
                              to: fuzzLoweredObject, library: library) {
    case .success(let r): precondition(r.methods + r.declined == infos.count)
    case .failure(let e): fatalError("the lowering refused a loaded image: \(e)")
    }
}

/// The lowering's library, when there is one, and the file its object goes to.
let fuzzLowering = fuzzAOT ? AOTLowering.libraryPath() : nil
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
