#!/bin/zsh
# The gates a diff owes (docs/modules/gate-tiers.md, AGENTS.md
# "Verification"): decides the tier from the files the diff touches, prints
# it with the files that chose it, then runs the tier's gates one after
# another through scripts/gates-lib.sh, each into <out>/<gate>.txt with a
# start and an end line in <out>/gates.log. Exit status 0 when every gate
# passed (or nothing is owed), 1 when any failed, 2 on a usage error.
#
#   scripts/check-tier.sh [--dry-run] [--tier none|smalltalk|swift|core] [--paths <file>|-] [base]
#
# The files are `git diff --name-only <base>...HEAD`, the working tree's
# changes against HEAD and its untracked files; base is origin/master by
# default. --paths reads the file list from a file (or stdin) instead of
# git, for deciding a tier of any list (the decision's test uses it).
# --tier overrides the decision. KAJO_CHECK_OUT chooses the output directory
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
dry=0 tier= paths= base=
while (( $# )); do
  case $1 in
    --dry-run) dry=1 ;;
    --tier) tier=${2:?--tier none|smalltalk|swift|core}; shift ;;
    --paths) paths=${2:?--paths <file>|-}; shift ;;
    -h|--help) sed -n '2,/^set -uo/p' $0 | sed '$d'; exit 0 ;;
    -*) print "check-tier: unknown option $1"; exit 2 ;;
    *) base=$1 ;;
  esac
  shift
done
[[ -z $tier || $tier == (none|smalltalk|swift|core) ]] || { print "check-tier: --tier is none, smalltalk, swift or core"; exit 2 }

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
    # Serving under the JIT, step 2: the serving default's check, run by
    # jit-default (every tier that runs the kernel's tests has it).
    scripts/serve-default.sh) print jit-default ;;
    # Run by a gate every Swift and core tier has (apps, new-check, the
    # test gates, linux).
    scripts/(apps-check.sh|new-check.sh|dist.sh|dist-frameworks.yml|test-bundles.sh|linux.sh|linux-inside.sh)) print none ;;
    # The entitlements `dist.sh` signs both copies of kajo with (allow-jit,
    # decision 98's answer); read by `new-check`, a gate of the Swift tier,
    # and by DistributionTests.
    scripts/kajo.entitlements) print none ;;
    # The tier tool's own and the fuzz gate's: check-tier-test (tiertest
    # below) and the fuzzers owed (fuzzers_for).
    scripts/(check-tier.sh|check-tier-test.sh|gates-lib.sh|margins.py|fuzz.sh|fuzz-gate.sh)) print none ;;
    # The weekly run's own: check-tier-test reads their lists.
    scripts/(weekly.sh|broken-variants.sh|launchd/*)) print none ;;
    # Run by hand; no gate runs them.
    scripts/(app-roundtrip.sh|canonical-tonel.sh|devsession-report.py|gen-classes.py|link-probe.py|link-probe.sh|perf-report.py|release.sh|remote-report.py|remote-session.sh)) print none ;;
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
  [[ $f == scripts/(check-tier.sh|check-tier-test.sh|gates-lib.sh|weekly.sh|fuzz.sh|fuzz-gate.sh|shell-matrix.sh|shell-report.py|margins.py|broken-variants.sh|test-bundles.sh|seeded.sh|linux.sh|linux-inside.sh) ]] && tiertest=1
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
    print "nothing owed: docs only"
    exit 0 ;;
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
  for g in arc-check seeded golden native-golden native-kernel-test native-cc native-late native-memory native-jit lower-test ab matrix-mac matrix-iphone; do
    (( ${owed[(Ie)$g]} )) && ! (( ${gates[(Ie)$g]} )) && gates+=($g)
  done
fi
[[ $tier == (swift|core) ]] && (( tiertest )) && gates=(check-tier-test $gates)
[[ $tier == swift ]] && print "fuzzers: ${fuzzers:-none}"

GL_ROOT=$root
GL_OUT=${KAJO_CHECK_OUT:-$root/.build/check/$(date +%F)}
source $root/scripts/gates-lib.sh
[[ $tier == swift ]] && { GL_FUZZ_SECS=${KAJO_CHECK_FUZZ_SECS:-120}; GL_FUZZ_TARGETS="$fuzzers" }
# The linux gate's pieces by tier (docs/modules/linux.md, part 1's size
# rule and part 6's table of warm seconds): the core tier the pieces whose
# warm sum stays within 1200 s, the Swift tier the first three (under 300 s);
# since docs/modules/linux-small-faults.md both with `stop` after kernel-test
# (a serving kajo ends in order on SIGTERM and SIGINT; seconds).
[[ $tier == swift ]] && GL_LINUX_PIECES="build golden kernel-test stop"
[[ $tier == core ]] && GL_LINUX_PIECES="build golden kernel-test stop vm-tests vm-tests-load"
if [[ $tier == core ]]; then
  GL_FUZZ_SECS=${KAJO_CHECK_FUZZ_SECS:-600}
fi
# The A/B's base and the device, for the core tier and for a Swift tier
# that owes `ab` or the device rows through a script's change.
(( ${gates[(Ie)ab]} )) && GL_AB_BASE=$(git merge-base ${base:-origin/master} HEAD 2>/dev/null | cut -c1-7)
(( ${gates[(Ie)matrix-iphone]} )) && GL_UDID[iphone]=${DEVICE:-00008110-001855C63642801E}

print "gates (${#gates}), output in $GL_OUT:"
for g in $gates; do gl_describe $g; done
(( dry )) && exit 0

gl_init
trap 'gl_cleanup; exit 130' INT TERM
trap 'gl_cleanup' EXIT
gl_xcode_start
gl_log "check-tier $tier: ${#files} files from $source_desc (xcode=$GL_XCODE_START)"
t0=$(date +%s)
for g in $gates; do
  gl_gate $g
  print "$(date '+%T') $g: $(tail -1 $GL_LOG | sed 's/.* end //')"
done
gl_log "check-tier done $tier failed=${#GL_FAILED} $(( $(date +%s) - t0 ))s$(gl_xcode_change)"
# The weekly margins (docs/modules/weekly-margins.md): the margins the test
# gates printed and the gates' times against their bounds, into margins.md
# and here. It marks thin margins and decides nothing: the exit status below
# is the gates' alone.
print
$root/scripts/margins.py $GL_OUT > $GL_OUT/margins.md 2>&1
cat $GL_OUT/margins.md
print "margins: $GL_OUT/margins.md"
if (( ${#GL_FAILED} )); then print "check-tier: FAILED ${GL_FAILED}"; exit 1; fi
print "check-tier: every gate of tier $tier passed in $(( $(date +%s) - t0 ))s"
