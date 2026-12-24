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
