# The product's configuration on real code, part 1: where its time goes, and what a wider subset buys

Part 1 of `docs/modules/product-config.md` (measurements only), built
2026-12-10 by a build agent from the main session's prompt
(`~/kajo-scratch/product-config/prompt-part-1.md`), verified by the main
session from its files and by a run of its own the same night while the
owner was away ("Keep working on this, independently"). Starting commit
a4c8d79, whose product code is 36da6c1's. Two commits, 9266cc8 and
bbad344, both the doc's "Part 1 as measured"; no file of the product
changed. `just check`: "nothing owed: docs only". Raw files are under
`~/kajo-scratch/product-config/` and are named relative to it below. The
rule (`rule.txt`) was written at 01:04:30, after item 1's control arms
(ended 01:04:05) and before the first lever number (01:12:28).

P is the product's configuration (what `kajo aot` compiles by default:
methods that loop and the methods they send to), F every method
compiled, I interpreted. "The kernel's tests" are the 268 that do not
sleep; "the development tests" are the development image's own 95.

## Not met, or weaker than asked, said first

- **Most of P's distance to F is not the crossings.** The brief's first
  starting position was that the 16.7 million hand-overs between native
  code and the interpreter are the loss. Each costs about 90 cycles more
  than an interpreted send, which is a tenth of the run's cycles.
  Removing nine tenths of them takes P to 0.906 of its own time; F is at
  0.721. The other two thirds of the distance is the interpreter running
  code, bound methods among it: 30.0 million interpreted activations of
  methods that have native code, because a method called from
  interpreted code runs interpreted whether it is bound or not. No lever
  for that was bounded.
- **No rule-based lever the agent measured passes within 2 percent of
  text.** The subset that also follows five special selectors (`=`,
  `~=`, `size`, `at:`, `at:put:`; "Spe") gains 9 percent on the kernel's
  tests and adds 2.3 percent of text. The two that pass within 2 percent
  (PK +1.0, PD +1.2) are lists of method names taken from one test row's
  profile, which a product cannot carry as a rule.
- **A cheaper crossing was not bounded by a build**, only by arithmetic
  (16.66 million times 90 cycles of 15.4e9). The parts of one round trip
  are each function's size in the disassembly, not the path's count.
- **Hl as bounded here is not decision 92's.** The lean primitive helper
  that decision 92 recorded at 0.885 on `walk` trapped in the kernel's
  tests in every launch (rc 133 and 138, `part1/item5/raw-A.txt`). A
  second form that checks sp, fp and hdr reads 0.987 on `walk` and costs
  the kernel's tests 2 percent. Which primitive moves the registers was
  not found.
- **The machine was not quiet** (Spotlight and XProtect at one to two
  cores at times; each raw file's `beside` lines). Every run interleaved
  and rotated its arms and each clause carries its run's own spread.
- **The development tests are a small row**: 0.43 s of tests. Its ratios
  moved between runs (Spe 0.914 and 0.947, PK 0.925 and 0.969).
- **The main session's check covered one row.** It reran the subset
  lever on the kernel's tests only; the counting build's tables, the
  micro kernels and the E, Hl, R and SS arms are the agent's files, read
  and recomputed but not run again.

## What was measured

**The measure** (`part1/item1/table.md`, five rotated runs, I, C, C2, F):

| row | P/I time | P/I instr | F/I time | F/I instr | C2/C time |
|---|--:|--:|--:|--:|--:|
| the kernel's tests (268) | 0.899 | 1.050 | 0.648 | 0.925 | 0.998 |
| the development tests (95) | 0.966 | 1.032 | 0.642 | 0.946 | 0.978 |

The twelve kernels: P and F within 2.2 percent of each other on every
one; the start against itself 0.0256 in time and 0.0084 in cycles.

**Where P's time goes** (a counting build, `patches/count.diff`;
`part1/item2/tables-P-ktests.md`):

- P is inside native code for 1.83 s of the kernel's tests' 4.78 s (38
  percent). The interpreter runs the rest.
- The interpreter activated bound methods 30.0 million times and bound
  blocks 5.6 million, against 7.1 million unbound methods and 4.5
  million unbound blocks.
- 16.66 million crossings into an unbound callee. One callee makes 73
  percent (`Symbol>>=`), five make nine tenths (`OrderedCollection>>size`,
  `Character>>=`, `OrderedCollection>>at:`, then the compiler's
  `literal:sameAs:`). The first four are the fallbacks of special sends.
  The subset takes callees from `send` instructions only, so no
  implementor of a special selector is ever compiled for being sent.
- Native code is entered at a return 16.66 million times, at a poll
  49 276 times, at a slice's start 9822 times.
- One round trip, per iteration with the base kernel taken away
  (`micro/*.kasm`, `part1/item2/micro-raw.txt`; recomputed by the main
  session from the raw rows):

| | instructions | cycles |
|---|--:|--:|
| a send interpreted | 127 | 21 |
| a send native to native | 116 | 13 |
| a native send to an unbound method (a crossing) | 690 | 111 |
| special `=` on Symbols, interpreted | 294 | 55 |
| the same from native code into an unbound `=` | 768 | 125 |
| the same with every method compiled (through the VM) | 392 | 52 |

**Where F's time goes** (`part1/item3/tables-F-ktests-map.md`): F
crosses 797 times and calls the VM 79.3 million times, once every 740
instructions. Special sends whose inline path does not apply are 53
percent of the calls (`at:put:` and `size` have no inline path in the
lowering; `=` has one for SmallIntegers only), the primitive helper 27,
instructions the VM runs (`pushClosure`, `class`) 17, block values
through VT_INVOKE 799 calls. A quarter of the helper's calls took
`nativeContinue` after a stop (decision 92's early answer switched off
until the next native entry); in P 0.1 percent.

**The bounds** (`part1/item5/table-A.md`, `table-B-P.md`, `table-B-F.md`,
`table-Q-P.md`; text on the kernel image, start 3 435 092 bytes):

| lever | kernel's tests /C | development tests /C | crossings | text | verdict |
|---|--:|--:|--:|--:|---|
| Spe: callees through `=` `~=` `size` `at:` `at:put:` too | 0.906 | 0.947 | 1.81 M | +2.3 % | passes on speed, over text |
| Sp: through every special selector | 0.904 | 0.931 | 1.54 M | +4.6 % | over text |
| PK: 13 methods named by the kernel tests' profile | 0.878 | 0.969 | 0.79 M | +1.0 % | passes (a list of names) |
| PD: 27 named by the development tests' profile | 0.899 | 0.918 | 1.47 M | +1.2 % | passes (a list of names) |
| D2: callees to depth 2 | 0.957 | 0.826 | 16.89 M | +24 % | over text |
| D2s: depth 2 with specials | 0.849 | 0.701 | 0.59 M | +30 % | over text |
| D3s: depth 3 with specials | 0.804 | 0.685 | 0.32 M | +49 % | over text |
| CLs: the closure with specials | 0.749 | 0.655 | 0.02 M | +59 % | over text |
| SS: a special send that misses is a native send (cheat) | 0.992 | 0.972 | 16.70 M | +9.7 % | near twice, does not pass |
| SS on F, against F | 0.924 | 0.931 | - | +5.9 % of F's | over text |
| E: `nativeContinue`'s early answer | 0.999 | 0.980 | - | 0 | near twice, does not pass |
| Hl, second form | 1.020 | 1.006 | - | 0 | costs the kernel's tests |
| R: the token refreshed in `nativeContinue` | 1.005 | 0.992 | - | 0 | costs `st-closures` 1.32 |

F on the same rows is 0.721 and 0.664 of C at +250 percent of text. No
subset lever costs a kernel. Under stops (`--young stw`, run Q) R takes
the helper's calls after a stop to 0 and reads `alloc` 0.966 and `walk`
0.990; no test row moves.

## The main session's check, and what it added

A scratch clone of a4c8d79 with the agent's `patches/subset.diff`
(`verify/tree`, `verify/run.sh`, `verify/texts.txt`, `verify/ktests.txt`;
02:20:43 to 02:23:05, five rotated runs of the kernel's 268 tests, arms
I, P, Spe, Spe3, Spe1 and P again; `contactsd` and `mediaanalysisd` at
half a core each beside it).

- The texts are the agent's to the byte: P 3 435 092, Spe 3 514 032, Sp
  3 593 928.
- P/I 0.895, P against itself 0.999, Spe/P 0.904 in time and 0.901 in
  cycles with 1.82 million crossings. The agent's 0.906 and 0.909 hold.
- **Three selectors do what five do.** The subset that follows `=`,
  `size` and `at:` only ("Spe3") reads 0.904 in time and 0.903 in cycles
  with 1.77 million crossings, at 3 488 300 bytes: +1.55 percent, inside
  the 2 percent a default may add. `=` alone reads 0.922 with 3.65
  million crossings at +0.66 percent; `=` and `size` are +1.02 percent
  (not timed).
- Not run by the main session: the development tests and the twelve
  kernels under Spe3. Part 2 reads it by the rule on its real build.

## The starting positions

1. The crossings are the loss: **wrong**. They are a tenth of the run
   and a third of the distance to F.
2. A wider subset removes most crossings between P's text and F's:
   **held**. The closure with specials leaves 22 000 crossings at +59
   percent of text (F +250) and 0.749 (F 0.721).
3. A cheaper crossing: **not decided**. Its ceiling is the tenth that
   binding the callees takes for 1 to 2 percent of text.
4. Most of F's slow calls are block values through VT_INVOKE: **wrong**,
   799 of 79.3 million.
5. Hl and E are small on real code: **held**; neither gains on a test
   row.
6. The token's refresh after a stop matters to F, not P: **held** (25 to
   34 percent of F's early answers lost, 0.1 of P's), and recovering
   them moves no test row.
7. The tools' tests behave like the kernel's: **held in direction**; they
   cross 0.73 million times and their loss is interpreted bound code.

## Decided by the main session while the owner was away

The owner may reverse each.

- Part 2 builds the subset that follows special selectors, with the
  selectors `=`, `size` and `at:` as the default **if** it passes the
  rule on its real build (a gain on the kernel's tests and, because the
  three were chosen with the kernel tests' profile in view, a gain on
  the development tests too; no kernel costs; at most 2 percent of
  text). If it does not pass, it ships as an option and the default is
  the owner's question.
- The closure with specials is built as an option of `kajo aot` that no
  default chooses (the brief's question 2, as recommended).
- PK and PD are not built. A list of names from a test run's profile is
  evidence that the gain exists within 1 percent of text, not a rule.
- E, Hl and R are not built. SS is kept as a lever for F and for the
  tier that compiles in the process.
- Part 2 also measures, with a cheating build and nothing committed, the
  ceiling of letting the interpreter enter native code when it activates
  a bound method. Building it would change ADR 0015 ("the interpreter
  leaves for native code only in `pollSlow` and `returnSlow`";
  `interpret` unchanged), which is the owner's.
- Part 3 (the devices) is a build agent of its own after part 2.

## For the owner, none blocking

1. The agent asked whether +2.3 percent of text is acceptable for Spe as
   the default. The three-selector form gives the same gain inside the
   limit, so the question falls away if part 2's real build passes; the
   default then changes without asking, as the brief allows.
2. Should the interpreter enter native code at a send to a bound method?
   Asked again with part 2's ceiling.

## Not verified

- Why the lean primitive helper's first form traps in the kernel's
  tests; decision 92's "Hl" lever is recorded there with a ceiling from
  `walk` alone.
- The levers on Linux and on the devices; subsets built on F.
- Why the three-selector subset crosses slightly less than the
  five-selector one (1.77 against 1.82 million).
- The carried items of decision 92 (the load and compare in
  `nativeContinue`; whether a prompt stands on the mini's screen).

## Found, not this module's

- F's special `=` through the VM costs more instructions than the
  interpreter's own send (392 against 294).
- `Symbol>>=` and `Character>>=` restate `Object>>=` (`^self ==
  anObject`); 12.9 million of the kernel tests' sends land on them, most
  from `Collection>>includes:`.

## Answered 2026-12-10

Question 2 (should the interpreter enter native code at a send to a
bound method), the owner: "Whatever makes sense for a production grade
implementation". The main session read it as a delegation and decided
from part 2's measurement by a rule written before it read the numbers
(`~/kajo-scratch/product-config/enter-native/rule.txt`): not built now,
a part-1 item of the module that compiles in the process (decision 94).
Question 1 fell away: the three-selector subset passed and is the
default.
