# Points on the VM's own atomics in the seeded build

## Status

Brief, 2026-12-03. A row of `docs/PLAN.md` since the seeded scheduler
(decision 62: "Found and not briefed: points on the VM's own atomics (the
epoch words) for `enterZero`"). The main session named it to the owner on
2026-12-02 as work for the night if time remained ("more scheduling points
in the seeded scheduler"). No decision of the owner's is changed by it.

## What it is

The seeded scheduler runs a VM's threads one at a time and lets a seed
choose the next thread at each scheduling point. Its points are the
platform module's locks, conditions, threads and sleeps, the perturbation
hook, and every non-relaxed atomic operation on a heap word. An `Atomic`
that is not a heap word is no point: the epoch words, the attention word,
the safepoint and young rounds' words, the hazard slots.

So the scheduler cannot put another thread between two operations on those
words. One of the six broken variants chosen for it, `enterZero`, is not
found for that reason: its fault needs the relocator to run between
`epochEnter`'s load of the VM's epoch and its store of it into the worker's
word, and that window holds no point.

This module gives the seeded build points on the VM's own atomics, where a
protocol's argument rests on their order, and leaves the default build's
code as it is, byte for byte.

## What is known

Check these before building on them.

- `epochEnter` and `epochWake` in `Sources/KajoVM/Relocation/Epoch.swift`
  (lines 56 to 80): a seq_cst store of 0, a seq_cst load of the VM's
  epoch, the test hook `enterWindow`, a releasing store of the epoch. The
  test switch `enterZero` leaves the first store out.
- `SeededVariant.enterZero` in
  `Tests/KajoVMTests/Seeded/SeededVariantTests.swift` (near line 136) and
  what its scenario can and cannot do; `variantGateSeeds` has no row for
  it; `docs/modules/seeded-scheduler.md` near "Five of six found" and
  limit 11.
- How heap words became points: `SeededHeapWord` and `SeededHeapByte` in
  `Sources/KajoVM/ObjectMemory/HeapAtomics.swift` under `#if KAJO_SEEDED`
  (a point before every non-relaxed operation and every compare-exchange,
  every operation seq_cst), `Seeded.atomicPoint` in
  `Sources/KajoVM/Platform/Seeded.swift`, the run option `atomicPoints`.
- The other seeded lines of the core outside the platform module:
  `perturb` (`Workers/Poll.swift` near line 120) and `startDelay`
  (`Processes/External.swift` near line 290), one `#if KAJO_SEEDED` each.
  `Tests/KajoVMTests/SeededRuleTests.swift` reads the sources for names
  of the scheduler in the default build.
- A count by grep, to be done again by a better instrument: about 121
  lines of the core outside `HeapAtomics.swift` and the platform module
  carry a non-relaxed ordering on an `Atomic` that is not reached through
  `atomicWord` or `atomicByte`, in 25 files; the most in
  `YoungCollection/Collect.swift` (22), `Nursery/Scavenge.swift` (13),
  `Relocation/Epoch.swift` (12), `Relocation/Hazard.swift` (11) and
  `Marking/RootScans.swift` (10). A grep cannot tell a heap word reached
  another way from a VM word; decision 61's lesson (ask the compiler).
- The gate `seeded` (`scripts/seeded.sh`, `just seeded`) took 218 s in the
  last core tier (`~/kajo-scratch/delay-queue/check/gates.log`, 6973f18).
  It builds with `-DKAJO_SEEDED`, runs the seeded suites and checks that
  the default `kajo` holds no symbol of the scheduler.
- Every schedule is a function of the seed and the points. A new point
  changes every run that passes it: the gate seeds of the five found
  variants (`variantGateSeeds`), the replay lines quoted in the docs, the
  step counts and the trace hashes.
- `Atomic` is not copyable; a struct that holds one inline is not
  copyable either. A type that replaces another keeps its size, or the
  layout is a change of its own (decision 61's lesson: 48 checked
  functions changed by one offset).
- A source line number is an operand: an added line in a core file moves
  a `fatalError`'s line, an immediate in the default build.

## Starting positions

To be checked in part 1. Say where one was wrong.

1. The smallest change that finds `enterZero` is a point before each
   non-relaxed operation in `epochEnter` and `epochWake`, in the seeded
   build only.
2. The right shape is one seam, not a point call at each site: the words
   whose order a protocol argues from get a type or an accessor of their
   own (as `atomicWord` is for heap words), whose seeded form makes the
   point; a point call written by hand at a site is forgotten at the next
   site. The seam covers a named list of words, not every `Atomic` of the
   core: the epoch words first; then the attention word, the safepoint
   and progress words, the young rounds' words and the hazard slots, each
   only if part 1's rule takes it.
3. Counters (`Atomic` used for telemetry) are never points.
4. The default build stays identical: the `kajo` release binary's code
   sections compared byte for byte between the starting commit and the
   final one, built from equal-length paths (decision 61 measured four
   immediates that are the length of the source path).
5. With the epoch words as points, `enterZero` is found within 200 seeds,
   without the test hook `enterWindow` forcing the window.
6. The five found variants are still found, at new seeds. Their gate
   seeds are searched again and the table rewritten.
7. The gate `seeded` stays under twice its time (218 s).
8. More points find more: at least one more broken variant that exists as
   a test switch today and rests on a VM word (candidates to be listed in
   part 1 from `VMTestSwitches` and `Tests/KajoVMTests/SwitchTableTests.swift`:
   the quiescent wake's zero `epochWake(zero:)`, a young round's
   acknowledgement, the hazard acquire's order) is found by seed.

## Parts

1. **Inventory and rule; build nothing before it.** List every `Atomic`
   of the core that is not a heap word, by the compiler or by the type's
   declarations (`grep` is a first look only): the word, where it is
   declared, how many non-relaxed operations name it, which protocol and
   which model (`docs/models/`) argue from its order, which test switch
   breaks that order. Then write the rule to a file with its time and
   hash, and commit it, before any search is run: which words become
   points (a word is taken when a model or a test switch argues from its
   order; a counter never), the budget of each search (200 seeds, as
   decision 62's), what "found" means (the existing check fails for at
   least one seed, nothing forcing the schedule but the seed), and the
   bound on the gate's time.
2. **The seam** for the words the rule took, the default build identical
   (starting position 4, shown before part 3 starts). `SeededRuleTests`
   and `PlatformRuleTests` know the new form; a planted case for each
   form the rule test must find.
3. **`enterZero`** by seed: the scenario without the forcing hook, the
   search, its row in `variantGateSeeds`, a replay line.
4. **The five again**: each searched under the new points, the table and
   the gate seeds rewritten, the budget's cost in the gate.
5. **One more variant** of starting position 8, or a written reason why
   none of the candidates can be found with points alone.
6. **The doc**: "As built" at the end of this file, and the seeded
   scheduler's doc (`docs/modules/seeded-scheduler.md`: the points list,
   limit 11, the variants table) corrected where this module changes it.

## Tests

- The seeded suites (`just seeded`), with `enterZero` among the gate's
  variants.
- The rule test's planted cases.
- A test that a run with `atomicPoints` off passes no point on a VM word
  (the option covers the new points too), and that the same seed gives
  the same step count and trace hash twice.
- Broken variants are the module's evidence: `enterZero` found, and the
  variant of part 5. Tests of a new kind of point cannot fail on the
  starting commit, which has no such point; say so.
- By hand, not committed: the seam with its point left out for the epoch
  words (the `enterZero` search finds nothing in its budget again).

## The bar

1. `enterZero` is found by seed within the budget, with a replay line
   that reproduces it twice (the same step count and trace hash).
2. The five variants found before are found again; none is lost.
3. The default `kajo` release binary's code sections are equal byte for
   byte on the starting commit and the final one (or each difference is
   listed and is a line number or a path length), and `just arc-check`
   passes with every name found.
4. The gate `seeded` passes and takes under twice 218 s; its time is
   said with what the new points cost per run.
5. The default build holds no symbol of the scheduler (the gate's check)
   and `SeededRuleTests` passes with planted cases for the new form.
6. The aligned A/B is read after the code sections are compared: equal
   code needs no reading of its rows (decisions 61 and 66).
7. The core tier passes on the final code commit in one log, the device
   rows in it.
8. The random programs under seeds still agree with their model.

## Rules of the house that bind here

From `AGENTS.md`; read each in full there.

- A scheduler's reach is its list of points; a variant not found names
  the point that is missing. Choose the variants and the budget before
  the first search.
- A type that replaces another keeps its size, or the layout is a change
  of its own. A source line number is an operand.
- The cheapest proof that a product build did not change is the two
  binaries' code sections compared byte for byte.
- A check that looks names up says which names it did not find.
- A test that reads source has a planted case for each form it must find.
- A virtual clock's step is a parameter of every loop that waits on it.
- Under one thread at a time a data race is no race, but the protocol
  fault behind it is still there; a verifier is what lets a seeded run
  see it.
- What the language does not promise, a gate asserts on what the compiler
  emits.
- An inventory asks the compiler, and says which `#if` branches it read.
- A rule written before the numbers is committed, or copied with its
  time, before the numbers are run.
- A seed count is part of a gate's time.
- Identical code read 0.965 to 1.087 at 8 workers in the tier's A/B.

## Not in this module

- The processor's reordering (limit 11): a seeded run stays sequentially
  consistent at the grain of its points. The models stay the instrument.
- Points on relaxed operations, on counters, or on every `Atomic`.
- The seeded build for iOS or Linux; the native engine under seeds.
- A change to any protocol. If a search finds a fault at the rule's
  value of a switch (a real bug), stop, keep the seed and its replay
  line, and hand back; do not fix it in this module.
- `LockedState` on the core's other locks (decision 61's question).

## Deliverables

- The code and the tests above, committed as the work goes; part 1's
  inventory and rule in a commit of their own before any search.
- This file's "As built" and the corrected parts of the seeded
  scheduler's doc.
- `~/kajo-scratch/seeded-points/`: the inventory, the rule with its time,
  every search's output, the binaries' comparison, the tier's `check/`.

## Open questions

Build the recommended option; bring the decisions back.

1. A seam for a named list of words, or a point call at each site?
   Recommended: the seam (starting position 2), if it keeps the default
   build identical; a point call at each site if it does not.
2. Which words? Recommended: the rule of part 1; the epoch words at the
   least.
3. Does `enterZero` join the gate's variants? Recommended: yes, at three
   seeds as the others.
