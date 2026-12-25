# 148. Stage 0: a primitive is the kernel's

2026-12-25. Stage 0 of confined code, the first of the stages the owner
agreed to with the study (144). The brief and what was built:
`docs/modules/kernel-primitives.md` ("Part 1 as found", "As built").
Built by a build agent from 7bdb79de in four commits (2b4baa89, 73fab140,
7f34b2cc, 5352ebff), verified by the main session under a rule written
first (`~/kajo-scratch/rpc-study/stage0/verify2/rule.txt`).

A method has a primitive number only if its class has the kernel's mark,
which the image build alone sets. A C binding (173) is the one exception.

## What is not met, first

 - **The rule confines nothing yet**, as the brief said. Any code can
   still compile into a kernel class, and an app's extension of a kernel
   class may carry any primitive. Stage 1 closes both.
 - **`tsan-load` failed once of two runs**, on the rule's first commit
   (73fab140): `TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest`,
   no reply to `protocol.describe` in 60 s, the request's Process running
   with no frames, no sanitizer report. It is decision 133's line a second
   time. It passed on 7f34b2cc, which differs by one test file. Nothing in
   the failure names the rule; that the module has no part in it is not
   shown.
 - **No window was clicked.** The bar's "once by hand through the
   browser" was the browser's own code on a serving image, headless, in a
   scratch test that is not committed.
 - **The cost is argued, not measured** (position 5): the rule runs when a
   method is made, a build is planned or an image is loaded. No hot path
   changed; `arc-check` passes.
 - `seeded`, `model-check` and `soak` ran on 73fab140, not on the final
   code commit.
 - `scripts/expected-results.txt` did not list the image version or the
   fuzzer's seeds, so the gate printed no `EXPECTED RESULTS CHANGED` line
   for them. Both are listed with this record.

## Expected results that changed

All were named in the brief before the build.

 - The image file's version, 6 to 7. An older image is refused with
   "unsupported image version 6 (an older image: this kajo reads version
   7; build it again from its sources)".
 - `ImageFileTests`: the bad version is the present one plus one, and
   version 6 joins the refused ones.
 - Seven seeds of the snapshot fuzzer (`class-pool`, `image`,
   `large-objects`, `live-class`, `long-bytes`, `saved-shapes`,
   `saved-states`). Against what the starting commit's code writes they
   differ in the version byte and in 29 to 31 mark bits, nothing else.
   Against the kept files they differ in more, and `live-class` is 464
   bytes longer: the kept seeds were written on 2026-11-06, a day before
   the fused instructions.

No golden checksum, no generated project's file, no other fixture.

## What was decided

 - **One function, `primitiveProblem`, asked in three places**: the
   verifier (every compile, doit, request, Tonel load, install, redefine
   and the image loader), the image build's planning, and the kasm
   loader's planning. The third is the build agent's addition: no command
   reaches it with a class that has no mark, and it leaves no way to make
   a method without the question. Kept.
 - **The mark is bit 23 of the class format**, set by the well-known
   classes' rows, the kasm loader and the image build for the kernel's
   files. A class defined in a running image has none; a reshape keeps
   it; a kernel class removed and defined again has none.
 - **The kernel is the first plain directory of `kajo build-image`**
   (`kernel/` when none is given), by its place and not by what it holds.
   No later directory and no `--with` directory is.
 - **One text for every refusal**: "a primitive (19) in a class that is
   not the kernel's: write its file under kernel/ and build the image
   again". The build names the file and the line; the image loader now
   names the method in every refusal of the verifier.
 - **One method is outside the rule**: a class-side method with a
   primitive, still held after its kernel class was removed and freed.
   Its metaclass names no class, is in no class table and has a nil
   method dictionary, so nothing can look it up, run it or install it.
   Without the exception a saved image that holds one does not load.
 - The broken variant is `TestSwitches.anyClassMayCarryAPrimitive`; the
   row is IMG-14 of `docs/INVARIANTS.md`.

## What the main session checked

 - Scope: 27 files, none of `AGENTS.md`, `docs/PLAN.md`, `docs/OPEN.md`,
   a golden checksum or the generated project's fixture; the seeds are the
   seven named. Neither compiler's code generation changed.
 - The agent's kept gate logs: `just check` on 7f34b2cc, 14 gates `rc=0`,
   `failed=0 1832s`; `tsan-load` on 7f34b2cc `rc=0 7334s`; `new-check`
   551 s and the four fuzzers at 300 s each, `rc=0`; on 73fab140 `seeded`,
   `model-check`, `soak` `rc=0` and `tsan-load` `rc=1` as above.
 - Its own run on 5352ebff of `KernelPrimitiveTests`,
   `PrimitiveRuleTests`, `ImageFileTests` and `SwitchTableTests`: `rc=0`,
   19 tests, each refusal printed; with the switch on the loader loads
   both sides, install accepts and 6 of the 9 probe tests no longer hold.
 - Its own build with an app class that has `<primitive: 19>` on its
   class side: `rc=1`, the file and line 15, no image written. Before
   stage 0 the same build ended `rc=0` and ran the primitive (part 1).
   The kernel alone builds, version word 7. The image the starting commit
   built is refused with the "older" words.
 - The code, read: who sets the mark, that a live definition's format has
   none, the switch reachable only from tests, the exception's three
   conditions.

Not rerun by the main session: the full check, `tsan-load`, the fuzzers,
`new-check`, the twenty repeats. The night of 2026-12-26 runs this head.

## Questions for the owner

The three the brief answered as starting positions, as built:

1. The mark and not a list of primitive numbers by class (the list would
   be 191 rows and rows for 48 test files).
2. The kernel is the first plain directory, with no `--kernel` option (an
   option would change the generated project's script, an expected
   result).
3. No switch that lets a host mark more classes.

## Found beside it

 - A build whose class-side `initialize` signals an error takes about
   70 s in a debug build before it fails, and fails with the wrong text
   (the line already in `docs/OPEN.md`).
