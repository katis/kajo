# Lessons: calling C: bindings, buffers, workers in C, the watcher

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - A fault that goes away when a trace is added is a fault of the code the
   compiler emitted. The trace build of the unchanged serve command ended
   on every signal. Suspect a lifetime or an order before the mechanism
   the trace was to show, and probe the mechanism in a program of twenty
   lines: 32 of 32 signal sources fired where the brief said none would.
 - A check by hand is the check a last commit skips. The late-binding
   check on the twelve kernels ran on the commit before the final one,
   which changed the publisher; the tier ran no gate that calls it. What
   a tier does not run is run again on the final code commit, by the
   agent or by whoever verifies.
 - A design draft is written after its facts file. The first draft of
   the foreign-function interface said a worker leaves the VM for a
   call, a binding is a method with no body and a package names its
   library; the code has no such leave for a primitive, a method with no
   body already means a signature, and no package manifest exists.
 - A row whose inputs are fixed at compile time is a floor, not a price.
   The own trampoline's 1.3 ns over a direct call had its arguments
   placed by hand; placed at run time from a signature, as libffi places
   them, it was 3 to 4 ns. Give the cheap arm the work the dear one does
   before the two are set side by side.
 - A first call is a path of its own. Every test of the C bindings called
   a plain binding twice or more; the first send of an overridden one ran
   the override twice and answered wrong. Where a call resolves something
   on its first use, each test shape (super, `perform:`, two workers at
   once, a removal) is run on the first use and on the second, and both
   answers and the count are asserted.
 - "Nothing I can do" is a sleeping state, not work. With the spares used
   up the watcher still had "work waits beside a call" and looked every
   half millisecond: 1214 looks in a 2 s run. A helper's wait is timed only
   while a look can change what it does.
 - A counter of an episode is bumped by whoever evaluates the condition.
   Counted only in the watcher's own looks, "spares exhausted" read 0 when
   the last call went away after its last look.
 - A price read on one worker is one worker's. A C call cost 111 ns in
   every row of four parts, and eight workers calling at once take three
   times what one worker needs for the same calls: no row had two callers.
   What a program can do from every worker at once has a row at 2, 4 and 8
   workers in the part that first prices it.
 - A restore of an earlier commit loses what the removing commit added
   beside the removal. 6aa3361 took the lock-free way out and in the same
   commit made the watcher wait 5 ms in a stop; f0433ca restored whole
   would have dropped the 5 ms. Before a restore, read the removing
   commit's diff for every hunk that is not the removal, and list each
   hunk where the restored tree differs from the old one, with its reason.
 - errno after a call that succeeded is the C library's business:
   `usleep` leaves 60 on the Mac. The verifier's program expected 0 and
   was wrong 40 000 times; a test of an error number uses calls whose
   number was read in a run first, and the page that documents `Foreign
   errno` says it means something only after a failure.
 - A count of observations in a row is tried under the slowest build
   before it is kept. W first counted looks in a row that found every
   runner in C; under the sanitizer and twelve loops a loop's own Kajo
   code took enough of each iteration to break the row, and two loopers
   made 712 and 1778 calls between two rounds. Counting since work began
   to wait held, at the price of acting for work that waited in pieces.
 - The cheapest candidate changed nothing on the path it fixes. A clock
   read after every call cost 34 to 36 instructions a call and 64 polls
   charged a call 22 to 27; the watcher, which already looked at that
   path every half millisecond, cost a call nothing and was the only
   candidate to pass. Before a check is added to a hot path, ask what
   already watches it.
 - A run that ends with a thread still in C prints no counters at its
   end. The `--jit all` launch that was to show compiled code ended on
   SIGTERM with its main worker asleep in C and read `jitLowered=-`. A
   launch whose end line is evidence ends in order.
 - A pragma with a form for each system has systems it does not name.
   `<library: 'z' macOS: ... linux: ...>` gave the iPhone the Linux name.
   When a table has a row for each platform, list the platforms the
   product runs on and say what each one gets; the device said so in one
   launch, before anything was built on the form.
 - A link request is not a check. The linker ignores a request for a
   library that does not exist when no symbol is missing, and binds a
   function from whichever linked library has it. A table can promise
   that a function exists, not that it comes from the library its
   binding names.
 - A cache told stale by "the object is another one" is only as good
   as every place that replaces the object: list them and test each.
   A binding's structure layout had three gaps in the kernel's code:
   a removed class kept its layout, a file's variables changed a step
   before its types, and the lock was let go between forgetting and
   changing (decision 155). The fix is one hold of one lock over the
   change, its records and the new layout.
