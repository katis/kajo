# A method is checked in the stop that installs it

## Status

Built 2026-12-27 by a build agent, reviewed, and the review's findings fixed
("As measured", "As built" and "The heavy checks" below). What follows is the brief as it was written.

Brief, 2026-12-27, by the main session while the owner was away ("Keep
working on this, independently"). Two faults that the build of what a
worker keeps across a stop found beside its own work and did not fix
(decision 156; `docs/OPEN.md`, "Next, in order", item 1, and the first
lead under "Thin or unexplained"). `docs/PROCESS.md` lets a follow-up
for a bug a module found start without asking. The owner may reverse
the decision to build it, and each choice below.

Both stand by reading. No run shows either.

## What it is

Two places where a class change and something beside it do not agree
on what they hold.

 - **A.** Primitives 97 and 98 (`addSelector:withMethod:`,
   `removeSelector:`) check the class and the method, then stop the
   world, then install. The stop may first wait for another worker's
   stop. If that stop is a class change, the method is installed in a
   class it was not checked against. This is a trust boundary: "a
   method enters a class only through the verifier" (IMG-3), "no
   method in the heap names a slot its class lacks" (IMG-7).
 - **B.** `redefine` gets a list of every Method in the heap, and for
   each earlier version of a reshaped class's methods allocates a
   stub. A collection inside one of those allocations can free the
   earlier versions the loop has not reached, and the loop then reads
   them.

## What is known

Read by the main session at 3ba3f01f. Nothing was run. Check each line
against the code before building on it.

 - `primInstallMethod` (`Sources/KajoVM/ObjectModel/ObjectModelPrimitives.swift`,
   about line 257). Before the stop: `installTarget` or `sealedTarget`
   gives the class index `ci`; for a sealed class `lookupInDictionary`
   and `sealedExtensionProblem` read the subject; for an install the
   method's class, selector and flags are read and
   `verifyHeapMethod(om, c.arg1, classIndex: ci, ...)` runs. Then
   `stopWorld(vm, w, retry: true, keeping: [receiver, selector, method])`,
   and in it `installInDictionary(m, c.receiver, c.arg0, c.arg1, ...)`.
   Nothing is checked again in the stop.
 - `stopWorld` with `retry: true` (`Workers/Safepoint.swift`, about
   line 512) parks for another worker's stop as often as one is
   requested, then stops the world itself. Its comment: `keeping` "is a
   root of this stop's own work only".
 - What another worker's stop can do in that wait, as far as read:
   a `redefine` of the receiver (`ObjectModel/LiveClasses.swift`,
   `inStop`) that reshapes it, so that the method names a slot the new
   shape lacks; the same `redefine` forwards every Method of a
   reshaped class that is not in the new set to a stub and frees the
   entry forwarded from, and a method made and not yet installed has
   the receiver as its method class, so it is in that walk; a class
   removed, so that `om.classOop(ci)` is no longer the receiver.
 - `PrimitiveCall` holds copies of the receiver and two arguments
   (`Interpreter/Primitives.swift`). Whether the worker's stack still
   holds them during the primitive, where a stop's roots find them and
   a forward rewrites them, is a starting position below.
 - `redefine`'s loop (`ObjectModel/LiveClasses.swift`, about lines 547
   to 558): `for meth in om.allInstances(of: WellKnown.method) where
   ...`, in it `makeStub(m, for: meth, sending: stubSelector, roots:
   keep)`, then `keep.append(stub)`, `forwardFrom.append(meth)`. The
   list itself is in no root. The loop's own comment says it reaches
   methods that are "garbage not yet swept".
 - The four callers of a retrying stop in the product, as grep shows
   them: `Workers/Poll.swift:112` (a full collection),
   `ObjectModel/LiveClasses.swift:98` (`inStop`),
   `ObjectModel/ObjectModelPrimitives.swift:289` (this one), and the
   host's in `Workers/VM.swift` (lines 310, 327, 955, 961, 978, 1016).
 - What a worker keeps across a stop is built (decision 156,
   `docs/modules/kept-across-stops.md`): `Worker.kept` and
   `Worker.held` are roots of every stop and a forward rewrites them
   (row SAFE-18). That module's sweep table is where lead B comes
   from; read its row.
 - A release image installs no method (IMG-5), so A is a fault of a
   development image only. B is too (`redefine` is refused there).
 - The nearest earlier made-order tests of a class change:
   `Tests/KajoVMTests/ObjectMemory/ReshapeOrderTests.swift`, and for a
   stop inside a primitive `docs/modules/primitive-stops.md` with
   decision 90. For an order made beside another worker's stop:
   `Tests/KajoVMTests/Workers/KeptAcrossStopsTests.swift`.

## Starting positions

To be measured in part 1. Say where one was wrong.

 1. A's order can be made: worker 1 is in primitive 97 and parks for
    worker 2's `redefine`, which removes an instance variable the
    method reads. Afterwards the class holds a method that names a slot
    it lacks, and the heap check that an image save runs refuses the
    heap or a send of the method reads past the object.
 2. A's order with the method forwarded: worker 2's `redefine` forwards
    the method worker 1 is about to install. Afterwards the class's
    dictionary holds the freed entry, or the stub. Which one depends on
    whether the stack still names the method; say which.
 3. A's order with the class removed in the wait: the method is
    installed into an object that is no longer class `ci`.
 4. Primitive 98 across the same waits: what it reads before the stop
    and uses in it. Expected: for a sealed class the subject of
    `sealedExtensionProblem` is read before; otherwise only the class
    index.
 5. B can be made: two or more earlier versions that nothing names, a
    heap so full in the stop that a stub's allocation collects.
    Expected: the loop reads a freed entry (the stop verifier or the
    address sanitizer names it), or forwards one.
 6. No other caller of a retrying stop reads an oop or checks a fact
    before the stop and relies on it in the stop. Read each caller in
    the list above and `inStop`'s callers; give a table of what each
    reads before and uses after.
 7. The verifier is cheap enough to run inside a stop: measure
    `verifyHeapMethod` over every method of the kernel image, the
    median and the largest, in a release build. Expected: the largest
    is under 100 microseconds.

## Parts

 1. **Show, and build nothing else.** For positions 1 to 5 a test that
    makes the order and fails on the starting commit, with the seam it
    needs (a test switch or a hook that is off outside tests and off
    the hot paths). Positions 6 and 7 are a table and a number. What
    was found goes into this file under "As measured". A position that
    cannot be made is reported with what holds it, and its fix is not
    built.
 2. **Fix A.** Every check primitives 97 and 98 make is made inside the
    stop, on the receiver, the selector and the method as they are
    then, read from where a stop's roots hold them and a forward
    rewrites them. A refusal found in the stop answers what the same
    refusal answers today (the failure, or the String for a sealed
    class; the String is allocated after the stop). The result is the
    one a run would give in which the other worker's change came
    first. The path with no VM does the same checks in the same order.
 3. **Fix B.** The earlier versions the loop will read are held before
    the first stub is allocated, or the loop is made so that it reads
    no entry a collection in it could have freed. A version that
    nothing else names may still be forwarded to a stub, as today.
 4. **The other callers** of position 6: one with the same shape and a
    fix of a few lines is fixed here with its test; anything larger is
    a lead in the hand-back.

## Tests

Before the code where possible. Each prints what it compared, waits on
progress and makes the order it asserts.

 - One made-order test for each of positions 1 to 5 that stands, each
   failing on the starting commit and with its broken variant.
 - Broken variants behind a test switch, with their rows in
   `SwitchTableTests`: the install's checks before the stop (A), the
   list not held (B).
 - After each made order the heap passes the checks an image save
   runs, and the class answers the selector with a method that fits
   it, or does not answer it.
 - A kernel test through `addSelector:withMethod:` beside a class
   change from another Process, as far as the kernel can make the
   order; if it cannot, say so.
 - The new suites run in a release build twenty times before the
   review, kept (`docs/lessons/tests.md`).

## The bar

 - Each made-order test fails on 3ba3f01f and with its broken variant,
   and passes on the final commit: debug, and 20 of 20 in release.
 - `LiveInstallTests`, `LiveClassTests`, the kernel's `LiveCompileTest`
   and `LiveClassTest` pass as before; no expected result of theirs
   changes.
 - A rule written here, before any number: an install's stop. Median
   time of the stop of primitive 97 for the kernel's largest method,
   the final commit against the starting commit, aligned release
   builds, seven rounds, with a control (start against start). Bound:
   the final median is at most the starting median plus the largest
   `verifyHeapMethod` time of position 7 plus 20 microseconds. If
   position 7's largest is over 1 millisecond, stop after part 1 and
   say so: open question 1 is then the owner's.
 - `just arc-check` green with no count changed. Neither fix is on a
   hot path; the dispatch loop, sends and allocation do not change.

## Rules of the house that bind here

 - Trust boundaries are primitives. Nothing in the fix trusts a
   compiler or a caller's earlier check.
 - A new rule in the VM has a test that fails without it (a broken
   variant behind a test switch) and its row in `docs/INVARIANTS.md` in
   the same commit. Expected: IMG-3 and IMG-7 gain the new checks, or a
   new row says "a method is checked against its class as the class is
   in the stop that installs it"; a row for B.
 - The stop protocol does not change. If a fix needs a stop to root or
   to forward something it does not today, that is a change to a
   concurrent protocol: stop, say so, and the model
   (`models/`, `docs/models/young-collection.md`) changes first.
 - No oop crosses the host surface. Every call to the operating system
   goes through `Sources/KajoVM/Platform/`.
 - A test waits on progress, never on a clock; makes the order it
   asserts; prints what it compared.
 - A commit that changes an expected result is named in the hand-back's
   first lines.

## Not in this module

The three other leads of decision 156 (a finalization's signal, the
uses of an `ExternalBytes`, `growBucket`). The design of class changes.
IMG-13's missing check. The native tier's request at an install
(`nativeRequestAtInstall`) beyond keeping it where it is. Any change to
what a stop roots.

## Deliverables

The tests and their switches; the two fixes; the rows; this file's "As
measured" (part 1) and "As built"; the table of position 6; the kept
files in `~/kajo-scratch/install-in-the-stop/`; the hand-back map.

## Open questions

Build the recommended option; decisions only.

 1. The checks inside the stop (recommended: simple, and one order),
    or the checks before it and in the stop only "nothing changed since"
    with a retry from the top. The second keeps the stop short; it is
    wanted only if position 7 says the verifier is slow.
 2. What primitive 97 answers when the class changed in the wait and
    the method no longer fits: recommended the plain failure, as if the
    change had come first.
 3. B: hold the list (recommended: a few lines) or walk without a list.

## As measured

Part 1, 2026-12-27, by the build agent, on c0412df6 (its product code is
3ba3f01f's) with one seam and nothing else: a test's hook that a primitive
runs right before its own stop (`ownStopHookKind`). The seam and the tests
are kept as `part1-seam.patch` and `part1-tests.swift`; every file named here
is under `~/kajo-scratch/install-in-the-stop/`, the runs in `runs/`
(`start-debug-*.txt`, `start-release-*.txt`).

### What the brief had wrong

- **Positions 1 and 2 cannot be made. A method being installed is never
  reshaped away.** The method lies on the installing Process's stack while
  its primitive waits, and the running-frame rule (IMG-6, `runningMethod`)
  refuses a class change that finds a method of the class in any stack word,
  an argument included. The other worker's redefinition is refused: "the
  Process 1 runs S>>getB, a method of a class being reshaped", with the
  method in its class's dictionary and with it taken out first. The class
  keeps its two slots, the install answers its class, the saved image loads.
  So the most serious reading of fault A, a method that reads past its
  object, does not happen by this way.
- **A stack is not rewritten by a forward** ("What is known": "where a
  stop's roots find them and a forward rewrites them"). `becomeForward`
  rewrites the heap, the root registry and the class table;
  `forwardPendingRoots` the pending table and the workers' words. No forward
  names an object on a stack, because of the same rule. The copies in
  `PrimitiveCall` and the stack's words are always the same oops, so nothing
  has to be read again.
- **A class cannot be removed while the wait holds it** either: `removeClass`
  refuses a class on another Process's stack. But it does not look for the
  metaclass, and `primFreeObsoleteClasses` (163) looks for neither. Position
  3 stands on the class side only.
- **The four callers in "What is known" are not the callers.** There are
  more; the table is below.

### The positions

| | Result on the starting commit | What the test read |
|---|---|---|
| 1 | cannot be made: the running-frame rule | the redefinition refused, `slots=2 installed=true image=loads` |
| 2 | cannot be made: the same | the same, the method taken out of the dictionary first; neither the stub nor a freed entry |
| 3 | **stands**, on the class side of a removed class that 163 frees in the wait | 97 answers its receiver, a metaclass in no class table any more, and gives it a method dictionary (`registered=false installed=true`); the saved image loads. `PrimitiveRule.swift` relies on such a metaclass having no dictionary |
| 4 | **stands**, twice | the class is removed in the wait: 98 on its class side answers success and gives the emptied metaclass a new dictionary. Two removals of one extension of a sealed class: both answer success. The saved image loads |
| 5 | **stands** | debug: `ObjectMemory.swift:206: Assertion failed`, the read of a freed entry. Release, with the collection at the first stub: 2 of 6 versions forwarded, nothing said. Release, with it at a later stub: **the process ends with signal 5**, the precondition "forwarding the replaced methods failed after every check" (`start-release-room-6.txt` to `-10.txt`) |
| 6 | **wrong**: three more callers have the shape | below |
| 7 | **wrong, within the limit**: the largest is 274 microseconds, not under 100 | below |

What 3 and 4 do is small: a wrong answer and an empty or useless dictionary.
Position 5 ends a development image whose heap is nearly full.

### Position 6: who stops the world with a retry

| Caller | Reads before the stop | Uses in it | |
|---|---|---|---|
| 97, 98 `primInstallMethod` | the class's registration and seal, the subject, the method's verification | installs | positions 3 and 4 |
| 143 `primMakeMethod` | the class's registration and its index | makes and verifies the method against the index | **the same shape**: with the class freed in the wait it made a method of an unregistered metaclass (`start-debug-aMethodIsNot.txt`) |
| 167, 168 `instanceClassFlags` | the classes' registration and indices | walks for the indices | **the same shape**: with the class freed and another defined in the wait, `S class`'s instances were `{Newer}` (`start-debug-instancesAre.txt`) |
| 8 `Machine.become` | the classes' seals, the read-only bits | exchanges | **the same shape**: an object made read-only in the wait was exchanged (`start-final-anObjectMade.txt`: `values=[2, 1]`) |
| 169, 170 | nothing but the limit | the target, compared by oop, on the stack | sound |
| 145, 146, 147, 163 through `inStop` | nothing (the release flag is never cleared) | all read in the stop | sound |
| 11, 12, the poll's, `runDueFullCollection`, `scavengeNow`, the stress stop | nothing | collect | sound |
| `Strings.swift`, `bucketAtLargest` | the bucket | asks again for a hole | sound: a bucket at the largest size is not replaced; `growBucket` is another lead |
| `LargeObjects.swift`, `Pacing.swift`, `Owner.swift`, `YoungAllocation.swift`, as collections | that a cycle or a collection is wanted | each looks again, or collects once more than needed; the object kept is in the kept word or pending | sound |
| **3, 4 `primBasicNew`**, through the allocation's slow path (`allocateOld`, `allocateYoungSlow`: `stopWorld(retry: false)` in a loop, which is a retrying stop) | the class's format: its slot count, its seal | makes the instance with the count read before | **the same shape, open, not fixed here.** Shown by the review under `collectAtEveryAllocation` beside a redefinition: `withAnotherCount=2 counts=[1, 2, 3]` (`../review/probe-1.txt`); 0 wrong in three runs with no stress flag |
| **96 `primShallowCopy`**, the same way | the receiver's class, count and format | a copy with the count and class read before | **the same shape, open**; read |
| a C call's address answer (`foreignAnswer`, `foreignMakeAhead`), the same way | the address class's slot count (`foreignAnswer`); a structure's from its plan | the instance | the same shape; read, not fixed |
| 123, 127, 130, 131 (`Strings.swift`), the same way | the receiver's byte count | copies that many bytes | the same shape with a `become:` in the wait, for a short String (a long one's length is asked again after each poll); read, not fixed |
| `SavedProcesses.swift`, the save | that no other Process runs | asks again in the stop, and tries again | sound |
| `VM.swift`, `NurseryHost.swift`, `YoungHost.swift`, `MarkingHost.swift`, `Marker.swift` | the host's arguments, the phase | the host's roots; `replaceMethodInStop` and `forwardMethods` (tests) check in the stop | sound |

### Position 7

`verifyHeapMethod` over the 2763 methods of the kernel image that are no
block method (each verifies its block methods), release, 15 readings of
each, three runs (`verify-cost-1.txt` to `-3.txt`; `ZZVerifyCostProbe.swift`):
the median method takes 4.5 microseconds, the largest 274, 274 and 277
(`Compiler>>genInlined:in:on:value:`, 1699 bytes). Seven methods more pass
100. `sealedExtensionProblem`'s largest is 31. Under the 1 millisecond that
would have stopped the module.

### A lead beside position 5

Taken into the module after the review: "As built".

The loop that stubs earlier versions skips every method in `fresh`, which is
meant to be what the redefinition made but starts from all the stop's roots.
A method that only a pending root or a worker's word names is therefore
neither forwarded nor refused. Shown with a pending root the test makes
(`lead-pending-root.txt`): after S lost its slot `b` the version reads
"instance variable 1 outside 0..<1", which IMG-7 forbids. Read, not shown:
`Worker.held` (a Process being made for a method the change removes) and
`Worker.primitiveMethod` (a `doesNotUnderstand:` handler the change removes)
are such words, and the method then runs against the new shape.

## As built

2026-12-27, by the build agent: the fixes, then the review's findings.

**Fix A** (`Sources/KajoVM/Workers/OwnStop.swift` states the rule;
`primInstallMethod`, `installRefusal`). Primitives 97 and 98 make every check
in their stop: the class's registration and seal, the subject of a sealed
class's extension, the method's class, selector and verification. Before the
stop they read the argument count, the release flag and that the selector is
a Symbol, which nothing changes. A refusal answers what it answered; the
String is made after the stop. The path with no VM makes the same checks in
the same order. Open question 1 as recommended: the checks in the stop.
Question 2 as recommended: the plain failure.

**What a test holds and what none can.** The switch `checksBeforeStop` fails
the tests of the registration, the seal and the subject for 98, of the
registration for 143, 167 and 168, and of the read-only bit for 8. For 97 no
order can be made any more: its method lies on a stack, so IMG-6 refuses the
reshape and the removal, and a class removed before is refused outright
(below). So **no test fails if `verifyHeapMethod` moves back out of the
stop**. It is there because one place for the checks is less code than two,
and so that the install does not lean on the running-frame rule.

**The other callers** (part 4), the same way and with the same switch: 143
finds the class's index in its stop, 167 and 168 read the classes there,
before anything is promoted, so a refused walk promotes nothing; 8 asks there
whether an object is sealed or read-only.

**What it costs.** A call of 97, 98, 143, 167, 168 or 8 that is refused now
stops the world, where most refusals did not. The stop of 97 is longer by the
verifier's time (position 7).

**A removed class takes no method** (the review's finding 1). 147 seals the
class it removes, and 97 took it for any sealed class, one that a method that
only sends may extend. With no race at all, a removed class's metaclass got a
dictionary; freed by 163, it made `primitiveProblem` refuse an image that
still held a primitive's method of that class. `sealedTarget` answers nil for
a removed class and for its class side now, so 97 and 98 both fail. 143 still
makes a method for a removed class: it goes into no dictionary, and a
debugger evaluates in the class of a frame's receiver, whatever became of it.

**Fix B** (`redefine`). The earlier versions the loop will forward are found
first and are in the stop's list of roots before the first stub is allocated.
They stay in it for the whole redefinition, so no collection in it, a stub's
allocation, a dictionary's or a pool's, frees them. A redefinition in a full
heap can now be refused ("the heap is full") where it went on with freed
entries. A refused attempt leaves the stubs it made behind; they are methods
of the class, so earlier versions to the next attempt, until a collection
frees them. A version found freed or taken by a stub refuses the change
before anything changed; only the broken variant gets there. Question 3 as
recommended.

**Every version is forwarded, whoever names it** (the lead below position 7,
taken into the module after the review). The loop left alone what any root of
the stop named. It leaves alone only what this redefinition made now. What
can name a method that is forwarded, and who reads it afterwards:

| Place | Rewritten by | Read afterwards |
|---|---|---|
| a slot in the heap, the root registry (the host's too), the class table | `becomeForward` | by everyone, from there |
| any word of a Process's stack, frame or not, and a running worker's receiver and method | nobody | the change is refused before (`runningMethod` looks at every word) |
| a pending slot | `forwardPendingRoots` | from the slot. The product's hold Semaphores, C calls' arguments, new objects and an allocation's object; a method that C holds refuses the change (`foreignHeldRefusal`) |
| `Worker.primitiveMethod` | `forwardPendingRoots` | `primitiveSend`, `doesNotUnderstand` and `markedSend` read it back after their waits; a C call reads it before its first |
| `Worker.held` | `forwardKept` | `createProcess` reads it back; `doesNotUnderstand` holds a Symbol there |
| `Worker.kept` | `forwardKept` | **not read back**: the allocation goes on with its copy. The change is refused |
| the result register | nobody | the change is refused |
| the ready queues, the records | | they name Processes |

The last two hold no method in the product; the refusal
(`copiedMethodRefusal`) is for the day one does. A stub has its old method's
argument count and no primitive, so a Process made with one starts, and a
failed primitive runs one, as they would the old method. Shown before the fix
with `Worker.held` (`runs/review-before-aProcessBeingMade.txt`, 3 of 3): a
Process forked for a method that the change removed would have started it with
"instance variable 1 outside 0..<1". `primitiveMethod` was not shown.

**Nothing a stop roots changed, and nothing new is rewritten by a forward**,
so no model did.

**The switches** (`OwnStopTestSwitches`, behind `NativeTierConfig`):
`checksBeforeStop`, `versionsNotHeld`, `rootedVersionsSkipped`,
`copiesForwarded`, `removedClassTakesMethods`. The rows are IMG-15 to IMG-18;
IMG-6 names the two tests that hold positions 1 and 2.

**The tests** (`Tests/KajoCompilerTests/InstallInTheStopTests.swift`).
Worker 1's Process is held at the hook until another Process has asked for its
stop, and then parks inside `stopWorld`: each such test asserts from the
stops' records that it parked there and that its own stop came later. Each
saves the image afterwards and loads it. With the starting commit's product
code (3ba3f01f and the seam) every one of the first build fails but the
reshape's, which passes there too (`start-final-*.txt`); the versions' second
case ends that process with signal 5. The review's four failed on 77cdd53c's
code first (`review-before-*.txt`). 97 and 98 with no VM have a test, which
passed before and after. In part 1 the become's test made its order wrongly at
first (the object became read-only after the exchange); the evidence in the
table above is from the corrected test.

The kernel's test, `LiveClassTest>>testAnInstallThatWaitsRefusesTheReshape`:
a Process that holds a method waits for the registry on its way into
`addSelector:withMethod:`, and the class change beside it is refused. The
kernel cannot make the orders of position 4: nothing in Smalltalk
stands between a primitive's checks and its stop, and `addSelector:`,
`removeSelector:` and a redefinition take one lock.

**A test repaired later** (2026-12-28, the size read before an allocation, its
second review). The versions tests measured a heap's room in one VM and used it
in the next, and which of two workers ran the redefinition was not made. The
removals leave their worker a block with 31 896 bytes free: when the same
worker redefined, six stubs fitted and nothing collected
(`~/kajo-scratch/size-read-before-allocation/fix3/before-B2-forced.txt`). Their
VMs have one background worker now, and the line names who removed and who
redefined.

### The heavy checks

On 891817e9, the last commit that changes code. The commit after it changes
this file alone. Files are in `~/kajo-scratch/install-in-the-stop/`.

**The new suite**: debug passed (`runs/final-suites-debug.txt`, with the
bar's suites and their neighbours, 88 tests), release 20 of 20
(`runs/final-release-20/`), the kernel's `Live*` tests 21 of 21
(`runs/final-kernel-live-debug.txt`).

**The bar's rule**, met (`cost/rounds.sh`, `cost/raw.txt`, `cost/table.txt`).
The stop of primitive 97 for `Compiler>>genInlined:in:on:value:`, 300
installs a round, seven rounds, aligned release builds, the median of the
rounds' medians:

| Start (3ba3f01f) | Control (start again) | Final | Bound |
|--:|--:|--:|--:|
| 1.0 µs | 0.96 µs | 274.3 µs | 1.0 + 277 + 20 = 298 µs |

The rule allows what the verifier takes, so it is met with the stop 270 times
as long for the largest method. For the median method the verifier adds about
4.5 microseconds (position 7).

**The gates**, each `failed=0`:

| Gate | Seconds | File |
|---|--:|---|
| `just arc-check` alone, no count changed | | `arc-check.txt` |
| the fast gate, thirteen gates | 1864 | `check/gates.log` |
| `tsan-load`, no sanitizer report | 9769 of 10800 | `check-tsan-load/gates.log` |
| `seeded` | 305 | `check-seeded/gates.log` |
| `model-check` | 66 | `check-model-check/gates.log` |
| `soak` | 571 | `check-soak/gates.log` |

`tsan-load` is at 0.90 of its bound (0.88 that morning). The compiler shard
took 8812 s. In it the longest wait of the new suite was 58.7 s of its 120
(the full heap's redefinition). Every test of the suite builds its image
again; one build shared by the suite would take most of that work away.
