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

## As built

Built by a build agent from 2026-12-03 05:00 on 2252ae3. Work files are in
`~/kajo-scratch/seeded-points/` (`part1/`, `work/`, `search/`, `broken/`,
`check/`, `scripts/`); every number names its file there. Toolchain:
swiftly's swift.org 6.4.2 first on PATH, `clang` swiftly's too (`env.txt`).

### Part 1: the inventory and the rule, nothing built

**The inventory, by the compiler** (`part1/inventory.md`). A copy of the
tree from `git archive 2252ae3` gets one file, `scripts/InventoryShadow.swift`,
that shadows Synchronization's `Atomic` inside `KajoVM`; `HeapAtomics.swift`
says `Synchronization.Atomic` in that copy, so every word reached through
`atomicWord` or `atomicByte` keeps the real type and is not listed. The
shadow's `init` is deprecated, and each operation has a relaxed overload and
a deprecated non-relaxed one, so the compiler names every construction site
and every acquiring, releasing, acq_rel or seq_cst operation and every
compare-exchange on an `Atomic` that is not a heap word. It compiled with 0
errors; 143 sites (38 constructions, 102 non-relaxed operations, 3 relaxed
compare-exchanges) in 22 files (`part1/sites.tsv`, `words-count.tsv`). The
brief's grep said about 121 lines in 25 files. Branches read: the default
build's (`#if !KAJO_SEEDED`, Darwin). Words bound by `bindMemory` (`rem`,
`scanWords`, `OldMap.words`) have no construction site; their declarations
were read.

| word | non-relaxed ops | model | switch | taken |
|---|--:|---|---|---|
| `VMState.epoch` (E) | 6 | relocation, young | enterZero, both epochRules, quiescentWakeZero | yes |
| `WorkerShared.epoch` | 8 | relocation, young | the same | yes |
| `WorkerShared.hazard0`, `hazard1` | 6 | relocation | hazardRule | yes |
| `VMState.hazardsHeld` | 3 | none | hazardRule | yes |
| `YoungState.collecting` | 4 | young | youngDeletionBarrier | yes |
| `YoungState.afterH1` | 2 | none | handshakeStackScan | yes |
| `YoungState.scanWords` | 7 | none | handshakeStackScan | yes |
| `VMState.flag` (with the barrier word) | 5 | young | youngDeletionBarrier | yes |
| `NurseryState.rem` | 11 | young | arrayCopyOrdering, carryHolders, crossNurseryBarrier, deferredOwnership | yes |
| `MarkingState.rootScans` | 11 | none | noOwedScanBarrier, collectBeforeRootScan, markerSkipsRootScans | yes |
| `externalHead`, `attention`, `started`, `roundSerial`, `done`, `peekGate`, `peekHeld`, `inCopy`, `idle`, `poolCount`, `OldMap.words`, `phase`, `cycle`, the host's two | 39 | none (`done`: a mutex step) | none | no |
| counters and telemetry (16), relaxed-only words (11) | 0 | | | never / no |

The taken words hold 63 of the 102 operations.

**What the candidates need, asked of the models** (copies under `work/`,
never committed). The relocation model with sequentially consistent memory
(`part1/model-relocation-sc.txt`): the probe without `enterVM`'s 0 finds no
violation, explored completely; neither do the release/acquire post-store
check and the relaxed switch; the post-store check, hazard check and epoch
rule switches off still fail. The young-collection model with
`sequentiallyConsistent` on by default (`part1/model-young-sc.txt`): every
negative test still fails except the array copy's relaxed store and the
relaxed remembered-word load. So enterZero's fault is store buffering (the
worker's store of E still in its buffer while it loads an offset): no
schedule of one thread at a time shows it, at any grain of points. Starting
position 5 is wrong, and so is decision 62's reason for the miss ("its
window holds no scheduling point"); `quiescentWakeZero` (the same shape,
the young model's finding 3) and `arrayCopyOrdering` are out of reach for
the same reason.

**The rule** (`part1/rule.txt`, sha256 4792a1ba..., copied with its time to
`part1/rules/copied/` at 05:07:22, before any seam code, scenario or
search): a word is taken when it has a non-relaxed operation and a model
has a step on it or a test switch's broken variant acts on it or on a check
that reads it; a counter never. Every non-relaxed operation, compare-exchange
and exchange on a taken word is a point of kind `word` in the seeded build;
relaxed loads and stores are not. `atomicPoints` off turns off both kinds,
a new option `vmWordPoints` the new kind only. Budget 200 seeds a search,
the strategy unchanged; found is the existing check failing with nothing
forcing the schedule but the seed, replayed ten of ten, the rule's value
passing 200. Expected before any search: enterZero not found (searched once
to show it); the five found again; secondHandshake and handshakeStackScan
searched as part 5's candidates, each found one searched again with
`vmWordPoints` off to say whether the new points were needed;
quiescentWakeZero and arrayCopyOrdering not searched (store buffering). The
default build's code sections are compared before any search. The gate's
bound: under 436 s.

### Part 2: the seam, the default build identical

`Sources/KajoVM/Workers/VMWords.swift` (new): in the default build
`typealias VMWord<Value: AtomicRepresentable> = Atomic<Value>`, nothing
else; in the seeded build `VMWord` is `SeededVMWord`, a non-copyable
struct holding one `Atomic` (the same size), whose `load`, `store`,
`exchange`, both `compareExchange`s, `wrappingAdd`, `wrappingSubtract`,
`bitwiseOr` and `bitwiseAnd` (declared per type, as `Atomic`'s are) make a
point of kind `word` (`Seeded.wordPoint`) before every non-relaxed
operation, every compare-exchange and every exchange, and run seq_cst.
The ten taken words' declarations, and the pointers and parameters that
carry them (the flag line through `InterpreterState.safepointFlag`,
`pollDue`, `compareAndJump`, `storeWithBarrier`, `Worker`, `barrierWord`,
`makeFlagLine`; `remMarker`, `scanWord`, `rootScan`), say `VMWord` where
they said `Atomic`, each edit on its own line: 33 lines, and one more
below, in 14 core files (34 in all, `git diff --numstat 2252ae3 59767bd`),
every file's line count unchanged. The one more changed shape: the young
flags' teardown in `YoungHost.uninstall` freed the four flag arrays
through one array of typed pointers, which in the seeded build mixes two
types; it frees them through raw pointers now (`Atomic<Bool>` has nothing
to deinitialize). `YoungHost.swift`'s private `atoms` makes `collecting`
and `afterH1` in the seeded build through an overload in `VMWords.swift`
chosen by the field's type. In `Platform/Seeded.swift` (seeded only):
`SeededPoint.word` (appended, so the other kinds keep their numbers in
the hash), `SeededOptions.vmWordPoints` (on; `atomicPoints` off turns off
both kinds), `Seeded.wordPoint`, and `SeededOutcome.kinds` with
`count(_:)`, the steps by kind.

**The default build** (rule item 3, before any search;
`scripts/text-compare.sh`, `part2/text-1.txt`): the release `kajo` built
from `git archive` of 2252ae3 and of 59767bd (the seam's commit) in
`work/tb/base` and `work/tb/head` (paths of the same length), PATH
toolchain: `__TEXT,__text` 1 853 876 bytes each, equal byte for byte
(sha256 5e9bd7c5... both). The searches started after this line was read.

**The rule in a test.** `SeededRuleTests.swift` gained `CoreWordRuleTests`
(the default build): `coreWordTable` has a row for every stored property of
the core declared as an `Atomic` or a `VMWord` (outside `Platform/`,
`HeapAtomics.swift` and the seam itself), `.point` or `.notPoint(reason)`;
a declaration with no row, a taken word declared `Atomic`, a word not
taken declared `VMWord` and a row with no declaration each fail. It reads
120 files, 58 declarations, 16 of them `VMWord` (the ten words and the
six fields that carry the same memory: `RelocationShared.epoch` and
`hazardsHeld`, `Scavenger.rem`, `MarkingShared.barrier`,
`InterpreterState.safepointFlag`, and the two hazard slots counted apart);
"core-words files=120 declarations=58 points=16 problems=0". The planted
test has each form (a pointer, an inline `Atomic`, a `private` one, a
`VMWord` pointer and inline, a comment, a string, a local in a function, a
class's field, a top-level function's local) and each kind of problem.
`PlatformRuleTests`: rule 2 also refuses `assumingMemoryBound(to: VMWord<`
(and `SeededVMWord<`), and the layout test checks that a `VMWord` has its
integer's size, stride and alignment in either build.
`scripts/seeded.sh`: the symbol check names `SeededVMWord`, and the
suites run `SeededWordTests` too.

`Tests/KajoVMTests/Seeded/SeededWordTests.swift` (seeded only): the
smallest VM at seed 1 passes 4004 points of kind `word` and 531 of kind
`atomic` (7752 steps); with `vmWordPoints` off 0 and 265 (3547 steps, the
seeded scheduler's own number for that run); with `atomicPoints` off 0 and
0 (3253 steps, its number without atomic points); seeds 1 to 3 give the same
steps and hash twice with the word points on and with them off. These
tests cannot fail on the starting commit, which has no such point.

**Broken variant of the rule, by hand** (`broken/rule-atomic.diff`, a copy
of a7a2cff with `WorkerShared.epoch` declared `Atomic` again): the seeded
build compiles and silently loses the worker epoch word's points (the
smallest VM's word points 4004 to 1999 at seed 1); `CoreWordRuleTests`
fails with "WorkerShared.epoch: taken but declared Atomic"
(`broken/rule-atomic-run.txt`). The test, not the compiler, keeps the list.

### Parts 3 to 5: the searches

Under the rule, after the code sections were compared; the strategy and
the budget of decision 62, the scenarios of `SeededVariantTests` (no hook,
no pause, no gate, one round). `search/search-all.txt` (59767bd's code,
de6829c's tests; 18.2 s for all eight) with the VM words' points on, and
`search/search-all-wordsoff.txt` (`KAJO_SEEDED_WORD_POINTS=off`, the run
option `vmWordPoints` off for every run of the search; 19.0 s):

| variant | protocol | points on: first failing seed | steps | hash | replays | rule's value, 200 seeds | points off: first failing seed (steps) |
|---|---|--:|--:|---|--:|---|--:|
| `enterZero` | relocation, `enterVM` | **not found** (200) | | | | 200 pass | not found (200) |
| `countReleasedAsParked` | stops | **not found** (200); 1571 by hand | 3103 | f63cba8dc38d6963 | 10/10 | 200 pass | 47 (1744) |
| `publishBeforeClearing` | Process scheduler | 1 | 12 575 | 6233a4b7576b7f7d | 10/10 | 200 pass | 1 (12 462) |
| `internNoSecondLookup` | Symbol interning | 1 | 4669 | d37a48cf1cf1db60 | 10/10 | 200 pass | 1 (4433) |
| `youngDeletionBarrier` | young rounds | 10 | 520 | a3c393389a891ecc | 10/10 | 200 pass | 4 (424) |
| `hazardRule` | relocation, hazards | 55 | 38 341 | f06521728189331d | 10/10 | 200 pass | 70 (33 637) |
| `secondHandshake` | young rounds, drain round | 10 | 502 | 13959838820eaf36 | 10/10 | 200 pass | 4 (414) |
| `handshakeStackScan` | young rounds, scan words | 1 | 597 | 7852f0d862215a3b | 10/10 | 200 pass | 2 (455) |

With the points off every seed, step count and hash of decision 62's
table comes out exactly (47/1744/ec9b7273f686ca0, 1/12 462, 1/4433, 4/424,
70/33 637/3fa419581413c5fb): nothing but the new points changed a
schedule. At the rule's value all eight pass 200 seeds in both searches;
no fault in unbroken code was found.

**Part 3, `enterZero`.** Not found in 200 seeds with the points on the
epoch words, as the rule expected: its fault is store buffering (part 1).
The scenario already had no hook (decision 62's), and it is unchanged. It
has no row in `variantGateSeeds` and is not one of the gate's found
variants; the gate runs its 20 seeds at the rule's value, as before.
There is no replay line to give. The brief's by-hand variant (the seam's
epoch points left out, "the search finds nothing again") has no
counterpart: it finds nothing with them in.

**Part 4, the five again.** Four found again at new seeds;
`countReleasedAsParked` is lost in the rule's budget. A wider search by
hand, written down before it ran (`search/wide-rule.txt`, 05:21:04), seeds 1
to 2000 with the points on: first failing seed 1571, 3103 steps, replayed
ten of ten, 12.2 s (`search/wide-stopReleasedAsParked.txt`). The rule's
verdict stays "not found in 200". A reading, not measured: its fault needs
the stopper's second stop request to run through before a released
worker leaves its park; the new points (the epoch words at every park and
poll, the epoch scan over eight workers) put more points on that path,
and under the random walk the chance of one thread's long run falls
geometrically with its points (decision 62's limit). The gate's seeds
(`variantGateSeeds`) are each found variant's first failing seed and the
two before it, with the points on; `countReleasedAsParked`'s are 1569 to
1571 from the wider search, so the gate still holds it. Replays twice
each, the same steps and hash (`search/replays.txt`):
`KAJO_SEEDED_REPLAY="variant=stopReleasedAsParked seed=1571 broken=1"`,
`"variant=handshakeStackScan seed=1 broken=1"`,
`"variant=secondHandshake seed=10 broken=1"`.

**Part 5, one more variant.** `secondHandshake` and `handshakeStackScan`
are found with the points on (seeds 10 and 1) and join the gate at three
seeds each. Both rest on taken words (the `collecting` flags and the
rounds; the scan words and `afterH1`). Neither needed the new points: with
`vmWordPoints` off they are found at seeds 4 and 2. Of the candidates the
brief named, the quiescent wake's zero is store buffering (the enterZero
shape) and was not searched under the rule; "a young round's
acknowledgement" is under the safepoint mutex, already points; "the
hazard acquire's order" has no switch of its own (`hazardRule` is found).
So more points found no variant the old points missed: starting position
8 is wrong.

**The cost** (`part4/cost-1.txt`, `SeededWordTests`): the smallest VM 3547
steps a run with the heap words' points, 7752 with the VM words' too
(2.2 times; half of the word points are the workers' epoch words, the
broken variant above); the random programs 10 to 29 percent more steps
than with the heap words' points alone (oneWorker 5525 to 6107,
eightWorkers 8101 to 10 011, backgroundCollection 8392 to 10 334,
markingAlwaysOn 5616 to 6331, relocateEveryLiveBlock 5030 to 6466), at most
0.003 s a run more.
