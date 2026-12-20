# 127. Calling C, part 4c: a view of a part of a buffer, and errno

2026-12-20. Brief and record: `docs/modules/ffi-views-errno.md` ("As
built", "The main session's check"). Built by a build agent on 308b694
(15 commits to 3bf9583; the last change under `Sources/` is b83cf6a, the
tier ran on bfa54c8, the two commits after it are docs), verified by the
main session while the owner was away. The rule for what the part may
cost and the verification rule were written before the agent started
(`~/kajo-scratch/ffi/part4c/rule.txt`, `verify/rule.txt`, their hashes as
they were).

What a program gets: `ByteSpan on: bytes from: start size: n` names a
part of a ByteArray, a String, a Symbol or an `ExternalBytes`, and a
binding takes it where it takes the object; C gets the address of the
part's first byte and can write only the part. A binding marked `<errno>`
keeps the C library's error number of its own call, and `Foreign errno`
answers it for the running Process.

## What is not met, first

- **A plain C call under the hot JIT is about 4 percent dearer (2 ns of
  48)**, the rule's clause P2c. The agent's three runs read 1.043, 1.038
  and 1.025 of the start against a bound of 1.03; the main session's own
  program, nine interleaved rounds a run, reads 1.040 and 1.041 in the
  plain release builds and 1.038 in the `-enable-testing` builds, a
  second layout, so the cost follows the code and not where it lies.
  Interpreted, the same call reads 0.979 and 0.997 (1.031 in the second
  layout). The head runs about 19 instructions a call fewer in both
  engines and 3.4 percent more cycles under the hot JIT (the agent's
  counters). Which code does it is not established. By the rule the
  features stay.
- **Calls that pass a buffer do not speed up with more workers, and span
  calls get slower.** Found by the main session's own program
  (`spanpar`): 300 000 calls each of `memcmp` over 16 bytes, the
  lock-free way. One caller takes 37 ms with a plain ByteArray and 45 to
  48 ms with a span of one (25 to 34 ns more a call, mostly the pending
  root taken and given back). Eight callers at once take 251 ms plain,
  about what the eight would take one after another, and 1021 to 1036 ms
  with a span, three times worse than one after another. The plain
  buffer's part is older than this part (the start reads 249 to 262 ms
  for eight against 34 for one, since calling C, part 2; decision 125's
  bar was written "for calls with no buffer" and nobody timed a buffer
  call from two workers). The span's part is new: a span takes the
  pending roots' lock twice a call, and every buffer call bumps a
  VM-wide counter. The brief's bar "no shared write on a span call's
  path beyond the pending root's lock" is not met as written (the agent
  said so first; it did not time it).
- A call with two small buffers and no span reads 77.1 ns against the
  start's 74.8 interpreted and 73.4 against 70.2 under the hot JIT
  (seven interleaved rounds, the arms' ranges overlap): 2 to 3 ns, in no
  clause of the rule, whose rows call `labs`, a function with no buffer.
- The agent's first tier failed on its own work in the types package's
  asserted test count and was stopped; stopping it left 24 load
  processes, which the agent killed by pid. The second tier passed.
- Not built: the random programs call C with no span. Narrower than the
  brief's words, each said by the agent: "`free` waits" for an
  `ExternalBytes` span is shown by a use count, not by a `free` sent
  during the call; "collections running" in the per-Process errno test
  asserts no collection count; the number being 0 after a resume has no
  test (the main session ran it by hand: a resumed image's saving
  Process reads 0).
- The syntax fuzzer's kernel mode replayed its seeds only in its 120 s.
- One one-worker time row of each aligned A/B is past the start against
  itself by 0.002 to 0.003 at instruction ratios of 1.000, a different
  row each time (`st-ivars` 1.005 by hand, `fib` 1.006 in the tier); no
  placement control was run.
- `just arc-check`'s limit for `foreignArgument` stays 7 where the head
  reads 6.
- ADR 0017's Built note said "a plain call is not dearer by the part's
  rule"; this record's commit corrects the sentence.

## What was built

- **The buffer code has an offset** (part 1): the copy in, the checking
  mode's copy, a buffer passed where it lies, the copy back, a declared
  length's room and the held list work on an object, an offset and a
  count (`ForeignArgument.object`, `offset`, `count`; `foreignReadPart`).
  `docs/modules/ffi-buffers.md` had said so since part 2 and the code had
  not; a dated line there says it now.
- **`ByteSpan`** (`kernel/Foreign/ByteSpan.class.st`; `foreignSpanArgument`
  in `Sources/KajoVM/Foreign/ForeignCall.swift`). Its class reaches the
  VM as primitive 174's fourth argument and must be exact. The VM reads
  the three slots once, checks start and size one by one before any
  arithmetic, and nothing after reads the span again. Each span's object
  is held by a pending root from after the last check until after the
  copy back and the answer (`foreignSpanRoots`, a `defer`); every refusal
  comes before a root is taken. The copy back goes to the object the root
  names then, writes whole words only where all eight bytes are in the
  part and the rest byte by byte. A declared length is checked against
  the span's size. Over an `ExternalBytes` the address is the part's and
  the bytes left are the span's size.
- **`<errno>`** (both compilers, the same three refusals in the same
  words; eight rows in the compilers' corpus). The engine has a second
  call, `kajo_ffi_call_errno` (`Sources/CFFI/kajo_ffi.c`): errno is set
  to 0, the function is called through libffi, and errno is read in C
  before the call returns to Swift. The number is kept in the Process's
  record (`ProcessRecord.foreignErrno`, in padding; the record keeps its
  104 bytes) and read by primitive 181, `Foreign errno`. An engine with
  no such call refuses the binding when it is resolved. A record is made
  new for a new Process and at a resume, so both start at 0.
- Part 0: the two thin tests of decision 126 make their order (the
  Delay's Process waits on its Semaphore before the readers are forked;
  the seven Processes run until the host's flag). Each failed 3 of 3 on
  the start when forced and passes 3 of 3 on the head with the host 3 s
  late.
- Broken variants: `spanWholeWords` and `spanLengthOfObject` fail their
  tests; `errnoAfterDoor` reads 99 on the report row; `spanNotRooted`
  traps and is by hand (`KAJO_SPAN_NOT_ROOTED=1`).

## The rule, clause by clause

P1 a control in every run. P2a and P2b yes in two runs of three (the
mutex way read 1.037 and 1.035 once each, in the same run); P2c no (above).
P3 yes: `foreignPrimitive`, `foreignCall` and `foreignCallMade` read 0;
the new families read 15 (`foreignSpanArgument`, its refusal messages),
0, 0 and 0. P4: `interpret` identical, every one-worker instruction
ratio 1.000. P5 yes on every row. P6 yes, both broken variants fail. P7
said: `<errno>` costs a call 5 to 9 ns, a span 28 to 38 ns; the kernel
image's product module went from 1276 to 1296 methods and 3 695 724 to
3 757 612 bytes of text, and `native-cc`'s ceilings moved to 3 832 764
and 3 833 131.

## The tier

`~/kajo-scratch/ffi/part4c/check-2/gates.log`: `check-tier done core
failed=0 14762s` on bfa54c8, every gate `rc=0` and `leftover=0`, no THIN
and no PAST row, 0 sanitizer reports. Tests: 767 in 44 suites (VM), 17
(random), 2 (resume), 350 in 74 suites (compiler), 43 (tools); the kernel
287 on the Mac and on Linux; the Linux gate's VM pieces 785.

## The main session's check

- The hand-back against the brief and the rule, the three rule files'
  hashes as written.
- The code read: the span's slots, the root and every way out, the copy
  back's first and last word, the length's room, where errno is set and
  read, where the record is made new. No fault found.
- Programs written from the author's page
  (`~/kajo-scratch/ffi/part4c/verify/`), each both ways (the lock-free
  way and `KAJO_AWAY_MUTEX=1`), interpreted and hot:
  `spans` (C writes and reads exactly the part at 63 starts and sizes of
  a small and a large object; 39 refusals, extreme starts and sizes
  among them, each a `ForeignError` that wrote nothing; C held in `read`
  with a part while the neighbours are written, the span's slots are
  given another object and collections run, 120 rounds, and 24 rounds
  with the object named by nothing but the span; a part of an
  `ExternalBytes`): 13 launches at 1, 2 and 8 workers, with every
  verifier and in the checking mode, wrong 0.
  `span8` (sixteen owners of neighbouring parts of one small and one
  large object, widths that are no multiple of 8, written by C and by
  Kajo in turn, collections every 3 ms): 18 launches, with every
  verifier, a preemption at every poll and the checking mode, wrong 0.
  `errno8` (eight callers, eight kinds of failing call, plain calls that
  fail with another number, a yield and garbage between the call and the
  read): 16 launches, with every verifier and a preemption at every
  poll, wrong 0, a new Process reads 0.
  `esave` (eight callers mostly in C under `<errno>`, four Delay
  tickers, a termination every millisecond, a collection every 3 ms, one
  save): 14 launches, 53 to 400 kills a launch met a Process in C, every
  one ended, no number wrong; the saved image resumed twice, and the
  saving Process reads 0 there and 9 in the run that saved.
  Every verifier line reads 0 failures.
- Two of the main session's own expectations were wrong, not the
  product: `usleep` leaves 60 in errno on the Mac though it succeeds (the
  C library's own doing), and a save asked while a terminate is pending
  is refused (the review fixes' rule) and must be asked again.
- Both compilers: a binding with `<errno>` compiled at run time by the
  kernel's compiler reads 9 after `close` of -1; the three wrong forms
  are refused by both compilers in the same words.
- Rows: one call of `labs` 36 ns against the start's 37 the lock-free
  way and 57 against 54 the mutex way (whole nanoseconds, five rounds);
  eight callers' four million calls 39 ms against 39 and 852 against 830;
  the finer rows and `spanpar` above.
- The main session's programs of parts 3 to 4b: 56 launches both ways,
  interpreted and hot, every one as in the follow-up, wrong 0.
- The disassembly diff of the start against the head: 505 of 509
  functions the same, `interpret`, `awayBegin` and `awayEnd` among them;
  the four that differ are the agent's four (`primitive`'s range
  constant, one byte offset in `awayCallsNow`, labels in two
  specializations of `stopWorld`).
- No process left, the tree clean, no token in a kept file.

## Decided by the main session (the owner may reverse each)

1. Recorded with clause P2c not met; `ByteSpan` and `<errno>` stay.
2. A follow-up of this part comes before part 4d: a buffer call and a
   span call write no shared line and take no lock (the counters on each
   worker's own line, a span's root in the worker's own slots), with
   `spanpar` and a plain-buffer row at 1, 2, 4 and 8 callers as its
   rows; and the hot JIT's 2 ns found by leaving suspects out and
   putting them back one at a time. Its step 0 also says in `Foreign
   errno`'s comment that the number means something only after a call
   that failed, and lowers `foreignArgument`'s limit to 6.
3. Spans in the random programs wait for an engine of theirs that reads
   parts.
4. The brief's open questions as built: the names `ByteSpan`, `<errno>`
   and `Foreign errno`; errno set to 0 before the function; the number
   kept for the Process and not saved with an image; calls on the main
   thread a part of their own (4d).

## For the owner, not blocking

The names above, and whether buffer calls from several workers at once
matter enough to fix before the main-thread part (decided yes).

## Not verified

The agent's sanitizer, release, seeded and Linux runs by hand (read, not
repeated); the new Swift tests line by line; `spanNotRooted`'s trap; the
type checker's rows; what code costs the hot JIT's 2 ns; why eight plain
buffer callers do not scale (the shared counters are a suspect, not a
finding); a device or an app.
