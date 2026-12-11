# 101. The foreign-function interface's experiment: how a C call is made

2026-12-10. The experiment of `docs/modules/ffi.md`, run by the main
session on the Mac mini once part 2b's gates had ended, under a rule
written before anything was built
(`~/kajo-scratch/ffi/experiment/rule.txt`, 18:39:14, with an addendum
after the first run). Nothing under `Sources/` changed and nothing is
decided: the choice is put to the owner.

## What is not met, said first

- **By the letter of the rule libffi is not chosen**, on one clause, by
  2 nanoseconds. The owner prefers libffi; the main session wrote the
  threshold. So this is a question for the owner, not a decision.
- **Not run on the iPhone.** The verdict could not change there (the
  clause that decides is a Mac timing), and a device run needs libffi
  inside the shell app.
- **libffi was not built by the package's own build.** Its sources were
  compiled with plain clang for macOS, the iPhone and the simulator.
  SwiftPM, the frameworks spec and Linux were not tried.
- **The stub from Cranelift was not built**, so it has no row.
- The own trampoline's first row placed its arguments by hand at compile
  time and is a floor, not a price; a fairer arm was added after the
  first numbers and so decides nothing under the rule.
- The machine was not silent (the desktop app and OrbStack at 5 to 10
  percent of a core).

## The numbers

Ten C functions through each candidate: three integers; a double and an
integer; a Float32; nine integers; a variadic; a 16-byte structure in
and out; four doubles returned; a 32-byte structure returned; a C
string returned; a pointer in and out.

| Candidate | Right, of ten | ns a call, three integers | ns a call, a double and an integer |
|---|--:|--:|--:|
| A direct C call | | 1.01 | 0.88 |
| libffi 3.8.3 from source | 10 | 11.39 and 11.43 | 12.66 and 12.72 |
| The system's libffi | 10 | 14.16 and 14.22 | 13.87 and 13.62 |
| Own trampoline, arguments placed by hand | 10 | 2.20 and 3.06 | 2.28 and 2.38 |
| Own trampoline, arguments placed at run time | | 4.98 | 3.98 |
| A cast in Swift | 6 | 1.25 and 1.14 | 1.32 and 1.32 |

Medians of nine runs of 10 million calls, two runs (the second by the
rule's clause for a near result). An interpreted Kajo primitive send
costs 9.94 and 9.89 ns (the micro kernel `at` minus `base`).

- libffi adds about 33 000 bytes to an executable (the rule's bound is
  150 000).
- Its three made headers are the same file for macOS, the iPhone and the
  simulator, and its eight sources compile for all three with warnings
  only, with no configure step at build time.

## The rule's clauses

1. libffi gets a function wrong: no, 10 of 10 on the Mac.
2. It cannot be built without its configure at our build time: no, as
   far as tried.
3. It adds more than 150 000 bytes: no.
4. Its overhead a call is more than a Kajo primitive send, for either
   timed function: **yes for the second.** 11.78 and 11.84 ns against
   9.94 and 9.89, outside the runs' spread both times. For the first,
   10.38 and 10.42: inside the spread.

So the rule reads "not chosen", and names the own trampoline in its
place (the Swift cast fails the four-doubles return).

## What the letter does not say

- The margin is 2 ns on a threshold the main session picked. libffi
  passes the same clause on the other function within the noise.
- With its arguments placed at run time the own trampoline costs 3 to 4
  ns over a direct call. So libffi costs 6 to 9 ns a call more. A whole
  plain foreign call from interpreted Kajo would be about 21 ns with
  libffi and about 14 ns with the trampoline.
- The trampoline here is arm64 only and places integers and doubles.
  Structures by value, variadic calls, callbacks later and every further
  CPU are code libffi has and this would have to write.
- Calls from compiled code can later go through a stub the compiler
  makes, at about the cost of a direct call, whichever is chosen.

## The link-time table

Probed with clang (`table/probe.txt`): an object whose only content is
a pointer to `crc32` in a kept section links only when the library is
there, survives dead stripping with nothing calling it, and can carry
the request to link the library inside itself, so the Mac's and the
iPhone's link pulled libz with nothing added to the command line. A
function that exists nowhere is a link error that names it. Not tried:
whether the lowering's object writer can write that request (the app's
build phase runs no C compiler), and frameworks.

## For the owner

Which way is a call made? The main session recommends libffi, as the
owner preferred, against the letter of its own rule: 7 ns a call buys
every structure rule, variadics, a path to callbacks and every other
CPU, and the calls for which 7 ns matters are the ones a compiled stub
will serve later. The other answer is the own trampoline: faster now,
arm64 only, and the rest to write. Nothing waits on the answer until the
interface's first building part is briefed, after the JIT's next part.

## The owner's answer (2026-12-11)

In the session: "Is that 2 ns really significant?" The main session
answered that it is not in practice (libffi is 7 to 8 ns a call slower
than an own trampoline that places its arguments at run time, under 1
percent at a million calls a second) and that the rule's line was its
own pick. The owner then: "libffi". A call into C is made through
libffi, built from source (arm L above). Nothing is built yet (decision
104 records the answer).
