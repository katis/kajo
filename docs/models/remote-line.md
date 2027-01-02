# Model: the line of an object

One line per object, part 2 (`docs/modules/line-per-object.md`),
2027-01-02, before any change under `kernel/Remote/`.
`models/Sources/RemoteLineModel/` (`RemoteLine.swift` the protocol,
`Configurations.swift` the programs and the rules' switches), tests in
`models/Tests/RemoteLineModelTests/`, on the shared explorer (`ModelKit`).
It runs in `just model-check`; alone:

```
cd models && swift test --filter RemoteLineModelTests
```

It is the protocol that part 5 is to build. Nothing of it is built yet:
"today" below is the code of ba4009a1, where a line is one connection's.
What is said of today's code is by reading, unless a run is named.

## What the brief's sketch does not hold

1. **`admit:` could leave a needed call standing, with one connection.
   Mended since (decision 173).** It let nobody in while `returning` was not
   empty. Call 0 waits and lets call 1 in. Call 0's answer comes and it wants
   its place back (`returning`). Call 1 now waits too, and the call that its
   answer needs arrives: it was refused, and nobody looked again. Only a
   limit ended it. When the needed call arrives before call 1 steps aside all
   was well. Call 0's answer has to come without waiting for call 1: whoever
   was asked sent call 1 and answered without asking for its value. The
   condition is not needed (when the innermost wants its place back it has it
   at once), so the rule is to leave it out. A program can make the order, and
   `RemoteLineTest>>testCalledBackWhileAnOuterCallReturns` does: red on the
   kernel as it was, green since. Found by the model (`theOuterReturnsFirst`,
   and the same over one connection); the switch
   `comesInBesideOneThatReturns`, off, is the kernel until decision 173.
2. **A dead call of a connection that ends keeps the object for ever.** A
   task that died of a VM error is found only by who waits for it. A cancel
   has somebody wait (`seeOut:`); `shut:` does not, and no cancel is taken
   after it. Today the line goes with the connection. With one line every
   other client stands. So who ends a connection has a Process wait for its
   group. Two things by reading. What a dead call had passed on is cancelled
   by the group's stop, since its promise is the group's; only a receiver
   with an `eventualSend:withArguments:` of its own, that answers a promise
   it had, is not reached, today too. And **a dead leader**: a Process that
   dies where it stands while it leads the wait of the group (it was in a
   `value`) is not got past by who waits next
   (`RemoteTest>>testACallPassedOnEndsThoughItsPasserDied` says so). Then
   neither this nor `seeOut:` finds it, and the other served calls of that
   connection that wait in the same group are not woken by their answers
   either, today. It takes `primTerminate`, the bound of `terminate` before
   the wait's exit block has run, or a VM error inside the wait; an ordinary
   `terminate` clears the leader. It is a fault of today's code, with one
   connection, and not mended. Shown by a run: a served call that leads is ended
   with `primTerminate`, and a call to another object of that connection that
   waits for an answer ends with `TimedOut`; with the leader alive it answers
   (the sixth reading's program, 3 launches of 3, and again the main session's;
   not in the repository). Part 5, or a mend before it, has to look at it.
3. **`start:` has the same hole.** A cancel that comes before the task is
   written down is seen by `start:`'s second look, which cancels the task and
   has nobody wait for it. If the task has died by then, or dies after that
   in its exit blocks, its call stands.
4. **`arrive:` is as open as `cancel:`.** The brief names `cancel:` as the
   path with no exit block round it. `arrive:` admits a call, gives the lock
   back and starts it with none either. Each message is to be taken whole.
5. **A call can enter for a connection that has ended**, in two ways.
   `settle:` of a call that runs on after the end enters the calls that waited
   for its answer, on every connection. And the reader looks at `closed` before
   the lock, and `arrive:` does not look again inside it: that lets a call in
   **at home only**. Elsewhere `shut:` has emptied the tables in the step that
   wrote `closed`, and the message finds no object; a message of the local
   connection has the object itself (`#local`) and makes a new export. They
   then stand behind another client's call, after the end has taken its waiting
   calls out. Both are to look inside the lock. Each look is needed by itself
   (`enteringLooksAtTheEnd`, `settlingLooksAtTheEnd`).
6. **The connection's lock is not needed to step aside, to step back or to
   leave.** The sketch keeps it there. Only the line's lock is needed: with
   the connection's taken away every claim holds. To enter it is needed.
   That is one lock less at each end of a wait.
7. **A call that was asked to stop in its wait runs its exit blocks beside
   the call it let in**, and a call it needed may still come in until it has
   left. So it is today. It is "the waited chain" by the letter of rule 1;
   see "Does not hold".

## What it models

One to three connections, of which one may be home; one or two objects; up
to four calls. An eventual send at home is a message of the local loop, with a
reader, a lock and a group like any other. In the protocol home differs in
nothing but its name; in today's code it does when it ends (finding 5).

The Processes are the reader of each connection, the task of each call, a
Process that waits for a cancelled task which may be dead, and those outside
that end a connection or ask a Process to stop.

All state is written under a lock, and read under it but twice. The reader
looks without one whether its connection has ended, as it takes a message:
`arrive:` looks again inside it, and a cancel after the end does no harm. And
`start:` looks without one whether a call is to run: an end that it misses
stops the group, so the spawn starts nothing or the task is asked, and a
cancel that it misses is seen by the look under the lock that follows. What
both read only goes from no to yes. So the model is one of interleavings and
does not use `ModelKit`'s memory model. A step is one critical section of the
table or of a line; the piece of a connection's critical section between two
of those; one ask; or one turn of a method. Taking a connection's lock is one
step with the first thing done under it, since nobody can see the time
between. Where an exit block begins with a lock, its beginning is in that step
too: an ask that lands while the Process waits for the lock cuts the block
here, and not in the kernel. With the two apart the claims held as well, in
the 43 configurations of the time that were small enough (the fifth reading's
run, `~/kajo-scratch/line-per-object/review10/`).

Given, and not modelled:

 - The task group's rules (`docs/models/task-group.md`): a spawn into a
   stopped group starts nothing and tells its end at once; a task reads its
   mark at its first turn; an end is told once, as the task's last act; a
   dead task is found by who waits for it, which is not so after a dead
   leader (finding 2). `group cancel` is one step.
 - **Who needs whom.** "The answer that call 0 waits for needs call 1" is a
   fact of the configuration, and so is when that answer is there: after
   certain calls are over, or at any time. **Need is transitive**: who needs a
   call needs what that call waits for, and, when that one was sent to an
   answer, the call that makes the answer. A test reads every configuration for
   both.
 - **What the line can tell of it** is kept apart (`numbersOf`, which the
   protocol reads; the claims read `needs`, which is what is so). Left empty, it
   is all that is so, and that is what part 3 is to build: in the 52
   configurations it is empty. The tests of what part 3 must keep, and of what
   does not hold, give it less. **The kernel tells less than that today.** It
   lets a call in under two conditions, and both are needed
   (`waitsForItselfThrough:`). The arriving call **was sent for the waiting
   one**: its chain holds the waiting call's number. And **the awaited promise
   leads to it**: what is awaited, or through `sources` what that was sent to or
   given, is the arriving call itself (since decision 174) or a call or question
   that it was sent for. So:
    - **all at home**: a send of the method to its own object, yes; the maker of
      an answer, yes, when the waiting call sent to that answer by the promise it
      had from its own send; a call back through a second object, yes;
    - **all over one connection**: a call back that comes by the connection that
      the waiting call came by, yes. A method's plain send to its own object is
      not such a one: it goes by the local connection, whatever brought the
      method's call, which is the last case below. (One sent to the promise of
      an answer that turns out to be the object goes by the connection that the
      call came by, and comes in.);
    - a call that the awaited promise does not lead to, no, **whoever sent it**;
      and a call that somebody else sent, no, **also when it is the awaited one
      itself** ("Does not hold");
    - over two connections, nothing. A send from a call of another connection
      carries no chain: so it is with a third side, with a call back by another
      connection (`calledBack`, `theOuterReturnsFirst`,
      `calledBackThroughTheOther` as they stand, and others), and with a send at
      home from a call that came over a connection. And a wait for the promise of
      a call sent over another connection than the waiting call's own does not
      step aside. (Where the question left by the waiting call's own connection
      and the call back comes by another, the wait does, and only the chain is
      lost.)
 - **When a call comes.** A call that a wait needs may arrive here before the
   call it is sent for has begun, which the kernel does not make. What holds
   with more runs holds with fewer. All configurations were also run with each
   such call sent after the other has begun (`asSent`), and the rules about who
   comes in are shown broken that way too. In the kernel it is sent once the
   other has asked, a little later than "has begun"; the model has no step for
   the asking, so `asSent` allows a little more still.

## The state

**A line** has `active`, the call that runs or has been given its turn;
`aside`, those that wait, the innermost last; `returning`, those of them that
want their place back; `waiting`, in the order they entered; what each call
of `aside` waits for. All of it is under the line's lock.

**The table** of the image has, for an object, its line and the number of
calls that use it. Both are under the table's lock.

**A connection** has, under its own lock: whether it has ended; its calls;
for each call the line it uses (`export` today), whether it was cancelled,
whether it is over, and its task once `start:` has written that down. A call
sent to an answer that is not known is kept with the call that makes it.

## The locks

**Connection, then table or line, then nothing.** The brief's order holds.
The table's lock and a line's are never held together. Inside them nothing is
asked for: no other line, no connection, no start of a call. A connection's
lock may be held round several of their sections, one after another. Nobody
holds two connections' locks.

## The steps

"Whole" is an exit block: an ask waits for its end.

**A call arrives.** By the reader, whole. Under the connection's lock: has it
ended? (then nothing enters). The call is checked. Sent to an answer that is
not known, it is kept with the call that makes it; to one that is known to be
an error, it is over and does not enter. Otherwise it enters.

**It enters**, its connection's lock held throughout. Table: find the line or
make one, and count the call, in one section. Line: when nobody is active,
and nobody stands aside or the innermost needs it, it is active; otherwise it
goes to the end of `waiting`. What only one further out than the innermost
needs waits too: the innermost is in the middle of its method. After the
locks, if it is active: start it.

**The next one is given the turn**, in the line's section in which another
leaves or steps aside, when nobody is active. The innermost of `aside`, if it
wants its place back, has it, and is signalled. Otherwise the first of
`waiting` that may come in is active from that moment. Whoever gave the turn
starts that call once every lock is given back, at the call's own connection.

**It is started**, whole, as part of what gave the turn:

 1. Without a lock: has its connection ended, was it cancelled, has it
    failed? Then it is over without a beginning, which gives the turn on.
 2. Spawn in the group of its own connection. In a stopped group its end is
    told at once, and it is over as in 1.
 3. Under its connection's lock: write the task down and read whether it was
    cancelled meanwhile. If so, after the lock: ask the task, and have a
    Process wait for it.

**It steps aside**, whole. Line: no longer active, last of `aside`, and what
it waits for is written, all in one section; the next one is given the turn.
Every wait here does so. In the kernel a wait for the promise of a call sent
over the waiting call's own connection does, and no other ("Not modelled").

**It steps back.** Line: if nobody is active and it is the innermost it is
active; otherwise it goes to `returning` and waits for the signal. That wait
can be asked.

**It gives the line up** when it answers with a promise or was passed on,
whole. Under its connection's lock it takes its line out of its record, so
that it leaves once. Then it leaves.

**It is over**, however it ended, whole. Under its connection's lock: if it
is not over yet, its answer goes out, which is an error for every call whose
method did not come to its end, whatever ended it; the calls that waited for
the answer enter, in the order they arrived, or are over with it when it
failed or the connection has ended; its line is taken out of its record.
Then it leaves.
After the locks: start whoever was given a turn by any of this, one after
another and not one inside the other.

**It leaves.** Line: out of wherever it is, and the next one is given the
turn. Then table: one user less, and with the last one the line is dropped.
It may still have its connection's lock for this, or not.

**A cancel**, by the reader, whole. Under the connection's lock: mark the
call. Line: take it out of `waiting` if it is there. After the locks: ask its
task and have a Process wait for it, if it has one; if it was taken out, it
is over, **with an error**: it never came to an end of its own, so what was sent
to its answer is over with it and does not enter. One that still waits for an
answer is taken from the call that makes it, and is over in the same way. One
that has its turn and no task yet is left to whoever starts it.

**A connection ends**, whole. Under its lock: it has ended; each of its calls
that waits in a line is taken out. After the locks: stop the group, have a
Process wait for it, and the calls taken out are over. Calls of other
connections in the same line are not touched, and a waiting call that a cancel
has marked is that cancel's to take out. A call that waits for
an answer is left where it is, and is over with the call that makes that
answer, which ends because its task is stopped. A call that has begun
is left in its line and leaves when its task has ended. One that has its turn
and no task yet is left to whoever starts it.

## The choices, and what the other one breaks

| Choice | Why | The other one |
|---|---|---|
| The line is in a table of the image, counted by who uses it | A block has no variable for it, and `copy` of an object would share it ("As measured"). A call in a line holds its object anyway, so nothing weak is needed | In the object: not modelled |
| The table has a lock of its own, and each line one | Two calls of two objects meet only for a moment | One lock for the table and every line: each run of it is a run of this model with steps put together, so the claims hold for it too. It takes one lock where this takes two to enter and two to leave, and every call of the image meets there. Part 7 can measure it |
| Who gives the turn starts the call, for any connection | It is there, and in an exit block | Hand it to the reader of the call's connection: that reader takes nothing once its connection has ended, or may be asked. The turn is lost (`theGiverStarts`). A new Process for each turn would hold by reasoning; it costs a Process a turn and was not modelled |
| The turn is given inside the line's lock, by making the call active | Nobody else can have it then, and its connection's lock is not needed | Look at the call under its connection's lock first: the line's lock is held while another is asked for, and two stand (`theLinesLockIsTheLast`) |
| A cancel and an end take a waiting call out in the step that finds it | It is then ended by one Process only | See it there and let it leave later, as today: holds only while the mark comes before the look (`marksBeforeItLooks`), a second end does nothing (`settlesOnce`) and `start:` looks before it spawns (`startLooksBeforeItSpawns`) |

## Claims

1. **No two calls inside one object**, but one that a waiting call's answer
   needs beside that call, and so on inward. In every state. A call is inside
   from its method's beginning to the end of its exit blocks.
2. **No turn is lost.** In every state: a line with somebody waiting has
   somebody inside; a call that has the turn has begun, or somebody is to start
   it; the innermost that wants its place back has it when nobody is active;
   and so has a call that the line can tell the innermost needs. At every end:
   a call that the innermost needs is not left waiting, whatever the line can
   tell, and nobody waits behind a Process that is gone.
3. **Calls begin in order.** In the order they entered the line, whichever
   connection brought them, and each connection's in the order they arrived;
   but for a call that one standing aside needs. Those that the innermost's
   wait needs keep their order among themselves (one that only a wait further
   out needs as well may be passed). Calls sent to one answer begin in the
   order they arrived. **A call sent to an answer takes its
   place when the answer is known**, and not when it arrives: one that the same
   connection sends later, straight to the object that the answer turns out to
   be, may begin before it (`anAnswerAndOneBeside`). So it is today, and its
   sender cannot know that the two are one object.
4. **A line is in the table exactly while a call uses it.** No call is ever
   in a line that the table does not have, so there are never two for one
   object. At every end no line is left behind, and no call that is over is
   still in one.
5. **Nothing stands for ever.** When nothing can move, nobody waits for a
   lock and every call that arrived is over, but for one that the
   configuration says stands: that one has begun, and is where its program
   stands.
6. **A call begins once at the most and ends once**, and never begins after
   its end, nor when the call to whose answer it was sent gave none (which is
   read from that call's method, and not from what the protocol has written).
   This one is added to the brief's.
7. **A call of a connection that has ended stands behind nobody.** In every
   state: when one waits in a line, somebody is about to take it out. This one
   is added to the brief's.
8. **A call that nobody ended is answered.** At every end: a call that arrived,
   that nobody cancelled, that did not die, that was not sent to an error, and
   whose connection goes on, has begun, and its answer has left unless its
   method failed. Added too: without it the others hold when live calls are
   dropped. And in every state none is answered whose method did not come to its
   end. No switch breaks that last sentence by itself, and no test of the suite
   would fail without it: only a planted fault shows it, a dead call that is
   answered (`part2/round11/scan-off.txt`, `aDeadCallIsAnswered`).

That no run goes on for ever is looked for apart (`FairCycles.swift`): in the
45 configurations under 300 000 states there is no cycle at all.

## Results

All claims hold in the 52 configurations. The suite takes 11.0 s alone (12.5 s
with its start, 111 s of processor time, 1.6 GB at its largest;
`~/kajo-scratch/line-per-object/part2/round11/tests-final.txt`, as every number
here that names no other file). `model-check` as a whole is in "Run".

| Configuration | What it has | States |
|---|---|--:|
| `twoClients` | Two connections, a call each to one object | 864 |
| `threeClients` | Two connections and home; one sends twice | 394216 |
| `twoObjects` | Two connections call two objects, in opposite orders | 186134 |
| `theNextsConnectionEnds` | A connection ends with its call in a line between two of another's | 36420 |
| `theNextIsCancelled` | The same call is cancelled | 19705 |
| `theNextStandsAndIsCancelled` | The same, and only an ask would end its method | 10456 |
| `aReaderIsAsked` | The same, and the reader that takes the cancel is asked to end | 46874 |
| `aReaderLosesACall` | A reader is asked with a call in hand that another waits for | 3077 |
| `whoStepsAsideIsCancelled` | A call that waits and lets another in is cancelled; a stranger is there | 439804 |
| `whoAnswersWithAPromiseIsCancelled` | A call that answers with a promise is cancelled | 4592 |
| `aPromiseThatStandsIsCancelled` | The same with a promise that nobody settles | 3712 |
| `itEndsWithAPromiseThatStands` | The same, and its connection ends instead | 6989 |
| `calledBack` | Called back by another connection; a stranger at home | 72944 |
| `calledBackPastItsOwn` | Called back by its own connection, past an earlier call of that one | 133 |
| `itsOwnSend` | A method sends to its own object and waits, at home | 79 |
| `itsOwnSendToAnAnswer` | It sends to the answer of a call to its own object, and waits for that; a stranger | 11472 |
| `theConnectionOfWhoWasLetInEnds` | Called back, and the connection of the call let in ends; a stranger | 744100 |
| `whoWasLetInIsCancelled` | The same, and the call let in is cancelled | 388900 |
| `calledBackThroughTheOther` | Called back by way of the second object, which waits; a stranger there | 117917 |
| `theOuterReturnsFirst` | The call let in waits too, and the outer one's answer comes first | 14333 |
| `theOuterIsCancelledAsItReturns` | The same, and the outer one is cancelled | 69211 |
| `theOutersConnectionEnds` | The same, and the outer one's connection ends | 54146 |
| `theMiddleOneIsCancelled` | As `theOuterReturnsFirst`, and the call let in is cancelled as it waits | 90032 |
| `theMiddleOnesConnectionEnds` | Its connection ends; the outer one's answer waits for it | 101306 |
| `theMiddleOneDies` | Its Process dies after its wait, and it is cancelled; the same | 56571 |
| `theMiddleOneAnswersWithAPromise` | It answers with a promise and does not wait; the same | 5066 |
| `theMiddleOneHasEnded` | It ends, and what it sent is still waited for | 2846 |
| `onlyTheOuterNeedsIt` | The outer one needs two calls; the first waits as the second comes | 18275 |
| `asksTwice` | Two waits with a call for each, and a stranger | 25891 |
| `aWaitNeedsThree` | One wait needs three calls, two of its own connection and one of another | 18626 |
| `threeAside` | Three stand aside, each let in by the one before | 399756 |
| `calledBackThroughAnAnswer` | A wait needs a call that was sent to an answer; a later call of its own | 70079 |
| `anAnswerKnownLate` | A call to an answer not yet known, one sent after it, one of another connection | 45876 |
| `twoToAnAnswer` | Two calls to one answer, and one of another connection | 57581 |
| `anAnswerAndOneBeside` | A call to an answer not yet known, and a later one straight to the same object | 423 |
| `anAnswerThatIsCancelled` | A call to an answer whose call is cancelled | 45590 |
| `anAnswerThatIsAnError` | The same with a call that fails | 7525 |
| `anAnswerWhoseCallDies` | The same with a call whose Process dies | 15833 |
| `aCallToAnAnswerIsCancelled` | The call to the answer is cancelled | 48844 |
| `anAnswerCancelledInTheLine` | A call is cancelled as it waits in the line, and another was sent to its answer | 34817 |
| `anAnswerKnownAfterTheEnd` | As `anAnswerKnownLate`, and the connection ends; another's call stands at the object | 45976 |
| `itsConnectionEndsWhileItRuns` | A connection ends with a call that runs and one that waits in the line | 15455 |
| `itsConnectionEndsWhileItWaits` | It ends with a call that stands aside and has let another's in; a stranger | 791796 |
| `itEndsWhileItWaitsForNobodyHere` | The same with nobody let in | 10049 |
| `itEndsBehindOneThatStands` | It ends with a call behind another's that stands | 3115 |
| `homeEndsBehindOneThatStands` | The same, and what ends is home | 3115 |
| `aCallClosesItsConnection` | A served call closes its own connection | 3514 |
| `whoClosesIsAsked` | Who closes is asked to end, and a second one closes | 130670 |
| `cancelledAsItEnds` | Two end a connection at once, and its call is cancelled | 567333 |
| `bothEnd` | Two connections end, each with a call at the object | 62117 |
| `dies` | A call's Process dies of a VM error, and the call is cancelled | 2596 |
| `diesAndItsConnectionEnds` | The same, and its connection ends instead | 5617 |

### The five windows

Each is reached: the states in it are counted, and the test fails at none.

| Window | Reached in | States in it |
|---|---|--:|
| 1. Its connection ends | `theNextsConnectionEnds` | 1998 |
| 1, second form: who gave the turn is asked | `whoStepsAsideIsCancelled` | 8816 |
| the same | `whoAnswersWithAPromiseIsCancelled` | 72 |
| the same, in a reader | `aReaderIsAsked` | 1189 |
| 2. A line is found as its last call leaves | `twoClients` | 26 |
| 3. The needed call is there first | `calledBack` | 1680 |
| 3, second half: an answer has come, and a call that the innermost (and so the outer one) needs arrives | `theOuterReturnsFirst` | 476 |
| the same, needed by the one that goes back | `onlyTheOuterNeedsIt` | 688 |
| 4. A call that has its turn is cancelled | `theNextIsCancelled` | 348 |
| 5. A connection ends with its call inside, which runs | `itsConnectionEndsWhileItRuns` | 1406 |
| the same, which stands aside | `itsConnectionEndsWhileItWaits` | 141048 |

"Steps" is the length of the shortest run that breaks the claim. A claim that
is broken at an end is broken after the last of them, when no step can follow.

| Window | Rule off | Finds | Steps | What happens |
|---|---|---|--:|---|
| 1. A turn that is lost | `aTurnAtAnEndedConnectionGoesOn` (today's `start:`) | claim 2 | 8 | The call has its turn, its connection ends, `start:` returns. (Off, one that is not to run is left too; today `over:` ends that one) |
| 1, second form | `stepAsideIsWhole` | claim 2 | 21 | Who steps aside gives the turn and is asked before it starts the call |
| | `leaveLineIsWhole` | claim 2 | 21 | The same, as a call answers with a promise |
| | `takingIsWhole` (today's reader) | claim 2 | 6 | `arrive:` admits a call and is asked before it starts it |
| | the same, asked in `cancel:` only, the call seen in the line as today | claim 2 | 30 | The cancelled call has its turn by the time it leaves, and the reader is asked before it gives it on |
| | the same, the call taken out | claims 5, 4 | 38 | No turn is lost, but the call is never over and its line is left behind |
| 2. Two lines for one object | `findingCounts` | claim 4 | 16 | Found, dropped by the last to leave, entered |
| | `theCountDropsTheLine` | claim 4 | 16 | Idle as its last call leaves, found, dropped |
| 3. A wait as its call arrives | `saysWhatItWaitsForInTheStep` | claim 2 | 21 | The needed call is there first. It is looked at before the line knows that it is needed |
| | `comesInBesideOneThatReturns` (`admit:` until decision 173) | claim 2 | 30 | Finding 1. (Decision 173's record says 34, which counted to the end of the run) |
| 4. A cancel of a call being given its turn | `startLooksAgain` | claim 5 | 32 | `start:` has looked, the cancel finds no task, nobody asks the task |
| | `takesOutAndDoesNotLook` and `marksBeforeItLooks`, both | claims 6, 1 | 27 | Seen in the line, given its turn, looked at by `start:`, marked: ended by one Process and begun by another |
| 5. A connection ends with its call inside | `leavesWhenItsTaskHasEnded` | claim 1 | 19 | The next client's call begins beside its exit blocks, whether it ran or stood aside |

### The other rules, each off

| Rule off | Finds | Steps | What happens |
|---|---|--:|---|
| `theGiverStarts` | claim 2 | 19 | See the choices |
| `startsAtItsOwnConnection` (`self start:`, as today) | claim 5 | 29 | The task is in the giver's group. The end of its own connection does not stop it |
| `startsAfterTheLocks` | claim 5 | 44 | Two that leave two lines each start the other's call with their own connection's lock in hand |
| `theLinesLockIsTheLast` | claim 5 | 18 | One has the line and wants the connection, the other the reverse |
| `tableAndLineAreApart` | claim 5 | 14 | Entering holds the table round the line, leaving the line round the table |
| `entersUnderTheLock` | claims 3, 7 | 25 | A call sent after an answer enters before one that waited for that answer. And one enters after the end of its connection |
| `waitedForComesIn` | claim 2 | 21 | No re-entry: called back, it stands |
| `leavingGivesTheTurn` | claim 3 | 36 | One that the innermost needs leaves. Before the turn is given another comes, finds nobody active, and passes one that waits and is needed as much: while somebody stands aside a newcomer does not look who waits |
| `onlyTheWaitedForComesIn` | claim 1 | 18 | A stranger comes in beside one that waits |
| `onlyTheInnermostLetsIn` (what any call aside needs comes in) | claim 1 | 30 | Call 0 needs calls 1 and 2. Call 1 waits in the middle of its method, and call 2 comes in beside it |
| `theFirstNeededComesFirst` | claim 3 | 24 | Two calls that one wait needs come in, the later one first |
| `callsToAnAnswerKeepTheirOrder` | claim 3 | 27 | Two calls to one answer enter the last first |
| `anUnfinishedCallIsAnError` | claim 6 | 25 | A call is cancelled as it waits in the line. Nobody has marked it as an error, and what was sent to its answer runs |
| `anErrorEndsWhatWasSentToIt` | claim 6 | 22 | A call sent to an answer that is an error runs |
| `anEndTakesItsOwnOnly` | claim 8 | 26 | One client's end takes another client's call out of the line |
| `onlyItsOwnEndStopsAStart` | claim 8 | 26 | A call of an ended connection gives the turn to another client's, which is ended for it |
| `whoIsOverAlwaysLeaves` | claim 4 | 12 | One that leaves only when somebody waits is left in its line |
| `theEndTakesOutWhoWaits` | claim 7 | 10 | The ended connection's call stands behind another's |
| `enteringLooksAtTheEnd` | claim 7 | 10 | Finding 5: it arrives after the end, at home |
| `settlingLooksAtTheEnd` | claim 7 | 23 | Finding 5: it arrived before the end, and the answer it waits for comes after |
| `theEndSeesTheDead` | claim 2 | 19 | Finding 2 |
| `startSeesTheDead` | claim 5 | 29 | Finding 3 |
| `shutIsWhole` | claim 5 | 20 | Who closes is asked after "ended" is written and before the group is stopped. A second `close` does nothing |

### What is not a rule

Off, nothing breaks in any of the 52 configurations
(`part2/round11/scan-off.txt`, which has every switch off over all of them).
The tests repeat that in the 45 smaller ones, but for `takesOutAndDoesNotLook`
and `marksBeforeItLooks`, which they have in `theNextIsCancelled` alone. Nor
does it with all of them off together but `takesOutAndDoesNotLook`, or all but
`marksBeforeItLooks`, `settlesOnce` and `startLooksBeforeItSpawns`.

| Off | Why |
|---|---|
| `stepsHoldTheConnection`, `leavesUnderItsConnectionsLock` | Finding 6. The line's lock is enough, for a call that is over and for one that gives the line up |
| `stepBackIsWhole` | Who is asked there is still in `aside` or active, and leaves at its end |
| `newcomersStandBehind` | Leaving and the turn are one section, so nobody waits in a line that is free with nobody aside |
| `startLooksBeforeItSpawns` | The first look of `start:`, with no lock. Without it a call of an ended connection finds the group stopped, or is asked by the stop; a cancelled one is seen by the look under the lock. It spares a task. **With `takesOutAndDoesNotLook` off, as today, it is needed**: a call that was only seen in the line can be given its turn after its end, and this look stops it (claim 6) |
| `anEndLeavesTheCancelled` | The section that marks a call takes it out of the line too, so an end finds no marked one there |
| `settlesOnce` | A call that is taken out is ended by nobody else. Where a cancel only sees it, two end it, and claim 6 breaks without this |
| `takesOutAndDoesNotLook`, `marksBeforeItLooks` | Either is enough, also when something was sent to the cancelled call's answer (`anAnswerCancelledInTheLine`); window 4 |

`settlesOnce` and `newcomersStandBehind` are never asked with the other answer
here. They are cheap, and a guard against what the model does not have; they
have no test of their own that could fail. That a task reads its mark at its
first turn is given; taken out, no claim speaks of it, since the task then
begins and unwinds at once (`part2/round11/scan-off.txt`,
`theFirstTurnReadsNoMark`).

## Does not hold

Four tests keep these, so that a change is seen. Every rule is on in them.

 - **A needed call that stands behind the one that waits, and that the line does
   not let in**: the awaited promise does not lead to it, or somebody else sent
   it. In the model it is a wait for a call that was sent to an answer, where
   the line cannot tell of the call that makes the answer. Call 0 waits for call
   2, which was sent for it to the answer of call 1, and call 1 is in the line
   of call 0's object. Call 1 is needed, and the line cannot tell. Nobody lets
   it in, and **claim 2 does not hold** (`whoMakesTheAnswerStandsBehind`, 20
   steps). If the line were told, all claims would hold. It is so today, with
   one connection, in four programs, none mended and none in the repository. In
   the first the line has all it needs to tell, and in the others it has not:
    - **Somebody else sent call 1, and it is the very call that is awaited.** All
      at home, all to one object: a call sends `self <- load`, keeps the promise
      and answers; call 0, which was in the line before `load` arrived, asks the
      kept promise's `value`. Call 0 steps aside, and what it awaits names
      `load`. But `load` was sent for the other call, so the first condition
      keeps it out, and that alone. It stands in 3 launches of 3 (the eighth
      reading's program, run by the main session). In the model it is `itsOwnSend`
      with `numbersOf` [0: []], and so is the third.
    - **Somebody else sent call 1, and call 2 was sent to its answer.** A client
      sent call 1 later, and a block that call 0 waits for asks its answer. None
      of its numbers names call 0. It stood until its limit in 3 launches of 3,
      and again with decision 174's change (the main session's). Here this side
      does know: call 2 is kept with call 1, whose answer it was sent to.
    - **Somebody else sent call 1, and nothing was sent to its answer.** The
      plainest: a block that call 0 waits for asks the value of a call that the
      client sent later to the same object. Here call 0 needs call 1 itself (in
      the model, `itsOwnSend` with `numbersOf` [0: []]). `TimedOut` (the seventh
      reading's program, run once by the main session). Over a pair, as it was
      run, no record of this side names call 1. At home the connection serves
      the block's call too, and that call's `waitsOn` is the later call's
      promise, so the way from the awaited call to call 1 can be walked (by
      reading).
    - **Call 1 was sent for call 0, and its promise came in an answer.** Call 0
      asks another object, which sends `slow` and `kid` to call 0's object and
      answers with both promises; call 0 takes the promise of `kid` out of the
      answer, sends to it, and waits. `TimedOut` in 6 of 6, at home and over a
      pair (the sixth reading's `goKid:`; again the main session's); the same
      maker asked by the method itself answers, 6 of 6. The two have different
      causes. *At home* `kid` has call 0's number, but a promise found in an
      answer is a plain `Promise`, so the awaited one has no `sources` that lead
      to `kid`. *Over a pair* the send to that plain promise goes by the local
      connection: the awaited promise is then another connection's, the wait
      does not step aside, and the send carries no chain. Once part 3 makes such
      a wait step aside the pair meets the first cause too: the program stays
      red. By reading, part 3's number does not reach `kid`: it carries that of
      a question which left the table when it was answered. But this side can
      know the maker: the promise in the answer came as `#answer`, and is the
      very `value` that the `RemoteCall` making it keeps, which stays among the
      connection's `answers` until it is over (run once by the main session).
      Call 2 is not in that call's `pending`: it went to the promise as its
      receiver, and waits in `passOn`. Only a promise that came as `#later` has
      no maker in the record.
   Whether the line is to let such a call in is not decided; see part 4. Where
   the waiting call sent to the answer of its own send, all claims hold
   (`itsOwnSendToAnAnswer`), and the kernel answers since decision 174.
 - **A call can begin after its connection has ended** (`bothEnd` with
   `noneBeginsAfterTheEnd`, 9 steps). `start:` has looked and spawned,
   "ended" is written, the method begins, and only then is the group stopped. It
   is asked at once, and nobody waits for its answer. So it is today. What holds
   is that none stands in a line (claim 7), and that one which begins is
   stopped. CALL-15's "no call of a line begins" says more than that.
 - **A Process that is ended where it stands while it gives a turn on, or
   with a lock in hand** (a VM error in the connection's own code, or the
   bound of `Process>>terminate`, about 1000 ms). The turn is lost: claims 2, 4
   and 5 (`killedWhereItStands`). Waiting for the dead task does not help: its
   call is over already. Today that stops one connection's calls to the
   object; with one line it stops every client's. No way to mend it is
   offered.
 - **Exit blocks with nobody beside them.** Finding 7
   (`exitBlocksAlone`). To wait for the place back first would put a wait that
   no ask ends before the exit blocks.

## What part 3 must keep

Four things: two that its numbers tell the line, and two of who may come in.

**That the arriving call may itself be what is waited for.** A method sends to
its own object and waits: `^ (self <- count) value`. The call that arrives was
sent for the waiting one, and it is also the one awaited, so its own number (in
part 3, the number of its question) counts beside those it was sent for. Left
out, as the kernel had it until decision 174, the call stands (`itsOwnSend`
with `numbersOf` [0: []], claim 2, 17 steps). So does a method that waits for
a call it sent to the answer of a call to its own object,
`((self <- child) <- count) value` (`itsOwnSendToAnAnswer`, 25 steps): there the
maker arrives, and the awaited promise has the maker's among its `sources`.
With the number both hold (`theArrivingCallsOwnNumberCounts`).

**That a wait can tell every call made for its question, however far in.** A
call carries the numbers of every question it was sent for. Two faults are
possible, and a test that is two deep shows the first alone:

 - **It carries its own number and none that it was sent for.** A call back two
   deep stands: call 0 of one object waits for call 1 at another, which waits for
   call 2 back at the first.
 - **It carries its own and that of the last question only.** Two deep nothing
   shows, since the last question is then the awaited one. A question has to lie
   between the two: a asks b, b asks c, c asks a.

The model has what the line can then tell: call 0 can tell call 1, and not call
2 (`numbersOf` [0: [1]]).

 - **Call 1 is at a second object** and call 0 asked it itself, so this is the
   first fault. Claim 2 does not hold (34 steps): call 2 waits in the line and
   nobody lets it in, until a limit. Nobody is cancelled.
 - **Call 1 is at the same object and has left the line**, and call 0 still
   waits for call 2: call 1 answered with a promise that needs it
   (30 steps), or has ended, and what it sent is waited for in the same wait of
   call 0 (31 steps, `theMiddleOneHasEnded`: a block that call 0 asked has call
   1's answer, which holds the promise of call 2, and waits for that). Call 2
   stands in the same way. Where a block that call 0 asked sent call 1, this is
   the second fault; where call 0 sent it itself, the first.
 - **Call 1 is at the same object and waits there.** Nothing shows, also when it
   is cancelled or its connection ends: call 1 is the innermost and lets call 2
   in itself.

**That only the innermost lets a call in.** What a call further out needs, and
the innermost does not, waits (`onlyTheInnermostLetsIn`).

**That only a call sent for the waiting one comes in**, as today. Part 3 keeps
this condition beside the look at what is awaited, so that it changes nothing in
who comes in at home and within one connection. A look-up of the arriving call's
number alone, checked against what is awaited, would drop it: then the awaited
call comes in whoever sent it, which is the first program of "Does not hold".
Whether it may is one question with the other programs there. It is the owner's,
and is with them since 2027-01-02 (`docs/OPEN.md`); until it is answered, option
B's look-up
keeps a "sent for" test. (`fault-nearest.txt`, below, drops the condition too, so
a run with it says nothing of it.)

So **part 3 owes these tests, with its own format**, each red with the fault it
is there for:

| Program | Red when | In the repository |
|---|---|---|
| The method waits for its send to its own object | the arriving call's own number does not count | the first of `testCalledBackByItsOwnSend` |
| The method waits for a call it sent to the answer of a call to its own object | the same, or `sources` is not walked | the third of `testCalledBackByItsOwnSend` |
| A call back through a second object, two deep | a call carries no number that it was sent for | `RemoteProgramsTest>>testCalledBack`, at home |
| a asks b, b asks c, c asks a | a call carries the last question's number only | no |
| A block that call 0 asked sends call 1, which answers with the promise of call 2 | the same | no |
| A block that call 0 asked takes the promise of call 2 out of call 1's answer, and waits for it | the same | no |
| Two aside; a call comes that the outer one needs and the inner one does not, and waits | any call aside lets in | no |
| The call comes by a pair; its method asks b at home; b asks the client's block over the pair; the block calls the object back by the pair | a wait for the promise of a call over another connection does not step aside, or the step goes to the promise's connection and not to the call's; or the chain is lost on the way | no |

**Where the calls go decides whether these show anything**, as long as each
connection has a line of its own. In the first six **every call is at home**
(`probe <- ...`; the third also where all go over one connection). With the
first call sent over a pair and the others at home the call that comes back
takes the home line, and answers whatever the numbers say:
`testCalledBackAtHome` is that program, and the second of
`testCalledBackByItsOwnSend`. The seventh is **over one pair**, with each call
back by the same connection. The first two were red before decision 174, in its
runs; that the third is red with its fault is by reading. Each of the fourth to
the seventh was written by the seventh reading and run once by the main session
in a scratch copy of ba4009a1: green as the kernel is, and red with its fault;
`testCalledBack` stays green with the last question's number only
(`~/kajo-scratch/line-per-object/review12/RemoteLineReview12Test.class.st`,
with `fault-nearest.txt` and `fault-any-aside.txt`).

The eighth is **red today** (`TimedOut` in 3 launches of 3, written by the
eighth reading and run by the main session,
`~/kajo-scratch/line-per-object/review13/`), for the wait and for the chain,
and part 3 turns it green. No other test, committed or red, fails for the lack
of that step alone: the "called back" tests over two connections answer by the
other line whatever the wait does, until part 5. Part 1's red
`testAThirdSideCallsBackThroughTheSecond` is three deep too, over connections,
and part 3 turns it green as well; it asks over its own call's connection, so
it is red for the chain only.

**Not** a method that asks another call, takes a promise out of its answer and
waits for that *itself*. That wait does not step aside today ("Not modelled"),
so such a test passes because the last call came in during the first wait, or it
stands whatever the numbers say. In the sixth program the block waits, and the
method waits for the block.

What no number tells is a needed call that the awaited promise does not lead to
("Does not hold"). That one is part 4's.

## What part 4 would add

**A call that is in the line and has no turn yet** because an argument is not
there. Nothing here has it: a call in `waiting` can begin when its turn
comes. It needs:

 - a mark on a call in `waiting`, "not ready", under the line's lock, and a
   turn that passes such a call by, with whatever rule of order is chosen (a
   second clause in who may come in, and claim 3 written again);
 - a new step, "ready", by whoever settles the last argument. It clears the
   mark and **gives the turn**, as leaving does: it is whole, and starts the
   call after the locks;
 - a look at the step between taking a call out of `waiting` and its leaving.
   The one behind it may then have waited for it alone. The turn is given
   already, a step later: who was taken out is over, and its leaving gives the
   turn. To decide is whether somebody may see the line between the two;
 - an argument that breaks: the call is over from `waiting`, as by a cancel.

**A wait that needs a call which the awaited promise does not lead to** is of
the same family as the wait for an argument: the call behind an argument, and
the last three programs of "Does not hold". No number tells the line of them.
Beside them stands the first program there, where the awaited promise does name
the needed call, and only that somebody else sent it keeps it out. What this side
has in its record differs:

 - the awaited call itself: the promise has its number, and nothing more is
   needed;
 - a maker that somebody else sent: the call sent to its answer is kept with it
   (`pending`);
 - a maker whose promise came in an answer as `#answer`: that promise is its
   `value`, so it can be found among `answers` by identity;
 - a later call whose value a block asks: over a pair nothing; at home the
   block's call is this side's too, and its `waitsOn` names the later call (by
   reading). The same at home for an argument whose maker asks back;
 - a promise that came as `#later`: nothing.

Whether the line lets such a call in, how it would read the record (it is the
connection's, and not the line's), and what that changes in claims 1 and 3 is to
be decided with the argument's wait, and not before. The model has the program,
with and without the line being told.

**A wait for a promise found in an answer** does not step aside today ("Not
modelled"), and stepping aside alone would not mend it. What is awaited is then a
plain `Promise`: it has no `id`, no `sources` and no `needsAnyOf:`, which the
line asks it, nor the `selector` that a limit's text prints; and the needed call
carries the number of a question that is answered. The line has to be told the
maker too, which the record gives for `#answer`. Whether it is to step aside is
open, as it is for an argument.

**A wait through a group** needs more than one wait for a call. Here a call
has one Process and waits for one thing (`waitsOn` is one variable). When its
tasks wait beside it, the line has to know a set, and when the call stands
aside has to be said: the model has to change with that design. And a call that
a task of the group sends carries no number at all today: `RemoteCall
class>>active` reads the frames of its own Process, and finds no call there.

## Notes for who builds it

 - Who gives a turn can have to end a call of another connection. Both
   `start:` and `settle:` are then that connection's: the lock, the answer
   and the group. Today's `over:` sends both to `self`.
 - The test "is it to run" in `over:`'s loop has to ask whether the call's
   connection has ended as well, or `start:` and `over:` nest, a level for
   each such call.
 - An end may take all its waiting calls out of one line in one section: a
   coarser step, so the claims hold. One by one, each is a search of
   `waiting`.
 - An export needs its own count of its connection's calls in the line, under
   the connection's lock, for when it may be dropped (CALL-6).

## Not modelled

 - That the Smalltalk does what the model says.
 - The chain and its numbers, `needsAnyOf:`, what a peer may claim.
 - A call refused as it is checked (`enter:at:into:`): it enters no line.
 - `#noLine` calls, which use no line; the counts of references; the other
   tables of a connection; the limit, which is a cancel here.
 - A call passed on (`passOn`): it gives the line up as one that answers with
   a promise does. That its message is sent in its place is not looked at.
 - `hearOfEnd:`. `start:` spawns and gives the block afterwards, so a task that
   is over by then is settled by who gave the turn and not by its own last act.
   That one is whole and holds no lock; by reading it is the same step in
   another Process.
 - A call that dies in its wait: here one dies in its method, or as
   `killedWhereItStands` has it.
 - **A wait that does not step aside.** In the kernel `RemotePromise` alone steps
   aside (`whileWaiting:`), and for a call of its own connection. A wait for a
   plain `Promise` holds the line: that of an argument, one through a group, and
   **a promise found in an answer**. A method that takes two promises out of an
   answer, both of calls to its own object, and asks the value of each, ends
   with `TimedOut` in 6 of 6, at home and over a pair; with one promise it
   answers, since that call came in during the first wait (the sixth reading's
   `goTwo:` and `goOne:`; again the main session's; not in the repository). A
   fault of today's code, with one connection, not mended. Part 4's.
 - A wait inside an exit block, and a call with more than one Process.
 - The class whose calls give the line up (rule 5 of the brief).
 - The reader that ends its own connection (`#abort` sends `shut:`). Somebody
   outside ends it at any time, which has those runs too.
 - An error inside a step, and a Process that dies anywhere but in a method,
   other than in `killedWhereItStands`.
 - More than four calls, three connections, two objects. Two connections that
   stand because their programs wait for each other's objects: that is the
   program's.
 - That something happens soon.

## Run

2027-01-02, swift.org Swift 6.4.4, `swift test` in `models/` as `model-check`
runs it, from nothing: every suite passes, 256 tests, in 101 s, of which the
build is 19 s (`~/kajo-scratch/line-per-object/part2/round11/all-models.txt`).
This model's 45 tests are 12.2 s of that. The night before, without it, the
gate took 62 s with its build made before; its bound is 3600 s.
