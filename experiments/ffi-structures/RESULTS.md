# Calling C, structures: the experiment

The experiment of `docs/modules/ffi-structures.md`, run on 2026-12-25 at
aa386dc2 (swift.org Swift 6.4.4; the iPhone's build by Xcode, SDK 27.3).
Throwaway code: nothing in `Sources/`, `kernel/`, `lower/` or `scripts/`
changed. It chooses neither way A nor way B; it gives the numbers. Raw
files are under `~/kajo-scratch/ffi/structures/`.

## Not met, or to know first

- Piece 3's cost of A is not one measured send from Smalltalk. The VM has
  no primitive that packs, and no file of `Sources/KajoVM/` was to change.
  A copy of the product's call with packing in it was compiled into a
  scratch copy of the module, beside its unchanged files, and called from
  a loop in Swift inside the VM. The send was added from the product's own
  row. The verdict does not lean on that sum (R4 below).
- The rule's check of that copy against the product (`foreignCallByMethod`)
  says nothing: it costs 225.9 ns against the copy's 67.3, because that way
  looks the binding up and builds arrays. What supports the copy: two more
  Int64 arguments cost 20.1 ns in it and 22.9 from Smalltalk.
- B's field is a sum too: a primitive that does next to nothing through the
  same door, and the field's body from the Swift loop.
- Not priced: a nested structure, an array field, a value that needs a
  LargeInteger or a boxed Float, several workers at once, the iPhone.

## 1. libffi and structures through the seam: right

33 structures, each passed five ways: in; out; in twice and out among
other arguments; in when one register of each kind is left; and to a
function that writes over its copy. Ten values each, compared with the same
function called from C. Then the C library's `div` and `ldiv`.

| Where | Right | Size and alignment as C's | Bytes that are no kind, refused |
|---|--:|--:|--:|
| The Mac (`seam/mac.txt`) | 167 of 167 | 33 of 33 | 15 of 15 |
| The Linux container (`linux.txt`) | 167 of 167 | 33 of 33 | 15 of 15 |
| The iPhone 13 Pro, one launch, a Release app (`iphone/run/launch.txt`) | 167 of 167 | 33 of 33 | 15 of 15 |

On the iPhone the app's own Swift called the seam, with no Kajo code
between.

By what the proposal asked for, all right in all five ways on all three:

| Kind | Structures |
|---|---|
| Integers of 8, 16, 24, 32 bytes | `i32x2` `i64x2` `i64x3` `i64x4`; also 1, 3 and 12 bytes |
| Two and four doubles | `f64x2` `f64x4`; also three, and five (past the registers' rule); one to five Float32 |
| Mixed | `i64_f64` `f32_i32` `f32_f64` `i8_f64_i16`, and one of all eleven kinds |
| Nested | `rect` (a CGRect's shape) `nested_small` `nested_tail` `nested_mixed` |
| A fixed array | `i32_u8a16` `i16a3_i8` `f64a3` `paira2` (of structures) `f64a2a2` (of arrays); 256, 1024 and 4096 bytes |

The comparison can fail: two doubles told as two Int64, the reverse, and a
Float32 and an Int32 told as two Float32 read wrong in all five ways. A
structure told with another size than C's ends the process (`nested_tail`
flattened: 16 bytes where C has 24, so C read a number as an address). The
trial now says the sizes and does not call. Under the address sanitizer,
2 000 000 random strings on the Mac and 1 000 000 in the container found no
fault, and libffi and the layout reader never disagreed on a size.

### The encoding proposed

The kinds 0 to 11 stay one byte each. Three bytes are new:

| Byte | Means | Followed by |
|--:|---|---|
| 12 | a structure begins | its fields' kinds, in order |
| 13 | the structure ends | |
| 14 | a fixed array, only as a field | its count, two bytes, the low one first, then its element's kind |

A CGRect is `12 12 10 10 13 12 10 10 13 13`; `struct { int32_t a; char
n[16]; }` is `12 5 14 16 0 1 13`. The arguments' kinds stand one after
another, so a signature with no structure is the bytes it is today.

What changes in the seam: `prepare` takes the result as bytes, not one
byte, and counts the arguments itself; `call`'s result room is the
structure's size when that is over 8; an argument's pointer names the
structure's bytes. Nothing on a call's path is an object: libffi's types
lie in the signature's one block (232 bytes for two fields; 8 more for each
number and 48 to 56 for an inner structure, so 8408 for `char[1024]`).

Why nested and not flattened: C pads the end of an inner structure
(`nested_tail`), so the flat list has another size.

Two recommendations for a build. `prepare` is told the size the VM computed
for each structure by value and refuses when libffi's differs: that
difference is what ends the process. And a structure by value is at most
1024 bytes, the call's own stack room (4096 worked; larger was not tried).
A structure by pointer needs nothing of this: it is kind 11, as today.

## 2. The layout computed once: right

`seam/Layout.swift` computes sizes and offsets from the kinds alone.

| System | Structures the same | Fields | How |
|---|--:|--:|---|
| macOS (`layouts/mac.txt`) | 24 of 24 | 147 | run, and as `_Static_assert`s with both compilers |
| iOS, a device and the simulator | 24 of 24 | 147 | `_Static_assert`s against the SDK's headers, compiled only |
| Linux (`linux.txt`) | 20 of 20 | 130 | run, and as `_Static_assert`s |

With one offset moved by one, each compiler refuses that field. Each
field's declared kind was compared with the compiler's too. Size in bytes,
and the kinds' bytes:

| Structure | Apple | Linux | |
|---|--:|--:|---|
| `timespec` `ldiv_t` `rlimit` `iovec` | 16 | 16 | alike |
| `div_t` `pollfd` | 8 | 8 | alike |
| `tm` | 56 | 56 | alike |
| `z_stream` | 112 | 112 | alike |
| `timeval` | 16 | 16 | microseconds are 4 bytes on Apple's, 8 on Linux |
| `rusage` | 144 | 144 | holds two `timeval`s |
| `sockaddr_in` | 16 | 16 | Apple's begins with a length byte |
| `sockaddr_in6` | 28 | 28 | the same |
| `addrinfo` | 48 | 48 | the name and the address change places |
| `sockaddr_un` | 106 | 110 | |
| `passwd` | 72 | 48 | three more fields on Apple's |
| `stat` | 144 | 128 | another order, other kinds |
| `termios` | 72 | 60 | |
| `statvfs` | 64 | 112 | |
| `dirent` | 1048 | 280 | |
| `utsname` | 1280 | 390 | |
| `CGPoint` `CGSize` / `CGRect` / `CGAffineTransform` | 16 / 32 / 48 | | not on Linux |

macOS and iOS are the same for all 24. Linux differs in 12 of the 20, and
in five of those the size is the same, so no check of a size finds it. The
rule for a layout is one on all three systems; the fields are not. One
declaration of such a structure is right on one system only, under A and
under B alike: the notation needs a form for each system, as `<library:>`
has. Also: C's `char` is signed on Apple's systems and unsigned on Linux.

`sockaddr_in6` holds a union, written here as the array of UInt32 that
gives its alignment; as sixteen bytes the alignment would be 1 (the offsets
happen to be the same).

## 3. What a field costs each way

The rule (`rule.txt`) was written at 14:52, before the first number. The
run: 14:57 to 15:00, the machine idle (load 1.2 to 1.9;
`mediaanalysisd` at 26 percent at the start of round 2), aligned builds,
seven rounds, each binary twice as two arms (`cost/run1.txt`, read by
`scripts/cost-read.py` into `cost/read1.txt`).

**The verdict, in the rule's words: every ratio is at most 2.00: A stands.**

S is the call with four scalars from Smalltalk, A the same with a
structure of the four, s and a the two from the Swift loop, with no send.
ns a call, medians:

| Four fields | Passed | Engine | S | A | A / S | a / s |
|---|---|---|--:|--:|--:|--:|
| Int64 x 4 | by pointer | interpreted | 86.7 | 82.1 | 0.95 | 0.93 |
| | | hot JIT | 82.0 | 77.4 | 0.94 | 0.93 |
| | by value | interpreted | 86.7 | 83.4 | 0.96 | 0.95 |
| | | hot JIT | 82.0 | 78.7 | 0.96 | 0.95 |
| Int64, Int32, Double x 2 | by pointer | interpreted | 87.6 | 80.0 | 0.91 | 0.89 |
| | | hot JIT | 83.1 | 75.5 | 0.91 | 0.89 |
| | by value | interpreted | 87.6 | 81.2 | 0.93 | 0.91 |
| | | hot JIT | 83.1 | 76.7 | 0.92 | 0.91 |

The two arms of one binary differ by at most 1.3 percent on these rows;
the rule's floor of 3 percent is the spread. No ratio is near 2.00. By a / s
the verdict holds with no send in it.

Why a structure is no dearer: an argument of its own costs about 10 ns
today (its checks, its 72-byte record, libffi's placing); each further field
costs about 2.5 to pack and 2.3 to 3.2 to unpack.

| Fields | Pack | Unpack | The call by pointer, no send | By value, no send |
|--:|--:|--:|--:|--:|
| 2 | 10.9 | 6.8 | 51.2 | 57.5 |
| 4, Int64 | 16.2 | 13.2 | 62.6 | 64.0 |
| 4, mixed | 14.4 | 10.7 | 61.2 | 62.5 |
| 20 | 53.2 | 47.9 | 144.3 | 92.2 |

A structure of four as the result, a new object: 83.2 (Int64) and 82.0
(mixed), 13 to 16 ns more than the same four scalars answering a number.

### A beside B

| ns | Interpreted | Hot JIT | |
|---|--:|--:|---|
| A reads a field (a method answering a variable) | 8.0 | 2.6 | measured |
| B reads a field | about 18 | about 22 | a send of a small primitive (12.8, 17.0) and the body (5.0 to 5.9) |
| B writes a field | about 22 | about 27 | the same and the body (9.4 to 10.3) |
| B's call, 4 fields by pointer | 66.6 | 68.2 | measured: `InOutBytes` of 32 bytes |
| B's call, 20 fields by pointer | 75.5 | 76.4 | measured: 144 bytes |
| A's call, 4 fields by pointer | 82.1 | 77.4 | as above |
| A's call, 20 fields by pointer | about 164 | about 159 | the same sum |

So a call and the reading of its fields afterwards, by those sums:

| | A, interpreted | B, interpreted | A, hot | B, hot |
|---|--:|--:|--:|--:|
| 4 fields, one read | 90 | 85 | 80 | 90 |
| 4 fields, all read | 114 | 139 | 88 | 156 |
| 20 fields, one read | 172 | 94 | 162 | 98 |
| 20 fields, all read | 324 | 435 | 211 | 516 |

B is cheaper when a large structure crosses and little of it is read: about
80 ns for one field of twenty. A is cheaper once most of the fields are
used. No JIT form for B's primitive was assumed; one could lower its row.

## 4. Where a release image could keep a layout

`scripts/image.sh`; the 24 structures as classes, `image.txt`. A release
image does keep nothing of the variables' types: typed and untyped classes
give the same bytes, and `Smalltalk typesOf:` answers nil in it. What each
place adds:

| Place | Bytes for 24 | A structure |
|---|--:|--:|
| The kinds alone, a ByteArray each | about 1400 | about 59 |
| A class-side method answering the kinds | 40 616 | 1692 |
| The same with the size and every offset | 42 672 | 1778 |
| The same with the types as Symbols | 43 032 | 1793 |
| For comparison, the types' own table in a development image | 51 032 | 2126 |

The first row is 2104 bytes for one method that answers all of them, less
the 697 characters of its source. The kinds are 256 bytes in all, 4 to 35
a structure. Nearly all of a method's 1.7 KB is the method, its source and
its records, not the layout.

**Proposed for A:** a ByteArray of the kinds in a class-side variable of the
structure's class, filled by the image build where it now skips the types
for a release image (`KernelBuilder.build`, `recordClassTypes:`), before
the seal. It is an ordinary object: no change of the image format. The VM
reads it once, when a binding is resolved, and computes the offsets then;
keeping them saves nothing a call would feel. A development image fills the
same variable when the class is defined, so both images have one way.
`kajo foreign-table` reads the bindings alone and answered the same three
functions with and without the layouts. The filling itself was not built.

A binding names its structure by a Symbol in `cfunction:types:`, so the VM
also needs the class from the name. In a release image that is one more
thing to look up or to hand to primitive 174, as `ExternalAddress` is. Not
tried.

## What surprised

- A packed structure costs less than its fields passed one by one.
- The hot JIT makes a small primitive's send dearer than the interpreter
  does: 17.0 against 12.8 ns (`Foreign errno`). Not looked into.
- Five of the twenty have one size and different fields on the two systems.

## Run again

`scripts/`: `seam.sh`, `layouts.sh` (the Mac and inside the container),
`linux.sh`, `cost-build.sh`, `cost-run.sh`, `cost-read.py`, `image.sh`,
`iphone-project.sh`, `iphone.sh`. Each says its arguments.
