# Calling C: structures (a proposal, 2026-12-25)

Status: a proposal by the main session. Nothing is built. The experiment
ran on 2026-12-25 (decision 146; "The experiment as run" below). Four
questions are the owner's (at the end); the build waits for them. The design this continues is `docs/modules/ffi.md` ("Values":
"Structures are Kajo classes that declare their fields").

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
