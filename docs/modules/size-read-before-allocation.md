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

Part 1 is done ("As measured"). Open question 1 is answered by the
owner (2026-12-27, "Open questions"): the primitive starts over, in
one place, and nothing is refused.

**Parts 2 to 5 start on 2026-12-28**, in the evening: the weekly run's
summary was read, its one red was the first job and is fixed (158).
They end at part 6, the stop for the review. The nightly run of
2026-12-29 02:00 reads master's head: what lies there at 01:30 has its
own tests green, or is not committed.

**Built, reviewed twice and recorded:
`docs/decisions/159-size-read-start-over.md`** (2026-12-29). The night
of 2026-12-29 ran the final commit: every gate green but `tsan-load`,
red on three tests that leaned on a clock or the scheduler, one of
them this module's (`anAnswerOfCBesideARedefinition`); repaired in
8c265ac2. What follows is the brief as it was written, then "As
measured", "As built" and the rounds after it.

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
 2. **The claims the fix stands on**, made or refuted before any of it
    is built, in "As built" (each was written by reading, as the
    brief's first positions were):
    - every caller of an allocation answers a failed primitive when the
      allocation answers none, and does nothing else on that way;
    - a primitive's call has one place in the interpreter and one in
      compiled code's way to the VM (`k_prim`) where a failed primitive
      can be run again instead of its method's body;
    - a worker's park is seen in one place in both young modes (the
      word part 1's counter used, `count/counter.patch`), and nothing
      but a park lets another worker's `become:` or redefinition run
      inside an allocation;
    - no primitive of position 7's open rows has an effect before its
      allocation (a store, a counter a program reads, a call of C),
      but the C answers, where the call has been made;
    - a long byte object that parked while it was zeroed can be given
      up as well-formed garbage.
 3. **The fix: the primitive starts over, in one place** (the owner's
    answer, "Open questions"). An allocation's slow way that parked
    places no object, sets a word of its own worker and answers none;
    the primitive's call sees the word and runs the primitive again
    from its top. Nothing is refused: a `become:` and a redefinition
    beside an allocation succeed. Nothing is added to the fast way. No
    worker reads another's word. A claim of part 2 that does not hold
    is said before this part is built, with what it changes.
 4. **A debug check that no primitive keeps a size across a park**:
    in a debug build, an allocation that answers an object asserts
    that its worker has not parked since the primitive began, and a
    scope "no stop from here to there" that a primitive can put round
    what it read (a park inside it is an assertion). Nothing of it is
    in a release build; `just arc-check` says so.
 5. **The sites the one place does not cover**, each with its test:
    the answers of a C call, the polls of a long object (the length
    read before the allocation, the kind compared as well as the
    count), 129. Anything that needs more than a few lines is a lead.
 6. **Stop for the review** (`docs/PROCESS.md`, step 4a) when parts 2
    to 5 are committed and the new suites pass alone, debug and twenty
    times in release. Before it: no gate, no sanitizer run, not `just
    arc-check`, and not the cost rule's readings. After it, on the
    final commit: the
    cost rule, `just arc-check` with the disassembly read, `just
    check`, and `just check --only tsan-load,seeded,model-check,soak`
    (when a worker may park and what it places after is of the
    protocol kind).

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
 - In every made-order test the other worker's change succeeded: no
   `become:` and no redefinition is refused or fails because an
   allocation waited, and the test prints how often the primitive
   started over. A primitive that starts over ends: the test says
   after how many rounds.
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
of class changes and of `become:`. Any limit on `become:` in a release
image (the owner, 2026-12-27: not wanted). The study of an allocation
that never parks inside a primitive (B), which follows this module. The verifier inside the install's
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

**Answered by the owner, 2026-12-27.** Of the first option: "Failing
`become:` randomly seems awful for DX and reliability." It is
withdrawn, for a redefinition as well: a correct program's call does
not fail by chance. Asked for other ways, "even with big changes to
the VM or GC", the main session put five:

 - A. The primitive starts over, in one place: an allocation that
   parked places nothing and fails softly, and the VM runs the
   primitive again.
 - B. No park inside a primitive: each worker's eden keeps a reserve,
   a full eden hands it out and the collection runs at the next
   bytecode boundary. The cause itself, and that of decision 156.
 - C. Two kinds of stop: a collection may stop a worker inside an
   allocation, a `become:` or a class change only when every worker
   is between bytecodes.
 - D. `become:` only through a development or mirror capability, gone
   from release images.
 - E. A heap for each worker.

The owner: "Your recommendation sounds good, I don't want to restrict
`become:` in Release images though". So: **A now, with the debug
check** (parts 2 to 5); **then B as a measured study** (memory for
each worker, the pauses) before any design, with C as the other way
if the reserve costs too much; **D is not done**: `become:` stays in
release images. E was listed for completeness and is against the
shared heap already chosen. None of B to E is prototyped or measured.
Questions 2 and 3 fall away: nothing is refused.

## As measured

Part 1, 2026-12-27, by the build agent, on f674098d (its product code is
891817e9's) with one seam and nothing else: a test's hook at the first place
the slow way of an allocation may wait, and between the polls of a long
object's zeroing (`beforeAllocationWait`, nil outside tests, not on the fast
way). The seam and the tests are kept as `part1-seam-and-tests.patch`; every
file named here is under `~/kajo-scratch/size-read-before-allocation/`, the
runs in `runs/`. No gate ran and nothing is fixed.

**Every one of positions 1 to 6 stands, with no stress flag.** The worst is
not the one the brief leads with: a copy beside a `become:` reads past its
source and takes a byte object's bytes for references, in a release image
too.

### What the brief had wrong

- **A method does not read a slot its object lacks.** The interpreter's slot
  read and compiled code's ask the object's own count first (`hasSlot`,
  `Interpreter/Dispatch.swift`; `slot_guard`, `lower/src/lib.rs`): a `become:`
  can change a receiver under a running method. By reading: an instance
  that is too short ends its Process with `invalidSlotAccess`. What it does
  to the class is below, position 1.
- **In the product's young mode the wait is another one.** A full eden is
  collected by its owner (`collectOwnNursery`), and the worker parks in
  `openYoungCollection` (`waitServicing`). `stopWorld(retry: false)` is the
  wait of the stop-the-world mode, of a stress flag, of a full entry table
  and of `allocateOld`. The tests run both modes.
- **The slow way's waits are not the only ones.** A byte object of 2^24 - 8
  bytes or more is zeroed in polled chunks inside `allocateLarge`, before the
  caller goes on. That wait needs no full eden and no full heap.
- **A long String's length is not asked again in time.** The polled copy
  reads the length it compares with after the allocation
  (`copyBytesPolled`, and `len` in `primShallowCopy`), so it misses a change
  in the allocation's own waits. Position 6 stands for long Strings too.
- **`keeping:` does not name what every caller read.** It names the receiver
  for `shallowCopy` of a pointer object. It is dropped for a byte object
  (`allocateBytes` takes none) and 123, 127, 130 and 131 pass nothing. So
  "no caller changes" does not hold for option 1 as written.
- **The second option needs no load on the fast way.** Only a call that
  took the slow way has anything to compare.

### The positions

Release, five rounds of positions 1, 2, 3, 4 and 6 with the same lines each
time (`start-release-*-1.txt` to `-5.txt`), and the whole suite as the patch
has it (`start-release-all-6.txt`). Both young modes gave the same result in
every row but the last two: position 5 ran in the stop-the-world mode only.

| | Result | What the test read |
|---|---|---|
| 1 | **stands** | one instance of 20 000 with the old count: 2 where the class has 1, 2 where it has 3 |
| 2 | **stands** | `basicNew: 3` of a class with two named slots: 5 slots where the class says 4, 5 where it says 6 |
| 3 | **stands** | the copy has the old count. The class lost a slot: the copy's last slot is the word after the receiver's body, a back reference (raw 0x200002001), which reads as a SmallInteger by chance |
| 4 | **stands** | an Array of 40 exchanged with one of 2: 38 words from past the end, and the heap verifier reports the copy ("slot 2 holds none"). With a longer one: a copy of the first 2 of 40 |
| 4, with a String in the receiver's place | **stands** | the String's bytes are the copy's slots: 8 bytes `U 0 0 0 0 0 0 0` read back as the SmallInteger 42. The program chooses the word |
| 6, a shorter receiver | **stands**, 123, 127, 130, 131 | bytes from past the end, for three of them the next object's: its back reference and the text "-tail". 127, 130 and 131 answer ill-formed UTF-8 |
| 6, a longer receiver | **stands**, the same four | a String cut inside a character: ill-formed UTF-8 |
| 6, a long String (17.8 MB) | **stands**, 123 and 130 | 17.8 MB copied from a receiver of 2 bytes (`start-release-long-1.txt`, `-2.txt`) |
| 5, an address answer | **stands** | `FT ptrecho:` beside a redefinition of ExternalAddress: one instance with 3 slots where the class has 4 (`start-release-foreign-1.txt`, `-2.txt`) |
| 5, a structure answer | **stands in part** | the structure made ahead has 12 slots where the class has 13. By reading, decision 155's second comparison then refuses the call, so the program never gets it and it stays as garbage. The ExternalAddress made ahead for a field is guarded by nothing: one with 3 slots of 4 |

A debug build shows positions 1, 2 and 5 the same way. Positions 3, 4 and 6
end it at the first read past the end: `ObjectMemory.swift:206`, `:304` and
`LongBytes.swift:199`, "Assertion failed" (`start-debug-*-1.txt`). So the
tests' cases with a longer class or object ran in release only.

**What a wrong count does later** (positions 1 to 3, the same runs):

- An instance that is too short makes every later change of its class fail,
  "the instances cannot be reshaped (layoutOutOfRange)", while it lives,
  garbage included.
- One of a variable class is reshaped with its indexed part one too short or
  too long, and nothing is said.
- The image saves and loads. No check compares an instance's count with its
  class: neither the heap verifier nor the loader. The bar's "every instance
  of the class has the class's count" needs a check of the test's own.

**A class is not removed in the wait**: shown for `basicNew`, "the Process 1
holds S on its stack". A C answer's class is on no stack; there, by reading,
only the removal's other rules help (instances, a method that names it).

### Position 7

By reading, on f674098d. "Class change" is a redefinition of the class,
"exchange" a `become:` of the object. Every row's wait is the slow way's; a
long byte object adds the polls of its zeroing.

| Where | Reads before | Changed in the wait by | Held today by |
|---|---|---|---|
| `Interpreter/Primitives.swift` 109, `primBasicNew` (3, 4), pointer classes | the class's slot count | class change | nothing: 1, 2. Removal: the class is on the stack |
| the same, byte and word classes | the element size | nothing: such a class has no named slots | sound |
| `ObjectModel/ObjectModelPrimitives.swift` 189, `primShallowCopy` (96) | the receiver's class, kind and count | class change, exchange | nothing: 3, 4. Between its polls the count only |
| `ObjectModel/Strings.swift` 403, 432, 457 (123, 127, 130, 131) | the count of the receiver, for 123 the argument's too; the boundaries; the UTF-8 check | exchange | nothing: 6. Between its polls the count only |
| `Strings.swift` 154, `internSlow` (129) | the text's count and its hash | exchange | nothing. Copies past the end, or puts a Symbol in the bucket of another text's hash. Read, not shown: it needs a full old space |
| `Strings.swift` 237, `growBucket` | the bucket and its count | another worker's growth | the compare by oop: the lead of 156, another fault (no size, a reused entry) |
| `Foreign/ForeignCall.swift` 1893, `foreignAnswer` | the address class's slot count | class change | nothing: 5 |
| `Foreign/ForeignStructures.swift` 593, `foreignMakeAhead`, an address | the same | class change | nothing: 5 |
| the same, 595, a structure | the count in the binding's plan | class change | the second comparison refuses the call; the object stays as garbage |
| `Strings.swift` 333, `repairedString`; `Numbers.swift` 251, 280; `ForeignTypes.swift` 248; `KernelPrimitives.swift` 145; `LiveMethods.swift` 420; the Shell's and the host's Strings | nothing: the bytes are a Swift value by then | | sound |
| `ObjectModel/Closures.swift` 32, 55 (closures, temp vectors) | the operand of a verified bytecode | nothing: the method is in a running frame (IMG-6) | sound |
| `ObjectModel/Frames.swift` 93 (Contexts) | the frame's own size, from its header and fp, not from bytecode | nothing: only its own Process moves it | sound |
| `Send.swift` 469, 480; `Frames.swift` 246, 254 (a message not understood) | the argument count of the send | nothing | sound. The handler was looked up for the receiver's class before the wait; an exchange there is as under any running method |
| `Scheduling.swift` 174; `ProcessPrimitives.swift` 55; `Debugging.swift` 96; `ShellPrimitives.swift` 156, 262; `Workers/VM.swift` 866, 883, 894 | a constant, or the host's number | | sound |
| `Debugging.swift` 76 (162) | how many Process records there are | a fork | sound: the smaller of the two counts, read again |
| compiled code, primitives 3 and 4 (`F::alloc_prim`) | the class's slot count | nothing: the inline form has no wait | sound. A full eden is `k_prim`, which runs `primBasicNew` from the start: row 1 |
| compiled code, closures (`F::form_closure`) | a constant | | sound. A full eden is the interpreter's instruction |
| allocations inside a stop (`defineClass`, `redefine`, `makeMethod`, `installInDictionary`, 167 to 170, the save) | | nothing waits there | sound |

### Position 8

Aligned release build of f674098d without the seam, one worker, seven rounds,
the control the same binary in turn; nanoseconds an iteration, the loop
included (`cost/raw.txt`, `cost/table.txt`; `cost/rounds.sh` has the rule).

| | Median | Control / start | Smallest to largest | Spread |
|---|--:|--:|--:|--:|
| `basicNew`, interpreted | 23.13 | 0.999 | 23.11 to 23.16 | 0.2 % |
| `shallowCopy`, interpreted | 30.32 | 0.997 | 30.22 to 30.48 | 0.9 % |
| the loop alone, interpreted | 9.93 | 1.000 | 9.92 to 9.95 | 0.3 % |
| `basicNew`, hot JIT | 9.72 | 0.998 | 9.70 to 9.72 | 0.3 % |
| `shallowCopy`, hot JIT | 26.72 | 1.000 | 26.67 to 26.88 | 0.8 % |
| the loop alone, hot JIT | 1.23 | 1.000 | 1.22 to 1.23 | 0.8 % |

The bar's 1.02 can be read on every row. It leaves 0.19 ns for `basicNew`
under the JIT, and 0.46 interpreted. Compiled code makes `basicNew`'s
instance inline (99.4 percent of the 300 million a launch); `shallowCopy`
always calls the VM.

### Position 9

A counter in a scratch tree (`count/counter.patch`), the kernel's 393 tests,
seven runs: three as the gate runs them, one interpreted, two with four
workers, one in the stop-the-world young mode (`count/*.txt`).

- The slow way ran 2411 to 2461 times, 1921 to 1945 of them inside a
  primitive of the table above.
- **It parked for another worker's stop 0 times in every run.** Each run
  made 239 redefinitions and one `become:`.
- The counter does count: the `alloc` kernel with eight workers parked 18
  times in 8350, in the stop-the-world mode 28 in 2902 (`count/control.txt`).

So the fault is rare in a plain program, and a refusal would be too.

### Open question 1, after the numbers

**The change refuses, with two corrections.** Position 8 does not decide it:
either option can leave the fast way as it is. Two other things do. A refusal
would almost never be seen (position 9). And the caller that reads again has
already made an object with the wrong count, which stands in the way of the
next class change until it is collected; to avoid that the slow way itself
must look again before it places the object.

The corrections, neither of them built or tried:

1. **The class** is one new word of the worker, a class index, set where
   `beginAllocationKeeping` is. It covers `basicNew`, `shallowCopy` and the C
   answers. A redefinition that reshapes that class is refused.
2. **The objects** come from what a parked worker already shows: the receiver
   and arguments of the primitive it runs lie on top of its Process's stack
   (`Worker.primitiveMethod` says that one runs). A `become:` of one of them
   is refused. This needs no caller to name anything and covers the polls,
   the long objects' and the later ones. Its price: a `become:` beside a long
   polled primitive is refused, where today that primitive fails.

| | The change refuses | The caller reads again |
|---|---|---|
| Touches | `Workers/Worker.swift`, `Workers/KeptWord.swift`, `Nursery/YoungAllocation.swift`, `Interpreter/InterpreterState.swift` (`allocateOld`, `become`), `ObjectModel/LiveClasses.swift` (`redefine`), the switches | the same slow ways, and every open row: `Primitives.swift`, `ObjectModelPrimitives.swift`, `Strings.swift` (five places), `LongBytes.swift`, `ForeignCall.swift`, `ForeignStructures.swift` (two) |
| `lower/` | nothing | nothing: the inline form does not wait |
| The model | no change expected: the word is no oop, so no stop roots it and no forward rewrites it; it is written before the first wait, as `Worker.held` is. An argument, not a checked model | none: a worker reads its own word |
| The next caller | covered | can forget |

### Seen beside it, not this module's

- **A polled copy compares counts, not kinds.** After a poll,
  `shallowCopy`, `replaceFrom:to:with:startingAt:` and the byte copies ask
  only for the same count. An Array and a byte object can have the same one,
  and the rest is then read as the wrong kind. Read, not shown. Correction 2
  would close it for the exchange.
- After ExternalAddress gained a variable, 18 580 of the 20 000 C calls of
  the test were refused. The VM reads ExternalBytes' slots by number and they
  had moved; whether that is the whole reason was not followed.
- **A test VM whose heap has no region for nurseries runs the stop-the-world
  young mode and says nothing** (`YoungShared.install`). This part's first
  runs were that by mistake, and by its source so was the review's probe with
  a nursery. A test that names a mode asserts `hasYoungCollection`.

## As built

2026-12-28, by the build agent, from 73a35466. Files are under
`~/kajo-scratch/size-read-before-allocation/`.

### Part 2, the claims

Each was read first, then run where a run can show it. The made-order tests
of part 1 fail on 73a35466 with the seam alone, all but the removal's
(`claims/start-73a35466-release.txt`).

**The probe** (`claims/probe-every-allocation.patch`, not committed): the
fix's mechanism, with every young allocation sent the slow way and every
primitive that allocates started over once, parked or not. The kernel's 393
tests under it, release:

- with nothing said about effects the run ends at once: a C call whose answer
  could not be made, `outOfMemory #primCall:arguments:`
  (`claims/kernel-probe-all-1.txt`);
- with the C answers left out, **393 of 393 pass**, each primitive that
  allocates run twice (`claims/kernel-probe-all-2.txt`; the same build
  without the probe: `claims/kernel-plain-release.txt`).

| Claim | | What was found |
|---|---|---|
| Every caller answers a failed primitive when the allocation answers none, and does nothing else on that way | **holds for every open row, not for every caller** | The C answers end the Process with `outOfMemory`. `doesNotUnderstand`, `markedSend`, closures, temp vectors and `pushThisContext` are no primitives and end the Process too. `nextEvent` and `primNextRequestFor:` (154, 160) put the event back first, so they can start over |
| One place in the interpreter and one in compiled code's way | **better than that: one for both** | `primitiveSend` is the only caller of `primitive` in the product. `k_prim` and VT_SEND_SLOW call it (`nativePrimitiveSend`, `Native/NativeInterface.swift`); compiled code's inline `basicNew` has no wait. The other caller is a broken variant run by hand |
| A park is seen in one place in both young modes, and nothing but a park lets another's change in | **holds** | `parkLocked` (`Workers/Safepoint.swift`) has three callers: a poll, `stopWorld`, `waitServicing`. An allocation is never away in C or in a blocking region |
| No open row has an effect before its allocation, but the C answers | **holds for the open rows; not for the sound ones** | These act first and allocate their answer after: 150 and 164 (the host was called), 142 (the image was made), 143, 97, 98 and 145 to 147 (a refusal, counted), 149 (a file read), 174 (a library looked up). By reading: no kernel test sees any of them run twice |
| A long byte object that parked while it was zeroed can be given up as well-formed garbage | **holds, and is not enough** | See below |

**What this changes.** Not the design: one place to start over from, a word
that only its own worker reads, no new place to park, no new kind of root.
Two things are added to it.

1. **An allocation after an effect says so** and goes on when it parked, as it
   did. The brief had this for the C answers only. The word
   `primitiveMethod` does not say that a primitive runs:
   `doesNotUnderstand` and `markedSend` set it too.
2. **An old object is not given up but offered to the next round.** By
   reading: in a heap with room for one such object, a round that gives it up
   needs the collector to free it, parks in the collector's stops, and starts
   over again without end. A young object has no such case: it is not placed,
   and the collection that was waited for made the room. The object offered is
   a pending root marked as being built, as `zeroLongBytes` has it while it
   polls, so no stop learns a new root.

### Part 3, the fix

`Sources/KajoVM/Workers/StartOver.swift` has the rule and all of its words.

- The slow ways (`allocateYoungSlow`, `allocateOld`, `allocateLarge`) note the
  worker's count of parks at their start. Where they would place or answer an
  object, they compare: when the worker parked they set `wanted` and answer
  none. `primitiveSend` sees the word after a primitive that answered none and
  runs it again from its top (`primitiveAgain`), its receiver and arguments
  where the send left them. That is the one place, for the interpreter and
  compiled code alike.
- Nothing is refused: every `become:` and every redefinition of the tests
  succeeds. In the source the fast way of an allocation has nothing new, and
  `primitiveSend` one test of the answer and, when it is none, one load. The
  disassembly is not read yet: that comes after the review.
- An allocation after an effect is inside `goingOn` and answers its object.
  The address a C call answers is an instance whose slot count was read, so it
  asks again: when the class has another shape after the wait no object is
  placed, and `allocateInstanceNow` reads the count and allocates again. The
  call of C is not made again. (The brief had this under part 5. It is here
  because the fix breaks the C answers without it.)
- An old object of a class that changed in the wait is not made at all. An
  instance that does not fit its class refuses the class's next change while
  it lives, garbage too.

**The words** (`Worker.startOver`, last in the struct): the count of parks,
`wanted`, whether allocations go on, the rounds, the offered object's pending
handle. The worker's own thread writes and reads them; no stopper does. The
tests read the most rounds with the world stopped. So no interleaving is new:
the same parks in the same places, between them the same allocations, and one
more pending root of a kind the table already has. The model did not change.

**Why it ends.** A round starts over only when the worker parked, so when
another worker's stop ran.

- A young object: the slow way goes on until the eden has room, as before,
  and only then answers none. The next round takes the fast way.
- An old object: the next round's allocation of the same class and count takes
  the object that was made (`takeOffer`), with no wait.
- A round after that needs a change that really came between: another size.

So one call takes two rounds, and one more for each change of what it reads.

(Both cases are closed since `docs/modules/start-over-bound.md`.)

**Two cases the rule does not hold**, by reading (SAFE-20 says them too). With
the pending table full an old object cannot be offered and is given up. And a
call that makes several old objects (a structure's, in a VM with no nursery)
has one offer. In both, in a heap with too little room, each round waits for
the collector to free the last round's object and parks in its stops, so **the
call may never end**, where the code before the module answered the object.
Leads: to hold the offer in a word of the worker that a stop roots (a change
to what a stop roots, so the model first); or, with the table full, to go on
and answer the object as before the module. The second needs no root and ends.
Its price is the module's fault again in that one state: a stale count, so an
instance that does not fit its class or a read past a source's end.

**The switches** (`StartOverTestSwitches`): `placesAfterPark`,
`oldNotOffered`, `effectsRunAgain`; and `everySlowWay`, which forces the path.
The rows are SAFE-19 to SAFE-21.

**The tests.** Part 1's orders, each with the rounds it took: one after the
first, every time. New ones:

| Test | What it makes | Its broken variant |
|---|---|---|
| `withTheObjectPlacedAfterAParkTheOldSizeStands` | | an instance of 2 slots where the class has 3; a copy of the first 2 of 40 |
| `anOldInstanceBesideARedefinition` | an instance past a block, a collection at every allocation | 5002 slots where the class says 5003 |
| `anOldObjectIsOfferedToTheNextRound` | a stop asked for in each round's zeroing, five at most | 5 rounds, not 1 |
| `anEffectIsMadeOnce` | 5000 calls of the host, every slow allocation told that it parked | 5002 calls |
| `aSymbolBesideABecome` (129) | a Symbol made outside the intern lock, which waits | the Symbol `afterw` of the text `afterwards` |
| `aPrimitiveCompiledCodeCallsStartsOver` | `shallowCopy` sent by compiled code | one wrong copy |

### Part 4, the debug check

At the end of `StartOver.swift`, under `#if DEBUG`:

- Every allocation that answers an object to a primitive (`checkedAnswer`, the
  fast way too) reports when its worker parked since the primitive began. An
  allocation after an effect is left out, and one outside a primitive.
  130 and 131 check a long object's bytes with polls and read its count after
  them, and say so (`sizesReadFromHere`).
- `noStopBegins` and `noStopEnds` stand round the short copies: `shallowCopy`
  of a pointer object, and the byte copies of 96, 123, 127, 130 and 131.
  Inside, each place that may park is a failure, whether or not a stop is asked
  for: `parkLocked`, a poll between chunks, an allocation's slow way.

A failure is the stop verifier's: a trap in a checked build, a count where a
test asks for one. The words and the code are not in a release build: the
functions are empty there. `just arc-check` is after the review.

With the broken variant `placesAfterPark` a debug build reports the wrong copy,
once. The row is SAFE-22.

### Part 5, the sites the one place does not cover

| Site | |
|---|---|
| The address a C call answers | in part 3's commit (`allocateInstanceNow`); test `anAnswerOfCBesideARedefinition` |
| The structures and addresses made before the call (`foreignMakeAhead`) | C has not been called: the primitive starts over, so the one place covers them. Decision 155's second comparison stays. The same test |
| A long String's length, read before the allocation | covered: an allocation that parked in its zeroing starts the primitive over. Test `aLongStringPrimitiveBesideABecome` |
| The polls of a long object | `BodySeen` (`ObjectModel/LongBytes.swift`): after a poll that parked, the count, the class and, for a large object, where its body lies. A run never moves, so another body is another object, of the same class and count too. All the polled loops: `shallowCopy`, 38 over slots and bytes, 120 to 123, 126, 127, 130, 131, 134. It failed then, as it did for another count; since the review the builders start over (below). Test `aLongCopyBesideABecomeOfTheSameCount`, on `shallowCopy`; the others use the same comparison and have no order of their own |
| 129, the Symbol made outside the intern lock | covered by the one place; test `aSymbolBesideABecome` |
| 129, a bucket at its largest | it waits for a collection with the hash and the count read, and allocates nothing in the wait: three lines, it starts over as an allocation does. Test `aSymbolOfAFullBucketBesideABecome`; its broken variant answers `afterw` for the text `afterwards-and-more` |

The switch is `pollsCompareCounts`; the row is SAFE-23. `shallowCopy`'s polls
got the tests' pause the other building polls have.

`copiesBesideExchangesAreWhole` holds nothing: three Processes copy an Array
600 000 times while a fourth exchanges it 500 times, in both young modes. No
copy is torn. In three release runs a copy started over 102 to 110 times with
the product's young mode and 41 to 61 times with the other, never more than
once in a call (`fix/free-1.txt` to `-3.txt`). In a debug build it can be 0
times, so the count is printed and not asserted.

**Leads**, none fixed here:

- **120, 121, 122, 126 and 134 failed when a `become:` came in one of their
  polls** (96, 123, 127, 130 and 131 start over since the review, below). They
  start over too since `docs/modules/polled-reads-start-over.md`: they write
  nothing. For 121 it mattered most: `String>>sameBytesAs:` answers `false`
  when the primitive fails, a wrong answer with nothing said.
- **`growBucket`'s compare by oop** (decision 156's lead): after a wait it is
  not reached any more, since an allocation that parked answers none there and
  129 starts over. By reading; no test makes that order.
- A C call that reads ExternalBytes by slot number after ExternalAddress
  changed ("Seen beside it") is as it was: 18 580 of 20 000 refused.

### At the review's stop

The last commit that changes code is 4aee9579. On it:

- The new suites, 19 tests: release 20 of 20 (`bar/release-20/`); debug passed
  (`fix/debug-8.txt`, the same code before its commit).
- The suites nearest the change, once in debug, with part 4's check on: 273
  tests, the kernel's own among them (`fix/debug-neighbours-2.txt`, the same
  product code), and 122 more of the polled copies, the saves and the host
  (`fix/debug-neighbours-3.txt`).
- Part 1's tests were run on 73a35466 with the seam and fail there. The
  tests added since (the old instance, the offer, the effect, 129 both ways,
  the long copy, compiled code) were run against their broken variants only,
  not on the starting commit.

Not run, as part 6 has it: the cost rule, `just arc-check` and the
disassembly, the fast gate, `tsan-load`, `seeded`, `model-check`, `soak`. No
sanitizer has seen the new words.

### After the review

The review read 73a35466 to 408bc41a: one fault shown by a run, three findings
by reading. All four stood; the main session added a fifth. Runs are in
`fix2/`; each test named here failed before its fix (`fix2/before-*.txt`).

**The address C answers, when its class lost a slot.** `allocateInstanceNow`
reads the class's count again, and `foreignAnswer` then stored the stamp in
slot 2 without asking: a class left with one variable made that a store past
the object. A debug build ended there. Now the call answers nil, as an address
field does (`foreignUnpackAddress`). C has been called, so nothing starts over.
The nil reads as NULL to the program, and every later call of that binding
answers it while the class has one slot. Test `anAnswerOfCBesideARedefinition`,
its fourth case, with an address class of the test's own that loses a slot.

**An offer is held across no wait but one.** `asSymbol` could hold an offered
Symbol while it waited for a full bucket's collection, and later fill it with
raw stores. Every slow allocation, and that wait, now begins by ending an offer
nobody took (`beginAllocationRound`). An offer is taken in two places, the
tops of `allocateLarge` and `allocateOld`, both before their own first wait.
What can park between a round's start and them:

| Primitive | Before the allocation that takes the offer |
|---|---|
| 3, 4, 96, 123, 127, 26, 157, 166, numbers, Contexts | nothing: they read and allocate |
| 129 | `growBucket`'s and the Symbol's slow allocations, `bucketAtLargest`: each ends the offer first. The intern lock is a mutex; a worker that waits for it does not park |
| a structure's call (`foreignMakeAhead`) | the slow allocations of the objects before it: each ends the offer |
| 130, 131 | **the polls that check a long object's bytes.** The offer is then as long, a run, which never moves; or the receiver became long since, and an offer of another length is not taken. A check that meets a change ends the offer (the second review) |

Reach was not shown, in the review or here. Test `aWaitBeginsWithNoOffer`.

**A copy whose source changed in a poll starts over** (the main session's
addition; the owner: a `become:` that makes a correct program fail is not
wanted). 96, 123, 127, 130 and 131 write only into their own new object and
have no effect before or between their polls. When a poll that parked finds the
source changed they set the word and answer none (`startOverAfterPoll`), and
`primitiveSend` runs them again: still the one place. The new object, partly
filled, is offered to the next round, which writes all of it again. 130 and
131 do the same when the check of a long object's bytes meets the change.

What bounds the rounds: each needs one more stop that changed an object of the
primitive, so a call ends in the first round whose copy no change meets. A
program that exchanges the object in every copy, for ever, keeps it going; no
number bounds that. 38 is as it was: it has written into its receiver.

Tests `aLongCopyBesideABecomeOfTheSameCount` (the copy is of the object that
is there after the exchange, an Array or a String) and
`aLongStringPrimitiveStartsOverInItsCopy`; the broken variant
`changedPollFails` gives the refusal of before.
The change in the check of a long object's bytes (130, 131):
`aLongStringPrimitiveStartsOverInItsCheck`, after the second review.

**The argument of a concatenation** (the review's fault, shown by its probe).
123 reads both counts, allocates, and copies the receiver and then the
argument. The receiver's copy polls past 256 KiB, and only the receiver was
compared after a poll. An argument exchanged there was copied by its old count:
a debug build ended at the read past a short String. The fault is older than
this module, but part 5 said the polls were closed and part 4's check that no
primitive keeps a size across a park; the check sees allocations only, and
SAFE-22 says that now. The argument is compared after the receiver's copy,
and 123 starts over when it changed. Test
`theArgumentOfAConcatenationBesideABecome`; its broken variant,
`argumentNotCompared`, cuts a two-byte character (a debug build goes on,
since the argument there is longer).

The same question for every primitive that polls. The list is whole by a
search: `byteWorkPoll` is the only poll in a primitive, and its callers are
`zeroLongBytes`, `copyBytesPolled`, `overChunks`, `isValidUTF8Long`,
`searchLong` (134), `primShallowCopy` and `primReplace`.

| Primitive | Objects used after a poll | Compared |
|---|---|---|
| 38, slots and bytes | receiver and source | both, after each poll |
| 96, 127 | the receiver | after each poll |
| 120, 121 | receiver and argument | both, in `overChunks` |
| 122, 126 | the receiver | after each poll |
| 123 | receiver and argument | **both, since this fix**. In the argument's own copy the receiver is done with |
| 130, 131 | the receiver, in the check and in the copy | in each. Between them lies the allocation, which starts over when it parked |
| 134 | receiver and argument | both: the receiver and a large needle by the body, a needle that is not large by its bytes' hash (since `polled-reads-start-over.md`; until then by class and count alone) |
| a long object's zeroing | the new object | its length and body |

**What `just arc-check` found.** On 1c750bcf it was red: `foreignAnswer` had 4
retain and release sites where 3 are allowed (`gates/arc-check-1-red.txt`),
the bytes of a C string held by the scope round its allocation. The text is
made before the scope now, and the count is 3 again. No limit was changed.

### The heavy checks

On 5c4d12b4, the last commit that changes code, 2026-12-28. Files are in
`gates/`.

**`swift-test` is not green.** It ran twice, whole, and failed twice, each time
on other tests, all of them broken variants (the case that must go wrong).
None is shown to be this module's, and two are not explained.

| Run | Failed | What is known |
|---|---|---|
| 1, 764 s | `aLookupNeverReadsASymbolBeforeItIsWhole`: its broken variant was seen 0 times of 51 150 lookups | about sixty kept runs read 2262 or more in a debug build. 160 rounds on 73a35466 and 160 here, alone and beside twelve loops: no 0 on either (`symbol/`). Passed in run 2. **Not explained** |
| 2, 1116 s | `withTheVersionsNotHeldACollectionFreesThem`, room 8: the redefinition collected 0 times where the order needs 1 | its VM has no nursery, so it allocates by the way this module changed. 160 rounds on each commit: missed on neither (`versions/`). A probe of one cause by reading (another worker's block) did not support it. Passed in run 1. **Not explained** |
| 2 | `aCallThatGoesAwayUnderAStopperWakesIt`, the broken case, hung for eleven minutes; the build agent ended the process | `docs/OPEN.md` has it since decision 153. The thread at 100 percent fits the test's C function, which spins until it is released, 600 s at most |

A rule written before the second run said no third.

**The cost rule**, met (`cost/rule.txt`, `cost/raw.txt`, `cost/table.txt`):
seven rounds, none void, nanoseconds an iteration.

| | Start | Control / start | Final | Final / start |
|---|--:|--:|--:|--:|
| `basicNew`, interpreted | 22.86 | 1.0002 | 23.11 | 1.0111 |
| `shallowCopy`, interpreted | 30.21 | 1.0013 | 30.50 | 1.0096 |
| `basicNew`, hot JIT | 9.707 | 0.9998 | 9.710 | 1.0003 |
| `shallowCopy`, hot JIT | 26.70 | 1.0009 | 26.69 | 0.9995 |

The interpreted rows cost 1 percent, more than their control. Why was not
followed.

**The disassembly**, the same two builds (`fdiff.py`, `disassembly.txt`).
`interpret`, `Machine.allocate`, `pushNewArray`, `pushClosure`,
`primBasicNew`, `primitive`, `doesNotUnderstand`, `park` and compiled code's
`nativePrimitive` are the same, instruction for instruction.
`Machine.allocateBytes` differs by four `nop`s of padding. `primitiveSend` (477
to 485) has one more instruction on the way of a primitive that answered (a
`cbnz` of the answer) and three before a failed one goes on (the word loaded,
compared, a branch); the rest is the same code with four registers renamed.
`parkLocked` counts the park: three instructions.

**The gates**, each rc=0: `check-tier-test` 41 s, `clean-build` 19,
`kernel-test` 154, `jit-default` 157, `ios-check` 23, `arc-check` 66 (no limit
changed), `golden` 29, `model-check` 68, `apps` 196. The new suites: release 20
of 20 (`bar/release-20-final/`), debug (`fix2/final-debug.txt`).

Left to the night: `linux`, `tsan-load`, `seeded`, `soak`, and the native
gates, `test-release`, `fuzz`, `new-check`, `ab` and `matrix-mac`.

### After the second review

It read 408bc41a to 5c4d12b4 and the two unexplained reds: no serious fault,
two small findings. Runs are in `fix3/`.

**An offer outlived a check that met a change.** `startOverAfterPoll` with
nothing to offer left an earlier round's offer in place. In 130 or 131 a small
old String could be offered, the receiver become long, the check poll with the
offer held, and a second exchange make the receiver short again with the first
count: the third round then took an object held across polls, which could have
been relocated, and filled it with raw stores. The offer ends there now. Test
`aChangeInThePollsOfACheckLeavesNoOffer`, on the function itself; the whole
order, two exchanges in exact places, is by reading. SAFE-20 names the check's
polls as the one wait an offer is held across.

**The check of a long object's bytes has its test**, the reviewer's probe:
`aLongStringPrimitiveStartsOverInItsCheck` for 130 and 131, one extra round,
and the refusal with `changedPollFails`. No seam holds the check, so a round
whose exchange came too late is void and made again, ten at most.

**The two reds of `swift-test`** ("The heavy checks") were the tests' own.

- `withTheVersionsNotHeldACollectionFreesThem`: **shown**, on 73a35466 and on
  5c4d12b4, by the reviewer, and again here on the test before its repair
  (`fix3/before-B2-forced.txt`). `docs/modules/install-in-the-stop.md` says how
  it is repaired. My own probe had looked at the worker's block only once the
  heap was full.
- `aLookupNeverReadsASymbolBeforeItIsWhole`: **explained by reading only, not
  shown.** Its broken insert slept 20 ms between its store and its fill, and
  nothing made a reader look in them. What the test can show is that it was a
  clock: with 1 microsecond the old form read 0 in 13 rounds of 40
  (`fix3/before-B1-pause-1us.txt`). The insert is now held by a hook until a
  reader has made a whole lookup since the store, 120 s at most, and a hold
  that ends at its ceiling fails with where each reader stood. The hook's line
  in `internSlow` is in the broken variant's branch.

**The checks after it**, 2026-12-28, on 7d4dd8ea, the last commit that changes
a product file (`gates2/`, the rules written first in `rules.txt`).

- **`swift-test` was red a third time, once more on another test, and this
  one is the module's own**: `anAnswerOfCBesideARedefinition`, its third case.
  The two repaired tests passed. No address allocation met a full eden in the
  20 000 calls, so nothing was held (`inside=-1`); no object was wrong. Which
  object meets a full eden was chance: the passing runs met one only after
  about 13 000 to 18 000 calls. be3fc359 repairs the test: its loops go on until
  the class has changed, ten times as many rounds at most. Then debug 4 of 4
  alone and 4 of 4 beside twelve loops, release 20 of 20 (`fix3/foreign/`),
  held after about 3500 calls each time. **The gate was not run again**, so no
  whole `swift-test` has been green on this module.
- The other nine gates rc=0: `check-tier-test` 41 s, `clean-build` 20,
  `kernel-test` 154, `jit-default` 158, `ios-check` 23, `arc-check` 138,
  `golden` 29, `model-check` 63, `apps` 189.
- The new suites once in debug and once in release; the two repaired tests 20
  of 20 each in debug (`gates2/twenty/`).
- The disassembly against 5c4d12b4: `interpret`, `primitiveSend`, `allocate`
  and the others read before are the same. Six functions of 18 959 differ:
  `startOverAfterPoll`, `internSlow` (the broken variant's call, and one value
  in another register beside it), the hook's own three, and `withdrawOffer`,
  which lost seven `nop`s of padding.
- **The cost rule was not run again**: the product changes are
  `startOverAfterPoll`, reached only after a poll that found a change, and a
  line behind a test switch.
