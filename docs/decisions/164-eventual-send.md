# 164. The arrow: `receiver <- message` is an eventual send in both compilers

2026-12-30. Brief: `docs/modules/eventual-send.md` (its "As measured" and
"As built" hold the details). Commits 7e3f3422, 69758af6, 679bd333,
796dbdfd on 01bd4d37. Row IMG-19.

## What is not met, first

 - **`linux` was red once.** The main session's first run on 796dbdfd
   ended rc=1: five pieces green (the build with 0 warnings, 22 golden
   kernels, the kernel's 398 tests with `EventualSendTest` among them,
   the stop cases, the 834 VM tests) and the VM tests under load red on
   one test of the random programs,
   `randomProgramsAgreeWithTheirModelUnderTheHotJitSpecialSends`,
   config `collectEveryAllocation`, seed 2: the native verifier counted
   a failure and kept no message. A second run of the whole gate on the
   same commit, nothing changed, ended rc=0 (1761 s). The module's diff
   has nothing under `Sources/KajoVM/` and, under the VM's tests, one
   syntax fuzz seed; the piece ran the 834 tests it ran the night
   before, green then. So the red is not read as the arrow's, and it is
   not explained: it is the first job after this record (the open
   list's item 1).
 - **The parser's stack grew a little in a debug build.** The rule's
   check, `StackDepthTests` with its limits unchanged, passes. Read
   beside it: ten existing constructs use 96 to 1560 bytes more at depth
   32 in a debug build (about one percent; cascades, assignments and a
   binary operand the most), and the largest, inlined blocks, uses less
   (389 008 to 384 176). In a release build every construct reads what
   it did or less, but nested assignments, whose reading varies from run
   to run. Kept by the main session.
 - **The native kernel's size ceiling has half a percent of room left.**
   `native-cc` passes: the kernel image reads 4 491 184 text bytes
   against 4 513 071. The module added 66 712 bytes, its three test
   classes included. The next module that adds kernel methods may pass
   it; the ceiling was not touched.
 - **Not run:** no new test under a sanitizer (the night does that), no
   device, no weekly run.

## Expected results that moved

 - `TypeCheckerTests` asserts 39 tests of the types package, was 37: the
   two new ones.
 - The compilers' corpus has 348 entries, was 243; the count its test
   asserts (150 or more) did not move.
 - The compiler shard has 525 tests, was 517.
 - No golden checksum and no size ceiling moved.

## Decided

 1. `r <- foo: a bar: b` compiles, in the Swift compiler and in the
    kernel's, to the one ordinary send
    `r eventualSend: #foo:bar: withArguments: {a. b}`: the receiver, the
    selector as a literal Symbol, a new Array of the arguments in order.
    The brief's nine points are built as written. No bytecode is added
    and nothing in the VM core changed.
 2. The scanner makes a token of a binary run of exactly `<-`. A longer
    run (`<--`, `<-=`) is the operator it was; `x <-1` is `x < -1` as it
    was, since a `-` before a digit ends a run; `#<-` and `<-` in a
    literal array are the Symbol.
 3. What stops compiling, by decision: a binary message `<-` (`x <- 5`,
    `x <- (y)`, `x <- -1`) and a method named `<-`. `x <- y` changes its
    meaning from the operator to an eventual send of `y`. No method of
    the kernel, the tools or the types used any of them.
 4. The arrow's own refusals are the same words at the same line in both
    compilers; the line is the arrow's, since a compile error has no
    column. A token after the arrow that does not scan is refused by
    both at the same line, in each scanner's own words (an older
    difference, below).
 5. Left open by the texts and settled in the build: `x <- -1` has a
    message of its own that names the eventual minus (`<- - 1`); an
    eventual send takes more than 255 arguments, since they are an
    Array, where an ordinary send is refused at 256; the checker counts
    an eventual send among its sends, with a result it knows nothing of.
 6. The colourer needed no code: the arrow keeps the text's colour, as a
    binary selector does.

## What the brief and the prompt had wrong

 - The prompt said most sources with an arrow compiled before as a send
   of `<-`. They compiled only where a variable or a literal followed.
 - The brief's starting positions all held (part 1 checked each).

## The review (step 4a)

A fresh agent with the brief, the rules and the diff found no source on
which the compilers differ in acceptance, code or line, and six things in
tests and texts; all six stood and are fixed in 796dbdfd, no product file
among them:

 - the dearest new nesting through code generation (an arrow whose
   argument is a block holding a return) was not in `StackDepthTests`.
   It is now (`eventualBlocks`), and reads what inlined blocks read,
   since the parser is the deepest phase in both; the reviewer's
   estimate from frame sizes (83 KB in release) was not what is read
   (69 600);
 - "in the same words" had the exception of point 4, unsaid;
 - the JIT test's last assertion counts for the whole VM; its comment
   now says so, and what shows the programs (bound before and after, the
   answers);
 - three texts.

## How it was checked

 - The builder's gates, read from their logs, each rc=0 on 796dbdfd:
   `check-tier-test` 41 s, `clean-build` 20 s with 0 warnings,
   `swift-test` 800 s (1405 tests in five runs), `kernel-test` 154,
   `jit-default` 154, `golden` 90, `build-image` 7, `dev-image` 4,
   `tools-test` 197, `mac-shell-tests` 89, `apps` 180, `native-cc` 235.
 - `linux` by the main session on 796dbdfd, twice: rc=1 (1828 s, above)
   and rc=0 (1761 s: build 0 warnings, golden 22 kernels, kernel-test
   398 of 398, stop 4 of 4, vm-tests and vm-tests-load 834 tests each,
   no sanitizer report).
 - By the main session, under a rule and twelve sources written before
   any of the builder's tests was read: six sources that must compile
   and six that must be refused, none taken from the builder's tables.
   The kernel's compiler made the bootstrap's method of each of the six,
   each with one send of `eventualSend:withArguments:` for each arrow,
   real blocks and no jump for `ifTrue:ifFalse:`; the six refusals read
   the same words at the same line in both. One program of mine ran in
   the image: receiver, then the arguments left to right, each once, and
   the recorder got `foo:bar:` and `#(1 2)`.
 - Rule 4: sixteen kept outputs, at least one for each of the nine
   points, each a named test failing on the rule broken in the working
   tree. No test switch was added to a compiler.
 - No method without an arrow compiles differently:
   `testEveryMethodCompilesAsTheBootstrapDid` and `golden` pass, and the
   builder made the starting commit's image with the old and the new
   bootstrap compiler (3711 methods): the same bytes but for the places
   below.
 - The builder ran the kernel-comparing fuzzer for 600 s with an arrow
   seed (40 231 inputs, nothing found) and 12 000 random splices around
   arrows through both compilers (no difference).

## Found beside the module

 - **The native verifier counted a failure on Linux under load**, once
   (above). By reading, not from a message: every failure of the
   verifier keeps its text in the binding but one, row NAT-15's ("the
   publishing thread's own state used by another thread while it
   lives"), and the test printed none. On Linux a thread's port, which
   that check compares, is looked up in a table by its `pthread_t`
   (`Sources/KajoVM/Platform/LinuxThreads.swift`), where on the Mac it
   is the kernel's own; whether that is part of it was not read.
 - **An image build is not the same bytes every time.** Of 8 builds with
   the starting commit's compiler and 7 with the new one, a few words
   differed at three places (2054120: 2 and 1 runs; 3663328: 0 and 2;
   6677040: 1 and 3). The two `linux` runs of one commit printed two
   image hashes for the kernel's tests. What the words are was not
   read.
 - **The two scanners word some refusals differently**: an unexpected
   character (the bootstrap names it, the kernel does not) and a radix
   out of range (the bootstrap names the radix).

## Leads

 - The native kernel's size ceiling: 21 887 bytes of room.
 - The debug stack's one percent: which helper's frame it is was not
   read.
 - Nothing takes an eventual send yet: `Promise` and what answers
   `eventualSend:withArguments:` are the next step, and with them the
   checker's one rule for the arrow.
