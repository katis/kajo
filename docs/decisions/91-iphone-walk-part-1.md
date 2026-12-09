# The iPhone's speed on `walk`, part 1: native code runs more instructions there, and where they go

Part 1 of `docs/modules/iphone-walk.md` (measurements only), built
2026-12-09 by a build agent from the main session's prompt
(`~/kajo-scratch/iphone-walk/prompt-part-1.md`), verified by the main
session from its files the same day while the owner was away ("Keep
working on this, independently"). Starting commit babd9a3, whose product
code is 9dbd6f3's. One commit, 3341f57, the doc's "Part 1 as measured";
no file of the product changed. `just check`: "nothing owed: docs only".
Raw files are under `~/kajo-scratch/iphone-walk/` and are named relative
to it below. The rule for parts 2 and 3 (`rule.txt`) was written at
18:04:37, after the control arms of items 1 and 4 and before the first
lever number (18:05:59).

## Not met, or weaker than asked, said first

- **The levers that fix `walk` do not move the kernel's tests.** The
  shared primitive helper's ceiling is 0.824 of the control on `walk` and
  0.996 on the kernel's tests in time (0.976 in instructions); inline
  `at:` 0.860 and 1.003. The kernels written in kasm send `at:`,
  `at:put:`, `//` and `\\` as plain sends; Smalltalk code compiles the
  common ones to special sends, which take another way. The agent's
  hand-back did not say this; the rows are in `part1/item3/table.md`.
- **The levers that gain most are over the rule's text allowance.** The
  helper's ceiling adds 4.9 percent of the product module's text, inline
  `at:` 3.8, both 10.2; the rule allows 2 and puts more to the owner. A
  form of the helper with no code at the send sites was proposed and not
  bounded.
- **No count by stepping.** lldb sat at 0 percent CPU at launch for three
  minutes, twice; the agent took it for a debugging authorization prompt,
  killed lldb by pid and answered nothing. A prompt may still stand on
  the mini's screen. The path was counted by reading the disassembly, by
  micro kernels and by a counting build.
- **Positions 5 and 8 are not decided.** No build with fewer native
  instructions ran on a device. The iPad's slow mode did not come (0 of
  20 launches), and the shell has no way to ask for a waiting thread.
- **The Mac was not quiet in item 3** (`corespotlightd` at 150 percent of
  a core at its start): the run's spread is 0.037 in time and under 0.010
  in cycles. No kernel the rule reads "near" was run a second time.
- Two cheating arms answered wrong or crashed and were dropped where they
  did (the helper with no save on `alloc` and the tests, with a partial
  save on the tests).
- Why the product's configuration runs 0.84e9 more instructions than
  `--full` on `walk` is not located.

## What was measured

**The Mac, twelve kernels and the kernel's tests** (`part1/item1/
table.md`, five rotated launches an arm, 17:36:51 to 17:43:53). `walk` is
the only kernel where native code executes more instructions than the
interpreter: 1.260 in the product's configuration and 1.229 with
`--full`, at 0.947 and 0.931 of its time. The kernel's tests: the
product's configuration 0.953 of interpreted in time with 1.057 of its
instructions; `--full` 0.842 and 0.941.

**One primitive send** (`part1/item2/`). By micro kernels a send to a
primitive method costs 237 to 295 instructions interpreted and 399 to 449
natively, 154 to 167 more, for `\\`, `at:`, `at:put:`, `basicNew` and
`class` alike; a send between two native methods costs 116 natively and
127 interpreted. By reading the disassembly the way out and back is about
180: the inline send 45, the primitive method's activation 42,
`nativeInvoke` 75 (`nCode` and `regsAt` each read the method's
bytecodes), `nativeContinue` 50 (the stepping check and `nativeResume`'s
table walk), the resume function 3 to 8. The counting build agrees with
the run line: 62 918 668 primitive calls on `walk`, `at:` and `\\` 21
million each, `//` 12.6 million, `at:put:` and `basicNew` 4.2 million
each.

**The levers, each as a cheating build** (`patches/lever.diff`,
`part1/item3/table.md`, two control arms, 18:06:50 to 18:27:33), `walk`
over the control:

| lever | time | instructions | instructions over interpreted | text |
|---|--:|--:|--:|--:|
| a shared helper that runs the primitive and continues, full save | 0.824 | 0.664 | 0.844 | +4.9 % |
| inline `at:` in hot functions | 0.860 | 0.762 | 0.969 | +3.8 % |
| both, with inline `at:put:` | 0.784 | 0.556 | 0.707 | +10.2 % |
| the wrapper skips `regsAt` and `invoke` | 0.984 | 0.980 | 1.246 | 0 |
| `nativeContinue` answers "go on" early (unsound as cheated) | 0.968 | 0.960 | 1.221 | 0 |

No lever costs a kernel by the rule. The helper also reads `sends` 0.726,
`alloc` 0.817 and `closures` 0.715; the early answer `st-closures` 0.728
and `closures` 0.911. Inline `at:put:` falls back on nearly every store
of `walk` (a young node into an old chunk).

**The devices' baseline** (`part1/item4/`, ten interleaved launches an
arm from one bundle), native over interpreted:

| device | kernel | time | instructions | cycles | clock |
|---|---|--:|--:|--:|--:|
| iPhone 13 Pro | `walk` | 1.090 | 1.259 | 1.035 | 0.947 |
| | `fib` | 0.314 | 0.588 | 0.300 | 0.964 |
| | `sends` | 0.493 | 0.893 | 0.459 | 0.931 |
| iPad Pro | `walk` | 0.952 | 1.260 | 0.952 | 1.000 |
| | `fib` | 0.274 | 0.588 | 0.269 | 0.980 |
| | `sends` | 0.522 | 0.893 | 0.519 | 0.996 |

On the iPhone the clock is lower under native code for every kernel (3
to 7 percent), and `walk`'s cycles are 3.5 percent above the
interpreter's: both parts are there. The iPad's clock does not move. 56
of the iPhone's 60 launches began at "nominal"; the repository's own
shell is back on both devices (`part1/item4/restore.txt`).

## The starting positions

Held: 1 (the excess is in primitive sends), 2 (it is the way out and
back, not the primitive) and 6 on the iPhone (the clock is lower for
every kernel). Wrong: 3 in its mechanism (the two routes cost the same
per send) and 4 as written (the cost per primitive send is the same
everywhere and shows as an excess only on `walk`). Not decided: 5, 7 (by
the rule: what gains is over the text allowance) and 8.

The brief was wrong in two sentences: in the product's configuration
`at:` leaves through `k_send_rest` and VT_SEND_SLOW, not VT_INVOKE; and
"only 15 percent faster" for the kernel's tests is `--full`'s number, the
product's is 4.7.

## Decided by the main session while the owner was away

Each may be reversed.

1. Part 2 is built as the agent recommends, revised in the brief: the
   helper in a form that adds no code at the send sites, bounded first
   and built only if it passes the rule within 2 percent of text; then a
   sound form of the early answer in `nativeContinue`; decision 90's step
   0 with them. A lever over 2 percent of text is not built and its
   numbers go to the owner.
2. Inline `at:` is not built in part 2.
3. The rule as the agent wrote it stands for parts 2 and 3.

## For the owner, none blocking

1. The helper fixes `walk` and the other kasm kernels and leaves the
   kernel's tests where they are. Is `walk` still the row to fix first?
   Built so, because it is the row the owner named and the cheap form
   costs little.
2. The product's configuration is 4.7 percent faster than interpreted on
   the kernel's tests, with more instructions. Recommended: after this
   module, a measurement of where that run's time goes, before any lever
   is named for it.

## Not verified

- Whether a prompt stands on the mini's screen from the two lldb
  launches.
- The helper's form with no send-site code: not bounded, not built.
- The cheating builds' disassembly was not read.
- Anything of the levers on a device.

## The owner's answers (2026-12-09)

Both questions were explained again in plainer terms and answered the
same evening, while the build agent of parts 2 and 3 ran.

1. Is `walk` still the row to fix first, when the fix leaves the
   kernel's tests where they are? "Just continue". The `walk` fix is
   built first, as it was running (decision 92).
2. A measurement of where the product's configuration spends the
   kernel's tests? "yeah, measure and fix". The next module measures
   where the shipped configuration loses time on real Smalltalk code and
   fixes what the measurement names, before compiling in the process.

## Corrected 2026-12-10

"4.7 percent faster than interpreted" (the product's configuration on
the kernel's tests) and "15.8 percent" (every method) were ratios of
whole runs, and three tests of the run sleep 2 s each by design, in
every arm. Without those three the tests' own times sum to 5.27 s
interpreted, 4.74 s in the product's configuration and 3.41 s with every
method: 10 percent and 35 percent faster. The instruction ratios (1.057
and 0.941 there) did not hold the sleeps. The main session's look on
0f10eb2, `~/kajo-scratch/product-config/look/`; the brief
`docs/modules/product-config.md` starts from it.
