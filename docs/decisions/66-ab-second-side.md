# The aligned A/B's second side at 8 workers: measured, cause not decided

The owner's answer to decision 64's question 4 (2026-12-02: "Choose the
best possible options for the future"; the main session chose yes).
Measured by the main session the same evening, with scratch scripts only;
no file of the repository changed. Work files:
`~/kajo-scratch/ab-second-side/`.

## Not decided and not verified, said first

- The cause of the pattern is not decided. Under the rule written before
  the counts, the three arms of round 2 gave an outcome the rule does not
  name.
- The arms of a round ran one after another, so an arm and the time it ran
  at are not apart. The arm that showed the pattern ran first, straight
  after the two builds.
- Two builds of one commit were compared (4521571). No pair of different
  commits was measured.
- One evening, one machine (the mini, M2 Pro, 8 performance and 4
  efficiency cores), swift.org 6.4.2. No device.

## The thing

`scripts/ab.sh` runs, for each kernel, the base build and then the head
build. In two tables of 2026-11-30, the start against itself and the start
against the head, the second side read the same way kernel by kernel at 8
workers: slower on `arith`, `ivars`, `st-closures` and `storeheavy`, faster
on `fib` and `sends`, each by 4 percent or more. Decision 64 read two rows
of its A/B through that.

## The rule

`rule.txt` (2026-12-02 21:29:07, before the first run) and `rule-2.txt`
(21:35:31, before round 2). For the six kernels and their signs, an arm
SHOWS the pattern when 5 or 6 have the sign with the ratio 0.02 or more
from 1, and the pattern is GONE when 2 or fewer do. The replica must show
it or nothing else of the round is read.

## Numbers

Ratio of the medians, second launch over first, at 8 workers:

| Arm | Runs | arith | ivars | st-closures | storeheavy | fib | sends | Of 6 | Read |
|---|--:|--:|--:|--:|--:|--:|--:|--:|---|
| 2026-11-30, start against head | 5 | 1.053 | 1.096 | 1.065 | 1.069 | 0.952 | 0.971 | 6 | the thing |
| 2026-11-30, start against start | 5 | 1.077 | 1.071 | 1.066 | 1.048 | 0.955 | 0.959 | 6 | the thing |
| round 1, replica (8 workers only) | 10 | 1.014 | 1.011 | 0.995 | 0.986 | 0.982 | 1.013 | 0 | not reproduced |
| round 2, replica (ab.sh's loop) | 5 | 1.032 | 1.065 | 1.046 | 1.038 | 0.944 | 0.954 | 6 | SHOWS |
| round 2, sides swapped | 5 | 1.005 | 1.034 | 1.033 | 1.020 | 0.974 | 1.021 | 4 | does not decide |
| round 2, one binary twice | 5 | 0.990 | 1.011 | 1.039 | 0.989 | 0.985 | 0.962 | 2 | GONE |

Round 1 ran the 8-worker rows alone, 10 runs, in four arms (replica,
swapped, one binary twice, 1 s of idle before every launch). Its replica
did not show the pattern, so by the rule none of its arms is an answer.
What it left out of `ab.sh`'s loop: the 1-worker rows that run before the
8-worker rows in every run. Round 2 ran `ab.sh`'s own loop.

What the rows say besides:

- At 1 worker every arm is within 0.8 percent on every kernel (medians).
- At 8 workers each kernel has a floor that every arm reaches (`ivars` 233
  ms, `fib` 177, `sends` 214, `storeheavy` 270 to 271, `st-closures` 405
  to 407) and single launches up to 10 percent above it. A median of five
  launches a side moves with how many of the five land at the floor.
- In the arms of 2026-12-02 instructions are within 0.5 percent in every
  row and cycles within 1.6 percent. The time that moves is time the workers were not on
  a core.
- The ratio of the two sides' fastest launches was within 2.1, 1.1 and 3.1
  percent in round 2's arms, where the medians were within 6.5, 3.4 and
  3.9. It was not tighter in the start against start of 2026-11-30 (6.7
  against 7.7), so it is not shown to be a remedy.
- In round 2's replica the pattern is in the first two or three runs
  (`ivars` 233 and 233 against 254 and 256; `storeheavy` 272 and 271
  against 296 and 296) and mixed after them.

## Read

- The pattern is real and it is not the Delay queue's: it came a third
  time, on two builds of one commit, with `ab.sh`'s own loop. Decision
  64's reading of its two rows stands.
- It needs the 1-worker rows before the 8-worker rows: without them no arm
  showed it.
- It is not the position alone (one binary twice: gone) and it is not the
  build alone (sides swapped: one kernel of six inverted). Which of the
  two it leans on is not decided, because the arms ran in a row.
- The lesson of the seeded scheduler's record stands with a number: a row
  at 8 workers of a tier's A/B decides nothing without the instructions
  ratio and the code compared. On one commit a median of five moved 6.5
  percent.

## Decided

- `scripts/ab.sh` and `scripts/ab-table.py` are not changed. The rule said
  so before the counts, and no remedy is shown by these numbers.

## Found, and not this record's

- A second measurement that would decide: the arms interleaved run by run
  (so that an arm and its time are apart), each build in both positions,
  10 runs, and the fastest launch read beside the median. A row of
  `docs/PLAN.md`, an idea, not briefed.

## Open questions

1. Is that second measurement made? Recommended: yes, as a small
   measuring follow-up when the machine is free, before any change to
   `ab.sh`. Until then the 8-worker rows are read with the instructions
   ratio and the code compared, as now.

## The owner's answer, 2026-12-03

The main session listed six questions of the night in its report of
2026-12-03 and asked whether it takes the recommended option on each. The
owner: "Yes, as recommended".

1. The second measurement is made: the arms interleaved run by run, each
   build in both positions, under a rule written first, before any change
   to `scripts/ab.sh`. It is a measuring follow-up of the main session's
   and a record of its own.

## Since, 2026-12-03

The second measurement was made the same afternoon:
`72-ab-interleaved.md`. Four arms (AB, BA, AA, BB) over two builds of one
commit, ten runs, the arms' order rotated each run. No arm showed the
pattern and none inverted it. By the rule written first it does not
follow the build or the position; it is recorded as following the time.
`scripts/ab.sh` is not changed.
