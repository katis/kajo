# 95. The product's configuration on real code, part 3: the devices

2026-12-10. Measured by a build agent from
`~/kajo-scratch/product-config/prompt-part-3.md` (start 929fb50, final
code commit e42e60d, the doc 94ca8dc), verified by the main session
while the owner was away. The brief is `docs/modules/product-config.md`
("Part 3 as measured"); the rule is
`~/kajo-scratch/product-config/part3/rule.txt` as written at 06:31:31,
before any device row, no addendum. Nothing of the product changed and
no tier ran: the one commit is a doc. Raw files are under
`~/kajo-scratch/product-config/part3/` and are named relative to it.

## Not met, said first

- **The devices read one of the Mac's two test rows.** The kernel's 268
  tests ran on the iPhone and the iPad; the development image's 95
  tests, the row on which the Mac read the smaller gain (0.94), are not
  in the shell's bundle and the rule did not ask for them.
- **No iPhone block was wholly at "nominal".** Block 1 started 40 of
  its 50 launches at "nominal" and 10 at "fair"; block 2 started at
  "nominal" after three probes and ran 42 of 50 at "fair". The rule's
  two readings (all launches, and the most common state alone) agree in
  both blocks, so the verdict holds; "the iPhone at nominal" is eight
  launches an arm of block 1.
- **Two launches of 200 read no worker thread, and the agent's table
  took their zeros as values.** The iPhone's block 1, arm O2, run 5 and
  block 2, arm N, run 8 print `workers_n=0 w_cycles=0 w_instr=0`: the
  patch's probe found no worker in the VM's thread list when it took
  its base. The agent's `scripts/table.py` put the zeros into the
  medians of cycles, and its notes say "workers_n=1 on every launch".
  The main session read every ratio again with the two rows dropped and
  with the process's own cycles (`ru_cycles`): each is the table's to
  three digits (`../verify3/read-cycles.txt`). Why the list was empty
  twice is not established; the time (`us_sel`) of both launches is
  whole.
- **The Mac check is one launch an arm**, a check that each arm binds
  the module it names and passes the same tests, not a measurement.
- **The Mac was not quiet** (`mediaanalysisd` at 272 percent at the
  iPhone's first block's start, `corespotlightd` at 128 percent across
  the iPad's blocks). The devices' timing is their own; what ran beside
  could only delay a launch's start.
- **Native `walk` on the iPhone still reads 1.016 and 1.017 of
  interpreted** at "fair" (cycles 0.977 and 0.978 at 0.961 and 0.964 of
  the clock), decision 92's row again; a control here, three launches
  an arm.
- **The counters are a scratch patch.** The shells' tests mode has no
  worker cycles, clock or end thermal state, and binds only the one
  module; the next device row of tests needs `device.diff` again.

## What was measured

One bundle a device from a scratch clone with an uncommitted patch
(`device.diff`): the kernel image's module under the start's rule (O,
`--subset callees`, 1165 methods), the same object linked a second time
(O2, the control), the default's (N, 1207 methods) and the closure's
(CL, 2203 methods), beside interpreted (I). A launch is `mode=tests
workers=1`; its value is the sum of the passed tests' own times over
part 1's list of 268. Two blocks a device, ten launches an arm, the
arms rotated each run.

| device, block | start states | I | O | O2 | N | CL | N/O time | N/O cycles | verdict |
|---|---|--:|--:|--:|--:|--:|--:|--:|---|
| iPhone 1 | 40 nominal, 10 fair | 5602 | 5117 | 5120 | 4634 | 3890 | 0.906 | 0.902 | GAINS |
| iPhone 2 | 8 nominal, 42 fair | 5701 | 5219 | 5213 | 4702 | 3949 | 0.901 | 0.904 | GAINS |
| iPad 1 | 50 nominal | 8048 | 7448 | 7449 | 6777 | 5810 | 0.910 | 0.909 | GAINS |
| iPad 2 | 50 nominal | 8044 | 7449 | 7444 | 6778 | 5807 | 0.910 | 0.910 | GAINS |

Medians of ten in ms. O2 over O read 0.999 to 1.001 in time and in
cycles in every block, so the spread is the rule's floor, 0.015, and
the gain is six times it. No launch failed or hung (200 test launches,
24 control launches, every one 271 of 271 with 268 selected), and no
launch was above 1.08 times its arm's fastest (the iPad's slow mode did
not come; an arm's ten launches span at most 1.056 on the iPhone and
1.008 on the iPad).

**Verdicts by the rule:** the iPhone GAINS and GAINS, D1, "the default
stands on the device"; the iPad the same. The devices are read apart.
The Mac's 0.906 (decision 94) is 0.901 to 0.910 on the devices.

Native against interpreted, medians of ten (time, cycles, instructions,
clock):

| device, block | N/I | O/I |
|---|---|---|
| iPhone 1 | 0.827, 0.808, 0.960, 0.976 | 0.913, 0.895, 1.053, 0.979 |
| iPhone 2 | 0.825, 0.808, 0.960, 0.982 | 0.915, 0.894, 1.053, 0.979 |
| iPad 1 | 0.842, 0.843, 0.960, 0.996 | 0.925, 0.927, 1.053, 0.996 |
| iPad 2 | 0.843, 0.844, 0.960, 0.996 | 0.926, 0.927, 1.053, 0.996 |

On the kernel's tests the default's module is 16 to 17 percent faster
than interpreted on both devices, where the start's was 7 to 9. The
iPhone's clock under native code is 2 percent below the interpreter's
(decision 91's, known); the iPad's does not move.

The closure (printed, it decides nothing): 0.839 and 0.840 of the
default in time on the iPhone, 0.857 on the iPad; 0.69 and 0.72 of
interpreted. The controls: `fib` natively 0.303 and 0.305 of
interpreted on the iPhone, 0.273 and 0.261 on the iPad; `walk` 1.016
and 1.017 on the iPhone, 0.889 on the iPad; every checksum right.

## The main session's check

From the raw rows, with a reader of its own
(`../verify3/p3.py`, `p3b.py`, `read.txt`, `read-cycles.txt`):

- Every ratio of both tables above and the closure's, all launches and
  the most common state alone: the agent's to three digits.
- V4: 200 of 200 launches `total=271 passed=271 failed=0 errored=0
  vm_error=0 n_sel=268 n_excluded=3`.
- Each arm bound the module it names in every launch (`bind=` and
  `native_generated=` 1165, 1165, 1207, 2203; bound methods 1583, 1583,
  1620, 2419), and I bound none.
- The rotation: the five arms' order moves one place each run, in every
  block; launch times are in order.
- V2's deviation (the value summed in the app): the sum of `us` over
  the passed tests of `part1/item1/kernel268.tests`, read from each
  launch's event stream in the console logs, equals `us_sel` in 200 of
  200 launches.
- The two rows with no worker thread, found by this reading and not in
  the hand-back.
- The commit is one doc file; the working tree is clean; no process of
  Kajo was left; `restore.txt` has both devices' plain shell installed
  with rc 0; both codesign watches are empty and no prompt was met.

Not checked by the main session: the devices' screens (that the plain
shell is what is installed is `restore.txt`'s word); the bundle's
dylibs' hashes against the Mac check's.

## Decided by the main session (the owner may reverse each)

1. The three-selector default stands on both devices, by the rule
   written first. Decision 94's choice is not reopened.
2. The module is done: part 1 measured, part 2 built, part 3 measured.
   Its row in the plan reads built.
3. The patch's counters (worker cycles, instructions, clock and the end
   thermal state on the tests mode's line, a module chosen by name) are
   not put into the shells now. They are wanted the next time a tests
   row runs on a device, and the module that compiles in the process
   will need such a row; its brief carries them as an item.
4. The development tests on the devices are not run now: the default
   was judged on the row the rule named, and the Mac's second row
   gained too. They are a row of that same later module.

## For the owner (not blocking)

Nothing new. Still open from before: the return helper (decision 83's
question 1; recommended no).

## Not verified

- Why the VM's thread list held no worker at the probe in two launches
  of 200 (a reading: the probe runs before the worker thread has
  registered; not shown).
- The new default on Linux beyond the gate, and at more than one worker
  on a device.
- Carried from decision 94: why `arith` spreads 3 percent between arms
  that run the same bytes.

## Found, not this module's

- On the devices the start's module ran 5.3 percent more instructions
  than the interpreter on the kernel's tests and still took 0.89 to
  0.93 of its cycles; the default's runs 4 percent fewer.
- With the arms rotated run by run, two arms of the same code agreed to
  0.1 percent while each arm's own launches spanned 5.6 percent over
  two thermal states.
