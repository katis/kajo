# 147. The module try: names handed to a module work on today's kernel, and a name through a Binding is dear

2026-12-25. Step N1 of `docs/modules/remote-and-isolates.md` (part 7),
decided with the study (144). The brief: `experiments/module-try/DESIGN.md`;
the results: `experiments/module-try/RESULTS.md`. Run by a build agent
from df8c8724 (c922c938, the experiment's directory and its row of
`experiments/README.md`), verified by the main session under a rule
written first (`~/kajo-scratch/rpc-study/module-try/verify/rule.txt`).
Nothing of the product changed and no expected result moved. The try is
not a boundary and says nothing about safety.

## What is not met, first

 - **The second module takes a client object, not the class `DevClient`**
   as the brief said. Today's test runner never names the class; its
   window hands it a client. The import is `Client`, a real `DevClient`
   in one test and a `FakeDevClient` in the other. The build agent's
   reading; the owner reads the module.
 - The real `DevClient` had no target: a headless image has no
   transport, so the test feeds it the lines a target would send.
 - The loader takes only `Object` or a class of the module as a
   superclass, so `ToolModel` lies inside the module `TestRunner`. A
   superclass handed in was not tried.
 - The rule on literals is played when a module is made and nowhere
   else: a method that names `Transcript`, accepted through the
   browser's model, compiled into the made class. Expected of a try that
   is no boundary, and what stage 1 has to close.
 - **The saved image grows by about 90 KB a making whose objects are
   6.2 KB.** The cause is not known. The first making's count of objects
   is negative (it frees something the image build left; not found).
 - No window was opened: what the tools show was read from the
   browser's model in a headless image.
 - The rule's part on the makings had a second count added after one
   trial launch (dated in the file). The rule for the names was not
   changed.
 - The name's cost is the worst case: a loop that names a class and does
   nothing else. No real method was measured.

## What was found, by the brief's table

 - **The mechanism works.** The five tests passed as written, before any
   edit; seven pass now, interpreted and under the hot JIT. Every
   `UNSURE` of the files was a right guess. A class variable may carry
   the name of a class that exists. Stage 1 can be briefed on names as
   Bindings of the module.
 - **The module's source compiled as written.** In `NotesAgent` only
   comments changed. Whether it reads right is the owner's.
 - **A name through a Binding is dear**, by the rule written before the
   numbers (over 1.25): interpreted, 2.02 to 2.08 times a name in the
   literals (11.5 ns more on a loop of 10.8); under the hot JIT 3.33 to
   3.36 times (2.8 ns more on a loop of 1.2). The controls: 0.995 to
   1.003 and 0.981 to 1.091. By the table: module code pays for every
   class it names, the root module keeps binding classes directly, and
   stage 1's brief needs a faster form (a Binding the make resolves when
   it cannot change).
 - **Import lists are short.** The tools' test runner as a module has
   three imports; `NotesAgent` has five.
 - **The second making costs as much as the first**: 5.9 and 6.1 ms, and
   as many bytes. Each making has its own methods.
 - **The tools show a plain class**: `NotesAgent1Note` under
   `NotesAgent1Base` in the package `ModuleTry`, the import list as the
   base's class variables mixed with the module's own class names, two
   makings as two sets of classes and two implementors, a change written
   to `NotesAgent1Note.class.st` and not to the module's file. What
   stage 1 owes the tools.
 - One fix the second module found: unloading a module has to empty its
   names first, or the module's own name keeps an instance alive and the
   class is not removed.

## What the main session checked

 - Scope: 26 files, all the experiment's but one row.
 - The agent's gate (`check/gates.log` on c922c938): five gates `rc=0
   leftover=0`, `failed=0 1126s`.
 - Its own image with the try's package and its own run of the tests,
   interpreted: 7 tests, 7 passed.
 - The diff of `modules/NotesAgent`: four comment lines.
 - The second module's imports counted, and the capitalized names in its
   two files read: none but the imports and its own classes.
 - The medians of the name's cost computed from the kept rows, and the
   rule's time (15:32:16) against the rows' (from 15:33:50).

## For the owner to read

`experiments/module-try/modules/NotesAgent/` (`module.txt`,
`Note.class.st`, `Summarizer.class.st`) and
`experiments/module-try/modules/TestRunner/` (`module.txt`,
`ToolModel.class.st`, `TestRunnerModel.class.st`, beside today's
`tools/Models/TestRunnerModel.class.st`). Whether stage 1 is built is
decided by that reading and by nothing else here.

## Not verified

 - The measurements were not run again by the main session.
 - Why the heap grows more than the objects; where the time of a
   Binding's read goes (the send of `value` is the agent's guess).
 - Several workers, the devices, a connected target, a window.
