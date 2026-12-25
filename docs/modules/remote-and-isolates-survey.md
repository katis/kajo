# Remote references and isolates: a survey of other systems

The research beside `docs/modules/remote-and-isolates.md`, the proposal.
For each system: what it does, what Kajo can take, and what does not
fit. References are for ideas, not for copying.

The proposal's part 4 was rewritten twice the day this was written:
first when the owner narrowed isolation to an agent's code confined
inside the running image, then when the owner asked for the Newspeak
direction as the main line. The owner then answered the proposal's
questions (its part 8). The facts here did not change. The "Kajo can
take" lines that speak of the proposal, and section 5, were brought in
line with it.

Every claim about another system has a link to the page it was read on.
The pages were read on 2026-12-24, by four research passes whose notes
this file is written from. Words in quotation marks are the source's
own. Where a page could not be reached or a claim is an inference, the
text says so, and the last section lists those places together. Nothing
here was run.

## 1. Capability RPC

### Cap'n Web (Cloudflare, 2025)

A JavaScript RPC library by the author of Cap'n Proto. Its
[launch post](https://blog.cloudflare.com/capnweb-javascript-rpc-library/)
is of 2025-09-22. It has moved since: the repository's changelog is at
0.13.1, the protocol document left the root of the repository for a
documentation site, and the wire protocol gained streams
([changelog](https://raw.githubusercontent.com/cloudflare/capnweb/main/CHANGELOG.md),
[protocol](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/reference/protocol.mdx)).

**By value and by reference.** Plain data passes by value: strings,
numbers, arrays, plain objects, dates, bytes, errors and a growing list
of web types. An instance of a class that extends `RpcTarget`, and a
function, pass by reference. An instance of any other class is refused,
and so is a cycle: a message is a tree
([values](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/concepts/values.mdx)).
A peer reaches an `RpcTarget`'s methods and getters, never its instance
properties; TypeScript's `private` hides nothing; a setter never fires,
because "the protocol has no message for assignment"
([RpcTarget](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/concepts/rpc-target.mdx)).

**Stubs.** A stub is a JavaScript `Proxy` that seems to have every
method and property and knows nothing of the other side. A wrong name
is an error only when the result is awaited
([stubs](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/concepts/stubs.mdx)).

**Pipelining.** A call answers an `RpcPromise`, which is a promise and
also a stub for its own result. A call on it is sent at once. It can be
an argument of another call, and the receiver puts the answer in before
delivery. The caller's message gets the next number in the caller's
table, so a later message can name it before any answer exists; the
answer is fetched only if the program awaits it
([promises](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/concepts/promises.mdx),
[protocol](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/reference/protocol.mdx)).

**`map` by record and replay.** "Cap'n Web does NOT send arbitrary code
over the wire." The callback runs once on the caller's side against a
placeholder; the calls it makes are recorded and sent, and the other
side replays them for each element. The callback cannot branch on its
input (`if (id)` compiles and is always true), must be synchronous, and
whatever it computes locally is computed once. `filter`, `reduce` and
`sort` are left out on purpose
([map](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/concepts/map.mdx)).
The launch post calls the recording "a domain-specific,
non-Turing-complete language" that "is just the RPC protocol itself".

**Lifetimes.** No distributed garbage collection, for two stated
reasons: a runtime collects only under its own memory pressure, and no
collector traces a cycle across connections. Disposal is explicit and
the caller's duty. A stub in an argument stays the caller's; a stub in
a result becomes the caller's. `dup()` makes a second owner. A lost
connection breaks every stub of it for good, and nothing reconnects by
itself
([disposal](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/concepts/disposal.mdx),
[sessions](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/guides/sessions.mdx)).

**The wire.** JSON; a value JSON lacks is an array with a tag first,
and a real array is wrapped in another. Two tables a side, imports and
exports. Numbers the importer chooses are positive, the exporter's
negative, zero is the main object, and none is reused. A `release`
carries a count, against a race with a new export of the same number.
The messages: `push`, `pull`, `resolve`, `reject`, `release`, `abort`,
and now `stream` and `pipe`. `resolve` and `reject` answer a call and
settle an exported promise alike
([protocol](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/reference/protocol.mdx)).
Its author on merging the two: Cap'n Proto's split was "a complete
mistake on my part", and CapTP had it right before
([comment](https://news.ycombinator.com/item?id=45337147); that the
account is his rests on capnproto.org's footer).

**Transports.** One HTTP request for a batch, a WebSocket, a
`MessagePort`, or one's own: `send`, `receive`, `abort`
([custom transports](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/transports/custom.mdx)).

**Errors.** An error crosses with its class name and message; its stack
is cut by default. An error "propagates to all pipelined calls that
derive from the call that threw"
([values](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/concepts/values.mdx),
[comment](https://news.ycombinator.com/item?id=45337359)).

**Order.** The user documentation promises no order across the wire.
The source aims at E's order: comments say a call is delivered
synchronously "in order to maintain e-order", and one line asks "TODO:
Need embargo handling here?"
([core.ts](https://raw.githubusercontent.com/cloudflare/capnweb/main/src/core.ts),
[rpc.ts](https://raw.githubusercontent.com/cloudflare/capnweb/main/src/rpc.ts)).
That the order is meant and not yet guaranteed in every case is an
inference from those two.

**Types.** The owner's point, in its own words
([types.d.ts](https://raw.githubusercontent.com/cloudflare/capnweb/main/src/types.d.ts)):

```ts
export type RpcPromise<T> =
  T extends Stubable ? Promise<Stub<T>> & Provider<T> & StubBase<T>
  : Promise<Stubify<T> & MaybeDisposable<T>> & Provider<T> & StubBase<T>;
```

`Provider<T>` is a mapped type over `T`'s members: each method and
property comes back as one that answers an `RpcPromise`. So "an `A`,
but also a `Promise<A>`" is an intersection of a promise, a rewritten
copy of `A`'s protocol and the stub's own methods, and it takes
conditional, mapped, intersection and inferred types to say. The types
are erased: "Cap'n Web currently does not provide any runtime type
checking", and a peer can pass a callback where a string was declared
([security](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/guides/security.mdx)).

**Security advice.** Authenticate inside the protocol: `authenticate`
answers a new object, and holding its stub is the permission. Count
work in the application, because "pipelining makes one frame
arbitrarily expensive". Nothing bounds how many references a session
pins (same page).

**Left out on purpose.** Schemas; a third party taking over a reference
(a forwarded stub is relayed through the middle); references that
outlive a connection; reconnection
([comparisons](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/guides/comparisons.mdx),
[stubs](https://raw.githubusercontent.com/cloudflare/capnweb/main/packages/docs/src/content/docs/concepts/stubs.mdx)).

*Kajo can take*: the whole shape. Two tables and predicted numbers;
call and promise as one thing; refusal of what is neither data nor
marked; the count on a release; in-band authentication as an object;
the message set; JSON, which Kajo's host already parses with bounds;
record and replay as a later idea, where a Smalltalk block is the
callback.

*Does not fit*: the proxy. JavaScript's `Proxy` traps everything; a
Smalltalk `doesNotUnderstand:` traps only what Object does not answer,
and Kajo answers `==`, `class`, `isNil` and `notNil` without a send.
The types: Kajo's checker has no mapped or intersection types, and the
proposal argues it need not get them. Explicit disposal as the only
way: Kajo owns its collector and has Ephemerons, so it can add a net,
but Cap'n Web's two reasons hold for Kajo too. The wire form itself is
young and carries JavaScript's values (`undefined`, property paths).
The owner's answer to that: "Kajo's own format". The proposal takes the
message set and the ideas, and designs the wire for Kajo.

### Cap'n Proto RPC

The protocol Cap'n Web simplifies. Its
[schema file](https://raw.githubusercontent.com/capnproto/capnproto/v2/c++/src/capnp/rpc.capnp)
is its specification.

**Levels.** 0: only the first object can be called. 1: references and
pipelining between two parties. 2: references that outlive a connection
(`SturdyRef`). 3: a third party takes a reference over directly. 4:
asking whether two references are the same object (same file,
[overview](https://capnproto.org/rpc.html)). The C++ page still says
level 1 ([C++ RPC](https://capnproto.org/cxxrpc.html)). The repository
is ahead: three-party handoff was merged in June 2025, reverted ten
days later after "mysterious failures in production that might possibly
have been RPC-related", and a pull request to land it again was opened
in November 2026 and is open
([2111](https://api.github.com/repos/capnproto/capnproto/pulls/2111),
[2337](https://api.github.com/repos/capnproto/capnproto/pulls/2337),
[2958](https://api.github.com/repos/capnproto/capnproto/pulls/2958)).
The level 2 messages were "never implemented"; its author says he took
persistent references out of the protocol because restoring one is the
platform's business
([comment](https://news.ycombinator.com/item?id=45334797)).

**Order and the embargo.** "Two calls made on the same reference must
be delivered in the order which they were made." When a promise
resolves to an object in the caller's own vat, a call sent before and
one sent after could travel two paths and pass each other. The later
one is held until a `Disembargo`, sent down the old path, comes back
(schema file).

**Cancelling and releasing.** `Finish` says the caller no longer wants
an answer; the callee may cancel and need not. `Release` carries the
count to take off. When a connection is lost, everything in its four
tables is gone (schema file).

"Time travel" is its name for pipelining: an answer can be used "before
the server even receives the initial request", but only "as part of a
new request sent to the same server"
([overview](https://capnproto.org/rpc.html)).

*Kajo can take*: the levels as a ladder to climb one rung at a time
(the proposal stops at level 1); the embargo as a named problem with a
known answer; `Finish` as cancelling's meaning ("may cancel"); the
honest history of level 3, which says how hard three parties are.

*Does not fit*: schemas and generated code. Kajo is a live image; its
interface is the methods that are there.

### E, and its protocol CapTP

The source of nearly everything above. Read from Mark Miller's thesis
"Robust Composition" (2006,
[PDF](http://www.erights.org/talks/thesis/markm-thesis.pdf), cited below
by section) and the pages of erights.org, which answers over plain HTTP
only.

**Vats and turns.** A vat is "the combination of a stack, a pending
delivery queue, and the heap of objects they operate on" (thesis 14.1).
"There is no concurrent execution within a Vat"
([vat](http://erights.org/elib/concurrency/vat.html)). An eventual
send, `receiver <- message(args)`, queues a delivery; the vat's one
thread takes a delivery and runs it and all the immediate calls it
makes: a turn. An immediate call, written with a dot, "is only allowed
if the reference to the recipient is NEAR. Otherwise, the attempt to
call instead throws"
([message passing](http://erights.org/elib/concurrency/msg-passing.html)).
So in E the syntax says which sends can cross a boundary, and a far
reference refuses the other kind.

**Promises.** An eventual send's result "always starts as a Promise for
the outcome", and messages sent to a promise are queued until it
resolves
([references](http://erights.org/elib/concurrency/refmech.html)).
`when (p) -> { ... } catch ex { ... }` runs a handler in a later turn
and is itself a promise for the handler's value (thesis 18.1). There is
no way to wait.

**Errors.** The vat catches whatever ends a turn and breaks the
promise with it. A send to a broken reference breaks its own promise
with the same problem. The thesis compares this with a non-signalling
NaN: "broken promise contagion does not hinder pipelining" (thesis
16.5).

**Order.** Messages on one reference are delivered in the order sent
"unless and until a partition breaks the reference". A reference
passed as an argument is a fork, so a message on the fork cannot pass
one sent earlier on the original. E gives no causal order "because we
don't know how to enforce it among mutually defensive machines" (thesis
chapter 19).

**No deadlock, and what is left.** "Because computation never blocks,
it cannot deadlock" (thesis 14.2). What is left is a promise whose
answer needs itself: the thesis knows of "only two datalock bugs" among
about 60 programmers (16.3).

**Passing.** An object passes by proxy unless it says otherwise. To
pass by copy "an object must be immutable, selfless ... and transparent"
([object passing](http://erights.org/elib/distrib/obj-passing.html)).

**Authority.** A capability is got in four ways: by initial conditions,
by parenthood, by endowment, by introduction; "only connectivity begets
connectivity" (thesis 9.2). A loader supplies every free name of the
code it loads, so it "can withhold any permission from the new instance
merely by not providing it". Systems break this "by honoring magic
names", and "similar remarks apply to Scheme, Oz, ML, and Smalltalk"
(thesis 10.3). An auditor is handed the syntax tree of an object's
definition and can vouch that it is, for example, deeply frozen
([auditors](http://www.erights.org/elang/kernel/auditors/index.html), a
draft). A membrane wraps every reference that crosses it, in both
directions, and revokes them all together (thesis 9.3).

**What it does not defend.** "Within E's architecture,
object-granularity defensive correctness is impossible ... With respect
to progress, all objects within the same vat are mutually reliant"
(thesis 5.6). The vat is "the minimum unit of persistence, migration,
partial failure, resource control, preemptive termination/deallocation,
and defense from denial of service" (thesis 14.1). Covert channels are
set aside: "we ignore covert and side channels" (thesis 8).

**Collection across vats.** Counts, no cycles: E "will not" collect "an
unreferenced inter-vat loop of objects", in exchange for "separate
uncoordinated local interactions, with no global analysis"
([distributed collection](http://erights.org/elib/distrib/captp/dagc.html)).

*Kajo can take*: the eventual send as syntax, and a reference that
refuses an ordinary send; broken promises that spread; the four ways as
the test of any design ("how did this code get that power?"); the
loader that supplies every free name, which is the proposal's module
made with what it is handed; the vat as the unit of limits, which is
why a heap for each isolate stays the proposal's later option; counts
without cycles.

*Does not fit*: no waiting. E has one thread a vat and must never
block. Kajo has cheap Processes that block, a debugger that stops one,
and a task-groups proposal built on waiting. And E's order rests on
turns, which Kajo lacks: the proposal has to say what "in order" means
when calls run on many workers. Auditors read syntax trees to grant
trust; Kajo's rule is that a compiler is never a trust boundary.

### OCapN and Spritely Goblins

OCapN is the effort to write CapTP down for several languages. It is
"still pre-specification"
([README](https://raw.githubusercontent.com/ocapn/ocapn/main/README.md)),
and every draft opens with a warning that it is "likely to undergo
significant change"; the drafts were last changed in December 2026
([commits](https://api.github.com/repos/ocapn/ocapn/commits?path=draft-specifications)).
Its layers: CapTP over "a reliable, in-order" channel; netlayers that
provide the channel; locators, where a reference that outlives a
connection carries a secret number and "should be considered a
capability"; and Syrup, a canonical binary encoding
([CapTP draft](https://raw.githubusercontent.com/ocapn/ocapn/main/draft-specifications/CapTP%20Specification.md),
[locators](https://raw.githubusercontent.com/ocapn/ocapn/main/draft-specifications/Locators.md),
[Syrup](https://github.com/ocapn/syrup)).
The first object is at export position 0. A reference is handed to a
third party with signed certificates. It says why it collects no
cycles: that "requires special hooks into the garbage collector,
whereas distributed acyclic gc merely requires weakrefs, weakmaps, and
finalizers".

Goblins is its main implementation, in Guile and Racket. `$` is a call
inside one event loop, `<-` an eventual send that answers a promise,
`on` listens to one
([manual](https://files.spritely.institute/docs/guile-goblins/latest/Asynchronous-calls.html)).
What it adds to E: a turn is a transaction. "Unhandled errors result in
a turn being rolled back automatically", and the messages a turn sent
"are only sent if the turn completes successfully"
(["The Heart of Spritely"](https://spritely.institute/static/papers/spritely-core.html),
an early draft). The same heap lets its debugger look at an object as
it was at an earlier event.

*Kajo can take*: position 0 for the first object; a reference that
outlives a connection as a secret, which in Kajo means the host keeps
it; the finding that weak references and finalizers are enough for
counts. The rolled-back turn is an idea to remember: a failed call that
leaves the callee as it was.

*Does not fit*: the protocol is not finished, and three-party handoff
with certificates is far past the proposal's first step.

## 2. Confinement inside one heap

### Newspeak

A descendant of Smalltalk by Gilad Bracha and others, first built on
Squeak at Cadence and released in 2009. Read from "Modules as Objects
in Newspeak" (ECOOP 2010,
[PDF](https://bracha.org/newspeak-modules.pdf)), the specification
(draft 0.106 of May 2026,
[PDF](https://newspeaklanguage.org/spec/newspeak-spec.pdf)), the 2025
tutorial
([PDF](https://newspeaklanguage.org/pubs/newspeak-2025-tutorial.pdf)),
Bracha's blog and the project's repositories.

**No global names.** "1. All names are late bound. 2. There is no
global namespace." Every name is a message send: a slot is its
accessors, a class is an accessor that answers it. A name with no
receiver is looked up in the enclosing classes first, then in the
superclasses of self, and "in no case do we search the inheritance
chains of enclosing objects" (modules paper). The reason for that
order: with the usual one, a superclass that gains a method later
captures a name that used to mean the enclosing class's
([2007 paper](https://bracha.org/dyla-final.pdf)).

**A module is a class.** A top-level class can name nothing outside
itself. It is made with what it needs, by convention a platform:

```
class ShapeLibrary usingPlatform: platform = (
| private List = platform collections List.
  private Point = platform graphics Point. |
)(
  public class Shape = (...)(...)
)
```

Nested classes belong to each instance: `Outer new Inner = Outer new
Inner` is false (specification 2.3). Two instances of one module, given
two platforms, live side by side, because there is no static state. An
app is a class with `packageUsing: manifest`, which takes the
definitions it needs when it is packaged, and `main: platform args:`,
which takes its powers when it starts (tutorial). It is shipped by
serializing the app object, not an image: "deserialization is the
equivalent of linking and loading" (modules paper 2.3).

**The tools keep a namespace anyway.** "Though the Newspeak language
does not have a global scope, the IDE maintains a namespace of top
level classes that it has loaded, known as the root namespace"
([exemplars paper](https://live-workshop-archive.github.io/live-2021/Enhancing-Liveness-with-Exemplars-in-the-Newspeak-IDE/newspeak-exemplars.pdf)).
A workspace finds an unknown name there through `doesNotUnderstand:`
([WorkspaceHolder.ns](https://raw.githubusercontent.com/newspeaklanguage/newspeak/master/WorkspaceHolder.ns)).
That flat namespace "cannot give two classes the same name", and in
November 2026 the project gave each platform one of its own
([design note](https://raw.githubusercontent.com/newspeaklanguage/newspeak/master/PLATFORM_NAMESPACES_DESIGN_2026-11-18.md)).

**Mirrors.** Reflection is not on objects. It is in mirror objects that
the platform hands out, or does not: the runtime without mirrors is a
different top-level class from the one with them
([Runtime.ns](https://raw.githubusercontent.com/newspeaklanguage/primordialsoup/master/newspeak/Runtime.ns)).
In the Primordial Soup kernel `class` is protected, "to make it easier
to separate the authority of an instance from the authority of its
class", and Object has no `perform:` and no `instVarAt:`
([kernel](https://raw.githubusercontent.com/newspeaklanguage/primordialsoup/master/newspeak/KernelForPrimordialSoup.ns)).
An ordinary send reaches only public members, and the default is
protected (specification 5.5 to 5.10, 6.3).

**How far the security got.** Not to a claim. 2010: "the current
Newspeak prototype does not provide any security guarantees" (modules
paper). August 2012: no implementation enforced access control
([report](https://docs.google.com/document/d/1pU_nautpK49pJzwZkJM1NhACcad0Hjq0rjIomLSWQ1Y/edit)).
The later VM checks access in its sends, and its own design note still
names a hole: the compiler marks a method primitive from its source,
"providing an ambient authority"
([design](https://raw.githubusercontent.com/newspeaklanguage/primordialsoup/master/docs/design.md)).
The 2025 tutorial repeats the 2010 sentence.

**Actors and eventual sends.** `receiver <-: message` is in the
specification and implemented. It answers a promise; sends to a promise
queue; the order is E's; there is no construct to wait with
(specification 3.7, 5.6). An actor is made from a top-level class,
because only a deeply immutable value may cross. In the Primordial
Soup VM the actors shared "one shared heap", and isolation held
"because the library only ever eventual-sends"; the 2026 design for the
new VM gives each actor a heap of its own so that isolation holds "by
construction, not by library discipline"
([design note](https://raw.githubusercontent.com/newspeaklanguage/newspeak/master/EURASIA_ACTORS_DESIGN_2026-11-17.md)).

**Types.** Optional and pluggable by design. The specification still
says "no typechecker has been implemented. Newspeak is significantly
more dynamic, and harder to typecheck, than Smalltalk". The repository
has one, begun in 2016 and worked on again since April 2026. Its header
says what the lack of globals costs it: "Newspeak has no global
namespace, but a nominal typechecker needs one"
([NewspeakTypechecker.ns](https://raw.githubusercontent.com/newspeaklanguage/newspeak/master/NewspeakTypechecker.ns)).
No writing on typing eventual sends was found.

**Live development.** A change to a nested class goes in as one atomic
install: every class that is an application of a changed mixin, and
its subclasses, are made again and swapped with a one-way become
([atomic install](https://gbracha.blogspot.com/2009/10/atomic-install.html)).
What is reported as hard: no class-side state at all, so a singleton
needs a place in the platform
([post](https://gbracha.blogspot.com/2008/12/living-without-global-namespaces.html));
seeing a live value needs an instance, and an instance needs arguments
(exemplars paper); "many identical classes" from nesting (modules paper
4.3). From outside: Wyvern's authors name "the overhead of ubiquitous
module parameterization"
([ECOOP 2017](https://drops.dagstuhl.de/storage/00lipics/lipics-vol074-ecoop2017/LIPIcs.ECOOP.2017.20/LIPIcs.ECOOP.2017.20.pdf)),
and Grace's authors turned the design down because it "requires
boilerplate code to be repeated in every client"
([report](https://ecs.wgtn.ac.nz/foswiki/pub/Main/TechnicalReportSeries/ECSTR13-02.pdf)).

**Calling C.** A foreign call is a message to an object, an alien, and
"unless code has access to an alien, it cannot call foreign code"
(modules paper 4.7).

**Hosts.** Squeak, then compilers to JavaScript and to Dart, then
Primordial Soup (a VM in C++, also compiled to WebAssembly), retired in
December 2026 for two new VMs
([plan](https://raw.githubusercontent.com/newspeaklanguage/newspeak/master/PSOUP_RETIREMENT_PLAN_2026-12-11.md)).
Bracha in 2010: "Newspeak would still be a niche language"
([post](https://gbracha.blogspot.com/2010/07/converting-smalltalk-to-newspeak.html)).

*Kajo can take*: most of it, and the proposal's third version does:
code as a module that names only what it is handed; power as an object
that is handed over, most of all for calling C; reflection through
mirrors; methods public or not, checked at the send; the eventual
send's spelling. Part 5 of the proposal takes these piece by piece.

*Does not fit, or costs much*: Newspeak ships a serialized app, Kajo an
image with its Processes. Kajo's release image and its ahead-of-time
native code rest on a fixed set of classes; a module made at run time
makes classes. Kajo's type checker is nominal, and names that are
message sends are the very thing Newspeak's checker says it cannot
work from; the proposal fixes a module's names when the module is made
for that reason, and leaves out nesting and mixins. And twenty years
on, Newspeak's own project gives each actor a heap for isolation and
still does not claim security inside one.

### Hardened JavaScript (SES)

`lockdown()` freezes every built-in object. A `Compartment` has "its
own global object and global lexical scope", shares the frozen
built-ins, and "by default ... receive[s] no ambient authority"
([README](https://raw.githubusercontent.com/endojs/endo/master/packages/ses/README.md)).
The same page says what a guest still can do: "execute for an
indefinite amount of time" and "allocate arbitrary amounts of memory".
Its limits page is plain: every compartment shares "a single thread of
execution and a single heap"; "a compartment cannot protect
availability"; running out of memory can strike inside an unrelated
object and leave it half changed, "an integrity compromise ... on top
of the availability compromise". The remedy it names each time is "a
separate worker or process"
([limits](https://raw.githubusercontent.com/endojs/endo/master/docs/lockdown.md)).

Agoric, which runs untrusted contracts on it, does exactly that: each
vat runs in a worker on another engine (XS), work is counted in the
engine, and "any vat which exceeds its limit is terminated"
([metering](https://raw.githubusercontent.com/Agoric/agoric-sdk/master/packages/SwingSet/docs/metering.md)).

Its eventual send is `E(target).method(args)`, a promise; a proposal
for syntax, `target~.method(args)`, has stood at the first stage of the
JavaScript committee since 2019
([wavy dot](https://raw.githubusercontent.com/tc39/proposal-wavy-dot/master/README.md)).
Its types are mapped types over the target's methods, as Cap'n Web's
are
([E.js](https://raw.githubusercontent.com/endojs/endo/master/packages/eventual-send/src/E.js)).

*Kajo can take*: the compartment in kind: code with names of its own
that is given what it may use, which is the proposal's module. And the
honest split.
Confinement in one heap gives integrity; limits and ending need a unit
with its own heap. Kajo's read-only bit is `harden` for one object.

*Does not fit*: freezing the whole kernel so that it can be shared with
an enemy. Kajo's kernel has class-side state and reflective methods on
Object; the audit is Joe-E's, below.

### Joe-E

A subset of Java that a verifier accepts: no mutable static state, the
library allowed method by method ("taming"), reflection restricted, no
`finally` and no catching of errors
([paper, NDSS 2010](https://people.eecs.berkeley.edu/~daw/papers/joe-e-ndss10.pdf)).
On taming: "a time-consuming and difficult task, and a place where a
mistake could violate soundness"; a review of E's own list found that
it "inadvertently allowed" unsafe methods; they call it "a substantial
weakness in our approach". On limits: "our approach is to place no
limits on the purely computational power of untrusted code". The ban on
`finally` is there because running out of memory can strike an object
"in a temporarily inconsistent state", and code that runs on after it
could use that.

*Kajo can take*: a warning that lands on the proposal itself. Sorting
the kernel's methods into public and not is a taming list, kept right
for ever. One difference is worth having: Joe-E's list is applied
before a program runs, and Kajo's would be checked at the send, so a
method nobody has judged is an error and not a hole.

*Kajo also takes*, by the owner's later answer: "no mutable static
state" as a rule for all code. The kernel's class-side state goes
early (the proposal's stage 1b).

*Does not fit*: a verifier over source as the place where trust lies.

## 3. A heap for each

Contrasts: systems that isolate by sharing nothing.

### Erlang

Each process has its own stack and heap and its own collector; a
message is copied, except binaries over 64 bytes, which are shared and
counted
([collection](https://www.erlang.org/doc/apps/erts/garbagecollection.html),
[processes](https://www.erlang.org/doc/system/eff_guide_processes.html)).
A new process costs 327 words. A process is switched out after 4000
reductions, about one a call, whatever it is doing. `max_heap_size`
is checked at a collection and by default kills the process with a
signal it cannot trap
([erlang module](https://www.erlang.org/doc/apps/erts/erlang.html)).
An exit signal with the reason `kill` cannot be trapped either
([reference](https://www.erlang.org/doc/system/ref_man_processes.html)).

*Kajo can take*: the reason it works. Nothing outside points into a
private heap, so killing is safe, the memory comes back at once, and
the heap's size is a true meter of one process. Kajo's safepoints at
every send and backward jump already give what reductions give.

*Does not fit*: a heap for every Process. Kajo's Processes share a heap
on purpose, and its three concurrent collectors are built on that. An
isolate is a far coarser thing than an Erlang process.

### Dart isolates

Each isolate has its own memory and one thread, and isolates talk only
by messages ([concurrency](https://dart.dev/language/concurrency)).
Flutter runs everything on the main isolate, where a frame is due 60
times a second, and a long computation there is the one hard reason to
start another
([Flutter](https://docs.flutter.dev/perf/isolates)). Since Dart 2.15
the isolates of a group share one heap underneath: a new one starts
over 100 times faster and takes 10 to 100 times less memory, and
mutable objects are still never shared
([2.15](https://dart.dev/blog/announcing-dart-2-15)). `Isolate.kill` is
a request with no bound on when it happens
([kill](https://api.dart.dev/stable/dart-isolate/Isolate/kill.html)).
No memory limit for one isolate was found.

*Kajo can take*: the warning in 2.15. Dart began with a heap each, paid
for it in start time and memory, and moved to a shared heap with the
rule kept by the VM. If a second VM is ever wanted for Kajo and proves
too heavy, this is the known way out, and it costs the limit.

*Does not fit*: Kajo answered Flutter's question another way. Its
workers share a heap and its main thread runs Smalltalk only in turns.

### V8 isolates, as Cloudflare runs them

A V8 isolate is an engine instance with state of its own; objects never
cross, and the embedder can stop running code (`TerminateExecution`)
and is called near the heap's limit
([Isolate](https://v8.github.io/api/head/classv8_1_1Isolate.html)).
Cloudflare runs hundreds or thousands in one process and gives each 128
MB ([how Workers works](https://developers.cloudflare.com/workers/reference/how-workers-works/),
[limits](https://developers.cloudflare.com/workers/platform/limits/)).
It does not trust the isolate alone: around it are a process sandbox
with an empty file system, no native code, a clock that stands still
while code runs, no threads, and V8 patches within a day
([security model](https://developers.cloudflare.com/workers/reference/security-model/)).

*Kajo can take*: this is the proposal's later option, on a larger
scale: an engine instance in the same process, a limit, a stop, and
messages. And
its lesson for hostile code: the isolate is one layer, and a process
around it is the next.

*Does not fit*: thousands of them. Kajo's case is a handful in an app.

### The WebAssembly component model

Components share nothing: they meet only through typed imports and
exports, and a value is copied into the receiver's memory. A resource
is a handle, a number in a table that each component instance owns;
`own` is the one owner and `borrow` is a loan that must be given back
before the call returns. A world is the list of everything a component
imports and exports
([explainer](https://github.com/WebAssembly/component-model/blob/main/design/mvp/Explainer.md),
[canonical ABI](https://raw.githubusercontent.com/WebAssembly/component-model/refs/heads/main/design/mvp/CanonicalABI.md),
[WIT](https://component-model.bytecodealliance.org/design/wit.html)).
WASI 0.3.0, of June 2026, made `async`, streams and futures part of the
ABI ([announcement](https://bytecodealliance.org/articles/WASI-0.3));
promise pipelining is still listed as open
([concurrency](https://github.com/WebAssembly/component-model/blob/main/design/mvp/Concurrency.md)).

*Kajo can take*: `borrow`. A reference lent for one call and gone at
its end is Cap'n Web's rule for an argument, stated as a type. And the
world: one place that says all a guest can reach.

*Does not fit*: a fixed interface written before the program. Kajo's is
live.

### Pony, Ruby's Ractor, Lua

Three smaller points. Pony decides at compile time what may be shared
between actors, by a capability on every reference
([tutorial](https://www.ponylang.io/learn/tutorial/reference-capabilities/reference-capabilities/)):
a type system far past Kajo's "stay small". Ractor decides at run time:
an object is copied or moved unless it is frozen all the way down
([Ractor](https://docs.ruby-lang.org/en/master/language/ractor_md.html)):
Kajo's read-only bit could carry the same rule one day, for sharing
constant data between isolates. Lua gives every state its own allocator
function, which may say no, and a hook every N instructions
([manual](https://www.lua.org/manual/5.4/manual.html)): the smallest
complete answer to "limit one guest's memory and time", and it is a
heap each.

## 4. The Smalltalk world

### Seamless and TelePharo (Pharo)

A remote object is a local proxy that passes every message on
([README](https://github.com/pharo-ide/Seamless)). The proxy is not
built on `doesNotUnderstand:`: it is a Ghost object, which traps
through a class with no method dictionary. The Ghost paper lists why
the older way fails: a proxy answers what it inherits, inlined messages
such as `ifTrue:` are never sent, and a class with no superclass only
narrows the hole. Ghost itself still cannot trap `==`
([Ghost](https://ar5iv.labs.arxiv.org/html/1310.7774)).

How an object crosses is chosen for each class: by reference unless
said otherwise, numbers by value, and a network can override it, for
example "by reference, with these properties cached". A class crosses
as its name and is looked up on arrival. Calls return their result to
the sender; no promise type was found, so a send seems to block its
Process (an inference). A remote exception arrives as an Error that
holds the print string of the original
([SeamlessRemoteException](https://raw.githubusercontent.com/pharo-ide/Seamless/master/Seamless/SeamlessRemoteException.class.st)).
The README says there is no distributed collection (what went by
reference lives until the network is destroyed) and no security.

TelePharo puts a browser, a debugger and an inspector over it: an error
on the server opens a debugger in the client on the remote stack
([README](https://github.com/pharo-ide/TelePharo)).

*Kajo can take*: a class sent as its name; properties cached with a
reference, as a later saving; a remote debugger as the proof that the
approach carries real tools. Kajo has that last one already, through
the development protocol.

*Does not fit*: by reference as the default, with no collection and no
security. It suits one developer and two images, which is what it is
for.

### rST (Squeak)

Remote Smalltalk, 2002. Its stated aim is transparency. An object
chooses, by `remoteType`, to travel as a copy or as a reference; the
default is a reference, except for Booleans, Strings, Characters,
Numbers and nil. Its to-do list has two telling items: get around
`class` so that the inspector behaves, and a garbage collector
([wiki](https://wiki.squeak.org/squeak/2288)).

*Kajo can take*: the list of what is a copy by default. *Does not
fit*: transparency as the aim.

### Distributed Smalltalk and Opentalk

Bennett's Distributed Smalltalk (1987) could not be read; two later
sources describe it. Sends block; a remote object is a proxy, one for
each host and remote object; a table tracks local objects that are
referenced from outside; the proxies redefine `doesNotUnderstand:`; and
an object can move only to where its class is
([1994 paper](https://www.srdc.com.tr/share/publications/1994/distsmalltalk.pdf),
[patent background](https://patents.google.com/patent/US5481721A/en)).
Cincom's Opentalk, by a report of a 2004 talk: an object's pass mode is
set by `passMode` or for one call (`asPassedByReference`,
`asPassedByValue`); the speaker's rule of thumb was that by value costs
at once and by reference costs at every later message; each incoming
request gets a forked process
([report](https://archive.esug.org/ReportsFromNiallRoss/CSUGFrankfurtReport.pdf)).

*Kajo can take*: a Process for each incoming request, which Kajo's
protocol also does; the rule of thumb. *Does not fit*: CORBA's
machinery around HP's version.

### Spoon

Craig Latta's system of small images that talk. A remote object is an
instance of one class, `Other`, and the VM itself turns a send to one
into a remote message during lookup, so that every message is passed
on, also those the VM usually answers itself
([vm-dev](https://lists.squeakfoundation.org/pipermail/vm-dev/2011-May/008305.html),
[spoon list](https://lists.squeakfoundation.org/pipermail/spoon/2003-March/000005.html)).
Sends nest across machines and one process's contexts can span two, and
with that the ordinary debugger worked on a remote image unchanged
([2005](https://lists.squeakfoundation.org/pipermail/squeak-dev/2005-April/090906.html)).
Imprinting moves compiled methods from one image to another as they
run, so a target needs no compiler
([imprinting](https://lists.squeakfoundation.org/pipermail/spoon/2004-October/000061.html)).

*Kajo can take*: the alternative the proposal weighs and turns down
for now, a remote reference that the VM knows. It is the only way to a
proxy that is truly complete. And imprinting, as an idea for an isolate
image that starts nearly empty and is given methods.

*Does not fit*: complete transparency is what the proposal argues
against; and methods that move between images by themselves are a
trust question Spoon did not have to answer.

### Islands and Squeak-E

The two attempts to make Squeak capability-safe, and the most direct
evidence for part 4 of the proposal.

**Islands** (Lex Spoon, 2000) wanted a sandbox for code from the
Internet. Its list of holes and fixes
([paper](https://wiki.squeak.org/squeak/uploads/2074/sandbox.html)):
`instVarAt:` and its kin move off Object into an inspector object that
is handed out; `become:` is left out; literals become immutable;
globals, pool variables and class variables become bindings of the
current "island", one for each process, and the compiler turns a
reference to one into a send; the compiler refuses primitives and
`thisContext` outside a list of trusted methods; blocks hide their
method; classes are reached through restricted proxies. CPU and memory
were not addressed. He said later that the capabilities were the easy
part and the libraries the hard part, that he ran out of time after one
morph ran in the sandbox, and that he would now use separate static
namespaces and compile shared code again
([2003](https://lists.squeakfoundation.org/pipermail/squeak-dev/2003-January/051550.html),
[2006](https://lists.squeakfoundation.org/pipermail/squeak-dev/2006-October/110092.html)).

**Squeak-E** (2003): Mark Miller proposed a second language on the same
object memory, not a repair of Squeak
([proposal](https://lists.squeakfoundation.org/pipermail/squeak-dev/2003-January/051538.html)).
What was built is SqueakElib. Its eventual send is not syntax:
`anObject eventual foo` answers a promise. Its author reported that
tools mishandle far references and promises because they do not answer
the base protocol, that primitives cannot take a promise as an
argument, and that he sometimes had to block, so E's freedom from
deadlock did not carry over
([2006](https://lists.squeakfoundation.org/pipermail/squeak-dev/2006-October/110061.html),
[2007](https://lists.squeakfoundation.org/pipermail/squeak-dev/2007-October/121866.html)).
Miller's verdict in 2006: adding capabilities to Squeak afterwards
proved hard, because the work is taking the other parts out
([post](https://lists.squeakfoundation.org/pipermail/squeak-dev/2006-October/110110.html)).

*Kajo can take*: Islands' list is the list of Kajo's own holes, nearly
item for item; part 4's table is that list read from Kajo's kernel.
Its inspector object is the mirror idea in Smalltalk. Its lesson on
where to close a hole: Islands closed them in the compiler and left
every library method callable unless it was removed, and the libraries
are where it stopped. From SqueakElib: what goes wrong when promises
look like ordinary objects to the tools.

*Does not fit*: the retrofit as it was done there. The proposal moves
the reflective methods off objects, holds the rules in the VM and not
in the compiler, and in its fourth stage makes a method callable from
outside only if it says public. It is a retrofit all the same, and
Miller's verdict is the warning that stands over it: Islands is what
the proposal's third stage would be without the fourth.

### Croquet

Croquet replicates computation. An island is a set of objects with a
copy on every participant's machine. Objects inside send to each other
directly; nothing outside sends in directly. The crossing is a
`TFarRef` and an explicit `future` message. Every copy must compute the
same thing from the same messages, so an island reads no clock but its
own queue. This is from a 2009 thesis and its developers' posts, not
from a primary paper
([thesis](https://theses.liacs.nl/pdf/2009-06SjaakWolff.pdf)). Andreas
Raab wrote that far references that look like near ones were a bug he
fixed: in Croquet the programmer sends explicit future messages, and a
`TFarRef` is a plain subclass of Object, so that printing, inspecting
and debugging it work
([post](https://lists.squeakfoundation.org/pipermail/squeak-dev/2006-October/110054.html)).

*Kajo can take*: Raab's conclusion, from inside a Smalltalk: a far
reference is an ordinary object and the far send is explicit. The
proposal's `Remote` is this.

*Does not fit*: replication and determinism. Kajo's isolates are for
confinement.

### GemStone/S

"Remote" means something else here: many sessions over one repository
of objects, with transactions. Each session sees a consistent view; a
commit fails on a write-write conflict
([transactions](https://docs.gemtalksystems.com/GemStone64/3.7.x/GS64-ProgGuide-3.7/9-Transactions.htm)).
A client Smalltalk holds forwarders (the message runs on the server),
replicates (local copies, written back at a commit) and stubs (a
replicate fetched at the first message), and fault levels bound how
deep a graph is copied
([GemBuilder](https://downloads.gemtalksystems.com/docs/GBS/8.x/GBS-VW-UsersGuide-8.4/3-Sharing.htm)).
Permission is a 16-bit policy number in every object's header, checked
at each read and write
([policies](https://docs.gemtalksystems.com/GemStone64/3.7.x/GS64-ProgGuide-3.7/10-ObjSecurityPolicy.htm)):
access by who you are, not by what you hold.

*Kajo can take*: little for this proposal. It belongs to the owner's
other idea, the object database. Fault levels are a reminder that "by
copy" needs a depth.

## 5. Taken together

| | Remote send is | Result | Wait | By reference | Limits on a guest |
|---|---|---|---|---|---|
| Cap'n Web | an ordinary call on a proxy | a promise that is also a stub | `await` | a marked class, a function | none of its own |
| Cap'n Proto | a generated method | a promise, pipelined | by the library | an interface | none of its own |
| E | syntax, `<-` | a promise | never | the default | the vat; none inside it |
| Newspeak | syntax, `<-:` | a promise | never | all but deep values | a heap for each actor, in the 2026 design |
| Goblins | `<-` | a promise | never | actors | the vat; a failed turn is undone |
| Hardened JavaScript | `E(x).m()` | a promise | `await` | marked objects | none; "a separate worker or process" |
| Seamless, rST | an ordinary send to a proxy | the value | blocks | the default | none |
| Spoon | an ordinary send, in the VM | the value | blocks | the default | none |
| Croquet | an explicit `future` | a promise | no | by `TFarRef` | the island |
| Erlang, Dart, V8, Lua | a message or a host call | a message | as the program likes | nothing | a heap each |

Four things stand out.

Every system that makes the remote send look like a local one reports
the same trouble (`class`, identity, inlined messages, the tools), in
1987, 2002, 2006 and 2016. Every system that began from security made
the send explicit.

Every design that confines code inside one heap says in its own
documents that it cannot limit memory or time there, and points at a
coarser unit: the vat, the worker, the process. Newspeak's newest VM
does the same.

Both attempts to make an existing Smalltalk capability-safe stopped at
the libraries.

The proposal as rewritten confines code inside one heap all the same,
because the owner's goal is authority and not limits, and it takes the
Newspeak direction to do it. The evidence then reads so. It can be
done for integrity: E, Hardened JavaScript and Joe-E each do it. It
has not been finished as a retrofit of a Smalltalk, and Newspeak, which
was designed for it from the start, does not claim it yet. And it gives
no limit on memory or time, which the proposal says in one place.

Nobody was found who types a pipelined promise without mapped types,
except by making the eventual send its own syntax, and nobody was found
who wrote about typing it then. The proposal's rule is new work.

## 6. Two facts from outside

The proposal leans on two more public pages.

Swift's actors let another call in while one waits: "Actor-isolated
functions are reentrant." The price is stated: "actor-isolated state
can change across an `await`". And the reason: "non-entrancy can result
in deadlock if a task involves calling back into the actor"
([SE-0306](https://github.com/swiftlang/swift-evolution/blob/main/proposals/0306-actors.md)).
The proposal's starting position for the order of calls is the other
choice, and this is its known cost.

Apple's review guideline 2.5.2 says apps may not "download, install,
or execute code which introduces or changes features or functionality
of the app", with an exception "in limited circumstances" for
educational apps that let students test code
([guidelines](https://developer.apple.com/app-store/review/guidelines/)).
Whether an AI agent's code run in an interpreter inside an app falls
under it is not a technical question.

## 7. Not verified

- Bennett's 1987 paper, Papoulias's first Seamless and HP's Distributed
  Smalltalk were not read; what is said of them is from later sources
  named above. Cincom's Opentalk is from one user-group report.
- Croquet's islands are from a 2009 thesis and list posts. The 2003
  Croquet paper, as far as its text could be decoded, does not use the
  word.
- Five PDFs were turned into text by a local tool, not read as pages:
  the 2003 Croquet paper, the 2009 thesis, the Mercury paper, the 2004
  user-group report and the 1994 paper. A quoted word from them may be
  off.
- Mailing-list posts are given in this file's own words, not the
  posters'.
- That Seamless, Spoon and Bennett's sends block the sender is inferred
  from the absence of a promise.
- That Cap'n Web means to keep E's order is inferred from comments in
  its source. Its documentation does not promise it.
- Which released version of Cap'n Proto, if any, has three-party
  handoff.
- Whether Newspeak on Squeak ever enforced access control. Reports by
  Newspeak's outside users were not found; the criticism cited is from
  the authors of two other languages.
- E's wiki did not answer; nothing here rests on it. The review that
  found the holes in E's taming list was not read, only Joe-E's account
  of it.
- No memory limit for a single Dart isolate was found; that is not a
  finding that none exists.
- The systems that are still changing were read on 2026-12-24: Cap'n
  Web at 0.13.1, the OCapN drafts as of December 2026, Newspeak's
  repository in the month it retired one VM for two others. Their
  descriptions here will age.
