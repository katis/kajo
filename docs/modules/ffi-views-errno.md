# Calling C, part 4c: a view of a part of a buffer, and errno

## Status

Briefed 2026-12-20 by the main session, after part 4b's follow-up
(`docs/modules/ffi-parallel-calls.md`, decision 126), while the owner was
away. Built the same day ("As built", "The main session's check",
`docs/decisions/127-calling-c-part-4c.md`).

## What it is

Two small things a program needs before apps can call C, and two tests
given their order first.

1. **A view of a part of a buffer** (the owner, 2026-12-16: "What about C#
   style Spans"): an ordinary object that names a ByteArray, a String or
   an `ExternalBytes`, a start and a size, accepted where the buffer
   itself is accepted. C gets the address of the part and may write only
   the part.
2. **errno**: a binding marked `<errno>` keeps the C library's error
   number of its own call, read on the calling thread right after the
   function returns. `Foreign errno` answers the number the running
   Process's last such call left.

Calls on the main thread, which decision 125 named with these two, are a
part of their own after this one (part 4d): the facts below say why.

## What is known (the facts file, read at 569a875)

`~/kajo-scratch/ffi/part4c/facts.md`, 160 numbered facts with a file and
line each, by a read-only reader. The ones this part stands on:

- **No offset exists in the buffer code** (A8, A15, A17, A19, A21, A25).
  `docs/modules/ffi-buffers.md` says room was left for "an object, an
  offset and a count"; the code has an object and a count, every call
  site passes the whole count, the copies move whole 8-byte words from
  the body's start, and what is held and refused to `become:` is the
  argument's own oop.
- A length is checked against the object's whole byte count, read from
  the heap object, or against the bytes left of an address (A28, A29).
- An argument's object is held by the sender's stack (173) or a pending
  root (176); nothing reads an argument object's slots but an address's
  (A32, A33).
- A `ByteArray` or `InOutBytes` argument must be exactly of its class; an
  `ExternalAddress` argument may be a subclass (A5, A10, A12). The
  address class reaches the VM through primitive 174 (B8).
- The type checker reads a C type's classes from two class-side methods
  (B11, B12).
- The compilers accept any plain type name and keep any other pragma as a
  literal; the VM reads a binding again when it is resolved (C5, C6, C9).
- **From the C function's return to the statement after the engine's
  call, nothing runs but libffi's epilogue** (D4 to D8). After it come the
  door (a mutex and a condition wait when a stop is on), an unhold lock,
  the checking mode's report (a write to standard error), the copies
  back, heap allocation and two frees (D9, D10). The tree says nothing
  about which of these change errno (D11).
- Between the function's return and the door the worker's word says
  "away" and its thread touches nothing of the VM (G8, G9).
- The thread that returns from C is the thread that called (D12). The
  Process can be on another worker from its next poll, and a C call's
  return is itself a reason for it to move (D14, S8).
- A primitive has one answer and no failure code (E4). No field of a
  Process, its record or its worker carries a number to the method after
  (E8 to E10).
- The engine's call is a public closure of four parameters (C11);
  `kajo_ffi_call` is one line (D5).
- The tests' C functions come through a table; none sets errno (H2, H3,
  H10).
- **The view hop is the Process itself moving to the main worker, and no
  host has both C and a main run loop** (F3, F6, F11, F14, S2 to S4). So
  calls on the main thread are not a small addition to this part.
- The two thin tests and what each leans on (I1 to I9).

## Starting positions (say where one was wrong)

1. A view is one class, `ByteSpan`, with three slots: `bytes`, `start`
   (from 1) and `size`. It is accepted where its `bytes` would be: over a
   ByteArray, a String or a Symbol where a binding says `ByteArray`; over
   a ByteArray where it says `InOutBytes`; over an `ExternalBytes` where
   it says `ExternalAddress`. Its class reaches the VM as the address
   class does.
2. The VM reads a span's three slots once, before the call, and checks
   them itself: the kernel's own checks are a convenience, the primitive
   is the boundary. Everything after uses what was read (the object, an
   offset, a count), never the span again.
3. The backing object is held for the call by the VM (a pending root, as
   176 holds its arguments): the span's slot can be stored into by
   another Process during the call.
4. A copy back writes no byte outside the span. Whole words are stored
   only where every byte of the word is in the span.
5. A span over a large object is passed where it lies, at its offset; the
   held body and the `become:` refusal name the backing object.
6. A declared length is checked against the span's size.
7. errno is read in C, inside the engine's call, with errno set to 0
   before the function. No store or load of the worker's words moves.
8. The number is kept for the Process, not for the worker or the thread,
   and is not saved with an image.
9. A binding without `<errno>` reads nothing and changes nothing: the
   plain call's price and its reference counts stay as they are.

## Parts, in order

0. **Two tests get their order** (decision 126).
   `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC`: the
   Delay's Process waits in its Delay before the readers go into C.
   `SafepointTests.operationsWhileOtherWorkersRun`: the Processes run
   until the host's operations have happened (a flag), never for a count.
   Each forcing diff of `~/kajo-scratch/ffi/parallel/followup/thin/` fails
   the start and passes the head, three runs each, kept. The Delay test's
   comment says 30 ms where its code waits 300 (I3).
1. **An offset in the buffer code.** `foreignCopyIn`, `foreignCopyChecked`,
   `foreignCopyBack`, `foreignDirect`, the length's room and the held list
   work on an object, an offset and a count. No feature yet: every caller
   passes offset 0 and the whole count, and the tests of parts 1 to 4b
   pass unchanged. The price row before and after (the bar).
2. **`ByteSpan`** in the kernel and in the VM, with the type checker's
   two methods. Refusals are values with a reason.
3. **errno**: `<errno>` in both compilers' rule for a binding, the
   engine's second closure, `kajo_ffi.c`, where the number is kept (read
   the disassembly diff before choosing: no hot layout moves), the
   primitive that reads it, `Foreign errno`.
4. **The rows**: the plain call's price and the eight-callers row against
   the start, a span call and an `<errno>` call priced, said.
5. The checks by hand, the tier, the doc.

## Tests (before the code where possible)

Part 0: above.

The span (through the tests' C functions; a C function added there is a
row of its table):

- C sees exactly the span's bytes, over a ByteArray, a String and a
  Symbol, at starts 1, 2, 8, 9 and 10 and sizes 0, 1, 7, 8, 9, 1023, 1024
  and 1025, copied (a small object) and where it lies (a large one).
- An `InOutBytes` span: C writes every byte of the span; the byte before
  it and the byte after it are as they were. Small and large.
- **Neighbours written during the call survive the copy back**: C is held
  in the call, another Process writes the bytes on both sides of the
  span, C is released. Its broken variant (the copy back by whole words
  from the body's start) loses them.
- **The span's `bytes` slot stored into during the call**: the bytes go
  back to the object the call was made with, and that object is alive
  with collections running. Its broken variant (no root for the backing
  object) fails a verifier or traps, by hand then.
- A declared length past the span's size is refused before C is called,
  though the object behind is longer. Its broken variant (the object's
  count) calls C.
- A span over a large object held by C: `become:` of the backing object
  is refused while held; of the span itself it is not.
- A span over an `ExternalBytes`: the address is the part's, the bytes
  left are the span's size, `free` waits for the call.
- Refusals, each a value with its reason and no call: `start` or `size`
  not a SmallInteger, minVal, maxVal, -1, 0 for start, past the end by
  one; `bytes` nil, a span, a byte object of another class, a read-only
  object where `InOutBytes`; a subclass of `ByteSpan`; a `ByteSpan` with
  slots stored by `instVarAt:put:`; a span where `CString` is declared.
- The checking mode finds a write one byte before and one byte past a
  span, small and large.
- Each of the above interpreted and under the hot JIT, and one through
  the first call's path (176).
- The random programs call C with a span, collections running (said if
  not built).
- The kernel's tests, on the Mac and on Linux: `crc32` of a span equals
  `crc32` of the copied bytes.
- The type checker accepts a span where `ByteArray` or `InOutBytes` is
  declared and refuses it where `Int32` is.

errno:

- A C function that sets errno to its argument and answers -1: `Foreign
  errno` is the argument after an `<errno>` binding of it, and is what it
  was after a binding without `<errno>`.
- A C function that answers the errno it sees on entry: 0 under
  `<errno>`, whatever the call before left.
- **The number is the function's whatever runs after it on that thread**,
  one row each: a stop requested while C runs (the door waits); the
  checking mode with a report closure that sets errno itself; a copied
  buffer of more than 1024 bytes (freed after); an `InOutBytes` copy
  back; a result that allocates. The broken variant (errno read after the
  door) fails the report row.
- Per Process: eight Processes on eight workers call functions that fail
  with eight numbers, in loops, collections running; each reads its own.
  Under a preemption at every poll too.
- `<errno>` outside a binding, twice in one, with an argument: refused by
  both compilers with the same words; the compilers' corpus has the rows.
- A host whose engine reads no errno: an `<errno>` binding is refused
  when it is resolved, as a value.
- The kernel's tests, on the Mac and on Linux: `close` of -1 under
  `<errno>` leaves 9.
- Interpreted and under the hot JIT.

Both: the main session's programs of parts 3 to 4b still run right
(`~/kajo-scratch/ffi/parallel/followup/verify/run.sh` names them); one
program of the agent's own that mixes spans, `<errno>` calls, collections
and a rebind from eight workers.

## The bar

- A plain call (no span, no `<errno>`) costs what it cost: one caller and
  eight callers within the start against itself (never less than 3
  percent), both ways. `~/kajo-scratch/ffi/part4c/rule.txt`.
- `just arc-check` check 6: `foreignPrimitive`, `foreignCall` and
  `foreignCallMade` stay 0; another family's number moves only with its
  reason in the same commit.
- `interpret` identical instruction for instruction; the A/B's
  one-worker instruction ratios within 0.5 percent.
- `awayBegin`, `awayEnd` and `stopWorld` unchanged in the disassembly
  diff, or each difference named.
- No reference count and no shared write on a span call's path beyond
  the pending root's lock; said with its count.
- The tier.

## Rules of the house that bind here

- A primitive checks its bounds one by one before any arithmetic on its
  arguments (`ExtremeIntegerTests` gains the new primitives).
- What is checked is what is used (decision 122's fault).
- A new primitive that writes a slot asks what its neighbours ask; none
  is expected here.
- A struct the hot path reads through does not grow; a type that replaces
  another keeps its size; a worker's new words are its last fields.
- The lists of what may be a length's buffer exist three times (both
  compilers and the VM): a change is made in all three, with a test that
  reads them.
- A new test switch, word and counter has its row in its table test.
- The image's size ceilings of `native-cc` move in the same commit as the
  kernel's growth, with the reason.

## Not in this module

Calls on the main thread (part 4d), apps and the iPhone, structures,
callbacks, variadic functions, a text for an error number, a span as a
result, a span where `CString` is declared, spans in units wider than a
byte, typed addresses, the watcher outside stops.

## Deliverables

The code and tests above; "## As built" at the end of this file, what is
not met first; ADR 0017's "Built"; the hand-back.

## Open questions (build the recommended option)

1. The names: `ByteSpan`, `<errno>`, `Foreign errno`. Recommended: these.
2. errno is set to 0 before the function. Recommended: yes (a function
   such as `strtol` asks for it, and a stale number is never answered).
3. The number is per Process and is 0 after an image is resumed.
   Recommended: yes.
4. A span is of exactly the class `ByteSpan`. Recommended: yes, as a
   `ByteArray` argument is.
5. Calls on the main thread as a part of their own. Recommended: yes.

## As built

Built 2026-12-20 by a build agent, from 308b694. What is not met comes
first; this section grew with the parts. Files under
`~/kajo-scratch/ffi/part4c/`.

### What is not met, said first

- **The rule's P2c (a plain call under the hot JIT) reads no** in two of
  three runs on the head's code (1.043 and 1.038 of the start, then 1.025;
  the bound is 3 percent), and in one of the three runs P2a's mutex way
  (1.037) and P2b's mutex way (1.035) read no as well; every other reading
  is yes. The head runs about 19 instructions a call fewer than the start
  in both engines and, under the hot JIT, about 3.4 percent more cycles an
  iteration; an arm with the head's binary on the start's image reads the
  same, so it follows the code, not the image. Cause not established. The
  features stay, as the rule says (part 4).
- **No shared write on a span call's path beyond the pending root's lock**
  is not met as written: a span's call bumps the VM-wide counter
  `foreignSpans` once a span, and, as every buffer call has since calling
  C, part 2, `foreignDirect` or `foreignCopied` once a buffer; an
  `<errno>` call bumps `foreignErrnoCalls`. The roots' lock is taken twice
  a span. No reference count (`just arc-check`, part 4's P3).
- P4: one one-worker time row is past the start's own 0.997 to 1.003 in
  each A/B, a different row each time (`st-ivars` 1.005 by hand, `fib`
  1.006 in the tier), at instruction ratios of 1.000; no placement control
  was run, so neither is called a cost.
- The first tier failed on the agent's own test count and was stopped;
  the second, on bfa54c8, passed (`failed=0`).
- Not built: the random programs call C with no span (their Swift engine
  reads no part). Narrower than the brief's words: "`free` waits for the
  call" of an `ExternalBytes` span is shown by the call's use counted while
  C holds it (`Foreign primUses:` 1), not by a `free` sent during the call;
  "collections running" in the per-Process errno test is garbage made
  between calls, with no count of collections asserted; the number being 0
  after an image is resumed is the record's (made new at a resume), not
  tested.
- The syntax fuzzer's kernel mode ran 120 s and replayed its seeds only
  (INITED at 4141 of 4141 runs); no mutated input ran.
- The disassembly diff has four functions that differ, each named (part
  3); `stopWorld`'s two are labels only.

### Part 0: the two thin tests

- `ForeignAwayFollowupTests.aDelayFiresWhileEveryRunnerIsInC`: the
  Delay's Process is forked first, and the readers only once it waits on
  its Delay's Semaphore (slot 3 of the Process, `waitingOn`, is slot 2 of
  the Delay, its `semaphore`; `Delay>>wait` may wait on its class's lock
  first, which is not this wait). The comment says 300 ms, as the code.
- `SafepointTests.operationsWhileOtherWorkersRun`: the seven Processes
  run `pairsUntilFlag:`, `pairs:` again and again until the host sets
  global 9 after its thirtieth operation; the test asserts that all seven
  were alive when the flag was set (`liveAtFlag == 7`) and prints
  `safepoint operations ops= liveAtFlag=`.
- The forcing diffs of `~/kajo-scratch/ffi/parallel/followup/thin/` on the
  start (308b694, `part0/trees/start`): 3 runs of 3 fail each test
  (`ops >= 3` and the reshape's three slots; `!met` with `sparesStarted=2`
  in both broken cases), `part0/forcing-start-{1,2,3}.txt`. On the head
  with the host 3 s late (`part0/head-probe.diff`, the probe's line at
  the head's place): 3 of 3 pass, `ops=30 liveAtFlag=7`; the Delay test
  3 of 3 pass, broken cases `met=false`, `part0/forcing-head-*.txt`. The
  order diff of the Delay test has no form on the head: the line it moves
  is the order the head makes.

### Part 1: an offset in the buffer code

Every function that checks, copies, passes or holds a byte buffer works
on an object, an offset and a count (`ForeignArgument.object`, `offset`,
`count`): `foreignCopyIn`, `foreignCopyChecked` (both through the new
`foreignReadPart`), `foreignDirect`, `foreignCopyBack`, the length's room
(`foreignLengthRefusal` reads the made argument's count, never the
object's count again) and the held list (`foreignHold` lists `object`).
Every caller passes offset 0 and the object's whole count; primitive 175's
check-only path makes an argument that names its part too. The copy reads
whole words at offset 0 as before; at another offset each word of the copy
is made of two words of the body and no word past the part's last is
read; the copy's bytes past `n` in its last word are 0. The copy back
stores a whole word only where every byte of it is in the part.

The tests of parts 1 to 4b pass unchanged: `swift test --filter
"Foreign|RandomForeign"`, 4 and 77 tests, `part1/foreign-suites-1.txt`.

The price row after part 1 (rule P1, P2; `progs/price.sh`, seven rounds,
arms rotated, `part1/price-1.txt`, 10:11:55 to 10:12:40, load 3.4 to
4.5; read by `progs/read-price.py`, `part1/price-1-read.txt`). Medians;
S1 and S2 are the start's binary twice; S is never under 3 percent:

| row | S1 | S2 | head | head / S1 | within S1 + S |
|---|---|---|---|---|---|
| one caller, lock-free (ns x10 a call) | 356 | 358 | 339 | 0.952 | yes |
| one caller, mutex way | 559 | 556 | 534 | 0.955 | yes |
| 8 callers, lock-free (us with calls) | 41 354 | 39 339 | 39 289 | 0.950 | yes |
| 8 callers, mutex way | 803 381 | 823 171 | 813 526 | 1.013 | yes |
| one caller, hot JIT | 448 | 450 | 453 | 1.011 | yes |

No row reads no; part 2 begins on this code.

### Part 2: `ByteSpan`

`kernel/Foreign/ByteSpan.class.st`: three slots, `bytes`, `start` (from
1) and `size`; `ByteSpan on:from:size:` and `on:from:to:` check the
object's kind and the bounds (a convenience: the primitive is the
boundary); `at:`, `asByteArray`, `stop`. A String's bytes are counted by
`byteSize` and read by `byteAt:` (a String has no integer `at:`). Its
class reaches the VM as the address class does: `Foreign class>>call:`
resolves with `primResolve:library:addressClass:spanClass:` (primitive 174
with a fourth argument; with three, no span is read), and the entry keeps
the class index (`ForeignEntry.spanClass`). 174 checks that it is a fixed,
unsealed class of exactly three named slots.

Where the span is read: `foreignSpanArgument` (out of line, so a call
with no span carries none of it), reached from `foreignArgument` where
`ByteArray`, `InOutBytes` or `ExternalAddress` is declared and the
argument's class index is exactly the entry's span class (one compare
more on a buffer argument, none on any other type; a subclass of
`ByteSpan` falls to the plain check and is refused as "not a ByteArray or
a String"). Its three slots are read there once, and nothing after reads
the span: the object becomes the argument's `object` (the root, the copy
in, the address, the held list and the copy back use it); the start and
the size, each checked a SmallInteger, then the start at least 1 and the
size not negative, then `start - 1 <= n` and `size <= n - (start - 1)`
with no arithmetic before both are known to be 0 or more, become its
`offset` and `count` (the copy in, the length's room and the copy back
read those).

What holds the object: a pending root per span, taken by
`foreignSpanRoots` in `foreignCallMade` after every argument was made,
the lengths checked and the uses begun, and before the call goes away.
The ways out of a call and the roots: a refusal of any argument, a
refused length and uses that cannot begin all come before the roots are
taken (none to give back); a root that cannot be taken (the pending table
full) gives back those taken and refuses the call; the call made gives
them back in a `defer` after the copies back and the answer. The copy back
of an `InOutBytes` span goes to the object its root names after the call,
at the span's offset, `min(count, object's count now - offset)` bytes,
none when the offset is past the object now. A direct span (a large
object) is listed as held by its object, so `become:` of the object is
refused while C holds it; `become:` of the span itself is not.

The copy back's rule: no byte outside the span is written. Whole words are
stored only where all eight bytes are in the span; the bytes before the
first such word and after the last go one by one (`foreignCopyBack`, part
1). The copy in leaves the bytes of its last word past the part 0.

An `ExternalBytes` span: the object must be of the address class or a
subclass, not bytes, five slots, its stamp this launch's, its memory found
by `foreignMemory`; the address is `base + start - 1`, the bytes left are
the span's size (a declared length is checked against it), and the cell's
use is counted for the call, so a `free` waits for it.

Each refusal, as the argument's reason (`argument N of <function>
(<type>): ...`): "a ByteSpan of another shape", "a ByteSpan whose start
is not a SmallInteger", "... whose size is not a SmallInteger", "... whose
start S is before 1", "... whose size Z is negative", "a ByteSpan over
nil", "a ByteSpan over a ByteSpan", "a ByteSpan past the end of its bytes
(start S, size Z, of N bytes)", "a ByteSpan over an object that is not a
byte object", "a ByteSpan over a byte object that is not a ByteArray or a
String" (`ByteArray`), "... that is not a ByteArray" (`InOutBytes`), "a
ByteSpan over a read-only ByteArray" (`InOutBytes`), "a ByteSpan over a
read-only byte object past N bytes (one is copied, and past that
refused)", "a ByteSpan over an object that is not an ExternalBytes", "a
ByteSpan over an ExternalBytes of another launch, or freed", "a ByteSpan
over an ExternalBytes with no address", "a ByteSpan over an ExternalBytes
that names no memory", and "a ByteSpan, where a CString is declared".

The counter `foreignSpans` counts spans in the calls made.

Tests (`Tests/KajoCompilerTests/ForeignSpanTests.swift`, interpreted and
under the hot JIT; `part2/span-2.txt`): C sees exactly the span's bytes
(ByteArray, String, Symbol, small and large, starts 1, 2, 8, 9, 10, sizes
0, 1, 7, 8, 9, 1023, 1024, 1025, the 200 spans and their copies' hashes
made once, then ten rounds of the probe method's calls: 2000 spans, 800
passed where they lie, 0 wrong; and once through 176; the first form made
the copies in every round and ran past `fev`'s 30 s in a loaded sanitizer
run, `part5/tsan/run-1.txt`, so the copies moved out of the rounds); an
`InOutBytes` span writes its part only, small and large; neighbours
written during a held call survive the copy back; the span's `bytes`
slot stored into during a held call, with two full collections, leaves
the object the call was made with alive (a weak slot names it) and it
gets the bytes; a declared length past the span's size is refused though
the object is longer; `become:` of a held span's object is refused, of
the span not; an `ExternalBytes` span is its part and its use is counted
while held; every refusal above with minVal, maxVal, -1, 0 and one past
the end, slots stored by `instVarAt:put:`, through 173 and its reason
through 175; the checking mode finds a write one byte before and one past
a span, small and large. The kernel's `ForeignTest>>testCrc32OfASpan`
(crc32 of a span equals crc32 of its copied bytes; a length past the span
refused) and the type checker's
`TypeCheckerTest>>testABindingTakesASpanWhereItTakesABuffer`
(`ByteArray`, `InOutBytes` and `ExternalAddress` take a span in their
`foreignTakes`; an integer type does not). `ExtremeIntegerTests` calls 174
with four arguments.

Broken variants (`ForeignTestSwitches`): `spanWholeWords` (the copy made
and given back by whole words from the first word the span touches)
loses both neighbours, `#(0 0 0 7 8 9 10 0 ...)` where the right answer is
`#(0 0 201 7 8 9 10 202 ...)`, in the suite; `spanLengthOfObject` (the
length checked against the object's count) calls C with 11 bytes of a
10-byte span, in the suite; `spanNotRooted` (no root for the object) by
hand, `KAJO_SPAN_NOT_ROOTED=1 swift test --filter theObjectNotHeldByHand`:
`KajoVM/ObjectMemory.swift:197: Assertion failed` in the copy back
(`part2/span-notrooted-byhand.txt`).

Not built: the random programs call no C function with a span (their
Swift engine stands for C and reads no part).

### Part 3: errno

`<errno>` in a binding: both compilers keep the pragma as written and
refuse, in the same words and order, a pragma that begins with `errno:`
in any method ("errno takes no argument"), `errno` outside a binding
("errno belongs to a binding") and a second `errno` in one ("a binding
has one errno"); `Foreign class>>consumesPragmas` declares `#errno`. The
corpus has eight rows (three accepted, five refused). The VM reads the
pragma again when it resolves the binding (`foreignBinding`:
`ForeignSignature.keepsErrno`, `ForeignEntry.keepsErrno`; the names avoid
`errno` itself, which `PlatformRuleTests` reserves for the platform
module).

The engine's second closure, `ForeignEngine.callErrno` (optional, the
init's last parameter with a default of nil, so a host that builds an
engine of three closures still builds): `KajoForeign.engine` hands
`kajo_ffi_call_errno` (`Sources/CFFI/kajo_ffi.c`), which sets errno to 0,
calls `ffi_call` and writes errno into its last argument before it
returns. Between the function's return and that read there is libffi's
epilogue only (`ffi_call_SYSV`'s stores of the result registers, one
`memcpy` for a small composite result; facts D6 to D8); the worker's
word says "away" for all of it and no store or load of the worker's words
moved (`awayBegin` and `awayEnd` the same instruction for instruction).
A host whose engine has no `callErrno` is refused such a binding when it
is resolved: "<function> is marked <errno> and this host's engine reads
no errno".

In `foreignCallMade` the call is `fs.engineCallErrno` for a binding marked
`<errno>` and `fs.engineCall` for any other, one load of the entry's
plain field and one branch; `err` is a local on the thread's stack beside
`result`. After the door, `foreignKeepErrno` (out of line) writes it into
the record of the Process the worker runs (no poll came between the send
and there, so it is the caller's) and counts it (`foreignErrnoCalls`).

Where the number is kept: `ProcessRecord.foreignErrno`, an `Int32` in the
padding after the record's two flags (offset 52; the record is 104 bytes
before and after, `ForeignErrnoTests.theRecordKeepsItsSize`). Written and
read only by the worker running the Process; a record made for a new
Process and every record of a resumed image start at 0; nothing of it is
saved. The two places compared before choosing (the disassembly diff of
each against the start, `disasm/part3-candA2/` and `disasm/part3-candB/`):
in the padding, 505 of 509 hot-path functions the same; at the record's
end (the stride 112), 491 of 509, the scheduler's and the native
interface's readers of the record among the 18. The four that differ in
the padding form: `primitive` (the range 173...181, one compare's
constant), `awayCallsNow` (one byte offset of a test switch it reads
through `ForeignConfig`, which holds the engine and so grew by the
optional closure; not on a call's path), and two specializations of
`stopWorld` whose instructions are the same and whose labels moved (the
targets of `bl`s to functions inside the unlinked object). The engine's
closure in `ForeignState` is its last stored field, so no field before it
moved (the first try put it beside `engineCall`, and `awayCallsNow` read
another offset; `disasm/part3-candA/`).

`Foreign errno` is primitive 181 (`ForeignPrimitives.table`; `case
173...181` in `Primitives.swift`): the running Process's record's number,
0 for a worker with no record.

Tests (`Tests/KajoCompilerTests/ForeignErrnoTests.swift`, interpreted and
under the hot JIT; `part3/errno-2.txt`): a marked call keeps its number
and a plain one changes nothing, errno is 0 on entry, 200 calls in a loop,
-3 and 2147483647; P5's rows (the checking mode's report closure that
sets errno 99, a copy of 2000 bytes freed after, an `InOutBytes` copy
back, a result that allocates, a stop requested while C runs with the
door counted waiting); eight Processes on eight workers, 2000 calls each
with garbage between and a yield after each, and 300 each under a
preemption at every poll, each reading its own number; an engine with no
errno call refuses a marked binding as a value; both compilers' words;
the record's size. The kernel's `ForeignTest>>testErrnoOfClose` (close
of -1 under `<errno>` leaves 9; a plain binding changes nothing; a new
Process reads 0) with `kernel/Tests/ErrnoProbe.class.st`. The broken
variant `errnoAfterDoor` (the number read in the VM after the door, the
report, the copies back and the answer) reads 99 on the report row and
fails it, in the suite.

The syntax fuzzer's kernel mode ran 120 s (`part3/fuzz-syntax-kernel.txt`,
"libFuzzer build: ok"): it replayed its 3637 seeds (4141 runs, INITED at
4141) and mutated nothing; that run is a replay, not fuzzing. A seed with
`<errno>` was added (`Fixtures/fuzz/syntax/ErrnoProbe-errno.class.st`).

### Part 4: the rows

The rule's rows (`~/kajo-scratch/ffi/part4c/rule.txt`), release `kajo`,
seven rounds, the arms rotated round by round, every launch in the files.
S1 and S2 are the start's binary (308b694) twice, each with images built
from the start's own kernel; H is the head's. The programs: `progs/price`
(one call of `labs` from a loop, tenths of a nanosecond a call, the loop's
own time taken out), `progs/par8` (eight callers' time with calls, µs).
Read by `progs/read-price.py`; S is |S1 - S2| and never under 3 percent of
S1.

P2, three runs on the head's code (the binary of 652bdb4, then twice the
binary of b83cf6a, whose code is the final code's: the commits after it
change tests, scripts and docs):

| row | run 1 (`part4/price-1.txt`, 10:54) | run 2 (`part4/price-final.txt`, 12:39) | run 3 (`part4/price-image.txt`, 12:40) |
|---|---|---|---|
| a. one caller, lock-free | 360 / 358, 1.006 yes | 354 / 360, 0.983 yes | 358 / 352, 1.017 yes |
| a. one caller, mutex way | 571 / 567, 1.007 yes | 558 / 538, 1.037 NO | 566 / 562, 1.007 yes |
| b. 8 callers, lock-free | 38 433 / 39 297, 0.978 yes | 39 795 / 39 517, 1.007 yes | 39 316 / 41 380, 0.950 yes |
| b. 8 callers, mutex way | 851 873 / 829 874, 1.027 yes | 836 066 / 808 077, 1.035 NO | 830 575 / 820 750, 1.012 yes |
| c. one caller, hot JIT | 482 / 462, 1.043 NO | 464 / 447, 1.038 NO | 456 / 445, 1.025 yes |

(head / S1, head over S1, the clause.) Run 3 has a fourth arm, Hs, the
head's binary on an image of the start's kernel: c reads 1.036 there, so
the hot row follows the binary and not the image. The worker's own
counters on five launches an arm (`part4/instr-final.txt`, 6 million
iterations a launch, half of them calls): interpreted, S1 865.3, H 855.9
and Hs 855.9 instructions an iteration, 162.1, 162.0 and 160.8 cycles;
under the hot JIT, 785.9, 777.1 and 777.6 instructions, 118.9, 123.0 and
122.6 cycles. The head runs about 19 instructions a call fewer than the
start in both engines, and under the hot JIT about 3.4 percent more cycles
an iteration. The disassembly of the call's path beside the start's:
`disasm/callpath/` (lines of the head's disassembly against the start's:
`foreignPrimitive` 172 against 173, `foreignCall` 146 against 147,
`foreignCallMade`'s two forms 1655 and 1500 against 1344 and 1409,
`foreignArgument` 1639 against 1304; the head's longer functions hold the
span's and errno's branches, and the call of `labs` runs fewer
instructions through them).

P3: `just arc-check`'s check 6 reads `foreignPrimitive`, `foreignCall` and
`foreignCallMade` 0, `foreignCallLookingUp` 2, `foreignArgument` 6 (7 at
the start), `foreignAnswer` 3, and the new families `foreignSpanArgument`
15 (its refusals' messages), `foreignSpanRoots`, `foreignSpanRootsRelease`
and `foreignKeepErrno` 0; 162 of 162 names found
(`part4/arc-check-2.txt`). A span's call takes the pending roots' lock
twice (its root taken and given back) and no reference count.

P4: `interpret` the same instruction for instruction (the disassembly diff
on the final code, `disasm/final/`: 505 of 509 hot-path functions the
same, the four that differ named in part 3). The aligned A/B against the
start, by hand (`part4/ab-head/table.md`, the head's loop at 0x64cc0 and
the start's at 0x61680, both 0 mod 64), beside the start against itself
(`ab-control/control/table.md`, both loops at 0x61680): every one-worker
instruction ratio 1.000; one-worker times 0.986 (`sends`) to 1.005
(`st-ivars`), the control's 0.997 to 1.003. `st-ivars` at 1.005 is past
the control by 0.002; no placement control was run (a pad cannot move the
head's loop back to the start's place, and the start padded to the head's
place was not built), so it is not called a cost and not explained.

P5: every row of the errno table reads the function's number (part 3's
tests; the broken variant reads 99 on the report row).

P6: the neighbours test and the slot test pass, and their broken variants
fail (part 2).

P7, said (`part4/p7-1.txt`, `progs/p7`, seven launches each interpreted
and under the hot JIT, the binary of 652bdb4; tenths of a nanosecond a
call, the block's own cost in both): `labs` 838 and `labs` under
`<errno>` 892 interpreted (+5.4 ns), 676 and 764 hot (+8.8 ns); `memchr`
of a 32-byte ByteArray 1380 against a 32-byte span of a 64-byte one 1727
(+34.7 ns), hot 1147 and 1427 (+28.0 ns); of 1000 bytes of a 40 000-byte
ByteArray where it lies 2494 against the same as a span 2870 (+37.6 ns),
hot 2207 and 2557 (+35.0 ns). A span's price is mostly the pending root
taken and given back. The kernel image's product module grew from 1276 to
1296 methods and its text from 3 695 724 and 3 696 152 bytes (the
follow-up's tier) to 3 757 612 and 3 757 972 (kernel and Sample images);
the ceilings moved to 3 832 764 and 3 833 131 (`scripts/native-check.sh`,
8a26e5c; `part5/native-cc.txt` failed on the old Sample ceiling,
`part5/native-cc-2.txt` passed; the list of methods added in `part5/aot/`).

### Part 5: the checks by hand

Each file's time beside the commits (code: b83cf6a 11:20 is the last
change under `Sources/`; 57197da 11:49 and 00fbdbd 12:38 change tests,
8a26e5c 12:07 a gate script):

- The disassembly diff on 8a26e5c (`disasm/final/`, 12:19): 509 compared,
  505 the same; `interpret`, `awayBegin` and `awayEnd` the same; the four
  that differ are named in part 3.
- `just arc-check` (`part4/arc-check-2.txt`, on 2776a28's script and
  652bdb4's code): part 4's P3.
- `just ios-check` (`part5/ios-check-2.txt`, 11:18, b83cf6a's source): 0
  warnings. The first run (`ios-check-1.txt`) had one: the errno engine's
  check in `foreignResolve` uses an unsafe type that Xcode's compiler and
  Linux's flag and PATH's toolchain does not; b83cf6a marks it.
- `just apps` (`part5/apps.txt`, 11:27): 0 errors and 0 warnings, `ffi=0
  KajoForeign=0` in both shells, the shell's tests under `jit=hot` 287 of
  287.
- `just new-check` (`part5/new-check-2.txt`, 12:49, 00fbdbd): ok. The
  first run (`new-check.txt`, 11:47, b83cf6a) failed two rows while the
  Linux pieces, the loaded sanitizer runs and a program run shared the
  machine: the Debug app's default lowered 5 methods and entered none
  before its check read it, and the release-changed launch printed no
  bind line. Run alone, both rows passed.
- The Linux pieces (`part5/linux.txt`, 11:14 to 11:45, 364ef58, with the
  source of b83cf6a's one annotation edited during the run): build rc 0
  (warnings 56, `KajoVM` 40, one of them the check b83cf6a marks), the
  kernel's tests 287 of 287 at `verify=all` (the span and errno tests
  among them: `close` of -1 leaves 9 on Linux), the VM tests 785 plain
  and 785 loaded, 0 failed. The tier's `linux` gate runs them on the
  final commit.
- The new and changed suites under ThreadSanitizer beside twelve loops,
  five times (`part5/tsan/summary.txt`, 57197da, `ForeignSpanTests`,
  `ForeignErrnoTests`, the Delay test, the Safepoint test): 5 of 5 rc 0,
  12 of 12 loops alive each run, 0 sanitizer reports, 529 to 576 s a run;
  the largest margins 0.332 of 60 s (the Delay test), 13.6 of 3600 s (the
  Safepoint test's wait), 2.3 of 600 s (the Delay test's readers). The
  first form (`part5/tsan-first-form/run-1.txt`) failed
  `cSeesExactlyTheSpansBytes` (`fev`'s 30 s) and passed the rest,
  `ExtremeIntegerTests` among them (663 s); 57197da and 00fbdbd moved the
  span test's copies out of its rounds and its waits to `fevLong`. The
  last change was not run loaded under the sanitizer by hand; the tier's
  `tsan-load` runs it.
- In a release build (`part5/test-release-new.txt`, 57197da): the same
  suites with `ExtremeIntegerTests` and `SwitchTableTests`, 4 and 19
  tests, 0 failed.
- `just seeded` with standard input from `/dev/null` (`part5/seeded.txt`):
  ok in 383 s; the default `kajo` holds no symbol of the scheduler.
- `just model-check`: no model changed; not run by hand.
- `just native-cc` (`part5/native-cc-2.txt`) and `just native-golden`
  (`part5/native-golden.txt`, every kernel's native sends as the fixture)
  after the ceilings moved.
- The kernel's tests with the release `kajo` of b83cf6a
  (`part5/kajo-tests/summary.txt`): at `--verify-level all` interpreted and
  under `--jit all`, under `--foreign check`, the lock-free way and the
  mutex way: 287 of 287 each, `foreignSpans=61 foreignErrnoCalls=1
  foreignFindings=0`.
- The syntax fuzzer's kernel mode: part 3 (a replay).

What was tried beyond the tests:

- The main session's programs of parts 3 to 4b (`progs/run.sh`, a copy of
  `~/kajo-scratch/ffi/parallel/followup/verify/run.sh` writing into
  `progs/out/`), both ways, interpreted and hot, the release `kajo` of
  652bdb4 (`progs/out/programs-1.txt`): delay, sleepers, pipe, holds-a0,
  holds-acdb, term, churn, idle, onecall, zero8, rebind8 and cstorm, 52
  runs, every one rc 0, wrong 0 where a program counts; their lines read
  as the follow-up's own (`holds-acdb` the same four lines, `term`'s
  terminate false while in C). zero8 and rebind8 ran 20.8 and 22.4 s
  there under the machine's other load; run alone (`programs-quiet.txt`)
  8.1 and 7.8 s, and the start's binary on the start's kernel 8.0 s for
  zero8 (`zero8-SH.txt`), so no cost of this part.
- My own program, `progs/mix8`: eight callers each fill an unaligned
  995-byte span of their own region of a shared 40 000-byte ByteArray
  (where it lies) and check its first and last byte and the two bytes
  beside it, find a byte in the span (`memchr`), fill a span of a small
  ByteArray (copied) and check its neighbours, call `close` of -1 and
  `strtol` of an overflowing number under `<errno>` and read 9 and 34,
  and make garbage; the main Process collects, compiles `close:` and
  `fill:with:n:` again (with and without its length) and calls `close` of
  -1 itself, 150 rounds. Both ways, interpreted and hot: wrong 0 in all
  four (`programs-1.txt`), and with eight workers at `--verify-level all`
  wrong 0, 750 verifier runs and 0 failures in each of the four
  (`mix8-verify.txt`).

### The tier

The core tier on bfa54c8 (`~/kajo-scratch/ffi/part4c/check-2/gates.log`):
`check-tier done core failed=0 14762s`, 25 gates (the core tier's 23 and
`native-late` and `native-memory`, which a change to
`scripts/native-check.sh` owes), every one `leftover=0`. Against the
follow-up's tier (`~/kajo-scratch/ffi/parallel/followup/check/gates.log`,
`failed=2` in 14 458 s, its two failures the thin tests of part 0):
`swift-test-load` 925 s (866), `tsan-load` 6323 s (6320, rc 1 before),
`test-release` 314 s (445, rc 1 before), `arc-check` 120 s (74; its new
families and a build), `seeded` 124 s (57; its build 65 s against 2 s,
a cold build), every other gate within 15 s of its time before. Test
counts: `swift-test-load`'s shards 767 (VM), 17 (random), 2 (resume),
350 (compiler) and 43 (tools); `tsan-load`'s the same, 0 sanitizer
reports. The four fuzzers "libFuzzer build: ok", 1 885 815, 3 043 428,
749 459 and 1 641 345 runs. The margins table (`check-2/margins.md`) has
no THIN and no PAST row. The tier's A/B (`check-2/ab/table.md`): every
one-worker instruction ratio 1.000; one-worker times 0.984 (`sends`) to
1.006 (`fib`), `fib` past the start's own 0.997 to 1.003 by 0.003 there
and `st-ivars` at 1.000 (it read 1.005 in the A/B by hand): a different row
past the control in each of two runs, neither read beside a placement
control.

The first tier (`check/`, on 6f053bb) was stopped by the agent after its
`swift-test-load` failed on the agent's own work: the types package's
Swift test asserts its SUnit tests' count, 35, and part 2 had added one
(`TypeCheckerTests.theTypesPackageBuildsAndItsTestsPass`, now 36,
bfa54c8). The stop left its twelve busy loops alive (their `gtimeout` in
groups of their own); they were killed by pid.

## The main session's check

2026-12-20, by the rule written before the agent started
(`~/kajo-scratch/ffi/part4c/verify/rule.txt`). The record is
`docs/decisions/127-calling-c-part-4c.md`; what follows is what was run
and where it is. Files under `~/kajo-scratch/ffi/part4c/verify/`.

What is not met beyond the agent's list:

- The hot JIT's plain call is dearer in a second layout too: `hot.sh`
  with `price10` (six million calls a pass, the third pass read, nine
  interleaved rounds) reads 1.040 and 1.041 of the start in the plain
  release builds (`out/hot-release.txt`, `out/hot-release2.txt`) and
  1.038 in the `-enable-testing` builds (`out/hot-testing.txt`);
  interpreted 0.979, 0.997 and 1.031.
- Buffer calls from several workers (`spanpar`, `out/spanpar-*.txt`;
  300 000 calls each of `memcmp` over 16 bytes, microseconds):

  | callers | way | plain ByteArray | a span of one | the loop alone |
  |---|---|--:|--:|--:|
  | 1 | lock-free | 37 323 to 37 384 | 44 689 to 47 527 | 12 074 to 12 089 |
  | 1 | mutex | 42 399 to 42 460 | 50 275 to 55 086 | 12 058 to 12 075 |
  | 8 | lock-free | 251 165 to 252 311 | 1 020 639 to 1 036 217 | 12 087 to 12 118 |
  | 8 | mutex | 765 336 to 776 935 | 1 476 761 to 1 497 196 | 12 103 to 15 574 |

  The start's plain row (`bufpar`, `out/bufpar-start.txt`): 33 527 to
  34 494 for one caller and 248 963 to 261 980 for eight, so the plain
  buffer's part is older than this part.
- A call with two small buffers and no span (`out/bufpar-ab.txt`, seven
  interleaved rounds): 77.1 ns against the start's 74.8 interpreted,
  73.4 against 70.2 hot; the arms' ranges overlap.

What was run and read clean: `spans` (13 launches), `span8` (18),
`errno8` (16) and `esave` (14, and the saved image resumed twice), each
both ways and both engines (`out/<program>-*.txt`; the first runs with
the main session's two wrong expectations are
`out/errno8-first-usleep60.txt` and `out/esave-first-save-refused.txt`);
`ecomp` and three bootstrap builds for the compilers' words; `rows.sh`
(`out/price-mine.txt`, `out/rows.txt`; the first run, whose start arm was
built from the head's kernel and printed nothing, is in
`out/rows-first-wrong-kernel/`); `progs.sh`, the programs of parts 3 to
4b, 56 launches (`out/progs-1.txt`); the disassembly diff
(`disasm/out/list.txt`: `functions compared=509 same=505 differ=4
unpaired=0`).

## The follow-up: buffer calls from several workers, and the hot JIT's 2 ns

Briefed 2026-12-20 by the main session, after part 4c's record (decision
127), while the owner was away. Built the same day ("The follow-up as
built", "The main session's check of the follow-up",
`docs/decisions/128-calling-c-part-4c-follow-up.md`).

### What it is

Two things decision 127 left. Calls that pass a buffer do not speed up
when several workers make them at once, and calls that pass a `ByteSpan`
get slower; and a plain call under the hot JIT costs about 2 ns more than
before part 4c. The follow-up finds what each one is, by leaving suspects
out and putting them back one at a time, and fixes what it finds. No new
feature.

### What is known (the main session's rows, `~/kajo-scratch/ffi/part4c/verify/`)

- `spanpar` (300 000 calls each of `memcmp` over 16 bytes, the lock-free
  way, microseconds): one caller 37 300 with a plain ByteArray and 44 700
  to 47 500 with a span of one; eight callers 251 000 and 1 021 000 to
  1 036 000; the loop alone 12 100 at one and at eight. On the start
  (308b694, `bufpar`) the plain row reads 33 500 to 34 500 and 249 000 to
  262 000: the plain buffer's part is as old as buffers.
- A call with a buffer bumps `foreignDirect` or `foreignCopied` in the
  VM's shared counters (`vm.count`, `Workers/VMState.swift`), a span
  `foreignSpans`, an `<errno>` call `foreignErrnoCalls`. Part 4b moved
  `foreignCalls` to each worker's own line (`WorkerShared.foreignCalls`,
  summed in `VM.counters`) for this reason. Whether the counters are all
  of the plain row is a suspect, not a finding.
- A span takes `pendingLock` twice a call (`registerPending`,
  `unregisterPending`, `Processes/External.swift`). Every reader of the
  pending roots takes that lock too: a stop's roots (`gatherRoots`,
  `Workers/Safepoint.swift`), the young collector's `globalRoots`
  (`YoungCollection/Collect.swift`), `forwardPendingRoots` and
  `pendingBuildingObjects` (`Processes/External.swift`).
- The hot row (`price10`, `hot.sh`): a plain call of `labs` reads 1.040,
  1.041 (plain release builds) and 1.038 (`-enable-testing` builds) of
  the start under the hot JIT, and 0.979 to 1.031 interpreted. The head
  runs about 19 instructions a call fewer and 3.4 percent more cycles
  under the hot JIT (the agent's `part4/instr-final.txt`). 505 of 509
  hot-path functions are the start's; the call's own functions
  (`foreignPrimitive`, `foreignCall`, `foreignCallMade`,
  `foreignArgument`) changed, `ForeignArgument` grew by four fields and
  `foreignCallMade` by a flag, a local and two `defer`s.

### Starting positions (say where one was wrong)

1. The counters go to each worker's own line, as `foreignCalls` did:
   `foreignDirect`, `foreignCopied`, `foreignSpans`, `foreignErrnoCalls`,
   and `foreignRefused` if a refusal can be made in a loop from several
   workers. `VM.counters` sums them; the run line and the tests read the
   same names.
2. A span's root takes no lock: each worker owns a few pending slots,
   taken once under the lock when the VM is made and never given back; a
   span call stores its object there and clears it after, both seq_cst,
   and a call with more spans than slots takes ordinary pending roots as
   today. No reader of the pending roots is added. Every reader is read
   first (the four above and whoever reads `pending.count`, `highWater`,
   the free list and `pendingBuilding`: `ShellVM.close` waits on the
   count): for each, what the lock gave it beyond one slot's value, and
   what a seq_cst store and load give instead. If a reader needs more
   than the slot's value, the model comes before the code
   (`models/Sources/YoungCollectionModel/`), or the design changes and
   the doc says why. The other candidate, a word of the worker scanned
   as `Worker.primitiveMethod` is, adds a root that can be young to the
   young collector's rounds, which a method never is; it is not built
   unless the pending slots cannot be.
3. The plain row's cause is found before it is fixed: arms that leave
   one suspect out each (the counters, the copy's arena, the length
   check, the copy back's hazard for an in-out buffer), then all out,
   then each put back alone (decision 125's lesson). An arm is a scratch
   build, never committed.
4. The hot JIT's 2 ns are hunted the same way, at most six arms
   (`ForeignArgument` at its old size, the `spans` flag and its `defer`
   out, the errno branch out, `foreignSpanArgument`'s call sites out,
   `primitive`'s range as it was, and one of the agent's choice), each
   read under the hot JIT and interpreted. If an arm gives back at least
   half of the difference in two runs, its fix is built when it costs no
   other row; if none does, that is said and the hunt ends.

### Parts, in order

- Part 0: `Foreign class>>errno`'s comment says the number means
  something only after a call that failed (`usleep` leaves 60 on the Mac
  though it succeeds); `just arc-check`'s limit for `foreignArgument`
  becomes what the head reads.
- Part 1 (measurements only, committed in the doc before part 2): the
  rows on the start; the leave-out arms for the plain row, the span row
  and the hot row; the table of every reader of the pending roots.
- Part 2: the counters on the workers' own lines.
- Part 3: a span's root with no lock.
- Part 4: whatever part 1 found for the hot row, or nothing.
- Part 5: the rule's rows on the final code, the checks by hand, the
  tier.

### Tests (before the code where possible)

- Every span test of part 4c passes unchanged, its broken variants fail
  as they did (`spanNotRooted` by hand).
- The counters: eight workers' calls with a copied buffer, a buffer
  where it lies, a span and an `<errno>` binding; the run line's four
  numbers are exact. Its broken variant (a counter read from one worker
  only) reads less.
- The root with no lock, each with a broken variant where one can be
  made: the object a span named is alive and gets the bytes when the
  span's slot is stored into during the call, with a young collection, a
  full collection and a marking cycle each begun and ended while C holds
  the call (counts asserted); a forwarding stop during the call rewrites
  the slot and the bytes go to the forwarded object; a call with more
  spans than the worker has slots; a Process terminated in a call with a
  span, and a VM closed with one left in C; the pending count the close
  waits on reads what it read; after the call the worker's slots are 0.
- The stop verifier or a table test fails when a worker's slot is not 0
  outside a call.
- The main session's programs still run right: `spans`, `span8`,
  `errno8`, `esave` (`~/kajo-scratch/ffi/part4c/verify/`), and the
  programs of parts 3 to 4b (`progs.sh` there names them).
- Interpreted and under the hot JIT; the lock-free way and the mutex
  way.

### The bar

- `~/kajo-scratch/ffi/part4c/followup/rule.txt`.
- `just arc-check` check 6: the families that read 0 stay 0.
- `interpret` identical instruction for instruction; `awayBegin`,
  `awayEnd` and `stopWorld` unchanged or each difference named.
- No field is added to `VMConfig` or `VMState`'s hot part; a worker's
  new words are its last fields or on its shared line.
- The tier.

### Not in this module

Calls on the main thread (part 4d); spans in the random programs; a gate
that times calls from several workers.

### Deliverables

The parts above, committed as they go; "## The follow-up as built" at the
end of this file, what is not met first; the hand-back.

### Open questions (build the recommended option)

1. How many slots a worker owns: recommended 4, and more spans in one
   call take ordinary pending roots.
2. Whether `foreignRefused` moves too: recommended yes if part 1 shows a
   refusal from eight workers does not scale.
3. If the hot row's cause is `ForeignArgument`'s size: recommended, the
   span's fields move to a side array that only a call with a span
   makes.

## The follow-up as built

Built 2026-12-20 by a build agent, from 2ec275e, while the owner was away.
Work files: `~/kajo-scratch/ffi/part4c/followup/` (`part0/` to `part5/`,
`patches/`, `progs/`). Toolchain: swiftly's swift.org 6.4.2 first on
`PATH` (`env.txt`).

### What is not met, said first

- The tier was not run: the core tier takes about 4.1 hours (part 4c's
  14 762 s) and nothing of the agent's may run past Sunday 23:15 before
  the weekly run of Monday 02:00; the main session starts it after the
  weekly run.
- The rule reads no on two clauses. B4: beside eight span callers a stop's
  time to safepoint is 6226 to 6257 µs over 80 stops against the start's
  4912 to 5027 (it is now what it is beside eight plain callers; the
  start's span callers queued on the pending lock). B3, on the final code
  commit only: one lock-free call of `labs` reads 36.2 ns against 36.18
  allowed, by the stricter reading of "the start's" (on 9270199, the same
  code on that row's path, 34.3).
- The brief's test "a forwarding stop during the call rewrites the slot
  and the bytes go to the forwarded object" is not built: no test seam
  forwards a byte object while C holds a call (`VM.forwardMethods`
  forwards methods), and `become:` swaps bodies with no forward. The
  forward's code path is read, not tested (`forwardPendingRoots` rewrites
  every slot below `highWater`, a worker's own ones among them, in a
  stop; the copy back reads the slot after the door).
- `ForeignCountsTests`' unbroken form passes on the start as well (the
  counts were exact there too); what fails is its broken variant.
- The Linux gate's plain VM piece failed one test on cf01729 that the diff
  does not reach (`DelayQueueTests.theBrokenVariantsDelayWaitsForTheGlobalQueue`,
  841 ms late where 900 is asked); 0 of 5 on each commit alone on the Mac;
  the Linux rate is not counted.
- `foreignRefused` was not moved and no refusal row was measured (the
  line has no room; said in part 2).
- B7's pending lock's contended count is on no run line and was not read.
- No control arm (the start against itself) was run for the aligned A/B;
  its instruction ratios are 1.000 and need none.
- The hot row's "found" (B5) rests on differences inside the rule's 3
  percent floor (0.6 and 1.5 ns over 308b694 on the start; the floor is
  1.4 ns).
- The first `just new-check` failed its stale row ("native=none": the
  stale app printed no native line within its 28 s while the machine ran
  the sanitizer beside twelve loops, the Linux pieces and two builds); see
  its second run below.

### Part 0

`Foreign class>>errno`'s comment says the number means something only
after a call that failed (C sets errno on a failure and never clears it;
`usleep` leaves 60 on the Mac though it succeeds). `just arc-check`'s
limit for `foreignArgument` is 6, what part 4c's head reads
(`~/kajo-scratch/ffi/part4c/check-2/arc-check.txt`: "ARC 6 (at most 7)").

### Part 1: what the rows are made of (measurements only)

Release `kajo`, the lock-free way, interpreted; the main session's
`spanpar` (300 000 calls of `memcmp` over 16 bytes a caller; the plain
row a whole 64-byte ByteArray, copied; the span row a span of 16 bytes of
it; the loop alone beside them). Seven rounds, the arms rotated round by
round, every round in `part1/arms-1.txt` (17:52 to 17:54, load 4.1 to
7.2); medians in `part1/arms-1-read.txt`.

The leave-out arms are one scratch build of the start
(`patches/plain-span-arms.diff`, never committed) whose suspects a
variable turns off: C, the VM's shared counters the call bumps
(`foreignDirect`, `foreignCopied`, `foreignSpans`, `foreignErrnoCalls`);
L, the declared length's check; A, the copy's stack arena (a buffer of
the worker's made once in its place); K, the copy back; R, a span's
pending root (`registerPending`, `unregisterPending`). The start's own
binary is two arms (S1, S2), the cheat with nothing left out one (P).

| arm | plain, 1 | span, 1 | plain, 8 | span, 8 | T(8)/T(1) plain | span |
|---|---|---|---|---|---|---|
| S1 (the start) | 37.3 ms | 47.4 | 259.0 | 1037.5 | 9.79 | 29.0 |
| S2 (the start) | 37.3 | 45.3 | 251.8 | 1039.4 | 9.50 | 30.9 |
| P (nothing out) | 37.4 | 44.1 | 251.9 | 1044.2 | 9.48 | 32.3 |
| C out | 37.3 | 42.6 | 40.2 | 947.8 | 1.12 | 30.7 |
| L out | 37.3 | 42.5 | 245.8 | 1024.7 | 9.26 | 33.3 |
| A out | 37.8 | 44.3 | 251.3 | 1047.8 | 9.29 | 32.1 |
| K out | 37.3 | 44.1 | 254.7 | 1057.9 | 9.60 | 32.7 |
| R out | 37.3 | 42.3 | 252.5 | 274.2 | 9.52 | 8.68 |
| all out | 37.3 | 39.0 | 40.3 | 41.3 | 1.12 | 1.08 |
| all out, C back | 37.3 | 39.0 | 246.0 | 274.8 | 9.27 | 9.76 |
| all out, L back | 38.2 | 42.3 | 41.1 | 42.4 | 1.11 | 1.00 |
| all out, A back | 37.3 | 38.0 | 39.4 | 41.6 | 1.08 | 1.14 |
| all out, K back | 37.3 | 38.4 | 42.7 | 44.4 | 1.16 | 1.17 |
| all out, R back | 37.4 | 42.4 | 39.3 | 912.8 | 1.08 | 29.7 |

(T(n) is the row's time less the loop's, 12.1 ms in every arm.) The
plain row is the counters alone: out, eight callers take 1.12 times one
caller's time; put back alone, 9.27. The span row is the counters and the
span's pending root: each put back alone takes it back to 9.8 and 29.7.
The length check, the arena and the copy back are not causes (each out
alone or back alone reads as its neighbours). Starting position 3 held;
starting position 1 is the fix of the plain row and position 2 of the
span row.

The hot row: `price10` (six million calls of `labs`, the loop with
`abs` taken out, pass 3 of a launch; the main session's program), one
worker, the lock-free way, interpreted (off) and under the hot JIT (hot).
Every arm is a scratch build of the start in a tree of its own, run in
place (`patches/hot-arms.py`, `patches/hot-H*.diff`): H1 the `spans` flag
and its defers out, H2 the errno branch out, H3 the span argument's call
sites out, H4 the primitive's range as at 308b694, H5 the four together,
H6 (the agent's choice) `ForeignArgument` at its old size (part 4c's four
fields computed, with no storage: a cheat that holds only for a call
with no buffer). S308 is 308b694 built in a tree of the agent's own.
Medians of seven, nanoseconds a call over the loop (`part1/hot-1.txt`,
18:09 to 18:13; `part1/hot-2.txt`, 18:13 to 18:15, six arms):

| arm | off, run 1 | hot, run 1 | off, run 2 | hot, run 2 |
|---|---|---|---|---|
| S308 | 36.0 | 47.1 | 37.1 | 47.0 |
| S1 (the start) | 36.5 | 47.7 | 37.0 | 48.5 |
| S2 (the start) | 37.2 | 48.1 | 36.8 | 48.0 |
| H1 | 37.2 | 49.7 | 37.8 | 49.4 |
| H2 | 37.1 | 49.5 | | |
| H3 | 36.6 | 50.9 | | |
| H4 | 36.2 | 49.2 | | |
| H5 | 35.6 | 47.4 | 36.5 | 47.2 |
| H6 | 35.6 | 47.4 | 36.1 | 46.9 |

In these builds the start is 0.6 and 1.5 ns a call over 308b694 under the
hot JIT (the start's two arms 0.4 and 0.5 ns apart; the rule's floor for a
spread, 3 percent, is 1.4 ns), where the main session's builds read 2 to
2.8. H5 and H6 give back at least half of it in both runs (0.3 of 0.6 and
1.3 of 1.5; 0.5 and 1.6 against the mean of S1 and S2), H1 to H4 each
read slower than the start, by 1.5 to 3.2 ns: each removes code and costs
time, which is where the code lies, not what it does. By B5's letter the
cause is found (H6, `ForeignArgument`'s size, the simplest of the two);
that the difference is inside the control's floor is said beside it.

Every reader and writer of the pending roots (`part1/readers.md`):

| file:line | reader | when | the lock gave | with a worker's own slots |
|---|---|---|---|---|
| Workers/Safepoint.swift:731 | `gatherRoots`, a stop's roots | world stopped | the slot's value, `highWater` | the slot's value: a worker that stored is away (its store is before its seq_cst store of away, or its mutex-way `awayBegin`), one that cleared is past the door, which waits out the stop |
| YoungCollection/Collect.swift:670 | `globalRoots`, a young collection's, while workers run | any time | the slot's value read relaxed (`scanWords`), `highWater` | the slot's value read relaxed: a store after the scan is the case a `registerPending` after the scan was under the lock |
| Processes/External.swift:337 | `forwardPendingRoots` | a forwarding stop | the slot's value to rewrite | as `gatherRoots`; the worker reads its slot after its door |
| Processes/External.swift:368 | `pendingBuildingObjects` | a stop or any time | the value with its building byte | a worker's own slot's building byte is never written (0) |
| Workers/VM.swift:695 | `isQuiescent` | any time | `count` | `count` plus the worker slots that hold an object |
| Workers/VM.swift:716 | `pendingRootCount` (`ShellVM.close`) | any time | `count` | as `isQuiescent`: a span held in C still counts one |
| Processes/SavedProcesses.swift:255, 511 | the save, the resume | a stop, VM.init | `finalization` | unchanged |
| Workers/VM.swift:761 | the external queue's drain | a worker | the slot a handle names | unchanged: no handle is a worker's own slot |
| Processes/External.swift:293, 312 | `registerPending`, `unregisterPending` | any time | free list, `highWater`, `count` | unchanged: a worker's own slots are reserved once in VM.init, below `highWater`, never on the free list, never in `count` |

No reader needs more than a slot's value, so no model comes first.

### Part 2: the counters on the workers' own lines

`WorkerShared` gains `foreignDirect`, `foreignCopied`, `foreignSpans` and
`foreignErrnoCalls` (the line is full: 128 bytes, which `VM.init`
checks), each bumped relaxed by the worker's own thread where the call
bumped the VM's shared counter (`foreignCallMade`, `foreignCountSpans`,
`foreignKeepErrno`); `VM.counters` adds every worker's to the VM's
counters of the same names, so the run line and the tests read the same
names. `foreignRefused` stays a shared counter: the line has no room, and
a refusal is followed by the binding's body, which signals an error, so a
loop of refusals is not a loop of calls (part 1 measured no refusal row:
not measured, said). `ForeignCountsTests` (eight callers on eight workers,
a copied buffer, a buffer where it lies, a span and an `<errno>` binding,
both ways; the four counts exact) and its broken variant
`countersOneWorker` (`VM.counters` reads worker 0's line only: every count
reads less) are in the suite.

### Part 3: a span's root with no lock

Each worker owns `foreignSpanSlots` (4) pending-root slots, reserved once
in `VM.init` when the VM has a calling-C state and the table has room
(`Worker.foreignSpanBase`, the worker's last field; -1 when none): below
`highWater` before any reader runs, never on the free list, never in
`count`. `foreignSpanRoots` stores each of a call's first four spans'
objects into the worker's own slots with a seq_cst store, before
`awayBegin`, and a fifth span on takes an ordinary pending root as before;
`foreignSpanRootsRelease` clears the slots with a seq_cst store after the
door (`awayEnd`) and the copies back and before the answer (which may
allocate and so stop), and gives the ordinary roots back. The copy back
reads a slot with a seq_cst load (`foreignRootNow`). The ways out of a
call that took slots: the call made (through the release after the
copies back; the answer and its soft failure both come after), and a root
that could not be taken (`foreignSpanRoots` gives back what it took).
`pendingRootCount` and `isQuiescent` add the worker slots that hold an
object (`foreignSpanSlotsHeld`), so a span held in C counts as its root
did. The stop verifier fails a stop that finds a worker outside a call
(not away the mutex way, its word inside the lock-free way) holding an
object in its own slots (`foreignSpanSlotsStrayLocked`, in `stopWorld`'s
release under the safepoint mutex: one difference of `stopWorld`, named).
Two switches: `spanSlotsUnused` (every span an ordinary root, as at the
start: the rows' and the close test's control) and the broken variant
`spanSlotKept` (the release leaves the slot holding its object; the stop
verifier traps in a checked build, so by hand:
`KAJO_SPAN_SLOT_KEPT=1 swift test --filter aSlotLeftHoldingFailsTheStopVerifierByHand`).

Found by the rule's rows on this first form and fixed in e510ecb: eight
span callers read 1.82 and 1.85 times one caller's time (the bar is 1.5),
because the four slots of each worker lay side by side, two workers' to a
128-byte line, and eight workers' seq_cst stores wrote two lines. Each
worker's slots now begin a line of their own (16 slots reserved a worker,
the first 4 used; the slots skipped to reach the first line are 0 for
ever); eight span callers read 1.10 (`part5/rows-p4-read.txt`).

### Part 4: the hot row

Part 1's H6 (`ForeignArgument` at its pre-4c size) gave back at least half
of the start's difference over 308b694 under the hot JIT in both runs, so
by B5 the cause is found; the fix is the brief's open question 3 in a
cheaper form than a side array: the fields in an order that packs them
into 72 bytes (the four flags side by side, the root as 4 bytes in their
padding, the cell kept as a raw word with 0 for none), the size before
part 4c (104 after it). `ForeignSpanSlotTests.anArgumentIsSeventyTwoBytes`
holds it (it fails on the start, 104).

The rows by commit then showed part 2's inline counting costing a call
with no buffer 1.6 ns interpreted (7b3a37e alone: 36.9 against 35.3 and
35.1, `part5/rows-hunt1-read.txt`); the counting of a call's buffers went
out of line, as the spans' count is (9270199; 34.1 against 36.0 and 36.4,
`part5/rows-hunt2-read.txt`).

### Part 5: the rule's verdict on the final code (9270199)

Release `kajo`, each arm a tree of its own built from `git archive`, run
in place; the start's binary twice (S1, S2); seven rounds, the arms
rotated round by round, every round in `part5/rows-final.txt` (19:07:52 to
19:11:28, load 3.2 to 7.0), the reading in `part5/rows-final-read.txt`
(`part5/read.py`; "the start's" in a clause is read the stricter way, the
lower of S1 and S2). B5's two runs are `part5/b5-1.txt` and `b5-2.txt`
(19:13 to 19:17).

| clause | reading | verdict |
|---|---|---|
| B1 | S per row: T(1) plain 97 µs measured, 757 used (3 percent); T(1) span 157, 1061 used; labs 0.3, 0.4, 0.4 ns measured, 1.68, 1.07, 1.45 used; time to safepoint 9 and 126 µs measured, 191 and 155 used | the control |
| B2 | T(8)/T(1) on the head: plain 1.00 (T(2) 1.00, T(4) 1.00), span 1.11 (T(2) 1.09, T(4) 1.07); the start reads 9.82 and 28.67 | yes |
| B3 | T(1) plain 25.2 ms against 25.1 + 0.76; span 26.4 against 35.2 + 1.06; one call of `labs` the mutex way 54.3 ns against 55.6 + 1.68, the lock-free way 34.3 against 35.4 + 1.07, under the hot JIT 47.9 against 48.0 + 1.45 | yes |
| B4 | time to safepoint, 80 stops: beside eight callers of `labs` 6218 µs against 6352 + 191 (yes); beside eight span callers 6257 µs against 5027 + 155 | no (the span row) |
| B5 | under the hot JIT, against 308b694's binary: 48.3 against 49.3 and 47.7 against 48.2 ns (run 1, run 2); found in part 1 (H6), built in part 4 | the head at or under 308b694 in both runs |
| B6 | `interpret` the start's instruction for instruction (`disasm/final`); the aligned A/B's one-worker instruction ratios 1.000 on all nine kernels (`gates/ab.txt`) | yes |
| B7 | the mutex way's T(1) and T(8): plain 27.7 and 737.6 ms, span 31.7 and 789.3 (the start's 30.3/760.1 and 40.6/1461.1); the watcher's looks in the span launch 58 to 71 lock-free (the start's 64 to 816), 66 and 766 the mutex way; the pending lock's contended count is on no run line (not read) | said |

B4 reads no on the span row. The roots' reading in a stop is read in the
disassembly: `gatherRoots` is the start's instruction for instruction (it
reads the pending slots up to `highWater`, which is up to 16 slots a
worker higher now, all 0 outside a call); `stopWorld` differs only by the
part's verifier, which a release `kajo` does not run. What the row shows
instead: beside eight span callers a stop now takes what it takes beside
eight callers of a plain call (6257 against 6218 µs on the head, and the
start's own plain-call row 6352): at the start seven of the eight span
callers stood in the pending lock's queue, which is decision 125's lesson
of a third arm (a cheap arm that is cheap because its callers queue).
Said, not fixed: no change of the stop is in this module.

### The root, in one place

- Stored: `foreignSpanRoots`, after every argument was made and checked
  and before `awayBegin` (the worker inside the VM; no stop can run until
  it parks or is away, and its store of away follows the slot's store),
  seq_cst into `pendingSlots[base + k]`, k the call's span number below 4.
- Cleared: `foreignSpanRootsRelease`, after `awayEnd` (the door waits out
  any stop) and after the copies back, before the answer, seq_cst 0.
- Read: by the copy back (seq_cst, `foreignRootNow`), by a stop's
  `gatherRoots` and a forward's `forwardPendingRoots` (plain, ordered by
  the away protocol), by a young collection's `globalRoots` (relaxed, as
  before), by `pendingRootCount` and `isQuiescent` (seq_cst, the count of
  held slots added) and by the stop verifier.
- Every way out of a call that took a slot: the call made (the release
  before the answer; a soft failure of the answer comes after it), and a
  root that could not be taken (`foreignSpanRoots` gives back what it
  took). A Process terminated in the call ends after C returns, through
  the same release (`aProcessTerminatedInASpansCallEndsWithItsSlotCleared`).
  A VM closed with the call in C keeps the slot set and is not freed
  (`aCloseWithASpanLeftInCReadsWhatItRead`: the close reads the same
  report with the slot and with the start's ordinary root).
- More spans than slots: the fifth on take ordinary pending roots under the
  lock (`moreSpansThanSlotsTakeOrdinaryRoots`: 4 slots and 1 root during
  the call, 0 and 0 after).
- The close's count: `pendingRootCount` is the pending count plus the held
  slots, so a span held in C counts one as its ordinary root did.

### The counters, where each lives now

`foreignCalls`, `foreignDirect`, `foreignCopied`, `foreignSpans`,
`foreignErrnoCalls`: each worker's `WorkerShared` line, bumped relaxed by
the worker's own thread, summed by `VM.counters` (the run line, `kajo
test`'s line and the tests read the sums under the same names).
`foreignRefused`, `foreignFindings`, `foreignHeldRefused` and the door's
counters stay the VM's shared words (no room on the line; none is on a
path a loop of calls takes).

### Broken variants

| variant | what it does | the check it fails |
|---|---|---|
| `countersOneWorker` | `VM.counters` reads worker 0's line only | `ForeignCountsTests`: every count reads less (0 of 16 000 to 32 000) |
| `spanSlotKept` (by hand, `KAJO_SPAN_SLOT_KEPT=1`) | the release leaves a slot holding its object | the stop verifier: "kajo verify: worker 1's span slot 0 holds an object outside a call", a trap in a checked build (`part3/broken-spanSlotKept.txt`) |
| `spanSlotsUnused` | every span takes an ordinary root under the lock (the start) | a control, not a broken variant: the close test's other arm; `slotsDuring == 1` of the collection test reads 0 under it (not run as a test) |
| `spanNotRooted` (part 4c's, by hand) | no root at all | unchanged; not run again here |

### The disassembly diff, the A/B and the checks by hand

The diff of the hot path's objects, start (2ec275e) against the final code
(9270199) (`disasm/final/list.txt`, 19:26): 509 functions, 478 the same,
`interpret`, `primitiveSend`, `gatherRoots`, `awayBegin` and `awayEnd`
among them; 30 forms of `stopWorld` differ by the part's stop verifier
(named in part 3), and `Interpreter.init(image:)` by one store (the
worker's new last field, `foreignSpanBase`, set to -1). After part 2 the
diff read 509 of 509 the same (`disasm/part2/list.txt`).

The aligned A/B against 2ec275e (`gates/ab.txt`, 19:16 to 19:22): every
one-worker instruction ratio 1.000; every one-worker time ratio 0.991 to
1.004; the main loop moved from 0 to 32 mod 64 (said; no control arm of
the start against itself was run for the A/B).

`just arc-check` (`gates/arc-check.txt`, 19:32): names 162 of 162; check 6
reads `foreignCallMade`, `foreignCall`, `foreignPrimitive`,
`foreignSpanRoots`, `foreignSpanRootsRelease` and `foreignKeepErrno` 0,
`foreignArgument` 6 of 6. `just ios-check` 0 warnings (after 8eb7752;
before it one unnecessary `unsafe` that PATH's toolchain did not warn
of). The kernel's 287 tests: interpreted at `--verify-level all`, under
`--jit all --verify-level all`, under `--foreign check`, the default (the
hot JIT, the lock-free way) and the mutex way: all pass
(`gates/ktest-*.txt`, 19:23 to 19:24).

The main session's programs (`progs/progs-run.txt`, `progs/out/`): every
program of parts 3 to 4b in `progs.sh` both ways, interpreted and hot,
rc 0, every wrong count 0, every verifier failure count 0; `spans`,
`span8`, `errno8`, `esave` and `spanpar` both ways, interpreted and hot,
with eight workers: every wrong count 0.

What the agent tried beyond the tests: `progs/spanstorm` (eight callers
each make 20 000 `memcpy`s from a span into a span while the evaluating
Process stores fresh ByteArrays into half the destination spans and asks
for full collections), both ways, interpreted and hot, with and without
`--verify-level all`: wrong 0, verifier failures 0, `foreignSpans`
320 000 of 320 000 in each of eight launches (`progs/out/spanstorm-runs.txt`).

`just seeded` (`gates/seeded.txt`, 19:32 to 19:53) failed first:
`fastStopperLoadsFirst` was not found at its gate seeds (15 to 17). The
stop verifier of part 3 read every worker's away word and slots seq_cst,
and in the seeded build every non-relaxed load of a `VMWord` or a heap word
is a scheduling point, so every stop of every seeded VM had new points.
The verifier and the counts read them relaxed since cf01729 (in a stop,
under the safepoint mutex, the values are all they need); the second run
(`gates/seeded-2.txt`, 19:56 to 20:03) found every variant at its gate
seeds, `fastStopperLoadsFirst` at 15, and no seed search was needed.

The Linux pieces (`gates/linux.txt`, on 9270199's code, 19:22 to 19:56):
`build` rc 0 (39 warnings in `KajoVM`, as part 4c's tier), `kernel-test`
287 of 287, `vm-tests` 785 tests, 0 failed, `vm-tests-load` 785, 0 failed,
12 of 12 loops alive. `just apps` rc 0 (19:59). The new suites
(`ForeignCountsTests`, `ForeignSpanSlotTests`) under ThreadSanitizer
beside twelve busy loops (`gates/tsan/run5.log`, on 9270199's code; the
broken variant `countersOneWorker` is in the suite, `spanSlotKept` traps
and runs by hand): no report, 12 of 12 loops alive at each run's end; the
waits' largest values against their bounds: held 0.8 to 2.8 s of 600, the
ends 0.01 to 0.16 s of 3000. In a release build (`gates/release-suites.txt`,
19:41) with `ForeignSpanTests`, `ForeignParallelTests` and the switch
table: 25 tests, 0 failed. Part 4c's `spanNotRooted` by hand fails as it
did (`part5/broken-spanNotRooted.txt`: "KajoVM/ObjectMemory.swift:197:
Assertion failed").

### The rule's rows again, on the final code commit (cf01729)

cf01729 changed the verifier's and the counts' load orderings after the
verdict above was read on 9270199 (nothing on any row's path), so the
rows were run again on it (`part5/rows-final2.txt`, 20:13:23 to 20:17:00;
the machine's one-minute load 2.7 to 6.5, its fifteen-minute load 68 to
86, falling, after the sanitizer runs beside twelve loops):

| clause | reading on cf01729 | verdict |
|---|---|---|
| B2 | T(8)/T(1): plain 1.00 (T(2) 1.00, T(4) 0.99), span 1.09 (1.03, 1.06); the start 9.86 and 9.82, 28.71 and 31.10 | yes |
| B3 | T(1) plain 25.2 ms against 25.2 + 0.76; span 26.6 against 33.1 + 2.30; `labs` the mutex way 56.4 ns against 55.1 + 1.68; under the hot JIT 47.6 against 49.0 + 1.50; the lock-free way 36.2 against 35.1 + 1.08 = 36.18 | no, by 0.02 ns, on the lock-free `labs` row, the stricter reading (the lower of the start's two arms); yes against either arm alone or their mean (35.5 + 1.08); on 9270199 the same row read 34.3 |
| B4 | `labs` beside 6142 µs against 6157 + 188 (yes); span beside 6226 µs against 4912 + 148 | no (the span row), as on 9270199 |
| B5 | not run again on cf01729 (run on 9270199: under 308b694 in both runs); the hot row above reads 47.6 against the start's 49.0 and 49.9 | |
| B7 | the mutex way: plain 30.3 and 749.5 ms, span 32.2 and 812.8 (the start 30.4/748.4 and 40.4/1457.5); the watcher's looks 59 to 70 lock-free, 69 and 783 the mutex way | said |

The B3 reading on cf01729 is said as no and not run again: a rule is not
run until it reads yes. The lock-free `labs` row's seven values on the
head span 34.3 to 37.9 and the start's 33.4 to 37.0.

### The checks by hand on the final code commit (cf01729, and 7220222 for its one test)

`just arc-check` (`gates/arc-check-2.txt`, 20:31): rc 0, names 162 of
162, check 6 as before. The kernel's 287 tests (`gates/ktest2-*.txt`,
20:31 to 20:32): interpreted at `--verify-level all`, `--jit all
--verify-level all`, `--foreign check`, the default and the mutex way, all
pass. `just new-check` again on a quiet machine (`gates/new-check-2.txt`,
20:19 to 20:26): rc 0, the stale row "native=refused reason=its layout
hash is not this VM's build". `scripts/check-tier-test.sh`: 283 checks, ok
(the arc-check script changed). The disassembly diff
(`disasm/final2/list.txt`, 20:28): as on 9270199 (478 of 509 the same,
`interpret` among them; `stopWorld` and `Interpreter.init` named above).
`ForeignCountsTests` under the hot JIT as well (7220222, a test-only
commit after the last code commit), five times under ThreadSanitizer
beside twelve loops (`gates/tsan/counts5.log`): no report, 12 of 12 loops
alive each time.

The Linux pieces again (`gates/linux2.txt`, 20:32 to 21:01): `build`,
`kernel-test` and `vm-tests-load` (785 tests, 12 of 12 loops) pass;
`vm-tests` failed one test the diff does not reach,
`DelayQueueTests.theBrokenVariantsDelayWaitsForTheGlobalQueue` (the broken
variant's Delay fired 841 ms late where the test asks 900; that run's
line shows the default global queue held by 4 spinners, not 12, so the
variant's timer ran before the hold ended; `gates/linux2/vm-tests.vm.log`).
Under a clause written first (`gates/thin/clause.txt`): alone on the Mac,
0 of 5 on the head and 0 of 5 on the start (950.9 to 962.2 ms late in all
ten); the same piece passed it on 9270199 an hour before. Not shown to be
this module's; how often the Linux piece fails it is not counted (the
piece has no filter and takes 15 minutes).

## The main session's check of the follow-up

2026-12-20 and 21, by the rule written before the agent started
(`~/kajo-scratch/ffi/part4c/followup/verify/rule.txt`). The record is
`docs/decisions/128-calling-c-part-4c-follow-up.md`; what follows is what
was run and where it is. Files under
`~/kajo-scratch/ffi/part4c/followup/` (`verify/notes.md`).

What is not met beyond the agent's list:

- The tier, started after the weekly run by a detached script
  (`check/`): the core tier `failed=1` in 14 204 s on c09d95f, not run
  again. The failure is `swift-test-load`'s
  `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce(.full, startsRule:
  true)`, the hold never seen in 120 s: the third time in three modules
  (part 2's tier, part 3's, this one), in code the follow-up does not
  touch, cause not known.
- The weekly run of 2026-12-21 on the same commit: `failed=3`. The two
  relocation kernel tests read one selecting cycle where two are
  asserted (three failures in two gates); one broken case of
  `aDelayFiresWhileEveryRunnerIsInC` did not show its fault under the
  sanitizer. The relocation tests were counted under a rule written
  first (`thin/rule.txt`, with an addendum): alone with no load 0 of 10
  failed on 2ec275e and 0 of 10 on the head (11 to 24 cycles); beside
  twelve loops at `nice 5` 0 of 10 and 0 of 10 (10 to 22 cycles).
  Neither reached the weekly's layout, where the test's threads run at
  priority 37 above the loops and the kernel ends in 5 s. The edge is
  old there (the minimum of 2 cycles in every weekly run of seven, the
  same failure once on 2026-11-08). Not shown to be the follow-up's, and
  not excluded.
- Clause B4 of the rule lacked a third arm. Beside eight plain loops
  that call nothing, 80 stops take 6989 to 7038 µs to their safepoints;
  beside eight span callers 6095 on the head and 5057 on the start. The
  start's span callers were cheap for a stop because they queued at the
  pending lock.
- Two sentences above are stale: `pendingRootCount` and `isQuiescent`
  read the slots relaxed since cf01729 (`foreignRootPeek`), and
  `spanNotRooted` was run again by the agent's hand-back.

What was run:

- The diff 2ec275e..c09d95f read whole: no fault found.
- `slot8` (eight workers, one to five spans a call, collections and
  saves beside): 40 launches under ten sets of options, rc 0, wrong 0,
  `foreignSpans=53000` each time (`verify/out/`). Part 4c's programs 44
  launches and the older ones 56, rc 0.
- The rows (`rows.sh`, the lock-free way, ms a round): a buffer call 22.5
  and 242.3 at 1 and 8 callers on the start, 22.7 and 25.1 on the head; a
  span call 32.1 and 1010.9, 25.3 and 29.9. `price10` pooled, one call of
  `labs`: interpreted 37.2 ns on 308b694, 36.3 on the start, 35.7 on the
  head; under the hot JIT 47.0, 48.5 and 47.6.
- The disassembly diff (`verify/disasm/`): 509 functions, 478 the same,
  `interpret`, `gatherRoots`, `awayBegin` and `awayEnd` among them.
- The tier's files: no sanitizer report, one PAST margin (the failed
  wait) and no THIN one, `arc-check` 162 of 162 names, the A/B's
  1-worker rows 0.995 to 1.005 at instruction ratios of 1.000.

Not verified: the agent's sanitizer, seeded, release and Linux runs by
hand; the new Swift tests line by line; the leave-out arms; a forward
during a span's call by a test.
