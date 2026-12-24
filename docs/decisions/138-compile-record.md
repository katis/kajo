# 138. The compile thread hands its record over whole

2026-12-24. Module: `docs/modules/jit-report-race.md` (the brief and "As
built"). Found by the first nightly run (decision 137), built the same
morning by a build agent from 2e7fff9d (04812e7e the forcing test,
9ac68c99 the fix and its check, 883b9025 a table row, f05c1d31 the doc),
verified by the main session from the files and with runs of its own
under a rule written first
(`~/kajo-scratch/jit-report-race/verify/rule.txt`).

## What is not met, first

 - ThreadSanitizer does not report this race, before or after the fix:
   the forcing test fails under it by crashing. The compiler copies a
   struct that holds references through an outlined function whose loads
   carry no instrumentation (read by the agent for `NativeCompileOwn` on
   Swift 6.4.4, debug; one field read directly is reported). Any other
   struct with references that one thread copies whole while another
   writes it is hidden from the sanitizer the same way. Not searched for
   beyond the publisher's state.
 - Four other reads were named and left: plain integers a host reads
   while a worker may write them (`youngWorkerCounters` in
   `ShellVM.collectorReport`, the allocation counters in
   `ShellVM.counters`, the workers' counters in `Headless.test`'s
   summary), and `NativePublisher.thread` when one host thread reads
   while another closes the VM. Nothing is freed under the first three.
 - `just check --only "a b c"` did not work (`just` drops the quotes);
   the agent ran `scripts/check-tier.sh --only` with the same gates.
 - `ForeignSliceTests.twoLoopersGiveWayToTheHelper` fails alone under
   the plain sanitizer, 4 of 4 on the fix and 3 of 4 before it, mostly
   its case without a compile thread. It passes in the loaded gate. Not
   this fault; the weekly run's plain `tsan` may meet it.
 - No device ran this, and Linux ran the fast gate's pieces only. The
   cost of a hand-over (two or three copies of the record a batch, on the
   compile thread) was not measured.

## What was decided

 - While the publishing thread (the compile thread) lives, no other
   thread reads or copies `NativePublisherOwn`. A host stop is no
   permission: it does not hold the compile thread, which writes its
   record outside the VM.
 - The compile thread hands over a whole copy of its record
   (`NativeCompileRecord`) into `NativePublisher.handed`, a `LockedState`
   whose lock is a leaf: after a batch is lowered and before its first
   publication, at a batch's end, when compiling stops, when a retired
   span comes back, at the thread's end. `jitWindow()`, `engineReport()`
   and the end line read the last one. The fields keep their names; the
   lowering's numbers are of whole batches.
 - The state is reached only through `own` on the publisher's pointer,
   which asks `NativePublisherOwner` who calls: another thread is a
   native verifier failure in every build. Broken variant
   `jitReportReadsOwn`; tests `CompileRecordOwnerTests`,
   `CompileRecordTests`.
 - `nativeCodeEpochWaitMaxNs` is an atomic of `NativeUnitsShared`.
 - The model does not change: `docs/models/native-tier.md` and
   `NativeTier.swift` hold no lock, report or counter of the publisher.
 - Not chosen: atomics among `vm.counters` for a running reader (a second
   list of fields beside the end line's, and nothing to stop the next
   field from being read the old way).

## What was measured

 - The forcing test on 04812e7e, plain: 5 of 5 end the test process with
   signal 11 or 6, in `nativeInlineReport` from either reader (the
   agent). The main
   session, in a scratch clone of that commit: 3 of 3 (signal 6, 11, 11;
   its first three runs did not count: the clone had no lowering
   library and the JIT's set-up refused).
 - On 883b9025: the fast gate `failed=0` in 1699 s (ten gates, with
   `ios-check`, `arc-check`, `golden`, `linux`, `apps`); `test-release`
   544 s, `tsan-load` 6978 s, `seeded` 295 s, `model-check` 59 s, `soak`
   386 s, `failed=0`, every end line rc 0 and `leftover=0`.
 - The three new tests alone: 20 of 20 plain and 20 of 20 under the
   sanitizer (the agent); 3 of 3 plain (the main session). Their names
   are in the loaded sanitizer's output with no report.
 - With the old reader put back, the positive test fails and the forcing
   test traps on the check.

No expected result changed.

## Not verified

 - A night with the fix (the first is 2026-12-25).
 - The agent's sanitizer probes and its disassembly were read, not
   repeated.
