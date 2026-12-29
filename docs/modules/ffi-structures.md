# Calling C: structures (a proposal, 2026-12-25)

Status: a proposal by the main session of 2026-12-25, then a brief. The
experiment ran on 2026-12-25 (decision 146; "The experiment as run"
below). The owner answered the four questions on 2026-12-26 ("Go with
your recommendations for the structures question"), and the build is
briefed the same day: "The build" below. Built the same day (decision
155): "As measured" and "As built" at this file's end. The design this
continues is `docs/modules/ffi.md` ("Values": "Structures are Kajo
classes that declare their fields").

## What C asks of a caller

1. **A structure by pointer, for the length of one call.** The commonest:
   `gettimeofday(struct timeval *, ...)`, `stat(path, struct stat *)`. C
   reads it, writes it, or both, and keeps nothing.
2. **A structure by value**, in or as the result: `CGRect`, `CGPoint`,
   `div_t`. The system's ABI decides which registers or which memory it
   travels in, by its fields' kinds. libffi knows the rule when it is told
   the fields.
3. **A structure C keeps a pointer to** between calls: zlib's `z_stream`.
   It has to stay at one address, so it lies in C memory.
4. **A pointer to a structure as a result**: `localtime` answers a
   `struct tm *` into memory that is C's.
5. Inside a structure: another structure, and a fixed array (`char
   name[16]`). Unions and bit fields stay later, as the design said.

Today a binding's author does all of these by hand: an `ExternalBytes`
or a `ByteArray`, and bytes read and written at offsets worked out from
the header. Case 2 cannot be done at all.

## Two ways to give Kajo a structure

Both declare the fields once, with the C types Kajo already has (`Int32`,
`Double`, `ExternalAddress`, ...).

### A. A structure is an ordinary object; the call packs and unpacks it

    Class {
        #name : #TimeVal,
        #superclass : #CStruct,
        #instVars : [ 'seconds <Int64>', 'microseconds <Int32>' ]
    }

    LibC class >> now: tv <Pointer[TimeVal]> zone: z <ExternalAddress> ^<Int32> [
        <cfunction: 'gettimeofday'>
    ]

    tv := TimeVal new.
    LibC now: tv zone: nil.
    tv seconds

- The fields are the class's typed instance variables, a notation Kajo
  has (`'firstIndex <Integer>'`). Their order is C's order.
- An instance is a plain object: its variables hold Integers, Floats,
  addresses, other structures. Methods of the class use them by name; the
  inspector shows them; the type checker reads them; an image saved with
  one loads and it is still good, because it holds no address.
- At a call the VM packs the variables into C's layout (in the call's
  own memory), and after the call unpacks what C wrote back into the
  object. A structure result is a new instance.
- `<TimeVal>` in a pattern is by value; `<Pointer[TimeVal]>` is by
  pointer, and nil is NULL.
- Case 3 (C keeps it): the structure is *bound* to C memory once
  (`ZStream newInC`), which the object then owns as an `ExternalBytes`
  owns its own. Every call that passes it packs into that memory and
  unpacks from it. C only runs during calls, so the object and the memory
  agree whenever Kajo code looks. (A library that writes the structure
  from another thread is outside this; such a field is read on request,
  `z refresh`.)
- Case 4: `^<Pointer[Tm]>` answers a new `Tm` unpacked from where C
  pointed, or nil; C's memory stays C's.

Costs: a copy of every field at each call that passes the structure,
even if one field is of interest. Many structures in one block of C
memory (ten thousand vertices) become ten thousand objects; for that a
binding keeps using bytes at offsets, as today.

### B. A structure is a view of bytes; each field is a pair of methods

    Class { #name : #TimeVal, #superclass : #CStruct }

    TimeVal >> seconds ^<Int64> [ <cfield: 1> ]
    TimeVal >> seconds: n <Int64> [ <cfield: 1> ]
    TimeVal >> microseconds ^<Int32> [ <cfield: 2> ]
    TimeVal >> microseconds: n <Int32> [ <cfield: 2> ]

- An instance holds bytes (a `ByteArray` of its own, or an address in C
  memory) and nothing else. A field's method is a primitive that reads or
  writes at the field's offset, checked against the bytes' size. This is
  Pharo's and Python's shape, with Kajo's notation for the types (the
  method's pattern, as a `cfunction` has).
- Nothing is copied field by field: a call passes the bytes as a byte
  argument is passed today. A view over C memory reads what is there now.
- Costs: two methods a field, numbered by hand; every read of a field is a
  primitive send (about 10 ns interpreted) where A reads a variable; a
  view over C memory is an address in the image, with the stamp rule and
  its "used after free" errors; the inspector shows bytes unless taught.

### What both need

- The layout by C's rule (each field at the next multiple of its own
  alignment; the size a multiple of the largest), the same on arm64 for
  macOS, iOS and Linux for the kinds Kajo has.
- The engine seam told of a structure's fields: `prepare` takes kinds as
  bytes today (`ForeignKind`), and a by-value structure needs a nested
  kind. It stays bytes: no class and no existential on a call's path.
- The layout where a release image has it: a release image keeps no
  types of instance variables (`Smalltalk`'s `classTypes` is empty
  there), so under A the image build has to keep a structure class's
  layout as data, and `kajo foreign-table` reads no more than today.
- Refusals before C is called, as now: a value that does not fit its
  field, a structure of the wrong class, a nested nil.

## The main session's recommendation: A

It is the one where the easy thing is the right thing: no address in the
image for cases 1, 2 and 4, no memory to free, no offsets or numbers
written by hand, and the type checker already reads the declaration. B's
strength (no copy, live view) matters for big blocks of C data, which a
binding can still reach with bytes. If the experiment shows packing costs
more than expected, the answer changes; the rule is written before the
numbers.

## The experiment (`experiments/ffi-structures/`, throwaway), before any build

Needs no answer from the owner: both ways need what it tries.

1. **libffi and structures through the engine's seam**, on the Mac and
   once on the iPhone: by value in and out for 8, 16, 24 and 32 bytes of
   integers; two and four doubles (the registers' rule for floats); a
   mixed one; a nested one; one with a fixed array. Right or wrong
   against the same functions called from C. How a nested kind is written
   in the seam's bytes.
2. **The layout computed once**: sizes and offsets from the kinds, against
   `offsetof` and `sizeof` from a C compiler for twenty real structures of
   the SDK's headers (`timeval`, `stat`, `tm`, `sockaddr_in`, `z_stream`,
   `CGRect`, ...), on macOS, for iOS and in the Linux container.
3. **What a field costs each way**, on aligned builds with a control:
   pack and unpack of 2, 4 and 20 fields at a call (A) against one field
   read and written by a primitive (B), interpreted and in native code.
   The rule, written first: A stays the recommendation unless a call that
   passes a 4-field structure costs more than twice the same call passing
   four scalars.
4. **Where a release image keeps a layout** (for A): what the image build
   would write, and its size for the twenty.

It hands back numbers and a recommendation for the seam's encoding. It
builds nothing in `Sources/KajoVM/` that stays.

## The experiment as run (2026-12-25, decision 146)

`experiments/ffi-structures/RESULTS.md` has all of it; the raw files are
under `~/kajo-scratch/ffi/structures/`.

- **libffi is right with structures told as bytes**: 33 structures, each
  five ways, with `div` and `ldiv`: 167 of 167 on the Mac, in the Linux
  container and on the iPhone 13 Pro, against the same functions called
  from C. Three told with wrong kinds read wrong, so the comparison can
  fail. 3 000 000 random byte strings under the address sanitizer found
  no fault.
- **The seam's encoding, proposed**: kinds 0 to 11 as now, one byte each;
  12 opens a structure and 13 closes it; 14 is a fixed array as a field,
  a two-byte count and the element's kind. A `CGRect` is `12 12 10 10 13
  12 10 10 13 13`. A nested structure is not flattened (C pads an inner
  one's end: 16 bytes flattened where C has 24). `prepare` is told the
  size the VM computed and refuses a difference; a wrong size ended the
  process in the trial. 1024 bytes as the limit by value (4096 worked).
- **The computed layout is the compiler's**: 24 real structures and 147
  fields on macOS, and for iOS and the simulator (compiled); 20 and 130
  in the Linux container. One offset moved by one is refused by every
  compiler.
- **macOS and iOS agree on all 24. Apple's systems and Linux do not**: of
  the twenty on both, 7 differ in size (`stat`, `sockaddr_un`, `passwd`,
  `utsname`, `dirent`, `termios`, `statvfs`), 2 have other offsets
  (`sockaddr_in`, `sockaddr_in6`), `timeval` has a field of another
  width, and the report names `rusage` and `addrinfo` too (not checked by
  the main session). One declaration of those is right on one system
  only, under A and under B. Question 4 below.
- **The cost, by the rule written first**: a call that passes a 4-field
  structure the A way costs 0.89 to 0.96 of the same call with four
  scalars, where the rule's bound was 2.00: A stands. Pack and unpack
  alone: 11 and 7 ns for 2 fields, 16 and 13 for 4, 53 and 48 for 20.
  The nanoseconds are an indication, not a measurement of the product:
  the VM has no primitive that packs, so the packing ran in a copy of the
  module, from a loop in Swift, and the send was added from the product's
  own row. The ratio is taken inside the copy and has room to spare.
- **Where each way is cheaper**, on those indications: A when most
  fields are read (a field is a variable: 8 ns interpreted, 2.6 under the
  hot JIT; B's is a primitive send, about 18); B when a large structure
  crosses and little of it is read (one field of twenty: about 94 against
  172 ns).
- **Where a release image keeps a layout** (for A): a release image keeps
  no types of variables (the same size with and without them), so the
  proposal is a ByteArray of the kinds in a class-side variable, filled
  by the image build before the seal: reckoned at about 59 bytes a
  structure, with no change of the image's format. Not built. A
  class-side method for each instead weighed 1.7 KB a structure.
  `kajo foreign-table` listed the same functions with and without.
- Beside the brief: each scalar argument of a C call costs about 11 ns
  today (two cost 63.8 ns, four 86.7), and a small primitive's send is
  dearer under the hot JIT than interpreted (17.0 against 12.8 ns).
  Neither was looked into. C's `char` is signed on Apple's systems and
  unsigned on Linux; Kajo's `Int8` and `UInt8` say which.
- Not priced: nested structures and array fields, a value that needs a
  LargeInteger or a boxed Float, several workers, anything on the iPhone.

## Not in the first version

Unions, bit fields, packed structures, variadic functions, callbacks,
structures past a size the experiment names, generating bindings from
headers.

## Questions for the owner

Answered by the owner on 2026-12-26: the recommendation on each of the
four. So A; `<TimeVal>` and `<Pointer[TimeVal]>`; `CStruct` and
`Pointer`; a class for each system in the first version.

1. **A or B?** Recommended: A (an ordinary object, packed and unpacked at
   the call).
2. **By value and by pointer in a pattern**: `<TimeVal>` for by value and
   `<Pointer[TimeVal]>` for by pointer. Recommended: yes; it uses the type
   notation as it is.
3. **The names**: `CStruct` for the superclass (beside `CString` and
   `CBool`; the design's draft said `ExternalStructure`) and `Pointer`.
   Recommended: `CStruct`, `Pointer`.
4. **A structure that differs between systems** (12 of the 20 tried
   differ between Apple's systems and Linux; none between macOS and iOS).
   Recommended: nothing in the first version; the author writes a class
   for each system, as for a library whose file differs, and a form in
   the notation waits for the first binding that needs it.

# The build (briefed 2026-12-26)

## What it is

    Class {
        #name : #TimeVal,
        #superclass : #CStruct,
        #instVars : [ 'seconds <Int64>', 'microseconds <Int32>' ]
    }

    LibC class >> now: tv <Pointer[TimeVal]> zone: z <ExternalAddress> ^<Int32> [
        <cfunction: 'gettimeofday'>
    ]

    LibC class >> divide: n <Int32> by: d <Int32> ^<DivResult> [
        <cfunction: 'div'>
    ]

`tv := TimeVal new. LibC now: tv zone: nil. tv seconds` answers the
time. `(LibC divide: 7 by: 2) quotient` is 3. A structure is an ordinary
object: it holds no address, an image saved with one loads, and the
inspector shows its fields. A wrong object, a value that does not fit its
field, and a structure class that changed under a binding are each a
ForeignError before C is called.

## What is known (check these before building on them)

From decision 146 and `experiments/ffi-structures/RESULTS.md`:

 - libffi is right with structures told as bytes: 167 of 167 on the Mac,
   in the Linux container and on the iPhone 13 Pro.
 - The seam's encoding that was tried: kinds 0 to 11 as now; 12 opens a
   structure, 13 closes it, 14 is a fixed array as a field with a
   two-byte count. A nested structure is not flattened. A wrong size
   told to libffi ended the process.
 - A layout computed from the kinds is the C compiler's for 24 real
   structures on macOS and for iOS, and 20 on Linux.
 - A release image keeps no types of instance variables.
 - The experiment's nanoseconds are from a copy of the module with the
   send added from another row. They are an indication. The product's
   call path has not been measured with a structure.
 - Each scalar argument of a C call costs about 11 ns today, not looked
   into.

## Starting positions (to be measured or tried; say where one was wrong)

1. **The fields** are the typed instance variables of a subclass of
   `CStruct`, in their order, those of a structure superclass first. A
   field's type is one of the integer classes, `Float32`, `Double`,
   `CBool`, `ExternalAddress`, or another structure class, which is
   nested by value. Any other type, or none, makes the class no
   structure: a binding that names it is refused with a line that names
   the variable.
2. **The layout is data the VM checks.** The class keeps its fields'
   kinds as a ByteArray in a class-side variable that `CStruct` declares.
   The image build fills it before the seal, also for a release image,
   and a development image fills it when the class is defined or
   changed. Smalltalk code can write that variable, so the VM trusts
   nothing in it: when a binding is resolved it reads the bytes, refuses
   any that are not well formed or that name more or fewer fields than
   the class's instances have variables, and keeps its own copy with the
   offsets. A wrong layout can then give C wrong values. It cannot make
   the VM read or write outside the object or outside the call's memory.
   This is a constant a class keeps, the question that is still with the
   owner for stage 1b; if no class-side state at all is the answer one
   day, the layout moves, and only `CStruct` and the image build know
   where it lies.
3. **A changed class never meets an old layout.** A structure class that
   gains, loses or retypes a variable while a binding that names it is
   resolved: the next call packs by the new layout or is refused, on
   every worker, also when another worker holds the binding cached. It
   uses what makes a cached entry stale today
   (`docs/modules/ffi-buffers.md`, part 7). At every call the object's
   class is the layout's class itself; an instance of a subclass is
   refused in this version.
4. **The notation**: `<TimeVal>` is by value, `<Pointer[TimeVal]>` by
   pointer, and nil is NULL there. `^<TimeVal>` answers a new instance.
   `^<Pointer[Tm]>` answers a new instance unpacked from where C
   pointed, or nil; C's memory stays C's. Both compilers read it the
   same and refuse the same things.
5. **Packing is the call's slow path.** A signature with no structure
   takes the path it takes today, with at most one more branch that is
   never taken. A signature with one makes one out-of-line call that
   packs into the call's own memory, before the VM is left, and one that
   unpacks after it is entered again.
6. **Nothing after the call can fail.** What unpacking may need (a
   LargeInteger, a boxed Float, an `ExternalAddress`, the new instance
   of a result) is made sure of before C is called, as part 1's rule
   says. The object is found again after the call the way an
   `InOutBytes` is: it may have moved.
7. **By pointer writes back every field** after the call, also the ones
   C did not touch. A structure object that is read-only is refused by
   pointer and taken by value.
8. **The seam** takes the encoding above. `prepare` is told the size the
   VM computed for each structure by value and refuses a difference. A
   structure by value is at most 1024 bytes; a larger one is refused
   when the binding is resolved. The fixed array, kind 14, is built and
   tested in the seam only: no notation declares one yet.
9. **Nothing of how a call leaves or enters the VM changes** (the away
   word, the run slots, the door, the stop's protocol). If the build
   finds it must, it stops there and says so: that starts in the model.

## Parts

Each part is its own commit or commits, with its tests. The agent hands
back at the end of a part when the time is short; a part half done is
not committed.

**1. Measured, nothing built.** On the product's call path, release
build: the rows the rule below compares with. A call with two and with
four scalar arguments. The by-hand way of today for `gettimeofday`: a
16-byte buffer passed and two fields read from it at offsets in
Smalltalk. A control row that this module will not touch. Interpreted
and under the hot JIT, with the method count the JIT lowered beside each
hot row. The numbers go into "As measured" here before part 2 starts.

**2. The seam and the engine**: the encoding, the size check, the limit;
tests from Swift alone, with the experiment's 33 structures as the
corpus and the functions called from C as the truth.

**3. The compilers and the verifier**: the notation in both compilers,
the same refusals, the fuzz seed.

**4. The core**: resolving a binding with a structure (position 2),
packing and unpacking by pointer and by value, results, the refusals,
position 3's staleness.

**5. The kernel and the image build**: `CStruct`, `Pointer`, the layout
filled in a development image and by the image build; a release image
and a native one call a structure binding; `kajo foreign-table` lists
what it listed.

**6. The type checker** reads such a binding and a structure's fields as
it reads any typed class.

**7. The price**: the rule's rows, then the page for the person who
writes a binding (`docs/modules/ffi-call.md`'s last section) with
structures in it, tried on a function no test uses.

Briefed after this run, each on its own: a structure bound to C memory
(`newInC`, `refresh`), a notation for a fixed array field, the iPhone, a
generated app.

## Tests (before the code where possible)

 - **The seam**: each of the 33 by value in and out and by pointer,
   against C; a wrong size told is refused and the process lives; 1024
   bytes passes and 1025 is refused; kind 14 inside a structure; bytes
   that are not well formed (a 13 with no 12, a 12 never closed, a 14
   outside a structure, an empty structure, nesting past a depth) are
   each refused. A fuzz target or a seeded loop over random bytes, with
   its run count.
 - **Each refusal**, counted in C that the function was not called: an
   object of another class; of a subclass; nil by value; nil in a nested
   field; an integer one past each kind's range at each end; a
   LargeInteger; a Float where an integer is declared and the other way;
   a read-only object by pointer; a class with an untyped variable; a
   class with a field type that is no C type; a structure over the limit
   by value.
 - **Values**: every kind at its extremes through a structure in and
   back, by value and by pointer; a result that needs a LargeInteger and
   one that needs a boxed Float; `Pointer` results that are NULL; a
   nested structure two deep; C's padding at an inner structure's end.
 - **The object moves**: a by-pointer call held in C while a young
   collection and a relocation run beside it; what C wrote is in the
   object after. With no reference to the object but the call's.
 - **Nothing fails after the call**: with the heap made nearly full
   before the call, the call is refused before C or it answers whole;
   never C called and then an error. A broken variant that makes the
   result's instance after the call.
 - **A changed class**: position 3, with a variable added, removed and
   retyped, by one worker while another holds the binding cached and
   while a call is held in C. A broken variant with no staleness. A
   layout variable overwritten from Smalltalk with garbage, with a
   shorter and with a longer list: refused at the resolve, and the VM
   reads nothing outside the object (run under the address sanitizer).
 - **First call and second call** of each shape, as part 1's rule says.
 - **An image**: saved with structure objects and a resolved binding,
   loaded, the call answers. A release image and a native image call
   `gettimeofday` and `div` through structures.
 - **Both compilers** agree on each form and each refusal; the type
   checker reads the kernel's own example.
 - New primitives take every integer of `ExtremeIntegerTests` and the
   VM's own objects, and join the list of primitives that write.
 - Each broken variant is named with the check it fails, and each new
   rule has its row in `docs/INVARIANTS.md` in the commit that adds it.
   A test built narrower than its line here is said as narrower.

## The bar

The cost rule, written 2026-12-26 before any number of the product's
path. Release builds, aligned as `docs/lessons/measuring.md` says, the
start and the final commit interleaved, medians, a control row beside
every reading.

 - **C1.** No call without a structure is slower: the two-scalar and
   four-scalar rows and a call of `labs` are each within 3 percent of
   the start, interpreted and under the hot JIT. The control moves less
   than that, or the reading is not taken.
 - **C2.** A call that passes a 4-field structure by value costs at most
   2.00 of the same call with four scalars.
 - **C3.** `gettimeofday` through a `TimeVal` by pointer, both fields
   read after, costs at most the by-hand way of part 1.
 - A reading that is not met is said first, with what was found about
   why. The rule is not changed after the numbers.

And:

 - `just arc-check` passes, and `interpret` and each checked function of
   the hot path are the start's, or each difference is named with its
   reason.
 - Both kernel test runs at `--verify-level all` right, interpreted and
   under `--jit all`.
 - Every test above exists or is named as not built, with the reason.
 - The fast gate `failed=0` on the final code commit, with the plain
   thread sanitizer and the address sanitizer over the foreign suites.
   `tsan-load`, `linux`, the apps and the devices are the night's and
   the week's, and said as not run.

## Rules of the house that bind here

`docs/PROCESS.md`'s constraints, and `AGENTS.md`'s rules for the core:
`unsafe` on every unsafe construct, no ARC traffic, class or existential
on a call's path, every call to the system through
`Sources/KajoVM/Platform/`, no oop across the host surface. From the
earlier parts of calling C: the first use of a binding is a path of its
own; a primitive that writes a slot refuses what `instVarAt:put:`
refuses; a thing is marked before it is released; nothing after a call
can fail the primitive. The trust boundary is the primitive: what
Smalltalk can write is checked where the VM reads it.

## Not in this module

Unions, bit fields, packed structures, variadic functions, callbacks,
generating bindings from headers, a form for a structure that differs
between systems (the author writes a class for each), a view of bytes
(way B).

## Deliverables

The code and its tests; "As measured" and "As built" at this file's
end, what is not met first; the author's page; ADR 0017's "Built" note;
the rows in `docs/INVARIANTS.md`; `docs/STATUS.md` and
`docs/STRUCTURE.md` where a cell or an entry point moves; the files
under `~/kajo-scratch/ffi/structures-build/`; the hand-back's map.

## Open questions (build the recommended option; decisions only)

1. Is an instance of a subclass of the declared structure accepted?
   Recommended: no in this version, refused with a line that says so.
2. Does by pointer write back when C took the structure as `const`?
   Recommended: every field is written back; a notation for "in only"
   waits for a binding that needs it.
3. Where does the layout lie in a release image? Recommended: position
   2. If it does not work with the seal, say what does and build that.
4. Is a structure result's instance made by `basicNew`, with no
   `initialize` sent? Recommended: yes; the VM sends nothing during a
   call.

# As measured

## Part 1: before the build (2026-12-26, d03eae4b)

`~/kajo-scratch/ffi/structures-build/cost/`: `part1.txt` (every launch),
`part1-read.txt`; `scripts/build.sh`, `run.sh` and `read.py` beside it. An
aligned release `kajo` of d03eae4b (swift.org 6.4.4), one worker, seven
rounds from 12:32 to 12:35 with the order rotated, the machine idle. Both
columns of a row are one binary, launched as two arms: their ratio is the
control. A value is the median over the rounds of the nanoseconds a call,
the empty loop's own launch taken away; 2 000 000 calls, the third time.
Under `--jit hot` every launch lowered 15 methods.

| Row | Interpreted | the same again | Hot JIT | the same again |
|---|--:|--:|--:|--:|
| A call with two scalars (Int64, Int32) | 63.8 | 63.9 | 63.4 | 63.3 |
| A call with four scalars (Int64 x 4) | 86.0 | 86.6 | 82.7 | 82.6 |
| A call with four scalars (Int64, Int32, Double x 2) | 84.8 | 85.1 | 82.4 | 82.7 |
| A call of `labs` | 55.2 | 54.7 | 55.4 | 54.7 |
| `gettimeofday` by hand: a 16-byte buffer, both fields read after | 443.2 | 443.1 | 432.5 | 432.6 |
| Control: `at:put:` of a byte | 8.4 | 8.6 | 14.6 | 14.6 |

So the rule's bounds are: C2, 172 ns interpreted and 165 hot (the smaller
of the two field sets decides each: 170 and 165); C3, 443 and 433. By hand
means what a binding's author writes today: twelve `at:` and their shifts,
the buffer made once outside the loop.

## Part 7: the cost rule (2026-12-26, 4159002b against d03eae4b)

`~/kajo-scratch/ffi/structures-build/cost/part7.txt` (every launch, with the
checksums and the load), `part7-read.txt`. Aligned release builds of both
commits, one worker, seven rounds from 14:43 to 14:49 with the order rotated
round by round, nothing else running. Two arms of the start's binary are the
control. The commits after 4159002b change tests, scripts and docs only:
`Sources/` and `kernel/` are the final code commit's. The structure rows and the scalar rows they are compared with come
from one binary and one launch. Medians, ns a call, the empty loop taken
away. Under `--jit hot` the launches of the rows both commits have lowered
15 methods, those with the structure rows 31.

**C1, no call without a structure is slower: met.** The final commit over
the start (the second arm of the start over the first in brackets):

| Row | Interpreted | | Hot JIT | |
|---|--:|--:|--:|--:|
| Two scalars | 0.968 | (1.012) | 0.985 | (1.006) |
| Four scalars, Int64 | 0.968 | (1.004) | 0.995 | (1.000) |
| Four scalars, mixed | 1.006 | (1.011) | 1.004 | (1.012) |
| `labs` | 0.957 | (1.002) | 0.973 | (1.002) |
| Control: `at:put:` of a byte | 0.990 | (0.999) | 0.994 | (1.000) |

The slowest is 1.006. `labs` interpreted is 4.3 percent from the start on
the fast side, outside the 3 percent read as a band; the call's middle part
is compiled in another shape since `foreignAcross`
(`foreignCallMade`'s body is 1896 instructions where it was 1976).

**C2, four fields by value at most 2.00 of four scalars: met.**

| Four fields | Interpreted | | Hot JIT | |
|---|--:|--:|--:|--:|
| Int64 x 4 | 105.8 / 84.1 | 1.26 | 108.2 / 83.0 | 1.30 |
| Int64, Int32, Double x 2 | 104.3 / 85.2 | 1.22 | 107.6 / 82.5 | 1.30 |

**C3, `gettimeofday` through a `TimeVal` by pointer, both fields read, at
most the by-hand way: met.** 164.7 against 443.2 interpreted, 134.0 against
432.5 under the hot JIT (part 1's; by hand on the final commit 436.5 and
430.3).

Read beside it, no rule's: a call by pointer of four Int64, C changing each,
164.1 and 166.1; of the mixed four 141.9 and 144.6; a structure of four
Int64 as the result, one field read, 196.8 and 179.5. By pointer costs about
60 ns more than by value: the fields written back, and the objects made
ahead of C, eight for four Int64, nearly always for nothing.

### The object code

The dispatch loop, the sends, the primitives, the safepoints, the polls, the
frames, the scheduling and the native interface are the start's: 953
functions compared, 3 differ (`disasm/final.txt`), all three the slow way of
an allocation (`Machine.allocateBytes`, `allocateSlow`, `allocateOld`): a
structure call is the first to make a byte object with something to keep, so
the compiler folds them otherwise. `just arc-check` reads no retain and no
release in a structure's call, its packing, its unpacking, what it makes
ahead and the comparison of its layouts.

# As built (2026-12-26)

## What is not met, or narrower than the brief

- A plain result beside a structure (an Int64, a Double, a String or an
  address, from a binding that takes one) is made after C, as every plain
  call's is: with no room left the Process ends after C was called. A
  structure's answer and what is written back are made before.
- A Process terminated between the two steps of a redefinition's records
  is not tried; the lock is held through them and an `ensure:` puts the
  layouts of what the image then says.
- The fuzz seed was compiled by both compilers in the corpus's test and not
  yet by the fuzzer: that gate is the night's.
- Nothing ran on the iPhone or in a generated app: each is a brief of its
  own. `linux` ran the kernel's tests of it (392 of 392) and not the Swift
  suites.

## Where a starting position was wrong, or is built otherwise

- **1, the fields**: held. A class with no variables is no structure either
  (C has no empty one), nor is one that holds itself.
- **2, the layout as data**: the class-side variable (`layout`, the only
  one `CStruct` declares) holds an Array and not a ByteArray alone: the
  bytes, then the class of each nested structure, in order. The bytes do
  not say which class a nested object must be of, and a result needs the
  class to make one. For a class that is no structure the variable holds a
  String, the reason with the variable's name: the VM knows no variable's
  name, so the words are made where the names are. And `CBool` has a byte of
  its own in a layout, 15: C's kind for it is `uint8`, and a value of true
  is not 1. The engine is told 2.
- **3, staleness**: the generation, which is what makes a cached entry
  stale today, cannot see this. Retyping a variable changes no shape and
  stops nothing: it is a store into the class. So a call with a structure
  compares: each class's variable must name the very Array the binding was
  resolved with (kept by a root, so no other Array has its oop) and the
  class must have as many variables. A binding that fails is resolved
  again, which moves the generation and so every worker's line. The layouts
  are compared twice: before what the call needs is made, and after it, for
  the making may stop.
  A redefinition changes the variables, their types and the layouts in one
  hold of the registry's lock (`ClassBuilder redefine:...methods:types:`; a
  file's types come with its variables). In it the class, its subclasses
  and every structure that holds one have no layout until the new one is
  put, so a call beside it is refused; and another Process that makes the
  layouts again waits at the lock until the change is whole. The first
  build noted a file's types in a later step: between the two the layout
  was the new variables with the old types, one nobody wrote, and it let
  the lock go between forgetting and changing (the review of 2026-12-26,
  findings 2 and 3).
  A removed class has no layout, so a binding resolved with it asks for the
  class of that name again. The table's entry holds the removed class by
  its roots until another binding is resolved, which clears every entry
  that is no longer current. When none ever is, the class stays: some
  hundred bytes for a class a programmer removed, not worth a sweep of the
  table at each removal. A release image removes none.
  With a call in C: a redefinition that reshapes the instances C will write
  into (an argument by pointer, a result) is refused with "C holds an
  instance in a call of ... (try again when the call has returned)", as one
  is whose method runs. The stop reads the calls in C themselves; a call
  takes no lock for it. A retyping is taken, and the call in C goes on with
  the layout it was made with.
- **5, the slow path**: a plain call has no branch more. A binding with a
  structure leaves at the compare a `<mainThread>` binding leaves at
  (`callArgc` is -1), for a function of its own (`foreignCallStructured`).
  What lies between the two (the held list, away, the engine, the door, the
  errno, the count) is one function compiled into both (`foreignAcross`).
- **6, nothing after the call can fail**: held, and it is what a call by
  pointer costs most by. What C will write is not known before it does, so
  for each field that could need an object one is made: two for an Int64
  (a LargeInteger of either sign), one for a UInt64, a Float32 or a Double,
  two for an address. They lie in one Array, held in the worker's own root
  slot, and are garbage when not needed. An argument by value needs none.
  The slot holds the Array from the moment it is made, not from the call:
  while the rest is made, this worker may park for another worker's stop,
  and an allocation's own `keeping:` holds nothing there (below, "Beside the
  part"). The stop verifier lets that one slot be while its worker runs a
  primitive.
- **7, by pointer writes back every field**: with one exception. An address
  C left as it was keeps its object: a new `ExternalAddress` would not know
  the `ExternalBytes` it was made from, and the memory could be freed under
  the structure. A nested structure is written into the object its variable
  names after the call.
- **4, 8 and 9**: held. Nothing of how a call leaves or enters the VM
  changed; the models are as they were.
- **The brief's example** needs a `new` that fills the fields: `TimeVal new`
  with nil in them would be refused. `CStruct>>initialize` sets each to 0,
  0.0, false or nil (an address), and makes a new structure for a nested
  one, as C's `= {0}`. A result is made by the VM and sent nothing (open
  question 4).

## The pieces

- `Sources/CFFI/kajo_ffi.c`: `kajo_ffi_prepare` reads the kinds as bytes,
  checks them, builds libffi's types in the signature's one block and
  compares the sizes.
- `Sources/KajoVM/Foreign/ForeignShape.swift`: a structure's bytes and its
  layout by C's rule; used when a binding is resolved.
- `Sources/KajoVM/Foreign/ForeignStructures.swift`: reading a class's
  layout (`foreignStructureLayouts`), the entry's plain copy
  (`ForeignStructurePlan`), the comparison at a call
  (`foreignStructuresCurrent`), packing, unpacking, the call.
- `kernel/Foreign/CStruct.class.st`, `Pointer.class.st`; `Foreign
  class>>structuresOf:` hands primitive 174 the classes (its fifth
  argument), in a release image by the same look-up by name.
- The image build sends `CStruct recordLayouts:` in every image, before the
  seal. A live definition, redefinition or removal of a structure class
  makes the layouts again (`refreshLayouts`).
- An address in a field is checked as an argument is (the launch's stamp,
  freed memory, inside its `ExternalBytes`), its memory is counted as in use
  for the call, and `free` waits.
- The memory cells of address fields are named in the call's own memory; to
  begin and to end their use an Array is made, out of line and only for a
  call that names an `ExternalBytes`' memory, as for a plain call
  (`foreignStructureUses`). The commit message of 488f6ee7 says there is
  none; that is not so.
- The checking mode (`--foreign check`) guards a structure by pointer.
- Both compilers keep `Pointer[Name]` as one Symbol in
  `cfunction:types:`. The bytecode verifier has nothing new to check: what
  a pragma says is read, and not trusted, when the binding is resolved.
- The type checker reads `Pointer[TimeVal]` as a TimeVal or nil and a
  structure's field as what its C type gives (`<Int64>` an Integer). So an
  Integer stored into a `<Double>` field has a diagnostic, though the VM
  would take it.

## What a call checks, in order

Each can refuse, and C is then not called: the layouts are the binding's;
there is room for what is made ahead (else the Process ends for want of
memory, C not called); the layouts again (making may stop the world); each
argument, its class exactly, its variables by the rules of a plain
argument; the lengths; the memory of its addresses. After C nothing can.

## Tests, by the brief's list

- **The seam**: `ForeignStructureSeamTests`: 32 structures five ways by
  value and 33 by pointer, 193 of 193 as C (the 33rd is 4096 bytes: refused
  by value, five ways); sizes, malformed bytes, 200 000 seeded random
  strings.
- **Each refusal**: `ForeignStructureTests.eachRefusalCallsNothing`, 144
  expressions twice, C's count 0; `aFieldTakesWhatAnArgumentTakes` compares
  913 values at 11 types with a plain argument's answer or refusal.
- **Values**: `everyKindByValueAndByPointer`, `structuresTwoDeepWithPadding`,
  `anAddressInAField`, `besideTheOtherArguments`, `callersUnderStress`. Each
  row runs twice: the first call of a binding goes through 176, the second
  through 173.
- **The object moves**: `ForeignStructureHoldTests.theObjectMoves` (a
  relocation; a nursery's collection), `nothingButTheCallNamesTheObject`
  (young, full and marking collections; by pointer, as the result, as a
  result by pointer; 173 and 176).
- **Nothing fails after the call**: `atTheHeapsEndNoCallIsMadeInVain` fills
  a heap with no nursery until a call ends the Process: as many answers
  kept as calls made, for a result, a result by pointer and a structure by
  pointer whose fields come back as new objects. Broken variant
  `structureMadeAfter`: one call more.
- **What is made ahead**: `whatIsMadeAheadIsHeldFromTheStart` (broken
  variant `structureHeldLate`: the slot is empty while the objects are
  made; by hand, `KAJO_STRUCTURE_HELD_LATE=1 swift test --filter
  callersUnderStress` ends on an assertion at `ObjectMemory.swift:240`);
  `aClassThatChangesWhileTheCallMakesItsObjects` (broken variant
  `structureComparedOnce`); `theVerifierStillReportsTheFifthSlot`.
- **A changed class**: `ForeignStructureStaleTests`, seven changes, directly
  and nested, with worker 1's line holding the binding and worker 2
  changing the class; four callers beside twelve changes, each
  looking at the word C read; `ForeignStructureChangeTests`, which reads
  from inside a change what a call beside it would meet;
  `aChangeOfTheClassWaitsForC`; `aLayoutOverwrittenIsRefused`. Broken
  variants `structureNeverStale` (the callers' last word is then the first
  version's) and `heldNotRefused`.
- **An image**: `aSavedImageCalls`; `ForeignStructureReleaseTests` (a
  release image, interpreted and with its own native code, through a host's
  table); `StructureTest` in the kernel.
- **Both compilers**: 15 entries of the corpus, `ForeignStructureFormTests`,
  a fuzz seed. The type checker: `testABindingWithAStructure`.
- **Primitives**: 174 has a row more in `ExtremeIntegerTests`. No new
  primitive writes a slot, so the list of those is as it was.

## Beside the part

A value that is no `ExternalAddress` where one is declared (`FT ptrecho:
Object new`) read a slot past nil when its class's chain was walked to its
end (`foreignIsKind`): an assertion in a debug build, a word of the next
object in a release build. Fixed here, with two rows in
`eachValueAtItsEdges`.

Found and not fixed: `Machine.allocate(..., keeping:)` holds its object in
a stop this worker makes, and not in one it parks for while it allocates
(`stopWorld(retry: false)` parks and answers false; nothing names the
object to the other stopper). The first form of this part lost its Array so
(`callersUnderStress`, "scavenge", an assertion). `doesNotUnderstand:` makes
its Message so: with a scavenge at every allocation and six workers, `e
message arguments` was another object in a third of 2400 sends; with one
worker, or without the stress, in none
(`~/kajo-scratch/ffi/structures-build/keeping-probe*.txt`).

## The gates (43f04fb2, the final code commit)

`~/kajo-scratch/ffi/structures-build/`: `check-2/gates.log`, 21 gates,
`failed=0` in 3274 s, `native-cc` and the other native gates among them (owed
by the changed size ceiling: the kernel's native text grew 2.0 percent);
`arc-check.txt`; the kernel's 392 tests at `--verify-level all`, interpreted
and under `--jit all` with 5168 methods lowered (`kernel-verify-*.txt`).

Under the sanitizers: every foreign suite once, the address sanitizer on
903abb31 (`asan.txt`) and the thread sanitizer on 037ba51c (`tsan.txt`), no
report in either; one test of this part failed in each, both faults of the
test (work that ran out its bound; a method that named the class another
test removes). The structure suites again on 43f04fb2, both clean
(`thread-structures-final.txt`, `address-structures-final.txt`): 30 tests
under the thread sanitizer, four now left to its weekly run, and all 34, the
overwritten layouts among them, under the address sanitizer. The first run of the
gate failed on two tables of tests (`check/`), fixed in 8ccfff6b.

## Since `start-over-bound.md` (2026-12-29)

- What a call makes ahead is made in one go: an allocation that parked goes
  on, and the call starts over once with the Array of all of them. After a park
  the layouts are compared again before each instance is made.
- The instance walks do not answer that Array, from its making to the call's
  end. Until then `Array allInstances` could answer it while C ran.
- The cells of the `ExternalBytes` the address fields name are kept in the
  call's own memory; the Array holds them and is not read back.
- A number made ahead gets C's value by a checked store. The raw store it had
  was lost when the number, old by a collection in the call, was being
  relocated as C returned (`aNumberMadeAheadMovesWhileCHolds`).
