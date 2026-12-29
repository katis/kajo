# Lessons: the interpreter: dispatch, sends, frames, primitives

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - Swift `-O` matched Rust within 1 to 8 percent on dispatch, sends and
   allocation kernels once code alignment was controlled. A raw `-O` build
   looked 17 to 31 percent slower, and almost all of that was where the loop
   landed in memory, not safety checks. Benchmark with alignment in mind, and
   do not read a single run as a language verdict.
 - A `switch` over bytecodes compiles to one jump table, but a `case a, b:`
   sharing a body split it into two tables plus a compare and cost 12 percent.
   One opcode per case in the dispatch loop. Check the arm64 assembly when
   touching it (`swiftc -S` or `otool -tV`).
 - Pass interpreter registers as scalars into slow paths. Passing the
   register struct by memory spilled all of them on every send.
 - A slow path called from the interpreter loop must be one out-of-line call
   with nothing of the current instruction live across it. One extra call
   site cost 20 percent through register pressure before it did any work.
 - The phone core overlaps little independent work with an outstanding miss
   (55 ns of multiply-adds per hop added nearly all of itself; the M2 Max
   hid it). Interpreter work per object is not free under a miss there.
 - A generated `Opcode(rawValue:)` was an out-of-line call per bytecode and
   cost a third of fib. The dispatch loop decodes with one compare
   (`Opcode.decode`), and `just arc-check` asserts the loop is exactly one
   indirect branch and one jump table so the regression cannot return
   silently.
 - Frame links (caller pc, fp, hdr) are SmallInteger offsets and indices,
   never addresses. Methods move under compaction and stacks will move with
   Processes; with offsets nothing inside a stack needs fixing after either.
 - A loader's stack-depth check must trace every path through the method; a
   linear scan is unsound for untrusted input, and a unary
   `doesNotUnderstand:` at the deepest operand slot pushes one word past the
   computed maximum. Frames reserve that word and a guard past the stack end
   catches the next such case.
 - Class, Method and MethodDict are sealed from Smalltalk (no primitive
   writes, creation or become; no ivar access in their methods) or a
   verified method's bytecodes could be rewritten at run time. Slot reads
   through `slotAt:` (primitive 117) are allowed since module 8b: the
   kernel's reflection needs them and a read rewrites nothing. Since
   module 8d a method enters a class from Smalltalk only through the make
   primitive (143), which runs the one bytecode verifier on what the
   compiler handed over and makes it read-only and pinned before any other
   Process sees it, and the install primitives (97, 98), which refuse the
   sealed classes and release images. Since module 8e a class is defined,
   reshaped or removed from Smalltalk only through the define, redefine and
   remove primitives (145 to 147), which re-check the image build's class
   rules with the build's own code (`ClassRules`), make and verify every
   recompiled method against the new shape before anything changes, and
   refuse while any frame runs a method of the class. Since module 9b the
   sealed classes take a method from Smalltalk only when the verifier finds
   it can do nothing but send: no instance-variable access, no slot store,
   no primitive, no become (the owner's provisional answer to "what about
   extensions?"). The development protocol (9b, `Sources/KajoDev/`, ADR
   0011) is a trust boundary of the same kind: every request is parsed and
   checked in the target, a malformed request is a reply, a release image
   does not serve, and the pairing token is never written to a file. The
   image's client side (9c, primitive 164, `KajoDev.ClientHost`) is the
   same boundary from the other side: the host owns the sockets and the
   token never enters the image, the image sees the transport's operations
   (targets, connect, send, close, timer, and since 9d and the
   project-directory follow-up pairing, project and chooseProject, the
   last three answered by the host's own table or its own panel: the
   image names no token and no directory), every received line is checked
   and a bad one is a `client.error` event, never a trap. Since 9d the
   same server listens on TCP with a Bonjour advertisement, development
   images only and only when asked, three wrong tokens close a connection
   and ten failures in a minute pause the listener; and no token passes
   through the image at all, typed ones included: the target picker's
   Pair asks the host, which takes the token in a secure field of its own
   (the `pairing` op) and keeps it. The primitive is the trust boundary,
   not the compiler.
 - A stress mode that preempts at every poll livelocks: a Process preempted
   at a send is resumed at that send and preempted again. Every slice must
   execute at least one instruction; the stress flag lets the first poll of
   a slice through, and that configuration is its regression test.
 - Put the interpreter state at offset 0 of the worker, so the interpreter's
   state pointer is the worker pointer and the hot path pays no second load.
 - A bigger dispatch loop costs register allocation before it costs
   instructions: with the 50-case v1 switch, inline fast paths spilled the
   heap and table bases and the loop loaded `fp` and `hdr` as one vector
   pair and unpacked them at every dispatch (5 to 23 percent on every v0
   kernel). The remedy was the disassembly, not the instruction count:
   fast paths that need extra live values run out of line as one call from
   their own case, hot pointers are not neighbours in the register struct,
   and an empty frame's context word is an immediate so the return compares
   against a constant. The loop keeps one jump table.
 - An operand that fits one byte is checked where it is encoded: the
   assembler trapped on a keyword send of more than 255 arguments, a bug as
   old as the bootstrap compiler that the syntax fuzzer found only in 8c's
   gate run. Every count a bytecode encodes has a refusal and a test at
   its limit.
 - A budget renewed by frames starves when no frames come. The shell's
   frame account renewed on the display link, so with no link running
   (headless modes, an occluded window) normal-priority main Processes
   waited forever; it renews by the clock and a turn that left work
   schedules the next. Any allowance tied to an external tick needs a
   clock fallback.
 - Recursion over untrusted input is bounded against the smallest stack it
   runs on. A binary chain of thousands of sends overflowed the Swift
   stack in code generation (ASan, `just fuzz syntax`); the parser holds
   chains to the nesting limit. The limit is still deep enough to
   overflow a 512 KB thread in a debug build at about 100 (open, 8d).
 - Closing one escape, look beside it for the same shape. The read
   primitive followed a link in the last path component; the write's
   temporary file, opened with `O_TRUNC` next to it, followed one too.
 - A primitive checks its bounds one by one before any arithmetic on its
   arguments; `stop - start + 1` trapped on minVal and maxVal. Every
   primitive that takes an integer is called with minVal, maxVal, -1, 0
   and count + 1 by one seeded test (`ExtremeIntegerTests`), and a new
   primitive is added to it.
 - Two Transcript sends per line (`show:` then `cr`) interleave under
   concurrent Processes; a line is one send (`showLine:`).
 - A fused instruction replaces only the first opcode byte. Operands,
   offsets, jump targets, the pc-to-source map, saved pcs and stepping
   stay those of the plain code, a fast path that does not apply runs
   the first part alone and dispatches the intact second, and the
   verifier's one new rule (the second part follows, plain) is what
   keeps a `push_int` operand from being read as a temp index (the
   hand-run broken variant answered 47 for 9). Every tool that compares
   bytecodes compares the plain form (primitive 166).
 - A primitive that clears a protection bit checks every reason the bit
   was set. Primitive 93 refused the sealed classes' instances and so let
   a program make a verified method's bytecodes writable: read-only was
   set by the make primitive, by the loader and by `beReadOnly`, and only
   one of the three was asked. What the VM makes read-only it also pins
   for good, and the clear refuses the pin.
 - A poll at a send is not a resume point. The native engine's first poll
   handed the interpreter the pc after the send with the send's operands
   still on the stack ("doesNotUnderstand #+ (receiver Adder)", found by
   `--stress stop`). Registers that belong to an instruction in progress
   are continued by the engine that holds them; only a bytecode pc with
   its traced depth is handed to the other engine.
 - An index pays for itself only past a size. Buckets for every literal
   frame made the common small method 17 percent slower to compile; the
   frame is searched whole up to 32 literals and indexed past that.
   Measure the small case of anything built for the large one.
 - Twenty-four instructions in the dispatch loop are enough to move its
   registers. Fused sends that jumped into the one existing send spilled
   `true` and a base register; a path that is shared is not a path that is
   free. Read the spills in the disassembly for every case added, the
   small ones too.
 - A natural count after a fix is not the fix's evidence when the count
   before could be 0. The bundle under the sanitizer read 0 of 3 after
   and 0 of 2 before; the forced condition (a wait at the one place: 3 of
   3 before, 0 of 3 after; the kernel tests 20 of 20 and 0 of 20) is the
   evidence, and that a natural failure had this stack is inferred from
   the same error at the same step, not seen.
 - A primitive moved inside a lock takes its refusal inside too. The
   install ran primitive 97 under `Smalltalk registry:` so that readers
   saw the pragma index whole; a refused install then signalled with the
   registry held, and a handler or a debugger stop there held every
   reader of a source. Catch in the block, signal after it; and when a
   block gains a lock, list what can signal or stop inside it.
 - A check that looks names up says which names it did not find. The
   foundations agent's disassembly diff printed a line per checked
   function found, and `interpret` was not among them: objdump names an
   object's first function by the section's first label (`ltmp0`). "0 of
   the checked functions differ" was said of a list without the dispatch
   loop; the main session compared it directly. A tool that reads a list
   prints the size of the list and each member it could not pair.
 - A grep cannot tell an operating-system call from the core's own method
   of the same name (`read`, `close`, `free`, `signal`): the brief's
   counts of file calls were the core's own methods. The inventory asks
   the compiler (typecheck each file with its imports removed). And it
   sees only the configuration it typechecks: the opcode-counting build
   (`#if`) was missed and did not compile for three commits. An inventory
   and a source rule say which `#if` branches they read.
 - A system library's type is not the same type on the other system:
   Linux's Dispatch does not mark `DispatchSourceTimer` `Sendable`. A
   line that hands a Dispatch or Foundation type to another thread is
   built with `just linux build` before the tier, as the agent did.
 - A second producer's cheapest oracle is the first one's counters. The
   lowering's module makes exactly the C producer's native sends, kernel
   by kernel, in each configuration; a checksum alone would pass a module
   that left half its sends to the interpreter.
 - Where a lever sits decides its price. The send helper in every
   function took half the text for 2.3 percent and `fib` 19; in the cold
   functions only it took 28 percent of the text for 0.5 percent, because
   those are entered at most 180 139 times a run against 330 million.
   Count how often each kind of code runs before choosing where a size
   lever goes.
 - What is on the stack for a whole run is found by reading the entry,
   not the leaves. The brief listed the shared functions a stop could
   find a worker in; `kajo_enter`, the trampoline under all of them, is
   unit code that no epoch covers.
 - When new code copies a path, the path's own safety argument is read
   before the copy's. The native wrappers hold a method's raw oop across
   the same three calls as the interpreter's send, with the same root at
   the same time, so "is the wrapper safe" was "is `primitiveSend` safe":
   it uses its method after a primitive that can stop, with nothing
   holding it, in the interpreter too. A hazard read in a copy is looked
   for in the original in the same reading.
 - A seam that skips a refusal of the product builds states the product
   cannot reach. `VM.forwardMethods` forwards a method whose frame is
   live, which the redefine primitive refuses; a test through it tripped
   an assertion in the object memory. A failure through a seam is read
   against the product's refusals before it is read as a fault.
 - A number is quoted with its configuration. "The kernel's tests run 15
   percent faster natively" was the full configuration's; the product's
   subset reads 4.7 percent, with more instructions than interpreted.
 - A cost per event is the same everywhere and an excess only where
   nothing pays for it. A native send to a primitive costs 154 to 167
   instructions more on every kernel; `sends` and `alloc` hide it under
   what native code saves elsewhere, and `walk`, which saves little
   else, shows it.
 - An event count is priced before it is named the cause. The brief put
   the product configuration's loss in its 16.7 million crossings; a
   micro kernel that does one crossing an iteration gave 90 cycles more
   than an interpreted send, a tenth of the run. Multiply the count by
   the cost of one and set it against the whole before a starting
   position is written.
 - A lever is read in the configuration that showed its gain. The
   interpreter's entry was read with every method bound (768 activations
   to enter) and under a slow background arm (the callees unbound) and
   reported as no gain; with the product's subset bound at start, where
   decision 94 had read it, the product form reads 0.934 and 0.854.
   (Decision 97: the 0.934 was over an arm that still made the check;
   forms that turn off whole read 0.970 and 0.872. The lesson stands,
   the number does not.)
 - A sampler sees only what reaches its sample point. A sample at the
   budget check never has a method with no send and no back jump as its
   current method, and those are what the crossings are made of; and the
   set built from it did not follow special sends, the fault decision 93
   had found in the subset rule. A new rule about sends is read against
   the list of instruction forms that send.
 - A feature can ride a branch the hot path already has. The cache's
   miss and the primitive slot's test each carried an entry into native
   code with `interpret` unchanged, shown by hashing the symbol's bytes
   and relocations in every build; a call added after the inline
   activation (form B) moved the whole loop's registers. Look for the
   branch that is already there before a check is added.
 - A threshold its author picked is said as picked when it decides by a
   hair. "More than one primitive send" refused libffi by 2 ns on one of
   two functions; the record gives the letter's verdict, then what the
   letter does not weigh, and asks.
 - "Count it where X leaves for Y" needs the list of ways X reaches Y.
   Native code reaches a primitive method through a slow path that runs
   it and goes on, never leaving, so no primitive method was ever asked
   for and its sends took the slow way for the whole run. The counters
   on the run line said so before anyone read the code.
 - A cost at equal instructions in identical code is tested both ways
   round: the new build with its loop moved back, and the old build
   with its loop moved to the new address. Part 3a's 1 to 3.4 percent
   stood a day as "cause not established"; a dead function that put
   the start's own `interpret` at the head's address made the start as
   slow as the head. The second arm is what tells placement from
   something in the new code nobody has found.
 - A finding about an address names the property it varied, and varies
   it twice. Decision 105 read `sends` 3 percent slower with the loop at
   32 mod 64 than at 0; the next tier's A/B had the same two offsets and
   read 1.000, and two more builds at 0 and 32 read 0.999. Two builds
   that differ by one layout show that the layout matters, never which
   property of the address does.
 - An edit to the command-line tool moves the VM's code. `kajo`'s own
   objects link before `KajoVM`'s, so step 3, which touched no VM file,
   moved the main loop 7164 bytes, and the product's `sends` and
   `alloc` read 2 percent faster and `arith` and `floats` 1.3 percent
   slower at equal instructions. A change with no VM file in it can
   still change the interpreter's speed; read the loop's place on both
   sides first, and in the product's form, which no gate measures.
 - An entry at a send does nothing for a frame that is already running.
   A loop that started interpreted in a method that was compiled
   meanwhile ran interpreted for 60 s beside twelve busy loops, in 2 runs
   of 3 (alone it left at its next poll); the tests then warmed the
   method and forked the loop after. A test that waits for a running loop
   to reach its compiled code tests the hand-over at a poll, which is
   another path with other conditions.
 - Shown, where decision 108 guessed: a typing timer of exactly six
   frames samples one phase of the frame for a whole launch (twenty
   launches read p50s from 1.2 to 8.3 ms, 18 of them within 1 ms of
   themselves), and at 6.156 frames every launch reads 4.4 to 4.5 ms.
 - A candidate can cost a row on which it does nothing. With the
   special sends on, `st-sends` makes none and ran 8 percent slower: its
   compiled code grew from 16 to 40 KB. Read the code bytes beside the
   time on every control row.
 - Code nobody runs can cost the code beside it. With the special sends
   on, `st-sends` made none and ran 17.7 instructions more an iteration:
   the whole send, emitted in every special site's slow block, gave the
   function's two parameters more uses, the register allocator split
   their ranges, the copies landed on the hot path and one split took a
   callee-saved register, which with no shrink-wrapping is a frame on
   every entry. A rare path in a hot function is one tail call of a
   shared function; and a count from the counters is matched by a walk
   of the disassembly along the path taken (17.67 against 17.7) before
   a cause is named.
 - What a form leaves of a call is the next lever's ceiling. With the
   primitive forms a `byteAt:` still costs 142 instructions and 17
   cycles an iteration of its micro kernel, most of it the send around
   the form; times the forms' 13.9 million answers that is about 2
   percent of the kernel's tests, which is what the same forms at an
   inlined site could buy at most.
 - "Send it again" re-runs whatever the selector finds now, not what was
   running. A fallback that has to retry calls the method it is the
   fallback of, by the method.
 - A new primitive that writes a slot asks what its neighbours ask
   (`instVarAt:put:`'s list: sealed, bytes, size, read-only). The
   stamp's take was written for one class and took any object; a Process
   passed to it brought the VM down, through a tier with no failure.
   `ExtremeIntegerTests` passes integers to a primitive and no test passes
   it the VM's own objects.
 - An argument moves the temps. A frame's second temp was the flag an
   unwinder reads; a second argument to the method made the argument the
   second temp. A layout other code reads by index is said where the method
   is.
 - What a primitive read of one object before a poll for another is
   compared after it. A concatenation read its argument's count, then
   copied its receiver in chunks with polls between them; an exchange
   in a parked poll changed the argument, and only the receiver was
   compared. Every object still to be used is compared after every
   poll that parked (decision 159).
 - After an exchange an oop a primitive holds may name any object. A
   compare made after a parked poll looks at the kind of the object
   (its bytes flag, its class, its count) before it reads the body by
   that kind: a hash of "its bytes" was taken of an Array (decision
   160).
 - A poll may sit inside a comparison, not only between two. A search
   kept its place in the needle across a poll; the needle was
   exchanged for one of the same length and the match went on with the
   other's bytes, to a position where neither is (decision 160).
 - An allocation that goes on after a park has read nothing. Every
   size and class it uses is read again after each park, and what it
   has made so far stays out of other Processes' sight until it is
   whole. A structure's call that went on placed an instance by a count
   from before the park, and left its Array where an instance walk
   answered it; starting over had hidden both (decision 163).
