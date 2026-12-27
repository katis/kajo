// Calling C, part 4a (docs/modules/ffi-call-price.md, docs/models/
// young-collection.md "the fast way"): a call leaves and comes back with no
// mutex while no stop is requested and no round is open. Each test holds a
// thread at a point of the fast way (`ForeignAwaySeam`: between a store and
// its load, on the worker's side and on the stopper's or the opener's) and
// does the thing that must not go wrong there. The broken variants are
// `ForeignTestSwitches`' `fast...` and `recordNoSecondLook`; the test
// switch `awayMutexWay` (and `KAJO_AWAY_MUTEX=1`, every switches made) is
// the mutex way, part 3's code whole.

import Foundation
import Synchronization
import Testing
import ForeignTestFunctions
import KajoForeign
@testable import KajoCompiler
@testable import KajoVM

/// A hold at one point of the fast way: the first thread that reaches the
/// point while the hold is armed waits there until the test opens it (at
/// most `awayBound`). A hold made with `waits: false` only records.
final class FastHold: @unchecked Sendable {
    let point: AwaySeamPoint
    let waits: Bool
    let armed = Atomic<Bool>(false)
    let reached = Atomic<Int>(0)
    let held = Atomic<Bool>(false)
    let who = Atomic<Int>(-1)
    let opened = Atomic<Bool>(false)
    /// Only this worker (or stopper) index, when not -1.
    let only: Atomic<Int>
    /// Only when this answers true for the worker (set before `arm`).
    nonisolated(unsafe) var filter: (@Sendable (Int) -> Bool)? = nil

    init(_ point: AwaySeamPoint, waits: Bool = true, only: Int = -1) {
        self.point = point
        self.waits = waits
        self.only = Atomic(only)
    }

    func arm() { armed.store(true, ordering: .sequentiallyConsistent) }
    func open() { opened.store(true, ordering: .sequentiallyConsistent) }

    /// Wait until a thread reached the point; answers whether one did.
    func waitReached(_ bound: Double = awayBound, margin: String) -> Bool {
        let t0 = Date()
        while reached.load(ordering: .sequentiallyConsistent) == 0 {
            if Date().timeIntervalSince(t0) > bound { return false }
            usleep(200)
        }
        if bound >= awayBound { printLargestMargin(margin, .deadline, value: Date().timeIntervalSince(t0), bound: bound) }
        return true
    }

    func at(_ who: Int) {
        let o = only.load(ordering: .relaxed)
        if o >= 0 && o != who { return }
        if armed.load(ordering: .sequentiallyConsistent), let f = filter, !f(who) { return }
        guard armed.exchange(false, ordering: .sequentiallyConsistent) else { return }
        self.who.store(who, ordering: .sequentiallyConsistent)
        if waits { held.store(true, ordering: .sequentiallyConsistent) }
        reached.wrappingAdd(1, ordering: .sequentiallyConsistent)
        guard waits else { return }
        let t0 = Date()
        while !opened.load(ordering: .sequentiallyConsistent) && Date().timeIntervalSince(t0) < awayBound { usleep(100) }
        held.store(false, ordering: .sequentiallyConsistent)
    }
}

/// The holds of one test, and the seam that reaches them (the context is
/// this object unretained: the test keeps it for the VM's life).
final class FastSeams: @unchecked Sendable {
    let holds: [FastHold]
    init(_ holds: [FastHold]) { self.holds = holds }

    var seam: ForeignAwaySeam {
        ForeignAwaySeam(hook: { ctx, who, point in
            let s = Unmanaged<FastSeams>.fromOpaque(ctx!).takeUnretainedValue()
            for h in s.holds where h.point.rawValue == point { h.at(who) }
        }, context: UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()))
    }
}

/// What a stop's block saw (`aWorkerPastItsFastDoorIsWaitedFor`).
final class BlockSeen: @unchecked Sendable {
    let heldAtBlock = Atomic<Bool>(false)
    let insideInBlock = Atomic<Bool>(false)
    let who = Atomic<Int>(-1)
}

/// Where a test holds a thread while a stop is asked for.
enum FastPlace: String, CaseIterable, Sendable {
    /// The worker between its store of "away" and its flag load.
    case workerAway
    /// The stopper between its store of the bit and its read of the words,
    /// while the worker leaves.
    case stopperAway
    /// The worker between its store of "back" and its flag load.
    case workerBack
    /// The stopper between its store and its read, while the worker comes
    /// back.
    case stopperBack
}

extension ForeignCSuites {
    @Suite(.serialized) struct ForeignFastWayTests {
        func until(_ bound: Double = awayBound, _ cond: () -> Bool) -> Bool {
            let t0 = Date()
            while !cond() {
                if Date().timeIntervalSince(t0) > bound { return false }
                usleep(200)
            }
            return true
        }

        /// The mutex way (`awayMutexWay`, the test switch both ways of the
        /// suites use): a call goes away through part 3's code and the
        /// worker's word stays "inside", its call read under the mutex
        /// (number 0); the fast way stores "away" with the call's number.
        @Test(arguments: [false, true])
        func theMutexWayIsPart3sCode(mutexWay: Bool) throws {
            let first = FastHold(.awayStored, waits: false)
            let seams = FastSeams([first])
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = mutexWay
            sw.awaySeam = seams.seam
            let c = try FastCase(sw, [first])
            defer { c.close() }
            let vm = c.vm
            first.arm()
            let p = try c.spawn("FT hold. 0")
            try c.need("C holds the call", until { kt_holding() == 1 })
            var word: UInt64 = 0, call: (name: String, number: UInt64)?
            for k in 1...2 where vm.vm.awayCall(k) != nil {
                word = vm.vm.awayWordForTest(k)
                call = vm.vm.awayCallForTest(k)
            }
            kt_release()
            c.end(margin: "foreign.fast.mutex.end")
            vm.release(p)
            print("foreign fast mutexWay=\(mutexWay) word=\(word) call=\(String(describing: call)) fastSeamReached=\(first.reached.load(ordering: .relaxed))")
            #expect(call?.name == "kt_hold")
            if mutexWay {
                #expect(word & 3 == 0 && call?.number == 0 && first.reached.load(ordering: .relaxed) == 0)
            } else {
                #expect(word & 3 == 1 && call?.number == word >> 2 && first.reached.load(ordering: .relaxed) == 1)
            }
        }

        /// A stop asked for while a thread is held between a store and its
        /// load, on each side of each pair: the stop does not wait for the
        /// call (it returns while C holds it, or while the worker is held
        /// on its way out), and it does not run beside the worker (a worker
        /// on its way back waits at the door: the stop's block never begins
        /// while the worker is held past its flag load, and the stop
        /// verifier, on, finds no worker that came back during the work).
        @Test(arguments: FastPlace.allCases)
        func aStopWhileAThreadIsBetweenItsStoreAndItsLoad(_ place: FastPlace) throws {
            let worker = FastHold(place == .workerAway ? .awayStored : place == .stopperAway ? .recordWritten : .backStored)
            let stopper = FastHold(.stopperBetween)
            let waits = FastHold(.stopperWaits, waits: false)
            let seams = FastSeams([worker, stopper, waits])
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false  // the fast way, whatever KAJO_AWAY_MUTEX says
            sw.awaySeam = seams.seam
            let c = try FastCase(sw, [worker, stopper, waits])
            defer { c.close() }
            let vm = c.vm
            kt_count_reset()
            let slow0 = vm.vm.counters[.foreignAwaySlow], door0 = vm.vm.counters[.foreignDoorSlow]
            let leaving = place == .workerAway || place == .stopperAway
            if leaving { worker.arm() }
            let p = try c.spawn("FT hold. FT count. 0")
            if leaving {
                try c.need("the worker at its point", worker.waitReached(margin: "foreign.fast.place.\(place.rawValue).worker"))
            } else {
                try c.need("C holds the call", until { kt_holding() == 1 })
                if place == .workerBack { worker.arm() }
            }
            var stopReturned = false, whileHeld = false, waited = false
            var stop: (within: (Double) -> Bool, after: (Double) -> Bool)
            switch place {
            case .workerAway:
                // The stopper reads "away": it does not wait for the worker.
                stop = onAnotherThread { vm.vm.inspect { _ in () } }
                stopReturned = stop.within(awayPrompt)
                whileHeld = worker.held.load(ordering: .sequentiallyConsistent)
                worker.open()
            case .stopperAway:
                stopper.arm()
                stop = onAnotherThread { vm.vm.inspect { _ in () } }
                try c.need("the stopper at its point", stopper.waitReached(margin: "foreign.fast.place.stopperAway.stopper"))
                // The worker stores "away" and reads the bit: it takes the
                // mutex (held by the stopper) to wake it.
                worker.open()
                usleep(50_000)
                stopper.open()
                stopReturned = stop.within(awayPrompt)
                whileHeld = true
            case .workerBack:
                waits.arm()
                kt_release()
                try c.need("the worker at its point", worker.waitReached(margin: "foreign.fast.place.workerBack.worker"))
                stop = onAnotherThread { vm.vm.inspect { _ in () } }
                // The stopper reads "back" and waits for the worker.
                waited = waits.waitReached(awayPrompt, margin: "")
                whileHeld = !stop.within(0.3)
                worker.open()
                stopReturned = stop.after(awayPrompt)
            case .stopperBack:
                stopper.arm()
                stop = onAnotherThread { vm.vm.inspect { _ in () } }
                try c.need("the stopper at its point", stopper.waitReached(margin: "foreign.fast.place.stopperBack.stopper"))
                // The worker stores "back", reads the bit and goes to the
                // door (the mutex, held by the stopper).
                kt_release()
                usleep(50_000)
                stopper.open()
                stopReturned = stop.within(awayPrompt)
                whileHeld = true
            }
            if leaving {
                try c.need("C holds the call", until { kt_holding() == 1 })
                kt_release()
            }
            c.end(margin: "foreign.fast.place.\(place.rawValue).end")
            let answer = vm.result(of: p)
            vm.release(p)
            let slow = vm.vm.counters[.foreignAwaySlow] - slow0, door = vm.vm.counters[.foreignDoorSlow] - door0
            let verifier = vm.vm.counters[.stopVerifierFailures]
            print("foreign fast place=\(place.rawValue) stopReturned=\(stopReturned) whileHeld=\(whileHeld) stopperWaited=\(waited) awaySlow=\(slow) doorSlow=\(door) count=\(kt_count_now()) verifierFailures=\(verifier) answer=\(String(describing: answer))")
            #expect(stopReturned && whileHeld && verifier == 0 && answer == .int(0) && kt_count_now() == 1)
            switch place {
            case .workerAway: break
            case .stopperAway: #expect(slow == 1, "the worker did not take the mutex after its load: \(slow)")
            case .workerBack: #expect(waited && door == 1, "waited=\(waited) door=\(door)")
            case .stopperBack: #expect(door == 1, "door=\(door)")
            }
        }

        /// The broken variants of the stopper's side and of "back": the
        /// worker is held at its fast door (its flag load read 0) when a
        /// stop is asked for. The stop must wait for it: the stop's block
        /// never begins while the worker is held there. Broken
        /// (`fastStopperLoadsFirst`: the stopper read "away" before its
        /// store; `fastBackReadAsAway`: it counts "back" as away) the block
        /// begins with the worker held, and the worker, let go inside the
        /// block, is inside while the stop's work runs. The stop verifier
        /// would trap on that; the broken cases run with it off.
        @Test(arguments: ["fixed", "stopperLoadsFirst", "backReadAsAway"])
        func aWorkerPastItsFastDoorIsWaitedFor(_ variant: String) throws {
            let worker = FastHold(.fastDoor)
            let stopper = FastHold(.stopperBetween)
            let waits = FastHold(.stopperWaits, waits: false)
            let seams = FastSeams([worker, stopper, waits])
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false  // the fast way, whatever KAJO_AWAY_MUTEX says
            sw.fastStopperLoadsFirst = variant == "stopperLoadsFirst"
            sw.fastBackReadAsAway = variant == "backReadAsAway"
            sw.awaySeam = seams.seam
            let c = try FastCase(sw, [worker, stopper, waits], verify: variant == "fixed" ? nil : .off)
            defer { c.close() }
            let vm = c.vm
            kt_count_reset()
            let p = try c.spawn("FT hold. FT count. 0")
            try c.need("C holds the call", until { kt_holding() == 1 })
            let seen = BlockSeen()
            let block: @Sendable () -> Void = {
                seen.heldAtBlock.store(worker.held.load(ordering: .sequentiallyConsistent), ordering: .relaxed)
                worker.open()
                usleep(200_000)
                let i = seen.who.load(ordering: .relaxed)
                seen.insideInBlock.store(i >= 0 && vm.vm.awayWordForTest(i) & 3 == 0, ordering: .relaxed)
            }
            var stop: (within: (Double) -> Bool, after: (Double) -> Bool)
            if variant == "stopperLoadsFirst" {
                // The stopper reads the word ("away": C holds the call) and
                // is held before its store; the worker comes back meanwhile,
                // reads the flag 0 and is held at its fast door.
                stopper.arm()
                stop = onAnotherThread { vm.vm.withWorldStopped { block() } }
                try c.need("the stopper at its point", stopper.waitReached(margin: "foreign.fast.door.stopper"))
                worker.arm()
                kt_release()
                try c.need("the worker at its point", worker.waitReached(margin: "foreign.fast.door.worker"))
                seen.who.store(worker.who.load(ordering: .relaxed), ordering: .relaxed)
                stopper.open()
            } else {
                worker.arm()
                kt_release()
                try c.need("the worker at its point", worker.waitReached(margin: "foreign.fast.door.worker"))
                seen.who.store(worker.who.load(ordering: .relaxed), ordering: .relaxed)
                waits.arm()
                stop = onAnotherThread { vm.vm.withWorldStopped { block() } }
                // Fixed: the stopper reads "back" and waits; the worker is
                // let go and parks at its next poll.
                if waits.waitReached(2, margin: "") { worker.open() }
            }
            let ended = stop.after(awayBound)
            worker.open()
            c.end(margin: "foreign.fast.door.end")
            vm.release(p)
            let heldAtBlock = seen.heldAtBlock.load(ordering: .relaxed), insideInBlock = seen.insideInBlock.load(ordering: .relaxed)
            print("foreign fast door variant=\(variant) heldAtBlock=\(heldAtBlock) insideInBlock=\(insideInBlock) stopperWaited=\(waits.reached.load(ordering: .relaxed)) ended=\(ended)")
            #expect(ended)
            if variant == "fixed" {
                #expect(!heldAtBlock, "the stop's work began while the worker was held past its flag load")
            } else {
                #expect(heldAtBlock && insideInBlock, "the broken variant did not run the stop beside the worker")
            }
        }

        /// The worker's side, coming back (`fastNoLoadAfterBack`): C returns
        /// during a host stop. Fixed, the worker reads the bit and waits at
        /// the door: nothing after the call runs during the stop. Broken, it
        /// goes on: its next call is made during the stop (its send parks it
        /// after the call primitive's own count, the call's count is the
        /// check). The broken case runs with the stop verifier off.
        @Test(arguments: [false, true])
        func aCallThatComesBackDuringAStopReadsTheBit(broken: Bool) throws {
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false  // the fast way, whatever KAJO_AWAY_MUTEX says
            sw.fastNoLoadAfterBack = broken
            let c = try FastCase(sw, verify: broken ? .off : nil)
            defer { c.close() }
            let vm = c.vm
            let p = try c.spawn("FT hold. FT count. 0")
            try c.need("C holds the call", until { kt_holding() == 1 })
            kt_count_reset()
            let door0 = vm.vm.counters[.foreignDoorSlow]
            var callsInStop: UInt64 = 99
            vm.vm.withWorldStopped {
                let calls0 = vm.vm.counters[.foreignCalls]
                kt_release()
                usleep(300_000)
                callsInStop = vm.vm.counters[.foreignCalls] - calls0
            }
            c.end(margin: "foreign.fast.back.end")
            vm.release(p)
            let door = vm.vm.counters[.foreignDoorSlow] - door0
            print("foreign fast back broken=\(broken) callsInStop=\(callsInStop) doorSlow=\(door) count=\(kt_count_now())")
            if broken {
                #expect(callsInStop >= 1, "the broken variant did not go on during the stop: \(callsInStop)")
            } else {
                #expect(callsInStop == 0 && door >= 1 && kt_count_now() == 1, "\(callsInStop) \(door)")
            }
        }

        /// The worker's side, leaving (`fastNoLoadAfterAway`): the worker is
        /// held before its store of "away" while a stop is asked for; the
        /// stopper reads it "inside", counts it and waits on the condition.
        /// Fixed, the worker's load sees the bit and it wakes the stopper:
        /// the stop returns while C holds the call. Broken, nobody wakes the
        /// stopper: it returns only after C returns (the door wakes it).
        @Test(arguments: [false, true])
        func aCallThatGoesAwayUnderAStopperWakesIt(broken: Bool) throws {
            let worker = FastHold(.recordWritten)
            let stored = FastHold(.awayStored, waits: false)
            let waits = FastHold(.stopperWaits, waits: false)
            let seams = FastSeams([worker, stored, waits])
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false  // the fast way, whatever KAJO_AWAY_MUTEX says
            sw.fastNoLoadAfterAway = broken
            sw.awaySeam = seams.seam
            let c = try FastCase(sw, [worker, stored, waits])
            defer { c.close() }
            let vm = c.vm
            stored.arm()
            worker.arm()
            let p = try c.spawn("FT hold. 0")
            try c.need("the worker at its point", worker.waitReached(margin: "foreign.fast.away.worker"))
            waits.arm()
            let stop = onAnotherThread { vm.vm.inspect { _ in () } }
            let stopperWaited = waits.waitReached(awayPrompt, margin: "")
            worker.open()
            let returnedWhileHeld = stop.within(broken ? 1 : awayPrompt)
            try c.need("C holds the call", until { kt_holding() == 1 })
            let heldThroughout = !returnedWhileHeld || kt_holding() == 1
            kt_release()
            let ended = returnedWhileHeld || stop.after(awayBound)
            c.end(margin: "foreign.fast.away.end")
            vm.release(p)
            print("foreign fast away broken=\(broken) stopperWaited=\(stopperWaited) returnedWhileHeld=\(returnedWhileHeld) ended=\(ended) awaySlow=\(vm.vm.counters[.foreignAwaySlow])")
            #expect(stopperWaited && ended && heldThroughout)
            if broken {
                #expect(!returnedWhileHeld, "the broken variant's stop returned while C held the call")
            } else {
                #expect(returnedWhileHeld, "the stop did not return while C held the call")
            }
        }

        /// The record read with no mutex (`recordNoSecondLook`): a reader is
        /// held after its first look at the worker's word (C holds call n,
        /// `kt_hold`); the worker comes back and is held after it wrote
        /// call n + 1's record (`kt_count`) and before its store of "away".
        /// Fixed, the second look finds the word changed and the reading is
        /// dropped (no call, or `kt_hold`). Broken, the reader takes call n
        /// with call n + 1's function.
        @Test(arguments: [false, true])
        func aReadingOfACallIsOfOneCall(broken: Bool) throws {
            let first = FastHold(.awayStored, waits: false)
            let reader = FastHold(.readerFirstLook)
            let worker = FastHold(.recordWritten)
            let seams = FastSeams([first, reader, worker])
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false  // the fast way, whatever KAJO_AWAY_MUTEX says
            sw.recordNoSecondLook = broken
            sw.awaySeam = seams.seam
            let c = try FastCase(sw, [first, reader, worker])
            defer { c.close() }
            let vm = c.vm
            first.arm()
            let p = try c.spawn("FT hold. FT count. 0")
            try c.need("C holds the call", until { kt_holding() == 1 })
            let i = first.who.load(ordering: .relaxed)
            try #require(i >= 0)
            reader.only.store(i, ordering: .relaxed)
            reader.arm()
            let reading = Mutex<(name: String, number: UInt64)?>(nil)
            let r = onAnotherThread { reading.withLock { $0 = vm.vm.awayCallForTest(i) } }
            try c.need("the reader at its point", reader.waitReached(margin: "foreign.fast.record.reader"))
            worker.arm()
            kt_release()
            try c.need("the worker at its point", worker.waitReached(margin: "foreign.fast.record.worker"))
            reader.open()
            let read = r.after(awayBound)
            worker.open()
            c.end(margin: "foreign.fast.record.end")
            vm.release(p)
            let got = reading.withLock { $0 }
            print("foreign fast record broken=\(broken) worker=\(i) read=\(read) reading=\(String(describing: got))")
            #expect(read)
            if broken {
                #expect(got?.name == "kt_count", "the broken variant read \(String(describing: got))")
            } else {
                #expect(got == nil || got?.name == "kt_hold", "a reading of call \(got?.number ?? 0) named \(got?.name ?? "?")")
            }
        }

        /// Calls of 0 ns follow each other on one worker (`kt_neg8` on odd
        /// calls, `kt_max8` on even ones) while readers read its call with
        /// no mutex (the watcher's and primitive 179's function) and
        /// another Process asks it to terminate (`terminate` reads the same
        /// record): every reading is of one call, whole: every reading of
        /// one call's number names the same function. (The number counts
        /// only the calls made the fast way: a call made the mutex way while
        /// a young round is open, the Kajo reader's Strings open them, does
        /// not move it, so the number's parity does not say the function;
        /// the release build's first run read 5 "wrong" by parity, each a
        /// flip after such a call.)
        @Test func readingsOfCallsBackToBackAreWhole() throws {
            let first = FastHold(.awayStored, waits: false)
            let seams = FastSeams([first])
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false  // the fast way, whatever KAJO_AWAY_MUTEX says
            sw.awaySeam = seams.seam
            let c = try FastCase(sw, [first], workers: 3)
            defer { c.close() }
            let vm = c.vm
            _ = try fev(vm, "FT box at: 3 put: false. FT box at: 2 put: nil. 0")
            first.arm()
            let p = try c.spawn("""
            FT box at: 4 put: ProcessorScheduler activeProcess. FT hold.
            [(FT box at: 3) == true] whileFalse: [FT neg8. FT max8]. 0
            """)
            try c.need("C holds the call", until { kt_holding() == 1 })
            let i = first.who.load(ordering: .relaxed)
            // A reader in Kajo: primitive 179, the function `terminate`
            // names for a Process in C.
            let q = try c.spawn("""
            | n bad | n := 0. bad := 0.
            [(FT box at: 3) == true] whileFalse: [| s | s := Foreign primCallOf: (FT box at: 4).
                (s isNil or: [s = 'kt_neg8' or: [s = 'kt_max8' or: [s = 'kt_hold']]]) ifFalse: [bad := bad + 1]. n := n + 1].
            FT box at: 2 put: bad. n
            """)
            kt_release()
            // The number of kt_hold's call: the loop's calls follow it.
            let base = vm.vm.awayWordForTest(i) >> 2
            var readings = 0, empty = 0, wrong: [String] = []
            var named: [UInt64: String] = [:]
            // Calling C, part 4e, step 0a: the readings are waited for (a
            // count), not two seconds of wall clock: beside load the calling
            // Process may hardly run in two seconds (6 readings in one tier).
            // The wait gives up only when the calls stop moving for
            // `quietBound` (the call's number is the progress) or past the
            // ceiling, and says which.
            let wanted = 400, quietBound = 60.0, ceiling = 600.0
            let t0 = Date()
            var lastNumber = base, lastMove = Date(), gaveUp = ""
            while readings < wanted {
                let now = Date()
                if now.timeIntervalSince(t0) > ceiling { gaveUp = "ceiling"; break }
                if now.timeIntervalSince(lastMove) > quietBound { gaveUp = "quiet"; break }
                let number = vm.vm.awayWordForTest(i) >> 2
                if number != lastNumber { lastNumber = number; lastMove = now }
                guard let c = vm.vm.awayCallForTest(i) else { empty += 1; continue }
                readings += 1
                if c.number <= base { continue }
                if c.name != "kt_neg8" && c.name != "kt_max8" && wrong.count < 5 { wrong.append("\(c.number) \(c.name)") }
                if let was = named[c.number], was != c.name, wrong.count < 5 { wrong.append("\(c.number) \(was) and \(c.name)") }
                named[c.number] = c.name
            }
            printMargin("foreign.fast.readings.wait", .ceiling, value: Date().timeIntervalSince(t0), bound: ceiling)
            if !gaveUp.isEmpty {
                print("foreign fast readings: gave up (\(gaveUp)) at \(readings) of \(wanted) readings, the call's number \(lastNumber) (\(lastNumber - base) calls since the hold), \(empty) empty readings")
            }
            _ = try fev(vm, "FT box at: 3 put: true. 0")
            c.end(margin: "foreign.fast.readings.end")
            let kajoReadings = vm.result(of: q)
            let bad = try fev(vm, "FT box at: 2")
            vm.release(p)
            vm.release(q)
            print("foreign fast readings worker=\(i) readings=\(readings) calls=\(named.count) empty=\(empty) wrong=\(wrong) kajoReadings=\(String(describing: kajoReadings)) kajoBad=\(bad)")
            #expect(readings > 100 && wrong.isEmpty && bad == "0", "\(readings) readings, wrong \(wrong), bad \(bad), gave up: \(gaveUp.isEmpty ? "no" : gaveUp)")
        }

        /// A round opened while a worker is between its store and its load,
        /// on its way out and back, and while the opener is between its
        /// store and its read: B allocates through collections of its own
        /// nursery while A holds a young Array (B's) only in its stack
        /// across a call. The stack is scanned (by the proxy or by A): the
        /// Array is whole after the call (A answers 42); the collections
        /// went on while the thread was held.
        @Test(arguments: ["workerAway", "workerBack", "openerAway", "openerBack"])
        func aRoundWhileAThreadIsBetweenItsStoreAndItsLoad(_ place: String) throws {
            let worker = FastHold(place == "workerAway" ? .awayStored : place == "openerAway" ? .recordWritten : .backStored)
            let opener = FastHold(.openerStored)
            let seams = FastSeams([worker, opener])
            var sw = ForeignTestSwitches()
            sw.awayMutexWay = false  // the fast way, whatever KAJO_AWAY_MUTEX says
            sw.awaySeam = seams.seam
            let c = try FastCase(sw, [worker, opener])
            defer { c.close() }
            let vm = c.vm
            let leaving = place.hasSuffix("Away")
            _ = try fev(vm, "FT box at: 1 put: nil. FT box at: 3 put: false. 0")
            kt_gate_reset()
            // B polls the gate in C too: the hold is A's, the worker whose
            // record names kt_hold.
            worker.filter = { [vm] i in vm.vm.callEntryNameForTest(i) == "kt_hold" }
            if leaving { worker.arm() }
            // B makes the Array (young, in B's nursery) and hands it to A;
            // A keeps it only in a temp across its call; B allocates (its
            // own nursery's collections, rounds every worker owes) once the
            // test opens the C gate (nothing is evaluated meanwhile: an
            // evaluation's compile allocates, and a round it opened while A
            // is held before its store would wait for A; the loaded
            // sanitizer run met that), until box 3.
            let b = try c.spawn("""
            | x | x := Array new: 8. x at: 1 put: 40. x at: 8 put: 2. FT box at: 1 put: x. x := nil.
            [FT gate = 0] whileTrue: [ProcessorScheduler yield].
            [(FT box at: 3) == true] whileFalse: [Array new: 100]. 0
            """)
            let a = try c.spawn("""
            | x | [(FT box at: 1) isNil] whileTrue: [ProcessorScheduler yield].
            x := FT box at: 1. FT box at: 1 put: nil.
            FT hold. (x at: 1) + (x at: 8)
            """)
            if leaving {
                try c.need("the worker at its point", worker.waitReached(margin: "foreign.fast.round.\(place).worker"))
            } else {
                try c.need("C holds the call", until { kt_holding() == 1 })
            }
            let y0 = vm.vm.youngTotals.collections
            if place == "openerAway" || place == "openerBack" { opener.arm() }
            kt_gate_open()
            switch place {
            case "workerAway":
                // Rounds open while A is held after "away": each reads it
                // away and scans its stack by proxy.
                _ = until(awayPrompt) { vm.vm.youngTotals.collections - y0 >= 3 }
                worker.open()
                try c.need("C holds the call", until { kt_holding() == 1 })
            case "openerAway":
                try c.need("the opener at its point", opener.waitReached(margin: "foreign.fast.round.openerAway.opener"))
                // A stores "away", reads the count and takes the mutex (held
                // by the opener) to do the round itself; the opener reads
                // it away and does it by proxy: one of the two.
                worker.open()
                usleep(50_000)
                opener.open()
                try c.need("C holds the call", until { kt_holding() == 1 })
            case "workerBack":
                _ = until(awayPrompt) { vm.vm.youngTotals.collections - y0 >= 3 }
                worker.arm()
                kt_release()
                try c.need("the worker at its point", worker.waitReached(margin: "foreign.fast.round.workerBack"))
                // A round opened now reads A back and counts it: it waits
                // for A, which acknowledges at its first poll after the door.
                usleep(300_000)
                worker.open()
            default:
                try c.need("the opener at its point", opener.waitReached(margin: "foreign.fast.round.openerBack"))
                kt_release()
                usleep(50_000)
                opener.open()
            }
            usleep(200_000)
            // The one collection the test asserts is waited for: a round
            // the opener was held in ends when A has acknowledged it, and
            // under the thread sanitizer in a loaded run that took longer
            // than the 200 ms (young=0, the night of 2026-12-27).
            _ = until(awayPrompt) { vm.vm.youngTotals.collections - y0 >= 1 }
            let young = vm.vm.youngTotals.collections - y0
            if leaving { kt_release() }
            _ = try fev(vm, "FT box at: 3 put: true. 0")
            c.end(margin: "foreign.fast.round.\(place).end")
            let answer = vm.result(of: a)
            vm.release(a)
            vm.release(b)
            print("foreign fast round place=\(place) young=\(young) answer=\(String(describing: answer)) verifierFailures=\(vm.vm.counters[.stopVerifierFailures])")
            #expect(answer == .int(42) && young >= 1, "\(String(describing: answer)) young=\(young)")
        }
    }
}
