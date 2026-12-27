# A size read before an allocation that can wait

## Status

Brief, 2026-12-27, by the main session while the owner was away ("Keep
working on this, independently"). A fault that the review of decision
157 found beside its own work and that was not fixed there
(`docs/OPEN.md`, "Next, in order", item 1). `docs/PROCESS.md` lets a
follow-up for a bug a module found start without asking. The owner may
reverse the decision to build it, and each choice below.

**Part 1 runs on 2026-12-27 and commits nothing but this file's "As
measured".** The weekly run of 2026-12-28 02:00 reads master's head, and
it is the first reading of decisions 156 and 157 with the devices: no
change to the allocation's code goes under it. Parts 2 and later start
when the main session says so, after that run's summary is read.

One case is shown by a run (the review's probe, under a stress flag).
The others stand by reading. Decision 157's lesson binds this brief: a
fault found by reading is not built against until part 1 has made its
order.

## What it is

A primitive reads a size (a class's slot count, an object's count, a
String's byte count) and then allocates. When the worker's eden or block
is full the allocation takes its slow way, and the slow way can wait for
another worker's stop. In that stop the other worker can change what was
read: a redefinition gives the class another slot count, a `become:`
exchanges the object. The primitive then goes on with the size it read
before the wait.

The result is an object whose count does not fit its class, or a copy
that reads its source past the source's end. The first breaks the rule
that every instance fits its class (a method then reads a slot the
object does not have); the second reads memory that is not the
object's.

A redefinition happens only in a development image (IMG-13). `become:`
is not refused in a release image.

## What is known

Read by the main session on 8caac120 unless a run is named.

 - `primBasicNew` (`Sources/KajoVM/Interpreter/Primitives.swift`, about
   line 108) checks the class's registration and seal, reads
   `classFormat(ci)`, and calls `m.allocate(ci, slots: f.namedSlots)`
   (or `allocateLarge`, `allocateBytes` for the other kinds).
 - `Machine.allocate` and `allocateBytes`
   (`Interpreter/InterpreterState.swift`, about line 194) try the fast
   way inline and make one out-of-line call, `allocateSlow`, which goes
   to `allocateYoungSlow` (`Nursery/YoungAllocation.swift`, line 58) or
   `allocateOld` (`InterpreterState.swift`, line 264).
 - Both slow ways wait in a loop: `stopWorld(retry: false)`, which parks
   for another worker's stop when one is asked for and comes back to try
   again, and `stallForCollector`. No poll lies between the read of the
   format and the call of `allocate`: the slow way's waits are the only
   places where the world can change under the primitive.
 - A redefinition (`redefine`, `ObjectModel/LiveClasses.swift`) refuses
   a class when a method of it is in a stack word (IMG-6,
   `runningMethod`). It does not look for the class itself: `S basicNew`
   has S on the stack and one of Behavior's methods running. The
   review's probe (`~/kajo-scratch/install-in-the-stop/review/probe-1.txt`,
   under `collectAtEveryAllocation`): "class slots=2 instances=1500
   withAnotherCount=2 counts=[1, 2, 3]". With no stress flag: 0 wrong in
   three runs of a million.
 - `removeClass` refuses a class that is on another Process's stack, and
   a removed class is sealed, which `primBasicNew` refuses. So the class
   being removed and its index given to another in the wait looks
   closed. By reading; part 1 says.
 - `primShallowCopy` (`ObjectModel/ObjectModelPrimitives.swift`, line
   189) reads the receiver's class and count, allocates with the
   receiver as the object kept, then copies `n` slots or bytes from the
   receiver. A redefinition in the wait gives the receiver another
   count; a `become:` in the wait puts another object at the receiver's
   oop. Read, not shown.
 - `Machine.become` (primitive 8) has no rule about stacks.
 - By the build agent of 157, read and not shown: the address and
   structure answers of a C call (`foreignAnswer`, `foreignMakeAhead`)
   read a slot count and then allocate; primitives 123, 127, 130 and 131
   (`ObjectModel/Strings.swift`) read the receiver's byte count and copy
   that many bytes, for a short String (a long one's length is asked
   again after each poll).
 - Native code makes instances inline (`lower/src/lib.rs`, the
   `basicNew` forms about line 2225): `primBasicNew`'s checks in its
   order and an allocation in eden, with no wait. What it does when eden
   is full, and what that way reads again, is not read.
 - The table of every caller of a stop that can be waited for more than
   once is in `docs/modules/install-in-the-stop.md`, "Position 6".

## Starting positions

Each is a claim for part 1 to make or refute. For each that cannot be
made, say what holds it.

 1. `basicNew` beside a redefinition, with no stress flag, by a made
    order: the worker is held at the slow way's wait until another
    Process has asked for the redefinition's stop. The instance has the
    old count and the new class.
 2. The same for `basicNew:` on a variable class whose named slots
    change.
 3. `shallowCopy` beside a redefinition of the receiver's class: the
    copy's count is the old one, and the copy loop reads the receiver
    past its end when the class lost a slot.
 4. `shallowCopy` beside a `become:` of the receiver with a shorter
    object.
 5. An address or a structure answer of a C call beside a redefinition
    of its class. Decision 155's rules for a changed structure class may
    already refuse it.
 6. Primitives 123, 127, 130 and 131 on a short String beside a
    `become:` of the receiver.
 7. A table: every place in `Sources/KajoVM/` that reads a size, a class
    or a format and then calls an allocation that can take the slow way,
    with what it read, what can change it in the wait, and what holds
    it today. The interpreter's own allocations (closures, contexts,
    literal arrays) take their sizes from verified bytecode: say so by
    reading, not by assumption. The native tier's way out of a full eden
    is a row.
 8. What the calls cost today, for the bar's rule: `basicNew` of a
    two-slot class and `shallowCopy` of a two-slot object, nanoseconds a
    call, interpreted and with the JIT at its default, release.
 9. How often the slow way waits for another worker's stop in a plain
    program: the count over the kernel's tests, from a counter in a
    working tree that is not committed.

## Parts

 1. **Show and measure; build nothing.** For positions 1 to 6 a test
    that makes the order and fails on the starting commit, with the seam
    it needs (a hook in the slow way's wait that is nil outside tests,
    as `beforeOwnStop` is). Positions 7 to 9 are a table and numbers.
    The tests and the seam are kept as a patch in scratch, not
    committed. What was found goes into this file under "As measured",
    committed alone. Then hand back. Nothing else is built on
    2026-12-27.
 2. **The fix**, by open question 1 as the owner or the main session
    answers it after part 1.
 3. **The callers** of position 7 that the one fix does not cover, each
    with its test; anything that needs more than a few lines is a lead.

## Tests

Before the code where possible. Each prints what it compared, waits on
progress and makes the order it asserts.

 - One made-order test for each position that stands, failing on the
   starting commit and with its broken variant.
 - After each made order the heap passes the checks an image save runs,
   and every instance of the class has the class's count.
 - A broken variant behind a test switch for each rule, with its row in
   `SwitchTableTests`.
 - The new suites run in a release build twenty times before the
   review, kept. One built image for the suite, not one for each test
   (`tsan-load` is at 0.90 of its bound).

## The bar

 - Each made-order test fails on the starting commit and with its
   broken variant, and passes on the final commit: debug, and 20 of 20
   in release.
 - A rule written here, before any number. The four rows of position 8
   (`basicNew` and `shallowCopy`, interpreted and with the JIT), median
   nanoseconds a call, the final commit against the starting commit,
   aligned release builds, seven rounds, with a control (start against
   start). A round whose control is outside 0.98 to 1.02 is void and
   run again. **Bound: final over start is at most 1.02 on every row.**
   A row over the bound is not met and is said first; the rule is not
   changed after a number.
 - `just arc-check` green with no count changed. The allocation is a hot
   path: after touching it, read the disassembly of `allocate`,
   `allocateBytes` and the dispatch loop's allocation sites, and say
   what changed.
 - The native module's size ceilings and the golden results do not
   move, or the move is named in the hand-back's first lines.

## Rules of the house that bind here

 - The hot paths have no ARC traffic, no classes and no existentials;
   a slow path is one out-of-line call. The fast way of an allocation
   gains no call.
 - A change to what a stop roots, to what a forward rewrites or to when
   a worker may park is a change to a concurrent protocol: stop, say so,
   and the model (`models/`, `docs/models/young-collection.md`) changes
   first, in the same commit. A new word that a parked worker has
   written and the owner of a stop reads is said in the hand-back with
   the argument why no interleaving is new, as `Worker.held` was (156).
 - A new rule in the VM has a test that fails without it and its row in
   `docs/INVARIANTS.md` in the same commit.
 - Trust boundaries are primitives: nothing in the fix trusts a
   compiler, and the native tier's way makes the same checks.
 - A speed claim is decided by the rule above, on aligned builds, with
   its control.
 - A test waits on progress, never on a clock; makes the order it
   asserts; prints what it compared.
 - A commit that changes an expected result is named in the hand-back's
   first lines.

## Not in this module

The three other leads of decision 156 (a finalization's signal, the
uses of an `ExternalBytes`, `growBucket`), unless position 7 shows one
of them is this fault: then say so, and it is still a lead. The design
of class changes and of `become:`. The verifier inside the install's
stop (157, with the owner). The suite of 157 sharing one image.

## Deliverables

Part 1: the tests and the seam as a patch in scratch with their runs;
the table of position 7; the numbers of positions 8 and 9 with their
files; this file's "As measured"; a hand-back that says which positions
stand, which do not and why, and which option of open question 1 the
numbers favour. Later parts: the fix, the tests and switches, the rows,
"As built", the kept files in
`~/kajo-scratch/size-read-before-allocation/`, the hand-back map.

## Open questions

Decisions; part 1 gives the numbers for the first.

 1. Where the fix lives.
    - **The change refuses** (recommended, if part 1 shows every wait
      of the slow way can name what its caller read): a worker that
      enters the slow way publishes the class it allocates for and the
      object it keeps; a redefinition that reshapes that class, and a
      `become:` of that object, find it in their stop and are refused
      with "try again", as a class change beside a running method is
      (IMG-6). Nothing is added to the fast way, no caller changes, and
      a caller written later is covered. The tools see one more refusal
      that goes away on the next try.
    - **The caller reads again**: the slow way counts its waits in a
      word of the worker, and a primitive that read a size compares the
      count before and after its allocation, reads again when it moved,
      and starts over when what it read changed. No new refusal, but
      two loads on every call of these primitives, every caller and the
      native tier's way changed, and the next caller can forget.
    - A stop for a redefinition that waits until no worker is inside an
      allocation is not recommended: it changes when a stop may start.
 2. If the change refuses: does the kernel's `ClassBuilder` try again
    by itself a few times before it tells the tools (recommended: no,
    until someone meets the refusal; the tools already show the same
    words for a running method).
 3. A `become:` refused for an allocation in flight: the plain failure
    of primitive 8, as for a read-only object (recommended), or an
    error that names the cause.
