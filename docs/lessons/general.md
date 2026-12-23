# Lessons: lessons no rule placed

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - `-Ounchecked` bought nothing the alignment did not. Keep `-O`.
 - Clean release builds take about twice as long as the Rust equivalent.
 - The VM module cross compiled for iOS without changes. `just ios-check`.
 - Any variant that ties block size to page size makes block size a
   correctness parameter and forces a second arena for large objects. Do
   not pay that for a locality gain you have not measured.
 - In a shared working tree never `git mv`: it stages the rename for every
   agent, and another agent's commit by name can carry it. Move with plain
   `mv` and add the new path when committing.
 - Block stamps alone do not keep an allocator out of a block being
   evacuated: a selected block with a tail is still in the pool. Selected
   blocks leave the pool at selection.
 - A sentinel in the count field is free only when the field is never
   more than the truth: an index below the sentinel is in bounds either
   way, so the hot check `i < count` stays and only its failure path asks.
   A count in words would have cost three instructions on every byte
   bounds check, small objects included; measure the candidate on the
   header layout before writing the readers.
 - When a configuration goes, each switch of the model is checked to still
   change something. `mainOpensWhileWanted` had only ever been exercised by
   the configuration that was removed; on and off gave equal state counts
   and every test passed. A switch whose two settings explore the same
   states is not tested; the model's tests now compare the two counts.
 - A timer handed to a queue holds what it will signal for as long as
   the queue does. `startDelay` gives `asyncAfter` a `VMRef` that nothing
   cancels; a test VM that ended with a 600 s Delay pending was signalled
   after its end (SEGV in the sanitizer gate, Types 2). Since the Delay
   fix (075d2a4) the timer holds the VM's life cell and a late one does
   nothing; a bounded wait in a service is still a reason to ask what
   the bound leaves behind.
 - Bounding a queue's array costs moves: `OrderedCollection>>grow`
   recentring under half full took a queue of 10 through a million pairs
   from a 1 048 576-slot array to 32 slots and from 134 to 158 ms. The
   memory was the finding; the time is said beside it.
 - A name a tool compares across runs holds nothing that changes per run.
   The first margins table named a wait `holdsTokenFor:` with its port, so
   the row was new in every gate and every week; found by reading the
   tier's own table, fixed before the hand-back.
 - A new refusal is read at every caller that took the old failure for
   something else. A poll refused after a close answered what a poll that
   ran out answered, and the reader counted a closed connection as one
   that stayed unpaired too long. When an operation gains a third answer,
   list who reads the other two.
 - The cheapest proof that a product build did not change is the two
   binaries' code sections compared byte for byte. The tier's own A/B
   sides differed in 8 bytes of 2.5 million, four immediates that are
   the length of the source path each side is built from. A function
   diff that pairs names is the second proof, not the first.
 - A module that removes "never" says what it leaves of "late". The serial
   queue makes a Delay fire with every global queue full; it does not make
   one fire sooner when the CPU is taken, and on one queue Delays that
   fall due together run one after another.
 - A copy made to count is shown to count what the original counts: the
   probe's arm for the default gave decision 70's first failing seeds
   variant by variant before any other arm was read.
 - A strategy is judged on every column, not only the one it was changed
   for. The walk at 0.9 finds `countReleasedAsParked` in 366 to 388 seeds
   of 2000 where the walk at 0.5 found it in 1 to 4, and it finds three
   other variants 5 to 18 percent less often and a fourth in 95 seeds of
   100 where 0.5 found it in all. The record says both; the gate's budget is what makes the loss
   free.
 - A rate says what a budget can lose. `hazardRule` fails in 24 to 33
   seeds of 2000, so 2 or 3 of the gate's 200: a change that moves every
   schedule leaves none there with a chance between 1 in 10 and 1 in 30. A
   variant held at known seeds is recorded with its rate, and the day its
   seeds move is expected.
 - A proposed fix is asked what it buys in claims tested, not in failures
   removed. A new sanitizer size for the fragmentation test would have
   removed a failure of about one loaded run in sixty and tested nothing
   the other gates do not test at 400 000 iterations; the owner's "what do
   we gain" took it out of the recommendation before it was built.
 - Evidence is run again after any later edit of what it is evidence of.
   The first 65 runs were made before the readers' ceiling was sized per
   build; all were repeated on the final helper and the first pass kept
   apart, so no number in the record is of code that was not committed.
 - Fewer instructions is not no cost. A comparison fused with its jump
   and a post-store check split into two branches each cost `closures`
   3 percent in cycles with 0.5 to 0.8 percent fewer instructions, in two
   runs. A cost seen twice in cycles is a cost, whatever the count says.
 - A fixture in place of an oracle says that a number moved, never which
   side is right. Say so where the fixture is, and put its file where a
   change of it alone owes the gate that reads it (a row under
   `scripts/`), or the fixture can be edited with no gate run.
 - A bar item "no file names X" and a deliverable "a refusal that names
   X" cannot both hold. The grep read 9 where the brief said 0, every
   line the refusal or its test. A brief that asks for a count of 0
   lists what may still say the word.
 - A ceiling over independent tries is read as a rate, not as "0
   failed". A suite that takes seeds until one does the thing took 73
   to 285 of its 300 in six runs: a mean of 143, so about one run in
   eight passes the ceiling. Five passes of five said "fixed".
 - An edit anchored on a heading the file has many of lands at the
   first. An agent's bullets for "What is not met, said first" went
   into a section two parts old. Read a doc commit's hunk headers for
   where each hunk landed, and check that the text before the new
   section is the start's.
 - A pin moves the luck, it does not remove it. Both pins tried made
   `alloc` and `closures` 1.6 to 2.9 percent faster and `arith` and
   `floats` 1.1 to 2.6 percent slower in the product's build, 0.997 and 0.996 by
   the geometric mean over twelve kernels. A rule of "no row slower" is
   the right one for a default and it rejected both.
 - A failure counted alone is counted without what made it. The same
   test alone under the sanitizer beside twelve loops takes 112 s, a
   third of what it takes beside the other shards; 0 of 3 on each
   commit said the diff did not cause it and nothing about how often
   the gate will fail. ("A failure seen only in the full suite is
   reproduced with the suite's load", again.)
 - A cost accepted as layout is read again one module later and both
   readings are kept. `st-closures` at 1 worker read 1.021 in part 1a and
   0.979 in part 1b at equal instructions, the loop at the same offset in
   a line both times.
 - Two tiers with no failure held five faults a program can hit. What
   found them was a small program written from the author's page and a
   reading of the diff for who else can be there; both are part of every
   hand-back, whatever the gates read.
 - A function with one branch per case pays for every branch at every level
   of its recursion in an unoptimized build. A recursive generator's
   branches are functions of their own.
 - A suspect left out alone and seen to change nothing is not ruled out
   when several things each suffice. Four shared lines each serialized the
   callers; leaving out one moved little, all of them took 3319 ms to 48,
   and each put back alone showed its cost. Decision 124 recorded the
   shared counter as refuted by a build without it. Split by all out and
   one back.
 - A verifier's program that does not end is split by a second program
   whose modes differ in one thing, and the same binary is run on the
   start's sources before the fault is given to the module. Six modes
   of twenty seconds named the shape, and one more run said "older".
