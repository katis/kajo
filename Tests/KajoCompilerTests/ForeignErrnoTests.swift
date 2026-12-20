// Calling C, part 4c, part 3 (docs/modules/ffi-views-errno.md): a binding
// marked `<errno>` keeps the C library's errno of its own call, read in C
// right after the function on the calling thread; `Foreign errno` answers
// the number the running Process's last such call left. The number is the
// function's whatever runs after it on that thread (a stop that holds the
// door, the checking mode's report, a copy freed, a copy back, a result
// that allocates); it is per Process (eight Processes on eight workers,
// collections running, preempted at every poll); a binding without
// `<errno>` reads nothing and changes nothing. Both compilers refuse a
// wrong `<errno>` in the same words; an engine that reads no errno refuses
// such a binding when it is resolved. Interpreted and under the hot JIT.
// The broken variant `errnoAfterDoor` (the number read by the VM after the
// door, the report, the copies back and the answer) fails the report row.

#if canImport(Darwin)
import Darwin
#endif
import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

extension ForeignCSuites {
@Suite(.serialized) struct ForeignErrnoTests {
    func spawnRaw(_ vm: ShellVM, _ expr: String) throws -> ShellProcess {
        try #require(vm.spawn("evaluate:", receiver: "Compiler", arguments: [.string(expr)], main: false))
    }

    /// The number of a call marked `<errno>`, and none from a call without;
    /// errno is 0 when the function begins.
    @Test(arguments: spanEngines)
    func aMarkedCallKeepsItsNumberAndAPlainOneChangesNothing(hot: Bool) throws {
        let vm = try spanShell(hot: hot)
        defer { _ = vm.close() }
        let rows: [(String, String)] = [
            ("Foreign errno", "0"),
            ("FT setErrno: 7. Foreign errno", "7"),
            ("FT setErrno: 7. FT setErrnoPlain: 8. Foreign errno", "7"),
            ("FT setErrnoPlain: 8. Foreign errno", "0"),
            ("FT setErrno: 5. FT errnoSeen", "0"),
            ("FT setErrno: 5. FT errnoSeen. Foreign errno", "0"),
            ("| s | s := 0. 1 to: 200 do: [:i | FT setErrno: i. s := s + Foreign errno]. s", "20100"),
            ("FT setErrno: -3. Foreign errno", "-3"),
            ("FT setErrno: 2147483647. Foreign errno", "2147483647"),
        ]
        var bad: [String] = []
        for (expr, want) in rows {
            let r = try fev(vm, expr)
            if r != want { bad.append("\(expr) => \(r) (want \(want))") }
        }
        print("foreign errno plain hot=\(hot) bad=\(bad) errnoCalls=\(vm.vm.counters[.foreignErrnoCalls])")
        #expect(bad.isEmpty, "\(bad)")
        #expect(vm.vm.counters[.foreignErrnoCalls] >= 205)
    }

    /// Each row of the rule's P5: what runs after the function on the
    /// calling thread changes nothing of the number. The checking mode's
    /// report closure sets errno itself (99); the broken variant
    /// (`errnoAfterDoor`) reads it after the report and answers 99.
    @Test(arguments: [false, true], spanEngines)
    func theNumberIsTheFunctionsWhateverRunsAfterIt(broken: Bool, hot: Bool) throws {
        var sw = ForeignTestSwitches()
        sw.errnoAfterDoor = broken
        let lines = LineBox()
        let vm = try spanShell(sw, hot: hot, checking: true, report: { line in
            #if canImport(Darwin)
            errno = 99
            #endif
            lines.add(line)
        })
        defer { _ = vm.close() }
        let rows: [(String, String, String)] = [
            ("report", "FT fillErrno: (ByteArray new: 8) n: 9 e: 32. Foreign errno", "32"),
            ("freed copy", "FT sumErrno: (ByteArray new: 2000) n: 2000 e: 33. Foreign errno", "33"),
            ("copy back", "| b | b := ByteArray new: 64. FT fillErrno: b n: 64 e: 34. (b at: 64) * 1000 + Foreign errno", "63034"),
            ("result that allocates", "| s | s := FT errnoStr: 35. s byteSize * 1000 + Foreign errno", "25035"),
        ]
        var bad: [String] = [], got: [String] = []
        for (name, expr, want) in rows {
            let r = try fev(vm, expr)
            got.append("\(name)=\(r)")
            if r != want { bad.append("\(name): \(expr) => \(r) (want \(want))") }
        }
        print("foreign errno rows broken=\(broken) hot=\(hot) \(got) reports=\(lines.all.count)")
        #expect(lines.all.count >= 1, "the report row made no report")
        if broken { #expect(bad.contains { $0.hasPrefix("report:") }, "the broken variant read the function's number: \(got)") } else { #expect(bad.isEmpty, "\(bad)") }
    }

    /// A stop requested while C runs: the call comes back during the stop
    /// and waits at the door; the number is the function's.
    @Test(arguments: spanEngines)
    func theNumberSurvivesTheDoor(hot: Bool) throws {
        var sw = ForeignTestSwitches()
        let reached = Atomic<Int>(0)
        sw.beforeDoor = { _ in reached.wrappingAdd(1, ordering: .relaxed) }
        let vm = try spanShell(sw, hot: hot, workers: 2)
        defer { _ = vm.close() }
        let p = try spawnRaw(vm, "FT holdSetErrno: 21. FT box at: 1 put: Foreign errno. 0")
        let t0 = Date()
        while kt_holding() == 0 && Date().timeIntervalSince(t0) < awayBound { usleep(500) }
        printLargestMargin("foreign.errno.door.held", .deadline, value: Date().timeIntervalSince(t0), bound: awayBound)
        try #require(kt_holding() == 1)
        let waits0 = vm.vm.counters[.foreignDoorWaits]
        var cameBack = false
        vm.vm.withWorldStopped {
            kt_release()
            let t1 = Date()
            while reached.load(ordering: .relaxed) == 0 && Date().timeIntervalSince(t1) < awayBound { usleep(500) }
            cameBack = reached.load(ordering: .relaxed) >= 1
            usleep(50_000)
        }
        #expect(drive(vm, seconds: awayBound, margin: "foreign.errno.door.end") { vm.state(of: p) == .terminated })
        vm.release(p)
        let r = try fev(vm, "FT box at: 1")
        let waits = vm.vm.counters[.foreignDoorWaits] - waits0
        print("foreign errno door hot=\(hot) cameBack=\(cameBack) doorWaits=\(waits) errno=\(r)")
        #expect(cameBack && waits >= 1)
        #expect(r == "21", Comment(rawValue: r))
    }

    /// Per Process: eight Processes on eight workers call functions that
    /// fail with eight numbers, in loops, with garbage made between (young
    /// collections and marking cycles run) and a yield after each call (a
    /// Process moves between workers); each reads its own number. Also under
    /// a preemption at every poll.
    @Test(arguments: ["", "preemptEveryPoll"], spanEngines)
    func eachProcessReadsItsOwnNumber(stress: String, hot: Bool) throws {
        let vm = try spanShell(hot: hot, workers: 8, stress: stress)
        defer { _ = vm.close() }
        let rounds = stress.isEmpty ? 2000 : 300
        let r = try fevLong(vm, """
        | done bad |
        done := Array new: 8 withAll: nil. bad := Array new: 8 withAll: 0.
        1 to: 8 do: [:k | [| junk |
            1 to: \(rounds) do: [:i |
                FT setErrno: 100 + k.
                junk := Array new: 50. junk := ByteArray new: 200.
                ProcessorScheduler yield.
                Foreign errno = (100 + k) ifFalse: [bad at: k put: (bad at: k) + 1]].
            done at: k put: true] fork].
        [done allSatisfy: [:x | x == true]] whileFalse: [(Delay forMilliseconds: 1) wait].
        bad inject: 0 into: [:a :b | a + b]
        """, margin: "foreign.errno.processes")
        let c = vm.vm.counters
        print("foreign errno processes stress=\(stress) hot=\(hot) bad=\(r) errnoCalls=\(c[.foreignErrnoCalls]) preemptions=\(c[.preemptions])")
        #expect(r == "0", Comment(rawValue: r))
        #expect(c[.foreignErrnoCalls] >= UInt64(8 * rounds))
    }

    /// An engine with no errno call: a binding marked `<errno>` is refused
    /// when it is resolved, as a value; one without is called.
    @Test func anEngineThatReadsNoErrnoRefusesTheBinding() throws {
        let plain = KajoForeign.engine
        let engine = unsafe ForeignEngine(prepare: plain.prepare, release: plain.release, call: plain.call)
        var o = Headless.Options()
        o.heapMiB = 256
        o.workers = 2
        o.foreign = ForeignConfig(engine: engine, libraries: ["kajo-test": foreignTestLibrary])
        let vm = try ShellVM(image: spanImage, options: o, callbacks: TestShell().callbacks)
        vm.start()
        defer { _ = vm.close() }
        let marked = try fev(vm, "FT setErrno: 3")
        let unmarked = try fev(vm, "FT setErrnoPlain: 3")
        print("foreign errno engine marked=\(marked) unmarked=\(unmarked)")
        #expect(marked.contains("kt_set_errno is marked <errno> and this host's engine reads no errno"), Comment(rawValue: marked))
        #expect(unmarked == "-1")
    }

    /// Both compilers refuse a wrong `<errno>` in the same words: outside a
    /// binding, twice in one, with an argument (in any method).
    @Test func bothCompilersRefuseAWrongErrnoInTheSameWords() throws {
        let sources: [(String, String)] = [
            ("f <errno> ^ 1", "errno belongs to a binding"),
            ("f ^<Void> <cfunction: 'f'> <errno> <errno>", "a binding has one errno"),
            ("f ^<Void> <cfunction: 'f'> <errno: 1>", "errno takes no argument"),
            ("f <errno: 1> ^ 1", "errno takes no argument"),
            ("f: x <Int32> ^<Int32> <cfunction: 'close'> <errno>", "accepted"),
            ("f: x <Int32> ^<Int32> <errno> <cfunction: 'close'>", "accepted"),
        ]
        let vm = try foreignShell()
        defer { _ = vm.close() }
        var bad: [String] = []
        for (src, want) in sources {
            var swiftWords = "accepted"
            do { _ = try compileMethod(Array(src.utf8), file: "errno", in: CompilerAgreement.context(classNames: [])) }
            catch { swiftWords = "\(error)" }
            let q = src.replacingOccurrences(of: "'", with: "''")
            let kernelWords = try fev(vm, "[Compiler compile: '\(q)' in: Object. 'accepted'] on: CompileError do: [:e | e messageText]")
                .replacingOccurrences(of: "''", with: "'")
            print("foreign errno-rule source=\(src) swift=\(swiftWords) kernel=\(kernelWords)")
            if !swiftWords.contains(want) || !kernelWords.contains(want) { bad.append("\(src): swift \(swiftWords) kernel \(kernelWords)") }
        }
        #expect(bad.isEmpty, "\(bad)")
    }

    /// The record keeps its size: the number sits in the padding after the
    /// two flags (no offset the scheduler or a hop reads moves).
    @Test func theRecordKeepsItsSize() {
        let size = MemoryLayout<ProcessRecord>.size, stride = MemoryLayout<ProcessRecord>.stride
        let at = MemoryLayout<ProcessRecord>.offset(of: \ProcessRecord.foreignErrno) ?? -1
        let next = MemoryLayout<ProcessRecord>.offset(of: \ProcessRecord.nextFree) ?? -1
        print("foreign errno record size=\(size) stride=\(stride) foreignErrno=\(at) nextFree=\(next)")
        // 104 at the start (308b694) too: the six words, the two flags, then
        // nextFree at 56; the padding at 50 to 55 held nothing.
        #expect(size == 104 && stride == 104)
        #expect(at == 52 && next == 56)
    }
}
}
