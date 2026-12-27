import Foundation
import Testing
@testable import KajoCompiler
@testable import KajoVM

// What a worker keeps across a stop, in the kernel image and in Smalltalk
// alone (docs/modules/kept-across-stops.md): six Processes send a message
// nothing understands and compare its three arguments, and the first of them
// collects garbage at every 2000th send, in which time the others fill their
// edens about twice (870 sends each). Before the fix a release build ended
// with signal 11.
// Three arguments: see KeptLoopTests for the sizes.

private let keptKernelSource = """
Class {
	#name : #KeptLoop,
	#superclass : #Object,
	#category : #KeptTest
}

{ #category : #sending }
KeptLoop class >> doesNotUnderstand: aMessage [
	^ aMessage arguments
]

{ #category : #running }
KeptLoop class >> send: n collectEvery: k [
	"How many of n sends came back with other arguments; garbage is collected at every k-th send (k = 0: never)."
	| wrong a |
	wrong := 0.
	1 to: n do: [:i |
		(k > 0 and: [i \\\\ k = 0]) ifTrue: [Smalltalk garbageCollect].
		a := self zork: i with: 42 with: 43.
		(a class == Array and: [a size = 3 and: [(a at: 1) = i and: [(a at: 2) = 42 and: [(a at: 3) = 43]]]])
			ifFalse: [wrong := wrong + 1]].
	^ wrong
]
"""

@Suite(.serialized)
struct KeptKernelLoopTests {
    /// Rounds of six senders until the stops' roots have taken three kept
    /// words (one for each worker that keeps one, each time a stop gathers its
    /// roots: one stop may give all three), forty rounds at most.
    @Test func threeArgumentsAreWholeUnderGarbageCollect() throws {
        var o = Headless.Options()
        o.workers = 6
        o.nurseryKB = 64
        let files = try KernelBuild.sources(in: [kernelDirectory]) + [("KeptLoop.class.st", Array(keptKernelSource.utf8), nil)]
        let image = try KernelBuild.build(files).image
        let vm = try ShellVM(image: image, options: o, callbacks: TestShell().callbacks)
        vm.start()
        defer { _ = vm.close() }
        let sends: Int64 = 40_000, every: Int64 = 2_000
        var rounds = 0, answers: [ShellValue?] = []
        while vm.vm.counters[.keptRoots] < 3 && rounds < 40 && answers.allSatisfy({ $0 == .int(0) }) {
            rounds += 1
            let ps = try (0..<6).map { k in
                try #require(vm.spawn("send:collectEvery:", receiver: "KeptLoop", arguments: [.int(sends), .int(k == 0 ? every : 0)], main: false))
            }
            try #require(drive(vm, seconds: 120, margin: "kept.kernel.round") { ps.allSatisfy { vm.state(of: $0) == .terminated } })
            answers = ps.map { vm.result(of: $0) }
            for p in ps { if let f = vm.failure(of: p) { print("kept-kernel failure: \(f)") } }
        }
        let kept = vm.vm.counters[.keptRoots]
        print("kept-kernel rounds=\(rounds) sends=6x\(sends) collectEvery=\(every) keptRoots=\(kept) wrong=\(answers)")
        #expect(kept >= 3, "the stops took fewer than three kept words")
        #expect(answers == Array(repeating: .int(0), count: 6))
    }
}
