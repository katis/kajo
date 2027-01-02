# Lessons: how modules are briefed, handed back, verified and recorded

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - An owner that keeps allocating during its own collection is a root
   source: its fresh eden must be scanned and stores into it snooped.
 - Every entry state between generations needs exactly one owner. An entry
   that is "used but in no young log" is read as old by the snapshot and
   the sweep; deferring a free without hiding the entry from the old-space
   collector let two collectors free it. Whenever a protocol adds an
   in-between state, list every reader of the entry table and every
   verifier's skip rule and make them agree in the same commit.
 - An agent's background `until` loop waiting for a line in an output file
   outlives the agent when the line never comes, and the session counts
   the agent as still waiting. Waits in agent sessions are bounded or
   rely on the harness's own completion notice.
 - A gate that waits on a prompt is a blocked gate, not a slow one.
   `codesign` sat at 0 percent CPU for minutes inside the device build
   three times; the agent reported it and measured Mac to Mac instead of
   answering a keychain prompt it was not allowed to touch. Report what
   blocks and what was done without it.
 - A hand-back answers the question asked; the rows may hold another
   answer. The investigation's storm rows missed frames in 14 of 49
   launches and its report, about latency, did not say so; reading the
   raw rows for the bar's own columns (frames missed, fallbacks) found
   that every miss was a counted fallback. After any device run, tabulate
   the bar's columns over every row, whatever the run was for.
 - A brief's premise is measured before it is built. The sweep-stop brief
   asked for headroom because "the sweep is slower than consumption";
   the records showed the sweep three to four times faster than the
   allocators and the cycle simply started too late, and the ring's
   cascade was not the trigger at all but a fallback whose mark-sweep
   left old space at the limit and suppressed the next cycle. Both fixes
   came from the record, not the brief; a module's part 1 is always the
   instrumentation, and parts 2 to 4 are decided from what it printed.
 - A hand-back's number with no baseline gets one before it is recorded.
   "58 frames of 273 missed, nothing here touches the frame path" was
   true and proved nothing; five interleaved launches of the starting
   commit's shell missed 43 to 48 and the head's 43 to 57, which is the
   sentence the doc now has.
 - A hand-back's explanation is checked against the row's scenario. A
   141 ms wait for a safepoint in the ring was put down to the large
   fill that does not poll; the ring makes no large object. And a
   correction is checked as the claim was: the main session then wrote,
   and pushed in three files, that `gc_scavSlowest` is the scavenger
   that copied longest and that the row named no last parker. It is the
   last parker of the longest scavenge stop and the row said 7, the
   marker. Read the line of code that prints a field before saying what
   it measures. What a record holds (`slowest`, `slowestVia`) is printed
   where the rows are read, for every stop kind and by name.
 - Work files live outside the session's temporary directory. A restart
   of the session emptied its scratchpad under `/private/tmp` mid-module:
   the running agent's measurements and every earlier module's gate
   outputs, the baselines later modules compare against, were gone.
   Prompts, record scripts, gate outputs and baselines go in
   `~/kajo-scratch/<module>/`, and an agent commits its doc as it goes.
 - A last resort in the brief can be the cheapest lever in the table.
   Compiling only loops and what they send cost the kernels 0.3 percent
   and took 62 percent of the code; sharing tails and folding at link,
   which the brief ranked above it, found nothing. Bound every lever,
   the unloved ones too.
 - A test known to be thin is named in the next agent's prompt. The weekly
   run failed three gates on two interning tests an hour before a build
   agent started on the same commit; told so, the agent could have read a
   failure of those lines for what it was. They passed, one at round 33 of
   40.
 - A question to the owner is checked against the rows as a claim is. The
   main session asked for a scenario "that fills the main worker's
   nursery" and named the storm with 1000 events; that row was in the
   matrix already, flipping once or twice a launch, and the module's doc
   said so. The owner answered a question whose example was a no-op.
   Before a question leaves, read the rows for the thing it says is
   missing.
 - A count from a script is checked on three rows by hand before a brief
   quotes it. `features.py` cut each line at its first `^`, which can sit
   inside a block type, and the brief's 15 overloaded selectors were 6.
 - A brief's tier is decided by where its tests live, not only by where
   its product code lives. Types 3's brief said the Smalltalk tier
   because no Swift under `Sources/` would change, and asked in the same
   document for a real-target test, which lives in `Tests/` and owes the
   Swift tier (72 minutes against 9).
 - A brief that restates an owner's answer is read against the answer for
   each build. "The build's own level" and "the release-build kernel gate
   only" disagree for a debug build; the agent saw it, took the owner's
   words and said so first in its hand-back.
 - A counter decides a module before a brief does. One relaxed counter
   (`weakOnlyCopies`) on four loads said the weak pass of the concurrent
   young collector would save 2 objects in 1.37 million promotions; the
   reviewer's estimate had no number. And a load meant to show the cost is
   checked to reach it: Symbols are old at birth, so interning and
   dropping a million read 0 of 0.
 - A fix for a failure that was not reproduced is recorded as a reading.
   The tag test failed once and 0 of 6 counted runs; the condition that
   forces its shape (the tools' event loop held 70 s) was built from the
   reading, so 3 of 3 before and 0 of 3 after says the new wait bears a
   held loop, not that the weekly run's loop was held. The record keeps
   the two sentences apart.
 - A target the module does not meet is said first in the record, with
   the next lever and why it was not taken. Check time's 30 minutes was
   61; the lever left (the VM tests at a tier size under the sanitizer)
   trades coverage, and that is a decision, not a detail.
 - A hand-back that counts a failure it did not cause still owes the
   cause a reading. "0 of 3 on both commits, neither cause is shown" left
   the tier failed and the next step unclear; reading the test's twelve
   lines named the order it lacked, and a delay in a copy forced it 3 of
   3. Count first under a written rule, then read the failing test before
   handing back.
 - A hand-back's count is counted again from its file. "12 of 20" was 11,
   and "twelve loops" was a file that says 1 alive; neither changed a
   verdict, and both were found by reading the file the sentence named.
 - A recommendation's reason is checked when the answer is chosen, as a
   claim is. "The lateness counter is on every run line and the matrices
   are level" stood under a question for two days; the counter is on the
   headless line only, the shells' rows never carried it, and no scenario
   fires a Delay, so the matrices said nothing. "Every" is counted on the
   rows the sentence leans on.
 - A test of a script is shown to fail in a scratch clone. Two broken
   variants of the tier tool (a row removed, the owed gates never added)
   each failed its test, in a `git clone --local` of the tree with the
   edited scripts copied in; the working tree was not touched.
 - A measurement's record says what ran beside it, by name and CPU, at
   its start and its end. The interleaved A/B ran beside one to three
   cores of system work that the load average alone (3.6 to 4.9, as on
   the quieter evening) did not tell apart.
 - A rule's clauses name every row that is run, or the record says which
   rows no clause read. The 10 ms rows' energy was higher under a source
   form on every machine, in the table and in no clause and no sentence.
 - A hand-back is read against the brief's list, item by item. "The whole
   VM suite on the lowering by hand" was in the brief's tests and in
   neither the hand-back nor the doc; nothing in the hand-back was wrong,
   it was shorter than the brief. Run by the main session it found a
   test that reads the interpreter's `smallFloatAnswers` and gets 0,
   because the lowering's float path answers inline.
 - "The whole suite" in a brief is a command line. The agent's run on
   the lowering was `--filter KajoVMTests` (541 tests) where part 3's was
   both bundles (758); neither was wrong by the brief's words. Write the
   command and the count it should print.
 - A rule that must be shown is an item of the brief's Tests list. "When
   a configuration goes, each switch is checked to still change
   something" stood under the house rules, and the hand-back, read
   against Tests, Bar and Deliverables, did not mention it; the main
   session ran the check (each remaining option gives another object).
 - A table's readers are found by its accessor's callers, not by the
   path the brief had in mind. "The generated return reads the resume
   table" was true of one of three callers of `resume_entry`; the other
   two index their own module's table with another method's index.
 - A verifier that checks the input a decision recorded checks the
   decision's arithmetic, not its input. The reuse check compared the
   publisher's own reading of the words with the retirement's epoch, so
   a stale reading passed it. Where a verifier cannot read the thing
   itself, say so beside it.
 - A brief's sentence about what a test asserts is read in the test. The
   main session wrote that the native twin "has the same assertion"; it
   added to a tally nothing asserted, and one of its five runs read 0.
 - A debugger is a prompt on this machine. lldb waited at 0 percent CPU
   at launch, twice, on what was taken for a debugging authorization;
   an agent counts a path by reading the disassembly, by a kernel that
   does only the event with a base kernel taken away, and by a counting
   build, and a prompt it met is said in the hand-back's first lines.
 - The counters a run already prints are read before a module is
   briefed around a guess. `kajo test`'s native line had the product
   configuration's 16.7 million native entries a run, against 4045 with
   every method compiled, since AOT 1; decision 91 asked "where does the
   time go" with that line in its raw files.
 - A lever just over a limit is tried one notch narrower before it
   becomes a question. The agent put five special selectors at +2.3
   percent of text to the owner; three give the same gain at +1.55,
   found by the main session's rerun of the agent's own patch in three
   minutes.
 - A cheat's ceiling is run on every row before it is recorded as a
   lever. Decision 92 kept the lean primitive helper as "0.885 on
   `walk`"; on the kernel's tests it traps in every launch. A ceiling
   read on one kernel is a ceiling of that kernel's paths.
 - A prompt one tool met blocks every tool that asks the same service.
   lldb waited on a prompt in decision 91; a day later `sample` waited
   too, the gate scripts' test failed two checks on any commit, and
   nothing had connected the two. After a prompt is met, list what else
   the gates run that asks for the same thing, and read the process list
   for since when (the authorization process had been alive 22 hours).
 - How much is measured before building is the owner's to set, per kind
   of work. After five measuring parts on the native tier the owner said
   the usual JIT techniques need no experiment each; the checks that
   find faults stayed, the rules that may refuse to build went.
 - An interruption of the main session's turn ends its background agent
   and whatever the agent runs. The owner's interrupted message stopped
   a build agent's tier in its `fuzz` gate, three hours in. After any
   interruption, read what was running (the process list, the last line
   of `gates.log`) before the next message, say what stopped, and
   restart the agent with what its files already show.
 - A margin that grows tier after tier is run alone, in the same build
   and beside the same load, before its cause is briefed. The long-chain
   test's 714 to 1016 s under the loaded sanitizer were 156 s alone with
   149 s of the workers' CPU: the rest was the four test processes beside
   it. And the round trip's 117 s quiet stretch, briefed as a String
   copied once a line, read 2.6 s alone before the change and 2.6 s
   after.
 - A hand-back's "nothing is running" is a `ps` of the session's
   children, not a list of names. The agent's check named thirteen
   commands and missed three `until grep ...; do sleep 10; done` loops of
   its own, five hours old, waiting for a line that never came (the
   bounded-wait lesson, again).
 - A brief's broken variant is one somebody has seen fail, or it is said
   as a guess. Step 0a's brief named the entry off as the run in which a
   forked loop stays interpreted; the loops reached compiled code at a
   poll and the run showed the reverse. The agent found the run that does
   fail (a fork that runs no loop).
 - A rule AGENTS.md states is kept by a test or it is one path's habit.
   "Measurement modes hold an activity against App Nap" was true of
   `kajo-frames=` alone; the shells' modes held the display assertion
   only, found by a reader of the code weeks later. The modes hold it
   now and a test asks.
 - A prompt that says "save `env`" saves the session's secrets. Twenty-two
   gate runs' `env.txt` files in the scratch directory held the desktop
   app's session token, because the main session's prompts asked for the
   whole environment where the lesson asked for `PATH`. A record of the
   environment names the variables it keeps (`PATH`, the tools' versions);
   and a rule about secrets is checked by a grep over the kept files, not
   by the sentence that states it.
 - A hunch about generated code is tried in a scratch build of the
   generator before it goes into a brief as the cause. "The slow block's
   blocks are not marked cold" took ten lines and ten minutes to refute:
   other bytes, the same instructions.
 - A suspect a brief names is forced before a fix is built around it.
   The brief asked for two tests to be nested under the serialized
   main-thread suite; held for 70 s, the main thread did not make their
   `session.open` wait at all, and nesting them would have fixed nothing.
 - An item of the brief's Tests list that was built narrower is said as
   narrower. "A class defined and removed between two reads" became a
   table grown by a thousand classes, and "the store table with this
   part's shapes in it" a table made with none of this part's flags;
   neither was wrong and neither was said. Whoever verifies reads each
   test's name against the list's words.
 - A span is not a cost, and the main session wrote one down as a cost a
   day after quoting "a test's reported duration is not its body's".
   Decision 129 gave `ForeignAwayEndTests` 45 to 49 minutes of the
   sanitizer gates from the suite's reported time; its six bodies add to
   96 to 200 s and the rest is its tests waiting for a thread of the
   pool. A table of where gate time went is made from body times
   (`BodyClock`, the margins `body.<name>`); a number from a "Suite ...
   passed after" line is said as a span.
 - A shape a lesson names is looked for in new tests at the hand-back.
   "A counter bumped after its lock is let go is read with a bounded
   wait, never once" was six weeks old when the target-wait test was
   written to read a turn count once, at the moment the work read as
   ended; the count is bumped after the turn returns.
 - "Whatever the members do" in a brief is read against the ways out of
   a block: an Error, a return, a termination. The resume was counted
   after an Error and not after a termination of the resuming Process.
   This is "list every way out of the block" again, for a brief's own
   words.
 - A question that may change a design is asked before the part that it
   changes, and the brief orders the work so that the shared half comes
   first. Part 4d's mark was briefed to move the call; the owner's "why
   the marker?" came while the agent was still testing the main worker in
   C, and the change to a mark that only checks cost nothing built. When
   a brief builds the main session's choice on an open question, say in
   the brief which step is the first that the answer could change.
 - A fix made for one kind of worker is asked of the other kinds in the
   same hand-back. The agent found that a turn of C calls overruns its
   deadline (the slice is checked every 1024 polls, and a poll costs a
   whole call) and fixed it for the main worker; a background worker had
   the same since calling C began, and a Delay beside one Process that
   loops over `usleep(100)` waits 0.15 s. Found by a load row whose own
   parts were then run one at a time.
 - A task notice that says "completed" is not a hand-back. The trials
   agent ended its turn with "I'm waiting for the gates to end", the
   harness said completed, and the main session began its check; the
   agent was continued when its gates ended and removed builds while the
   main session launched the agent's app beside it. Read the agent's last
   message before its files: a hand-back is the report, and a last
   message that says "waiting" means the agent comes back.
 - A prompt that says "run what the tier tool names" and "no Docker"
   names a tier its agent cannot run. The tier tool counts scripts and
   diff files under `experiments/` as Swift, and the Swift tier has the
   Linux gate. A prompt that forbids a tool says which gate that leaves
   out and who runs it.
 - A reader with none of the builder's context, before the gates, finds
   what the builder's own tests cannot: the first review under step 4a
   took 22 minutes and showed two faults by a probe run that the
   builder's tests passed over and the fast gate would have (decision
   155). Its prompt
   held the brief, the commits and the rules, not the hand-back.
 - A test that fails once in a long run and passes after a change that
   should not matter is unexplained, not fixed: say so, and make it
   print what it compared before anything else (decision 155).
 - The rule a build is verified under names a release run of every
   suite the build adds. The fast gate builds no release tests, so a
   suite that leans on a debug build's default is first met by the
   night: the structures build passed its rule and failed
   `test-release` (the night of 2026-12-27).
 - Twenty passing release runs of a fix say the tests the builder
   thought of pass. The review before the gates found, in four
   minutes and with a probe of its own, an object the fix did not
   hold; a sweep the main session then asked for found one more and
   three leads (decision 156). When a review finds one case the
   design's survey missed, ask for the survey again, whole, before the
   heavy checks.
 - A gate red on a test that is on the open list from before the
   change is read against that entry, not run again to see. If the
   red cannot tell slow from stuck, the test is first made to print
   its time, then the gate runs once more under a rule written before
   it, with the next red's meaning said (decision 156).
 - A brief for a fault found by reading names the rules that could
   already refuse the order, and part 1 makes the order before anything
   is built. The brief for the install's checks said a method could be
   installed into a class reshaped while its primitive waited. Part 1
   could not make it: the method lies on the installing Process's
   stack and the running-frame rule refuses the class change. Four of
   the brief's seven positions were wrong; what was built came from
   what part 1 found instead (decision 157).
 - After a review's fix, ask again which test fails if each check
   moves. Refusing a removed class outright took away the only order
   that showed primitive 97's checks inside its stop; the row says so
   now, and no test holds the verifier there (decision 157).
 - A fix for a race does not make a correct program's call fail by
   chance. A recommendation that a `become:` be refused while another
   worker waits in an allocation was called cheap because primitive 8
   already fails for a read-only object; that failure is the
   program's own and comes every time, this one would have been the
   error 'become: refused' once in thousands of runs. The owner:
   "awful for DX and reliability" (the size read before an
   allocation, 2026-12-27). Before recommending a refusal, read what
   the program sees when it comes, and whether the program caused it.
 - A brief puts a cost rule's final readings after the review. Step 4a
   counts them as a heavy check; the brief for the watcher's count
   said "the cost, then stop for the review", and the agent did as
   written. It cost nothing only because the review changed no product
   file, which was checked (git's same trees in both commits) and said
   (decision 158).
 - The main session's own readings of a hand-back are kept out of the
   review's reach. The review prompt named the module's scratch
   directory for the builder's kept runs; the main session's rule and
   readings lay in `verify/` beside them, and the reviewer printed
   them and said so (decision 158). The prompt names the directories
   to read and says which one is not opened.
 - A bound is said in the unit the code counts. "Up to a slice (5 ms)
   early" was told to the owner and written into a brief; the code
   counts looks that find every runner away, and nine of them take at
   least 4.5 ms and as long as the runners stay in Kajo code. The
   builder corrected it from the code (decision 158).
 - Product code written to answer a review is read by a second
   reviewer before it is recorded. The first review's findings were
   fixed in five commits nobody but their author had read; a second
   review found a fault in one of them and explained two red tests in
   ten minutes, one by making it on the commit before the change
   (decision 159).
 - Rounds of a rare red count only when they can reach its condition.
   Eighty rounds of a test passed and said nothing: the red needed
   the same worker to run two steps, and the rounds never made that.
   Say what the red needs first, then make it (decision 159).
 - A module's new tests run once under the sanitizer with the gate's
   load beside them before the night meets them. The brief left every
   sanitizer to the night; the night was the first to run the
   module's test under one, and it was red on that test's clock. The
   run is the tests alone, a few minutes on the night's build
   directory, not the gate (decision 159).
 - A lesson that names a pattern in a test is followed by a search
   for the pattern. The night of 2026-12-27 repaired one test that
   asked two marking cycles of a fixed run, and wrote the lesson; a
   second test with the same line made the night of 2026-12-29 red.
   Search for the line the lesson quotes, in the commit that writes
   the lesson (decision 159).
 - A reading says which build it is of. The main session read a new
   compare as memory safe after any exchange: true of a release build,
   where the read stays inside the object. A debug build asserts what
   kind of object it reads and died. The second review found it by
   running the order in the build the tests use (decision 160).
 - A gap that both agents hand up as the owner's question is read
   against the rules already decided before it goes to the owner. A
   search that answered for neither needle broke a row that was
   already there (SAFE-23); it was a bug to fix, told to the owner, not
   a choice to wait for (decision 160).
 - The launch message says nothing the prompt file does not. A message
   closed a directory the prompt allowed; the permission check refused
   the builder there and it took another way (decision 163).
 - A model shows its own rules, and what it leaves out is the review's
   to read first. The offered word was modelled and was right the first
   time. Both faults were in the code that goes on after a park, which
   the model does not have; the review read there and made both
   orders (decision 163).
 - A gate red on a test the diff cannot reach is read to the line that
   counted before it is run again, and the rule for the second run is
   written first. A second green run tells that the red is not every
   run; it does not make the first green, and the red gets its own
   job (decision 164).
 - What a prompt says the code does today is checked by a run or left
   out. The arrow's prompt said most sources with `<-` compiled as a
   send of the operator; they compiled only where a variable or a
   literal followed (decision 164).
 - A failure that only counts gets its words in the same module that
   looks for its cause, whatever the reading finds. NAT-15's failure
   kept no message; the study read the cause out of the code the same
   morning, and the message still went in: four `linux` runs after it
   were green, and the next red names its caller without a rerun
   (decision 165).
 - A piece run by hand gets what the gate's script gives it. The main
   session's container for the fix's tests had no lowering library,
   which `scripts/linux.sh` builds and mounts for the gate's pieces, and
   three tests failed on that alone; the script is read for what a piece
   needs before the piece is copied (decision 166).
 - A change made to answer a review is read again when it is more than a
   line, test or not. The void round answered the first review and held
   a race of its own, which the second reading showed in three minutes
   by making the gap wide (decision 167).
 - A red read to one cause is run again before that cause is called
   the only one. The whole kernel's Swift test got no reply for two
   reasons, the first hang stood before the second, and a second
   hour's gate was spent finding that out; ten minutes with a serving
   `kajo` and `kajo debug list` would have shown the stopped task
   (decision 168).
 - A review reads again until a reading finds nothing. Four readings by
   one reviewer found 11, 3, 3 and no faults; most of the second's and
   the third's were in the fixes for the reading before (decision 168).
 - A builder's cells take the worker counts the gates use, two and
   three among them, not only one and many. Two workers is where a
   fault of the VM's showed, and it is what the Swift test that runs
   the whole kernel serves with (decision 168).
 - A kernel file edited by hand goes through the byte-for-byte test
   before a gate (`swift test --filter
   bothPackagesAreWrittenBackByteForByte`, 15 s): the writer sorts a
   category's methods, and a helper put where it read well made two
   tests red an hour later (decision 168).
 - Each reading of a review is a fresh reviewer who is not given the
   findings before. Four such readings found 6, 4, 2 and 0 things to
   fix; the second and the third each found a clock in the form the
   reading before had led to (decision 169).
 - A reviewer's patch is a proposal. The builder's own form of the
   third fix counted collections with the worker's rounds between; the
   reviewer's sketch counted epochs alone, which count while that
   worker is idle (decision 169).
 - Count the failures before reading a list cut short. Two of three
   red rows of the seeded gate were above the cut of `head`; the third
   cost a second run (decision 169).
 - A red gate's diagnosis begins with a rule and with the commit before
   the module, built the same way in a second working copy (`git
   worktree add --detach <a scratch directory> <commit>`), the one
   test run 30 times on each side under the gate's conditions. It took
   half an hour and said "older"; then a copy of the test that prints,
   then a copy of the VM that prints its order (decision 169).
 - A table of "what each place holds" is made by opening each function
   it names, and checked the same way: the builder listed a value as
   Swift's without opening the function that built it, and the main
   session read the table. The first review reading opened it and ran
   a probe (decision 170).
 - A review reading is asked to read the protocol's files whole and to
   run one probe of its own, a case the builder's tests do not make.
   Of five readings, the three that ran a probe found what the two
   that only read did not: the fault, a case with no test, a test that
   waits on itself. A reading of five minutes says so itself
   (decision 170).
 - A reading's findings move outward, from the code to the rules'
   words to the tests; the readings end when one finds nothing to fix
   in the code, the model or the tests, and the last texts are the
   main session's few edits (decision 170).
 - What a reader says of the kernel by reading is run by the main
   session before it goes into a round for the builder. One round told
   the builder a failure was of one claim on a reader's word; the next
   reader showed it was a label (one line per object, part 2; decisions
   173, 174).
 - Readings of a page that speaks of parts not yet built do not come
   to an end by themselves: each finds something true about what the
   next part should do. The rule that ended them was written before
   the last one: what is wrong in the subject, or false of the code as
   it is, is fixed; what is about a later part goes into that part's
   prompt and is said as not closed (one line per object, part 2: nine
   readings, the last three with nothing to fix in the model).
 - What a choice gives is run before it is put to the owner. "Letting
   the awaited call in always mends five programs" was written from
   the programs' family likeness; a run with the condition taken out
   mends one, and the next reading said why the others stay (one line
   per object, part 2).
