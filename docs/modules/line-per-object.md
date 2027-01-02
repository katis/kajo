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
