// swift-tools-version: 6.2
import PackageDescription

// Model checks of the VM's concurrent protocols (docs/VERIFICATION.md layer
// 6). A separate package so that it never slows the VM's build; run with
// `cd models && swift test`. See docs/models/relocation.md and
// docs/models/young-collection.md.

// Optimized even in debug builds: the explorer spends its time copying and
// hashing small structs, which -Onone makes 4x slower
// (docs/models/relocation.md "Choices").
let optimized: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]

let package = Package(
    name: "kajo-models",
    platforms: [.macOS(.v15)],
    targets: [
        // The shared memory model and explorer.
        .target(name: "ModelKit", swiftSettings: optimized),
        .target(name: "RelocationModel", dependencies: ["ModelKit"], swiftSettings: optimized),
        .target(name: "YoungCollectionModel", dependencies: ["ModelKit"], swiftSettings: optimized),
        .testTarget(name: "RelocationModelTests", dependencies: ["RelocationModel"]),
        .testTarget(name: "YoungCollectionModelTests", dependencies: ["YoungCollectionModel"]),
        // Module 8c: the save's hold on the scheduler (docs/models/save-hold.md).
        .target(name: "SaveHoldModel", dependencies: ["ModelKit"], swiftSettings: optimized),
        .testTarget(name: "SaveHoldModelTests", dependencies: ["SaveHoldModel"]),
        // Symbol interning without a stop (docs/models/symbol-interning.md).
        .target(name: "SymbolInterningModel", dependencies: ["ModelKit"], swiftSettings: optimized),
        .testTarget(name: "SymbolInterningModelTests", dependencies: ["SymbolInterningModel"]),
        // The native tier's core: publishing and unbinding native code
        // under running workers (docs/models/native-tier.md).
        .target(name: "NativeTierModel", dependencies: ["ModelKit"], swiftSettings: optimized),
        .testTarget(name: "NativeTierModelTests", dependencies: ["NativeTierModel"]),
        // Calling C, part 4b: the run slots' count and the watcher's wakes
        // (docs/models/run-slots.md).
        .target(name: "RunSlotsModel", dependencies: ["ModelKit"], swiftSettings: optimized),
        .testTarget(name: "RunSlotsModelTests", dependencies: ["RunSlotsModel"]),
        // Task groups, part 2: spawn, failure, cancel and run:
        // (docs/models/task-group.md).
        .target(name: "TaskGroupModel", dependencies: ["ModelKit"], swiftSettings: optimized),
        .testTarget(name: "TaskGroupModelTests", dependencies: ["TaskGroupModel"]),
        // One line per object, part 2: the line of a remote object, for all
        // its connections (docs/models/remote-line.md).
        .target(name: "RemoteLineModel", dependencies: ["ModelKit"], swiftSettings: optimized),
        .testTarget(name: "RemoteLineModelTests", dependencies: ["RemoteLineModel"]),
    ]
)
