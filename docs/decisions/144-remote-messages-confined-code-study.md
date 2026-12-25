# 144. Remote messages and confined code: the study is in master

2026-12-25. The study: `docs/modules/remote-and-isolates.md`, with its
survey, its paper experiments and its list of escapes beside it; the
draft brief of its first step, `docs/modules/kernel-primitives.md`; and
`experiments/module-try/`. Written on 2026-12-24 by a study session on
the branch `claude/rpc-isolation-study-a9975b`, merged into master by
the main session on the owner's word of 2026-12-25: "merge it to
master".

## What is not met, first

 - **Nothing is built and nothing of Kajo was run for it.** Every number
   in the study is quoted from a document named beside it; every "is
   cheap" is a starting position. The module in
   `experiments/module-try/` was written by hand and no compiler has
   seen it.
 - **The brief of stage 0 is a draft.** The main session read it whole
   and found it sound, with five things to add before an agent builds
   from it; they are at its end.
 - **The study's table of ways past a handle is a list to test, not a
   proof** (its own words): 24 rows that a gate's tests will be written
   from.

## What was decided

By the owner on 2026-12-24, in the study's part 8, in the owner's words
where they are quoted there:

 - The general route in stages 0 to 3, in Kajo's own cut of Newspeak:
   only the kernel makes a method with a primitive (0); code can be a
   module that names only what it is handed (1); class-side state goes
   early (1b, "Remove it early"); reflection moves to mirrors (2);
   methods are public or the object's own, checked at the send (3).
 - `class` stays public. An agent is confined, open by default, between
   stages 2 and 3, in development images first, with the escape suite
   in a gate.
 - The eventual send is syntax, `<-`, and answers a promise; a Process
   may wait with `value`, except on the UI's event loop; one type rule
   for the eventual send.
 - The wire is "Kajo's own format". The development protocol moves onto
   remote messages "not now, measure first", and every ad-hoc channel
   in the end.
 - A heap for each isolate is a later option.
 - Task groups are part 2 of the study ("Merge the proposals"); D1 to
   D11 there were decided by the study under that delegation and are
   the owner's to overturn.
 - The order: the two experiments, then stage 0 built first. By the
   main session: after calling C from apps, unless the owner wants it
   sooner.

## What the main session checked

 - The merge: 18 files, all new but one line of `experiments/README.md`;
   no file of the product, the kernel or a gate. A trial merge before
   it found no conflict.
 - The brief of stage 0, read whole; in the tree only that the
   verifier's one check on a primitive number is its range.

## Not verified

The study's readings of the tree (at 8778e875), its counts by search,
its survey's sources and the paper experiments were not read again by
the main session.
