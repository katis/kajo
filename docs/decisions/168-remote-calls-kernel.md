# 168. Calls as kernel classes: the arrow takes every receiver, inside one image

2026-12-31. Brief: `docs/modules/remote-calls-kernel.md` (its "As
measured" and "As built" hold the details). Thirteen commits on
af7bdb2b: the build agent's e49b0b62, cd485494, a8e71041, 7d7a7f6b; its
answers to three review readings ee2ec4c4, 9ccc0878, 04a3f097, e22bf688,
cc1ccd55; the main session's 166aa9c6 (the ceilings), 02253c3d and
ebffab47 (the tests' waits and a serving target). Smalltalk in `kernel/`
and its tests, the texts, and two size ceilings; nothing under
`Sources/`, `lower/`, the checker or the colourer. No wire: both sides
of every connection are in one image.

## What is not met, first

 - **A fault of the VM's, older than this module, found and not fixed.**
   With exactly two workers and the default young collector (`--young
   offload`), a Process that loops in `ProcessorScheduler yield` keeps
   the young collection of a Process on the other worker from ending:
   its wait for the epoch lasts as long as the loop (`ycEpochWaitP99ms`
   308 with two workers against 4.9 with three; `ackMaxMs` fast in
   both). Not with one, three, four or eight workers, and not with
   `--young stw`. Shown on the kernel of af7bdb2b, with no class of this
   module, by a ten-line probe: one Process makes 60 000 small Arrays,
   the other loops in yield until it is done, and it is never done. Why
   the spinner's worker never passes the epoch is not known. It is a
   concurrent protocol's fault and gets its own module, starting in the
   model: the next job. This module's tests step around it (their waits
   sleep between looks); `TaskGroupTest>>await:` and other older waits
   still loop in yield and pass.
 - **The cost.** A call and its `value` reads 33.4 microseconds with one
   worker interpreted (19.6 with `--compile all`) against the bound of
   20, and 50.9 with eight against 100. That is the reading of a8e71041,
   before four rounds of fixes; **it was not read again.** The classes
   cost more than the try's (26.6 and 38.7 on the same day), 4.5 and 8.9
   of it the group's ownership (D5). Nothing was tuned; the owner's
   answer of 2026-12-29 is that the 20 is no condition.
 - **The fast gate was red twice** before it was green, on things the
   builder's runs, the review and the main session's first checks all
   missed ("The two reds" below).
 - **No device and no weekly run.** One night (2026-12-31, on ebffab47,
   every gate green, the loaded sanitizer and `linux` among them).
 - **A call sent by a Process in no group belongs to nobody**: its error
   is silent when nobody asks. D8 has no group to give it to until
   `fork` joins a group (D1, the owner's yes of 2026-12-30, not built).
 - **An object has a line for each connection, and a second one at
   home.** Two clients with a connection each may be inside one object at
   once; and one client over one connection can be, when a `Remote` that
   went home is sent to there (shown by the review's probe). CALL-7
   claims only one connection. Decided against on 2026-12-30 (below);
   not built.
 - **Two ordinary shapes stand still until the limit** (30 s): an
   argument whose maker calls the receiver back (`a <- echo: (b <-
   askBack: a)`, the form the design's part 1 recommends), and a served
   method that waits through a group or a task it spawned. The try did
   the same (153); the stepping aside is a change to the line's rule and
   is not built.
 - **A Process that dies where it stands** (a VM error) while it holds a
   connection's lock stops that connection, and one that leads a group's
   wait leaves the group's waiters behind it. Both are older than this
   module (`Mutex`, `SharedSignal`).
 - **Entries that stay**: a promise inside an answer, or inside what an
   argument became, that nobody settles keeps an entry on each side and
   one carrier until the connection ends; for the local connection that
   is the image's life.
 - **Held by no test**: a line's rest not started after a close; failures
   down a chain ended one after another; naming nothing in `settle:`
   after the connection has ended; the carriers' set form against a
   block taken back as the end is told is held by 2000 rounds, not by a
   made order. `testHearingOfTheEndOnTheEventLoop` does something only
   in the Mac shell. One removal (`no-limit`) hangs by its nature.
   `testACallPassedOnEndsWhenItsDeadPasserIsFound` has a clock of 30 s
   in it.
 - **The debugger does not stop in a called method**, and an Ephemeron
   cannot be given up: as the brief allowed, neither looked into.
 - **No model of the two tables, no wire.** "As built" lists what the
   model has to hold; `#local` accepted from any side must go before a
   wire.

## Expected results that moved

 - `scripts/native-check.sh`, the size ceilings: 4 513 071 and 4 513 075
   became 5 126 895 and 5 126 813. The text of the product's subset went
   from 4 491 184 to 5 026 368 (kernel image) and 5 026 288 (Sample
   image), 11.9 percent, measured by the gate's own script on cc1ccd55;
   the ceilings are those and 2 percent. The builder's a8e71041 had set
   5 007 942 and 5 007 718 from its own cell, and the review's rounds
   passed them. With the two test commits after, the text is 5 033 572
   and 5 033 504; the comment in the script names the earlier reading.
 - The kernel has 501 tests, was 398.
 - `EventualSendTest>>testAnObjectThatTakesNoEventualSend` (row IMG-19)
   expected `doesNotUnderstand:` of the one selector; it now expects a
   promise broken with `RemoteRefused` and its text.
 - New rows TASK-22 to TASK-24 and CALL-1 to CALL-17.
 - In task groups' own code, beside new protocol: `SharedSignal>>tell:`
   replaces `tell:from:` (a loop where it nested); `Promise>>settle:with:`,
   `tellOver` and `waitUnless:` changed for the carriers and the wait's
   seam; `Promise class>>new` is typed `^<Instance>`;
   `TaskGroup>>setIndependent:outer:`. TASK-1 to TASK-21 and
   `TaskGroupTest` are unchanged.

## Decided

 1. **Every object takes the arrow.** `Object>>eventualSend:withArguments:`
    sends through the connection inside the image (153). A `Remote` goes
    over its connection; a call's promise names the answer to come
    (pipelining); any other promise takes the message in its own line
    and sends it on to what it becomes, in the order sent; a
    `RemoteObject`, a block, or an instance of a class whose class side
    answers true to `passesByReference` is called through the local
    connection, one call at a time.
 2. **A receiver whose class does not pass by reference answers a promise
    that is broken** with `RemoteRefused`, and the text says what to do.
    The brief's rule 1 said "any other object: through a connection
    inside the image"; the letter is not what was built. It follows from
    153 and 154 (a fake and the peer agree; such an object can never be a
    peer's) and from the design's "nothing passes by reference unless its
    class says so". **The owner, 2026-12-30: keep refusing.**
 3. **The local connection is one loop**, its own other side, and has no
    Process when nothing is under way: a `kajo run` with local sends
    ends by itself.
 4. **`Promise` has a protocol for who carries it**: `hearOfEnd:` (any
    number of blocks, no order, not asking), `hearNoMore:`,
    `resolveApart:`, `breakApartWith:`, `beAsked`, `whileWaiting:`.
    `TaskGroup outermost` is a group inside no other.
 5. **A call's promise settled by hand ends the call as a cancel does**
    (`resolve:` and `breakWith:` are public on every promise, D4).
 6. **A message passed on has the limit of its call**, not one of its
    own, and ends with it: by the cancel, by the call's failure, and when
    its passer died.
 7. **What crosses is decided by class identity**, not by asking the
    object; inside the connection's lock only `identityHash` is sent to
    an object and `lookupSelector:` and `name` to its class.

## The owner's answers, 2026-12-30 (a question dialog and a later message)

 - Plain objects and the arrow: keep refusing (2 above).
 - Should an object have one line for all its callers? "Maybe check how
   capnweb and other prior art handles this. Choose the best one, not
   the one easiest to implement". Read the same evening: Orleans runs
   one request at a time for an activation whoever calls, with re-entry
   inside one call chain and marks to interleave; E, Goblins and Agoric
   have one queue for a vat; Cap'n Proto delivers the calls on one
   reference in the order made; Cap'n Web runs on JavaScript's one event
   loop and interleaves at awaits; a Durable Object has one stream of
   events whoever the client is. None scopes the exclusion by
   connection. **Decided by the main session under the owner's word:
   one line per object, for all connections and at home.** To brief: the
   line belongs to the object and not to a connection and an object; the
   chain that re-entry reads must mean the same over every connection
   and must not be forgeable by a peer.
 - `fork` joins the group (D1): yes. Every Process belongs to a group,
   `[...] fork` is `spawn:` in the current one and answers its promise,
   the app has a root group. Its own module.
 - Later: "Ok, I think we can just proceed with the previously decided
   approach. Maybe a way to inherit from a "DurableObject" equivalent
   could be useful in some cases, to prevent the slow methods from
   holding up every caller." Read as: the line's default stays (held
   across a wait, re-entry for the waited chain, 153), now with the
   owner's word; and an idea for the line's brief, said with "maybe": a
   class to inherit from whose calls give the line up while they wait
   (`RemoteObject>>lineRule` answers nil or `#noLine` today; a third
   rule fits), with its pitfall said: the object's state may have
   changed after every wait.

## The review

Four readings by one review agent that had the brief, the commits and
the rules, not the builder's reports.
 - The first (af7bdb2b..7d7a7f6b) found, each shown by a probe: a cancel
   lost while a call is passed on; the plain promise of an answer leaving
   the connection (a block before the line moves, a block in the reader,
   never settled after a close); `within:` cut short for a passed-on
   message; a task waiting for an unsettled argument keeping a run from
   ending; a public `beOutermost` undoing TASK-9; `flatten:` asking the
   object what it is; code of a user's class inside the lock; a call's
   promise settled by hand leaving its call; CALL-4 held by no test; a
   removal failing by accident; waits with no ceiling.
 - The second found two faults the fixes brought: carriers nested one
   inside the other (40 000 calls given one promise killed the Process
   that resolved it), and an inner call with no limit living for ever
   when its passer died. The builder found the same nesting in
   `SharedSignal>>tell:from:`, older than the module.
 - The third found two more: `hearNoMore:` racing with the telling of the
   end (blocks never told, one told twice, an error that would end a
   connection's reader), and the inner call outliving when the dead
   passer was found by the group's leader; and a test that left the
   shared local connection behind a dead leader, green only by the order
   of the suite.
 - The fourth found nothing against the code.

## The two reds

The builder ran the kernel's tests with one and eight workers under
`kajo test`, 40 of 40 in each round, and so did the review. The Swift
test `WholeKernelTestRunTests.testRunOfTheWholeKernelReplies` runs them
through a serving target with two workers, and nothing else in the fast
gate does.

 1. On 166aa9c6 it got no reply in 1800 s. With two workers under `kajo
    test`, three new tests stood still: the VM's fault above, met by
    waits that looped in yield beside a Process that allocates. The
    waits now sleep between their looks or wait on a promise
    (02253c3d); 10 of 10 whole runs with two workers after, 3 of 3 each
    with one, three and eight.
 2. On 02253c3d it got no reply again, with the same words. The second
    cause had stood behind the first: in a target that serves, an error
    that nobody handles stops its task for a debugger, and two new
    tests let a task fail so and waited for it
    (`PromiseCarrierTest>>testAGroupInsideNoOther`,
    `RemoteTest>>testAGroupWaitsForItsCalls`). `TaskGroupTest` has had a
    stand-in for the developer since task groups (152); the new classes
    had none. A serving `kajo` and `kajo debug list` named the stopped
    task and its error. The first test now handles its error in the
    task; `RemoteTestCase` has the stand-in (ebffab47). In the same
    gate two byte-for-byte tests were red on a method the main session
    had put out of the writer's order in 02253c3d. Every other gate of
    the 16 was green.

## How it was checked

A rule written before the hand-back was read, and two more written at
each red, are in the main session's scratch.
 - The diff against the rule: only `kernel/`, the texts and two
   ceilings; one method on `Object`; no `instVarAt:`; the rows name
   tests that exist.
 - A probe of the main session's own, its twelve expected lines written
   before the builder's tests were read (a local call, a pipelined one,
   an error, the order of one object's calls and one inside at a time, a
   plain object refused at the send and broken at the ask, a run that
   ends by itself): every line as expected on 7d7a7f6b, 9ccc0878 and
   ebffab47, with one, two and eight workers.
 - The builder's removals: each of the rules it names, taken out, fails
   a test (`no-limit` hangs). The main session took out `hearNoMore:`'s
   guard after its own test changes: the race test fails with two and
   with eight workers.
 - Through a serving `kajo` with two workers on ebffab47: the whole
   kernel, 501 of 501, 3 of 3. Plainly: 501 of 501 with two (3 runs),
   one, three and eight workers.
 - The fast gate, whole, on ebffab47: 16 of 16 gates green in 2863 s
   (`swift-test` 853 s, with the whole kernel's reply; `native-cc`
   under the new ceilings).
 - `linux` on ebffab47, twice: the night's run with every piece and the
   loaded one (1873 s), and a run by hand of the gate's default pieces
   (the build, the golden runs, the kernel's tests, the stop, the VM's
   845 tests; 1038 s). Both green.
 - The night of 2026-12-31 on ebffab47: every gate green; the A/B rows
   between 0.990 and 1.010 against the last green night's commit.

## Found beside

 - The VM's fault with two workers (first above).
 - A group's wait has no way past a leader that died where it stood
   (`SharedSignal`); by reading, `Process>>terminate` past its budget
   does that. Older than this module.
 - `Promise>>tellOver:from:` nests for a user's own `whenOver:` blocks.
 - A table with thousands of calls under way is slow (20 000 pipelined
   take 9 s): removal from a Dictionary with consecutive keys, by
   reading.
 - The native text grew more than the source in the fix rounds: the
   product's subset took in 35 and 16 more methods (`BlockClosure>>cull:`
   among them).
 - After a whole run through a serving target one stop is left, "Error:
   TranscriptTestProbe cannot print itself": an older test's, by its
   name; not looked into.

## Leads

 - One line per object: its brief, with the chain's identity across
   connections, the stepping aside for an argument's promise, and the
   class whose calls give the line up at a wait.
 - `fork` joins the group, with a root group.
 - The checker's one rule for the arrow.
 - A model of the two tables before any wire.
 - The connection's class-side state (`local`, the marks' cache) against
   "class-side state goes early" of the confined-code design.
