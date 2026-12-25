// Stage 0 (docs/modules/kernel-primitives.md): a method carries a primitive
// only in a class the image build marked as the kernel's. Every way to a
// method on a real kernel image is tried here with a class that has no mark;
// the image loader's and the install primitive's own refusals are in
// KajoVMTests' PrimitiveRuleTests, the kernel's own test is
// LiveCompileTest>>testAPrimitiveIsTheKernelsOnly.

import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoDev
@testable import KajoVM

/// The words every refusal holds.
private func rule(_ n: Int) -> String { "a primitive (\(n)) in a class that is not the kernel's" }

/// An app's test class (it has no mark: its file is not of the kernel's
/// directory), whose tests ask for a primitive in a class without the mark
/// in each way a running image has. `testKeeps...` hold with the rule on or
/// off; every other one must fail with the rule off.
private let probeSource = """
Class { #name : #PrimitiveRuleProbe, #superclass : #TestCase, #instVars : [ 'made' ] }

PrimitiveRuleProbe >> define: aName [
    made := Object subclass: aName instanceVariableNames: 'a' classVariableNames: '' package: 'Probe'.
    ^ made
]

PrimitiveRuleProbe >> tearDown [
    #(#PrimitiveRuleA #PrimitiveRuleB) do: [:n | (Smalltalk at: n ifAbsent: [nil]) ifNotNil: [:c | made := nil. Smalltalk removeClass: c]]
]

PrimitiveRuleProbe >> refusalOf: aBlock [
    | text |
    text := [aBlock value. 'nothing was refused'] on: Error do: [:e | e messageText].
    Transcript show: 'refusal: ' , text; cr.
    self assert: (text includesSubstring: 'a primitive (19) in a class that is not the kernel''s') description: text
]

PrimitiveRuleProbe >> testAClassOfTheAppsOwnBuild [
    self refusalOf: [PrimitiveRuleProbe compile: 'probe <primitive: 19> ^ 0'].
    self refusalOf: [PrimitiveRuleProbe class compile: 'probe <primitive: 19> ^ 0']
]

PrimitiveRuleProbe >> testADoit [
    self refusalOf: [Compiler evaluate: '<primitive: 19> ^ 0' for: self]
]

PrimitiveRuleProbe >> testKeepsTheDoitOfAKernelClass [
    "nil's class has the mark, so the method is made; run-once refuses it."
    self should: [Compiler evaluate: '<primitive: 19> ^ 0' for: nil] raise: Error
]

PrimitiveRuleProbe >> testKeepsAFramesDoitWithoutAPrimitive [
    "A doit in a frame puts its text inside a block, where no pragma is read."
    self should: [Compiler evaluate: '<primitive: 19> 0' in: thisContext] raise: CompileError
]

PrimitiveRuleProbe >> testATonelFileOfANewClass [
    self refusalOf: [Smalltalk readTonel: 'Class { #name : #PrimitiveRuleA, #superclass : #Object }

{ #category : #x }
PrimitiveRuleA >> probe [
	<primitive: 19>
	^ 0
]
'].
    (Smalltalk at: #PrimitiveRuleA ifAbsent: [nil]) ifNotNil: [:c | self deny: (c includesSelector: #probe)]
]

PrimitiveRuleProbe >> testATonelExtension [
    self define: #PrimitiveRuleB.
    self refusalOf: [Smalltalk readTonel: 'Extension { #name : #PrimitiveRuleB }

{ #category : #x }
PrimitiveRuleB >> probe [
	<primitive: 19>
	^ 0
]
'].
    self deny: (made includesSelector: #probe)
]

PrimitiveRuleProbe >> testARedefinitionIsRefusedWhole [
    | c x code answer |
    c := self define: #PrimitiveRuleB.
    c compile: 'a ^ a'.
    c compile: 'a: v a := v'.
    c compile: 'probe ^ 7'.
    x := c new a: 5; yourself.
    code := Compiler compile: 'probe <primitive: 19> ^ 0' in: c.
    answer := Smalltalk primRedefine: {{{c. 2. #(1 0)}}. {{c. {code}}}. #(). #methodRemovedByRedefinition. {{c. #(#a #b). #()}}}.
    Transcript show: 'redefine answered: ' , answer printString; cr.
    self assert: answer isString.
    self assert: (answer includesSubstring: 'PrimitiveRuleB>>probe: a primitive (19) in a class that is not the kernel''s') description: answer.
    self assert: c instSize = 1.
    self assert: x basicSize = 0.
    self assert: x a = 5.
    self assert: x probe = 7
]

PrimitiveRuleProbe >> testKeepsAReshapedKernelClassItsMark [
    "Redefine keeps the class's index and with it the mark: a kernel class still takes a primitive after its shape changed."
    LiveSample addInstVarName: 'extra'.
    [LiveSample compile: 'liveAnswer <primitive: 19> ^ 0'.
    self assert: (LiveSample >> #liveAnswer) primitive = 19.
    LiveSample addInstVarName: 'more'.
    self assert: (LiveSample >> #liveAnswer) primitive = 19]
        ensure: [LiveSample removeSelector: #liveAnswer. LiveSample instanceVariableNames: 'value']
]

PrimitiveRuleProbe >> testAKernelClassDefinedAgainHasNoMark [
    "KernelGone's file is the kernel's: its class has the mark until it is removed. The class defined in its place is a new one."
    | c |
    c := Smalltalk at: #KernelGone.
    self assert: (c class >> #held) primitive = 19.
    c compile: 'probe <primitive: 19> ^ 0'.
    Smalltalk removeClass: c.
    c := nil.
    c := Object subclass: #KernelGone instanceVariableNames: '' classVariableNames: '' package: 'Kernel'.
    self refusalOf: [c compile: 'probe <primitive: 19> ^ 0']
]
"""

/// Whether a test of the probe holds with the rule off too.
private func keeps(_ test: String) -> Bool { test.contains(">>testKeeps") }

private let goneSource = """
Class { #name : #KernelGone, #superclass : #Object }

KernelGone class >> held [ <primitive: 19> ^ 0 ]
"""

/// An app's class that holds a class-side method of KernelGone while the
/// class is removed and freed; each step answers 1.
private let holderSource = """
Class { #name : #PrimitiveRuleHolder, #superclass : #Object, #classInstVars : [ 'method' ] }

PrimitiveRuleHolder class >> holdAndFree [
    method := (Smalltalk at: #KernelGone) class >> #held.
    Smalltalk removeClass: (Smalltalk at: #KernelGone).
    ^ self freed
]

PrimitiveRuleHolder class >> freed [
    ^ Smalltalk garbageCollect
]

PrimitiveRuleHolder class >> run [
    "Nothing runs it: run-once refuses its primitive, install refuses its class."
    ([method valueWithReceiver: self arguments: #(). 0] on: Error do: [:e | 1]) = 1 ifFalse: [^ -1].
    ([method methodClass primAddSelector: #held withMethod: method. 0] on: Error do: [:e | 1]) = 1 ifFalse: [^ -2].
    ^ method primitive
]
"""

/// An app's class whose `initialize` the image build runs.
private func appSource(_ side: String, _ pragma: String) -> String {
    """
    Class { #name : #App, #superclass : #Object, #classInstVars : [ 'ran' ] }

    App class >> initialize [ ran := 41 + 1 ]

    App class >> ran [ ^ ran ]

    App\(side) >> probe [
        \(pragma)
        ^ 0
    ]
    """
}

private typealias SourceFile = (file: String, text: [UInt8], tag: String?)

private func source(_ file: String, _ text: String) -> SourceFile { (file, Array(text.utf8), nil) }

/// The kernel, KernelGone with it, and an app's three classes.
private let ruleImage: [UInt8] = {
    let kernel = try! KernelBuild.sources(in: [kernelDirectory])
    return try! KernelBuild.build(kernel: kernel + [source(kernelDirectory + "/KernelGone.class.st", goneSource)],
                                  others: [source("src/PrimitiveRuleProbe.class.st", probeSource),
                                           source("src/PrimitiveRuleHolder.class.st", holderSource),
                                           source("src/App.class.st", appSource(" class", ""))]).image
}()

@Suite(.serialized) struct KernelPrimitiveTests {
    /// Every way a running image makes a method refuses a primitive in a
    /// class without the mark; with the rule off (the broken variant) each
    /// of those tests fails, and the kernel's own with them.
    @Test(arguments: [false, true])
    func everyWayToAMethodAsksTheRule(broken: Bool) throws {
        var switches = TestSwitches()
        switches.anyClassMayCarryAPrimitive = broken
        let (_, lines) = runKernelTests(ruleImage, ["--filter", "PrimitiveRuleProbe"], switches: switches)
        let report = TestReport(lines)
        var passed: Set<String> = [], other: [String: String] = [:]
        for e in report.events {
            guard let kind = e["kind"] as? String, let name = e["test"] as? String else { continue }
            if kind == "test.passed" { passed.insert(name) }
            if kind == "test.failed" || kind == "test.errored" { other[name] = e["message"] as? String ?? "?" }
        }
        let words = report.events.compactMap { $0["kind"] as? String == "transcript" ? $0["text"] as? String : nil }
        print("rule broken=\(broken): \(passed.count) passed \(passed.sorted()), \(other.count) not \(other)\n" + words.joined(separator: "\n"))
        #expect(passed.count + other.count == 9)
        if broken {
            #expect(passed.allSatisfy(keeps) && other.keys.allSatisfy { !keeps($0) })
        } else {
            #expect(other.isEmpty)
        }
        // With the rule on, KernelTestParts runs it with the rest of them.
        guard broken else { return }
        let (_, kernelLines) = runKernelTests(kernelImage, ["--filter", "LiveCompileTest>>testAPrimitiveIsTheKernelsOnly"], switches: switches)
        let kernel = TestReport(kernelLines)
        print("rule broken: the kernel's test: \(kernel.passed) passed, \(kernel.failures)")
        #expect(kernel.total == 1 && kernel.passed == 0)
    }

    /// The development protocol's requests are answered with the reason, and
    /// a kernel method with a primitive is changed live through them.
    @Test func theProtocolsRequestsAskTheRule() throws {
        let t = try RunningTarget()
        defer { t.close() }
        let s = try t.session()
        func refused(_ kind: String, _ arguments: [(String, JSONValue)]) throws {
            let r = try s.send(kind, arguments)
            print("\(kind): \(r["error"]?.string ?? "accepted")")
            #expect(r["ok"] == .bool(false) && r["error"]?.string?.contains(rule(19)) == true, "\(r)")
        }
        let probe = ("source", JSONValue.string("probe\n\t<primitive: 19>\n\t^ 0"))
        try refused("method.compile", [("className", .string("SampleCounter")), probe])
        try refused("method.compile", [("className", .string("SampleCounter")), probe, ("side", .string("class"))])
        _ = try s.request("class.define", [("name", .string("SamplePrimitive")), ("superclass", .string("Object"))])
        try refused("method.compile", [("className", .string("SamplePrimitive")), probe])
        let object = try s.eval("SampleCounter new")
        let handle = try #require(object["handle"])
        try refused("evaluate", [("source", .string("<primitive: 19> ^ 0")), ("receiver", handle)])
        // A kernel method with a primitive, edited in the running image.
        let was = try #require(try s.request("method.source", [("className", .string("Object")), ("selector", .string("identityHash"))])["source"]?.string)
        #expect(was.contains("<primitive: 19>"))
        _ = try s.request("method.compile", [("className", .string("Object")), ("source", .string("identityHash ^<Integer>\n\t\"Edited live.\"\n\t<primitive: 19>\n\t^ self primitiveFailed"))])
        let now = try s.eval("(Object >> #identityHash) primitive * 100 + (3 identityHash = 3 identityHash ifTrue: [1] ifFalse: [0])")["value"]
        print("Object>>identityHash after the edit: \(now ?? .null)")
        #expect(now == .string("1901"))
    }

    /// The image build runs what it makes before any loader sees it, so it
    /// refuses the class's method itself, by file and line, before a method
    /// is made. The control is the same class without the primitive, in
    /// `ruleImage`: its `initialize` ran in that build and the image holds
    /// what it did. (The refusals build the small kernel: the whole one is
    /// compiled once for this suite.)
    @Test(arguments: ["", " class"])
    func theBuildRefusesAnAppsPrimitiveBeforeAnythingRuns(side: String) throws {
        let app = source("src/App.class.st", appSource(side, "<primitive: 19>"))
        let kernel = miniKernel.map { ($0.file, $0.text, nil) as SourceFile }
        var message = "built"
        do { _ = try KernelBuild.build(kernel: kernel, others: [app]) } catch { message = "\(error)" }
        print("the build: \(message)")
        #expect(message.contains("src/App.class.st:7: App\(side)>>probe: \(rule(19))"))
        // The form that names no kernel: its first file lies elsewhere.
        #expect(throws: CompileError.self) { _ = try KernelBuild.build(kernel + [app]) }
        let image = try Image.load(image: ruleImage)
        defer { image.destroy() }
        #expect(try answerOf(image, "App", "ran") == 42)
    }

    /// What decides is which list a file is in, not what the first file is:
    /// with an empty kernel the app's class still has no mark. A C binding
    /// needs none, and an app's extension of a kernel class has the class's.
    @Test func theHostSaysWhichFilesAreTheKernels() throws {
        var o = KernelBuild.Options()
        o.initialize = false
        o.heapMiB = 64
        let app = source("src/App.class.st", "Class { #name : #App, #superclass : #Object }\n\nApp >> probe [ <primitive: 19> ^ 0 ]\n")
        #expect(throws: CompileError.self) { _ = try KernelBuild.build(kernel: [], others: [app], options: o) }
        _ = try KernelBuild.build(kernel: [app], others: [], options: o)
        let binding = source("src/Bound.class.st", "Class { #name : #Bound, #superclass : #Object }\n\nBound class >> labs: n <Int64> ^<Int64> [ <cfunction: 'labs'> ]\n")
        let extending = source("src/Object.extension.st", "Extension { #name : #Object }\n\nObject >> probe [ <primitive: 19> ^ 0 ]\n")
        let kernel = miniKernel.map { ($0.file, $0.text, nil) as SourceFile }
        let r = try KernelBuild.build(kernel: kernel, others: [binding, extending], options: o)
        let image = try Image.load(image: r.image)
        defer { image.destroy() }
        let marks = ["Object", "Bound"].map { image.om.classFormat(image.classIndex(named: $0)!).isKernel }
        #expect(marks == [true, false])
    }

    /// `kajo build-image`: the first plain directory is the kernel's, an
    /// empty one too; no later one is, and no `--with` one.
    @Test func theCommandsFirstDirectoryIsTheKernels() throws {
        let kajo = try #require(servedKajo())
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kajo-rule-\(getpid())")
        defer { try? FileManager.default.removeItem(at: dir) }
        for d in ["empty", "src"] { try FileManager.default.createDirectory(at: dir.appendingPathComponent(d), withIntermediateDirectories: true) }
        try "Class { #name : #App, #superclass : #Object }\n\nApp >> probe [ <primitive: 19> ^ 0 ]\n"
            .write(to: dir.appendingPathComponent("src/App.class.st"), atomically: true, encoding: .utf8)
        let empty = dir.appendingPathComponent("empty").path, src = dir.appendingPathComponent("src").path
        func build(_ arguments: [String]) throws -> (Int32, String) {
            let p = Process(), err = Pipe()
            p.executableURL = URL(fileURLWithPath: kajo)
            p.arguments = ["build-image", "-o", dir.appendingPathComponent("x.img").path, "--no-init", "--heap", "64"] + arguments
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = err
            try p.run()
            let text = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            return (p.terminationStatus, text)
        }
        for arguments in [[empty, src], [empty, "--with", src]] {
            let (status, text) = try build(arguments)
            print("build-image \(arguments.count) arguments: \(status) \(text)")
            #expect(status == 1 && text.contains("src/App.class.st:3: App>>probe: \(rule(19))"))
        }
        let (status, text) = try build([src])
        #expect(status == 0, "\(text)")
    }

    /// A class-side method with a primitive that something still holds after
    /// its kernel class was removed and freed: its metaclass names no class,
    /// so there is no mark to read. Nothing can run it, and the image that
    /// holds it saves and loads.
    @Test func aHeldMethodOfAFreedKernelClassDoesNotStopAnImageFromLoading() throws {
        let image = try Image.load(image: ruleImage)
        var freed = try answerOf(image, "PrimitiveRuleHolder", "holdAndFree")
        // The frame that removed the class may have held it.
        if freed == 0 { freed = try answerOf(image, "PrimitiveRuleHolder", "freed") }
        let answered = try answerOf(image, "PrimitiveRuleHolder", "run")
        let bytes = try image.saveImage()
        image.destroy()
        let again = try Image.load(image: bytes)
        defer { again.destroy() }
        let om = again.om
        let orphans = om.allInstances(of: WellKnown.method).filter { m in
            let mc = om.load(m, MethodLayout.methodClass)
            return om.classIndex(of: mc) == WellKnown.metaclass && om.load(mc, MetaclassLayout.thisClass) == again.nilObject
        }
        print("a freed class's method: freed=\(freed) run answered \(answered), \(orphans.count) in the loaded image")
        #expect(freed == 1 && answered == 19)
        #expect(orphans.count == 1 && om.load(orphans[0], MethodLayout.primitive) == Oop(smallInteger: 19))
        #expect(try answerOf(again, "PrimitiveRuleHolder", "run") == 19)
    }
}
