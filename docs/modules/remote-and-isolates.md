# Remote references and isolates: a proposal

For the owner to read. Nothing is built and nothing of Kajo was run for
this. The names are not decided. What other systems do, with a link for
each claim, is in `docs/modules/remote-and-isolates-survey.md`; this file
says what Kajo could do and asks its questions at its end.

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
the words at the head of part 4. Part 4 is rewritten around them, and
the idea, the short recommendation and parts 5 to 7 follow it. Parts 1
to 3 are as they were.

## The idea

Two ideas, one rule. The rule: code can do what the objects it holds
let it do, and nothing else. Nobody has to list what is forbidden. This
is the object-capability model, and it is how E, Cap'n Proto, Cap'n Web
and Hardened JavaScript work.

Across images the rule is a **remote reference**. It stands for an
object that lives somewhere else: in another image on this Mac, on the
phone, on a server. You send it messages. Each answer is a **promise**:
a value that is not known yet. You can send messages to a promise at
once, and they travel together with the first one (pipelining).

Inside one image the rule is **confined code**. An agent's code is
loaded into a compartment of the running image. It is handed ordinary
objects and sends them ordinary messages. It cannot name a class it was
not given, and it cannot reach behind an object by reflection.

The first version of this proposal made these one mechanism: an isolate
with a heap of its own that held only remote references. The owner's
goal is nearer than that: the agent in the running image, with the
image's own objects handed to it. So there are two mechanisms now, with
one rule and one mark between them: a method that a caller you do not
trust may call.

## What I recommend, in short

1. **Remote messages are a library in Smalltalk** over transports the
   host owns, as the development protocol is. A remote reference is an
   ordinary object with a small protocol of its own. It is not a
   `doesNotUnderstand:` proxy.
2. **An eventual send is syntax**: `receiver <- message`. It answers a
   promise. A promise takes eventual sends (pipelining) and `value`
   (wait).
3. **The type checker gets one rule for the eventual send** and one
   generic class, `Promise[T]`. No intersection types, no mapped types.
4. **Confined code is held by the VM, inside the one image.** A method
   of a confined class has no primitive and names only what its
   compartment lists; the make refuses anything else. A send from
   confined code finds only methods that were opened to it. What is
   not opened fails as an error: it fails closed.
5. **Powers are handles**: an object for files under one directory, a
   front that can be cut, a gateway that is handed over. A harness is
   built from them. Kajo does not ship a harness.
6. **The Newspeak direction is not taken as a whole now.** Confined
   code takes three of its ideas where they are cheap: a module that
   names only what it is given, methods that are public or not, and
   powers that are handed over.
7. **A heap for each isolate is a later option**, for the day memory
   limits or hostile code are wanted.
8. **Task groups come first.** Promises stand on them.

Each has its reasons below, with what is not known said first.

## 1. Remote messages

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
`retry:within:` of the task-groups proposal: only the caller knows
whether running a call twice is the same as running it once (the
development protocol's "not-retried" kinds are this knowledge, written
into a client).

### Cancelling

Cancelling a promise sends a cancel. The called side terminates the
Process of that call, which runs its `ensure:` blocks. This is the
task-groups rule, "cancelling is not an error", across the wire. The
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
- A reference is released by `release`, by the end of its connection,
  or by the end of the task group it was made in (an idea).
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

One known hole, left open on purpose: when a promise's answer turns out
to be an object in the caller's own image, messages sent before and
after that moment could take two paths and pass each other. Cap'n Proto
has a mechanism for it (the embargo); Cap'n Web has a note in its source
that asks whether it needs one. A first version sends every message to
a promise the long way for the promise's whole life: slow in that one
case, and ordered.

### The wire and the transports

The wire is the development protocol's: one JSON object a line, read by
the host's bounded parser, the image handed only the canonical text of
what passed. Its limits (1 MiB a line, depth 16, 4096 elements) become
the limits of a remote message, which is what an untrusted sender
needs. A value that JSON lacks is a tagged array, as in Cap'n Web
(`["ref", 7]`, `["bytes", "..."]`).

The messages are Cap'n Web's set: call (the result gets the next
number, which is what lets a later message name it), want the answer,
resolve, reject, release, abort. A binary form is a later question, by
a rule written before the numbers.

Transports, each owned by the host:

- inside one image, for tests and for the local target;
- between two VMs in one process, if a heap for each isolate is ever
  wanted (part 4's last section): the protocol inbox's design, a queue
  and one external signal a message;
- the Unix socket and TCP that the development protocol has;
- a WebSocket from an app to a server. This needs the HTTP client for
  apps that the task-groups proposal also lacks.

No token passes through the image. A connection reaches the image
already opened, or not at all.

### Should the development protocol become a client of it

Not now. It is the right end state and the wrong first step.

For it: the development protocol is already half of this. A session is
a connection opened with a token. A handle is an export number
(`inspect`, `inspect.release`). An event is a call back to the client.
With pipelining the inspector could follow a path of three slots in
one round trip to the phone, where today each step is a request.

Against it now: the protocol is a trust boundary with fourteen
invariants (DEV-1 to DEV-14), all but one with a test, and a fuzzer.
MCP wants flat tools, which it has. Moving it buys nothing until the
phone's link is shown to be the slow part.

The way there, if the numbers ask for it: the new messages travel on
the same connection under the same session, beside the old kinds, and
tools move one at a time. First count, from a recorded session, how
many requests one inspector and one debugger step send.

## 2. Promises and syntax

Not known: how the arrow reads after a week of use; whether an eventual
send to a local object should run at once. The grammar was not tried in
either parser. One fact was checked by search: `<-` occurs nowhere in
`kernel/`, `tools/`, `types/` or `apps/Shared/smalltalk` today.

### Two ways

**A. An eventual send is syntax.** E writes `receiver <- message(args)`
and Newspeak `receiver <-: message`. In Kajo:

```smalltalk
user := api <- fetchUser.           "a promise; nothing waited for"
name := user <- name.               "sent to the promise: pipelined"
(api <- log: 'hello') value.        "wait here; an error is raised here"
```

The arrow marks the one message after it, which keeps its own
precedence: `api <- at: 1 put: x` is one keyword message, and `session
<- profile <- name` is two unary ones, left to right. Both compilers
turn it into an ordinary send of one selector with the message as its
argument. No new bytecode, nothing in the VM.

**B. Ordinary sends to a promise.** Cap'n Web's way, and
SqueakElib's: `api fetchUser` answers a promise because `api` is a
proxy, or `api eventual fetchUser` does because `eventual` answers
one. No new syntax.

### How each reads, and what each costs

| | A: `<-` | B: proxy |
|---|---|---|
| Which sends are remote | Seen in the source | Known only from the receiver |
| `value`, `size`, `printString`, `=` | Go to the promise. `p <- size` goes across | Stay local, silently, or need a class with no superclass |
| `isNil`, `==`, `class` | The promise's own, as written | The proxy's own, not what was meant |
| Types | One rule (part 3) | A type that copies another's protocol (part 3) |
| The compilers | Both change; the Tonel form; the colourer | Nothing |
| Code written for a local object | Must be written with `<-` to take a remote one | Works by accident until it fails |

I recommend A. Kajo's types compile to nothing, so a type can never
decide whether a send is remote; it has to be the syntax or the
receiver's class. The syntax is the one a reader can see.

### An eventual send to a local object

It must work, or no test can stand a fake in for a server
(`FakeDevClient` is this pattern). Starting position: it sends the
message at once and answers a promise that is already resolved, or
broken if the method signalled an Error. A local object is then a
remote one with no delay. E instead runs it later, after the current
turn; Kajo has no turns to wait for. To be tried.

### Where this meets the task-groups proposal

`docs/modules/task-groups.md` says a task's result is asked with
`value`, that cancelling is not an error, and that a time limit is a
cancel with a clock. A promise takes all three as they are. Five points
where the two meet, three of which change that proposal:

1. **What `spawn:` answers is a promise** (a change: the proposal does
   not name it). One protocol for "not known yet": `value`, `cancel`,
   `isResolved`, `whenResolved:`. A task's promise takes no `<-`
   pipelining across a wire, because there is no wire; it takes `<-`
   as any local promise does.
2. **A pending call belongs to the group it was sent in** (a change: a
   Process must know its group). Then the first example needs no
   `spawn:` at all:

   ```smalltalk
   TaskGroup run: [:group |
       user := api <- fetchUser.
       balance := api <- fetchBalance.
       self show: user value balance: balance value]
   ```

   Both calls are on their way before either is waited for. If one
   fails, `value` raises it here and the group cancels the other.
   Closing the screen cancels the calls it has in flight.
3. **A group does not wait for the far side** (a change to one rule).
   "A task inside a C function ends when the C function returns. The
   group waits for it." A task that waits for a remote answer ends at
   once when cancelled, and the cancel is sent after it.
4. **A connection is a group.** Each call that arrives runs as a task
   of the connection's group. A lost connection cancels the group, so
   nothing a peer started goes on after the peer is gone. Promise 1 of
   that proposal ("when the group ends, everything in it has ended")
   becomes true across the wire for free.
5. **Waiting is for tasks, never for the event loop.** `value` blocks
   its Process, which is cheap in Kajo and is how the task-groups
   examples read. On the UI's event loop it would freeze the app. There
   the form is `promise whenResolved: [:v | ...]`, which runs the block
   as an event, as `DevClient`'s replies arrive today. In a development
   image `value` on the event loop's Process is an error that says so.

The task-groups proposal's question 3 (the words) gains a candidate:
if `spawn:` answers a promise, `Promise` is taken.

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

## 4. Confined code in the running image

Rewritten on 2026-12-24, after the owner narrowed what isolation is for
(Status). The first version of this part recommended a second VM for
each isolate. That answered limits on memory and time and hostile code,
which the owner is not asking for. It is kept at the end of this part
as a later option.

Not known, and it decides this part: how many kernel methods an agent's
code needs, and so how long the list of opened methods is; whether the
check on a send can live where a send misses its cache, with nothing
added to the path of a hit (read from `docs/modules/interpreter.md`,
not tried); whether native code can run confined methods or they stay
interpreted. The table of holes below was read from the kernel's source
and the core's primitives. None of it was tried.

### The goal

The owner: "provide an agent limited access to your running image, so
you could maybe limit it to not have network or disk access (or maybe
limited subset only), and the agent could not use any reflection magic
or whatever to bypass those limitations". And: "if a Kajo user wants to
build their own AI harness, they have the primitives to build things
like 'only touch files under this dir' or 'you don't have network
access, expect this RPC gateway provided to you'."

So:

- One image, one heap. The agent's code reaches what it was handed and
  nothing else.
- What Kajo gives is the parts of a harness, not a harness.
- "No reflection magic" is the hard requirement.
- Not goals: a limit on memory or time, code from strangers, a cloud
  service.

### What a harness author would write

```smalltalk
box := Compartment new.
box load: source.                              "the agent's classes"
notes := (Directory under: 'notes') readOnly.  "one directory, no writes"
door := Revocable on: notes.
agent := (box classNamed: 'Agent') new.
answer := agent summarize: door front askingThrough: gateway.
door revoke
```

Every line is ordinary Kajo in the one heap, and `summarize:
askingThrough:` is a plain send. Four parts:

- A **compartment**: the agent's classes, and the names their code may
  use.
- A **handle**: an object that is a power. `Directory under: 'notes'`
  reaches files under one directory. `readOnly` answers a weaker one.
- A **revocable** front for any object, which the harness can cut.
- Whatever else the harness hands over: here a gateway, the one way to
  the network. It can be an object the harness wrote, or a `Remote` of
  part 1.

Two facts of today make the handles smaller than they sound. The file
primitives reach one directory, the sources directory the host opened
the VM with, and nowhere else (HOST-9): a `Directory` narrows that; a
wider disk is host work that is not in this proposal. And an image has
no network at all today, but for the development client's own
transport: "no network" is true of every image now. The rule for the
day a network arrives is the one from part 5: it arrives as a handle
that the host gives the app, never as a class anybody can name.

### Every way past a handle today

Read from `kernel/` and from `Sources/KajoVM` at 8778e875. "Open" is
this part's word for a method that confined code may call; a method
that is not opened cannot be called from confined code, whatever it is.

| The way | What it reaches today | What closes it for confined code | Held by |
|---|---|---|---|
| A primitive number in a method (`<primitive: 148>`) | Everything. The make primitive (143) accepts any number, and a primitive checks its arguments, not who calls it: the file primitive would write for a method of any class | A method of a confined class has no primitive and no `<cfunction:>` | The make |
| A class name. The compiler binds the class itself into the method's literals | Every class, and through it most of the rows below | A confined method's literals name only its compartment's classes and the classes the compartment lists | The make, which reads the literals |
| Class-side state: `Smalltalk`, `Processor`, `Transcript`, `Ephemeron`, `DevProtocol`, `Foreign`, the pragma index; 14 class files have class-side variables | Sources of every method, every class (`classAt:`, 118), every Process, the finalization queue, snapshots (142) | The names (above), and no class-side method is open unless marked | The make; the send |
| `class`, answered inline for every receiver | The class of anything held, then `superclass`, `subclasses`, `allInstances`, `compile:`, `>>`, `basicNew`, `subclass:` | `class` stays. Of Behavior and Class only `new`, `new:`, `name` and the tests are open | The send |
| `instVarAt:`, `instVarAt:put:`, `slotAt:`, `basicAt:`, `basicAt:put:`, `shallowCopy`, `become:`, `beWritable` on Object (91, 92, 117, 1, 2, 96, 8, 93) | The inside of any object held; a copy of a revocable front made before it is cut; two objects swapped | Not open | The send |
| `perform:` and its forms (86 to 89), `Symbol>>value:`, `Message>>sendTo:`, `respondsTo:` | Any method by a name made at run time | Not open. And no open method sends a selector that it was given as data | The send; the audit |
| `thisContext`, then `sender` up the stack (100 to 111) | The harness's own frames: their receivers and their temporaries | The `push_this_context` instruction is refused in a confined method; Context's methods are not open | The verifier; the send |
| An exception caught by confined code: `signalerContext`, `signalContext`, `handlerContext`, `receiver`, `frames` | The same frames, and the object that signalled | Not open. `messageText`, `return:`, `retry`, `pass`, `signal` are | The send |
| A block that was handed over: `receiver`, `home`, `method` (113 to 115) | The object that made the block, and its frame | Not open. `value` and its forms, `numArgs`, `ensure:`, `on:do:` are | The send |
| Processes: `Processor activeProcess` (33), `primAllProcesses` (162), `terminate`, `primInterrupt:` (155), `primStep:` (158); `fork:with:priority:main:exit:` (20) on Object | Any Process stopped, stepped or ended; a Process started on the main thread | `Processor` by its name; Process's methods and the fork on Object not open | The make; the send |
| The compiler and the installers: `Compiler evaluate:`, `Behavior>>compile:`, `addSelector:withMethod:` (97), the make (143), `valueWithReceiver:arguments:` (85), define, redefine and remove (145 to 147), `Class>>subclass:` | New code with any primitive, in any class | Not open. A compartment's own loader is the one way in, and it is harness-side code | The send |
| A subclass of a handle's class | The handle's instance variables, by name | A confined class inherits from Object, from a confined class, or from a class that says it may be inherited | The class rules of define and redefine |
| The instance walks: `pointersTo`, `pointersTo:`, `pointerCount` on Object, `allInstances`, `instanceCount` (167 to 170) | From a handle, whoever points to it: the harness | Not open | The send |
| Files (148, 149) and the image save (142), on `Smalltalk`'s class side | Any file under the sources directory | The name, and not open. Offered as a `Directory` handle | The make; the send |
| Calling C: `<cfunction:>` (173), `Foreign` (174 to 181), a binding class, an `ExternalAddress` | Anything | The first row; the names; no address is handed over. And the host's own switch (`--foreign`, `KAJO_FOREIGN`) | The make; the send; the host |
| The development protocol: `DevProtocol`, `DevSession`, `ClientTransport`, `Debugger` (159 to 161, 164, 165, 172) | The developer's rights | The names. And the agent's own session must be of a confined kind (below) | The make; the host |
| The Transcript and events: `emitEvent:fields:` (140) is on Object | A line to every development session | Not open. A stream is handed over if the harness wants one | The send |
| Timers and the clock: `delay:signal:` (25) on Object, `microsecondClock` (141), `Delay` | Time | Not open unless the harness lists `Delay` | The send |
| Views: `View class>>primCall:` (150) | Any native view | The name. A view that is handed over is a handle | The make |
| A literal object of any kind (the make keeps "any other object kept as it is", which is how a class variable's Binding enters) | An object slipped into a method's literals | A confined method's literals are literal kinds, and Bindings of its own compartment | The make |

Three things this table does not close, by design. A handed object
gives what its open methods give, and what they answer: the harness
author decides that. A confined block that is called by the harness can
return through the harness's frames (their `ensure:` blocks run). And
`==`, `isNil` and arithmetic stay inline: they reach nothing. `class`
stays inline too, and what it answers is closed by the fourth row.

### What a compiler cannot hold

A compiler rule can keep a name out of source text. That is the second
row's first half and `thisContext`, and no more.

It cannot hold the first row. The primitive number is in the method
that the make is given; the make is the boundary for code from
Smalltalk today (`docs/modules/kernel-live.md`), and it takes the
number as it comes.

It cannot hold any row marked "the send". What a send finds is decided
when it runs, by the receiver. A selector put together from two
Strings and performed, `{handle} collect: #pointersTo`, an error's
`signalerContext`: no source rule sees these.

What holds them is in the VM, at three places that are trust
boundaries already:

1. **The make and the bytecode verifier**, for what is fixed when a
   method is made. A class has a new bit in its format word,
   *confined*, beside *sealed* (the document lists bits 0 to 22 as
   taken). For a confined class the make refuses a primitive, a C
   binding, the `push_this_context` instruction, and any literal that
   is not a literal kind, a class of the compartment's list or a
   Binding of the compartment. The sealed-class rule is the precedent:
   it already refuses a primitive and four selectors there
   (`sealedExtensionProblem`). The image loader runs the same checks,
   because every saved word is untrusted.
2. **The class rules** of define and redefine (145, 146), for the
   superclass of a confined class.
3. **The send**, for everything else. When a method of a confined class
   sends, the method it finds must be marked open, or be a method of a
   confined class. Otherwise the send fails in the sender, with an
   error that names the method. The receiver's `doesNotUnderstand:` is
   held to the same rule: it runs for a confined sender only if it is
   open, so an object that forwards what it does not understand does
   not forward for the agent by accident.

The third is the new mechanism, and where it lives matters, because the
dispatch loop is the hottest code in Kajo. Starting position: nothing
changes on a hit. The lookup cache's line is `{class index, selector,
method}`; the make gives a confined method selectors of a kind of their
own, so that a confined sender's lines are never an ordinary sender's.
The check then runs only in `lookupMiss`, which is one out-of-line call
already. The special sends' slow tier needs the same check. Confined
methods are interpreted until the native tier is taught. All of this is
a reading of the documents, and its experiment is step C2.

### Three ways to get there

**A. The Newspeak direction for the whole language**, staged (part 5).
No global names; modules made with a platform; reflection in mirrors
that are handed over; methods public or not, checked at the send.

**B. Confined code only.** The table above: confined classes, the three
places in the VM, and marks on the kernel methods that confined code
may call. The rest of the image stays as it is.

**C. Between: mirrors for the whole kernel, and names for confined
code.** The reflective methods leave Object, BlockClosure, Exception
and Behavior for mirror classes that only named code can reach. A
compartment controls names (the make reads the literals). No check at
the send: every public method is callable.

| | A: Newspeak | B: confined only | C: mirrors and names |
|---|---|---|---|
| The kernel | All 154 classes become members of modules; the 14 files with class-side state change; a mirror library; access marks on every method | A mark on each method opened (first guess: the Numbers, Collections, Text and Streams tags, 604 of the kernel's 2093 methods, and a few dozen of Object, BlockClosure and Exception); new classes `Compartment`, `Directory`, `Revocable` | The reflective methods move, and their users with them: 24 lines of the kernel name `perform:`, 31 `slotAt:`, 23 `thisContext`, 9 `pointersTo` |
| The VM | Nested classes, enclosing objects, a visibility check on every send of every method | One class bit, two method flags, three checks; nothing on a send's hit | The make's literal check only |
| The image | One file a module; the format changes | A format with the new bit and flags: a new image version, so the golden results change once | As today |
| Live development | Atomic install across module instances; a doit needs a scope | As today. A confined class is browsed, changed and reshaped like any class, under its rules | As today |
| The tools | The browser, the workspace and the protocol's `className` change | A confined kind of session; the browser shows which methods are open | The inspector and debugger use mirrors; they sit behind the protocol already |
| The type checker | Needs a namespace of its own (Newspeak's does) | As today. It can say "not open" as a diagnostic before the code runs | As today |
| The audit | Small at the end: nothing is ambient. Until the last stage, nothing is confined | Every mark is a judgement, and the list grows for ever. It is a list one can read: a test can hold it as an expected result | Every public method of every class that confined code can reach, now and in future: the whole kernel |
| What is lost | Part 5's list | Confined code is a smaller dialect: no reflection, no `perform:`, only what was opened. An agent that writes Pharo-style code meets "not open" and must adapt | `x instVarAt:` and its kin for everyone |
| How a mistake shows | After the last stage, mostly as an error (a name not handed is not there) | A method not marked: an error that names it. A method marked wrongly: a silent hole, in a short list | A silent hole, anywhere in the kernel |

C is what Squeak's Islands did, and its author's report is the survey's
plainest lesson: the capabilities were the easy part, the libraries
the hard part. A is the only one that removes the cause, and it gives
no confinement at all until it is finished; Newspeak's own documents
still do not claim it. B is the one whose mistakes mostly fail closed.

### What I recommend

B, with two things taken from A at once: powers are handles that are
handed over (the `Directory`, the future network), and "open" is
Newspeak's "public", for one kind of caller.

B is not a detour from A. A compartment is a module that names only
what it was given. An open method is a public one. A handle is the
platform, for the outside. If the owner later goes the whole way, these
three stay, and the audit done for B is most of the audit A needs.

B's honest weakness is the one the survey warns of. Opening the kernel
method by method is what Joe-E calls taming, and its authors call it
"a substantial weakness in our approach". Three things make it
bearable here. It fails closed. It is held by the VM and not by a
compiler. And the list is as long as what agents' code needs, not as
long as the kernel.

One danger stays inside any allowlist, and it needs its own rule and
its own test: **the deputy**. An open kernel method runs with the
kernel's power, and it sends messages to its arguments. `collect:`
sends `value:` to whatever it is given. `Symbol>>value:` answers that
with a `perform:`, so `{handle} collect: #pointersTo` would make the
kernel do the reflective send for the agent. The rule: no opened method
sends a selector that came to it as data, and no method that confined
code must not reach has a selector that opened methods send to their
arguments. The second half can be checked by a test that reads the
sources.

### How confined code is written and loaded

- **The agent sends source.** Classes as Tonel text, or one method, or
  an expression.
- **The kernel's compiler compiles it**, as trusted code on the
  agent's behalf, with the compartment as the place it looks names up.
  That makes good error messages. It is not the boundary.
- **The make is the boundary.** The method is made for a confined
  class, and the make applies its rules to what it is given, whoever
  compiled it.
- **What it may name** is the compartment's list: its own classes, and
  the kernel classes the harness allowed (`Array`, `String`,
  `OrderedCollection`, and so on). Not `Smalltalk`, not `Compartment`.
- **An expression** is a doit in a confined class, so it is confined
  too. The same holds when the developer evaluates in a confined frame
  in the debugger: the doit is of the frame's class.
- **The session.** Today an agent that connects through MCP has the
  developer's rights (ADR 0011). A confined kind of session sends its
  `method.compile`, `class.define` and `evaluate` into a compartment,
  and its browsing shows that compartment and what is open to it. The
  host decides the kind when the session opens, as it decides the
  project directory (DEV-11).
- **Development images only, at first.** A release image makes no
  method (IMG-5). Agent code in a Release app needs the owner's word
  on that rule, and Apple's on theirs.

Not decided: whether a compartment's classes have names of their own or
share the image's one table of class names. Sharing is today's
mechanism and refuses a clash; names of their own are part 5's first
real step.

### How it talks to the host

By plain sends to the objects it was handed, in the one heap. No copy,
no promise, no wire. The remote-message design of part 1 is for another
image.

What carries over from part 1:

- **Only marked methods can be called.** This is the same rule, and I
  would make it the same mark: a method that a caller you do not trust
  may call. Part 1 writes it `<remote>` and this part says "open"; one
  word for both is question 3.
- **The promise.** An agent can use `<-` on a handed object as on any
  local one (part 2). Code written so runs unchanged when the harness
  later moves the agent to another image.
- **A gateway can be a `Remote`.** "You have no network, expect this
  gateway" is a remote reference that the harness hands over.

What does not carry over: "nothing passes by reference unless its class
says so". In one heap everything is a reference. What takes its place
is what a harness author must think about:

- An opened method's answer is handed to the agent with all its opened
  methods. `document author` hands over the author.
- A handle's class closes its own class side: a `new` that confined
  code may not call, or an instance that reaches nothing until it is
  given its root.
- A front that must be cut is a `Revocable`; `shallowCopy` is not open,
  so a copy cannot outlive the cut. A `Revocable` forwards with the
  same check as a direct send, so it does not widen what is open.
- An object of the harness's own that forwards messages, and opens its
  `doesNotUnderstand:`, forwards anything. That is its author's
  choice, and it should be a rare one.

### What this does not protect against

One list, and it is short.

- **Memory and time.** Confined code can allocate until the image is
  out of memory, and loop for ever. The harness can end its Process.
- **A fault in a primitive or in the VM.** The core is the trusted
  base.
- **A wrong mark.** An opened method that hands out more than it
  should is a hole, and nothing but review and the deputy test finds
  it.
- **What the harness hands over.** A handle is as safe as its class.
- **Side channels**, and anything a developer does on the agent's
  behalf in the debugger.
- **Code from someone who means harm.** With the first three rows, that
  needs the next section.

### Later: a heap for each isolate

Not a first step any more. It becomes necessary when one of these is
wanted: a limit on memory or time; code from strangers; agent code in
a Release app without unsealing the app's own image; or a second wall
behind the marks.

It is a second VM in the same process: its own heap, image and threads,
handed one connection, and it talks to its host through part 1's remote
references. It keeps the trust boundary at the primitives and the
hosts, and needs no marks: inside its own heap the code may reflect as
it likes, because nothing of the app's is there.

| | Confined in the image (B) | A heap each |
|---|---|---|
| A call across | A send | A copy and a change of thread; not measured |
| Memory limit | None: one heap. E, Hardened JavaScript and Joe-E each say so of themselves | The VM's own limit |
| Stop it | Its Processes. Its objects stay | Close its VM (HOST-4) |
| The trusted part | The make, the send check, and the marks | The primitives and what the host hands |
| The agent sees | Live objects of the running image | Copies, and references it must send messages to |
| Cost | The marks, kept right | A kernel's worth of memory and some threads for each; not measured |

Kajo is near it: everything hangs off one VM state struct, the tests
already run many VMs side by side in one process, and "a host that
hands nothing has a VM that calls no C" (ADR 0017). What is not known
is the cost on an iPhone (memory, threads, start time, and address
space: a heap is at most 4 GiB and concurrent relocation maps it
twice), and whether any path that Smalltalk code can reach ends the
process instead of the Process: a search finds 26 `fatalError` and
`preconditionFailure` lines in the core, not sorted by who can reach
them. Process stacks are outside the heap (up to 8 MiB each), so a
limit for one VM would need a cap on them too.

Every system in the survey that confines code inside one heap says it
cannot limit memory there and points at this. Newspeak's 2026 design
gives each actor a heap for the same reason. So this option is the
known next step, if the goal ever grows.

## 5. The Newspeak direction

Not known: how Kajo's tools and the type checker would look without
class names that mean one thing everywhere; nobody has tried it on a
slice.

What Newspeak itself reports, with the sources in the survey. Three
findings bear on the choice:

- Its tools keep a namespace of top-level classes after all, outside
  the language, and a workspace finds names there.
- Its specification says no typechecker is implemented. One is in work
  in its repository in 2026, and its first lines say: "Newspeak has no
  global namespace, but a nominal typechecker needs one". Kajo's
  checker is nominal.
- It never claimed security. Its 2025 tutorial still says the system
  "does not provide any security guarantees". And for isolation its
  2026 design gives each actor a heap of its own, so that isolation
  holds "by construction, not by library discipline". After twenty
  years the language with no globals chose a heap each for isolation.

### Where Kajo stands

Closer than most Smalltalks. The kernel has "no globals but classes":
`Processor`, `Transcript` and `Smalltalk` are classes with class-side
state (`docs/modules/kernel-image.md`). There is no `Smalltalk at:put:`
of a value. The tools reach their target only through `DevClient`,
never through `DevSession` directly (ADR 0013), which is what Newspeak
calls reflection through mirrors.

What is ambient today: every class name, bound by the compiler to the
class itself (`Compiler`, `Smalltalk classNamed:`); class-side
variables in 14 of the kernel's 154 class files outside its tests;
`class` on any object; the reflective primitives on Object; extension
methods, which change a class for everybody.

### What the full change would be

Newspeak has no global names. A top-level class is a module: it names
nothing outside itself, and it is instantiated with a platform object
from which it takes what it needs. Classes nest. Every name is a
message send, looked up in the enclosing classes and then the
superclasses. Reflection is an object (a mirror) that you are handed or
not.

In Kajo that would change:

- **The language and both compilers**: nested classes; a name becomes a
  send to an enclosing object; no class literal in a method. The two
  compilers must still agree on every method (IMG-11).
- **The kernel**: its 154 classes become members of a module that is
  made once at start with a platform. Class-side state moves into
  that module's instance. Literals keep working: a number or a String
  is made by the VM from one of its 27 well-known classes, as now.
- **The VM**: a class gets an enclosing object. A module made twice is
  two sets of classes over one set of methods, where today a method
  names its one class (for `super`) and the lookup cache and native
  code key on a class index. Making a module at run time defines
  classes, which a release image forbids (IMG-13) and ahead-of-time
  native code assumes away.
- **The image and Tonel**: one file a class, byte for byte from the
  image (IMG-10), becomes one file a module with its nested classes.
- **Live development**: a method change must reach every instance of
  its module at once (Newspeak's "atomic install"). The browser lists
  definitions, not classes. To show a live value the tools need an
  instance, and an instance of a module needs its arguments. A doit
  needs a scope to find a name in; Newspeak's own tools keep a
  namespace for exactly this, which is a global by another name.
- **The development protocol**: the `className` of its requests becomes
  a path; a session's package becomes a module.
- **The type checker**: a type names a class by its global name today.
  It would need a namespace of its own beside the language's lookup, as
  Newspeak's does, and a generic class inside a module made twice is
  two types.
- **Calling C**: here it pays. Today C is on or off for the whole image
  (`--foreign on`, `KAJO_FOREIGN`), and any package in an image with C
  on can declare `<cfunction: 'unlink'>`. With modules, the app hands
  the C capability to the binding package it chose and to no other.

### What is lost

- `Foo new` typed anywhere, and found. The explorer's feel of a flat
  world is most of why a Smalltalk is easy to begin with.
- Extension methods, or their convenience.
- Class-side state, all of it. Newspeak has none; a singleton needs a
  place in the platform object. `Transcript show:` from anywhere goes.
- One class a file, and diffs that read as classes.
- The closed world that ahead-of-time native code and a sealed release
  image rest on, unless modules are made only at build time, and then
  two instances of one module, Newspeak's best trick, are lost too.
- Brevity. Every module begins by taking what it needs from the
  platform. The authors of Grace and of Wyvern both name this as the
  design's cost.
- What an AI agent knows. Agents write Pharo-style Smalltalk well
  because there is much of it to learn from. There is very little
  Newspeak. For a system whose first use case names an agent, this is
  a cost of its own.

### A staged way, against a narrow one

The narrow one is part 4's B: confine the agent's code only, with the
VM holding it. The language does not change.

A staged way toward Newspeak, each stage useful alone and each one a
place to stop:

1. **No new ambient power** (now, a rule, no code): what a package may
   do to the outside arrives as an object that the app hands it. The
   host surface already works so.
2. **Compartments** (part 4's B): the first code in Kajo that names
   only what it was given, with methods that are open or not, and
   handles for the outside.
3. **A package says what it uses**: an import list in the package, and
   a diagnostic (never a refusal: trust is never a compiler's) when its
   code names a class of a package it did not list. This makes every
   dependency visible and costs no semantics.
4. **Reflection moves to mirrors** (part 4's C, as a cleanup): it
   shortens the list of what must never be opened.
5. **Class-side state goes**: the kernel's 14 files, one at a time,
   toward objects that are passed.
6. **Modules as objects**: nested classes and a platform. The big one.

I recommend stages 1 and 2 now, stage 3 as an experiment on paper when
packages are next worked on, stage 4 when the list of opened methods
shows how much it would save, and no decision on 5 and 6 until
compartments have been used.

The owner has said twice that the Newspeak approach is of interest.
Part 4's B is the cheapest way to find out whether Kajo wants it. A
compartment is a small Newspeak inside the image: code that begins
with nothing and is handed its world. If writing for a compartment
feels right, stages 3 to 6 carry it to the whole language. If it feels
like a cage, that is known for the price of one module, and the rest of
Kajo is as it was.

The case for going all the way now is real and is the owner's to weigh:
there are no users, and every month the kernel and the tools grow, the
change costs more. What would change my recommendation: a need for
least power in all code and not only an agent's, such as packages from
strangers that call C.

## 6. Steps

A step or two, then ideas. Each experiment names what it decides. There
are two tracks; which goes first is question 6.

### Confined code

**Step C1, on paper and as throwaway classes: the list and the parts.**
Three small programs of the kind an agent writes against handed
objects (read some files, change a collection, call a gateway). List
every method they send: that is the first list to open. Read each one
for what it answers and for selectors it was given as data. Scan the
kernel for the selectors that opened methods send to their arguments:
the deputy set. Beside it, `Compartment`, `Directory` and `Revocable`
as throwaway classes on today's kernel, with the compiler's name lookup
only, which is not a boundary and is said not to be. It decides: how
long B's list is, and so B against C against A; and what a harness
author writes. No VM change. Smalltalk and reading only.

**Step C2, a module of the core: the three places.** The make's rules
for a confined class, the class rule for its superclass, the check at a
send's miss, the image format with the new bit and flags. Every row of
part 4's table becomes a test that fails with its rule switched off (a
broken variant), and a row of a new area in `docs/INVARIANTS.md`. The
rule written before the numbers: nothing on a send's hit, read in the
disassembly, and no change in the aligned A/B. It touches the object
format and the image format, so it is a change of the core's protocols
by `docs/PROCESS.md`'s table, with those gates. A build agent's work.

### Remote messages

**Step R1: remote messages inside one image, as throwaway classes.**
Two connections joined by a queue in one development image, ordinary
Kajo, no VM change and no compiler change (the eventual send written
out as a message, `api send: #fetchUser`). As the task-groups try was.
It decides: whether the two tables, the counts and the Ephemeron
release work as described; how the line for each object behaves, and
where it deadlocks; whether a local eventual send should run at once;
what one call costs in the image. Smalltalk only.

**Step R1b, on paper beside it: the arrow in the grammar.** Both
parsers' rules read, the `<` of a typed pattern and a negative literal
after the arrow (`x <-1`) checked, every corpus entry scanned. As the
types experiment did for `Array[E]`. It decides whether `<-` is the
spelling. No build.

### Ideas after these, in no order

- A confined kind of development session, so an agent through MCP
  works in a compartment.
- The type checker's "not open" diagnostic for confined classes.
- The rule in the type checker for the eventual send (part 3), on step
  R1's code. Smalltalk only.
- The syntax in both compilers. No VM core.
- Task groups built first, with a Process that knows its group.
- A wider disk and a network for images, born as handles. Host work.
- An HTTP and WebSocket client for apps; then a Kajo app as a client of
  a Cap'n Web server.
- The inspector's round trips counted on the phone's link (part 1).
- `collect:` by record and replay.
- A package's import list (part 5, stage 3).
- One kernel tag rewritten by hand as a Newspeak-style module, to feel
  the cost. Paper only.
- What a second VM costs in one process, on the Mac and the iPhone
  (part 4's last section), if a heap for each isolate is ever wanted.

What touches the VM core: step C2 only. The remote messages, the
promises, the syntax and the types do not.

## 7. Questions for you

On confined code:

1. **Confine the agent's code only, with the VM holding it (B)?** I
   recommend yes. It fails closed, it leaves the rest of Kajo as it
   is, and it is a first stage of the Newspeak direction and not a
   detour. The alternatives: the whole language Newspeak's way (A),
   which removes the cause and confines nothing until it is finished;
   or mirrors and names with no check at the send (C), which changes
   least in the VM and whose mistakes are silent.
2. **Is "only what was opened" acceptable for an agent's code?** I
   recommend yes. Confined code is then a smaller dialect: no
   reflection, no `perform:`, and an error for every kernel method
   nobody has opened yet. The alternative is "everything but a list",
   which reads better on the first day and hides its holes.
3. **One mark for "a caller you do not trust may call this", for a
   remote caller and for confined code alike, and its word?** I
   recommend one mark. The words so far: `<remote>` in part 1, "open"
   in part 4. I would take `<open>` for both.
4. **Powers as handles, also for what comes later?** I recommend that
   every new reach to the outside (a wider disk, a network) is born as
   an object that the host hands the app, and never as a class anybody
   can name. It costs nothing now and is the one rule that keeps
   confinement cheap.
5. **Development images only, at first?** I recommend yes. A release
   image makes no method today. Agent code in a Release app is a
   separate decision, about that rule and about Apple's.
6. **Which track first?** I recommend step C1, because it is what you
   asked for and it is paper and throwaway classes; step R1 beside it
   or after it. Neither touches the VM.

On remote messages, unchanged from the first version:

7. **Is the eventual send syntax, and is it `<-`?** I recommend yes to
   both. A reader sees which sends can fail and wait, the inline
   `isNil` and `==` stay honest, and the types need one rule. The
   alternatives: `<-:` (Newspeak's), a word (`api eventual
   fetchUser`), or proxies with no syntax (Cap'n Web's way), which read
   lightest and hide the most.
8. **May a Process wait for a promise with `value`?** I recommend yes,
   except on the UI's event loop, where it is an error in development.
   Kajo's Processes are cheap and the task-groups examples read this
   way. The alternative is E's: never wait, only `whenResolved:`. It
   cannot deadlock and it turns every method that calls out inside
   out.
9. **The types: one rule for the eventual send?** I recommend yes
   (option 1). The alternatives are a built-in lifted type (option 2,
   if you choose proxies) and intersection with mapped types (option
   3), which I would not add for this alone.
10. **Does the development protocol move onto remote messages?** I
    recommend not now, and a count of the inspector's requests on the
    phone's link before any decision.
11. **The rest of the Newspeak direction?** I recommend deciding it
    after compartments have been used (part 5). The alternative is to
    change the language now, while there are no users. It is the
    cheapest moment it will ever have, and it would stop most other
    work for a long time and cost the tools, the type checker and the
    agents' fluency.

Three smaller ones:

12. **A heap for each isolate stays a later option?** I recommend yes:
    it is the answer when memory limits or hostile code are wanted,
    and not before.
13. **Should a Kajo app speak Cap'n Web's own wire protocol**, so that
    it can call existing servers? I recommend its shape now and its
    exact form later: it is at version 0.13, it has changed since its
    launch, and it carries JavaScript's values.
14. **Task groups first?** I recommend reading that proposal before
    this one is decided: points 1 to 3 of part 2 change it.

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

For part 4's table it listed every primitive number that `kernel/`
uses with the methods that use it, read the method lists of Object,
Behavior, Class, BlockClosure, Exception, Symbol, Message and the
scheduler, and read in `Sources/KajoVM` the make primitive, the
sealed-extension check, the file primitive, the method flags and the
class format. That is reading. A way past a handle that the table does
not have may exist; the table is a list to test, not a proof.

It ran no code of Kajo. The examples were not compiled. The grammar was
not tried. No cost was measured. The counts (methods in a tag, lines
that name a selector, fatal lines in the core) are searches over the
files, not readings of each place. Where a sentence says how another
system behaves, the survey has its source, and says where a source
could not be checked.
