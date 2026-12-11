# The native tier, compiling in the process, part 3a: what is hot, and the interpreter's entry

2026-12-11. Built by a build agent from dc5278c under the brief "Part
3a: what is hot, and the interpreter's entry" of
`docs/modules/native-tier-compile.md` (the owner's direction of decision
100: built, then measured; no measuring part first). Verified by the
main session from the files and with runs of its own under a rule
written first, while the owner was away. What was built, with every
table, is "Part 3a as built" in the module's doc; this record says what
it comes to, what the main session checked and what it decided. Two
answers the owner gave the same morning are recorded at the end.

`kajo run|test --jit hot` starts a program interpreted, counts which
methods it spends its time in, compiles those on a thread of the VM
while it runs, and the interpreter enters compiled code at a send. Off
by default; no product uses it.

## What is not met, said first

- **A bar item is not met: interpreted code got 1 to 3.4 percent slower
  at 1 worker, and nobody knows why.** The tier's aligned A/B (dc5278c
  against the head, no `--jit`) reads in cycles, at equal instructions:
  `st-sends` 1.034, `sends` 1.028 (72.1 cycles a send against 70.0),
  `st-closures` 1.019, `storeheavy` 1.017, `arith` 1.014, `ivars` 1.011;
  the start against itself reads 0.997 to 1.003. At 8 workers the rows
  are inside that side's spread. `interpret` is the start's instruction
  for instruction and no function on an interpreted send's path
  differs, so it is where the code or the data lies, or something the
  dispatch loop calls. The cost was there before the addition (f4ea983
  reads the same 72.1). Decision 97 saw the same kind of shift the other
  way: a binary with the entry's code in it and the entry off ran 2
  percent faster than the base, the loop byte for byte the same. The
  interpreter is what every product runs, so this is the next part's
  first step.
- **The first tier was stopped from outside with three gates failed.**
  The owner's interrupted message at about 07:20 ended the main
  session's turn, and the build agent and its gate run with it (in
  `fuzz`, on 595a7e6). By then `test-release`, `soak` and `tsan-load` had
  failed. The main session restarted the agent; the second tier is the
  one counted.
- **Three of the part's own tests asserted what the program's length did
  not make happen.** A fixed 200 000 iterations ended in a release build
  before the compile thread's first batch; and the two hot random suites
  asserted an entry at a send under `stopEveryPoll`, where a Process
  resumed after a stop is entered at the resume and an entry at a send
  is rare. Both failed 3 runs of 3 on 595a7e6 and 0 of 5 after the fix
  (aa44650). The agent's by-hand runs before the first tier were debug
  and sanitizer builds; the failures came only in the two release gates.
- **One of the two is still thin, by its rate.** The hot suite under
  `stopEveryPoll` takes seeds until one enters at a send, up to 300. In
  five soak runs it took 150, 110, 285, 117 and 73 seeds and in the
  tier's soak 125: a mean of 143. If seeds are independent tries, about
  one soak run in eight passes 300 (e^(-300/143) = 0.12). The agent's
  rule read "fixed, near its ceiling" from 0 failures of 5; the rate is
  the main session's reading and is not counted on more runs. The
  replacing suite's mean is 63 (under 1 run in 100).
- **The relocation test ran out of its 900 s in the first tier's loaded
  sanitizer gate** (`theRelocatorNeverParksWhileRelocating`, 900.001 s,
  the first time in 316 kept readings) and read 751 in the second. It is
  a fixed amount of work under a wall clock. Its history before the
  part reached 791, and alone under the sanitizer beside twelve loops
  the start and the head read the same (166 and 170 s, three runs each,
  interleaved): thin before, not the part's, not fixed. The counted
  layout is not the gate's (four shards side by side, 54 minutes a
  run).
- **`--jit all` with the entry is slower than interpreted on
  `st-sends`**: 1719 ms against 1406 at 1 worker, 234 against 190 at 8
  (part 2c, with no entry, read 1419). The thread lowers every method
  for 1.7 s beside the kernel, and 13.47 million entries at a send each
  enter a callee whose caller is still interpreted and leave again at
  the return. `--jit hot` reads 333 there. `--jit all` is a test
  vehicle; the main session found this in the agent's rows, and the
  agent's first draft did not say it.
- **Under the first tier's `--jit hot` a primitive method that native
  code calls was never asked for.** `nativeSendSlow` runs it in the VM
  and goes on, so the count where native code leaves never saw it, and
  its sends took the slow way for the whole run (`sends`: 39.4 million
  slow primitive sends, none through the helper). Found by the main
  session in the agent's counters; built by the agent as a commit of its
  own under a rule written first (bb11344, below).
- **A worker asks for a method once, for good.** A request refused,
  declined or dropped, or a table line taken by another method and then
  taken back, is not asked again by that worker. Counted since f4ea983
  (`jitLineEvictions`, `jitPastAsked`); no row shows it costing.
- **Not every condition of the entry has a test that reaches it.** "The
  caller is not the host's frame" is kept and counted and cannot be
  reached (a Process's first activation is not a send). "Not a slice's
  first instruction" turned out not to be a condition at all: the entry
  follows an activation, so the slice ran a send.
- **Two broken variants show only as a count**
  (`jitEntryIgnoresStepping`, `jitEntryInsideNative`): the driver
  refuses or absorbs what the broken entry did, so the program's answer
  stays right and only `enteredWhileStepping` and `enteredInsideNative`
  say so.
- **Under `preemptEveryPoll` the hot random suites count no entry at a
  send** and the assertion excepts that configuration with its reason.
- **`jitPublishIntoRetired` is not found under seeds** (0 of 2000; part
  2c's missing scenario, built here). A hook test holds it.
- **The gate's `--jit hot` rows ask for native code entered, not for
  native sends**: a hot loop entered at a poll whose callees never get
  hot makes none (`ivars`, `storeheavy`, `st-ivars`).
- **Code memory is spent in blocks**: 3.4 MB of code at a high-water
  mark of 13.0 MB on the kernel's tests. Part 2d's allocator.
- **Blocks are not entered.** 1.01 million interpreted activations of
  blocks that have compiled code, against 4.08 million entries at a
  send, on the kernel's tests (by the brief, the next part's).
- **Three things in the hand-back that the files correct.** "No
  assertion changed" holds for the two suites; the first test's answer
  check went from an exact sum to "above 0", since its loop no longer
  has a fixed length. Two of the agent's three doc hunks landed in
  earlier sections of the module's doc (its bullets under part 1's "What
  is not met", its "The addition" inside part 2c's record), because the
  heading they were anchored on occurs many times; the main session
  moved them. And the tier ran on b2e9ab4, one commit after the final
  code commit bb11344; the diff between the two is the module's doc
  alone.
- **Two thin margins in the second tier's loaded sanitizer gate**: the
  relocation test above, and
  `protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited` at 262 of
  300 s (251 once before; not the part's code; not read further).
- **No measurement ran on a quiet machine** (a system indexer at half a
  core and two more processes at 5 to 13 percent).

## What was built, in short

- **What is hot.** At a budget check that leaves the Process running,
  an interpreted frame's method gets a tick in a table of 512 lines a
  worker; where native code leaves for a method with no code, that
  method gets a call. At 64 ticks or 256 calls (`KAJO_JIT_TICKS`,
  `KAJO_JIT_CALLS`) the worker asks for the method once: a weak slot,
  the queue and the wake under `requestLock`, with no allocation. The
  compile thread gathers requests for up to 2 ms into a batch, lowers a
  method once however many asked, and publishes as part 2c does.
- **The entry.** Native code has a lookup cache of its own. A bound
  method with no primitive never enters the interpreter's cache, so an
  interpreted send to it misses, and the miss hands it to the entry:
  the VM's own activation, then native code takes the frame if nothing
  forbids it (inside native code, stepping, an interrupt waiting, the
  line gone). Decision 97's form M2, under every `--jit` mode;
  `KAJO_JIT_ENTRY=0` turns it off and then no check is made.
- **The flush.** A publication bumps a word; a worker whose copy is
  behind clears its two caches at its next budget check, so a method
  compiled while the program runs is entered from then on.
- **The addition** (bb11344): a primitive method with no code that
  native code sends to is counted as a call, so it is asked for and
  then run through the shared primitive helper.
- **The model first**: three configurations and four rules, three of
  which find a claim when off; `just model-check` has 87 tests.
- **Interface version 4** and a new layout hash (`W_CACHE`): every
  older module is refused at the bind. `scripts/native-sends.txt` is
  unchanged.
- **Step 0**, what part 2c left: the thin test waits on a flag, two
  tests assert the count they print, a counter of spans taken again
  with a forcing test, the model's unit with two groups in one
  configuration.

## Measured (the agent's `measure/run1/read.md` on 595a7e6; medians of three launches an arm, interleaved; 1 worker)

| Row | interpreted | `--compile all` | `--jit all` | `--jit hot` | hot, entry off |
|---|--:|--:|--:|--:|--:|
| kernel's 268 tests, ms | 5264 | 3440 | 4548 | 3989 | 4452 |
| the same, wall / CPU s | 5.3 / 5.2 | 7.1 / 6.9 | 4.7 / 8.4 | 4.1 / 4.9 | 4.6 / 5.1 |
| development tests whole, wall / CPU s | 12.4 / 6.4 | 14.9 / 8.9 | 11.5 / 10.5 | 11.1 / 6.0 | 11.6 / 6.2 |
| st-sends, ms | 1406 | 299 | 1719 | 333 | 334 |
| st-ivars, ms | 1813 | 441 | 845 | 478 | 1165 |
| st-closures, ms | 3204 | 1456 | 3233 | 1479 | 1827 |
| ivars, ms | 1818 | 452 | 455 | 467 | 956 |
| sends, ms | 1685 | 872 | 882 | 968 | - |

- On both test rows `--jit hot` is faster than interpreted in wall
  clock and in CPU, the compile thread's CPU counted, which no arm of
  part 2c or decision 96 was. On the kernel's tests it compiles 496
  methods and enters compiled code at a send 4.09 million times.
- Against every method compiled before start, the test run itself is
  16 percent slower (3989 against 3440 ms), and the whole command 42
  percent faster, since nothing is compiled in front.
- The entry is most of the gain where hot code is called from
  interpreted code: with it off `st-ivars` is 2.4 times slower and the
  kernel's tests 12 percent.
- The addition, measured apart (two release binaries, three launches
  interleaved, a rule written first): `sends` 0.929 of before,
  `closures` 0.940, `walk` 0.964, `alloc` 0.958 at 1 worker, the
  kernel's tests 0.985; no row costs; and in the aligned build against
  the commit before it no interpreted row moves. The four kernels are
  then within 0 to 3 percent of `--compile all` (`sends` 894 against
  872 ms; two runs apart).

## The tier

The second, on b2e9ab4 (code bb11344): core, `failed=0` in 10 328 s
(`~/kajo-scratch/native-tier-compile/part3a/check-2/gates.log`), every
gate rc 0 with `leftover=0`, the weekly gates `native-late`,
`native-memory`, `native-jit` (137 s with `hot`; 101 before) and
`lower-test` (22 of 22) among them, owed by the changed gate script.
The matrices 46 rows each. The first (`check/`, on 595a7e6) is kept as
it stopped.

## The main session's check

Under `~/kajo-scratch/native-tier-compile/verify-3a/rule.txt` (written
2026-12-11 07:08, before the hand-back and before any table of the part
was opened).

- R1, the tier: read line by line; `failed=0` is what the log says. It
  ran one doc commit after the final code commit.
- R2, the dispatch loop: the agent's disassembly diff is dated 11:50,
  after bb11344 (08:51): 411 functions compared, 370 the same,
  `interpret` among them, 41 different, each with a reason the doc
  names (`lookupMiss`, `doesNotUnderstand`, `pollSlow`, `nativeContinue`,
  `nativeSendSlow`, everything that inlines `flushCache`, the
  interpreter's `init` and `destroy`). The brief named three.
- R3: `just model-check` by the main session on b96164d: rc 0, 87 tests in five runs (31, 7, 5, 15 and 29), as the doc says (`verify-3a/r3-model-check.txt`).
- R4: the part's new and changed suites by the main session on b96164d, plain build: rc 0, 80 tests in 5 suites in 79 s (`verify-3a/r4-suites.txt`; the agent's loaded sanitizer run has the same 80). The evidence lines read: `hot calls leafBound=true nativeSends=109512 callRequests=1`; `hot primCalls klassBound=true primCallsTaken=4778 nativePrimCalls=1558`; `hot entry entered=100000` of 100 000 and `hot entry-off entered=0 entryMisses=0`; the two step 0 counts are asserted (`whileRunning`, `deferred`); under `stopEveryPoll` the hot suite took 13 seeds for its one entry at a send and the replacing one 10 for 8.
- R5: the main session's own rows on b96164d (a release `kajo` it built, the agent's images, three launches an arm interleaved, 12:05 to 12:07 with nothing else of Kajo running; `verify-3a/r5/read.txt`). Every row agrees with the agent's median within 2.4 percent, where the rule asked 10: the kernel's 268 tests interpreted 5258 ms (the agent's 5264), `--jit all` 4547 (4548), `--jit hot` 3948 (3989, before the addition), hot with the entry off 4437 (4452), all 268 passed in all twelve launches; wall and CPU of the command 5.31 and 5.18 s interpreted, 4.07 and 4.89 s under `--jit hot`. `st-sends` 1400 ms interpreted and 328 hot (1406, 333), `st-closures` 3200 and 1469 (3204, 1479), `st-ivars` 1809 and 466 (1813, 478), checksums and send counts the interpreter's in every launch. Entries at a send under `--jit hot`: 3.9 to 4.5 million on the kernel's tests, 45 700 on `st-closures`, 31 000 on `st-ivars`, and 0 in every launch with `KAJO_JIT_ENTRY=0`. On `st-sends` they are 0 with the entry on too: its loop is taken over at a budget check and its callees are sent to from native code, so no interpreted send reaches compiled code there, and the row reads the same with the entry off (328 against 330 ms).
- R6, the reading of `Sources/KajoVM/Native/NativeHot.swift` and what
  it touches, at 595a7e6 and then the three later commits: no fault
  found. The tick allocates nothing and takes a lock only to ask;
  `requestLock` is a leaf and its holder never polls, parks or waits,
  so a stop cannot wait for a worker that waits for it; the two callers
  that can get the entry's "pending" answer both call
  `doesNotUnderstand` at once with the same selector; the entry reads
  the method's line again after the activation; the flush is a hint
  whose loss costs a missed entry until the next one; the off side
  makes one test and takes the old path. Small things read, none a
  fault: the "asks once for good" above; the entry compares addresses
  to find the host's frame; a relaxed bump after a releasing store may
  be seen before the line.
- R7, sentences against raw files: the two findings above (`--jit all`
  on `st-sends`, the primitive methods) were in the agent's rows and
  not in its draft; both are in the doc now. The addition's "before"
  binary was f4ea983, not the 595a7e6 its rule named; the commit
  between adds counters only, so the comparison is the addition alone.
- R8, the brief item by item: built, but the A/B bar item (not met,
  first above), the host's-frame condition (not reachable) and "native
  sends above 0 on every kernel that sends" (replaced by native code
  entered, with its reason).
- R9: the by-hand outputs the hand-back leans on (the disassembly diff,
  the loaded sanitizer run of the new suites: 80 tests, 0 reports, 12
  of 12 loops alive) are later than the final code commit.

## Decided by the main session (the owner may reverse each)

1. The part is recorded as built with the A/B bar item not met. The
   next part's first step finds the interpreted cost under a rule
   written first: two builds of the head that differ only in where
   code lies (if they differ by as much as the cost, it is placement
   and the record says so with the control), else the part's commits
   one by one in the aligned build; a cause in code or in where the
   worker's data lies is fixed there.
2. The same step drives the hot suite under `stopEveryPoll` so that a
   run fails less than once in a thousand, by a measured rate, and
   moves the relocation test's wait from a clock to the kernel's
   progress (tests only).
3. The addition stays (its rule kept it).
4. Nothing is built for `--jit all` on `st-sends`: it is the vehicle
   that compiles everything, and `--jit hot` is the mode meant to be
   used.
5. A worker's line is not re-armed now; the two counters stay, and it
   is decided again when a row shows calls past a request whose queue
   is empty.
6. The part after this one, 3b: that first step, then the entry at a
   block's `value` (the brief left it for the next part; a quarter as
   many activations again as the entries at a send on the kernel's
   tests). Inlining (ADR 0016, accepted below) is the part after 3b,
   briefed when 3b is in.
7. The compile thread's QoS raise is not measured on a device: iOS runs
   no code made at run time, and the tier is for development images on
   macOS first (decision 79's answer). Decision 103's "measured on a
   device with the next part" is withdrawn.

## For the owner (not blocking)

Should `--jit hot` become the default for `kajo test` and the
development hosts on the Mac? It is now faster than interpreted in wall
clock and CPU on both test rows. Recommended: not yet; after the
interpreted cost is explained and blocks are entered, with the tools'
scripted session as one more row.

## The owner's answers of 2026-12-11, recorded with it

Both were given in the session while the build agent worked, and were
noted in scratch until this record
(`~/kajo-scratch/inlining/answer-note.md`,
`~/kajo-scratch/ffi/answer-note-libffi.md`).

- **Inlining.** To "Should I build inlining as the draft note
  recommends once the earlier parts are done: yes as recommended, or do
  you want to read it first?" the owner answered: "Yes, as recommended".
  The main session's reading, which the owner may correct: ADR 0016's
  five questions are answered as the draft recommends (frames exist at
  every poll and every call into the VM and not between; the send's own
  lookup is the check for now; inlining first, type records if the
  numbers ask; the first part inlines leaf methods one level deep with
  no blocks; Release inlining from a profile later, as its own part).
  The question put was the short form, and the owner did not say the
  draft had been read. Nothing is built for it yet.
- **Calls into C.** Decision 101 asked which way a call is made, with
  libffi recommended against the letter of the main session's own rule
  (2 ns on one clause). The owner: "Is that 2 ns really significant?"
  The main session: not in practice; libffi is 7 to 8 ns a call slower
  than an own trampoline that places arguments at run time, under 1
  percent at a million calls a second, and the line was the main
  session's own pick. The owner: "libffi". So a call into C is made
  through libffi, built from source. Nothing is built for it yet; the
  interface's first building part is not briefed.

## Not verified

- Why interpreted code is 1 to 3.4 percent slower (above).
- The rate at which the hot suite under `stopEveryPoll` passes its
  ceiling (six runs, an estimate).
- The relocation test in the gate's own layout on the start (alone the
  two commits read the same).
- Why `protocol.evaluate.aSessionsProjectRebuildsTheImageItEdited` read
  262 of 300 s.
- `--jit hot` in an app, in the Mac shell, or on a long session; every
  row is a command-line run of seconds.
- The entry on a device: none runs it.
- ThreadSanitizer sees the Swift side only, as before.

## Files

`~/kajo-scratch/native-tier-compile/part3a/`: the prompt and the resume
message, the rules with their times (`rule/`: the gate's, the thin
tests', the relocation test's, the addition's with its addendum), the
first tier as it stopped (`check/`) and the second (`check-2/`), the
measurement (`measure/run1/` with `read.md`, `measure/blocks/`), the
thin tests' counts (`thin/`), the relocation test's (`reloc/`), the
addition's measurement, its aligned comparison and the two binaries
(`prim/`), the runs (`runs/`: the disassembly diffs `disasm-2` and
`disasm-3`, the hot tests, the random programs, the seeded searches,
`tsan-new/`), the gates by hand (`gates/run1/`), the start against
itself (`ab-control/`), the scripts and the kept images (`build/img`).
`~/kajo-scratch/native-tier-compile/verify-3a/`: the main session's
rule with its time, its reading notes, `r3-model-check.txt`,
`r4-suites.txt`, `r5.sh` with `r5/` and each one's result line.
`~/kajo-scratch/native-tier-compile/record/`: this record and its
script (`104.md`, `record104.py`).
