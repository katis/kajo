# The compile thread's record is read while it writes

## Status

Found by the first nightly run (2026-12-24, on e52e385b): `test-release`
ended with signal 11 after 94 s. By the morning rule
(`docs/PROCESS.md`) this is the first job. Kind of change: the core's
protocols (binding native code: the compile thread), the heavier row.

## What happened

`ForeignSliceTests.twoLoopersGiveWayToTheHelper(hot: true)` called
`ShellVM.jitWindow()`. Inside its host stop,
`Headless.nativeRunReport` → `VM.nativeJitFields` → `nativeJitReport`
copies the whole `NativeCompileOwn` (`ps.pointee.own.pointee.compile`),
and `nativeInlineReport` (`Sources/KajoVM/Native/NativeHot.swift:651`)
sorts its dictionary `inlineNot`. The crash is an invalid address in the
dictionary's copy. The crash report:
`~/kajo-scratch/process-2/cd/crash/swiftpm-testing-helper-2026-12-24-031209.ips`.

Read from the code by the main session, not forced:

 - A host stop parks the workers. The compile thread is "parked or
   outside the VM" (`engineReport`'s own comment): while it lowers it is
   outside, and it writes its record there
   (`NativeCompile.swift:888`, `inlineNot[...] += 1`, among others).
 - `NativeCompileOwn` holds a dictionary, two arrays (`handles`,
   `declinedReasons`) and strings (`stopped`, `stoppedCause`). A copy of
   the struct by another thread while one of them grows reads freed
   memory. The integers are a plain data race.
 - Three places read the record while the thread may live, all in
   `Sources/KajoVM/Shell/Shell.swift`: `jitWindow()` (line 761, since
   2026-12-12), `engineReport()` (line 721) and, after every thread was
   joined, the close (line 638; this one is sound). `engineReport` is what
   the developer UI's session row and `DevModes` call, so a developer's
   session under the hot JIT can crash this way.
 - `nativeJitReport`'s comment says "read after the thread ended". The two
   readers in a host stop break that sentence. The dictionary came on
   2026-12-14 (inlined sends 1b); the arrays and strings are older.
 - It is the first such crash in the 75 kept `test-release` outputs since
   2026-12-01, and the loaded sanitizer has not reported it. Why the
   sanitizer has not is not known, and is part of the work: either no
   sanitizer test reads the record while the thread writes, or something
   hides it.

## What is wanted

1. A test that fails before the fix, by making the order it asserts and
   not by luck: the compile thread writing its record (a test switch that
   holds it at a seam, or makes it write many keys) while a host reads
   `jitWindow()` and `engineReport()`. Under the sanitizer it reports the
   race; say whether it also crashes plain. It waits on progress, never on
   a clock.
2. The fix: no thread but the compile thread reads or copies
   `own.compile` while the compile thread lives. What a host may read
   while the VM runs is something the compile thread hands over whole.
   The design is yours to choose and to argue in "As built"; two that the
   main session sees:
    - the compile thread publishes a snapshot of the fields a running
      reader needs at a batch's end, under a lock of its own beside that
      snapshot (one separately allocated sub-state per lock, as the rules
      say), and the readers take the snapshot;
    - the few numbers a running reader needs become atomics among
      `vm.counters`, and the full report stays for after the join.
   Either way the report a running reader gets is of whole batches, and
   `engineReport`'s and `jitWindow`'s fields keep their names and
   meanings (the developer UI and the tests read them).
3. A lock, if you add one, is never held across a safepoint, a
   participation in a stop or a call into the lowering; say its place in
   the lock order, and check `docs/models/native-tier.md` and `models/`:
   if the model speaks of the compile thread's own state or of the locks
   around publication, the model changes first and in the same commit.
   If it does not, say so with the lines you read.
4. The rule gets a check that fails without it: a debug assertion or a
   test switch's broken variant that reads the record from another
   thread while the compile thread lives, and a test that shows the
   check firing. If `docs/INVARIANTS.md` does not exist yet, name the
   sentence for it in the hand-back.
5. Look for the same fault beside it: every other read from outside the
   compile thread of `NativePublisherOwn` and of any state the compile
   thread owns (`grep own.pointee`), and the workers' own counters read
   by a host outside a stop. List what you read and what you found;
   fix what is the same fault, name what is not.
6. Why the loaded sanitizer never said it: find out, or say what you
   tried.

## Not wanted

 - No change to what compiled code does, to publication, to the gates'
   scripts, to `AGENTS.md`, `docs/PLAN.md` or `docs/OPEN.md`.
 - No new expected result. If one changes, it is in the hand-back's
   first lines.
 - The hot paths (dispatch, sends, allocation, the collectors' loops) are
   not touched; if `just check` asks for `arc-check`, read its result.

## What it owes before the hand-back

 - The failing test's output before the fix, kept.
 - `just check` on the final code commit (`KAJO_CHECK_OUT` in the
   scratch directory): `failed=0`.
 - `just check --only "test-release tsan-load seeded model-check soak"`:
   `failed=0`, and the new test's name in the sanitizer's output.
 - The new test alone, 20 times, plain and under the sanitizer: counts.
 - No process alive at the end; the tree clean; nothing pushed.

## As built (2026-12-24, on 883b9025)

Built by the brief's build agent. Work files:
`~/kajo-scratch/jit-report-race/`.

**The fault, forced.** `CompileRecordTests` (04812e7e, before the fix)
holds the compile thread at its `.lowered` point, outside the VM, where it
writes its record round after round while a host calls `jitWindow()` and
`engineReport()`; a read counts only when the writer's rounds moved across
it. Plain it ends the test process 5 times of 5, with signal 11 or 6, in
`nativeInlineReport` (`runs/before-plain-*.txt`), in either reader. The
night's crash report shows the other side too: thread 68 was in
`compileBatch`, retaining, while thread 10 copied.

**The sanitizer does not report it.** Under ThreadSanitizer the same test
crashes and reports nothing (`runs/before-tsan-1.txt`). With only the
record's integers written, 200 overlapping reads pass with no report
(`runs/before-tsan-numbers-2.txt`). What hides it is the compiler: `let c =
own.pointee.compile` copies a struct with references through an outlined
function (`$s6KajoVM16NativeCompileOwnVWOc`), whose 66 loads carry no
`__tsan_read` (`runs/outlined-copy.dis`; swift.org 6.4.4, debug). Seven
probes on the same held thread (`runs/tsan-probe-*.txt`, the source in
`ScratchControlTests.swift.txt`):

| The read | Reported |
|---|---|
| a plain word of the test's, no stop / in a host stop | yes / yes |
| one field, `own.pointee.compile.lowered`, no stop | yes |
| the whole record copied, no stop / in a host stop | no / no |
| `nativeJitReport` in a host stop; `jitWindow()` | no; no |

So the stop orders nothing here and no lock hid the race: the sanitizer
cannot see this copy at all. Read for this one struct and this compiler;
another struct with references, copied whole, is to be suspected of the
same until its copy is read. (The night's loaded gate also made few such
reads: in the slice tests the warming loop ended at its first.)

**The design.** The record is a struct of its own
(`NativeCompileRecord`: the numbers, the two strings, the reasons, the
span allocator's three counts), written by the compile thread in
`NativeCompileOwn.record` and handed over whole (`handOverRecord`) into
`NativePublisher.handed`, a `LockedState` (the state and its mutex each
allocated apart). It is handed over: at the thread's start; once a batch is
lowered and counted, before its first publication; at a batch's end; when
compiling stops; when a retired unit's span comes back; at the thread's
end. Every reader, a running host's or the end line's, takes the last one
(`compileRecord`). The hand-over before the publication keeps an order the
readers and tests had: whoever sees a group published finds its batch in
`jitLowered`. So the lowering's numbers are always of whole batches; the
publication times are complete at the batch's end.

`nativeCodeEpochWaitMaxMs`, in the same reports, read the publisher's own
word the same way: it is an atomic of `NativeUnitsShared` now.

Not chosen: atomics among `vm.counters`. `engineReport` needs a string
(`jit_stopped`) and `nativeRunReport` is one function for a running host
and for the end line; a second, smaller report for running readers would
have been two lists of fields to keep the same, and nothing would have
stopped the next field from being read from the thread's own record.

**The lock order.** The lock of `handed` is a leaf. The compile thread
takes it outside the VM holding nothing; a host takes it inside its stop
or with none. Each holds it for one swap or one copy; the record it
replaces is freed after the lock. A host in a stop can wait only for a
swap, which needs nothing the stop holds. The words are at the declaration
and in `NativeHot.swift`'s lock order.

**The model does not change.** `docs/models/native-tier.md`'s step tables
("What it models"; part 2c's table) and `NativeTier.swift` hold the request,
the unit, the span, the line and the participation. They hold no lock, no
report and no counter of the publisher; the limits say the request queue
itself is not held. No step or its order moved.

**The rule and its check.** The publishing thread's own state is reached
one way, `own` on the publisher's pointer, and that asks
`NativePublisherOwner` whose it is: the thread's port while it lives,
nobody's before the start and after the join. Another thread is a native
verifier failure, in every build: counted, and a trap where failures trap.
It covers the whole `NativePublisherOwn`, the module files' publisher
thread included. The broken variant `jitReportReadsOwn` is the old
readers; `CompileRecordOwnerTests` holds the compile thread still, so the
variant is no race and only the check fails (2 failures, one for each
read). With the old reader put back by hand, the positive test fails and
the forcing test traps with the check's line (`runs/rule-out.txt`).

For `docs/INVARIANTS.md`: "While the publishing thread (the compile thread)
lives, no other thread reads or copies `NativePublisherOwn`; a host reads
the record handed over (`NativePublisher.handed`) and atomics. Checked at
`own` (`NativePublisherOwner`); broken variant `jitReportReadsOwn`."

**What else was read** (`grep own.pointee`, `ps.pointee.`, the accessors
of `VM.swift`, `Shell.swift`, `Headless.swift`):

| Read | From | Found |
|---|---|---|
| `nativeJitStopped`, `nativeJitOwn` (now `nativeJitRecord`) | any thread, no stop | the same fault; they take the record handed over |
| `nativeCodeEpochWaitMaxNs` | a host stop | the same fault on one word; an atomic now |
| `next`, `holder`, `deferred`, `ready`, `rebindDeferred`, `spans`, `handles` | the publishing thread; the bind and the release, with no thread | right |
| `NativePublisher.thread` | `engineReport`, `jitWindow`, `mainWorkerSample`, no lock | written at the start and at the join by the host. Right unless a host reads while another closes the VM; not changed |
| the bound list, `rebindAfter`, the units' states | stops, participations, atomics | right |
| the workers' counters in `nativeRunReport`, `nativeLook`, `jitWindow` | a host stop | right: every worker is parked or in C, and writes none there |
| the workers' counters and the bound list's count in `Headless.test`'s summary | no stop, workers alive | plain words; not the same fault (nothing is freed under the read), not changed |
| `youngWorkerCounters` in `ShellVM.collectorReport`, the allocation contexts' counters in `ShellVM.counters` | no stop, workers running | the same: plain integers read while written; not changed |

**Runs** (`check/`, `check-core/`, `count20.txt`), all on 883b9025, which
adds to the fix (9ac68c99) only the switch table's row; the first fast gate
failed on that missing row (`check-stopped-1/`) and was stopped.

| Run | Result |
|---|---|
| `just check` | `failed=0`, 1699 s, ten gates; `arc-check` OK |
| `test-release` | rc 0, 544 s (94 s to the crash in the night) |
| `tsan-load` | rc 0, 6978 s, no report; the three new tests in it |
| `seeded` | rc 0, 295 s: 169 s of build, the tests 53 s (52 in the night) |
| `model-check`, `soak` | rc 0, 59 s and 386 s |
| The new tests, 20 times plain, 20 under the sanitizer | 20 of 20, 20 of 20, no report; once beside twelve loops, passed |

**Not this brief's, found on the way.**

 - `just check --only "a b"` does not work: `just` passes the names apart
   and the script takes the last for a commit ("no commit soak", exit 2).
   `scripts/check-tier.sh --only "a b"` works and was used.
   `docs/GATES.md` and `docs/PROCESS.md` name the first form.
 - `ForeignSliceTests.twoLoopersGiveWayToTheHelper` fails alone under the
   sanitizer with no load: 4 runs of 4 on the fix, 3 of 4 on
   2e7fff9d, mostly `hot=false`, which has no compile thread
   (`runs/slice-*-alone-*.txt`). Beside twelve loops, as in the gate, it
   passes.

**Not verified.** No device ran this. The Linux run is the fast gate's
pieces (no VM tests there). The cost of a hand-over was not measured: it is
two or three copies of the record a batch, on the compile thread.
