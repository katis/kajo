# 135. Calling C, part 5, part 1: an app calls C, the six trials

2026-12-23. Module: `docs/modules/ffi-apps.md` (the brief, "As measured"
and "The main session's check of part 1"); the results with their patches
and scripts: `experiments/ffi-apps/`. Trials only: nothing of the product
changed. Run by a build agent from 6e302d2b (commits a5d297ae, the trials;
9eeff164, the gates' result, text only), verified by the main session from
the files, with a link and two launches of its own and the Linux pieces by
hand, while the owner was at work.

The owner's three answers of 2026-12-23 (a Debug app finds C functions by
name; a project setting turns C on; Mac first) say what parts 2 to 4 build.
This part asks, in scratch copies, whether the pieces those parts need
work at all, under a rule of four verdict words written first
(`~/kajo-scratch/ffi/apps/rule.txt`).

## What is not met, first

- **The first attempt at the prebuilt frameworks reads NO.** `CFFI`
  (libffi with the engine's C) and `KajoForeign` built as static frameworks
  for macOS, iOS and the simulator with 0 errors and 0 warnings, and no
  client could import `KajoForeign`: its interface names the C module
  (`error: no such module 'CFFI'`). The agent read the rule's "something a
  client can link" as not met, the stricter reading. With `internal import
  CFFI`, one line of `Sources/KajoForeign/Engine.swift`, the second attempt
  reads WORKS-WITH.
- **The lowering's object writer cannot write a link request.** The
  `object` crate 0.40.0 reads `LC_LINKER_OPTION` and has no way to write
  it. The trial puts the load command into the written bytes (43 lines of
  Rust); the request then works for a library and for a framework
  (WORKS-WITH).
- **A link does not check the library a binding names.** A table links
  when any linked library has the function, and a request for a library
  that does not exist is ignored without a word when no symbol is missing.
- **On the iPhone the zlib binding as the author's page writes it fails.**
  `<library: 'z' macOS: 'libz.dylib' linux: 'libz.so.1'>` asks for
  `libz.so.1` there. The same function by the path `/usr/lib/libz.1.dylib`
  answers.
- **A Release app calls no C**, engine linked or not: its image is a
  release image, as today. Part 3 is for this.
- **The agent did not run the Linux gate.** The tier tool names the Swift
  tier for scripts and diff files under `experiments/`; the main session's
  prompt said to run what the tool names and also forbade Docker. The
  agent ran the other seven gates through `gates-lib.sh` and logged `linux`
  as skipped. The main session ran the tier's four Linux pieces by hand on
  9eeff164.
- **The main session began its check before the hand-back.** The agent
  ended its turn while its gates ran; the harness said "completed", and the
  main session read that as the end. The agent was continued when its
  gates ended, and removed builds while the main session launched the
  agent's app beside it. Nothing collided; it could have.
- The first frames are three launches an arm beside a busy system
  (Spotlight and photo analysis at about 1.6 cores). They say only that no
  difference shows.
- Not tried: the VM's look into a table at run time, a Release app linked
  with a table, a hardened or shipped signature, the simulator products
  run, and whether the App Store takes an app with libffi in it.

## Verdicts

| trial | verdict |
|---|---|
| T1, C in the prebuilt frameworks, first attempt | NO |
| T1, second attempt | WORKS-WITH `internal import CFFI` |
| T2, a generated Mac Debug app calls C by name | WORKS |
| T3, what it weighs | no verdict by the rule |
| T4, the table written with no C compiler | WORKS, Mac and iOS |
| T4, the link request, a library and a framework | WORKS-WITH the edited object, each |
| T5, what a table would hold | no verdict by the rule |
| T6, the iOS builds | WORKS |
| T6, one call on the iPhone | WORKS |

The starting positions of the brief: 1 and 2 right with the internal
import; 3 right for the table and wrong for the request; 4 right; 5 right.

## What the trials showed

**T2.** A generated Sample with the trial's patches: `KajoApplication.main`
takes the engine as a value, as it takes the compiler; the project has a
setting `KAJO_FOREIGN`, `NO` by default, that chooses the link flags and a
compilation condition. Four Mac products from clean, 0 errors and 0
warnings. The Debug app, launched with the trial's argument
`kajo-foreign=on`, had two classes defined and compiled over the protocol
and answered `getpid` with its own pid and `crc32` of 'abc' with 891568578.
With the engine not handed, and in the build without it, `Foreign whyNot`
says "this host calls no C (it handed the VM no engine)". No change to the
VM was needed: the functions are found by name through the loader.

**T3.** With the engine against the same project with the setting off:

| product | with, bytes | without, bytes | more |
|---|--:|--:|--:|
| Mac Debug | 11 039 424 | 10 985 712 | 53 712 |
| Mac Release | 7 698 080 | 7 627 904 | 70 176 |

With the setting off the binary has no symbol of libffi or `KajoForeign`.
First frame, ms, three launches an arm: Debug 318 to 348 with and 301 to
351 without; Release 294 to 314 with and 301 to 322 without.

**T4.** One pointer a function in a section `__DATA_CONST,__kajo_ffi`, the
symbol marked used, written by a small program over the lowering's own
object writer. Under `-dead_strip`, for the Mac and for iOS: the section
stays and each function is bound from its library; the same object without
the used mark loses the section (the control); a function that exists
nowhere is a link error that names it. Beyond the rule, a Mac program
found the table in its own image and called `crc32` through it.

**T5.** The kernel's image, its release image and the Sample's two images
hold the same 13 bindings: 11 functions, 3 libraries counting the process
itself; 4 are `LibC`'s and 9 are in the kernel's test classes; 2 cannot
link, both on purpose (`LibZ noSuchFunction`, `ForeignNoLibrary f`). The
whole list does not link; without the two it does. A release image is
built from `kernel/` whole, so it holds the kernel's tests. The Sample as
`kajo new` writes it has no binding of its own.

**T6.** Four iOS products with the engine, 0 errors and 0 warnings. One
launch of the signed Debug app on the iPhone 13 Pro: `labs(-42)` is 42 and
`getpid` is 887, the app's own pid; no frame missed of 1013; no prompt was
met. Afterwards the repository's own shell and a plain Sample were put
back on the phone.

## The gates

The Swift tier on a5d297ae, seven of its eight gates through
`gates-lib.sh`: `failed=0` in 8755 s, `leftover=0` on every gate, 0 issues
and 0 sanitizer reports, no THIN or PAST margin (clean-build 22 s,
swift-test 796, tsan-load 7071, kernel-test 142, jit-default 147, apps
181, new-check 396). The Linux pieces by the main session on 9eeff164:
`build golden kernel-test stop`, each rc 0 (`kernels=22 lowered=10
memory=10`, 300 of 300 kernel tests, 4 of 4 stops). These are the first
gates on macOS 27.3.1. `tsan-load` took 7071 s where part 4e's took 6462;
one run, not explained.

## The main session's check

Under a rule written before the agent started
(`~/kajo-scratch/ffi/apps/verify/rule.txt`):

- The diff 6e302d2b..9eeff164 touches `experiments/ffi-apps/` and
  `docs/modules/ffi-apps.md` and nothing else; the tree clean, nothing
  pushed.
- Each verdict read against its file: the framework logs (13 C compiles a
  platform, libffi's sources and the engine's among them, `BUILD
  SUCCEEDED`, no line with `warning:`), the `nm` counts, the client's
  error as printed, the launches' lines, the link errors as printed.
- T3's and T5's counts counted again from their files: the same.
- The table by the main session: the agent's objects for the Mac linked
  again with a `main` of its own under `-dead_strip`. The section is 16
  bytes with `libz/_crc32` and `libSystem/_getpid` bound; the control has
  no section; the missing function fails the link by name; the two
  request objects link with nothing on the line.
- The app by the main session: the agent's Debug app launched twice more,
  with bindings of its own. `getpid` 40025, the launch's pid; `abs: -7`
  is 7; `crc32` of 'hello' is 907060870; the same call with a declared
  length of 6 for 5 bytes is refused before C is called. With the engine
  not handed every call is the host's refusal. The token is in no kept
  file.
- The four patches apply to the commit they name, T2's after T1's, and
  all four together.
- Nothing of the agent's runs; no simulator is booted; the kept files hold
  no token and no output of `env`.
- The devices are listed "available (paired)". What is installed on the
  phone is the agent's word and its two kept listings; the main session
  launched nothing there.
- The agent's builds were read, not repeated.

The six trials took the agent 26 minutes and 64 tool calls before its
gates; the gates took 146 minutes.

## Decided by the main session (the owner may reverse each)

- Recorded and pushed as measured.
- Part 2 (a generated app's Mac Debug build calls C) is briefed from these
  results: the engine as a value handed to `KajoApplication.main`, a
  project setting off by default that links it, `internal import CFFI`,
  the two frameworks beside the others in `Prebuilt/`. By the owner's
  answer the setting is also how a Debug app says it may call C while it
  serves; the trial's launch argument is not the design.
- An iOS form of the library pragma belongs to part 4.
- How a Release app's link gets its libraries (the edited object, or a
  flag the build phase writes) and what becomes of the two bindings that
  cannot link are decided in part 3's brief.
- The scratch trees and apps (1.7 GB) stay for part 2.
- The Swift update comes before part 2's build agent.

## Recorded with it

The owner on 2026-12-23, asked "Are there updates to Swift?" and told that
6.4.4 is out while the repository builds with 6.4.2 and Xcode 27.3 ships
6.4.4: "Yeah, update Swift after". Read as: after this record, the main
session installs Swift 6.4.4 with swiftly, pulls the `swift:6.4.4` Docker
image for the Linux gate and moves the repository to it as a small module
of its own.

## Not verified

- Anything on the phone by the main session.
- The agent's framework, app and device builds (read, not repeated).
- The iOS links of T4 on a device; the simulator products run.
- Why `tsan-load` took ten minutes longer.
- The trial's Rust line by line.
