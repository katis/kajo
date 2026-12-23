# Lessons: hosts, shells, generated apps, Xcode, signing

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - Xcode builds every Swift package in its Debug configuration `-Onone`
   with `DEBUG`, whatever the app's settings say, so a development app got
   a checked, unoptimized VM (fib did not finish in two minutes). Only a
   package trait reaches a dependency's build, and only a package can set
   one: a generated app has a local `KajoPin` package that enables
   `KajoAppBuild`. Xcode's index-while-building refuses whole-module
   flags, so the Debug VM is still 2.6 to 4.0 times slower than Release.
   A product's build mode is decided by whoever builds it; read the
   compile line (`just new-check` does).
 - Event latency on the main thread follows its busy fraction: an event
   that falls due inside a turn waits for the rest of it. Past half busy
   the median is a waiting event; report the busy fraction with every
   latency percentile.
 - A place the host writes is decided by the host, as a secret is kept by
   it. The image passed its client's project directory to `connect`, so
   any method in a development image could have the host write class
   files anywhere the user can; the host now keeps a directory per
   target, set by host code or chosen in the host's own panel, and the
   image may only ask which it is. When an operation of a boundary takes
   a path, a name or an address from the less trusted side, ask whose
   decision it is before validating the value.
 - A row that is meant to show a cost is checked to reach the cost. The
   brief took the matrix's `local` rows as the price of the main worker's
   own collections; the only rows that fill the main worker's nursery (the
   events and hog rows, one or two flips a launch) ran `offload` only, so
   no row of the removed mode had collected on the main thread since
   module 7. A counter of the thing itself (collections on the main
   thread, flips) in every row is what showed it.
 - A library's default is run under the product's signing before it is
   counted on. cranelift-jit maps plain memory and protects it as
   executable; that ran every kernel in a plain process and is killed
   (exit 137, no message) under the hardened runtime, with or without the
   `allow-jit` entitlement. Memory mapped for JIT use with that entitlement
   runs. A brief that says "works as it is" names the signing it was tried
   under.
 - A library cross-built for another system is built in the form the
   host can make. A Rust dynamic library for Linux needs a Linux linker
   the Mac lacks; the static library needs none, and the container links
   it into a shared one with the clang it has.
 - A counter that reads 0 where it cannot be 0 is a failed read, in one
   row of fifty as in all of them. Two of 200 device launches found no
   worker thread and printed `w_cycles=0`; the table's reader took the
   zeros into its medians and the notes said "on every launch". A
   reader refuses a zero in a counter that counts work and prints how
   many rows each column used; "on every launch" is a count, made over
   the rows.
 - What a product links is read beside what its signing lets it do. The
   distributed `kajo` grew 3.1 percent by a front that its hardened
   signature refuses the memory for; the gates passed because the refusal
   is a line and a run that goes on interpreted.
 - A bar in instructions is a 1-worker bar. At 8 workers one binary's
   three launches spread 1.5 percent in instructions on `alloc` and
   `walk`; "within 0.1 percent" cannot be read there.
 - What a launch does before its window is priced before a default turns
   it on. The JIT's set-up read the image a second time and every
   method's facts before the first frame, 130 ms, and the default's rule
   failed first on that. A new step of a launch goes into the launch trace
   with its own name before it is measured.
 - A count of launches hides their order. "Five of the ten launches
   under the JIT started late" were the 5th, 13th, 21st, 29th and 37th
   of the block, every eighth, and a round of four launches put each of
   them on one arm; forty launches in another order had every eighth
   late whichever engine was asked for. Print a row's values in launch
   order, with their positions, before a count of them is given to an
   arm.
 - A default is flipped per platform where the platforms differ in what
   they carry. `hotByDefault` true on iOS would have made every launch
   there fall back with a line; the constant is true under `#if
   os(macOS)` and the test asserts it where it runs.
 - A trial uses the path the product really has. The Kajo app keeps its
   checkout under `Application Support`, a path with a space; the agent
   built the generated project over such a path, where a quoted linker
   flag held, and found on the way that `dist.sh checkout` splits one.
 - Where a build system puts code decides who finds it. With Xcode's
   debug dylib on, a force-loaded static library lands in
   `Sample.debug.dylib` and a lookup in the main executable finds
   nothing: the app fell back with `fallback=no-lowering` and ran. Read
   which file of a Debug product holds a symbol before a lookup is
   written against it.
 - Whether a cost on a short row is paid once a launch or every loop is
   read, not argued: the worker's own instruction count beside the
   compile thread's CPU. The main session suspected its rule's 0.38 s
   row of pricing a longer compile; three launches an arm said the
   worker ran 10 percent more instructions and the compile thread 6 ms
   more of a 40 ms difference. The check took a minute and came after
   a paragraph of doubt had been drafted.
 - What is paid once a launch and what is paid every loop are told apart
   by a row ten times as long, not by the compile thread's CPU. Decision
   117's "at most a fifth is once a launch" counted 6 ms of compiling
   where the last publication came 11 ms later; the long row gave both
   answers in three minutes (the forms 0.997, the special sends 1.112
   with 17.7 instructions more an iteration).
 - A bound taken from a range widens as launches are added. The rule's
   bound was half the range of the twins' launches; pooled over two blocks
   it went from 0.0163 to 0.0326 because of one launch of 3383 ms, and a
   difference of 1.8 percent in each block (1.3 to 2.6 in the five blocks of
   parts 3 and 4) read as a tie. More evidence must not make a clause looser: a bound is a
   spread that does not grow with the count (the quartiles, or a fixed
   number), and the clause for "near" says which.
 - A feature is run once through every host that ends differently. A
   fresh `kajo run`, a restarted `kajo run` and a `ShellVM` each end by
   a rule of their own; the resume list's tests used the third, and the
   fault sat in the second.
 - A prebuilt Swift framework's interface names every module it imports,
   and its client needs each one. `KajoForeign` with `import CFFI` built
   with 0 warnings and every wanted symbol, and no client could import
   it; `internal import` keeps the C module out of the interface. A
   clause for a library is "a client compiles, links and runs", shown by
   a client, never by the library's own build.
 - Two clones of one commit are one layout. A rule's control that was to
   be "two layouts of each side" held launch noise only: the binaries were
   equal byte for byte. A second layout is made on purpose (a pad that
   moves the loop) and its address is printed beside the first's.
