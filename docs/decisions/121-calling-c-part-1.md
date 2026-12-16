# 121. Calling C, part 1: the call

Date: 2026-12-16. Built by a build agent from 843ea98 (the brief:
`docs/modules/ffi-call.md`, ADR 0017; as built: "As built" there), sent
back once by the main session with four faults ("The follow-up" there),
then corrected in one place by the main session itself ("The main
session's check" there), while the owner was away. The agent's commits:
eedf8d5 to 13f2e38; the main session's: cbb94b0, which is the final code
commit.

## What is not met, first

- **Five faults passed every gate and were found by the main session.**
  Four in the first hand-back, whose tier had read `failed=0`: a binding
  called through super ran the override twice on its first call and
  answered wrong; two workers resolving one binding at once freed a
  prepared signature that one of them was calling with;
  `ExternalBytes>>free` freed the memory before it marked it freed, so a
  termination in between, or two senders, freed twice; and `kajo run`
  never ended once a program had made an Ephemeron (older than this
  module). The fifth was in the fix of the third, whose tier had read
  `failed=0` too: the new primitive 177 wrote slot 1 of any pointer
  object, slot 1 of a Process is its state, and two lines of Kajo and a
  `terminate` brought the VM down (exit status 133). Each has a test that
  fails on the code before its fix. The first three and the fifth need a
  first call, a race or an object nobody would pass; every test of the
  agent's had used the plain case.
- **A call costs about 100 ns**, ten interpreted primitive sends: the
  table's lock and look-up, the checks, two temporary allocations and the
  engine's closures. Nothing was asked of it but that it be measured.
- **A byte argument is copied byte by byte.** `crc32` of 1 MiB takes 448
  µs from Kajo where zlib alone takes 33 to 45. The next part passes what
  never moves with no copy.
- **Kajo does not know which argument is a buffer's length.** `LibZ crc32:
  0 bytes: 'abc' length: 100` makes C read 97 bytes past the copy. The
  next part lets a binding say it.
- **`ExternalBytes` has two gaps left**: one Process can free it while
  another is between its check and its use, and an address derived from it
  (`+`, `asExternalAddress`) carries no size and outlives the free.
- **A termination inside `free` leaks** the memory (3 of its 4 polls):
  the safe side of freeing it twice, chosen.
- **The broken variant `heapPointerPassed` fails nothing**: that a copy is
  needed because an object can move during a call is argued from the code
  and held by no test. The holding test is a step of the next part.
- **A termination inside the exit of `Mutex>>critical:` can leave the
  Mutex taken for good** (found by the agent, older than this module, not
  fixed): the first step of the next part.
- **Where a library is opened a stop waits.** The opening moved into a
  blocking region, which lets young collections go on; a stop still waits
  for it, as for every call. The agent's comment said otherwise and was
  corrected.
- **Rows past the A/B's control by the letter**, at equal instructions
  with `interpret` the same: interpreted `st-closures` 1.026 and `arith`
  1.015 at 1 worker in the follow-up's tier (1.007 and inside in the tier
  before, 1.001 and 1.000 in the tier on the final commit). Read as the
  day's or the layout's; not established.
- **The core tier ran five times**: the first was stopped on four tests of
  the module's own; the second read `failed=2` (a test that timed a stop,
  and the size ceiling of the product's module, which grew 2.9 percent
  with the kernel's new classes and was moved); the third `failed=0` on
  2889c59; the fourth `failed=0` on 827e8a7 after the follow-up; the fifth
  `failed=0` on cbb94b0.
- Nothing in an app, a release image or a generated project calls C; no
  structures, callbacks or variadic functions; no errno; no call on a
  thread of its own. None was asked of this part.

## What was built

- **A binding is one Kajo method**: a class-side method whose whole body
  is `<cfunction: 'crc32'>` and whose typed pattern declares a C type for
  each argument and for the result, and a class-side `library` method with
  `<library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>`. Both compilers
  make its primitive 173 and refuse anything else in it. Nothing in C or
  Swift is written by the binding's author; the page for them is in
  `docs/modules/ffi-call.md`.
- **libffi 3.8.3 from its source** in the package (the target `CFFI`,
  thirteen files byte for byte the archive's, which the main session
  compared again), behind a small engine (`KajoForeign`) that the host
  hands to the VM. `KajoVM` holds no C and depends on neither.
- **Each call**: every value checked and copied into C memory first, the
  call on the sending worker inside a blocking region (every stop waits
  for it), the copies back, the answer. Nothing after the call can fail
  the primitive, so a function is called once for each send; an answer the
  heap cannot hold ends the Process.
- **The types**: the integers of 8 to 64 bits, `Float32`, `Double`,
  `CBool`, `CString`, `ByteArray` (copied in), `InOutBytes` (in and back),
  `ExternalAddress`, `Void`. A wrong value is a `ForeignError` before
  anything is called, with the function and the argument in its text.
- **`ExternalBytes`**: C memory with a size, checked on every access,
  freed by `free` or by the collector when forgotten, dead in the next
  launch of a saved image.
- **The follow-up**: the body of a binding calls the method itself
  (primitive 176), never its selector again; of two resolutions the first
  stays and the loser frees its own; a free takes the memory's stamp in
  one step (primitive 177) before C's free runs; a run ends when only the
  finalization Process waits.
- **Who may call**: `kajo run` and `kajo test` of a development image; a
  serving `kajo` only when started with `--foreign on` (ADR 0011 promises
  a client reaches no file outside the project); an app, a generated app
  and a release image not at all, which `apps` and `new-check` read on the
  binaries (`ffi=0 KajoForeign=0`).
- **Step 0**: a method's blocks are compiled with it by default under the
  JIT, after one confirming block under fixed bounds written first (the
  kernel's tests 0.984 of the wall clock of the twins, no row past 1.0013,
  eighteen launches an arm); `basicNew`'s refusals through the compiled
  form have their test.

## What the main session checked

Under rules written before each hand-back
(`~/kajo-scratch/ffi/call/verify/rule.txt` and `rule-followup.txt`):

- libffi's thirteen files against the archive unpacked again; the blocks'
  block with a reader of its own (the same numbers); the models; the
  kernel's tests at `--verify-level all` interpreted, under `--jit all`
  and under `--jit hot`.
- Programs of its own written from the author's page: five libc and libm
  functions, a binding overridden twice, a wrong type, a release image,
  `--foreign off`, eight workers; bindings compiled in a running image and
  compiled again to another function (the new one is called). The first
  hand-back failed two of them.
- After the follow-up: the same programs right on the first call,
  interpreted and under the JIT; the race test as written, in the suite
  now, `releasedInCall=0` with the race reached; the program that never
  ended ends in a second; the whole diff read, which found the fifth
  fault.
- The disassembly diff of 843ea98 against cbb94b0: 432 functions compared, 401 the same, `interpret` and `primitiveSend` among them; the 31 that differ are the ones the agent named (`primitive` for its new case and `stopWorld` with its specializations for one inlining).
- Not repeated: the agent's sanitizer, release and Linux runs by hand;
  part 7's measurement.

## Decided here, and the owner may reverse each

- Recorded with the five faults fixed and the gaps above named.
- The main session made the fifth fix itself (one guard, the one
  `instVarAt:put:` has, and a kernel test) and ran the core tier on it;
  nobody else has read that line.
- The next part is buffers: the exit of `Mutex>>critical:` and the
  holding test first, then big buffers with no copy, a faster copy of
  small ones, a length declared in the binding and checked, a mode that
  always copies and checks for writes past the end, and the call's price.
  errno and calls on other threads follow it, then apps, then structures.

## Questions for the owner, none blocking

The four of `docs/modules/ffi-call.md` ("Open questions"), each built as
recommended: the C code outside the VM's core; a serving `kajo` needs
`--foreign on`; a C string that is not UTF-8 is repaired and not refused; a
hardened `kajo` loads the system's libraries but not Homebrew's without one
more entitlement, which is asked when someone needs it.

## Not verified

- That the rows past the A/B's control are placement.
- `stopWorld`'s changed inlining (read on the disassembly, its cause not).
- A binding used from an app or over a long session.

## The files

`~/kajo-scratch/ffi/call/`: the brief's rules, the agent's work
(`blocks/`, `part1/` to `part7/`, `runs/`, `disasm/`, `gates/`,
`ab-control/`, `page/`), the tiers (`check/`, `check-2/`, `check-3/`,
`check-4/`, `check-5/`), the follow-up (`followup/`, with
`before-7b8c6f4.txt`, the new tests on the old code), the main session's
programs and runs (`verify/`, `verify/followup/`), this record
(`record121/`).
