# 171. The long chain's test asks for its own limit

2027-01-01. A test's change, made by the main session in a few edits:
`kernel/Tests/RemoteTest.class.st`, `kernel/Tests/RemoteTestCase.class.st`,
a comment in `Tests/KajoCompilerTests/KernelImageTests.swift`. Work
files: `~/kajo-scratch/remote-clock/` (`rule.txt`, written first).

## What is not met, first

 - **The connection's clock is not changed.** A turn of
   `RemoteConnection>>sweep` still walks every standing call inside the
   connection's lock, and on a build slow enough a turn lasts several
   times its wait, so a limit lasts several times its length
   (`docs/OPEN.md`). What a turn should cost is not decided.
 - **No whole run under the sanitizer.** The test stays in
   `KernelTestParts.weeklyUnderSanitizer` for its length (2182 s alone);
   the weekly run of 2027-01-04 is the first to run it there, beside
   the other tests and a load. One night has run the change, green
   (2027-01-02, the tier's table leaving the test out as before).
 - **No review reading**: two test files and a print.

## Expected results that moved

None. The table of tests left to the weekly run is as it was; its
comment says why the test stays.

## Decided

`RemoteTest>>testAnErrorGoesDownALongChain` connects with a limit of
3600 s where every remote test has 300, and prints what its last
promise used of the connection's clock (`RemoteTestCase>>clockOf:`, read
by `instVarAt:`; the promise tells nobody). The test shows a chain of
3000 calls walked and its first error coming down; the limit is no part
of that, and a limit a test does not mean to reach is set where the
test cannot reach it (`docs/lessons/tests.md`, decision 169).

## Why

Decision 169's runs: on the sanitizer's build, interpreted, alone and
quiet, the chain ended at the limit (its last promise at 299750 of
300000 ms, after 1907 and 2017 s) on the code before and after 169, and
passed or failed by which turn first saw the last promise; with the
limit doubled it ended by itself at 520250 ms after 2183 s. The tier's
sanitizer gate by day failed it once (3967 s).

## How it was checked

By a rule written before the runs.

 - Plain, the one test: passed with the JIT (the clock never looked:
   "nil of 3600000") and interpreted ("750 of 3600000").
 - The fast gate on e134b4d3 with the change in the working tree: every
   gate, fifteen, in 2422 s; the test's line in its outputs read 1250,
   1500, 29500 and 29750 of 3600000 ms.
 - The sanitizer's build, interpreted, alone and quiet: passed by
   itself in 2182 s, "520000 of 3600000 ms", no report. The rule's
   "near" was above 1800000.
