# The lookup step: `lookupSelector:` as a primitive, and the lookup cache measured

## Status

Brief, 2026-12-29, by the main session. Decided in decision 154
(`docs/decisions/154-what-a-call-needed-of-task-groups.md`, "Decided by
the main session"): the next step for the cost of a remote call is a
step in the VM of its own, with its own brief and its own rule. It is
item 1 of `docs/OPEN.md`, "Next, in order", so it starts without
asking. Built and measured to its end ("As measured", "As built", at the
end). **The call's bound is not held with one worker: 27.1 microseconds
against 20** (it was 29.5); with eight it is, 38.6 against 100. **One cost
row is not met**: a program that fills the whole cache between two stops
costs 1.139 of the start against 1.02, kept by the main session's decision for
the owner to overturn. Every other cost row is met, the install's at 0.81 and
0.73 of the start. Recorded as decision 162
(`docs/decisions/162-lookup-step.md`), with `linux` by the main session; the
sanitizer's whole gate is the night's.

## What it is

A remote call inside one image and its `value` cost 30 microseconds
with one worker and 42 with eight, interpreted, against bounds of 20
and 100 written before the first try (decisions 153, 154;
`docs/modules/remote-and-isolates.md`, "Tasks and remote messages").
No wire is built until the bound is held or the owner says the bound is
wrong. Two things of the VM's stand in that cost, both general:

 - **`Behavior>>lookupSelector:` is a scan in Smalltalk**
   (`kernel/Classes/Behavior.class.st`): a loop up the superclasses with
   a dictionary lookup in each. 0.7 microseconds when the method is in
   the receiver's own class, 4.7 when it is found in Object. A call
   asks it for the method it will run; so do `respondsTo:`, the tests'
   runner and the development protocol.
 - **The lookup cache misses often.** It is 1024 entries, direct
   mapped, in each interpreter's state
   (`Sources/KajoVM/Interpreter/InterpreterState.swift`). One call is
   617 sends and misses it 67.5 times; a spawn misses 4 times. Why a
   call misses so often is not known: a conflict of two pairs on one
   line, pairs seen for the first time, or entries emptied by something.

## The rule, written before the numbers

The build agent does not change it after a number is seen. A number it
needs that cannot be had is said as missing.

 1. **The cache is changed only if part 1 shows what the misses are
    and a change answers that.** A change of its size, its form (two
    entries a line) or its hash is built when, measured in a scratch
    tree first, it removes at least half of a call's misses AND does
    not raise the misses of the kernel's tests, AND the cost rule of
    point 3 holds for it. "A call's misses" are those of one call and
    its `value` in the call benchmark, counted after the first hundred
    calls. Of the candidates that pass, the one with the fewest such
    misses is built; a tie goes to the smaller memory. A candidate that
    removes less than half, or passes the counts and fails the cost
    rule, is not built. If most of a call's misses are pairs seen
    for the first time or entries emptied on purpose, no form of the
    cache helps: then the cache stays as it is, and what empties or
    never fills it is said, with what could be done, as a lead.
 2. **The primitive is built** if it answers, for every class of the
    kernel's image and every selector any of them understands and a
    set none does, the same object as the Smalltalk method it stands
    for (the method, or nil), and fails for a receiver that is no
    class and an argument that is no Symbol, so the Smalltalk scan
    stays as its fallback. It reads the classes the way a send does; it
    opens nothing a program could not already reach by `lookupSelector:`.
 3. **The cost rule**, on aligned release builds, the control the same
    binary in turn, seven rounds, a round void when its control moves
    by more than 1%: the rows decision 159's rule read (the loop
    alone, `basicNew`, `shallowCopy`, interpreted and hot JIT) and two
    send-heavy rows the agent names before it measures (a send to a
    method in the receiver's class, and one found five classes up),
    each at most **1.01** of the start. The disassembly of the send's
    fast way (the cache's probe) is read: the same instructions, or
    each new one named. A hot path has no ARC traffic (`just
    arc-check`).
 4. **Memory**: the cache of one interpreter state at most 128 KiB, and
    said for a VM with 4, 12 and 16 workers.
 5. **The call's bound is read last and is not moved**: 20 microseconds
    with one worker, 100 with eight, interpreted, the median of 30
    launches a cell, measured the way decision 154 measured it
    (`~/kajo-scratch/remote-messages/part2/`: `measure-c.sh`, the try's
    sources in `r1-try/` and `r1-src/`, `r1c.md`). The try's own
    `lookupSelector:` calls go through the primitive by themselves; no
    other change to the try's classes counts toward the bound. If the
    bound is not held, that is the result: the owner is asked whether
    an interpreted call inside one image needs 20 (decision 154).

## Starting positions

Written from reading, by the main session; part 1 makes or refutes each
before anything is built.

 1. The cache is one array of 1024 entries in each interpreter state,
    direct mapped by a hash of the class index and the selector, read
    and written by its own worker alone. No other worker reads it; a
    method install or a class change empties every worker's cache in
    its stop. So a change of its form touches no concurrent protocol
    and no model. If another worker does read or write it, say so and
    stop: the model comes first.
 2. Compiled code does not use this cache for its sends (it has inline
    caches of its own) and falls to the same `lookupMiss` when they
    miss.
 3. A miss walks the method dictionaries from the class up
    (`lookupMiss`, `Sources/KajoVM/Interpreter/Send.swift`); the
    primitive can use the same walk and may fill and read the cache.
 4. The try's calls ask `lookupSelector:` for a selector they then
    send (or `perform:`), so the primitive and the send's cache meet
    the same pairs.
 5. Class, Method and MethodDict are sealed from Smalltalk
    (`AGENTS.md`, trust boundaries): the primitive answers the method
    object the Smalltalk scan already answers, and nothing more.

## Parts

 1. **As measured, before any change under `Sources/`.** Counters in a
    scratch tree (a clone, as decision 161's study did; its
    `counters.patch` kept): for the call benchmark, a spawn, and the
    kernel's tests, the misses by kind (the line held another pair;
    the line was empty; the pair was never seen; emptied since it was
    last filled, and by what), the number of distinct pairs, the
    longest walk. Then, in the scratch tree, the candidates of rule 1
    (at least: 4096 entries direct mapped; 1024 lines of two; another
    hash) with the same counts. The five positions, each held or not.
    Written under "As measured" and committed before the build.
 2. **The primitive**, tests first: the comparison of rule 2 as a test
    over the whole kernel image; the failures; a class changed and a
    method installed between two asks (it must answer the new method:
    made, not hoped for). The kernel's `lookupSelector:` gets the
    primitive with its scan as the fallback. A new rule gets its row
    in `docs/INVARIANTS.md` and a broken variant behind a test switch.
 3. **The cache**, only as rule 1 allows, with the cost rule's
    readings kept for the end (after the review).
 4. **The call against its bound** (rule 5), after the review and the
    heavy checks, on the final commit.

## What is not asked

 - No wire, no change to the try's classes beyond what the primitive
   gives by itself, no `<-`.
 - No change to compiled code's inline caches.
 - Nothing shared between workers. If a shared cache looks better,
   say what it would give and stop: that is a model and a decision.

## Checks

Before the review (step 4a of `docs/PROCESS.md`): the new tests alone,
debug and release, each against its switch, and the new tests once
under the sanitizer's build with twelve busy loops beside them (the
lesson of decision 159). After the review's findings are fixed, on the
final commit: `just check` with what the diff owes (`arc-check` among
them), the cost rule's final readings, then rule 5's. `linux` and the
loaded sanitizer whole are the main session's and the night's.

## Open questions

None at the start. After rule 5: if the bound is not held, the owner's
question of decision 154.

## As measured

Part 1, 2026-12-29, on ce6a0fc1 (the product code of 126fc0d5), before
any change under `Sources/`. Files are under
`~/kajo-scratch/lookup-step/`; how each case counts was written before a
count (`part1/definitions.txt`), the counters are `part1/counters.patch`
(they apply to ce6a0fc1), the runs `part1/run.sh`.

**Two positions did not hold**: 2 (compiled code probes a lookup cache
of this very form, and has no inline caches) and 4 (a call never sends
the pair it asks `lookupSelector:` for). Neither carries the design; both
change what is built.

### What a call's misses are

The call is `(api send: #enter) value` with the classes of
`~/kajo-scratch/remote-messages/try/`, interpreted, calls 101 to 2100 of a
launch. (The brief names `r1-try/`: those are R1's classes before the
eight removals. The 617 sends and the 30 microseconds are of `try/`.)

| a call and its value | 1 worker | 8 workers | a spawn, 1 worker |
|---|--:|--:|--:|
| lookups | 608.4 | 608.2 | 125.3 |
| misses | 52.02 | 33.16 | 4.02 |
| of them: another pair took the line | 52.00 | 32.97 | 4.00 |
| the pair never asked for before | 0.02 | 0.19 | 0.02 |
| emptied since it was filled | 0 | 0 | 0 |
| distinct pairs in the 2000 | 294 | 245 to 278 a worker | 139 |

(`part1/runs/call-table.txt`.) **All of them are conflicts.** 294 pairs do
not fill 1024 lines; they collide in them, over and over:
`OrderedCollection>>size` misses four times a call, against
`Collection class>>slotAt:` on the same line. A walk reads 2.2 classes on
the mean and at most 10; the longest run of probes in one dictionary is 13.
Decision 154 counted 67.5: which pairs collide is the image's, and in this
kernel and four more images whose Symbols and classes were shifted the
control reads 52.0, 59.1, 54.0, 58.5 and 54.0.

The kernel's tests (393, one worker, three runs within 100 misses of each
other; `part1/runs/kernel-table.txt`): 128.4 million lookups, 5.216
million misses: 55 percent conflicts, 13 percent conflicts on a line that
was emptied as well, 31 percent emptied, 0.3 percent first asks. Nearly all
of the emptied ones (1.623 of 1.627 million) follow a stop of the kind
`other`, of which there are 8083. 17 008 distinct pairs, the longest walk
11 classes.

### The candidates

Every candidate is a table of tags fed with the same lookups in the same
run. "Two" is a line of two entries, the older one leaving; an answer
from the second entry is a hit, and is given in brackets because the
send's own probe does not find it. h0 is today's hash.

| candidate | KiB | a call's misses | the kernel's tests, of today's |
|---|--:|--:|--:|
| 1024 lines, h0 (today) | 24 | 52.02 | 1 |
| 2048, h0 | 48 | 28.02 | 0.836 |
| 4096, h0 | 96 | 18.02 | 0.800 |
| 4096, the best other hash | 96 | 12.52 | 0.530 |
| 1024, the best other hash | 24 | 54.52 | 0.746 |
| 512 of two, h0 | 24 | 20.02 (78.0) | 0.562 |
| 1024 of two, h0 | 48 | 4.02 (48.0) | 0.507 |
| 1024 of two, hash hC | 48 | **0.018** (62.1) | 0.474 |
| 2048 of two, h0 | 96 | **0.018** (28.0) | 0.499 |
| 2048 of two, hA, hB, hC | 96 | **0.018** (22.5, 50.0, 38.0) | 0.453, 0.469, 0.449 |

0.018 is the floor: the 37 pairs first asked for in the window. In the four
shifted images "2048 of two, h0" reads 0.02, 0.02, 0.02 and 3.02 and
"1024 of two, hC" 3.02, 8.02, 16.02 and 3.02: the second one's floor on
the try's own image is partly luck. This is information, not the rule's.

### What the rule gives

 - Five candidates pass the counts and tie at the fewest misses. The tie
   goes to the smaller memory: **1024 lines of two with hC, 48 KiB**, which
   must also pass the cost rule.
 - A first, rough reading of the cost (`cache/rough1-kept.txt`: five
   rounds, aligned release builds, a control; not the rule's final one)
   reads that one at **1.017** on both send rows, interpreted, with the
   control at 1.0001 and every run of an arm within 0.2 percent. hC takes
   four more instructions a send. It fails the 1.01 and is not built.
 - The next is a tie of four at 96 KiB, equal in misses and in memory, which
   the rule does not decide. **2048 lines of two with today's hash** is
   taken: its probe is today's, instruction for instruction (instructions
   1.0000 on every interpreted row, times 0.988 to 1.000), and the other
   three change the hash, in compiled code's probes too. The second entry
   is looked at out of line, where a miss goes today.

The send-heavy rows were named before they were read (`bar/rows.txt`):
`sendown`, a send to a method of the receiver's class, and `send5up`, one
found five classes up; 300 million sends each.

### The five positions

 1. **Holds**, with one correction. One array of 1024 entries in each
    interpreter's state, direct mapped, read and written by its own worker's
    thread alone. It is not emptied in the stop: each worker empties its own
    when it next sees that a stop has passed (`noteEpoch`), before it runs
    again, and it does so after every stop, of whatever kind. No concurrent
    protocol is touched.
 2. **Does not hold.** A compiled send has no inline cache. It probes a
    lookup cache of the same entries with the same hash, at three places in
    `lower/src/lib.rs`, the number of lines and the entry's layout taken from
    `NativeLayout`. Without the interpreter's entry into compiled code (no
    `--jit`) that cache *is* the interpreter's; with it, it is one of the
    worker's own (`Worker.nativeCache`). So a change of the number of lines
    reaches compiled code through its constant, and a change of the hash
    would change the lowering. On a miss it does fall to the same lookup.
 3. **Holds.** `lookupMethod` walks from the class's object up, and
    primitive 90 (`respondsTo:`) already uses it with no cache.
 4. **Does not hold.** The call asks for the method and runs that method
    (`valueWithReceiver:arguments:`); the selector is never sent. A
    primitive that filled the cache would put a pair there that nothing
    sends, in the place of one that is sent. So it neither reads nor fills it.
 5. **Holds.** The method the scan answers is the object in the
    dictionary, and `lookupMethod` answers the same slot.

Beside them: the brief says `respondsTo:` asks `lookupSelector:`. It does
not: it is primitive 90. `canUnderstand:`, the tests' runner, the
protocol and `Foreign` do.

### Memory

24 KiB becomes 96 KiB an interpreter state, under the 128 allowed. A VM
makes a state for every slot of its worker table (the main worker, the
background workers, up to eight spares, the host's; 16 at most with
nurseries) and up to three more (the marker, the young collector, the
compile thread's):

| background workers | slots | caches today | with 96 KiB |
|---|--:|--:|--:|
| 4 | 14 | 336 KiB | 1.3 MiB |
| 12 | 16 | 384 KiB | 1.5 MiB |
| 16 (only without nurseries) | 18 | 432 KiB | 1.7 MiB |

The three others add 72 KiB today and 288 then. Under `--jit` compiled
code's own cache, which takes its number of lines from the same constant,
goes from 24 to 48 KiB a slot.

### A lead

A third of the misses of the kernel's tests come from emptying the cache
after every stop. The entries are oops and oops do not change, so only a
stop that changed a dictionary, freed an entry or forwarded a method needs
it. Which stops those are is a protocol question (`INT-12`, the model of the
native tier), not this step's.

## As built

### The primitive

Number 99, `primLookupSelector` (`ObjectModel/ObjectModelPrimitives.swift`).
The receiver must be a class or a metaclass and the argument a Symbol; the
walk is `lookupMethod`, the one a send's miss makes, started from the class
object. It answers the method in the dictionary, or nil. Anything else fails
it, and `Behavior>>lookupSelector:` runs the scan it was, which answers nil
for what is no Symbol. It neither reads nor fills the lookup cache (position
4). It makes nothing, so it cannot stop, park or start over.

`LookupSelectorTests` (one image, the kernel and a probe class):

 - every behavior of the image asked for every selector any of them has
   and five that none has, 934 360 pairs: none differs from a table made
   of the class's chain, nor, at every 997th pair, from the scan;
 - 3000 asks are 3000 sends and 3000 primitive calls, none failed: it is
   the primitive that answers;
 - a class's methods installed, replaced and removed, both classes of the
   sample reshaped and one removed: each ask between answers the method
   the class has then;
 - asked on worker 1, installed on worker 2, asked on worker 1;
 - 14 receivers that are no class (an Array with a class's five slots, a
   method, a method dictionary among them), 14 arguments that are no
   Symbol and two other counts of arguments fail.

The broken variant is `TestSwitches.lookupSkipsOwnClass`: the walk starts at
the superclass. The first, the third and the fourth test fail with it. The
last test has none: a guard left out reads another object as a class and may
trap. The row is `INT-19`. A superclass that changes was not tested, since no
class can be given another one.

### The cache

2048 lines of two entries, today's hash, 96 KiB an interpreter state:
the candidate "What the rule gives" names. `Interpreter/LookupCache.swift`
holds the form: the entry, the number of lines, the line of a pair, the find
and the fill. The first entries of all lines lie together and the second ones
behind them, so what probes the first alone reads a direct-mapped cache.

 - **The send's fast way** probes the first entry as before. In aligned
   builds of ce6a0fc1 and of this step `interpret` is 1816 instructions
   in both and one differs, in its immediate: `and x10, x10, #0x3ff` is
   `#0x7ff` (`cache/dis-*-interpret.txt`, `cache/probe-*.txt`).
 - **What the probe does not answer** goes to `lookupMiss`, the call it was.
   That looks at the line's second entry first. Found there, the two change
   places; else the dictionaries are walked, the new pair takes the first
   entry and the older of the two leaves. `cacheMisses` counts the walks. It
   is 79 instructions where it was 44; no ARC call in it.
 - A lookup with no probe before it (`perform:`'s arity check, a marked
   send, `doesNotUnderstand:`'s handler) is answered by the line too. It
   walked every time before.
 - **Compiled code**: nothing changes in `lower/`. `CACHE_ENTRIES` is the
   number of lines, so its probe reads the first entries. Without
   `--jit` it misses into `lookupMiss` and so finds the second. Its own
   cache under `--jit` keeps one entry a line and has 2048 lines, 48 KiB
   (it had 1024), its notes behind it: the constant is shared. Its misses were not measured. The
   compile request's guesses read 6144 entries where they read 2048.
 - Emptying clears both entries ("The emptying"). The broken variant is
   `TestSwitches.flushKeepsSecondEntries`, the row `INT-20`.

Counted with the product's own counters, launches of 2100 calls less
launches of 100, over 2000 (`cache/built-counts.txt`):

| | sends before, after | walks before, after |
|---|--:|--:|
| a call, 1 worker | 608.0, 586.0 | 52.0, 0.0 |
| a call, 8 workers | 607.9, 585.9 | 51.4, 0.0 |
| a spawn, 1 worker | 125.0, 125.0 | 4.0, 0.0 |

The 22 sends that left a call are the scan's. The time of a call is not read
here: that is part 4.

`LookupCacheTests`: the line's two entries after each of ten sends of three
pairs that share it, and which of them walked; `perform:` does not double a
pair; an override loaded while the inherited method's pair stands in the
second entry is found, and not with the switch; the size against the 128
KiB. `aSelectorCollectedAndInternedAgainFindsNoStaleLine` plants its stale
pair in either entry.

### What was run

 - The new tests, debug, and twenty times in release: 20 of 20. Once under
   the thread sanitizer with twelve busy loops beside them: passed, 0
   reports, 676 seconds, all but about 75 of them the whole-image
   comparison (`cache/final-runs.txt`). That comparison is one Process, so
   it now has a row in `sizedTests`: a tier's sanitizer gate leaves it to the
   weekly run.
 - Once, debug, the suites nearest the change (`cache/near.log`, the names
   in `cache/near-filters.txt`): the interpreter's, the sends', closures',
   Symbols', installs' and primitives' of the VM tests (100 tests), the
   native engine's, the entry's and the inlined sends' (96 and 8), the
   live classes' and installs' of the compiler tests (50). After part 2
   the kernel's `ReflectionTest`, `ObjectTest`, `LiveCompileTest`,
   `LiveClassTest` and `ForeignTest`.
 - `lookupSelector:` in a loop, aligned release, a rough reading
   (`prim/speed/rows.txt`): the method in the class itself 722 to 24
   nanoseconds, one of Object 8300 to 29, none 13 700 to 33, the loop
   among them.

Not run, as the brief has it: `just check`, any gate, `just arc-check`,
the cost rule's final readings, the call's bound.

### After the review

The review of ce6a0fc1..7b2a7f6b, 2026-12-29, found no fault of
correctness. No product code has changed since 7b2a7f6b but a comment.

**The bound on emptying the cache is not met.** The review asked what
emptying 96 KiB in place of 24 costs, and the main session set two rows at
1.02 of the start each before a number existed. The rows were named before
they were read (`cost/rows.txt`), the rule kept beside them
(`cost/rule.txt`): aligned release builds of ce6a0fc1 and e36a7c33, the
start again as control, seven rounds valid of ten (`cost/stop-table.txt`,
`cost/stop-raw.txt`).

| row | emptyings an iteration | start, us | final, us | final / start | |
|---|--:|--:|--:|--:|---|
| install: 143, then 97 | 3 | 5.44 | 6.90 | **1.269** | not met |
| the same, `--jit hot` | 3 | 6.38 | 8.04 | **1.261** | not met |
| a full collection, 4 workers | 3 | 649.1 | 650.4 | 1.002 | met |
| 143 alone (decides nothing) | 1 | 2.69 | 3.20 | 1.187 | |
| a whole `compile:` (decides nothing) | 3 | 797.5 | 798.8 | 1.002 | |

The 72 KiB more cost 0.49 to 0.50 microseconds an emptying. A run of the
kernel's tests makes about 11 400 (`part1/runs/kernel-table.txt`), so 6
milliseconds in all. What a person or a tool does, a `compile:`, does not
show it; a loop of bare installs does. The collection row could hardly have
failed: its iteration is 650 microseconds of collection. Nothing was tuned.

**Decided by the main session, on the candidates.** 1024 lines of two with
hC was the rule's first choice of the five that tie; the main session
accepts by name that it was dropped on a rough reading of five rounds
(1.017 on both send rows), where rule 3 asks seven. The four that then tie in misses
and memory are a gap in the rule, which is the main session's; the choice of
today's hash among them, for the probe's instructions and an untouched
`lower/`, was the build agent's and is accepted.

**Two readings of one thing.** "What a call's misses are" gives 33.16
misses a call with eight workers, "As built" 51.4 before the change. Both
are right, of two builds. The counting build is slower, and in it 6280 of
8425 slices begin on another worker than the slice before; in the plain
build about 415 do (`fix/eight/moved.txt`). When the parts of one call run on several
workers, pairs that would take each other's line lie in different caches.
51.4 is the product's.

**The scan for inlining guesses**: about 600 times in a `--jit hot` run of
the kernel's tests, one worker, on the mean 5.0 microseconds before and 7.2 to 7.8 after;
the longest single one in three runs 28 before and 115 after
(`fix/guess/runs.txt`).

The documents that name the old sizes: `inlined-sends.md`, "The candidates
and the code", describes present code and is corrected. The others are
records of their time and point here: its "Part 1b",
`native-tier-compile.md` in two places, `interpreter-speed.md`,
`jit-setup.md`.

### The emptying

Round 3, 2026-12-29: the main session kept the 2048 lines of two if their
emptying could hold the install rows' bound, by emptying only what was filled.

**What it is** (`Interpreter/LookupCache.swift`). Behind a cache's entries lie
its notes, a bit a line, 256 bytes. Every new pair enters through
`cacheFill`, for the interpreter's cache and for native code's own, and it
sets the line's bit. `cacheEmpty` empties the lines whose bit is set, both
entries; past half of the lines it empties the whole at once. The exchange of
a line's two entries in `cacheFind` writes both and notes nothing: it moves what
is inside a line that was noted when either was filled, with no emptying since. The second emptying of an
install finds no bit set and returns. Compiled code only loads from a cache
(`lower/src/lib.rs` 1598 to 1627, 2817 to 2835, 3045 to 3062). A debug build
looks at the whole of both caches after each emptying, and traps on an entry
or a note left; a release build does not.

**The grain** is a line, from counts and a clock in the scratch tree
(`round3/grain/`). Lines filled at an emptying:

| | emptyings | none | 1 to 63 | 64 to 511 | 512 to 1023 | more |
|---|--:|--:|--:|--:|--:|--:|
| the kernel's tests, interpreted | 11 407 | 3280 | 2704 | 4947 | 370 | 106 |
| the install row | 1 500 015 | 500 014 | 999 999 | 1 | 1 | 0 |

A program of its own that empties k scattered lines reads 28 nanoseconds
for 4, 83 for 64, 409 for 512, 797 for 1024 and 1561 for all 2048, and 1100 to
1300 for the whole at once (17 of each are the clock; the start's 24 KiB read
564). The two meet near 1400 lines; half was taken, which 1 emptying in 100 of
the kernel's tests passes.

**The probes.** `interpret` is the 1816 instructions it was at 63e91491, not
one different, and one immediate from the start's (`round3/dis-compare.txt`).
`lookupNative`'s probe has the same instructions; the function around it has
56 where it had 43, and saves two more pairs of registers on entry.
`lookupMiss` has 96 where it had 79.

**Read roughly**, not the rule's final readings (three rounds, aligned
builds, the start ce6a0fc1; `round3/rough1.txt`):

| row | control | final / start | bound |
|---|--:|--:|---|
| install, interpreted | 1.008 | 0.836 | 1.02 |
| install, `--jit hot` | 0.998 | 0.726 | 1.02 |
| a full collection, 4 workers | 0.999 | 0.998 | 1.02 |
| filled: 4096 pairs, each found by a walk, then one stop | 0.991 | **1.144** | 1.02, **over** |

**The last row is over, and not for its emptying.** It was named before it was
read (`round3/rows.txt`): 4096 pairs a stop, 122 microseconds at the start,
1924 of the 2048 lines filled. The start walks for every one of those sends,
and so does this. The walks cost 30 nanoseconds each and now about 4 more:
the second entry is looked at first, the pair that leaves the first
entry is moved, and the line is noted. With the emptying of 7b2a7f6b, which
notes nothing, the row reads 1.117 to 1.136; the note and the new emptying are the
2 percent above that. The size is not the cause: 512 lines of two, the
fallback, read 1.102 (`round3/rough3.txt`). Two entries that lie side by
side read 1.161, and 1.109 with one compare left out as well. No form of a line of two that was tried is under 1.02. The row
is the worst a program can do, a cache that never answers; the kernel's tests
walk half as often as they did.

**Tests.** `INT-21`, `TestSwitches.fillsNotNoted`.
`aSendAfterAChangeFindsTheNewMethod`: with both workers' caches holding the
pair, worker 2 installs an override, reshapes the class, removes the method,
and removes the class and gives its index to another; after each a send on
worker 2 and on worker 1 runs the new method, interpreted and with
native code's own cache beside. With the switch both workers run the old
one. `anEmptyingLeavesNoEntry`: both forms, filled in 0 to 2048 lines, either
side of the half. `aDebugBuildTrapsOnAnEntryLeft`: an entry written without
its note ends the process at the next emptying. The emptying of 7b2a7f6b's switch,
`flushKeepsSecondEntries`, still fails its test.

**Run** (`round3/`): the new tests in debug and twenty times in release, 20 of
20 (`final-runs.txt`); once under the thread sanitizer beside twelve busy
loops, 0 reports. Its first run was red on the exit test alone; the test is
off under the sanitizer ("After the second review" says why). The nearest suites once, in
debug: 101, 96, 8 and 51 tests (`near.log`).

### After the second review

The review of c8dfcd74, 2026-12-29, found no fault of correctness and no way
for an entry to outlive an emptying. One line of product code came of it: a
debug build asserts in `lookupNative` that native code's cache is not the
interpreter's own memory, whose second entries a note by one entry a line
would write into. No such call exists.

**Decided by the main session, for the owner to overturn: what is built is
kept with the row `filled` over its bound.** The row is not met and stays so;
the bound is not moved, and no new one is written for it. It reads the price
of a miss, which no rule of the brief had bounded; that gap is the main
session's.

**The trap test under the sanitizer.** The first text here gave the line
"Invalid dyld module map detected" as the cause. It is not: green runs print it
too. An exit test with an empty body fails there as well, three of three, as
the trap test's good half does, three of three. Each child ends with SIGABRT
and the same words on its stderr: "Interceptors are not working. This may be
because ThreadSanitizer is loaded too late". The child is started
without the sanitizer's library inserted and ends before the test's body
(`round4/exit-tests-stderr.txt`). So the test is off there, and it says nothing
of the product.

A lead, not changed here: `aFailureStopsTheVMUnderTrap` expects only that its
child fails. Under the sanitizer the child always does, so it passes there
whatever the VM does.

### The heavy checks

On 77aca410, the last commit with a product file, 2026-12-29 (`gates/check/`,
`gates.log`): `failed=0`, 2322 seconds, every gate `rc=0 leftover=0`.

| gate | s | gate | s |
|---|--:|---|--:|
| `check-tier-test` | 41 | `native-golden` | 187 |
| `clean-build` | 20 | `native-kernel-test` | 121 |
| `swift-test` | 777 | `native-cc` | 171 |
| `kernel-test` | 151 | `native-jit` | 146 |
| `jit-default` | 157 | `build-image` | 7 |
| `ios-check` | 23 | `dev-image` | 4 |
| `arc-check` | 142 | `tools-test` | 193 |
| `golden` | 30 | `mac-shell-tests` | 152 |

No size ceiling, golden checksum or fixture had to move: the kernel's native
text is 4 424 472 bytes under its ceiling of 4 513 071. One expected result
changed, the row in `TestSize.swift` said above. One margin is PAST,
`sizeRead.polled.exchange`, at the same 1.0 of 1.0 as in decision 160's two
runs of the gate. The module's own tests ran twenty times more in release, 20 of 20
(`round4/release-20-summary.txt`). `linux` was not run here.

### The cost

The rule's final readings, ce6a0fc1 against 77aca410, the rule written first
(`cost-final/rule.txt`, `raw.txt`, `table.txt`): aligned release builds, the
start again as control, a row's round void when its control moves by more than
1 percent, seven valid rounds a row, fourteen run.

| row | control | final / start | bound | |
|---|--:|--:|--:|---|
| loop, interpreted | 1.0016 | 0.9984 | 1.01 | met |
| loop, `--jit hot` | 0.9997 | 1.0004 | 1.01 | met |
| `basicNew`, interpreted | 1.0022 | 0.9885 | 1.01 | met |
| `basicNew`, hot | 1.0012 | 0.9993 | 1.01 | met |
| `shallowCopy`, interpreted | 0.9978 | 0.9811 | 1.01 | met |
| `shallowCopy`, hot | 1.0012 | 0.9899 | 1.01 | met |
| a send to the receiver's class, interpreted | 0.9997 | 1.0001 | 1.01 | met |
| the same, hot | 1.0000 | 1.0007 | 1.01 | met |
| a send found five classes up, interpreted | 0.9996 | 0.9996 | 1.01 | met |
| the same, hot | 0.9998 | 0.9998 | 1.01 | met |
| install, interpreted | 1.0000 | 0.8139 | 1.02 | met |
| install, hot | 1.0006 | 0.7331 | 1.02 | met |
| a full collection, 4 workers | 1.0000 | 0.9999 | 1.02 | met |
| **`filled`** | 1.0063 | **1.1390** | 1.02 | **not met** |

`interpret` is 1816 instructions in both arms, one immediate apart, and lies at
the same place in a line of 64 bytes (`cost-final/dis-*-interpret.txt`).

**A scratch arm, information for the owner and no candidate**: the final commit
with 4096 lines of one entry and the notes kept, 96 KiB as well. It reads
1.035 on `filled`, 0.9999 to 1.0001 on the send rows, 0.848 and 0.737 on
the installs, and walks 18.0 times a call where the built one walks 0.

### The call against its bound

30 launches a cell, interpreted, plain release builds, the two commits in turn,
none bad; the classes of `~/kajo-scratch/remote-messages/try/` unchanged
(`call/`, `start-table.txt`, `final-table.txt`). Median microseconds:

| | 1 worker, start | final | bound | 8 workers, start | final | bound |
|---|--:|--:|--:|--:|--:|--:|
| **a call and its value** | 29.5 | **27.1** | 20, **not held** | 42.0 | **38.6** | 100, held |
| `fork` and its end | 0.34 | 0.35 | | 9.76 | 9.73 | |
| spawn and value | 4.72 | 4.71 | | 10.36 | 10.10 | |
| three pipelined | 99.5 | 91.3 | | 126.1 | 122.0 | |
| a local send through a connection, and value | 31.9 | 29.1 | | 48.8 | 46.2 | |

The step took 2.4 microseconds, 8 percent, from a call. The `lookupSelector:`
it asks once, 22 sends less, and 52 walks at about 30 nanoseconds are what
went; the rest of a call is its other 586 sends and what they do. The
question of decision 154 goes to the owner: whether an interpreted call inside
one image needs 20.

**A plain send in the same plain builds reads 6 percent slower: 20.5
nanoseconds at the start, 21.8 now**, with one worker. The aligned builds read
1.0001 on such a row, and there `interpret` differs by one immediate. In the
plain builds the loop starts at 0 mod 64 at the start and at 36 mod 64 now, so its place is the
likely reason; that was not shown by an arm that moves it (decision 105's
lesson). The call's numbers above carry it.
