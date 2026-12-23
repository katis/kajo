# 134. Calling C, part 4e: a loop of short C calls gives way

2026-12-23. Module: `docs/modules/ffi-call-slices.md` (the brief, "As built"
and "The main session's check"). Built by a build agent from 7dd1b154
(commits b7f9aad4, 4cca1706, b61f0174, 04f7e910, 5dae8c8b, 9e57753a,
efbd61f4, 6f5adb9a, 3784c358, the last product code; 53f8c7fd and 60391fb1,
tests only; c6fb8bf9, the doc), verified by the main session with a reading,
the tier's logs, rows of its own on fresh builds of both commits, the model
with configurations of its own, an instruction count and a disassembly diff
of its own while the owner was away.

Decision 133 found that beside a Process that loops over short C calls
everything else that needs the same worker waits: twenty 10 ms Delays took
3.2 s beside one such Process and 6.3 s beside two. This part makes the
waiting work run. It also clears five small things part 4d left.

## What was built

**W: waited work gets a runner.** The watcher thread already looks every
half millisecond while a runner is in C and work waits. It gave a runner
only for a call it saw at two looks, and calls back to back are never seen
twice. It now also counts, since work began to wait, the looks at which
every runner that holds a run slot was away in C; at a slice's worth of
them (the slice over half a millisecond: 10) it does what it does for a
call seen twice: it signals an idle runner, or starts a spare. The looping
Process keeps its worker and its calls. No word, ordering, wait or wake
changed; the count is a local of the watcher. Counter: `watcherWaited`.
Broken variant: `watcherIgnoresWaitedWork`, the start's watcher.

Three other candidates were bounded with cheating builds under the rule
written first (`~/kajo-scratch/ffi/part4e/rule.txt`) and read no: a clock
read after every call (the ceiling: 34 to 36 instructions a call more), 64
polls charged a call (22 to 27 more), and the slice ended at the worker's
way back (free for a call, but the loopers then share a worker at half
their rate and the storm row still took 7.5 s). W was the only one to read
yes on every clause.

**Step 0.**
- a. The readings test waits for its readings, bounded by the call's
  progress (the old form failed 1 run of 10 beside twelve loops, the new 0
  of 10).
- b. An image saved inside a serving `kajo` serves again. Cause: the
  protocol Process was saved waiting on a Semaphore registered with the old
  host, and `DevProtocol start` answered true in the new image because that
  Process existed, so the new host's requests signalled nothing. Fix, in
  the kernel: `DevProtocol` joins the resume list and registers the same
  Semaphore with the new host; with no transport it ends the Process.
- c. A save made inside `ProcessorScheduler onMainDo:`'s block is tested:
  after the restart the Process goes on inside the block on worker 0 and is
  "any" after it.
- d. A termination at every poll of the helper (79 polls): no fault found,
  nothing fixed.
- e. A close no longer waits without a bound for a main worker held inside
  a turn and not in C: it gives up at its bound, names "(the main worker's
  turn)" and keeps the VM. Broken variant: `mainTurnUnbounded`.

A serving `kajo` that called C prints `kajo: foreign foreignCalls=
sparesStarted= ... watcherWaited= preemptions=` before its end line.

## What is not met, first

- **The core tier read `failed=1`** (`check-tier done core failed=1 14822s`
  on 53f8c7fd) and was not run again whole. The one failure was the part's
  own test of the broken variant in `swift-test-load`: beside twelve busy
  loops calls of 100 µs last half a millisecond often enough that the
  start's own rule acted in all eight rounds, so every round was void. The
  test is by hand now (`KAJO_SLICE_BROKEN=1`, 60391fb1, tests only) and the
  gate ran again alone on 60391fb1: rc 0 in 915 s. Every other gate read
  `rc=0` with `leftover=0`; `tsan-load` 6462 s with no sanitizer report; no
  margin THIN or PAST. The lesson "a follow-up's new suites, broken cases
  included, are counted beside twelve loops before its first tier" was a
  lesson already.
- **The fix lasts while spare threads last.** A spare W starts stays for
  the VM's life, and there are 8. The main session's row on the head:
  twenty 10 ms Delays beside 8 looping Processes take 0.28 s, beside 10
  1.2 s, beside 12 1.7 s, beside 16 3.1 s (a serving target has one
  background worker by default; with 8 spares, nine runner threads). Past
  the threads the waiting work waits for a budget check again, as on the
  start. The agent's rows stop at eight
  loopers on eight workers and did not show this.
- **W was built twice.** The first form (efbd61f4) counted looks in a row;
  under the loaded sanitizer a loop's own Kajo code broke the row so often
  that two loopers made 712 and 1778 calls between helper rounds. The form
  kept (3784c358) counts the looks since work began to wait. Its count is
  set back only by a look that finds no work waiting, so in a program in
  which some work is ready at every look, ten looks that find every runner
  in C start a spare however far apart they are. The main session's mixed
  row (six Processes on the default workers, each a 100 µs call and then
  3000 loop iterations): W acted 5 times in 8 s and started 2 spares, with
  92 over-cap leaves; the six Processes' counts are level with the start's
  (about 3 percent more). The watcher is awake through such a row (10 707
  looks, one every half millisecond), which is older than the part.
- **The slice tests assert less than the brief asked.** At most a quarter
  of the wake-ups may come after half of `pollEvery` calls (a quarter of
  the helper rounds after `pollEvery`), not none: under the loaded
  sanitizer and the hot JIT two rounds of 24 took 1540 and 1047 calls.
- **The broken variant's test is in no gate.** What holds W in the gates
  is the forcing tests, which read exactly 1024 and 2048 calls a wake-up
  on the start and fail there.
- **The brief's numbers were wrong.** It said two polls a call and a
  budget check every 0.15 s; forced, a call is 2.9 polls and a check comes
  every 54 ms, and a wake-up waits about three checks (158 ms) because the
  first check of a fresh slice never preempts. The agent measured this
  after the candidates' rows, not before.
- **The brief's choice was not what got built.** The brief had a looping
  caller give up its worker at its slice's end. W leaves the looper where
  it is and gives the waiting work another thread; the candidate that does
  what the brief said (D) read no.
- **Two new test switches moved `ForeignState`'s fields by 8 bytes.**
  `ForeignTestSwitches` sits inline in it; 40 functions of `ForeignCall.o`
  load the fields after it 8 bytes further on, the call's own closure
  among them. The instructions of a call are the start's. The lesson "a
  settings struct the hot path reads through does not grow" was a lesson
  already, twice.
- **Step 0b leaves a gap, read and not tested.** A request Process that
  was running when the image was saved goes on in the resumed image and
  may reply to a connection number the new host gave to another client.
- **Step 0e is for the main worker only.** A background worker held in a
  host callback is still joined with no bound.
- **Step 0d adds 260 to 290 s** to the serialized `ExitTerminationTests`
  under the loaded sanitizer and found nothing.
- **The tier's A/B reads `st-closures` 1.018 and `storeheavy` 0.936** at
  one worker at equal instructions, the main loop at 0 mod 64 on both
  sides and `interpret` identical. `storeheavy` read 1.071 in decision
  133's A/B: it follows the layout back.

## The rule's clauses on the final code

The agent's rows on 53f8c7fd (`build/part4/rows-final.txt`, seven rounds):
a call's instructions -0.3 to +0.9 interpreted and about 10 fewer hot
inside a hot spread of 11 to 12; twenty Delays beside one and two loopers
228 to 248 ms against 276 to 278 alone (the start 3157 and 6316); the
lowest looper 6282 to 6528 calls a second against a bound of 4548; the
storm 23 to 25 ms (the start 52 884); a stop's time to safepoint 75 µs
against a bound of 103; an idle target 0.00 wake-ups a second and one
looper alone no look and no spare; `interpret` identical. Every clause
yes. One row of twelve in R3 read 1.058, and 0.96 to 0.98 in a second
layout.

## The main session's check

Under `~/kajo-scratch/ffi/part4e/verify/rule.txt`, on fresh clones of
7dd1b154 and 53f8c7fd built release and release with `-enable-testing`.

- The scope: one file outside the rule's letter, `Sources/KajoVM/
  Headless.swift` (two lines: the run line's `watcherWaited`). No field
  added to `VMConfig`, `VMState`, `Worker`, `WorkerShared` or
  `VMTestSwitches`; one counter added; `ForeignTestSwitches` grew, as the
  hand-back's first lines say.
- W read in `watcherLoop` beside the agent's table of the watcher's
  sleeps and wakes and of every way back from C: no state, wait or wake
  added; a look in a stop does not count; with no slice (`sliceNs` 0) the
  rule is off. No fault found.
- The ticker, release `kajo`, a serving target (ms; start, head):

  | twenty 10 ms Delays beside | start | head |
  |---|---|---|
  | nothing | 284 | 269 |
  | one looper of `usleep(100)` | 3150 | 248 |
  | two loopers | 6317, 6314 | 237, 220 |
  | two loopers, `--jit all` | 6311 | 244 |
  | two loopers, eight workers | 212 | 228 |

  With 200 Delays: 2747, 31 596 and 63 165 ms on the start, 2732, 2439 and
  2244 on the head. One looper makes 6480 calls a second on both. Two
  loopers share the one background worker on the start (3240 calls a
  second each) and have a thread each on the head (6450 to 6490). On the
  head every act of the watcher was W's
  (`watcherWaited` equal to `watcherActs`: 6 and 4), 2 spares each launch.
- The part 4d program whole on the head, interpreted, under `--jit all`
  (1056 methods lowered, 289 445 entries into compiled code) and with
  `--verify-level all`: every row right; the storm of 40 000 helper rounds
  beside two callers 206 and 254 ms, 8000 rounds with every verifier
  119 ms, wrong 0; 300 terminations each, every Process ended; SIGTERM
  with the main worker in C ends in 12 s. On the start the same storm did
  not answer in 400 s, 2000 rounds took 52.9 s and 8000 with every
  verifier 211 s.
- The model: `just model-check` in the tier (rc 0); the run slots' model
  with configurations of the main session's own: two runners each two
  calls back to back hold claim 1 with witnesses, under store buffers and
  sequential consistency; W at four looks of four has witnesses and at
  five of four none; under sequential consistency the two logic rules off
  (`runnerLoads`, `watcherRechecks`) find claim 1 and the two ordering
  rules off find nothing, as they should.
- A `labs` call's instructions, three launches an arm rotated: -0.03
  interpreted (the start's own launches span 0.4), -2.3 hot (the launches
  span 1 to 6).
- The saved image: on the start the image served again gives no reply to
  `session.open` in 20 s, for a save by an "any" Process and by a
  main-affine one; on the head both answer and show the save's Process
  resumed.
- The disassembly diff, 16 objects: 3493 functions, 3444 the same,
  `interpret` among them. Of the 49 that differ, 44 differ only in an
  offset, an immediate or a label (38 of `ForeignCall.o`, `VM.isQuiescent`,
  `VM.counters` for one more counter, `VMLife`'s two initializers, two by
  label names). The other five: `watcherLoop` (the rule),
  `VM.mainWorkerLeft` (step 0e), and `ForeignState.init`, `VM.init` and a
  default argument of `RunSlots.init`, which copy the larger switches.
  Unpaired: the two switches' initializers and `VM.mainTurnName`.
- Read, not repeated: the agent's rule rows, its forcing tests' runs on
  the start (1024 and 2048 calls a wake-up), each broken variant's failing
  run, and its by-hand gates, seven of which ran on W's first form (the
  tier ran each again on 53f8c7fd).

In the main session's own run two things went wrong and were run again:
the start's storm of 40 000 rounds never answered, so the rows after it in
those two launches ran beside it; and the `--jit all` launch that ended
with its main worker in C printed no compiler counters, so compiled code
was shown by a second launch.

## Decided by the main session (the owner may reverse each)

- Recorded and pushed with the tier as it read.
- W stays in the form built.
- The spares' cap stays 8. The lever for more loopers than threads is the
  slice ended at the worker's way back (candidate D, which costs a call
  nothing), used only when the spares are used up; it is not built now and
  is read first on a row with more loopers than threads.
- Step 0 of the next core module: `ForeignTestSwitches` goes behind a
  reference or last in `ForeignState`, so that a new switch moves nothing;
  and a resumed image ends the request Processes it was saved with.
- Next is apps calling C, whose brief waits for the owner's three answers.

## Not verified

W on a device or in an app; Linux under the sanitizer (the plain and
loaded Linux pieces passed in the tier); `ServedSaveTests` and the
additions to `ExitTerminationTests` and `ForeignMainWorkerTests` line by
line; the cause of the Linux build's 39 warnings against the 36 recorded;
the start's row beside more than two loopers.
