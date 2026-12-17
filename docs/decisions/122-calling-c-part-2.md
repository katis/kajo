# 122. Calling C, part 2: buffers

Date: 2026-12-17. Built by a build agent from a6c44ab (the brief and "As
built": `docs/modules/ffi-buffers.md`), then corrected by the main session
in three places ("The main session's check" there), while the owner was
away. The agent's code commits: 09abb12 to 1df9c15; the main session's:
8ba0fcd, 8ec77e0 and 4282f01, which is the final code commit, and
fa3645a, which changes two tests only.

## What is not met, first

- **Five faults were in the hand-back and found by the main session**, with
  its own programs and by asking who else can be there. One in the length
  check: a length that C reads from a cell (`InOutBytes`, as zlib takes it)
  was copied for C and then read again from the heap for the check, so
  another Process writing the cell between the two got C called past the
  buffer (53 to 604 of 300 000 calls of each of four Processes; 34 636
  calls in the test written for it). Four in the exits (step 0 a): a return out of
  an exit block inside another exit block that had begun was dropped and
  the method went on past its own `^` with a wrong value; an exit block
  that a termination ran brought the Process back to life by returning; a
  termination that landed while an exit was being left could be lost
  (shown with the fix taken out: the stopped Process went on in 9 cases of 9, 3 runs of 3); and a
  Process terminated while it gave back the lock of the unwinding's own
  notes waited for itself, after which no Process of the VM could be
  terminated. On the handed-over kernel a program in which Processes
  terminate each other on eight workers cut off about 40 a minute and
  never ended, 3 runs of 3; after the fixes it ends in 0.3 s with none cut
  off, 6 of 6. The second of the four is older than this part.
- **The agent's last tier read `failed=2`** on 1df9c15: the syntax fuzzer
  found a stack overflow in the bootstrap compiler, and the Linux gate's
  loaded piece ended in glibc's "free(): chunks in smallbin corrupted".
  The first is older than the part and fixed here (8ec77e0: a level of
  inlined blocks cost 21 KB of stack in a debug build, so the deepest
  allowed nesting did not fit a 512 KB thread; a release build used 81 KB
  and was never at risk). The second is **not explained**: 0 of 3 on the
  head and 0 of 3 on the start after; not seen again in the main session's tier (0 failed of 780 tests in both pieces).
- **The tier on the final code commit**: `failed=2` in 14 048 s on 4282f01, both failures in tests the main session had added that day: the length test's fixed amount of work ran out a 30 s clock in `swift-test-load`, and the nesting table asked the sanitizer's stack frames for a margin meant for a debug build in `tsan-load`; no product code failed. Both tests were resized in fa3645a, and `swift-test-load` (775 s), `tsan-load` (6005 s) and `test-release` (170 s) ran whole again on it, `failed=0`; the other 22 gates were not run again, because fa3645a changes two test files only.
- **Two no-replies of a serving target** to `protocol.describe` under the
  loaded sanitizer, in two of the agent's tiers. Read as this part's own
  load (a copy test that took 1949 s in that shard, made lighter); not
  shown. None in the main session's tier or in the three gates run again; the cause stays open.
- **A C call holds up the whole VM**: while one Process is in C, a young
  collection, a stop and a host entry wait for it, and a C function that
  waits for another Kajo Process can wait for ever. Older than this part,
  found by its tests; the next part is about nothing else.
- `ensure:` costs about 4.5 ns more interpreted (26.9 to 31.4), the same
  compiled.
- An `ExternalBytes` whose `free` meets a call in progress waits with
  1 ms Delays.
- Tests narrower than the brief's words, each said in the doc: no real
  reuse of a method's number under the cached entry, a free under a call
  shown by a count, the checking mode tried on no system library.

## What was built

- **A buffer of 32 KB or more goes to C where it lies**, with no copy in
  or out: the VM never moves such an object, and a table in the doc says
  for each mechanism that moves, frees or exchanges bytes why it cannot
  meet the call. `crc32` of 1 MiB takes 30 µs from Kajo, as from Swift
  (440 before).
- **A smaller one is copied once, by words**, into the call's own stack up
  to 1024 bytes: 8 KiB 0.54 µs (3.8 before).
- **A binding can say which argument is the length of which buffer**,
  `<length: #n of: #buf>`. `LibZ crc32: 0 bytes: 'abc' length: 100` is now
  a ForeignError and C is not called. Both compilers refuse the wrong
  forms in the same words.
- **`--foreign check`** copies every buffer between guards and reports
  each byte C wrote where it may not, with the function and the argument.
- **C memory cannot be freed under a use**: an address knows the
  `ExternalBytes` it came from and its bounds, and `free` waits for the
  calls in progress.
- **A call costs 83 ns** (100 before): a worker keeps the last binding it
  called.
- **A Process that is terminated finishes the cleanup it has begun** (step
  0 a), so `Mutex>>critical:` and its like no longer leave a lock taken.

## Numbers

A call of `labs` 83.3 ns interpreted by the agent's table, 84.6 by the
main session's (five interleaved runs; its fixes change nothing there);
`crc32` of 1 KiB 171 ns, of 1 MiB 29.9 µs against zlib's 30.3 from Swift in
the same run. 430 of 432 checked functions are the same as the start's,
the dispatch loop among them, by the agent's diff and the main session's;
the two that differ are the primitive table's range and the worker's new
last field.

## Decided by the main session

The owner may reverse each:

- The brief's four questions as built: a termination waits for a begun
  exit block within its bound; a large read-only buffer is copied; no
  compiler warning for a missing length; the checking mode does not stop
  the program.
- The fixes of the five faults are the main session's own, and nobody else
  has read them.
- **The order after this part changed by the owner's word of 2026-12-17**
  ("The Go approach does sound good. Also I do like the structured
  concurrency approach."): next, the VM does not wait for a C call
  (`docs/modules/ffi-leave-vm.md`, briefed with this record), in place of
  the helper thread of `docs/modules/ffi.md`; then a view of a part of a
  buffer; then errno and calls on the main thread; then apps; then
  structures.
- **Task groups** (structured concurrency) are a proposal for the owner to
  read, `docs/modules/task-groups.md`, with the sketches the owner liked
  ("I like it") as its examples; tried as throwaway classes, nothing built.

## For the owner, none blocking

Three questions at the end of `docs/modules/task-groups.md`: what becomes
of plain `fork` (recommended: it stays, groups are what is shown), what a
released app does when a task hits a bug (recommended: the task ends, the
error is logged, the rest lives), and the names.

## Not verified

The agent's sanitizer, release and Linux runs by hand (read, not
repeated); its table of the direct buffer read against the code for the
collections, `become:` and the save, not line by line; a binding in a
long session.
