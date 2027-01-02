# Lessons: gates, scripts, tiers, toolchains

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - A plain release build strips every internal function nothing public
   calls, so a disassembly check of internal hot paths needs
   `-enable-testing` and a separate scratch path (`just arc-check`).
 - `just arc-check` depends on the toolchain: swift.org 6.4.2 hoists the
   jump table's address into a register (named by a section label) and
   inlined a Swift array append into `runRound`, so module 7's own commit
   failed the check on the toolchain the mini uses while passing Xcode's.
   The script reads both forms now and the append is out of line. Run the
   gates on the toolchain first on PATH and say which one in the doc.
 - A gate that counts warnings hides errors: `just ios-check` lacked
   `-package-name`, every file failed to typecheck, and a check that grepped
   for warnings read it as clean. A gate reads the exit status and the
   error count first.
 - A gate that finishes ten times faster than it used to has changed; find
   out what it skipped before counting it. 8e's clean build took 10 s from
   an empty scratch path (a toolchain compilation cache), so the full
   strict-memory-safety typecheck of `just ios-check` carried the
   0-warnings check that run.
 - A script that talks to a relaunched process re-reads its address
   each time. The round trip's fallback kept the first launch's port,
   the rebuilt app listened on a new one, and `starts_with_change=0`
   was the script connecting to nothing; a step that gets no answer is
   a `FAILED` line, never a measured zero.
 - A whole-tree review by readers with one area each finds what the
   gates cannot: 42 findings in code every gate had passed, the worst a
   primitive that undid the verifier's guarantee. Each reviewer was told
   to read for the invariant its neighbours keep and to name the path;
   the fixes' tests were then run on the starting commit, and the ones
   that passed there were said to pass.
 - A changed gate script is run once on its own before the gate run.
   `device-rows.sh` assigned to `status`, which zsh keeps read-only, and
   died in the fourth hour of a `just check`; the script's own test had
   not run the changed lines. The same for a variable's name in any
   script a gate sources: `status`, `path` and `argv` are zsh's.
 - The toolchains differ on which Darwin calls are unsafe
   (`pthread_from_mach_thread_np`: Xcode's and the iOS SDK yes, swift.org
   6.4.2's macOS overlay no), the third gate run lost to this. A line
   that adds a Darwin call under strict memory safety is typechecked
   with `just ios-check` and `just apps` before the long run, and is
   written so that the `unsafe` is needed in each (another unsafe
   operand in the same expression).
 - The toolchain first on PATH is every compiler the gates call, not only
   `swift`. Homebrew's LLVM ahead of swiftly's made the native gates
   compile with one clang and fail at link; a gate run records its PATH
   (`env.txt`) and a script that calls `clang` says which one it found.
 - A lesson about a scratch tool is checked against the gate it copied.
   Decision 61 said a check that looks names up says which it did not
   find; `just arc-check` itself asks for `storeRefused` with 8 arguments
   (it has 9), `copySlots` and two more, finds none and prints nothing.
   (Decision 65: five names, not four; the gate now names each and fails.)
 - A finding about a gate is checked against the gate's own output. The
   hand-back said `just arc-check` never finds `nonLocalReturn`; the
   gate's output of the same run lists it with 262 instructions. The six
   names were what a second tool could not pair.
 - A gate's failure path has a way to be run without an edit of the gate.
   `KAJO_ARC_PLANT` adds one wanted name for a run; the planted run (exit
   2, the name printed) is the evidence that a stale name fails, which a
   clean run cannot give.
 - A change to a gate's own script does not owe that gate unless the tier
   tool says so. `scripts/check-hot-path-arc.sh` is under no core
   directory, its change named the Swift tier, and the Swift tier has no
   `arc-check`; the gate was run by hand. When a gate script changes, read
   the dry run's list for the gate itself before the tier starts.
   (Decision 67: the tier tool says so now, with a row for every script.)
 - A tier's commit is the one its log names. The walk's tier ran on the
   doc commit that followed the final code commit; that the code was the
   same was read from the diff of the two commits (one doc file), not from
   the sentence that said so. The tier runs first, then its result goes
   into the doc.
 - A fix is run in the gate that failed, whatever tier its files owe. Two
   test files owe the Swift tier, which has no `test-release`; the symbol
   test had failed there, among 513 tests in one process. The rule's
   addendum named that gate and the Linux VM tests by hand, after the tier
   and before the push.
 - In zsh `$name:st-x` is the variable with a modifier, not the variable
   and a colon. A gate script's first run died on "bad substitution";
   brace every variable that a colon follows.
 - `script` takes its standard input from whatever the caller has. A gate
   that runs `swift test` under `script`, started by hand from an agent's
   shell, failed at once on a socket; by hand it gets `</dev/null`.
 - The order of a gate's own lines can show a cause that counts cannot.
   A test that read zeros 1 time in the tier and 0 of 4 times by hand had
   another test's start two lines above its zeros; the two shared three
   tallies under one key. Decision 58 had the same lesson; a test added
   by a later module reused the helper and its globals. A helper that is
   reused takes its tallies as an argument.
 - A default that may fall back has a gate that fails on the fallback.
   `kajo test` runs interpreted, with a line, when it cannot compile,
   so every test passes either way; `jit-default` asserts both
   summaries say `engine=jit-hot`. Without it a missing library would
   turn the default off and no gate would say so.
 - A binary that finds a library by its own place is tested from every
   place the gates build it. The engine tests passed from `.build` and
   five failed from a sanitizer scratch path outside it, where `kajo`
   found no lowering and fell back as designed.
 - A check's scripts are kept and run again on the fix, the first run's
   outputs and binary put aside first. The same three scripts, unchanged,
   read the follow-up in two minutes, and the rule's addendum had said
   beforehand which rows had to change and which had to stay.
 - Every new `unsafe` expression is typechecked by `just ios-check` and
   `just apps` before a tier, Darwin call or not: seven markers that
   PATH's toolchain accepts and Xcode's asks for cost the first tier two
   gates.
 - A gate that got faster is explained from its own file before "why is
   not established" is written: the compile lines and the tests' own
   time said two of three were warm builds.
 - The system's tools can change under a tier. Xcode updated itself at
   02:38 (27.2 to 27.3) between two gates of one run, and the device gate
   failed three hours later on components the new Xcode had not yet
   installed, while the gates that build for the Mac passed on it. A gate
   that calls `xcodebuild` or `devicectl` is read for the tool's version
   before its failure is read as the code's, and the kept record of a
   run's tools is written at its start and at its end.
 - A block that decides a default is run on code every gate's compiler
   has seen. Part 3's rule ran, the defaults were flipped, and then `just
   ios-check` (Xcode's compiler) asked for two `unsafe` markers PATH's
   toolchain had passed: a code change after the block, so the block ran
   again and named another default. The typechecks of every toolchain
   (`just ios-check`, `just apps`) come before a rule's block, as they
   come before a tier.
 - A long gate run is started detached from the session that asked for it
   (a session of its own, its standard input `/dev/null`, its pid in a
   file). A build agent's login expired and the tier it had started as a
   child died with it, 59 minutes in; started detached, the next two ran
   to their ends.
 - Xcode's optimizing build of the frameworks is a compiler no other gate
   runs: `new-check` failed on a warning ("will never be executed") in a
   by-hand counter that PATH's toolchain, `just ios-check` and `just apps`
   all passed. A part that adds Swift to `KajoVM` runs `just new-check` by
   hand before its tier, as it runs the other two before its rule.
 - A script a verifier hands to a builder writes every file under the
   run's tag. The main session's `run.sh` tagged its run outputs and not
   its images and build logs, and the agent's runs replaced the first
   pass's.
 - A weekly run and a tier are two loads. The weekly's LaunchAgent is
   `ProcessType Interactive`, so its test threads run at priority 37,
   above the twelve loops; a session's run at 31, level with them (the
   stall lines' `curpri`, and the workers' CPU in ten seconds: 2.6 s
   against 0.8). A test can pass every tier and sit at its edge in every
   weekly run: the relocation kernels read the minimum of two cycles in
   every weekly run of seven, failed once in the first, and failed three
   times in the seventh. When a test fails only in the weekly
   run, compare the priorities and the program's length first; and from
   a session the order of priorities can only be copied by lowering the
   loops, which did not reach it here.
 - `nice` stacks. zsh adds 5 to what it puts in the background, `nice -n
   5` adds 5 more, and a count beside "loops at nice 5" ran its loops at
   15 and then at 10 before it ran them at 5. A script that needs a
   priority prints what each process got (`ps -o pid,nice`) before its
   first run, and is started by the harness, not by `&` in a shell.
 - A failure counted beside loops alone can be a rate the gates never
   showed. The watcher's window test failed 3 of 10 on the start and 2 of
   10 on the head beside twelve loops, and twice in all the kept gate
   runs: its hook holds the scheduler lock for up to 10 s while it waits
   for a call that needs the lock's holder to go on. The count named a
   thin test nobody had recorded; a count made to clear a module is read
   for what it says of the test as well.
 - A count that reads 0 has a test in which it reads 1, fed what the
   tool really writes. `clean-build` counted warnings by a pattern; the
   toolchain writes colour codes into a file too, between the place and
   the word `warning:`, and the count read 0 past a warning in
   `Sources/`. A review found it, no gate did, and since when it was
   blind is not known (decision 163).
 - A script that cannot read what it counts fails. Five scripts piped a
   build log through a filter into a count; with the filter missing
   each would have counted 0 and called the build clean (decision 163).
 - A gate's own seconds are read against its bound, as a test's wait
   is. `tsan-load` went from 5878 s to 10584 in four nights against
   10800 and nothing said so: the margins table reads the tests' waits
   only (decision 163).
 - A ceiling is set from the gate's own script on the final head, not
   from the builder's cell. The size ceilings set at the first
   hand-back were passed by the review's rounds, and the first whole
   gate was the one to say so (decision 168).
 - A gate that only one test in it can turn red for a kind of fault is
   a thin place: nothing but `testRunOfTheWholeKernelReplies` runs the
   kernel's tests through a serving target or with two workers, and it
   says "no reply" after 1800 s without the standing test's name
   (decision 168).
 - A new scheduling point in the VM moves which interleaving a seed
   names. After one, the whole search is run (`KAJO_SEEDED_SEARCH=all`,
   25 s) and every held row compared, before the seeded gate: three
   rows moved with one line in `runSlice` (decision 169).
 - A margin that rises night by night is a finding before it is a
   red gate. The watcher's test needed 59 stops on 2026-12-26 and 276 on
   2027-01-01, every night green, and by day it needed more than its
   bound on the commit before a module as on its head: read the
   margin's history when a green test is near, and the commit before
   when it is red (decision 170).
 - Two seed searches are compared on each variant's hits and first
   seed, with the speeds cut away first: every line differs otherwise
   (decision 170).
 - A script that starts busy loops counts them up, and checks with
   `pgrep` that none is left: `seq 1 0` counts down on the Mac, and two
   loops stood beside a cost run and a set of "alone" runs
   (decision 170).
 - The sample a gate takes of a process it leaves behind named a hang's
   cause in one reading: both waiting threads, each with its file and
   line. Read it before a rerun; a rerun of a hang seen once in many runs
   shows nothing (decision 172).
