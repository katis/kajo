# Lessons: the development protocol, its clients and the tools

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - A descriptor closed twice closes someone else's. 9b's client could
   close its socket again from `deinit`; by then the number belonged to a
   Bonjour resolver, which lost its socket under 9d's tests. Close once,
   mark it closed, and assert in the tests that a closed thing is closed
   exactly once.
 - An outside review is a verification layer of its own. The gates, the
   models and the fuzzers had all passed the code in which pull request 1
   found three bugs a program can hit; it read for paths that lacked what
   their neighbours had, which no test of ours was looking for. A pull
   request diffs from the merge base, so a review of existing files needs
   a base branch without them and a head that is the base plus the files.
 - A net is built under every way a request can end, not under each
   cause as it is found: an `ensure:` block for what unwinds and a
   reaper for what does not (a VMError ends a Process without
   unwinding). The reaper exists only while requests pend, so the
   idle image still has no timed wait.
 - A switch nobody ran is a switch nobody tested. The hand-back listed the
   generator's fuzz mode (`KAJO_FUZZ_AOT=1`) as built and no file recorded
   a run of it; the main session ran it. A hand-back quotes one run of
   every switch and mode the module adds.
 - A feature kept out of a product is kept out by where its entry point
   lives. The `diagnostics` request is an extension in the checker's own
   package, so an image without the package has no name of it and answers
   the protocol's own "unknown request"; a request in the kernel would
   have put a checker's name in every release image.
 - A request per thing shown is checked against the reply of the next
   scope up. The brief had one `diagnostics` request per method shown;
   the class-scope reply already holds every method's diagnostics, so
   one request per class selection marks the selectors table too and
   showing a method asks nothing.
 - A late timeout hides slow replies. With the timers on time, a reply over
   30 s fails where a late timer used to let it through; the class
   hierarchy (15 to 27 s) and the first frames reply (15 to 21 s) under the
   sanitizer suite are margins the fix exposed, on the starting commit too.
 - A number printed against a bound is checked for what it races. The
   `class.hierarchy` round trip of 36.9 s "past a 30 s timeout" was
   measured to the dispatch, which the timeout does not race; the reply
   arrived at 16 to 25 s, behind a `session.open` that built the whole
   protocol description to count it.
 - Under one thread at a time a data race is no race, but the protocol
   fault behind it is still there: `countReleasedAsParked`, which its own
   test skips under the sanitizer, failed the stop verifier at seed 47.
   A verifier is what lets a seeded run see such a fault.
 - A session that builds a module and verifies it has had no second
   reader. Part 2 of the Release module was built by the main session at
   the owner's word; its gates passed first time and nobody but its
   author has read the 1733 lines. Say so first in the record and ask for
   the reader.
 - Cleanup removes what it names, never a directory. A result file sat in
   a build directory and went with it; rewritten from the session's
   record it is no longer raw. Results and builds live apart.
 - A protocol's readers are read in the code before a model is written
   around it. The tier's draft had a frame's marker naming a resume index
   that must stay valid, and a claim for it; `returnSlow` uses the marker
   as a flag and finds the code through the line again. Ten minutes of
   reading removed a claim and named the premise the epoch really rests
   on (after a wrapper, native code reads the line before it goes on).
 - A second system is a schedule perturbation. The Linux gate, run by
   hand before the tier, found two of part 3's protocol faults (a range
   half given out outside participation, requests waiting on an empty
   holder) that the Mac's loaded and sanitized runs had passed. When a
   protocol changes, run the Linux VM pieces before the tier.
 - A by-hand output's time is compared with the final code commit's
   time. The prompt said to run every by-hand check again after the last
   code commit, and the disassembly diff was still from four commits
   before it; one `stat` beside `git log` said so, and the main session
   ran it again (ten functions differ, not nine).
 - A time in a note is read from a clock or left out. The main session
   wrote hours it had guessed over the owner's answers; a downloaded
   file's own time showed they were wrong by more than an hour.
 - A request never sent at full size has never worked at full size.
   `test.run` of the kernel's 271 tests through the protocol passes every
   test and never replies, interpreted too; every test of the protocol
   ran a subset, and a memory measurement was the first to ask for all
   of them.
 - A line that says where a target stood turns "no reply" into a lead
   the first time it prints: the fourth no-reply of a serving target in
   four modules named a Process ready at a call for the main thread that
   no main turn ran.
 - An object file older than the commit it stands for is built once more
   in a fresh place before a comparison that read it is believed. The main
   session's disassembly diff ended in two minutes, and the head's objects
   it had read were dated two days back (the build's cache hands out equal
   outputs with their first date); a fresh build of the head gave the same
   509 functions.
 - A storm row sized for the fixed build does not end on the start. The
   main session's 40 000 rounds took 0.2 s on the head and gave no answer
   in 400 s on the start, and the rows after it ran beside it. When a
   program is run on both sides of a fix, its size is set from the slow
   side first.
