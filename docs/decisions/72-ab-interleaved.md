# The aligned A/B's second side, interleaved: the pattern is not there

The owner's answer to decision 66's question (2026-12-03: "Yes, as
recommended"). Measured by the main session the same afternoon with
scratch scripts only; no file of the repository changed for it. Work
files: `~/kajo-scratch/ab-interleaved/`.

## Not decided and not verified, said first

- **The machine was not silent, and its noise was larger than the thing
  measured.** System processes used one to three cores (`beside-start.txt`,
  `beside-end.txt`, read at the start and the end only), and the app this
  session runs in used one and a half more at the start. Single launches
  at 8 workers
  ran up to twice their floor (`st-closures` 406 to 806 ms), against a
  tenth above it in decision 66. A pattern of 4 to 7 percent in a median
  can be hidden by that. The rule's outcome stands as measured; a run on a
  quiet machine was not made.
- One afternoon, one machine, two builds of one commit (834739a), the
  swift.org 6.4.2 toolchain. No device. No pair of different commits.
- What in "what ran before" made the pattern on 2026-11-30 and 2026-12-02
  is not named. This measurement says what it did not follow.

## The rule

`rule.txt` (2026-12-03 16:04:46, before any build or run). Four arms over
two aligned builds of one commit, A (the base build, from an exported
tree) and B (the head build, from the working tree): AB, BA, AA and BB,
the first letter the first launch of each pair. Ten runs of `ab.sh`'s own
loop (the nine kernels at 1 worker, then at 8). In each run the four arms
ran one after another and the order rotated by one each run, so no arm
kept a place in time. Read as in decision 66, for its six kernels and
signs at 8 workers: SHOWS (5 or 6 with the sign, 0.02 or more from 1),
INVERTS (5 or 6 with the opposite sign), GONE (2 or fewer), LEANS (the
rest). Five outcomes were named before the counts: the pattern follows
the build; the position, with two different binaries only; the position
alone; it is not there; anything else.

The rule's checks held: 1440 launches, every one with a checksum, the
sides' checksums equal; at 1 worker every arm's ratio of medians within
1.6 percent of 1 on every kernel; instructions within 0.4 percent between
the sides in every 8-worker row (`read.txt`).

## Numbers

Ratio second over first at 8 workers, from 10 launches a side
(`read.txt`, made by `read.py` from the four `*-bench.txt`):

| Arm | By | arith | ivars | st-closures | storeheavy | fib | sends | With the sign | Opposite | Read |
|---|---|--:|--:|--:|--:|--:|--:|--:|--:|---|
| AB | median | 0.983 | 0.999 | 1.074 | 0.991 | 1.021 | 1.025 | 1 | 2 | GONE |
| BA | median | 0.975 | 0.990 | 1.053 | 0.994 | 1.036 | 1.024 | 1 | 3 | GONE |
| AA | median | 1.006 | 0.996 | 1.099 | 1.009 | 1.012 | 1.015 | 1 | 0 | GONE |
| BB | median | 0.996 | 0.969 | 1.037 | 0.979 | 0.978 | 0.973 | 3 | 2 | LEANS |
| AB | fastest | 0.991 | 0.990 | 1.013 | 1.019 | 1.000 | 1.000 | 0 | 0 | GONE |
| BA | fastest | 0.968 | 1.005 | 1.028 | 1.005 | 1.030 | 0.999 | 1 | 2 | GONE |
| AA | fastest | 1.012 | 1.001 | 0.970 | 1.000 | 0.977 | 0.998 | 1 | 1 | GONE |
| BB | fastest | 1.000 | 1.002 | 1.023 | 1.005 | 0.999 | 0.998 | 1 | 0 | GONE |

The medians decide. No arm SHOWS and no arm INVERTS: **outcome 4,
interleaved, the pattern is not there.**

What the rows say besides:

- The pattern does not follow the build: AB does not show it and BA does
  not invert it. It does not follow the position: no arm shows it, AA and
  BB included.
- One binary launched twice (AA) read 1.099 on `st-closures` in the ratio
  of the medians of ten. Over the nine kernels the ratio of the medians
  ran from 0.955 to 1.099 across the four arms; the ratio of the fastest
  launches from 0.968 to 1.032.
- Each kernel's floor is the same in every arm (`arith` 246 to 247 ms,
  `ivars` 234 to 235, `fib` 177 to 178, `storeheavy` 271 to 274, `sends`
  214 to 219, `st-closures` 406 to 415) and is the floor of decision 66's
  evening (`ivars` 233, `fib` 177, `sends` 214).
- As a description only, which the rule says decides nothing: in runs 1
  to 3 the medians leaned the opposite way in every arm (4, 5, 5 and 4
  kernels of six), the two arms of one binary among them.

## Read

- The pattern of 2026-11-30 and of decision 66's replica is not a
  property of `ab.sh`'s order of sides and not a property of two builds.
  By the rule it is recorded as following the time: what the machine was
  doing when those arms ran, each of them the first thing after two
  builds.
- Decision 64's reading of its two 8-worker rows stands, and so does the
  way an 8-worker row is read: with the instructions ratio and the code
  compared.
- At 8 workers on this machine a ratio of medians is not a number to
  compare, with five launches or with ten. The floor repeats from evening
  to afternoon to the millisecond or two.

## Decided

- `scripts/ab.sh` and `scripts/ab-table.py` are not changed. The rule said
  so before the counts.

## Found, and not this record's

- The ratio of the two sides' fastest launches was within 3.2 percent in
  all four arms here and within 3.1 percent in decision 66's three arms
  of round 2. It was 6.7 percent in the start against itself of
  2026-11-30. Seven arms of eight is a candidate, not a remedy shown.

## Open questions

1. Does the A/B's table print the ratio of the fastest launches beside
   the ratio of the medians at 8 workers? It is a column in
   `scripts/ab-table.py` (a change there owes the gate `ab` and the tier
   tool's test), and it changes no exit status. Recommended: yes, as a
   column to read, with the median kept; the next four core tiers then
   show whether it holds where the median does not.
