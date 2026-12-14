# 116. Inlined sends, part 1b: the candidates and the code

2026-12-14. Built by a build agent from 493e0e5 (the brief:
`docs/modules/inlined-sends.md`, "Part 1b: the candidates and the code"
and "Part 1b as revised after part 1a"; as built and the main session's
check in the same file). Verified by the main session while the owner
was away, under a rule written before the agent started
(`~/kajo-scratch/inlining/v1/part1b/verify/rule.txt`). The final code
commit is 575d635; the core tier ran on f979e58, whose later commits
change one doc file. Compiled code can now run a small callee's body
inside its caller, with no frame, behind the send's own lookup. It is
off by default (`KAJO_JIT_INLINE=1` turns it on).

## What is not met, said first

- **The default stays off.** The rule written first
  (`~/kajo-scratch/inlining/v1/rule.txt`, sha256 440eb950...d079,
  unchanged) reads NO on the final code: no gain. With inlining on the
  kernel's 268 tests take 0.990 of the wall clock and 1.009 of the CPU
  of inlining off, both inside the bound of 1.5 percent; the
  development tests 1.000 and 1.027. The micro kernel that does nothing
  but send to a getter, a setter and a constant method (reported, in no
  clause) reads 0.583. The main session's own reader gives the same
  reading on every clause, and its eight launches fall in the agent's
  ranges.
- **Why it buys nothing there, as far as the numbers say** (the main
  session's arithmetic, not a measurement of its own): inlined sends are
  13.9 of the kernel tests' 61.7 million native sends, 22 percent, and
  an inlined send saves about 3.7 ns (the micro kernel: 50 ms over 13.4
  million), because a native send to a leaf method already costs at most
  about 8 ns (0.12 s for 15 million sends, the loop and the launch
  included). That is 51 ms of a 4 s run. The mechanism works; the call it
  removes was already cheap.
- **Clause C of the rule failed on differences of one and three clock
  steps.** Three of the rule's rows run 0.4 to 0.75 s and their times
  are read at 10 ms: the development tests' CPU against the start reads
  0.77 against 0.74 s (1.041, bound 1.033), and `st-ivars`, where
  nothing is inlined, 0.52 against 0.51 s of wall clock (1.020, bound
  1.015). The rule is the main session's. The gain clause reads NO
  whatever clause C reads, so the verdict does not rest on it.
- **The tier read `failed=1`** (f979e58, 11 289 s; `tsan-load`):
  `AppServingTests.aDevelopmentBuildServesAtLaunchWithItsStoresToken`,
  no reply to `evaluate` in 60 s. It is the test the weekly run of the
  same morning failed on the starting code, and the fourth request with
  no reply from a serving target in four modules. Counted under a rule
  written first: its suite alone under the sanitizer beside twelve
  loops, 0 of 3 on the head and 0 of 3 on the start (one of the six
  runs had 11 of 12 loops alive). Not reproduced, not shown to be the
  part's, and the tier was not run again. For the first time the line
  says where the target stood: the request's Process was ready at
  `View>>set:to:`, a call that must run on the main thread, and no main
  turn ran it for 60 s while the event loop's Process waited.
- **The first tier was stopped by the agent with three gates failed**,
  each the part's own, each fixed in 575d635: seven `unsafe` markers
  that Xcode's and the iOS SDK's compilers ask for and PATH's does not
  (`ios-check`, `apps`); the inlining suites shared a keyed tally with
  the hot suites (`soak`); no inlined send ran in 300 seeds where every
  allocation collects (`tsan-load`).
- **The rule ran twice.** The first run was on code that refused every
  callee the Smalltalk compiler makes (the source map's flag counted as
  a refusing flag); the agent found it by reading the refusals' counts,
  fixed it with a test, and ran again with the reader, the arms and the
  rows unchanged. Both runs read NO.
- **With inlining on a launch's memory is 8 to 10 MB larger** (267
  against 259 MB on the kernel's tests, 80.6 against 70.6 MB on the
  development tests) for 0.09 to 0.29 MB more code. In no clause; cause
  not established (the main session's reading of the agent's rows and
  of its own launches).
- **Deviations from the brief:** every way out of an inlined body
  continues the callee's frame at the instruction not taken, so a
  store's slow half redoes the whole store in the VM (the brief had the
  plain store's call after the frame is written); the death pass still
  walks group by group and the new index serves forwards only (the walk
  read 3 to 7 microseconds, the index's 16 to 34); the republication
  rule also covers a group unbound by the test seam.
- **`kajo aot`'s objects are not byte for byte the start's.** A
  method's hash covers the interface version, now 5. Built with the
  start's version in the hash (a scratch build), each configuration's
  object differs in 17 bytes: the version byte and the layout hash.
- **Two broken variants are by hand, and one shows nothing:** no frame
  written traps (signal 5); no room check answered right 3000 calls
  deep, because the stack's guard and the frame's reserve absorbed it,
  so the room check is argued, not shown.
- **No inlined body runs where every send's poll is due**
  (`preemptEveryPoll`, `stopEveryPoll`): the due poll takes the plain
  send before the probe. The random suites assert only answers there.
- **Not run:** a device; a tier with inlining on; the inlined sites'
  disassembly is of the lowering's unit-test facts, not of code from a
  running VM.
- A public static hook was added to the protocol client
  (`ProtocolClient.setNoReplyContext`) for the tests' failure line.
- The doc says `lower-test` reads 28 in one place; it reads 29.

## What was built

Step 0, each item a commit with a test that fails on the start:

1. **The rule at the other wrappers** (decision 115's finding). The
   model first: a wrapper that goes on inline as `nativeContinue` does,
   and the rule that a method unbound for a dependency is published
   again only after every worker that was inside native code at that
   stop has left it. The rule off finds the claim in four
   configurations. In the code the unbinding stop remembers the code
   epoch for the method and moves it on; a publication of the method
   waits, inside its participation, until every worker's code epoch
   word is past it; the request is deferred meanwhile and workers are
   asked to leave at their next poll. No load or compare was added to
   `nativeContinue`. The forcing test on the start: the method is
   published under the worker and the worker goes on in old code.
2. **An index from a dependency to the groups that name it**: 1000
   forwards read 11 to 36 microseconds by the index against 9 to 17 ms
   by part 1a's scan (3560 groups of four dependencies).
3. **The weekly run takes a device listed "available (paired)"**, and a
   run that was to measure devices and measured none fails the step
   `devices` and says so in its summary's first lines.
4. **The Delay's end test** voids a round whose Delay fell due before
   the VM ended and runs it again with a longer Delay.
5. **A request with no reply says where its target stood**, for every
   request and both kinds of target the tests start.
6. **The tools tests' quiet margin** prints the value the bound was
   compared with (the weekly run's 64.4 of 60 s was a passing wait whose
   last probe ended past the bound).

Then the code:

- **Candidates.** A worker that asks for a method reads the method's
  first 16 plain send selectors and its two lookup caches; a selector
  whose lines all name one method gives a guess, at most four. Each
  guess travels with the request in a weak slot of its own, so a death
  clears it and a forward rewrites it.
- **Eligibility**, decided by the lowering from the callee's own facts:
  no primitive, no block, no unwind or handler mark, at most two
  arguments, no temps, at most 16 bytes, and only pushes, slot reads
  and stores, pops, forward jumps, SmallInteger arithmetic and
  comparisons, identity tests and returns.
- **The inlined send.** The plain send's first steps as they are; then
  the method the cache line names is compared with the callee compiled
  in, and the stack is checked for room for the callee's frame. Either
  failing is the plain send. The body runs on values, with no poll, no
  call and no frame.
- **The way out.** Anything the inline forms do not take writes the
  callee's frame as an activation writes it and calls the interface's
  new slot 15; the VM continues the callee's frame, in its own code or
  interpreted.
- **Dependencies.** The callees compiled into a group are its
  dependencies, read again at the publication; the verifier fails a
  group with inlined sends and no dependency.
- The interface version is 5 and the facts' version 3; every older
  module is refused at the bind.

## Measured

- On the kernel's and the development image's whole test runs with
  inlining on every test passes: 541 and 659 guesses, 203 and 232 sites
  compiled in 92 and 104 groups; guesses not inlined, on the kernel:
  temps 103, a send in the callee 84, size 81, a primitive 67, a
  closure 31, arguments 27, a special send 16. Ways out: 81 304 young
  values stored into an old receiver, 2 overflows, none of the others.
- `interpret` is identical instruction for instruction (the agent's
  diff and the main session's own on 575d635: 413 functions compared,
  409 the same, the four that differ named by the new slot and fields).
- The tier's A/B: every interpreted row 0.965 to 1.006 at equal
  instructions, the loop at 32 mod 64 on both sides. `st-closures` at 1
  worker, which read 2 percent slower in part 1a, reads 0.979.
- The tier's gates against part 1a's: `tsan-load` 3487 s (3399),
  `swift-test-load` 688 (601), `test-release` 237 (113), `soak` 363
  (318), `linux` 1727 (1286; each VM piece 750 to 764 s against 562 to
  564), `seeded` 218 (44; its tests 42 s, the rest its build).

## The main session's check

Under the rule written first, from files and with runs of its own:
`just model-check` (96 tests, rc 0); the new suites in a debug build
(`InlineTests`, `RepublishTests`, `DependencyTests` and
`DelayEndTests`: 29 tests, rc 0, the broken variants among them); a reader of its own over the rule's raw rows (the
same reading on every clause) and eight launches on the kernel's tests
(inside the agent's ranges); its own disassembly diff on the final code
commit; the tier, its margins (none THIN or PAST), its A/B and both
matrices from their files; the republication rule, the candidates, the
compile thread's handling of guesses and the lowering's inlined body,
store and way out read whole. The reading found no fault.

## Decided by the main session (the owner may reverse each)

- Recorded with the tier as it read and the default off. Inlining
  stays in the tree behind `KAJO_JIT_INLINE=1`.
- The next part is not a wider leaf inliner. Sends to leaf methods are
  a fifth of native sends and removing their call buys 1 percent; the
  profile of decision 93 put the time in calls into the VM, more than
  half of them special sends with no inline path. The next part gives
  special sends (`=`, `at:`, `at:put:`, `size` and the like) an inlined
  path behind the same probe, for the classes a site has seen, and
  counts first, with a counter and no new build arm, how many dynamic
  sends each refusal reason and each special selector stands for.
- The next default's rule has no row under two seconds, or reads its
  rows with a finer clock.
- The no-reply failure is step 0 of the next part: with the line it
  now prints, find what held the main thread for 60 s (a test beside it
  waiting on the main actor is the first suspect, decision 114's
  lesson), and fix that.
- The 8 to 10 MB of memory is read in the next part before anything
  turns inlining on.

## Not verified

- The agent's Linux, sanitizer, seeded and by-hand broken-variant runs
  were read, not repeated.
- The weekly script's new device path on a real run (first on
  2026-12-21).
- What the main thread was doing in the failed test.
- Where the 8 to 10 MB go.
- The saving per inlined send is from one micro kernel.
- Nobody but the agent and the main session has read the inlined
  body's lowering; the inlined sites were not disassembled from a
  running VM.

## The owner's answer to decision 115

On 2026-12-14, to "is 2 percent slower on one closure kernel, from
where the code lies, acceptable to record and move on": "its fine". It
is appended there.

## For the owner

Nothing blocks. One question: after inlining small methods bought 1
percent, is the next JIT part (inlined paths for special sends) still
wanted before the foreign-function interface, or should the FFI go
first (recommended: one more JIT part, then the FFI)?

## Correction (2026-12-14)

"Inlined sends are 13.9 of the kernel tests' 61.7 million native sends,
22 percent" counted the inlined sends inside a total they are not part
of: an inlined send bumps its own word and not the native sends'
(`lower/src/lib.rs`, the two counters; found by the next part's facts
reader). They are 13.9 million beside 61.7 million native sends that
were not inlined, 18 percent of the two together. The saving per send
and the conclusion do not change.
