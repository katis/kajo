# ADR 0017: Calling C from Kajo

Date: 2026-12-16
Status: the direction is the owner's (2026-12-07, 2026-12-10 and
2026-12-11, decisions 100, 101 and 104); the points marked (main
session) are the main session's readings and the owner may reverse each.
Nothing is built yet. The design and its history are
`docs/modules/ffi.md`; the facts are `~/kajo-scratch/ffi/part2/facts.md`.

## Decision

1. **A binding is Kajo source.** One method per C function: the C name in
   a pragma, the C types in the method's typed pattern. No C and no Swift
   is written by the person who binds a library.
2. **A call is made through libffi**, built from its source inside the
   package (the owner: "libffi").
3. **A call runs on the worker that makes it**, inside the blocking
   region. Every stop of the VM waits for it. A function that may take
   long, or that must run on the main thread, gets its own kind of call
   later, declared by the author of the binding.
4. **C never holds a Kajo object.** Values are copied in before the call
   and out after it. Memory that C keeps is C memory.
5. **A C pointer may live in the heap, as a number with a stamp.** ADR
   0010 says "no native pointer in the heap", for the views, and it stays
   so for them. An `ExternalAddress` holds the address and the number of
   the launch that made it. The VM refuses an address of another launch,
   so an image saved with one in it fails cleanly when it is loaded and
   the address is used.
6. **The VM core holds no C code** (main session). The core checks and
   copies the values and keeps the table of resolved functions; what
   prepares and makes the call is handed to it by the host, as the
   compiler is handed to an app. A host that hands nothing has a VM that
   calls no C: every shell, and every app but the one of "Built", part 5.
7. **An app calls only the functions its build found in its image**; that
   is a later part ("Built", part 5, part 3). A release image calls nothing until then.
8. **A target that serves a development session calls no C unless it was
   started with `--foreign on`** (main session). ADR 0011 promises that a
   client, an agent among them, reaches no file outside the project
   directory. One call to `unlink` would end that promise, so the person
   who starts the target decides. A `kajo run` and a `kajo test` that
   serve nobody may call C on a development image.

## What no design prevents

A wrong declaration corrupts memory or ends the process. A binding is as
powerful as native code. Every wrong value that the VM can see (a String
where a number is declared, a number out of range, a stale address, a
function that does not exist) is an ordinary Kajo error raised before
the call.

## Consequences

- The package has its first C and assembly sources, third-party ones,
  unchanged and with their licence.
- Both compilers learn one pragma.
- A C function that does not return keeps a worker for good, and every
  stop with it.

## Built

Calling C, part 1 (`docs/modules/ffi-call.md`, "As built"; 2026-12-16).
Decisions 1 to 6 and 8 are built as written: a binding is a method with
`<cfunction: 'name'>` and a typed pattern (both compilers make its
primitive 173 and keep `cfunction:types:`); calls go through libffi 3.8.3
built from its source in the package (the target `CFFI`, its files
unchanged); a call runs on the calling worker inside the blocking region;
C never holds a Kajo object (every value copied into C memory and back);
an `ExternalAddress` is a number with this launch's stamp; the VM core
holds no C code (`KajoForeign`, handed over by `kajo`; no app hands it);
a serving `kajo` calls C only with `--foreign on`. Decision 7 is the next
part's: nothing in an app or a release image calls C.

The body of a binding whose primitive does not answer calls the method
itself (primitive 176), so a binding reached through super is called once;
the memory of an `ExternalBytes` is freed by whoever takes its stamp first
(primitive 177). Both came after the first hand-back, from faults the main
session found (`docs/decisions/121-calling-c-part-1.md`).

Calling C, part 2 (`docs/modules/ffi-buffers.md`, "As built"; 2026-12-16
and 17): decision 4 ("C never holds a Kajo object") is narrowed to what
moves. A byte object that is a run (32 761 bytes or more, never young,
never moved, freed only in a stop) and is not read-only reaches C where it
lies, held by the call's root for the call's length; every other buffer is
still copied, once and by words. A binding may declare a buffer's length
(`<length: #n of: #buf>`), checked before the call. An `ExternalAddress`
knows the `ExternalBytes` it was made from, and a free waits for the calls
in progress on its memory. `--foreign check` copies every buffer between
guards and reports what C wrote outside them. A worker keeps the last
binding it called. Found there and left to the next part: while one
Process stands in a C call a young collection waits for it before reusing
its eden, and a stop waits for it while parking every other Process.

Calling C, part 3 (`docs/modules/ffi-leave-vm.md`, "As built"; 2026-12-17
and 18): decision 3 ("a call runs on the calling worker inside the
blocking region") is replaced. A worker in C is away: no stop, collection,
save hold or round waits for it but the save, which waits for every call;
its stack is scanned by proxy, its epoch word is quiescent, and it comes
back through a door that waits out a stop, stores 0 then E and flushes its
caches. What C holds stays: every object argument is a root for the call,
and a direct buffer is refused to `become:`, forward and reshape. A VM
that may call C has spare workers and a watcher thread that starts one
when every runner is in C beside ready work; no more than the asked number
run Kajo code. A Process in C is not cut off by `terminate`, and a close
with a call left in C gives up after its bound and leaves the VM to the
process.

Calling C, part 4a (`docs/modules/ffi-call-price.md`, "As built";
2026-12-19): a call can leave the VM and come back with no mutex while no
stop is requested and no round is open. The worker's word (inside, away,
back, with the call's number) and the flag word are two store-then-load
pairs, seq_cst on both sides: the worker stores its word and loads the
flag; a stopper stores its bit and a round's opener its count, then each
reads the workers' words. A stopper does not wait for a worker it reads
away and waits for one it reads back; a round acknowledges a worker it
reads away by proxy with its stack scanned; the call's record is read with
no mutex, the word, the record and the word again. The young-collection
model has it, and each of its rules off breaks a claim. A call of `labs`
costs 87 to 88 ns that way against 111 the mutex way. By the part's rule it
is not the default: the aligned A/B read outside the start against itself
(`fib` at one worker, rows at eight) at equal instructions with
`interpret` identical, the rows following where the code lies; and calls
of 0 ns on eight workers at once take twice as long with no mutex, which
the mutex had been hiding. The mutex way is the default;
`KAJO_AWAY_MUTEX=0` is the fast way.

Calling C, part 4b (`docs/modules/ffi-parallel-calls.md`, "As built";
2026-12-19): calls made from several workers at once no longer write one
line every caller writes. Eight callers of `labs` contended on the
reference counts of the VM's calling-C state and of the binding's entry,
on the run slots' count and on the VM's count of calls; a call now reaches
the state through the worker unretained, uses the entry its line names
guaranteed (the table keeps every entry until the VM's end), reads the
signature as plain fields, and counts itself in its worker's own line.
`just arc-check` counts the retain and release sites of the call's
functions and fails above the number written there (none in the call
itself). One call of `labs` costs 70 ns against 114; eight callers make
their four million calls in 758 ms against 1614. The watcher no longer
gives runners in a stop for a worker that waits at its door. Part 4a's
fast way was decided again by the part's rule and taken out of the tree:
with the contention gone it scaled (eight callers as fast as one), but a
stop's time to safepoint beside eight callers read 1.91 times the mutex
way's. Every call goes away and comes back through the safepoint mutex,
which serializes parallel callers; making that cheaper is not this part's.

Calling C, part 4b's follow-up (`docs/modules/ffi-parallel-calls.md`, "The
follow-up as built"; 2026-12-20): the lock-free way is back, as the
default, with step 4 (a runner away the lock-free way is counted by its own
word, which the run slots' readers read beside the count). The rule that
took it out compared a stop's time to safepoint with the mutex way's, which
is low because its callers wait in the mutex's queue; the follow-up's rule
compared it with eight workers running plain loops, where a stop takes
7.0 ms over 80 stops against 6.1 beside eight lock-free callers. One call
of `labs` costs 55 ns against 73 the mutex way; eight callers make their
four million calls in 37 ms against 800, as fast as one caller. The mutex
way stays as a test switch, and `KAJO_AWAY_MUTEX=1` chooses it.

Calling C, part 4c (`docs/modules/ffi-views-errno.md`, "As built";
2026-12-20): the buffer code works on an object, an offset and a count,
and a `ByteSpan` (an object, a start from 1 and a size) is taken where a
binding takes a `ByteArray`, an `InOutBytes` or an `ExternalAddress`: C
gets the address of the part's first byte, copied or where it lies, a
declared length is checked against the span's size, the VM reads the
span's three slots once and holds its object by a pending root for the
call, and the copy back writes no byte outside the part. A binding marked
`<errno>` keeps the C library's errno of its own call, read in C inside the
engine's call right after the function, with errno set to 0 before it; it
is kept in the Process's record (in the record's padding) and `Foreign
errno` answers it. A plain call costs what it cost interpreted; under the
hot JIT it reads about 4 percent (2 ns) dearer, cause not established, and
calls that pass a buffer do not speed up with more workers (decision 127).

Part 4c's follow-up (2026-12-20, `docs/modules/ffi-views-errno.md`, "The
follow-up as built"): calls that pass a buffer or a span speed up with
more workers. Leaving suspects out and putting them back one at a time
named two causes: the VM's shared counters a buffer call bumped (each
worker now counts its buffers, spans and errno calls on its own line, as
it counts its calls) and the pending lock a span's root took twice a call
(each worker now owns four pending-root slots on a line of its own, stored
before the call goes away and cleared after its door, with no lock; a
fifth span takes an ordinary root). Eight callers take 1.00 and 1.11
times one caller's time for plain and span calls, where they took 9.8 and
29. `ForeignArgument` is packed back into its pre-4c 72 bytes and a call's
buffers are counted out of line: one call of `labs` costs what it cost at
the follow-up's start in each way, and under the hot JIT no more than at
308b694. Beside eight span callers a stop's time to safepoint is now what
it is beside eight plain callers (the start's span callers queued on the
lock).

Part 4d (2026-12-22, `docs/modules/ffi-main-thread.md`, with the
owner's revision 1): a binding marked `<mainThread>` is called only on the
main worker, on the process's main thread (a host may say its turning
thread stands in); sent from anywhere else it is a `ForeignError` before
C is called, and in a host that turns no main worker (`kajo run`, `kajo
test`) it is refused at its resolution. The mark only checks; it moves
nothing. `ProcessorScheduler onMainDo: aBlock` runs a block on the main
worker (primitive 27, the view call's hop) and moves the Process back by
every way out (primitive 32 in an `ensure:`). Decision 3's "a function
that must run on the main thread gets its own kind of call" is built so.
A C call made on the main worker now counts against its turn, a close
from another thread gives up on it by name instead of freeing the VM
under it, and a serving `kajo` ends on a signal while its main worker is
in C.

Part 5, part 2 (2026-12-24, `docs/modules/ffi-apps.md`, with the owner's
answers of 2026-12-23): a generated app's Mac Debug build calls C when its
project says `KAJO_FOREIGN: YES`. The setting, `NO` by default, links the
engine and hands it to `KajoApplication.main` as a value; with `NO` the
binary holds none of it. This is decision 8 for an app: the person who
builds the app decides, not the person who starts it, and nothing a session
sends, no argument and no environment variable changes it. An app with
`YES` gives up ADR 0011's promise about files for whoever holds its pairing
token. Decision 7 is narrowed by the owner's word: a Debug app finds a
function by name, as `kajo run` does; only a Release app is held to the
table its build made.

Part 5, part 3 (2026-12-25, `docs/modules/ffi-apps.md`): decision 7 for a
Release app; since part 4 on the iPhone and the iPad as on the Mac. The
build lists the functions the release image's methods bind, leaves out
those of test classes (the owner, 2026-12-24: "Leave them out"), and writes
them as references into an object the app links; a function that does not
exist fails the link by name. The host reads the table out of its own binary
and hands it to the VM, which in a release image looks a function up there
and nowhere else: a running program can add none. A host that hands no table
(`kajo` itself) has a release image that calls no C.

Structures (2026-12-26, `docs/modules/ffi-structures.md`, with the owner's
answers of that day): a structure is an ordinary object of a subclass of
`CStruct`, its fields the class's typed instance variables; `<TimeVal>` in a
binding is by value and `<Pointer[TimeVal]>` by pointer. The VM packs the
variables into the call's own memory and unpacks them after it, so no
address is in the object or in an image. The class keeps its layout as data
the image build and every definition make; the VM checks it when a binding
is resolved and compares it at every call. What the answer may need is made
before C is called. The engine takes a structure as bytes and is told its
size. A structure C keeps a pointer to between calls is not built.
