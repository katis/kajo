# One line per object

## Status

Brief, 2027-01-02, by the main session. Item 1 of `docs/OPEN.md`,
"Next, in order". Decided, under the owner's word of 2026-12-30 to pick
the best after the prior art and not the easiest to build (decision
168): an object has one line, for all its connections and at home. The
line's default stays (held across a wait, re-entry for the waited
chain, decision 153). The owner's later sentence, said with "maybe": a
way to inherit from something like a durable object, so that a slow
method does not hold up every caller.

Kernel classes in Smalltalk (`kernel/Remote/`), outside the VM's core.

## What there is

 - The line is in `RemoteExport` (`active`, `aside`, `returning`,
   `waiting`, `loose`), and an export is one connection's: its number,
   its count, its line, all inside that connection's lock. The local
   connection (`RemoteConnection class>>local`) has exports of its own.
   So an object has a line for each connection it was given out over
   and one more at home. Two clients of one object, each with a
   connection, can be inside it at once; one client over one connection
   can be inside it twice, when a reference that went home is sent to
   there (the review's `testHOverlapOverPair`, 168). CALL-7 claims one
   connection only.
 - Re-entry reads a chain of numbers. A call carries `chain`, the
   numbers of the calls it was sent from, outermost first
   (`RemoteCall>>chainForSends`, the sixth element of a `#call`
   message); a call that stands aside lets another in when
   `waitsForItselfThrough:` holds (`aCall chain includes: id` and the
   awaited promise `needsAnyOf:` that chain). The numbers are one
   connection's, they are written by the side that sends, and "the
   numbers this is read from do not go over another connection"
   (CALL-8): a chain that leaves by one connection and comes back by
   another is not known, and a peer writes what it likes.
 - Two ordinary shapes stand still until the limit though the call that
   comes back is part of what is waited for (168, "What is not there"):
   `a <- echo: (b <- askBack: a)`, where `echo:` has the line of `a`
   while it waits for its argument's promise; and a served method that
   waits through a group (`TaskGroup run: [:g | other <- askBack:
   self]`, or `value` in a task it spawned). Neither wait steps aside.
 - `RemoteObject>>lineRule` answers nil (a line) or `#noLine`; a method
   says `<remote: #noLine>`.

## The rule

What holds when this is built. Each has a test that fails without it,
in the form of 168's "Each rule taken out" (the rule taken out by hand,
the red output kept).

 1. **One line.** Calls to one object run one at a time, in the order
    they reach the object, whichever connection brought them, the local
    one included. Each connection's own order is kept. Which of two
    calls that arrive by two connections at once is first is decided in
    one place, under one lock, and stays decided.
 2. **Re-entry means the same over every connection.** While a call
    waits, a call comes in when the awaited answer needs it, and only
    then, also when it comes back by another connection than the one
    the waiting call arrived by or its question left by, and at home.
 3. **A peer lets nothing in by what it writes.** What a peer can claim
    is what this side gave it. A `#call` whose chain names what that
    peer was never asked is a call like any other and waits in the
    line.
 4. **A wait for an argument's promise, and a wait through a group,
    stand aside** as a wait for an answer does: the two shapes above
    answer.
 5. **A class whose calls give the line up at a wait** (the owner's
    idea; to overturn): while one of its calls waits, the next call in
    the line comes in, whatever it is part of; the one that waited
    takes its place back, in order, when its answer has come. Its
    comment says the price first: the object's state may have changed
    after every wait.
 6. CALL-1 to CALL-17 hold as they are but for the words of CALL-7 and
    CALL-8. A call that still stands is ended by the limit, and the
    limit's text names who has the line and by which connection.

## Starting positions

Each is to be checked in part 1 and may not hold; say which did not,
first.

 - **Where the line lives.** An object of its own, found by the
   object's identity in one table of the image, under a lock of its
   own; or, for a `RemoteObject`, in the object. A block and an
   instance of another class that passes by reference have no variable
   to keep it in. The table must not keep an object alive (CALL-6: held
   while the other side holds it or a call is in its line, and no
   longer), and must not leave a line behind for an object that died.
 - **The locks.** Today everything of a line is inside one connection's
   lock, and "inside lock nothing takes the lock of a promise that
   somebody else has, or a group's". With one line for two connections
   two locks meet. The order of the locks is written down before any
   code, with every place that holds one and takes another, and the
   test that would stand still if the order were broken.
 - **The chain, made by this side.** A `#call` names the question of
   this side that it is part of answering, a number of this connection
   that this side gave out and still waits for; this side reads from
   its own record which call of its own sent that question, and the
   chain is that call's and its own: objects of this image, no numbers
   of a peer's. Over two sides this covers every program of R1. Over
   three (A's call into O goes on to B, B asks C, C calls O) the call
   from C names no question this side asked C, and stands until the
   limit. Whether that is said and left, or the chain goes on as a
   number nobody can guess that is good while the call waits, is
   written up in part 1 with its programs, for the main session and the
   owner to choose: do not build the second unasked.
 - **The order between connections** is the order in which the calls
   are taken under the line's lock; two calls of one connection reach
   it in that connection's order because one Process at a time takes a
   connection's messages (CALL-13).
 - **Counts stay a connection's.** An export's number and count are as
   they are; only the line moves.
 - **At home** the local connection uses the same line as every other.
 - **Nothing in the VM changes.** If a primitive or a rule of the VM
   turns out to be needed (a table that does not keep its keys alive),
   stop and say so before building it.
 - **The task group's rows hold.** Rule 4 touches a wait through a
   group. If a row of the task group has to change, that is said first
   and its model (`models/Sources/TaskGroupModel`) is read for whether
   it changes too, in the same commit.
 - **Expected results that move are named first**: the native kernel
   image's size ceilings (`scripts/native-check.sh`) move with the
   classes, and the kernel's count of tests.

## Parts

 1. **Read and try.** The programs first, as step R1 had them: the nine
    of `RemoteProgramsTest`, and new ones over two pairs and over a
    pair and home: two clients of one object; one client twice through
    a reference that went home; a call back that comes by the other
    connection; the three-sided chain; the two shapes of rule 4; a
    peer that writes a chain it was never given. For each, on the code
    as it is: answers, overlaps (shown, with what was seen inside the
    object at once) or stands until the limit. Red tests kept. The
    starting positions checked, the lock order written, and whether the
    line with its locks wants a model as the task group has one
    (`models/`), said with a reason. "As measured" is committed before
    any change under `kernel/Remote/`. **Stop here for the main
    session**: the three-sided chain and the model are decided before
    part 2.
 2. The line per object (rule 1).
 3. The chain (rules 2 and 3).
 4. The waits that stand aside (rule 4).
 5. The class whose calls give the line up (rule 5).
 6. The cost of a call, its rule written before its numbers: a call and
    its `value` with one worker and with eight, on aligned images with
    a control, by the method of 168 ("The cost, read" in
    `remote-calls-kernel.md`: 30 launches a cell, interleaved, the
    release `kajo`, interpreted and with `--compile all`). Read then,
    on a8e71041 and not since: 33.4 microseconds with one worker and
    50.9 with eight interpreted, 19.6 and 37.1 compiled. The base is
    read again the same day beside the head; the earlier numbers are
    not the control. No bound is a condition (the owner, 2026-12-29):
    the numbers are said and nothing is tuned to them. A lock more on
    every call is expected to show; said with its number.
 7. Texts: `docs/modules/remote-calls-kernel.md` ("What is not there"),
    `remote-and-isolates.md` ("Order"), CALL-7 and CALL-8 and any new
    row, the classes' comments, this brief's "As built" with what is
    not met first.

Stop after part 7 for the review (step 4a).

## What is not asked

No wire and no transport. `fork` joins the group (D1) is the next
module, not this. No rule of the type checker. No change to the
connection's clock (171; its cost with many calls standing stays
open). No change to what passes by copy or by reference. No model of
the two tables.

## Checks

The builder's own: the kernel's remote tests with 1, 2 and 8 workers,
20 runs each, alone and beside twelve busy loops (counted up, and
`pgrep` after); every test that ends in `TimedOut` on purpose says so
and every other prints how much of its limit it used; the programs'
table before and after. No `just check`, no sanitizer, no seeded
build: after the review, when the main session says go.

## Open questions

 - The three-sided chain (above).
 - Whether a line's model is owed.
 - The name of rule 5's class and of its `lineRule`.

## As measured (part 1, 2027-01-02, on dbeab7b8)

Files: `~/kajo-scratch/line-per-object/`. `runs/rule.txt` was written
before the first counted run. Nothing under `kernel/Remote/` or
`Sources/` is changed. What is marked "by reading" was not run.

### What is not known, and what did not hold

 - **The chain of the starting position does not meet rule 2.** Rule 2
   wants a call let in "also when it comes back by another connection
   than the one the waiting call arrived by or its question left by".
   The position gives a `#call` the number of a question of the
   connection it goes over. `testCalledBackByTheOtherConnection` has two
   sides only: the object asks the client over one connection, and the
   client calls back over another, over which this side asked nothing.
   The client has no number to name. To this side a second connection of
   one peer is the same as a third side, so this is the three-sided
   chain's question and not one apart. The position does cover a
   call that comes back by the connection its question left by, whatever
   the waiting call arrived by, and every call at home.
 - **It does not reach an argument made over another connection either**,
   and that is a question of its own.
   `testAnArgumentMadeOverTheOtherConnection`: the client has asked b over
   the second connection, and gives the promise of that to `echo:` over the
   first. b is beside the object and calls it at home. Everything happens on
   this side, but only the client knows that the promise `echo:` waits for
   is the answer of the call that b serves.
 - **Rule 1 alone makes programs stand that answer today.** Nine of the
   committed programs are called back; eight of them answer today only
   because the call that comes back finds another line. With part 2
   alone all eight stand: run, in a scratch copy where every export of an
   object uses one line and the chain is the old one (`one-line`, below).
   By reading, part 3 gives two of them back, part 4 two more, two stand
   unless the chain goes on across sides, and two, P3 and P3 inside a call
   that waits, until part 4 has an answer for an argument (the decision
   below). So the chain and the waits come before the line or with it, or
   master has red tests between the parts. A test that stands uses the first limit that
   ends it: in six of the eight that is the 30 s of an inner
   call made at home, in two the tests' ceiling of 300 s. Run with one line
   and that ceiling, each alone with two workers: 31.5 s each for five and
   313 s each for `testCalledBackByTheOtherConnection` and
   `testCalledBackByAThirdSide`, 13 minutes together; the sixth,
   `testAnArgumentMadeBesideAMethodThatHasBegun`, was not timed (`runs/stand-*.txt`, and the review's
   `review3/out/one-line-300-*` for four of them).
 - **The order of one connection's calls does not come from its one
   reader alone.** A call sent to an answer that is not known enters its
   line in `settle:`, in the Process that ends the other call; only the
   rest enter in the reader. What orders the two today is the
   connection's lock. So a call must enter the object's line while its
   connection's lock is held (`testCallsToAnAnswerKeepTheirOrder`: 100
   calls go in by the task that made the answer and 200 by the reader, in
   every run).
 - **Rule 4 lacks two things and not one.** The waits do not step aside,
   and a task that a served method spawned is in no call
   (`RemoteCall class>>active` reads the frames of its own Process), so
   what it sends names no chain at all. And the test for "part of what is
   waited for" asks that the chain holds the number of the waiting call:
   for an argument it never does, since the argument's maker was not asked
   by the call that waits for it.
 - **A wait for an answer over another connection does not step aside
   today.** `RemotePromise>>whileWaiting:` passes it by when the promise is
   not of the connection that the waiting call came by. So in
   `testCalledBackAtHome` and `testCalledBackByAThirdSide` the call that asks
   keeps the line while it waits, and what comes back is let in by the other
   line only. Part 3 owes this step; without it its chain lets nobody in
   there. And the step must go to the connection of the call, which has it in
   its line: today's `connection step: call asideFor: self` goes to the
   promise's, which is right only because the two are the same. By reading.
 - **Rule 6's text cannot be written where it is read.** The text of a
   `TimedOut` is made on the side that asked, and over a pair the line is
   on the other. `testAThirdSideCallsBackThroughTheSecond` ends with "no
   answer to call 1 #callBack: after 1000 ms" and no more. Who has the
   line is known there (`waits`). To say it here takes a message that
   there is none of today. Not in the brief; to decide.
 - **Not known**: the native text's size with the new tests (`native-cc`
   is a gate and was not run; decision 168's last reading was 93 KB under
   the ceiling); what the line's lock costs; whether a saved
   image needs anything for a table of lines (by reading it is class-side
   state like `local` and is saved with it); how often a user's program has three sides.

### The programs

`RemoteLineTest` (22 tests, with `RemoteLineProbe`) is committed: what
answers today and must go on. `RemoteLineTest>>stands:orIsOverIn:` and, in
the probe, `total`, `present` and `sendHold:to:` are used by the red class
only; they are there for part 2's tests. What is red today is
`red/src/RemoteLineRedTest.class.st` (12 tests) and its output
`red/red-w1.txt`, `red-w2.txt`, `red-w8.txt`. 20 runs in each of six
cells (1, 2 and 8 workers, alone and beside twelve busy loops), 120 of
each program; `runs/count.txt`, from `runs/twenty/`. Each
program had one outcome in all its 120: `RemoteLineTest` and
`RemoteProgramsTest` passed in every run, and each red test failed in
every run with the same words but for the calls' numbers. The five that
stand used 1000 of their 1000 ms of the connection's clock. After the
review's fourth reading `RemoteLineTest` was counted again as it is in
68b8a627, 22 of 22 in 120 of 120 runs (`runs/again.txt`): in 4 of 5040 prints the
clock had turned once (0 of 300000), in the rest not at all. In
`testEachConnectionKeepsItsOrder` the log changed sides 156 to 596 times;
twice is what the test makes sure of and asserts.
The older tests print no such number, and were not changed. A
call made at home has the local connection's limit of 30 s: the tests'
own such calls are given 300, but the calls that the probes make of each
other at home keep the 30, and what they used of it is not printed.
The five red tests that stand have a limit of 1000 ms only so that they fail
soon. When they are committed they take the tests' ceiling, or a loaded
sanitizer's build decides them.

`testAChainOfNumbersThatNameNothing` is red in every run when a line lets
any call in beside the one that waits, and when it lets none in. With the
call back taken out of the probe the five tests that used it then are red in
every run; a sixth uses it since, `testAnArgumentMadeBesideAMethodThatHasBegun`,
and the fifth reading saw all six red with 1, 2 and 8 workers. With a wait for an argument that steps aside, the plainest form of rule
4, the 18 that there were are green: the tests that open a gate when a call has the line look
for it beside the line too (`runs/faults.txt`, planted in scratch copies, 5
runs a cell).

"With the position" is what the program would do with one line and the
brief's chain, by reading.

| Program | Today | Seen | With the position |
|---|---|---|---|
| The nine of `RemoteProgramsTest`, here and there | answer | | answer |
| Its others: `testBlockCallsBack`, `testCalledBack`, `testNoPutIsLost` | answer | | answer |
| `testLaterPromise`, `testLongPollInLine`, `testTwoMeet` | stand until their limit of 1 ms, on purpose | | stand |
| Red: `testTwoClientsOfOneObject` | **overlaps** | both holds inside; one update of two lost | one at a time |
| Red: `testACallAtHomeBesideAClients` | **overlaps** | the same | one at a time |
| Red: `testOneClientTwiceThroughAReferenceThatWentHome` | **overlaps** | the same | one at a time |
| Red: `testAnotherClientWhileACallWaits` | **overlaps** | a stranger's call inside beside the one that waits | waits |
| Red: `testAChainWrittenBeforeTheQuestion` (a peer names a question it was not asked yet) | **let in** | the written call inside beside the one that waits | waits, if the number is read as it arrives |
| Red: `testAChainWithAnotherConnectionsNumbers` | **overlaps** (by the other line, not by its chain) | the same | waits |
| Red: `testAStrangerBesideAMethodThatHasBegun` (a method waits, its own call is let in and waits for an argument, a stranger comes) | **overlaps** | a stranger's call inside beside the one that waits | waits |
| `testAChainOfNumbersThatNameNothing` | waits; with the numbers of the call and its question it comes in | the asker, and the one with the right numbers | waits |
| `testCalledBackByTheOtherConnection` | answers, by the other line | the asker and the call back | **stands** |
| `testCalledBackByAThirdSide` (the three-sided chain) | answers, by the other line | the same | **stands** |
| `testAnArgumentMadeOverTheOtherConnection` (the argument is made over the other connection; the call back is at home) | answers, by the other line | the call back; `echo:` has not begun | **stands** |
| `testCalledBackAtHome`, `testCalledBackFromAConnectionToHome` | answer, by the other line | the asker and the call back | answer |
| `testAnArgumentWhoseMakerCallsBackAtHome` | answers, by the other line | the call back; `echo:` has not begun | answers, with rule 4 |
| `testCalledBackThroughAGroupAtHome` (`run:`, and a task) | answers, by the other line | the asker and the call back, for each | answers, with rule 4 |
| `testCalledBackInARun` (`value` in the block of `run:`) | answers, by re-entry | the asker and the call back | answers |
| Red: `testAThirdSideCallsBackThroughTheSecond` (the client gave its reference on) | **stands**, 1000 of 1000 ms | | answers: each side reads its own record on the way back |
| Red: `testAnArgumentWhoseMakerCallsBack` (rule 4) | **stands**, 1000 of 1000 ms | | answers, with rule 4 |
| Red: `testAWaitForACallOfARun`, `testAWaitForATaskThatAsks` (rule 4) | **stand**, 1000 of 1000 ms | | answer, with rule 4 |
| Red: `testAnArgumentMadeOverAnotherConnection` | **stands**, 1000 of 1000 ms | | **stands**, unless a `#call` may also name a promise that the peer gave and this side waits for |
| `testEachConnectionKeepsItsOrder`, `testCallsToAnAnswerKeepTheirOrder`, `testTwoClientsOfTwoObjects` | answer | | answer |
| `testOrderWhileArgumentsAreWaitedFor`, `testAnAnswerIsAnArgumentOfTheOtherClients` | answer | each connection's calls in order; 7 and 7 | answer; both in `one-line` too |
| `testABlockWaitsForTheOtherClientsAnswer` | answers | | answers; in `one-line` too |
| `testAnArgumentMadeBesideAMethodThatHasBegun` (P3 inside a call that waits) | answers, by the other line | the asker and the call back | **stands** |
| `testAConnectionThatEndsLetsTheOthersOn` | answers, and would without the end: each connection has its line. It says something from part 2 on | | answers; stands in `one-line` |
| The five `...WhileTheOtherConnectionIsHeld` | answer | | answer |

That a second connection is there is checked by the tests that wait for a
call to have arrived at `there2`, and by the five that assert who owns its
lock. The rest have it by the way they are made and do not check it, among
them `testCalledBackByTheOtherConnection` and `testTwoClientsOfTwoObjects`:
with `api2:` answering over the first, 12 of the 18 that
there were stayed green (the review's `no-second`).

The two shapes of rule 4 stand when both calls come by one line, and
answer when the one that waits came over a pair and the one that comes back
is at home: it takes the second line. A pair alone is not enough: in
`testAnArgumentMadeOverAnotherConnection` the call back comes through the
client, over the connection whose line is held, and stands.

### The starting positions

**Where the line lives.** An object of its own in one table of the image,
by identity, is right, and **no weak table is needed**: a line has to be
there only while a call is in it, and such a call holds the object by
CALL-6 anyway. The table counts who uses a line (a call from its entering
to its leaving) and drops it with the last. So nothing in the VM changes.
In the object it would be worse: blocks and instances of other classes
have no variable, and `copy` of a `RemoteObject` would share the line.
Three things to know, by reading:

 - An export is dropped today when its count is zero and its line idle.
   With the line elsewhere it needs a count of its own connection's calls
   in the line.
 - Whether calls need no line (`kind`) is read when a connection first
   names the object, and kept. Two connections can then differ, if
   `lineRule` answers otherwise later. Today that is so between two lines.
 - The table sends the object `identityHash`, as the connection does today
   under its own lock. A class that redefines it and waits there would
   stop every line of the image and not one connection.

**The locks today**, by reading every `critical:` of `kernel/Remote/`, of
`Promise`, `TaskGroup` and `SharedSignal`:

| Held | Taken inside it | Where |
|---|---|---|
| a connection's | the lock of its outgoing queue | `put:`, from everywhere |
| a connection's | the image's registry lock | `import:` and `resolved:with:`, through `Ephemeron key:value:finalizer:`; `mourn:`, when the `Remote` came again (`watch:`) |
| a connection's | the lock of a new promise that nobody has yet | `RemoteCall>>value` |
| the registry's | none of these | `RemoteConnection class>>local` makes a loop inside it and takes no lock there |
| a queue's, a promise's or a group's | none of these | the blocks of `hearOfEnd:` run after the lock (`SharedSignal>>changeInExit:`) |

No place holds the locks of two connections. The registry lock under the
connection's is not in the class comment. Who else holds the registry's
lock, outside the classes named, was not read.

**The order to write.** One connection's lock, then the table's or one
line's. The table's and a line's are never held together (the count of
users is what keeps a line found from being dropped), and nothing is taken
under either: no second connection's lock, no second line, no queue, no
registry, no promise, no start of a call, and nothing of the user's asked
but the table's `identityHash`. In short: **connection, then table or
line, then nothing.** What follows:

 - Entering happens under the connection's lock (the order, above).
 - Leaving answers the call whose turn it is, which may be another
   connection's. It is started after every lock is given back, by its own
   connection (`next connection start: next`). Today it is always `self`.
 - `settle:` leaves one line and enters others in one step. It takes them
   one after another and never two at once.
 - The text of a limit (`standing`) reads lines under the connection's
   lock, which is the same order.
 - What a wait asks (`waitsOn`, set by `step:asideFor:` and `stepBack:`)
   is read by calls of other connections, so it is written under the
   line's lock.
 - What `lets:` walks (`needsAnyOf:`) is then `id` and `sources` of promises
   of another connection, read without that connection's lock.
   `RemotePromise`'s comment allows a late read of `sources` and `limit`
   only. By reading `id` is safe too: it is written once, before the message
   leaves, and a call waits for the promise after that, under the line's
   lock. The comment has to say so when it becomes true.
 - **A connection that ends takes its calls out of every line, each when it
   may.** Today its lines end with it, and `start:` of a closed connection
   returns and leaves the line as it is. With one line every other client
   would stand behind them (`testAConnectionThatEndsLetsTheOthersOn`). One
   that waits in the line goes at once. One that runs, or stands aside, still
   has its exit blocks to run: `shut:` cancels the group and waits for
   nobody. It may leave only when its task has ended (`over:`, as today), or
   the next client's call begins beside them. Such a call can be anywhere in
   `aside` and not only last. By reading. Part 2 owes this and a test of it:
   the one above does not look at `seen` and would not see that overlap.

**The programs that stand when the order is broken.** Each way to enter a
line, to leave it or to give it up was given the fault in a scratch copy of
the kernel: with its own connection's lock in hand it takes the other's
(`runs/faults.txt`, 5 runs a cell with 1, 2 and 8 workers; the copies are
made by `part1/faults.py`). In five tests a call of the second connection is
held inside that connection's lock as it is checked, and the test asserts that
its Process owns that lock, before and after; the first connection's call then
does the one thing, and a call to another object over the first
connection has to be answered.

| Where the fault is | Red in every run |
|---|---|
| `settle:`, a call ends | `testACallEndsWhileTheOtherConnectionIsHeld` |
| `leaveLine:`, a call answers with a promise or is passed on | `testACallAnswersWithAPromiseWhileTheOtherConnectionIsHeld` |
| `step:asideFor:` | `testACallBeginsToWaitWhileTheOtherConnectionIsHeld` |
| `stepBack:` | `testACallGoesOnWhileTheOtherConnectionIsHeld` |
| `cancel:` of a call in the line | `testACancelInTheLineWhileTheOtherConnectionIsHeld` |
| `settle:`, the calls that waited for the answer enter | `testTwoClientsOfTwoObjects`, with 2 and 8 workers |
| `arrive:`, a call enters by the reader | the five `...WhileTheOtherConnectionIsHeld`, and `testTwoClientsOfTwoObjects` with 2 and 8 workers |

Each of the first five is red with 1, 2 and 8 workers. With the fault in
`settle:` the tests whose call ends or is cancelled in the held time are red
too (`...GoesOn...`, `...ACancelInTheLine...`), and so is
`testTwoClientsOfTwoObjects` with 2 and 8 workers. Every other of the six was
green. Without a fault all are green. The table's last two rows rest on
`runs/faults.txt`, which is older than the last changes to
`testTwoClientsOfTwoObjects` and `whileTheOtherIsHeld:`. On the tests as
they are the fifth reading ran them again, two runs a cell:
`testTwoClientsOfTwoObjects` green with 1 worker and red with 2 and 8 under
both faults, and `testACallEndsWhileTheOtherConnectionIsHeld` red under
`arrive:` with 1, 2 and 8. The other four held tests under `arrive:` were
not run again.

 - `testTwoClientsOfTwoObjects` has both connections enter both objects'
   lines in opposite orders, 300 times, and leaves the meeting to chance. It
   is **green in every run with one worker**: it says something only with two
   or more, and it alone holds the calls that enter in `settle:`.
 - **The end of a connection** has no such test. Today it touches no line;
   that it takes its calls out of every one is part 2's, and the test with it.
 - `testCallsToAnAnswerKeepTheirOrder` is red in every run when the calls that
   waited for an answer enter their line after the connection's lock is given
   back, both when they enter with no lock and when the lock is taken again
   for them. In the second case one of the reader's calls is next at the lock
   as the answer is made. That it has come there is left to a pause of 20 ms,
   so to chance: that fault can pass, and nothing that is right can fail.
 - After the review's third reading (`runs/faults-third.txt`, 3 runs a cell):
   the five held tests are red when the hook fires outside the lock, with
   each of the five faults and with none beside it, where they were green
   before; each is red with its own fault as above.
   `testACancelInTheLineWhileTheOtherConnectionIsHeld` is red when a cancel
   does nothing in the line, also with a slow `add:`.
   `testEachConnectionKeepsItsOrder` ends with the error of a client that
   fails, either of the two, in about 0.02 s, where it hung.
 - After its fourth reading (`runs/faults-fourth.txt`, 3 runs a cell):
   with a fault that any side can have (who leaves a line takes the other
   pair's lock, the side `here` too)
   `testACallAnswersWithAPromiseWhileTheOtherConnectionIsHeld` hung in every
   run as it was in 03ba5ebe, and ends now inside the ceiling with "nothing
   can be sent over the first connection while the other is held".
   `testACallEndsWhileTheOtherConnectionIsHeld` is red when `hold:` does not
   wait, so that the call is over before the step.
   `testTwoClientsOfTwoObjects` ends with the error of a call that fails in
   the middle, in 0.06 to 0.14 s. The five are red with their own faults, and
   when the hook fires outside the lock, as before.

**The chain today.** A `#call` carries the numbers of all the calls it was
sent from, as its sender writes them, and only when the sending Process is
in a call of the same connection (`send:arguments:to:`). The called side
keeps them unread (`arrive:`) and compares them when a call steps aside, so
a number written before its question was made is good once it is made: they
go one after another.

**What this side can read from its own record instead**, all of it there
when a call is sent or arrives: the call that the sending Process serves,
of whatever connection (`RemoteCall active`), to be kept in the promise of
the question; the question that an arriving `#call` names, looked up in
`questions` as it arrives; for a promise in an argument, the call of this
side that it is the answer of, or its number in `laters`. A call to a
connection names the nearest call above it that this side serves for that
connection; that call's number is the peer's question. A chain is then walked from question to call to question
through objects of this image, and `sources` go on as today. A task needs
the call it was spawned from.

**What leans on two lines today.** In the copy `one-line` all connections
share one lock and every export of an object uses the line of its first.
Six tests that hold a connection's lock cannot be read there. Of the other
sixteen of `RemoteLineTest` nine stand: the eight above, and
`testAConnectionThatEndsLetsTheOthersOn`, since nobody takes the ended
connection's calls out. Six of the seven red ones that overlap are green; the
seventh, a chain written before its question, is the chain's. Of the 91 of
`RemoteTest` and `RemoteProgramsTest` 89 are green, and the two that are not
(`testAForgottenRemoteIsReleased`, `testAReleasedObjectIsCollected`) are red
because the copy never drops a line: **no older test leans on two lines**
(`runs/one-line.txt`, one run with each of 1, 2 and 8 workers).

**The order between connections** holds as the position says, with the
reason above. **At home** and **counts** hold. **The task group's rows**:
by reading none has to change. A wait of a group needs a place around it,
as `Promise>>whileWaiting:` is for a promise, outside the group's lock. The
model has no step for what is around a wait, and `run:` still answers after
its group has ended; whether an exit's wait (`close`) should step aside is
not settled.

### The three-sided chain, for a decision

Four programs are behind it. By reading, but for "today":

| | Program | Who asks, who calls back | Today |
|---|---|---|---|
| P1 | `testCalledBackByTheOtherConnection` | O asks the client over one connection; the client calls O over another | answers |
| P2 | `testCalledBackByAThirdSide` | O asks B, B asks C, C calls O, each over a connection of its own | answers |
| P3 | `testAnArgumentMadeOverTheOtherConnection` | O asks nobody. It waits for an argument, the promise of a call that the client made to b over another connection; b is beside O and calls it at home | answers |
| P4 | `testAnArgumentMadeOverAnotherConnection` (red) | as P3, but b has the client's reference, so its call comes through the client, over the connection of the call that waits | stands |

The three that answer do so because the call back finds another line, and a
stranger's call would have come in too. With one line each call back stands
behind the first. In P1 and P2 nothing in it says that it belongs to a
question of O's. P3 and P4 are another case: **there is no question of O's
at all.** What is missing is that the promise O waits for is the answer of a
certain call, and the client alone knows that. When C has only a reference
that was handed on through the client, the call goes back the way the
question came, and the brief's chain is enough.

P4 alone has a cheap way, under any option: a `#call` may name, beside a
question, a promise that its sender gave and this side waits for. Both
numbers are of the one connection. By its letter it is against rule 3,
"what a peer can claim is what this side gave it": the promise's number is
the peer's own. What it lets in is only a call of the peer that this side is
waiting for, while it waits for that promise. Rule 3 would have to say so.
It does nothing for P3, where the call back does not pass the client.

**A. Say it, and leave it to the limit.** No code.

 - *Mends* none. P1, P2 and P3 answer today and would stand; P4 stands as
   it does now.
 - *Price*: a user waits the limit, 30 seconds unless they gave another,
   and gets `TimedOut`. Meanwhile O's line is held for every other client
   of O, which is new: today only one connection's callers would wait. Over
   a pair the text does not say what stands (above). Rule 2 is then to be
   written narrower.
 - *The way round*: for P1 and P2, mark the called method
   `<remote: #noLine>` or use the class of rule 5, and the writer has to
   know that three sides are there. For P3 and P4 the client can also wait
   first: `r <- echo: inner value`, where no method of the object has begun
   (see D's first paragraph).

**B. A number nobody can guess, for each question O asks.** The side that
has the line makes it when a served call asks somebody, and keeps it in a
table with that question. Each call sent on carries it, through every side, and
a call that comes back with it is part of that call's chain.

 - *Mends* P1 and P2. *Leaves* P3 and P4: `echo:` asks nobody, so there is
   no number, and b was asked before `echo:` was sent.
 - *How long a number is good*: rule 2 lets a call in "when the awaited
   answer needs it, and only then". A call may ask two things and wait for
   one, and may ask again when the first is answered. So a number for the
   whole call is too much: whoever was asked first could come in while the
   call waits for somebody else. It is **one number for each question**, and
   two things hold together. The number is looked up to the question, and the
   question is checked against what is awaited, as `needsAnyOf:` does today;
   that check is what holds rule 2, and it is needed even if the number ends
   early, since two questions can be out at once. And the number leaves the
   table with its question (`takeQuestion:`, under the connection's lock
   already), so that an old one names nothing and the table does not grow.
   The check costs what it costs today, a walk of the awaited promise's
   sources. Ending with the question costs one removal. A number for each
   question and not for each call costs one more random number for each
   further question of a call.
 - *What a peer can do with one*: while its question is awaited, call O past
   the line, and hand that on to whom it likes. It gives no reference to O and
   no method that is not marked: only the place in the line. Whoever was
   asked can do that today over its own connection, also for somebody else
   by passing the call on; new is that the other can come by itself, and
   that all sides of a chain can see that their calls belong together.
 - *Price*: 16 bytes a call for each side above that has a line, so a chain
   of n sides carries up to n of them; a table and its clean-up at every end
   of a question; and random bytes, which the kernel has no source of. They
   have to come from the system's cryptographic generator and from nothing
   written in Smalltalk. `arc4random_buf` is that, and the VM's own code calls
   it on both systems (`Platform/Files.swift`, `LinuxFiles.swift`; the pairing
   token in `KajoDev/Server.swift`). By reading a C binding of it would do
   with no change to the VM; not tried, nor whether every host allows it.

**B2. The same, and for every call, made by who sends it.** The number is
the name of the call. **It is against rule 3**: the client makes the name
that lets calls in, where rule 3 lets a peer claim only what this side gave
it. A call carries its own and those of the calls it was
sent from; a promise given as an argument goes with the name of the call
that it is the answer of, and with the names of what that call was sent to
or given. A call comes in when it carries a name that the one in the line
waits for, be it a question's or an argument's.

 - *Mends* all four. In P3 b's call carries the client's name for it, and
   the client gave `echo:` the promise under the same name.
 - *Leaves* an argument whose promise is no call's: one that a task of the
   client settles has no name, and what the task asked carries none that
   the argument could be given with.
 - *What a peer can do*: what it can under B; and who gives an argument
   says which calls may come in while that is waited for. It can hold that
   wait for ever anyway by not settling the promise.
 - *Price*: B's, but on **every** call, also of a client that is in no
   line, since nobody knows at the send whether its promise will be given
   to somebody later. So 16 bytes and a random number a call at the least,
   and the calls at home pay it too. And rule 3 rewritten.

**C. Who was asked says so.** A call to O stands in the line under a number
that its sender made. Its sender tells the side that asked it that the call
is part of that question, that side tells the next, and O's side matches
the word with the call. Nobody gets in on a number alone: each step is said
by a peer about a question it was asked. **The place in the line can be
passed on here too**: whoever was asked can vouch for any call, a
stranger's as well, and O's side cannot tell.

 - *Mends* P1 (the client says it over the first connection) and P2 (C to
   B, B to O's side). *Leaves* P3 and P4 as it stands, since nobody asked on
   O's behalf. To mend them a client would also have to be let say "this
   call is part of the promise I gave you"; and in P3 b's side would have to
   tell the client of a call that it makes at home.
 - *Price*: a message a side for each call that leaves for a stranger, sent
   before anybody knows whether the call will stand; with P3, one for each
   call at home that a served call makes. A race between the word and the
   call, each of which may come first. And the random number all the same,
   since a second caller could use C's. It is the most to build, and the
   most to model.

**D. While a call waits for an argument, others come in.** **Neither form of
it below is offered.** Each was broken by a program that plain rule 1
answers. What every form so far lacks is that this side does not know which
calls the awaited thing needs when that thing is not a question it asked: an
argument, or what a block waits for by itself. The argument's case is part
4's to design, with the model. Until then P3 stands, and `value` is the way
round where no method of the object has begun. Where one has
(`testAnArgumentMadeBesideAMethodThatHasBegun` with `value` first, run by the
fifth reading in the copy with one line: it stands with 1, 2 and 8 workers)
the call back comes from home with nothing that says it belongs to the
method's question, which is P1's and P2's kind and not an argument's: by
reading B mends it, and nothing of part 4's does. What follows is what is
known, so that nobody has to find it again.

No number and nothing said by a peer. The wait for an argument comes before the method
begins (`RemoteCall>>run`), and the idea was that a call which comes in there
finds no half-changed state and that only the order is at stake. It was tried
in the plainest form: that wait steps aside as any other does, and while the
innermost call that stands aside is one, calls of other connections and of
home come in (`one-line-argument-open`).

*What the run showed*: P3 answers, and so does
`testAnArgumentWhoseMakerCallsBackAtHome`. P1, P2 and P4 stand as without it.
`RemoteTest` and `RemoteProgramsTest` read as without it. None of those
programs nests the two waits, and the review's third reading did. **As tried
D does not hold what it was said to**, in three programs, each green with one
line alone and red with D (`runs/one-line.txt`):

 - *A stranger beside a method in its middle*
   (`testAStrangerBesideAMethodThatHasBegun`, red class). A method has begun
   and waits; its own call is let in and waits for an argument; now the
   innermost is one that has not begun, and a stranger comes in.
 - *A connection's order is lost* (`testOrderWhileArgumentsAreWaitedFor`). The
   first connection's call waits for an argument, one of the second comes in
   and waits for its own, and then the first connection's next call comes in
   and runs before the one sent before it.
 - *A program that plain rule 1 answers stands*
   (`testAnAnswerIsAnArgumentOfTheOtherClients`). The second client gives the
   object the answer of the first one's call. Its call comes in and waits for
   that answer; the first call has its argument and wants its place back, and
   stands behind it. Nothing but the limit ends it.
   `testABlockWaitsForTheOtherClientsAnswer` stands as well.

*The second form.* A design of part 1's; the review's fourth reading tried it
roughly. The cause of all three is that
a call which waits for its arguments is in the stack `aside`, as if it had
begun. It must not be: it has no turn yet. It stays in the line, at its place,
marked as not ready, and takes no turn until its arguments are there. A turn
goes to the first call in the line that

 1. is ready,
 2. has no call of its own connection before it in the line, unless rule 2 or
    rule 4 lets it in, and
 3. is needed by what the innermost waits for, whenever any call stands aside.
    Every call in `aside` has begun then, so the innermost is enough.

*The order then*: each connection's calls begin in the order they were sent;
those of different connections begin in the order in which they are ready, and
not in the order they reached the object. By reading, the three programs
answer: the stranger waits by 3, the second call of one connection by 2, and
the first client's call stands behind nobody. P3 answers; P4 does not, by 2,
without the cheap way.

 - *Price*: rule 1's "in the order they reach the object" becomes "in the
   order they are ready". A call whose argument comes late is passed by any
   number of others, and each of them holds it up for as long as its method
   has the line.
   The wait for arguments moves from the call's own Process to before its
   turn: something has to hear that the last one has come, and to give the
   turn from there. Finding whose turn it is looks at the connections of all
   that stand before, where today it is mostly the first.
 - *Not known*: what it costs, above all with thousands in a line; what
   becomes of a call whose argument breaks, or that is cancelled, before its
   turn, where today its own Process does all that; whether every call at
   home, which is all one connection, is helped at all; whether calls that
   wait for one another's answers in a ring, which stand under rule 1, still
   have a text that says so.
 - *What is known against it*, from the review's rough copy with one line for
   an object (`review4/k/d2`, `review4/out/`, 1, 2 and 8 workers; nothing of
   its cost, of cancels or of an argument that breaks was tried there):
   - **It makes a program stand that plain rule 1 answers**
     (`testABlockWaitsForTheOtherClientsAnswer`). The first client's call
     waits for its argument. The second's has all it needs, begins, and steps
     aside for its block, and the block waits for the first one's answer.
     When the first is ready, 3 keeps it out: nothing tells this side that
     the block needs it. Only the limit ends it. By reading neither B nor B2
     mends that: the first client's call carries no number that the second
     waits for.
   - **P3 is not mended when a method of the object has begun**
     (`testAnArgumentMadeBesideAMethodThatHasBegun`): 3 keeps b's call out.
     It stands with one line alone too. With D as tried it answers, in the
     review's runs and in part 1's, and only because of that form's fault:
     a call is let in beside a method that has begun.
   - Plain P3 answers under it, and so do the programs against D as tried
     that were run.

| | P1 | P2 | P3 | P4 | Can a peer get in that was never asked? |
|---|---|---|---|---|---|
| The brief's chain, or A | stands | stands | stands | stands; answers by the cheap way | no; who was asked can pass its call on, as today |
| B | answers | answers | stands | as above | yes, while the question is awaited: every call sent on carries the number, so each side that an asked side calls, for whatever purpose, has it, and nobody has to decide to hand it on |
| B2 | answers | answers | answers | answers | yes, as under B; and for an argument, whoever has the name of the call that makes it |
| C | answers | answers | stands | as above | yes, when somebody who was asked vouches for it |
| D, as tried (not offered) | stands | stands | answers; where a method there has begun too, but by the very fault that lets a stranger in | as above | yes, anybody who has the object, **also beside a method that has begun** |
| D, the second form (not offered) | stands | stands | answers, unless a method there has begun | as above | yes, anybody who has the object, but only while no method there has begun |

None of these gives a reference or opens a method that is not marked. What
is got is the place in the line.

Between sides of one image, as all are today, the chain could also be the
calls themselves as objects, with nothing to guess. Then a program in one
image answers that stands over a wire, which decision 153 turned down for
D10. It is named and not offered.

The builder's opinion, not built: P1 and P2 decide whether rule 2 stands as
written, and P3 whether rule 4 does; they can be answered apart. P4's cheap
way is worth having under any answer. P3 is for part 4, and not for a choice
now: neither form of D holds, and B2 is a price on every call. Between A and B
there is no wire yet to carry a number, and B fits beside the brief's chain
later with no change to it.

### Whether the line wants a model

Yes, a small one, before part 2. Under one connection's lock every step of
a line is whole today. With two locks these are not, and each has a window
of a few sends that two connections under load meet by chance or never:

 1. **A turn that is lost.** One connection's Process takes another's call
    as the next and gives the locks back; that connection ends, or cancels
    the call, before it is started. If nobody passes the turn on, the
    object stands for every client, and no limit mends it: the call it
    waits for is gone. Its second form: the Process that *took* the turn
    for the other ends before it starts it. An ask cannot do that today in
    `leaveLine:`, `step:asideFor:` or an `over:` heard through `hearOfEnd:`,
    since those steps are exit blocks. `RemoteConnection>>cancel:` is not
    one: it sends `over:` for what it starts in the reader's Process with no
    exit block round it, and is safe today only because nobody is given the
    reader's Process to ask. The model names that path. A Process that dies
    where it stands can do it anywhere (`seeOut:` is there for such deaths).
 2. **Two lines for one object.** The last call leaves and drops the line as
    another connection finds it. Two calls overlap once, silently.
 3. **A wait that begins as its call arrives.** The call that comes back
    enters between the question and the step aside, or as the waiting one
    takes its place back.
 4. **A cancel of a call that is being given its turn**: ended by one
    Process and started by another.
 5. **A connection that ends while its call is inside.** The call is asked to
    stop and its exit blocks still run. If it is taken out of the line with
    the connection, and not when its task has ended, the next client's call
    begins beside them. It may be the one that runs or any of those aside.

A test shows one of these when a hook holds a Process in the window, and
only for the windows somebody thought of. The claims are short: no two
inside but for the waited chain; a line with somebody waiting and nobody
inside does not rest; each connection's calls in order; a line is in the
table exactly while a call uses it; no deadlock. Two or three connections,
two objects and four calls are enough, on `ModelKit`, by interleavings
only, as the task group's model. Each rule off must break a claim. It does
not need the chain's numbers ("needed" can be given), the two tables of a
connection, or the group.

### Expected results that move

The kernel's count of tests: 501 to 523. No table of tests names them (a
test missing from `KernelTestParts.measuredSeconds` is weighed as the mean).
The ceilings of `scripts/native-check.sh` are not touched; the text grows by
two test classes and was not read.

Later parts move these, and part 1 does not:

 - **Part 3, with the format of a `#call`'s chain.** Three tests write or read
   it as an array of numbers and have to be written again with it:
   `testAChainOfNumbersThatNameNothing`, whose second half would be red for
   the format and not for the rule, and the red
   `testAChainWrittenBeforeTheQuestion` and
   `testAChainWithAnotherConnectionsNumbers`, which could turn green because
   the old form means nothing any more. Of the older ones
   `RemoteTest>>testAnotherConnectionsNumbersAreNoChain` reads
   `RemoteCall>>chain` as an array.
 - **Part 4, if a call without its arguments waits in the line and not
   aside.** `RemoteLineTest>>awaitOneIn:` looks for a call that is active or
   aside, and would wait until the ceiling, for a reason that has nothing to
   do with the rule. Under the second form of D two tests did
   (`testOrderWhileArgumentsAreWaitedFor`,
   `testAnAnswerIsAnArgumentOfTheOtherClients`; both pass when it also looks
   at `waiting`). By reading the same holds for
   `testAnArgumentMadeOverTheOtherConnection`,
   `testAnArgumentWhoseMakerCallsBackAtHome`,
   `testABlockWaitsForTheOtherClientsAnswer` and the red
   `testAnArgumentMadeOverAnotherConnection` and
   `testAnArgumentWhoseMakerCallsBack`. The red
   `testAStrangerBesideAMethodThatHasBegun` waits for `waiting isEmpty`, which
   would never come, and then ends in "index 13 out of bounds" (the value of a
   call that was never sent), which hides why.
 - **Rule 6, with the text of a limit and of `waits`.** `RemoteProgramsTest`
   compares them whole: `testLaterPromise`, `testLongPollInLine` (two) and
   `testTwoMeet`.

### Run

On the sources of 68b8a627: the whole kernel, 523 of 523, with 1, 2 and 8
workers (`runs/all-w1.txt`, `all-w2.txt`, `all-w8.txt`). Through a serving target with
two workers `RemoteLineTest` passes, 22 of 22 (`runs/serve-w2.txt`). The canonical
form: `scripts/canonical-tonel.sh --check` lists nothing. Not run: `just
check`, any gate, any sanitizer, any seeded build.

After that, by the main session (03ba5ebe and the commit of this
section): `testEachConnectionKeepsItsOrder` waits for every one of its
calls, and `aside:orSay:` makes an error of its block the test's at once.
Five review readings were made (step 4a); the fifth found nothing that
must be fixed.

## Decided after part 1 (2027-01-02)

By the main session, on "As measured" and the five readings. What the
build agent may overturn is marked; it says so first, with a reason.

### The chain: option B

The owner, to the three-sided chain's question (should a call that
comes back by way of a third party carry a secret number that lets it
in, or wait until the limit): "secret token sounds good, just make sure
it uses proper crypto for generation". So option B of "The three-sided
chain, for a decision", as written there, with these:

 - **The number is 16 bytes from the operating system's cryptographic
   generator**, the one the development protocol's token is made from
   (`arc4random_buf`; `Sources/KajoDev/Server.swift`,
   `Sources/KajoVM/Platform/Files.swift`, `LinuxFiles.swift`). Not a
   counter, not a hash of anything, not a generator written in
   Smalltalk or seeded in the image.
 - **It is reached by a primitive, through `Sources/KajoVM/Platform/`**,
   and not by a C binding: remote calls must work where calling C is
   off and in a release image, whose table of C functions is fixed.
   This amends "Nothing in the VM changes": it is the one change in
   the VM the module has (bytes into a new ByteArray), it is said first
   in the hand-back, and it owes what every new primitive owes (a test
   that fails without its rule, its row in `docs/INVARIANTS.md`). What
   a seeded build does there is read and said: the seeded platform
   replays a run, and a number from the system would not replay.
 - **One number for each question, made by the side that has the line**
   when its served call asks. It is looked up to its question, and the
   question is checked against what the call in the line awaits, every
   time; it leaves the table with its question. An old number names
   nothing. A number is never made twice.
 - **A number is compared whole** and found by a table, not by a walk
   that ends early. One that names nothing makes its call wait like any
   other, with no word to the peer that it was wrong.
 - **It is in no text**: not in a `TimedOut`'s words, a transcript, a
   printString, a log or a test's print. A test that needs one reads
   it from the object.
 - **A saved image** holds none that is good after it is resumed, or
   the part says what it holds and why that is safe.
 - **B2 is not built.** It is against rule 3, and it lets any caller
   back into an object at every wait of its own call, asked or not.
 - Rule 3 then reads: what a peer can claim is what this side gave it,
   and the number is what this side gave. Every call that an asked
   side sends on carries the number while the question is awaited;
   that is said in the class's comment and in CALL-8's words.
 - A wait for an answer over another connection steps aside, which it
   does not today (`RemotePromise>>whileWaiting:`); the step goes to
   the call's connection.

### The argument's wait: not decided, and not built unasked

P3 and P4 are not reached by a number. Option D is closed: both its
forms were broken by programs. What every form lacks is the same: when
a call waits for something that is no question of its own (an
argument, what a block waits for by itself), this side does not know
which calls that thing needs. The part for rule 4 designs it first,
with the model and before any code, and hands the design back with its
programs for the main session and the owner: it changes what rules 1
and 4 promise, so it is not built on a recommendation. Until then rule
4 is built for what this side can know (a wait through a group, whose
calls this side sent), P3 and P4 stand until the limit and say so, and
`value` before the send is the user's way round where no method of the
object has begun. The cheap way for P4 (a `#call` may name a promise
its sender gave and this side awaits) is part of that design and is
not built before it.

### The model comes first

A small model of the line is owed before any change under
`kernel/Remote/`, as "Whether the line wants a model" has it:
`ModelKit`, by interleavings, two or three connections, two objects,
four calls; the claims and the five windows named there (the first
with its second form and `cancel:`'s path), and each rule taken out
must break a claim. It lives in `models/` with its page in
`docs/models/`, and it changes in the commit that changes the protocol
it models.

### The order of the parts

Rule 1 alone makes eight committed programs stand that answer today,
so the line does not come first. The parts are now:

 2. The model of the line. Stop for the main session.
 3. The chain made by this side, with the number (rules 2 and 3), on
    the lines as they are. The tests that write or read a chain as an
    array are written again with its format ("Later parts move
    these").
 4. The waits that stand aside (rule 4), as far as decided above, and
    the design for the argument's wait. Stop for the main session.
 5. The line per object (rule 1), entering under the connection's lock
    also for a call to an answer not yet known; a connection that ends
    takes its waiting calls out of every line, and one that is inside
    leaves when its task has ended. The lock order as "As measured"
    has it: connection, then table or line, then nothing.
 6. The class whose calls give the line up (rule 5).
 7. The cost. 8. The texts.

The builder may order 3 to 5 otherwise, with a reason. What binds: no
commit leaves a committed test red, and the red class's tests move
into `RemoteLineTest` as their rules are built, with the tests'
ceiling and not 1000 ms.

### Rule 6's text

"As measured" found that the limit's text cannot name who has the line
from the asking side. What it can say without a new message is decided
with the texts, said first if it is less than rule 6 asks.

## As modelled (part 2, 2027-01-02, on d58dd98b; rounds 6 to 9 on 75c6dc95, rounds 10 to 13 on ba4009a1)

The protocol, its model and the results are `docs/models/remote-line.md`;
the model is `models/Sources/RemoteLineModel/`. Nothing under `kernel/` or
`Sources/` is changed. What is said of today's code is by reading, unless a run
is named.

### What is not known, and what did not hold

 - **Not known, or the owner's to decide.** In 2 to 4 a call stands until its
   limit today, with one connection. None is mended, and their programs are in
   no test of the repository.
    1. **The wait for an argument** (part 4, the owner's): P3 and P4, "The
       argument's wait" above, run in part 1: P4 stands today, and P3 will when
       an object has one line. This side does not know which calls the argument
       needs.
    2. **An earlier call that needs a later one's answer** (the owner's, one
       question with 1 and 3), which somebody else sent and which stands behind it
       in the same line. The kernel lets in only a call that was sent for the
       waiting one, and that the awaited promise leads to. Three programs. *A call
       asks the value of a promise that an earlier call of the object left, and
       the call of that promise stands behind it*: 3 launches of 3, run by the
       main session. Here the awaited promise names the needed call, and option
       B's number would too: only "sent for the waiting one" keeps it out. *A
       block that the earlier call waits for asks the later one's value*:
       `TimedOut`, run once by the main session; no number says that it is needed,
       option B's neither, and over a pair, as it was run, no record of this
       side names it (at home the block's call is this side's, and its `waitsOn`
       names the later one: by reading). *The block sends
       to the later one's answer and waits for that*: 3 launches of 3, the main
       session's, also with decision 174's change; no number says it here either,
       but this side does know, since what was sent is kept with the call that
       makes the answer.
    3. **A promise found in an answer** (part 4, decided with 1). It is a plain
       `Promise`, which has two halves. *A wait for it does not step aside*, so
       the calls it needs stay out: a method that takes two promises out of an
       answer and asks both values, 6 of 6 `TimedOut`. Stepping aside alone
       would not mend it: a plain `Promise` has nothing that tells the line what
       it needs. *And a call sent to it does not lead to the call that makes
       it*, though that one was sent for the waiting call: 6 of 6. Over a pair
       the second has another cause: the send goes by the local connection, and
       the wait does not step aside for that; **part 3 should expect it to stay
       red**. By reading option B mends neither, since the maker carries the
       number of a question that is answered. This side can know the maker, but
       for a promise that came as `#later`: the promise is the one that the call
       making it keeps (run once by the main session). Both halves by the sixth
       reading of the model, at home and over a pair, and again by the main
       session.
    4. **The dead leader** (part 5, or a mend before it): a Process that dies as
       it leads the wait of its connection's group leaves the other calls of that
       connection that wait there asleep: 3 of 3 by the sixth reading, with
       `primTerminate`, and again by the main session; with the leader alive the
       other call answers. By reading, who waits for the group does not find the
       dead one either.
 - **A method that waits for its own send to its own object stood, with one
   connection, mended since (decision 174)**, and so did one that waits for a
   call it sent to the answer of such a send. The line looked at the numbers the
   arriving call was sent for, and not at its own.
 - **Not known**: what the locks cost; whether one lock for the table and
   every line would be cheaper (its claims hold, by reasoning); a wait with
   more than one Process in a call, and a wait in an exit block, which the
   model does not have.
 - **`admit:` had a fault, with one connection, mended since (decision 173).**
   While an outer call wanted its place back (`returning` was not empty) it
   refused a call that the innermost waited for, and nobody looked again. A
   kernel test makes the order
   (`RemoteLineTest>>testCalledBackWhileAnOuterCallReturns`).
 - **A connection that ends has to look for its dead.** `shut:` stops its
   group and nobody waits for it, so a call whose task died of a VM error is
   never over. Today its line goes with the connection; with one line every
   other client stands. `start:`'s second look has the same hole, also for a
   task that dies after it. A wait for the group does not find a dead leader (4
   above).
 - **`arrive:` needs the exit block as much as `cancel:` does.** Each message
   is to be taken whole.
 - **A call can enter a line after its connection has ended**: `settle:` and,
   at home, `arrive:` have to read `closed` inside the lock. "As measured" has
   the end take its waiting calls out, and these come after that. A call that
   waits for an answer at the end stays with the call that makes it, as today,
   and is over with that one.
 - **"Each connection's own order is kept"** (rule 1 of "The rule") is not so
   for a call sent to an answer. It takes its place when the answer is known. A
   later call that the same connection sends straight to the object that the
   answer turns out to be may begin before it, today too. That sentence of
   rule 1, and CALL-7's row when part 5 writes it, must say so.
 - **"Started by its own connection"** holds for the end of a call too: a
   call that is given its turn and is not to run is settled by its own
   connection, not by that of who gave the turn.
 - **The connection's lock is not needed** to step aside, to step back or to
   leave. "As measured" has the step go to the call's connection; for the line
   alone it need not take that connection's lock.
 - **Not held by the protocol**: a Process ended where it stands as it gives
   the turn on stops every client of the object, where today it stops one
   connection's. And a call asked to stop in its wait runs its exit blocks
   beside the call it let in, as today. And a call can begin after its
   connection has ended, in the step between "ended" and the stop of the group,
   as today; it is stopped at once.

The rest of the sketch holds: the order "connection, then table or line, then
nothing"; the count of users; entering under the connection's lock; a call
that has begun leaves when its task has ended.

### Chosen

The line in a table of the image, with a lock for the table and one for each
line; the turn given inside the line's lock; who gives it starts the call, for
whichever connection; a cancel and an end take a waiting call out in the step
that finds it. The reasons, and what each other choice breaks, are in the
page.

### Claims and rules

Eight claims, the brief's five and three more: a call begins once at the most
and ends once; a call of a connection that has ended stands behind nobody; and
a call that nobody ended is answered. They hold in 52 configurations, the
largest of 791 796 states. The five windows are each reached. Each rule taken out breaks a claim,
but for nine sentences that are not rules by themselves; the page lists them,
with the pairs of which one is needed.

### For the later parts

 - **Part 3 must keep four things.** The arriving call's **own number** counts,
   beside those it was sent for. A wait can tell **every call made for its
   question, however far in**: a call carries the numbers of every question it
   was sent for, and not that of the last only. **Only the innermost** lets a
   call in (`onlyTheInnermostLetsIn`). And **only a call sent for the waiting one
   comes in**, as today, so that part 3 changes nothing in who comes in at home
   and within one connection: option B's look-up of a number to its question,
   checked against what is awaited, keeps a "sent for" test beside it until the
   owner has answered 2 above. That question is with the owner since
   2027-01-02 (`docs/OPEN.md`).
 - **The tests part 3 owes, with its own format, and the fault each is red
   with** are a table of eight in `docs/models/remote-line.md`, "What part 3 must
   keep". Three are in the repository in today's format, and five are to be
   written. The call back through a second object, two deep, shows a call that
   carries none of the numbers it was sent for, and **not** one that carries the
   last only: for that a question has to lie between (a asks b, b asks c, c asks
   a; or a block that the first call asked sends the middle one, which has left
   the line). **The first six have every call at home**, or the call that comes
   back takes another line and answers whatever the numbers say; the two deep one
   shows its fault over one connection too. That only the innermost lets a call
   in is shown over one pair. The eighth shows that **a wait over another
   connection steps aside, at the call's connection**: it is red today, and no
   other test, committed or red, fails for the lack of that step alone. Not a
   method that takes the promise out of an answer and waits for it itself: that
   wait does not step aside (3 above). Part 1's red
   `testAThirdSideCallsBackThroughTheSecond` is to turn green. Over two
   connections the kernel's numbers tell nothing today, and part 3 builds it.
 - **Part 3 writes CALL-8's row again**, for its numbers and for waits over
   another connection: which waits let a call in, that it was sent for the
   waiting one, that the awaited promise leads to it, and that only the innermost
   lets in. The row's present words are the main session's of 2027-01-02
   (4d31f55a), for the kernel as it is.
 - **Part 4**: a call in the line that has no turn yet needs a mark under the
   line's lock, a step "ready" that gives the turn, and a look at the step
   between taking a waiting call out and its leaving, which gives the turn. 2 and
   3 above are decided with the argument's wait; whether a wait for a promise
   found in an answer steps aside is as open as that one, and the line would have
   to be told the maker too. A wait through a group needs more than one wait for
   a call, and the calls that its tasks send carry no number today. Each changes
   the model in the same commit. The class comment of `RemoteObject` names two
   waits that let nobody in, an argument's and a group's: a promise found in an
   answer is a third, for part 4 or the texts of part 8.
 - **Part 5 owes these rows** in `docs/INVARIANTS.md`: CALL-7 written again
   (one line for an object, for every connection and home, and the order
   there); CALL-15 (an ended connection's waiting calls leave every line at
   once, one that has begun leaves when its task has ended, none enters after
   the end; but "no call of a line begins" says more than holds: one that was
   started as the connection ended may begin, and is stopped); CALL-16 (also
   when the connection ends, or the cancel came before
   the task was written down). New ones: a turn that was given is started or
   given on, whoever is asked, cancelled or closed; a call is ended only for its
   own connection's end (one client's end drops no other client's call); leaving
   and giving the turn are one section of the line; a line is in the table
   exactly while a call uses it; the order of the locks. CALL-8 is part 3's
   (above).
 - **Part 5 owes tests** for the findings above and for window 5 with `seen`
   looked at, as "As measured" has it.

## For part 3, from part 2's last reading (2027-01-02)

The ninth reading of the model's page was the last (the model had
three readings in a row with nothing to fix in it). What it found
false of the kernel as it is was mended in the page, in this brief and
in CALL-8's row. What it found about what part 3 should build and test
is here, with what the main session ran for it in scratch copies of
`kernel/` at ba4009a1. It is not closed: part 3's prompt is written
from it, and part 3 is read on its own.

### The programs that exist, and what each showed


In `~/kajo-scratch/line-per-object/review12/RemoteLineReview12Test.class.st`
(with `fault-nearest.txt`, `fault-any-aside.txt`):
 - `testThreeDeepAtHome`, `testTheMiddleOneHasEnded`,
   `testTheMiddleOneAnswersWithAPromise`: green as the kernel is; red
   (`TimedOut`) with a call that carries its own number and the last
   question's only. `RemoteProgramsTest>>testCalledBack` stays green
   with that fault.
 - `testOnlyTheInnermostLetsIn`: green; red ("Expected 1 but was 0")
   when any call aside lets in.
 - `testAnEarlierCallWaitsForALaterOnesValue`: green, asserting
   `TimedOut` (a program that stands today).
 - `testThisSideHasTheMakerOfAPromiseInAnAnswer`: green.

In `~/kajo-scratch/line-per-object/review13/` (two classes):
 - `testAwaitsWhatAnEarlierCallSent`: green 3 of 3, asserting that the
   awaited call stands. With the first condition of
   `waitsForItselfThrough:` taken out it errors ("the collection is
   empty": the call was let in). It pins what the owner may change:
   say so in its comment.
 - `testAsksOverAnotherConnectionAndIsCalledBackByItsOwn`: red 3 of 3
   today (`TimedOut`). Part 3 turns it green.

In `~/kajo-scratch/line-per-object/review14/` (two classes, three
faults):
 - `testCalledBackForAQuestionThatIsAnswered`: green today. **The
   ninth reading's first finding rests on it**: a method does
   `((b <- begin) <- finish) value`; `begin` asks a third object to
   call back later, keeps that promise and answers; the call back
   comes after `begin` has answered. Today it is let in because
   `needsAnyOf:` compares the `id` of the promise of `begin`, which
   stays after its question is answered. By option B's words in the
   brief ("it leaves the table with its question. An old number names
   nothing") it would stand. **Part 3's prompt must say which reading
   is meant**: the number is read as the call arrives and what it
   named is kept (the question and the call that asked), and the walk
   goes from question to call to question through objects, as "As
   measured" has it. This test is owed, green before and after.
 - `testAnotherQuestionsCallStaysOut`: green today; red ("Expected
   #(1 #(#asks)) but was #(0 #(#asks #came))") with the second
   condition taken out. A call may ask two things and wait for one;
   who was asked first stays out. This is the reason for a number for
   each question and not for each call.
 - `testTheStepGoesToTheCallsConnection`: red today (`TimedOut`). With
   `fault-step-at-the-promises.txt` in part 3's kernel it is to be
   red where `testAsksOverAnotherConnectionAndIsCalledBackByItsOwn`
   is green: the eighth program of the page's table does not show its
   second fault (the step sent to the promise's connection), this one
   does.

### What no committed test holds today

With the first condition of `waitsForItselfThrough:` taken out
(`aCall chain includes: id`), and again with the second
(`needsAnyOf:`), every committed remote test passes: `RemoteTest` 76,
`RemoteProgramsTest` 15, `RemoteLineTest` 24, with 2 workers, one run
each. CALL-8's row names tests that hold neither condition alone, nor
"only the innermost lets in". The three programs above that hold them
go into the repository with part 3.

### For the prompt

 - The table of owed tests on the page has eight rows; with the three
   above it has eleven. Each names the fault it is red with.
 - Part 3 keeps the "sent for" condition, and says in one place where
   it is, so that the owner's answer changes one line.
 - Three comments under `models/` give the single, older reason why a
   needed call is kept out (on `numbersOf` and
   `whoMakesTheAnswerStandsBehind` in `Configurations.swift`, on
   `WhoNeedsWhom` in the tests): they follow with part 3's change
   there.
 - Where the table of numbers lives and where its lock stands in the
   order: a number made with a question at home comes back over a
   pair, so its look-up crosses connections, and nobody holds two
   connections' locks. Neither the brief nor the page says it.
 - The new primitive for 16 random bytes through `Platform/`, with its
   INVARIANTS row and what a seeded build does.

## Decided after part 2 (2027-01-02)

By the main session, on "As modelled" and the nine readings. What the
build agent of part 3 may overturn is marked; it says so first, with a
reason.

 - **Part 3 changes nothing in who comes in at home and within one
   connection.** Every program that answers today answers after it,
   and every program that stands today for a reason other than the
   lost chain stands after it. Part 3 gives the line, across
   connections, what the chain of integers gives it within one.
 - **A number names its question's promise for as long as that promise
   lives**, and not only while the question is open. This amends "it
   leaves the table with its question. An old number names nothing" of
   "Decided after part 1": read to the letter, that makes a program
   stand that answers today
   (`testCalledBackForAQuestionThatIsAnswered`, above: the awaited
   promise has the promise of an answered question among its
   `sources`, and the call back was sent for that question). So: the
   number is looked up as the call arrives; what it names is the
   promise of its question and the call that asked; the comparison is
   today's (the awaited promise, or one that it leads to through
   `sources`, is a named one, and the arriving call was sent for the
   waiting one). The table holds the promise weakly, so a number is
   gone with its promise. A number by itself lets nobody in: it counts
   only where what a waiting call awaits leads to its promise. May be
   overturned, with the program that shows why.
 - **The "sent for the waiting one" condition is kept**, in one place
   that the prompt names, until the owner has answered whether what a
   waiting call waits for may come in whoever sent it (`docs/OPEN.md`,
   "With the owner").
 - **The table of numbers is the image's**, since a number made with a
   question over one connection comes back over another. Where its
   lock stands in the order of "As measured" (nobody holds two
   connections' locks) is part 3's to say, first in its hand-back, and
   the model's page follows if the order changes. May be overturned.
 - **The tests part 3 owes** are the eight of the model's page and the
   three of "For part 3, from part 2's last reading", eleven, each red
   with the fault it names. The programs in scratch are material, not
   text to copy unread.
 - **What is not mended by part 3**, and is said so in its hand-back if
   it meets them: the programs under "Does not hold" on the model's
   page, the wait for a promise found in an answer, the dead leader.
