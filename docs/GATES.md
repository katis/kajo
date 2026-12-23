# The gates

What is run before work is pushed, as it stands today. This file holds
the current state only; how each gate came to be is in the decision
records and in `docs/history/verification-until-2026-12-23.md`.

A change to the lists (in `scripts/check-tier.sh`, `scripts/gates-lib.sh`
or `scripts/weekly.sh`) changes this file in the same commit.

Changing soon: the owner approved a fast gate before a push and a nightly
run for the slow gates (2026-12-23, `docs/modules/process-2.md`). Until
those scripts land, the tiers below are what `just check` runs.

## Running them

`just check [base]` (`scripts/check-tier.sh`) reads `git diff --name-only
<base>...HEAD` and the working tree (`origin/master` by default), prints
the files that chose the tier and runs the tier's gates one after another.
`--dry-run` lists them, `--tier smalltalk|swift|core` overrides,
`KAJO_CHECK_OUT` moves the output (a module's goes to
`~/kajo-scratch/<module>/check`). The output directory holds one file a
gate, `gates.log` (a start and an end line a gate, with the commit, the
toolchain, `rc=`, the seconds and `leftover=`), `margins.md` and `env.txt`
(PATH and the tools' versions).

The tier follows the diff, and two tiers owe the higher:

| The diff touches | Tier |
|---|---|
| Only docs | none: exit 0 at once |
| Only Smalltalk (`kernel/`, `tools/`, `types/`, `apps/Shared/smalltalk`) | smalltalk |
| Swift outside the core, a script, a file under `experiments/` | swift |
| A core directory: `Sources/KajoVM/{ObjectMemory,Interpreter,Loader,Workers,Processes,Nursery,Marking,Relocation,YoungCollection,ObjectModel,Native,Platform}`, `Sources/KajoAOT/`, `lower/` | core |

On top of the tier: a gate's own script owes that gate (the table
`script_owes` in `scripts/check-tier.sh` has a row for every file under
`scripts/`; a file with no row fails `check-tier-test`); `models/` owes
`model-check`; a fuzzer's reader or seeds owe that fuzzer.

## The tiers

| Tier | Gates, in order | Takes |
|---|---|---|
| smalltalk | `build-image` `dev-image` `kernel-test` `tools-test` `jit-default` `compiler-tests` `golden` `mac-shell-tests` | about 17 minutes |
| swift | `clean-build` `swift-test` `tsan-load` `kernel-test` `jit-default` `linux` (build golden kernel-test stop) `apps` `new-check` | about 2.4 hours, 2 of them `tsan-load` |
| core | `clean-build` `swift-test-load` `tsan-load` `ios-check` `arc-check` `seeded` `golden` `native-golden` `native-kernel-test` `native-cc` `native-jit` `test-release` `model-check` `soak` `fuzz` `apps` `kernel-test` `jit-default` `linux` (and vm-tests vm-tests-load) `new-check` `ab` `matrix-mac` `matrix-iphone` | about 4.3 hours |
| weekly | `check-tier-test` `clean-build` `swift-test` `swift-test-load` `tsan` `tsan-load` `ios-check` `arc-check` `seeded` `golden` `native-golden` `native-kernel-test` `native-cc` `native-late` `native-memory` `native-jit` `lower-test` `test-release` `model-check` `soak` `fuzz` `apps` `kernel-test` `jit-default` `linux` `new-check` `ab` `broken-variants` `matrix-mac` `devices` | about 6.3 hours |

The weekly run (`scripts/weekly.sh`, a LaunchAgent, Mondays 02:00) runs at
full test size (`KAJO_TEST_SIZE=full`), compares its A/B and its margins
with the last finished weekly run, and writes `~/kajo-weekly/<date>/` with
a `summary.md`. It refuses to start, with a line in
`~/kajo-weekly/weekly.log`, when a process of Kajo is running. Read that
log before starting anything on a Monday.

## What each gate is

| Gate | What it checks |
|---|---|
| `check-tier-test` | The tier tool, the gate library, the margins table and the weekly's lists, on fixtures; AGENTS.md's size. Run it alone: a process of Kajo beside it fails two checks |
| `clean-build` | A build from an empty scratch path, no warning and no error |
| `swift-test`, `swift-test-load` | The Swift test suite as four shards side by side, then the tests that talk to a target (`scripts/test-bundles.sh`); `-load` runs beside twelve busy loops |
| `tsan`, `tsan-load` | The same under ThreadSanitizer. In a tier it leaves the tests of `sizedTests` to the weekly run |
| `test-release` | The suite in a release build with the full-size kernels and every verifier (`verify=all`) |
| `soak` | The random programs and stress configurations, longer |
| `seeded` | The `-DKAJO_SEEDED` build: the VM's threads one at a time under a seed, the held broken variants at their seeds, and no symbol of the scheduler in the default `kajo` |
| `model-check` | The interleaving models of the concurrent protocols (`models/`) |
| `fuzz` | The four libFuzzer targets side by side (kasm, snapshot, syntax, protocol), 600 s each; read each "libFuzzer build: ok" line |
| `ios-check` | `KajoVM` typechecked for iOS in the package's language mode, strict memory safety, Xcode's compiler |
| `arc-check` | The release disassembly of the hot paths: no retain or release, one jump table in the dispatch loop, the heap atomics' instructions, the retain sites of a C call, every wanted name found; prints where the loop lies |
| `golden` | The fixture kernels through `kajo run` against their published checksums |
| `native-golden`, `native-kernel-test`, `native-cc` | The lowering's modules in three configurations: the kernels with their native-send counts against `scripts/native-sends.txt`, the kernel's and the tools' tests, and the object itself (its section, every store, the size ceilings) |
| `native-jit` | The kernels and both images' tests under `--jit all`, `product` and `hot` |
| `native-late`, `native-memory`, `lower-test` | Weekly: modules bound late with retirement, code compiled into memory before start, the lowering's Rust unit tests |
| `kernel-test`, `tools-test` | The kernel's and the development image's SUnit tests, interpreted, debug build |
| `jit-default` | The same with no engine named: both must say `engine=jit-hot` with every form on and working, and a serving `kajo` must too |
| `build-image`, `dev-image`, `compiler-tests` | The images build; the compiler's Swift tests |
| `linux` | `kajo` and the VM tests in the `swift:6.4.4` container, by pieces (`scripts/linux.sh`) |
| `apps` | Both shells from clean with xcodebuild, no warning; the compiler in the Mac shell and none of it in the iOS one; the Kajo app launched with its default engine and with `jit=off` |
| `mac-shell-tests` | The Mac shell's tests mode, interpreted and under the hot JIT |
| `new-check` | A generated app: its products built from clean, what each binary holds and does not hold, the Debug app launched under its default engine, the signed `kajo` with and without allow-jit |
| `ab` | The aligned A/B of the kernels against the base commit, built where the base's own `.swift-version` applies |
| `matrix-mac`, `matrix-iphone`, `devices` | The scenario matrix (159 rows) in the shell; `shell-report.py --bar` reads every column |
| `broken-variants` | Weekly: seven by-hand broken variants, each must fail as recorded |

## Reading a run

 - `gates.log` first: the commit on every line, `rc=0`, `leftover=0`, the
   last line's `failed=`. Then the times against the last run's.
 - `margins.md`: a wait at 0.8 of its bound is THIN, past it PAST; neither
   changes an exit status.
 - A test gate prints the level it verified at (`verify=off|stops|all`)
   and a `kajo test` summary its engine.
 - By-hand runs (broken variants that trap, forcing switches, measurement
   knobs) are environment variables named in each module's doc; the list
   as it stood is in `docs/history/verification-until-2026-12-23.md`.
