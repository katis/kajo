# Calling C from an app: what the trials found

2026-12-23, on 6e302d2b, by a build agent. The plan is `DESIGN.md`; the
rule that gives the verdicts is `~/kajo-scratch/ffi/apps/rule.txt`, my
readings of it `~/kajo-scratch/ffi/apps/part1/rule-readings.txt`. Files
named below without a path are under `~/kajo-scratch/ffi/apps/part1/`.

macOS 27.3.1, Xcode 27.3 (27C47, Swift 6.4.4), swift.org Swift 6.4.2 on
PATH, Rust 1.100.1, an iPhone 13 Pro (`tools.txt`).

## What is not met, said first

- **No clause of the rule is unmet at the second attempt**, but T1's first
  attempt reads NO: the frameworks built, and no client could import
  `KajoForeign`.
- **The object writer cannot write a link request.** The request in T4 is
  put in by editing the bytes it wrote.
- **A link does not check the library a binding names.** A table links
  when any library the app links has the function; and a request for a
  library that does not exist is ignored without a word when no symbol is
  missing (`mac request-missing-library: rc=0`, `t4/links.txt`).
- **On the iPhone a binding of zlib as the author's page writes it
  fails**: `<library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>` asks
  for `libz.so.1` there. The same function by the path
  `/usr/lib/libz.1.dylib` answers.
- **The Release app calls no C**, engine linked or not: its image is a
  release image (as today; a reading, not a clause).
- T3's launches ran beside a busy system (Spotlight and photo analysis at
  1.6 cores at the start, `t2/beside.txt`); three launches an arm say no more than
  that no difference shows.
- The table's use at run time by the VM was not tried, no Release app was
  linked with a table, and nothing says whether the App Store takes an app
  with libffi in it.

## Verdicts

| trial | verdict | shown by |
|---|---|---|
| T1, first attempt (`import CFFI`) | **NO**: `error: no such module 'CFFI'` when a client imports the framework | `t1/attempt1-dist.log`, `t1/read1.txt` |
| T1, second attempt | **WORKS-WITH** `internal import CFFI` in `KajoForeign` | `t1/attempt2-dist.log`, `t1/read2.txt` |
| T2 | **WORKS** (over T1's second attempt) | `t2/builds.txt`, `t2/launch-*.txt` |
| T3 | no verdict: 53 712 bytes in Debug, 70 176 in Release | `t2/sizes.txt`, `t2/frames.txt` |
| T4, the table | **WORKS**, Mac and iOS | `t4/links.txt` |
| T4, the request for a library | **WORKS-WITH** a load command put into the written object | `t4/links.txt` |
| T4, the request for a framework | **WORKS-WITH** the same | `t4/links.txt` |
| T5 | no verdict: 13 bindings, 2 cannot link | `t5/sample-release.txt`, `t5/links.txt` |
| T6, the builds | **WORKS** | `t6/builds.txt` |
| T6, the call | **WORKS** | `t6/call.txt`, `t6/call-console.log` |

T1's first attempt met the rule's counts and symbols; I read "something a
client can link" as not met, since no client compiles. That is the
stricter reading.

## The starting positions

1. `CFFI` and `KajoForeign` as static frameworks for three platforms, 0
   warnings, libffi unchanged: **right with** the internal import (one line
   of `Sources/KajoForeign/Engine.swift`). The builds alone needed nothing
   but the two targets.
2. A Swift framework that imports a C module can be a prebuilt binary
   target when the import is not public: **right with** the same line, and
   the condition in it is the point: with the plain import it is not.
3. The object writer can write the used table: **right**. A link request:
   it cannot (the `object` crate 0.40.0 reads that load command and has no
   way to write it).
4. libffi's arm64 code makes a plain call on an iPhone: **right**.
5. Under 150 000 bytes in a Mac Debug app: **right** (53 712).

## T1. C in the prebuilt frameworks

`patches/t1-frameworks.diff`. Each of the four builds reads exit 0, 0
errors, 0 warnings in both attempts; the logs hold no line with `warning:`
at all, with Xcode's default C warnings on and none turned off.

What it took: a target `CFFI` whose six sources are named one by one (libffi
has three files called `ffi.h`, and a header in the project would be copied
into the framework), its four header search paths, quoted because the
checkout's path has a space; a module map of one line that `dist.sh` writes
beside the project for `KajoForeign`'s import; both names in the scheme, in
`dist.sh`'s lists and in `Prebuilt/Package.swift`. `CFFI.framework` ships no
header and no module.

What a client must see of `CFFI`: with `import CFFI` its module map and
header (shown them, the client compiles); with `internal import CFFI`
nothing, only the library at the link. The compiler that built the
frameworks and PATH's toolchain both compile and run the client.
`CFFI.framework`'s library is 53 384 to 53 488 bytes a slice,
`KajoForeign`'s 8 224 to 8 552.

## T2. A generated Mac app calls C

`patches/t2-engine-in-an-app.diff`: `KajoApplication.main` takes the engine
as a value, as it takes the compiler; the project has a setting
`KAJO_FOREIGN`, `NO` by default, that chooses the link flags and a
compilation condition; `KajoForeign` is a `link: false` product. The
checkout stands under `a checkout/Kajo`. Four products from clean, each 0
errors and 0 warnings.

One Debug launch with `kajo-foreign=on` (the trial's argument, not a
design), pid 14564, two classes defined and compiled over the protocol:

    Foreign whyNot -> nil
    OverC getpid -> 14564
    OverZ crc32: 0 bytes: 'abc' length: 3 -> 891568578

The refusals, each as `Foreign whyNot` says it:

| launch | answer |
|---|---|
| the same binary, engine not handed (`kajo-foreign=none`) | this host calls no C (it handed the VM no engine) |
| the `KAJO_FOREIGN=NO` build | the same |
| the same binary, no argument | a serving target calls no C unless it was started with kajo-foreign=on |
| Release, engine linked and handed | a release image calls no C |
| Release, `KAJO_FOREIGN=NO` | a release image calls no C |

A Release app builds with the bindings in its image and every call is a
`ForeignError` with that text. The functions are found by name through the
loader; no change to the VM was needed.

## T3. What it weighs

The control is the same project and checkout with `KAJO_FOREIGN=NO`.

| product | with, bytes | without, bytes | more | `ffi=` | `KajoForeign=` |
|---|--:|--:|--:|---|---|
| Mac Debug | 11 039 424 | 10 985 712 | 53 712 | 5 / 0 | 22 / 0 |
| Mac Release | 7 698 080 | 7 627 904 | 70 176 | 5 / 0 | 22 / 0 |

First frame, ms, every launch (one warm-up an arm before, in
`t2/frames.txt`; thermal state 0 throughout):

| product | with | without |
|---|---|---|
| Mac Debug | 347.9, 322.9, 318.0 | 350.7, 301.4, 332.9 |
| Mac Release | 293.7, 314.1, 294.6 | 303.3, 321.7, 300.5 |

For reference, the Sample of the unpatched commit (without the trial's three
classes): 10 981 376 bytes in Debug and 7 608 704 in Release
(`plain-app/sizes.txt`), so what the off setting carries, the parameter and
the three classes, is 4 336 and 19 200 bytes.

## T4. The table with no C compiler

`patches/t4-foreign-table.diff` is a small program over the lowering's own
object writer; `scripts/t4-links.sh` links what it writes. One pointer a
function in `__DATA_CONST,__kajo_ffi`, the symbol marked used. For the Mac
and for iOS alike, under `-dead_strip` beside a `main` that calls nothing:

| object | link | section | binds |
|---|---|--:|---|
| the table (`-lz` on the line) | rc 0 | 1 | `libz/_crc32 libSystem/_getpid` |
| the same without the used mark | rc 0 | 0 | none (the control) |
| a function that exists nowhere | rc 1 | | `"_kajo_no_such_function_anywhere", referenced from: _kajo_ffi_table` |
| the request `-lz` inside, none on the line | rc 0 | 1 | as the first |
| the request `-framework Security` inside | rc 0 | 1 | `Security/_SecRandomCopyBytes` |
| both, in an archive, force-loaded | rc 0 | 1 | all three |

The request is 43 lines of Rust that put an `LC_LINKER_OPTION` after the
written object's load commands and move the file offsets behind it;
`otool`, `nm` and `objdump` read the result. No project file changes per
binding. `libtool` warns that such an object "has no symbols"; the archive
links all the same.

Beyond the rule: with the names in a second section, a Mac program finds
the table in its own image as an app finds its native module, and calls
`crc32` through it (`t4/read.txt`).

## T5. What a table would hold

`patches/t5-bindings.diff` adds a scratch command that lists the methods
with primitive 173 of an image, read as `kajo aot` reads one. The release
image is built from `kernel/` whole and the project's `src/`, so it holds
the kernel's tests. The kernel's image, its release image and the Sample's
two images give the same 13 lines.

| class | bindings | library | whose | cannot link |
|---|--:|---|---|---|
| `LibC` | 4 | the process | the kernel's (`ExternalBytes`) | |
| `LibZ` | 5 | `z` | the kernel's tests | `noSuchFunction` (`kajo_no_such_function`) |
| `ErrnoProbe` | 2 | the process | the kernel's tests | |
| `MainThreadProbe` | 1 | the process | the kernel's tests | |
| `ForeignNoLibrary` | 1 | `kajo-no-such-library` | the kernel's tests | `f` |

13 bindings, 11 functions, 3 libraries counting the process itself, 9
bindings in the kernel's test classes, 2 that cannot link, both there on
purpose. The Sample as `kajo new` writes it has none of its own. Each
binding was linked alone, for the Mac and for iOS, with the same answer.
The whole list does not link; without the two it does.

## T6. The iPhone

Four products with the engine, 0 errors and 0 warnings, 5 `ffi` and 22
`KajoForeign` symbols each: Debug for a device (in `Sample.debug.dylib`)
and for the simulator, Release for both. The simulator products were not
run.

One launch of the signed Debug app on the iPhone 13 Pro, the setting on in
the project file, `kajo-foreign=on`:

    mode=app run=foreign linked=1 handed=1 said=on pid=887
    transcript: trial labs(-42): 42
    transcript: trial getpid: 887
    transcript: trial crc32(abc) by path: 891568578
    mode=app run=frames ... frames=1013 expected=1013 missed=0

No prompt was met. Afterwards the repository's own shell was built and
installed again, and the plain Sample over the trial's (`t6/shell-build.out`,
`t6/plain-sample.out`, `t6/apps-after.txt`).

## What each of the owner's three answers costs to build, as found

1. **By name in a Debug app**: nothing in the VM. The iPhone needs a form
   of the library pragma for iOS.
   **The Release table**: a list of the image's bindings (about 50 lines),
   the table (about 30) and its link request (43), a rule for the two that
   cannot link, and the VM's look into the table in place of the refusal,
   which was not tried.
2. **The setting**: five project settings, one flag on each of four link
   lines, one condition on each of two targets, about ten lines of the
   generated Swift, one parameter of `KajoApplication.main`. Off, the app
   has no symbol of it.
3. **The iPhone**: the frameworks and the project's target took nothing of
   their own.

## The gates

The tier tool names the Swift tier for this directory's scripts and diff
files. On a5d297ae seven of its eight gates ran, `failed=0` in 8755 s
(`check/gates.log`); `linux` was left out, because the part's prompt forbids
Docker, so they ran through `gates-lib.sh` and not through `just check`.

## Run again

`scripts/`: `t1-read.sh`, `make-project.sh`, `build-mac.sh`,
`build-ios.sh`, `t2-debug.sh`, `t2-release.sh`, `t3-frames.sh`,
`t4-links.sh`, `t4-read.sh`, `t5-link-each.sh`; `sample/` holds the three
classes added to the Sample. Each patch names the commit it applies to.
