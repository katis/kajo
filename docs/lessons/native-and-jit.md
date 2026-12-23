# Lessons: native code: the lowering, binding, units, the JIT, inlining

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - `@inline(__always)` did not inline the send path; `@_transparent` did.
 - `Atomic` is non-copyable, so a struct holding one inline becomes
   `~Copyable`. There is no clean way to treat a raw object header word as an
   atomic; parallel marking will need its own design.
 - Inlining moves ARC: when the poll's snapshot trigger was inlined into
   `pollSlow`, the arrays it built were retained on the poll path and `just
   arc-check` caught it. Anything that allocates Swift objects stays out of
   line from the paths the check covers.
 - A summary that classifies a field lists the field's every value first.
   `ok=-1` on a golden row means no checksum is published at that worker
   count; `--bar` read everything but `ok=1` as a failed checksum and the
   first weekly run's Mac matrix failed on 24 rows that were fine. Each
   value a writer can emit is named by the reader, and the ones it does
   not know are counted as unknown, never folded into pass or fail.
 - Generated code is compiled in pieces and its size is a bar item. One
   47 MB C file took 293 s and 7.9 GB at `-O1`; the same code in files of
   150 groups 14 to 28 s on ten cores at `-O2`. Straight-line code per
   method came to 13 to 27 MB of text per image against a 2 MB app binary;
   measure a generator's output on the largest image, not on the kernels.
 - A size lever is priced in speed before it is named the answer. The
   machine outliner halved the native module and halved its speed, and
   it hid inside `-Oz`; `-Oz` without it saved 13 percent. Measure a
   flag's parts apart, and state the rule that will choose before the
   numbers are read (`part1/rule.txt` carries its time).
 - A build phase's product is declared as its output and a change in it
   forces the link. The first native library was built and then not
   linked again when it changed; a generated project's shape is tried
   with a second, changed build as well as a clean one.
 - A list and its change event are two publications; a test that waited for
   the first reads the second with a wait of its own. The Bonjour browser
   updates its list and then posts the event, and the test's second check
   lost that gap once under the sanitizer and twelve loops.
 - A signature needs a method to be written on. 45 of the slice's 622
   restated an inherited method in a subclass and could not move inline;
   when data moves from a side file into source, count first what has no
   place there.
 - A source line number is an operand. Removing an `import` line moved a
   `fatalError`'s line, an immediate in a trap path inlined into 20
   checked functions. When the bar is "identical instruction for
   instruction", an edit keeps its file's line count or the diff is
   expected and said.
 - A faster engine is paid for by the time to make its code, and the whole
   run is what is read. The kernel's tests ran in 9.6 s on in-process code
   against 11.3 s interpreted, and the command took 15.2 s against 11.4,
   because the image's 3554 methods took 5.4 s to compile first. Read the
   wall clock of the whole command beside the engine's own number.
 - Generated code reaches its data by a relative address, so the data is
   mapped beside the code. A resume table from the ordinary heap, more
   than 2 GiB from a JIT-mapped region, failed inside the library's
   relocation with an overflow and no word of distance.
 - A library's default is in every number until someone turns it off.
   Cranelift's verifier was on, as its default, in all three experiments:
   39 percent of the lowering's time (5.42 s against 3.33 s for the kernel
   image). "Under a tenth" was the brief's starting position and nobody
   had measured it. Time a library with each of its checks off once
   before its cost is quoted.
 - A name handed to a library can panic where a refusal was expected.
   Cranelift's lookup of an unknown target panics; the boundary checks
   what it can first, catches the panic and answers a failure, and the
   refusals' test has a row for it.
 - A check of one way to load a module says nothing of the other. Every
   gate loaded the lowering's module as a dynamic library, found by its
   exported symbol; an app finds a module linked into it through a
   section, and the lowering's object has none. The gates passed and a
   Release app would have run interpreted with no word. The second reader
   found it by reading what the C generator emits beside what the
   lowering emits. When a product has two paths to one thing, a gate
   names which it took.
 - A path that is rarely taken still costs the common path its registers,
   in Cranelift as in the dispatch loop. A SmallFloat path after every
   failed SmallInteger test cost `arith` 20 to 24 percent in three shapes
   (the frame pointer moved to a callee-saved register); taken only where
   the bytecode shows a float literal, it left every other arithmetic
   byte for byte as it was.
 - A new inline path gets a counter of its own. The VM's counter of a
   path reads 0 once native code takes the path, so the one test that
   proved "the float path was taken" proves nothing under the lowering,
   and only a kernel's time says the native path ran. The review's F2 was
   this for the store; the float path was built without it a day later.
 - A geometric mean over kernels is said with and without its outlier.
   "The lowering's product is 0.89 to 0.92 of the C product's time" was
   `floats` at 0.23 to 0.28; the other eleven kernels read 0.99 to 1.02.
   When one kernel differs fourfold for a reason of its own, both means
   are printed.
 - A library's spelling of a triple is not the build system's. Cranelift
   reads triples with target-lexicon, which takes `macosx15.0` and `-sim`
   and refuses clang's and Xcode's `macos15.0` and `-simulator`; and it
   writes the object's platform from the triple, where the main
   session's facts said the object named none. Before a script hands a
   build system's value to a library, make the object for each value the
   build system will give and read it (`vtool -show-build`).
 - A second implementation is retired in commits that each still stand:
   the numbers both agree on frozen as a fixture while both still run,
   the default flipped with the old one still in the tree (the commit a
   bisect can stand on), the shared code moved with no change, then the
   removal. Each test that goes has a row first that says what it
   asserted and what holds that now; three of nine had a twin on the
   lowering already, and two broken variants the facts called the C
   generator's own were the lowering's too.
 - A channel borrowed from a library has the library's reserved values.
   Cranelift stores a source location relative to the function's first;
   purposes numbered 1 and 2 gave 1 - 2, its "no location", and six
   stores had no row. Probe a borrowed field with the values that will
   go into it and with their differences.
 - A verifier compares with what was written, not only with what would
   be right. A line whose method hashes as its group passed, though
   another request's publication had written it; the bound list keeps the
   group each publication wrote and the verifier fails any other.
 - What a check reads is read after the event that makes the check
   necessary, each time. `serviceRetired` read every worker's code epoch
   word once, at the first retired unit of its loop, and judged every
   later unit by that reading; a unit retired by a stop after the reading
   was judged by words from before its retirement. A reading taken
   outside a loop is stale for every iteration that waits. Found by the
   main session's reading; every gate, seed and sanitizer run had passed.
 - A transition that fires on an event never fires for a thing that
   starts past the event. A unit retires in the stop that empties its
   last line, so a unit with no live group never retires, and requests
   that waited for its retirement waited for good (found on Linux). List
   the states no event leads out of.
 - "Bound" is not "run natively". 30 million of the kernel tests'
   activations of methods that have native code ran interpreted, because
   a callee runs in its caller's engine. Count activations by engine,
   not methods bound.
 - A lever that moves work to the other engine is read by the crossings
   in both directions. Entering native code at every bound activation
   removed 30 million interpreted activations and made 15.5 million
   crossings back out where there were 1.8, because what native code
   then sends to is mostly unbound.
 - A form that pays where it cannot gain reads as no gain. The first
   miss-path form sent 27.5 million activations out of line and entered
   8.5; the other 19 million were sends made inside native code's own
   slow paths, where no entry happens. A counter of the declined, with
   where they came from, is read before a null result is believed.
 - A model with one of a thing cannot show what needs two. The native
   tier's model has one group a unit, so a unit that retires while its
   batch is still being published was outside it; the random programs
   with a replacing thread found it under `stopEveryPoll`. When code
   loops over N where the model has one, say which claims need two.
 - No native send is not no native code. "The Smalltalk kernels ran no
   native send and their time is the interpreter's" was read off
   `nativeSends=0`; `st-ivars` ran 26 percent faster through 22 433
   hand-overs at a poll. A sentence over three rows is read on each
   row, and an engine's share is counted at every way into it.
 - An entry into compiled code pays only when the code stays there.
   With every method compiled in the background the entry at a send made
   `st-sends` slower than interpreted: 13 million entries into a callee
   whose caller was still interpreted, each leaving at its return. Read
   the leaves beside the entries, in every mode the feature is on in.
 - A counter that is to show one Process met compiled code is that
   Process's own. Six protocol tests asserted that the VM's count of
   entries into compiled code rose after a loop was forked; with the
   tests' low thresholds 67 to 139 methods were bound by then and every
   evaluate of the session raised the count, so the tests would have
   passed with the forked loop interpreted. Whether a worker is inside
   native code is a word of the worker (its code epoch word); the main
   session's scratch patch read it and found the loops inside, 18 of 18.
   Before a counter is taken as evidence, list who else moves it.
 - Moving checks into one shared function changes their order, and the
   order is behaviour. With the JIT's settings read first, a bad
   `KAJO_JIT_TICKS` makes `kajo test`'s default fall back with a line
   where it stopped `kajo` before. When refusals move, list each one's
   outcome before and after for every caller.
 - A bar of the form "adds no more than N" is read with the base's own
   number. The JIT added no wake-up to an idle serving target, and both
   arms woke 37 times a second on a 20 ms timed wait in the target's
   main loop that is older than the module.
 - One step made into two has a state between them. The engine's word
   is the JIT's while the set-up's second half is still to run, so a
   run whose image did not load, and never ran it, says `engine=jit-hot`
   on its summary. When a step is split, list what is printed between
   the halves and what is printed when the second never comes.
 - A verifier's expectation is checked against the start too. The main
   session's rule expected an explicit `--jit hot` whose region is
   refused to stop; it goes on interpreted, since decision 98. Run the
   start's binary for what a rule expects before the head is judged by
   it.
 - An archive is stripped in the link that uses it, not on a copy.
   `strip -S` kept the lowering's eight entries and took 17 MB off; the
   generated app's link then failed on duplicate Rust symbols.
 - A share of events is not a share of time. Inlined sends were 18
   percent of the sends compiled code made in the kernel's tests and
   bought 1 percent: one
   inlined send saves about 3.7 ns, because a native send to a leaf
   method was already at most about 8 ns. Price one event on the micro kernel
   and multiply by the row's count before the row is run.
 - A tally under a key is a tally. The inlining suites took the hot
   suites' count through a shared key, and the test that reads the
   source for shared tallies does not see keys; the first tier's soak
   did.
 - When a version moves every byte of an object, the comparison is of a
   scratch build with only the versions and the new constants put back.
   `kajo aot`'s objects differed from the start's in 3.7 to 12.6 million
   bytes (the interface version, the layout hash, and so every method
   hash and the groups' order); with the versions put back they were the
   start's byte for byte. A brief that asks for "byte for byte" beside a
   version change asks for this form, and says so.
 - Compiled code may read storage of the VM that only stops write, when
   no poll lies between its loads and the storage's address is loaded
   again at every use. The class table's seven writers each run before
   the VM, after it or in a stop, so `class_of` reads it with three loads
   and no new word of the worker; the list of writers, with file and
   line, is written and committed before the read is built.
 - A suspected hazard is closed by reading the accessor it would go
   through, before it is written down. The main session read the added
   blocks' code as a header read of an unpinned object from a thread with
   no epoch word, and as a publication that skips the republication
   wait; `headerWord` reads the entry table, which is never freed, and
   the publication makes that wait for every member. Two findings that
   were not findings, each a ten-line read.
 - What compiled code has folded into it is in the method's hash, or it is
   read each time. Part 4's first closure form wrote the block method's
   oop into the code, and `nativeMethodHash` covers the literals of
   `push_lit` and `send` only; a method recompiled from the same source
   into a reused entry matched the old code, whose closures then ran a
   freed block method. When a form folds a new kind of value, the first
   question is which word of the hash changes when the value does. After
   the fix the main session listed every literal the lowering folds; the
   three left are covered.
