# The invariants

What must stay true in Kajo, and what would tell you that you broke it.
One row an invariant. Read it when you are about to change an area, or when
a check fails and you want the rule behind it. The rules' reasons are in the
places the third column names.

Rows with no check (`none`): 11.

How to read a row:

 - **The id** is an area and a number (`RELOC-3`). It is never reused: a
   rule that is gone takes its number with it, and a new rule takes the next
   free number of its area.
 - **Stated in** names an ADR, `AGENTS.md`, a module's doc (`relocation.md`
   is `docs/modules/relocation.md`), a model's doc (`model relocation`), a
   decision's number.
 - **Held by** is one or more checks, each a kind and a name:
   `test <file> <function>` (under `Tests/`); `variant <Struct.field>`, the
   test switch that turns the rule off, whose row in `SwitchTableTests` names
   the test that must then fail; `by-hand <name>`, a variant of
   `scripts/broken-variants.sh` (the weekly run); `verifier <function>` or
   `verifier "<words>"`, a check of the running VM and the words of its
   failure; `model <file> <function>` (a test under `models/`) and `claim
   <model> <n>` (a numbered claim in `docs/models/`); `kernel
   <Class>>><selector>`, a test in Smalltalk; `gate <name>` (`docs/GATES.md`);
   `script <file>` (under `scripts/`).
 - `none` is a gap that is known: nothing would tell you.

To add a rule: its row comes in the commit that adds the rule, with its
check. `InvariantsTests` (`Tests/KajoVMTests/`) reads this file and fails
when an id repeats, a cell is empty, a named check does not exist, a broken
variant is named by no row, or the number above is not the count of `none`
rows. It does not read whether the sentence is true: that is the check's
work.

## MEM: the object memory

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| MEM-1 | A body moves without a change to any reference: its entry is the one word that says where it lies. | ADR 0003, ADR 0005 | `verifier verifyCompaction`, `test CompactionTests.swift compactionMovesBodiesAndRewritesNoSlots` |
| MEM-2 | Every used entry leads to a whole body inside an in-use block, the body names its entry back, and every slot holds a valid immediate or a used entry. | object-memory.md | `verifier verifyHeap`, `test VerifierTests.swift theHeapVerifierCatches` |
| MEM-3 | Every free entry is in exactly one free list, and no used entry is in one. | object-memory.md | `verifier verifyFreeLists`, `test VerifierTests.swift theFreeListVerifierCatches` |
| MEM-4 | A full collection marks exactly what the roots reach. | object-memory.md | `verifier verifyMarks`, `test VerifierTests.swift theMarkVerifierCatchesAReachableObjectLeftUnmarked` |
| MEM-5 | Compaction never moves a pinned body. | object-memory.md | `variant TestSwitches.ignorePins` |
| MEM-6 | A word is a reference only when its low four bits are 0; no collector or barrier takes an immediate for an entry. | ADR 0009, object-model.md | `test ObjectModelVMTests.swift immediatesAreNotReferencesInAnyCollector` |
| MEM-7 | The length of a long byte object is in its back reference; no bounds check trusts the count field for one. | large-bytes.md | `variant TestSwitches.trustCountField` |
| MEM-8 | A long byte object whose length does not fit its run is refused by the verifier and by the loader. | large-bytes.md | `variant TestSwitches.trustLongLength` |
| MEM-9 | A large object is a run of blocks that is kept, freed, verified and saved whole, and that compaction and relocation never move. | large-objects.md | `variant TestSwitches.runBlind`, `test LargeObjectVMTests.swift theRelocatorNeverSelectsARun` |
| MEM-10 | An atomic on a heap word goes through `atomicWord` and `atomicByte`; one file binds raw memory to an atomic. | AGENTS.md, foundations.md | `test PlatformRuleTests.swift oneFileBindsHeapWordsToAtomic`, `gate arc-check` |
| MEM-11 | A reshape changes every instance of its classes or none. | ADR 0009, live-classes.md | `test ReshapeTests.swift reshapeIsAllOrNothingWhenTheHeapIsFull` |
| MEM-12 | A damaged snapshot is refused; it never loads into a broken heap and never traps. | object-memory.md | `test SnapshotTests.swift theLoaderRejects`, `test SnapshotTests.swift mutatedSnapshotsLoadCleanOrAreRejected`, `gate fuzz` |

## NUR: nurseries and the scavenge

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| NUR-1 | Every store that puts a young reference into an old object remembers the holder, at every barrier site. | ADR 0005, nursery.md | `variant NurseryTestSwitches.skipBarrierAt`, `verifier verifyBeforeScavenge` |
| NUR-2 | A remembered holder that still names a survivor after its scan stays remembered. | nursery.md | `variant NurseryTestSwitches.dropCarriedHolders` |
| NUR-3 | A promoted object that names a survivor is remembered. | nursery.md | `variant NurseryTestSwitches.forgetPromotedHolders` |
| NUR-4 | Each scavenge claims with another tag than the last, so a survivor is copied again. | nursery.md | `variant NurseryTestSwitches.sameClaimTag` |
| NUR-5 | A scavenge copies every reachable young object exactly once and frees none of them. | nursery.md | `verifier verifyAfterScavenge`, `test GenerationalTests.swift sharedYoungObjectsAreClaimedOnceByParallelScavengers` |
| NUR-6 | A weak slot is nil after the collection in which its young referent died. | ADR 0009, nursery.md | `variant NurseryTestSwitches.keepDeadWeakSlots` |
| NUR-7 | When kept bodies are placed in another nursery, the young holders are scanned again. | verifier-faults.md | `variant NurseryTestSwitches.keptAcrossWithoutRescan` |
| NUR-8 | Promotion that finds no block keeps the objects young; none is lost. | reserve-and-depth.md | `test ReserveTests.swift promotionPastTheReserveKeepsObjectsYoungAndTheProgramFinishes` |

## MARK: concurrent marking, the sweep, stalls

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| MARK-1 | While a cycle marks, the barrier records the old value of every pointer it overwrites. | ADR 0006, concurrent-marking.md | `variant MarkingTestSwitches.satbOff` |
| MARK-2 | The final mark misses no reachable object of the snapshot, and the marker marks nothing outside the snapshot. | concurrent-marking.md | `verifier verifyFinalMark`, `test WeakMarkingTests.swift theMarkingVerifierReportsAMarkedNonSnapshotEntry` |
| MARK-3 | What is young at the initial mark, survivors too, is scanned as roots. | ADR 0007, ADR 0008 | `variant MarkingTestSwitches.noSurvivorRoots`, `variant MarkingTestSwitches.literal`, `variant YoungTestSwitches.youngRoots` |
| MARK-4 | The final mark takes dead holders out of the remembered set. | concurrent-marking.md | `variant MarkingTestSwitches.noRememberedFilter` |
| MARK-5 | While a cycle marks, every read of a weak slot that hands its value on keeps the referent alive. | ADR 0009, collectors-review.md | `variant MarkingTestSwitches.noWeakKeepAlive`, `test WeakMarkingTests.swift aWeakReferentCopiedOutDuringMarkingIsKeptAlive` |
| MARK-6 | An ephemeron whose key dies is queued once, and its key and value live through that collection. | ADR 0009 | `test WeakTests.swift anEphemeronWhoseKeyDiesIsQueuedOnceAndItsValueTraced`, `test WeakMarkingTests.swift anEphemeronWhoseKeyIsReachableOnlyThroughItIsQueuedOnceAndItsValueTraced` |
| MARK-7 | A store into a young holder whose nursery scan is still owed is recorded. | final-mark.md | `variant MarkingTestSwitches.noOwedScanBarrier` |
| MARK-8 | A young collection finishes its nursery's owed scan before it moves an object. | final-mark.md | `variant MarkingTestSwitches.collectBeforeRootScan` |
| MARK-9 | The marker scans the owed nurseries before it asks for the final mark. | final-mark.md | `variant MarkingTestSwitches.markerSkipsRootScans` |
| MARK-10 | The final mark's stop is bounded in work. | final-mark.md | `variant MarkingTestSwitches.unboundedFinalMark` |
| MARK-11 | A stop that needs entries or room while a sweep runs is bounded; it does not finish the sweep whole. | sweep-stop.md | `variant MarkingTestSwitches.sweepStopUnbounded` |
| MARK-12 | Only entries the sweep has reached are handed over. | sweep-stop.md | `variant MarkingTestSwitches.applyAheadOfSweep`, `verifier verifyFreeLists` |
| MARK-13 | An entry table that empties during a sweep is served by the sweep, not by a full collection. | large-bytes.md | `variant MarkingTestSwitches.noSweepForEntries` |
| MARK-14 | A cycle starts before the entry table fills: the trigger follows the rate at which entries are used. | sweep-stop.md | `variant MarkingTestSwitches.noEntryRateRule` |
| MARK-15 | The marker's priority follows the entry table as well as old space, and is decided again while a cycle runs. | large-bytes.md | `variant MarkingTestSwitches.qosOnBlocksOnly` |
| MARK-16 | A background worker falls back to a full collection only after a cycle that began after its stall did. | allocation-stalls.md | `variant MarkingTestSwitches.stallJustifiedByRunningCycle`, `variant MarkingTestSwitches.stallIgnoresEntries`, `verifier "an unjustified fallback"` |
| MARK-17 | The main worker never stalls for the collector. | allocation-stalls.md | `test AllocationStallTests.swift theMainWorkerNeverStallsAndItsFallbacksNameIt` |
| MARK-18 | The barrier word counts the open young collections and says whether a cycle marks; neither erases the other. | collectors-review.md | `verifier verifyBarrierWordLocked`, `test BarrierWordTests.swift markingKeepsModule7sCountInTheBarrierWord` |

## RELOC: concurrent relocation

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| RELOC-1 | A store into an object that is being relocated is in the body the entry leads to afterwards: every heap store checks again after it. | ADR 0007, model relocation | `claim relocation 1`, `model RelocationModelTests.swift withoutThePostStoreCheckAStoreIsLost`, `test RelocationTests.swift withoutThePostStoreCheckTheStoreIsLost`, `gate arc-check` |
| RELOC-2 | No read sees a new body before it is filled. | model relocation | `claim relocation 2`, `model RelocationModelTests.swift withARelaxedSwitchAReadSeesUninitialisedToSpace` |
| RELOC-3 | An object under a worker's hazard slot is not switched while the hazard is held. | ADR 0007, model relocation | `claim relocation 3`, `variant RelocationTestSwitches.hazardRule` |
| RELOC-4 | An object whose body a running frame points into is not moved. | ADR 0007, relocation.md | `variant RelocationTestSwitches.pinRule`, `variant TestSwitches.pinWalkSkipsContext` |
| RELOC-5 | An evacuated block is freed only after every worker's epoch has passed its switch, or at a pause. | ADR 0007, model relocation | `claim relocation 4`, `variant RelocationTestSwitches.epochRule` |
| RELOC-6 | A worker that enters the VM stores epoch 0 before it reads the epoch. | relocation.md, model relocation | `variant RelocationTestSwitches.enterZero`, `model RelocationModelTests.swift withoutTheZeroBeforeTheEpochAnEnteringWorkerIsMissed` |
| RELOC-7 | No entry is RELOCATING while the world is stopped. | model relocation, relocation.md | `claim relocation 5`, `verifier verifyRelocation`, `test RelocationKernelTests.swift theRelocatorNeverParksWhileRelocating` |
| RELOC-8 | After relocation every body lies in the nursery region or in an in-use block, and no block is in the pool twice. | relocation.md | `verifier verifyRelocation`, `test RelocationTests.swift theVerifierCatchesABodyInAFreedBlock` |

## YOUNG: young collection without stopping the world

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| YOUNG-1 | No young object a worker can reach is freed. | ADR 0008, model young-collection | `claim young-collection 1`, `verifier verifyYoungInStop` |
| YOUNG-2 | Every worker has the barrier on before any stack is scanned. | ADR 0008, model young-collection | `claim young-collection 2`, `model YoungCollectionModelTests.swift claim2WithoutTheBarrierOnRoundAnObjectIsLostUnderSequentialConsistency` |
| YOUNG-3 | While a nursery is collected, the barrier records the young value a store overwrites. | ADR 0008, young-collection.md | `variant YoungTestSwitches.youngDeletionBarrier` |
| YOUNG-4 | Marking ends only after a drain round that copied nothing. | ADR 0008, model young-collection | `claim young-collection 3`, `variant YoungTestSwitches.secondHandshake` |
| YOUNG-5 | The old eden is reused, and deferred entries are freed, only after every participant's epoch has passed the collection's. | ADR 0008, model young-collection | `claim young-collection 4`, `variant YoungTestSwitches.epochRule` |
| YOUNG-6 | A wake from a quiescent wait stores epoch 0 before it reads the epoch. | model young-collection | `variant YoungTestSwitches.quiescentWakeZero` |
| YOUNG-7 | A dead entry has one owner: a free deferred to a nursery is never in a snapshot and is freed by that nursery only. | model young-collection, young-collection.md | `claim young-collection 5`, `variant YoungTestSwitches.deferredOwnership` |
| YOUNG-8 | A young holder in another nursery is remembered like an old one. | ADR 0008, young-collection.md | `variant YoungTestSwitches.crossNurseryBarrier` |
| YOUNG-9 | Each participant's stack is scanned at its own acknowledgement. | ADR 0008, young-collection.md | `variant YoungTestSwitches.handshakeStackScan` |
| YOUNG-10 | A holder that still names a young object after a collection stays remembered for the next one. | model young-collection, young-collection.md | `claim young-collection 6`, `variant YoungTestSwitches.carryHolders` |
| YOUNG-11 | What an owner allocated in its new eden half before it acknowledged is scanned. | ADR 0008, model young-collection | `claim young-collection 7`, `variant YoungTestSwitches.newHalfScan` |
| YOUNG-12 | The array copy's stores are visible before its barrier reads the remembered word. | model young-collection | `variant YoungTestSwitches.arrayCopyOrdering`, `model YoungCollectionModelTests.swift theArrayCopyStoreLosesARememberedHolder` |
| YOUNG-13 | The main worker never collects its own nursery while the collector thread runs. | main-offload.md | `variant YoungTestSwitches.mainCollectsItsOwnNursery`, `verifier "the main worker collected nursery"` |
| YOUNG-14 | The main worker opens its collection though a stop is wanted; it does not wait for the stop. | final-mark.md | `variant YoungTestSwitches.mainWaitsForWantedStops` |

## SAFE: workers, safepoints, Processes, the end of a VM

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| SAFE-1 | While a stop's work runs, no worker the stop counted as parked runs. | workers.md | `variant VMTestSwitches.countReleasedAsParked`, `verifier "a parked worker left its park while the stop's work ran"` |
| SAFE-2 | A worker writes its registers to its frame before it parks. | workers.md | `variant VMTestSwitches.flushAfterStop` |
| SAFE-3 | A worker and its Process's record name each other, and a suspended Process is published only after its worker has let go of it. | workers.md | `variant VMTestSwitches.publishBeforeClearing`, `verifier verifySchedule` |
| SAFE-4 | The result register is a root only while it holds a result: it is cleared when its Process ends. | interpreter.md, workers.md | `variant VMTestSwitches.keepResultRegister` |
| SAFE-5 | A Semaphore that a timer or a thread outside will signal is rooted until the signal is drained. | workers.md | `variant VMTestSwitches.noPendingRoots`, `test ReviewFixesPart2Tests.swift aQueuedShellSignalRootsItsSemaphoreUntilItIsDrained` |
| SAFE-6 | The method whose primitive a worker runs is a root of every stop. | primitive-stops.md | `variant NativeTierTestSwitches.primitiveMethodNotARoot` |
| SAFE-7 | No primitive over bytes keeps a stop waiting for its whole length: it polls between chunks. | large-bytes.md | `variant VMTestSwitches.noBytePolls` |
| SAFE-8 | An object a polled primitive is still building is answered by no instance walk. | review-fixes.md | `variant VMTestSwitches.walksSeeBuilding` |
| SAFE-9 | A Process that overruns its budget is suspended, on the main worker too: a turn ends near its budget whatever the code does. | ADR 0004 | `test ProcessTests.swift budgetPreemptsAnInfiniteLoop`, `test MainThreadTests.swift aTurnOverrunsItsBudgetByAtMostAFifthOfAMillisecond` |
| SAFE-10 | An idle VM wakes no thread. | workers.md, ffi-leave-vm.md | `test SafepointTests.swift idleWorkersCostNothing`, `test MarkerThreadTests.swift aParkedVMDoesNotWakeItsMarker`, `test YoungCollectionTests.swift aParkedVMDoesNotWakeItsYoungCollector` |
| SAFE-11 | When an image is saved, no other Process runs on a worker, one in C included. | model save-hold, image-processes.md | `claim save-hold 1`, `model SaveHoldModelTests.swift theCheckInTheStop`, `model SaveHoldModelTests.swift theSavesWaitForACall` |
| SAFE-12 | Every Process held for a save goes on after it. | model save-hold | `claim save-hold 2`, `model SaveHoldModelTests.swift theBroadcastOnRelease` |
| SAFE-13 | A signal or a timer that comes after the VM's end is refused; it never touches the freed VM. | delay-outlives-vm.md | `variant VMTestSwitches.lateSignalsIgnoreEnd`, `by-hand delay-end` |
| SAFE-14 | A Delay fires though every global queue of the process is full. | delay-queue.md | `variant VMTestSwitches.delaysOnGlobalQueue` |
| SAFE-15 | After a VM's end the image the host holds is whole: it verifies, saves, loads and runs. | vm-teardown.md | `test VMEndTests.swift theImageIsWholeAfterTheVMEnds` |
| SAFE-16 | VM workers are OS threads, never Swift Tasks. | AGENTS.md | none |
| SAFE-17 | There is no global mutable state: everything hangs off one VM state struct, each lock beside the state it guards. | AGENTS.md | none |
| SAFE-18 | An oop that only a local of the VM names is in one of its worker's two words (`kept`, `held`) or in the pending table wherever the worker can park and still use it after. Both words are 0 at every `park` and at `leaveVM`: they are set only inside an allocation, a worker's collection of its own nursery, `doesNotUnderstand` and `createProcess`. | kept-across-stops.md, model young-collection | `variant KeptTestSwitches.stopIgnoresKept`, `variant KeptTestSwitches.stopIgnoresHeld`, `variant KeptTestSwitches.allocationSetsNoKept`, `variant KeptTestSwitches.forwardLeavesKept`, `variant KeptTestSwitches.heldNotReadBack`, `variant KeptTestSwitches.keptLeftSet`, `verifier "a worker keeps an object outside an allocation"`, `test KeptAcrossStopsTests.swift aWordThatAForwardRewroteIsLeftAlone`, `test KeptLoopTests.swift threeArgumentsAreWholeUnderRealStops`, `test KeptKernelLoopTests.swift threeArgumentsAreWholeUnderGarbageCollect`, `model KeptWordTests.swift theClaimsHold` |
| SAFE-19 | What a primitive read before an allocation (a class's slot count, an object's class, count or bytes) is true of the object it makes: an allocation that parked for another worker's stop answers no object to a primitive, which is then run again from its top, in the one place the interpreter and compiled code run a primitive in (`primitiveSend`). Nothing is refused. | size-read-before-allocation.md | `variant StartOverTestSwitches.placesAfterPark`, `test SizeReadBeforeAllocationTests.swift basicNewBesideARedefinition`, `test SizeReadBeforeAllocationTests.swift shallowCopyBesideABecome`, `test SizeReadBeforeAllocationTests.swift aStringPrimitiveBesideABecome`, `test SizeReadBeforeAllocationTests.swift aSymbolBesideABecome`, `test SizeReadBeforeAllocationTests.swift aSymbolOfAFullBucketBesideABecome`, `test StartOverNativeTests.swift aPrimitiveCompiledCodeCallsStartsOver` |
| SAFE-20 | A primitive that starts over ends, and the rounds of a call that starts over because its allocations parked have a number: 2, the first counted, and 3 for 129, which makes a bucket and a Symbol. The next round needs no wait for the object the last one waited for: a young one finds the room, an old one is offered to it in a word of the worker's own, which no table can be too full for. A call that makes several objects does not start over for each: a structure's call makes them all, going on after a park, then starts over once with the Array of them offered, and the next round makes again only what no longer fits; an event's and a request's Array goes on. An offer is held across no other wait but the polls in which 130 and 131 check a long object's bytes: there it is as long, a run that never moves, or it is never taken; a check that meets a change ends it. **One round more for each change another Process makes between two rounds** of what the call reads (a class, an object, a bucket filled, a Process more for 162), and SAFE-23's rounds need another Process's exchange each: no number bounds those. That 129's number is 3 and the others' 2 is by reading for the primitives no test names. Between the rounds the Process is neither preempted nor terminated, only parked for stops. | size-read-before-allocation.md, start-over-bound.md | `variant StartOverTestSwitches.oldNotOffered`, `variant StartOverTestSwitches.eachStartsOver`, `variant StartOverTestSwitches.aheadNotChecked`, `test StartOverBoundTests.swift anOldObjectWithThePendingTableFull`, `test StartOverBoundTests.swift anOldObjectBesideTheCollectorAlone`, `test StartOverBoundTests.swift withNothingOfferedAnOldObjectGoesOn`, `test StartOverBoundTests.swift aStructuresCallThatMakesManyObjects`, `test StartOverBoundTests.swift whatWasMadeAheadIsLookedAtAgain`, `test StartOverBoundTests.swift aTextAndItsArray`, `test StartOverBoundTests.swift aSymbolAndItsBucket`, `test SizeReadBeforeAllocationTests.swift aWaitBeginsWithNoOffer`, `test SizeReadBeforeAllocationTests.swift aChangeInThePollsOfACheckLeavesNoOffer` |
| SAFE-21 | A primitive that has had an effect (C or the host called, an image or a file written or read, a refusal counted) is not run again: its allocations after it go on (`goingOn`). That every such primitive says so is by reading; the switch shows it for the host's call. | size-read-before-allocation.md | `variant StartOverTestSwitches.effectsRunAgain`, `test SizeReadForeignTests.swift anAnswerOfCBesideARedefinition` |
| SAFE-22 | No primitive allocates by a size it read before a park: in a debug build an allocation that answers one an object reports a park since the primitive began, or since it last read its sizes (`sizesReadFromHere`), and a scope in which it must not stop (`noStopBegins`) reports every place that may park. A size used after the allocation, by a copy, is SAFE-23's: this check does not see it. A release build has neither. | size-read-before-allocation.md | `verifier "an allocation answers an object after a stop since its primitive read the size"`, `verifier "a worker may park where its primitive said no stop"`, `test SizeReadBeforeAllocationTests.swift withTheObjectPlacedAfterAParkTheOldSizeStands`, `test SizeReadBeforeAllocationTests.swift aScopeWithNoStopReportsEachPlaceThatMayPark` |
| SAFE-23 | A primitive that polls between chunks of a long object goes on after a park only with the same object: its count, its class, and for a large one its body. That is asked of every object it still uses, 123's argument too while its receiver is copied. Otherwise, when it writes only into its own new object (96, 123, 127, 130, 131) or writes nothing (120, 121, 122, 126, 134), it starts over in the place SAFE-19 names, and a correct program sees no failure. 38 has written into its receiver and fails: the kernel's loop is its fallback. 134's needle may be too small to be large (32 760 bytes or less, `Header.isLarge`): its bytes' hash is compared in place of its body. **Not held for another such needle of the same class, count and hash**: that would take a copy of its bytes. | size-read-before-allocation.md, polled-reads-start-over.md | `variant StartOverTestSwitches.pollsCompareCounts`, `variant StartOverTestSwitches.changedPollFails`, `variant StartOverTestSwitches.argumentNotCompared`, `variant StartOverTestSwitches.needleHashNotCompared`, `test SizeReadBeforeAllocationTests.swift aNeedleOfTheSameCountStartsTheSearchOver`, `test SizeReadBeforeAllocationTests.swift aPolledReadStartsOverBesideABecome`, `test SizeReadBeforeAllocationTests.swift aLongStringPrimitiveStartsOverInItsCopy`, `test SizeReadBeforeAllocationTests.swift aLongStringPrimitiveStartsOverInItsCheck` |
| SAFE-24 | What a worker's offered word names (the object of a primitive that starts over, between its rounds) is a root of every stop and of the worker's round acknowledgements, a forwarding stop rewrites the word, and no instance walk (167 to 170) answers the object. | start-over-bound.md, model young-collection | `variant StartOverTestSwitches.stopIgnoresOffered`, `variant StartOverTestSwitches.roundIgnoresOffered`, `variant StartOverTestSwitches.forwardLeavesOffered`, `variant StartOverTestSwitches.walkSeesOffered`, `test StartOverBoundTests.swift theOfferedWordIsReadAndRewritten`, `test StartOverBoundTests.swift aRoundReadsTheOfferedWord`, `model OfferedWordTests.swift theClaimsHold` |

## INT: the interpreter and the object model

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| INT-1 | The hot paths (the dispatch loop, sends, primitives, allocation, the collectors' copy and mark loops) hold no retain and no release. | AGENTS.md | `gate arc-check` |
| INT-2 | The dispatch loop is one jump table with one indirect branch. | AGENTS.md, ADR 0009 | `gate arc-check` |
| INT-3 | A fused instruction answers as the plain instructions it stands for. | interpreter-speed.md | `test FusionTests.swift fusedInstructionsAnswerAsThePlainOnes`, `test FusionTests.swift theVerifierRefusesAFusedOpcodeWithoutItsSecondPart` |
| INT-4 | `super` looks up from the superclass of the method's class, not of the receiver's. | ADR 0009 | `variant TestSwitches.superFromReceiverClass` |
| INT-5 | A non-local return runs the unwind blocks it crosses. | ADR 0009, object-model.md | `variant TestSwitches.skipUnwindMarks` |
| INT-6 | An exit block that has begun is finished, whatever terminates its Process. | ffi-buffers.md | `test ExitTerminationTests.swift aTerminationAtEveryPollLeavesTheExitWhole` |
| INT-7 | A LargeInteger that fits a SmallInteger is one. | ADR 0009 | `variant TestSwitches.noNormalization` |
| INT-8 | A String position is valid only at a scalar's boundary. | ADR 0009, object-model.md | `variant TestSwitches.noBoundaryCheck` |
| INT-9 | A primitive checks the type, bound and count of every argument itself; no value a program can pass makes it trap. | interpreter.md | `test PrimitiveTests.swift primitivesCheckTheirArguments`, `test ExtremeIntegerTests.swift everyPrimitiveAnswersExtremeIntegerArguments` |
| INT-10 | No store reaches a read-only object. | ADR 0009 | `test ReadOnlyTests.swift aStoreIntoAReadOnlyObjectSendsModificationForbidden`, `test ReadOnlyTests.swift storePrimitivesRefuseReadOnlyObjects`, `test ReadOnlyTests.swift becomeAndReshapeRefuseReadOnlyObjects` |
| INT-11 | A method's bytecodes and literals stay read-only for good. | ADR 0009, review-fixes.md | `test ReadOnlyTests.swift primitive93NeverUnprotectsAMethodsParts`, `test ReadOnlyTests.swift methodLiteralsAreReadOnly` |
| INT-12 | After a method dictionary changes, no worker runs again on an old line of its lookup cache. | ADR 0009 | `test ObjectModelVMTests.swift aRemovedMethodIsGoneFromEveryWorkersCache` |
| INT-13 | There is one Symbol for one sequence of bytes. | symbol-interning.md, model symbol-interning | `claim symbol-interning 1`, `variant VMTestSwitches.internNoSecondLookup`, `verifier verifySymbolTable` |
| INT-14 | A Symbol is whole before another worker can find it. | symbol-interning.md, model symbol-interning | `claim symbol-interning 2`, `variant VMTestSwitches.internPublishBeforeFill` |
| INT-15 | No Symbol a worker was given is swept under it: a lookup that finds one keeps it alive. | symbol-interning.md, model symbol-interning | `claim symbol-interning 3`, `variant VMTestSwitches.internNoKeepAlive` |
| INT-16 | No stop finds the intern lock held: its holder never parks, stalls or allocates. | symbol-interning.md | `verifier verifyInternLockFreeAtStop` |
| INT-17 | A symbol table that is full of dead Symbols is collected before an intern fails. | known-faults.md | `variant VMTestSwitches.symbolFullFailsAtOnce` |
| INT-18 | The hot paths use no class and no existential, and a slow path is one out-of-line call. | AGENTS.md | none |
| INT-19 | `Behavior>>lookupSelector:` (99) answers the method a send to an instance of the class would run, the object in the dictionary, or nil: what the scan in Smalltalk behind it answers. | lookup-step.md | `variant TestSwitches.lookupSkipsOwnClass`, `test LookupSelectorTests.swift aChangedClassAnswersItsNewMethod`, `test LookupSelectorTests.swift whatIsNoClassOrNoSymbolFails` |
| INT-20 | Emptying a lookup cache empties both entries of every line: no old method is found in the second. | lookup-step.md, interpreter.md | `variant TestSwitches.flushKeepsSecondEntries`, `test SymbolInterningTests.swift aSelectorCollectedAndInternedAgainFindsNoStaleLine` |
| INT-21 | After an emptying no entry of a worker's lookup caches is left, native code's own among them: every new pair enters through `cacheFill`, which notes its line, the exchange in `cacheFind` moves entries inside a line already noted, and an emptying empties the noted lines. A debug build looks at the whole of both after each. | lookup-step.md, interpreter.md | `variant TestSwitches.fillsNotNoted`, `test LookupCacheTests.swift anEmptyingLeavesNoEntry`, `test LookupSelectorTests.swift aSendAfterAChangeFindsTheNewMethod` |

## NAT: native code, the JIT, inlining

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| NAT-1 | The two engines give the same answers and count the same sends. | ADR 0015, aot.md | `gate native-golden`, `gate native-jit`, `test NativeEngineTests.swift sendCountsAreEqualInBothEngines`, `test RandomPrograms.swift randomProgramsAgreeWithTheirModelUnderTheHotJit` |
| NAT-2 | At every poll and call into the VM, everything live is in the frame, in the VM's one frame layout. | ADR 0015, aot.md | `test NativeEngineTests.swift anOperandIsInTheFrameAtEveryPoll`, `test LoweringTests.swift anOperandTheLoweringLeavesOutOfTheFrameAtAPollIsLost` |
| NAT-3 | Native code that was made for another layout or version of the VM is refused whole. | ADR 0015 | `test NativeEngineTests.swift aModuleOfAnotherVersionOrLayoutIsRefusedWhole`, `test NativeLayoutTests.swift theLayoutHashCoversTheBarrierWordsPlace` |
| NAT-4 | A method's line names code that was compiled from the method the entry holds now. | model native-tier, native-tier-core.md | `claim native-tier 3`, `variant VMTestSwitches.publishWithoutRecheck`, `variant VMTestSwitches.publishOutsideParticipation`, `verifier verifyNativeNow` |
| NAT-5 | A unit's records are whole before a line names one of its groups. | model native-tier, native-tier-core.md | `claim native-tier 2`, `variant VMTestSwitches.publishLineBeforeUnit` |
| NAT-6 | A retired unit's range is given out again only when no worker can still be inside its code. | model native-tier, native-tier-core.md | `claim native-tier 4`, `variant NativeTierTestSwitches.nativeReuseWithoutCodeEpoch`, `variant NativeTierTestSwitches.nativeReuseOnStopEpoch`, `variant NativeTierTestSwitches.nativeReuseOneReading` |
| NAT-7 | A dead method's line is empty before its entry can be used again. | model native-tier, native-tier-core.md | `claim native-tier 5`, `variant NativeTierTestSwitches.nativeDeathKeepsLine` |
| NAT-8 | A method is unbound by death only after the final mark's bound has held. | native-tier-core.md | `variant NativeTierTestSwitches.nativeDeathBeforeBound`, `verifier "was unbound by death before the final mark's bound held"` |
| NAT-9 | A worker in a native loop leaves at a poll when a retired range waits for it. | native-tier-core.md | `variant NativeTierTestSwitches.nativeNoEpochLeave` |
| NAT-10 | After a stop or a step, a wrapper reads the caller's binding again before native code goes on. | iphone-walk.md | `variant NativeTierTestSwitches.goOnIgnoresStops` |
| NAT-11 | The primitive helper saves the frame's registers and holds the method before the primitive runs. | iphone-walk.md | `variant NativeTierTestSwitches.primitiveHelperNoSave` |
| NAT-12 | A method that waits to be compiled is named by a slot that its death clears and a forward rewrites, a block added to a batch too. | model native-tier, native-tier-compile.md | `variant NativeCompileTestSwitches.nativeDeathLeavesRequest`, `variant NativeCompileTestSwitches.nativeForwardLeavesRequest`, `variant NativeCompileTestSwitches.jitRequestNoSlot`, `variant NativeCompileTestSwitches.jitBlocksAddedRaw` |
| NAT-13 | The publisher reads a request and a method's facts only while it takes part in stops. | model native-tier, native-tier-compile.md | `variant NativeCompileTestSwitches.nativeRequestReadOutside`, `variant NativeCompileTestSwitches.jitFactsReadOutside` |
| NAT-14 | No group is published into a unit that has retired. | model native-tier, native-tier-compile.md | `variant NativeCompileTestSwitches.jitPublishIntoRetired`, `verifier "which is retired"` |
| NAT-15 | While the publishing thread lives, no other thread reads or copies its own state; a host stop is no permission. | decision 138, jit-report-race.md | `variant NativeCompileTestSwitches.jitReportReadsOwn`, `verifier "the publishing thread's own state used by another thread while it lives"`, `test CompileRecordTests.swift aHostReadsTheCompileThreadsRecordWhileItIsWritten` |
| NAT-16 | A Process that steps runs interpreted. | aot.md | `variant NativeCompileTestSwitches.jitEntryIgnoresStepping`, `test NativeEngineTests.swift aSteppedProcessRunsInterpreted` |
| NAT-17 | The interpreter never enters native code from inside native code: neither engine calls the other. | ADR 0015, native-tier-compile.md | `variant NativeCompileTestSwitches.jitEntryInsideNative` |
| NAT-18 | After a publication a worker flushes its lookup cache at its next budget check, so a method that is bound is entered. | native-tier-compile.md | `variant NativeCompileTestSwitches.jitNoFlushAfterPublication` |
| NAT-19 | When a method that was inlined into a group dies or is forwarded, the group is unbound in that same stop. | ADR 0016, inlined-sends.md | `variant NativeDepTestSwitches.depDeathKeepsGroup`, `variant NativeDepTestSwitches.depForwardKeepsGroup`, `verifier verifyNativeDeps` |
| NAT-20 | A group is not published when a method it depends on has gone. | inlined-sends.md, model native-tier | `variant NativeDepTestSwitches.publishIgnoresDeps`, `model NativeTierModelTests.swift thePublicationChecksTheDependencies` |
| NAT-21 | After a stop, a poll reads its method's binding again before native code goes on. | ADR 0016, model native-tier | `variant NativeDepTestSwitches.pollIgnoresUnbinding`, `model NativeTierModelTests.swift aPollReadsTheLineAfterAStop` |
| NAT-22 | A method unbound for a dependency is published again only after the code epoch has passed. | inlined-sends.md, model native-tier | `variant NativeDepTestSwitches.republishBeforeCodeEpoch`, `model NativeTierModelTests.swift aRepublicationWaitsForTheCodeEpoch` |
| NAT-23 | An inlined body runs only when the send's own lookup found the method that was inlined. | ADR 0016 | `test InlineTests.swift withoutTheProbesCompareAnOverrideRunsTheInlinedBody` |
| NAT-24 | On the way out of an inlined body the frame is what the real send would have written. | ADR 0016 | `test InlineTests.swift withTheWrongCallerPCTheWayOutAnswersWrong` |
| NAT-25 | Every heap store in generated code is a release store that the store table names. | cranelift-release-part-5.md | `test LoweringTests.swift theStoreTableNamesEveryStoreAndAPlainHeapStoreFails`, `gate native-cc` |

## FFI: calling C

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| FFI-1 | A C function is called exactly once for each send; nothing after the call fails the primitive. | ffi-call.md | `variant ForeignTestSwitches.answerFailsSoftly`, `test ForeignCallTests.swift eachSendCallsOnce` |
| FFI-2 | The table of resolved functions keeps its methods alive, so another method never finds an old function. | ffi-call.md | `variant ForeignTestSwitches.keyNotRooted` |
| FFI-3 | C is given no address in the heap that can move: a body is copied, or passed where it lies only when it is a run. | ADR 0017, ffi-buffers.md | `variant ForeignTestSwitches.heapPointerPassed`, `variant ForeignTestSwitches.directForAny` |
| FFI-4 | Everything a call names is held by the VM until the call is over, an address and a span's object too. | ffi-leave-vm.md, ffi-views-errno.md | `variant ForeignTestSwitches.rootOnlyBuffers`, `variant ForeignTestSwitches.spanNotRooted` |
| FFI-5 | `become:`, forward and reshape refuse an object whose body C holds. | ffi-leave-vm.md | `variant ForeignTestSwitches.heldNotRefused` |
| FFI-6 | C memory is freed once, and only when no call uses it. | ffi-buffers.md | `variant ForeignTestSwitches.usesNotCounted`, `test ForeignFollowupTests.swift twoSendersOfFreeAtOnceFreeOnce` |
| FFI-7 | A pointer from another launch is refused, never used and never freed. | ADR 0017 | `test ForeignFollowupTests.swift aSavedImagesExternalBytesFreesNothingInTheNextLaunch` |
| FFI-8 | A worker's line for a function is used only at the table's present generation. | ffi-buffers.md | `variant ForeignTestSwitches.cacheIgnoresGeneration` |
| FFI-9 | A declared length is checked before the call, against the buffer's size, or the span's own. | ffi-buffers.md, ffi-views-errno.md | `variant ForeignTestSwitches.lengthsNotChecked`, `variant ForeignTestSwitches.spanLengthOfObject` |
| FFI-10 | The copy back of a span writes no byte outside the span. | ffi-views-errno.md | `variant ForeignTestSwitches.spanWholeWords` |
| FFI-11 | No worker outside a call holds an object in its span slots. | ffi-views-errno.md | `variant ForeignTestSwitches.spanSlotKept`, `verifier foreignSpanSlotsStrayLocked` |
| FFI-12 | `<errno>` answers the number the function left, whatever runs after it. | ffi-views-errno.md | `variant ForeignTestSwitches.errnoAfterDoor` |
| FFI-13 | A stop does not wait for a worker that is in C. | ffi-leave-vm.md | `variant ForeignTestSwitches.awayStillCounted` |
| FFI-14 | A worker in C holds no epoch back. | ffi-leave-vm.md | `variant ForeignTestSwitches.awayKeepsEpoch` |
| FFI-15 | A worker that comes back from C waits while a stop runs. | ffi-leave-vm.md | `variant ForeignTestSwitches.awayNoDoor`, `verifier "a worker came back from C while the stop's work ran"` |
| FFI-16 | A worker that comes back stores epoch 0 before it reads the epoch, and flushes its caches when a stop ran meanwhile. | ffi-leave-vm.md | `variant ForeignTestSwitches.awayNoZero`, `variant ForeignTestSwitches.awayNoFlush` |
| FFI-17 | The stack of a worker in C is scanned for it. | ffi-leave-vm.md, model young-collection | `variant ForeignTestSwitches.awayNotScanned`, `model AwayCallTests.swift claim1WithoutTheProxysScanTheStackIsLost` |
| FFI-18 | A worker that leaves or comes back without a lock stores its word and then reads the flag; a stopper stores the flag and then reads the words. Neither misses the other. | ffi-call-price.md, model young-collection | `variant ForeignTestSwitches.fastNoLoadAfterAway`, `variant ForeignTestSwitches.fastNoLoadAfterBack`, `variant ForeignTestSwitches.fastStopperLoadsFirst`, `model FastAwayTests.swift theClaimsHold` |
| FFI-19 | A worker that is on its way back is never taken for one in C. | ffi-call-price.md, model young-collection | `variant ForeignTestSwitches.fastBackReadAsAway` |
| FFI-20 | What is read of a call in progress is of one call. | ffi-parallel-calls.md, model young-collection | `variant ForeignTestSwitches.recordNoSecondLook` |
| FFI-21 | When a runner is in C and work is ready, the watcher has seen it. | model run-slots | `claim run-slots 1`, `variant ForeignTestSwitches.awayCountOnly`, `variant ForeignTestSwitches.watcherNoRecheck`, `variant ForeignTestSwitches.signalsNotWatched` |
| FFI-22 | Work that waits beside short calls back to back gets a runner. | ffi-call-slices.md, watcher-count-across-sleep.md, model run-slots | `claim run-slots 2`, `variant ForeignTestSwitches.watcherIgnoresWaitedWork`, `variant ForeignTestSwitches.watcherCountEndsAtSleep` |
| FFI-23 | The watcher counts no call while a stop is requested, and sleeps when no spare is left. | ffi-parallel-calls.md, ffi-leave-vm.md | `variant ForeignTestSwitches.watcherActsInStop`, `variant ForeignTestSwitches.watcherTimedWhenExhausted` |
| FFI-24 | A VM's end with a call in C, on any worker, is bounded: it gives up by name and frees nothing C may touch. | ffi-leave-vm.md, ffi-main-thread.md | `variant ForeignTestSwitches.shutdownJoinsUntimed`, `variant ForeignTestSwitches.shutdownIgnoresMain`, `variant ForeignTestSwitches.mainTurnUnbounded` |
| FFI-25 | A main turn made of C calls ends at its deadline. | ffi-main-thread.md | `variant ForeignTestSwitches.noDeadlineAfterCall` |
| FFI-26 | A binding marked `<mainThread>` is called on the process's main thread or refused before C is called. | ffi-main-thread.md | `variant ForeignTestSwitches.mainThreadNotChecked`, `variant ForeignTestSwitches.mainThreadThreadNotChecked` |
| FFI-27 | The VM's counts of calls are the sum over every worker. | ffi-views-errno.md | `variant ForeignTestSwitches.countersOneWorker` |
| FFI-28 | A `kajo` that serves a development session calls no C unless it was started with `--foreign on`. | ADR 0017 | `test ForeignCallTests.swift aServingTargetCallsNoCWithoutTheFlag` |
| FFI-29 | No shell and no app holds the C-call engine, but the builds of a project whose `KAJO_FOREIGN` is `YES`. | ADR 0017, ffi-apps.md | `gate new-check`, `gate apps` |
| FFI-30 | Whether a generated app calls C is decided by its project's `KAJO_FOREIGN` at the build: no launch argument, environment variable or request of a session turns it on. | ADR 0017, ffi-apps.md | `test AppForeignTests.swift onlyTheBuildTurnsCallingCOn`, `test AppProjectTests.swift callingCIsOneSettingOffAndOfEveryTarget`, `gate new-check` |
| FFI-31 | A new test switch of calling C moves no field a call loads: the switches are the last stored field of the state and of the config, and a new one goes after the ones a call reads. | ffi-apps.md | `test ForeignStateLayoutTests.swift theSwitchesAreTheLastStoredField`, `test ForeignStateLayoutTests.swift everyOtherFieldLiesBeforeTheSwitches`, `test ForeignStateLayoutTests.swift aNewSwitchGoesAfterTheOnesACallReads` |
| FFI-32 | A release image calls exactly the functions its host's table holds: it opens no library and looks up no symbol by name, and nothing a running program makes adds one. | ADR 0017, ffi-apps.md | `variant ForeignTestSwitches.releaseFindsByName`, `test ForeignReleaseTests.swift aReleaseImageCallsItsTablesFunctionsAndNoOther`, `gate new-check` |
| FFI-33 | A Release app's table takes no binding of a test class: one that inherits from `TestCase` or whose file lies in the directory `Tests` of its package. Every other binding is in it or fails the build by name. | ffi-apps.md | `test ForeignTableTests.swift theKernelsBindingsAreSortedAsWritten`, `test ForeignTableTests.swift aTestClassInheritsFromTestCaseOrLiesInTests`, `test ForeignTableTests.swift theLinkBindsTheTableAndNamesWhatIsMissing`, `gate new-check` |
| FFI-34 | One function says which file a library's pragma names on a system, for the VM's look and for the table an app's build writes for its target; every Apple system takes the Mac's name. | ffi-apps.md | `test ForeignTableTests.swift aLibrarysNameIsSaidForEachSystem`, `test ForeignTableTests.swift theBuildersNameIsTheTargetsNotTheHosts` |
| FFI-35 | A structure by value is passed only when the VM's size for it is the engine's own, and it is at most 1024 bytes. | ffi-structures.md | `test ForeignStructureSeamTests.swift aWrongSizeIsRefused`, `test ForeignStructureSeamTests.swift eachStructureEachWayAsC` |
| FFI-36 | What a structure's class says of its layout is not trusted: a binding is resolved only when the layout is well formed and has as many fields as the class's instances have variables, and a call reads and writes only an object whose class and size it has just compared. | ffi-structures.md | `test ForeignStructureStaleTests.swift aLayoutOverwrittenIsRefused`, `test ForeignStructureTests.swift eachRefusalCallsNothing` |
| FFI-37 | A structure's class that changed never meets the layout a binding was resolved with: the next call, on any worker, packs by the new one or is refused. | ffi-structures.md | `variant ForeignTestSwitches.structureNeverStale`, `test ForeignStructureStaleTests.swift aChangedClassNeverMeetsTheOldLayout` |
| FFI-38 | What a call with a structure answers and writes back is made before C is called: after C nothing is allocated for it and nothing can fail. | ffi-structures.md | `variant ForeignTestSwitches.structureMadeAfter`, `test ForeignStructureHoldTests.swift atTheHeapsEndNoCallIsMadeInVain` |
| FFI-39 | The instances of a structure's class are not reshaped while C has a call that will write into one. | ffi-structures.md | `variant ForeignTestSwitches.heldNotRefused`, `test ForeignStructureHoldTests.swift aChangeOfTheClassWaitsForC` |
| FFI-40 | What a structure call makes ahead is held in the worker's own slot from the moment it is made, and the slot is empty when the primitive has ended. | ffi-structures.md | `variant ForeignTestSwitches.structureHeldLate`, `test ForeignStructureStaleTests.swift theVerifierStillReportsTheFifthSlot` |
| FFI-41 | The layouts are compared again after what a call needs is made: a class that changed meanwhile is not packed by the old one. | ffi-structures.md | `variant ForeignTestSwitches.structureComparedOnce` |
| FFI-42 | A structure class's variables, their types and the layouts made from them change in one hold of the registry's lock, and a removed class has no layout. | ffi-structures.md | `test ForeignStructureChangeTests.swift noLayoutNobodyWroteIsPut`, `test ForeignStructureChangeTests.swift anotherDefinerIsLetInAfterTheChange`, `test ForeignStructureChangeTests.swift aClassRemovedAndDefinedAgain` |

## IMG: images, the kernel, live classes

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| IMG-1 | A damaged image is refused with a reason; it never loads and never traps. | object-model.md | `verifier verifyImage`, `test ImageFileTests.swift theImageLoaderRejects`, `test ImageFileTests.swift mutatedImagesLoadCleanOrAreRejected`, `gate fuzz` |
| IMG-2 | Every saved Process's frames, lists and Contexts agree with its methods, or the image is refused. | image-processes.md | `verifier verifySavedProcesses`, `test SavedProcessLoaderTests.swift theLoaderRefusesASavedProcess` |
| IMG-3 | A method enters a class only through the bytecode verifier. | AGENTS.md, ADR 0009 | `verifier verifyHeapMethod`, `kernel LiveCompileTest>>testMakeVerifiesAndCopies`, `test LoaderV1Tests.swift theLoaderRejectsMalformedV1Constructs` |
| IMG-4 | Class, Method and MethodDict are sealed: no primitive makes, reads, writes or exchanges an instance, and they take only methods that send. | AGENTS.md, object-model.md | `kernel LiveCompileTest>>testSealedClassesStayClosed`, `test PrimitiveTests.swift primitivesCheckTheirArguments` |
| IMG-5 | A release image installs no method, and nothing clears its flag. | ADR 0009, kernel-live.md | `test LiveInstallTests.swift installingWorksInADevelopmentImageAndIsForbiddenInTheSameImageSealed` |
| IMG-6 | A class is not reshaped or removed while a frame of any Process runs one of its methods. | ADR 0009, live-classes.md | `kernel LiveClassTest>>testARunningMethodRefusesTheReshape`, `test JitProtocolTests.swift aClassIsNotReshapedOrRemovedUnderItsCompiledLoop`, `test InstallInTheStopTests.swift aReshapeWhileAnInstallWaitsIsRefused`, `kernel LiveClassTest>>testAnInstallThatWaitsRefusesTheReshape` |
| IMG-7 | A class change is made whole or not at all, and no method in the heap names a slot its class lacks. | ADR 0009, live-classes.md | `kernel LiveClassTest>>testARemovalThatBreaksAMethodChangesNothing`, `kernel ClassFuzzTest>>testSeededReshapesAreRefusedOrAccepted`, `test LiveClassTests.swift aClassDefinedAndReshapedAtRunTimeSavesAndLoads` |
| IMG-8 | The literals of a method made at run time are remembered like any store. | verifier-faults.md | `test VerifierFaultsKernelTests.swift aMadeMethodsYoungLiteralIsRememberedAndSurvivesAScavenge` |
| IMG-9 | A Process asked to stop or to end is not saved with the ask lost. | review-fixes.md | `test ZeroingTests.swift aSaveWaitsForPendingInterrupts` |
| IMG-10 | `kernel/` written out by the image is `kernel/`, byte for byte. | ADR 0009 | `test TonelRoundTripTests.swift theKernelWrittenOutIsTheKernelByteForByte` |
| IMG-11 | The two compilers accept, refuse and compile alike. | ADR 0009, review-fixes.md | `test ReviewFixesPart2Tests.swift bothCompilersAgreeOnTheCorpus`, `test ReviewFixesPart2Tests.swift bothCompilersRefuseAtEveryEncodingLimit` |
| IMG-12 | Types compile to nothing, and a release image holds no checker and no signature. | types-2.md, types-3.md | `test TypesTests.swift typesCompileToNothing`, `test TypeCheckerTests.swift aReleaseImageHoldsNoCheckerAndNoSignature`, `gate new-check` |
| IMG-13 | A release image defines, reshapes and removes no class. (The kernel has a test of it, and no gate runs it in a release image.) | ADR 0009, live-classes.md | none |
| IMG-14 | A method with a primitive number is made, installed, remade and loaded only in a class the image builder marked as the kernel's, and the builder refuses one before anything of the build runs; a C binding (173) is the one exception. | kernel-primitives.md | `variant TestSwitches.anyClassMayCarryAPrimitive`, `kernel LiveCompileTest>>testAPrimitiveIsTheKernelsOnly`, `test KernelPrimitiveTests.swift everyWayToAMethodAsksTheRule`, `test KernelPrimitiveTests.swift theBuildRefusesAnAppsPrimitiveBeforeAnythingRuns`, `test PrimitiveRuleTests.swift theLoaderRefusesAPrimitiveInAClassWithoutTheMark`, `test PrimitiveRuleTests.swift installRefusesAPrimitiveInAClassWithoutTheMark`, `verifier verifyHeapMethod` |
| IMG-15 | What a primitive checks and then relies on in its own stop it checks in that stop: that a class is registered and not removed, and what a sealed class's extension names (98, 143), which classes a walk is for (167, 168), that no object is sealed or read-only (8). The switch shows these. 97 makes its checks there too, `verifyHeapMethod` among them, but no order can show it: its method is on a stack, so IMG-6 refuses the class change. | install-in-the-stop.md | `variant OwnStopTestSwitches.checksBeforeStop`, `test InstallInTheStopTests.swift aRemovalAfterItsClassIsRemovedFails`, `test InstallInTheStopTests.swift theSecondRemovalFromASealedClassFails`, `test InstallInTheStopTests.swift aMethodIsNotMadeForAClassFreedMeanwhile`, `test InstallInTheStopTests.swift instancesAreThoseOfTheClassAsked`, `test InstallInTheStopTests.swift anObjectMadeReadOnlyMeanwhileIsNotExchanged` |
| IMG-16 | The earlier versions of methods that a redefinition forwards are held from before its first stub is allocated: a collection in it frees none of them. | install-in-the-stop.md | `variant OwnStopTestSwitches.versionsNotHeld`, `test InstallInTheStopTests.swift earlierVersionsLiveUntilTheyAreForwarded` |
| IMG-17 | A removed class takes no method, on either side: its dictionaries stay empty, so a freed metaclass has none. | install-in-the-stop.md | `variant OwnStopTestSwitches.removedClassTakesMethods`, `test InstallInTheStopTests.swift anInstallAfterItsClassIsFreedFails` |
| IMG-18 | A redefinition forwards every method of a reshaped class that it did not make, whatever root names it, or is refused: for a stack word, and for a place whose reader would go on with the old method. | install-in-the-stop.md | `variant OwnStopTestSwitches.rootedVersionsSkipped`, `variant OwnStopTestSwitches.copiesForwarded`, `test InstallInTheStopTests.swift aVersionOnlyARootNamesIsForwarded` |

## TASK: task groups and promises

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| TASK-1 | When a group has ended, every task in it has ended: however `run:` is left, and in the order cancel, then wait. | model task-group, task-groups-kernel.md | `claim task-group 1`, `claim task-group 4`, `model TaskGroupModelTests.swift theExitOfRunWaitsAfterItsCancel`, `kernel TaskGroupTest>>testRunWhoseProcessIsTerminatedLeavesNothingBehind`, `kernel TaskGroupTest>>testManyGroupsWithFailuresAndTerminatesLeaveNothingAlive` |
| TASK-2 | Every task has its mark and its ask before anybody waits for one, and the mark comes before the ask. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift aCancelAsksBeforeItWaits`, `model TaskGroupModelTests.swift theMarkComesBeforeTheAsk`, `kernel TaskGroupTest>>testEveryTaskIsAskedBeforeAnyIsWaitedFor`, `kernel TaskGroupTest>>testEveryTaskIsAskedBeforeAnyIsWaitedForFailsWithoutTheRule` |
| TASK-3 | A task reads its mark before its block: a Process with no turn yet refuses the ask. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift aTaskWithNoTurnReadsItsMark`, `kernel TaskGroupTest>>testATaskWhoseFirstTurnFindsItsMarkRunsNoBlock` |
| TASK-4 | A group that has stopped starts nothing: `spawn:` reads that, registers and starts under the lock and in an exit block. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift spawnReadsCancellingUnderTheLock`, `model TaskGroupModelTests.swift anAskDoesNotCutASpawn`, `kernel TaskGroupTest>>testASpawnAfterACancelStartsNothing` |
| TASK-5 | An error in a task reaches somebody once: `run:` signals it, a block of the group handles it, who asked for it is told (TASK-21), or it is reported; the first one stops the others of a `run:`. | model task-group, task-groups-kernel.md | `claim task-group 2`, `model TaskGroupModelTests.swift aFailureAsksTheOthers`, `model TaskGroupModelTests.swift anErrorThatRunDoesNotRaiseIsReported`, `kernel TaskGroupTest>>testTwoFailuresTellSomebodyOnceEach`, `kernel TaskGroupTest>>testAnErrorThatRunDoesNotSignalIsReported`, `kernel TaskGroupTest>>testAFailureAsksTheOthersFailsWithoutTheRule` |
| TASK-6 | A failure's way to its group, with the asks of the others, runs in an exit block, and so does the block of `onError:do:`: no ask cuts either. | model task-group, task-groups-kernel.md | `claim task-group 5`, `model TaskGroupModelTests.swift anAskDoesNotCutAFailure`, `model TaskGroupModelTests.swift aHandlerIsNotCutByAnAsk`, `kernel TaskGroupTest>>testAHandlerThatCancelsItsGroupRunsToItsEnd` |
| TASK-7 | The end of a task is read from its Process, which the VM ends and signals however it dies, and a wait wakes at any task's end: a task that died untold is a failure. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift theEndIsReadFromTheExitSemaphore`, `model TaskGroupModelTests.swift theWaitSeesAnyTasksEnd`, `kernel TaskGroupTest>>testATaskThatWasEndedWhereItStoodStopsTheOthers`, `kernel TaskGroupTest>>testValueOfATaskThatWasEndedWhereItStood` |
| TASK-8 | `cancel` waits for nothing, and a task that cancels its own group ends in its `cancel` as an ask would end it. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift aCancelNeverWaits`, `model TaskGroupModelTests.swift aTaskThatCancelsItsGroupIsAskedToo`, `kernel TaskGroupTest>>testCancelWaitsForNothing`, `kernel TaskGroupTest>>testATaskThatCancelsItsOwnGroupInAnExitBlockFinishesTheBlock` |
| TASK-9 | `wait` is refused for every group the sender runs inside, and a Process terminated in a `wait` stops waiting and leaves the others awake. | model task-group, task-groups-kernel.md | `claim task-group 3`, `model TaskGroupModelTests.swift aWaitForAGroupTheSenderRunsInsideIsRefused`, `model TaskGroupModelTests.swift aWaitCanBeAsked`, `kernel TaskGroupTest>>testWaitIsRefusedInsideTheGroup`, `kernel TaskGroupTest>>testAProcessTerminatedInItsWaitStopsWaiting` |
| TASK-10 | Each waiter of a broken promise signals a copy of the error; in the block of a `run:` that stopped, the first error, which then counts as signalled. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift valueInTheBlockGivesTheFirstError`, `model TaskGroupModelTests.swift aCopyIsKnownAsTheFirstError`, `kernel TaskGroupTest>>testTwoWaitersOfABrokenPromiseEachGetACopy`, `kernel TaskGroupTest>>testValueInTheBlockOfAStoppedRunSignalsTheFirstError` |
| TASK-11 | An error that stopped a task for the debugger counts when the developer ends the task; until then the others run on. | task-groups-kernel.md | `kernel TaskGroupTest>>testAnErrorCountsWhenTheDeveloperLetsTheTaskGo` |
| TASK-12 | A promise that broke and that nobody asked by the end of its group is the group's error; one that was asked is not. | task-groups-kernel.md | `kernel TaskGroupTest>>testABrokenPromiseNobodyAskedIsTheErrorOfRun`, `kernel TaskGroupTest>>testABrokenPromiseSomebodyAskedIsNotTheErrorOfRun`, `kernel TaskGroupTest>>testABrokenPromiseNobodyAskedInAnIndependentGroup` |
| TASK-13 | A time limit is a cancel with a clock: who gave it gets `TimedOut`, and the clock of a `run:` ends with its group. | task-groups-kernel.md | `kernel TaskGroupTest>>testValueWithinGivesUpAndCancels`, `kernel TaskGroupTest>>testRunWithinStopsTheTasksAndSignalsTimedOut`, `kernel TaskGroupTest>>testRunWithinAnswersWhatCameInTime` |
| TASK-14 | With `atMost:` no more tasks run at once than it says; one that waits for its place is over at once when it is cancelled, and one that died gives its place back. | task-groups-kernel.md | `kernel TaskGroupTest>>testAtMostRunsNoMoreAtOnce`, `kernel TaskGroupTest>>testAQueuedTaskIsCancelledWithoutABeginning`, `kernel TaskGroupTest>>testATaskThatDiedGivesItsPlaceBack` |
| TASK-15 | In a development image `value`, `wait`, `run:` and `run:within:` on the UI's event loop are errors, and no block of a `run:` begins there; `whenResolved:` sent there runs its block there, as an event, and not after a cancel of the group. (Shown in a host that runs the loop: the Mac shell's tests.) | task-groups-kernel.md | `kernel TaskGroupTest>>testValueOnTheEventLoopIsAnError`, `kernel TaskGroupTest>>testWaitOnTheEventLoopIsAnError`, `kernel TaskGroupTest>>testRunOnTheEventLoopIsAnError`, `kernel TaskGroupTest>>testWhenResolvedSentOnTheEventLoopRunsThere`, `kernel TaskGroupTest>>testNoLateAnswerComesToTheEventLoopAfterACancel`, `gate mac-shell-tests` |
| TASK-16 | A task's last act is in the first frame of its Process: an ask at its first send ends a cancelled task, not a dead one. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift aTasksLastActIsThereBeforeTheFirstAsk`, `kernel TaskGroupTest>>testATasksLastActIsThereBeforeItsFirstSend`, `kernel TaskGroupTest>>testACancelRightAfterASpawnEndsATaskWithNoTurnYet` |
| TASK-17 | A block given with `whenOver:` runs once, however its promise ended (resolved, broken, cancelled before a task's first turn or later, with its group, found dead) and whoever is asked meanwhile; on the UI's event loop as an event there, and not after a cancel of the group. | model task-group, task-groups-kernel.md | `claim task-group 6`, `model TaskGroupModelTests.swift everyEndRunsTheOverBlocks`, `model TaskGroupModelTests.swift anAskDoesNotCutTheOverBlocks`, `model TaskGroupModelTests.swift anOverBlockIsGivenUnderTheLock`, `kernel TaskGroupTest>>testWhenOverRunsHoweverAPromiseEnds`, `kernel TaskGroupTest>>testWhenOverOfATaskCancelledBeforeItsFirstTurn`, `kernel TaskGroupTest>>testWhenOverOfATaskThatDied`, `kernel TaskGroupTest>>testAnAskDoesNotCutTheOverBlocks`, `kernel TaskGroupTest>>testAnErrorOfAnOverBlockLeavesTheOthersTheirTurn`, `kernel TaskGroupTest>>testWhenOverSentOnTheEventLoop`, `gate mac-shell-tests` |
| TASK-18 | A promise of a subclass that `promiseOf:` made belongs to its group as one of `promise` does: `run:` waits for it, a cancel of the group cancels it, and the subclass hears of that by `whenOver:`. | task-groups-kernel.md | `kernel TaskGroupTest>>testAGroupOwnsAPromiseOfASubclass`, `kernel TaskGroupTest>>testASubclassHearsOfItsCancel` |
| TASK-19 | A group holds no task after its end and nothing a task answered or failed with, and `wait` still answers after the Process has ended. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift theEndIsReadFromTheExitSemaphore`, `kernel TaskGroupTest>>testAGroupHoldsNothingOfATaskThatHasEnded`, `kernel TaskGroupTest>>testRunAnswersItsBlocksValueOnceEveryTaskHasEnded` |
| TASK-20 | A wait looks at every task only for a signal that nobody told of, and a task that died is found by whoever waits, also when another waiter took its signal and was asked. | model task-group, task-groups-kernel.md | `model TaskGroupModelTests.swift aSignalIsCountedBeforeItIsTaken`, `model TaskGroupModelTests.swift whatALeaderTakesWithItIsCounted`, `model TaskGroupModelTests.swift theFirstLookReadsTheCount`, `model TaskGroupModelTests.swift aLastActTellsOfItsEnd`, `kernel TaskGroupTest>>testNoWaitLooksAtEveryTask`, `kernel TaskGroupTest>>testADeathWhoseSignalAWaiterTookWithItIsFound` |
| TASK-21 | In an independent group an error that somebody had asked for when the promise broke is told there and not reported; one that nobody asked for is reported. A block of `onError:do:` runs either way. | model task-group, task-groups-kernel.md | `claim task-group 2`, `model TaskGroupModelTests.swift anErrorSomebodyAskedForIsNotReported`, `model TaskGroupModelTests.swift whetherSomebodyAskedIsReadAsThePromiseBreaks`, `kernel TaskGroupTest>>testAnErrorSomebodyAskedForIsNotReported`, `kernel TaskGroupTest>>testADeathSomebodyAskedForIsNotReported`, `kernel TaskGroupTest>>testATaskOfAnIndependentGroupFailsAlone` |

## HOST: the host surface, shells, apps

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| HOST-1 | No oop crosses the host surface (`Sources/KajoVM/Shell/`). | AGENTS.md | none |
| HOST-2 | Once objects move, host code never reads a heap object outside the VM. | AGENTS.md | none |
| HOST-3 | A closed shell refuses every call of its host; none reads freed memory. | closed-shell-calls.md | `test ClosedShellCallsTests.swift everyPublicMemberIsCheckedOrExempt`, `test ClosedShellCallsTests.swift theGuardRefusesEveryCheckedCallAfterClose`, `by-hand closed-shell-runTurn`, `by-hand closed-shell-spawn`, `by-hand closed-shell-liveProcessCount` |
| HOST-4 | `ShellVM.close` frees the VM, whatever Delay, event or request is pending. | shell-close.md | `test ShellCloseTests.swift aShellClosedWithADelayPendingFreesItsVM`, `by-hand shell-close` |
| HOST-5 | A descriptor of the development protocol's host side is closed exactly once and never under an operation, and no system call is made on its raw number outside its type. | descriptor.md | `test DescriptorTests.swift closeTwiceFromTwoThreadsClosesOnce`, `test DescriptorTests.swift closeUnderAnOperationWaitsForItToLeave`, `test DescriptorTests.swift noSystemCallOnARawNumberOutsideTheType` |
| HOST-6 | A view call off the main thread moves its Process to the main worker, and the host makes it on the main thread. | ADR 0004, ADR 0010 | `test ShellTests.swift aViewCallOffMainHopsToTheMainThread` |
| HOST-7 | A native view is released when its wrapper dies. | ADR 0010 | `test ShellTests.swift deadWrappersReleaseTheirHandles` |
| HOST-8 | The image names a file to save, never a folder; the host decides where it lands, and no link moves the write. | AGENTS.md, image-save-path.md | `test SavePathTests.swift everyNameTheRuleRefusesIsAValueAndNothingIsWritten`, `test SavePathTests.swift aLinkPlantedDuringASaveDoesNotMoveTheWrite` |
| HOST-9 | The file primitives reach no file outside the sources directory, through any component. | vm-teardown.md | `test LiveClassTests.swift theFilePrimitivesStayInTheirDirectory` |
| HOST-10 | A Release app holds no transport, no compiler and no shell mode, and an iOS app never holds the compiler. | ADR 0014 | `gate new-check`, `gate apps` |

## DEV: the development protocol, trust

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| DEV-1 | No request is served before a session is opened with the token. | ADR 0011 | `test DevProtocolTests.swift noSessionWithoutTheToken`, `test PhoneTransportTests.swift theServerServesTCPWithTheTokenRuleAndTheLimits` |
| DEV-2 | Every request is checked in the target; the image is handed only the canonical form of a request that passed. | AGENTS.md, ADR 0011 | `test DevProtocolTests.swift theRequestParserRefusesWhatIsNotARequest`, `test DevProtocolTests.swift malformedRequestsAreRepliesAndTheTargetGoesOn`, `gate fuzz` |
| DEV-3 | A release image does not serve, and its Processes never stop for a debugger. | AGENTS.md, ADR 0011 | `test DevProtocolTests.swift aReleaseImageServesNoProtocol`, `test AppServingTests.swift aDevelopmentHalfOverAReleaseImageCannotServe`, `test DevelopmentAnswersTests.swift aReleaseImageNeverStops` |
| DEV-4 | No token enters the image, not even a typed one. | AGENTS.md, ADR 0011 | `test PhoneTransportTests.swift aTokenIsPairedInTheHostNeverInTheImage` |
| DEV-5 | A kept token is in a file only its user can read, written whole or not at all. | ADR 0011, review-fixes.md | `test ReviewFixesPart2Tests.swift theTokenStoreKeepsOnlyWhatItWroteAndRefusesAWideMode` |
| DEV-6 | No token is written to a log. | AGENTS.md | none |
| DEV-7 | A new token ends every session. | ADR 0011 | `test PhoneTransportTests.swift aNewTokenEndsEverySession` |
| DEV-8 | Every request gets a reply, also when its Process dies or the heap is full. | ADR 0011, review-fixes.md | `test ReviewFixesPart2Tests.swift aRequestEndedByAVMErrorIsAnswered`, `test ReviewFixesPart2Tests.swift aRequestWhoseProcessIsTerminatedIsAnswered`, `test ReviewFixesTransportTests.swift aRequestTheImageCannotAllocateIsNotLost` |
| DEV-9 | Connections with no session are bounded in number, time and bytes. | review-fixes.md | `test ReviewFixesTransportTests.swift connectionsWithoutASessionAreBounded` |
| DEV-10 | No request can suspend, step or end the protocol's own Process. | review-fixes.md | `test ReviewFixesTransportTests.swift theProtocolProcessIsNotSuspendedOrTerminated` |
| DEV-11 | The host decides each connection's project directory; the image never names one. | project-directory.md | `test ProjectDirectoryTests.swift aConnectThatNamesADirectoryIsRefusedAndNothingIsWritten`, `test ProjectDirectoryTests.swift eachTargetWritesOnlyIntoItsOwnDirectory` |
| DEV-12 | A remove in a reply's files never takes a directory. | review-fixes.md | `test ReviewFixesTransportTests.swift aProjectRemoveNeverTakesADirectory` |
| DEV-13 | A reply goes to a client only from the serving its request came under, and only that serving's protocol Process takes a request: nothing a saved image had begun is answered to a client of the new host. | development-protocol.md, ffi-apps.md | `test ResumedRequestTests.swift anOldRequestsReplyBeforeTheHookReachesNoNewClient`, `test ResumedRequestTests.swift aRequestTheProtocolProcessWasTakingIsNotAnsweredToANewClient`, `test ResumedRequestTests.swift withAnyRegistrationTheOldReplyReachesTheNewClient` |
| DEV-14 | A resumed image ends the request Processes it was saved with, but for the one that saved it and those stopped for the debugger, and leaves a serving of its own host alone. | development-protocol.md, ffi-apps.md | `test ResumedRequestTests.swift aResumedImageEndsTheRequestItWasSavedWith`, `test ResumedRequestTests.swift aRequestThatSavesGoesOnAndAnswersNobody`, `test ResumedRequestTests.swift aStoppedRequestStaysStopped`, `test ResumedRequestTests.swift theHookLeavesAServingOfThisHostAlone` |

## PLAT: the platform module, the build

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| PLAT-1 | Every call the core makes to the operating system goes through `Sources/KajoVM/Platform/`. | AGENTS.md, foundations.md | `test PlatformRuleTests.swift noOperatingSystemCallOutsideThePlatformModule` |
| PLAT-2 | In `Platform/`, each system's imports sit in that system's own branch. | linux.md | `test PlatformRuleTests.swift eachSystemsImportsSitInItsOwnBranch` |
| PLAT-3 | The VM core builds with strict memory safety and with no warning, for macOS and for iOS: every unsafe construct carries `unsafe`. | AGENTS.md | `gate clean-build`, `gate ios-check` |
| PLAT-4 | The compilers and the generator hold no `unsafe`, and code outside the core should not need it. | AGENTS.md | none |

## TEST: rules about tests and gates

| Id | What must stay true | Stated in | Held by |
|---|---|---|---|
| TEST-1 | Every test switch of the VM has a row that names the test that sets it, and every broken variant names its rule here. | AGENTS.md, review-3-small-fixes-part-2.md | `test SwitchTableTests.swift everySwitchHasARow`, `test InvariantsTests.swift everyRowHoldsAgainstTheTree` |
| TEST-2 | Each rule of a model is needed: with it off, the model finds a claim broken. | model native-tier | `gate model-check` |
| TEST-3 | A change to a concurrent protocol starts in its model, in the same commit. | AGENTS.md | none |
| TEST-4 | The default build holds nothing of the seeded scheduler. | seeded-scheduler.md | `test SeededRuleTests.swift theSeededSchedulerIsCompiledOnlyUnderItsFlag`, `gate seeded` |
| TEST-5 | Every atomic of the core has a row that says whether it is a scheduling point. | seeded-points.md | `test SeededRuleTests.swift everyCoreAtomicHasARow` |
| TEST-6 | The seeded scheduler still finds each broken variant it holds a seed for. | seeded-scheduler.md | `test SeededVariantTests.swift theSchedulerStillFindsTheVariant`, `gate seeded` |
| TEST-7 | A test that Linux skips, or that runs smaller before a push, has a row that says why. | linux.md, check-time.md | `test LinuxRows.swift everyTestSkippedOnLinuxHasARow`, `test TestSize.swift everySizedTestHasARow` |
| TEST-8 | No two tests take one tally. | native-tier-compile.md | `test TallyRuleTests.swift everyTallyIsTakenByOneFunctionOrHasARow` |
| TEST-9 | A primitive that exists for a test fails in every VM that is not that test's. | review-fixes.md | `test ZeroingTests.swift testPrimitive39RunsOnlyWhenATestAsks` |
| TEST-10 | A test waits on progress, never on a clock, makes the order it asserts, and prints what it compared. | AGENTS.md | none |
| TEST-11 | A default engine that fell back to the interpreter fails its gate. | loop-pin-hot-default.md | `gate jit-default` |
| TEST-12 | Every file under `scripts/` says which gate it owes, and `AGENTS.md` stays at most 12 KB with no import. | AGENTS.md, decision 65 | `script check-tier-test.sh` |
| TEST-13 | A speed claim or a default is decided by a rule written before the numbers, on aligned builds, with a control. | AGENTS.md | none |
| TEST-14 | A change to an expected result is named by the gates that run on it. | AGENTS.md, decision 137 | `script check-tier-test.sh` |
