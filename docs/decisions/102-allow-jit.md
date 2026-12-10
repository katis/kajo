# 102. The distributed `kajo` is signed with allow-jit

2026-12-10. The owner's answer to decision 98's second question ("Yeah,
add allow-jit."), built by the main session as the first item of
decision 100's order. One commit of code, e0c3906: an entitlements file,
two lines of the dmg script's signing step with two checks after it, a
row of `new-check`, a row of the tier tool and one Swift test. Nothing
under `Sources/` changed.

## What is not met, said first

- **The tier read `failed=1`** (the Swift tier on e0c3906, 4173 s): the
  loaded sanitizer gate, one test that the change does not touch,
  `DevelopmentAnswersTests.anErrorWithNoClientStopsAndALaterClientFindsIt`
  ("no reply to session.open within 30.0 s"). The seven other gates
  passed. The tier was not run again. The count under a rule written
  first is below.
- **No Developer ID signature and no notarization was tried.** The
  scratch dmg was signed ad hoc. Whether Apple's notary accepts a
  hardened command-line tool with `allow-jit` is not known from a run;
  Apple documents the entitlement for hardened programs that compile at
  run time; the first real release will show the notary's answer.
  Signing and the release stay the owner's.
- **No gate runs the dmg script's signing step.** `new-check` signs a
  copy of the checkout's `kajo` itself, with the same file and the same
  two `codesign` options, and the Swift test reads the script's lines.
  The step itself ran once, by hand.

## What was built

- `scripts/kajo.entitlements`: one key,
  `com.apple.security.cs.allow-jit`, true. Nothing else: no unsigned
  executable memory, no library-validation exception (the lowering is
  linked into `kajo`, decision 84).
- `scripts/dist.sh` signs both copies of `kajo` (the checkout's
  `Prebuilt/bin/kajo` and the app's `Contents/Helpers/kajo`) with the
  hardened runtime and that file. After `codesign --verify` it stops
  when either copy's signature lacks the key or when the app's own
  signature has it. In its checks it runs the signed `kajo` from the
  copied checkout over the kernel image with `--compile product` and
  stops when the code region was refused.
- `scripts/new-check.sh`, in the `macos-release` row: a copy of the
  checkout's `kajo` signed ad hoc with the hardened runtime and the
  file must compile (`compileRefused=-`, at least one method), the same
  copy signed without the file must be refused
  (`compileRefused=refused compileMethods=0`) and go on interpreted, and
  the file must hold exactly the one key. The refused arm is the
  control: it shows the first arm passes because of the entitlement.
- `DistributionTests.bothSignedCopiesOfKajoCarryAllowJITAndNothingElseDoes`
  reads the script's two signing lines, the file's one key and
  `new-check`'s two lines.
- `scripts/check-tier.sh`: the file's row (`none`: `new-check`, which
  the Swift tier runs, reads it).

## What was read

| Where | With the entitlement | Without |
|---|---|---|
| The probe by hand (a hardened `kajo`, ad hoc, `fib` with `--compile all`) | `compileRefused=- compileMethods=34`, 79 875 841 native sends | `compileRefused=refused compileMethods=0`, "the code region of 1024 MiB was refused: Invalid argument (os error 22); the run goes on interpreted" |
| `new-check` in the tier | `compileRefused=- compileMethods=34` | `compileRefused=refused compileMethods=0` |
| The scratch dmg (`dist.sh 0.0.102`, ad hoc, from e0c3906) | "allow-jit: in both signed copies of kajo, not in the app"; "the signed kajo compiles into memory: exit=0 compileRefused - compileMethods 1207" | |

The scratch dmg built in 5 minutes 10 seconds, `codesign --verify --deep
--strict` ok. `spctl` rejects it, as it rejected part 4's dmg signed
with the development identity: only a Developer ID signature passes.
The signed `kajo` is 7 953 360 bytes.

The new Swift test passed in the plain gate and in the loaded sanitizer
gate.

## The tier

```
2026-12-10 20:40:49 e0c3906 check-tier swift: 5 files from origin/master...HEAD (097e68d...e0c3906) and the working tree
2026-12-10 20:41:22 e0c3906 end check-tier-test rc=0 33s leftover=0
2026-12-10 20:41:42 e0c3906 end clean-build rc=0 20s leftover=0
2026-12-10 20:50:12 e0c3906 end swift-test rc=0 510s leftover=0
2026-12-10 21:38:24 e0c3906 end tsan-load rc=1 2892s leftover=0
2026-12-10 21:40:34 e0c3906 end kernel-test rc=0 130s leftover=0
2026-12-10 21:43:12 e0c3906 end linux rc=0 158s leftover=0
2026-12-10 21:45:25 e0c3906 end apps rc=0 133s leftover=0
2026-12-10 21:50:22 e0c3906 end new-check rc=0 297s leftover=0
2026-12-10 21:50:22 e0c3906 check-tier done swift failed=1 4173s
```

A first start of the tier was given too short a bound by the main
session, stopped by it after ten minutes and started again; its partial
output is kept apart (`check-stopped/`).

Margins: one PAST (the failed test's wait, 30.0 of 30.0 s) and one THIN
(`main.turnOverrunCpu`, 0.166 of 0.200 ms in the plain gate).

## The one failure

The test starts a shell runtime with no client, lets a Process stop on
an error, starts serving, and opens a session from another thread with
a 30 s bound. The reply needs a turn of the runtime on the main thread,
which the test shares with the other suites of its phase. In the tier
the session got no reply in 30 s. The log has no times, so what held
the reply back is not known. It failed the same way once before, on
2026-11-22, in a run with extra load beside it
(`docs/modules/tools-test-fault.md`).

The wait has no middle. In the margins tables kept in
`~/kajo-scratch/` (fifty-one earlier ones) it reads 0.02 to 0.61 s
fifty times and 6.6 s once; here it got no reply at all. That reads as
something that did not happen, not something slow: a held main thread
or a lost wake. Which one is not established.

The diff holds no code the test runs, so a count on e0c3906 is a count
on both commits. Under a rule written before the runs
(`~/kajo-scratch/allow-jit/thin/rule.txt`, 21:57:11): the phase alone,
on the tier's own sanitizer build, under twelve loops, three runs.

| Run | Tests | Failed | The session-open wait |
|---|--:|--:|--:|
| 1 | 39 | 0 | 0.422 s |
| 2 | 39 | 0 | 0.556 s |
| 3 | 39 | 0 | 0.442 s |

Each run took 661 to 664 s with twelve of twelve loops alive at its
end. By the rule's first clause: seen once in the tier, 0 of 3 after;
thin; the cause is a reading, not established.

## Decided by the main session, and the owner may reverse each

- The entitlement is `allow-jit` alone, on `kajo` alone. The Kajo app
  compiles nothing itself and carries none.
- The change is recorded and pushed with the tier as it read.
- The failed test is named in the next build agent's prompt.

## Not verified

- Notarization with the entitlement (above).
- A `kajo` signed with the Developer ID identity. The entitlement does
  not depend on the identity, and both ad hoc arms behaved as the
  rule expects.
- Who held the main thread in the failed test.

## Files

`~/kajo-scratch/allow-jit/`: `probe/` (the first probe by hand),
`check/` (the tier, with `gates.log` and `margins.md`), `check-stopped/`,
`dist/` (the scratch dmg's log and outputs), `dist-run.txt`, `thin/`
(the rule with its time, `count.sh`, the three runs, `runs.txt`),
`record/` (this record's script).
