# A method is checked in the stop that installs it

## Status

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
