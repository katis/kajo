// A size read before an allocation that waits
// (docs/modules/size-read-before-allocation.md). A primitive reads a slot
// count, a byte count or a class and then allocates. The slow way of an
// allocation may park for another worker's stop, and in it that worker may
// give the class another shape or exchange the object that was read. So an
// allocation that parked answers no object: it sets a word of its own worker
// and answers `.none`, and `primitiveSend` (the one place the interpreter and
// compiled code run a primitive in) runs the primitive again from its top.
// Nothing is refused, and the fast way of an allocation has nothing of it.
// A primitive that polls while it fills its own new object, or while it only
// reads, starts over the same way when a poll finds an object of it changed
// (`startOverAfterPoll`).
//
// It ends. A round is started over only by a park, so by another worker's
// stop that ran, and the next round needs no wait for the same object: a
// young one finds the room the collection made, an old one is the very object
// the round before was given (`offer`), when its class and count are still
// the ones asked for. They are not only when a change came between. (Giving
// an old object up instead would not end: in a heap with room for one such
// object each round waits for the collector to free the last round's, and
// parks in its stops. So this does not hold with the pending table full, when
// nothing can be offered, nor for several old objects made by one call, which
// has one offer.)
//
// Every word here is written and read by the worker's own thread alone.

/// The worker's words (`Worker.startOver`).
struct StartOverWords {
    /// The other workers' stops this worker parked in (`parkLocked`).
    var parks: UInt64 = 0
    /// An allocation of the primitive that runs parked and answered
    /// `.none`, or a poll of it found an object changed: run the primitive
    /// again.
    var wanted = false
    var way = AllocationWay.startsOver
    /// How often the primitive that runs has been started over.
    var rounds = 0
    var mostRounds = 0
    /// The pending root (marked as being built, so no walk answers it) of
    /// the old object the last round was given, or -1.
    var offered = -1
#if DEBUG
    /// `parks` when the primitive began, or last read its sizes.
    var parksAtRead: UInt64 = 0
    /// Scopes in which this worker must not park.
    var noStop = 0
#endif
}

/// What an allocation inside a primitive does when it parked.
enum AllocationWay: UInt8 {
    /// It answers no object and the primitive starts over.
    case startsOver
    /// The primitive has had an effect and cannot be run twice (or the
    /// allocation is no primitive's): it answers the object, whose size came
    /// from nothing a stop changes.
    case goesOn
    /// As `goesOn`, for an instance of a class whose slot count was read:
    /// it answers no object when the class has another shape now, and its
    /// caller reads the count again (`allocateInstanceNow`).
    case readsAgain
}

/// The broken variants (behind `NativeTierConfig`'s one reference, so that
/// no offset of `VMConfig` moves). Never set outside tests.
struct StartOverTestSwitches: Sendable {
    /// An allocation that parked answers its object, as before the module.
    var placesAfterPark = false
    /// The old object of a round that starts over is given up, not offered.
    var oldNotOffered = false
    /// Not a broken variant: every allocation of a primitive that takes its
    /// slow way starts the primitive over once, parked or not.
    var everySlowWay = false
    /// An allocation after a primitive's effect starts it over all the same.
    var effectsRunAgain = false
    /// After a poll that parked a polled loop compares its objects' counts
    /// alone (`BodySeen`), as before the module.
    var pollsCompareCounts = false
    /// 123 copies its argument by the count it read before the polls of its
    /// receiver's copy, and does not look at it again.
    var argumentNotCompared = false
    /// An object changed in a poll fails the primitive that was copying or
    /// reading it, as before the module.
    var changedPollFails = false
    /// 134's needle that is not large is compared by its class and count alone
    /// after a poll that parked, as before the hash.
    var needleHashNotCompared = false
}

/// One slow allocation, from its start.
struct AllocationRound {
    let way: AllocationWay
    let parks: UInt64
    let format: ClassFormat
    let always: Bool
}

extension Machine {
    var startOverSwitches: StartOverTestSwitches {
        unsafe workerOf(state).pointee.vm.map { unsafe $0.pointee.config.startOverSwitches } ?? StartOverTestSwitches()
    }

    /// A slow allocation of a `cls` begins. Only one inside a primitive's
    /// call starts over: `doesNotUnderstand` and `createProcess` hold an
    /// object across theirs (`Worker.held`), `markedSend` says so.
    ///
    /// A wait may follow, so an offer nobody has taken yet ends here: a small
    /// old object kept across it could be relocated, and who takes one fills
    /// it with raw stores, which are for an object nobody else can name.
    func beginAllocationRound(_ cls: UInt64) -> AllocationRound {
        let w = unsafe workerOf(state), sw = startOverSwitches
        checkMayStop()
        withdrawOffer()
        unsafe w.pointee.startOver.wanted = false
        var way = unsafe w.pointee.primitiveMethod != 0 && w.pointee.held == 0 ? w.pointee.startOver.way : .goesOn
        if sw.effectsRunAgain && way != .startsOver, unsafe w.pointee.primitiveMethod != 0 && w.pointee.held == 0 { way = .startsOver }
        if sw.placesAfterPark { way = .goesOn }
        return AllocationRound(way: way, parks: unsafe w.pointee.startOver.parks, format: om.classFormat(cls),
                               always: unsafe sw.everySlowWay && way == .startsOver && w.pointee.startOver.rounds == 0)
    }

    /// The allocation parked, so its object must not be answered.
    func mustStartOver(_ r: AllocationRound) -> Bool {
        unsafe r.way == .startsOver && (r.always || workerOf(state).pointee.startOver.parks != r.parks)
    }

    /// Its class has another shape than when it began, so no object of the
    /// count asked for may be placed at all: one that does not fit its class
    /// refuses every later change of the class.
    func classChanged(_ r: AllocationRound, _ cls: UInt64) -> Bool {
        r.way != .goesOn && om.classFormat(cls) != r.format
    }

    func startOver() -> Oop {
        unsafe workerOf(state).pointee.startOver.wanted = true
        return .none
    }

    /// Start over with the old object `o` made: the next round's allocation
    /// of the same class and count takes it. With the pending table full it
    /// is garbage, well formed: nil or zero throughout.
    func startOver(offering o: Oop) -> Oop {
        withdrawOffer()
        if let vm = unsafe workerOf(state).pointee.vm, !startOverSwitches.oldNotOffered {
            unsafe workerOf(state).pointee.startOver.offered = registerPending(vm, o, building: true)
        }
        return startOver()
    }

    /// A poll that parked found an object changed that the running primitive
    /// copies from or reads, and it has written into nothing but its own new object
    /// `fresh` (or none yet): it starts over, `fresh` offered when it is still
    /// what was made (`whole`). The next round writes every slot or byte of
    /// it again. With nothing to offer an earlier round's offer ends here: it
    /// was held across these polls. The primitive answers `.none` after this.
    ///
    /// Each such round needs another stop that changed one of its objects.
    func startOverAfterPoll(_ fresh: Oop = .none, whole: Bool = false) {
        let w = unsafe workerOf(state)
        guard unsafe w.pointee.primitiveMethod != 0 && w.pointee.held == 0 && w.pointee.startOver.way == .startsOver,
              !startOverSwitches.changedPollFails else { return }
        if whole {
            _ = startOver(offering: fresh)
        } else {
            withdrawOffer()
            _ = startOver()
        }
    }

    /// The same for a primitive that only reads (120, 121, 122, 126, 134).
    /// False, for its loop to answer: it is not whole. Out of line: one call on
    /// a way that is slow already.
    @inline(never)
    func readChangedInPoll() -> Bool {
        startOverAfterPoll()
        return false
    }

    /// The old object the last round was given, if it is what is asked for.
    func takeOffer(_ cls: UInt64, count: Int, bytes: Bool) -> Oop {
        let o = offeredObject()
        if o == .none { return o }
        if om.classIndex(of: o) == cls && om.isBytes(o) == bytes && Int(om.count(of: o)) == count {
            endOffer()
            return o
        }
        withdrawOffer()
        return .none
    }

    private func offeredObject() -> Oop {
        let w = unsafe workerOf(state), h = unsafe w.pointee.startOver.offered
        guard h >= 0, let vm = unsafe w.pointee.vm else { return .none }
        return Oop(raw: unsafe vm.pointee.pendingSlots[h])
    }

    private func endOffer() {
        let w = unsafe workerOf(state)
        if let vm = unsafe w.pointee.vm { unsafe unregisterPending(vm, w.pointee.startOver.offered) }
        unsafe w.pointee.startOver.offered = -1
    }

    /// Nobody took it: garbage. A Symbol with no bytes yet becomes a String,
    /// as one made for nothing does, before a walk can answer it.
    func withdrawOffer() {
        let o = offeredObject()
        if o == .none { return }
        if om.classIndex(of: o) == WellKnown.symbol { discardSymbol(o) }
        endOffer()
    }

    /// `body` allocates after the primitive's effect.
    @inline(__always)
    func goingOn(_ way: AllocationWay = .goesOn, _ body: () -> Oop) -> Oop {
        let w = unsafe workerOf(state), was = unsafe w.pointee.startOver.way
        unsafe w.pointee.startOver.way = way
        let o = body()
        unsafe w.pointee.startOver.way = was
        return o
    }

    /// An instance of the fixed class `cls`, for a primitive that has had
    /// its effect: the slot count is read again when a stop changed it, so
    /// the object may have fewer slots than the caller last saw.
    func allocateInstanceNow(_ cls: UInt64, keeping extra: Oop) -> Oop {
        while true {
            let o = goingOn(.readsAgain) { allocate(cls, slots: om.classFormat(cls).namedSlots, keeping: extra) }
            let w = unsafe workerOf(state)
            if unsafe o != .none || !w.pointee.startOver.wanted { return o }
            unsafe w.pointee.startOver.wanted = false
        }
    }
}

/// `primitiveSend`: primitive `prim` answered `.none` because an allocation of
/// it parked. Run it again, its receiver and arguments where the send left
/// them, until none does.
@inline(never)
func primitiveAgain(_ s: StatePointer, _ prim: Int, _ argc: Int) -> Oop {
    let m = unsafe Machine(state: s), w = unsafe workerOf(s)
    var result = Oop.none
    while unsafe result == .none && w.pointee.startOver.wanted && s.pointee.exit == .running {
        unsafe w.pointee.startOver.wanted = false
        unsafe w.pointee.startOver.rounds += 1
        if let vm = unsafe w.pointee.vm { unsafe vm.count(.primitivesStartedOver) }
        unsafe s.pointee.readOnlyFailure = .none
        let sp = unsafe s.pointee.stackBase + s.pointee.regs.sp
        let call = unsafe PrimitiveCall(receiver: Oop(raw: (sp - argc).pointee), argc: argc,
                                        arg0: argc > 0 ? Oop(raw: (sp - argc + 1).pointee) : .none,
                                        arg1: argc > 1 ? Oop(raw: (sp - argc + 2).pointee) : .none)
        unsafe primitiveBegins(w)
        result = primitive(prim, m, call)
    }
    m.withdrawOffer()
    unsafe w.pointee.startOver.mostRounds = max(w.pointee.startOver.mostRounds, w.pointee.startOver.rounds)
    unsafe w.pointee.startOver.rounds = 0
    return result
}

// MARK: - the debug check
//
// In a debug build every allocation that answers an object to a primitive
// checks that its worker has not parked since the primitive began, and a
// primitive can say "no stop from here to there" round what it goes on with.
// A failure is the stop verifier's: a trap in a checked build, a count where a
// test asks for one. A release build has none of it: the functions are empty.

/// A primitive begins, or begins again.
@inline(__always)
func primitiveBegins(_ w: WorkerPointer) {
#if DEBUG
    unsafe w.pointee.startOver.parksAtRead = w.pointee.startOver.parks
#endif
}

extension Machine {
    /// The primitive polled, and reads what it allocates by after this.
    @inline(__always)
    func sizesReadFromHere() {
#if DEBUG
        unsafe primitiveBegins(workerOf(state))
#endif
    }

    /// `o`, about to be answered by an allocation.
    @inline(__always)
    func checkedAnswer(_ o: Oop) -> Oop {
#if DEBUG
        if o != .none { checkNoParkSinceRead() }
#endif
        return o
    }

    /// No stop until `noStopEnds`: a park, a poll between chunks of work or
    /// an allocation's slow way inside is a failure, whether or not a stop
    /// is asked for just then.
    @inline(__always)
    func noStopBegins() {
#if DEBUG
        unsafe workerOf(state).pointee.startOver.noStop += 1
#endif
    }

    @inline(__always)
    func noStopEnds() {
#if DEBUG
        unsafe workerOf(state).pointee.startOver.noStop -= 1
#endif
    }

    /// Here the worker may park.
    @inline(__always)
    func checkMayStop() {
#if DEBUG
        if let vm = unsafe workerOf(state).pointee.vm { unsafe checkMayPark(vm, workerOf(state)) }
#endif
    }

#if DEBUG
    @inline(never)
    private func checkNoParkSinceRead() {
        let w = unsafe workerOf(state)
        guard let vm = unsafe w.pointee.vm, unsafe w.pointee.primitiveMethod != 0 && w.pointee.held == 0
              && w.pointee.startOver.way == .startsOver && w.pointee.startOver.parks != w.pointee.startOver.parksAtRead else { return }
        unsafe verifierFailed(vm, .stopVerifierFailures, "an allocation answers an object after a stop since its primitive read the size")
    }
#endif
}

@inline(__always)
func checkMayPark(_ vm: VMPointer, _ w: WorkerPointer) {
#if DEBUG
    if unsafe w.pointee.startOver.noStop != 0 {
        unsafe verifierFailed(vm, .stopVerifierFailures, "a worker may park where its primitive said no stop")
    }
#endif
}

extension VM {
    /// Tests: the most rounds after its first that one call of a primitive
    /// took. In a host stop's order after every worker's last.
    var mostStartOverRounds: Int {
        inspect { _ in unsafe (0..<state.pointee.workerCount).map { unsafe state.worker($0).pointee.startOver.mostRounds }.max() ?? 0 }
    }
}
