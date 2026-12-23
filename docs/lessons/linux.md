# Lessons: the headless VM on Linux

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - A table of what a system lacks gets no row for what fails there.
   Three tests fail on Linux in code the Mac runs; they went into a table
   of their own that the gate counts in its line, so a skip that is a
   fault is never read as a skip that is a missing facility.
 - A loaded run that takes no longer than the plain one is checked for
   its load. The loaded Linux piece took 293 s against 300 and printed
   nothing of its loops; the same line run alone had 12 of 12 alive.
   A piece that runs under load prints the count alive at its end.
 - Two systems are compared in the same build mode. "The Mac's code
   generation kept the sources alive" set Linux's release build beside
   the Mac's debug test; the main session ran the Mac's release build of
   both commits under a rule written first (6 of 6 each) before the
   sentence was recorded. It held, and it is still an observation: the
   Mac's test cannot fail by this fault, and the record says so.
 - A count says a load was there; a time does not. With 12 of 12 loops
   alive the loaded Linux piece took 305 s and the plain one 328 s. The
   run that "took no longer than the plain one" (decision 63) had its
   load.
 - "It failed before" names the layout it failed in. The Linux test that
   failed the tier had failed in two single-process runs and had passed
   every run of the gate's own layout that kept a file (4 plain, 5
   loaded); the denominator is counted from the files before the sentence
   is recorded.
 - A fault found on one system is counted on the other with the same
   probe before it is called that system's. The order came in 85 of 2000
   rounds on Linux and 1 of 2000 on the Mac: rare is not absent, and the
   Mac's one round is why the fix is in the shared test and not a Linux
   row.
