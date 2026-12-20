# Calling C, part 2: buffers

## Status

Briefed 2026-12-16 by the main session while the owner was away, after
part 1 (`docs/modules/ffi-call.md`, decision 121). It follows from three
questions of the owner the same day: "Is copying buffers mandatory when
passing them?", "Would the C# "pin" work better than the Java approach?",
"Are the buffers on Kajo side memory unsafe?", and from what the main
session answered: big buffers can go to C with no copy, small ones are
better copied, a declared length would catch the commonest mistake, and a
mode that always copies and checks helps while developing. Built by a
build agent ("As built", "The main session's check" and
`docs/decisions/122-calling-c-part-2.md`).

## What it is

    LibZ class >> crc32: crc <UInt32> bytes: buf <ByteArray> length: n <UInt32> ^<UInt32> [
        <cfunction: 'crc32'>
        <length: #n of: #buf>
    ]

`LibZ crc32: 0 bytes: 'abc' length: 100` is a ForeignError and C is not
called. A buffer of 32 KB or more is read and written by C where it lies,
with no copy. A smaller one is copied, faster than now. A C memory buffer
(`ExternalBytes`) cannot be freed under another Process's use.

## What is known

From the reader's facts (`~/kajo-scratch/ffi/buffers/facts.md`, read at
cbb94b0; letters and numbers are its own; check one before building on
it):

- A byte object of 32 761 bytes or more is a run of blocks: old at birth,
  never relocated or compacted (A4, A5). One of 8 KiB to 32 760 bytes is
  old in an ordinary block and can be relocated (A6). Part 1 refuses past
  about 16 MiB (A7).
- Every stop waits for a call, so no scavenge, compaction, `become:`,
  save or final mark runs during one (A8 a). The relocator and the young
  collections do run during one, and a young object can move during a
  call: the main worker's offloaded half, and an object of another
  worker's nursery (A8 b to e). Part 1's doc said a young object does not
  move; that is wrong, and its copies are what makes it harmless.
- **A11 is wrong in one point**, read by the main session: the young
  collectors do check the hazard slots, and wait, spinning, until the
  object is let go (`YoungCollection/Collect.swift:459`). So a hazard
  slot may guard a copy loop, and must not be held across a C call: the
  collector would spin for as long as C runs.
- A byte argument is copied twice, one atomic load a byte, with a Swift
  Array and a malloc for each; an `InOutBytes` is copied out a third time
  to learn its length (B4, C3). A call takes three VM-wide mutex pairs
  (C3). 100 ns and 1577 instructions a call; `crc32` of 1 MiB 448 µs
  where zlib takes 33 to 45 from Swift (C6).
- Both compilers know a binding by a pragma named exactly `cfunction:`;
  one spelled `<cfunction: 'f' length: ...>` is silently an ordinary
  empty method (D2). The VM asks for exactly two arguments of
  `cfunction:types:` (D5).
- `free` can land between an access's check and its C call, and a derived
  address outlives the free (F5, F6). A third slot in `ExternalAddress`
  passes every check of the VM (F7).
- `ensure:` marks itself complete before its block runs, so a termination
  that lands at a poll inside the block skips the rest of it (G1, G2).
  `Mutex>>critical:`, `Semaphore>>critical:`, `Monitor>>critical:` and all
  that use them can so leave a lock taken for good (G4).
- `KajoCompilerTests` can join a binding, the engine and the relocation's
  steps (H4); the tests' holding C function takes no buffer (H5).

## Starting positions (say where one was wrong)

1. **An exit block that has begun is finished.** One fix in the unwinding,
   not one in each class: a termination that finds a frame of `ensure:` or
   `ifCurtailed:` whose block has begun and not ended lets the block run to
   its end (within the unwind budget that exists) and then goes on
   unwinding. `ensure:`'s block still runs once. If the kernel's walk
   cannot do it without a cost on every `ensure:`, the exits that release
   a lock are made safe one by one, as `Monitor>>wait` was (decision 50),
   and the doc says why. What an error or a non-local return inside such
   a block does is not changed, and the doc says what it does.
2. **What is passed where it lies**: a byte object that is a run
   (`Header.isLarge`) and is not read-only, for `ByteArray` and
   `InOutBytes` both. A read-only one is copied, because C could write it.
   No size limit on this path but C's own.
3. **What keeps a direct buffer right**: the object is held for the whole
   call by something a root of every stop (the sender's stack for 173; a
   pending root for 176, whose Array another Process may write), it never
   moves, its run is freed only in a stop, and a stop waits. The doc has
   this as a table: each mechanism that moves, frees, exchanges or reads a
   body, and why it cannot meet the call. What another Process that writes
   the same ByteArray during the call gets is said: mixed bytes, as in C.
4. **The small copy** goes once, heap to C memory, by words, into memory
   that needs no malloc when it is small (a bound on the stack the agent
   measures), and back by words under a hazard slot held for the copy loop
   only. No Swift Array.
5. **The length.** A second pragma, `<length: #n of: #buf>`, one for each
   buffer that has one, the names those of the pattern. Both compilers
   check it in the same words: both names are arguments, `buf` is a
   `ByteArray`, an `InOutBytes` or an `ExternalAddress`, `n` is an integer type,
   or an `InOutBytes` that holds the length as C's own integer (zlib's
   `compress` and `uncompress` take it so; 4 or 8 bytes by its size). The
   compiled method carries the pairs by index. The primitive checks before
   the call that 0 <= n <= the buffer's bytes; for an address made from an
   `ExternalBytes`, the bytes left in it; for another address nothing is
   known and nothing is checked. A length that counts something wider than
   a byte is not in this part.
6. **A pragma that begins with `cfunction:` and is not `cfunction:` is
   refused** by both compilers, and so is `length:of:` outside a binding.
7. **`--foreign check`** (`kajo run`, `kajo test`, a serving `kajo`): calls
   are allowed as with `on`, every byte argument is copied whatever its
   size, with a guard of known bytes before and after it, and a
   `ByteArray` argument's copy is compared after the call with what went
   in. A finding after a call cannot fail the primitive, because the
   function has run: the answer is given, one line names the function, the
   argument and what was written where, and the run line counts it. The
   kernel's tests run under it clean.
8. **An address knows its memory.** `ExternalAddress` gains a third slot,
   the `ExternalBytes` it was made from, or nil for one C gave. `+` and
   `asExternalAddress` keep it, `+` refuses to leave it, and the VM refuses
   an address whose memory was freed. A derived address keeps the
   `ExternalBytes` alive, so the finalizer never runs under one.
9. **A free waits for the uses.** The VM counts the calls in progress on
   an `ExternalBytes`' memory, under the lock that takes its stamp. `free`
   takes the stamp first (no new use begins), then waits until no call
   uses the memory, then frees. A termination still leaks rather than
   frees twice.
10. **The price of a call.** Found once a method and kept beside the
    worker (its last field, never `VMConfig` or `VMState`'s hot part):
    what the table answers, with a word that says when it is stale. The
    blocking region's own two locks are not changed here: that is a
    protocol with a model. They are priced and named.

## Parts, in order

**0. Two steps that are not buffers, each its own commit.**
a. The exits (position 1), with its test first.
b. The state that needs the copy (the test switch `heapPointerPassed`):
   an old small ByteArray held by a call that waits in C while the
   relocation's steps move it, and a young one collected meanwhile. The
   product passes; the broken variant loses C's writes.

**1. Measured**: the call's parts priced (the table, each lock, the
checks, the temporaries, libffi), the copies by size from 1 byte to 1
MiB. What follows may change its order by it; nothing is dropped by it.

**2. The small copy** (position 4).

**3. The direct buffer** (positions 2 and 3; the table before the code).

**4. The length** (positions 5 and 6), the corpus first; the kernel's own
bindings (`LibC`) and the tests' (`LibZ`) declare theirs.

**5. The checking mode** (position 7).

**6. `ExternalBytes`** (positions 8 and 9).

**7. The price** (position 10), then part 1's table measured again.

## Tests (before the code where possible)

- **The exits.** For `Mutex>>critical:`, `Semaphore>>critical:`,
  `Monitor>>critical:`, `Smalltalk registry:`, a bare `ensure:` and
  `ifCurtailed:`: a Process terminated at each poll in turn, from before
  the block to after the exit; the lock is free after, the exit block ran
  once, whole, and the termination ended within its budget. An exit block
  that never ends is still cut off by the budget. They fail on the
  starting commit.
- **The copy is needed**: part 0 b's two, with the broken variant in the
  suite if it can damage nothing, by hand if it can.
- **The copies**: every size from 0 to 130 and around each threshold
  (the stack's bound, 8 KiB, 32 760, 32 761, one chunk), in and back,
  every byte compared; under `scavenge`, relocation at every cycle and
  eight workers.
- **The direct buffer**: C writes into it during a call held while a
  young collection, a marking cycle and a relocation run beside it; the
  bytes are there after. A stop asked for meanwhile waits. Held with no
  other reference than the call's, through 173 and through 176 with the
  Array's slot overwritten during the call. A read-only large object is
  copied and unchanged. An object past 16 MiB. Counted: direct passes and
  copies on the run line.
- **The length**: one past, equal, zero, negative, a LargeInteger; the
  cell of 4 and of 8 bytes; `InOutBytes`; an address inside an
  `ExternalBytes`; two buffers with two lengths; through super and 176;
  the example at the top of this file. The function is not called when it
  is refused (counted in C).
- **Both compilers** agree on each new refusal and on the form; the fuzz
  seed has the pragma; the type checker reads such a binding as before.
- **The checking mode**: a C function that writes one byte past, one
  before, and one that writes into a `ByteArray` argument: each found,
  named and counted, called once; a clean program finds nothing.
- **`ExternalBytes`**: `free` while another Process's call is held in C
  waits for it, and the memory is whole until then (counted in C); a use
  after the free began is refused; `+` past either end; a derived address
  after the free; the finalizer while only a derived address is left;
  `free` terminated at each of its polls.
- **The cached entry**: a binding compiled again, removed, forwarded, and
  resolved by another worker while one holds it cached: the old function
  is never called. A broken variant with no staleness word.
- New primitives take every integer of `ExtremeIntegerTests`, and the VM's
  own objects (a Process, a Semaphore, a class, a method, a Context): a
  list in one test that every later primitive that writes joins.
- Each broken variant is named with the check it fails. A test built
  narrower than its line here is said as narrower.

## The bar

- `crc32` of 1 MiB from Kajo within 10 percent of zlib's own time from
  Swift in the same run; of 1 KiB and a call of `labs` faster than part
  1's, the numbers said.
- `interpret` and every checked function of the hot path the same, or each
  difference named with its reason; `kajo aot`'s objects the start's.
- The A/B beside its control.
- Both kernel test runs at `--verify-level all` right, interpreted and
  under `--jit all`, and one under `--foreign check`.
- The page for the binding's author (`docs/modules/ffi-call.md`'s last
  section) says lengths, what is copied, what is not, and the checking
  mode, and is tried on a function no test uses.
- The core tier `failed=0` on the final code commit.

## Rules of the house that bind here

`docs/PROCESS.md`'s constraints. And from part 1: the first use of a
binding is a path of its own, so each shape is tested on its first call
and its second; a primitive that writes a slot refuses what
`instVarAt:put:` refuses; a thing is marked before it is released; nothing
after a call can fail the primitive.

## Not in this module

errno, calls on another thread or on the main thread, structures,
callbacks, variadic functions, apps and the iPhone, the blocking region's
protocol, a faster `ExternalBytes>>at:`, lengths in wider units, a view
of a part of a buffer.

The view comes later (the owner, 2026-12-16: "What about C# style Spans,
would they help in any way, or would they need structs?"): an ordinary
object that names a ByteArray or an `ExternalBytes`, a start and a length,
accepted where a buffer is, its address computed at the call. This module
leaves room for it: what checks, copies or passes a buffer works on an
object, an offset and a count, not on a whole object.

## Deliverables

The code and its tests, "As built" at this file's end, the author's page
brought up to date, ADR 0017's "Built" note, the files under
`~/kajo-scratch/ffi/buffers/`, the hand-back's map.

## Open questions (build the recommended option)

1. Does a termination wait for an exit block that has begun? Recommended:
   yes, within the budget that exists.
2. Does a large read-only buffer go to C directly when the binding says
   `ByteArray`? Recommended: no, it is copied; past the copy's limit it is
   refused with a line that says so.
3. Is a buffer with no declared length worth a warning from the compiler?
   Recommended: no; the author's page says to declare it.
4. Does the checking mode stop the program at a finding? Recommended: no,
   a line and a count; a program that wants to fail reads the count.

## As built

Built by a build agent from a6c44ab (2026-12-16 and 17). What is not met
comes first and is written last; the parts follow in their order, then the
checks by hand.

### What is not met, said first

- **The core tier reads `failed=2`** on the final code commit 1df9c15
  (`~/kajo-scratch/ffi/buffers/check-4/gates.log`, 11 948 s against check-5's
  12 140), on two gates whose failures are older than this part or not
  reproduced, each counted on both commits under a rule written first:
  `fuzz` (the syntax target found a stack overflow in the
  bootstrap compiler's `genClosure` under nested inlined `ifNil:` and
  `ifNotNil:`; the 1820-byte input crashes the start's fuzz build too, 3 of 3
  on each commit; `fuzz-crash/rule.txt`, `count.txt`), and `linux` (the
  loaded VM piece's random shard ended in glibc's "free(): chunks in smallbin
  corrupted", no test failed; 0 of 3 on the head and 0 of 3 on the start
  after, `linux-abort/rule.txt`, `count.log`; the random programs make no
  foreign call; the abort's log is kept, `tier4-random.log`). Neither is
  fixed here. Before it: the first run (4774837, `check/`) failed
  `native-cc`, this part's (the product module grew from 1241 to 1270 methods
  and 2.6 percent of text, past the size ceiling; moved in f916332 with its
  reason, as part 1 moved it), and `tsan-load` on a test the module did not
  write (`TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest`, no
  reply to `protocol.describe` in 60 s; alone 0 of 3 on each commit,
  `thin-rule.txt`); the second (f916332, `check-2/`) failed this part's held
  direct-buffer test in the plain loaded gate (the call not held in 120 s,
  once; 0 of 30 alone after; reshaped in c436413) and was stopped; the third
  (c436413, `check-3/`) failed `tsan-load` on another no-reply to
  `protocol.describe` (`DevProtocolTests.noSessionWithoutTheToken`) and was
  stopped. The two no-replies are taken as this part's load
  (`describe-rule.txt`, written before the fourth run): the copy test's
  interpreted loop took 1949 s in that shard; 1df9c15 makes the copies
  lighter under the sanitizer and a held fill sleep between its looks, and
  the fourth run had no no-reply. One run; the cause is the load as read,
  not shown.
- **A C call holds up the VM.** Found while writing the held-call tests and
  not this part's to fix: while one Process stands in a C call, a young
  collection that needs that worker's epoch waits for the call to return, so
  other Processes that allocate stall; a stop asked for meanwhile (a marking
  cycle's final mark, a host's inspection) waits for the call and parks every
  other Process at its next poll; a host that enters the VM then (spawn,
  a state read, a turn) waits too. A C function that waits for something
  another Kajo Process does can therefore wait for ever. The tests release C
  from Swift and run with no concurrent marker; the binding author's page
  says it. The next part (calls that block, calls on other threads) owns it.
- **Part 7's price.** A call of `labs` takes 83.3 ns interpreted (99.9 at the
  start, 100.9 in part 1); the bar's "faster than part 1" is met. The
  blocking region's two lock pairs (19 ns, 239 instructions of the 97 the
  cheating build measures) are a protocol with a model and were not changed.
- **The exits cost.** `ensure:` costs 4.5 ns and 69 instructions more
  interpreted (26.9 to 31.4 ns), the same under the JIT (6.0 ns).
- **The second termination.** The first form of part 0 a (09abb12 to
  0fccab7) let a second termination cut the exit block the first waited for;
  found by trying the work after the parts were committed, fixed in f0cbc2d
  with a test that fails on the first form.
- **The A/B.** The fourth tier's (`check-4/ab.txt`, the loop moved from 32 to
  0 mod 64) reads inside the start against itself
  (`~/kajo-scratch/ffi/buffers/ab-control/ab/table.md`: 0.997 to 1.010 at 1
  worker, 0.946 to 1.053 at 8) on every row but two at 1 worker that read
  faster (`st-closures` 0.992, `sends` 0.994), instructions within 0.1
  percent. The first tier's had `st-closures` at 8 workers 1.065, at 1.013 in
  cycles and 1.001 in instructions; not seen again.
- **Tests narrower than the brief's words.** The stale-line test plants the
  state a forward leaves (a line naming another method's oop) through a seam;
  no run reused a freed method's oop for a new binding. The free-while-held
  test counts frees in the test's C library, which keeps every block, so a
  free under the call is a count, not a crash. The checking mode's findings
  are tried on the test library's functions and by hand, on no system
  library. Parts 5 to 7 add features the start has not, so their evidence is
  the broken variants (`usesNotCounted`, `cacheIgnoresGeneration`,
  `lengthsNotChecked`), not a run on the start; part 4's: the start's
  bootstrap compiler built an image with three wrong length pragmas, a
  warning each (`part4/start-accepts/`).
- **A free waits with a timer.** `ExternalBytes>>free` waits for the uses
  with 1 ms Delays, a timed wait only while a call holds the memory.
- **The sanitizer's copies.** Under the sanitizer the copy tests check every
  edge with its neighbours and not the long runs between edges (1df9c15):
  205 s alone where the full list took 434 s, and 1949 s inside the loaded
  shard. The plain gates keep the full list.


### Part 0 a: an exit block that has begun is finished

One fix in the unwinding, in the kernel (`kernel/Methods/BlockClosure.class.st`,
`Context.class.st`, `kernel/Processes/Process.class.st`), and one line in
the VM (`Processes/Debugging.swift`):

- **The flag.** An unwind-marked frame's temp 2 is nil while its protected
  block runs, `true` while its exit block runs and has not ended (begun),
  `#terminate` once a termination waits for that block, and `false` once
  an unwinder took the block or `ifCurtailed:`'s receiver returned (done).
  `ensure:` runs its own block with the flag `true`; every unwinder
  (`Context>>resume:through:`, `restartSendWith:afterUnwinding:`,
  `Process>>unwindToEnd`) runs a pending block through the new
  `Context>>runExit:`, itself unwind-marked: its own flag is `true` from
  its first instruction, and only then does it mark the frame it serves
  done, so a termination before that finds the frame pending and runs the
  block itself, once either way.
- **The termination.** `Process>>terminateUnwinding`, the VM's interrupt,
  first looks for a frame whose flag is `true` or `#terminate` (a second
  termination waits for the block the first waits for). If one is there it
  marks it `#terminate` and answers: the interrupted Process goes on where
  it stood, the block runs to its end, and the frame's own code (`ensure:`'s
  and `runExit:`'s last test, which no send precedes after the block
  returns, so no poll) sets the flag to `false` (ended) and sends
  `terminateUnwinding` again, which unwinds the rest.
  Otherwise it unwinds as before (`Process>>unwindToEnd`, the old body).
  A Process that terminates itself, and the debugger's terminate of a
  stopped Process (`DebugStop>>terminateReplyTo:session:`), call
  `unwindToEnd`, which does not wait: the termination is the block's own act.
- **A wait inside such a block.** The VM rewinds a waiting Process's pc to
  its `wait` send for a terminate too, as it did for a debug stop
  (`interrupt` in `Processes/Debugging.swift`), so a block that was
  waiting when the termination came waits again rather than passing a lock
  it does not hold. A block that never ends is cut off by the terminator's
  bound (`Process>>awaitUnwinding`, `unwindBudgetMs`), counted and
  reported as before.
- **An error and a non-local return inside such a block.** An error is
  handled as anywhere else; the termination still waits for the block. A
  non-local return or an exception's return that leaves a block a
  termination waits for meets the frame's `#terminate` in the unwinder,
  which sets the flag to `false` and terminates the Process instead of
  returning (before this part that termination was lost with the rest of
  the block).
- **What it costs an `ensure:`.** The test after the block (push the flag,
  push true, one compare-and-jump): an interpreted `ensure:` 26.9 ns and 295
  instructions on the start, 31.4 ns and 364 here; under `--jit hot` 6.1 and
  6.0 ns, 159 and 164 instructions (a release `kajo`, one worker, ten
  million `[..] ensure: [..]` against ten million `[..] value`, medians of
  five interleaved runs; `~/kajo-scratch/ffi/buffers/part0/ensure-cost/raw.txt`).
- **Frames it changes.** A stack being unwound now shows a `Context>>runExit:`
  frame between the unwinder and the exit block's frames.
- **Tests.** `ExitTerminationTests` terminates a Process at each poll in
  turn, from before the block to after the exit, for `Mutex`, `Semaphore`
  and `Monitor` `critical:`, `Smalltalk registry:`, a bare `ensure:` and
  `ifCurtailed:`, and an `ensure:` and an `ifCurtailed:` left by a non-local
  return (their blocks run by the unwinder): the lock is free with its one
  signal and a new entry gets in, the exit block ran once and whole, the
  Process ended. On the starting commit seven of eight fail
  (`~/kajo-scratch/ffi/buffers/part0/exits-before-final.txt`: the four locks
  stay taken at the first poll inside their exit, and the three counted
  exits lose their block 33 to 35 times); the bare `ifCurtailed:`, whose
  block only an unwinder runs, passes on both. A second termination one or
  two slices after the first, at each poll of a Mutex's exit, an `ensure:`
  and the two blocks a non-local return leaves
  (`aSecondTerminationWaitsForTheSameExit`): on the first form of this fix
  (0fccab7) the second termination cut the block the first waited for, at 1
  and 33 polls (`~/kajo-scratch/ffi/buffers/part0/twice-before.txt`; found
  by trying the work as the prompt asks, before the hand-back); now at none.
  `DevelopmentTest` has `testTerminateLetsAnExitBlockThatHasBegunRunToItsEnd`
  (fails on the start), `testTerminateCutsOffAnExitBlockThatHasBegunAndNeverEnds`
  and `testTerminateLetsAnExitBlockThatRaisesAndHandlesRunToItsEnd` (an error
  inside the block, handled there, then the block's end). An unhandled error
  inside such a block does what it did: in a development host the Process
  stops for the debugger inside the block, and a terminator's bound then
  cuts it off; in a batch host the error ends the Process.
  `DevelopmentAnswersTests.aCutOffUnwindingIsReportedThroughTheProtocol`
  changes its last step: a waiting Process terminated inside a block a
  debugger's restart began now waits for that block, which never ends, and
  is cut off (it answered unwound before).

### Part 0 b: the state that needs the copy, held

`ForeignCopyNeededTests` (KajoCompilerTests) drives a VM by hand: a call
holds a buffer in C (`kt_hold_fill`, a new function of the tests' library:
held until the test releases it, then `seed + i` written into every byte)
while the buffer moves. Two moves: an old ByteArray of 16 000 bytes (old
at birth, in an ordinary block) moved by the relocation's steps
(`stepBegin`, `stepCopy`, `stepSwitch`) from the test's thread, and a young
one of 1000 bytes in worker 2's nursery, copied by worker 2's own
collection while worker 1 holds the call (the collection copies, then waits
for worker 1's epoch word, which the blocking region keeps; a watcher
thread releases C once the entry names the new body). The product passes
both: the object has C's bytes after the call. The broken variant
`heapPointerPassed` loses them all (16 000 of 16 000 and 1000 of 1000,
`~/kajo-scratch/ffi/buffers/part0/run2.txt`). It damages nothing (the old
body is not reused until the calling worker's epoch passes), so it runs in
the suite as `withTheHeapPointerPassedCsWritesAreLost`. Part 1's sentence
that "a young object is not moved during the call" is wrong, as the brief
said: here a young one is.

### Part 1: the call's parts priced, the copies by size

`~/kajo-scratch/ffi/buffers/part1/` (`run.sh`, `raw.txt`, `read.py`,
`read.txt`; a release `kajo`, one worker, interpreted, five runs each
interleaved, medians, the loop around the call subtracted; Spotlight's
indexer ran beside it at 84 to 100 percent of a core). A cheating build
(`cheat.diff`, never committed) leaves one part of the call out per arm:

| a call of `labs`, interpreted | ns | instructions |
|---|---:|---:|
| the product (the start of this part) | 99.9 | 1541 |
| the cheating build, nothing left out | 92.6 | 1538 |
| without the table's lock and look-up (an unlocked cache) | 89.7 | 1362 |
| without the blocking region (its two `safepointLock` pairs) | 81.1 | 1300 |
| without the call counter | 92.9 | 1534 |
| without the check of who may call | 92.2 | 1529 |
| without the argument's check (the word taken as it is) | 89.7 | 1477 |
| without all five | 73.6 | 1051 |

So the blocking region is the dearest of the parts named (12 ns, 238
instructions), the table's lock and look-up 3 ns and 176 instructions
(the arm still copies the entry, whose `String` and two arrays are retained
and released), the rest under 3 ns each; 74 ns remain with all five gone:
the primitive send, the two temporary allocations, the engine's closures,
libffi (11 to 13 ns in decision 101's experiment), the answer and the
entry's copy.

`crc32` by size, from Kajo against zlib called from Swift in the same run
(the bytes copied in byte by byte, one relaxed atomic load each, into a
Swift Array, then into malloc'd memory). The bench program fills its
buffer once, interpreted, before its loop; that fill's time, measured on
its own (`fill-raw.txt`, `fill-read.txt`), is taken out of every row
(part 3's measurement found it: it was 69 µs a call of the 1 MiB row, and
the first reading of this table had it in):

| bytes | Kajo ns | zlib from Swift ns | Kajo's extra, ns a byte |
|---:|---:|---:|---:|
| 1 | 230.9 | 2.8 | 228 |
| 16 | 238.8 | 11.1 | 14.2 |
| 128 | 290.2 | 16.2 | 2.14 |
| 1024 | 660.6 | 46.2 | 0.600 |
| 8192 | 3 815 | 247 | 0.435 |
| 32 768 | 14 445 | 939 | 0.412 |
| 262 144 | 110 808 | 7 414 | 0.394 |
| 1 048 576 | 440 132 | 29 264 | 0.392 |

A byte argument costs about 130 ns more than an integer one before any
byte is copied (the Array and the malloc), then 0.39 to 0.44 ns a byte;
zlib's own `crc32` takes 0.028 ns a byte. The order of the parts stands:
the copy (part 2) and the direct buffer (part 3) are where a buffer's
time is, the cache of part 7 can take the table and the entry's copy, and
the blocking region's locks are a protocol this module does not change.

### Part 2: the small copy

`Sources/KajoVM/Foreign/ForeignCall.swift`: a byte argument (`ByteArray`,
`InOutBytes`, `CString`) is copied once, heap to C memory, by words
(`foreignCopyIn`): the body is read through the state word just loaded,
each word a relaxed atomic load as the relocator and the young collectors
read it, the last word whole (a body is whole words), into room rounded up
to words. No Swift Array. A `CString`'s NUL is looked for in the copy. The
room is the call's stack arena (`ForeignArena`, 1024 bytes, used by the
arguments in order) while it lasts, else malloc'd for that argument and
freed after the call. The bound is Swift's: a temporary of 1024 bytes or
less is on the stack (2 to 7 ns for 8 to 256 bytes), one of 1025 bytes or
more is malloc'd (21 to 22 ns for 8 bytes either way), so a larger arena
buys nothing (`~/kajo-scratch/ffi/buffers/part2/stack2.txt`). The copy back
of an `InOutBytes` (`foreignCopyBack`) is by words, relaxed atomic stores,
then the last bytes one by one, under hazard slot 0 held for the loop only:
under the hazard neither the relocator nor a young collector moves the
body (both check the slots after their CAS and wait), so no post-store
check is needed, as for primitive 38's copy; the padding past the object's
last byte is never written. `HeapAtomics.swift`'s rule names both.

Measured as part 1 (`~/kajo-scratch/ffi/buffers/part2/`, `raw.txt`,
`read.txt`; the same images and Swift reference):

| bytes | Kajo ns before (part 1) | Kajo ns now | zlib from Swift |
|---:|---:|---:|---:|
| 1 | 230.9 | 134.9 | 2.6 |
| 128 | 290.2 | 136.2 | 15.9 |
| 1024 | 660.6 | 167.9 | 45.3 |
| 8192 | 3 815 | 563 | 243 |
| 32 768 | 14 445 | 1 741 | 919 |
| 1 048 576 | 440 132 | 58 767 | 29 181 |

(The fill of the bench's buffer taken out, as in part 1's table.)

A call of `labs` is unchanged (99.0 ns, 1547 instructions).

Tests (`ForeignCopyTests`): every size from 0 to 130, 1000 to 1040 (the
arena's bound), 8184 to 8200, 32 750 to 32 770, 65 536, 262 136 to 262 152
(one chunk) and 1 MiB: a `ByteArray` read by C byte by byte (`kt_fill_check_in`),
an `InOutBytes` read and written by C (`kt_fill_check`) and every byte read
back, a `CString`'s length, and two buffers in one call, the second past the
arena (`kt_fill_check2`); plain on one Process, and on eight Processes of
eight workers under the `scavenge` stress and under a marking cycle at every
scavenge with relocation at every cycle (12 129 objects relocated in the
run of `tests-3.txt`), a shorter list of sizes each. 0 bytes wrong in each.
No broken variant of the copy loop itself was built: the copy's need is
held by part 0 b's test and its variant.

### Part 3: the direct buffer: why the address stays right (written before the code)

What is passed where it lies: a `ByteArray`, `String` or `Symbol` (type
`ByteArray`) or a `ByteArray` (type `InOutBytes`) that is a run
(`Header.isLarge`: 32 761 bytes or more) and is not read-only. Its
address (`bytesBase`) goes into the argument's slot; nothing is copied in
or back. A read-only one is copied (C could write it) and past the copy's
limit (`Header.longBytesFrom`, 16 777 208 bytes) refused with a line that
says why. A `CString` is always copied (it needs its NUL).

Who holds the object for the whole call: for primitive 173, the sender's
stack, where the arguments are (a root of every stop, rewritten by a
forward); for 176 (the body of a binding, its arguments in an Array that
another Process may write during the call), a pending root registered for
each argument passed directly before the call and given back after it
(as part 1 did for an `InOutBytes`).

Every mechanism of the VM that moves, frees, exchanges or reads a body,
and why it cannot meet a direct buffer while C holds its address (the
code read at a6c44ab; facts A4 to A12 of `~/kajo-scratch/ffi/buffers/facts.md`):

| mechanism | what it does to a body | why it cannot meet the call |
|---|---|---|
| module 4's scavenge (stop-the-world) | copies young bodies | a stop: `stopWorld` waits for every worker inside the VM, and a worker inside a call is inside a primitive; and a run is old at birth, never young (`LargeObjects.swift`) |
| a full collection, the oracle's mark-sweep | frees dead bodies, frees whole runs (`freeBlockWithoutLiveBody`, `freeRun`) | a stop; and the object is held by a root |
| compaction | moves bodies | a stop; and it pins every live run's blocks (`Compaction.swift`: a live run is never a source or a destination) |
| `become:` both ways, a one-way `become:`, a reshape, a forward | exchange or redirect entries | a stop (`InterpreterState`, `Become.swift`); after the call an oop read again may name another body, and the copies back read the object again from its root |
| the save (snapshot) | reads every body (a memcpy of blocks) | a stop, the save's hold first |
| the final mark, the stop verifiers, the heap verifier | read headers and slots | at a stop |
| the relocator (module 6, concurrent) | moves old bodies of selected blocks | never selects a run (`Relocator.swift`: `if heap.isRun(b) ... continue`) |
| the young collectors (module 7, concurrent: an owner's own, the main worker's offloaded half, another worker's nursery) | copy young bodies | a run is never young |
| the epoch frees of evacuated blocks | free blocks the relocator emptied | a run is never evacuated |
| the lazy sweep and its apply | free dead entries; free empty blocks and dead runs | entries only of objects unmarked at the cycle's snapshot (the object is reachable from the call's root, or was allocated during the cycle, which is marked); blocks and runs only in the apply's stop (`freeDeadBlocks`, "World stopped") |
| the concurrent marker | reads pointer slots | a byte object has none; its body's bytes are never read |
| the young barrier, the SATB barrier, the post-store check | read and redo slot stores of pointer objects and of objects RELOCATING | a run is never RELOCATING; byte stores run no barrier |
| the VM's end (`VM.destroy`) | unmaps the heap | joins every worker first, and a worker inside a call is joined after it returns (decision 121, D18) |
| another Process that reads or writes the same object during the call (`at:`, `at:put:`, primitive 38, the long byte primitives) | relaxed atomic byte loads and seq_cst byte stores on the body | not a mechanism of the VM: it races with C as two threads of a C program would, and gets mixed bytes; the doc for the binding's author says so |
| `beReadOnly` from another Process during the call | sets the read-only bit | C's writes into a direct `InOutBytes` still land (C does not ask); a copied one is not written back (part 1's rule, unchanged) |

Since calling C, part 3 (`docs/modules/ffi-leave-vm.md`, "Part 2: the
table") no stop waits for a call: the rows above whose reason is "a stop"
(the scavenge, a full collection, compaction, `become:`, reshape, forward,
the save, the verifiers, the VM's end) have their new reasons there (a root,
the pins of runs, a refusal of a held body, the save's wait for calls, the
close that gives up).

So the address C holds stays the object's body for the whole call, and C's
plain reads and writes meet no access of the VM's own. This is a new plain
access to byte bodies, and `HeapAtomics.swift`'s rule names it in the same
commit as the code.

### Part 3 as built

`foreignArgument` (`Foreign/ForeignCall.swift`): a `ByteArray`, `String` or
`Symbol` for a `ByteArray` and a `ByteArray` for an `InOutBytes` that is a
run and not read-only is passed where it lies (`foreignDirect`: the body's
address; nothing copied, nothing written back), with no size limit (a long
byte object past 16 MiB too); a read-only run is copied, and past the
copy's limit refused: "a read-only byte object past 16777208 bytes (one is
copied, and past that refused)" (open question 2's recommended answer). For
176 every argument passed where it lies is held by a pending root for the
call, as an `InOutBytes` is; by the table above the root is a second net
(only a stop frees a run, and no stop runs during a call). The run line
counts `foreignDirect` and `foreignCopied` (byte arguments in calls made).
`HeapAtomics.swift`'s rule names the plain access.

Measured as part 2 (`~/kajo-scratch/ffi/buffers/part3/raw.txt`,
`read.txt`): `crc32` of 1 MiB from Kajo 30.2 µs where zlib from Swift takes
29.2 to 30.6 (1.03 of its fastest run; part 1 440 µs); of 256 KiB 7.66 µs
(7.26); of 32 KiB 1.09 µs (0.92); 1 KiB 177 ns (part 1 661); a call of `labs`
101.4 ns.

Tests (`ForeignDirectTests`): runs of 32 761, 40 000 bytes, 1 MiB and 16 MiB
+ 17 (and 32 760, copied) read and written by C, every byte compared (past
1 MiB C fills and checks every byte and Kajo reads every 4099th back: an
interpreted loop over 16 MiB takes minutes under the sanitizer), the run
line counting 9 passed directly and 2 copied; a read-only run copied
and unchanged by a C function that writes into its copy (a binding that
declares `ByteArray`), refused as an `InOutBytes`, refused past 16 MiB; a
direct buffer of 40 000 bytes held in C (`kt_hold_fill`) while six Processes
allocate and a stop is asked for from another thread: the stop does not
return while the call is held and returns after, C found the bytes whole
before and after its hold (`kt_hold_fill_found_after`), and C's bytes are
in the object; the same buffer held by nothing but the call, through 173
(an expression's value) and through 176 (an Array whose slot another
Process overwrites while C holds it), with three Processes allocating:
whole before and after the hold, C's bytes in it after (`tests-6.txt`,
`tests-8.txt`). The broken variant `directForAny` (every non-read-only byte
object passed where it lies, a short one too) loses C's writes in part 0 b's
two held states (16 000 of 16 000, 1000 of 1000; `broken-1.txt`).

Narrower than the brief's line: no marking cycle or relocation runs beside
the held call in these tests. A marking cycle's final mark and every stop
wait for the call; with the stresses on, none began while the call was held
(`cyclesBegunWhileHeld=0`); the young collections that do run beside it
copy and then wait (below). The relocator never selects a run, so a
relocation beside a direct buffer cannot touch it by construction; that is
argued in the table, not tested.

Found here, not this module's to change (the blocking region's protocol):
a young collection that runs while any worker is inside a C call copies
its survivors and then waits for that worker's epoch word before it reuses
its eden, and the blocking region keeps the word for the call's length (it
"may hold a body pointer"; `waitEpoch` in `YoungCollection/Collect.swift`).
So while one Process stands in a C call, every other Process that fills its
nursery waits for the call to return, and a Process that would end the call
(a C function that waits for something another Process does through C)
can deadlock with it once its own nursery is full. With this part no
argument of a call is a body pointer the epoch protects (copies are in C
memory, runs never move), so the call's blocking region could leave the
epoch alone; that is a change to a concurrent protocol, with a model
first, and it is the next part's question. The held tests here allocate
nothing in the Process that releases C, and the host's own thread takes no
turn and asks no Process's state while C holds: each of those would park in
a stop that waits for the call. Since c436413 the held test's call and its
churn are forked by one Process (the memory test's shape) and its failure
prints every live Process with its frames: in the second tier's loaded plain
gate the first form's call was not held in 120 s, once, with nothing said
of where it stood, and 0 of 30 runs beside twelve loops failed after
(`~/kajo-scratch/ffi/buffers/thin2/`); the new shape passed 30 of 30 there
and the third and fourth tiers' plain gates.

### Part 4: the length

A binding says which argument is the length of which buffer:
`<length: #n of: #buf>`, one for each buffer that has one, the names those
of the pattern. Both compilers state the rule in the same words and order
(`Compiler.foreignForm` in `Sources/KajoCompiler/Compiler.swift`,
`Compiler>>foreignForm:` in `kernel/Compiler/Compiler.class.st`):

1. any method: a pragma that begins with `cfunction:` and is not
   `cfunction:` is refused, "cfunction: is a pragma of its own" (so
   `<cfunction: 'f' length: ...>`, which part 1 compiled as an ordinary
   empty method, and a written `<cfunction:types: ...>` or
   `<cfunction:lengths: ...>`);
2. a method that is not a binding: `length:of:` is refused, "length:of:
   belongs to a binding";
3. in a binding, after part 1's checks, each `length:of:` in order: "length:of:
   takes two argument names as Symbols", "length:of: names arguments of the
   binding", "length:of: names two arguments" (the same one twice),
   "length:of:'s buffer is a ByteArray, an InOutBytes or an
   ExternalAddress", "length:of:'s length is an integer type or an
   InOutBytes", "a buffer has one length" (one length may serve two
   buffers, as `memcpy`'s `n`).

The compiled method keeps `cfunction:types:` as before and, when there are
lengths, `cfunction:lengths:` with the C name and an Array of pairs by
argument index from 1 (buffer, length); `length:of:` itself is not kept.
`Foreign class>>consumesPragmas` names the new pragma. The VM reads the
pairs again as the compilers' rule states them (`foreignLengths`): a pragma
that does not fit is a refusal of the binding, never trusted, since a
method's literals are not verified when it is made.

The primitive (173 and 176), after every argument's own check and before
the call (`foreignLengthRefusal`): 0 <= n <= the buffer's bytes, where n is
the length argument's value or the C integer an `InOutBytes` cell holds (4
or 8 bytes by its size, little-endian; another size is refused); a
`ByteArray` or `InOutBytes` buffer's bytes are its size. An
`ExternalAddress` buffer is not checked in this part (part 6 adds the bytes
left in an `ExternalBytes`). A refusal counts in `foreignRefused`, calls
nothing, and the body raises a ForeignError that says "argument 3 of crc32
(the length of argument 2): 100 bytes where the buffer holds 3".

The kernel's bindings declare theirs: `LibC copyInto:from:size:` and
`copyTo:from:size:` (`n` of both buffers), `LibZ crc32:bytes:length:`,
`compress:length:from:size:` and `uncompress:...` (the cell of `dst`, `n` of
`src`). `ForeignTest>>testALengthPastItsBufferIsRefused` is the example at
the top of this file.

Tests: `ForeignLengthTests` (one past, equal, zero, negative, a LargeInteger
of 8 bytes, one past 8 bytes; a cell of 4 and of 8 bytes and of 5; an
`InOutBytes` buffer; two buffers with two lengths, each refused by its own
argument; through 176 and through super (an override in `FTSub`): each
answer right and each refusal's words, with the C calls counted, 0 for
every refusal; the broken variant `lengthsNotChecked` calls C with 11 of 10
bytes), and the rule's nine refusals compiled by both compilers, the words
the same (on a6c44ab the bootstrap compiler built an image with three of
them, each a warning that no class consumes the pragma;
`~/kajo-scratch/ffi/buffers/part4/start-accepts/`). The corpus has 16 entries more (four accepted forms,
twelve refused), both compilers agree on all 220; the syntax fuzzer has
the seed `LibZ-length.class.st`. The type checker reads a binding with
lengths as before (`TypeCheckerTest>>testABindingReadsItsCTypes` over
LibZ's `crc32:`, which now declares its length; the tools' 379 tests pass).
The address in an `ExternalBytes` is part 6's test.

### Part 5: the checking mode

`kajo run`, `kajo test` and a serving `kajo` take `--foreign check`: calls
are allowed as with `on`, and every byte argument (`ByteArray`,
`InOutBytes`, `CString`) is copied whatever its size, a run too
(`foreignCopyChecked`): malloc'd, 64 bytes of a known pattern before it,
the bytes (and a C string's NUL), 64 more right after them, and for a
`ByteArray` or `CString` a copy of what went in. After the call
(`foreignCheckAfter`) each guard byte that changed and each byte C wrote
into a buffer it may only read is a finding: the answer stands (the
function has run, so nothing after it fails the primitive), the host gets
one line naming the function, the argument, its type and size and what was
written where ("kajo: foreign check: memset argument 1 (InOutBytes, 10
bytes): 1 byte written after its end (from +0 to +0)"), `kajo` writes it on
standard error, and the run line counts it (`foreignFindings`). Refusals are
the same as without the mode (a read-only object past 16 MiB is still
refused), so a program that runs under it runs without it.
`ForeignConfig.checking` and `report` carry it from the host. `kajo test`
prints a line of the calls' counters (`kajo test: foreign=check
foreignCalls= ... foreignFindings=`), from the gc summary event, which has
them now.

By hand (`~/kajo-scratch/ffi/buffers/part5/byhand/runs.txt`): a binding of
the C library's `memset` with no declared length sent 11 bytes of a 10-byte
buffer, under `kajo run --foreign check`: the line above and
`foreignFindings=1`; the same program with 10 bytes: no line,
`foreignFindings=0`.

Tests (`ForeignCheckTests`): `kt_over` (one byte past, a buffer of 10 bytes
and a run of 40 000), `kt_under` (one before) and `kt_write_ro` into a
`ByteArray` and a `CString`: each found and named in one line, counted once,
the function called once (counted in C), the answer standing; part 2's copies
at every size of the stress list and a run under the mode: nothing found;
outside the mode no line and a run passed where it lies.

### Part 6: `ExternalBytes`

**An address knows its memory.** `ExternalAddress` has a third slot,
`memory`: the `ExternalBytes` it was made from, or nil for one C gave (an
`ExternalAddress` answer is made with the slot nil; an `ExternalBytes`' own
is itself). `+` and `asExternalAddress` keep it; `+` refuses an Integer it
is not, and an address made from an `ExternalBytes` may not leave it (from
its first byte to just past its last: "an address outside its ExternalBytes
(65 of 64 bytes)"). The VM (`foreignMemory`) reads the slot of every
address argument: an `ExternalBytes`-shaped memory (slots address, stamp,
memory, size, cell) whose stamp or whose cell's stamp is no longer this
launch's is "an address of freed memory", an address outside it is
refused, anything else in the slot is refused; and a declared length of
such an address is checked against the bytes left from it to the
memory's end (part 4's rule, completed here). A derived address holds its
`ExternalBytes`, so the finalizer (an Ephemeron keyed by it) never runs
while one is left.

**A free waits for the uses.** The VM counts the calls in progress on each
`ExternalBytes`' memory, keyed by its cell, under the lock that takes the
cell's stamp (`ForeignState.beginUses`, `endUses`; primitive 178, `Foreign
primUses: aCell`, answers the count). A call begins its uses after every
check and before the call, and is refused (nothing called) when any cell's
stamp is gone. `ExternalBytes>>free` takes the stamp first (primitive 177:
no new use begins), then waits, with 1 ms Delays, until no call uses the
memory, then frees. A termination anywhere in `free` still leaks rather
than frees twice (part 1's every-poll test passes as it did).

Tests (`ForeignMemoryTests`): `free` while a call (`kt_hold_fill` on the
address `b + 0`) holds the memory in C: no free is counted in C while it is
held (the tests' counting C library keeps every block, so a free under the
call would be a count, not a crash), one after; C finds its 64 bytes whole
before and after its hold; a use begun after the free took the stamp is
refused. The broken variant `usesNotCounted` (the uses not counted): the
free runs under the call (counted 1 while held). `+` past either end, `+`
inside, `asExternalAddress` keeping the memory, a length of 60 and of 61
from `b + 4` in 64 bytes, a derived address after the free (refused, plain
and through `asExternalAddress`); the finalizer not running while a derived
address is left and freeing once after it goes (counted in C). Primitive
178 is in `ExtremeIntegerTests`; `ForeignTest>>testTheForeignPrimitivesThatWriteRefuseTheVMsOwnObjects`
is the list the brief asks for: each primitive of calling C that writes a
slot (now 177) refuses a Process, a Semaphore, a class, a method and a
Context, which stay as they were, and 178 answers 0 for each.

Found while writing these tests, and said for the binding's author: while
one Process stands in a C call, a stop asked for meanwhile (a marking
cycle's final mark, a host's inspection, a host entering the VM to spawn
or to read a Process's state) waits for the call and parks every other
Process at its next poll. So a C function that waits for something
another Process does can wait for ever once any stop is asked for; the
tests here release C from Swift and enter the VM for nothing while C holds.
The suites that use the tests' C library's globals (its call count, its
hold, its counted frees) run one at a time, nested in one serialized parent
suite, `ForeignCSuites`, part 1's `ForeignCallTests` and
`ExternalBytesFreeTests` among them.

### Part 7: the price, and what makes a cached entry stale (written before the code)

A worker keeps the last binding it called beside it (`Worker.foreignCache`,
the worker's last field): the method's oop, the table's entry for it and a
generation word read when the line was filled. A call whose method is the
line's and whose generation is still the table's uses the entry with no
lock, no look-up and no copy of it; any other call looks up as before and
fills the line. The line is the worker's own, written by its own thread
only. The events that can make a line name the wrong function, each read in
the code at b661e4e:

| event | what it does to the method and its entry | why the line cannot call the old function |
|---|---|---|
| a binding compiled again (`compile:`, the install primitive) | a new method with its own oop; the old method keeps its entry while the table's pending root holds it | the new method misses the line (another oop); the old one, while anything still sends it, is still the old binding and calls its own function, as without the cache |
| a binding removed (`removeSelector:`) | the method leaves its class; the table's root keeps it, so its oop is never freed or given to another method while the table holds it | the line names a live method that is still that binding |
| a binding forwarded (a reshape's `redefine`, the seam `VM.forwardMethods`; both through `becomeForward`, then `forwardPendingRoots`) | every reference to the old method names the new one; the old oop's entry is freed in the stop and may be given to any new method afterwards | `forwardPendingRoots`, inside the stop, bumps the generation; every worker resumes after it and its next call finds the line stale and looks up |
| an entry retired (`insert`, an entry whose root no longer names its method) | its root given back, its entry number free afterwards | only after a forward, which bumped the generation; `insert` bumps it too |
| another worker resolves a binding (`insert` of a new entry) | a new entry for a method the line does not name, or for the line's own method only after a miss that left the line empty for it | `insert` bumps the generation; a worker that has not yet seen the bump holds a line for another method, which stays right |
| a method's death (a final mark's stop) | cannot happen to a method the table holds (its root); a method the table does not hold was never in a line | the line is filled only from the table |
| a `become:` of a method | refused (a method is sealed) | |
| the VM's end, a saved image loaded | a new VM, new workers, empty lines | |

The broken variant `cacheIgnoresGeneration` uses the line whenever its
method matches. Its test holds the state a forward leaves: a line that
names a method oop with another binding's entry, as an entry freed by a
forward and given to a new binding would.

### Part 7 as built: the price

`foreignCall` reads the worker's line (`Worker.foreignCache`, its last
field; `ForeignCacheLine`: the method, the generation, the entry unretained,
two counters) and uses it when its method is the one the worker runs and
its generation is the table's (`ForeignState.generation`, a relaxed
`Atomic`, bumped by every `insert` and by `forwardPendingRoots` in every
forwarding stop); otherwise it looks up as before and fills the line with
the generation read before the look-up. `ForeignEntry` is now an object, so
the line names it with no copy and no count; the table and its retired list
hold every entry it published until the VM's end. `ForeignState` reads the
host's switches and the checking mode once, at the VM's start. Primitive
176 (a binding's body) looks up as before. The blocking region's two
`safepointLock` pairs are not changed (a protocol with a model); they are
the dearest part left.

Measured (`~/kajo-scratch/ffi/buffers/part7/`, `raw.txt`, `read.txt`,
`arms-raw.txt`, `arms-read.txt`; as part 1):

| a call of `labs` | ns | instructions |
|---|---:|---:|
| part 1 of calling C, interpreted (its `part7/read.txt`) | 100.9 | 1577 |
| part 1 of calling C, `--jit hot` | 99.1 | 1613 |
| the start of this part, interpreted (`part1/read.txt`) | 99.9 | 1541 |
| now, interpreted | 83.3 | 1423 |
| now, `--jit hot` | 80.9 | 1465 |

Part 1's table measured again on this code with a cheating build
(`part7/cheat.diff`, never committed; its own reads of the arm cost 14 ns,
so the arms are read against its "nothing left out"): nothing left out 97.2
ns and 1506 instructions; without the blocking region 78.0 (19 ns, 239
instructions); without the argument's check 87.5 (10 ns, 87); without the
counter or the check of who may call, within 2 ns; without all four 69.4.
The table's lock and look-up are gone from the call (the line). What is
left besides the blocking region: the primitive send, the stack arena and
the two temporary allocations, the engine's closures and libffi.

`crc32` from Kajo against zlib from Swift in the same run, the fill taken
out: 1 byte 126.9 ns (part 1 230.9), 1 KiB 170.7 (660.6), 32 KiB 1 077
(14 445; zlib 953), 256 KiB 7 656 (110 808; zlib 7 542), 1 MiB 29.9 µs
(440.1 µs; zlib 30.3 µs in this run, 29.2 to 30.6 in the others): the bar's 10 percent is met (0.99 of zlib's time in this run, 1.03
in part 3's).

Tests (`ForeignCacheTests`, a VM driven by hand so each call runs on the
worker the test names): a forward of the echo binding (the seam
`VM.forwardMethods`, as a reshape forwards) moves the generation (3 to 4);
worker 1's line is then planted to name the xor binding's method with the
echo's entry, as the forwarded method's freed oop given to a new binding
would: the xor call is looked up again and calls `kt_u64` (one fill); the
broken variant `cacheIgnoresGeneration` calls `kt_echo_u64`, the old
function (no fill). Another worker's resolution makes worker 1's line stale
and it is filled again with the same entry. A binding compiled again and a
binding removed are part 1's `aBindingReplacedCallsItsNewFunction` and
`ForeignSuperTests`' removal, which pass with the line (a new method is
another oop; a removed one stays the binding it was while the table holds
it).

### The checks by hand on the final code commit

The product's code is the same from 088e259 to 1df9c15 (4774837, c436413
and 1df9c15 change tests and the tests' C library only, f916332 a gate
script); the checks ran on 088e259 unless said
(`~/kajo-scratch/ffi/buffers/gates/byhand.log`, each line with its commit and
time). The new suites in a release build ran again on 1df9c15
(`release-new-3.txt`, rc 0); under the loaded sanitizer they ran in the
fourth tier's `tsan-load` on it.

- The disassembly diff (`disasm/final-out/list.txt`, 01:58 to 02:00): 432
  functions compared, 430 the same, `interpret` among them. Two differ, each
  for a named reason: `primitive(_:_:_:)`, whose range of the foreign
  primitives' case is 173...178 (one compare, 4 to 5); `Interpreter.init`,
  which zeroes the worker's new last field, `foreignCache`. After part 3: 432
  of 432 the same.
- `kajo aot`'s objects (`gates/aot-compare.txt`): six kernels, each object and
  its excluded list the start's byte for byte.
- The kernel's tests at `--verify-level all` (`gates/kernel-verify.log`, on
  088e259, 01:24 to 01:43): 285 of 285 interpreted (`verifies=2161`), under
  `--jit all`, and interpreted under `--foreign check` (`foreignFindings=0`);
  the tools' tests 381 of 381.
- `just ios-check`, `just apps`, `just new-check`: rc 0 (Xcode 27.3).
- `just seeded` (stdin `/dev/null`): rc 0, the default `kajo` holds none of
  the scheduler. `just model-check`: rc 0.
- The new suites under the sanitizer beside twelve loops: 55 tests and 7 in
  2354 s on 088e259 and 1481 s on 4774837, 12 loops alive at the end, no
  report; the largest margins `foreign.copies.plain` 899 and 434 of 3000 s.
  In a release build: rc 0 on both.
- The Linux pieces (`gates/linux.txt`, on 4774837): build, kernel-test (285
  of 285 at `verify=all`), vm-tests and vm-tests-load (780 tests, 12 of 12
  loops alive), rc 0; `KajoVM` 39 warnings, as before the part.
- The kernel-mode syntax fuzzer for 600 s with the new seed
  (`gates/fuzz-syntax-kernel.txt`): libFuzzer build ok, `INITED` at run 3673,
  38 952 runs, 452 new units, no crash.
- The A/B's control (`ab-control/ab/table.md`, the start against itself) and
  the tier's A/B, read above.

## The main session's check

Under a rule written before the build agent began
(`~/kajo-scratch/ffi/buffers/verify/rule.txt`), with programs of its own
(`verify/<name>/src`, `verify/run.sh`). The record is
`docs/decisions/122-calling-c-part-2.md`. Where a sentence of "As built"
above and one here differ, this one is later.

- **The length that is checked is the one C reads** (8ba0fcd). The check
  read a length cell from the heap after it had been copied for C;
  `verify/cell` has one Process pass a cell that others write, to a
  function that says whether it was given more than the buffer holds: it
  was, 53 to 604 times in 300 000 calls of each of four Processes.
  `foreignLengthRefusal` now reads the arguments as they were made ready:
  an integer's word, the cell's copy, the bytes left that the address was
  checked with. `theLengthThatIsCheckedIsTheOneCReads` read 34 636 calls
  past the buffer before and 0 after.
- **The exits** (4282f01), four faults, each with a Process terminated at
  every poll (`anExitLeftByAReturnInsideAnotherKeepsItsValueAndItsTermination`,
  three programs with no, one and two slices before a second termination,
  and `notesRun`):
  - an unwinder that met an exit a termination waited for answered the
    termination in place of its return, so when an exit further out had to
    end first the method went on past its `^` (35 of 131 polls, and 57 of
    157 for an exception's return);
  - an exit block run by `unwindToEnd` could return out of it, and the
    Process lived on (35 of 137 polls; on the start too);
  - a termination between an unwinder's passing a begun exit and its
    cutting the stack waited for a block that would never end
    (shown with the fix taken out: the stopped Process went on in 9 cases of 9, 3 runs of 3);
  - `terminateUnwinding` noted the block it waits for under a Mutex, and a
    Process interrupted between the two steps of that Mutex's own exit
    waited for itself (1 of 14 polls; every later termination then hung).

  As built now: `Context>>leaveExit` marks an exit frame left for good
  (temp 3) and only then asks whether a termination waits for it;
  `terminateUnwinding` passes marked frames; the return goes on when the
  termination now waits further out; `unwindToEnd` runs exits through
  `Context>>runExitTerminating:`, marked from the start as one a
  termination waits for; `Unwinding class>>noteWaiting:for:` makes no note
  while its lock is between two owners (`Mutex>>isHandedOver`).
- **The fuzzer's crash** (8ec77e0): `StackDepthTests` gained the shape it
  lacked (`inlinedBlocks`, `inlinedInClosures`): 715 KB at the nesting
  limit in a debug build before, 389 KB after; each branch of the code
  generator's two large functions is a function of its own. The input no
  longer crashes the fuzz build (3 of 3), and 301 s of fuzzing found
  nothing. The images built before and after differ only in the few bytes
  in which two builds by one compiler differ (a dead object's stale bytes,
  on the Mac too, where decision 63 had seen none).
- **The main session's own two tests** failed the tier and were sized again
  (fa3645a): the length race makes 2000 refusals and not 20 000 (21 s alone
  under a 30 s clock), and with the old check put back it reads 2991 to 3391
  calls past the buffer, 10 runs of 10, with the fix 0 of 10; the stack
  table asks of ThreadSanitizer's frames only that the deepest input fits
  (494 272 of 524 288 bytes; 388 840 in a debug build).
- **What held**: 67 sizes copied both ways with the bytes after the end
  untouched, a 12 MB buffer held by nothing but its call while four
  Processes allocate (60 hashes right), C memory used by three Processes
  and freed by two at once (40 rounds), a binding compiled again 1500
  times while eight Processes call it (no old function called), every
  primitive given a Process, a Semaphore, a class, a method and a Context.
- **The disassembly** of a6c44ab against 8ec77e0: 432 functions compared,
  430 the same, `interpret` among them. 4282f01 changes the kernel only.
- **The core tier on 4282f01** (`~/kajo-scratch/ffi/buffers/check-5/gates.log`):
  `failed=2` in 14 048 s on 4282f01, both failures in tests the main session had added that day: the length test's fixed amount of work ran out a 30 s clock in `swift-test-load`, and the nesting table asked the sanitizer's stack frames for a margin meant for a debug build in `tsan-load`; no product code failed. Both tests were resized in fa3645a, and `swift-test-load` (775 s), `tsan-load` (6005 s) and `test-release` (170 s) ran whole again on it, `failed=0`; the other 22 gates were not run again, because fa3645a changes two test files only.

2026-12-20, calling C, part 4c (`docs/modules/ffi-views-errno.md`): the
sentence above "Deliverables" that says what checks, copies or passes a
buffer works on "an object, an offset and a count" was not true of the code
until that part; the functions had an object and a count, and every caller
passed the whole count.
