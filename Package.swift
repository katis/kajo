// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "kajo",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "KajoVM", targets: ["KajoVM"]),
        .library(name: "KajoCompiler", targets: ["KajoCompiler"]),
        .library(name: "KajoShellCore", targets: ["KajoShellCore"]),
        // Module 11a: what a generated app links. KajoApp is the runtime and
        // the AppKit and UIKit hosts (one product, each half compiled for its
        // platform); KajoAppDevelopment is a Debug build's serving half.
        .library(name: "KajoApp", targets: ["KajoApp"]),
        .library(name: "KajoAppDevelopment", targets: ["KajoAppDevelopment"]),
        .library(name: "KajoGenerator", targets: ["KajoGenerator"]),
        .library(name: "KajoDev", targets: ["KajoDev"]),
        // The Mac apps under the hot JIT (docs/modules/mac-apps-jit.md): the
        // compiler a Mac host hands to KajoApp. Linked by the Mac shell (the
        // Kajo app) and, as a prebuilt framework (scripts/dist.sh), by a
        // generated app's Debug build on the Mac (part B,
        // docs/modules/mac-apps-jit-part-b.md); no Release and no iOS build
        // links it.
        .library(name: "KajoAppJit", targets: ["KajoAppJit"]),
        .executable(name: "kajo", targets: ["kajo"]),
    ],
    // Module 11a's KajoAppBuild trait is gone with module 11b: a generated
    // app links the distribution checkout's prebuilt Release frameworks
    // (scripts/dist.sh) in both configurations, never this package's
    // sources, so no Debug build of the VM is made for an app.
    targets: [
        // The VM core: object memory, GC, interpreter, scheduler.
        // This is the trusted computing base. Strict memory safety is on so
        // every unsafe construct is labelled and greppable.
        .target(
            name: "KajoVM",
            swiftSettings: [.strictMemorySafety()]
        ),
        // Module 8b: the bootstrap compiler (Smalltalk method syntax and
        // Tonel class files to bytecode set v1), the kernel image build.
        // Not the trusted base: everything it makes goes through the VM's
        // bytecode verifier. No unsafe code.
        .target(
            name: "KajoCompiler",
            dependencies: ["KajoVM"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // Module 11a: the runtime over the host surface and the AppKit and
        // UIKit view hosts (moved from apps/), and the entry a generated
        // app's Swift calls. No measurement, no compiler, no protocol.
        .target(
            name: "KajoApp",
            dependencies: ["KajoVM"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // Module 11a: a development build's half: serving the development
        // protocol (9b's socket, 9d's TCP and Bonjour), the pairing screens,
        // the token store, the client transport's attachment.
        .target(
            name: "KajoAppDevelopment",
            dependencies: ["KajoApp", "KajoDev", "KajoVM"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // Module 11a: `kajo new`, the app project generator (a library so
        // the Kajo app's File > New App... calls it, module 11b). Foundation only.
        .target(
            name: "KajoGenerator",
            swiftSettings: [.strictMemorySafety()]
        ),
        // Module 9a: the Swift both native shells share (apps/): launch
        // options, output, device telemetry, the modes (tests, golden,
        // scenario, demo, dev, devsession, serve) over KajoApp's runtime.
        .target(
            name: "KajoShellCore",
            dependencies: ["KajoApp", "KajoAppDevelopment", "KajoVM", "KajoCompiler", "KajoDev", "KajoGenerator"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // Module 9b: the development protocol outside the VM: its JSON and
        // request checks (the target's trust boundary), the Unix-socket
        // transport a target opens, the client, the MCP server and the CLI
        // commands over it. Ordinary Swift, not a hot path.
        .target(
            name: "KajoDev",
            dependencies: ["KajoVM"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // AOT 1: the native engine's producer (`kajo aot`): since the
        // Release module's part 5 the lowering's Swift side (the facts, the
        // options, the library's entry). Only the `kajo` tool and the tests
        // link it, and since the Mac apps under the hot JIT the Kajo app
        // through KajoAppJit, and since part B a generated app's Debug build
        // on the Mac; no Release and no iOS build carries it (docs/modules/aot.md,
        // docs/modules/mac-apps-jit.md, docs/modules/mac-apps-jit-part-b.md).
        .target(
            name: "KajoAOT",
            dependencies: ["KajoVM"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // The Mac apps under the hot JIT: `KajoAppJit.compiler`, the JIT's
        // set-up (KajoAOT's `JitSetups.make`) as KajoApp's `AppJit`.
        .target(
            name: "KajoAppJit",
            dependencies: ["KajoApp", "KajoAOT", "KajoVM"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // Calling C, part 1 (docs/modules/ffi-call.md, ADR 0017): libffi
        // 3.8.3's files for arm64, unchanged, with its made headers for
        // Apple's systems and for Linux, and Kajo's three functions over it
        // (`kajo_ffi.c`, the one public header). Not a dependency of KajoVM:
        // a host hands the VM the engine (KajoForeign) or hands nothing.
        // README.md names each file taken and why each one left out is not
        // needed.
        .target(
            name: "CFFI",
            exclude: ["README.md", "libffi/LICENSE", "libffi/src/dlmalloc.c"],
            sources: ["kajo_ffi.c", "libffi/src"],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("made"), .headerSearchPath("libffi/include"),
                        .headerSearchPath("libffi/src/aarch64")]
        ),
        // Calling C, part 1: the engine a host hands the VM (`ForeignEngine`
        // in Sources/KajoVM/Foreign/): prepare a signature, make a call.
        // Linked by `kajo` and the tests, and by the Mac Debug build of a
        // generated app whose project says KAJO_FOREIGN: YES (prebuilt); no
        // shell and no other app carries it.
        .target(
            name: "KajoForeign",
            dependencies: ["KajoVM", "CFFI"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // Calling C, part 1: the C functions the tests call through the
        // interface. The test targets only.
        .target(
            name: "ForeignTestFunctions",
            path: "Tests/ForeignTestFunctions"
        ),
        // Headless command line: boot an image, run tests, serve the
        // development protocol. No UI here.
        .executableTarget(
            name: "kajo",
            dependencies: ["KajoVM", "KajoCompiler", "KajoDev", "KajoGenerator", "KajoAOT", "KajoForeign"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // libFuzzer targets for the kasm and snapshot loaders (`just fuzz`).
        // Built plainly they replay a corpus and mutate it.
        .executableTarget(
            name: "fuzz-kasm",
            dependencies: ["KajoVM", "KajoAOT"],
            swiftSettings: [.strictMemorySafety()]
        ),
        .executableTarget(
            name: "fuzz-snapshot",
            dependencies: ["KajoVM"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // Module 9b: the development protocol's request parser and JSON.
        .executableTarget(
            name: "fuzz-protocol",
            dependencies: ["KajoVM", "KajoDev"],
            swiftSettings: [.strictMemorySafety()]
        ),
        // Module 8b: the Smalltalk syntax (scanner, parser, compiler, Tonel).
        .executableTarget(
            name: "fuzz-syntax",
            dependencies: ["KajoVM", "KajoCompiler"],
            swiftSettings: [.strictMemorySafety()]
        ),
        .testTarget(
            name: "KajoVMTests",
            dependencies: ["KajoVM", "KajoAOT", "KajoForeign", "ForeignTestFunctions"],
            exclude: ["Fixtures"]
        ),
        .testTarget(
            name: "KajoCompilerTests",
            // Serving under the JIT (docs/modules/jit-serving.md): KajoAOT
            // for the JIT's set-up of a target under test; since the Mac apps
            // under the hot JIT KajoAppJit, the shells' engine under test.
            dependencies: ["KajoVM", "KajoCompiler", "KajoShellCore", "KajoDev", "KajoApp", "KajoAppDevelopment", "KajoGenerator", "KajoAOT",
                           "KajoAppJit", "KajoForeign", "ForeignTestFunctions"],
            exclude: ["Fixtures"]
        ),
    ]
)

#if os(Linux)
// The headless VM on Linux (docs/modules/linux.md): a check, not a product.
// The manifest is evaluated on the host, so on the Mac nothing here exists
// and the package graph is the one above. On Linux the AppKit and UIKit
// targets, the tests that depend on them and the fuzzers are left out.
let leftOutOnLinux: Set<String> = [
    "KajoApp", "KajoAppDevelopment", "KajoShellCore", "KajoCompilerTests", "KajoAppJit",
    "fuzz-kasm", "fuzz-snapshot", "fuzz-protocol", "fuzz-syntax",
]
package.targets.removeAll { leftOutOnLinux.contains($0.name) }
package.products.removeAll { leftOutOnLinux.contains($0.name) }
#endif
