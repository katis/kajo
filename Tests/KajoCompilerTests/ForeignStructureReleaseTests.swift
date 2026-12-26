// Calling C, structures, part 5 (docs/modules/ffi-structures.md): a release
// image keeps no type of a variable, and its structures' layouts are there:
// it calls the C library's gettimeofday and div, and the tests' functions,
// interpreted and in native code made from it by `kajo aot`, through the
// table its host handed, as an app's Release build does.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

private let releaseSource = """
Class { #name : #SR, #superclass : #Object }

{ #category : #a }
SR class >> say: aBlock [
\t^ [aBlock value printString] on: Error do: [:e | e class name , ': ' , e messageText]
]

{ #category : #a }
SR class >> clib [
\t^ self say: [ | tv r n |
\t\tn := 0.
\t\t1 to: 100 do: [:i |
\t\t\ttv := TimeVal new.
\t\t\tr := StructProbe divide: 0 - 17 - i by: 5.
\t\t\t((StructProbe now: tv zone: nil) = 0 and: [tv seconds > 1700000000 and: [r quotient * 5 + r remainder = (0 - 17 - i)]]) ifTrue: [n := n + 1]].
\t\tn]
]

{ #category : #a }
SR class >> deep [
\t^ self say: [ | s | s := SDeep new x: 0.5; yourself. s o in a: 9223372036854775806. FS deepMove: s. (FS deepEcho: s) asArray]
]

{ #category : #a }
SR class >> refused [
\t^ self say: [FS untyped: SUntyped new]
]

{ #category : #a }
SR class >> kept [
\t"What the image keeps of a structure: no type, and the layout."
\t^ self say: [{Smalltalk typesOf: SPair. SPair layout}]
]
"""

private let image: [UInt8] = {
    var o = KernelBuild.Options()
    o.release = true
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + structureClasses
        + [("FS.class.st", Array(structureBindingsSource.utf8), nil), ("SR.class.st", Array(releaseSource.utf8), nil)]
    return try! KernelBuild.build(files, options: o).image
}()

private final class BundleMarker {}
private struct Unmade: Error { let why: String }

/// Every method of the image lowered by the `kajo` beside this test bundle
/// and linked, as `kernelUnits` (NativeRequestKernelTests) makes its own.
private func nativeModule() throws -> NativeModule {
    let kajo = Bundle(for: BundleMarker.self).bundleURL.deletingLastPathComponent().appendingPathComponent("kajo").path
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-structures-\(getpid())")
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    // The dylib stays mapped once it is loaded.
    defer { try? FileManager.default.removeItem(at: work) }
    let img = work.appendingPathComponent("release.img"), dylib = work.appendingPathComponent("release.dylib").path
    try Data(image).write(to: img)
    for (tool, args) in [(kajo, ["aot", "--no-subset", img.path, "-o", work.path]),
                         ("/usr/bin/xcrun", ["clang", "-shared", "-o", dylib, work.appendingPathComponent("kajo_native.o").path])] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.environment = ProcessInfo.processInfo.environment.merging(["KAJO_LOWER_LIB": checkoutLowerLibrary]) { $1 }
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Unmade(why: "\(tool): \(String(decoding: out, as: UTF8.self).prefix(500))") }
    }
    switch NativeModule.load(dylib: dylib) {
    case .success(let m): return m
    case .failure(let e): throw Unmade(why: "\(e)")
    }
}

extension ForeignCSuites {
@Suite(.serialized) struct ForeignStructureReleaseTests {
    @Test(arguments: [false, true]) func aReleaseImageCallsWithStructures(native: Bool) throws {
        func address(_ name: String) throws -> UInt {
            switch unsafe NativeLoading.librarySymbol("", name) {
            case .success(let p): return unsafe UInt(bitPattern: p)
            case .failure(let e): throw Unmade(why: "\(name): \(e)")
            }
        }
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        o.foreign = ForeignConfig(engine: KajoForeign.engine, libraries: [
            "": ["gettimeofday": try address("gettimeofday"), "div": try address("div")],
            foreignLibraryFile(["kajo-test"])!: foreignTestLibrary])
        if native { o.native = try nativeModule() }
        let vm = try ShellVM(image: image, options: o, callbacks: TestShell().callbacks)
        vm.start()
        defer { _ = vm.close() }
        #expect(vm.isReleaseImage)
        for (selector, want) in [("clib", "100"), ("deep", "#(1 9223372036854775807 1 1 1.5)"), ("kept", "#(nil #(#[12 7 10 13]))"),
                                 ("refused", "ForeignError: argument 1: SUntyped is no C structure: the variable loose has no type")] {
            for time in ["first", "second"] {
                guard case .string(let got)? = try run(vm, selector, on: "SR", main: false) else { Issue.record("\(selector): no answer"); continue }
                print("foreign structures release native=\(native) \(time) \(selector): \(got)")
                #expect(got == want, "\(selector): \(got)")
            }
        }
        let sends = vm.vm.nativeCounters.nativeSends
        print("foreign structures release native=\(native) nativeSends=\(sends) foreignCalls=\(vm.vm.counters[.foreignCalls])")
        #expect((sends > 1000) == native)
    }
}
}
