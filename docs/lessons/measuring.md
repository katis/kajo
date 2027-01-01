# Lessons: measuring, rules written first, A/Bs, controls and counters

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - Runtime exclusivity enforcement cost nothing measurable. Leave it on.
 - Timestamp events with the time they happened, never the time they were
   enqueued, or a stall between the two is invisible to every measurement.
 - A rule whose broken variant traps (register flush before a stop) cannot
   live in the suite; run it by hand and record the trap message in the
   module doc. Rules whose broken variants fail a verifier go in the suite
   as test switches (parked count, publish order, result register).
 - The young-collection model (docs/models/young-collection.md) found that
   a relaxed store followed by the barrier's seq_cst load of the remembered
   word can be overtaken by that load (C++ and ARMv8 both allow `str` then
   `ldar` to reorder), so a concurrent collector's clear-then-scan misses
   the store and nobody re-arms the holder. Every store that a barrier's
   load follows is seq_cst or has a seq_cst fence before the load; the
   experiment's array-copy primitive got this wrong. The same model showed
   the owner's new-half scan alone covers amendment 7 and the snoop is
   belt and braces, that the wake from a quiescent wait must store epoch 0
   like `enterVM`, and reproduced both the single-round loss under
   sequential consistency and the deferred-entry double free.
 - For an A/B of two binaries, build both with
   `-align-all-nofallthru-blocks=5 -align-loops=32`: `storeheavy` was 6
   percent slower in plain builds and 0.3 percent in aligned ones, and a
   build with the check removed was within 0.5 percent of a build with it.
 - Placement decides single A/Bs even with the alignment flags: one plain
   aligned link of module 8b was 12 to 36 percent slower on every kernel
   with `interpret` identical instruction for instruction, while
   `-enable-testing` aligned builds of the same commits ran at parity.
   Before attributing a slowdown to code, diff the disassembly of the hot
   functions; if it is identical, the number is the linker's.
 - Scripted UI measurements need the display awake and the app's launch
   unprompted: an asleep display delivers no frames, and after a crash
   AppKit's "reopen windows" alert held every scripted launch. The macOS
   shell holds a display-sleep assertion while it measures and sets
   `ApplePersistenceIgnoreState`.
 - A recursion limit is set from a measurement on the smallest stack the
   code runs on, per construct, in a debug build: blocks cost 9.5 KB per
   level there, so 256 levels needed 2.4 MB and a 512 KB test thread died
   at about 100. Chains became loops; the rest is bounded at 32.
 - A measurement on an idle machine is not the easy case. Typing missed
   up to 170 frames of 1258 idle and 1 to 18 under the storm load, with
   the VM's longest turn 13 to 15 ms either way; the misses are not the
   VM's and are not explained yet. Measure idle and loaded both, and do
   not take the loaded number as the worst.
 - A secret's rule covers the whole path, including the convenient one.
   9c kept tokens in the host and then let the target picker take a typed
   one through a Smalltalk String; the owner closed it in 9d with a
   secure field the host owns, so pairing a phone is reading its screen
   and typing into the host, and no method can ever see a token.
 - A measurement launch of a Mac app behind other windows is napped
   (333 frames missed in one window). Measurement modes hold an activity
   against App Nap as well as the display-sleep assertion.
 - A stop's duration is measured from its request, and whatever a stopper
   waits for before requesting is a field of its own. Module 3's
   StopRecord counted the wait for open young collections, with the world
   running, as time to safepoint; two days of device rows said the final
   mark took 7 to 20 ms when its stop took 0.5, and the brief that
   followed named the wrong phase. Instrument first, then brief.
 - Bound an optimization with a cheating build before building it. A
   build that trusted the method cache line without comparing class and
   selector put the ceiling of a per-site inline cache at 2 percent, and
   removing the poll countdown put its ceiling at 1.1; neither was built.
   The leaner activation had no such bound, was built two ways in four
   register layouts, and lost on `arith` and `ivars` to spilled `true`
   and `false`. The time was in dispatches, not in the send's lookups:
   fusing pairs cut dispatches to 0.62 to 0.84 and cycles per send to
   0.61 to 0.82.
 - A faster mutator is a heavier load on every provisioning rule. The
   Mac's ring under the stop-the-world young mode fell back 26 to 32
   times a run against 20 to 28 with the interpreter 20 to 40 percent
   faster, every one a soft limit crossed with no cycle running; a
   trigger tuned on one interpreter speed is re-measured after a speed
   change, in the mode that falls back first.
 - A benchmark's gap is split before it is attacked. The collections
   program read as "the library is 3.9 times slower"; its four parts,
   each with sends per element and a ratio net of start-up, showed one
   part at 15 times (the stream, eight sends per character), one whose
   time was mostly Integer printing, and two at the interpreter's own
   ratio with nothing for the kernel to do. The two library fixes took
   the whole from 3.9 to 2.8 times; the guessed cheap wins (String hash
   and equality, `do:` loops, growth by doubling) were already there.
 - Two implementations of one rule are compared on inputs written for
   the rule's edges, not only on the inputs that exist. The compilers
   agreed on every method of the image for six modules; a corpus at
   and past each limit and a fuzz mode that runs both found four
   disagreements in a day, one of them the reference's own bug (the
   assembler took 257 temps the heap verifier refuses). When they
   disagree, ask which one the trust boundary agrees with.
 - A second engine is a faster mutator on every provisioning rule at once.
   Native code at 3 to 10 times the interpreter took the oracle ring row
   from 8 to 9 soft-limit fallbacks a launch to 16 to 17 on the Mac and
   gave the iPhone's row its first. Every matrix runs in both engines, and
   the row that falls back first is read first.
 - A first measurement at a new worker count measures everything, not the
   module that made it: `collections` had never run at 8 workers and takes
   7 times its 1-worker time in both engines. The run line's own counters
   named the cause in one reading (200 000 stops, one per new Symbol,
   each 86 µs to reach a safepoint at 8 workers against 0.7 at 1). Record
   it as found, hand it on, and keep it out of the module's own ratios.
 - A starting position that says "it may be enough" is opened before
   the measurement is planned around it. The brief had `kajo-frames=` as
   perhaps enough for a Release app to report frames; it lived in the
   Debug-only half, a Release build printed nothing, and part 1 had to add
   code before it could measure. What a brief's part 1 needs from the
   product is checked for existence when the brief is written.
 - A device comparison of two engines is read with each block's thermal
   state before its verdict. Four matrices in a row put every iPhone row
   at "serious", where the interpreted ring missed 137 frames against 10
   on the cool phone the same morning, and the one iPad block still partly
   at "fair" was the one that missed nothing. Both orders do not help when
   the device never cools between blocks: wait for nominal between
   blocks, or interleave the rows.
 - A load's default is measured for what it leaves of the turn before a row
   is built on it. The shells' frame load (`mainwork=60000`) was sized on
   the Mac; on the devices it fills the 3 ms turn and up to every frame
   turn is preempted under the storm, which no column of the bar showed.
   Preempted turns over turns is read beside every main-thread number.
 - A rule's clause is no tighter than the measurement's own spread. "No
   kernel slower by more than 1 percent at 1 or 8 workers" could not be met
   at 8 workers by any build: one side's five runs of `floats` spanned
   0.969 to 1.175 in cycles. Measure the base against itself first, and
   write the rule's bounds from that spread.
 - A rule every member of a type must keep is kept by a test that reads
   the source: `ShellVM`'s table test names a public member that neither
   checks the closed flag nor is exempt with a reason, and a checked one
   whose check was removed. A list in a doc is right on the day it is
   written; the brief's own list had four members wrong.
 - A rule that ends a construct at "anything but X" is scanned against
   every file before it is built. The brief ended a signature at a
   comment; 762 method entries would have become signatures the day a
   bracket was forgotten. The token after the pattern decides, comments
   skipped.
 - A reply that recompiles is measured under the slowest build that waits
   for it. A frames reply compiled every frame's method again to find its
   variables: 9 s alone under the sanitizer, 18 to 30 s in the suite,
   against a 30 s timeout; a stop keeps them per method now (6 to 12 s).
 - A gate failure on a test the module did not write is counted on both
   commits under a rule written first, on the smallest set of suites that
   has the suite's load. Head 0 of 12, starting commit 1 of 12: the module
   did not cause it. Why it failed 3 of 4 of the module's gate runs and
   none of 18 before is not established, and the record says so.
 - A failure message prints every clause of the condition it waited for.
   The reconnect test's line printed six fields and the one clause that
   was false (the debugger's state, the frames replies counted) was not
   among them; the first agent could not name the condition and the second
   began by adding the fields and a host log of timers armed and fired.
 - A cheating build that loses objects bounds nothing. The barrier's
   early return for an old holder lost objects on 3 of its 4 rows; the
   rule, written first, named a sound fallback (count how many slow-path
   calls leave at the remembered-bit test) and the bound came from that.
   Write the fallback into the rule before the cheat is run.
 - The tier's A/B table is read when every gate passed. The first tier
   run of part 2 was `failed=0` and its table had st-closures 4.4 percent
   slower: the SmallFloat path, inline, grew `specialSend` from 764 to
   1004 instructions and the closure activation in the same function lost
   a register. A change measured on the kernel it is for (`floats`, 0.43)
   is measured on every other kernel before the tier, not by it.
 - An inventory measures before it lists. 370 of the 551 waits under
   `Tests/` never pass 5 percent of their bound in a loaded run; the rule
   that drops them was written before the values were read, and the table
   has 225 rows a person can read in place of 551.
 - A rule is not decided from one run of a noisy setting. One loaded
   sanitizer run had Delays at most 22.7 ms late and the doc said the rule
   did not decide; five of the next seven had one past 100 ms.
 - An approved fix is still measured against its own counter before it is
   committed. The Delay queue changed nothing alone, loaded or under the
   sanitizer, and a guard test showed a Delay fires while the global queue
   is full; the counter is what was built. The host's timers on the same
   queue did starve (decision 50); why the two differ is not established.
   (Decision 64: the guard test did not hold the queue; held, the Mac's
   Delay starved too. The counter's part of the lesson stands.)
 - A rule kept everywhere becomes a seam. Every lock, wait, thread and
   sleep of the core went through the platform module, and every wait
   loop yields every 64 spins, so a scheduler went under a whole VM with
   two edited lines and no new point in any loop. The brief's starting
   position (wait loops need points) was wrong for that reason; read what
   a rule already gives before briefing work around it.
 - Identical code read 0.965 to 1.087 at 8 workers in the tier's A/B,
   wider than the start against itself measured alone (0.982 to 1.042).
   A row at 8 workers inside a tier run decides nothing without the
   instructions ratio and the code compared.
 - A port's size is measured by the other system's compiler before the
   port is planned. An inventory made with Linux's compiler in both `#if`
   branches gave 168 errors, every one in the platform module, the
   protocol code and the CLI's main file; no other file of the core
   needed a change. A grep could not have said so.
 - An answer measured on one system is that system's answer. Decision 57
   measured that a Delay fires while the Mac's global queue is full and
   did not build the queue; on Linux, where libdispatch runs a timer's
   block on the global queue's threads, the Delay never fires. A "changed
   nothing" is recorded with the system it was measured on.
   (Decision 64: the Mac's measurement was wrong as well; its test did
   not hold the queue.)
 - A rule about where a gate runs says what happens when the gate cannot
   pass. The size rule, written first, put all six Linux pieces in the
   weekly run; the sanitizer piece dies in the sanitizer's own check
   after two hours and the rule had no clause for it. A piece that cannot
   pass runs by hand with a row in the plan, not weekly to fail.
 - A new file is read by every rule test of its directory. The first
   tier run failed six minutes in on `DescriptorRuleTests` reading the
   new `LinuxSockets.swift`. Run a directory's rule tests after adding a
   file to it, before the tier.
 - The start is measured against itself before a tier's A/B is read, and
   the two tables are read row by row. The start against itself showed at
   8 workers the pattern the head showed (`ivars` 1.071 and 1.096, `fib`
   0.955 and 0.952, `st-closures` 1.066 and 1.065): the A/B's second side
   has a pattern of its own, and two rows "outside the spread" were 0.003
   and 0.019 past it.
   (Decision 66: it came a third time on one commit; cause not decided.)
 - A measurement that does not reproduce the thing says what it left out
   before a second form is tried, and the rule that nothing else is read
   is written first. The 8-worker rows alone showed no pattern in four
   arms; the comparison's own loop, with the 1-worker rows before them,
   showed it on six kernels of six.
 - A median of five over launches that spread 10 percent above a floor is
   not a number to compare. At 8 workers each kernel reaches the same
   fastest time in every arm (`ivars` 233 ms) and single launches land up
   to 10 percent above it; on one commit the median ratio moved 6.5
   percent while instructions stayed within 0.5. Print every launch of a
   row before reading its median.
 - Arms run one after another are also times. The arm that showed the
   pattern ran first, straight after the builds, and the pattern sat in
   its first three runs; "one binary twice: gone" cannot be told from
   "later: gone". Arms that are to be compared are interleaved run by
   run.
 - A row built to show a load's cost is read beside its control. The
   storm row alone would have said "a Delay is 4 ms late beside the
   storm"; the idle row beside it read the same 4 ms, so the storm was
   not the cause. A new load row has the same row without the load, run
   in the same launch block.
 - A probe has one arm more than its hypothesis needs. "`asyncAfter`
   adds a slack of a tenth of the wait" needed two arms and failed (a
   timer with leeway 0 was as late); the third arm, a strict timer at
   0.1 ms, was what named the cause. And a relation read at one setting
   is not a law: "4 percent of the wait" was 8 to 9 percent at 10 ms, in
   the same table.
 - A margin far outside its history is repeated under a rule before
   anyone gives it a cause. The hand-back said "not this module's"; the
   main session suspected the module's new test, which ran beside it.
   Two repeats read inside the history with the same overlap, so both
   guesses were unbacked and the record says "1 run of 3, cause not
   established".
 - The loaded sanitizer gate spreads 230 s on one commit (2591, 2698,
   2821 s). A gate that took 164 s longer than the last module's is read
   against repeats or several earlier runs, never against one number;
   and a new test's "body of 1 s" is read from the gate's own line for
   it, which said 196 to 509 s.
 - A pattern that came in arms run one after another is run again with the
   arms' order rotated each run before it is given a cause. The A/B's
   second-side pattern came three times, each time in the arm that ran
   first after two builds; with four arms rotated over ten runs no arm
   showed it, the two arms of one binary included.
 - On a machine that is not silent the floor repeats and the median does
   not. One binary launched twice read 1.099 in a ratio of medians of ten
   at 8 workers while each kernel's fastest launch was the same to a
   millisecond or two in every arm and on another day. Print the fastest
   launch beside any median of launches that share the machine.
 - A parameter fixed on toy programs is measured again on the real
   scenarios. The seeded walk's `keep` of 0.5 won on toys of 10 to 30
   steps; on the VM's variants it found the one fault that needs a long
   run of one thread in 1 seed of 2000 where 0.9 found it in 366.
 - A row in which the arms cannot differ is the rule's control. Both
   source forms failed the Mac's idle-energy clause in a row where no
   form arms anything; the bound, the range of the base's six launches
   (349 mJ), was a third of what twenty launches showed (1006 mJ). A
   clause that fails on the control has measured its own bound. Read the
   control first, and take a base's spread from as many launches as the
   arms' rows have together.
 - A rule has a clause for "near". The fragmentation probe read one
   fallback in ten runs of ten at the small size and five at the large
   one: neither "shown" (no run read 0) nor "not shown". The clause
   written first let the record say "near the edge, not crossed here"
   and stop, with no arm added after the counts.
 - A clause that compares two arms through a third carries the third's
   spread. "Not a candidate if slower than the interpreter on any kernel"
   was decided by `floats` at 1.004 with the base against itself at 0.988
   to 1.011. This is "a rule's clause is no tighter than the measurement's
   own spread" again: write the margin into every clause, the ones that
   look like plain orderings too.
 - A decision about the devices' code is measured on the devices before
   it is built on. Cranelift for Release was chosen on the Mac's rows,
   where its code is 1.10 of clang's and level with the interpreter on the
   worst kernel; on the iPhone and the iPad `floats` is 8 to 9 percent
   slower than interpreted and the rule written first read "does not
   stand". The rows took an afternoon and came before any part of the
   module that would have leaned on them.
 - Arms that are to be compared on a device ship in one bundle. Five
   modules a kernel behind one launch argument let 180 rows interleave
   with every arm in every thermal state; two installs would have put the
   arms ten minutes and one thermal state apart.
 - A rule names the arm that measures its spread. "Costs no other kernel
   more than the spread" had two spreads once the numbers were in: the
   base against itself by medians of five (0.026) and the bounds run's
   own control arm (0.036), and three of four changes passed under one
   and failed under the other. Whoever reads then chooses. The control
   arm is written into the rule, in the run it bounds.
 - A clause that what ships fails cannot judge its replacement. "Slower
   than interpreted" was failed on the iPhone by the product's own module
   on `walk` since AOT 2, and decision 80 had written it down as found;
   the rule kept the clause and the lowering failed it for the same
   reason. Before a clause becomes a bar for a replacement, read it on
   the thing to be replaced.
 - An unexplained row is the next module's verdict. Part 1 saw `walk` on
   the iPad move from 0.99 to 1.15 in one arm and left it "one block, not
   explained"; in part 3 the same two launch modes decided the iPad's
   verdict by a median of three. A kernel known to spread gets its
   launches counted in the rule, and three is a draw between two modes.
 - What must survive the linker is marked in the object and shown with a
   control. A used symbol in the section kept the lowering's descriptor
   and all its functions under `-dead_strip`; the same C without the
   attribute lost both. The control is what says which line did it.
 - A clause failed by less than the control arm moved on the same kernel
   has not been decided by the run. The return helper failed on `fib` by
   0.003 with the control's own `fib` at 1.019, and read 1.054 in the
   next run. The strict reading was right to take; a rule says beforehand
   that such a clause gets a second run, as it has a clause for "near".
 - Two forms of a rule that reach the same states in the model are one
   rule. Comparing a method's hash at every publication and only when an
   epoch word moved explored the same 508 116 states; the epoch word was
   then not built. They differed only with another rule off (the root),
   which is where the cheaper-looking form was the unsafe one.
 - A clause over "every mode" lists the modes when it is written. "In
   each of `dist.sh`'s signing modes" was read two ways: the identities
   the script picks itself (both load a library beside a hardened
   `kajo`) or also the ad hoc mode one environment variable reaches
   (dyld refuses it: different Team IDs). The stricter reading decided
   the product's shape. A probe under one signature says nothing of
   another.
 - A number a rule read is of the script as it was then. The late check
   took 150 s when the rule compared it with the gate's 180 s and 95 s on
   the final commit; the verdict held at both (83 and 53 percent against
   a bound of 25). Say the commit of a rule's number, and read it again
   when the thing measured changed and the verdict is near.
 - The same rows past their spread in two A/Bs are said as a pattern,
   whatever the rule reads. `arith`, `ivars` and `st-ivars` at 1 worker
   read 0.7 to 1.8 percent slower twice at equal instructions with
   `interpret` identical; the rule reads "near", and the record says
   twice, which rows, and what was the same.
 - A bound's control arm is the starting commit's build, not the
   prototype with its switch off. The prototype's token refresh sat in
   every arm, the control too, and cost `st-closures` a third of its
   cycles; the bound's rows for that kernel were read against an
   inflated control, and the real build's first run under the rule was
   what found it.
 - A check added to a function every slow return passes through is
   measured on the kernel that returns most, not only on the kernel it
   is for. One load and one compare in `nativeContinue` cost
   `st-closures` a quarter of its cycles at equal instructions (cause
   not established) and `walk` nothing.
 - A table measured on the working tree is tied to its commit by a count
   that does not vary. The rule's final table ended 17 s before the
   final code commit; the kernel's instructions, run again on the
   commit, were the table's to four digits.
 - A rule about sends lists the instruction forms that send. The
   subset's "implementors of the selectors a looping method sends" read
   `send` instructions; special sends, which carry `=`, `size` and `at:`
   in compiled Smalltalk, chose no callee, and four of their fallbacks
   made 89 percent of the crossings. The kasm kernels send those
   selectors plainly, so no kernel showed it.
 - A list from a profile that passes is evidence, not a rule. Thirteen
   named methods passed at +1.0 percent, judged on the other row; a
   product cannot carry names from a test run. What the list showed (the
   callees are few and small) is what the rule-based form is built from.
 - A rule says what each kind of "near" does to the verdict. N1 ended
   "the lever does not pass on it", written with a near gain in mind; a
   near cost twice on `arith` was read by the agent through another
   clause and passed. What kept the default was outside the rule: the
   row's module was the control's byte for byte (`cmp`), so the arms
   could not differ. Before a near cost is argued, compare the row's
   inputs; and a rule says that a row with identical inputs is a control.
 - A cheat built to bound a gain does not measure its cost. The check
   that let the interpreter enter native code passed registers by memory
   and grew `interpret` by 138 instructions; "costs interpreted `sends`
   32 percent" is that form's price. A rule's cost clause names the form
   it is read on, or the clause fails on the cheat and says nothing of
   the lever.
 - When two rows stand in for the same thing, the rule says which
   decides and why, before the numbers. The kernel's tests and the
   development tests read the same lever at 2.3 and 16.9 percent; the
   threshold sat on the first for no written reason.
 - A rule written after the numbers exist says so with both times, and
   says what its author had read. The entry rule's file is 05:51 and
   step 2's rows 03:16; the main session had opened neither the rows
   nor the hand-back.
 - The same object linked twice is the control arm of a device block.
   With the arms rotated run by run it agreed with its twin to 0.1
   percent in every block while each arm's own launches spanned 5.6
   percent over two thermal states on the iPhone, so a block that
   drifted from "nominal" to "fair" still decided a 9 percent gain; the
   rule's floor for the spread (1.5 percent), not the control, was the
   bound.
 - A vehicle's rate is measured, not set. The late arms were to publish
   one group every 1.01 ms, the cost of lowering a method; the gap was a
   sleep after each publication and the sleep overshoots 1.75 times, so
   they published every 1.67 to 1.77 ms and "every method in the
   background" ended with 3053 of 3554 bound. At the compile thread's own
   rate the arm read 0.831 where the hand-back had 0.966. Divide the
   run's length by what was published before a bound is quoted.
 - A bound that arithmetic gives is written before the arms are run.
   Lowering every method costs 3.5 s of CPU and native code saves at most
   1.8 s of a 5 s row, so no arm that compiles everything could gain in
   CPU there; twelve arms were run to learn it.
 - Read the control as a candidate. The best row of the policy table was
   its control, every method bound at start with nothing compiled at run
   time (0.653, 798 crossings); what it says is that code kept across
   launches beats any choice of what to compile during one.
 - An instruction ratio between two builds of different layout is checked
   on a kernel the change cannot touch. Two aligned builds that differ by
   a check at a send read 1.47 in instructions at 1.01 in cycles on a
   kernel that makes one send. Before a cost is given to a check, read
   the send path's disassembly in both builds.
 - An off arm is read in the patch before it is a control. The main
   session measured the interpreter's entry on over off in one binary
   (0.934) and recorded it as the gain; the patch's first lines said the
   off arm still made the decision, a call at every activation. With
   forms that turn off whole the same ratio read 0.970. "Check that an
   A/B switch switches" has a twin: check what the off side still does.
 - A gain is read two ways and the rule asks both. The entry read 0.948
   over the base binary and 0.970 over its own binary with the entry
   off: the form's binary ran 2 percent faster with nothing on, with the
   dispatch loop identical byte for byte, in a rebuild too. Either ratio
   alone would have been recorded as the entry's.
 - A lesson is a clause of the next rule or it was not learned. Decision
   94 said a row whose inputs are identical is a control; the entry's
   rule, written a day later by the same hand, had no such clause, and a
   form failed its cost clause on a kernel where the entry fires 0 times.
 - A before and after whose arms end at different points of a queue is
   not of equal work. The verifier's old place published 3599 groups a
   launch and the new one 3104 to 3126, because the faster run ended
   before its queue did. Read the work counters beside the thing
   measured before a ratio is taken.
 - A signing property is checked on a signed binary, with the same
   binary signed without it as the control. `new-check` signs the
   checkout's `kajo` with the entitlement and without: the first must
   compile into memory and the second must be refused. A test that reads
   the script's lines shows only that the lines are there.
 - A bar "inside the start's own spread" at equal instructions is a bar
   that where the code lies can fail, in either direction: the entry's
   code read 2 percent faster with the entry off in decision 97 and 1
   to 3.4 percent slower in part 3a, the dispatch loop byte for byte
   the same both times. Such a bar names the control that tells
   placement from code (two layouts of one commit) before the A/B runs.
 - The A/B's alignment flags align a function's blocks from its start,
   not the start. `interpret` at 32 mod 64 against 0 cost `sends` 3
   percent in aligned builds, and the part after read 1 to 3.3 percent
   faster than its start for where its loop landed. Before an A/B is
   read, print the hot loop's address mod 64 on both sides; a gain can
   be placement as a loss can.
 - The build that is measured is not the build that ships. Every row
   of the placement finding is from `-enable-testing` builds with the
   alignment flags; the plain release `kajo` has its loop at 12 mod 64
   and no row says what that costs. A finding about layout names the
   build it was read in and is read again in the product's.
 - Arms meant as several places are checked for what they share. The
   four padded builds of the product each moved the code by 4 mod 16
   and put the loop at 0 mod 16; they agreed with each other within 0.2
   percent on five rows and differed from the unpadded build, so "five
   places" was two. Print each arm's address mod 16, 64 and 4096 and
   the shift of everything behind it before the arms are called apart.
 - A rule of the form "the same place again is the same instruction
   again" is read against every kind of instruction that reaches the
   place. Step 0d's fix for a lost step remembered the pc of the poll that
   cleared the step's fresh state and took a later poll at that frame and
   pc for the same poll run again after a preemption. A send's poll is
   rewound and its pc is not met again without another poll; a backward
   jump's poll is not rewound and comes round to the same pc with no poll
   between, so a Process suspended in a loop with no send and then stepped
   never stopped (0 of 3; the start 3 of 3). The agent's forcing test
   stepped through sends only; the main session found it by reading and
   a scratch test. A fix for a stress flag's failure is run once on the
   plain cases beside it, one of each kind.
 - A control's spread from the halves of six launches is two medians of
   three. The interpreted session's six launches missed 57 to 76 frames
   and its halves differed by 1, so a clause with that bound failed on a
   difference of 2.5 frames. Print an arm's own range beside its control
   spread, and say which clauses a verdict rests on (here the first
   frame, 125 ms over a bound of 20).
 - A percentile that equals its launch's median is a constant of the
   launch, and medians of such constants compare launches, not arms.
   Typing beside the storm read a p99 of 6.3 ms against 2.9 and failed
   its clause; in 11 of 12 launches the p99 was within 0.4 ms of the
   p50, and the p50s spanned 1.3 to 7.1 ms in both arms (a typing timer
   of exactly six frames). Print p50 beside p99 for every launch before
   a tail is compared, and give a periodic load a period that is no
   multiple of the frame.
 - A control with two modes has no median. Beside the storm the
   interpreted scripted session took 4.4 s in three launches and 12 s
   in three, and a clause compared the median of the six with an arm
   that always takes 4.0 s. Print the window's length beside anything
   counted in it, and say a control that falls in two groups before its
   median is read.
 - A rule run again takes what its first run taught as clauses. Decision
   108 recorded that a bound from the halves of six launches is two
   medians of three; the next brief said "the rule decides again, as
   written", and two clauses failed by 0.5 frames between arms whose
   own launches span 5 to 19. The main session wrote both. This is "a
   lesson is a clause of the next rule or it was not learned" for a
   rule that is run a second time.
 - A rule that takes a path is run with the spellings a person types
   before it is called built. The save path's tests gave every folder as
   a temporary directory's clean absolute path under a real home, and the
   tier passed; the main session's first rows by hand failed three ways
   (`HOME=/` stopped every run, `--saves ./x` was refused, a folder under
   a linked parent could not be made, as under `/tmp` on the Mac). A
   trailing slash, `.`, `..`, a repeated slash, a relative path, a home
   of `/` and a parent that is a link are rows of the first test, and a
   brief that takes a path says how the path is read.
 - An arm that finishes its background work sooner is measured on another
   machine state from then on. Under the hot JIT the type checker's
   whole-image check ended two seconds sooner, the process went idle, and
   macOS ran the app's main thread on efficiency cores from the next key
   (colouring a key 0.5 ms on a performance core, 3 ms on an efficiency
   core, in both engines); "typing is 1 ms slower under the JIT" was 38
   more keys of 200 typed after the check. Read each event's core kind
   (the thread's P and E nanoseconds) beside any main-thread latency on
   Apple silicon, and compare arms at the same phase of the workload.
 - A control is an arm that differs from its twin in nothing the cause
   could be. The interpreted arm that typed after the check was taken as
   the plain interpreted arm's control, by the agent's rule and by the
   main session's; their difference was the cause itself and the rule
   written first read "not reproduced". Before an arm is named a control,
   say what it differs in and why that cannot matter.
 - Every row of a rule is launched once, in one arm, before the rule's
   time is stamped. The default's rule made a typing row wait for the
   type checker beside the storm; nobody had run that row there, the
   checker's Process sits below the storm's and never answered, and 36
   launches each waited out 150 s: a third run that read NO with no
   clause reading no. And a rule says what a block does to the verdict
   when every launch of every arm fails alike before the thing measured:
   it measured the row, not an arm.
 - A bound taken from an arm's own range cannot fail when the range holds
   an outlier. Beside the storm six launches of 36 had a p99 of 45 to
   104 ms where thirty read 4 to 5, so the p99 clauses' bound was 52 ms
   and they read YES whatever the engines did. Say such a reading as
   "could not have read NO", and next time write the clause on a
   quantity whose launches agree (the median over pooled keys did: range
   0.04 ms).
 - A rule that decides a JIT's default has a row in which the JIT
   compiles. Part B's two rows launched an idle Sample: the hot arm
   lowered 0 methods in twelve of twelve launches, so the YES priced the
   compiler at rest (8.3 ms of set-up) and said nothing of an app at
   work; the round trip, where 401 methods were lowered, was reported
   and decided nothing. Before a rule's time is stamped, read one
   launch of each row for the counter of the thing the rule is about.
 - A rule built at one way back into compiled code is read at every
   other way back. The poll after a stop was given "leave when any group
   was unbound since"; `nativeContinue`, which every other wrapper
   answers through, still goes on inline whenever the line names a
   group, the old one or a new one. List the ways compiled code goes on
   after a VM call (the polls, `nativeContinue`'s three answers, the
   early answer, the native return) and say for each what it reads.
 - A scheduled run that finds nothing to measure says so first in its
   summary. The weekly run read the devices as "available (paired)",
   asked for "connected", measured none and wrote "devices: none
   attached" in a log; its summary showed a table of passes.
 - A rule's rows are long enough for the clock that reads them. Three
   rows of the inlining default's rule ran 0.4 to 0.75 s and were read at
   10 ms, and a cost clause failed on 0.52 against 0.51 s and on 0.77
   against 0.74. A bound of 1.5 percent needs a row of some seconds or a
   finer clock; write the row's length into the rule.
 - A default's rule has an arm that is the new code with every switch
   off, read against the start's binary. That clause, and nothing else,
   found the tally's cost: every candidate was being compared with an
   off arm that was itself slow.
 - A rule that decides a default cannot be run on the commit that flips
   it. "Run again on the final code commit" was not kept by the letter:
   the block ran on the commit before the flip, whose arms spell out
   every switch. The rule says which commit its block runs on, and
   whoever verifies launches the flipped default with nothing set.
 - A tie-break at the measurement's resolution gives a verdict that
   depends on the block. The blocks compiled with their method gain 1.3
   to 2.1 percent of the kernel tests' wall clock; "the fewest switches
   within the bound of the lowest" read them outside a bound of 0.015 in
   one block (1.021) and inside it in the next (1.013). Both blocks agree
   on every number that matters; the record says the gain and that the
   clause, not the gain, moved.
 - A test of a limit names the shapes it has not measured. The stack test
   had thirteen constructs at the nesting limit and not the commonest one
   in the kernel (a block whose send is inlined), which cost twice as much
   as the worst of the thirteen.
 - When a rule everything leaned on goes, list the tests whose broken
   variants leaned on it. Two variants that hand C a moving body were a
   failing check while the VM waited for a call; with a young collection
   running during the call they are a data race, a sanitizer report in the
   follow-up's first tier.
 - The third time a rule lacked a clause a lesson had asked for: the A/B
   clause of this part's rule had no placement control (decision 104's
   lesson), read no on rows that follow the layout, and the agent's
   controls, run after, could decide nothing. Before a rule's time is
   stamped, grep the lessons for each kind of clause it has (an A/B, a
   spread, a default) and write what they ask into the rule.
 - A clause "at most N times the other arm" has a third arm that does
   neither. A stop's time to safepoint beside eight callers read 78 µs the
   lock-free way against 41 the mutex way, and the rule removed the
   lock-free way on it; beside eight plain loops that call nothing a stop
   takes 87 µs. The mutex way was low because its callers stood in a
   queue. Before a comparison decides, run the row with neither arm's
   mechanism, and ask why the cheaper arm is cheap.
 - A clause that takes a ratio of a difference is tried on the
   difference's sign before the rule is stamped. P, a time with calls less
   the same loop without, was negative at one caller, and "P(8) at most
   twice P(1)" could not be read.
 - A ratio between two commits is of everything that differs between
   them. A brief said the lock-free way's watcher looks seven to ten times
   as often beside stops; it set f0433ca, whose watcher looked every half
   millisecond in a stop, beside a head that looks every 5 ms there.
   Before a brief gives a count to one mechanism, read both arms in one
   binary.
 - A rule's verdict is reversed only by a second rule: written before a
   second build and after the numbers, saying so in its first lines,
   changing only the clause shown wrong with the reason at the clause, and
   ending the matter if it reads no. Decision 125's verdict was reversed
   so, and the record of each says it is a reversal.
 - A cost under one engine, with the same code below it in both, is read
   in a second layout before it is called placement or code. A plain C
   call under the hot JIT read 1.040 and 1.041 in the plain release
   builds and 1.038 in the `-enable-testing` builds, with fewer
   instructions each time: it follows the code. The second layout was
   already built for the disassembly diff and took two minutes to run.
 - An arm's image is built in the arm's own tree. The head's kernel on
   the start's VM asks primitive 174 for an argument it does not have,
   every call fails, and the arm prints nothing; the agent and the main
   session each did it once. An arm that printed nothing is a failed
   read, and the launcher says so before a table is made.
 - A rule ends with the lessons it was read against, by their first
   words; a rule with no such list has not been read against any. This
   part's clause on a stop's time beside span callers had no third arm, a
   day after decision 125's lesson asked for one, and read no on a row
   where the head is cheaper than eight plain loops: the fourth rule in
   a row to lack a clause a lesson had asked for.
 - A forcing switch's strength is found on a ladder under a rule that
   says which rung is taken. The marker slowed 16 times read three
   selecting cycles on the start, 32 times exactly two, 64 times one in
   each of three runs: "the smallest at which the start fails 2 of 2",
   written before the ladder, chose 64. A strength picked after the runs
   is a strength picked to fail.
 - A run under a time clause reads a tree nobody edits. The agent
   edited kernel files while its hour-long trial ran, two tests that
   read the kernel's sources failed on the edits, and the trial was not
   clean. Work that changes what a running test reads goes in a clone,
   or waits.
 - A new configuration of a model is run with each rule off before its
   "the claims hold" tests are counted. `mainAway` breaks with one rule
   off and is blind to five others (no stop and no second opener in it);
   its fast-way tests could not have failed.
 - An instruction count under a JIT has a spread: what the compile thread
   has published by a given call differs between launches (2 to 18
   instructions a call between two arms of one binary). A clause in
   instructions gets the control's spread for its hot rows as a clause in
   time does; "plus 6" was read past its letter on a row whose control
   moved 9.5.
 - An arm named after an engine is read for the engine's counters before
   its rows are counted for that engine. The verifier's `--jit hot` rows
   ended with `jitLowered=0`; they were rows of the interpreter.
 - A trial asked for one of four verdict words under clauses written
   first costs minutes: six trials took 26 minutes and found two things
   (the import, the iPhone's library name) that a module built on the
   starting positions would have met in its tier.
 - A class built from a measured prototype is measured again as built,
   in its own brief. Part 1 of task groups measured a promise and its
   registration at 1.2 microseconds; the classes of part 3 cost 13.8 for
   a spawn and its `value`, found by the next step's control row, and a
   bound of that step had been set from the 1.2 (decision 153).
 - A rule written before the numbers is tried on the cases it must
   sort. "Serves 999 of 1000 slow ways with no wait" did not say how a
   slow way counts that needs no wait and is not served: nine in ten
   were such, and the clause read 109 or 997 by the reading. Another
   clause decided, so it cost nothing this time. Before a study
   starts, name three kinds of case and say how each counts (decision
   161).
 - A rule that counts an event also bounds what one of them costs. The
   lookup step's rule counted misses and timed sends that hit; two
   entries a line halved the misses and made each 13 percent dearer,
   found by a row written for something else, and a program whose
   every send misses reads 1.139 against that row's 1.02 (decision
   162).
 - A structure that is emptied or walked at every stop gets a row that
   makes a stop an iteration before it grows. The cache went from 24 to
   96 KiB under a rule with no such row; the review asked, and an
   install read 1.27 (decision 162).
 - A tie-break is followed past its first step. "A tie goes to the
   smaller memory" left four candidates equal in misses and memory;
   the builder chose, and the choice was accepted by name after the
   numbers (decision 162).
 - A difference between two builds is read at the commits between them
   before it is called the change's cost. Full collections read 3
   percent slower at a module's end, in each of 14 rounds, with the
   same instructions. Built at each product commit they read slow,
   fast, slow, and the commit that added code to a stop was the fast
   one. Two more builds and their runs took five minutes; the run's
   own counters had already said the time was all inside the stops
   (decision 163).
 - Green nights say little about a test that fails one run in five:
   three in a row come every second time. Whether a red is new is read
   from runs of the commit before under the gate's conditions, and a
   rule written first says what count on each side decides; 6 of 30
   against 2 of 30 decided "older" and no more (decision 169).
 - Both sides of a comparison print what they ran on (the engine, the
   build, the verify level), and the first run's whole output is read
   before the second starts. A base built in a second working copy had
   no lowering beside it and ran interpreted against a head on the hot
   JIT; `kajo test` said so in its first line, read after three runs of
   35 minutes (decision 169).
 - A probe of a gate's test runs as the gate runs it. The gate's kernel
   parts are interpreted (`runKernelTests` sets no JIT) and `kajo test`
   takes the hot JIT by default: `--jit off` (decision 169).
 - Before a run that tells a change from its base, read the nights: the
   same gate on the commit before and on the head, under the same
   conditions, is kept there. 3147 s against 3247 s answered what two
   hours of probes had not (decision 169).
 - Two runs that end on the same count are a mechanism and not a
   margin. Two sides 110 s apart both ended at turn 1199 of 1200: the
   limit ended the work, and "it passed with a turn to spare" was the
   wrong reading (decision 169).
