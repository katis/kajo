# What is open

The current state only: questions that wait for the owner, work decided
and not yet done, and what is thin or unexplained. Each line names the
record it comes from (`docs/decisions/<number>-*.md`). An answer or a fix
removes its line here in the same commit; the record keeps the story.
What this list replaced is in `docs/history/awaiting-until-2026-12-23.md`.

Nothing here blocks work.

## Next, in order

1. Remote messages (`docs/modules/remote-and-isolates.md`): the call's
   classes are kernel classes and the arrow takes every receiver
   inside one image (168). In this order, each from the owner's
   answers of 2026-12-30: one line per object for all its connections
   and at home (`docs/modules/line-per-object.md`: with what
   the chain of a re-entry means across connections, the stepping
   aside for an argument's promise, and a class to inherit from whose
   calls give the line up at a wait). Its parts 1 and 2 are done:
   the tests and "As measured", and a model of the line as it is to be
   built (`docs/models/remote-line.md`, 45 tests over 52
   configurations, nine readings; "As modelled" in the brief says what
   each later part owes). Two mends of the kernel came out of the
   model's readings (173, 174). Next is part 3, the chain with its
   number, then the waits, and the line last ("Decided after part 1"
   there). To be briefed after
   it: `fork`
   joins the group, with a root group for the app (D1);
   then the checker's one rule for the arrow, and a model of the two
   tables before any wire. The cost is read again with the line's
   module: 33.4 microseconds with one worker on a8e71041 and not since
   (the 20 is no condition; the owner, 2026-12-29).

2. The loaded sanitizer gate's time (163): `tsan-load` took 10584 s on
   2026-12-29, 5878 s four nights before, and its bound was raised
   from 10800 to 14400 so that a night does not end red on a clock.
   Its length is the calling-C suites, which run one at a time. Tried
   on 2026-12-29 under a rule written first, and not kept: those
   suites as a fifth shard, a process of their own. The gate passed
   with the same 1397 tests and no report, and took 9624 s; the rule
   asked for 8500 or less. The calling-C shard alone ran 8703 s (144
   tests as the runner counts them; the compiler's other 373 took
   5719 s, the VM's 817 took 3482 s), so the chain is work, not a
   wait for a thread, and the gate is as long as the chain wherever
   it runs. In a process of its own `terminateTwiceWhileCHolds` read
   318 s for its two cases, where it read 1261 s inside the
   compiler's shard: that part was the wait. The longest there are
   `anAddressNamedOnlyBy176sArrayKeepsItsMemory` (640 s, two cases)
   and `everyWorkerInCThenTheAskedNumberRunAndAnIdleVMWakesNothing`
   (456 s). `aRunWithAnEphemeronEnds` is not in the chain: it stayed
   in the compiler's shard and read 2785 s there (1143 and 2420 on
   the nights before); how much of that is its body was not read.
   The plain test gate read 774 s with the split and 831 s without
   it, one run each. The night after, without the split, `tsan-load`
   read 8515 s: the gate's time moves by a fifth from run to run, so
   one run each way cannot tell a split from the spread.
   To do: cut the chain itself into two or three processes, each one
   at a time inside, under a rule written first that reads more than
   one run each way; read why the longest
   tests take minutes under the sanitizer; and put a gate's own
   seconds into the margins table.

## With the owner

 - One line per object: when a call waits for the answer of another
   call to the same object, may that one always come in, or only when
   it was sent for the one that waits (asked 2027-01-02, with the
   model of the line)? Today it is the second. The answer by itself
   mends one program that stands until a limit today (a call waits
   for a promise that another call of the object made and kept: with
   the condition taken out in a scratch copy that call is let in, and
   the 115 committed remote tests pass). It does not by itself mend
   the others of the family, each shown by a run: a maker that
   somebody else sent (the line would also read what is kept with a
   call); a promise found in an answer (its wait would also have to
   step aside, and its maker be found); a block that asks the value
   of a later call, and the call behind an argument, where over a
   connection this side does not know what the other side waits for.
   Nobody can forge it, since the line itself knows what its waiting
   call waits for. Its price: a connection's calls no longer begin in
   the order sent where somebody waits for a later one. The main
   session's recommendation is "always", as the rule that the further
   mends would build on. (A first wording of this entry and of the
   message to the owner said "always" lets all five through; that was
   wrong, by the ninth reading of the model's page.) Part 3 (the
   number) is built without the answer and keeps today's condition;
   part 4 (the waits) needs it.
 - The start-over bound's two cost rows (163): 5000 full collections
   with four workers read 1.0303 of before against a bound of 1.02,
   and a structure answered by C about 1.05 (the row lacks its valid
   rounds; slower in each of 14). Kept by the main session, to
   overturn if it reads wrong: the module ends calls that could go
   round for good; the structure's 5 percent is what two faults shown
   by a run cost to close; and the collections' 3 percent does not
   follow the module's code (built at each of its commits the row
   reads slow, fast, slow). Recommended: keep.
 - The arrow (164), each to overturn if it reads wrong: an eventual
   send is two arguments, the selector and an Array, and no `Message`
   object; `super <- foo` is an error; the checker gives the send no
   type yet; `x <- 5`, `x <- (y)` and a method named `<-` no longer
   compile, and `x <- y` means an eventual send of `y` (no source of
   the repository used any); an eventual send takes more than 255
   arguments; ten constructs use about one percent more parser stack
   in a debug build.
 - Remote messages, task groups and confined code (144,
   `docs/modules/remote-and-isolates.md`, part 8, "Still with the
   owner"): D2 to D11 to overturn if any reads wrong (a broken promise
   nobody asked is an error); D1, `fork` means "in the current group",
   has the owner's yes (2026-12-30, 168);
   `copy`, `at:` and `size` leave Object; may a class keep constants
   (recommended yes); is "the object's own" by object or by class
   (recommended by class); agent code in a Release app, later.
 - D10 is withdrawn by the main session after step R1 (153), to restore
   if it reads wrong: an eventual send to a local object no longer runs
   at once, because a test with a local stand-in passed where the real
   peer fails (five of nine short programs). A stand-in goes behind a
   connection inside the image.
 - Task groups (149): every `fork` becomes owned (the owner's yes,
   2026-12-30, 168), at about three times today's cost with one worker
   when it was read (0.4 to 1.2 microseconds; nothing shows with
   eight). Still to overturn if either reads wrong: a Process knows its
   group by a new variable in the VM (recommended) or by walking the
   stack; a broken promise of a plain `fork` that nobody asked would
   only be reported, never be a group's error (recommended: accept).
 - Calls as kernel classes (168), kept by the main session, each to
   overturn if it reads wrong: "one line per object, for all
   connections and at home" was chosen under the owner's word to pick
   the best after the prior art (none of five systems scopes the
   exclusion by connection); the owner's "DurableObject" sentence is
   read as an idea for the line's brief (a class whose calls give the
   line up at a wait), not as an order; a message passed on has the
   limit of its call; a call's promise settled by hand ends the call as
   a cancel does; the module's tests step around the VM's two-worker
   fault instead of waiting for its fix.
 - Task groups as built (152): an unhandled error in a task stops the
   debugger in that task, also when the code around `run:` would have
   handled it (recommended: keep, look again after some use); `10
   seconds` is a plain number of milliseconds (recommended: yes for
   now). The native module grew by a tenth, two thirds of it the new
   tests, and its size ceilings moved.
 - Task groups as modelled (150), to overturn if either reads wrong: a
   failure does not stop the block of `run:` itself, so inside it a task
   is waited for through its promise only; `terminate` of a Process in
   `run:` keeps its bound of about a second, after which its tasks end
   on their own.
 - Stage 0 as built (148), to confirm or overturn: the kernel's mark on a
   class and not a list of primitive numbers; the kernel is the first
   plain directory of `kajo build-image`, with no `--kernel` option; no
   switch that lets a host mark more classes.
 - The two modules of the module try, to read (147): do they read right?
   `experiments/module-try/modules/NotesAgent/` and
   `modules/TestRunner/` there, the second beside today's
   `tools/Models/TestRunnerModel.class.st`. Stage 1 is built or not by
   that reading. The second takes a client object where the brief said
   the class `DevClient` (the build agent's reading).
 - Calling C from a Release app (143): should the build check, after the
   link, that each function came from the library its binding names
   (recommended: not until someone meets it); may an app bind `malloc`,
   `free` or `memcpy` from a library of its own, which the kernel's `LibC`
   binds from the process (recommended: no, the build refuses by name).
 - Calling C on the iPhone (145): should the library pragma get an `iOS:`
   form (recommended: no, until a library's file differs between the Mac
   and iOS; such a library needs a class for each until then); should
   Debug shorten the loader's message for a missing library, over 500
   characters on the iPhone (recommended: no).
 - The words "Release image" and "native"; the JIT as a shipped Mac app's
   default. The owner is thinking about it (117).
 - The view wrappers on C bindings later: recommended no, an Objective-C
   layer for what the Swift host does not wrap (122).
 - Names built as recommended, to confirm or change: `<mainThread>` and
   `onMainDo:` (133); `ByteSpan`, `<errno>`, `Foreign errno` (127); the
   save folders (110).
 - Calling C, built as recommended (121): C code outside the core; a
   serving `kajo` calls C only with `--foreign on`; a C string that is not
   UTF-8 is repaired; Homebrew's libraries do not load into a hardened
   `kajo`.
 - Should an Error inside `onMainDo:`'s block be handled on the main
   thread; should the command line turn a main worker one day (133).
 - Should other saved Processes wait until the restart hooks have run:
   built no (131).
 - Should the type checker keep working while a program uses every
   worker: recommended not now (112). Typing on efficiency cores in an
   idle app: not now (111).
 - The return helper for native code (smaller module, 5 to 7 percent on
   `fib`): not now (83, 92).
 - The A/B table printing the fastest launches beside the medians:
   recommended yes (72).
 - The core's four `Synchronization.Mutex`es under `LockedState`:
   recommended yes (61, 63). A seeded test for every protocol change:
   recommended yes (62).
 - The host interface as C functions: an idea until a second platform is a
   goal (59).
 - The weekly Cranelift trial has waited since 2026-12-11 for an answer to
   a request of the app in its own session (100).
 - The owner's alone: the Developer ID signature, notarization, a release.
 - When the watcher's count of waited looks ends
   (`docs/modules/watcher-count-across-sleep.md`, "Open questions"),
   to overturn if it reads wrong: kept across the watcher's sleep
   while work waits. Built so (158). New work can then get a spare
   runner early when earlier work was taken while the watcher slept:
   at its first look that finds every runner away in place of its
   tenth. That is looks and not time (the "5 ms" said here before was
   wrong as a bound), and never a runner for no work. The other way
   holds "never early" with a word every worker writes when a dequeue
   empties the queue. Chosen by the main session on 2026-12-28.

## Decided, not done

 - One line per object, for all its connections and at home (the
   owner's word and the prior art, 2026-12-30, 168): today an object
   has a line for each connection and a second one at home, and CALL-7
   claims only one connection. The line's default stays: held across a
   wait, with re-entry for the waited chain (153). `fork` joins the
   group (D1, the owner's yes the same day): a call sent by a Process
   in no group belongs to nobody until then. Both in "Next, in order".
 - A call that comes back into a waiting object by way of a third
   side, or by another connection, carries a number nobody can guess
   (the owner, 2027-01-02: "secret token sounds good, just make sure
   it uses proper crypto for generation"): one for each question,
   made by the side that has the line, 16 bytes from the system's
   cryptographic generator through a new primitive, in no text, gone
   with its question (`line-per-object.md`, "Decided after part 1").
   Not decided there, and not built before it is: what lets a call in
   while another waits for an argument (`a <- echo: (b <- askBack: a)`
   over two connections). Both forms tried on paper were broken by
   programs; its design is owed with rule 4, and comes to the owner
   because it changes the order that one line promises. Until then
   that program stands until the limit with one line, and `value`
   before the send is the way round. More programs of that family
   stand until the limit today, each shown by a run (2027-01-02,
   `docs/models/remote-line.md`, "Does not hold"): a call waits for a
   promise that another call of the same object made and kept; a
   block that an earlier call waits for asks the value of a later
   call, or the answer of one; a call sent to a promise found in an
   answer, whose maker is not let in; two waits on promises found in
   one answer, since such a wait does not step aside at all. The
   question is with the owner (above).
 - The verifier stays inside the stop of an install (157, "The
   verifier in the stop: answered"; the owner left the choice to the
   main session, 2026-12-27). Owed with it: a test that fails when the
   verifier moves out of the stop (a count of verifications made with
   the world stopped; no order can show it), and the stop's time kept
   as a margin line. The way out if an install's stop is ever read
   over a millisecond: verify outside against the class's version and
   compare the version inside the stop.
 - Remote messages and confined code (144), after calling C from apps
   unless the owner wants it sooner: the module try ran (147) and stage 0
   is built (148), task groups are (152), step R1 ran (153) and again
   with what it needed of task groups (154), and calls are kernel
   classes (168). Stage 1's
   brief owes, from the
   try: a faster form of a name than a Binding read at every use (dear,
   147); a rule on a method's literals that holds at every install, not
   only at the make; a class that has a module before its name in the
   tools, written back to the module's file.

 - Calling C, structures, the later parts, each a brief of its own
   (155; `docs/modules/ffi-structures.md`): a structure bound to C's
   memory (`newInC`, `refresh`); a fixed array as a field (the seam has
   it; its notation is a question for the owner then); the iPhone; a
   generated app. A worker keeps no spare objects between calls until a
   binding shows the 60 ns a call by pointer costs over one by value.
 - The no-reply of `session.open` on a target with a stop standing gets a
   forcing reading (136; lead: the first `critical:` on a new Mutex
   waited). It is not a resumed image's old requests (141); until 141
   the resume hook could run beside the host's `start` under the same
   Mutex, part in it not known.
 - The 14 warnings in test files (136).
 - A protocol server stopped and started again in one running app keeps
   its registration and numbers connections from 1: an old request could
   answer a new client (141; read, not tested). The `run:` check for a
   request forked and not yet started has no forcing test (141).
 - A project made before 2026-12-24 has no `KAJO_FOREIGN`, and over a new
   checkout its refusal names a setting it lacks (140). One made before
   2026-12-25 has no table: its Release app says the setting is off, also
   when it is `YES` (143). One made before part 4 of that day has no iOS
   lines, and its iOS Release app says the same (145).
 - Not tried in a Release app that calls C: the hardened runtime, an
   archived build, `<mainThread>`, `<errno>`, a framework's link request,
   a stripped binary (143). Not tried on a device: `<mainThread>`, a
   span, `<errno>`, an archived build, the App Store; the words of an iOS
   app with the setting off are tested on the Mac alone (145).
 - `new-check` takes 558 s of the 600 a short gate may take (145): the
   next thing added to it takes it out of the short tier, so it is split
   or moved first.
 - The Sample is left installed in the mini's simulator "iPhone 17", and
   about 1.4 GB of builds under `~/kajo-scratch/ffi/apps/part4/` (145):
   a build agent's removals were refused by its harness. The owner's to
   remove, or to say the word.
 - `foreign-iphone` passed its first weekly reading (2026-12-28, 298 s)
   and the script's device loop ran with a device. The iPad was
   "unavailable" that night. Its two rows ran by hand at noon the same
   day, the same product code, after the owner unlocked it:
   `matrix-ipad` 1032 s and `foreign-ipad` 315 s, its first run, both
   green (`~/kajo-scratch/weekly-ipad/2026-12-28/`). Neither has been
   in a weekly run of its own: a locked iPad reads "unavailable" or
   "connected (no DDI)" and the script passes it by (145).
 - 58d57155 and 2dfc07ea do not pass alone (`InvariantsTests`;
   `check-tier-test`, read): a bisect that lands on either reads a
   failure that is not its own (145).
 - `LiveClassTest>>testTheReleaseFlagRefusesClassChanges` returns at once
   in a development image and no gate runs it in a release image, so
   IMG-13 has no check (139; it passed once by hand). `LiveInstallTests`
   is to select it in the sealed image too.
 - The other ten rules with no check: the rows that say `none` in
   `docs/INVARIANTS.md` (139).
 - The lessons files are sorted by a script; merging duplicates, area by
   area, is not done (process 2).
 - `ios-check`, `arc-check` and `swift-test-load` are in no night: a break
   the fast gate does not give to one of them shows on Monday (137).

 - ThreadSanitizer does not see one thread's copy of a whole struct that
   holds references while another writes it (138). The publisher's state
   is closed; no other state was searched for the same shape.
 - Plain integers a host reads while a worker may write them:
   `youngWorkerCounters` in `ShellVM.collectorReport`, the allocation
   counters in `ShellVM.counters`, the workers' counters in
   `Headless.test`'s summary; `NativePublisher.thread` when one host
   thread reads while another closes the VM (138).

## Thin or unexplained

 - Three faults of the remote calls as they are, with one connection,
   that the readings of the line's model found (2027-01-02,
   `docs/models/remote-line.md`). None is mended. A Process that dies
   where it stands while it leads the wait of a group
   (`primTerminate`, a `terminate` cut off before its `ifCurtailed:`
   has run, a VM error in the wait) stays the leader of its
   `SharedSignal`: the other calls that wait in that group are not
   woken by their answers (shown by a run: the follower ends with
   `TimedOut`, with the leader alive it answers), and by reading who
   waits for the group does not find the dead call either. With one
   line for an object such a call would hold it for every client, so
   it is mended before part 5 or with it, with the task group's model
   beside it. `RemoteConnection>>start:`'s second look cancels a task
   and has nobody wait for it (by reading; only a hook between two
   sends could show it). The reader's Process takes a message in no
   exit block (`arrive:`, `cancel:`): latent, since nobody is given
   that Process.
 - The remote calls' clock under a slow build (168, found by 169;
   171). A connection's limit is counted in turns of its clock, and a
   turn (`RemoteConnection>>sweep`) walks every standing call inside
   the connection's lock. With 3000 calls standing, under the sanitizer
   on the interpreter, a turn of 250 ms took 1.0 to 1.6 s (by the count
   of turns; whether it holds the lock or waits for it that long is
   not read), so a limit of 300 s of the clock lasted 1907 and 2017 s,
   and `RemoteTest>>testAnErrorGoesDownALongChain` ended at it. The
   test asks for an hour now (171) and ends by itself there, alone and
   quiet: 520000 ms of its clock, 2182 s. It stays with the weekly run
   under the sanitizer for its length; the weekly of 2027-01-04 is its
   first whole run there. Not decided: what a turn should cost with
   many calls standing (a turn that looks only when a limit can have
   been reached is the lead), and whether a limit should stretch with
   a slow turn. The two failures after it in the day's gate of
   2027-01-01 (`testAnObjectOfThisImage`,
   `testCancelsAnywhereLeaveNothing`, each at a wait for the collector)
   were read as what 3000 cancelled calls left in the image, and were
   not forced.
 - The kernel tests in the loaded sanitizer gate (169's reading of kept
   runs): their summed time by day is about four times the night's
   (7537 to 9075 s on seven runs of 12-27 to 12-29, 18318 and 19256 s
   with 498 tests; 1984 to 2498 s at night, 9784 s with 498), not
   explained. `testAConnectionEndsWithALongLine` takes 3129 to 5034 s
   there and the long chain took 3147 to 4188 s; neither is in
   `KernelTestParts.measuredSeconds`, so the parts are balanced as if
   each took 0.32 s. `startOverBound.end` read 0.640 s of 0.500 under
   the loaded sanitizer in the night of 2027-01-01 (1.01 the night
   before).
 - A worker's epoch word (169): a long byte primitive moves it between
   chunks only while the flag word is set (`byteWorkPoll`); what a
   budget check alone does (outside signals inside a main turn, the
   JIT's ticks and its cache flush after a publication) a worker with
   only short slices reaches late, and what the late flush costs is
   not measured; the tests' fixed arm passes with the fault in one
   order, which needs another worker out of the VM for 17 s or more;
   one cost row read 1.021 against 1.02 once and 1.012 at five runs;
   the epoch wait does not say whom it waits for. Three held seeds of
   the seeded gate moved with it.
 - A cancel of a task that runs (169): the ask is read at the worker's
   next budget check, up to `pollEvery` polls later, and at a return
   from C; a task that ends meanwhile ends with its value. A kernel
   test asserted "cancelled" there and was red once under the loaded
   sanitizer (6 of 30 runs alone, 2 of 30 on the commit before 169);
   its assert is narrower now. Whether an ask should make the next
   poll the budget check was not asked. A gate's log does not say
   which assert of a kernel test failed.
 - Two tests were red by chance for nights without a red night (169):
   the cancel in a C call (one run in five alone under the loaded
   sanitizer) and the planted `kept` word (three runs in a hundred
   beside a load). What other tests fail at such rates is not known;
   no gate runs a test more than once.
 - The watcher's window test (167): that its one red came by the way
   found is inferred from the line the forced run repeats; a
   collector's stop inside the window would still make its hook's wait
   run out; how often a round is void under load is not measured (the
   margin `foreign.followup.window.rounds.<arm>` reads it, four void
   rounds fail; one round of four in both arms in the night of
   2026-12-31). The tests' `until` reads its condition twice;
   `kt_pipe_open` does not reset the count of readers.
 - One order is outside PLAT-5 (166): a thread whose other slots'
   destructors ask for its port as it ends is given another, and one
   given in the system's last round keeps its entry. No key of Kajo's
   has such a destructor; a user's C library that calls back into Kajo
   from one is not excluded. `fromPort` makes a `pthread_t` from an
   entry, which may be another thread's if the thread ends between the
   look and the use; its one caller does nothing with it on Linux.
 - The native kernel's size ceiling (168): `native-cc` reads 5 033 572
   text bytes against 5 126 895 (the reading of cc1ccd55 and 2
   percent). Calls as kernel classes took it up 11.9 percent, much of
   it tests; whether test classes belong in what the ceiling measures
   was not asked. In the review's rounds the text grew more than the
   source: the product's subset took in 35 and 16 more methods.
 - Calls as kernel classes (168; the record's first section has the
   whole list): the cost was not read after the review's four rounds;
   two ordinary shapes stand still until the limit (an argument whose
   maker calls the receiver back, a served method that waits through
   a group or a task it spawned); a Process that dies where it stands
   stops a connection whose lock it holds, and a group's waiters when
   it leads their wait (`Mutex`, `SharedSignal`, older); a promise
   inside an answer that nobody settles keeps an entry on each side
   for the connection's life; `Promise>>tellOver:from:` nests for a
   user's own `whenOver:` blocks; 20 000 pipelined calls take 9 s (a
   Dictionary with consecutive keys, by reading); the debugger does
   not stop in a called method; one test has a clock of 30 s
   (`testACallPassedOnEndsWhenItsDeadPasserIsFound`); `#local` is
   accepted from any side, which must go before a wire; after a whole
   run through a serving target one stop is left ("TranscriptTestProbe
   cannot print itself", an older test's by its name).
 - An image build is not the same bytes every time (164): a few words
   differ at three places in some builds of one source, and two
   `linux` runs of one commit printed two image hashes. What the
   words are was not read. `docs/lessons/kernel-and-image.md` says
   the Mac's two images were equal.
 - The two scanners word two refusals differently (164): an unexpected
   character and a radix out of range are named by the bootstrap and
   not by the kernel's. IMG-19 says the exception.
 - The start-over bound (163). Full collections with four workers
   have two states 3 percent apart, the same instructions and more
   cycles inside the stops, and a build is in one of them (the start
   fast, the end slow, the commits between slow and fast): what
   chooses was not found, and four builds are kept to read it.
   A structure answered by C runs 156 instructions more a call, not
   broken down. The two rounds are by reading for the primitives no
   test names (tested: 3, 129, 154, 160, a structure's call). No
   number bounds the rounds another Process's changes cause, nor
   SAFE-23's, and between rounds a Process is neither preempted nor
   terminated (the brief says what that would take). Since when
   `clean-build` counted 0 past coloured warnings is not known; 18
   warnings stand in `Tests/`, which it does not compile. Four of the
   five scripts that now fail on a log they cannot read have no test
   of that (the devices', the dmg's, the new app's, Linux's), and the
   first three were not run. Older than the module and open: a read-only
   instance made ahead loses C's values with no error; elements made
   ahead are answered by the walks before they are filled. Why
   `smallAddresses` passed inside the gate and failed alone in a debug
   build was not read. A hold of decision 159's suite read 113 s of
   120 under the loaded sanitizer (64.9 the night before) and has 600
   there now: why it grew was not read.
 - A primitive that starts over (159). The rounds have a number since
   163. The order the second review found (a check that meets a
   change with an earlier round's offer in place: two exchanges at
   exact places in 130 or 131) was not made; its test is on
   `startOverAfterPoll` itself. An address class that lost a slot
   answers nil with no error (15,918 of 20,000 calls in its test). The
   symbol table's broken variant read 0 lookups of 51,150 once in the
   plain test gate, with a 20 ms pause in place of the hold it has
   now: explained by reading, the 0 never made again. The interpreted
   `basicNew` and `shallowCopy` cost about 1% (bound 2%), not followed
   up. The test of 130 and 131 in their check adds 29 s to a debug
   run.
 - The polled reads (160). 134 takes a small needle exchanged for
   another of the same class, count and hash for the same one (a hash
   in place of a copy of up to 32,760 bytes; SAFE-23 says it). A call
   that starts over again and again because another Process keeps
   exchanging its object is neither preempted nor ended until it
   answers (SAFE-20; decision 159's copies too). Nothing of its cost
   was measured: the compiled ways of an unchanged object have no
   instruction more, and a long search hashes a needle that is not
   large once. By reading only: that 38, 96, 127, 130 and 131 never
   read an object that is not large on both sides of a poll.
 - Read in the code beside the fix of what a worker keeps across a
   stop, none shown by a run (156;
   `docs/modules/kept-across-stops.md`, "The sweep"):
   a finalization's signal has no root of its own
   (`Nursery/Finalization.swift`). The uses of an `ExternalBytes`'
   memory are keyed by the oop of a cell another Process can make
   garbage during the call (`Foreign/ForeignCall.swift`). `growBucket`
   compares a bucket by oop after an allocation that can wait
   (`ObjectModel/Strings.swift`); SAFE-18 as worded does not hold
   there until it is settled.
 - Seen beside the size read before an allocation (part 1 of
   `docs/modules/size-read-before-allocation.md`, none followed). No
   check compares an instance's count with
   its class, neither the heap verifier nor the loader: an image with
   a wrong one saves and loads. After ExternalAddress gained a
   variable, 18 580 of a test's 20 000 C calls were refused (the VM
   reads ExternalBytes' slots by number): not explained. A test VM
   whose heap has no region for nurseries runs the stop-the-world
   young mode and says nothing (`YoungShared.install`).
 - Beside the checks a primitive makes in its own stop (157): a call
   of 97, 98, 143, 167, 168 or 8 that is refused stops the world now,
   not measured beside a program refused often. A redefinition in a
   full heap keeps earlier versions nothing else names until it ends
   and can answer "the heap is full"; a refused attempt leaves its
   stubs until a collection. A worker's `kept` word or result register
   naming a method refuses the redefinition (nothing in the product
   puts one there). `Worker.primitiveMethod` naming a method the
   change removes is read, not shown. 143 makes a method for a removed
   class, for a debugger by the builder's reading; not tested. The
   review's four tests ran against the first build, not the starting
   commit.
 - What a worker keeps is one word in the model and two in the code
   (156). That the second adds no interleaving is argued in
   `docs/models/young-collection.md`, not checked.
 - The kernel image's broken variant of that fix is not a kept test: a
   `ShellVM` has no option for the switch. Made by hand, 3 runs of 3
   (156).
 - A Process that dies of a VM error prints no line: the VM keeps the
   error for its host and counts it. A task of an independent group that
   dies so, with nobody waiting, is silent, and `wait` and `value` cannot
   name the cause. A line from the VM is wanted (152); it is a change to
   the core.
 - `UIEventLoop after:do:` answers nil and does nothing in a release
   app: only a development host has timer events (152, found while
   building `soon:`).
 - `GroupTask>>runTask` and `TaskGroup>>evaluate:` are marked as handler
   frames so that a walk finds them, and keep `on:do:`'s places for
   their temporaries by two unused names (152). A change to `on:do:`'s
   frame must change them.
 - `mac-shell-tests` loses the name of a test that fails in its first
   run: the later run overwrites the record (152).
 - A call inside one image costs 27.1 microseconds with one worker
   against a bound of 20 written first, and 38.6 with eight against 100
   (162; 30 and 42 in 154, 41 and 70 in 153). No part is large: 586
   sends are left and the lookup cache no longer misses. The bound is
   no condition for the wire (the owner, 2026-12-29); read again when
   the call's classes are kernel classes.
 - The lookup step (162). A plain send reads 6 percent slower in the
   plain release build (20.5 to 21.8 nanoseconds) and 1.0001 of the
   start in the aligned ones; the place of `interpret` in a line of 64
   bytes moved, which no arm that moves it has shown to be the reason. The products are plain
   builds. A third of the misses of the kernel's tests come from
   emptying the cache after every stop, which only some stops need;
   an install empties the installing worker's caches twice.
 - An exit test's child under the thread sanitizer ends with SIGABRT
   before the test's body (162). `aDebugBuildTrapsOnAnEntryLeft` is off
   there; `aFailureStopsTheVMUnderTrap` expects only a failure and
   passes there whatever the VM does. Which other exit tests do is not
   read.
 - `--jit hot` lowers one method in a launch of 2000 calls, so its arm
   read the interpreter twice (153, 154). Why the call's methods do not
   get hot is not looked into.
 - Three kernel tests take about 455 of the 690 seconds of kernel tests
   in `swift-test`, and the whole-kernel run runs every kernel test
   once more (154). Whether one of the two can leave them out is not
   read.
 - An Ephemeron cannot be given up: after a `release` it stays
   registered until a collection (153).
 - Three rules of the task group (no ask between register and start,
   the mark before the ask, one cancel's asks whole) are held by the
   model and an exit block, with no kernel test that forces the order
   (152).
 - `terminate` of a Process stopped in the debugger leaves its stop in
   `Debugger stops`; at 32 no error stops any more (149). Not fixed.
 - A release image's line for an unhandled `MessageNotUnderstood` does
   not name the message (149).
 - A fork and its end cost about 10 microseconds with eight workers and
   0.4 with one (149). Not looked into.
 - A class whose class-side `initialize` signals an error fails the
   image build with "stackOverflow #new: ... in WriteStream>>setOn:" and
   not with the error's own text, after about 70 s in a debug build (seen
   beside stage 0, `docs/modules/kernel-primitives.md`, 148). Not looked
   into.

 - A saved image grows by about 90 KB for each making of a module whose
   objects are 6.2 KB, and the first making's count of objects is
   negative (147; the module try). Not looked into.

 - A scalar argument of a C call costs about 11 ns (two cost 63.8 ns,
   four 86.7), and a small primitive's send costs 17.0 ns under the hot
   JIT against 12.8 interpreted (146; seen beside the structures
   experiment, not looked into).
 - A plain result beside a structure (a 64-bit integer, a float, a
   string, an address) is made after C: with no room left the Process
   ends after C was called, as for every plain call (155).
 - A removed structure's class stays held by the table's entry of a
   binding resolved with it until a binding is resolved again (155).
 - A file that changes only a field's type, of a structure class with no
   method: the layout followed five times of five in a probe, but
   `ClassBuilder redefine:` returns early when no shape, pool or method
   changes, and why it is not taken there was not found by reading. No
   test has the case (155).
 - A Process terminated in the middle of a redefinition's records is
   not tested (155).
 - The slow way of an allocation (`Machine.allocateBytes`,
   `allocateSlow`, `allocateOld`) is compiled in another shape since a
   structure call is the first to make a byte object with something to
   keep (155). No reading of it but the cost rule's rows.

A wrong answer, seen once; a cause forced, not seen by nature:

 - `randomProgramsAgreeWithTheirModel(exhaustedReserveOffload)`,
   interpreted, seed 489, in the soak of dfdf3359: the root added nil
   (141). A cause is found in the test's heap (142): 2k + 5 blocks could
   hold no run of two for the last of five or six tasks, the task's
   `new:` failed, it ended before its store. Forced with a yield in each
   task, 4 of 1826 runs; 0 hits in 53 whole soaks at the old size. The
   heap is 3k + 2 now. That the soak's own hit was this one is inferred:
   its output printed no task's error. A second hit with a task that
   ended with no error would be another fault.

A wrong library, not found out:

 - A binding that names one library and a function another linked
   library holds builds, and the Release app calls the other library's
   function (143). The table says a function exists, not whose it is.

Tests that can fail a gate with no fault in the change:

 - `basicNewSizeBesideARedefinition` (`addC:`, offload; decision 159's)
   made the plain test gate red once beside the polled reads (160): two
   waits of 120 s ran out. Its hook held a worker at an allocation
   without answering an open young collection; repaired, and the order
   made (120 s before, 0.03 s after). That the gate's red was this
   order is inferred, not recorded by that run.
 - The three tests that made the night of 2026-12-29 red in
   `tsan-load` (159) are repaired and were run under the sanitizer
   with the gate's load beside them, alone. The whole gate has not run
   on them: the night of 2026-12-30 is the first. The bundle grows
   with every module (811 tests in the VM shard, 790 two nights
   before), and each of the three had held for nights before it lost
   to the load: a test that leans on a clock or on a count the
   scheduler decides is found this way, one night at a time.
 - `tsan-load` took 10161 s of its 10800 s in the weekly run of
   2026-12-28 (0.94), 8242 s in the night of 2026-12-29 (159), 9920 s
   on the afternoon of 2026-12-28 (158), 9685, 9548 and
   9769 s in three
   daytime runs on 2026-12-27 (156, 157), 7794 s the night before and
   5996 s the night before that. The compiler shard is the long one
   (8812 s). `InstallInTheStopTests` builds its image for every test
   (its longest wait there 58.7 s of 120): one image for the suite is
   a small change to the test alone, not made. Past the
   9000 s at which it was to be read again, and not read: the weekly
   run of 2026-12-28 is next. A red there on its seconds alone is the
   bound's, not a change's; what moves to the weekly run or what the
   bound becomes is decided before anything is added to the gate.
 - `ForeignStructureChangeTests.aClassRemovedAndDefinedAgain`, once, in
   a run of every foreign suite under the thread sanitizer (155): the
   removal of the two classes did not answer 0 and the test did not
   print what it got. It prints it since 43f04fb2. It has not
   failed since: ten runs, two of them the main session's whole runs of
   every foreign suite under the address and the thread sanitizer.
 - `ForeignAwayFollowupTests.withTheSparesUsedUpTheWatcherSleeps` and
   `ForeignFastWayTests.aReadingOfACallIsOfOneCall`, each in its broken
   case, answered as the fixed rule would, once, in one `tsan-load`
   (143). Under twelve loops and the sanitizer 20 of 20 passed on that
   code and on the code before it; the gate once more passed. Leads, not
   shown: the first counts over a second of the clock; the second pins
   its reader's worker and not the worker that writes the next record.
   The second did it again on 2026-12-28, in `tsan-load` beside the
   watcher's count (158): `kt_hold` read where `kt_count` is wanted,
   no sanitizer report. Its lead was tried under a rule written first
   and is not shown (the Process stayed on its worker in 40 runs of
   40; `~/kajo-scratch/watcher-count/thin-reading/`). Twice in the
   loaded gate and never elsewhere: a third time it gets a brief of
   its own.

 - `ForeignAwayTests.twoProcessesMeetInC`, the case of 8 workers and 8
   readers under the start's rule (a broken variant), hung once in the
   fast gate's `swift-test` (142): 0 percent CPU for twenty minutes,
   after its "started" line and before the line its bounded wait for
   the readers prints. Which wait is not known. Alone it passed 20 of 20; in the
   whole bundle it is not counted. Since 143 it prints a line before
   each entry into the VM, so a second hang names its wait.
   A second time on 2026-12-26 in the same gate (151): its last line
   was "entering: the coordinator's spawn", and the same shape without
   the start's rule had just passed.
 - `ForeignFastWayTests.aCallThatGoesAwayUnderAStopperWakesIt`, the
   broken case, in the fast gate's `swift-test` on 2026-12-26 (153): its
   wait for the worker to be held in C never came, and the case took
   850 seconds where its waits are bounded by 120. Alone 20 of 20. Not
   explained by reading (154): two waits lie before C and neither is
   held long; about 119 of the seconds are not accounted for. Since 154
   a wait of that suite that runs out prints where each party stood,
   and lets C go.
 - Three of four runs of `swift-test` failed on 2026-12-26, each on
   another test that the change did not reach (151, 153). The task
   group's tests are not the load (2.5 of 690 seconds, 154). One run
   since, green (154).
 - `DevelopmentAnswersTests`: `session.open` gets no reply on a target
   with a stop standing, under the loaded sanitizer (102, 114, 136).
 - `ForeignAwayTests.aStopDuringAHeldCallReturnsAtOnce` in
   `swift-test-load`: the hold never seen (128, 129). Once more in the
   fast gate's plain `swift-test` on 2027-01-01 (169), the final mark
   under the start's rule: the wait for C to hold the call ran its
   120 s out where it takes 0.02 s in every kept run, and no kept run
   reads between. The Process then reached C: the failure line's own
   reads are a stop, which under the start's rule waits for the call,
   and the call left by its bound of 600 s (the case took 720 s). With
   the three entries above, four waits for a worker to be held in C
   that never came, each in a case under the start's rule and each in
   a whole bundle. Not explained. A lead: a wait of that suite that
   passes half its bound runs `sample` on its own process once, so the
   next one says where each thread stood.
 - `protocol.describe` under the loaded sanitizer got no reply within
   60 s three times, the request's Process running with no frames:
   `TypeCheckerTests.aTargetWithoutTheCheckerRefusesTheRequest` in 133
   and in 1 of 2 runs on 2026-12-25 (148),
   `DevProtocolTests.noSessionWithoutTheToken` on 2026-12-27 (156).
   Since 156 the request has 300 s there and prints its time: 15 to
   40 s in the one run since. A fourth no-reply is a hang.
 - `protocol.process.frames.steps` took 46.7 of its 60 s in that run
   (156) and 48.4 on 2026-12-28 (158): the next thin one of the
   protocol's requests.
 - `ForeignSliceTests.twoLoopersGiveWayToTheHelper` failed the weekly
   run's plain `tsan` on 2026-12-28 and was the product's fault,
   fixed (158): alone under the plain sanitizer ten of ten with 0 slow
   rounds. The whole plain `tsan` gate has not run on the fix; the
   weekly run of 2027-01-04 is its first.
 - A runner the watcher gives may find no slot (158, read and not
   shown). The act signals an idle runner or starts a spare and ends
   the count; the runner takes a slot only while the looper is in C.
   With a looper that hashes 512 KB after each call the longest round
   is still 152 ms (1121 before), with 39 to 46 acts for 24 rounds;
   in one debug run with calls of some nanoseconds a given runner
   waited through 110 805 calls. FFI-22 and the model's claim 2 hold
   that the watcher acts, no more. Not measured in an app; a way for
   the given runner to be let in at the looper's next return is not
   designed.
 - The watcher's count (158): no test makes an early runner in the
   product (the model does), and none tells a count that ends at a
   sleep with no work from one that never ends at a sleep.
 - `fragmentationIsToldFromAFullHeap` under the sanitizer rests on one
   fallback (77).
 - The relocation kernel tests in the weekly run's layout: fixed by a
   forcing run (129). The weekly run of 2026-12-28 passed every kernel
   gate; not read test by test.
 - `MarkerThreadTests.markingCompletesPromptlyAfterIdling`: a 3 s clock
   (123). A main turn's overrun bound failed once in fifteen loaded runs
   (54).
 - The Linux sanitizer pieces die in the sanitizer's own check (63); a
   glibc heap abort in the Linux random shard, once (122).

 - A stop still waits for a blocking region (170): a host's call that
   lasts holds up a full collection, the marker's pauses, a save and
   every other stop, and every worker behind one. Going away for the
   users of a region (each rooting what its frame names) would end it;
   not briefed. How often a long host call meets a stop is not measured.
 - That no user of a blocking region holds an address into a body, or
   uses an oop after it that no root named, is by reading (170): one of
   five was read wrong twice. `holdsBody:` asks the first half of each
   new user; nothing asks the second, and the model does not see an oop
   held where no scan reaches. In `foreignResolve` a debug build's
   no-stop scope holds part of it.
 - A host that comes back into the VM on the same worker from inside
   its call (170; older; `ShellCallbacks` forbids it and nothing stops
   it): a stop asked for meanwhile never ends (the worker is counted
   twice in `active` and parks once; shown by a run), rounds scan a
   stack that runs, the stack is not scanned afterwards until the next
   `enterVM`, the outer Process's registers are overwritten. A
   toolkit's modal loop that turned the main worker would do it. The
   lead: `enterVM` or `runMainTurn` stops for a worker already inside.
 - Places that block with no region (170; read, not run; older): the
   kernel's event primitive (140) where the host's sink writes standard
   output or standard error (a generated app, `kajo run`, `kajo test`
   under a lock), 161, 148 and the file read beside it; the host's
   `wakeMain` and `release` callbacks only queue today. While one
   blocks, its worker acknowledges no round.
 - `ForeignParallelTests.theWatcherCountsNoCallSeenTwiceInAStop` is red
   in the release bundle by day (170): the watcher took no look in a
   stop in about 3100 stops, on dc82c5f8 2 of 2 and on 58b7f830 2 of 2
   the same afternoon, and in a release build run alone. The nights
   pass it, in more stops night by night (59 on 2026-12-26, 276 on
   2027-01-01, 249 on 2027-01-02; the bound is about 3100). Its order is by chance: a stop
   must come while a worker is in a call of a few nanoseconds and the
   watcher is awake. The lead: hold a call in C when the stop is asked
   for. Why a day's run reads twenty times fewer looks is not known (a
   day's gate is a child of the desktop app's session, the night's of
   launchd; not looked into), and the same may lie under the loaded
   sanitizer gate's longer day.
 - `CloseWaitTests.aCloseWithAProcessForkingMainAffineProcessesReturns`
   failed once in the loaded sanitizer gate by day (2027-01-01, on
   3b7a6336): its wait for more than 5 Processes alive ran out of 150 s
   with the forker alone alive; the close after it took 0.5 s. Alone
   under the sanitizer the wait takes 0.4 s, the same on 58b7f830
   (170), and the whole test 42 s, 41 of them opening the shell. In the
   gate the test is 25 to 50 times its time alone at night and 58 times
   by day; the wait was about 375 times. Not explained: something kept
   the forker from getting 6 ahead of the turns for 150 s. Six nights
   before and the night after passed it. The wait prints no margin, so
   how near it comes each night is not seen. The lead: a margin on the
   wait, and when it runs out, where the forker stood (its state, its
   worker, a collection in progress), as 44cbfa84 did for the fast
   way's waits.
 - The cost of a region (170): on 150 and 164 the head runs 26
   instructions a call fewer than the base where the region itself
   costs 41 more on 29; not explained. The rule's check by the host's
   count was not met for the two rows of 164 (the bench's callback
   counted nothing).

Numbers with no cause:

 - `protocol.describe` takes 15 to 40 s under the loaded sanitizer and
   0.17 s in a debug build with no load (156). Not looked into.
 - One margin line does not parse: `foreign.mainThread.terminate.ended`
   prints a ceiling of 0 against a bound of 0 (seen in both `tsan-load`
   runs of 156).
 - `tsan-load` takes 7071 to 7131 s since macOS 27.3.1 (6462 before)
   (135, 136).
 - Where the main loop lies moves the interpreter 1 to 3 percent; nothing
   pins it (105, 106). `st-closures` follows the layout (115, 136).
 - Beside frequent stops a Process that shares the workers with busy C
   callers runs slower the lock-free way (126). A plain C call under the
   hot JIT is 0.6 ns dearer (128).
 - Beside more than eight looping C callers, ready work waits (134).
 - The hot JIT's footprint beside the storm is about 100 MB larger (113).
   Every eighth launch of the Kajo app is late (109).
 - The kernel image differs from build to build, on the Mac (136) and on
   Linux (63).
 - The Linux build's 55 warning lines (63, 136).
 - `stall.idle.rings` read 548 of 600 s in the first night's loaded
   sanitizer; at most 440 in the kept tables since 2026-12-15 (137).
 - Each sanitizer run leaves one crash report of a test helper that aborts
   while the sanitizer starts (`tsan.module_ctor`), and the gate reads
   rc 0; eleven since 2026-12-17 (137). Not looked at.

## Not verified, said once

The two mends of the remote calls' line (173: a call the innermost
waits for comes in beside one that returns; 174: the call that is
waited for itself comes in) and the model of the line: the fast gate
by day (2027-01-02), no night, no sanitizer, no seeded build, no weekly
run. The model's page speaks of the kernel by reading but where it
names a run.
A host's spawn takes no stop (172): the hang it answers was seen once (a
fast gate by day, 2027-01-02, on a9aa4918) and is not reproduced as it
happened; the cause is read from the gate's sample of the process it
left and shown by the new test's broken case. No night, no sanitizer and
no weekly run has run the fix.
The long chain's own limit (171): the fast gate ran it, the
sanitizer's build the one test alone, and one green night
(2027-01-02) with the test left out of the tier as before; no weekly
run, which is the first to run the test itself beside a load.
A blocking region lets the epoch pass (170): one green night has run it
(2027-01-02, on 3b7a6336, every gate); by day the loaded sanitizer gate
was red once on a close's test (above, thin) and `test-release` on the
watcher's test, on the commit before too. No weekly run, no plain
`tsan`, no device. The library's slow opening is tested with the Mac's
loader alone.
A slice's start moves the epoch word (169): one green night has run it (2027-01-01, on 4eb96856, every gate, the loaded sanitizer, the seeded gate and Linux with the VM's tests in it); no weekly run, no plain `tsan`, no device. The sanitizer gate of the night of 2027-01-02 is the first since the long chain's remote test left a tier's (aa159e01): green, 497 kernel tests run and 4 left out.
No dmg signed with the Developer ID or notarized since the lowering and
the compiler went into the products. Calling C on the iPhone is five
launches of one small app on the iPhone 13 Pro and none on the iPad
(145). What the App Store makes of libffi in an app is not known. The
weekly run with Swift 6.4.4 is first on 2026-12-28. One night started by
launchd, green (2026-12-25); the weekly run has not run whole since its
functions moved to `scripts/gates-lib.sh` (137).
With the two frameworks that call C in the prebuilt Kajo, no dmg was
made; a `YES` app was not run under the hardened runtime or closed while
a call was in C (140).
Three cells of `docs/STATUS.md` are `unknown`: `onMainDo:` on Linux, the
type checker on iOS and on Linux (139). No night or weekly run has run
`InvariantsTests`.
No night has run with decision 138's fix; no device and no Linux VM test
has run it.
Structures for calling C (155) ran on the Mac alone: no device, no
generated app, and on Linux the kernel's tests and not the Swift suites.
The new fuzz seed has not been through the fuzzer.
The arrow (164), NAT-15's message (165), the port table (166), the
watcher's window test as changed and the frame-pin tests' wait (167)
and calls as kernel classes (168): one green night has run them
(2026-12-31, on ebffab47, every gate, the loaded sanitizer, the seeded
build and `linux` among them); no weekly run, no plain `tsan`, no
device. No sanitizer runs the Linux side of 165 and 166 (the table's
logic is the Mac's too, and `tsan-load` runs its tests). The cost of a
call was not read on the final commit of 168.
The start-over bound (163), the lookup step (162), the polled reads
(160), the watcher's count kept across its sleep (158) and a primitive
that starts over (159) with its repaired tests: one green night has
run them (2026-12-30, on 53baaa10, every gate), no weekly run, no
plain `tsan`, no device.
A primitive's checks in its own stop (157) and what a worker keeps
across a stop (156): the weekly run of 2026-12-28 ran them, green in
every gate but plain `tsan` (another test), `test-release` whole and
the weekly's `linux` included. The iPhone's rows passed, and the
iPad's by hand the same day; they launch apps and do not make these
orders.
No resumed image was served from an app or on a device with decision
141's rule; no image of the new kernel was tried in an older VM.
