# Lessons: the kernel in Smalltalk, images, loaders, Processes

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - An image loader guards every slot read by the holder's size and kind
   before trusting it: the snapshot fuzzer flipped one bit, a well-known
   class's name became a Character, and the loader dereferenced it (signal
   11 in release). The runtime verifier is not the loader's trust boundary:
   it skips a deferred free's body on purpose (the body may be reused), so
   a snapshot with a deferred-free entry whose offset lay outside the heap
   passed it and the marker read the offset; the loader now refuses what a
   promote-all makes impossible (young and deferred-free entries). And a
   fuzz run can silently be the fallback driver: the libFuzzer build failed
   because swiftly refuses `TOOLCHAINS`, so 600 s of "fuzzing" was replay
   and mutation without coverage, and the first coverage-guided run found
   the second crash in 3.8 million inputs. Read the "libFuzzer build: ok"
   line before counting a fuzz gate.
 - A table that is one object has a hard capacity (one block, 4095 slots,
   until module 10's large-object space). 8b's sources table was one IdentityDictionary whose
   Array could not pass 4095 slots; at 1550 methods it died in an
   unhandled error and the build went on with 14 sources missing, because
   the build read only VM errors. Tables that grow with the kernel are
   split (per class), and a Process that ends without an answer fails the
   step that ran it.
 - A refusal is a value, not a trap, at a boundary that takes Smalltalk's
   input: the make primitive answers the verifier's reason as a String
   the kernel turns into a CompileError. Skipping the verifier there made
   a mutated method run and trap in the object memory; the seeded
   mutation test and the make-and-run fuzz mode exist to catch that.
 - An invariant the loader checks on load binds every live change. The
   loader requires every method to fit its class and every class index to
   name a class, so a reshape forwards the old methods to their recompiled
   versions (closures follow) and a removal keeps the class object as
   `AnObsoleteFoo`; an image saved after either still loads. Read the
   loader's rules before designing a change the image must survive.
 - A sentinel in a field is a state every reader must handle. A Process on
   its first slice has a saved pc of -1, and the interrupt delivery that
   stepping relies on refused it; found by 9b's gate run, not by its
   tests, because every test stepped a Process that had already run.
 - A hook that resets everything it finds races with everything built
   before it. The saver's resume hook detached every view wrapper,
   including the ones a 9a test built before the hook ran; the test only
   failed under 9b's heavier gate load. A test that builds after a resume
   waits for the resume to have happened (`Smalltalk resumeCount`).
 - Keep a slow feature off the fast path by deciding it where the slow
   path already is. Stepping is decided in `pollSlow` for the stepped
   Process only, as an interrupt it runs when next resumed; `interpret`
   stayed identical instruction for instruction, which `just arc-check`
   and the disassembly diff showed, not the bench alone (fib moved 1.2%
   from link placement).
 - A log nothing trims is a leak in an app that runs for days, and an
   append under a mutex is an allocation under it. Logs are `RecordRing`s
   with running totals; reports take sums from the totals, percentiles
   from the records kept, and say how many were dropped.
 - Xcode links a package product in every configuration, and dead
   stripping does not remove an unreferenced Swift module (1224 `KajoDev`
   symbols stayed in a Release binary). "Not in the release build" is a
   property of the linked binary, checked on it by symbol, string and
   import (`just new-check`), never inferred from the source's `#if`.
 - An `unowned` reference is a lifetime claim every asynchronous path must
   keep. 9a's runtime scheduled its follow-up turn holding itself strongly
   while its platform was `unowned`; the shells' hosts live for the
   process, so the trap waited for 11a's short-lived test hosts under
   ThreadSanitizer. Work scheduled for later holds its owner weakly.
 - "Cheaper" is per direction. Pieces won for the replies the image
   writes (half the old-space bytes) and one String for the lines the
   image reads (18 percent faster round trips); a transport measured in
   one direction would have picked wrong for the other.
 - A Bonjour name can outlive the process it named: two of three phone
   round trips resolved the rebuilt app's name to the previous launch's
   port. A script that talks to a relaunched process has the address
   from the launch's own console as its fallback, and the by-name step
   says which path answered.
 - A syntax change is checked against every reader of source, not only
   the compilers. Both Tonel readers end a method's pattern at the first
   `[`; a type such as `Array[E]` in a pattern would have cut every typed
   method there, and the optional-types experiment found it by scanning,
   before any parser was written.
 - What a release image must not hold is decided by where it is stored,
   before the feature is built. Types as pragmas would be literals in every
   method of every image and types as class metadata would ship with the
   class; kept as source text and built into tables only where the checker
   is loaded, a release image holds none.
 - A flag is not a strip. `kajo build-image --release` and `kajo seal`
   only set the image header's flag: a release image keeps every class
   comment and every method source, byte for byte the size of the plain
   one. Types 1's brief put class-level types "beside the comment, which a
   release image drops"; what a release image holds is read with `grep` on
   its bytes and its size, never from the flag's name.
 - An operation that can fail quietly answers what it did. `close`
   returned nothing, so 33 of the suite's 61 closes leaked a VM and an
   image for months and every test passed; with a report the leak is one
   `#expect`. And a brief's "several" is counted in part 1: the cause of
   most leaks was a 100 ms reaper Delay nobody had suspected.
 - A count taken with part of the data switched off is not a baseline for
   the data switched on. The side files' 21 diagnostics were counted with
   Object's 15 class-side signatures never applied; placing them on
   Behavior made them apply and gave 30. Before a number becomes a bar,
   ask what the tool that produced it skipped.
 - An annotation is kept for what it makes known, and counted by it. The
   brief expected `species ^<Self class>` to remove diagnostics; it
   removed none and made 11 more receivers and 16 more results known.
   Read the known-receiver and known-result counts beside the
   diagnostic count.
 - A timer on the process's global queue is as late as the queue is full.
   The host's 1 s reconnect timer fired 4.7 to 26.8 s late in the sanitizer
   suite, each time in the same millisecond as every other overdue timer;
   an outage past 30 s then failed the requests it was to send again. A
   host's timers run on a serial queue of its own (57 ms with the global
   queue full, never in 20 s before). The VM's Delay timers have the same
   shape and are not changed yet.
 - What other workers can find is complete when it becomes findable:
   records first, then the install, or both under the lock its readers
   take. `Behavior>>compile:classified:` installed a method and then
   recorded its source; with two workers no preemption is needed for a
   reader to stand in that gap. Closing it, the same shape was beside it
   twice (a reshape's remade methods, a new class's definition).
 - Fixing one class of bound, grep for the class. The stall tests'
   follow-up moved every stall test with a per-wait bound to waits on the
   collector's progress and left the one with a loop deadline; it failed
   eight days later.
 - A process is found again by something it carries, not by its parent or
   its group. `swift test`'s helper sits in a group of its own, so
   `gtimeout` missed it and its parent became launchd; a tag in the
   environment (`KAJO_GATE_TAG`) finds it whatever it became.
 - Two equal builds do not show that a build is reproducible. The Mac's
   two kernel images were equal byte for byte; Linux's differ in five
   bytes of a dead object's stale contents, which a snapshot writes with
   its block's used bytes. A claim of reproducibility needs a second
   environment or a reason.
 - A process's global queues share one pool of threads, and on the Mac the
   highest class takes every thread while the lower queues start none. "A
   spinner on every queue" is not what full looks like there; no canary
   having run is. And a test that fills one of several shared queues would
   pass a fix that only moves to another: fill them all before the fix.
 - "One for each X" is priced at the number of X a process holds. 23
   serial queues whose timers came due together held 25 threads on Linux
   where one queue held 3; the rule written first chose one queue for the
   process against the brief's starting position.
 - A count of matches is not a count of names. `just arc-check` failed when
   it found fewer symbols than it had names; six names match a function and
   its specialization, so 151 symbols for 147 names read as all found while
   five names matched nothing, three since their functions gained an
   argument. A check over a list keeps the set of names it saw and names
   each one it did not see.
 - `_ = x` is not a lifetime. The serve command wrote `_ = sources` after
   `target.run()`; in Linux's release build the two signal sources were
   released as soon as they were resumed, and a source nobody holds never
   fires, so the target ended on SIGKILL only. What must outlive a call is
   held by `withExtendedLifetime` around the call. A dispatch source, a
   timer and a monitor are objects that work only while someone holds
   them; read each one's owner.
 - `kill -0` succeeds on a zombie. A count of processes alive reads the
   process's state (`/proc/<pid>/status` on Linux), or a loop killed and
   not yet reaped counts as alive.
 - An inventory of what a type is used for is made by the compiler through
   a shadow of the type whose members are deprecated: every construction
   and every operation is a warning with its file, line and overload (143
   sites with their orderings; a grep had said about 121 lines).
 - A fixed amount of work is a clock at the build's speed. Six readers
   made 300 000 lookups each "while" another Process inserted; a debug
   build takes long over them and a release build 12 ms, of which the test
   slept 5. A racer that must still be running when something happens
   runs until that thing has happened (a flag), never for a count.
 - A generator's shape belongs to the compiler it was written for. The C
   generator's code moved to Cranelift as it is (seven words, slow-path
   calls inline) took 3.8 times clang's time on a send-shaped step, because
   Cranelift's tail convention passes six words in registers, keeps the C
   convention's callee-saved registers and has no shrink-wrapping; with six
   words and no ordinary call in a hot function it took 1.2. A hundred
   lines of probe with the hot path's shape, and its twin from the old
   compiler, come before a port to a new one.
 - A seam is shown by a second implementation behind it. ADR 0015 said the
   convention between a module's own functions is the module's; a module
   from another compiler, in another language, with six-word functions
   bound and ran the kernel image with no change to the VM. Until then it
   was a sentence.
 - "It is that machine's" is said only of a kernel the other machines
   ran. Decision 80 called `st:closures` an iPhone result; the Mac shows
   1.39 to 1.51 on it, and the first experiment's Mac rows had not held
   the Smalltalk kernels. Before a cost is given to one machine, check
   that the row exists on the others.
 - A shared helper's price is its prologue. Under a compiler with no
   shrink-wrapping (Cranelift) a helper that holds any ordinary call saves
   and restores its callee-saved registers on the fast path too: part 3's
   send helper cost `fib` 39 percent, the same helper with every slow
   case a tail call 19. Read a helper's first and last instructions
   before its price is believed.
 - A size profile comes from the compiler's own map. Each instruction the
   lowering builds was given a source location naming what it is for, and
   Cranelift's byte ranges per source location gave the table; the text
   of that build was the plain build's byte for byte, which is what says
   the profile is of the product. It showed two of the brief's eight
   starting positions wrong (slow paths are 22 percent of the text, not
   more than half).
 - A lever's ceiling is read on the product's real code beside the
   kernel it is for. A shared primitive helper takes `walk` to 0.82 of
   its time and the kernel's tests to 0.996: the kasm kernels send
   `at:`, `//` and `\\` as plain sends, and Smalltalk code compiles the
   common ones to special sends that take another way.
 - What a verifier may want to run again is said before the cleanup. The
   verifier measurement's image and module were removed as large builds
   and the main session could not repeat it. A hand-back names the
   measurements that cannot be repeated from what is kept, or keeps the
   script's inputs until the record is written.
 - A reader's "nothing calls it" is checked against the attribute on the
   function. `randomProgramsResumeAcrossEngines` had no caller because it
   is itself a parameterized test; a step of the brief was built on the
   fact and came to nothing.
 - A protection is on the thing it protects, not on its path. "The save
   folder may not be a link" was built as "no missing component is made
   under a link", which refused every folder under `/tmp`. Say which
   object a rule is about and test one level above it.
 - A list of what a name may not hold is read against what the next
   reader of the name does with it. `/` and NUL were refused and a name
   with a newline was saved as a file; a name that is listed, logged or
   shown is refused its control characters. The rule was the brief's, and
   the brief was the main session's.
 - A row called idle is read for what the image itself starts. The
   typing rows on an "idle Mac" ran the type checker over the whole image
   on a background worker for 4.6 to 6.6 s of an 11.5 s window; two
   modules compared engines on that row without saying so.
 - A model step that stands for several code paths names them. The
   model's wrapper is a poll and resumes through the group the line
   names; the code's other wrappers go on in the code they are in. Where
   "go on" means two things in the code, the model has two steps, or the
   doc says which one it has.
 - A counter on a path the VM answers 60 million times a run is priced
   at that count, in the plain build. Step 0's tally of calls into the
   VM sat in the wrappers every such call passes: as a count it made the
   part's code with every switch off 3 percent slower than the start on
   the kernel's tests, and as a test of one pointer it cost
   `st-closures` 31 percent of its cycles at equal instructions. A
   count that is by hand lives in wrappers of its own that the table
   holds only when it is asked for.
 - A gain over the twins is also said over the start. The twins are the new
   code with its switches off; here they read 0.8 percent more CPU than the
   start on the kernel's tests, so a default 1.0 percent under the twins is
   0.2 percent under what the part began from. Both ratios are in the
   record, the one over the start first.
 - A state that says "running" does not say "will end". An exit block that
   leaves by a return has begun and never ends, and a termination that
   waited for it waited for nothing. When something waits for a block's
   end, list every way out of the block, the returns among them.
 - A method that can answer is not the end of its caller. `^ self
   terminateUnwinding` was written for a send that never returns; it
   returns when an exit further out must end first, and the caller's own
   return was dropped. When a "never returns" gains a case that returns,
   read every sender.
 - Code that a Process runs because it was interrupted takes no lock the
   Process may be giving back. The termination's own notes did, for a log
   line, and one termination in the wrong place ended every later one.
 - Termination is tested with Processes that terminate each other. Every
   test had one victim and one killer; thirty-six killers of which half are
   killed found in a second what 800 single polls had not been asked.
 - In Swift a read of a class's property through an object every worker
   shares can be a retain, which is a write of that object's line by
   every worker: 40 ns of a 110 ns call on one worker, and a queue on
   eight. What every caller reads on a hot path is reached unretained,
   with its lifetime written where the pointer is declared, and a gate
   counts the retain sites with the number written in it.
 - A counter that is to show an event counts the event, not an answer
   that sometimes follows it. Two stress programs counted a `terminate`
   that answers false to show that a kill met a Process in C, and read 0:
   `terminate` waits for a short call and answers true. Reading where the
   Process stood before the kill (`primCallOf:`) gave 74 to 461 a launch.
 - A saving is promised only after the second-longest chain is found.
   The main session told the owner that a smaller termination suite
   would take 20 to 40 minutes off a tier; it took 10, because the
   calling-C suites are a serialized chain nearly as long, and each
   chain's span grows when the other is freed. A shard is as long as
   its longest chain; a saving is the gap to the next one.
 - A program written to show that a product does not end has its own
   Processes' ends listed first, mode by mode. The main session's had two
   modes that could not end on a fixed product (two Processes left waiting
   in the saving run; a Delay loop only the terminated Process would have
   stopped).
 - A load row that is slow is split before it is read: all parts out and
   each put back. Eight helper Processes beside a ticker, an allocator
   and two callers took 26 ms a round; alone 15 µs; only the callers made
   the difference, and the same callers made a plain Delay as slow on the
   starting commit.
 - A row that must cross a second product path is first run without the
   feature. The save from inside the helper's block could not be read
   after a restart; the same save by an ordinary Process, on the starting
   commit too, gave the same silence, so the failure was an older one of
   the path and not the feature's.
 - A saved object that names something of the old host is found by
   asking, for each registration a class makes with its host, what
   answers "already done" after a restart. `DevProtocol start` answered
   true in a resumed image because its Process existed, with its
   Semaphore registered in a host that was gone. The resume list was
   three days old; the first class that needed it was the kernel's own.
 - A count of warnings strips the compiler's colour codes first. A build
   agent's grep for `file:line:col: warning:` read 0 on a debug build with
   tests that prints 14, under either toolchain, because an escape code
   sits between the position and the word. Count on the stripped text, and
   say which targets the count covers.
 - A new way for a class to be sealed is asked at every place that
   treats a sealed class specially. Removing a class seals it (147),
   and the install primitive let a method that only sends extend any
   sealed class (9b): so a removed class took a method on its class
   side, and once the class was freed the saved image was refused at
   load. Found by a review's probe with no race at all (decision 157).
 - A list of blocks is told in a loop, never by one block calling the
   next. A promise's carriers nested so, and 40 000 calls given one
   promise killed the Process that resolved it; `SharedSignal` had told
   its waiters the same way since task groups (decision 168, the
   second reading).
 - What takes a listener away reads the state inside the lock that the
   telling sets it in. `hearNoMore:` raced with the telling of the end:
   in 20 000 rounds six blocks were never told, one was told twice and
   139 errors were signalled, any of which would have ended a
   connection's reader (decision 168, the third reading).
 - What ends a thing does not hang on a Process that can die where it
   stands. An inner call was ended by its passer's Process; when that
   died the call lived for ever, and once fixed for one finder it lived
   on when another found the dead Process first. The call itself now
   holds what must end with it (decision 168, both readings).
 - What crosses a boundary is decided by the class's identity, never by
   asking the object what it is: the object's answer is a user's code,
   and it ran inside the connection's lock (decision 168, the first
   reading).
 - A comment that says a thing never leaves a place is a claim with a
   test. "The plain promise of an answer never leaves the connection"
   was false in three ways, each found by a probe of ten lines
   (decision 168, the first reading).
 - A guard that reads as caution can be the fault. "Nobody comes in
   while a call wants its place back" kept out the one call the
   innermost waited for, and three calls stood until a limit. The
   model found it with the clause as a switch; no kept run of the
   tests had met the order (decision 173).
 - "The chain tells the line who needs whom" stood on a model's page
   through four readings. The fifth put the simplest program into the
   model with only what the kernel can tell (a call that waits for a
   call to its own object) and it stood. A sentence under "Given" is
   tried with the smallest program that leans on it (decision 174).
