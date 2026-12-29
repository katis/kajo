#!/bin/zsh
# The gates a diff owes (docs/GATES.md, docs/modules/process-2.md). By
# default the fast gate: the build, the plain tests, the kernel's tests and
# jit-default, with the short gates the diff's files owe (fast_owes below);
# the slow gates are the nightly run's (scripts/nightly.sh) and the weekly
# run's, and the dry run says which gates of the files' tier it left to
# each. --full (or --tier) runs the whole tier (docs/modules/gate-tiers.md).
# The gates run one after another through scripts/gates-lib.sh, each into
# <out>/<gate>.txt with a start and an end line in <out>/gates.log. Exit
# status 0 when every gate passed (or nothing is owed), 1 when any failed, 2
# on a usage error.
#
#   scripts/check-tier.sh [--dry-run] [--full] [--tier none|smalltalk|swift|core]
#                         [--only <gate>,<gate>...] [--paths <file>|-] [base]
#
# --only runs the named gates and no others (the core's protocols owe
# tsan-load, seeded, model-check and soak beside the fast gate). The names
# are parted by commas, or by spaces in one quoted word; `just check` hands
# its arguments on unquoted, so through it only the commas work.
#
# A file of the diff that scripts/expected-results.txt lists is printed as
# `EXPECTED RESULTS CHANGED: <file>` before the gates and in gates.log; it
# changes no exit status.
#
# The files are `git diff --name-only <base>...HEAD`, the working tree's
# changes against HEAD and its untracked files; base is origin/master by
# default. --paths reads the file list from a file (or stdin) instead of
# git, for deciding a tier of any list (the decision's test uses it).
# --tier overrides the decision (and means --full). KAJO_CHECK_OUT chooses the output directory
# (default .build/check/<date>/, gitignored; gates.log appends).
#
# The tiers, highest first; a diff owes the highest tier any of its files
# asks for:
#   core       Sources/KajoVM/{ObjectMemory,Interpreter,Loader,Workers,Processes,
#              Nursery,Marking,Relocation,YoungCollection,ObjectModel,Native,
#              Platform}/ (Platform since foundations: the core's OS calls),
#              Sources/KajoAOT/ (AOT 1: the native engine's producer, the
#              lowering's Swift side since the Release module's part 5),
#              lower/ (the Release module's part 2: the lowering, the
#              producer of native code, a Rust crate);
#              every gate but plain swift-test (gate speed: the owner's
#              decision of 2026-11-13, the Swift tier and the weekly keep it)
#              and plain tsan (check time, 2026-11-25: one sanitizer gate a
#              tier, the loaded one; the weekly keeps both)
#   swift      anything that is in no other tier (Swift outside the core,
#              Package.swift, Tests/, scripts/, justfile, apps/ but its
#              Smalltalk, models/, experiments/ code ...)
#   smalltalk  kernel/, tools/, types/ (Types 2: the type checker's package),
#              apps/Shared/smalltalk/
#   none       docs/, any *.md (experiments/*/RESULTS.md among them)
# A swift or core diff that touches a gate script (check-tier.sh, its test,
# gates-lib.sh, weekly.sh, fuzz.sh, fuzz-gate.sh; since main-flips the
# matrix gates' shell-matrix.sh and shell-report.py, whose --bar the test
# reads over fixture rows; since the weekly margins margins.py, whose
# fixtures the test compares byte for byte; since check time the by-hand
# variants' runner and the bundles' script) owes check-tier-test
# first; one that touches models/ owes model-check (the core tier always
# runs it). The fuzzers are one gate, `fuzz`, over the targets owed.
# A gate's own script owes that gate (decision 65's answer, 2026-12-02;
# script_owes below): a diff that touches the script a gate runs gets that
# gate after its tier's own, where the tier does not have it already. Every
# file under scripts/ has a row there; one without a row is printed as
# UNKNOWN and owes check-tier-test, which fails until the row is written.
set -uo pipefail
root=${0:A:h:h}
dry=0 full=0 only= tier= paths= base=
while (( $# )); do
  case $1 in
    --dry-run) dry=1 ;;
    --full) full=1 ;;
    --only) only=${2:?--only <gate>,<gate>...}; shift ;;
    --tier) tier=${2:?--tier none|smalltalk|swift|core}; shift ;;
    --paths) paths=${2:?--paths <file>|-}; shift ;;
    -h|--help) sed -n '2,/^set -uo/p' $0 | sed '$d'; exit 0 ;;
    -*) print "check-tier: unknown option $1"; exit 2 ;;
    *) base=$1 ;;
  esac
  shift
done
[[ -z $tier || $tier == (none|smalltalk|swift|core) ]] || { print "check-tier: --tier is none, smalltalk, swift or core"; exit 2 }
mode=fast
(( full )) || [[ -n $tier ]] && mode=full
[[ -n $only ]] && mode=only

# classify <path>: the tier one file asks for.
classify() {
  case $1 in
    Sources/KajoVM/(ObjectMemory|Interpreter|Loader|Workers|Processes|Nursery|Marking|Relocation|YoungCollection|ObjectModel|Native|Platform|Foreign)/*) print core ;;
    Sources/KajoAOT/*) print core ;;
    lower/*) print core ;;
    kernel/*|tools/*|types/*|apps/Shared/smalltalk/*) print smalltalk ;;
    # Tests' Markdown files are fixtures read byte for byte (the perf
    # report's, the app project's): before *.md (the review fixes, part 2).
    Tests/*) print swift ;;
    docs/*|*.md) print none ;;
    *) print swift ;;
  esac
}

# fuzzers_for <path>: the fuzzers a file outside the core owes (tier swift).
fuzzers_for() {
  case $1 in
    Sources/KajoDev/*|Sources/fuzz-protocol/*|Tests/KajoVMTests/Fixtures/fuzz/protocol/*) print protocol ;;
    Sources/KajoCompiler/*|Sources/fuzz-syntax/*|Tests/KajoVMTests/Fixtures/fuzz/syntax/*) print syntax ;;
    Sources/fuzz-kasm/*|Tests/KajoVMTests/Fixtures/fuzz/kasm/*) print kasm ;;
    Sources/fuzz-snapshot/*|Tests/KajoVMTests/Fixtures/fuzz/snapshot/*) print snapshot ;;
    scripts/fuzz.sh) print kasm snapshot syntax protocol ;;
  esac
}

# script_owes <path under scripts/>: the gates a script's change owes
# beyond its tier's own, `none` when it owes none (the reason beside the
# row), and nothing at all for a script with no row.
script_owes() {
  case $1 in
    scripts/check-hot-path-arc.sh) print arc-check ;;
    scripts/golden.sh) print golden ;;
    scripts/native-check.sh) print native-golden native-kernel-test native-cc native-late native-memory native-jit ;;
    # The native sends' fixture (the Release module's part 5): what
    # native-golden compares each kernel's native sends with.
    scripts/native-sends.txt) print native-golden ;;
    # The store table's check (part 5): what native-cc runs over each object.
    scripts/store-check.awk) print native-cc ;;
    # The lowering's build (the Release module's part 2): what it builds is
    # what the three native gates' lowered configurations run.
    # Part 2b, step 0b: and the lowering's unit tests (lower-test), which
    # every change under lower/ owes too (below).
    scripts/lower-build.sh) print native-golden native-kernel-test native-cc lower-test ;;
    scripts/seeded.sh) print seeded ;;
    scripts/(ab.sh|ab-table.py)) print ab ;;
    # shell-matrix.sh and shell-report.py also run in the device rows; the
    # Mac matrix runs all but the device's own lines of them.
    scripts/(mac-shell.sh|shell-matrix.sh|shell-report.py)) print matrix-mac ;;
    scripts/(device-rows.sh|device.sh)) print matrix-iphone ;;
    # A generated app that calls C on a device: the weekly run's.
    scripts/foreign-device.sh) print foreign-iphone ;;
    # Serving under the JIT, step 2: the serving default's check, run by
    # jit-default (every tier that runs the kernel's tests has it).
    scripts/serve-default.sh) print jit-default ;;
    # Run by a gate every Swift and core tier has (apps, new-check, the
    # test gates, linux).
    scripts/(apps-check.sh|new-check.sh|foreign-probe.sh|dist.sh|dist-frameworks.yml|test-bundles.sh|linux.sh|linux-inside.sh)) print none ;;
    # The entitlements `dist.sh` signs both copies of kajo with (allow-jit,
    # decision 98's answer); read by `new-check`, a gate of the Swift tier,
    # and by DistributionTests.
    scripts/kajo.entitlements) print none ;;
    # The tier tool's own and the fuzz gate's: check-tier-test (tiertest
    # below) and the fuzzers owed (fuzzers_for).
    scripts/(check-tier.sh|check-tier-test.sh|gates-lib.sh|plain-log.sh|margins.py|fuzz.sh|fuzz-gate.sh)) print none ;;
    # The weekly run's own: check-tier-test reads their lists.
    scripts/(weekly.sh|broken-variants.sh|launchd/*)) print none ;;
    # The nightly run and the expected results' list: check-tier-test.
    scripts/(nightly.sh|expected-results.txt)) print none ;;
    # Run by hand; no gate runs them.
    scripts/(app-roundtrip.sh|canonical-tonel.sh|devsession-report.py|gen-classes.py|link-probe.py|link-probe.sh|perf-report.py|release.sh|remote-report.py|remote-session.sh)) print none ;;
  esac
}

# The fast gate (docs/modules/process-2.md, step C): the fixed part, then
# the short gates in this order.
fast_fixed=(check-tier-test clean-build swift-test kernel-test jit-default)
fast_order=(ios-check arc-check golden model-check lower-test seeded native-golden native-kernel-test native-cc native-late native-memory native-jit
            build-image dev-image tools-test mac-shell-tests linux apps new-check ab)

# fast_owes <path>: the short gates a file owes beyond the fixed part: each
# gate that reads the file in a way no gate before it does, when it takes
# under ten minutes (docs/modules/process-2.md has the table with the times).
# A gate over that is the night's or the weekly run's.
fast_owes() {
  case $1 in
    # Every core directory: the disassembly of the hot paths. ios-check is
    # Xcode's compiler over KajoVM, so apps is owed for the host surface
    # only, which the shells call.
    Sources/KajoVM/(ObjectMemory|Interpreter|Loader|Workers|Processes|Nursery|Marking|Relocation|YoungCollection|ObjectModel|Native|Platform|Foreign)/*) print ios-check arc-check golden linux ;;
    Sources/KajoVM/*) print ios-check golden linux apps ;;
    # Not arc-check or golden: neither runs the lowering's Swift side.
    Sources/KajoAOT/*) print linux apps ;;
    # linux links the lowering, cross-built, and runs kernels under it.
    lower/*) print lower-test linux ;;
    Sources/KajoCompiler/*) print golden linux apps ;;
    Sources/kajo/*) print golden linux ;;
    Sources/KajoDev/*) print linux apps ;;
    # And what a generated app links with KAJO_FOREIGN: YES.
    Sources/(CFFI|KajoForeign)/*) print linux new-check ;;
    # What a generated app links, and what writes it.
    Sources/KajoGenerator/*) print linux new-check ;;
    Sources/KajoApp*/*) print apps new-check ;;
    Sources/KajoShellCore/*) print apps ;;
    Package.swift) print arc-check golden linux apps new-check ;;
    .swift-version) print arc-check golden model-check linux apps new-check ;;
    # linux builds the VM's tests; golden and linux run the kernels.
    Tests/KajoVMTests/Fixtures/(kernels|smalltalk)/*) print golden linux ;;
    Tests/(KajoVMTests|ForeignTestFunctions)/*) print linux ;;
    models/*) print model-check ;;
    # The compiler tests are shards of swift-test already.
    kernel/*) print golden build-image dev-image tools-test mac-shell-tests ;;
    tools/*|types/*|apps/Shared/smalltalk/*) print build-image dev-image tools-test mac-shell-tests ;;
    apps/*) print apps ;;
    # A gate's own script: what script_owes says, and the gate itself where
    # script_owes says none because every tier has it.
    scripts/golden.sh) print golden linux ;;
    scripts/apps-check.sh) print apps ;;
    scripts/(new-check.sh|foreign-probe.sh|dist.sh|dist-frameworks.yml|kajo.entitlements)) print new-check ;;
    scripts/(linux.sh|linux-inside.sh)) print linux ;;
    scripts/mac-shell.sh) print mac-shell-tests ;;
    scripts/*) script_owes $1 ;;
  esac
}

rank() { case $1 in none) print 0 ;; smalltalk) print 1 ;; swift) print 2 ;; core) print 3 ;; esac }

# KAJO_CHECK_REPO: the repository whose diff decides (the test's scratch
# repository); the gates run in this checkout.
cd ${KAJO_CHECK_REPO:-$root}
if [[ -n $paths ]]; then
  if [[ $paths == - ]]; then files=("${(@f)$(cat)}"); else files=("${(@f)$(cat $paths)}"); fi
  source_desc="the paths in $paths"
else
  base=${base:-origin/master}
  git rev-parse -q --verify "$base^{commit}" > /dev/null || { print "check-tier: no commit $base"; exit 2 }
  # --no-renames: a rename is its old path and its new one, so a file
  # moved out of the core still owes the core tier (the review fixes,
  # part 2, item 10).
  files=("${(@f)$( { git diff --name-only --no-renames $base...HEAD; git diff --name-only --no-renames HEAD; git ls-files --others --exclude-standard; } | sort -u)}")
  source_desc="$base...HEAD ($(git rev-parse --short $base)...$(git rev-parse --short HEAD)) and the working tree"
fi
cd $root
files=(${files:#})
GL_ROOT=$root
source $root/scripts/gates-lib.sh

decided=none
for f in $files; do
  t=$(classify $f)
  (( $(rank $t) > $(rank $decided) )) && decided=$t
done
chosen=()
for f in $files; do [[ $(classify $f) == $decided ]] && chosen+=($f); done
fuzzers=()
for f in $files; do fuzzers+=($(fuzzers_for $f)); done
fuzzers=(${(u)fuzzers})
models=0
for f in $files; do [[ $f == models/* ]] && models=1; done
# Gate speed (docs/modules/gate-speed.md, change 8): the gate scripts' own
# test is owed by a diff that touches a gate script.
tiertest=0
for f in $files; do
  [[ $f == scripts/(check-tier.sh|check-tier-test.sh|gates-lib.sh|weekly.sh|fuzz.sh|fuzz-gate.sh|shell-matrix.sh|shell-report.py|plain-log.sh|margins.py|broken-variants.sh|test-bundles.sh|seeded.sh|linux.sh|linux-inside.sh|nightly.sh|expected-results.txt) ]] && tiertest=1
done
# A gate's own script owes that gate; a script with no row is unknown.
owed=() unknown=()
for f in $files; do
  [[ $f == scripts/* ]] || continue
  o=($(script_owes $f))
  if (( ${#o} == 0 )); then unknown+=($f); tiertest=1; else owed+=(${o:#none}); fi
done
# Part 2b, step 0b (docs/modules/native-tier-compile.md): a change under
# lower/ owes the lowering's unit tests, the weekly run's gate.
for f in $files; do [[ $f == lower/* ]] && owed+=(lower-test); done

print "check-tier: ${#files} files from $source_desc"
for f in $unknown; do print "UNKNOWN script: $f has no row in script_owes (scripts/check-tier.sh); check-tier-test fails until it has one"; done
case $mode in
  fast) print "mode: fast (--full runs the tier's gates)" ;;
  full) print "mode: full" ;;
  only) print "mode: only ($only)" ;;
esac
# The expected results the diff changes, before the gates.
diffs=()
[[ -n $paths ]] || diffs=("$base...HEAD" "HEAD")
changed=() unread=()
if (( ${#files} )); then
  while read -r k f; do [[ $k == changed ]] && changed+=($f) || unread+=($f); done < <(print -l -- $files | gl_expected ${KAJO_CHECK_REPO:-$root} "${(@)diffs}")
fi
for f in $changed; do print "EXPECTED RESULTS CHANGED: $f"; done
for f in $unread; do print "expected results not judged (a list of paths has no lines): $f"; done
if [[ -z $tier ]]; then
  tier=$decided
  print "tier: $tier"
  if (( ${#files} == 0 )); then
    print "  (no changes)"
  else
    print "chosen by (${#chosen} of ${#files}):"
    for f in ${chosen[1,20]}; do print "  $f"; done
    (( ${#chosen} > 20 )) && print "  ... and $(( ${#chosen} - 20 )) more"
  fi
else
  print "tier: $tier (--tier; the files ask for $decided)"
fi

# The tier's gates, in order.
gates=()
case $tier in
  none)
    [[ $mode == only ]] || { print "nothing owed: docs only"; exit 0 } ;;
  smalltalk)
    # Since docs/modules/loop-pin-hot-default.md (step 3; its rule,
    # ~/kajo-scratch/loop-pin-hot-default/rule/tiers-rule.txt) kernel-test
    # and tools-test name the interpreter and jit-default runs `kajo
    # test`'s default (the hot JIT) in every tier that runs the kernel's
    # tests; native-jit joined the core tier's list.
    gates=(build-image dev-image kernel-test tools-test jit-default compiler-tests golden mac-shell-tests) ;;
  swift)
    # Check time (docs/modules/check-time.md, decided under the owner's
    # delegation): a tier runs one sanitizer gate, the loaded one, at the
    # tiers' sizes; the weekly run keeps tsan and every full size.
    gates=(clean-build swift-test tsan-load kernel-test jit-default linux apps new-check)
    (( ${#fuzzers} )) && gates+=(fuzz)
    (( models )) && gates+=(model-check) ;;
  core)
    # Gate speed: plain swift-test is not here (the owner's decision of
    # 2026-11-13; the Swift tier and the weekly run keep it), the four
    # fuzzers are one gate, and test-release leaves the random programs to
    # soak, which must follow it (scripts/check-tier-test.sh checks that).
    gates=(clean-build swift-test-load tsan-load ios-check arc-check seeded golden native-golden native-kernel-test native-cc native-jit test-release model-check soak
           fuzz apps kernel-test jit-default linux new-check ab matrix-mac matrix-iphone) ;;
esac
if [[ $tier == (swift|core) ]]; then
  # In the core tier's order, each once, after the tier's own gates.
  for g in arc-check seeded golden native-golden native-kernel-test native-cc native-late native-memory native-jit lower-test ab matrix-mac matrix-iphone foreign-iphone; do
    (( ${owed[(Ie)$g]} )) && ! (( ${gates[(Ie)$g]} )) && gates+=($g)
  done
fi
[[ $tier == (swift|core) ]] && (( tiertest )) && gates=(check-tier-test $gates)
[[ $tier == swift ]] && print "fuzzers: ${fuzzers:-none}"
whole=($gates)
if [[ $mode == fast ]]; then
  fast=()
  for f in $files; do fast+=($(fast_owes $f)); done
  gates=($fast_fixed)
  for g in $fast_order; do (( ${fast[(Ie)$g]} )) && gates+=($g); done
  # What the tier has and the fast gate does not: whose it is. The compiler
  # tests are shards of swift-test.
  night=($($root/scripts/nightly.sh --gates)) tonight=() weekly=()
  for g in $whole $owed; do
    (( ${gates[(Ie)$g]} || ${tonight[(Ie)$g]} || ${weekly[(Ie)$g]} )) || [[ $g == compiler-tests ]] && continue
    if (( ${night[(Ie)$g]} )); then tonight+=($g); else weekly+=($g); fi
  done
  print "left to the night: ${tonight:-none}"
  print "left to the weekly run: ${weekly:-none}"
elif [[ $mode == only ]]; then
  gates=(${=${only//,/ }})
fi

GL_OUT=${KAJO_CHECK_OUT:-$root/.build/check/$(date +%F)}
[[ $tier == swift ]] && { GL_FUZZ_SECS=${KAJO_CHECK_FUZZ_SECS:-120}; GL_FUZZ_TARGETS="$fuzzers" }
# The linux gate's pieces by tier (docs/modules/linux.md, part 1's size
# rule and part 6's table of warm seconds): the core tier the pieces whose
# warm sum stays within 1200 s, the Swift tier the first three (under 300 s);
# since docs/modules/linux-small-faults.md both with `stop` after kernel-test
# (a serving kajo ends in order on SIGTERM and SIGINT; seconds).
[[ $tier == swift ]] && GL_LINUX_PIECES="build golden kernel-test stop"
[[ $tier == core ]] && GL_LINUX_PIECES="build golden kernel-test stop vm-tests vm-tests-load"
[[ $mode == fast ]] && GL_LINUX_PIECES="build golden kernel-test stop"
# A gate named by --only runs whole, whatever the files.
[[ $mode == only ]] && { GL_FUZZ_SECS=${KAJO_CHECK_FUZZ_SECS:-600} GL_FUZZ_TARGETS="kasm snapshot syntax protocol" GL_LINUX_PIECES="build golden kernel-test stop vm-tests vm-tests-load" }
if [[ $tier == core ]]; then
  GL_FUZZ_SECS=${KAJO_CHECK_FUZZ_SECS:-600}
fi
# The A/B's base and the device, for the core tier and for a Swift tier
# that owes `ab` or the device rows through a script's change.
(( ${gates[(Ie)ab]} )) && GL_AB_BASE=$(git merge-base ${base:-origin/master} HEAD 2>/dev/null | cut -c1-7)
(( ${gates[(Ie)matrix-iphone]} || ${gates[(Ie)foreign-iphone]} )) && GL_UDID[iphone]=${DEVICE:-00008110-001855C63642801E}

print "gates (${#gates}), output in $GL_OUT:"
bad=0
for g in $gates; do gl_describe $g || bad=1; done
(( bad )) && exit 2
(( dry )) && exit 0
name=$tier
[[ $mode == full ]] || name=$mode

gl_init
gl_env_file
trap 'gl_cleanup; exit 130' INT TERM
trap 'gl_cleanup' EXIT
gl_xcode_start
gl_log "check-tier $name: ${#files} files from $source_desc (xcode=$GL_XCODE_START)"
for f in $changed; do gl_log "EXPECTED RESULTS CHANGED: $f"; done
t0=$(date +%s)
for g in $gates; do
  gl_gate $g
  print "$(date '+%T') $g: $(tail -1 $GL_LOG | sed 's/.* end //')"
done
gl_log "check-tier done $name failed=${#GL_FAILED} $(( $(date +%s) - t0 ))s$(gl_xcode_change)"
# The weekly margins (docs/modules/weekly-margins.md): the margins the test
# gates printed and the gates' times against their bounds, into margins.md
# and here. It marks thin margins and decides nothing: the exit status below
# is the gates' alone.
print
$root/scripts/margins.py $GL_OUT > $GL_OUT/margins.md 2>&1
cat $GL_OUT/margins.md
print "margins: $GL_OUT/margins.md"
if (( ${#GL_FAILED} )); then print "check-tier: FAILED ${GL_FAILED}"; exit 1; fi
print "check-tier: every gate ($name) passed in $(( $(date +%s) - t0 ))s"
