# Small faults the Linux module found

## Status

Brief, 2026-12-03. Three of the faults that decision 63 (the headless VM on
Linux) recorded as found and not briefed. The main session named this
module to the owner on 2026-12-02 as work for the night ("the small faults
that the Linux work found"); the owner's reply was "so you have time". No
decision of the owner's is changed by it.

## What it is

Three faults, none under the core directories:

1. `kajo run --protocol` does not end on SIGTERM or SIGINT on Linux. It
   ends only on SIGKILL, so nothing there can stop a serving target in an
   orderly way: its close never runs.
2. The loaded pieces of the Linux gate (`vm-tests-load`, `tsan-load`) start
   twelve busy loops and do not say how many were alive at the end. A
   loaded run that lost its load reads as a loaded run.
3. The container does not get the caller's `KAJO_TEST_SIZE`. The comment in
   `scripts/linux-inside.sh` says it does, so the weekly run's
   `KAJO_TEST_SIZE=full` never reaches the Linux tests.

## What is known

Check these before building on them.

- The serve command is `serveTarget` in `Sources/kajo/main.swift` (near
  line 367). After it prints its address and its token it calls
  `signal(SIGINT, SIG_IGN)` and `signal(SIGTERM, SIG_IGN)`, makes a
  `DispatchSource` signal source for each on the global queue whose handler
  calls `target.stop()`, and then `target.run()`; after that
  `target.close()` and `exit(0)`. The Mac runs the same lines.
- `~/kajo-scratch/linux/part3/finding-sigterm.txt` and `devprobe.txt`: in
  the `swift:6.4.2` container a target answered an evaluate, then stayed
  alive 20 s after SIGTERM and 20 s after SIGINT; only SIGKILL ended it.
  On the Mac the same command ended after SIGTERM. Whether the signal
  source does not fire or `target.stop()` does not return was not
  established.
- No test under `Tests/` sends a signal to a serving `kajo` on either
  system (`grep -rn SIGTERM Tests` finds nothing).
- `KajoCompilerTests` is not built on Linux (`Package.swift`). What runs
  there is the gate's pieces, `scripts/linux-inside.sh` in a container of
  `scripts/linux.sh`: `build`, `golden`, `kernel-test`, `vm-tests`,
  `vm-tests-load`, `tsan`, `tsan-load`. The Swift tier runs the first
  three (`GL_LINUX_PIECES` in `scripts/check-tier.sh`), the core tier and
  the weekly run the first five.
- The loops: `scripts/linux-inside.sh` near line 81 starts twelve
  `timeout 10800 yes > /dev/null &` and kills them after the shards end.
  Decision 63's hand-back found a loaded piece that took no longer than
  the plain one and printed nothing of its loops; the same line run alone
  had 12 of 12 alive.
- The environment: `scripts/linux.sh` near line 63 runs `docker run` with
  no `-e`. `scripts/linux-inside.sh` near line 71 says "KAJO_TEST_SIZE as
  the caller left it". No VM test is sized outside the sanitizer today, so
  the fault changes no result today.
- The target prints `kajo: token <token>` on its standard output. A token
  is never printed into a kept file, a log quote, a doc or a commit
  (`docs/PROCESS.md`); the first Linux probe dropped that line before
  anything was kept.
- A change to `scripts/linux.sh` or `scripts/linux-inside.sh` owes
  `check-tier-test` and no gate of its own (`script_owes`); the `linux`
  gate is in every Swift tier with its three pieces.

## Starting positions

To be probed in part 1. Say where one was wrong.

1. The signal source never fires on Linux. There libdispatch reads signals
   through a signal descriptor, and the kernel discards a signal whose
   action is "ignore" before any reader sees it; on Darwin the kernel
   event filter sees an ignored signal. If so, `target.stop()` is sound
   and the fault is the two `signal(..., SIG_IGN)` lines.
2. The fix is small and is in `main.swift` only. Candidates: on Linux,
   leave the signals' action as it is and block them in every thread
   before the target starts its threads; or install a handler that does
   nothing; or one mechanism for both systems (a handler that writes one
   byte to a pipe, and a thread that reads it and calls `target.stop()`).
   The order matters: `DevTarget` has started the VM's threads before
   these lines run, and a signal mask set afterwards does not reach them.
3. A check of the stop belongs in the Linux gate as a short piece of its
   own (start the target, wait for its address line, make one request or
   none, send the signal, wait a bounded time for exit status 0), run for
   SIGTERM and for SIGINT, on a Unix socket and on `tcp:0`, and it is in
   the Swift tier's pieces. On the Mac the same check is a Swift test that
   starts the built `kajo` (`KernelImageTests.swift` and
   `ReviewFixesPart2Tests.swift` already start processes).
4. A loaded piece counts its loops just before it kills them and prints
   `loops_alive=<n>/12` in its end line; fewer than twelve fails the
   piece, because the run was not the run its name says.
5. `docker run -e KAJO_TEST_SIZE` when the caller has it set, and the
   piece's end line carries the size the tests printed
   (`kajo-test-size size=`).

## Parts

1. **Probe; decide nothing before it.** In a container (through a script
   under the scratch directory that follows `docs/PROCESS.md`'s Docker
   rules), a probe of twenty or thirty lines for each question: does a
   signal source fire for an ignored signal; for a blocked one; for one
   with a handler; and, in `kajo` itself with one line of trace, does the
   handler run and does `target.stop()` return. Write down which starting
   position held. The token line is dropped before any output is kept.
2. **The fix** in `Sources/kajo/main.swift` (and `Sources/kajo/Linux.swift`
   if a Linux half is needed). The close must run: exit status 0, the
   "closed with ... signals undelivered" line only when it applies, the
   Unix socket's file gone if the Mac removes it.
3. **The checks**: the Linux piece and the Mac test of starting position 3,
   or what part 1 showed is better. A wait in a test prints through
   `printMargin`.
4. **The loops and the size** in the two Linux scripts, with their checks
   in `scripts/check-tier-test.sh` where a check can be made without
   Docker (the script's text, a stand-in), and by hand where it cannot:
   `just linux vm-tests-load` once on the final code commit, its line with
   12 of 12; a run with the loops killed by hand part way, its line and
   its failure; `KAJO_TEST_SIZE=full just linux vm-tests` once, its line.
5. **The doc**: "As built" at the end of this file, every number with its
   file.

## Tests

- The Linux stop check fails on the starting commit: run it against a
  build of the starting commit (a `git archive` copy in the scratch
  directory, its own build directory) and keep the output.
- The Mac test passes on the starting commit; say so. It is a regression
  test there.
- Broken variants, by hand from a copy, never committed: the fix removed
  (the Linux check fails); the loops line with the count left out or the
  failure removed (the check of part 4 fails).
- A changed gate script is run once on its own before the tier, and
  `scripts/check-tier-test.sh` with it. A new Swift test file runs once
  under ThreadSanitizer beside twelve busy loops before the tier.

## The bar

1. On Linux a serving `kajo` (Unix socket and TCP) ends with exit status 0
   within the check's bound after SIGTERM and after SIGINT, each shown on
   the final code commit and shown failing on the starting commit.
2. On the Mac the same holds on both commits, by the new test.
3. The stop is the orderly one: say what shows that `target.close()` ran.
4. A loaded Linux piece prints its loops alive, and a piece that lost a
   loop fails with a line that says so; both shown by a run.
5. `KAJO_TEST_SIZE` reaches the container and the piece's line shows it;
   the comment in `scripts/linux-inside.sh` is true.
6. No token is in any kept file: `grep -rn 'kajo: token' ~/kajo-scratch/linux-small-faults`
   finds nothing but lines of scripts that drop it.
7. No file under the core directories changes. If `kajo`'s code for the
   Mac changes, say so and say what the Mac's test saw before and after;
   if it does not, show it (the `kajo` binary's code section compared
   between the two commits, or the diff confined to `#if canImport(Glibc)`).
8. The Linux gate's other numbers do not move: 12 kernels, 271 of 271
   kernel tests at `verify=all`, `findings_skipped=2` in the VM pieces.
9. The tier's gates pass on the final code commit in one log
   (`check-tier-test` first), with no container of the gate left alive.

## Rules of the house that bind here

From `AGENTS.md`; read each in full there.

- A call that is there to wake a blocked thread is probed for whether it
  wakes it.
- A wait is checked for who can make its condition true.
- A constant wait is found by a trace, not by its suspects.
- An answer measured on one system is that system's answer.
- A secret's rule covers the whole path, including the convenient one.
- A gate's kill is checked by pid for the test process; a process is found
  again by something it carries.
- A loaded run that takes no longer than the plain one is checked for its
  load.
- A changed gate script is run once on its own before the gate run; a test
  of a script is shown to fail in a scratch clone.
- A new file is read by every rule test of its directory.
- A wait loop on `pgrep -f <name>` whose own command line holds the name
  waits for itself.
- The toolchains differ on which calls are unsafe: a line that adds a
  Darwin or Glibc call under strict memory safety is typechecked on both
  systems before the long run.

## Not in this module

- The kernel image's stale bytes of dead objects (the snapshot writer is
  in the core).
- The 36 warnings of `KajoVM` on Linux.
- The Linux findings (a main turn's overrun, the native cache test under
  load) and the sanitizer there.
- The Mac's loaded gates' loops (`scripts/gates-lib.sh`).
- Any change to what the Linux gate's other pieces run.

## Deliverables

- The code, the scripts and the tests above, committed as the work goes;
  part 1's probe results in the doc before the fix is written.
- This file's "As built": part 1's answers, the bar item by item with the
  ones not met first, each starting position right or wrong, deviations,
  not done, found and not this module's, the open questions with what was
  built.
- `~/kajo-scratch/linux-small-faults/`: the probes and their outputs, the
  by-hand runs, the tier's `check/`.

## Open questions

Build the recommended option; bring the decisions back.

1. One mechanism for both systems, or a Linux half? Recommended: what part
   1 shows is smallest and leaves the Mac's working path as it is; if the
   Mac's code changes, the Mac's test is the evidence.
2. Does a loaded Linux piece with fewer than twelve loops alive fail?
   Recommended: yes.
3. Is the stop check a piece of the Swift tier's Linux gate (a few seconds
   more)? Recommended: yes; a check that runs only weekly would have let
   this fault stand a week.

## As built

Written as the work went, by the build agent (Opus 5.5), on 4bd7e17 and
after. Every file named below is under `~/kajo-scratch/linux-small-faults/`
unless it is a repository path. The toolchain on PATH is swiftly's
swift.org 6.4.2, `clang` the same toolchain's (`env.txt`); the container
is `swift:6.4.2` (image a8c602b8b0a5) in the mini's Docker 29.8.2.

### Part 1: the probes (before any fix)

Containers through `scripts/lx.sh` (named `kajo-linux-lsf-*`, `--rm
--network none`, under `gtimeout`, the tree read-only at `/src`, a build
directory of the scratch at `/build`). The starting commit's `kajo` was
built from a `git archive` of 4bd7e17 (`work/start-src`, built into
`work/lx-start`, `part1/start-build.txt`).

1. **The fault reproduces** on the starting commit
   (`part1/kprobe-start.txt`, script `work/kprobe.sh`): a target on a Unix
   socket and on `tcp:0` answers an evaluate (`7`), then is alive 22 s
   after SIGTERM and 22 s after SIGINT, each of the four cases, and the
   socket file is left; SIGKILL ends it.
2. **A signal source fires for an ignored signal on Linux**
   (`part1/probe1-linux.txt`, `probe1b-linux.txt`, `probe1c-linux.txt`;
   `work/probe/sigprobe.swift`): with the action ignore, blocked, a
   handler that does nothing, or blocked after a thread exists; with a
   Foundation thread or a `pthread_create` thread made before the source;
   the signal sent by the process itself or by another process: 32 of 32
   fired. Starting position 1 is wrong.
3. **In `kajo` the handler never runs** (`part1/kprobe-trace2.txt`, a
   trace build of `work/trace-src`): no `handler ran` line in any case,
   while a second SIGTERM source made later on a serial queue fired and a
   global-queue block ran. `/proc/<pid>/status` after the signal: SIGINT
   and SIGTERM caught (`SigCgt 00000001000044fa`, libdispatch's own
   handler in place of the ignore), not pending, not blocked in the VM's
   threads (`SigBlk 0`), blocked in libdispatch's workers. The signal
   reaches the process; nothing listens for it.
4. **The cause is the sources' lifetime** (`part1/kprobe-minimal.txt`,
   the two one-line variants in `work/variants/`): the starting code with
   `target.run()` inside `withExtendedLifetime(sources)` (and the `_ =
   sources` line gone) ends on all four cases with status 0 in 2 to 104
   ms, the handler and the close both run (`part1/kprobe-variants.txt`'s
   trace: `handler ran`, `stop returned`, `run returned`, `close begins`,
   `close returned`) and the socket file is removed; the starting code
   with the sources on a serial queue of their own instead of the global
   queue still fails all four. `_ = sources` after `run()` does not keep
   the array alive in an optimized build: the optimizer may end a
   value's lifetime at its last real use, and the sources are released
   as soon as they are resumed.
5. **A resumed source whose last reference is dropped never fires, on
   both systems** (`part1/probe3-mac.txt`, `part1/probe3-linux.txt`;
   `work/probe/dropprobe.swift`): kept, it fires; dropped, it does not
   in 6 s, on Darwin and on Linux alike. That the Mac's `kajo` ends on
   SIGTERM is the Mac's code generation keeping the array alive, not a
   guarantee; the same line is a latent fault there.

So `target.stop()` is sound (it returns, `run` returns, the close runs).
The fault is one line, the same on both systems; the fix is
`withExtendedLifetime`, which changes the Mac's code too (open question
1: the smallest fix, and the Mac's test is the evidence).
