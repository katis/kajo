# Small faults the Linux module found: a serving `kajo` ends on a signal, the loaded pieces count their loops, the test size reaches the container

Three of the five faults that decision 63 (the headless VM on Linux)
recorded as found and not briefed. The main session named the module to the
owner on 2026-12-02 as work for the night; the owner's reply was "so you
have time". Briefed by the main session on 2026-12-03
(`docs/modules/linux-small-faults.md`, 4bd7e17) and built the same night by
a build agent while the owner was away: 83f3f5b (part 1's probes), 492c7b8
(the fix and the Mac's test), cefea4f (the gate scripts), 8d8a9cb (the
doc). No file under the core directories changed, and none in
`Sources/KajoDev`. No decision of the owner's is changed by it.

Every file named below is under `~/kajo-scratch/linux-small-faults/`
unless it is a repository path.

## Not met and not verified, said first

- **Why the Mac never showed the fault is not established.** A reference
  dropped on purpose stops a source on the Mac as on Linux
  (`part1/probe3-mac.txt`). Yet the Mac's `kajo` of the starting commit
  ends on both signals, in a debug build (the new test) and in a release
  build (the main session's run, below: 6 of 6). The Mac's compiler kept
  the sources alive in both build modes, and nothing promises that it
  does. Only the toolchain first on PATH (swift.org 6.4.2) was run; a
  `kajo` built by Xcode's toolchain was not.
- **On the Mac nothing fails without the fix.** The Mac's test passes on
  the starting commit, so it is a regression test and no evidence of the
  fix. The evidence is the Linux piece.
- **The Mac's test covers the Unix socket only.** `--protocol tcp:<port>`
  listens on every interface and advertises with Bonjour, and no test of
  the suite does that on the gate's machine. A serving `kajo` on TCP on
  the Mac was not sent a signal by anything. The Linux piece runs both.
- **Why the compiler released the sources was read from the fix, not from
  the code it emits.** The evidence is three runs: one changed line takes
  the Linux cases from 0 of 4 to 4 of 4; a reference dropped on purpose
  stops a source on both systems; and a trace build of the unchanged code
  ended in all 4 cases, so a few added lines were enough to keep the
  sources alive. No disassembly was read.
- **The tier ran on cefea4f.** The last commit, 8d8a9cb, changes the
  module's doc only.
- **The weekly run's Linux gate has not run with `stop` or with
  `KAJO_TEST_SIZE=full`.** The first is the run of 2026-12-07. The core
  tier's list with `stop` was read in a dry run and not run.
- **No VM test reads `KAJO_TEST_SIZE`**, so the size that now reaches the
  container changes no result today. The piece prints what it was given.
- **No sanitizer run of the VM tests ended on Linux**, as before
  (decision 63).

## What was wrong

1. `kajo run --protocol` did not end on SIGTERM or SIGINT on Linux. Only
   SIGKILL ended it, so its close never ran and its socket file stayed.
2. The loaded pieces of the Linux gate (`vm-tests-load`, `tsan-load`)
   started twelve busy loops and did not say how many were alive at the
   end.
3. The container did not get the caller's `KAJO_TEST_SIZE`, though a
   comment in `scripts/linux-inside.sh` said it did.

## The cause of the first fault

The brief's starting position was that a signal source never fires on
Linux for a signal whose action is "ignore". Part 1 probed that before
anything was changed, and it is wrong.

| Probe | File | Result |
|---|---|---|
| The fault on 4bd7e17, Unix socket and `tcp:0`, SIGTERM and SIGINT | `part1/kprobe-start.txt` | alive 22 s after the signal in 4 of 4 cases; the socket file left |
| Does a source fire on Linux: the signal ignored, blocked, with a handler, blocked after a thread exists; sent from inside or outside; a Foundation or a pthread thread made first | `part1/probe1-linux.txt`, `probe1b-linux.txt`, `probe1c-linux.txt` | 32 of 32 fired |
| In `kajo`: is the signal caught, pending or blocked | `part1/kprobe-trace2.txt` | caught (libdispatch puts its own handler in place of the ignore), not pending, not blocked in the VM's threads; the handler did not run |
| The unchanged code with `target.run()` inside `withExtendedLifetime(sources)` | `part1/kprobe-minimal.txt` | 4 of 4 ended with status 0 in 2 to 104 ms; the socket file gone |
| The unchanged code with the sources on a serial queue of their own | the same file | 0 of 4 |
| A resumed source whose last reference is dropped, on the Mac and on Linux | `part1/probe3-mac.txt`, `probe3-linux.txt` | kept: fires; dropped: does not fire in 6 s, on both |

The serve command made the two signal sources, resumed them, called
`target.run()` and then wrote `_ = sources`. That last line does not keep
the array alive: the optimizer may end a value's life at its last real
use. In an optimized build the sources were released as soon as they were
resumed, and a source that nobody holds never fires. `target.stop()` and
the close were sound all along.

## What was built

- **The fix**, one line of `Sources/kajo/main.swift`: `target.run()` runs
  inside `withExtendedLifetime(sources)`. The same code runs on both
  systems; nothing is under `#if`. The two `signal(..., SIG_IGN)` lines
  stay.
- **The Linux piece `stop`** (`scripts/linux-inside.sh`): for a Unix
  socket and `tcp:0`, for SIGTERM and SIGINT, it starts a target, reads
  its address and token lines (the token into a variable only), evaluates
  once, sends the signal and waits at most 30 s by the clock. A case
  passes on exit status 0 with the socket file gone. Its line is
  `linux-piece stop rc= s= cases=<n>/4 bound=30s max_ms= <case>:<rc>...`.
  It runs after `kernel-test` in the Swift tier, the core tier and the
  weekly run, and in `scripts/linux.sh`'s default.
- **The Mac's test** (`Tests/KajoCompilerTests/ServeSignalTests.swift`):
  it starts the `kajo` built beside the test bundle on the shared kernel
  image and a Unix socket, opens a session, evaluates once, sends SIGTERM
  or SIGINT with the client connected, and expects status 0 and the socket
  file gone. Its waits print `serve.signal.tokenLine` and
  `serve.signal.exit`.
- **The loops**: a loaded piece counts its loops just before it kills
  them and prints `loops_alive=<n>/12`. Fewer than twelve fails the piece
  with `LOST_LOOPS` in its line. A loop counts as alive while its
  `/proc/<pid>/status` exists and is not a zombie's, because `kill -0`
  succeeds on a zombie. `KAJO_LINUX_DROP_LOOPS=<n>` kills n loops 5 s
  after the shards start: the failure path by hand.
- **The size**: `scripts/linux.sh` passes `KAJO_TEST_SIZE` and
  `KAJO_LINUX_DROP_LOOPS` into each container when the caller set them,
  and nothing else of the environment. The test pieces print
  `test_size=<value|unset>`.
- **The tier tool's test** (`scripts/check-tier-test.sh`, 219 checks, 213
  before): each tier's pieces with `stop`; a stand-in `docker` first on
  PATH that records what each `run` was given; the container script's
  text for the loops line, its failure, the size and the stop piece.

## Numbers

| What | Before | After | File |
|---|---|---|---|
| Linux, release `kajo`, 4 cases (2 transports, 2 signals) ended with status 0 | 0 of 4, each alive 30.0 to 30.1 s after its signal | 4 of 4, at most 2 ms | `part3/stop-start.txt`, `check/linux.txt` |
| Linux, the socket file after the stop | left | gone | the same |
| The Mac, release `kajo`, Unix socket, 3 launches for each signal (the main session; the probe polls every 50 ms) | 6 of 6 ended with status 0, 63 to 68 ms; the socket file gone | 6 of 6, 62 to 72 ms; gone | `verify/result.txt` |
| The Mac's test, debug `kajo`, both signals | status 0, 2 ms | status 0, 2 ms | `work/mac/start-plain-1.txt`, `head-plain-1.txt` |
| `vm-tests-load`: loops alive at the end | not printed | `loops_alive=12/12`, 305 s, 510 tests | `part4/load/linux.txt` |
| The same with 3 loops killed by the switch | read as a loaded run | `rc=1`, `loops_alive=9/12 LOST_LOOPS`, the gate `FAILED` | `part4/drop/linux.txt` |
| `KAJO_TEST_SIZE=full just linux vm-tests` | not passed | `test_size=full`, 328 s, 510 tests | `part4/full/linux.txt` |

The Linux gate's other numbers did not move: 12 kernels, 271 of 271 kernel
tests at `verify=all` with 2152 verifier runs, `findings_skipped=2` in the
VM pieces. The `stop` piece takes about 1 s.

The loaded piece with all twelve loops alive took 305 s and the plain one
328 s. So decision 63's observation (a loaded piece that took no longer
than the plain one) was not a lost load: the loops are there and they do
not slow the piece. Why they do not was not measured.

## The orderly stop

Exit status 0 comes only from the `exit(0)` after `target.close()`. The
close's `server.stop()` removes the socket file, and the file is gone in
every Unix case. A trace build printed, in order, handler ran, stop
returned, run returned, close begins, close returned
(`part1/kprobe-variants.txt`). No case printed a "closed with ... signals
undelivered" line.

## The bar

Met in part: item 2 (the Mac: the Unix socket only, by the new test in a
debug build and by the main session's run in a release build; TCP not
run). Met: item 1 (Linux, both transports,
both signals, failing on the starting commit); 3 (the orderly stop); 4 (the
loops printed, and a lost loop fails); 5 (the size reaches the container
and the comment is true); 6 (no token in a kept file: the main session's
`grep -rn 'kajo: token'` finds the brief, the prompt and three lines of a
probe script that drop it; the stop piece's kept files are empty); 7 (no
core file; the Mac's `kajo` does change, by the fix's line); 8 (the other
Linux numbers); 9 (the tier in one log).

## Starting positions

1. Wrong. A source fires for an ignored signal on Linux. The fault was the
   sources' lifetime.
2. Right that the fix is small and in `main.swift` only. Wrong in its
   candidates (no mask and no handler was needed) and wrong that it is
   Linux's alone.
3. Right, but the Mac's test runs the Unix socket only.
4. Right, with the zombie rule added.
5. Half right. The size reaches the container, but the VM tests print no
   `kajo-test-size` line, so the piece prints what it was given.

## Tests

- The Linux `stop` piece fails on the starting commit (0 of 4) and passes
  on the head (4 of 4). The starting commit's run is also the broken
  variant "the fix removed": its `main.swift` is the head's without the
  fix.
- The Mac's test passes on both commits in a debug build, and a release
  `kajo` of each commit ends on both signals too (`verify/result.txt`,
  under `verify/rule.txt`, written first at 04:53:09 EET). Neither is
  evidence of the fix.
- Broken variants of the scripts, each in a `git clone --local` with the
  edited scripts copied in (`broken/ctt-*.txt`, `scripts/broken-ctt.sh`):
  the loops count left out; the failure removed; the `-e` arguments
  removed; every `KAJO_` variable passed. `check-tier-test` exits 1 for
  each and names the check.
- The new test alone under ThreadSanitizer beside twelve busy loops, 12 of
  12 alive at the end: passed in 41.9 s (`work/mac/tsan-load.txt`).

## Gates

`scripts/check-tier.sh --dry-run origin/master` named the Swift tier with
`check-tier-test` first. `just check origin/master` on cefea4f:
`check/gates.log`, last line `2026-12-03 04:50:07 cefea4f check-tier done
swift failed=0 3680s`. Every line names cefea4f; every gate `rc=0
leftover=0`. The toolchain is swift.org 6.4.2, first on PATH (`env.txt`).

| Gate | Here | The last Swift tier (4f162f6, the Delay row) |
|---|--:|--:|
| check-tier-test | 31 s | 31 s |
| clean-build | 20 s | 20 s |
| swift-test | 315 s | 315 s |
| tsan-load | 2681 s | 2821 s (2591 to 2821 s in three runs of that code) |
| kernel-test | 131 s | 132 s |
| linux | 97 s | 149 s (its build was not warm) |
| apps | 131 s | 129 s |
| new-check | 274 s | 276 s |

The last tier also ran `matrix-mac`; this one did not owe it. Tests: 506
in 7 suites, 180 in 35 (179 in 34 before), 39 in 6, 3 and 2, each in the
plain gate and in the loaded sanitizer gate; 0 ThreadSanitizer reports.

The new test's cost: Swift Testing reports 54.9 s in the plain gate and
437.4 s in the loaded sanitizer gate, which include its wait for a thread
of the pool. Its own waits there were 8.7 s to the token line and 2.2 s to
the exit.

The margins table (`check/margins.md`) has no THIN and no PAST row. The
project test's evaluate, which read 251 s of 300 once in the Delay row's
tier (decision 68), read 129 s here: the third reading of three since then
inside its history (133 and 144 s were the first two).

## Corrections to the hand-back

- "The Mac's code generation happened to keep the sources alive." What was
  compared was a release build on Linux with a debug build on the Mac:
  the gate's Linux `kajo` is a release build and the Mac's test starts
  the debug `kajo` beside its bundle. The main session built the release
  `kajo` of both commits on the Mac and sent each both signals, three
  launches each, under a rule written first: 6 of 6 on 4bd7e17 and 6 of 6
  on the head. So the sentence holds for both build modes of PATH's
  toolchain. It is an observation; no reason for it was found.
- The trace build was quoted for the order of the stop (handler, stop,
  run, close). The same file shows more: the unchanged code, with only
  the trace's lines added, ended in 4 of 4 cases
  (`part1/kprobe-variants.txt`, variant `orig`). The fault depended on
  the code the compiler emitted.

## Found, and not this module's

- `AGENTS.md` named a `Tests/KajoVMTests/TestSize.swift`. The file does
  not exist and never did; only `Tests/KajoCompilerTests/TestSize.swift`
  does. The sentence is corrected with this record.
- `docs/modules/linux.md` lists the Linux pieces without `stop`. It is the
  Linux module's doc as built; this record and `AGENTS.md` say what
  changed.
- The Mac's test reads the target's standard error only after the target
  ends. A target that wrote more than a pipe holds would block there. In
  the gates it wrote 0 to 3 lines.
- The kernel image's hash differs from run to run on Linux (2ce95a67,
  59109b98, e3bd1452 in three runs): decision 63's stale bytes, still not
  briefed.
- `main.turnOverrunCpu` read 0.091 of 0.2 ms in the plain gate (0.058
  before). A main turn's overrun is a known item (decision 56).

## The open questions, as built

The agent built the recommended option of each, and the owner may reverse
each.

1. One mechanism for both systems, or a Linux half? One line, the same on
   both systems.
2. Does a loaded Linux piece with fewer than twelve loops alive fail? Yes.
3. Is the stop check a piece of the Swift tier's Linux gate? Yes, and of
   the core tier's and the weekly run's.

Decided by the agent without a question, reversible:
`KAJO_LINUX_DROP_LOOPS` is a committed switch of a gate script and not a
hand-run copy. The main session kept it: it is the only way to run the
failure path without an edit of the script, as `KAJO_ARC_PLANT` is for
`just arc-check` (decision 65).

## Open questions

1. Is a serving `kajo` on TCP on the Mac sent a signal by a test? It
   needs a way to serve TCP on the loopback interface only and without
   Bonjour, a change in `Sources/KajoDev` (the Swift tier). Recommended:
   not now. The stop is the same code for both transports, and the Linux
   piece runs TCP in every tier.
2. The two faults of decision 63's five that this module left: the
   kernel image's stale bytes of dead objects (the snapshot writer, a
   core file) and the 36 warnings of `KajoVM` on Linux. Neither is
   briefed. Recommended: the stale bytes as a small core module when a
   core-tier run is next owed for another reason; the warnings with it.

## The owner's answer, 2026-12-03

The main session listed six questions of the night in its report of
2026-12-03 and asked whether it takes the recommended option on each. The
owner: "Yes, as recommended".

1. No test sends a signal to a `kajo` that serves TCP on the Mac for now.
   The Linux piece runs TCP in every tier.

Question 2 (the kernel image's stale bytes and the 36 warnings) was not
among the six and stays open.
