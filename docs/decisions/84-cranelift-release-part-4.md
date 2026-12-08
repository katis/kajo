# Release with Cranelift, part 4: a generated Release app ships the lowering's code

The owner's order after decision 83 ("Remove anyway"): part 4, then part
5. Built 2026-12-08 by a build agent from
`docs/modules/cranelift-release-part-4.md`, whose "As built" section holds
the tables; verified by the main session from its files. Starting commit
4fac14e, final code commit 9fb4862. The core tier ran on a449b31, which
differs from 9fb4862 in one doc file: `failed=0`, 21 gates, 10 095 s
(`~/kajo-scratch/cranelift-part-4/check/gates.log`). The rule's copy is
timed 12:41:07, one minute before step 1's first file; the choice
(90bea18) is committed before step 3's first commit (d6e53f3).

Since this part a Release build of an app made by `kajo new` gets its
native module from the lowering (`kajo aot --producer cranelift`), one
object per architecture for the triple Xcode builds for, archived by
`libtool`. No C compiler runs over generated code in the app's build
phase, in the shells' image phase for `native=1`, or in the dmg's `kajo`.
Nothing in `lower/` changed. `kajo aot`'s default producer is still the C
generator; that is part 5.

## Not met and not verified, said first

- **The distributed `kajo` is 7 697 616 bytes against 3 883 608.** The
  lowering is linked into it. The rule's signing clause decided so, by
  its stricter reading (below); the other reading would have shipped a
  library of 3 631 648 bytes beside a `kajo` of the old size, so the
  dmg carries the lowering's bytes either way.
- **The scratch dmg was signed with the Apple Development identity
  only.** The Developer ID signature needs Apple's timestamp server and
  no network was used; no notarization, no tag, no upload. With the
  Developer ID identity only a copy of `kajo` and of the library were
  signed, for probe 2.
- **No Swift test runs the linked `kajo`.** `DistributionTests` reads
  `scripts/dist.sh` for the link line and its check. The linked binary is
  made by `dist.sh` alone and is run by `new-check`
  (`kajo_lowering_entries=2`, `copied_checkout_lowering=linked`) and by
  `dist.sh`'s own two checks. `dist.sh`'s checks are log lines: a `kajo`
  that did not lower would be said in `dist.log` and the dmg still built
  (as its `kajo test` check has always been).
- **The Mac's first-frame block ran at thermal state 1 ("fair")** on all
  30 launches, and the machine's load average read 5.1 at its start (the
  builds before it) and 1.7 at its end. On the Mac the lowering's arm was
  the slowest in both of its blocks (block medians 277.9 and 271.8 ms;
  off 257.2 and 264.5; the C module 263.7 and 250.6). The clause is met
  with 7.6 ms to spare; that the lowering's module costs the Mac's
  launch more than the C module's is one block's reading.
- Not verified: why the Sample images of the lowering's project and of
  the C producer's project differ by hash (two `kajo` builds of the same
  kernel sources; the scratch builds are removed). The devices' state is
  the agent's word and `shells/restore.txt`: both hold the repository's
  plain shell and the Sample. The Developer ID path of a whole dmg. A
  frames window longer than 10 s in a Release app.
- The iPhone's matrix in the tier ran hot again (of its thermal fields
  314 read "serious", 200 "fair", 194 "nominal"), and one `mainload` row
  under `young=stw` missed 1 frame of 1200 behind a 13.88 ms scavenge
  stop. The size part's matrix had two such rows (1 and 3 frames). It is
  now seen in two matrices in a row, in the oracle mode only.

## The choice (step 2)

- **The dmg's shape: the lowering linked into the distributed `kajo`.**
  Probe 2: a hardened `kajo` and `libkajo_lower.dylib` beside it, both
  signed as `dist.sh` signs. With the Developer ID identity and with the
  Apple Development identity `kajo` loads the library. Signed ad hoc,
  dyld refuses it ("mapping process and mapped file (non-platform) have
  different Team IDs"). `dist.sh` signs ad hoc when
  `KAJO_SIGN_IDENTITY=-`. The rule said "every signing mode `dist.sh`
  has" and that a clause read two ways is read the stricter way: ad hoc
  counts, so the lowering is linked in. The other reading (only the
  identities `dist.sh` picks itself) would have shipped the library. No
  entitlement was added.
- **The object's platform comes from the triple.** Probe 1: Cranelift's
  object backend writes `LC_BUILD_VERSION` from the triple (IOS 18.0,
  IOSSIMULATOR 18.0, MACOS), and the linker took each object with no
  message. But the library that reads triples refuses clang's and
  Xcode's spellings: `macos15.0` and the suffix `-simulator` are no
  triple to it; `macosx15.0` and `-sim` are. `kajo aot --target` maps the
  two in Swift. The main session's facts had said the object names no
  platform; that was wrong.
- **`new-check`'s stale module without C**: the last build's library with
  the lowest bit of its layout hash flipped. The hash's first word is 16
  bytes after the magic `KAJONATV`, which the archive holds once (the
  step fails if it does not).

## What was built

- `Sources/KajoAOT/Lowering.swift`: `AOTLowering.entry` answers where the
  lowering is, in order: the library `KAJO_LOWER_LIB` names, the lowering
  linked into the running executable (`isLinkedIn`: the two entries
  found by `dlsym` on the main image), the library beside the
  executable's real path or under its `.build/lower/release/`. `notFound`
  names every place it looked. `loweringTriple` maps the two spellings.
  The `kajo aot` line ends `lowering=linked|library`.
- `Sources/KajoVM/Native/NativeBinding.swift` (`nativeMainImageSymbol`)
  over `NativeLoading.mainImageSymbol` in both systems' platform files.
- `Sources/KajoGenerator/Templates.swift` and the fixture: the generated
  `scripts/build-native.sh` names no clang, no C file and no generator
  option (`nativeAOTOptions` is empty, `nativeCFlags` is gone). Its cache
  key holds the image, `kajo`, a library the lowering could come from,
  the options and the target.
- `scripts/dist.sh`: `build_cli` builds the checkout's own crate through
  its `scripts/lower-build.sh host`, links `libkajo_lower.a` into
  `Prebuilt/bin/kajo` with `-force_load` and `-u` for the two entries,
  and fails unless the copy exports both. Step 8 has two more check
  lines. `Package.swift` is unchanged: the package's `kajo` still loads
  the library.
- `scripts/new-check.sh`: each Release row names its platform by `vtool`
  and fails on the wrong one; `macos-release` adds `c_files`,
  `clang_or_c_in_script`, `kajo_lowering_entries` and
  `copied_checkout_lowering`; the stale row as above.
- `apps/Shared/build-images.sh` and `Sources/KajoShellCore/Runtime.swift`:
  with `KAJO_SHELL_AOT=1` each bundled image's module is the lowering's
  for the platform being built, made into a dylib by the linker alone
  (`<image>.native.dylib`, bound by `native=1`); the C generator's module
  is built beside it (`<image>.c.native.dylib`, bound by `native=c`)
  until part 5.
- Tests: `theNativePhaseLowersWithNoCompilerAndNoC` (AppProjectTests),
  `theTargetIsReadAsClangSpellsItAndTheObjectNamesItsPlatform` and
  `theLoweringIsFoundLinkedInOrBesideAndItsRefusalNamesWhereItLooked`
  (LoweringTests), `theDistributedKajoHasTheLoweringLinkedInAndTheCopyKeepsIt`
  (DistributionTests).

## What was measured (the rule's clauses)

Raw rows in `~/kajo-scratch/cranelift-part-4/step4/`.

- **The platform clause: met** (`new-check-1/out.txt`). Six Release
  products from clean with 0 warnings, `platform=MACOS`, `IOS` and
  `IOSSIMULATOR`, each with the module's section; the Mac launch
  `native=bound methods=3559 bound=1583 unbound=1976 generated=1165
  declined=0`; `c_files=0 clang_or_c_in_script=0 kajo_lowering_entries=2
  copied_checkout_lowering=linked`; the stale library `native=refused
  reason="its layout hash is not this VM's build"`; `lowering=0` in every
  product.
- **The first-frame clause: met on all three machines.** Ten launches a
  side in blocks off, lowering, C, C, lowering, off; medians in ms:

  | Machine | off | lowering | C (beside) | lowering minus off | Thermal |
  |---|--:|--:|--:|--:|---|
  | Mac mini | 261.5 | 273.9 | 257.1 | +12.4 | 1 on all 30 |
  | iPhone 13 Pro | 112.4 | 117.8 | 120.8 | +5.4 | 0 on all 30 |
  | iPad Pro | 248.3 | 256.8 | 254.8 | +8.5 | 0 on all 30 |

  Bind 5.6 to 6.1 ms on the Mac, 5.7 to 6.5 on the iPhone, 9.5 to 15.6
  on the iPad. Frames missed in the 10 s windows: 0 on every launch but
  one iPad `off` launch (2).
- **The build-time clause: met.** The phase from clean, five runs a side
  interleaved on the Mac: 2.11 to 2.25 s with the lowering, 3.92 to 4.14
  s with the C producer; unchanged 0.116 to 0.121 s against 0.114 to
  0.120 s. iOS and the simulator: 2.11 to 2.12 s against 3.91 to 3.93 s.
  A whole Mac Release build from clean: 7.64 s against 9.23 s (off:
  5.84 s).
- **Sizes** (decide nothing). Release binaries in bytes: the Mac
  2 333 152 off, 6 586 464 with the lowering's module, 5 536 944 with the
  C module; iOS 2 222 560 and 6 467 608; the simulator 2 239 928 and
  6 501 704. The archive: 4 724 768 against the C producer's 4 504 720.
- The shells: `just apps` with 0 warnings without and with
  `KAJO_SHELL_AOT=1`; the golden part by hand on the Mac shell and the
  iPhone with `native=1` and with `native=c`: 36 rows each, 12 `ok=1`,
  24 `ok=-1` (no checksum published at 2 and 6 workers), 0 `ok=0`.
- The round trips (`app-roundtrip.sh mac` and `device`): 0 failures.
- The scratch dmg (`dist.sh 0.0.904`): `codesign --verify --deep
  --strict` ok; the bundled `kajo test` exit 0; `lowering=linked` from
  the mounted Helpers `kajo`, from a support-directory copy and through
  a symbolic link; its `kajo new` made an app whose Mac Release build
  from clean took 8 s with 0 warnings and launched `native=bound ...
  generated=1165 declined=0`.
- Broken variants, each run once: a `kajo` with no lowering fails the
  phase with the line that names `KAJO_NATIVE=NO` (rc 1); a macOS module
  in an iOS build fails the link ("building for 'iOS', but linking in
  object file ... built for 'macOS'", rc 65).

All six starting positions were read: position 1 held for the build
version and failed for the spelling; position 2 held for both real
identities and failed ad hoc; 3 to 6 held.

## The tier

`check-tier done core failed=0 10095s` on a449b31 (the size part: 10 105
s, `failed=1`). Every gate `leftover=0`. 537 VM tests (535 before and
this part's two) and 182 compiler tests in each test gate, 0 sanitizer
reports; the four fuzzers `build=ok`; Linux 542 tests in each VM piece,
12 of 12 loops alive, `kernels=22 lowered=10`; no margin row THIN. The
aligned A/B against 4fac14e: 0.995 to 1.008 at one worker with
instructions 1.000, 0.961 to 1.036 at eight with instructions 0.996 to
1.001. `swift-test-load` 727 s (690 in the size part, where it failed),
`tsan-load` 2906 s (2772), `linux` 1638 s (1832), `new-check` 296 s
(280). Matrices: 159 rows each, 0 fallbacks; frames missed in the oracle
ring rows (4 to 5 of 1200 on the Mac, 5 and 8 on the iPhone), the hog
rows with the budget off and the one `mainload` row above. None of the
known thin tests failed.

## Verified by the main session

From the files, nothing run again but two reports: the commits and their
order; the tree clean and nothing of Kajo alive, no container, no
mounted image, no worktree; `gates.log` line by line; the test counts
and 0 sanitizer reports from the bundles' outputs; the three machines'
medians computed again from the raw rows, per side and per block (equal
to the agent's); `new-check`'s rows; the phase rows; the dmg's log; both
broken variants' lines; the shells' rows counted (36 rows a file, 12
`ok=1`, 24 `ok=-1`); `shell-report.py --bar` over both matrices; the
diff read whole; no identity's name, team or device identifier in any
committed line. The hand-back was read against the brief's Tests, Bar
and Deliverables lists item by item: every item is done or said as not
done.

Read in the diff and not in the hand-back: the generated script's
comment says a library beside `kajo` "would be used first", but a `kajo`
with the lowering linked in uses its own before a library beside it
(only `KAJO_LOWER_LIB` comes first); the key holds more than it needs
and nothing is wrong but the comment.

## Decided by the build agent, reversible

- The signing clause's stricter reading (linked in).
- `clang -dynamiclib` as the linker driver for the shells' dylibs, with
  no source compiled; the shells' C arm now follows the simulator's
  triple too (it always built for a device before).
- `DistributionTests` reads the script.
- The devices' C side was measured inside step 4's blocks, not in step 1.
- The C producer's output was not rebuilt for a byte comparison: `lower/`
  and the C generator are unchanged and the native gates passed.

The brief's four open questions were built as recommended: linked in and
no entitlement; a generated project keeps no way back to the C producer
but `KAJO_NATIVE=NO`; the shells keep `native=c` until part 5; nothing
was slower, so nothing had to be said first.

## Found, and not this record's

- Device console lines end in a carriage return. The agent's first
  medians read `native=none` on every device row until its script split
  on newlines only.
- `dist.sh`'s step 8 checks log an exit status and fail nothing.
- For part 5: a project generated before this part has a
  `scripts/build-native.sh` that asks for C. It works until the C
  generator goes.

## Open questions

1. Does the distributed `kajo` keep the lowering linked in (7.7 MB
   against 3.9), or does the library ship beside it, which loads under
   both identities `dist.sh` picks and fails only when someone signs ad
   hoc? Recommended: keep it linked in. It works whatever the signature
   and needs no entitlement, and the bytes ship either way: the library
   is 3 631 648 bytes and the linked `kajo` is 3 814 008 larger than the
   plain one.
2. Does a Swift test run the `kajo` that `dist.sh` builds? Recommended:
   no. It needs a built checkout; `new-check` runs that `kajo` in every
   tier that has the gate.

## The owner's answers

2026-12-08, to question 1 as the main session put it with its two
choices (keep the lowering linked into the distributed `kajo`, or ship
the library beside it): "go with recommended". The distributed `kajo`
keeps the lowering linked in, as built. Question 2 was not put to the
owner in that message and stays open with its recommendation. Recorded
with part 5's record (decision 85), because a build agent's unverified
commits sat on master when the answer came.
