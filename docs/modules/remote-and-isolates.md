# Remote references and isolates: a proposal

For the owner to read. Nothing is built and nothing of Kajo was run for
this. The names are not decided. What other systems do, with a link for
each claim, is in `docs/modules/remote-and-isolates-survey.md`; this file
says what Kajo could do and asks seven questions at its end.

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

## The idea

The two ideas are one design.

A **remote reference** stands for an object that lives somewhere else:
in another image on this Mac, on the phone, on a server. You send it
messages. Each answer is a **promise**: a value that is not known yet.
You can send messages to a promise at once, and they travel together
with the first one (pipelining).

An **isolate** is code that can reach nothing but what it was handed. If
the only things it is ever handed are remote references, then the
references it holds are everything it can do. Nobody has to list what is
forbidden. This is the object-capability model, and it is how E, Cap'n
Proto, Cap'n Web and Hardened JavaScript work.

So the remote reference is the wall and the door at once, and one
mechanism serves four things: an app that talks to a server, the Mac
that develops the phone, an AI agent's code inside an app, and untrusted
code.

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
4. **An isolate is a second VM in the same process**: its own heap, its
   own image, its own threads, nothing handed to it by its host but one
   connection. Not a discipline inside the shared heap.
5. **The Newspeak direction is not taken as a whole now.** One rule of
   it is taken at once, because it costs nothing: no new power arrives
   as a global name; it arrives as an object somebody hands over.
6. **Task groups come first.** Promises stand on them.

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
- between two VMs in one process, for isolates: the protocol inbox's
  design, a queue and one external signal a message;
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

## 4. Isolates

Not known, and it decides this part: what a second VM costs in one
process on an iPhone: memory, threads, start time, and address space (a
heap is at most 4 GiB and concurrent relocation maps it twice, ADR
0007). Whether any path that Smalltalk code can reach ends the
process instead of the Process: a search finds 26 `fatalError` and
`preconditionFailure` lines in the core, and nobody has sorted them by
who can reach them.

### Whose code, against what

**(a) An AI agent's code inside the owner's app.** The agent means
well and is wrong often. It may be steered by text it read (a web page,
a document). The danger is an accident with full power: a deleted file,
a loop on the main thread, a changed class under a running screen.
Today an agent in a development session "has the developer's rights"
(ADR 0011). Wanted: the agent's code gets the objects for its task and
nothing else, can be stopped, and cannot make the app stutter.

**(b) Untrusted code**: a plug-in, a script a user pasted. It is
hostile. Wanted: all of (a), and that it cannot read what it was not
given, cannot exhaust memory, the battery or the stacks, and cannot
escape through a fault of the checks.

Not defended in either, and said so: timing and other side channels;
a fault in the VM core itself (the core is the trusted base, as
`docs/CONTEXT.md` says; its verifier and loader are fuzzed); heat and
battery beyond a time limit. Where a fault of the core must not reach
the app, on the Mac the same isolate runs in a process of its own, and
nothing above the transport changes. On iOS an app has one process, so
an isolate inside it is the only form there.

### Two designs

**One shared heap with a discipline.** The isolate's code lives in the
app's heap. It is compiled against a scope that names only what it may
see, and every object it can reach must be safe to hand to an enemy.
This is Newspeak, E inside one vat, Hardened JavaScript and Joe-E.

**A heap for each isolate.** The isolate is another VM: its own heap,
class table, image, workers and collector threads. Nothing is shared.
Messages are copied across. This is Erlang, V8's isolates and Lua's
states, and Dart's isolates as they began.

| | Shared heap | A heap each |
|---|---|---|
| A call across | A send, nanoseconds | A copy and a hand-over to another thread; not measured |
| Memory limit | None: one heap, nobody to bill. E, Hardened JavaScript and Joe-E each say so of themselves | The VM's own limit; out of memory is that program's failure, as it is today |
| Stop it | Its Processes, yes. Its objects stay, and whoever holds one still runs its code | Close its VM (HOST-4 frees a VM whatever is pending) |
| The trusted part | The compiler's scope, and every kernel method an isolate can reach: `class`, `instVarAt:`, `perform:`, `become:`, `thisContext`, `pointersTo`, `allInstances`, every class-side variable | The primitives and what the host hands: the same boundary Kajo has now |
| The collectors | Unchanged, and no help with limits. Billing memory to an isolate would be a change to three concurrent collectors and their models | Unchanged: each VM has its own |
| The scheduler | An isolate's loop takes a worker from the app, in slices | Its own threads, at a lower priority; the app's workers never run it |
| Images | One image | An image each; an isolate can be saved, with its Processes, and resumed later |
| Live development | The tools see everything | An isolate is a target: the tools reach it through the development protocol, if its host lets them |
| Cost | No new memory | A kernel's worth of memory and some threads for each isolate; not measured |

I recommend a heap for each isolate, for three reasons.

It is AGENTS.md's own rule: "trust boundaries are primitives and hosts,
never compilers". In a shared heap the boundary would be the compiler's
scope and an audit of every kernel method. Squeak tried this twice
(Islands and Squeak-E). The author of Islands said afterwards that the
capabilities were the easy part and the libraries the hard part, and
stopped after one morph ran in the sandbox. Joe-E's authors call the
same audit of Java's library "a substantial weakness in our approach".

Kajo is nearly there. Everything hangs off one VM state struct and the
tests already run many VMs side by side in one process. Every power
over the outside is something a host hands in: the sources directory
for the file primitives, the engine for calling C, the view host, the
transport. "A host that hands nothing has a VM that calls no C" (ADR
0017). An isolate is a VM whose host hands it one thing, a connection.

It is the only one of the two that can meet the limits asked for:

- **Memory**: the isolate VM's own heap limit. Process stacks are
  outside the heap (up to 8 MiB each), so a cap on Processes or on
  stack bytes for each VM is new work in the core.
- **Time**: a limit is a cancel with a clock. Every send and backward
  jump is a safepoint, so a loop cannot hide from a terminate.
- **The UI thread**: an isolate has no main worker. Nothing it does
  runs on the main thread. What it asks of a view goes through a
  reference to the app, which hops as any view call does.
- **Ending it**: close its VM.
- **C**: its host hands no engine. It calls none.
- **Reflection**: inside its own heap it may do anything. There is
  nothing of the app's in there to reflect on. No mirror discipline is
  needed for safety. `instVarAt:` across the wire does not exist,
  because only `<remote>` methods do.

What a heap each costs, honestly: every call across is a copy and a
change of thread, so chatty code is slow and should pipeline. An
isolate cannot share a large object with the app; it must ask for
parts. And each isolate holds a kernel of its own.

### What an isolate is made of

- An image, built by `kajo build-image` from the kernel and a package,
  loaded through the loader that refuses a damaged image (IMG-1).
- A VM with a memory limit, few workers and no main worker.
- One connection to its host, and on it one object: what the host
  chose to hand over. That object is the isolate's whole world.
- The isolate compiles the code it is given inside itself. Source goes
  in as a String; the kernel's compiler and the make primitive's
  verifier run in there (IMG-3). A fault in the compiler is then a
  fault inside the wall.

```smalltalk
isolate := Isolate image: 'agent' memory: 32 megabytes.
tool := DocumentTool on: document.       "all the agent may touch"
answer := isolate root <- run: source with: tool.
self show: (answer valueWithin: 10 seconds).
isolate close
```

Three things follow that need the owner's eye:

- An isolate that accepts code is not a release image. An unsealed
  image inside a Release app is new: today a Release app installs no
  method anywhere (IMG-5, HOST-10). The flag stays true of the app's
  own image; the isolate's is a second image with its own flag.
- Apple's review rules limit what an App Store app may download and
  run. Whether an agent's code in an interpreter passes is Apple's to
  say, not a design's.
- Often no code is needed. An agent that only sends messages to the
  references it was handed, pipelined, runs nothing in the app at all.
  Cap'n Web's authors make this point: a batch of pipelined calls is a
  small language that cannot loop. That needs part 1 only, and it may
  cover most of use (a).

An idea, not for now: an isolate can start from a copy of the running
image. An agent then works on a live copy of the app, its changes come
back as Tonel text, and the developer takes them or not. Images hold no
token, so a copy carries none.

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
  years the language with no globals chose part 4's answer for
  isolation.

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

The narrow one is part 4: confine only isolates, by giving each a heap.
It needs no language change, and it serves both (a) and (b).

A staged way toward Newspeak, each stage useful alone and each one a
place to stop:

1. **No new ambient power** (now, a rule, no code): what a package may
   do to the outside arrives as an object that the app hands it. The
   host surface already works so.
2. **A package says what it uses**: an import list in the package, and
   a diagnostic (never a refusal: trust is never a compiler's) when its
   code names a class of a package it did not list. This makes every
   dependency visible and costs no semantics.
3. **Class-side state goes**: the kernel's 14 files, one at a time,
   toward objects that are passed.
4. **Modules as objects**: nested classes and a platform. The big one.

I recommend the narrow way and stage 1 now, stage 2 as an experiment on
paper when packages are next worked on, and no decision on 3 and 4
until isolates exist. Isolates answer the safety question without the
language change, so the language change can then be judged on what it
alone gives: honest dependencies and least power for packages.

The case for going all the way now is real and is the owner's to weigh:
there are no users, and every month the kernel and the tools grow, the
change costs more. What would change my recommendation: a second need
for it beside safety, such as packages from strangers that call C.

## 6. Steps

A step or two, then ideas. Each experiment names what it decides.

**Step 1: remote messages inside one image, as throwaway classes.**
Two connections joined by a queue in one development image, ordinary
Kajo, no VM change and no compiler change (the eventual send written
out as a message, `api send: #fetchUser`). As the task-groups try was.
It decides: whether the two tables, the counts and the Ephemeron
release work as described; how the line for each object behaves, and
where it deadlocks; whether a local eventual send should run at once;
what one call costs in the image. Smalltalk only.

**Step 1b, on paper beside it: the arrow in the grammar.** Both
parsers' rules read, the `<` of a typed pattern and a negative literal
after the arrow (`x <-1`) checked, every corpus entry scanned. As the
types experiment did for `Array[E]`. It decides whether `<-` is the
spelling. No build.

**Step 2: what a second VM costs.** A host that opens two VMs and
passes lines between them, on the Mac and the iPhone, by a rule written
before the numbers: start time, memory at rest, threads, one round
trip, and the app's frames beside an isolate that loops and one that
allocates without end. With it, by reading: the core's fatal lines
sorted by whether Smalltalk code can reach them, and every primitive
sorted into "no outside effect", "needs something a host hands" and
"reflects on its own heap". It decides part 4. This is a build agent's
work, with the devices; the host side is outside the core, the limits
and the sorted sites are in it.

Ideas after these, in no order:

- The rule in the type checker (part 3), on step 1's code. Smalltalk
  only.
- The syntax in both compilers. No VM core.
- Task groups built first, with a Process that knows its group.
- An HTTP and WebSocket client for apps; then a Kajo app as a client of
  a Cap'n Web server.
- The inspector's round trips counted on the phone's link (part 1).
- `collect:` by record and replay.
- An isolate saved and resumed; an isolate from a copy of the image.
- A package's import list (part 5, stage 2).
- One kernel tag rewritten by hand as a Newspeak-style module, to feel
  the cost. Paper only.

What touches the VM core: only step 2's limits (Processes and stack
bytes for each VM) and whatever the sorted fatal sites ask for. The
remote messages, the promises, the syntax and the types do not.

## 7. Questions for you

1. **A heap for each isolate, or one shared heap?** I recommend a heap
   each: a second VM in the process. It keeps the trust boundary where
   AGENTS.md puts it, and it is the only way to a memory limit. The
   alternative is the discipline in one heap; it makes calls free and
   gives no limit, and it makes the kernel's every method something to
   audit. Step 2 can overturn this if a second VM is too heavy for the
   phone.
2. **Is the eventual send syntax, and is it `<-`?** I recommend yes to
   both. A reader sees which sends can fail and wait, the inline
   `isNil` and `==` stay honest, and the types need one rule. The
   alternatives: `<-:` (Newspeak's), a word (`api eventual
   fetchUser`), or proxies with no syntax (Cap'n Web's way), which read
   lightest and hide the most.
3. **May a Process wait for a promise with `value`?** I recommend yes,
   except on the UI's event loop, where it is an error in development.
   Kajo's Processes are cheap and the task-groups examples read this
   way. The alternative is E's: never wait, only `whenResolved:`. It
   cannot deadlock and it turns every method that calls out inside
   out.
4. **The types: one rule for the eventual send?** I recommend yes
   (option 1). The alternatives are a built-in lifted type (option 2,
   if you choose proxies) and intersection with mapped types (option
   3), which I would not add for this alone.
5. **Only `<remote>` methods of classes that say so can be called from
   outside, and nothing passes by reference unless its class says so?**
   I recommend yes. The alternative, every method of every object, is
   what makes Smalltalk's reflection a hole.
6. **Does the development protocol move onto this?** I recommend not
   now, and a count of the inspector's requests on the phone's link
   before any decision. The alternative is to rebuild it at once, while
   it is small; it would put fourteen tested rules at risk for a gain
   nobody has measured.
7. **The Newspeak direction?** I recommend: not as a whole now; the
   rule "no new ambient power" from today; the import list as a paper
   experiment; decide the rest when isolates exist. The alternative is
   to change the language now, while there are no users. It is the
   cheapest moment it will ever have, and it would stop most other work
   for a long time and cost the tools, the type checker and the agents'
   fluency.

Two smaller ones:

8. **Should a Kajo app speak Cap'n Web's own wire protocol**, so that it
   can call existing servers? I recommend its shape now and its exact
   form later: it is at version 0.13, it has changed since its launch,
   and it carries JavaScript's values. Say if calling such servers is a
   goal; it would move up.
9. **Task groups first?** I recommend reading that proposal before this
   one is decided: points 1 to 3 of part 2 change it.

## What this study did, and did not

It read in whole `AGENTS.md`, `docs/PROCESS.md`, `docs/CONTEXT.md`,
`docs/STRUCTURE.md`, `docs/OPEN.md`, the task-groups proposal, ADRs
0011, 0013 and 0017, the type checker's four decision records and the
invariants' DEV, IMG and HOST rows. It read in part, for the sections
that bear on this, the documents of the development protocol, the
types modules, the object model, the workers, the saved Processes and
calling C. It searched `kernel/` for the reflective methods and for
`<-`. And it read public sources on the systems in the survey, through
four research passes whose notes it then read in full.

It ran no code of Kajo. The examples were not compiled. The grammar was
not tried. No cost was measured. The count of fatal sites is a search
for two words in `Sources/KajoVM`, not a reading of each. Where a
sentence says how another system behaves, the survey has its source,
and says where a source could not be checked.
