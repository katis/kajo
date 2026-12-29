# 162. `lookupSelector:` is a primitive and the lookup cache has two entries a line; the call still does not hold 20

2026-12-29. One build agent, eight commits (7fcba78f to d703ed4f), two
review agents, four rounds. The brief, what was measured and what was
built: `docs/modules/lookup-step.md` ("As measured", "As built" and the
sections after it). Decided in decision 154 as the next step for the cost
of a remote call. Seventh build under step 4a of `docs/PROCESS.md`, the
third with a second review. Checked by the main session under a rule
written before each hand-back it reads was opened
(`~/kajo-scratch/lookup-step/verify/rule.txt`, clauses Q1 to Q15 and the
readings in it).

**An expected result changed**: a new row in
`Tests/KajoCompilerTests/TestSize.swift`,
`LookupSelectorTests.wholeImage`. The comparison of the primitive with
the scan over every class and selector of the image (934 360 pairs) is
skipped under a tier's sanitizer gate (676 s there beside twelve busy
loops) and runs whole in the plain gates and in the weekly run's
sanitizer gates. No golden checksum, fixture or size ceiling moved.

## What is not met, first

 - **The call does not hold its bound with one worker: 27.1
   microseconds against 20** (29.5 at the start). With eight it holds,
   38.6 against 100 (42.0). The bound is R1's, unchanged, and is not
   moved. The step took 2.4 microseconds, 8 percent, from a call: the
   one `lookupSelector:` it asks, 22 sends and 52 walks. What is left is
   the call's other 586 sends and what they do. Decision 154 said what
   follows: the owner is asked whether an interpreted call inside one
   image needs 20 (below).
 - **One cost row is over its bound: `filled`, 1.139 of the start
   against 1.02.** A program that finds 4096 pairs by a walk between two
   stops, so that every send of it misses. Kept by the main session's
   decision, for the owner to overturn; asked of the owner on 2026-12-29
   and not answered. The row was added in the third round to read the
   new emptying at its worst; what it reads is the price of a miss,
   about 4 nanoseconds more on about 30 (the second entry looked at, the
   old pair moved, the line noted). No rule of the brief had bounded
   that: rule 1 counts misses and rule 3 times sends that hit. The gap
   is the main session's. The bound is not moved and no new one is
   written for the row after its number.
 - **A plain send reads 6 percent slower in the plain release build,
   not explained**: 20.5 nanoseconds at the start, 21.8 now, one worker.
   The aligned builds, on which the cost rule is read, give 1.0001 on
   such a row, and `interpret` is the same 1816 instructions in both
   with one immediate apart. In the plain builds the loop starts at 0
   mod 64 at the start and at 36 now, so its place is the likely reason
   (decision 105's lesson); no arm that moves the loop showed it. The
   call's numbers above were read on those plain builds and carry it.
 - **The first emptying bound failed and the design changed for it.**
   With 96 KiB emptied whole after every stop, an install read 1.269
   interpreted and 1.261 hot against 1.02 (three emptyings an
   iteration). The builder stopped as told. Built instead: an emptying
   empties what was filled. The bound for it was added by the main
   session after the first hand-back; the brief's cost rule had no row
   for a stop.
 - **Rule 1 had no clause for a tie in misses and memory.** Four
   candidates read 0.018 misses a call at 96 KiB (2048 lines of two with
   each of four hashes). The builder's choice, today's hash, is accepted
   by name: the send's probe changes in one mask and `lower/` is
   untouched. The candidate the tie-break did name (1024 lines of two
   with another hash, 48 KiB) read 1.017 on the send rows and was
   dropped on five rounds where rule 3 says seven: accepted by name.
 - **Two of the brief's five starting positions were wrong**, the main
   session's: compiled code has no inline caches of its own, it probes a
   cache of the same entry and hash; a call asks for a method and runs
   it with `valueWithReceiver:arguments:`, so the primitive leaves the
   cache alone. Neither carried the design.
 - **The trap test is off under the thread sanitizer**
   (`aDebugBuildTrapsOnAnEntryLeft`). An exit test's child is started
   there without the sanitizer's library and ends with SIGABRT before
   the test's body: an exit test with an empty body fails too, three of
   three. The cause the builder first gave (a line the sanitizer prints)
   was wrong; green runs print it. The test runs in every plain gate.
 - **No whole sanitizer gate and no night has run it.** Under the
   sanitizer ran the module's own tests alone. `tsan-load`, `seeded`,
   `soak`, `apps` and `new-check` are the night of 2026-12-30; plain
   `tsan` is the weekly run's, 2027-01-04. No device.
 - **By reading only**: that no entry can outlive an emptying (two
   reviews searched every writer; compiled code only loads; the second
   reviewer's own probe showed the pair in the cache before each change
   and the stale answer with the note left out of either cache alone);
   that the debug assertion in `lookupNative` guards a call that does
   not exist.
 - Not checked by the main session: the builder's 20 release runs of
   its tests, the counts of part 1 beyond the tables kept, the scratch
   arm's build (removed; `cost-final/arms.sh` makes it again).

## What was built

 - **Primitive 99, `Behavior>>lookupSelector:`** (`primLookupSelector`,
   `ObjectModel/ObjectModelPrimitives.swift`). The receiver must be a
   class or a metaclass and the argument a Symbol; the walk is the one a
   send's miss makes. It answers the method or nil, touches no cache and
   makes nothing, so it cannot stop, park or start over. Anything else
   fails it and the scan in Smalltalk answers, as before. 722
   nanoseconds became 24 when the method is the class's own, 8300 became
   29 when it is Object's. Compared with the scan over every class and
   selector of the image: 934 360 pairs, none differs. Row INT-19, the
   variant `lookupSkipsOwnClass`.
 - **The lookup cache is 2048 lines of two entries**, today's hash, 96
   KiB an interpreter state where it was 24
   (`Interpreter/LookupCache.swift`). The first entries of all lines
   lie together and the second ones behind them, so the send's probe
   changes in one mask and compiled code's three probes only load. A hit in the second entry
   is found out of line and the two change places; a fill moves the
   first to the second. Compiled code's own cache stays one entry a
   line, 2048 lines, 48 KiB where it was 24.
 - **An emptying empties what was filled.** Behind each cache's entries
   lie 256 bytes of notes, a bit a line; every new pair enters through
   `cacheFill`, which sets the line's bit; an emptying empties the noted
   lines, or the whole by one `memset` past half the lines. A debug
   build looks at the whole of both caches after each emptying. Rows
   INT-20 (`flushKeepsSecondEntries`) and INT-21 (`fillsNotNoted`).

## What was measured

A call and its `value`, one worker, calls 101 to 2100: 608 lookups, 52.02
misses, 52.00 of them a line held by another pair, 294 distinct pairs.
The misses were conflicts, which a second entry answers: 0.018 a call as
built. The kernel's tests miss 0.499 times as often as before.

The cost rule's final readings, ce6a0fc1 against 77aca410, aligned
release builds, the start again as control, seven valid rounds a row of
fourteen run, the rule written first (`cost-final/rule.txt`, older than
its table): the loop, `basicNew`, `shallowCopy` and the two send rows,
interpreted and hot, between 0.981 and 1.001 against 1.01; an install
0.814 interpreted and 0.733 hot against 1.02 (faster than the start,
which emptied 24 KiB three times an iteration); a full collection with
four workers 0.9999; `filled` 1.139, not met. Controls 0.9978 to 1.0063.

**A scratch arm, no candidate and under no bound**: 4096 lines of one
entry with the notes, 96 KiB as well. `filled` 1.035, the send rows
0.9999 to 1.0001, the installs 0.848 and 0.737; 18.0 walks a call where
the built cache makes 0.02.

The call, 30 launches a cell, plain release builds, the two commits in
turn, none bad (`call/start-table.txt`, `call/final-table.txt`), median
microseconds, start to final: a call and its value 29.5 to 27.1 with one
worker and 42.0 to 38.6 with eight; three pipelined 99.5 to 91.3 and
126.1 to 122.0; a local send through a connection 31.9 to 29.1 and 48.8
to 46.2; `fork` and a spawn unchanged.

## The reviews

 - The first (of the primitive and the cache, before any heavy check):
   no fault of correctness; compiled code's probes and the Swift side
   agree on the lines, the stride and the second entry. Six findings;
   the one that mattered was that the cost of emptying a cache four
   times the size was not measured. It failed its bound when it was.
 - The second (of the emptying by notes): no fault, no way for an entry
   to outlive an emptying. Three findings of text or evidence (the
   sanitizer's cause above; a row's wording; a status that said "holds"
   on a rough reading) and one hardening, the debug assertion.

## What the main session checked

 - The gates from `gates/check/gates.log` on 77aca410, the last commit
   with a product file: sixteen, `failed=0`, 2322 s, each `rc=0
   leftover=0` (`swift-test` 777 s, `arc-check` 142, the four native
   gates among them). d703ed4f after it is the brief's file alone.
 - The cost table and the two call tables against the hand-back's
   numbers: the same. Both disassemblies of `interpret`: 1816 lines,
   the differences are addresses.
 - The product diff of every round, read; the one product line of the
   fourth round (the assertion) read.
 - The exit tests' kept output: with `.success` expected, the empty body
   fails three of three with SIGABRT and the sanitizer's words on the
   child's stderr.
 - Its own debug run of `LookupCacheTests`, `LookupSelectorTests` and
   `SwitchTableTests` on d703ed4f: rc=0, 14 tests.
 - `linux` by the main session on d703ed4f: rc=0, 2220 s, `leftover=0` (`verify/linux/gates.log`; 1939 s in decision 160, the difference not read).
 - The docs check after the record: rc=0.

## Decided by the main session

 - **What is built is kept with `filled` over its bound**, for the owner
   to overturn. A miss costs 13 percent more and there are half as many
   in the kernel's tests and none in a call; only a program whose cache
   never answers pays, and it had a cache of a quarter the size before.
 - **The call's bound stays as written and is not held. No wire is
   built.** The owner is asked whether an interpreted call inside one
   image needs 20. Recommended: no, as a condition for the wire; the
   number is read again when the call's classes move into the kernel,
   where the 586 sends are written anew. Reasons: the classes measured
   are the try's, not kernel code; ten launches with every method
   compiled read 16.5 before this step (decision 154, beside the rule);
   a wire's own cost will be read against its own bound.
 - **Next is the bound for a primitive that starts over** (SAFE-20), the
   owner's answer of 2026-12-29 after decision 161: it does not wait for
   the answer above.

## Leads, not built

 - A third of the misses of the kernel's tests come from emptying the
   cache after every stop. Only a stop that changed a dictionary, freed
   an entry or forwarded a method needs it; which those are is a
   protocol question (INT-12, the model of the native tier).
 - An install empties the installing worker's caches twice.
 - `aFailureStopsTheVMUnderTrap` expects only that its child fails.
   Under the sanitizer an exit test's child always does, so it passes
   there whatever the VM does. So does any exit test that expects a
   failure.
 - The plain release build's place of `interpret` moves with any change
   before it and is worth 6 percent of a plain send here. The products
   are plain builds.

**Answered by the owner, 2026-12-29** ("go with your recommendations"):
the two-entry cache is kept with `filled` over its bound; the call's 20
microseconds is no condition for the wire, and the number is read again
when the call's classes move into the kernel.
