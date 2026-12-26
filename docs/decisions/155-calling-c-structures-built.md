# 155. Calling C with structures, built; the first review before the gates

2026-12-26. One build agent, seven parts and the review's fixes, thirteen
commits (a1cff687 to d23023c8; the last change to product code is 4159002b,
the last to a test 43f04fb2). The brief and what was built and measured:
`docs/modules/ffi-structures.md` ("The build", "As measured", "As built").
It is the first build under step 4a of `docs/PROCESS.md`: a review agent
read the commits before any gate ran. Checked by the main session under a
rule written before the review's findings and before any reading
(`~/kajo-scratch/ffi/structures-build/verify-rule.txt`, the readings in
`verify/readings.txt`).

A subclass of `CStruct` declares a C structure's fields as its typed
instance variables. A binding passes one by value (`<TimeVal>`) or by
pointer (`<Pointer[TimeVal]>`, nil is NULL) and may answer one. The
instance is an ordinary object: the VM packs it into C's layout before the
call and writes the fields back after a call by pointer.

## What is not met, first

 - **A fault of the core was found beside the build and is not fixed**:
   `Machine.allocate(_:slots:keeping:)` does not hold the object it is
   asked to keep while its worker parks for another worker's stop. The
   clearest caller is `doesNotUnderstand:` (`Send.swift`): the Array of
   arguments, held by a local only, can be freed before the Message is
   made. The build agent's probe, six workers and a scavenge at every
   allocation: `e message arguments` was wrong in 868 of 2400 sends; one
   worker with the stress and six without it: none
   (`~/kajo-scratch/ffi/structures-build/keeping-probe*.txt`). Read by the
   main session: a stop's `keeping` is the stopper's own
   (`stopWorld`, `gatherRoots`), and `youngHeld` is a root of a young
   round only. Whether a program without the stress can meet it is not
   shown; two workers must stop at the same allocation. The structures
   build goes round it (a slot of the worker's own). Its own brief is
   next.
 - **One new test failed once with no cause known.**
   `ForeignStructureChangeTests.aClassRemovedAndDefinedAgain`, in the
   build agent's run of every foreign suite under the thread sanitizer
   (037ba51c): removing the two classes did not answer 0, and the test
   did not print what it got. It prints it now (43f04fb2). The agent's
   hand-back calls it a fault of the test; no fault of the test was
   shown. It did not come back: seven runs of the main session's (five
   plain, two whole runs under a sanitizer) and three of the agent's
   after it each printed 0 for both removals. Unexplained, not fixed; in
   `docs/OPEN.md` under the tests that can fail a gate.
 - **A plain result beside a structure is still made after C.** A 64-bit
   integer, a float, a string or an address answered by a binding that
   also takes a structure: with no room left the Process ends after C
   was called, as for every plain call (part 1's rule). A structure's own
   answer and the fields written back are made before C.
 - **A removed structure's class stays held** by the table's entry of a
   binding resolved with it, until that binding or another is resolved
   again.
 - **Expected results changed**: `scripts/native-check.sh`, the size
   ceilings from 4 423 397 to 4 513 071 (kernel) and from 4 422 952 to
   4 513 075 (Sample), the measured 4 424 580 and 4 424 584 and 2 percent
   (the kernel's native text grew 2.0 percent; `native-cc` failed on the
   old ceiling). `scripts/check-hot-path-arc.sh`: eight new families, six
   held to 0, `foreignStructureArgument` to 4 (the words of a refusal),
   `foreignStructureUses` to 2 (its Array, out of line, for a call that
   names an `ExternalBytes`' memory). `kernel-bindings.txt` two lines;
   `TestSize.swift` three rows; `SwitchTableTests.swift` four;
   `SeededRuleTests.swift` one; `TypeCheckerTests.swift`'s count 36 to
   37; `ExtremeIntegerTests.swift` one row; `ForeignCallTests.swift` two;
   `compiler-corpus/corpus.txt` 15 entries and a fuzz seed; primitive
   175's text for an unresolved binding.
 - **The night gets longer**: the structure suites alone take 1105 s
   under the thread sanitizer, and every foreign suite 3576 s. Four of
   their tests are left to the weekly run under a sanitizer (three rows
   of `TestSize.swift`).
 - **Not run**: `tsan-load` whole, `seeded`, `soak`, `fuzz` (the new seed
   has not been through the fuzzer), `test-release`, `ab`, the matrices,
   any device. On Linux the kernel's tests ran (392 of 392), the Swift
   suites of structures did not. Nothing ran on the iPhone or in a
   generated app.
 - **Not tested**: a Process terminated in the middle of a
   redefinition's records. A file that changes only a field's type, of a
   class with no method: the main session expected an old layout there
   by reading (`redefine:` returns early when no shape, pool or method
   changes), tried it, and the layout followed five times of five
   (`verify/probe-type-only-2.txt`); why the early return is not taken
   was not found by reading, and no test in the repository has the case.
 - **What the main session did not check**: the failing runs before each
   fix (kept by the agent in `review/failing-before-fix-1-2-3-4.txt`);
   the author's page tried on `gmtime`, `timegm` and `ldiv`; the
   disassembly comparison (953 functions the start's, 3 differ, the slow
   way of an allocation); the kernel at `--verify-level all`, whole.

## The review, the first under step 4a

The build agent stopped at e2d413c7 with parts 1 to 6 committed and its
own tests passing alone, no gate run. A new agent on Opus 5.6 with none
of its context got the brief as it was at d03eae4b, the range of commits
and the house's rules, and handed back in 22 minutes with two faults
shown by runs of a probe, one read from the code and four smaller
points. The main session read each against the code
(`review/findings-read.txt`): six stood, one in part, and one part of
the sixth did not (a refusal's test fails when the check is taken out;
no switch is owed). All went back to the build agent, which fixed them
in 4159002b before any gate.

 1. A binding stayed bound to a removed structure's class for good: the
    class defined again under the name was never taken. Now a removed
    class has no layout.
 2. While a file that changes variables and a type loaded, calls packed
    by a layout nobody wrote (the new variables with the old types):
    about 19 percent of the calls beside 200 loads in the probe, and by
    pointer a memory smaller than both layouts. Now the variables, the
    types and the layouts change in one hold of the registry's lock
    (`redefine:...methods:types:`).
 3. Another Process that defined any structure could put the old layout
    back in the middle. The same fix.
 4. The test of 2 and 3 looked at a field C never writes, so it could
    not fail. It looks at the word C read now, and failed on e2d413c7.
 5. Two functions of the call's path were in no family of the ARC gate.
 6. Three rules had no test that fails without them: `structureHeldLate`,
    `structureComparedOnce` and a test that the stop verifier still
    reports the fifth slot.
 7. "Nothing fails after the call" had no by-pointer case on a full heap.

Findings 1 to 3 are one cause: the VM tells a changed class by the layout
Array being another object, and the kernel's code that replaces it had
three gaps. The agent's own tests passed over all three, and so would the
gates have.

## The numbers

The cost rule was written in the brief before any number. Seven rounds,
aligned release builds of d03eae4b and 4159002b, one worker, the start
against itself as the control; medians in ns a call, the empty loop taken
away; interpreted and under `--jit hot` (15 methods lowered, 31 with the
structure rows). Recomputed by the main session from
`cost/part7.txt`, and read again in five rounds of its own
(`verify/my-cost.txt`: every median within 3.4 percent of the agent's).

| Rule | Interpreted | Hot JIT | |
|---|--:|--:|---|
| C1, final over start: two scalars | 0.968 | 0.985 | |
| four Int64 | 0.968 | 0.995 | |
| four mixed | 1.006 | 1.004 | |
| `labs` | 0.957 | 0.973 | |
| the control (start over start, at most) | 1.012 | 1.012 | **C1 met** (bound 1.03) |
| C2, four fields by value over four scalars: Int64 | 1.26 | 1.30 | |
| mixed | 1.22 | 1.30 | **C2 met** (bound 2.00) |
| C3, `gettimeofday` through a `TimeVal` | 164.7 | 134.0 | |
| the same by hand | 443.8 | 432.8 | **C3 met** |

C2's rows pass the same object each time; with one field set before each
call they read 1.62 and 1.43. By pointer, four Int64 fields cost 164.1
and 166.1: about 60 ns more than by value, the fields written back and
eight objects made ahead of C, nearly always for nothing. A structure of
four Int64 as the result: 196.8 and 179.5.

## What the main session checked

 - Scope: no file of `Sources/KajoVM/` outside `Foreign/`, nothing of
   `models/`; the middle of a plain call moved whole into `foreignAcross`
   (always inlined) in the same order, read line by line.
 - The fast gate on 43f04fb2 (`check-2/gates.log`): 21 gates, each rc=0
   and leftover=0, `failed=0`, 3274 s; its four "expected results
   changed" lines are all named above. `arc-check` in it, the eight
   families present.
 - The fixes for the review's findings, read in 4159002b's diff.
 - The structure suites, five runs of the main session's own: 28 tests
   in 7 suites passed, five of five (`verify/structure-suites-5.txt`).
 - The kernel's `StructureTest` at `--verify-level all`, five runs:
   4 of 4 passed each time (`verify/kernel-structure-5.txt`).
 - Every foreign suite under a sanitizer, whole, on d23023c8. The
   agent's two whole runs each ended with one failing test (the one
   above under the thread sanitizer on 037ba51c; `callersUnderStress`
   under the address sanitizer on 903abb31, a test that compiled under
   its own stress, fixed in 037ba51c), and it ran only the structure
   suites again on the final commit. The main session ran both whole:
   `swift test --filter 'Foreign|ExternalBytes'` under the address
   sanitizer, 169 tests in 40 suites passed, rc=0, 1271 s, and under the
   thread sanitizer, 169 in 40 passed, rc=0, 3576 s; no sanitizer report
   in either (`verify/address-foreign-whole.txt`,
   `verify/thread-foreign-whole.txt`).
 - The eight rows FFI-35 to FFI-42 in `docs/INVARIANTS.md`, each with a
   check that exists (`InvariantsTests` is in the green `swift-test`).

## Decided by the main session

 - Pushed, with this record.
 - **Next is the core's fault**, before the `lookupSelector:` step for a
   call's cost: a brief of its own, part 1 to show whether a program
   without the stress can meet it; the fix where every stop reads it,
   with a test that fails without it; every caller of `keeping:` read.
 - **A worker keeps no spare objects between calls** (the agent's open
   question; its recommendation). By pointer is 60 ns dearer than by
   value; wait for a binding that shows it.
 - **If the structure suites crowd `tsan-load`**,
   `nothingButTheCallNamesTheObject` goes to the weekly run as well;
   decided after the first night's time is read.
 - The later parts stay as the brief lists them, each a brief of its
   own: a structure bound to C's memory (`newInC`, `refresh`), a fixed
   array as a field (the seam has kind 14; the notation is a question
   for the owner then), the iPhone, a generated app.
 - Step 4a stays as written. What it cost here: 22 minutes and one small
   run of the machine before 55 minutes of gate; what it found the gates
   would not have.

## With the owner

Nothing new. The notation for a fixed array as a field comes with that
part, with a recommendation.
