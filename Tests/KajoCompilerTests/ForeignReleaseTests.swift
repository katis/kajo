// Calling C from apps, part 3 (docs/modules/ffi-apps.md): a release image
// calls the functions of the table its host handed and no other. The
// broken variant `releaseFindsByName` looks the rest up by name, as a
// development image does.

import Foundation
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// RT binds the tests' library, RP the process's own functions. A release
/// image compiles nothing, so what is asked of it is written here.
private let releaseSource = """
"Bindings of the tests' library, in a release image."
Class { #name : #RT, #superclass : #Object }

{ #category : #lib }
RT class >> library [
\t<library: 'kajo-test'>
]

{ #category : #calls }
RT class >> add3: a <Int64> b: b <Int32> c: c <UInt8> ^<Int64> [
\t<cfunction: 'kt_add3'>
]

{ #category : #calls }
RT class >> neg8 ^<Int8> [
\t<cfunction: 'kt_neg8'>
]

{ #category : #asked }
RT class >> say: aBlock [
\t^ [aBlock value printString] on: Error do: [:e | e class name , ': ' , e messageText]
]

{ #category : #asked }
RT class >> whyNot [
\t^ self say: [Foreign whyNot]
]

{ #category : #asked }
RT class >> sum [
\t^ self say: [(self add3: 40 b: -3 c: 200) + (self add3: 1 b: 1 c: 1)]
]

{ #category : #asked }
RT class >> left [
\t^ self say: [self neg8]
]

"""

private let releaseProcessSource = """
"Bindings of the process itself, and what a running program can make of them."
Class { #name : #RP, #superclass : #Object }

{ #category : #lib }
RP class >> library [
\t<library: ''>
]

{ #category : #calls }
RP class >> pid ^<Int32> [
\t<cfunction: 'getpid'>
]

{ #category : #asked }
RP class >> plain [
\t^ RT say: [self pid]
]

{ #category : #asked }
RP class >> resolvedAs: names [
\t"The binding resolved through a library this program names while it runs, then called."
\t^ RT say: [| r |
\t\tr := Foreign primResolve: RP class >> #pid library: names addressClass: ExternalAddress spanClass: ByteSpan.
\t\tr == true ifTrue: [Foreign primCall: RP class >> #pid arguments: #()] ifFalse: [r]]
]

{ #category : #asked }
RP class >> throughAnotherLibrary [
\t^ self resolvedAs: (Array with: 'System' with: 'libSystem.B.dylib' with: 'libc.so.6')
]

{ #category : #asked }
RP class >> throughTheTablesLibrary [
\t^ self resolvedAs: 'kajo-test'
]

{ #category : #asked }
RP class >> compiled [
\t^ RT say: [(RP class compile: 'made ^<Int32> <cfunction: ''getpid''>' classified: #calls). RP perform: #made]
]

{ #category : #asked }
RP class >> renamed [
\t"A bound method's pragma given another function's name."
\t^ RT say: [((RT class >> #add3:b:c:) pragmas detect: [:p | p selector == #cfunction:types:]) arguments at: 1 put: 'getpid'. #renamed]
]

"""

private let releaseForeignImage: [UInt8] = {
    var o = KernelBuild.Options()
    o.release = true
    let files = try! KernelBuild.sources(in: [kernelDirectory]) + [("RT.class.st", Array(releaseSource.utf8), nil),
                                                                   ("RP.class.st", Array(releaseProcessSource.utf8), nil)]
    return try! KernelBuild.build(files, options: o).image
}()

extension ForeignCSuites {
@Suite(.serialized) struct ForeignReleaseTests {
    private static let file = foreignLibraryFile(["kajo-test"])!
    /// The table: one of RT's two functions, none of the process's.
    private static let table = [file: ["kt_add3": foreignTestLibrary["kt_add3"]!]]

    private func shell(_ config: ForeignConfig?) throws -> ShellVM {
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        o.foreign = config
        let vm = try ShellVM(image: releaseForeignImage, options: o, callbacks: TestShell().callbacks)
        vm.start()
        return vm
    }

    private func ask(_ vm: ShellVM, _ selector: String, on receiver: String) throws -> String {
        guard case .string(let s)? = try run(vm, selector, on: receiver, main: false) else { return "no answer" }
        return s
    }

    /// The rule and its broken variant: a binding in the table calls; one
    /// that is not is refused by name, whatever library a running program
    /// names for it; the variant finds getpid in the process and calls it.
    @Test(arguments: [false, true])
    func aReleaseImageCallsItsTablesFunctionsAndNoOther(findsByName: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.releaseFindsByName = findsByName
        let vm = try shell(ForeignConfig(engine: KajoForeign.engine, libraries: Self.table, switches: sw))
        defer { _ = vm.close() }
        #expect(vm.isReleaseImage)
        var got: [String: String] = [:]
        for (r, s) in [("RT", "whyNot"), ("RT", "sum"), ("RT", "left"), ("RP", "plain"), ("RP", "throughAnotherLibrary"),
                       ("RP", "throughTheTablesLibrary"), ("RP", "compiled"), ("RP", "renamed")] {
            got[s] = try ask(vm, s, on: r)
            print("foreign release findsByName=\(findsByName) \(r) \(s): \(got[s] ?? "-")")
        }
        #expect(got["whyNot"] == "nil")
        #expect(got["sum"] == "\(kt_add3(40, -3, 200) + kt_add3(1, 1, 1))")
        // What no release image lets a program do, table or not.
        #expect(got["compiled"]?.contains("Error: ") == true || got["compiled"]?.contains("Forbidden: ") == true, "\(got["compiled"] ?? "-")")
        #expect(got["renamed"] != "#renamed", "\(got["renamed"] ?? "-")")
        if findsByName {
            #expect(got["plain"] == "\(getpid())" && got["throughAnotherLibrary"] == "\(getpid())")
        } else {
            #expect(got["left"] == "ForeignError: the function 'kt_neg8' of the library '\(Self.file)' is not in this app's table")
            #expect(got["plain"] == "ForeignError: the function 'getpid' is not in this app's table")
            #if os(macOS)
            let named = "libSystem.B.dylib"
            #else
            let named = "libc.so.6"
            #endif
            #expect(got["throughAnotherLibrary"] == "'the function ''getpid'' of the library ''\(named)'' is not in this app''s table'")
            #expect(got["throughTheTablesLibrary"] == "'the function ''getpid'' of the library ''\(Self.file)'' is not in this app''s table'")
        }
    }

    /// Who hands no table: a host with the engine alone (`kajo run` over a
    /// release image) and one with nothing. A host's own words need no
    /// engine, and are said first.
    @Test func aReleaseImageWithNoTableCallsNoCAndSaysTheHostsWords() throws {
        let words = "this app was built without it"
        let rows: [(String, ForeignConfig?, String)] = [
            ("nothing handed", nil, "a release image calls no C"),
            ("the engine and no table", ForeignConfig(engine: KajoForeign.engine), "a release image calls no C"),
            ("a table and no engine", ForeignConfig(engine: nil, libraries: Self.table), "a release image calls no C"),
            ("a refusal and no engine", ForeignConfig(engine: nil, refusal: words), words),
            ("a refusal, the engine and a table", ForeignConfig(engine: KajoForeign.engine, refusal: words, libraries: Self.table), words),
        ]
        for (tag, config, want) in rows {
            let vm = try shell(config)
            let why = try ask(vm, "whyNot", on: "RT"), sum = try ask(vm, "sum", on: "RT"), pid = try ask(vm, "plain", on: "RP")
            _ = vm.close()
            print("foreign release \(tag): whyNot=\(why) sum=\(sum) pid=\(pid)")
            #expect(why == "'\(want)'" && sum == "ForeignError: \(want)" && pid == "ForeignError: \(want)", "\(tag)")
        }
    }

    /// The same words from a development image: a refusal without an engine.
    @Test func aRefusalNeedsNoEngine() throws {
        let vm = try foreignShell(engine: false, refusal: "not in this build")
        defer { _ = vm.close() }
        #expect(try fev(vm, "Foreign whyNot") == "'not in this build'")
        #expect(try fev(vm, "FT neg8") == "error: not in this build")
    }
}
}  // extension ForeignCSuites
