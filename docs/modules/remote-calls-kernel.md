# Calls as kernel classes: what takes an eventual send

## Status

Brief, 2026-12-30, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": the step after the arrow (decision 164) in
`docs/modules/remote-and-isolates.md`, part 7, "Tasks and remote
messages". Smalltalk in the kernel and its tests. No change to the VM,
to the compilers or to the checker. No wire: both ends of every
connection are in one image.

## What there is

 - The arrow compiles in both compilers to the ordinary send
   `r eventualSend: #foo: withArguments: {a}` (164). Nothing in the
   kernel takes that send; only the arrow's own test class does.
 - Task groups and `Promise` are kernel classes (decisions 152, 154;
   rows TASK-1 to TASK-21), with what a call needed of them.
 - Remote messages inside one image were tried twice as throwaway
   classes outside the repository (decisions 153, 154):
   `~/kajo-scratch/remote-messages/src/` (`1-remote.txt`,
   `2-connection.txt`, `3-tests.txt`, `4-programs.txt`; about 890 lines
   of classes and 890 of tests and programs), made into class files by
   `part2/gen2.py`, with the reports `r1.md` and `part2/r1c.md`. Two
   connections joined by a queue; the two tables, the counts and the
   Ephemeron release; the line of an object with re-entry for the
   waited chain as its default and `<remote: #noLine>`; a limit for
   every answer; a local receiver behind a connection inside the
   image. 42 tests, 150 of 150 release runs with 1 to 12 workers; nine
   programs on which a local receiver and the peer agree; five programs
   about the line. In those classes the eventual send is written out as
   a message (`api send: #fetchUser`).
 - `Behavior>>lookupSelector:` is a primitive since decision 162.

## The rule

 1. **The arrow works, inside one image.** `r <- foo: a` answers a
    promise at once, for every receiver:
     - a remote reference: the message goes across its connection;
     - a promise: the message goes to what the promise becomes
       (pipelining), for a promise of a call and for a task's promise
       alike (D4: one promise);
     - any other object: the send goes the way a send to a peer goes,
       through a connection inside the image (decision 153: D10 is
       withdrawn; a local eventual send does not run at once).
    What each answers, breaks with and refuses is what the try's
    classes did under decisions 153 and 154. The nine programs agree
    for a local receiver and the peer, written with the arrow.
 2. **The try's classes are the kernel's**, in a tag directory of their
    own, with the try's tests and programs as kernel SUnit tests. What
    decisions 153 and 154 decided holds as decided: the default of an
    object's line, `<remote: #noLine>`, the limit (D9), a call in the
    group it was sent in (D5), a connection as a group (D7), a broken
    promise nobody asked (D8), a refusal at the send, the four rules
    the first try added, `Remote` refusing `value`, `size`, `at:`,
    `at:put:` and `copy`.
 3. **No way round is left that the kernel can close.** The try had to
    reach into `Promise` and the group (`r1c.md`, "What still needs a
    way round"). As kernel classes:
     - a connection hears of its promise's end without that counting as
       asking (decided in 154), so D8 holds for a call;
     - the line learns that a call waits through a seam `Promise`
       offers, not by overriding a private method of it;
     - no `instVarAt:`, no overriding of another class's private
       method, no reading of another object's variables;
     - the connection for local sends keeps no image from ending: a
       program run with `kajo run` that made local eventual sends ends
       by itself.
    Two are not asked and are said in "As built" as they stand: the
    debugger's stop in a called method (a call catches every Error to
    send it back), and giving an Ephemeron up. If either needs the VM,
    it is named for its own brief.
 4. **Each rule that must stay true has its row** in
    `docs/INVARIANTS.md` (the TASK section or one of its own) naming the
    test that holds it, in the same commit as the classes. A rule whose
    test passes with the rule removed is not held: for each row the
    builder says what was removed to see the test fail.
 5. **Nothing of task groups changes its meaning.** Rows TASK-1 to
    TASK-21 and their tests pass unchanged; what `Promise` or
    `TaskGroup` gains for point 3 is new protocol with its own tests.
    If a row has to change, that is said first and the model
    (`models/`, the task group's) is read for whether it changes too.
 6. **The cost is read again, as built.** A call and its `value` inside
    one image, against the bounds written before the first try: 20
    microseconds with one worker, 100 with eight. By the try's method
    (`part2/measure-c.sh`, 30 launches a cell, the release `kajo`,
    interpreted and `--compile all`), beside the try's last reading
    (30.2 and 42.5). The owner's answer of 2026-12-29: the 20 is no
    condition for the wire. So the numbers are said, and nothing is
    tuned to them here.
 7. **Expected results that move are named first.** The native kernel
    image's size ceilings move with the classes (`scripts/native-check.sh`:
    the measured text and 2 percent, in the same commit, the comment
    saying why, as each module before did); the kernel's count of tests
    grows. Nothing else should move; what does is said.

## Starting positions

From the main session's reading of the reports and the design; each is
checked before it is built on.

 - The try's classes were written against the kernel of df931ad7
   (2026-12-26). The kernel has changed since (decisions 155 to 167):
   whether they load and pass as they are on today's kernel is the
   first thing read.
 - `gen2.py` makes class files from the four text files; the files in
   `part2/r1-try/` are the first try's, not the last.
 - The arrow's test classes (`kernel/Tests/EventualRecorder`,
   `EventualSendSample`, `EventualSendTest`) define
   `eventualSend:withArguments:` on a class of their own; whether they
   stand beside a definition on `Object` unchanged is read.
 - `Object` is sealed in parts and its protocol is small on purpose
   (the paper experiment of `remote-and-isolates-paper.md`): one new
   method on `Object` is what the arrow needs; nothing else is added
   there.
 - The native kernel image has 21 887 bytes of room under its ceiling
   (164).

## Parts

 1. **Read and load.** The try's classes on today's kernel, in scratch:
    what loads, what passes, what the kernel's changes since broke. The
    six ways round, each with where the kernel can close it. Into "As
    measured".
 2. **The seams in `Promise` and the group** that point 3 needs, test
    first, with rows where they are rules.
 3. **The classes and their tests in the kernel**, the send written out
    replaced by `eventualSend:withArguments:` in the classes and by the
    arrow in the tests and programs.
 4. **The arrow for a promise and for any other object**, with the nine
    programs for a local receiver and the peer.
 5. **The cost, read** (point 6).
 6. **Texts**: the rows; `docs/CONTEXT.md` for the words (remote
    reference, connection, line, export); the class comments; in
    `docs/modules/remote-and-isolates.md`, part 1 and the steps of part
    7, what is now built and what part 1 says that the classes do
    otherwise; this brief's "As measured" and "As built".

Stop after part 6, edits committed and the builder's own tests passing,
for the review (step 4a).

## What is not asked

 - No wire, no transport, no second image, no development-protocol
   channel moved.
 - No change to the VM, the compilers, the checker (the arrow's one type
   rule is the next brief) or the colourer.
 - `fork` as a spawn in the current group (D1) waits for the owner.
 - No model of the two tables here: it comes before the wire, as its
   own step, and "As built" lists what such a model has to hold.
 - No tuning for the bound.

## Checks

The builder's own tests (the kernel's SUnit tests, by `kajo test`, with
1 and with 8 workers, interpreted and under the JIT's default). Then the
review. Then the fast gate as `just check --dry-run` lists it, without
`linux`, and `native-cc` for the ceilings. `linux`, the night's gates and
a count of runs across workers are the main session's, under a rule
written before the hand-back.

## Open questions

None for the owner before the build. To overturn afterwards, as with
every decision under the delegation of 2026-12-24: what a local eventual
send does (decision 153), the default of the line, the names of the
classes.

## As measured (part 1, 2026-12-30, on af7bdb2b)

Files: `~/kajo-scratch/remote-calls-kernel/part1/`. The try's four text
files copied and made into class files by `gen2.py`; the release `kajo`.

**What loads and passes: all of it.** The image builds (255 classes, 3126
methods), the 42 tests pass with 1 and with 8 workers (`try-w1.txt`,
`try-w8.txt`), and the programs print what they printed on df931ad7: the
two columns of the nine agree, twoMeet, laterPromise and the unmarked long
poll end in `TimedOut` (`programs-w1.txt`, `programs-w8.txt`). Nothing the
kernel changed since then broke anything; the only change of a class the
try uses is `lookupSelector:`, a primitive now (162).

**The starting positions.** All hold but one: the arrow's tests do not
stand unchanged beside a definition on `Object`. `EventualSendTest>>
testAnObjectThatTakesNoEventualSend` asserts that an eventual send to an
object that takes none ends in `doesNotUnderstand:`, "until something takes
one" (`probe-eventual.txt`). It has to change with this module, and row
IMG-19 names it. The other four pass.

**The six ways round**, and where each can be closed:

| What the try did | Where the kernel closes it |
|---|---|
| Put `asked` back after `whenOver:` | `Promise`: a block for who carries the promise and does not want its value |
| Overrode the private `waitUnless:` for the line | `Promise`: a method around the wait, there for a subclass to redefine |
| Caught every Error of a call | Not asked: the debugger's stop |
| Left an Ephemeron registered after `release` | Not asked |
| Ended the local connection by hand (`endLocal`), since its two Processes wait for ever (`endless.txt`: a run of one local call is stopped after 10 s) | The connection: a Process reads only while there are messages, so none waits when nothing is under way |
| Scanned for the method | Closed by 162 |

**Four faults of the try that a kernel class cannot have**, each shown by a
probe (`probe/`, `probe-cancel.txt`):

 - A served method that ends its own Process answers nil to the caller, as
   if it had returned.
 - A block given with `whenResolved:` runs in the Process that reads the
   connection. One that waits for another call of that connection waits for
   the reader, which is itself: only the limit ends it.
 - The local connection takes the task group of whoever needed it first as
   the group around its own, and keeps it.
 - By reading: a call carries the numbers of the calls it was sent from
   also over another connection, where they are other calls' numbers.

## As built (parts 2 to 4 and 6, 2026-12-30)

### What is not there

 - **The debugger does not stop in a called method.** A call catches every
   Error to send it back, so a fault in a served method is seen only as the
   caller's `RemoteError`: a class name and a text.
 - **An Ephemeron cannot be given up.** After `release` that of the
   reference stays registered until a full collection has found it.
 - **A call sent by a Process in no group belongs to nobody.** Its error is
   silent when nobody asks (D8 has no group to give it to). That ends with
   D1, the owner's. In an independent group such an error is told when the
   group ends, as TASK-12 has it, and the group keeps the promise until then;
   for a call sent by a served method the group is the connection's, and that
   may be long.
 - **An object has a line for each connection it was given out over.** Two
   clients of one server object, each with a connection, may be inside it at
   once. The try had one connection at a time and did not meet this. **One
   client over one connection can be inside it twice too**: a reference that
   goes home is the object itself, and what is sent to it there goes over the
   local connection, into a second line (the review's
   `testHOverlapOverPair`). A callback that comes that way is let in by the
   other line and not by the rule of re-entry.
 - **Two ordinary shapes stand still until the limit**, though the call that
   comes back is part of what is waited for:
   `a <- echo: (b <- askBack: a)`, where `echo:` has the line of `a` while it
   waits for its argument (the review's `testEArgumentThatAsksBack`; with
   `(b <- askBack: a) value` it answers); and a served method that waits
   through a group, `TaskGroup run: [:g | other <- askBack: self]` or `value`
   in a task it spawned (`testDCallbackThroughRun`). Neither wait steps aside
   from the line. The try did the same, and part 1 of the design recommends
   the first form. It is a change to the line's rule and wants its own brief.
 - **A cancel does not go behind a promise that a call answered with**
   (`testGCancelOfAnsweredPromise`): the call is over, and others may have
   the promise.
 - **A promise that nobody settles stays with the connection when it came
   inside an answer or inside what an argument became.** It is no call's own
   argument, so no call's end frees it: an entry in `given` here and one in
   `laters` there, and a block with the promise, until it is settled or the
   connection ends; for the local connection that is the image's life.
 - **A marked method with a primitive cannot be called**: the way a checked
   method is run refuses it. A method that sends it can.
 - **A call whose Process dies of a VM error is found by the limit**, not at
   once: nobody waits on a connection's group for it, and who waits is who
   looks for the dead (TASK-20). The cancel that follows the limit has a
   Process wait for the task, so the object's line goes on
   (`broken/dead-call-keeps-line.txt` is the hang without that).
 - **A Process that a VM error ends inside a connection's lock keeps the lock**,
   as with any Mutex, and the connection stands, its clock too. Met by a test
   that ended a Process at the wrong moment (`broken/summary-4.txt`, the two
   that hung). **One that dies as it leads the wait of a group** (the
   connection's, for calls that it serves) leaves the others who wait there
   behind a dead leader: `SharedSignal` has no way past it. That is older than
   this module.
 - **A class with an `eventualSend:withArguments:` of its own that answers a
   promise it already had** gives it away when a message is passed on to it:
   that promise loses its limit and ends with the call, and a cancel of it
   may come from the Process that reads messages, where a block of `whenOver:`
   on it would then run.
 - **The limit holds for a message to a task's promise too**: 30 seconds from
   the send, also when it is the task that takes long. D9 speaks of another
   image; this extends it. `within:` gives more.
 - **A task that died as an argument's promise is found by the limit**: no
   Process waits for such a promise any more, and only a wait finds the dead.
 - A table with thousands of calls under way at once is slow: 3000 messages
   to one another's answers take 0.4 s, 20 000 take 9. By reading, a removal
   from a Dictionary with consecutive numbers as keys moves the rest of its
   run. Not looked into.

### Where it is

`kernel/Remote/`: `Remote`, `RemoteObject`, `RemotePromise`,
`RemoteConnection`, `RemoteCall`, `RemoteExport`, `RemoteHold`,
`RemoteQueue`, and the errors `RemoteError`, `RemoteRefused`,
`Disconnected`. One method on `Object`, `eventualSend:withArguments:`.
Tests: `RemoteTest`, `RemoteProgramsTest`, `PromiseCarrierTest`. Rows
`TASK-22` to `TASK-24` and `CALL-1` to `CALL-17`.

### What each receiver does with the arrow

| Receiver | `r <- foo: a` |
|---|---|
| A `Remote` | goes over its connection. A released one refuses at the send |
| The promise of a call | goes over the same connection at once and names the answer to come |
| Any other promise (a task's, `Promise new`) | goes over the local connection and stands in the promise's own line; when the value is known it is sent on to that, in the order of the sends. A broken promise breaks it, with a `RemoteError` that names the error |
| A `RemoteObject`, an instance of another class whose class side answers true to `passesByReference`, a block | goes over the local connection, into the object's line |
| Anything else (a number, nil, a String, an Array, a class) | answers a promise that is broken: a `RemoteError` that names `RemoteRefused` |

An argument that does not pass is refused at the send, whatever the
receiver. The promise belongs to the group the sender runs in (D5).

### The ways round

Closed, all in Smalltalk:

 - **Hearing of the end**: `Promise>>hearOfEnd:`. The block runs once in the
   Process that ends the promise, does not count as asking, and unlike one of
   `whenOver:` does not become an event of the UI's loop, where a cancel of
   the group would lose it.
 - **A call that waits**: `Promise>>whileWaiting:`, a method around the wait
   that a subclass may redefine; `RemotePromise` does. No private method is
   overridden.
 - **No `instVarAt:`** and no reading of another object's variables.
 - **No Process keeps an image from ending.** `RemoteQueue` has a reader only
   while there are messages, and the connection's clock is there only while
   an answer is out. A run of one local call ends by itself with 1 and 8
   workers in 0.33 s, up to a quarter of a second of it the clock's last
   turn (`hand/ends.txt`).

`Promise` gained two more for a connection: `resolveApart:` and
`breakApartWith:` settle it and leave somebody's block to a Process of its
own, so that nothing runs in the one that reads messages; `beAsked` says
that an error goes on by another way, so that `r <- a <- b` with a failing
`a` tells its error once. `TaskGroup outermost` is a group inside no other,
which a connection's is. `Promise class>>new` is typed `^<Instance>` now, so
that a subclass's is its own.

**The task group's model and a group inside no other.** Claim 3 and
`waitRefusesOuter` refuse a `wait` for a group around the sender's. In the
model a group is always inside the one it is made in (`whereMade`), so a
group that a task makes and that is inside none is not in it. Its page lists
the case as not modelled: a longer-lived independent group whose task's
`wait` "is refused too, though it could end". By reading, `outermost` takes
that refusal away and no claim with it: the maker's group does not wait for
the new one, so the tasks of the two are to each other as those of two
groups that a Process outside made. Two such that wait for each other wait
for ever, which the page has under "Does not hold". `outer` is set where a
group is made, and no message but that set-up (`setIndependent:outer:`)
changes it.

### What differs from the try

 - **The local connection is a loop**: one connection that is its own other
   side, where the try had a pair. An object that is a receiver here and an
   argument there has one line so, and the numbers of a chain mean the same.
 - **An argument is copied outside the connection's lock** and gets its
   numbers inside it, in one step with the message's leaving. The try checked
   first and copied later, and another Process could change the Array between.
   No code of a user's class runs inside the lock.
 - **The numbers of a chain stay in their connection**, and a wait lets calls
   in only for an answer of the same one.
 - **A cancel goes on** through a promise or a third side to the call that was
   made there.
 - **A call that ended with no answer is broken**, not answered with nil.
 - **Time is counted by the clock's turns and not read**, so a saved image goes
   on with what was left of a limit. A limit is never short, and up to two
   turns (half a second at most) long.
 - **The mark of a method is kept in 256 places that hold it weakly**; the try's
   table kept every method that was ever called.
 - **A key of a Dictionary passes by copy only**, and a Remote refuses
   `shallowCopy` too.
 - **The rules of a line that decision 153 turned down are gone** (an error at
   the wait, stepping aside at any wait, a line with no re-entry), and with
   them one test of the try, `testACallThatWouldWaitForItselfIsRefused`. The
   test of the count of messages printed and asserted nothing; it is not
   here either. The other 40 are, most of them with more in them.

**After the review** (`review-findings.md`; the tests on the classes as they
were are in `fixes/`, one file each: eight failed there;
`testTheMethodThatWasCheckedRuns` passes, as it should, and what shows it is
its removal, `broken/checked-and-looked-up-again.txt`):

 - Passing a message on is one exit block and is watched from before it. A
   cancel that landed between the send and the wait left the inner call
   running for nobody.
 - The inner promise has no limit of its own: the call that passed the
   message on has one, its sender may change it, and its end ends the inner.
 - The promise of a call that is found in an answer is settled apart, and
   broken when the connection ends.
 - No Process waits for a promise that was given as an argument: its end is
   heard (`hearOfEnd:`, which takes any number of blocks now). When the call
   is over the other side is told to keep it no longer, and the promise is
   rid of the block (`hearNoMore:`).
 - `resolve:` or `breakWith:` by hand on a call's promise ends the call as a
   cancel does, since nobody waits for the answer any more. It was that or a
   refusal; both messages are public on every other promise, and D4 has one
   kind of promise.
 - What an object is, is read from its class outside the lock and goes with
   the reference (`kindOf:`). A Fraction is looked into.

**After the second reading** (the section of that name in the same file;
`fixes/second-before-*.txt`):

 - The blocks of `hearOfEnd:` are told in a loop and not one inside the
   other. With 40 000 of them the Process that settled the promise died and
   none was told. The step that tells of the promises which one cancel of a
   group ended (`SharedSignal>>tell:`) had the same shape and lost a third of
   60 000: every promise of a call has a carrier, so a group of calls would
   have met it. The user's own blocks of `whenOver:` on one promise are still
   told one inside the other.
 - The inner promise of a message passed on is kept in the call, and a cancel
   ends it there too: a Process that dies where it stood runs no exit.
 - Only that promise has no limit, and not what else a receiver sends as it
   takes the message.

**After the third reading** (`fixes/third-before-*.txt`): a block of
`hearOfEnd:` can be taken back only until the promise is settled, since the
set is then read outside the lock; a call that failed ends the one it had
passed its message on to, also when somebody found its Process dead and no
cancel came; and a call that ends after its connection names nothing in its
answer (by reading, no test makes that order).

A first form of the queue read whether it was empty outside its lock: two
readers could take one batch, and a count came back twice. The try's test of
cancels anywhere found it in 7 runs of 8 with 8 workers
(`broken/queue-two-readers.txt`); `testAQueueHasOneReaderAtATime` is its own.

**A saved image.** Tried by hand, not a test: an image saved with a call at
its gate, one in the line behind it and a pair of sides answers all three
after it is resumed, and in the run that saved it (`hand/save-1.txt`,
`save-2.txt`).

### The tests that end in `TimedOut`

None waits for a limit to come before something else. In `testLaterPromise`,
`testLongPollInLine` and `testTwoMeet` the calls stand still for ever; the
test waits until each stands in its line and only then gives one of them a
limit of a millisecond. In `testAnAnswerThatDoesNotComeIsTimedOut`,
`testATimeLimitCancelsTheCall` and `testValueWithinIsNotCutShortByTheLimit`
nobody opens the gate until the limit has passed.

### Each rule taken out

One change by hand on a copy of `kernel/`, the suite run, the output kept
under `broken/` with what was changed (`broken/summary-3.txt`, all 50 run
again after the review, and `summary-4.txt` and `summary-5.txt`, those that the
second reading touched, and `summary-6.txt`, the third; before the review, `broken-7d7a7f6b/`). The tests' waits
have a ceiling of 300 seconds, 8 for these runs, and say where both sides
stand: one of the 50 still hangs, that with no limits, because `value` has
no other end. For each
row a test that it names fails or hangs with the row's rule gone. Not shown:
`testHearingOfTheEndOnTheEventLoop` does something only where a shell runs
the loop (`mac-shell-tests`), and two changes that no test tells from the
code: a line's rest is not started when its connection has
ended, and failures down a chain are ended one after another. Both only
keep a stack from growing, and 20 000 deep did not reach its end (the first
was too slow for the 8 seconds in its last run, and passed within 40 before).

### What a model of the two tables has to hold

For the wire's step, before it is built. The two sides with their tables
and one ordered queue each way; and as rules, each with its removal:

 1. a count goes up in the step in which the message that names the object
    leaves, and an import's in the step in which it arrives;
 2. a release carries the count that was held, once, and a reference that
    comes after it is a new one;
 3. a reference that comes again between the end of its Ephemeron and the
    mourning is kept;
 4. an object with calls in its line stays, with the same line;
 5. arguments become objects in the order of the messages;
 6. an answer to a cancelled or timed-out question gives its counts back;
 7. an answer is kept until it is named no more, and "no more" goes behind
    the last message that names it;
 8. a cancel that crosses the answer, and one before the call has left;
 9. the end of a connection at every one of these places.

And one thing for the wire: `#local`, the receiver itself in a message, is
taken from any side today, also over a pair. It is right only where both
sides are one image and must be refused from any other.

Claims: no message names what the other side has dropped; when both sides
are at rest and nobody holds a reference, both tables are empty; every
question is answered, broken or cancelled once.

### Expected results that moved

 - `scripts/native-check.sh`, the ceilings: 4 513 071 to 5 007 942 for the
   kernel image and 4 513 075 to 5 007 718 for the Sample's. The text grew
   from 4 491 184 to 4 909 748 bytes, 9.3 percent; without the module's tests
   it is 4 748 624, 5.7 percent (`native-cc.txt`).
 - `EventualSendTest>>testAnObjectThatTakesNoEventualSend` expected a
   `doesNotUnderstand:` and now expects a broken promise with its text.
 - The kernel has 501 tests, was 398.
 - After the review the refusal of a receiver says what to do about it ("Make
   it a RemoteObject, or answer true to passesByReference on its class
   side"), which `EventualSendTest` asserts, and
   `PromiseCarrierTest>>testHearsOnceHoweverItEnds` asserts that a promise
   takes several carriers, where it asserted that a second is an error.

### The cost, read (part 5)

30 launches a cell, the release `kajo` (a plain build, not an aligned one),
240 launches interleaved, none bad; nothing else of Kajo ran, and the load
stood near 2. `cost/rule.txt` was written first; `cost/raw.txt`,
`cost/table.txt`. "Try" is the try's classes on the kernel of af7bdb2b,
launched beside them; "then" is its reading of 2026-12-26. The image is that
of a8e71041; the commit after it changes only what a cancel does. Medians in
microseconds:

| | 1 worker: built | try | then | 8 workers: built | try | then |
|---|--:|--:|--:|--:|--:|--:|
| `fork` and its end | 0.32 | 0.33 | 0.32 | 9.8 | 9.7 | 9.7 |
| spawn and `value` | 4.7 | 4.7 | 4.8 | 10.6 | 10.4 | 10.4 |
| **a call and `value`** | **33.4** | 26.6 | 30.2 | **50.9** | 38.7 | 42.5 |
| the same, sent in no group | 28.9 | | | 42.0 | | |
| with 100 characters | 37.4 | 31.3 | 35.1 | 58.3 | 44.3 | 49.6 |
| three pipelined | 114 | 90 | 101 | 178 | 120 | 128 |
| three, each waited for | 109 | 81 | 93 | 174 | 127 | 139 |
| a call to an object of this image | 37.4 | 29.1 | 33.0 | 57.7 | 46.0 | 50.5 |

With every method compiled before the start (`--compile all`):

| | 1 worker: built | try | then | 8 workers: built | try | then |
|---|--:|--:|--:|--:|--:|--:|
| **a call and `value`** | **19.6** | 15.1 | 16.5 | **37.1** | 34.0 | 36.1 |
| the same, sent in no group | 17.7 | | | 34.0 | | |
| three pipelined | 58.9 | 45.7 | 49.8 | 134 | 87 | 93 |
| a call to an object of this image | 21.7 | 17.0 | 18.4 | 38.4 | 33.4 | 33.0 |

The bound of 20 with one worker is not held interpreted (33.4) and is held
compiled (19.6); the bound of 100 with eight is held. **The classes cost more
than the try's**, 6.8 microseconds a call with one worker and 12.2 with
eight, interpreted. Of these 4.5 and 8.9 are the group: the benchmark sends
from a task, and a call sent there now belongs to the task's group (D5), where
the try's belonged to none unless it was given one. The other 2.3 and 3.3 were
not split. The three pipelined are the dearest against the try with eight
workers (1.48 times); why was not looked into. That the try itself reads
less than then (26.6 against 30.2) is the kernel's and the VM's of the days
between. Nothing was tuned.

### Run

After the review, on the final sources: `RemoteTest` with
`RemoteProgramsTest`, `PromiseCarrierTest`, `EventualSendTest` and
`TaskGroupTest`, 10 runs in each of the four cells (`runs/rule-2.txt`,
`runs/ten-*.txt`; again after the second reading, `rule-3.txt`,
`tenb-*.txt`, and after the third, `rule-4.txt`, `tenc-*.txt`), none red, and the whole kernel's tests with 1 and 8 workers.
**The kernel image's text is then 5 026 368 bytes, 18 426 over its ceiling**
(`aot-third.txt`, `size/`): the ceiling is that of a8e71041 and was not moved. The
cost was not read again. By reading, what the two readings changed adds to a
call with no promise in it two looks at empty lists, and a list of a
promise's numbers is kept only for one that has a promise as an argument.
Before the review:

`RemoteTest` with `RemoteProgramsTest`, `PromiseCarrierTest`,
`EventualSendTest` and `TaskGroupTest`: 20 runs in each of four cells (1 and
8 workers, interpreted and the default JIT), 80 of 80 green for each suite,
the number written before the first (`runs/rule.txt`, `runs/twenty-*.txt`).
The whole kernel's tests with 1 and 8 workers. The checker finds nothing in
the new classes (`hand/types.txt`).
