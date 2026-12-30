# The arrow: an eventual send in both compilers

## Status

Brief, 2026-12-29, by the main session. Item 1 of `docs/OPEN.md`, "Next,
in order": the first of the wire's steps for remote messages
(`docs/modules/remote-and-isolates.md`, part 2 and step R1b). The owner's
answers behind it: the eventual send is syntax, `<-` (answer 9, 2026-12-24);
the call's 20 microseconds is no condition for the wire (2026-12-29).
Parts 1 to 3 built 2026-12-30 ("As built" at the end); not yet reviewed.

A feature outside the core by `docs/PROCESS.md`'s table: the two
compilers, the type checker and the colourer. Nothing in `Sources/KajoVM/`
changes, and no bytecode is added.

## What it is

`receiver <- message` is an eventual send: it answers a promise at once,
and the message goes to another image, or to what a promise becomes. This
module makes the two compilers read it and compile it. It does not make
anything that takes such a send: no `Remote`, no connection, nothing new
on `Promise` or `Object`. Until the next step an eventual send to any
object ends in `doesNotUnderstand:` of the selector below, and the tests
use a class of their own that records what it was sent.

How `<-` is parsed was decided on paper (step R1b in the file above: the
scanner, the grammar, one token of lookahead, the errors, the tree). That
text is the specification of parts 1 and 2 here. What this brief adds to
it is below, each line the main session's decision and the owner's to
overturn.

## Decided here

 1. **What a compiler emits.** `r <- foo: a bar: b` compiles as the
    ordinary send `r eventualSend: #foo:bar: withArguments: {a. b}`:
    the receiver, the selector as a literal Symbol, a new Array of the
    arguments in order, one send. R1b said "one selector with the
    message as its argument"; two arguments in place of a `Message`
    because then no compiler has to find the class `Message` (a class
    variable of that name would shadow it), the method keeps the
    selector as a literal of its own, so a search for senders finds an
    eventual send as it finds an ordinary one, and there is one send to
    mark in the source map, not two.
 2. **Order of evaluation** is an ordinary send's: the receiver once,
    then the arguments left to right, each once.
 3. **Never inlined, never a special send.** `x <- ifTrue: [...]`,
    `x <- whileTrue`, `x <- + 1`, `x <- size`, `x <- at: 1` all compile
    to the send above. The blocks are real blocks.
 4. **`super <- foo` is an error** in both compilers ("an eventual send
    to super").
 5. **A cascade's part carries its own flag.** `r <- foo; <- bar; baz`
    is two eventual sends and an ordinary one to the same receiver.
 6. **`x <--1` is the error of `x <- -1`.** The scanner's rule for a
    `-` before a digit ends the run after `<-`, so this is the arrow
    and a negative literal, not the operator `<--`. `x <-- y` stays a
    send of `<--`.
 7. **An arrow left over in a keyword argument is the arrow's error**,
    not "expected a period": `a foo: b <- 5`, `a foo: b <- bar: c`.
 8. **The checker does not type the send yet.** It checks the receiver
    and the arguments as expressions, never reads an eventual send as
    control flow (no narrowing after `x <- ifNil: [...]`, no loop), and
    gives the send the type it gives an expression it knows nothing of.
    The one rule of part 3 (`Promise[R]`, `Remote`) needs `Promise` as
    a generic class and `Remote` to exist: a later step.
 9. **The colourer** gives the arrow the style of a binary selector.

## The rule, written before any number

 1. **Both compilers, one behaviour.** Every case below compiles to the
    same method in the Swift compiler and in the kernel's, or is
    refused by both with the same message at the same position. The
    corpus alone does not show that: it passes when both wrongly
    accept. So each refusal is also pinned by a test that names the
    message (the form `bothParsersReadTheTableAlike` has).
 2. **No method without an arrow compiles differently.** Every method
    of the image compiles to the bytes it had
    (`testEveryMethodCompilesAsTheBootstrapDid`, and the kernel's
    golden results but for the classes this module edits). A changed
    golden result of any other class is a stop.
 3. **The parser's stack does not grow.** `StackDepthTests` passes with
    its numbers unchanged; the arrow's lookahead saves the scanner as
    `typeFollows` does, outside the recursive functions' frames if that
    is what it takes.
 4. **A test fails without each rule of "Decided here"**: shown once,
    by breaking the rule in the working tree, and the failing output
    kept in scratch. No test switch is added to a compiler for it.
 5. **An expected result that moves is said first**: a golden checksum,
    a size ceiling, a count the corpus test asserts.

## Starting positions

Read by a search agent for this brief, not by a build. Part 1 checks each
before it builds on it, and says which did not hold.

 - The Swift scanner makes a binary run one token in
   `Sources/KajoCompiler/Syntax.swift` (`Scanner.next`, the run and its
   `-`-before-digit rule; exactly `|` is its own kind there already).
   The kernel's is `kernel/Compiler/Scanner.class.st`, the same rules.
 - Three places take a binary token and would lose the arrow if it
   became a new kind with no case there: a literal array's body
   (`#(<- 1)` must stay a Symbol), a method's pattern (defining `<-`
   must be refused, with a message that says why), and the binary
   loop.
 - A keyword message's arguments are parsed as primary, unary and
   binary, not through the function that parses a whole message.
 - A send is `SendNode` in Swift (`receiver`, `selector`, `arguments`,
   `inlined`, `hidden`, `isSuper`) and `MessageNode` in the kernel. A
   cascade's parts are not send nodes: a tuple in Swift, an Array read
   by index in the kernel (`{selector. arguments. line. start. end}`).
 - Inlining is decided in one function in each compiler
   (`Compiler.inlinable`, `Compiler>>inlinable:`), and a special send
   in one (`send(_:_:_:_:)` with `specialOpcodes`,
   `send:arguments:on:`). Both compilers already build a send that the
   source does not have: `foreignForm`.
 - The only walker of the tree outside the compilers is the type
   checker, `types/Checker/MethodTypeCheck.class.st`, which follows
   `ifTrue:`, `ifNil:` and `whileTrue:` by selector on its own
   (`message:in:`, `nilTestIn:in:`, `loop:in:`, `narrowAfter:in:`,
   `conditionNarrowing:in:`, `cascade:in:`).
 - Method bodies are kept as text. Nothing prints a method from its
   tree, so Tonel needs nothing. `Scanner` is used directly by
   `tools/Client/SourceColorer.class.st`,
   `tools/Models/BrowserModel.class.st` and
   `kernel/System/TonelWriter.class.st`.
 - The corpus is `Tests/KajoCompilerTests/Fixtures/compiler-corpus/
   corpus.txt`, 243 method sources separated by a line holding the
   byte 0x1E, compared by `bothCompilersAgreeOnTheCorpus`. `<-` occurs
   in no `.st` file, in no corpus entry and in no Smalltalk text of a
   Swift test.
 - `CompiledMethod>>sourceRangeAt:` answers the last marked send at or
   before a pc: the one send of an eventual send is marked with the
   range of the whole `r <- foo: a`.
 - The syntax fuzzers have seeds in
   `Tests/KajoVMTests/Fixtures/fuzz/syntax/` and no grammar of their
   own.

## Parts

 1. **The positions and the cases.** The starting positions checked.
    Then the cases as tests that fail today, before a compiler is
    touched: R1b's list (the arrow before a unary, a binary and a
    keyword message; `session <- profile <- name`; `a + b <- size`;
    `a + b <- at: c`; `x <- + y`; in a cascade; in a keyword argument;
    `x <-1` stays `x < -1`; `x <-- y`; `#<-`; `#(<- 1)`; each error of
    its item 4) and this brief's ("Decided here" 3 to 7). An entry of
    the corpus for each, and for each refusal its pinned message.
 2. **The scanner, the grammar and the tree**, in both compilers, by
    R1b's items 1 to 5.
 3. **The code.** Both compilers emit "Decided here" 1 to 3. A test
    class with `eventualSend:withArguments:` records the receiver, the
    selector and the arguments; the programs of part 1 run against it
    interpreted and under the JIT, compiled by each compiler (the
    bootstrap's and the kernel's in the image), and answer what that
    method answers. A program that sends to a plain object ends in
    `doesNotUnderstand:` naming `eventualSend:withArguments:`.
 4. **The checker and the colourer**: "Decided here" 8 and 9, each
    with its test.
 5. **Texts.** The rules at the top of `Compiler.swift` and the
    `Scanner` class comment name the arrow. A row in
    `docs/INVARIANTS.md` beside IMG-11: an eventual send is one
    ordinary send of `eventualSend:withArguments:`, never inlined and
    never special, alike in both compilers, with its tests. A seed with
    arrows among the syntax fuzzers' seeds. "As built" in this file.

## What is not asked

 - Anything that takes an eventual send: `Remote`, a connection, the
   wire, `Promise>>eventualSend:withArguments:` (pipelining), a method
   on `Object`. The next step.
 - The type rule for `<-`.
 - A warning for `x <- y` written by habit for an assignment. It
   compiles, as an eventual send of `y` to `x`; R1b names the trap and
   leaves it.
 - Any change to the VM, the bytecodes, the image format or Tonel.

## Checks

The builder's own tests, then the review (step 4a), then the fast gate
`just check` with what the diff owes. The kernel-comparing fuzzer is not
in a gate: `scripts/fuzz.sh syntax-kernel` is run by hand for the time
the fuzz gate gives a target, and the hand-back says how long and what
it found. `linux` is the main session's.

## Open questions

None for the owner before the build. To overturn afterwards if any reads
wrong: "Decided here" 1 (two arguments and no `Message`), 4 (`super`),
8 (no type yet).

## As measured (part 1, 2026-12-30, on 01bd4d37)

Every starting position held; the lines are the starting commit's.

| Position | Held | Where |
|---|---|---|
| The scanners' binary run, the `-` before a digit | yes | `Syntax.swift` 209 to 219; `Scanner.class.st`, `next`, the last `ifTrue:` |
| Three places lose an arrow of its own kind | yes | `parseLiteralArrayBody` (1108; the kernel's 191), `parsePattern` (590; 453), `parseBinaryMessages` (923; 77). The other readers of a binary token ask for `<`, `>`, `,`, `-` or `||` by name |
| A keyword's arguments are primary, unary, binary | yes | `parseMessages`, 891; 233 |
| The send nodes and a cascade's parts | yes | `SendNode` 356, `CascadeNode` 388; `MessageNode`, `parseCascade:` 129 and 137 |
| One function decides inlining, one a special send | yes | `inlinable` 283, `send` 626; `inlinable:` 211, `send:arguments:on:` 751. The kernel's code generation asks the node's flag (`chainOfAnalysed:`), which `inlinable:` set |
| `foreignForm` builds a send the source lacks | yes | 1018; 387 |
| The checker is the only other walker | yes | `MethodTypeCheck`; `assigned:into:` and `rangeOf:` walk too, by class, and need nothing |
| Nothing prints a tree; who uses `Scanner` | yes | `TonelWriter` also through `Scanner class>>patternEndIn:`, which is the Parser's pattern |
| 243 entries, no `<-` anywhere | yes | 242 separators; no `.st` file of `kernel/`, `tools/`, `types/`, `apps/` |
| `sourceRangeAt:` | yes | `CompiledMethod.class.st` 172 |
| The fuzzers' seeds | yes | method sources and class files, read whole |

"A search for senders finds an eventual send" ("Decided here" 1) is so in
`DevSession>>methodSenders:`, which looks for the selector among the
literals: `x <- + 1` is found, where the special send `x + 1` is not.

**The cases today** (`~/kajo-scratch/eventual-send/part1/cases-on-the-start.txt`,
the tests of `EventualSendTests.swift` before a compiler was touched; both
compilers alike in each). A source with an arrow compiles only where a
variable or a literal follows it, as a send of the binary selector `<-`:
`x <- 5`, `x <- (x)`, `x <- -1`, `x <--1`. An
arrow before a name that is no variable is "undeclared variable", one
before a keyword or an operator "expected an expression". `<- x` defines a
method.

**The parser's stack** (bytes at the deepest nesting, 32;
`part1/stack-debug-before.txt`, `stack-debug-before-2.txt`, and the release
build's beside them): inlined blocks 389 008 debug and 73 696 release, the
largest; keyword arguments 233 872 and 48 608; a binary operand 256 912 and
57 312.

## As built (2026-12-30)

**The scanner** gives a binary run of exactly `<-` a token of its own
(`.arrow`, `#arrow`). **The parser** asks one function in each of its three
places (`takeArrow(before:to:)`, `takeArrowBefore:to:`): it looks at the
token after the arrow, and either takes the arrow or leaves everything as
it was. An arrow still there at the end of `parseMessages` is refused by
one function (`refuseArrow`), so "Decided here" 7 needs no case of its own.
A send's node and a cascade's part carry the flag (`isEventual`; the sixth
of a cascade part's fields).

The refusals, the same words in both compilers, at the arrow's own line:

| Source | Message |
|---|---|
| `x <- 5`, `x <- (y)`, `x <- .`, `x <- <- y`, `a foo: b <- 5` | a message follows <- |
| `x <- -1`, `x <--1` | a message follows <-, not a negative number (an eventual minus is <- - 1) |
| `a foo: b <- bar: c`, `x <- at: 1 <- put: 2` | a keyword message after <- in a keyword argument: put its receiver in parentheses |
| `super <- foo`, `super foo; <- bar` | an eventual send to super |
| `<- x`, as a method's pattern | <- is the eventual send, not a selector to define |

A compile error has a line and no column, so "the same position" is the
same line. An arrow with nothing before it (`^ <- foo`) is "expected an
expression", as it was. The parser gives `super`'s error, so no tree
holds an eventual send to super.

**The code** is what the source with `eventualSend:withArguments:` written
out compiles to, source map aside, and the tests compare the two. A new
Array takes more than 255 elements, so an eventual send takes more than 255
arguments where an ordinary one is refused; both compilers agree on it, and
nothing receives such a send yet.

**No method without an arrow compiles differently.** Every method
    of the image compiles to the bytes it had
    (`testEveryMethodCompilesAsTheBootstrapDid`, and the kernel's
    golden results but for the classes this module edits). A changed
    golden result of any other class is a stop.
 3. **The parser's stack does not grow.** `StackDepthTests` passes with
    its numbers unchanged; the arrow's lookahead saves the scanner as
    `typeFollows` does, outside the recursive functions' frames if that
    is what it takes.
 4. **A test fails without each rule of "Decided here"**: shown once,
    by breaking the rule in the working tree, and the failing output
    kept in scratch. No test switch is added to a compiler for it.
 5. **An expected result that moves is said first**: a golden checksum,
    a size ceiling, a count the corpus test asserts.

## Starting positions

Read by a search agent for this brief, not by a build. Part 1 checks each
before it builds on it, and says which did not hold.

 - The Swift scanner makes a binary run one token in
   `Sources/KajoCompiler/Syntax.swift` (`Scanner.next`, the run and its
   `-`-before-digit rule; exactly `|` is its own kind there already).
   The kernel's is `kernel/Compiler/Scanner.class.st`, the same rules.
 - Three places take a binary token and would lose the arrow if it
   became a new kind with no case there: a literal array's body
   (`#(<- 1)` must stay a Symbol), a method's pattern (defining `<-`
   must be refused, with a message that says why), and the binary
   loop.
 - A keyword message's arguments are parsed as primary, unary and
   binary, not through the function that parses a whole message.
 - A send is `SendNode` in Swift (`receiver`, `selector`, `arguments`,
   `inlined`, `hidden`, `isSuper`) and `MessageNode` in the kernel. A
   cascade's parts are not send nodes: a tuple in Swift, an Array read
   by index in the kernel (`{selector. arguments. line. start. end}`).
 - Inlining is decided in one function in each compiler
   (`Compiler.inlinable`, `Compiler>>inlinable:`), and a special send
   in one (`send(_:_:_:_:)` with `specialOpcodes`,
   `send:arguments:on:`). Both compilers already build a send that the
   source does not have: `foreignForm`.
 - The only walker of the tree outside the compilers is the type
   checker, `types/Checker/MethodTypeCheck.class.st`, which follows
   `ifTrue:`, `ifNil:` and `whileTrue:` by selector on its own
   (`message:in:`, `nilTestIn:in:`, `loop:in:`, `narrowAfter:in:`,
   `conditionNarrowing:in:`, `cascade:in:`).
 - Method bodies are kept as text. Nothing prints a method from its
   tree, so Tonel needs nothing. `Scanner` is used directly by
   `tools/Client/SourceColorer.class.st`,
   `tools/Models/BrowserModel.class.st` and
   `kernel/System/TonelWriter.class.st`.
 - The corpus is `Tests/KajoCompilerTests/Fixtures/compiler-corpus/
   corpus.txt`, 243 method sources separated by a line holding the
   byte 0x1E, compared by `bothCompilersAgreeOnTheCorpus`. `<-` occurs
   in no `.st` file, in no corpus entry and in no Smalltalk text of a
   Swift test.
 - `CompiledMethod>>sourceRangeAt:` answers the last marked send at or
   before a pc: the one send of an eventual send is marked with the
   range of the whole `r <- foo: a`.
 - The syntax fuzzers have seeds in
   `Tests/KajoVMTests/Fixtures/fuzz/syntax/` and no grammar of their
   own.

## Parts

 1. **The positions and the cases.** The starting positions checked.
    Then the cases as tests that fail today, before a compiler is
    touched: R1b's list (the arrow before a unary, a binary and a
    keyword message; `session <- profile <- name`; `a + b <- size`;
    `a + b <- at: c`; `x <- + y`; in a cascade; in a keyword argument;
    `x <-1` stays `x < -1`; `x <-- y`; `#<-`; `#(<- 1)`; each error of
    its item 4) and this brief's ("Decided here" 3 to 7). An entry of
    the corpus for each, and for each refusal its pinned message.
 2. **The scanner, the grammar and the tree**, in both compilers, by
    R1b's items 1 to 5.
 3. **The code.** Both compilers emit "Decided here" 1 to 3. A test
    class with `eventualSend:withArguments:` records the receiver, the
    selector and the arguments; the programs of part 1 run against it
    interpreted and under the JIT, compiled by each compiler (the
    bootstrap's and the kernel's in the image), and answer what that
    method answers. A program that sends to a plain object ends in
    `doesNotUnderstand:` naming `eventualSend:withArguments:`.
 4. **The checker and the colourer**: "Decided here" 8 and 9, each
    with its test.
 5. **Texts.** The rules at the top of `Compiler.swift` and the
    `Scanner` class comment name the arrow. A row in
    `docs/INVARIANTS.md` beside IMG-11: an eventual send is one
    ordinary send of `eventualSend:withArguments:`, never inlined and
    never special, alike in both compilers, with its tests. A seed with
    arrows among the syntax fuzzers' seeds. "As built" in this file.

## What is not asked

 - Anything that takes an eventual send: `Remote`, a connection, the
   wire, `Promise>>eventualSend:withArguments:` (pipelining), a method
   on `Object`. The next step.
 - The type rule for `<-`.
 - A warning for `x <- y` written by habit for an assignment. It
   compiles, as an eventual send of `y` to `x`; R1b names the trap and
   leaves it.
 - Any change to the VM, the bytecodes, the image format or Tonel.

## Checks

The builder's own tests, then the review (step 4a), then the fast gate
`just check` with what the diff owes. The kernel-comparing fuzzer is not
in a gate: `scripts/fuzz.sh syntax-kernel` is run by hand for the time
the fuzz gate gives a target, and the hand-back says how long and what
it found. `linux` is the main session's.

## Open questions

None for the owner before the build. To overturn afterwards if any reads
wrong: "Decided here" 1 (two arguments and no `Message`), 4 (`super`),
8 (no type yet).

## As measured (part 1, 2026-12-30, on 01bd4d37)

Every starting position held; the lines are the starting commit's.

| Position | Held | Where |
|---|---|---|
| The scanners' binary run, the `-` before a digit | yes | `Syntax.swift` 209 to 219; `Scanner.class.st`, `next`, the last `ifTrue:` |
| Three places lose an arrow of its own kind | yes | `parseLiteralArrayBody` (1108; the kernel's 191), `parsePattern` (590; 453), `parseBinaryMessages` (923; 77). The other readers of a binary token ask for `<`, `>`, `,`, `-` or `||` by name |
| A keyword's arguments are primary, unary, binary | yes | `parseMessages`, 891; 233 |
| The send nodes and a cascade's parts | yes | `SendNode` 356, `CascadeNode` 388; `MessageNode`, `parseCascade:` 129 and 137 |
| One function decides inlining, one a special send | yes | `inlinable` 283, `send` 626; `inlinable:` 211, `send:arguments:on:` 751. The kernel's code generation asks the node's flag (`chainOfAnalysed:`), which `inlinable:` set |
| `foreignForm` builds a send the source lacks | yes | 1018; 387 |
| The checker is the only other walker | yes | `MethodTypeCheck`; `assigned:into:` and `rangeOf:` walk too, by class, and need nothing |
| Nothing prints a tree; who uses `Scanner` | yes | `TonelWriter` also through `Scanner class>>patternEndIn:`, which is the Parser's pattern |
| 243 entries, no `<-` anywhere | yes | 242 separators; no `.st` file of `kernel/`, `tools/`, `types/`, `apps/` |
| `sourceRangeAt:` | yes | `CompiledMethod.class.st` 172 |
| The fuzzers' seeds | yes | method sources and class files, read whole |

"A search for senders finds an eventual send" ("Decided here" 1) is so in
`DevSession>>methodSenders:`, which looks for the selector among the
literals: `x <- + 1` is found, where the special send `x + 1` is not.

**The cases today** (`~/kajo-scratch/eventual-send/part1/cases-on-the-start.txt`,
the tests of `EventualSendTests.swift` before a compiler was touched; both
compilers alike in each). A source with an arrow compiles only where a
variable or a literal follows it, as a send of the binary selector `<-`:
`x <- 5`, `x <- (x)`, `x <- -1`, `x <--1`. An
arrow before a name that is no variable is "undeclared variable", one
before a keyword or an operator "expected an expression". `<- x` defines a
method.

**The parser's stack** (bytes at the deepest nesting, 32;
`part1/stack-debug-before.txt`, `stack-debug-before-2.txt`, and the release
build's beside them): inlined blocks 389 008 debug and 73 696 release, the
largest; keyword arguments 233 872 and 48 608; a binary operand 256 912 and
57 312.

## As built (2026-12-30)

**The scanner** gives a binary run of exactly `<-` a token of its own
(`.arrow`, `#arrow`). **The parser** asks one function in each of its three
places (`takeArrow(before:to:)`, `takeArrowBefore:to:`): it looks at the
token after the arrow, and either takes the arrow or leaves everything as
it was. An arrow still there at the end of `parseMessages` is refused by
one function (`refuseArrow`), so "Decided here" 7 needs no case of its own.
A send's node and a cascade's part carry the flag (`isEventual`; the sixth
of a cascade part's fields).

The refusals, the same words in both compilers, at the arrow's own line:

| Source | Message |
|---|---|
| `x <- 5`, `x <- (y)`, `x <- .`, `x <- <- y`, `a foo: b <- 5` | a message follows <- |
| `x <- -1`, `x <--1` | a message follows <-, not a negative number (an eventual minus is <- - 1) |
| `a foo: b <- bar: c`, `x <- at: 1 <- put: 2` | a keyword message after <- in a keyword argument: put its receiver in parentheses |
| `super <- foo`, `super foo; <- bar` | an eventual send to super |
| `<- x`, as a method's pattern | <- is the eventual send, not a selector to define |

A compile error has a line and no column, so "the same position" is the
same line. An arrow with nothing before it (`^ <- foo`) is "expected an
expression", as it was. The parser gives `super`'s error, so no tree
holds an eventual send to super.

**The code** is what the source with `eventualSend:withArguments:` written
out compiles to, source map aside, and the tests compare the two. A new
Array takes more than 255 elements, so an eventual send takes more than 255
arguments where an ordinary one is refused; both compilers agree on it, and
nothing receives such a send yet.

**The checker** counts an eventual send among the sends, with an unknown
result, and does nothing else with it. The colourer needed no code: a token
kind it has no style for keeps the text's colour, as a binary selector
does; a test holds that.

**No method without an arrow compiles differently.** The starting commit's
`kernel/`, `tools/` and `types/` (3711 methods) built by its own bootstrap
compiler and by the new one gave the same image byte for byte
(`build/same-bytes.txt`). The image build itself is not fully
reproducible: in 2 runs of 8 of the starting commit's compiler, and in 5 of
7 of the new one's, a few small words differ, always in one or two of the
same three places.

**The parser's stack** at the deepest nesting, before and after
(`part1/stack-*-before*.txt`, `build/stack-*-final.txt`):

| Construct | Debug | Release |
|---|---|---|
| Inlined blocks (the largest) | 389 008, 384 176 | 73 696, 69 600 |
| Keyword arguments | 233 872, 229 040 | 48 608, 44 512 |
| A binary operand | 256 912, 258 224 | 57 312, 50 144 |
| Eventual arguments (new) | 229 040 | 44 512 |

In a release build no construct uses more than it did (one reads 8 bytes
more). In a debug build the
largest shrank, and some smaller ones grew by up to 1 560 bytes in all (one
percent). The test's limits are unchanged; three constructs were added. The
first form, with the arrow asked for inside the recursive functions, cost 24 864
bytes in a debug build: a debug build copies the token, or the whole
parser, into the frame of whoever reads a part of it, so the reads moved
into small functions that take the parser by its address.

**Tests.** `EventualSendTests.swift`: three tables (46 sends beside their
plain sources, 11 things that are no arrow, 47 refusals), each source an entry of
the corpus (104 added); the source map; both Tonel readers; the programs
under the JIT, every one bound, once as the bootstrap compiled them and
once as the kernel's compiler did. `EventualSendTest` (kernel) runs the 14
programs of `EventualSendSample` interpreted, from both compilers.
Each point of "Decided here" was broken once and its test failed
(`~/kajo-scratch/eventual-send/broken/`, one file each).

`scripts/fuzz.sh syntax-kernel` ran 600 s with the seed `arrow.st` in
place: 40 231 inputs, no disagreement and no crash
(`build/fuzz-syntax-kernel.txt`). It makes few inputs with an arrow, so
12 000 sources spliced at random from arrows and the tokens around them
were compared too, the code and every refusal's message and line: no
difference (`build/splice.txt`; the program, `ScratchArrowSplice.swift`
beside it, is not in the suite).
