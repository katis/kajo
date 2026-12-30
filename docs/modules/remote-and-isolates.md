# Remote references and isolates: a proposal

For the owner to read. When it was written nothing was built and nothing
of Kajo was run for it. Since then task groups, the arrow and eventual
sends inside one image are kernel classes; "As built" under parts 1 and 7
says where they are and what they do otherwise. What other systems do, with a link for
each claim, is in `docs/modules/remote-and-isolates-survey.md`; this file
says what Kajo could do, and its part 8 has the owner's answers.

## Status

Asked by the owner on 2026-12-24 as one study of two ideas from a longer
list: "a capnweb-style Smalltalk RPC built into Kajo" and "isolated code
in the same VM for sandboxing AI agents or untrusted code". The owner's
words on it: "I'm interested in the Newspeak approach as well. We can
still do big changes to the language since there are no users. The
capnweb-style RPC might need some more advanced type system features,
like the 'this is an object `A`, but also a `Promise<A>`'."

Written by a study session on a branch of its own. It read the
repository's documents and public sources. It built nothing, ran no gate
and measured nothing: every number here is quoted from a document that
is named beside it, and every "is cheap" or "is small" is a starting
position for an experiment, not a finding.

The owner read the first version's summary the same day and narrowed
what isolation is for: "Is the isolate approach mandatory?", and then
the words at the head of part 4. The second version confined the
agent's code with a list of opened kernel methods. The owner's answer
to that: "I dunno, seems like a lot of work for an approach that is not
very general. Wouldn't the Newspeak approach be more of a general
solution?" The third version made the Newspeak direction the main
line.

**The owner has then answered its questions** (part 8 has the answers
in the owner's words). This fourth version records them, takes the
task-groups proposal into part 2, gives Kajo a wire of its own and
lists the channels that move onto it (part 1), makes the end of
class-side state a stage (part 5), checks the design against the
owner's "pit of success" (part 6), and has two experiments done on
paper in `docs/modules/remote-and-isolates-paper.md`.

## The idea

One rule: code can do what the objects it holds let it do, and nothing
else. Nobody has to list what is forbidden. This is the
object-capability model, and it is how E, Newspeak, Cap'n Proto, Cap'n
Web and Hardened JavaScript work.

Across images the rule is a **remote reference**. It stands for an
object that lives somewhere else: in another image on this Mac, on the
phone, on a server. You send it messages. Each answer is a **promise**:
a value that is not known yet. You can send messages to a promise at
once, and they travel together with the first one (pipelining).

Inside one image the rule is a **module**: code that names nothing but
what it defines and what it was handed. An agent's code is a module
that was handed few things. For the rule to hold, an object must not
be a way to everything else, so reflection moves off objects into
**mirrors** that are handed over or not, only the kernel may make a
method with a primitive, and a method is public or it is the object's
own.

This is the Newspeak direction, cut for Kajo. It is a change to the
language, made in stages, and the agent is one of the things it
serves.

## What is decided, in short

The owner's answers of 2026-12-24 (part 8), and what this study decided
under the owner's delegation (part 2, D1 to D11).

1. **Remote messages are a library in Smalltalk** over transports the
   host owns. A remote reference is an ordinary object with a small
   protocol of its own. It is not a `doesNotUnderstand:` proxy.
2. **The wire is Kajo's own**, with no compatibility goal. **Every
   ad-hoc channel moves onto remote messages in the end**; the timing
   waits for a measurement.
3. **Work is owned.** A task group owns what it starts, `fork` starts
   a task in the current group, and what a task answers is a promise
   (part 2, which now holds the task-groups proposal).
4. **An eventual send is syntax**: `receiver <- message`. It answers a
   promise. A promise takes eventual sends (pipelining) and `value`
   (wait), except on the UI's event loop.
5. **The type checker gets one rule for the eventual send** and one
   generic class, `Promise[T]`.
6. **The Newspeak direction, in Kajo's own cut, is the way to confine
   an agent**, in stages: only the kernel makes a method with a
   primitive (0); code can be a module that names only what it is
   handed (1); class-side state goes (1b); reflection moves to mirrors
   (2); methods are public or not, checked at the send (3). The agent
   is confined at stage 2 and fails closed at stage 3.
7. **Powers are handles**, and the short form of a handle narrows the
   most. A harness is built from them. Kajo does not ship a harness.
8. **Two experiments, then stage 0.** Both experiments are done on
   paper; one needs a build agent to finish.
9. **A heap for each isolate is a later option.**

Each has its reasons below, with what is not known said first.

## 1. Remote messages

**As built (2026-12-30, `docs/modules/remote-calls-kernel.md`).** Everything
in this part but the wire and the transports is in `kernel/Remote/`, with
both sides of a connection in one image. The classes differ from the text
below in these points:

- The object a message goes to need not be a remote reference: every object
  takes the arrow, and one of this image is reached through a connection
  inside the image (decision 153).
- A remote reference refuses `value`, `size`, `at:`, `at:put:` and `copy`
  itself, since every other object answers them.
- A refusal of an argument is signalled at the send, so a handler around the
  `value` does not see it. A refusal by the called side (no such method, no
  mark) breaks the promise.
- Every answer comes back, asked for or not: a broken one that nobody asks
  for is the group's error (D8), so there is no "want the answer".
- There is a message the list below lacks: "this answer is named no more"
  (`#finish`). Without it the called side would keep every answer.
- A key of a Dictionary passes by copy only.
- The debugger does not stop in a called method yet: a call catches every
  Error to send it back.
- An object's line is one for each connection it was given out over: calls
  that come over two connections may overlap.
- A connection inside one image is saved with the image and goes on when it
  resumes, since both its sides are there. What is said below about a saved
  image is for a connection to another one.

Not known: what one call costs; in which order calls that arrive
together should run; whether a release that waits for the collector is
soon enough. The nearest number is the development protocol's: an
`evaluate` of `3 + 4` over a Unix socket takes 0.21 ms from the request's
write to its reply (`docs/modules/development-protocol.md`, "The
protocol's latencies"). A remote call should cost about that between
two processes. Nobody has measured one between two VMs in one process.

### What a remote reference is

An instance of an ordinary kernel class, here `Remote`. It holds its
connection and a number. It understands a few messages of its own
(`release`, `isBroken`, `whenBroken:`, `printOn:`) and it is the
receiver of eventual sends. An ordinary send of anything else to it is
a plain `doesNotUnderstand:` error that says "send with `<-`".

Why not a proxy that passes every message on, as Pharo's Seamless,
Spoon and Cap'n Web's stubs do:

- In Kajo `==`, `~~`, `class`, `isNil` and `notNil` are answered inline
  for every receiver and never sent (`docs/modules/object-model.md`,
  "Special sends"). A proxy cannot forward them. `promise isNil` would
  answer false for a promise of nil, silently.
- Every selector that Object understands stays local: `printString`,
  `=`, `hash`, `size`, `at:`, `copy`, `value`. A remote interface with
  a method named `size` or `name` would be half remote and half local,
  and nothing would say so. A proxy class with no superclass forwards
  more, and then breaks every collection, inspector and debugger that
  holds one.
- A remote send can fail, can take a second and can be cancelled. Code
  that cannot see which sends are remote is hard to reason about.
- Smalltalk has been here. rST's to-do list had an item to get around
  `class` so that the inspector behaves. SqueakElib's author reported
  that tools mishandle promises that look like objects. Croquet's
  Andreas Raab called far references that look like near ones a bug,
  and fixed it by making the far reference a plain subclass of Object
  and the far send explicit. Spoon went the other way and put the proxy
  into the VM's lookup, which is the only way to make one complete.

The VM does not need to know what a remote reference is. Nothing in
this part touches the VM core.

### What passes by copy and what by reference

By copy: nil, true, false, numbers, Characters, Strings, Symbols,
ByteArrays, and Arrays, OrderedCollections and Dictionaries of things
that pass. A message is a tree: a cycle is refused.

By reference: an instance of a class that says so, a block, a `Remote`
and a `Promise`. A `Remote` that goes back to the image it came from
arrives there as the object itself.

Everything else is refused with an error at the sender, before anything
is sent. Nothing becomes a reference by default. This is Cap'n Web's
rule and the opposite of Seamless's and rST's, where an object travels
by reference unless its class says otherwise, and both say they have
no collection for what was handed out.

**Only methods marked `<remote>` can be called from outside.** Smalltalk
has no private methods, so "every method of the object" would include
`instVarAt:`, `perform:`, `become:` and `class`, and one answer of
`class` by reference would hand over the compiler. The target checks
the mark on every call, as it checks every request today (DEV-2). A
block answers `value` and its argument forms and nothing else. This is
the `<devProtocol>` pragma's idea, made general:

```smalltalk
Account >> balance ^<Money> [
    <remote>
    ^ ledger balanceOf: self
]
```

Types are not checked at run time (they compile to nothing), so a
`<remote>` method checks its arguments itself, as a primitive does. A
caller can pass a reference where a String was declared.

### Pipelining

```smalltalk
session := api <- authenticate: token.
name := session <- profile <- name.
label text: name value
```

Three messages leave together. The second and third name "the answer of
the one before" as their receiver. One answer comes back. `value` waits
for it. On the phone's link, where a round trip is the network's, this
is the whole reason to have promises.

A promise can also be an argument: `shop <- order: (cart <- total)`.
The other side puts the answer in before it runs the method.

Not in a first version, an idea only: Cap'n Web's `map`, where a block
is run once against a recorder and the recording is replayed for each
element on the other side. It would read `users <- collect: [:u | u <-
name]`. It sends no code, only messages. It needs care (the block
cannot branch on what it is given) and it can wait.

### Errors

An Error in the called method breaks the promise. Every message that
was sent to that promise is broken with the same error, and so on down
the chain. `value` on a broken promise signals a `RemoteError` in the
Process that waits, with the remote error's class name and message
text. So an error handler is written once, around the `value`, like any
`on:do:`.

What does not cross: the exception object, its Contexts and its stack.
In a development image the text of the stack may cross as a String.

In development the called side keeps Kajo's rule: an unhandled error
stops its Process for the debugger where the host says a debugger can
come. The promise then stays unanswered while the Process stands
stopped. Proceed, and the caller gets its answer; terminate, and the
promise breaks. This is the one place where Kajo does more than any
system in the survey: the far side of a failed call is alive and can be
fixed and retried.

A lost connection breaks every promise and every reference of that
connection with `Disconnected`. Nothing reconnects by itself. What to
do then is the caller's choice, with `ifUnavailable:` and
`retry:within:` of part 2: only the caller knows
whether running a call twice is the same as running it once (the
development protocol's "not-retried" kinds are this knowledge, written
into a client).

### Cancelling

Cancelling a promise sends a cancel. The called side terminates the
Process of that call, which runs its `ensure:` blocks. This is part
2's rule, "cancelling is not an error", across the wire. The
caller does not wait for the other side to confirm: it cannot trust it
to.

### Lifetimes, across a collector that moves objects

Each side of a connection keeps two tables: what it has given out
(exports) and what it holds of the other side (imports).

- The export table is an ordinary object in the heap that holds the
  exported objects strongly, by number. In Kajo an oop is the offset of
  an entry and never changes when the body moves
  (`docs/CONTEXT.md`, "Oop"), so the table needs no pin and no new kind
  of root. Only numbers cross the wire and the host surface: "no oop
  crosses the host surface" holds as it is.
- The same object exported twice gets the same number and a count, so
  `==` between two references to one remote object is true.
- A reference is released by `release` or by the end of its
  connection. Releasing with the end of the task group it arrived in
  is an idea, not a rule: it would break a reference that was kept.
  Releasing sends the count back, and the exporter drops the object
  when its count is zero.
- The collector is the net, not the plan. An Ephemeron per `Remote`
  releases one that the program forgot, as a dead view wrapper's handle
  is released today (HOST-7). But an Ephemeron fires only when a full
  collection finds it, a small `Remote` here may hold something large
  there, and a cycle across two images is never collected. Cap'n Web
  gives the same two reasons for not relying on the collector at all.
- A saved image holds its `Remote`s and promises. When it resumes, every
  connection of the earlier launch is over: they are all broken, as an
  `ExternalAddress` of another launch is refused (ADR 0017) and as a
  resumed image ends the requests it was saved with (DEV-14).
- A reference that outlives its connection (Cap'n Proto's level 2) is
  not in this proposal. If it comes, its secret is the host's to keep:
  "a token never enters the image".

### Order

This is the least settled part.

What is sure: one connection is one ordered stream, so messages arrive
in the order they were sent.

What is not: in E and in JavaScript one thing runs at a time, so
"arrive in order" is "run in order". Kajo runs Processes on many
workers. The development protocol runs each request in a Process of its
own so that a test run or a stopped request never blocks the next, and
says "requests of one connection may be answered out of order". With
that rule alone, `log <- add: 'a'. log <- add: 'b'` could run b first.

Starting position, for the first experiment to break: each call runs in
a Process of its own, and **calls to one object do not overlap**: an
exported object has a line, and the next call to it starts when the one
before has ended or has answered with a promise. Calls to different
objects run beside each other. A call that stands stopped for the
debugger holds only its own object's line. An object can say that it
needs no line.

The cost of a line is the classic one: a call that waits for an answer
that needs the same object again waits for ever. In development the
debugger can show the cycle of waiting Processes. Swift's actors chose
the other way (a call that waits lets the next one in) and pay with
state that changes under a method. I would start with lines and no
re-entry.

**Step R1 broke this (2026-12-26, decision 153).** Five short programs
stand still under a line with no re-entry, two of them the ones this
study's own examples lead to (a block passed by reference that asks the
object back, a listener). The default is now a line with re-entry for
the waited chain: a call comes in while the holder waits for an answer
that the call is part of, and only then, as a plain send in one Process
can be called back. An object or a method can still say it needs no
line, and D9's limit ends what still stands. No line at all lost the
order of sends and whole updates with eight workers, silently.

One known hole, left open on purpose: when a promise's answer turns out
to be an object in the caller's own image, messages sent before and
after that moment could take two paths and pass each other. Cap'n Proto
has a mechanism for it (the embargo); Cap'n Web has a note in its source
that asks whether it needs one. A first version sends every message to
a promise the long way for the promise's whole life: slow in that one
case, and ordered.

### The wire

The owner's answer 14: "Kajo's own format". The ideas are E's and Cap'n
Web's. The wire is designed for Kajo and need not match any other.

The messages are the small set that Cap'n Web arrived at: call (the
result gets the next number, which is what lets a later message name
it), want the answer, resolve, reject, release, cancel, abort.

What a wire of its own can do that a borrowed one cannot:

- **Kajo's values as they are.** A SmallInteger and a LargeInteger
  exactly; a Float bit for bit; a Character; a Symbol that is not a
  String; a ByteArray as bytes. No `undefined` and no property paths:
  the one thing that can be done to a reference is to send it a
  message.
- **Selectors as numbers.** A selector is a Symbol. The first time one
  crosses, it gets a number for the connection; after that a call is a
  few small integers. The receiver checks the argument count against
  the selector's spelling before it looks anything up.
- **A class that passes by copy crosses with its module's name and its
  shape.** The receiver refuses an instance that it would build wrong,
  where a wire of plain maps would build a look-alike.
- **Tables that fit the collector.** An oop never changes, so an
  export's number can be the index of a plain Array for the
  connection's life, with the count beside it. Nothing is pinned and
  nothing is looked up by hash.
- **Sizes first.** Every message begins with its length and every
  string and array with its count, so the host refuses what is too
  large before the image allocates anything. The limits are the
  image's own.
- **Two forms of one wire.** Lines of text first: the host has a
  bounded reader for JSON lines today, with a fuzzer, and the tools
  can show such a line. A binary form later, by a rule written before
  the numbers. The messages are the same.
- **A version in the first message**, with the kernel's, as the
  Bonjour record carries today.

What is given up. A Kajo app cannot call a Cap'n Web server, or be
called from a browser, without an adapter on one side. Nobody else
finds this wire's faults: Cap'n Web's is exercised by its maker's own
products, and its open questions (the embargo is one) are worked on by
other people. There is no second implementation to test against, so
every test of the wire is Kajo's, and its document is Kajo's to keep.

### The transports

Each is owned by the host:

- inside one image, for tests and for the local target;
- the Unix socket and TCP that the development protocol has;
- a WebSocket from an app to a server of Kajo's own. This needs the
  HTTP client for apps that is missing today;
- between two VMs in one process, if a heap for each isolate is ever
  wanted (part 4's last section).

No token passes through the image. A connection reaches the image
already opened, or not at all.

### Every ad-hoc channel moves here, in the end

The owner's answer 12: "Not now, measure first. But I do want to move
all possible ad-hoc communication to the RPC eventually". So the
direction is decided and only the timing waits. The channels, found in
the repository, and what each would need:

| Channel | What it is today | What moving it needs |
|---|---|---|
| The development protocol | JSON lines of requests, replies and events (`Sources/KajoDev`, `kernel/Development`). Its clients are the tools' `DevClient` and the `kajo` commands `eval`, `compile`, `browse`, `debug`, `test --target`, `request` | A session is a connection and `DevSession` its first object. A handle becomes a reference (`inspect.release` is a release already). An event becomes a call on a listener that the client hands over. A Swift side of the wire, for the commands. The fourteen DEV rules proved again, each with its test, and the fuzzer on the new reader |
| The event stream of a run | NDJSON events (`run.*`, `test.*`, `transcript`, `gc`), written through primitive 140, which is on Object, to the host's `events` callback; `kajo test` prints them, and `tests.ndjson` and the JUnit file are made from them | The host as a receiver of messages: the image is handed a reference to the host's sink. This is also what replaces `Transcript`'s class-side state (stage 1b) and takes `emitEvent:fields:` off Object (stage 2). The files that gates read stay as what the sink writes: they are expected results |
| The client transport | Operations named by Strings through primitive 164 (`'connect'`, `'close'`, `'targets'`, `'pairing'`, `'chooseProject'`), answered as UI events (`line`, `linePart`, `lost`, `targets`) | It becomes the transport under remote messages. What is left, pairing and choosing a project directory, is messages to an object of the host. Tokens stay in the host |
| The view calls | Primitive 150, with operation and property names as Strings (`'width'`) and a handle for each native view; events come back through the event queue | A native view is a handle to an object of the host already. As messages it needs a form with no text in it, and the hop to the main thread. It is on the path of every frame, so it moves only if a rule on frame time says that it costs nothing. The last to move, and the one that may turn out not possible |
| MCP | JSON-RPC, a standard from outside | It stays. It is an adapter over whatever the tools speak |

Not channels in this sense, and left alone: the launch arguments and
result lines of the shells (a command line and a log), the lowering's
interface (C functions and a text of facts inside one process), the
Bonjour record and the targets file (discovery), and the counters a
host reads.

The measurement that the timing waits for: from a recorded session, how
many requests one inspector and one debugger step send, and what they
cost on the phone's link. With pipelining the inspector could follow a
path of three slots in one round trip, where today each step is a
request. The development protocol moves when that number says the link
is the slow part, and by tools one at a time: the new messages travel
on the same connection under the same session, beside the old kinds.

## 2. Tasks, promises and the arrow

This part now holds the task-groups proposal too
(`docs/modules/task-groups.md`). The owner on 2026-12-24: "Merge the
proposals, I think I'm not needed here. Just make sure the design makes
it easy to do the right thing. 'Pit of success' and all that." So the
open questions of that proposal, and the points where it met promises,
are decided here. Each such decision is listed once, under the heading
"Decided under the owner's delegation", with a number (D1 to D11), and
the text points at the number where it uses one. Part 6 states the
rule they were decided by and checks the whole design against it.

Not known: how the arrow reads after a week of use; where a line for
each object deadlocks; what a group costs when a screen starts a
dozen. The task-groups examples were tried as throwaway classes on
today's kernel (about 130 lines, one worker); promises and the arrow
were not tried at all, and the grammar was not tried in either parser.
One fact was checked by search: `<-` occurs nowhere in `kernel/`,
`tools/`, `types/` or `apps/Shared/smalltalk` today.

### The idea

Today `[...] fork` starts something that nobody owns. If the screen
that started it closes, it goes on. If it fails, whoever started it
never hears.

A **task group** owns what it starts. Two promises, in the plain
sense of the word:

1. When the group ends, everything in it has ended. Nothing is left
   behind.
2. An error in a task always reaches somebody.

A **promise**, in this proposal's sense, is what a task answers: a
value that is not known yet. `value` waits for it. The same object is
what a message to another image answers. So there is one way to say
"not yet", whether the work is a Process here or a method there.

### Four words

- `TaskGroup run: [:group | ...]` runs the block with a group and
  answers when everything in it has ended. If one task fails, the
  others are stopped and the error is raised here. `TaskGroup
  independent` is the other kind, where each task ends on its own.
- `group spawn: [...]` starts a task in that group and answers its
  promise. `[...] fork` does the same in the group that the running
  Process belongs to (D1).
- `receiver <- message` is an **eventual send**. It answers a promise
  at once. To a remote reference it sends the message across. To a
  promise it sends the message to whatever the promise becomes
  (pipelining).
- A promise takes `value` (wait, and raise its error here),
  `valueWithin: 10 seconds`, `cancel`, `whenResolved: [:v | ...]`,
  `whenBroken: [:e | ...]`, `isResolved`, and `<-`.

### Waiting for a few things together

```smalltalk
TaskGroup run: [:group |
    user := group spawn: [database loadUser].
    balance := api <- fetchBalance.
    self show: user value balance: balance value]
```

One is a task here and one is a call to another image. Both are on
their way before either is waited for. If one fails, the other is
stopped (the call is cancelled, D5), and the error is raised where
`run:` was sent, like any other error.

### A screen with a dozen calls

Here one failure must not take the rest down, so the screen uses the
other kind:

```smalltalk
DashboardScreen >> open
    tasks := TaskGroup independent.
    tasks onError: NotSignedIn do: [:e | tasks cancel. self askToSignIn].
    sections do: [:section | tasks spawn: [self load: section]]

DashboardScreen >> load: section
    [section show: (api <- fetch: section name) value]
        on: NetworkError
        do: [:e | section showRetry: [tasks spawn: [self load: section]]]

DashboardScreen >> close
    tasks cancel.
    super close
```

Each call decides what its own failure looks like, where the call is
made:

```smalltalk
messages show: ([(api <- messages) value] ifUnavailable: [#()]).
weather  show: ([(api <- weather) value] ifUnavailable: [cache weather]).
balance  show: ([(api <- balance) value] retry: 3 within: 10 seconds).
```

What concerns the whole screen goes up once: twelve calls that all find
the user signed out ask for a sign-in one time. Closing the screen
stops what is still loading, here and on the other side, and no late
answer arrives at a screen that is gone.

### The rules

- **Cancelling is not an error.** A cancelled task runs its `ensure:`
  blocks and ends; no `on:do:` sees it. A cancelled call is told to
  the other side, which ends that call's Process the same way.
- **A time limit is a cancel with a clock.** The one who asked gets a
  `TimedOut` error. No wait for another image is without a limit
  (D9).
- **A group can limit how many run at once** (`tasks atMost: 4`).
- **Groups nest.** Cancelling a group cancels the groups its tasks
  made, the calls they sent (D5) and their timers.
- **A task inside a C function ends when the C function returns.**
  Nobody can safely stop C halfway. The group waits for it. A task
  that waits for another image does not make its group wait: it ends
  at once, and the cancel is sent after it (D6).
- **A group asks all its tasks to stop before it waits for any.** The
  try showed that stopping one Process waits for that one to end.
- **A connection is a group** (D7). Each call that arrives runs as a
  task of the connection's group. A lost connection cancels it, so
  nothing a peer started goes on after the peer is gone.
- **An error somebody handles goes to them. An error nobody handles
  is a bug.** In development the debugger stops in that very task
  while the rest of the app keeps running. In a released app the task
  ends, the error is written to the log and goes to the group, and
  the rest lives (D2). A broken promise that nobody asked is such an
  error (D8).
- **Waiting is for tasks, never for the UI's event loop.** `value`
  blocks its Process, which is cheap in Kajo. On the event loop it
  would freeze the app, so there it is an error in development (the
  owner's answer 10), and the form is `promise whenResolved: [:v |
  ...]`, which runs the block as an event, as `DevClient`'s replies
  arrive today.

### Decided under the owner's delegation

Each of these was decided by this study under the owner's delegation
of 2026-12-24, by the pit-of-success rule (part 6). Each is the
owner's to overturn.

- **D1. `fork` starts a task in the current group.** The task-groups
  proposal recommended keeping plain `fork` for "the few things that
  belong to the whole app". That leaves the old, short word doing the
  wrong thing: work that nobody owns. Decided the other way, which
  that proposal named as its alternative: every Process belongs to a
  group; `[...] fork` is `spawn:` in the current one and answers its
  promise; the app has a root group. Work that must outlive the group
  that starts it is spawned in a longer-lived group that the code was
  handed, by name. There is no way to start work that nobody owns.
- **D2. A released app does not end when a task hits a bug.** The task
  ends, the error is written to the log and handed to the group, the
  rest of the screen lives, and the group can be given a block that
  shows something in the broken section. As that proposal recommended.
  Ending the app is louder and loses the user's work.
- **D3. The words are `TaskGroup` and `spawn:`,** and what a task
  answers is a `Promise`. `Scope` says too little, `Nursery` is the
  collector's.
- **D4. One promise.** A task's result and a remote answer are the
  same kind of object with the same protocol. Code that waits does not
  need to know which it holds.
- **D5. A call belongs to the group it was sent in.** A Process knows
  its group, and a promise from `<-` is registered there. Cancelling
  the group cancels the call. So closing a screen stops its calls
  without the screen keeping a list.
- **D6. A cancelled group does not wait for another image.** It cannot
  trust it to answer.
- **D7. A connection is a group** for the calls that arrive on it.
- **D8. A broken promise that nobody asked is the group's error.** If
  a promise breaks and nothing has sent it `value`, `whenResolved:` or
  `whenBroken:` by the time its group ends, the group treats it as a
  task's unhandled error. `log <- add: line` with the answer thrown
  away cannot fail silently.
- **D9. A wait for another image has a limit by default.** A
  connection is made with a time limit for an answer, a call can
  change its own, and reaching it is `TimedOut`. A peer that is alive
  and silent cannot hold a task for ever.
- **D10. An eventual send to a local object runs at once** and answers
  a promise that is already resolved, or broken if the method
  signalled an Error. It must work, or no test can stand a fake in for
  a server (`FakeDevClient` is this pattern). E runs it later, after
  the current turn; Kajo has no turns to wait for. A starting
  position: step R1 tries it.
  **Withdrawn 2026-12-26 by the main session (decision 153), the
  owner's to restore.** Of nine short programs five gave one answer
  with a local receiver and another against the peer (an answer nobody
  waited for, a return out of a passed block, an argument that does not
  pass, a refusal at the send, an Array changed after it was sent). A
  fake stands behind a connection inside the image, and a local
  eventual send goes the same way.
- **D11. The short form of a handle narrows the most** (part 4):
  `files / 'notes'` is read-only, and a writable one is asked for by
  name.

### The arrow, and why it is syntax

The owner answered yes to the arrow (answer 9). The reasons, kept
short. The other way is an ordinary send to a proxy, as Cap'n Web and
SqueakElib do (`api fetchUser`, or `api eventual fetchUser`).

| | `<-` | A proxy |
|---|---|---|
| Which sends are remote | Seen in the source | Known only from the receiver |
| `value`, `size`, `printString`, `=` | Go to the promise. `p <- size` goes across | Stay local, silently, or need a class with no superclass |
| `isNil`, `==`, `class` | The promise's own, as written | The proxy's own, not what was meant |
| Types | One rule (part 3) | A type that copies another's protocol |
| The compilers | Both change; the Tonel form; the colourer | Nothing |
| Code written for a local object | Must be written with `<-` to take a remote one | Works by accident until it fails |

Kajo's types compile to nothing, so a type can never decide whether a
send is remote; it has to be the syntax or the receiver's class. The
syntax is the one a reader can see.

The arrow marks the one message after it, which keeps its own
precedence: `api <- at: 1 put: x` is one keyword message, and `session
<- profile <- name` is two unary ones, left to right. Both compilers
turn it into an ordinary send of one selector with the message as its
argument. No new bytecode, nothing in the VM.

### What it is made of

Ordinary Kajo classes on top of the Processes there are. Processes are
already cheap and already spread over the cores, so there is no new
engine under this. Two things came first and are done: a Process that
is stopped now finishes the cleanup it had begun, so cancelling leaves
no lock taken; and C calls that run long no longer hold up others. New
in the kernel: a Process knows its group (D1, D5).

Missing today and not part of this: an HTTP client for apps. The
examples need one, or a remote reference, to be real.

### What was tried, and what was not

Tried, for the task-groups proposal, in
`~/kajo-scratch/structured-concurrency/try/`: two calls of 80 ms
together in under 150 ms; a failure that stops a slow sibling and is
raised by `run:`; twelve sections of which two fail, each showing its
own thing; a sign-out that is asked about once; a close that ends
twelve loading tasks at once with no late answer; at most three at a
time.

Not tried: time limits, nested groups, a real screen, `ifUnavailable:`
and `retry:within:`, the debugger stopping in a task, many workers;
`fork` as a spawn in the current group; and everything about promises
and the arrow.

## 3. Types

Not known: how many lines the rule is, and how it behaves on real code.
The checker's nearest measured costs: generic methods were about 60
lines, and a scripting dictionary became protocol types in 78 µs
(`docs/decisions/43-optional-types.md`).

### What the checker has

Class types by inheritance; generic classes with invariant arguments;
block types; unions; `Self`, `Instance`, `Dynamic`, `Nil`; method
variables; overloads; signatures without a method; protocol types made
by code only (`TypeProtocol`, `ProtocolType`). Diagnostics only: nothing
is refused because of a type and the VM never trusts one.

It has no intersection of two types, no type computed from another
type's members, no variance and no bounds. The experiment found that no
annotation in the kernel needed them, and the owner's word was "don't
go overboard with the type system".

### What the owner's point needs

`session` is "a `Session`, but also a `Promise<Session>`": it takes
`Session`'s messages, each answering a promise, and it takes a
promise's own. Cap'n Web says exactly this in TypeScript:
`RpcPromise<T>` is `Promise<...> & Provider<T> & StubBase<T>`, where
`Provider<T>` is a mapped type that rewrites every method of `T` to
answer a promise. It needs intersection, mapped, conditional and
inferred types, and it still cannot stop `if (id)` on a promise, which
compiles and is always true.

### Three options

**Option 1: a rule for the eventual send.** With the syntax of part 2
the two protocols never mix: an ordinary send to a `Promise[Session]`
sees `Promise`'s methods, and an eventual send sees `Session`'s. So:

- for `r <- m: a`, take the type of `r` and take `Promise` and `Remote`
  off it; in what is left, `X`, look `m:` up as for an ordinary send;
- the expression's type is `Promise[R]`, where `R` is the method's
  result, with a `Promise` around `R` removed (a promise of a promise
  is a promise) and a `Remote` put around `R` when `R`'s class passes
  by reference;
- an argument of type `Promise[A]` or `Remote[A]` fits a parameter of
  type `A`, in an eventual send only.

```smalltalk
session := api <- authenticate: token.   "Promise[Remote[Session]]"
name := session <- profile <- name.      "Promise[String]"
name size.                "diagnostic: Promise does not understand size"
name value size.          "Integer"
```

`Promise[T]` and `Remote[T]` are ordinary generic classes. The type
language gains nothing. The side that only calls needs `Session`'s
signatures and not its methods, and Kajo has that already: a class
file of signatures without a method.

**Option 2: one built-in type that lifts another.** For way B (ordinary
sends to a proxy). The checker gets a type, `Eventual[A]`, whose lookup
is "`A`'s signature, with the result lifted". It is written in the
checker, as `Instance` and `Self` are, not in annotations. The promise's
own selectors must win over `A`'s, so a `Session` with a method named
`value` or `size` types correctly and means the wrong thing. The
checker cannot warn: both readings are well typed.

**Option 3: intersection and mapped types in the type language.** What
TypeScript does. A grammar for them, subtyping rules, and inference
through them, in a checker that today rechecks a changed method in
under a millisecond. It is the largest change and the one the owner's
"stay small" speaks against. Nothing else in Kajo has asked for them.

I recommend option 1. It needs the syntax; if the owner prefers way B,
option 2. Not option 3 for this alone.

One idea rides on it, not for now: the signatures of a remote interface
could be made by code from what the other side describes, as
`protocol.describe` lists the requests today. That is the owner's "type
providers", and the checker already takes protocol types made by code.

## 4. An agent in the running image

Written three times on 2026-12-24 (Status), and since then the owner
has said yes to its main line (part 8). The first version gave each
isolate a VM of its own. The second confined the agent's code with a
list of opened kernel methods and a check at the send (kept below as
the alternative not chosen). The owner asked whether the Newspeak
approach is not the more general answer. This version makes it the
main line, says what it does and does not give, and says where I still
differ.

Not known, and it decides this part: whether code written as a module
reads right in Kajo (nobody has written one); how many methods must
leave Object and its neighbours, and who sends them; whether a check
of a method's visibility can live where a send misses its cache.
Everything below is read from the kernel's source, the core's
primitives and the survey. None of it was tried.

### The goal

The owner: "provide an agent limited access to your running image, so
you could maybe limit it to not have network or disk access (or maybe
limited subset only), and the agent could not use any reflection magic
or whatever to bypass those limitations". And: "if a Kajo user wants to
build their own AI harness, they have the primitives to build things
like 'only touch files under this dir' or 'you don't have network
access, expect this RPC gateway provided to you'."

So: one image, one heap; the agent's code reaches what it was handed
and nothing else; Kajo gives the parts of a harness, not a harness;
"no reflection magic" is the hard requirement. Not goals: a limit on
memory or time, code from strangers, a cloud service.

### The answer in one paragraph

Yes: the Newspeak approach is the general solution, and with no users
this is the time for it. Code is written as a **module**: it names
nothing but what it defines and what it is handed. Reflection is not on
objects; it is in **mirrors** that must be handed over. Only the kernel
may make a method with a primitive. And a method is **public** or not,
checked by the VM at the send. An agent's code is then simply a module
that was handed few things. Nothing is special about it, and the same
four rules serve packages, tests and remote messages.

Three cautions belong beside the yes, and the rest of this part is
about them. Newspeak itself has not finished this in twenty years and
does not claim it. The general route does not make the audit smaller;
it makes it serve all code. And the agent is confined later than on the
narrow route: at stage 2, and it fails closed only at stage 3.

### What a harness author would write

The agent sends a module: a list of what it needs, and classes.

```
Module {
    #name : #NotesAgent,
    #imports : [ 'files <Directory>', 'ask <Gateway>',
                 'OrderedCollection', 'String' ]
}
```

The harness makes the module with what it chooses to hand over:

```smalltalk
notes := files / 'notes'.     "read-only; files is what the app was handed"
door := Revocable on: notes.
agent := source instantiateWith: {
    #files -> door front.
    #ask -> gateway.
    #OrderedCollection -> OrderedCollection.
    #String -> String }.
answer := (agent at: #Agent) new summarize.
door revoke
```

Inside the module `files`, `ask`, `OrderedCollection` and `String` are
the only names there are, beside its own classes. `Smalltalk` is not a
name there. Neither is `Mirror`. Every line of the harness is ordinary
Kajo in the one heap, and `summarize` is a plain send.

The parts a harness is built from: a **module** and the way to make
one; a **handle**, an object that is a power (`files / 'notes'` reaches
less than `files`, and cannot write: D11); a **revocable** front; and
the **mirrors**, which a harness simply does not hand over.

Two facts of today make the handles smaller than they sound. The file
primitives reach one directory, the sources directory the host opened
the VM with (HOST-9): a `Directory` narrows that, and a wider disk is
host work outside this proposal. And an image has no network today but
the development client's own transport, so "no network" is true of
every image now. When a network comes, it comes as a handle.

### Every way past a handle today, and what closes it

Read from `kernel/` and from `Sources/KajoVM` at 8778e875. The stages
are part 5's: 0 the rule on primitives, 1 modules, 2 mirrors, 3
visibility. Stage 1b, the end of class-side state, closes no row by
itself; it makes the fourth row true of a class as well as of a
module.

| The way | What it reaches today | What closes it | Stage |
|---|---|---|---|
| A primitive number in a method (`<primitive: 148>`) | Everything. The make primitive (143) accepts any number, and a primitive checks its arguments, not who calls it: the file primitive would write for a method of any class | The make refuses a primitive in a class that is not the kernel's | 0 |
| A C binding (`<cfunction:>`, 173), `Foreign` (174 to 181) | Anything | The make refuses a C binding in a module that was not given C. The host's switch stays above that | 0 |
| A class name. The compiler binds the class itself into the method's literals | Every class, and through it most rows below | A module's method names only the module's own names. They are Bindings, as a class variable is; the make refuses any other literal object | 1 |
| Class-side state by name: `Smalltalk`, `Processor`, `Transcript`, `Ephemeron`, `DevProtocol`, `Foreign`, the pragma index | Every method's source, every class (118), every Process, the finalization queue, files (148, 149), the image save (142), views (150), the development protocol (159 to 161, 164, 165, 172) | Not a name in a module unless it was handed over | 1 |
| A literal object of any kind (the make keeps "any other object kept as it is") | An object slipped into a method's literals | The same rule of the make | 1 |
| `instVarAt:`, `instVarAt:put:`, `slotAt:`, `basicAt:`, `basicAt:put:`, `shallowCopy`, `become:`, `beWritable` on Object (91, 92, 117, 1, 2, 96, 8, 93) | The inside of any object held; a copy of a revocable front made before it is cut | They leave Object for a mirror, and the primitive takes the object as an argument of the mirror's method | 2 |
| `class`, answered inline, then `superclass`, `subclasses`, `allInstances`, `compile:`, `>>`, `basicNew`, `subclass:` | From anything held: its class, every class, new code | `class` stays. A class keeps `new`, `new:`, `name`, the tests and what its author wrote on its class side. The rest moves to a class mirror | 2 |
| `thisContext`, then `sender` up the stack (100 to 111) | The harness's own frames: receivers and temporaries | The verifier refuses the instruction outside the kernel; Context's protocol moves to a mirror | 2 |
| A caught exception: `signalerContext`, `signalContext`, `handlerContext`, `receiver`, `frames` | The same frames, and the object that signalled | To a mirror. `messageText`, `return:`, `retry`, `pass`, `signal` stay | 2 |
| A handed block: `receiver`, `home`, `method` (113 to 115) | The object that made the block, and its frame | To a mirror. `value` and its forms, `numArgs`, `ensure:`, `on:do:` stay | 2 |
| The instance walks: `pointersTo`, `pointersTo:`, `pointerCount` on Object; `allInstances`, `instanceCount` (167 to 170) | From a handle, whoever points to it: the harness | To a mirror | 2 |
| On Object for no reason of the object's own: `emitEvent:fields:` (140), `delay:signal:` (25), `fork:with:priority:main:exit:` (20) | A line to every development session; timers; a Process on the main thread | They leave Object for the classes that own them, which are names | 2 |
| The compiler and the installers: `Compiler evaluate:`, `Behavior>>compile:`, `addSelector:withMethod:` (97), the make (143), `valueWithReceiver:arguments:` (85), define, redefine and remove (145 to 147), `Class>>subclass:` | New code in any class | `Compiler` is a name; the rest is the class mirror's | 1, 2 |
| `perform:` and its forms (86 to 89), `Symbol>>value:`, `Message>>sendTo:`, `respondsTo:` | Any method by a name made at run time | They stay. After stage 2 there is nothing left for them to reach that a plain send could not. After stage 3 they reach public methods only | 2, 3 |
| A method of a handed object that its author did not mean for the agent | Whatever it does | Until stage 3 the harness hands a front with only the methods meant. From stage 3 the method is not public | 3 |
| A method of a kernel object that was forgotten in stage 2 | Whatever it does | Until stage 3, the escape suite and the reading tests below. From stage 3 a method is callable from outside only if it says public | 3 |

Not closed, by design: a handed object gives what its public methods
give and what they answer. A handed class gives its constructors, and
its inside to a subclass. A block of the agent's that the harness
calls can return through the harness's frames (their `ensure:` blocks
run).

### What a compiler cannot hold

A compiler can keep a name out of source text. It cannot hold stage 0:
the primitive number is in the method the make is given, and the make
is the boundary for code from Smalltalk today
(`docs/modules/kernel-live.md`). It cannot hold stage 2 or 3: what a
send finds is decided when it runs. What holds each stage is in the VM,
at places that are trust boundaries already:

- **Stage 0, the make.** It refuses a primitive in a class that is not
  the kernel's, and a C binding in a module without C. Today no class
  outside `kernel/` declares either (searched: `tools/`, `types/`,
  `apps/Shared/smalltalk`), so the rule breaks nothing. The image
  loader runs the same check, because every saved word is untrusted.
- **Stage 1, the make.** A module's method has no class in its
  literals: only literal kinds and Bindings of its own module. The
  sealed-class rule is the precedent for the make reading a method's
  literals (`sealedExtensionProblem`).
- **Stage 2, by absence.** A reflective method that is not on Object
  cannot be found on an object. Its primitive takes the object as an
  argument of a mirror's method. The verifier refuses
  `push_this_context` outside the kernel.
- **Stage 3, the send.** An ordinary send finds public methods only. A
  send to `self` or `super` finds any. Starting position for where the
  check lives: nothing on a hit; the two kinds of send use cache lines
  of their own, and the check runs in `lookupMiss`, one out-of-line
  call already. How the verifier knows that a send is to `self` (an
  instruction of its own, or the operand traced) is to be designed, and
  the dispatch loop's layout is sensitive (`docs/OPEN.md`).

### The fail-closed worry

The second version of this part turned "mirrors and names" down because
it fails silently: forget one reflective method on an ordinary object
and the hole is there, and nothing says so. That criticism stands for
stages 1 and 2 taken alone. So: in a real Newspeak kernel, what keeps a
handed object from leading to more?

What Newspeak has (sources in the survey):

- **Its class.** `class` is protected, "to make it easier to separate
  the authority of an instance from the authority of its class". From
  outside you cannot ask.
- **Its collaborators.** A slot is reached through accessors, and the
  default is protected. Imports are private by habit.
- **What it inherits.** Object's public protocol in the Primordial
  Soup kernel is `=`, `hash`, `isNil`, `out`, `printString`, `yourself`.
  No `perform:`, no `instVarAt:`.
- **The default.** A method is protected unless it says public, and the
  interpreter checks it in its sends. This is what fails closed.
- **No static state**, so a class is not a way to a singleton.

How far it got:

- Not to a claim. 2010: "does not provide any security guarantees".
  The 2025 tutorial repeats the sentence.
- Bracha, 2010: "mirrors have not really been used for security ... a
  working API has yet to be demonstrated".
- The VM's own design note names a hole that Kajo has too: the compiler
  marks a method primitive from its source, "providing an ambient
  authority". The 2026 plan moves that to the image builder.
- Calling out is whole or nothing: holding `platform js` is holding the
  browser. The specification warns that the FFI can undo isolation.
- Nobody outside the project was found to have tried to break it.

So the worry has an answer in the design (the default, checked at the
send) and none yet in practice. Kajo would add four things, each one a
test that a gate runs:

1. **Object's protocol cut to a core that is audited and listed.**
   Object has 82 methods today. Sorted on paper
   (`docs/modules/remote-and-isolates-paper.md`), 59 stay, 48 of them
   public; 13 go to a mirror; 10 go elsewhere. The core is an expected
   result: a test fails when a method is added to Object, as a size
   ceiling fails.
2. **An escape suite.** Every row of the table above is a test in
   which a module with nothing handed tries that way and must fail, and
   each has its row in `docs/INVARIANTS.md` and a broken variant that
   shows the test can fail.
3. **Reading tests**, as `PlatformRuleTests` reads the sources today:
   no class outside the kernel has a primitive; no method of a class
   that crosses to a module names a kernel singleton unless it is
   listed.
4. **Stage 3 itself**, held by the VM.

**Is the audited surface smaller or larger than the list of opened
methods? About the same, and for one reason: the same objects cross.**
An agent's code holds numbers, strings, collections, streams, blocks
and exceptions on either route. On the narrow route that was a list of
some 600 opened methods and a rule about deputies. On the general
route, before stage 3, it is every method of those classes and of
Object: more, and open by default. After stage 3 it is the public
marks. The kernel's five tags with power in them (Objects, Classes,
Methods, Exceptions, Processes) are 532 methods to sort once; four
without (Numbers, Collections, Text, Streams, 604 methods) can be
public whole, held by the reading test. The general route does not audit
less. It audits once, for every caller, and the deputy rule goes: when
no caller is more trusted than another, kernel code cannot be made to
do for the agent what the agent may not.

### What I recommend

The general route, in a form cut for Kajo (part 5 says which pieces of
Newspeak and which not), in stages, with two experiments before
anything is locked.

I changed my recommendation, and for a reason beyond the owner's
question. Working the narrow route out showed that its two mechanisms
are stages of the general one under other names: its rule on
primitives is stage 0, and its "opened method, checked at the send" is
Newspeak's "public", for one kind of caller. What the narrow route adds
of its own (a kind of class that is confined, a kind of caller that is
not trusted) is the part that would be thrown away.

Where I differ from what was put to the owner:

- "A list of 600 opened methods and a send check would be thrown
  away." Not quite. The same classes must be read on either route, and
  the send check is what stage 3 is. What goes is the idea of a special
  caller.
- "More general" is true. "Less work to audit" is not, as above.
- It is not Newspeak as Newspeak is. Part 5 leaves out names as
  message sends, mixins, nesting to any depth and the end of the
  image. Those cost the most and the use case needs none of them. (It
  also left out the end of class-side state; the owner has since
  chosen to take that early, answer 5.)
- The agent is confined later. On the narrow route one module of the
  core confined it and failed closed from the first day. On this route
  it is confined at stage 2, with tests as the net, and fails closed
  at stage 3. The owner has said that this order is acceptable for the
  first agents, in development, with the escape suite in a gate
  (answer 6).

### How the agent's code is written and loaded

- **The agent sends a module**: an import list and classes, as Tonel
  text; or one method or an expression for a module that exists.
- **The kernel's compiler compiles it**, with the module as the only
  place it looks names up. That gives good error messages. It is not
  the boundary.
- **The make is the boundary**: no primitive, no C binding, no literal
  that is not the module's.
- **What it may name** is what the harness handed when it made the
  module. A class is handed like any object.
- **An expression** is a doit in a class of the module, so it sees the
  module's names and no others. The same holds when the developer
  evaluates in one of its frames in the debugger.
- **The session.** Today an agent that connects through MCP has the
  developer's rights (ADR 0011). A session of a second kind sends its
  `method.compile`, `class.define` and `evaluate` into one module and
  browses that module. The host decides the kind when the session
  opens, as it decides the project directory (DEV-11).
- **Development images only, at first.** Making a module defines
  classes, and a release image defines none (IMG-13). A Release app
  gets its modules made when its image is built. Agent code in a
  Release app needs the owner's word on that rule, and Apple's on
  theirs.

### How it talks to the host

By plain sends to the objects it was handed. No copy, no promise, no
wire. Part 1's remote messages are for another image, and they follow
the same model: a remote reference is one more handed object, and a
gateway to the network can be one.

Part 1's "only marked methods can be called" becomes, at stage 3, "only
public methods": a remote caller and a module in the image see the
same face of an object. Until stage 3, part 1 needs its `<remote>`
mark. Part 1's "nothing passes by reference unless its class says so"
has no meaning in one heap, where everything is a reference. What a
harness author must think about instead:

- A method's answer is handed over too. `document author` hands over
  the author.
- **A class that is a power has no way to make that power from
  nothing.** `class` stays public in this design, so a handed
  `Directory` also hands `Directory`'s class side. Its constructors
  must start from a handle (`files / 'notes'`), never from a path
  alone. Newspeak closes this by making `class` protected; the owner
  chose to keep it public (answer 4). With class-side state gone
  (answer 5), a class holds nothing but its constructors.
- A front that must be cut is a `Revocable`. `shallowCopy` is a
  mirror's, so a copy cannot outlive the cut.
- An object that forwards what it does not understand forwards for
  anybody who holds it.

### What this does not protect against

- **Memory and time.** A module can allocate until the image is out of
  memory, and loop for ever. The harness can end its Process.
- **A fault in a primitive or in the VM.** The core is the trusted
  base.
- **A forgotten method, before stage 3.** The tests above are the net,
  and a net has holes.
- **What the harness hands over.** A handle is as safe as its class.
- **Side channels**, and anything a developer does on the agent's
  behalf in the debugger.
- **Code from someone who means harm.** With the first three, that
  needs a heap of its own (below).

### Not chosen: a list of opened methods

The second version of this part. The agent's classes were of a
*confined* kind; the make refused them a primitive and any class
outside a list; a send from a confined method found only kernel
methods marked open, and anything else was an error. The rest of Kajo
stayed as it was.

What it had: one module of the core, and failing closed from its first
day. Why it is not chosen: it is a mechanism for one kind of caller,
its list is audited for that caller only, and it needs a rule of its
own against deputies (an open method that sends `value:` to an argument
can be handed `#pointersTo`, because `Symbol>>value:` performs). It
would be the right choice in one case: agents must be confined soon,
and the language must not change. The owner has said the opposite of
the second.

### Later: a heap for each isolate

The first version of this part, and still the answer when one of these
is wanted: a limit on memory or time; code from strangers; a second
wall behind the language's own. It is a second VM in the same process,
with its own heap, image and threads, handed one connection, talking
through part 1's remote references. It needs no rule about reflection:
nothing of the app's is in its heap.

Kajo is near it (everything hangs off one VM state struct, and the
tests run many VMs side by side in one process). Not known: its cost on
an iPhone in memory, threads, start time and address space (a heap is
at most 4 GiB and concurrent relocation maps it twice); and whether any
path that Smalltalk code can reach ends the process instead of the
Process (a search finds 26 `fatalError` and `preconditionFailure` lines
in the core, not sorted by who can reach them). Every system in the
survey that confines code inside one heap says it cannot limit memory
there and points at this, and Newspeak's 2026 design gives each actor a
heap for the same reason.

## 5. The Newspeak direction, piece by piece

Not known: how module code reads and feels in Kajo; what a name read
through a Binding costs against a class in the literals; how the tools
look when a class has a module before its name. Nobody has tried any
of it on a slice of Kajo.

"The Newspeak approach" is eight changes that can be taken apart. This
part says for each what Newspeak does, what Kajo would do, whether the
owner's use case needs it, and what it costs. Then a path in stages,
what the route buys beside confinement, and what it costs that the
narrow route did not.

### Where Kajo stands

Closer than most Smalltalks. The kernel has "no globals but classes":
`Processor`, `Transcript` and `Smalltalk` are classes with class-side
state (`docs/modules/kernel-image.md`). There is no `Smalltalk at:put:`
of a value. The tools reach their target only through `DevClient`,
never through `DevSession` directly (ADR 0013), which is the mirror
idea already. A class variable is a Binding that a method holds in its
literals and sends `value` (`docs/modules/kernel-live.md`), which is
most of what a module's name needs. A package is a directory of class
files, and a session already names its package.

What is ambient today: every class name; class-side variables in 13 of
the kernel's 154 class files outside its tests (earlier versions said
14; one was a match in a comment); `class` on any object;
the reflective primitives on Object; any primitive number in any
method; extension methods, which change a class for everybody.

### The pieces

**1. Who may declare a primitive or a C binding.**
*Newspeak*: its weak spot. The compiler marked methods primitive from
their source; the 2026 plan has the image builder bestow them. A
foreign call is a message to an alien that must be held.
*Kajo*: the make refuses a primitive in a class that is not the
kernel's, and a C binding in a module that was not given C.
*Needed*: yes, first, and on any route.
*Costs*: the make and the image loader; one mark on a class or a
module that only the image build sets. Nothing in the compilers, the
file format, the tools or the type checker. For calling C it replaces
"any package, when the host says yes" with "this module, when it was
given C". No class outside the kernel declares either today, so
nothing breaks.

**2. No global namespace: a name is the enclosing module's.**
*Newspeak*: every name is a message send, looked up in the enclosing
classes and then the superclasses, at run time.
*Kajo*: a module's code looks a name up in its temporaries, its
instance variables, its class variables, then its module's names (the
module's own classes and its imports), and nowhere else. A module name
is a Binding in the module's pool, held in the method's literals, as a
class variable is today: the same instructions, no new one. The
present global table becomes the names of one root module, in which
the kernel, the tools and the type checker live as they are and bind
classes directly as now.
*Needed*: yes, for the agent's module. Not for the kernel.
*Costs*: both compilers get one more place to look (and must agree,
IMG-11); the make gets the rule on literals; a package gets one file
with its imports and their types, and class files do not change; the
image saves a module as ordinary objects, and a class knows its
module; adding an import is a change like adding a class variable
(the undeclared Binding exists already); the browser lists modules
above classes, where it lists packages now, and a doit runs in a
module's names; a request of the protocol that names a class names
its module too; the type checker resolves a type's name through the
module, and an import says its type. Reading a module name is a send
of `value` to a Binding in place of a literal: not measured.

**3. A module is made with what it is handed.**
*Newspeak*: a top-level class is instantiated with a platform object;
its nested classes exist once for each instance, over shared mixins.
*Kajo*: making a module loads its classes anew with a new pool, and
fills the imports from what was handed. Two makings are two sets of
classes and two sets of methods. That spends memory where Newspeak
shares, and it keeps a method's one class (which `super`, the lookup
cache and native code all rest on).
*Needed*: yes: it is how the agent gets its handed objects.
*Costs*: a `Module` class and its loader in the kernel, over the Tonel
loader there is; nothing new in the VM, since the define primitive
exists. Making one at run time defines classes, so development images
only; a Release app's modules are made when its image is built, which
keeps the closed set of classes that ahead-of-time native code needs.
A change to a module's source reaches each making of it: the tools
compile it in each, one after another or in one stop. The protocol
gets "make this module". The type checker checks the source once
against the imports' declared types.

**4. Nested classes.**
*Newspeak*: to any depth, each class belonging to an instance of its
enclosing class, with sends to `outer`.
*Kajo*: not taken now. A module holds classes; that is one level, and
it is piece 3. A module inside a module can follow the directories
that tags already are.
*Needed*: no.
*Costs if taken in full*: an enclosing object for every class, a
lookup rule in both compilers and the VM, and a file format that is
no longer one class a file. This is the most expensive piece and it
serves elegance, not the use case.

**5. Reflection only through mirrors.**
*Newspeak*: yes; a platform hands the mirrors or does not.
*Kajo*: mirror classes in the kernel, which are names in the root
module and are handed to a module or not. An object mirror takes the
slot reads and writes, `become:`, the read-only bit, the shallow copy
and the instance walks. A class mirror takes `compile:`, the method
dictionary, `subclasses`, `allInstances` and the definers. Mirrors for
a Context, a Process, a block and an exception take what the debugger
needs. Each reflective primitive takes the object as an argument of
the mirror's method, so nothing reflective is left to find on an
object. `thisContext` compiles only in the kernel.
*Needed*: yes. It is the "no reflection magic" requirement.
*Costs*: Object's 82 methods shrink to a core; BlockClosure, Exception,
Context, Process, Behavior and Class lose their meta protocol to
mirrors. Their users change: in the kernel, 24 lines name `perform:`
(which stays), 31 `slotAt:`, 23 `thisContext` (in seven files, all
of the kernel's own machinery), 9 `pointersTo`, 3 `instVarAt:`; in the
tools and the type checker, 15 lines name `pointersTo` and little
else, because they work through the protocol. About thirty primitives
change their receiver for an argument, in the core. The verifier gets
the rule on `thisContext`. The file format, the image and the
compilers otherwise do not change. `x instVarAt: 1` in a workspace
becomes `(Mirror on: x) slotAt: 1`.

**6. What `anObject class` answers, and what a class can do.**
*Newspeak*: `class` is protected. From outside an object you cannot
get its class. A class object has its factory methods; the rest is a
class mirror's.
*Kajo*: `class` stays public and inline, and answers the class. A
class keeps `new`, `new:`, `name`, the tests and what its author wrote
on its class side. The rest is piece 5.
*Needed*: yes, as part of piece 5.
*Costs*: keeping `class` public keeps `x class == Foo`, `self class
new` and `isKindOf:` as they are, which most Smalltalk code uses. Its
price: a handed object hands its class's constructors too, so a class
that is a power must not make power from nothing (part 4). Making
`class` protected, as Newspeak does, closes that for good and breaks
those idioms for sends to others. The owner chose public (answer 4).

**7. Access control: public, protected, private; and `perform:`.**
*Newspeak*: three levels, the default protected, decided by the form of
the send and checked by the interpreter. An ordinary send reaches
public members only; a send to self reaches protected ones; it is for
each object, not for each class. A message object's `sendTo:` is an
ordinary send.
*Kajo*: two levels to begin with. A method is public or protected. A
send to another object finds public methods only; a send to `self` or
`super` finds any. `perform:` is an ordinary send, so it reaches public
methods only. A module's methods are protected unless they say public.
The kernel's methods are sorted tag by tag.
*Needed*: not for the first agent that is confined. Needed for the
design to fail closed, and it is what lets a harness hand over an
object without a front.
*Costs*: this is the piece every Kajo programmer meets. A method's
metadata gains a key (both Tonel readers ignore keys they do not know,
so old files read). Both compilers mark a send to self. The verifier
must know that such a send is to self. The send's miss path checks. A
method gets a flag, so the image format moves once and the golden
results with it. Native code's inlined sends must learn it. The
browser shows it, and completion can offer public methods only, which
serves the type checker's first goal (documentation). The kernel's
five tags with power in them (Objects, Classes, Methods, Exceptions,
Processes) are 532 methods to sort; today 16 methods of the kernel,
the tools and the checker are in a category named private, and 40 of
the kernel's are named `prim...`.

**8. No class-side state, no singletons.**
*Newspeak*: none at all. A class side has methods only. What must be
shared lives in a module's slot, and a true singleton in the platform.
*Kajo*: the owner's answer 5, against the recommendation to wait:
"Remove it early". So it is a stage of its own, 1b, right after
modules, which it needs.

What there is. 13 class files of the kernel have class-side variables,
and 5 of the tools and the checker (`ToolWindow`, `DevTools`,
`BrowserWindow`, `DevClient`, `TypeService`). Two of the 13 hold
constants: `Float`'s `Infinity`, `NegativeInfinity` and `NaN`, and
`Exception`'s `RetryMarker`. The other 11 hold the system's state:
`Smalltalk` (15 variables: the sources, the class names, the
definitions, the packages, the resume list, the class types),
`Transcript`, `DevProtocol`, `Debugger`, `PragmaIndex`, `Delay`,
`Ephemeron`, `Unwinding`, `UIEventLoop`, `View` and `Compiler`.

What replaces the idiom. Each of the 11 becomes an ordinary object,
made once when the image is built, and held under a name of the root
module. So in the root module `Transcript show: 'x'` reads as it does
today. `Transcript` is then a name that holds an object, where it was
a class with state. 45 lines outside its own file name `Transcript`,
and 263 name `Smalltalk`; they need not change. What changes is the 11
classes (class side to instance side, one instance each) and the image
build, which makes the instances. A module that was not handed
`Transcript` has no such name.

What it does to the root module. It gains names that are not classes;
the kernel has "no globals but classes" today, and piece 2 gives every
module such names anyway. The root module becomes what Newspeak calls
the platform: the one place that the system's objects hang from, and
the thing a harness takes pieces of to hand on. The image's entry
point (special object 7, the class `Smalltalk` today) can stay a class
with methods and no state.

The rule in the language: a class has no class-side variables, and no
class variable that changes. A constant stays, as a class variable that
is set when its class is made and is read-only after. This last point
is this study's and small; part 8 lists it for the owner.

*Needed*: no. Chosen by the owner.
*What it buys early*: a class is only a way to make instances, which
makes "`class` stays public" (answer 4) safe by construction; two
makings of a module share nothing hidden; a test makes the system
objects it needs; and the system's state is in one place that an
object database could one day store.
*Costs*: the 13 and 5 files. The image build. The resume list, which
classes join today. Both Tonel readers and the class rules, which
refuse `#classInstVars` from then on; the VM's support for class-side
slots can stay unused at first. And every class-side singleton in code
that people and agents write (`Foo default`, `Foo current`) is gone:
the object is passed, or imported. Agents write that idiom often, so
the error for it must say what to do instead.

### What Kajo would not take

- **Names as message sends.** Newspeak's names can be overridden in a
  subclass, and its own typechecker says what that costs: "Newspeak has
  no global namespace, but a nominal typechecker needs one". A name
  fixed when the module is made keeps Kajo's checker, its literal
  frames and its ahead-of-time native code.
- **Mixins, and classes that inherit from a class of an enclosing
  class's subclass.** Bracha himself says this "occurs pretty rarely".
- **The end of the image.** Newspeak ships a serialized app object.
  Kajo's image, with its saved Processes, stays.

Taken after all, by the owner's answer 5: the end of class-side state
(piece 8).
- **`class` protected.** The owner chose public (answer 4).

### The path, in stages

Each stage leaves a working image and is worth having alone.

| Stage | What changes | Useful alone for | The agent |
|---|---|---|---|
| 0. The rule on primitives | The make refuses a primitive outside the kernel and a C binding in a module without C | Closing the widest hole there is, for all code; C for chosen modules only | Not confined |
| 1. Modules | The global table is the root module's names, with the present kernel, tools and checker in it unchanged. New code can be a module with an import list, made with what it is handed | Dependencies that are written down; a test made with a fake platform; two versions of a module side by side | Cannot name what it was not handed. Still not confined: reflection on any object it holds is whole |
| 1b. No class-side state | The kernel's 11 classes with state become objects under names of the root module; a class keeps constants only; `#classInstVars` is refused | One place for the system's state; a class that is only a way to make instances; tests that make their own system objects | No change. It makes stage 2's class safe to hand over |
| 2. Mirrors | Reflection leaves Object and its neighbours; `thisContext` only in the kernel; Object's core listed; the escape suite and the reading tests in a gate | A smaller Object for everybody; tools that state what they reflect on | **Confined, for the first time.** Open by default: a forgotten method is a hole until a test finds it |
| 3. Visibility | Public and protected, checked at the send; the kernel's five tags with power sorted | Encapsulation for all Kajo code; completion that offers the public protocol; remote callers and modules see one face | **Fails closed.** A harness hands objects without fronts |
| 4. The kernel as modules | The kernel split; perhaps nesting | A kernel that can exist twice; least power inside the kernel too | No change |

Before stage 2 nothing is confined. Stage 0 closes the first two rows
of part 4's table and stage 1 the next three, and an agent's module can
still walk from any object to anything. That is the honest cost of the general
route against the narrow one.

Stage 4 is not recommended now and may never be. With class-side state
gone at 1b, what is left of it is only the split of the kernel into
several modules. Stages 0 to 3, with 1b, are the proposal.

### What else the route buys

Briefly, and each is a claim to test, not a result:

- **Modules without global names.** Two packages can each have a class
  named `Parser`. A package's dependencies are its import list, which a
  tool can read and a package manager would need anyway.
- **Two versions side by side**, for a migration or a comparison.
- **Tests with a fake platform.** A module that takes its clock, its
  files and its network as imports is tested by handing it fakes. The
  tools' `FakeDevClient` does this by hand today.
- **Remote messages on the same model.** A remote reference is one
  more handed object, and after stage 3 "what a remote caller may call"
  is "what is public".
- **Calling C by module**: a binding package is given C; its users are
  not.
- **A base for the owner's other ideas.** A module's source with its
  import list is a unit that an object database can store and version
  without a global table to merge. A type provider is an import whose
  type is made by code. Both are guesses from the shape, not designs.

### What it costs that the narrow route did not

- **Size.** The narrow route was one module of the core and marks on
  some 600 methods. This is five stages, two of them in both compilers
  and the tools. No estimate in days is honest before step N1 of part
  7.
- **Time before an agent is confined**: four stages against one.
- **Tooling.** A browser, a workspace and a protocol that know modules;
  a debugger that reflects through mirrors.
- **A language that is less like the Smalltalk agents know.** Import
  lists and public marks are not in the Pharo code that agents learned
  from. An agent will write `Transcript show:` and `x instVarAt:` and
  be told no. The error messages matter more than usual.
- **Newspeak's own state.** Twenty years, four hosts, no security
  claim, a typechecker still in work, and its authors' own list of what
  is unsolved (the mirror API, the primitives, the FFI). Kajo would be
  finishing something its inventors have not. The cut-down form above
  is chosen to avoid their three hardest parts (names as sends, nesting
  and the missing image), and that choice is itself untested.

### What is lost

- `Foo new` typed anywhere, and found, for code in a module. In the
  root module, where the workspace lives, it stays.
- `x instVarAt: 1` and `thisContext` in ordinary code.
- Extension methods across modules: a module that changes another's
  class changes it for everybody, which is what a module must not do.
  Within the root module they stay.
- Every method callable. From stage 3 a method not marked public is
  the object's own.
- Class-side state, from stage 1b: `Foo default` and `Foo current` as
  a place to keep the one instance.
- `at:`, `size` and `copy` on every object (the paper experiment):
  they move to the classes that mean them.
- Brevity. A module begins by listing what it needs. The authors of
  Grace and of Wyvern both name this as the design's cost.
- Some of what an AI agent knows, as above.

## 6. The pit of success

The owner: "Just make sure the design makes it easy to do the right
thing. 'Pit of success' and all that." The rule this part holds the
design to: the short, plain thing to write is the right thing, and the
wrong thing is longer and can be seen. AGENTS.md has the same rule for
one case already: "make it hard to lock up the UI thread by accident".

### The rules, and the design checked against each

| The rule | The short thing to write | What the other thing takes | Held by |
|---|---|---|---|
| Work cannot outlive its owner by accident | `[...] fork` and `group spawn:` start owned work | A longer-lived group that the code was handed, named at the call | D1 |
| An error cannot be dropped silently | Nothing: an error nobody handles reaches the group, and in development the debugger | An `on:do:` that says what to do with it | D2, D8 |
| Cancelling reaches everything that was started | `tasks cancel` | Nothing opts out but a C call, which is waited for | D5, D6, D7 |
| The UI thread is hard to block by accident | `value` in a task; `whenResolved:` on the event loop; a view call hops by itself | `value` on the event loop is an error in development | The owner's answer 10 |
| A send to another image is seen | `api <- fetchUser` | Nothing makes it look local: a remote reference refuses a plain send | Part 1 |
| No wait for another image is for ever | `value`, with the connection's limit | A longer limit, written at the call | D9 |
| A request is answered or broken, never lost | Nothing | | DEV-8; D8 |
| A module reaches nothing by default | An import list | Each further power is one more line, which a reviewer reads | Stage 1 |
| A handle is narrow by default | `files / 'notes'`, which only reads | `files writableAt: 'notes'` | D11 |
| A power is not made from nothing | A handle comes from a handle | No constructor takes a path alone | The owner's answer 4 |
| Reflection is asked for | Nothing: there is none on an object | A mirror among the imports | Stage 2 |
| State is not shared by accident | An object holds its state; a module is handed what it shares | There is no class-side variable to put it in | The owner's answer 5 |
| A method is the object's own unless it says otherwise | Write the method | `public`, on the ones meant for others | Stage 3 |
| A caller from outside reaches only what was meant | The same mark | | Part 1; stage 3 |
| A front that must be cut stays cut | `Revocable on:` | A copy cannot outlive it: an object does not copy unless its class says it does | The paper experiment |

### Where the wrong thing was the easy one, and what changed

- **`fork`.** The task-groups proposal kept plain `fork` for work that
  nobody owns. The short old word then did the wrong thing. Changed:
  D1.
- **An answer thrown away.** `log <- add: line` could fail and nobody
  would hear. Changed: D8.
- **A wait with no end.** `value` on a call to a peer that is alive
  and silent waited for ever. Changed: D9.
- **A handle that gave too much.** The earlier versions wrote `(files
  / 'notes') readOnly`. Leaving out the last word handed over writing.
  Changed: D11.
- **`copy` on every object.** A copy of a front, taken before it is
  cut, is never cut, and every class with a switch had to remember to
  refuse `copy`. Changed by the paper experiment: `copy` moves to the
  classes that are data.
- **Handing over everything.** The shortest harness would hand the
  agent the root module. Changed here: a module is made from a list,
  entry by entry, and nothing stands for "all of it".

### Where it does not hold yet

Said plainly, so that nobody takes the table for more than it is.

- **Between stages 2 and 3 a method is callable unless somebody moved
  it.** That is the wrong default, accepted by the owner for the first
  agents (answer 6), with the escape suite as the net.
- **`class` is public.** A handed object hands its class's
  constructors. "A power is not made from nothing" is then a rule for
  the author of a handle, not something the VM checks. Stage 1b makes
  it smaller: a class holds no state.
- **A line for each exported object can deadlock** (part 1). There the
  short thing, a call that waits on a call back to the same object, is
  the wrong thing. Open, for step R1.
- **A local eventual send runs at once** (D10), so code that was only
  ever run against a fake has not met the order of a real peer.
- **A reference that is never released** is held until its connection
  ends. Forgetting is a leak with a bound, not an error.
- **An import list can grow long**, and a long list is read less
  carefully than a short one.

## 7. Steps

The owner's answer 7: the two experiments, then stage 0.

Prepared on paper for the build agent, 2026-12-24: the brief of stage
0 in draft (`docs/modules/kernel-primitives.md`); the module try as
files that were never compiled (`experiments/module-try/`, with what
to run and what each outcome decides); and the escape suite as a list
of 24 rows that a gate's tests will be written from
(`docs/modules/remote-and-isolates-escapes.md`).

### The general route

**Step N2, done on paper for Object.** Its 82 methods are sorted in
`docs/modules/remote-and-isolates-paper.md`: 59 stay (48 public, 11
the object's own), 13 go to a mirror, 10 go elsewhere. Outside the
tests, 34 lines send the 13. What it found beyond the count: `at:`,
`at:put:`, `size` and `copy` are on Object and should not be; `slotAt:`
cannot be closed before stage 3; the VM's own sends need a rule in
stage 3. Left of N2: the other methods of the five tags with power in
them, sorted into public and own, and the escape suite as a list of
test names. Reading only.

**Step N1, written by hand; the loader is a build agent's.** One
module, `NotesAgent`, is in the same file as source that no compiler
has seen: handed one folder to read, and no network. Writing it found
one thing for stage 3: a constructor that fills a new object with a
setter (`self new setName: ...`), which the kernel does on about 74
lines, is refused if "the object's own" is by object as in Newspeak,
and allowed if it is by class. The file says exactly what the build
agent builds (a loader over class variables, the make's rule played by
Smalltalk, a stand-in `Directory`, two modules each made twice, one
measurement) and what it decides: whether module code reads right, how
long a real import list is, what a name through a Binding costs, and
what the browser must show. No change to the VM, the compilers or
`kernel/`.

N1 as run (2026-12-25, decision 147; `experiments/module-try/RESULTS.md`):
the mechanism works on today's compilers and the module's source
compiled as written; a name through a Binding is dear (2.0 times a
literal interpreted, 3.3 under the hot JIT, a worst case), so stage 1
needs a faster form; the tools' test runner as a module has three
imports; the tools show a made class as a plain class. Whether the two
modules read right is still the owner's to say.

**Then the first thing built: stage 0.** The rule on primitives is
needed on every route, is small, and breaks nothing today. It is a
change of the make and of the image loader, so it is the core's by
`docs/PROCESS.md`'s table, with a test that fails without it.

### Tasks and remote messages

**Task groups as kernel classes**, from the try, with D1 to D9: a
Process that knows its group, `fork` as a spawn in it, a promise as
what a task answers. Smalltalk and the kernel's Process; no wire.

**Step R1: remote messages inside one image, as throwaway classes.**
Two connections joined by a queue in one development image, ordinary
Kajo, no VM change and no compiler change (the eventual send written
out as a message, `api send: #fetchUser`). It decides: whether the two
tables, the counts and the Ephemeron release work as described; how
the line for each object behaves, and where it deadlocks; whether a
local eventual send should run at once (D10); what one call costs in
the image. Smalltalk only.

*As found (2026-12-26, decision 153; the classes and `r1.md` are in
`~/kajo-scratch/remote-messages/`, outside the repository).* The tables,
the counts and the Ephemeron work, with four more rules (arguments
become objects when the message is taken; an export with count zero
stays while a call is in its line; a `Remote` that comes again while it
is mourned is watched again; an answer after its cancel gives its
counts back). The line and D10 did not stand: see "Order" and D10. A
call and its `value` cost 41 microseconds with one worker and 70 with
eight, against bounds of 20 and 100 written first; the Process is not
the main cost. Part 1 also lacks: a message that says an answer will
not be named again; `Remote` refusing `value`, `size`, `at:`, `at:put:`
and `copy` itself; that a refusal comes at the send and not at `value`;
that "one answer comes back" and D8 do not fit together as written; a
`Remote` handed on to a third side (it works). Next: what a call needed
of task groups, then the call's cost again, before any wire.

*Again, with what it needed of task groups (2026-12-26, decision 154;
`part2/r1c.md` there).* Under the default rule, re-entry for the waited
chain and a limit, three of the five programs answer and two end in
`TimedOut` with the chain in the text; a method whose calls may overlap
is marked `<remote: #noLine>`. A local receiver behind a connection
inside the image agrees with the peer on all nine programs. A call and
its `value` cost 30 microseconds with one worker and 42 with eight,
against the same bounds of 20 and 100: no wire yet. Next for the cost:
`lookupSelector:` as a primitive and the lookup cache, a step in the VM.

*Built (2026-12-30, `docs/modules/remote-calls-kernel.md`): the arrow takes
every receiver.* The classes of step R1 are in `kernel/Remote/`, the ways
round they needed are protocol of `Promise` and `TaskGroup`, and D5 to D9
hold for a call sent with the arrow. D1 does not: a call sent by a Process
in no group belongs to nobody, and its error is silent when nobody asks.

**Step R1b, on paper beside it: the arrow in the grammar.** Both
parsers' rules read, the `<` of a typed pattern and a negative literal
after the arrow (`x <-1`) checked, every corpus entry scanned. It
decides how `<-` is parsed. No build.

*Done on paper (2026-12-26, the main session; nothing built, nothing
run but searches).* Read: `Sources/KajoCompiler/Syntax.swift` (the
scanner's binary run, `parseMessages`, `parseUnaryMessages`,
`parseBinaryMessages`, `typeFollows`, the negative literal, the literal
array) and `kernel/Compiler/Scanner.class.st` and `Parser.class.st`,
which have the same rules token for token.

What is there today:

- A run of binary characters is one token, the longest there is, with
  one exception: a `-` that is not the run's first character and stands
  before a digit ends the run. So `x <- y` is a send of the binary
  selector `<-` today, and `x <-1` is `x < -1`.
- A type starts at a token that is exactly `<`, followed by a capital,
  `[`, `(` or `:`. A pragma starts at exactly `<`. The type grammar has
  no `-`. So a `<-` token is never the start of a type or a pragma.
- `<-` occurs in none of the 376 `.st` files of the repository, in none
  of the corpus's 243 entries (516 is its count of lines) and in no
  Smalltalk text of a Swift test.

How `<-` is parsed (the main session's decision, each line the owner's
to overturn):

1. **The scanner.** A binary run that is exactly `<-` is a token of its
   own, the arrow. Nothing else in the scanner changes: `x <-1` stays
   `x < -1`, and a longer run (`<--`, `<-=`) stays a binary selector.
   `<-` can no longer be defined or sent as a binary selector. `#<-`
   and `<-` inside a literal array stay the Symbol.
2. **The grammar.** The arrow is a prefix of one message and leaves the
   message's precedence as it is:
   `unary := [<-] identifier`, `binary := [<-] operator operand`,
   `keyword := [<-] (keyword operand)+`. So `session <- profile <- name`
   is two unary sends, left to right; `a + b <- size` is
   `a + (b <- size)`, as `a + b size` is; `a + b <- at: c` is one
   keyword message to `a + b`; `x <- + y` is an eventual `+`. In a
   cascade each part may have its own arrow.
3. **One token of lookahead.** The unary loop takes an arrow only when
   an identifier follows it, the binary loop when an operator follows,
   the keyword step when a keyword follows. Both parsers already save
   and restore the scanner for a type (`typeFollows`); the arrow uses
   the same.
4. **Errors, not guesses.** After an arrow anything but a message is an
   error ("a message follows `<-`"): `x <- 5`, `x <- (y)`, `x <- .`.
   A `-` right before a digit after an arrow is an error too
   (`x <- -1`; write `x <- - 1` for an eventual minus). A second
   keyword message after one is an error as it is today in effect
   (`a foo: b <- bar: c`: put the receiver in parentheses); an arrow
   before a later part of one keyword message is the same error.
5. **The tree.** A send's node carries a flag, eventual or not; the
   code generators turn it into the ordinary send of one selector with
   the message as its argument. The type checker's one rule for `<-`
   and a formatter read the flag.

A trap that stays: `x <- y` written by habit for an assignment compiles,
as an eventual send of `y` to `x`. `x <- 5` does not.

For the build, when it comes: the cases above as entries of the corpus,
so that both parsers are compared on each (the arrow before each kind of
message, in a cascade, in a keyword argument, `<-1`, `<--`, `#<-`,
`#(<- 1)`, each error).

### Ideas after these, in no order

- Stages 1, 1b, 2 and 3, each briefed from what N1 and N2 found.
- A second kind of development session, so an agent through MCP works
  in one module.
- Completion and a diagnostic from the type checker that know what is
  public.
- The rule in the type checker for the eventual send (part 3).
- The wire written down, in its text form first.
- The count of the inspector's and the debugger's requests on the
  phone's link, which the development protocol's move waits for.
- A wider disk and a network for images, born as handles. Host work.
- An HTTP and WebSocket client for apps.
- `collect:` by record and replay.
- What a second VM costs in one process, if a heap for each isolate is
  ever wanted (part 4's last section).

What touches the VM core: stage 0 (the make, the loader), stage 1 (the
make's rule on literals), stage 1b (the class rules), stage 2 (some
thirty primitives and one rule of the verifier), stage 3 (the send's
miss path, a method flag, the image format, native code's sends). The
steps above touch nothing in it.

## 8. The owner's answers

Given on 2026-12-24. The numbers are the questions of this proposal's
third version. Words in quotation marks are the owner's; the others
were picked from choices that the main session put.

### Answered

1. **The general route, in stages 0 to 3.** Yes.
2. **Kajo's own cut of Newspeak** (one level of modules, import lists,
   names fixed when a module is made). Yes.
3. **Visibility on methods.** Yes in principle; the details after the
   experiment on Object's methods.
4. **`class` stays public**, with a class cut down to making
   instances, and the rule that a class which is a power cannot make
   that power from nothing. Yes.
5. **Class-side state.** Not as recommended (to leave it for now):
   "Remove it early". It is stage 1b (part 5, piece 8).
6. **"Confined, open by default" between stages 2 and 3**, for the
   first agents, in development, with the escape suite in a gate.
   Acceptable.
7. **The two experiments, then stage 0 built first.** Yes.
8. **Development images only, at first.** Yes.
9. **The eventual send is syntax, `<-`.** Yes.
10. **A Process may wait with `value`**, except on the UI's event
    loop, where it is an error in development. Yes.
11. **One type rule for the eventual send.** Yes.
12. **The development protocol on remote messages.** "Not now, measure
    first. But I do want to move all possible ad-hoc communication to
    the RPC eventually". The channels are listed in part 1.
13. **A heap for each isolate.** A later option.
14. **Cap'n Web's wire protocol.** Not as recommended (its shape now,
    its form later): "Kajo's own format". Part 1.
15. **Task groups first, or what.** "Merge the proposals, I think I'm
    not needed here. Just make sure the design makes it easy to do the
    right thing. 'Pit of success' and all that." Part 2 holds them;
    D1 to D11 are decided there under this delegation; part 6 is the
    check.

### Still with the owner

Nothing here blocks a step.

- **To overturn, if any reads wrong: D1 to D11** (part 2). The two
  that change the most code are D1 (`fork` means "in the current
  group") and D8 (a broken promise nobody asked is an error).
- **`copy`, `at:` and `size` leave Object** (the paper experiment).
  This was not in any question. It touches everyday code: a new class
  does not copy unless it says it does.
- **May a class keep constants?** Under "remove it early" this study
  let a class keep a class variable that is set once and read-only
  after (`Float`'s `Infinity`). Recommended: yes. The alternative is
  none at all, and a method that answers the constant.
- **Is "the object's own" by object or by class?** Found by writing
  the module by hand. By class keeps the constructor idiom that about
  74 lines use; by object is Newspeak's and is stricter. Recommended:
  by class. It can wait for stage 3's brief.
- **Reading the two modules**, when the build agent has made them
  (step N1). Only the owner can say whether module code reads right.
- **Agent code in a Release app** stays a later decision, about the
  release image's rule and about Apple's.

## What this study did, and did not

It read in whole `AGENTS.md`, `docs/PROCESS.md`, `docs/CONTEXT.md`,
`docs/STRUCTURE.md`, `docs/OPEN.md`, the task-groups proposal, ADRs
0011, 0013 and 0017, the type checker's four decision records and the
invariants' DEV, IMG and HOST rows. It read in part, for the sections
that bear on this, the documents of the development protocol, the
types modules, the object model, the interpreter, the live kernel, the
workers, the saved Processes and calling C. And it read public sources
on the systems in the survey, through four research passes whose notes
it then read in full.

For part 4's table and part 5's pieces it listed every primitive number
that `kernel/` uses with the methods that use it, read the method lists
of Object, Behavior, Class, BlockClosure, Exception, Symbol, Message
and the scheduler, and read in `Sources/KajoVM` the make primitive, the
sealed-extension check, the file primitive, the method flags and the
class format, and how a class variable's Binding is compiled. That is
reading. A way past a handle that the table does not have may exist;
the table is a list to test, not a proof. The cut of Newspeak in part 5
is a design on paper: one module has been written in it by hand, and
none compiled. For the fourth version it read the 13 class files with
class-side variables, the client transport and the view calls, and
sorted Object's methods from its source.

It ran no code of Kajo. The examples were not compiled. The grammar was
not tried. No cost was measured. The counts (methods in a tag, lines
that name a selector, fatal lines in the core) are searches over the
files, not readings of each place. Where a sentence says how another
system behaves, the survey has its source, and says where a source
could not be checked.
