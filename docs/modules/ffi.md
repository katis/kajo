# A foreign-function interface written as Kajo only: design draft 3

## Status

A design draft by the main session, 2026-12-10, at the owner's "Yes,
start design" (decision 100). Not a brief yet: nothing is built and
nothing here is measured. The facts it rests on, each with its file and
line, are in `~/kajo-scratch/ffi/facts.md`; draft 1 was written before
them and three things changed (marked CHANGED). Draft 3 has the owner's
answers of 2026-12-10 (marked OWNER). The experiment's files are in
`~/kajo-scratch/ffi/experiment/`. Its Mac part is run (decision 101, "The
experiment as run" at the end): libffi from source gets all ten test
functions right and costs about 11 ns a call; by the letter of the rule
it is not chosen, by 2 ns on one clause, and the choice was put to the
owner with libffi recommended. The owner on 2026-12-11: "libffi" (after
"Is that 2 ns really significant?"; decisions 101 and 104). The
call is briefed as `docs/modules/ffi-call.md` (2026-12-16) with ADR 0017;
where they differ from this draft they are newer.

## The goal, in the owner's words

"I would like for it to be very easy to distribute modules binding native code as Kajo, not
with a C/Swift layer" (2026-12-07). Someone who wants zlib, SQLite or a Core Graphics call
in a Kajo program writes Kajo source and nothing else; someone who uses that binding adds a
package.

## What a binding author writes

One class per library, one method per C function. The method is its own declaration: the C
symbol in a pragma, the C types in the type syntax Kajo methods already have.

    LibZ class >> crc32: crc <UInt32> bytes: buf <ByteArray> length: n <UInt32> ^<UInt32> [
        <cfunction: 'crc32'>
    ]

CHANGED: the method has a body, with only the pragma in it. A method entry with no body
already means "a signature without a method" (Types 2), so it cannot also mean a binding.

How it compiles. Both compilers already consume `<primitive: N>` and keep every other
pragma as a literal the method carries. For `<cfunction:>` each compiler does two
small things: sets the method's primitive to the one new call primitive (172; 172 to 255
are free), and adds one literal, the pattern's types as an Array of Symbols (a compiled
method keeps no types today, and the call needs them at run time). Everything else is Kajo
code in a `Foreign` part of the kernel plus the primitive. The rule is the same in both
compilers and goes into the compilers' corpus.

The C types are Kajo classes that exist for this: `Int8` to `Int64`, `UInt8` to `UInt64`,
`Float32`, `Double`, `Bool`, `Void`, `CString`, `ExternalAddress`, and subclasses of
`ExternalStructure`. `ByteArray` and `String` as argument types mean "copied in" (and a
ByteArray declared `inout` is copied back).

Alternative not recommended: the C prototype as a string in the pragma (Pharo's way). It
is paste-from-the-header easy, but it is a second notation for types that the checker and
the browser cannot read.

## Three places a call must work

| Where | Code made at run time | How a function is found |
|---|---|---|
| Development on the Mac or Linux (`kajo run`, the tools) | allowed | `dlopen` / `dlsym` |
| A Debug app on the iPhone (interpreted) | not allowed | only what the app links |
| A Release app | not allowed on iPhone | only what the app links |

Checked on this machine: the macOS SDK ships libffi; the iPhoneOS SDK does not. The
package has no C target and no C or assembly source today.

## How the call itself is made: candidates for the experiment

1. **A cast in Swift.** On arm64 the first eight integer arguments go in x0 to x7 and the
   first eight floating-point ones in d0 to d7, independently, so one Swift function type
   with eight integers and eight doubles calls any function whose arguments fit in
   registers. No new language, nothing new to build. Does not cover: more than eight of a
   kind, variadic functions on Apple systems, structures returned in several registers or
   through x8.
2. **A small assembly trampoline in a C target** (about 30 lines per CPU): complete. The
   first non-Swift source in the VM's package.
3. **A stub per signature made by Cranelift**: at build time for an app, in memory in
   development on the Mac. The lowering already emits C-convention calls through a table,
   with integer arguments only. The fastest; the way compiled Kajo code would later call
   C with no boxing.
4. **The system's libffi**: complete, Mac and Linux only, so never the only mechanism.
5. **libffi built from its source and shipped inside the VM's frameworks** (the owner's
   pointer, 2026-12-10: upstream lists "AArch64 (ARM64) | iOS | Clang" as supported and has
   an Xcode project for iOS builds; 3.8.3 of 2026-12-04). Complete (variadics, every
   structure rule, every CPU it supports) and maintained by others, and it has a way to do
   callbacks on Apple systems, which decision 2 will want. Costs: third-party C and
   assembly in the VM's build (the same new build shape as candidate 2, and larger), a
   dependency to follow (3.8.1 fixed a use-after-free in its Darwin trampoline table), its
   licence to confirm. Trying it needs its source downloaded, which needs the owner's word.

OWNER: "I would prefer libffi for portability to other platforms later, but you can try
to convince me with real data." So candidate 5 is the choice unless the experiment's rule
(`experiment/rule.txt`, written 2026-12-10 18:39 before anything was built) says
otherwise: it gets a test function wrong, it cannot be built by the package's own build
with no configure step, it adds more than 150 000 bytes, or its overhead a call is more
than a whole empty primitive send. Candidate 3 stays the later fast path for calls from
compiled code whatever is chosen. The source is downloaded (libffi 3.8.3, the release
archive, an MIT-style licence; `~/kajo-scratch/ffi/libffi-src/`).

## Finding the function

- Development: `dlopen` the library, `dlsym` the symbol, and keep the address in the host,
  never in the image (addresses change every launch and an image is saved).
- An app: the build step reads the bindings out of the image and writes an object file
  whose only content is a table of references to the C symbols they name; it is linked
  like the native module is today. A function that does not exist is a link error at
  build time, the linker cannot strip a function the image needs, and the call primitive
  in an app accepts only entries of that table. To try in the experiment: whether that
  object can also carry the "link this library" request (`-lz`, `-framework X`) so that a
  project file never changes when a package is added.

## Values

First version: integers of 8 to 64 bits, booleans, Float32 and Double, C strings in
(copied, NUL added; a String with a NUL inside is refused) and out (copied; the type says
whether the C side's memory is freed), byte buffers copied in and out up to the short-bytes
limit, opaque pointers, small structures by value (up to 16 bytes, or up to four
floats/doubles), any structure by pointer. Structures are Kajo classes that declare their
fields; Kajo code computes the layout. Later: variadic functions, large structures by
value, unions, bit fields.

Memory C keeps a pointer to cannot be a Kajo object: every object can move or be swapped,
and nothing in the VM holds one still for a caller today. So long-lived buffers are C
memory (`ExternalBytes`, allocated and freed through the FFI itself, freed by a finalizer
if forgotten: the Ephemeron mechanism the view wrappers use).

A pointer in the image. ADR 0010 says "no native pointer in the heap"; an FFI cannot keep
that for the pointers C hands back. `ExternalAddress` holds the address and a stamp of the
launch that made it; the call primitive refuses an address whose stamp is not this
launch's. So an image saved with addresses in it and loaded later fails cleanly at the
first use and never follows a stale pointer. (The alternative, a table in the host and
small-integer handles as the views have, costs a lookup on every pointer argument.)

A wrong argument (a String where an integer is declared, an integer out of range, a stale
address) fails in the primitive before the call and raises an ordinary Kajo error. A wrong
declaration corrupts memory; no design prevents that.

## Threads and the collector

CHANGED, and the largest finding. Draft 1 said "the worker leaves the VM for the call".
The VM has no such thing for a primitive: the blocking region the host calls use covers
young collections only, and every stop-the-world (a final mark, a method install) waits
for a worker inside one. A full leave exists (`leaveVM`) but only for a worker holding no
Process. Leaving the VM in the middle of a primitive, with a Process's stack live, is a
new way of quiescing and so a new protocol with a model of its own.

So the first version has three kinds of call and no new protocol:

- **Plain** (the default): runs on the worker inside the existing blocking region. Right
  for calls that take microseconds. A long one delays every stop for its length, and the
  stop records already name the last thread to park, so a wrongly plain call is visible.
- **`blocking`** (declared in the pragma): the arguments are copied to C memory, the call
  runs on a thread of the host, and the Process waits on a Semaphore that the thread
  signals, exactly as a Delay works today. The worker runs other Processes meanwhile.
  Costs a thread hand-over per call. `errno` is read on that thread and answered with the
  result. A Process terminated while its call runs drops the result when it arrives.
- **`main`**: runs on the main thread through the hop the view wrappers use. For UIKit
  and AppKit.

Later, as its own module with a model: a real "out of the VM during a call" state, which
makes the default safe for calls of any length at about the cost of two atomic stores.

## Where a library is named (packages are deferred)

CHANGED, then OWNER. Draft 1 assumed a package could say which library it needs and a
project could add a package. Neither exists: `package.st` carries a name only, and a
generated project builds its image from the kernel and its own `src`. The owner: "I think
we want to defer all the package manager questions to much later (do we need namespaces,
etc)". So the FFI needs nothing of packages: no manifest entry, no package list.

The library is named in Kajo code, on the binding's own class, as literal data the build
step can read out of the image without running anything:

    LibZ class >> library [
        <library: 'z' macOS: 'libz.dylib' iOS: 'libz' linux: 'libz.so.1'>
    ]

and a function's pragma names the class's library (`<cfunction: 'crc32'>` in a method of
`LibZ class` uses `LibZ`'s). Binding source reaches an app the way any source does today:
it is in the project's `src`, or in a directory given to `kajo build-image --with`. How
bindings are shared, versioned and kept from clashing is the package manager's question.

## Decisions that are the owner's, each with a recommendation

1. **The first version's threading**: plain calls hold up stops for their length;
   `blocking` and `main` are declared by the binding author. Recommended: yes, and the
   real out-of-the-VM state later as its own module.
2. **Callbacks** (C calling Kajo). (Corrected 2026-12-17: the sentence that follows was too
   strong. Apple's systems do not let an app write new machine code, but libffi's ready-made
   trampoline pages, switched on in the sources we build, and Objective-C classes made at run
   time give a C function without it; not tried on a phone yet.) The iPhone cannot make a C function at run time, and
   running Kajo code inside a C call re-enters the VM. Recommended: none in the first
   version; then asynchronous ones (the C side's call signals a Semaphore, which works
   from any thread today); synchronous ones last, as their own design.
3. **Objective-C**: `objc_msgSend` is a C function, so the same call reaches it, and
   classes, selectors and method signatures are all C calls. Recommended: a Kajo package
   on top of the FFI after the first version; blocks wait for callbacks; Swift-only APIs
   stay out of reach.
4. **What an app may call**: exactly the table its build made. Recommended: yes, for
   Debug and Release apps alike. `kajo run` and the tools on a Mac may call anything.
5. **Trust in a binding package**: a binding is as powerful as native code. Recommended:
   say so, and `kajo` lists the libraries and functions a package calls.
6. **The package gap**: recommended, the least above (a library entry in `package.st`, a
   package list in a project), with a package manager left as its own later module.
   OWNER: deferred whole, "to much later". The library is named in Kajo code instead.
7. **A C/assembly target in the VM's package**, if the experiment says candidate 1 is not
   enough. Recommended: decide from the experiment.
   OWNER: libffi preferred, for portability; the experiment may argue otherwise.

OWNER on 1 to 5: "Otherwise agreed". So: three kinds of call and no new protocol in the
first version; no callbacks first; Objective-C as a package later; an app calls only its
build's table; a binding is as powerful as native code and `kajo` lists what one calls.

## Parts, if the decisions go as recommended

1. The experiment (throwaway): the call candidates, the link-time table, one call from an
   interpreted app on the iPhone.
2. The call primitive and the `Foreign` classes: scalars, strings, copied buffers,
   `ExternalAddress`, `ExternalBytes`; plain calls; development on the Mac and Linux
   (`dlopen`). The compilers' rule. A first binding as the test (zlib's `crc32` and
   `compress`), and deliberately wrong calls that must fail cleanly.
3. `blocking` and `main` calls.
4. Apps: the link-time table from the build step (read from the `cfunction` and
   `library` pragmas in the image), the app's refusal of anything outside it.
5. Structures.
6. Then, each its own decision: Objective-C as a package, callbacks, the out-of-the-VM
   state, direct calls from compiled code.

Parts 2 and 3 touch the primitives and the Processes, not the native tier's files; part 4
touches the lowering and the generator. Parts 2, 3 and 5 can take turns with the JIT parts
with little overlap.

## The experiment (`experiments/ffi/`, after the JIT agent's gates end)

The same ten C functions through each candidate on the Mac: integers; floats mixed with
integers; a Float32; nine arguments; a variadic (`snprintf`); a 16-byte structure in and
out; four doubles returned; a 32-byte structure returned; a C string out; a pointer in
and out. For each candidate: which of the ten it gets right, nanoseconds a call for a
trivial function, what it adds to the build (files, settings, bytes). Then the link-time
table: an object the lowering writes that references `crc32`, linked with dead stripping,
with and without a link request inside it. Then one call from an interpreted app on the
iPhone. The rule for choosing a candidate is written before the numbers.

## Not in this design

Calling Swift. Loading a library into an App Store app at run time. Bindings generated
from C headers (a generator can come later and would emit this same Kajo source).

## The experiment as run (2026-12-10, decision 101)

The Mac part, under the rule (`~/kajo-scratch/ffi/experiment/rule.txt`
and its addendum; the reading is `read.txt` beside it).

| Candidate | Right, of ten | ns a call, three integers | ns a call, a double and an integer |
|---|--:|--:|--:|
| A direct C call | | 1.01 | 0.88 |
| libffi 3.8.3 from source | 10 | 11.39 and 11.43 | 12.66 and 12.72 |
| The system's libffi | 10 | 14.16 and 14.22 | 13.87 and 13.62 |
| Own trampoline, arguments placed by hand | 10 | 2.20 and 3.06 | 2.28 and 2.38 |
| Own trampoline, arguments placed at run time | | 4.98 | 3.98 |
| A cast in Swift | 6 | 1.25 and 1.14 | 1.32 and 1.32 |

An interpreted Kajo primitive send costs 9.94 and 9.89 ns. libffi adds
about 33 000 bytes; its made headers are one file for macOS, the iPhone
and the simulator and its sources compile for all three with no
configure step.

By the rule's letter libffi is not chosen: its overhead on the second
function (11.8 ns) is more than a primitive send (9.9 ns). The first
function is inside the noise. The main session recommends libffi all
the same and asks the owner (the record has the reasons).

The link-time table works as "Finding the function" hoped, probed with
clang: the object keeps its reference under dead stripping, a missing
function is a link error that names it, and the request to link the
library can ride inside the object on the Mac and the iPhone. Not
tried: the lowering's object writer writing that request; frameworks.

Not run: the iPhone; libffi through SwiftPM or the frameworks spec;
Linux; the stub from Cranelift.

## The owner's word of 2026-12-17: Go's way for calls that block

Asked whether Go has a thread of its own for system calls, and told how it
does it (the call stays on its thread, the thread counts as stopped for the
collector, another thread runs the rest), the owner: "The Go approach does
sound good." So the kind "blocking, on a helper thread" above is not built:
every call is made where it is sent, and the VM does not wait for it
(`docs/modules/ffi-leave-vm.md`). And a Process that is terminated while it
is in C does not have its result dropped: it ends properly when C returns.
Calls on the main thread stay a kind of their own.
