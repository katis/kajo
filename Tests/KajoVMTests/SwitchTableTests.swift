// The third review's small fixes, part 2, item 5 (verification.R4): every
// field of the six test-switch structs has a row here, naming the test that
// sets it, or how its broken variant is run by hand, or the option it is.
// A new switch without a row fails, and a row whose switch is gone fails
// ("A rule every member of a type must keep is kept by a test that reads
// the source", as ClosedShellCallsTests does for ShellVM).

import Foundation
import Testing

enum SwitchRow {
    /// The test file (a basename under Tests/) and the function in it that
    /// sets the switch.
    case test(String, String)
    /// A broken variant run by hand: the doc (under docs/) that says how,
    /// and what it must give.
    case byHand(String, String)
    /// Not a broken variant but a knob: the command-line option that sets
    /// it, and the doc that records its by-hand run.
    case option(String, String)
}

/// The six structs: file under Sources/KajoVM and name.
let switchStructs: [(file: String, name: String)] = [
    ("ObjectMemory/Config.swift", "TestSwitches"), ("Workers/VMConfig.swift", "VMTestSwitches"),
    ("Nursery/NurseryConfig.swift", "NurseryTestSwitches"), ("Marking/MarkingConfig.swift", "MarkingTestSwitches"),
    ("Relocation/RelocationConfig.swift", "RelocationTestSwitches"), ("YoungCollection/YoungConfig.swift", "YoungTestSwitches"),
    // The native tier's core, part 3: held by NativeTierConfig.
    ("Workers/VMConfig.swift", "NativeTierTestSwitches"),
    // The native tier, compiling in the process, part 2b: its own struct
    // behind NativeTierConfig.
    ("Workers/VMConfig.swift", "NativeCompileTestSwitches"),
    // Inlined sends, part 1a: its own struct behind NativeTierConfig.
    ("Workers/VMConfig.swift", "NativeDepTestSwitches"),
    // Calling C, part 1: its own struct behind NativeTierConfig's foreign.
    ("Foreign/ForeignEngine.swift", "ForeignTestSwitches"),
    // What a worker keeps across a stop: behind NativeTierConfig too.
    ("Workers/KeptWord.swift", "KeptTestSwitches"),
    // A primitive's checks and its own stop: behind NativeTierConfig too.
    ("Workers/OwnStop.swift", "OwnStopTestSwitches"),
    // A primitive whose allocation parked starts over: the same.
    ("Workers/StartOver.swift", "StartOverTestSwitches"),
    // The port table (docs/modules/port-table-linux.md): given to a table as
    // it is made; the process's own table on Linux has none set.
    ("Platform/PortTable.swift", "PortTableTestSwitches"),
]

let switchTable: [String: SwitchRow] = [
    "PortTableTestSwitches.keyedByThread": .test("PortTableTests.swift", "aThreadKeepsItsPortWhenTheOneBeforeItIsJoinedLate"),
    "PortTableTestSwitches.notesAnEndedThread": .test("PortTableTests.swift", "aCreatorDoesNotNoteAThreadThatHasEnded"),
    "TestSwitches.ignorePins": .test("CompactionTests.swift", "withoutThePinRuleThePinnedObjectMoves"),
    "TestSwitches.trustCountField": .test("LongBytesPrimitiveTests.swift", "aLongByteArrayIsIndexedPastTheCountField"),
    "TestSwitches.trustLongLength": .test("LongBytesTests.swift", "aLoaderThatTrustsTheLengthLetsItPassTheRun"),
    "TestSwitches.skipUnwindMarks": .test("ClosureTests.swift", "aNonLocalReturnRunsTheEnsureBlocksItCrosses"),
    "TestSwitches.superFromReceiverClass": .test("SendTests.swift", "superLooksUpFromTheMethodsClass"),
    "TestSwitches.lookupSkipsOwnClass": .test("LookupSelectorTests.swift", "theWholeImageAnswersAsTheScan"),
    "TestSwitches.fillsNotNoted": .test("LookupSelectorTests.swift", "aSendAfterAChangeFindsTheNewMethod"),
    "TestSwitches.flushKeepsSecondEntries": .test("LookupCacheTests.swift", "emptyingALineEmptiesBothEntries"),
    "TestSwitches.noNormalization": .test("NumberTests.swift", "largeIntegerResultsAreNormalized"),
    "TestSwitches.noBoundaryCheck": .test("StringTests.swift", "aPositionInsideAScalarFails"),
    "TestSwitches.pinWalkSkipsContext": .test("ObjectModelVMTests.swift", "contextMaterializationKeepsTheFramePin"),
    "TestSwitches.runBlind": .test("LargeObjectVMTests.swift", "largeRuntime"),
    "TestSwitches.noSmallFloatPath": .test("SmallFloatPathTests.swift", "theSmallFloatPathAnswersAsTheOldPath"),
    "TestSwitches.noFusion": .test("FusionTests.swift", "fusedInstructionsAnswerAsThePlainOnes"),
    // Stage 0: the rule turned off in the kernel's own test and in each way
    // to a method; the loader's and the install's in PrimitiveRuleTests.
    "TestSwitches.anyClassMayCarryAPrimitive": .test("KernelPrimitiveTests.swift", "everyWayToAMethodAsksTheRule"),
    "VMTestSwitches.keepResultRegister": .test("ProcessRootsTests.swift", "theResultRegisterIsClearedAtTermination"),
    "VMTestSwitches.countReleasedAsParked": .test("SafepointTests.swift", "backToBackStopsDoNotLetReleasedWorkersRun"),
    "VMTestSwitches.flushAfterStop": .test("ProcessRootsTests.swift", "registersAreFlushedBeforeEveryStop"),
    "VMTestSwitches.publishBeforeClearing": .test("ProcessRootsTests.swift", "aSuspendedProcessIsPublishedAfterClearingCurrent"),
    "VMTestSwitches.noBytePolls": .test("LongBytesMeasurement.swift", "longByteObjectsMeasured"),
    "VMTestSwitches.buildingPauseUs": .test("ZeroingTests.swift", "huntWhileZeroing"),
    "VMTestSwitches.walksSeeBuilding": .test("ZeroingTests.swift", "huntWhileZeroing"),
    "VMTestSwitches.slowPeek": .test("ZeroingTests.swift", "withoutTheMarkAStringIsSeenHalfFilled"),
    "VMTestSwitches.internNoKeepAlive": .test("SymbolInterningTests.swift", "secondLookupDuringMarking"),
    "VMTestSwitches.internNoSecondLookup": .test("SymbolInterningTests.swift", "internSymbolsRuntime"),
    "VMTestSwitches.internPublishBeforeFill": .test("SymbolInterningTests.swift", "lookupsDuringAnInsert"),
    "VMTestSwitches.internPauseUs": .test("SymbolInterningTests.swift", "lookupsDuringAnInsert"),
    "VMTestSwitches.internSlowAllocation": .test("SymbolInterningTests.swift", "internSymbolsRuntime"),
    "VMTestSwitches.symbolBucketMax": .test("SymbolTableFullTests.swift", "fullTableRuntime"),
    "VMTestSwitches.symbolFullFailsAtOnce": .test("SymbolTableFullTests.swift", "fullTableRuntime"),
    "VMTestSwitches.lateSignalsIgnoreEnd": .test("DelayEndTests.swift", "brokenVariantALateTimerTouchesTheFreedVM"),
    "VMTestSwitches.delaysOnGlobalQueue": .test("DelayQueueTests.swift", "theBrokenVariantsDelayWaitsForTheGlobalQueue"),
    "VMTestSwitches.publishWithoutRecheck": .test("LateBindingTests.swift", "forwardBeforePublication"),
    "VMTestSwitches.publishOutsideParticipation": .test("LateBindingTests.swift", "forwardAtCompare"),
    "VMTestSwitches.publishLineBeforeUnit": .test("LateBindingTests.swift", "unitAfterLine"),
    "KeptTestSwitches.stopIgnoresKept": .test("KeptAcrossStopsTests.swift", "withTheWordNotReadTheArgumentsAreFreed"),
    "KeptTestSwitches.forwardLeavesKept": .test("KeptAcrossStopsTests.swift", "aForwardRewritesAKeptWord"),
    "KeptTestSwitches.allocationSetsNoKept": .test("KeptAcrossStopsTests.swift", "withTheWordNotSetTheMainWorkersRoundsDoNotNameIt"),
    "KeptTestSwitches.keptLeftSet": .test("KeptAcrossStopsTests.swift", "theVerifierReportsAWordLeftSet"),
    "KeptTestSwitches.stopIgnoresHeld": .test("KeptAcrossStopsTests.swift", "aPerformsSelectorLivesThroughAnothersStop"),
    "KeptTestSwitches.heldNotReadBack": .test("KeptAcrossStopsTests.swift", "aNewProcessStartsWithTheMethodItsOwnWasForwardedTo"),
    "OwnStopTestSwitches.checksBeforeStop": .test("InstallInTheStopTests.swift", "withTheChecksBeforeTheStopEachOrderIsMissed"),
    "OwnStopTestSwitches.versionsNotHeld": .test("InstallInTheStopTests.swift", "withTheVersionsNotHeldACollectionFreesThem"),
    "OwnStopTestSwitches.rootedVersionsSkipped": .test("InstallInTheStopTests.swift", "aProcessBeingMadeRunsNoMethodTheClassLost"),
    "OwnStopTestSwitches.copiesForwarded": .test("InstallInTheStopTests.swift", "aMethodAWorkerHasACopyOfRefusesTheRedefinition"),
    "OwnStopTestSwitches.removedClassTakesMethods": .test("InstallInTheStopTests.swift", "aRemovedClassTakesNoMethod"),
    "StartOverTestSwitches.placesAfterPark": .test("SizeReadBeforeAllocationTests.swift", "withTheObjectPlacedAfterAParkTheOldSizeStands"),
    "StartOverTestSwitches.oldNotOffered": .test("SizeReadBeforeAllocationTests.swift", "anOldObjectIsOfferedToTheNextRound"),
    "StartOverTestSwitches.everySlowWay": .test("SizeReadBeforeAllocationTests.swift", "anEffectIsMadeOnce"),
    "StartOverTestSwitches.pollsCompareCounts": .test("SizeReadBeforeAllocationTests.swift", "aLongCopyBesideABecomeOfTheSameCount"),
    "StartOverTestSwitches.argumentNotCompared": .test("SizeReadBeforeAllocationTests.swift", "theArgumentOfAConcatenationBesideABecome"),
    "StartOverTestSwitches.changedPollFails": .test("SizeReadBeforeAllocationTests.swift", "aLongStringPrimitiveStartsOverInItsCopy"),
    "StartOverTestSwitches.needleHashNotCompared": .test("SizeReadBeforeAllocationTests.swift", "aNeedleOfTheSameCountStartsTheSearchOver"),
    "StartOverTestSwitches.eachStartsOver": .test("StartOverBoundTests.swift", "aStructuresCallThatMakesManyObjects"),
    "StartOverTestSwitches.aheadNotChecked": .test("StartOverBoundTests.swift", "whatWasMadeAheadIsLookedAtAgain"),
    "StartOverTestSwitches.plannedNotLooked": .test("StructureMakingTests.swift", "aClassThatChangesInAParkOfTheMaking"),
    "StartOverTestSwitches.walkSeesAhead": .test("StructureMakingTests.swift", "noWalkAnswersTheArrayBeingMade"),
    "StartOverTestSwitches.aheadStoredRaw": .test("ForeignStructureHoldTests.swift", "aNumberMadeAheadMovesWhileCHolds"),
    "StartOverTestSwitches.stopIgnoresOffered": .test("StartOverBoundTests.swift", "theOfferedWordIsReadAndRewritten"),
    "StartOverTestSwitches.forwardLeavesOffered": .test("StartOverBoundTests.swift", "theOfferedWordIsReadAndRewritten"),
    "StartOverTestSwitches.walkSeesOffered": .test("StartOverBoundTests.swift", "theOfferedWordIsReadAndRewritten"),
    "StartOverTestSwitches.roundIgnoresOffered": .test("StartOverBoundTests.swift", "aRoundReadsTheOfferedWord"),
    "StartOverTestSwitches.effectsRunAgain": .test("SizeReadBeforeAllocationTests.swift", "anEffectIsMadeOnce"),
    "NativeTierTestSwitches.primitiveMethodNotARoot": .byHand("docs/modules/primitive-stops.md",
        "KAJO_PRIMITIVE_METHOD_BROKEN=1 theBrokenVariantFreesTheMethodByHand: freed=true, then the read of the freed entry traps"),
    "NativeTierTestSwitches.nativeDeathKeepsLine": .test("RetirementTests.swift", "deathKeepsLine"),
    "NativeTierTestSwitches.nativeReuseWithoutCodeEpoch": .test("RetirementTests.swift", "retireInside"),
    "NativeTierTestSwitches.nativeReuseOnStopEpoch": .test("RetirementTests.swift", "retireInside"),
    "NativeTierTestSwitches.nativeDeathBeforeBound": .test("RetirementTests.swift", "deathBeforeBound"),
    "NativeTierTestSwitches.nativeReuseOneReading": .test("RetirementTests.swift", "retireBetweenUnits"),
    "NativeTierTestSwitches.nativeNoEpochLeave": .test("RetirementTests.swift", "nativeLoopRetirement"),
    "NativeTierTestSwitches.goOnIgnoresStops": .byHand("docs/modules/iphone-walk.md",
        "KAJO_GO_ON_BROKEN=1 theBrokenVariantResumesTheRetiredCallerByHand: the helper answers go on and k_prim resumes the retired caller through the trap"),
    "NativeCompileTestSwitches.holdRunTimeRequests": .test("NativeRequestKernelTests.swift", "kernelRequestRun"),
    "NativeCompileTestSwitches.nativeDeathLeavesRequest": .test("WeakRequestTests.swift", "withoutTheWeakRequestsRuleThePublisherReadsAFreedEntry"),
    "NativeCompileTestSwitches.nativeRequestReadOutside": .test("WeakRequestTests.swift", "withoutTheWeakRequestsRuleThePublisherReadsAFreedEntry"),
    "NativeCompileTestSwitches.nativeForwardLeavesRequest": .test("WeakRequestTests.swift", "forwardLeavesRound"),
    "NativeCompileTestSwitches.nativeVerifyEveryStop": .test("VerifierPlaceTests.swift", "verifierRuns"),
    "NativeCompileTestSwitches.jitFactsReadOutside": .test("JitTests.swift", "withTheFactsReadOutsideTheCompileThreadReadsAFreedEntry"),
    "NativeCompileTestSwitches.jitPublishIntoRetired": .test("JitTests.swift", "publishedIntoItsRetiredUnitALineNamesARetiredGroup"),
    "NativeCompileTestSwitches.jitRequestNoSlot": .test("HotTests.swift", "aRequestWithNoSlotReadsAFreedEntry"),
    "NativeCompileTestSwitches.jitBlocksAddedRaw": .test("BlocksWithMethodTests.swift", "withTheBlocksRawADeadBlockIsPublishedFreed"),
    "NativeCompileTestSwitches.jitNoFlushAfterPublication": .test("HotTests.swift", "withoutTheFlushABoundMethodInTheCacheIsNeverEntered"),
    "NativeCompileTestSwitches.jitEntryIgnoresStepping": .test("HotTests.swift", "theBrokenEntryWhileSteppingIsCounted"),
    "NativeCompileTestSwitches.jitEntryInsideNative": .test("HotTests.swift", "theBrokenEntryInsideNativeCodeIsCounted"),
    "NativeCompileTestSwitches.jitReportReadsOwn": .test("CompileRecordOwnerTests.swift", "ownerRound"),
    "ForeignTestSwitches.answerFails": .test("ForeignCallTests.swift", "anAnswerTheHeapCannotHoldEndsTheProcessAfterOneCall"),
    "ForeignTestSwitches.answerFailsSoftly": .test("ForeignCallTests.swift", "anAnswerTheHeapCannotHoldEndsTheProcessAfterOneCall"),
    "ForeignTestSwitches.keyNotRooted": .test("ForeignCallTests.swift", "withTheKeyNotKeptAliveANewBindingFindsTheOldFunction"),
    // Calling C, part 2, step 0 b: held in the suite (C's writes lost).
    "ForeignTestSwitches.heapPointerPassed": .test("ForeignCopyNeededTests.swift", "heldCall"),
    // Calling C, part 2, part 3: a short object passed where it lies.
    "ForeignTestSwitches.directForAny": .test("ForeignCopyNeededTests.swift", "heldCall"),
    // Calling C, part 2, part 6: a free that does not wait for the uses.
    "ForeignTestSwitches.usesNotCounted": .test("ForeignMemoryTests.swift", "freeWhileHeld"),
    // Calling C, part 2, part 7: a line used at any generation.
    "ForeignTestSwitches.cacheIgnoresGeneration": .test("ForeignCacheTests.swift", "staleLine"),
    // Calling C, part 2, part 4: a length not checked.
    "ForeignTestSwitches.lengthsNotChecked": .test("ForeignLengthTests.swift", "withTheLengthsNotCheckedCIsCalledPastTheBuffer"),
    // Calling C, part 3 (docs/modules/ffi-leave-vm.md): the away protocol's
    // broken variants and the tests' hooks.
    "ForeignTestSwitches.awayStillCounted": .test("ForeignAwayTests.swift", "aStopDuringAHeldCallReturnsAtOnce"),
    "ForeignTestSwitches.awayKeepsEpoch": .test("ForeignAwayTests.swift", "collectionsGoOnWhileACallIsHeld"),
    "ForeignTestSwitches.awayNoDoor": .test("ForeignAwayTests.swift", "aCallThatComesBackDuringAStopWaitsAtTheDoor"),
    "ForeignTestSwitches.beforeDoor": .test("ForeignAwayTests.swift", "aCallThatComesBackDuringAStopWaitsAtTheDoor"),
    "ForeignTestSwitches.awayNoZero": .test("RelocationTests.swift", "doorWindow"),
    "ForeignTestSwitches.awayNoFlush": .test("ForeignAwayHoldTests.swift", "aSendAfterACallRunsAMethodInstalledDuringIt"),
    "ForeignTestSwitches.awayNotScanned": .test("ForeignAwayHoldTests.swift", "aStackHeldOnlyByAnAwayWorkerIsScannedByProxy"),
    "ForeignTestSwitches.heldNotRefused": .test("ForeignAwayHoldTests.swift", "becomeOfAHeldBufferIsRefusedBothWays"),
    "ForeignTestSwitches.rootOnlyBuffers": .test("ForeignAwayHoldTests.swift", "anAddressNamedOnlyBy176sArrayKeepsItsMemory"),
    "ForeignTestSwitches.afterAway": .test("ForeignAwayTests.swift", "aCallThatComesBackDuringAStopWaitsAtTheDoor"),
    // The follow-up (docs/modules/ffi-leave-vm.md, "The follow-up").
    "ForeignTestSwitches.watcherBeforeSleep": .test("ForeignAwayFollowupTests.swift", "aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen"),
    "ForeignTestSwitches.watcherNoRecheck": .test("ForeignAwayFollowupTests.swift", "aCallThatGoesAwayWhileTheWatcherDecidesToSleepIsSeen"),
    "ForeignTestSwitches.signalsNotWatched": .test("ForeignAwayFollowupTests.swift", "aDelayFiresWhileEveryRunnerIsInC"),
    "ForeignTestSwitches.watcherTimedWhenExhausted": .test("ForeignAwayFollowupTests.swift", "withTheSparesUsedUpTheWatcherSleeps"),
    "ForeignTestSwitches.shutdownJoinsUntimed": .test("ForeignAwayFollowupTests.swift", "aCallEnteredAfterShutdownLookedIsBounded"),
    // Calling C, part 4d (docs/modules/ffi-main-thread.md): the main worker in C.
    "ForeignTestSwitches.shutdownIgnoresMain": .test("ForeignMainWorkerTests.swift", "aCloseWhileTheMainWorkerIsInCGivesUpByName"),
    "ForeignTestSwitches.watcherIgnoresWaitedWork": .test("ForeignSliceTests.swift", "theStartsWatcherMakesTheWorkWaitForABudgetCheck"),
    // The watcher's count across its sleep (docs/modules/watcher-count-across-sleep.md).
    "ForeignTestSwitches.watcherCountEndsAtSleep": .test("ForeignWaitedCountTests.swift", "theCountOutlivesTheWatchersSleep"),
    "ForeignTestSwitches.mainTurnUnbounded": .test("ForeignMainWorkerTests.swift", "aCloseWhileTheMainWorkerIsHeldInATurnGivesUpByName"),
    "ForeignTestSwitches.spawnStopsForItsId": .test("ForeignMainWorkerTests.swift", "aSpawnWhileTheMainWorkerIsHeldInAViewCallReturns"),
    "ForeignTestSwitches.noDeadlineAfterCall": .test("ForeignMainWorkerTests.swift", "aTurnOfCallsEndsAtItsDeadline"),
    "ForeignTestSwitches.mainThreadNotChecked": .test("ForeignMainThreadTests.swift", "aMarkedBindingOffTheMainWorkerIsRefused"),
    "ForeignTestSwitches.mainThreadThreadNotChecked": .test("ForeignMainThreadTests.swift", "aMainWorkerTurnedOffTheMainThreadRefusesAMarkedCall"),
    // Calling C, part 4a (docs/modules/ffi-call-price.md): the fast way's
    // broken variants, the mutex way and the tests' seam.
    "ForeignTestSwitches.awayMutexWay": .test("ForeignFastWayTests.swift", "theMutexWayIsPart3sCode"),
    "ForeignTestSwitches.fastNoLoadAfterAway": .test("ForeignFastWayTests.swift", "aCallThatGoesAwayUnderAStopperWakesIt"),
    "ForeignTestSwitches.fastNoLoadAfterBack": .test("ForeignFastWayTests.swift", "aCallThatComesBackDuringAStopReadsTheBit"),
    "ForeignTestSwitches.fastStopperLoadsFirst": .test("ForeignFastWayTests.swift", "aWorkerPastItsFastDoorIsWaitedFor"),
    "ForeignTestSwitches.fastBackReadAsAway": .test("ForeignFastWayTests.swift", "aWorkerPastItsFastDoorIsWaitedFor"),
    "ForeignTestSwitches.recordNoSecondLook": .test("ForeignFastWayTests.swift", "aReadingOfACallIsOfOneCall"),
    "ForeignTestSwitches.awayCountOnly": .test("ForeignParallelTests.swift", "workMadeReadyBesideAHeldFastCallGetsARunner"),
    "ForeignTestSwitches.watcherActsInStop": .test("ForeignParallelTests.swift", "theWatcherCountsNoCallSeenTwiceInAStop"),
    "ForeignTestSwitches.awaySeam": .test("ForeignFastWayTests.swift", "aStopWhileAThreadIsBetweenItsStoreAndItsLoad"),
    // Calling C from apps, part 3: a release image that looks a function up by name.
    "ForeignTestSwitches.releaseFindsByName": .test("ForeignReleaseTests.swift", "aReleaseImageCallsItsTablesFunctionsAndNoOther"),
    // Calling C, structures (docs/modules/ffi-structures.md).
    "ForeignTestSwitches.structureNeverStale": .test("ForeignStructureStaleTests.swift", "withNoStalenessTheOldLayoutIsUsed"),
    "ForeignTestSwitches.structureMadeAfter": .test("ForeignStructureHoldTests.swift", "atTheHeapsEndNoCallIsMadeInVain"),
    "ForeignTestSwitches.structureHeldLate": .test("ForeignStructureStaleTests.swift", "whatIsMadeAheadIsHeldFromTheStart"),
    "ForeignTestSwitches.resolveRootsLate": .test("ForeignResolveRootsTests.swift", "withTheRootsTakenAfterTheOpeningTheOldLayoutIsUsed"),
    "ForeignTestSwitches.whileOpening": .test("ForeignResolveRootsTests.swift", "changeWhileTheLibraryOpens"),
    "ForeignTestSwitches.structureComparedOnce": .test("ForeignStructureStaleTests.swift", "aClassThatChangesWhileTheCallMakesItsObjects"),
    // Calling C, part 4c (docs/modules/ffi-views-errno.md): a ByteSpan's
    // broken variants.
    "ForeignTestSwitches.spanWholeWords": .test("ForeignSpanTests.swift", "neighboursWrittenDuringTheCallSurviveTheCopyBack"),
    "ForeignTestSwitches.spanLengthOfObject": .test("ForeignSpanTests.swift", "aLengthIsCheckedAgainstTheSpansSize"),
    "ForeignTestSwitches.errnoAfterDoor": .test("ForeignErrnoTests.swift", "theNumberIsTheFunctionsWhateverRunsAfterIt"),
    // Part 4c's follow-up: the workers' own counts read from one worker.
    "ForeignTestSwitches.countersOneWorker": .test("ForeignCountsTests.swift", "eightCallersBuffersSpansAndErrnoAreCountedExactly"),
    "ForeignTestSwitches.spanSlotsUnused": .test("ForeignSpanSlotTests.swift", "aCloseWithASpanLeftInCReadsWhatItRead"),
    "ForeignTestSwitches.spanSlotKept": .byHand("docs/modules/ffi-views-errno.md",
        "KAJO_SPAN_SLOT_KEPT=1 swift test --filter aSlotLeftHoldingFailsTheStopVerifierByHand: kajo verify: worker N's span slot 0 holds an object outside a call"),
    "ForeignTestSwitches.spanNotRooted": .byHand("docs/modules/ffi-views-errno.md",
        "KAJO_SPAN_NOT_ROOTED=1 swift test --filter theObjectNotHeldByHand: an assertion at KajoVM/ObjectMemory.swift:197"),
    "NativeDepTestSwitches.depDeathKeepsGroup": .test("DependencyTests.swift", "withTheGroupKeptTheVerifierReportsTheDependency"),
    "NativeDepTestSwitches.depForwardKeepsGroup": .test("DependencyTests.swift", "withTheGroupKeptTheVerifierReportsTheDependency"),
    "NativeDepTestSwitches.publishIgnoresDeps": .test("DependencyTests.swift", "depPublicationRound"),
    "NativeDepTestSwitches.pollIgnoresUnbinding": .test("DependencyTests.swift", "withThePollGoingOnTheWorkerStaysInUnboundCode"),
    "NativeDepTestSwitches.republishBeforeCodeEpoch": .test("RepublishTests.swift", "withoutTheWaitTheMethodIsPublishedUnderTheWorkerAndTheVerifierReportsIt"),
    "NativeTierTestSwitches.primitiveHelperNoSave": .byHand("docs/modules/iphone-walk.md",
        "KAJO_PRIMITIVE_HELPER_NO_SAVE=1 theBrokenVariantWithNoSaveByHand: a primitive that collects finds the frame's saved registers stale"),
    "NurseryTestSwitches.skipBarrierAt": .test("BarrierSiteTests.swift", "siteScenario"),
    "NurseryTestSwitches.dropCarriedHolders": .test("AgeTests.swift", "anOldHolderOfASurvivorStaysRemembered"),
    "NurseryTestSwitches.forgetPromotedHolders": .test("AgeTests.swift", "aPromotedHolderOfASurvivorIsRemembered"),
    "NurseryTestSwitches.sameClaimTag": .test("AgeTests.swift", "aSurvivorIsCopiedByTheNextScavenge"),
    "NurseryTestSwitches.keepDeadWeakSlots": .test("WeakTests.swift", "withoutNilingTheVerifierReportsADanglingWeakSlot"),
    "NurseryTestSwitches.promotionReserveBlocks": .test("VMEndTests.swift", "runKeep"),
    "NurseryTestSwitches.keptAcrossNurseries": .test("VerifierFaultsTests.swift", "keptAcrossRun"),
    "NurseryTestSwitches.keptAcrossWithoutRescan": .test("VerifierFaultsTests.swift", "keptAcrossRun"),
    "MarkingTestSwitches.satbOff": .test("ConcurrentMarkingTests.swift", "satbScenario"),
    "MarkingTestSwitches.literal": .test("ConcurrentMarkingTests.swift", "literalPromotion"),
    "MarkingTestSwitches.literalGrey": .test("ConcurrentMarkingTests.swift", "literalPromotion"),
    "MarkingTestSwitches.noSurvivorRoots": .test("ConcurrentMarkingTests.swift", "survivorAtSnapshot"),
    "MarkingTestSwitches.noRememberedFilter": .test("ConcurrentMarkingTests.swift", "deadRememberedHolder"),
    "MarkingTestSwitches.noWeakKeepAlive": .test("WeakMarkingTests.swift", "weakReadDuringMarking"),
    "MarkingTestSwitches.qosOnBlocksOnly": .test("FallbackPolicyTests.swift", "policyWantsRaise"),
    "MarkingTestSwitches.noSweepForEntries": .test("FallbackPolicyTests.swift", "tableRunsOutWhileSweeping"),
    "MarkingTestSwitches.unboundedFinalMark": .test("FinalMarkTests.swift", "finalMarkAgainstTheBound"),
    "MarkingTestSwitches.noOwedScanBarrier": .test("FinalMarkTests.swift", "storeIntoAnOwedNursery"),
    "MarkingTestSwitches.collectBeforeRootScan": .test("FinalMarkTests.swift", "collectionOfAnOwedNursery"),
    "MarkingTestSwitches.markerSkipsRootScans": .test("FinalMarkTests.swift", "storeIntoAnOwedNursery"),
    "MarkingTestSwitches.sweepStopUnbounded": .test("SweepStopTests.swift", "withTheSwitchTheSweepStopFinishesTheWholeSweep"),
    "MarkingTestSwitches.applyAheadOfSweep": .test("SweepStopTests.swift", "handingOverAnEntryTheSweepHasNotReachedFailsTheVerifier"),
    "MarkingTestSwitches.noEntryRateRule": .test("SweepStopTests.swift", "theEntryRateRuleStartsACycleBeforeTheTableFills"),
    "MarkingTestSwitches.noStalls": .test("FallbackPolicyTests.swift", "raisedDuringTheCycle"),
    "MarkingTestSwitches.stallsWithoutMarker": .test("FallbackPolicyTests.swift", "waitForTheCycle"),
    "MarkingTestSwitches.stallJustifiedByRunningCycle": .test("AllocationStallTests.swift", "fullHeapUnjustified"),
    "MarkingTestSwitches.stallIgnoresEntries": .test("AllocationStallTests.swift", "entriesGate"),
    "MarkingTestSwitches.markerSlowdown": .test("AllocationStallTests.swift", "headless"),
    "RelocationTestSwitches.pinRule": .test("RelocationTests.swift", "framePin"),
    "RelocationTestSwitches.hazardRule": .test("RelocationTests.swift", "hazard"),
    "RelocationTestSwitches.epochRule": .test("RelocationTests.swift", "epochs"),
    "RelocationTestSwitches.enterZero": .test("RelocationTests.swift", "enterWindow"),
    "RelocationTestSwitches.manualRelocation": .test("LargeObjectVMTests.swift", "relocationScenario"),
    "YoungTestSwitches.youngDeletionBarrier": .test("YoungCollectionTests.swift", "withoutTheYoungDeletionBarrierTheValueIsLost"),
    "YoungTestSwitches.secondHandshake": .test("YoungCollectionTests.swift", "withoutTheSecondHandshakeTheDeletionRecordIsNeverSeen"),
    "YoungTestSwitches.crossNurseryBarrier": .test("YoungCollectionTests.swift", "crossNursery"),
    "YoungTestSwitches.handshakeStackScan": .test("YoungCollectionTests.swift", "stackOnly"),
    "YoungTestSwitches.epochRule": .test("RelocationTests.swift", "epochs"),
    "YoungTestSwitches.carryHolders": .test("YoungCollectionTests.swift", "carried"),
    "YoungTestSwitches.newHalfScan": .test("YoungCollectionTests.swift", "newHalf"),
    "YoungTestSwitches.deferredOwnership": .test("YoungCollectionTests.swift", "deferredAcrossACycle"),
    "YoungTestSwitches.quiescentWakeZero": .test("YoungCollectionTests.swift", "wakeWindow"),
    "YoungTestSwitches.arrayCopyOrdering": .test("YoungCollectionTests.swift", "copyAcrossTheScan"),
    "YoungTestSwitches.youngRoots": .test("YoungCollectionTests.swift", "youngRootAtSnapshot"),
    "YoungTestSwitches.mainCollectsItsOwnNursery": .test("MainOffloadTests.swift", "mainCollects"),
    "YoungTestSwitches.sliceKeepsEpoch": .test("EpochProgressTests.swift",
                                                 "withTheWordKeptAcrossSlicesTheCollectionStands"),
    "YoungTestSwitches.regionKeepsEpoch": .test("BlockingEpochTests.swift", "withTheWordKeptInARegionTheCollectionStands"),
    "YoungTestSwitches.regionBackSkipsZero": .test("BlockingEpochTests.swift", "blockFreedInTheWayBack"),
    "YoungTestSwitches.hook": .test("YoungSupport.swift", "install"),
    "YoungTestSwitches.hookContext": .test("YoungSupport.swift", "install"),
    "VMTestSwitches.noPendingRoots": .test("ProcessTests.swift", "withoutPendingRootsTheSemaphoresAreLostToACollection"),
    "MarkingTestSwitches.youngRootsInStop": .test("FinalMarkTests.swift", "withYoungRootsInStopTheInitialMarkScansInItsStop"),
    "MarkingTestSwitches.stallRelocation": .option("--stall-reloc", "docs/modules/review-3-small-fixes-part-2.md"),
    "YoungTestSwitches.mainWaitsForWantedStops": .byHand("docs/modules/final-mark.md",
        "the second collection never opens inside the hook (theMainWorkerOpensOneCollectionWhileAStopIsWanted)"),
]

private let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().path

/// The fields (top-level `var`s) of struct `name` in `source`.
func switchFields(_ source: String, _ name: String) -> [String] {
    guard let start = source.range(of: "struct \(name)"), let open = source[start.upperBound...].firstIndex(of: "{") else { return [] }
    var depth = 0, line = "", out: [String] = []
    var i = open
    repeat {
        let ch = source[i]
        if ch == "{" { depth += 1 } else if ch == "}" { depth -= 1 }
        if ch == "\n" {
            if depth == 1, let m = line.firstMatch(of: /^\s*(?:public |package )?var (\w+)/) { out.append(String(m.1)) }
            line = ""
        } else {
            line.append(ch)
        }
        i = source.index(after: i)
    } while depth > 0 && i < source.endIndex
    return out
}

/// Every field of the six structs, as "Struct.field".
func allSwitchFields() throws -> [String] {
    try switchStructs.flatMap { s in
        let text = try String(contentsOfFile: repoRoot + "/Sources/KajoVM/" + s.file, encoding: .utf8)
        return switchFields(text, s.name).map { "\(s.name).\($0)" }
    }
}

/// The rows the fields lack, the rows whose field is gone, and the rows
/// whose test, doc or option does not name the switch.
func switchTableProblems(fields: [String], table: [String: SwitchRow]) throws -> [String] {
    var problems: [String] = []
    for f in fields where table[f] == nil { problems.append("\(f): no row") }
    for k in table.keys where !fields.contains(k) { problems.append("\(k): a row with no such field") }
    let tests = FileManager.default.enumerator(atPath: repoRoot + "/Tests")?.compactMap { $0 as? String } ?? []
    for (k, row) in table {
        let field = String(k.split(separator: ".")[1])
        switch row {
        case .test(let file, let fn):
            guard let rel = tests.first(where: { $0.hasSuffix("/" + file) }) else { problems.append("\(k): no test file \(file)"); continue }
            let text = try String(contentsOfFile: repoRoot + "/Tests/" + rel, encoding: .utf8)
            if !text.contains("func \(fn)") { problems.append("\(k): \(file) has no func \(fn)") }
            if text.firstMatch(of: try Regex("\\.\(field)\\b")) == nil { problems.append("\(k): \(file) does not name .\(field)") }
        case .byHand(let doc, _), .option(_, let doc):
            let text = (try? String(contentsOfFile: repoRoot + "/" + doc, encoding: .utf8)) ?? ""
            if !text.contains(field) { problems.append("\(k): \(doc) does not name \(field)") }
            if case .option(let flag, _) = row {
                let cli = try String(contentsOfFile: repoRoot + "/Sources/kajo/main.swift", encoding: .utf8)
                if !cli.contains("\"\(flag)\"") { problems.append("\(k): kajo has no option \(flag)") }
            }
        }
    }
    return problems.sorted()
}

@Suite struct SwitchTableTests {
    @Test func everySwitchHasARow() throws {
        let fields = try allSwitchFields()
        print("switch table: \(fields.count) fields in \(switchStructs.count) structs, \(switchTable.count) rows")
        #expect(fields.count >= 75)
        let problems = try switchTableProblems(fields: fields, table: switchTable)
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The check itself: a field with no row and a row with no field are
    /// both named (the hand-run variant adds a field to a struct in a
    /// scratch tree; this is the same check over a changed list).
    @Test func aFieldWithoutARowIsNamed() throws {
        var fields = try allSwitchFields()
        fields.append("VMTestSwitches.aSwitchWithNoRow")
        let problems = try switchTableProblems(fields: fields, table: switchTable)
        #expect(problems == ["VMTestSwitches.aSwitchWithNoRow: no row"])
        var table = switchTable
        table["VMTestSwitches.gone"] = .test("ProcessTests.swift", "x")
        let more = try switchTableProblems(fields: try allSwitchFields(), table: table)
        #expect(more.contains("VMTestSwitches.gone: a row with no such field"))
    }
}
