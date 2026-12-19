# 123. Calling C, part 3: the VM does not wait for a C call

Date: 2026-12-19. Built by a build agent from 091593e (the brief, "As
built" and "The follow-up": `docs/modules/ffi-leave-vm.md`), verified by
the main session, sent back once with seven findings, and verified again
("The main session's check" there), while the owner was away. The part's
commits are 33beb05 to 8fca07b; the follow-up's a922e2f to c25ecba. The
final code commit is 741e649; the tier ran on 76028e8, which changes one
test after it, and 8e04ff4 (one test's margin line) and c25ecba (the doc)
follow.

## What is not met, first

- **A call costs more than the bar allows.** `labs` takes 111.4 ns on
  50dc4bb against 83.8 on the start by the agent's table, where the bar
  was 86.3; the main session's own program reads 63 to 76 ns a call of `labs` on the start and 90 to 97 on the head interpreted, 97 to 102 on the head under the hot JIT (73 to 75 on the start in the first pass), so the follow-up's orderings added nothing a call pays. Going away and
  coming back cost about 37 ns, mostly two takes of the safepoint mutex.
  The lever, a way out and back that takes no mutex when no stop is
  requested and no round is owed, changes how a stop counts its workers
  and was not in this module.
- **The first hand-back had a fault that every gate had passed.** With
  every started runner in C, an outside signal (a Delay's timer, the
  host's events, the finalization signal) was delivered to nobody until a
  call returned: `pushExternal` woke only an idle worker. The main
  session's program: every worker asleep in C for 2 s, a Delay of 30 ms
  took 2010 ms at 1, 2 and 4 workers, interpreted and hot; a reader in C
  that waits for what a delayed Process writes never returned. Fixed (F1):
  the watcher takes an outside signal when no worker is idle; the Delay
  takes 35 to 40 ms now and the reader's program ends.
- **Two more faults of the watcher, found by reading and by a count.** It
  could sleep through a wake-up (F2: it read "nobody away" and then
  stored its sleep, with nothing looking again; and the four words that
  decide a wake were relaxed), and with the spares used up it looked every
  half millisecond for as long as the calls lasted (F3: 1214 looks and 574
  counts in a run of 2 s). Fixed: it stores its sleep, looks again and
  only then waits, the deciding stores and loads are seq_cst, and with
  nothing it could do it sleeps untimed (61 looks and 3 counts in the same
  run). F2's interleaving has a forcing test that fails on 8fca07b with
  the seam alone; its store-buffering half is fixed by orderings and
  shown by no test, and no seeded scenario runs the watcher.
- **`VM.shutdown` could join for ever** a worker that entered C after it
  had looked (F4, read by the main session, shown by the agent's test:
  not within 8 s before). A worker's thread now says when it has left its
  loop, and one still in C past the bound is given up on by name.
- **The tier passed on its fourth run.** `failed=2` on 7ea8c4a, `failed=2`
  for the three test gates on 5ec8a43, `failed=2` on 793d07b, then
  `failed=0` in 14 070 s on 76028e8. By the agent's count four faults were
  in the follow-up's own new tests (two broken cases that could pass
  under load, a `defer` that closed a pipe before its VM, a hook), one in
  its F3 counter, three in part 3's own tests (a 10 s clock on a marking
  cycle that read 10.01 s; two broken variants that hand C a moving body
  and are a data race now that a young collection runs during a call:
  they run in the plain gates only). The part's first tier, on ca3b1c2,
  read `failed=1` on `ProjectDirectoryTests.eachTargetWritesOnlyIntoItsOwnDirectory`,
  thin since decision 83 (0 of 15 on each commit).
- **Three failures on the way are not explained**, each counted on both
  commits under a rule written first and not reproduced:
  `MarkerThreadTests.markingCompletesPromptlyAfterIdling` (a 3 s clock on
  a marking cycle; 0 of 10 on each), part 3's held-install case under the
  start's rule (`holdCall` never saw C hold the call in 120 s; 0 of 8 on
  each; its line now says where the Process stood), and the Linux gate's
  `randomProgramsAgreeWithTheirModelWithDependencies(preemptEveryPoll)`,
  whose helper tally read 0, read by the agent as another suite taking
  the count (`HelperTally.key` is the configuration's name alone) and not
  counted.
- `awayNotScanned` is not found under seeds (0 of 40) and its forcing
  test, by hand, is a trap. The door's broken variant traps with the stop
  verifier on, so its suite test runs with the verifiers off.
- No test from compiled code replaces a method while its worker is in C.
- With every spare in C, ready work and outside signals wait for a call
  to return (9 sleepers on one worker starve a counting loop for their
  300 ms): the design's bound, counted as `sparesExhausted`.
- The price was not measured again by the agent after the follow-up's
  seq_cst operations (on the away path, in `makeReadyLocked` of a VM with
  spares, in `pushExternal`'s push); the main session's reading above is
  of the head.

## What was built

- **A worker in C is away.** A stop does not count it, a young round is
  acknowledged for it with its stack scanned, its epoch word is
  quiescent, and it comes back through a door that waits while a stop
  runs, stores epoch 0 and then the current one, and flushes its lookup
  caches when a stop ran. A full collection, a final mark, an install and
  a redefinition each return in under 0.1 s while C holds a call.
- **Spare runners and a watcher.** A VM that may call C has up to 8 spare
  workers, virtual until used. One watcher thread, asleep untimed while
  it has nothing to do, gives a call that has lasted half a millisecond a
  runner in its place when work waits: an idle worker, else a spare's
  thread. An idle VM, and one with a single long call and nothing ready,
  wake nothing.
- **What C holds stays.** A buffer passed where it lies is listed for its
  call, and `become:`, a forward and a reshape of it are refused with a
  reason until the call returns; every object argument of a call by the
  method is a root.
- **Ending.** A Process in C is not cut off: `terminate` answers false
  after its bound and names the C function, and the Process runs its
  unwinding when the call returns. A save waits for calls. A close gives
  up after its bound, names the calls left in C, and keeps the VM.
- **The models first**: the young-collection model's away configurations
  with seven rules (each off finds its claim or is said to hold with its
  reason), and the relocation model's door.
- **The random programs call C** (a Swift engine stands for it) in every
  configuration, interpreted and hot; a seeded variant for the door.

## Numbers

A stop's time to safepoint with a worker in C: 4.1e-05 ms. Two Processes
over two pipes, 3000 rounds: right at 1, 4 and 8 workers, 83 ms
interpreted and 50 hot at one worker (the main session's program). The
aligned A/B on 76028e8: 0.989 to 1.005 at 1 worker and 0.964 to 1.013 at
8, instructions 0.999 to 1.001, the loop at 32 mod 64 against the base's
0. The disassembly of the hot path's objects against 091593e:
422 functions compared, 385 the same, `interpret` among them, by the agent's diff and the main session's. The kernel's 285 tests take the same time and memory on the
head as on the start (three runs each, the first pass).

## Decided by the main session

The owner may reverse each:

- The brief's four choices as built: `terminate` does not wait for C; a
  save waits; at most 8 spares; a buffer C holds cannot be exchanged.
- Recorded with the price not met. The way out and back with no mutex is
  the next part's first step, the model before the code, and it is built
  only if the model holds and the call comes inside the bar.
- The same step 0 gives `HelperTally` a key of its own for each suite and
  names the two unexplained tests in the agent's prompt.
- The typed address as a result (a subclass of `ExternalAddress` in a
  binding's result place) is not a feature and waits for structures.

## For the owner, none blocking

Is 28 ns a call worth a change to how a stop counts its workers?
Recommended: try it in the next part with the model first, and drop it if
the model or the numbers say no; a call that does real work (a read, a
hash of a buffer) does not notice 28 ns.

## Not verified

The agent's loaded sanitizer, release, seeded and Linux runs by hand
(read, not repeated); the follow-up's tests line by line; a spare on a
device or in an app (no app calls C yet); a session of hours with calls;
`VM.shutdown`'s new loop with a worker that never leaves Kajo code (as
before, it is waited for).
