# 172. A host's spawn takes no stop

2027-01-02. A fix made by the main session in a few edits, for a hang a
fast gate found: `Sources/KajoVM/Shell/Shell.swift`,
`Sources/KajoVM/Workers/VM.swift`, a switch in
`Sources/KajoVM/Foreign/ForeignEngine.swift`, a test in
`Tests/KajoCompilerTests/ForeignMainWorkerTests.swift`. Work files:
`~/kajo-scratch/line-per-object/verify/` (`notes-3.txt`, rule R, written
first; `gate1/`, the gate that hung; `r/`, the runs).

## What is not met, first

 - **The hang was seen once and is not reproduced as it happened.** The
   test that hung passes in every other run it has had, and 20 launches
   after the fix show nothing about a window that narrow. What shows the
   cause is the gate's own sample of the process it left, and the new
   test's broken case, which makes the same two waits on purpose.
 - **A stop still waits for a worker in a blocking region** (decision
   170). A host's inspection, a save or a full collection asked for
   beside a view call that lasts waits as long as the call does. Only the
   spawn is taken out of that, because it needs no stop.
 - **Nothing here ran under the sanitizer.** The night's tier runs the
   new test there first.
 - **No review reading**: four lines of the core and a test.

## Expected results that moved

None. One test more in the Swift suite
(`aSpawnWhileTheMainWorkerIsHeldInAViewCallReturns`, two cases), one row
more in `docs/INVARIANTS.md` (HOST-11), one switch more in
`ForeignTestSwitches` (at offset 119, after `resolveRootsLate`; no pinned
offset moved).

## What happened

The fast gate on a9aa4918 (the first part of one line per object, which
changed `kernel/Tests` and `docs/` only) was cut off in `swift-test` at
its bound of 3600 s. The shard of the compiler's tests ended with status
143, its last line the start of
`ForeignMainWorkerTests.aCloseWhileTheMainWorkerIsHeldInATurnGivesUpByName`.
The gate samples a process it leaves behind, and the sample shows two
threads:

 - the test's, in `ShellVM.spawn`, in `VM.inspect`, in `stopWorld`,
   waiting on the condition for the workers to park;
 - the thread that turns the main worker, in primitive 150, in the
   test's own view callback, waiting on the test's semaphore.

`ShellVM.spawn` made the Process ready (`VM.spawn`) and then read its id
with the world stopped (`VM.inspect`). The test's Process makes a view
call that does not return until the test lets it, and the test lets it
after the spawn has returned. The turner took the Process and ran it
into the view call between the spawn's two steps. A view call is a
blocking region, and a stop waits for a worker in one. So the spawn
waited for the view call and the view call for the spawn.

## Decided

`VM.id(of:)` reads a Process's id inside the VM with no stop, as
`VM.error(of:)` and `VM.waitUntilTerminated` already did; `ShellVM.spawn`
uses it. The id is stored once, when the Process is made, and the
Process is rooted for the host before the read. The spawn's line was
from the first host surface, older than the reads without a stop.

The old way is the broken variant `ForeignTestSwitches.spawnStopsForItsId`.
`aSpawnWhileTheMainWorkerIsHeldInAViewCallReturns` spawns its first
Process before there is a thread turning the main worker, so its own
spawn races nothing; then, with the view call held, it spawns a second
Process from another thread. The spawn returns at once; in the broken
case it does not return in 10 s and returns when the view call is let
go. Five launches of five, both cases as said.

## Why not the test alone

The test that hung could be made safe by starting its turner after its
spawn. That would leave the host surface with a call that can wait for
a view call for no reason, and a host's own code can make the same two
waits: spawn a Process from a thread, then do what the Process's first
view call waits for. A stop the call does not need is taken out where it
is.

## What a later change must know

 - A host call that is made beside running Processes takes a stop only
   for what needs one. `VM.inspect` is for reading what workers write.
 - A test that holds a worker in a region and then calls the host is
   calling beside that region: anything in the call that stops the world
   waits for the test's own gate.
