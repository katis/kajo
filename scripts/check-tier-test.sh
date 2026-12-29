#!/bin/zsh
# The gate scripts' test (docs/modules/gate-tiers.md, process-2.md): each
# case is a list of paths and the tier, the fuzzers and the gates
# check-tier.sh must decide for it, read from its --dry-run: under --full
# (the tiers) first, the fast gate, the nightly run and the expected results
# near the end. Exit 1 on any disagreement.
#
#   scripts/check-tier-test.sh
set -uo pipefail
root=${0:A:h:h}
fail=0 n=0
# expect <tier> <fuzzers or -> <path>...
expect() {
  local want=$1 wantf=$2; shift 2
  local out=$(print -l -- "$@" | $root/scripts/check-tier.sh --full --dry-run --paths -)
  local got=$(print -r -- "$out" | sed -n 's/^tier: //p')
  local gotf=$(print -r -- "$out" | sed -n 's/^fuzzers: //p')
  [[ $want == swift ]] || gotf=${gotf:--}
  [[ $wantf == - && $want == swift ]] && wantf=none
  n=$((n + 1))
  if [[ $got != $want || $gotf != $wantf ]]; then
    print "FAIL: $* -> tier $got fuzzers '$gotf', want $want '$wantf'"; fail=1
  fi
}
expect none - docs/modules/gate-tiers.md
expect none - AGENTS.md experiments/large-bytes/RESULTS.md docs/adr/0001-swift.md
expect smalltalk - kernel/Object.class.st
expect smalltalk - tools/DevClient.class.st docs/x.md
expect smalltalk - apps/Shared/smalltalk/demo.st
expect smalltalk - types/Checker/TypeChecker.class.st kernel/Object.class.st
expect swift - scripts/check-tier.sh scripts/gates-lib.sh justfile
expect swift - Sources/KajoVM/Shell/ShellVM.swift
expect swift - Sources/KajoVM/Headless.swift
expect swift - Sources/KajoApp/AppKitHost.swift kernel/Object.class.st
expect swift - apps/KajoShell-macOS/project.yml
expect swift - Package.swift
expect swift protocol Sources/KajoDev/ProtocolServer.swift
expect swift protocol Tests/KajoVMTests/Fixtures/fuzz/protocol/seed1
expect swift syntax Sources/KajoCompiler/Compiler.swift
expect swift kasm Sources/fuzz-kasm/FuzzKasm.swift
expect swift snapshot Sources/fuzz-snapshot/FuzzSnapshot.swift
expect swift "protocol syntax" Sources/KajoDev/Client.swift Sources/KajoCompiler/Parser.swift
expect swift "kasm snapshot syntax protocol" scripts/fuzz.sh
# The review fixes, part 2, item 10 (tools.F4): a Markdown fixture under
# Tests/ is Swift's, not docs.
expect swift - Tests/KajoCompilerTests/Fixtures/perf/README.golden.md
expect swift - Tests/KajoCompilerTests/Fixtures/app-project/Sample/README.md
expect swift - Tests/KajoCompilerTests/Fixtures/perf/README.in.md docs/x.md
# A rename is judged by both of its paths: a scratch repository whose one
# commit moves a file out of the core, committed and then in the working
# tree (plain mv and add, never git mv in this checkout's tree).
scratch=$(mktemp -d ${TMPDIR:-/tmp}/kajo-tier-XXXXXX)
renamed() {
  (cd $scratch && git init -q && git config user.email t@t && git config user.name t \
    && mkdir -p Sources/KajoVM/Marking Sources/KajoVM/Shell && print 'let x = 1' > Sources/KajoVM/Marking/X.swift \
    && git add . && git commit -qm base && mv Sources/KajoVM/Marking/X.swift Sources/KajoVM/Shell/X.swift \
    && git add -A . && { [[ $1 == staged ]] || git commit -qm move })
  KAJO_CHECK_REPO=$scratch $root/scripts/check-tier.sh --full --dry-run HEAD~${2} | sed -n 's/^tier: //p'
}
for how in committed staged; do
  rm -rf $scratch/*(N) $scratch/.git(N)
  [[ $how == committed ]] && got=$(renamed committed 1) || got=$(renamed staged 0)
  n=$((n + 1))
  [[ $got == core ]] || { print "FAIL: a $how rename out of the core -> tier '$got', want core"; fail=1 }
done
rm -rf $scratch
expect core - Sources/KajoVM/Interpreter/Interpreter.swift
expect core - Sources/KajoVM/Native/NativeInterface.swift
expect core - Sources/KajoAOT/Options.swift docs/modules/aot.md
expect core - lower/src/lib.rs
expect core - lower/Cargo.lock docs/modules/cranelift-release.md
expect core - Sources/KajoVM/Loader/Image.swift Sources/KajoDev/Client.swift kernel/Object.class.st
expect core - Sources/KajoVM/Platform/Locks.swift
for d in ObjectMemory Interpreter Loader Workers Processes Nursery Marking Relocation YoungCollection ObjectModel Native Platform Foreign; do
  expect core - Sources/KajoVM/$d/X.swift
done
# The tier's gates, as the doc lists them.
gates() { print -l -- "$@" | $root/scripts/check-tier.sh --full --dry-run --paths - | sed -n 's/^  \([a-z0-9-]*\): .*/\1/p' | tr '\n' ' ' }
check_gates() {
  local want=$1; shift
  local got=$(gates "$@")
  n=$((n + 1))
  [[ ${got% } == $want ]] || { print "FAIL: gates for $* are '$got', want '$want'"; fail=1 }
}
check_gates "build-image dev-image kernel-test tools-test jit-default compiler-tests golden mac-shell-tests" kernel/Object.class.st
# Gate speed (docs/modules/gate-speed.md): a gate script owes
# check-tier-test first (change 8), the fuzzers are one gate (change 2),
# plain swift-test is out of the core tier (change 7).
# Check time (docs/modules/check-time.md): one sanitizer gate a tier, the
# loaded one. Before: the Swift tier's was tsan, the core tier ran both.
check_gates "check-tier-test clean-build swift-test tsan-load kernel-test jit-default linux apps new-check" scripts/gates-lib.sh
check_gates "clean-build swift-test tsan-load kernel-test jit-default linux apps new-check" Package.swift
check_gates "clean-build swift-test tsan-load kernel-test jit-default linux apps new-check fuzz" Sources/KajoDev/Client.swift
check_gates "check-tier-test clean-build swift-test tsan-load kernel-test jit-default linux apps new-check fuzz" scripts/fuzz.sh
check_gates "clean-build swift-test tsan-load kernel-test jit-default linux apps new-check model-check" models/Package.swift
check_gates "clean-build swift-test tsan-load kernel-test jit-default linux apps new-check" Tests/KajoCompilerTests/TestSize.swift
core="clean-build swift-test-load tsan-load ios-check arc-check seeded golden native-golden native-kernel-test native-cc native-jit test-release model-check soak fuzz apps kernel-test jit-default linux new-check ab matrix-mac matrix-iphone"
for l in "$(gates Package.swift)" "$(gates Sources/KajoVM/Marking/X.swift)"; do
  n=$((n + 1)); [[ " $l " != *" tsan "* && $(print -r -- " $l " | grep -o ' tsan-load ' | wc -l | tr -d ' ') == 1 ]] \
    || { print "FAIL: a tier does not run exactly one sanitizer gate, the loaded one: $l"; fail=1 }
done
check_gates "$core" Sources/KajoVM/Marking/Marker.swift
check_gates "check-tier-test $core" Sources/KajoVM/Marking/Marker.swift scripts/weekly.sh
for f in check-tier.sh check-tier-test.sh gates-lib.sh weekly.sh fuzz.sh fuzz-gate.sh shell-matrix.sh shell-report.py margins.py broken-variants.sh test-bundles.sh seeded.sh linux.sh linux-inside.sh; do
  n=$((n + 1)); [[ $(gates scripts/$f) == check-tier-test* ]] || { print "FAIL: scripts/$f does not owe check-tier-test"; fail=1 }
done
n=$((n + 1)); [[ $(gates scripts/device.sh) != *check-tier-test* ]] || { print "FAIL: scripts/device.sh owes check-tier-test"; fail=1 }
# Decision 65's answer (2026-12-02): a gate's own script owes that gate,
# after the tier's own gates, in the core tier's order, each once; the core
# tier, which has them all, is unchanged.
sw="clean-build swift-test tsan-load kernel-test jit-default linux apps new-check"
check_gates "$sw arc-check" scripts/check-hot-path-arc.sh
check_gates "$sw golden" scripts/golden.sh
check_gates "$sw native-golden native-kernel-test native-cc native-late native-memory native-jit" scripts/native-check.sh
# The native tier's core, part 3: the late check is the weekly run's and no
# tier's own, owed only by its script.
n=$((n + 1)); [[ " $($root/scripts/weekly.sh --gates) " == *" native-late "* ]] || { print "FAIL: the weekly run lacks native-late"; fail=1 }
n=$((n + 1)); [[ " $(gates Sources/KajoVM/Marking/X.swift) " != *" native-late "* ]] || { print "FAIL: the core tier runs native-late of its own"; fail=1 }
# The native tier's part 2a: the configuration memory likewise (its rule).
n=$((n + 1)); [[ " $($root/scripts/weekly.sh --gates) " == *" native-memory "* ]] || { print "FAIL: the weekly run lacks native-memory"; fail=1 }
n=$((n + 1)); [[ " $(gates Sources/KajoVM/Marking/X.swift) " != *" native-memory "* ]] || { print "FAIL: the core tier runs native-memory of its own"; fail=1 }
# Part 2c: the configuration jit was the weekly run's alone; since
# docs/modules/loop-pin-hot-default.md (its tiers rule) the core tier runs it
# too, and every tier that runs the kernel's tests runs jit-default.
n=$((n + 1)); [[ " $($root/scripts/weekly.sh --gates) " == *" native-jit "* ]] || { print "FAIL: the weekly run lacks native-jit"; fail=1 }
n=$((n + 1)); [[ " $(gates Sources/KajoVM/Marking/X.swift) " == *" native-jit "* ]] || { print "FAIL: the core tier does not run native-jit"; fail=1 }
n=$((n + 1)); [[ " $($root/scripts/weekly.sh --gates) " == *" jit-default "* ]] || { print "FAIL: the weekly run lacks jit-default"; fail=1 }
for f in kernel/Object.class.st Package.swift Sources/KajoVM/Marking/X.swift; do
  n=$((n + 1)); [[ " $(gates $f) " == *" kernel-test jit-default "* || " $(gates $f) " == *" tools-test jit-default "* ]] || { print "FAIL: the tier of $f runs the kernel's tests without jit-default"; fail=1 }
done
# The kernel gates name the interpreter (--jit off), jit-default the default.
n=$((n + 1)); [[ $(print kernel/Object.class.st | $root/scripts/check-tier.sh --full --dry-run --paths - | grep -E '^  (kernel-test|tools-test): ' | grep -c -- '--jit off') == 2 ]] || { print "FAIL: kernel-test and tools-test do not name the interpreter"; fail=1 }
check_gates "$sw native-golden native-kernel-test native-cc lower-test" scripts/lower-build.sh
# Part 2b, step 0b: the lowering's unit tests are the weekly run's, owed by
# a change under lower/ (after the core tier's own) and by lower-build.sh.
check_gates "$core lower-test" lower/src/lib.rs
n=$((n + 1)); [[ " $($root/scripts/weekly.sh --gates) " == *" lower-test "* ]] || { print "FAIL: the weekly run lacks lower-test"; fail=1 }
n=$((n + 1)); [[ " $(gates Sources/KajoVM/Marking/X.swift) " != *" lower-test "* ]] || { print "FAIL: the core tier runs lower-test of its own"; fail=1 }
check_gates "$sw native-golden" scripts/native-sends.txt
check_gates "$sw native-cc" scripts/store-check.awk
check_gates "check-tier-test $sw seeded" scripts/seeded.sh
check_gates "$sw ab" scripts/ab.sh
check_gates "$sw ab" scripts/ab-table.py
check_gates "$sw matrix-mac" scripts/mac-shell.sh
check_gates "check-tier-test $sw matrix-mac" scripts/shell-matrix.sh
check_gates "check-tier-test $sw matrix-mac" scripts/shell-report.py
check_gates "$sw matrix-iphone" scripts/device-rows.sh
check_gates "$sw matrix-iphone" scripts/device.sh
check_gates "$sw foreign-iphone" scripts/foreign-device.sh
check_gates "$sw" scripts/foreign-probe.sh
check_gates "$sw arc-check golden ab" scripts/ab.sh scripts/golden.sh scripts/check-hot-path-arc.sh
check_gates "$sw fuzz arc-check" Sources/KajoDev/Client.swift scripts/check-hot-path-arc.sh
check_gates "$sw" scripts/new-check.sh
# Serving under the JIT, step 2: the serving default's check owes
# jit-default, which the Swift tier has; the gate runs it and its check
# reads its line.
check_gates "$sw" scripts/serve-default.sh
n=$((n + 1)); [[ $(print kernel/Object.class.st | $root/scripts/check-tier.sh --full --dry-run --paths - | grep '^  jit-default: ') == *"scripts/serve-default.sh "* ]] \
  || { print "FAIL: jit-default does not run scripts/serve-default.sh"; fail=1 }
check_gates "$sw" scripts/release.sh
# Before the answer a change to the speed-path check's script ran a tier
# without the speed-path check; the dry run names the gate's command.
n=$((n + 1))
[[ $(print scripts/check-hot-path-arc.sh | $root/scripts/check-tier.sh --full --dry-run --paths - | grep '^  arc-check: ') == *"just arc-check"* ]] \
  || { print "FAIL: a change to scripts/check-hot-path-arc.sh does not run just arc-check"; fail=1 }
n=$((n + 1))
[[ $(print scripts/ab.sh | $root/scripts/check-tier.sh --full --dry-run --paths - | grep '^  ab: ') != *"<merge base>"* ]] \
  || { print "FAIL: the Swift tier's ab gate has no base commit"; fail=1 }
n=$((n + 1))
[[ $(print scripts/device.sh | $root/scripts/check-tier.sh --full --dry-run --paths - | grep '^  matrix-iphone: ') == *"scripts/device-rows.sh "* ]] \
  || { print "FAIL: the Swift tier's device rows have no device"; fail=1 }
# Every file under scripts/ has a row in script_owes, and one without a row
# is said and owes this test.
for f in $(git -C $root ls-files scripts); do
  n=$((n + 1))
  [[ $(print -- $f | $root/scripts/check-tier.sh --full --dry-run --paths -) != *"UNKNOWN script"* ]] \
    || { print "FAIL: $f has no row in script_owes (scripts/check-tier.sh)"; fail=1 }
done
planted=$(print scripts/no-such-gate-script.sh | $root/scripts/check-tier.sh --full --dry-run --paths -)
n=$((n + 1))
[[ $planted == *"UNKNOWN script: scripts/no-such-gate-script.sh"* && $(print -r -- "$planted" | sed -n 's/^  \([a-z0-9-]*\): .*/\1/p' | head -1) == check-tier-test ]] \
  || { print "FAIL: a script with no row is not printed as UNKNOWN with check-tier-test owed"; fail=1 }
# The fuzz gate's targets are the fuzzers owed.
n=$((n + 1))
[[ $(print -l Sources/KajoDev/X.swift Sources/KajoCompiler/Y.swift | $root/scripts/check-tier.sh --full --dry-run --paths - | grep '^  fuzz: ') == *" protocol syntax (check: fuzz)"* ]] \
  || { print "FAIL: the Swift tier's fuzz gate does not run the owed targets"; fail=1 }
n=$((n + 1))
[[ $(print Sources/KajoVM/Marking/X.swift | $root/scripts/check-tier.sh --full --dry-run --paths - | grep '^  fuzz: ') == *" kasm snapshot syntax protocol (check: fuzz)"* ]] \
  || { print "FAIL: the core tier's fuzz gate does not run the four targets"; fail=1 }
# Change 4: test-release leaves the random programs to soak, so every gate
# list that holds test-release holds soak after it: each tier's, the
# weekly's.
weekly=$($root/scripts/weekly.sh --gates)
lists=("$(gates kernel/Object.class.st)" "$(gates scripts/gates-lib.sh models/x)" "$(gates Sources/KajoVM/Marking/X.swift)" "$weekly")
for l in $lists; do
  local -a g=(${=l})
  n=$((n + 1))
  if (( ${g[(Ie)test-release]} )) && ! (( ${g[(Ie)soak]} > ${g[(Ie)test-release]} )); then
    print "FAIL: a gate list holds test-release without soak after it: $l"; fail=1
  fi
done
n=$((n + 1)); [[ " $(gates Sources/KajoVM/Marking/X.swift) " == *" test-release "*" soak "* ]] || { print "FAIL: the core tier lost test-release or soak"; fail=1 }
n=$((n + 1)); grep -q -- '--skip randomPrograms' $root/justfile && grep -q -- '--filter randomPrograms' $root/justfile \
  || { print "FAIL: test-release and soak no longer split the random programs between them"; fail=1 }
# Change 6: the weekly is the full set: every core gate (with every
# conditional one), the device rows as `devices`, and plain swift-test.
coreall=$(gates Sources/KajoVM/Marking/X.swift scripts/gates-lib.sh models/x)
# Check time: the weekly keeps both sanitizer gates (the tiers run the
# loaded one only) and runs the by-hand broken variants.
for g in ${=coreall} swift-test tsan broken-variants; do
  [[ $g == matrix-iphone ]] && g=devices
  n=$((n + 1))
  [[ " $weekly " == *" $g "* ]] || { print "FAIL: the weekly run lacks $g"; fail=1 }
done
# The weekly's A/B base: the last finished non-quick run's commit, nothing
# when there is none or it is HEAD.
abase() { zsh -c 'GL_ROOT=$1; source $1/scripts/gates-lib.sh; gl_weekly_ab_base $2 HEAD' ab $root $1 }
wl=$(mktemp ${TMPDIR:-/tmp}/kajo-weekly-log-XXXXXX)
h1=$(git -C $root rev-parse --short HEAD~1) h0=$(git -C $root rev-parse --short HEAD)
print -l "2026-11-01 02:00:00 weekly start /w/a commit $h1 quick=0 devices=1" "2026-11-01 05:00:00 weekly done /w/a failed=0" > $wl
n=$((n + 1)); [[ $(abase $wl) == $h1 ]] || { print "FAIL: the weekly A/B base is '$(abase $wl)', want $h1"; fail=1 }
print -l "2026-11-02 02:00:00 weekly start /w/b commit $h0 quick=0 devices=1" "2026-11-02 05:00:00 weekly done /w/b failed=1 (x)" >> $wl
n=$((n + 1)); [[ -z $(abase $wl) ]] || { print "FAIL: a weekly A/B base that is HEAD is not skipped"; fail=1 }
print -l "2026-11-01 02:00:00 weekly start /w/a commit $h1 quick=0 devices=1" "2026-11-01 05:00:00 weekly done /w/a failed=0" \
  "2026-11-03 02:00:00 weekly start /w/c-quick commit $h0 quick=1 devices=0" "2026-11-03 03:00:00 weekly done /w/c-quick failed=0" \
  "2026-11-04 02:00:00 weekly start /w/d commit $h0 quick=0 devices=1" > $wl
n=$((n + 1)); [[ $(abase $wl) == $h1 ]] || { print "FAIL: a quick or unfinished weekly run was taken for the A/B base: '$(abase $wl)'"; fail=1 }
: > $wl
n=$((n + 1)); [[ -z $(abase $wl) ]] || { print "FAIL: an empty weekly.log gave an A/B base"; fail=1 }
rm -f $wl
# The weekly refuses beside a running suite: under swiftly `swift test` is
# swift-package and swiftpm-testing-helper, which the refusal named only as
# swift-build and swift-test (found in gate speed). A program named
# swift-package that sleeps, in a process group of its own, stands in (a
# copy of /bin/sleep is killed for its signature, a link keeps the name
# sleep). Apple's /usr/bin/clang finds the SDK by itself; swiftly's clang
# found unistd.h only when the caller's environment named the SDK.
fake=$(mktemp -d ${TMPDIR:-/tmp}/kajo-refuse-XXXXXX)
print '#include <unistd.h>\nint main(void) { sleep(60); return 0; }' | /usr/bin/clang -x c - -o $fake/swift-package
python3 -I -c 'import os, sys; os.setsid(); os.execv(sys.argv[1], sys.argv[1:])' $fake/swift-package &
fp=$!
for i in {1..50}; do ps -o ucomm= -p $fp 2>/dev/null | grep -q swift-package && break; sleep 0.1; done
KAJO_WEEKLY_ROOT=$fake/w KAJO_WEEKLY_QUICK=1 KAJO_WEEKLY_DEVICES=0 KAJO_WEEKLY_ONLY=nothing gtimeout 60 $root/scripts/weekly.sh > /dev/null 2>&1
n=$((n + 1)); grep -q "weekly refused: Kajo is running:.* swift-package($fp)" $fake/w/weekly.log 2>/dev/null \
  || { print "FAIL: the weekly started beside a swift-package: $(cat $fake/w/weekly.log 2>/dev/null)"; fail=1 }
kill -TERM $fp 2>/dev/null; wait $fp 2>/dev/null
rm -rf $fake
# Inlined sends, part 1b, step 0, item 3: the weekly run measures a device
# listed connected or available and paired, never a simulator; a run that
# was to measure devices and measured none says so in its summary's first
# lines and fails the step `devices` (a stand-in list, no device driven).
dl=$(mktemp -d ${TMPDIR:-/tmp}/kajo-devices-XXXXXX)
print -l 'Name   Hostname   Identifier   State   Model   Reality' \
  "A iPad   00008027-0012592C0185002E (UDID)   available (paired)   iPad Pro (iPad8,5)   physical" \
  "B iPhone   00008110-001855C63642801E (UDID)   connected   iPhone 13 Pro (iPhone14,2)   physical" \
  "C iPhone   00008110-0000000000000001 (UDID)   unavailable   iPhone 12 (iPhone13,2)   physical" \
  "iPhone 17   70AC7878-F72D-4731-877A-D6D0EFAFD0F7 (UDID)   shutdown   iPhone 17 (iPhone18,3)   simulated" > $dl/list.txt
n=$((n + 1)); [[ "$($root/scripts/weekly.sh --devices $dl/list.txt | tr '\n' ';')" == "ipad 00008027-0012592C0185002E;iphone 00008110-001855C63642801E;" ]] \
  || { print "FAIL: the weekly run's devices from a list: $($root/scripts/weekly.sh --devices $dl/list.txt | tr '\n' ';')"; fail=1 }
print -l 'Name   Hostname   Identifier   State   Model   Reality' \
  "iPhone 17   70AC7878-F72D-4731-877A-D6D0EFAFD0F7 (UDID)   shutdown   iPhone 17 (iPhone18,3)   simulated" > $dl/none.txt
KAJO_WEEKLY_ROOT=$dl/w KAJO_WEEKLY_QUICK=1 KAJO_WEEKLY_DEVICES=1 KAJO_WEEKLY_ONLY=devices KAJO_WEEKLY_DEVICE_LIST=$dl/none.txt \
  gtimeout 120 $root/scripts/weekly.sh > /dev/null 2>&1
n=$((n + 1)); [[ "$(tail -1 $dl/w/weekly.log 2>/dev/null)" == *"weekly done "*" failed=1 (devices)" ]] \
  || { print "FAIL: a weekly run that measured no device ended: $(tail -1 $dl/w/weekly.log 2>/dev/null)"; fail=1 }
n=$((n + 1)); head -10 $dl/w/*-quick/summary.md 2>/dev/null | grep -q '^NO DEVICE MEASURED: ' \
  || { print "FAIL: the summary's first lines do not say no device was measured"; fail=1 }
rm -rf $dl
# The headless VM on Linux (docs/modules/linux.md, part 6): each tier's
# pieces of the linux gate, by part 1's size rule, and the gate's answer
# when Docker is not reachable (a stand-in `docker` first on PATH that
# fails): a failed gate with that line, never a skip.
n=$((n + 1)); [[ $(print Sources/KajoVM/Marking/X.swift | $root/scripts/check-tier.sh --full --dry-run --paths - | grep '^  linux: ') == "  linux: scripts/linux.sh build golden kernel-test stop vm-tests vm-tests-load "* ]] \
  || { print "FAIL: the core tier's linux gate does not run its pieces"; fail=1 }
n=$((n + 1)); [[ $(print Package.swift | $root/scripts/check-tier.sh --full --dry-run --paths - | grep '^  linux: ') == "  linux: scripts/linux.sh build golden kernel-test stop [bound "* ]] \
  || { print "FAIL: the Swift tier's linux gate does not run its pieces"; fail=1 }
# The weekly run's pieces (GL_LINUX_PIECES unset): the tests plain and
# loaded, and no sanitizer piece (docs/decisions/63-linux.md).
wl=$(GL_ROOT=$root GL_OUT=/nonexistent GL_LINUX_PIECES= zsh -c 'source $GL_ROOT/scripts/gates-lib.sh; gl_spec linux; print -r -- $spec_cmd')
n=$((n + 1)); [[ $wl == "scripts/linux.sh build golden kernel-test stop vm-tests vm-tests-load" ]] \
  || { print "FAIL: the weekly run's linux gate runs: $wl"; fail=1 }
nd=$(mktemp -d ${TMPDIR:-/tmp}/kajo-nodocker-XXXXXX)
print '#!/bin/sh\necho "Cannot connect to the Docker daemon (stand-in)" >&2\nexit 1' > $nd/docker; chmod +x $nd/docker
ndout=$(PATH=$nd:$PATH KAJO_LINUX_OUT=$nd/out gtimeout 60 $root/scripts/linux.sh build 2>&1); ndrc=$?
n=$((n + 1)); [[ $ndrc == 1 && $ndout == *"linux: FAILED docker not reachable"* ]] \
  || { print "FAIL: the linux gate without Docker answered rc=$ndrc: $ndout"; fail=1 }
rm -rf $nd
# Small faults the Linux module found (docs/modules/linux-small-faults.md,
# part 4). The caller's KAJO_TEST_SIZE and KAJO_LINUX_DROP_LOOPS reach the
# container, and nothing else of the environment: a stand-in `docker` first
# on PATH records each `run`'s arguments and answers a piece's end line.
sd=$(mktemp -d ${TMPDIR:-/tmp}/kajo-standin-docker-XXXXXX)
cat > $sd/docker <<'STANDIN'
#!/bin/sh
case "$1" in
  version) echo 29.0.0-standin ;;
  image) echo sha256:0123456789abcdef0123 ;;
  run) shift; printf '%s\n' "$*" >> "$STANDIN_RUNS"; for a; do last=$a; done
       for a; do case $a in golden|stop|vm-tests|vm-tests-load) piece=$a ;; esac; done
       echo "linux-piece $piece rc=0 s=0 stand-in" ;;
  rm|ps) ;;
esac
exit 0
STANDIN
chmod +x $sd/docker
STANDIN_RUNS=$sd/runs1 PATH=$sd:$PATH KAJO_LOWER_BUILD=true KAJO_LINUX_OUT=$sd/out KAJO_TEST_SIZE=full gtimeout 60 $root/scripts/linux.sh golden > $sd/out1.txt 2>&1
n=$((n + 1)); grep -q -- '-e KAJO_TEST_SIZE=full ' $sd/runs1 2>/dev/null \
  || { print "FAIL: KAJO_TEST_SIZE=full did not reach the container: $(cat $sd/runs1 2>/dev/null)"; fail=1 }
STANDIN_RUNS=$sd/runs2 PATH=$sd:$PATH KAJO_LOWER_BUILD=true KAJO_LINUX_OUT=$sd/out KAJO_TEST_SIZE= KAJO_LINUX_DROP_LOOPS= FOO_NOT_PASSED=1 gtimeout 60 $root/scripts/linux.sh golden > $sd/out2.txt 2>&1
n=$((n + 1)); [[ -s $sd/runs2 ]] && ! grep -q -- ' -e ' $sd/runs2 \
  || { print "FAIL: the container got an environment the caller did not set: $(cat $sd/runs2 2>/dev/null)"; fail=1 }
STANDIN_RUNS=$sd/runs3 PATH=$sd:$PATH KAJO_LOWER_BUILD=true KAJO_LINUX_OUT=$sd/out KAJO_LINUX_DROP_LOOPS=3 gtimeout 60 $root/scripts/linux.sh vm-tests-load > $sd/out3.txt 2>&1
# The Release module's part 2: a lowering that does not build for Linux
# fails the gate with a line before any container starts.
STANDIN_RUNS=$sd/runs4 PATH=$sd:$PATH KAJO_LOWER_BUILD=false KAJO_LINUX_OUT=$sd/out gtimeout 60 $root/scripts/linux.sh golden > $sd/out4.txt 2>&1; lrc=$?
n=$((n + 1)); [[ $lrc == 1 && ! -s $sd/runs4 ]] && grep -q "linux: FAILED the lowering's library was not built for Linux" $sd/out4.txt \
  || { print "FAIL: the linux gate with no lowering answered rc=$lrc: $(cat $sd/out4.txt)"; fail=1 }
n=$((n + 1)); grep -q 'export KAJO_LOWER_LIB=\$L/libkajo_lower.so' $root/scripts/linux-inside.sh && grep -q 'kajo aot --full' $root/scripts/linux-inside.sh \
  || { print "FAIL: scripts/linux-inside.sh does not run kernels under the lowering"; fail=1 }
n=$((n + 1)); grep -q -- '-e KAJO_LINUX_DROP_LOOPS=3 ' $sd/runs3 2>/dev/null \
  || { print "FAIL: KAJO_LINUX_DROP_LOOPS did not reach the container: $(cat $sd/runs3 2>/dev/null)"; fail=1 }
rm -rf $sd
# Inside the container (no Docker here, so the script's text): a loaded
# piece prints its loops alive and fails under twelve; a test piece prints
# the size it saw; the stop piece runs both signals on both transports and
# never echoes the token line. The runs that show each are by hand
# (the doc's part 4).
li=$root/scripts/linux-inside.sh
n=$((n + 1)); grep -q 'what="$what loops_alive=$alive/$nloops"' $li && grep -q '\[ "$alive" -lt $nloops \] && { rc=1; what="$what LOST_LOOPS"; }' $li \
  || { print "FAIL: linux-inside.sh: the loaded pieces do not print and check their loops"; fail=1 }
n=$((n + 1)); grep -q 'test_size=${KAJO_TEST_SIZE:-unset}' $li \
  || { print "FAIL: linux-inside.sh: the test pieces do not print the size they saw"; fail=1 }
n=$((n + 1)); grep -q '^stop)$' $li && grep -q 'for proto in unix tcp; do for sig in TERM INT; do' $li \
  && ! grep -n 'kajo: token' $li | grep -v -e 'grep -v' -e '"kajo: token "\*) tok=' -e '# ' | grep -q . \
  || { print "FAIL: linux-inside.sh: the stop piece is missing, or a line other than a drop names the token line"; fail=1 }
# Change 2: the fuzz gate with stand-ins for scripts/fuzz.sh. Each target's
# behaviour is STANDIN_<target>: ok, fail (the run exits 1), fallback (no
# "libFuzzer build: ok" line), sleep (runs until killed, its pid in a file).
fz=$(mktemp -d ${TMPDIR:-/tmp}/kajo-fuzzgate-XXXXXX)
cat > $fz/fuzz.sh <<'STANDIN'
#!/bin/zsh
mode=$1 t=$2
b=${(P)${:-STANDIN_$t}:-ok}
if [[ $mode == --build ]]; then
  [[ $b == fallback ]] && { print "libFuzzer build failed: stand-in"; exit 0 }
  print "libFuzzer build: ok (stand-in)"; exit 0
fi
case $b in
  fail) print "stand-in $t fails"; exit 1 ;;
  sleep) print $$ > $STANDIN_PIDS/$t; exec sleep 300 ;;
  *) print "stat::number_of_executed_units: 12345"; exit 0 ;;
esac
STANDIN
chmod +x $fz/fuzz.sh
fuzzgate() {
  rm -rf $fz/out; mkdir -p $fz/out $fz/pids
  env "$@" KAJO_FUZZ_SH=$fz/fuzz.sh STANDIN_PIDS=$fz/pids zsh -c 'print $$ > $2/gate.pid; GL_ROOT=$1 GL_OUT=$2/out GL_FUZZ_SECS=1; source $1/scripts/gates-lib.sh; gl_init
    trap "gl_cleanup; exit 130" INT TERM; trap gl_cleanup EXIT; gl_gate fuzz' fg $root $fz
}
# killed <what> <pid file>: every stand-in started, none alive after a TERM
# to the process in the file (bounded waits).
killed() {
  for i in {1..300}; do [[ $(ls $fz/pids 2>/dev/null | wc -l | tr -d ' ') == 4 ]] && break; sleep 0.1; done
  kill -TERM $(<$2) 2>/dev/null
  for i in {1..100}; do kill -0 $(<$2) 2>/dev/null || break; sleep 0.1; done
  sleep 1
  local alive=() p started=$(ls $fz/pids | wc -l | tr -d ' ')
  for p in $fz/pids/*(N); do kill -0 $(<$p) 2>/dev/null && alive+=($(<$p)); done
  n=$((n + 1)); [[ $started == 4 && ${#alive} == 0 ]] \
    || { print "FAIL: $1: $started stand-ins started, alive after: ${alive:-none}"; fail=1 }
  for p in $alive; do kill -KILL $p 2>/dev/null; done
}
fuzzgate > /dev/null 2>&1; rc=$?
n=$((n + 1)); [[ $rc == 0 && $(grep -c ' end fuzz-[a-z]* rc=0 [0-9]*s runs=12345 build=ok$' $fz/out/gates.log) == 4 ]] \
  || { print "FAIL: the fuzz gate over four good stand-ins: rc=$rc, $(grep -c ' end fuzz-' $fz/out/gates.log) target lines"; fail=1 }
# The weekly margins: a gate's start line ends with its bound (the fuzz
# gate's is GL_FUZZ_SECS plus 3600), and margins.py tabulates the gate's
# time against it (the target lines are not gates).
n=$((n + 1)); grep -q ' start fuzz (swift: .*) bound=3601s$' $fz/out/gates.log \
  || { print "FAIL: the fuzz gate's start line does not end with bound=3601s: $(grep ' start fuzz' $fz/out/gates.log)"; fail=1 }
mt=$($root/scripts/margins.py $fz/out)
n=$((n + 1)); [[ $(print -r -- $mt | grep -c '^| fuzz' ) == 1 && $(print -r -- $mt | grep '^| fuzz |') == "| fuzz | 0 | "<->" | 3601 | 0.00 |  |" ]] \
  || { print "FAIL: margins.py's gate table over the fuzz gate: $(print -r -- $mt | grep '^| fuzz')"; fail=1 }
fuzzgate STANDIN_syntax=fail > /dev/null 2>&1; rc=$?
n=$((n + 1)); [[ $rc != 0 ]] && grep -q ' end fuzz-syntax rc=1 ' $fz/out/gates.log && grep -q ' end fuzz-kasm rc=0 ' $fz/out/gates.log \
  || { print "FAIL: the fuzz gate with one failing target: rc=$rc"; fail=1 }
fuzzgate STANDIN_protocol=fallback > /dev/null 2>&1; rc=$?
n=$((n + 1)); [[ $rc != 0 ]] && grep -q ' end fuzz-protocol rc=0 [0-9]*s runs=12345 build=fallback$' $fz/out/gates.log \
  || { print "FAIL: the fuzz gate counted a target without its 'libFuzzer build: ok' line: rc=$rc"; fail=1 }
# A killed gate leaves no fuzzer running: the runner's traps (gl_cleanup,
# as check-tier.sh and weekly.sh install them), and a TERM to the gate's
# script alone (what the gate's gtimeout sends at its bound).
sleepers=(STANDIN_kasm=sleep STANDIN_snapshot=sleep STANDIN_syntax=sleep STANDIN_protocol=sleep)
fuzzgate $sleepers > /dev/null 2>&1 &
killed "a fuzz gate killed through gl_cleanup" $fz/gate.pid
wait
rm -rf $fz/pids/*(N) $fz/out; mkdir -p $fz/out
( env $sleepers KAJO_FUZZ_SH=$fz/fuzz.sh STANDIN_PIDS=$fz/pids $root/scripts/fuzz-gate.sh 1 $fz/out kasm snapshot syntax protocol > /dev/null 2>&1 & print $! > $fz/script.pid; wait )  &
killed "the fuzz gate's script killed alone" $fz/script.pid
wait
rm -rf $fz
# Gate reliability (docs/modules/gate-reliability.md): a process a gate
# started that outlives it is found by its tag, logged, sampled, killed by
# pid and counted (leftover=<n> on the end line), and it fails the gate. The
# stand-in's child leaves the gate's process group for a session of its own
# (as `swift test`'s helper leaves for a group of its own) and sleeps; once
# with the gate killed at its bound, once with a gate that exits 0 and leaves
# its child behind. A gate that leaves nothing says leftover=0.
lo=$(mktemp -d ${TMPDIR:-/tmp}/kajo-leftover-XXXXXX)
print -l 'import os, sys, time' 'os.setsid()' 'open(sys.argv[1], "w").write(str(os.getpid()))' 'time.sleep(300)' > $lo/child.py
leftgate() {
  rm -rf $lo/out; mkdir -p $lo/out
  zsh -c 'GL_ROOT=$1 GL_OUT=$2/out LO=$2; source $1/scripts/gates-lib.sh
    functions[gl_spec_real]=$functions[gl_spec]
    gl_spec() {
      case $1 in
        leftover-killed) spec_cmd="python3 -I $LO/child.py $LO/child.pid & sleep 300"
                         spec_timeout=3 spec_load=0 spec_check=- ;;
        leftover-exit)   spec_cmd="python3 -I $LO/child.py $LO/child.pid & sleep 2; exit 0"
                         spec_timeout=60 spec_load=0 spec_check=- ;;
        leftover-none)   spec_cmd="sleep 1"; spec_timeout=60 spec_load=0 spec_check=- ;;
        *) gl_spec_real "$@" ;;
      esac
    }
    gl_init; trap "gl_cleanup; exit 130" INT TERM; trap gl_cleanup EXIT; gl_gate $3' lg $root $lo $1
}
for g in leftover-killed leftover-exit; do
  rm -f $lo/child.pid
  leftgate $g > /dev/null 2>&1; rc=$?
  cp=$(cat $lo/child.pid 2>/dev/null)
  n=$((n + 1))
  [[ $rc != 0 && -n $cp && -s $lo/out/leftover-$g-$cp.txt ]] && ! kill -0 $cp 2>/dev/null \
    && grep -q " end $g rc=[1-9][0-9]* [0-9]*s leftover=1$" $lo/out/gates.log && grep -q " leftover $g pid=$cp ppid=" $lo/out/gates.log \
    || { print "FAIL: the gate $g's leftover (rc=$rc, child ${cp:-none}): $(grep -E " (end|leftover) " $lo/out/gates.log 2>/dev/null | tr '\n' '/')"; fail=1 }
  [[ -n $cp ]] && kill -KILL $cp 2>/dev/null
done
leftgate leftover-none > /dev/null 2>&1; rc=$?
n=$((n + 1)); [[ $rc == 0 ]] && grep -q " end leftover-none rc=0 [0-9]*s leftover=0$" $lo/out/gates.log \
  || { print "FAIL: a gate that leaves nothing: rc=$rc $(grep ' end ' $lo/out/gates.log 2>/dev/null)"; fail=1 }
rm -rf $lo
# Inlined sends, part 3, step 0: a gate that calls xcodebuild or devicectl
# names `xcodebuild -version`'s two words on its start line (before bound=),
# a gate that does not names none, and the run's last word says when Xcode
# changed under it. The stand-in xcodebuild (GL_XCODEBUILD) reads its
# version from a file the stand-in gate rewrites.
xc=$(mktemp -d ${TMPDIR:-/tmp}/kajo-xcode-XXXXXX)
print -l '#!/bin/zsh' 'print "Xcode $(cat ${0:h}/v)"; print "Build version $(cat ${0:h}/b)"' > $xc/xcodebuild
chmod +x $xc/xcodebuild
print 27.2 > $xc/v; print 27B52 > $xc/b
xcgate() {
  zsh -c 'GL_ROOT=$1 GL_OUT=$2/out XC=$2 GL_XCODEBUILD=$2/xcodebuild; source $1/scripts/gates-lib.sh
    functions[gl_spec_real]=$functions[gl_spec]
    gl_spec() {
      case $1 in
        matrix-stand-in) spec_cmd="print 27.3 > $XC/v; print 27C47 > $XC/b"; spec_timeout=60 spec_load=0 spec_check=- ;;
        plain-stand-in)  spec_cmd="true"; spec_timeout=60 spec_load=0 spec_check=- ;;
        *) gl_spec_real "$@" ;;
      esac
    }
    gl_init; gl_xcode_start; gl_gate plain-stand-in; gl_gate matrix-stand-in; gl_gate plain-stand-in
    gl_log "done$(gl_xcode_change)"' xg $root $xc
}
xcgate > /dev/null 2>&1
n=$((n + 1))
[[ $(grep -c ' start matrix-stand-in (swift: .*) xcode=27.2/27B52 bound=60s$' $xc/out/gates.log) == 1 \
   && $(grep ' start plain-stand-in ' $xc/out/gates.log | grep -c xcode=) == 0 \
   && $(grep -c ' done xcode-changed=27.2/27B52->27.3/27C47$' $xc/out/gates.log) == 1 ]] \
  || { print "FAIL: Xcode's version in gates.log: $(grep -E ' (start|done)' $xc/out/gates.log 2>/dev/null | tr '\n' '/')"; fail=1 }
rm -rf $xc
# The review fixes, part 2, item 11 (tools.F5): shell-report.py --bar over a
# directory with rows passes and over one with none fails, and the Mac
# matrix gate's command fails when its matrix step fails (the scripts stood
# in for by GL_MAC_SHELL and GL_SHELL_MATRIX).
bars=$(mktemp -d ${TMPDIR:-/tmp}/kajo-bar-XXXXXX)
mkdir -p $bars/rows $bars/none
print 'mode=golden kind=st kernel=fib workers=1 run=1 ok=1 checksum=5' > $bars/rows/golden.txt
$root/scripts/shell-report.py --bar $bars/rows > /dev/null; rc=$?
n=$((n + 1)); [[ $rc == 0 ]] || { print "FAIL: --bar over rows: rc=$rc"; fail=1 }
$root/scripts/shell-report.py --bar $bars/none > /dev/null; rc=$?
n=$((n + 1)); [[ $rc == 1 ]] || { print "FAIL: --bar over no rows: rc=$rc"; fail=1 }
rc=$( GL_ROOT=$root GL_OUT=$bars/gate GL_MAC_SHELL=true GL_SHELL_MATRIX=false zsh -c 'source $GL_ROOT/scripts/gates-lib.sh; gl_spec matrix-mac; cd $GL_ROOT; zsh -c "$spec_cmd" > /dev/null 2>&1; print $?' )
n=$((n + 1)); [[ $rc != 0 ]] || { print "FAIL: the matrix gate passed with its matrix step failing"; fail=1 }
# main-flips (docs/modules/main-flips.md): --bar over mainload rows shows
# the main flips and the waits for the collector with the longest, a wait
# is shown and never folded into 0, the rows without the fields read "?",
# a row kind the report does not know is tabulated as UNKNOWN, and the
# report's mainload table has the rows.
mkdir -p $bars/ml
print 'at=1 mode=scenario run=1 tag=- scenario=storm young=offload workers=5 mainalloc=6000 mainwork=0 frames=1200 expected=1200 missed=0 main_flips=118 main_collector_waits=0 main_collector_wait_ms=0.000 main_collector_wait_max_ms=0.000 gc_ycMainCollectorWaits=0 gc_ycOnMain=0 gc_ycHost=0 thermal_start=fair thermal_end=fair' > $bars/ml/mainload.txt
print 'at=2 mode=scenario run=1 tag=- scenario=storm young=stw workers=5 mainalloc=6000 mainwork=0 frames=1200 expected=1200 missed=2 main_flips=0 main_collector_waits=0 main_collector_wait_ms=0.000 main_collector_wait_max_ms=0.000 gc_ycMainCollectorWaits=- gc_ycOnMain=- thermal_start=fair thermal_end=fair' >> $bars/ml/mainload.txt
print 'at=3 mode=scenario run=2 tag=- scenario=storm young=offload workers=5 mainalloc=6000 mainwork=0 frames=1199 expected=1200 missed=1 main_flips=121 main_collector_waits=3 main_collector_wait_ms=4.500 main_collector_wait_max_ms=2.250 gc_ycMainCollectorWaits=4 gc_ycMainCollectorWaitMaxMs=2.250 gc_ycOnMain=0 gc_ycHost=0 thermal_start=serious thermal_end=serious' >> $bars/ml/mainload.txt
print 'mode=golden kind=st kernel=fib workers=1 run=1 ok=1 checksum=5' > $bars/ml/golden.txt
print 'at=4 mode=scenario run=1 tag=- scenario=storm young=offload workers=5 missed=0 main_flips=7' > $bars/ml/brandnew.txt
bar=$($root/scripts/shell-report.py --bar $bars/ml); rc=$?
n=$((n + 1)); [[ $rc == 0 ]] || { print "FAIL: --bar over mainload rows: rc=$rc"; fail=1 }
n=$((n + 1)); [[ $bar == *"| main flips | main waits for the collector (longest ms) |"* ]] || { print "FAIL: --bar has no flips and waits columns"; fail=1 }
n=$((n + 1)); [[ $(print -r -- $bar | grep '^| mainload |') == *"| 239 | 3 (2.25) |"* ]] || { print "FAIL: --bar's mainload row does not show 239 flips and 3 waits (2.25 ms): $(print -r -- $bar | grep '^| mainload |')"; fail=1 }
n=$((n + 1)); [[ $(print -r -- $bar | grep '^| golden |') == *"| ? | ? |"* ]] || { print "FAIL: --bar's golden row does not read ? for flips and waits"; fail=1 }
n=$((n + 1)); [[ $(print -r -- $bar | grep '^| all |') == *"| 246 | 3 (2.25) |"* ]] || { print "FAIL: --bar's all row does not sum flips and waits"; fail=1 }
n=$((n + 1)); [[ $bar == *"| brandnew (UNKNOWN kind) | 1 |"* && $bar == *"does not know"*"brandnew.txt"* ]] || { print "FAIL: --bar dropped or did not name a row kind it does not know"; fail=1 }
n=$((n + 1)); [[ $bar == *"3 waits of the main worker for its collector, 4.500 ms, longest 2.250 ms"*"thermal serious->serious"* && $bar == *"1 waits for the collector outside the window"* ]] || { print "FAIL: --bar's notes do not name the row with waits"; fail=1 }
rep=$($root/scripts/shell-report.py $bars/ml); rc=$?
n=$((n + 1)); [[ $rc == 0 && $rep == *"### mainload"* && $(print -r -- $rep | grep -c '^| offload | [12] | 1[12][18] |') == 2 ]] || { print "FAIL: the report's mainload tables: rc=$rc"; fail=1 }
# The Delay row (docs/modules/delay-row.md): --bar over delays rows shows
# the Delays fired and the longest timer and Process lateness with the
# counts at 10 and 100 ms, a row with a Delay 100 ms late is named and
# changes no exit status, a row that fired none reads 0 and "-", a row with
# no Delay field (an old matrix) reads "?" and is not counted, a value that
# is not a number is UNKNOWN, and the report's delays tables have the rows.
mkdir -p $bars/dl
print 'at=1 mode=scenario run=1 tag=- scenario=idle young=offload workers=5 frames=1200 expected=1200 missed=0 tickers=20 tick_ms=100 tick_pri=2 tick_burst=0 delay_ended=20 delay_waits=2150 delay_noted=2150 delay_negative=0 delay_mean_ms=0.900 delay_max_ms=2.500 delay_late10ms=0 delay_late100ms=0 delay_p50_le_ms=0.9 delay_p99_le_ms=1.6 workers_cpu_ms=40.0 gc_delaysFired=2150 gc_delayLateMeanMs=0.700 gc_delayLateMaxMs=2.100 gc_delaysLate10ms=0 gc_delaysLate100ms=0 thermal_start=fair thermal_end=fair' > $bars/dl/delays.txt
print 'at=2 mode=scenario run=1 tag=- scenario=storm young=offload workers=5 frames=1200 expected=1200 missed=0 tickers=20 tick_ms=100 tick_pri=2 tick_burst=0 delay_ended=20 delay_waits=2100 delay_noted=2100 delay_negative=0 delay_mean_ms=3.000 delay_max_ms=131.500 delay_late10ms=7 delay_late100ms=1 delay_p50_le_ms=1.2 delay_p99_le_ms=30.0 workers_cpu_ms=69000.0 gc_delaysFired=2100 gc_delayLateMeanMs=0.800 gc_delayLateMaxMs=12.250 gc_delaysLate10ms=2 gc_delaysLate100ms=0 thermal_start=serious thermal_end=serious' >> $bars/dl/delays.txt
print 'at=3 mode=scenario run=1 tag=- scenario=ring young=offload workers=5 frames=1200 expected=1200 missed=0 gc_delaysFired=0 gc_delayLateMeanMs=- gc_delayLateMaxMs=0.000 gc_delaysLate10ms=0 gc_delaysLate100ms=0' > $bars/dl/scenarios.txt
print 'mode=golden kind=st kernel=fib workers=1 run=1 ok=1 checksum=5' > $bars/dl/golden.txt
print 'at=4 mode=scenario run=1 tag=- scenario=idle young=offload workers=5 frames=1200 expected=1200 missed=0 hog=1 gc_delaysFired=abc gc_delayLateMeanMs=- gc_delayLateMaxMs=0.000 gc_delaysLate10ms=0 gc_delaysLate100ms=0' > $bars/dl/hog.txt
bar=$($root/scripts/shell-report.py --bar $bars/dl); rc=$?
n=$((n + 1)); [[ $rc == 0 ]] || { print "FAIL: --bar over delays rows (a late Delay is not judged): rc=$rc"; fail=1 }
n=$((n + 1)); [[ $bar == *"| Delays fired | Delays late, longest ms (at 10 ms / 100 ms or more) |"* ]] || { print "FAIL: --bar has no Delay columns"; fail=1 }
n=$((n + 1)); [[ $(print -r -- $bar | grep '^| delays |') == *"| 4250 | timer 12.25 / Process 131.50 (10 ms: 2 / 7, 100 ms: 0 / 1) |"* ]] || { print "FAIL: --bar's delays row: $(print -r -- $bar | grep '^| delays |')"; fail=1 }
n=$((n + 1)); [[ $(print -r -- $bar | grep '^| scenarios |') == *"| 0 | - |"* ]] || { print "FAIL: a row that fired no Delay does not read 0 and -: $(print -r -- $bar | grep '^| scenarios |')"; fail=1 }
n=$((n + 1)); [[ $(print -r -- $bar | grep '^| golden |') == *"| ? | ? | ? | ? |"* ]] || { print "FAIL: a row without the Delay fields does not read ?: $(print -r -- $bar | grep '^| golden |')"; fail=1 }
n=$((n + 1)); [[ $(print -r -- $bar | grep '^| hog |') == *"UNKNOWN"* && $bar == *"UNKNOWN Delay value (gc_delaysFired=abc)"* ]] || { print "FAIL: a Delay value that is not a number is not UNKNOWN: $(print -r -- $bar | grep '^| hog |')"; fail=1 }
n=$((n + 1)); [[ $(print -r -- $bar | grep '^| all |') == *"| 4250 + UNKNOWN 1 | timer 12.25 / Process 131.50 (10 ms: 2 / 7, 100 ms: 0 / 1) UNKNOWN |"* ]] || { print "FAIL: --bar's all row does not sum the Delays: $(print -r -- $bar | grep '^| all |')"; fail=1 }
n=$((n + 1)); [[ $bar == *"delays: a Delay 100 ms late or more: timer 0 (longest 12.250 ms), Process 1 (longest 131.500 ms) of 2100 fired (thermal serious->serious)"* && $(print -r -- $bar | grep -c '100 ms late or more') == 1 ]] || { print "FAIL: --bar's notes do not name the one row with a Delay 100 ms late"; fail=1 }
rep=$($root/scripts/shell-report.py $bars/dl); rc=$?
n=$((n + 1)); [[ $rc == 0 && $rep == *"### delays"* && $(print -r -- $rep | grep -cE '^\| (idle|storm) \| 20 \| 100 \| 2 \| 0 \| 1 \|') == 2 && $(print -r -- $rep | grep -cE '^\| (idle|storm) \| 1 \| 21[05]0 \|') == 2 ]] || { print "FAIL: the report's delays tables: rc=$rc"; fail=1 }
# A strict timer for a Delay (docs/modules/strict-delay-timer.md): the
# delays tables end with the timer's form and the process's idle and
# interrupt wake-ups and energy; the medians group by the form, and a row
# from before the module (no form, no wake-ups) reads "-".
mkdir -p $bars/df
for form in now strict; do
  for run in 1 2; do
    print "at=$run mode=scenario run=$run tag=- scenario=idle young=offload workers=5 frames=1200 expected=1200 missed=0 tickers=20 tick_ms=100 tick_pri=2 tick_burst=0 delaytimer=$form delay_ended=20 delay_waits=2150 gc_delaysFired=2150 gc_delayLateMeanMs=0.700 gc_delayLateMaxMs=2.100 gc_delaysLate10ms=0 gc_delaysLate100ms=0 ru_energy_mj=12$run.0 ru_idle_wkups=$([[ $form == now ]] && print 80$run || print 90$run) ru_int_wkups=50$run thermal_start=fair thermal_end=fair" >> $bars/df/delays.txt
  done
done
print 'at=9 mode=scenario run=1 tag=- scenario=storm young=offload workers=5 frames=1200 expected=1200 missed=0 tickers=20 tick_ms=100 tick_pri=2 tick_burst=0 delay_ended=20 delay_waits=2100 gc_delaysFired=2100 gc_delayLateMeanMs=0.800 gc_delayLateMaxMs=12.250 gc_delaysLate10ms=2 gc_delaysLate100ms=0 thermal_start=fair thermal_end=fair' >> $bars/df/delays.txt
rep=$($root/scripts/shell-report.py $bars/df); rc=$?
n=$((n + 1)); [[ $rc == 0 && $(print -r -- $rep | grep -cE '^\| idle \| 20 \| 100 \| 2 \| 0 \| 2 \|') == 2 && $(print -r -- $rep | grep '^| idle | 20 |' | grep -cF '| strict | 902 [901–902] / 502 [501–502] | 121.5 [121.0–122.0] |') == 1 && $(print -r -- $rep | grep '^| idle | 20 |' | grep -cF '| now | 802 [801–802] / 502 [501–502] |') == 1 && $(print -r -- $rep | grep '^| storm ' | grep -cF '| - | - / - | - |') == 2 && $(print -r -- $rep | grep '^| idle | 2 | 2150 ' | grep -cF '| strict | 902 / 502 | 122.0 |') == 1 ]] || { print "FAIL: the delays tables' timer form and wake-ups: rc=$rc"; print -r -- $rep | grep -E '^\| (idle|storm) '; fail=1 }
# Inlined sends, part 2b, step 0 item 2: a device's line that ends in two
# carriage returns is one row, not a row and an empty one.
mkdir -p $bars/cr
printf 'at=1 mode=scenario run=1 tag=- scenario=idle young=offload workers=5 hog=1 frames=8 expected=1200 missed=1192\r\r\nat=2 mode=scenario run=2 tag=- scenario=idle young=offload workers=5 hog=1 frames=8 expected=1200 missed=1192\r\n' > $bars/cr/hog.txt
bar=$($root/scripts/shell-report.py --bar $bars/cr); rc=$?
n=$((n + 1)); [[ $rc == 0 && $(print -r -- $bar | grep '^| hog |') == "| hog | 2 |"* ]] || { print "FAIL: --bar counts an empty piece of a line as a row: $(print -r -- $bar | grep '^| hog |')"; fail=1 }
rm -rf $bars
# Serving under the JIT, step 0c (docs/modules/jit-serving.md): the A/B's
# table over a small fixture is the committed expected.md byte for byte
# (two places, the mark that says what is known); with equal places it
# prints no mark; a checksum that differs is exit 1.
af=$root/Tests/KajoCompilerTests/Fixtures/ab-table
at=$(mktemp -d ${TMPDIR:-/tmp}/kajo-abtable-XXXXXX)
$root/scripts/ab-table.py $af/bench.txt > $at/got.md; rc=$?
n=$((n + 1)); [[ $rc == 0 ]] && cmp -s $at/got.md $af/expected.md \
  || { print "FAIL: ab-table.py over its fixture differs from expected.md (rc=$rc):"; diff $at/got.md $af/expected.md | head -10; fail=1 }
sed 's/0x000000010003d360 mod64=32$/0x000000010003ad80 mod64=0/' $af/bench.txt > $at/same.txt
got=$($root/scripts/ab-table.py $at/same.txt); rc=$?
n=$((n + 1)); [[ $rc == 0 && $got != *"PLACES DIFFER"* && $got == "loop: base interpret=0x000000010003ad80 mod64=0, head interpret=0x000000010003ad80 mod64=0"* ]] \
  || { print "FAIL: ab-table.py marks equal places (rc=$rc): $(print -r -- $got | head -1)"; fail=1 }
sed 's/side=head ms=990.0 checksum=24682992/side=head ms=990.0 checksum=24682993/' $af/bench.txt > $at/diff.txt
got=$($root/scripts/ab-table.py $at/diff.txt); rc=$?
n=$((n + 1)); [[ $rc == 1 && $got == *"DIFF 24682992,24682993"* ]] || { print "FAIL: ab-table.py with a checksum that differs: rc=$rc"; fail=1 }
rm -rf $at
# The weekly margins (docs/modules/weekly-margins.md): margins.py over its
# fixtures (a plain row, a row over THIN, a value past its bound, a line
# with a field missing and one quoted inside another line, two lines of one
# name, a name absent from a gate, an empty gate file, a missing one,
# interleaved lines, gates.log with and without bounds, --previous with a
# name gone) is the committed expected.md byte for byte; the sample line
# the Swift helpers' tests read parses to its fields; a usage error is 2.
mf=$root/Tests/KajoCompilerTests/Fixtures/margins
ms=$(mktemp -d ${TMPDIR:-/tmp}/kajo-margins-XXXXXX)
(cd $mf && $root/scripts/margins.py run --previous previous) > $ms/got.md; rc=$?
n=$((n + 1)); [[ $rc == 0 ]] && cmp -s $ms/got.md $mf/expected.md \
  || { print "FAIL: margins.py over its fixtures differs from expected.md (rc=$rc):"; diff $ms/got.md $mf/expected.md | head -20; fail=1 }
rm -f $ms/got.md
cp $mf/sample-line.txt $ms/tsan-load.txt
got=$($root/scripts/margins.py $ms); rc=$?
n=$((n + 1)); [[ $rc == 0 && $(print -r -- $got | grep '^| Sample') == "| Sample.until.ready | quiet | s | 12.5/60.0 (0.21) | 0.21 |  |" && $got != *UNKNOWN* ]] \
  || { print "FAIL: the sample line does not read as name Sample.until.ready, quiet, 12.5 of 60 s: $(print -r -- $got | grep -E '^\| Sample|UNKNOWN')"; fail=1 }
$root/scripts/margins.py > /dev/null 2>&1; rc1=$?
$root/scripts/margins.py $ms/nothing-here > /dev/null 2>&1; rc2=$?
$root/scripts/margins.py $ms --bogus > /dev/null 2>&1; rc3=$?
n=$((n + 1)); [[ $rc1 == 2 && $rc2 == 2 && $rc3 == 2 ]] || { print "FAIL: margins.py's usage errors exit $rc1 $rc2 $rc3, want 2"; fail=1 }
# summary.md's --previous: the last finished non-quick weekly run's
# directory, never this run's own, nothing when there is none.
mkdir -p $ms/w/a $ms/w/b $ms/w/c-quick
prevdir() { zsh -c 'GL_ROOT=$1; source $1/scripts/gates-lib.sh; gl_weekly_previous_dir $2 $3' pd $root $1 $2 }
print -l "2026-11-01 02:00:00 weekly start $ms/w/a commit x quick=0 devices=1" "2026-11-01 05:00:00 weekly done $ms/w/a failed=0" \
  "2026-11-02 02:00:00 weekly start $ms/w/c-quick commit x quick=1 devices=0" "2026-11-02 03:00:00 weekly done $ms/w/c-quick failed=0" \
  "2026-11-03 02:00:00 weekly start $ms/w/b commit x quick=0 devices=1" > $ms/weekly.log
n=$((n + 1)); [[ $(prevdir $ms/weekly.log $ms/w/b) == $ms/w/a ]] || { print "FAIL: the weekly's previous run is '$(prevdir $ms/weekly.log $ms/w/b)', want $ms/w/a"; fail=1 }
print "2026-11-03 05:00:00 weekly done $ms/w/b failed=0" >> $ms/weekly.log
n=$((n + 1)); [[ $(prevdir $ms/weekly.log $ms/w/b) == $ms/w/a ]] || { print "FAIL: a run was its own previous: '$(prevdir $ms/weekly.log $ms/w/b)'"; fail=1 }
: > $ms/weekly.log
n=$((n + 1)); [[ -z $(prevdir $ms/weekly.log $ms/w/b) ]] || { print "FAIL: an empty weekly.log gave a previous run"; fail=1 }
rm -rf $ms
# Check time (docs/modules/check-time.md, part 4): the by-hand variants'
# runner judges an output as recorded: a variant expected to fail fails
# with its message (a pass, or a failure without the message, is the
# runner's failure), a forcing condition passes with its line; the list
# has every variant; a usage error is 2.
bv=$(mktemp -d ${TMPDIR:-/tmp}/kajo-broken-XXXXXX)
print 'error: Process ... exited with unexpected signal code 11' > $bv/crash.txt
print '✔ Test theToolsDevelopTheImageTheyRunIn() passed after 9.1 seconds.' > $bv/pass.txt
judged() { $root/scripts/broken-variants.sh --judge "$@" }
for c in "fail|exited with unexpected signal code 11|1|crash.txt|ok" "fail|exited with unexpected signal code 11|0|crash.txt|FAILED" \
         "fail|exited with unexpected signal code 11|1|pass.txt|FAILED" "pass|theToolsDevelopTheImageTheyRunIn() passed|0|pass.txt|ok" \
         "pass|theToolsDevelopTheImageTheyRunIn() passed|1|pass.txt|FAILED" "pass|theToolsDevelopTheImageTheyRunIn() passed|0|crash.txt|FAILED"; do
  local -a w=("${(@s:|:)c}")
  got=$(judged ${w[1]} "${w[2]}" ${w[3]} $bv/${w[4]})
  n=$((n + 1)); [[ $got == ${w[5]} ]] || { print "FAIL: broken-variants judged '$c' as $got"; fail=1 }
done
n=$((n + 1)); [[ $($root/scripts/broken-variants.sh --list | tr '\n' ' ') == "delay-end shell-close closed-shell-runTurn closed-shell-spawn closed-shell-liveProcessCount tools-hold-install tools-hold-loop " ]] \
  || { print "FAIL: broken-variants --list: $($root/scripts/broken-variants.sh --list | tr '\n' ' ')"; fail=1 }
$root/scripts/broken-variants.sh > /dev/null 2>&1; rc1=$?
$root/scripts/broken-variants.sh --judge fail x > /dev/null 2>&1; rc2=$?
n=$((n + 1)); [[ $rc1 == 2 && $rc2 == 2 ]] || { print "FAIL: broken-variants' usage errors exit $rc1 $rc2, want 2"; fail=1 }
# The shards side by side (part 2): with a stand-in swift, the build runs
# once, each shard runs with --skip-build --ignore-lock and its own
# selection (together every test once: the VM tests but the random
# programs, the random programs but the resumed ones, the resumed ones,
# the compiler tests but the tools', then alone the tools'), the output is the
# shards' in order, and a failing shard fails the run.
cat > $bv/swift <<'STANDIN'
#!/bin/zsh
print -r -- "$*" >> ${0:h}/calls.txt
[[ $1 == build ]] && exit 0
print "shard ran: $*"
[[ "$*" == *${STANDIN_FAIL:-none}* ]] && exit 1
exit 0
STANDIN
chmod +x $bv/swift
KAJO_SWIFT=$bv/swift $root/scripts/test-bundles.sh $bv/out/x --sanitize=thread > $bv/run.txt 2>&1; rc=$?
want="test --skip-build --ignore-lock --sanitize=thread --filter KajoCompilerTests --skip ToolsTests|PhoneTransportTests|ProjectDirectoryTests|DebuggerProtocolTests|DevelopmentAnswersTests/test --skip-build --ignore-lock --sanitize=thread --filter KajoVMTests --skip randomPrograms/test --skip-build --ignore-lock --sanitize=thread --filter ToolsTests|PhoneTransportTests|ProjectDirectoryTests|DebuggerProtocolTests|DevelopmentAnswersTests/test --skip-build --ignore-lock --sanitize=thread --filter randomPrograms --skip randomProgramsResume/test --skip-build --ignore-lock --sanitize=thread --filter randomProgramsResume/"
n=$((n + 1)); [[ $rc == 0 && $(grep -c '^build --build-tests --sanitize=thread$' $bv/calls.txt) == 1 \
  && $(grep '^test ' $bv/calls.txt | sort | tr '\n' '/') == $want \
  && $(grep '^shard ran' $bv/run.txt | sed 's/.*--filter //' | tr '\n' '/') == "KajoVMTests --skip randomPrograms/randomPrograms --skip randomProgramsResume/randomProgramsResume/KajoCompilerTests --skip ToolsTests|PhoneTransportTests|ProjectDirectoryTests|DebuggerProtocolTests|DevelopmentAnswersTests/ToolsTests|PhoneTransportTests|ProjectDirectoryTests|DebuggerProtocolTests|DevelopmentAnswersTests/" \
  && $(grep -c '^test-bundles: phase of ' $bv/run.txt) == 2 ]] \
  || { print "FAIL: test-bundles over a stand-in (rc=$rc): $(cat $bv/calls.txt $bv/run.txt | tr '\n' '/')"; fail=1 }
STANDIN_FAIL=KajoCompilerTests KAJO_SWIFT=$bv/swift $root/scripts/test-bundles.sh $bv/out/x > $bv/run2.txt 2>&1; rc=$?
n=$((n + 1)); [[ $rc != 0 && $(grep -c '^shard ran' $bv/run2.txt) == 5 && $(grep -c 'shard compiler rc=1' $bv/run2.txt) == 1 ]] || { print "FAIL: test-bundles with a failing shard: rc=$rc"; fail=1 }
rm -rf $bv
# The weekly run sets the full size for every gate; a tier sets nothing.
n=$((n + 1)); grep -q '^export KAJO_TEST_SIZE=full$' $root/scripts/weekly.sh && ! grep -q 'KAJO_TEST_SIZE' $root/scripts/check-tier.sh $root/scripts/gates-lib.sh \
  || { print "FAIL: KAJO_TEST_SIZE=full is not the weekly's alone"; fail=1 }
# The Mac apps under the hot JIT (docs/modules/mac-apps-jit.md): the
# mac-shell-tests gate's check fails on a silent fallback of the Mac shell's
# default (mode=dev), and on a missing mode=dev line, and passes on the hot
# JIT said by the host and the image.
mt=$(mktemp -d ${TMPDIR:-/tmp}/kajo-mactests-XXXXXX)
tl='at=1 mode=tests run=1 tag=- total=271 passed=271 failed=0 errored=0 answer=0 vm_error=0 ms=1 image=development engine=interpreter'
dl='at=1 mode=dev run=1 tag=- opened=1 protocol=/x.sock session_engine=jit-hot image=development engine=jit-hot jit_lowered=0'
fb='at=1 mode=dev run=1 tag=- opened=1 protocol=/x.sock session_engine=interpreter image=development engine=interpreter fallback=no-lowering'
# The default's rule, fourth reading: mode=dev jit=off's line, the interpreter.
il='at=1 mode=dev run=1 tag=- opened=1 protocol=/x.sock session_engine=interpreter image=development engine=interpreter'
# The hot JIT's set-up, step 0a: the tests mode under jit=hot, compiled
# (passes), compiling nothing, fallen back, and with a failed test (fail).
hl='at=1 mode=tests run=2 tag=- total=271 passed=271 failed=0 errored=0 answer=0 vm_error=0 ms=1 image=development engine=jit-hot jit_lowered=507 jit_groups=507 jit_entered=4483617 jit_stopped=-'
for c in "0 $tl\n$dl\n$il\n$hl" "1 $tl\n$dl\n$il" "1 $tl" "1 $tl\n$fb\n$il\n$hl" "1 ${tl/failed=0/failed=1}\n$dl\n$il\n$hl" \
         "1 $tl\n$dl\n$il\n${hl/jit_lowered=507/jit_lowered=0}" "1 $tl\n$dl\n$il\n${hl/jit_entered=4483617/jit_entered=0}" \
         "1 $tl\n$dl\n$il\n${hl/failed=0/failed=1}" "1 $tl\n$dl\n$il\n${hl/jit_stopped=-/jit_stopped=- fallback=refused}" \
         "1 $tl\n$dl\n$hl" "1 $tl\n$il\n$hl" "1 $tl\n$dl\n$il\n$fb\n$hl"; do
  print -- "${c#* }" > $mt/rows.txt
  ( source $root/scripts/gates-lib.sh > /dev/null 2>&1; gl_check_mactests $mt/rows.txt ); rc=$?
  n=$((n + 1)); [[ $rc == 0 && ${c%% *} == 0 || $rc != 0 && ${c%% *} == 1 ]] \
    || { print "FAIL: gl_check_mactests on '${c#* }' answered $rc"; fail=1 }
done
rm -rf $mt
# Inlined sends, part 2b, step 0 item 1: jit-default counts each summary
# once. Each `kajo test` summary prints its native event twice (the event
# stream's line and `native: `); one summary with the forms on and one with
# them off made 2 matching lines and passed before.
jt=$(mktemp -d ${TMPDIR:-/tmp}/kajo-jitdefault-XXXXXX)
ks='kajo test: engine=jit-hot verify=stops verifies=0'
ev_on='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"9123976","jitSpecialSends":"1","jitSpecialSendsMade":"19556269","jitInline":"1","jitInlined":"27588703","jitPrimForms":"1","jitPrimAnswers":"13894205","jitExecForms":"1","jitExecClassOf":"2977435","jitBlocks":"1","jitBlocksAdded":"80","jitAllocForms":"1","jitAllocClosures":"3778348","jitAllocPrims":"1","jitAllocBasicNew":"954348"}'
ev_off='{"v":1,"kind":"native","jitSpecialForms":"0","jitFormSize":"0","jitSpecialSends":"1","jitSpecialSendsMade":"19556269","jitInline":"1","jitInlined":"27588703","jitPrimForms":"1","jitPrimAnswers":"13894205","jitExecForms":"1","jitExecClassOf":"2977435","jitBlocks":"1","jitBlocksAdded":"80","jitAllocForms":"1","jitAllocClosures":"3778348","jitAllocPrims":"1","jitAllocBasicNew":"954348"}'
ev_quiet='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"0","jitSpecialSends":"1","jitSpecialSendsMade":"19556269","jitInline":"1","jitInlined":"27588703","jitPrimForms":"1","jitPrimAnswers":"13894205","jitExecForms":"1","jitExecClassOf":"2977435","jitBlocks":"1","jitBlocksAdded":"80","jitAllocForms":"1","jitAllocClosures":"3778348","jitAllocPrims":"1","jitAllocBasicNew":"954348"}'
# Inlined sends, part 3's rule (~/kajo-scratch/inlining/v3/rule/read2.txt):
# the primitive forms and the exec forms are on by default; a summary with
# one of them off or idle fails.
ev_noprim='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"9123976","jitSpecialSends":"1","jitSpecialSendsMade":"19556269","jitInline":"1","jitInlined":"27588703","jitPrimForms":"0","jitPrimAnswers":"0","jitExecForms":"1","jitExecClassOf":"2977435","jitBlocks":"1","jitBlocksAdded":"80","jitAllocForms":"1","jitAllocClosures":"3778348","jitAllocPrims":"1","jitAllocBasicNew":"954348"}'
ev_noexec='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"9123976","jitSpecialSends":"1","jitSpecialSendsMade":"19556269","jitInline":"1","jitInlined":"27588703","jitPrimForms":"1","jitPrimAnswers":"13894205","jitExecForms":"0","jitExecClassOf":"0","jitBlocks":"1","jitBlocksAdded":"80","jitAllocForms":"1","jitAllocClosures":"3778348","jitAllocPrims":"1","jitAllocBasicNew":"954348"}'
# Part 2b: the special sends and inlining on by default; a summary with
# either off, or with nothing made or inlined, fails.
ev_nosends='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"9123976","jitSpecialSends":"0","jitSpecialSendsMade":"0","jitInline":"1","jitInlined":"27588703"}'
ev_noinline='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"9123976","jitSpecialSends":"1","jitSpecialSendsMade":"19556269","jitInline":"0","jitInlined":"0"}'
ev_nomade='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"9123976","jitSpecialSends":"1","jitSpecialSendsMade":"0","jitInline":"1","jitInlined":"0"}'
# Inlined sends, part 4's rule (~/kajo-scratch/inlining/v4/rule/read2.txt
# and the pooled second block): the allocation forms are on by default; a
# summary with the forms off or no closure made fails.
ev_noalloc='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"9123976","jitSpecialSends":"1","jitSpecialSendsMade":"19556269","jitInline":"1","jitInlined":"27588703","jitPrimForms":"1","jitPrimAnswers":"13894205","jitExecForms":"1","jitExecClassOf":"2977435","jitBlocks":"1","jitBlocksAdded":"80","jitAllocForms":"0","jitAllocClosures":"0","jitAllocPrims":"1","jitAllocBasicNew":"954348"}'
# Calling C, part 1, part 0 a: a method's blocks compiled with it are on by
# default; a summary with them off or no block added fails.
ev_noblocks='{"v":1,"kind":"native","jitSpecialForms":"1","jitFormSize":"9123976","jitSpecialSends":"1","jitSpecialSendsMade":"19556269","jitInline":"1","jitInlined":"27588703","jitPrimForms":"1","jitPrimAnswers":"13894205","jitExecForms":"1","jitExecClassOf":"2977435","jitBlocks":"0","jitBlocksAdded":"0","jitAllocForms":"1","jitAllocClosures":"3778348","jitAllocPrims":"1","jitAllocBasicNew":"954348"}'
sd='serve-default ok kajo: engine=jit-hot session=jit-hot'
for c in "0 $ev_on\n$ks\nnative: $ev_on\n$ev_on\n$ks\nnative: $ev_on\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_off\n$ks\nnative: $ev_off\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_on\n$ks\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_quiet\n$ks\nnative: $ev_quiet\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_on\n$ks\nnative: $ev_on" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_nosends\n$ks\nnative: $ev_nosends\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_noinline\n$ks\nnative: $ev_noinline\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_nomade\n$ks\nnative: $ev_nomade\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_noprim\n$ks\nnative: $ev_noprim\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_noexec\n$ks\nnative: $ev_noexec\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_noalloc\n$ks\nnative: $ev_noalloc\n$sd" \
         "1 $ev_on\n$ks\nnative: $ev_on\n$ev_noblocks\n$ks\nnative: $ev_noblocks\n$sd"; do
  print -- "${c#* }" > $jt/out.txt
  ( source $root/scripts/gates-lib.sh > /dev/null 2>&1; gl_check_jitdefault $jt/out.txt ); rc=$?
  n=$((n + 1)); [[ $rc == 0 && ${c%% *} == 0 || $rc != 0 && ${c%% *} == 1 ]] \
    || { print "FAIL: gl_check_jitdefault on case ${c%% *} answered $rc: $(tail -1 $jt/out.txt)"; fail=1 }
done
rm -rf $jt
# docs only: exit 0 at once, saying so.
out=$(print docs/x.md | $root/scripts/check-tier.sh --paths -); rc=$?
n=$((n + 1))
[[ $rc == 0 && $out == *"nothing owed"* ]] || { print "FAIL: docs only: rc=$rc"; fail=1 }
# Process 2, step C (docs/modules/process-2.md): `just check` runs the fast
# gate; --full and --tier run the tiers above. The fast gate's list for each
# kind of diff: the fixed part, then the short gates that read the file.
fast() { print -l -- "$@" | $root/scripts/check-tier.sh --dry-run --paths - | sed -n 's/^  \([a-z0-9-]*\): .*/\1/p' | tr '\n' ' ' }
check_fast() {
  local want=$1; shift
  local got=$(fast "$@")
  n=$((n + 1))
  [[ ${got% } == $want ]] || { print "FAIL: the fast gate for $* is '$got', want '$want'"; fail=1 }
}
fx="check-tier-test clean-build swift-test kernel-test jit-default"
check_fast "" docs/x.md
check_fast "$fx" Tests/KajoCompilerTests/ToolsTests.swift
check_fast "$fx linux" Tests/KajoVMTests/Workers/SafepointTests.swift
check_fast "$fx golden linux" Tests/KajoVMTests/Fixtures/kernels/fib.kasm
check_fast "$fx" justfile
check_fast "$fx" scripts/gates-lib.sh
check_fast "$fx" scripts/foreign-device.sh
check_fast "$fx new-check" scripts/foreign-probe.sh
check_fast "$fx" scripts/expected-results.txt
check_fast "$fx golden linux" scripts/golden.sh
check_fast "$fx arc-check" scripts/check-hot-path-arc.sh
check_fast "$fx seeded" scripts/seeded.sh
check_fast "$fx native-golden native-kernel-test native-cc native-late native-memory native-jit" scripts/native-check.sh
check_fast "$fx lower-test native-golden native-kernel-test native-cc" scripts/lower-build.sh
check_fast "$fx ab" scripts/ab.sh
check_fast "$fx apps" scripts/apps-check.sh
check_fast "$fx new-check" scripts/dist.sh
check_fast "$fx linux" scripts/linux-inside.sh
check_fast "$fx mac-shell-tests" scripts/mac-shell.sh
check_fast "$fx" scripts/shell-matrix.sh
check_fast "$fx" scripts/device.sh
check_fast "$fx" scripts/fuzz.sh
for d in ObjectMemory Interpreter Loader Workers Processes Nursery Marking Relocation YoungCollection ObjectModel Native Platform Foreign; do
  check_fast "$fx ios-check arc-check golden linux" Sources/KajoVM/$d/X.swift
done
check_fast "$fx ios-check golden linux apps" Sources/KajoVM/Shell/Shell.swift
check_fast "$fx ios-check golden linux apps" Sources/KajoVM/Headless.swift
check_fast "$fx linux apps" Sources/KajoAOT/Options.swift
check_fast "$fx lower-test linux" lower/src/lib.rs
check_fast "$fx model-check" models/Package.swift
check_fast "$fx linux apps" Sources/KajoDev/Client.swift
check_fast "$fx golden linux apps" Sources/KajoCompiler/Compiler.swift
check_fast "$fx golden linux" Sources/kajo/main.swift
check_fast "$fx linux new-check" Sources/KajoForeign/Engine.swift
check_fast "$fx linux new-check" Sources/KajoGenerator/Generator.swift
for d in KajoApp KajoAppDevelopment KajoAppJit; do check_fast "$fx apps new-check" Sources/$d/X.swift; done
check_fast "$fx apps" Sources/KajoShellCore/Runtime.swift
check_fast "$fx apps" apps/KajoShell-macOS/project.yml
check_fast "$fx arc-check golden linux apps new-check" Package.swift
check_fast "$fx golden build-image dev-image tools-test mac-shell-tests" kernel/Objects/Object.class.st
for f in tools/Client/DevClient.class.st types/Checker/TypeChecker.class.st apps/Shared/smalltalk/demo.st; do
  check_fast "$fx build-image dev-image tools-test mac-shell-tests" $f
done
# Two files owe both files' gates, each once, in the one order.
check_fast "$fx ios-check arc-check golden lower-test linux" lower/src/lib.rs Sources/KajoVM/Marking/X.swift
check_fast "$fx" scripts/no-such-gate-script.sh
n=$((n + 1)); [[ $(print scripts/no-such-gate-script.sh | $root/scripts/check-tier.sh --dry-run --paths -) == *"UNKNOWN script: scripts/no-such-gate-script.sh"* ]] \
  || { print "FAIL: the fast gate does not say an unknown script"; fail=1 }
# The fast gate's linux is the four short pieces; the mode is said in both.
n=$((n + 1)); [[ $(print Sources/KajoVM/Marking/X.swift | $root/scripts/check-tier.sh --dry-run --paths - | grep '^  linux: ') == "  linux: scripts/linux.sh build golden kernel-test stop [bound "* ]] \
  || { print "FAIL: the fast gate's linux gate does not run its four pieces"; fail=1 }
mode() { print Package.swift | $root/scripts/check-tier.sh "$@" --dry-run --paths - | sed -n 's/^mode: \([a-z]*\).*/\1/p' }
n=$((n + 1)); [[ "$(mode) $(mode --full) $(mode --tier core) $(mode --only 'soak seeded')" == "fast full full only" ]] \
  || { print "FAIL: the dry run's modes are '$(mode) $(mode --full) $(mode --tier core) $(mode --only 'soak seeded')'"; fail=1 }
# --only: the named gates and no others; a name that is no gate is refused.
n=$((n + 1)); [[ $(print Sources/KajoVM/Marking/X.swift | $root/scripts/check-tier.sh --only "tsan-load seeded model-check soak" --dry-run --paths - | sed -n 's/^  \([a-z0-9-]*\): .*/\1/p' | tr '\n' ' ') == "tsan-load seeded model-check soak " ]] \
  || { print "FAIL: --only does not run the gates it names"; fail=1 }
n=$((n + 1)); [[ $(print docs/x.md | $root/scripts/check-tier.sh --only fuzz --dry-run --paths - | grep '^  fuzz: ') == *" 600 "*" kasm snapshot syntax protocol (check: fuzz)"* ]] \
  || { print "FAIL: --only fuzz over a docs diff does not run the four targets whole"; fail=1 }
# The comma form is the one `just check --only` can carry: just hands the
# recipe's arguments on unquoted, so "a b" arrives as two words.
n=$((n + 1)); [[ $(print docs/x.md | $root/scripts/check-tier.sh --only seeded,soak --dry-run --paths - | sed -n 's/^  \([a-z0-9-]*\): .*/\1/p' | tr '\n' ' ') == "seeded soak " ]] \
  || { print "FAIL: --only seeded,soak does not run those two gates"; fail=1 }
if command -v just > /dev/null; then
  n=$((n + 1)); [[ $(cd $root && just check --only seeded,soak --dry-run 2>/dev/null | sed -n 's/^  \([a-z0-9-]*\): .*/\1/p' | tr '\n' ' ') == "seeded soak " ]] \
    || { print "FAIL: just check --only seeded,soak does not run those two gates"; fail=1 }
fi
print Package.swift | $root/scripts/check-tier.sh --only "no-such-gate" --dry-run --paths - > /dev/null 2>&1; rc=$?
n=$((n + 1)); [[ $rc == 2 ]] || { print "FAIL: --only with an unknown gate: rc=$rc, want 2"; fail=1 }
# What the fast gate leaves out of a diff's full list runs in the night or in
# the weekly run, and the dry run says which: nothing is left to nobody.
night=$($root/scripts/nightly.sh --gates)
for f in Tests/KajoCompilerTests/ToolsTests.swift scripts/gates-lib.sh scripts/fuzz.sh scripts/shell-matrix.sh scripts/device.sh Sources/KajoVM/Marking/X.swift \
         lower/src/lib.rs models/Package.swift kernel/Objects/Object.class.st Sources/KajoGenerator/Generator.swift Sources/KajoDev/Client.swift Package.swift; do
  fl=" $(fast $f) " out=$(print $f | $root/scripts/check-tier.sh --dry-run --paths -)
  ln=" $(print -r -- $out | sed -n 's/^left to the night: //p') " lw=" $(print -r -- $out | sed -n 's/^left to the weekly run: //p') "
  for g in $(gates $f); do
    [[ $fl == *" $g "* ]] && continue
    # The compiler tests are the compiler and tools shards of swift-test.
    [[ $g == compiler-tests && $fl == *" swift-test "* ]] && continue
    n=$((n + 1))
    if [[ " $night " == *" $g "* ]]; then [[ $ln == *" $g "* ]] || { print "FAIL: $f: $g is the night's and the dry run does not say so"; fail=1 }
    elif [[ " $weekly " == *" $g "* || $g == matrix-iphone ]]; then [[ $lw == *" $g "* ]] || { print "FAIL: $f: $g is the weekly run's and the dry run does not say so"; fail=1 }
    else print "FAIL: $f: $g is in no run"; fail=1; fi
  done
done
# Step C2, the nightly run (scripts/nightly.sh): its list; its refusals, each
# with exit 0 and one line in nightly.log; its summary's first line. The
# stand-ins: GL_BUSY_PS a process list (pid pgid name), KAJO_WEEKLY_ROOT the
# weekly's log, KAJO_NIGHTLY_NOW the clock. KAJO_NIGHTLY_ONLY=nothing in
# every start here, so a refusal that is broken starts no gate.
n=$((n + 1)); [[ $night == "tsan-load test-release soak seeded model-check fuzz native-golden native-kernel-test native-cc native-jit linux apps new-check ab matrix-mac" ]] \
  || { print "FAIL: nightly.sh --gates is '$night'"; fail=1 }
nt=$(mktemp -d ${TMPDIR:-/tmp}/kajo-nightly-XXXXXX)
h2=$(git -C $root rev-parse --short HEAD~2)
# nightly_run <now>: one start over $nt/w (the weekly's root), $nt/ps.txt and
# $nt/n (its own root); its status in rc.
nightly_run() {
  GL_BUSY_PS=$nt/ps.txt KAJO_WEEKLY_ROOT=$nt/w KAJO_NIGHTLY_ROOT=$nt/n KAJO_NIGHTLY_NOW=$1 KAJO_NIGHTLY_ONLY=nothing KAJO_PLANTED_SECRET=not-for-a-file \
    gtimeout 120 $root/scripts/nightly.sh > $nt/out.txt 2>&1 < /dev/null; rc=$?
}
# nightly_case <what> <pattern of nightly.log's one new line>: the refusal.
nightly_case() {
  n=$((n + 1)); [[ $rc == 0 && $(wc -l < $nt/n/nightly.log | tr -d ' ') == 1 ]] && grep -qE "$2" $nt/n/nightly.log && [[ $(ls $nt/n) == nightly.log ]] \
    || { print "FAIL: the night $1: rc=$rc, log: $(cat $nt/n/nightly.log 2>/dev/null | tr '\n' '/') $(ls $nt/n 2>/dev/null | tr '\n' ' ')"; fail=1 }
}
nightly_reset() { rm -rf $nt/n $nt/w; mkdir -p $nt/n $nt/w; print -l "101 101 launchd" "102 102 zsh" > $nt/ps.txt; : > $nt/w/weekly.log }
wdone="2026-12-21 02:00:05 weekly start /w/2026-12-21 commit $h1 quick=0 devices=1\n2026-12-21 08:21:37 weekly done /w/2026-12-21 failed=0"
nightly_reset; print "4242 4242 swiftpm-testing-" >> $nt/ps.txt
nightly_run "2026-12-24 02:00:05"; nightly_case "beside a process of Kajo" ' nightly refused: Kajo is running: swiftpm-testing-\(4242\)$'
nightly_reset; print "$wdone\n2026-12-23 23:30:00 weekly start /w/2026-12-23 commit $h1 quick=0 devices=1" > $nt/w/weekly.log
nightly_run "2026-12-24 02:00:05"; nightly_case "in a weekly run" ' nightly refused: a weekly run is in progress \(/w/2026-12-23 since 2026-12-23 23:30:00'
nightly_reset; print "$wdone" > $nt/w/weekly.log
nightly_run "2026-12-28 02:00:05"; nightly_case "on a Monday before the weekly's done" ' nightly refused: Monday, and '
nightly_reset; print "$wdone\n2026-12-28 01:00:00 weekly done /w/2026-12-28-quick failed=0" > $nt/w/weekly.log
nightly_run "2026-12-28 02:00:05"; nightly_case "on a Monday after a quick weekly only" ' nightly refused: Monday, and '
nightly_reset; print -l "2026-12-23 02:00:05 nightly start /n/a commit $h0 counted=1" "2026-12-23 05:30:00 nightly done /n/a RED failed=1 (soak)" > $nt/n/nightly.log
nightly_run "2026-12-24 02:00:05"
n=$((n + 1)); [[ $rc == 0 && $(wc -l < $nt/n/nightly.log | tr -d ' ') == 3 && "$(tail -1 $nt/n/nightly.log)" == *" nightly: nothing new since $h0" ]] \
  || { print "FAIL: the night over the last night's commit: rc=$rc $(tail -1 $nt/n/nightly.log)"; fail=1 }
# It starts: another commit's night before it (an unfinished one and one not
# counted at HEAD do not stop it), the Monday's weekly done, and a weekly
# start with no done that is older than 18 hours (killed), said in a NOTE.
nightly_reset
print "$wdone\n2026-12-28 02:00:05 weekly start /w/2026-12-28 commit $h1 quick=0 devices=1\n2026-12-28 08:20:00 weekly done /w/2026-12-28 failed=0" > $nt/w/weekly.log
print -l "2026-12-23 02:00:05 nightly start /n/a commit $h1 counted=1" "2026-12-23 05:30:00 nightly done /n/a GREEN failed=0" \
  "2026-12-24 02:00:05 nightly start /n/b commit $h0 counted=1" "2026-12-25 02:00:05 nightly start /n/c commit $h0 counted=0" "2026-12-25 02:10:00 nightly done /n/c PARTIAL failed=0" > $nt/n/nightly.log
nightly_run "2026-12-28 09:00:00"
n=$((n + 1)); [[ $rc == 0 && "$(tail -1 $nt/n/nightly.log)" == *" nightly done $nt/n/2026-12-28 PARTIAL failed=0" && "$(head -1 $nt/n/2026-12-28/summary.md)" == "PARTIAL $h0: "* ]] \
  || { print "FAIL: a night that may start: rc=$rc $(tail -1 $nt/n/nightly.log) / $(head -1 $nt/n/2026-12-28/summary.md 2>/dev/null)"; fail=1 }
# Its base and its commits are those since the last green night; env.txt has
# PATH and the tools, and nothing of the environment is in any file.
n=$((n + 1)); grep -q "ab base $h1: the last green night's commit" $nt/n/2026-12-28/gates.log && grep -q "^$h0 " $nt/n/2026-12-28/summary.md && ! grep -q "^$h1 " $nt/n/2026-12-28/summary.md \
  || { print "FAIL: the night's A/B base or its commits: $(grep 'ab base' $nt/n/2026-12-28/gates.log)"; fail=1 }
n=$((n + 1)); grep -q '^PATH ' $nt/n/2026-12-28/env.txt && grep -q 'Swift version' $nt/n/2026-12-28/env.txt && ! grep -rq not-for-a-file $nt/n \
  || { print "FAIL: the night's env.txt, or a value of the environment in a file"; fail=1 }
nightly_reset; print "2026-12-28 02:00:05 weekly start /w/2026-12-28 commit $h1 quick=0 devices=1" > $nt/w/weekly.log
nightly_run "2026-12-29 02:00:05"
n=$((n + 1)); grep -q ' nightly start .* NOTE:.*never finished' $nt/n/nightly.log && grep -q ' nightly done ' $nt/n/nightly.log && grep -q "ab base .*: no green night before" $nt/n/2026-12-29/gates.log \
  || { print "FAIL: a night after a killed weekly run: $(cat $nt/n/nightly.log | tr '\n' '/')"; fail=1 }
# The summary from a directory: green, red (a failed gate and one that never
# ended, both named), and the parts the morning reads.
nightly_dir() {
  rm -rf $nt/d; mkdir -p $nt/d/ab
  print -l "2026-12-24 02:00:10 $h0 nightly gates: tsan-load soak ab" "2026-12-24 02:00:10 $h0 nightly last green $h2" > $nt/d/gates.log
  print -l "2026-12-24 02:00:11 $h0 start tsan-load (swift: x) bound=10800s" "2026-12-24 03:59:00 $h0 end tsan-load rc=0 7129s leftover=0" \
    "2026-12-24 03:59:00 $h0 start soak (swift: x) bound=3600s" >> $nt/d/gates.log
  [[ $1 == green ]] && print -l "2026-12-24 04:04:00 $h0 end soak rc=0 300s leftover=0" "2026-12-24 04:10:00 $h0 end ab rc=0 357s leftover=0" >> $nt/d/gates.log
  [[ $1 == red ]] && print -l "2026-12-24 04:04:00 $h0 end soak rc=1 300s leftover=0" >> $nt/d/gates.log
  print "| kernel | workers | ratio |\n|---|--:|--:|\n| fib | 1 | **1.001** |" > $nt/d/ab/table.md
  print "| margin | mark |\n|---|---|\n| a.wait | THIN |\n| b.wait |  |\n| c.wait | PAST |" > $nt/d/margins.md
}
nightly_dir green; got=$($root/scripts/nightly.sh --summary $nt/d)
n=$((n + 1)); [[ $(print -r -- $got | head -1) == "GREEN $h0" ]] || { print "FAIL: a green night's first line: $(print -r -- $got | head -1)"; fail=1 }
n=$((n + 1)); [[ $got == *"$h0 "*"$h1 "* && $got != *"
$h2 "* && $got == *"| tsan-load | pass | 7129s |"* && $got == *"| fib | 1 | **1.001** |"* && $got == *"| a.wait | THIN |"* && $got == *"| c.wait | PAST |"* && $got != *"b.wait"* ]] \
  || { print "FAIL: a night's summary lacks a part: $got"; fail=1 }
nightly_dir red; got=$($root/scripts/nightly.sh --summary $nt/d)
n=$((n + 1)); [[ $(print -r -- $got | head -1) == "RED $h0: soak ab(not run)" ]] || { print "FAIL: a red night's first line: $(print -r -- $got | head -1)"; fail=1 }
rm -rf $nt
# The night's LaunchAgent: every day but Monday at 02:00, the weekly's
# ProcessType, a plist that parses; `just nightly-install` fills it and only
# prints the launchctl commands (a stand-in launchctl records a call).
pl=$(mktemp -d ${TMPDIR:-/tmp}/kajo-nightly-plist-XXXXXX)
print '#!/bin/sh\necho "$*" >> '$pl'/launchctl-calls' > $pl/launchctl; chmod +x $pl/launchctl
(cd $root && HOME=$pl PATH=$pl:$PATH just nightly-install) > $pl/out.txt 2>&1; rc=$?
ip=$pl/Library/LaunchAgents/dev.katajamaki.kajo.nightly.plist
n=$((n + 1)); [[ $rc == 0 && ! -e $pl/launchctl-calls ]] && grep -q "launchctl bootstrap gui/$(id -u) $ip" $pl/out.txt && ! grep -q '__' $ip \
  || { print "FAIL: just nightly-install: rc=$rc $(cat $pl/out.txt | tr '\n' '/')"; fail=1 }
n=$((n + 1)); [[ $(python3 -I -c 'import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb")); w = plistlib.load(open(sys.argv[2], "rb"))
print(sorted(d["Weekday"] for d in p["StartCalendarInterval"]), {(d["Hour"], d["Minute"]) for d in p["StartCalendarInterval"]}, p["ProcessType"] == w["ProcessType"], p["RunAtLoad"], p["ProgramArguments"][-1].endswith("/scripts/nightly.sh"))' $ip $root/scripts/launchd/dev.katajamaki.kajo.weekly.plist 2>&1) == "[0, 2, 3, 4, 5, 6] {(2, 0)} True False True" ]] \
  || { print "FAIL: the night's plist: days, hour, ProcessType or program"; fail=1 }
rm -rf $pl
# Step D, the expected results (scripts/expected-results.txt): a diff that
# touches a listed file prints the line before the gate list, one that does
# not prints none, the exit status is the same, and a run's gates.log has it.
flagged() { print -l -- "$@" | $root/scripts/check-tier.sh --dry-run --paths - | sed -n 's/^EXPECTED RESULTS CHANGED: //p' | tr '\n' ' ' }
n=$((n + 1)); [[ $(flagged scripts/native-sends.txt Package.swift) == "scripts/native-sends.txt " ]] || { print "FAIL: a changed fixture of native sends is not flagged: '$(flagged scripts/native-sends.txt Package.swift)'"; fail=1 }
n=$((n + 1)); [[ -z $(flagged Package.swift Tests/KajoCompilerTests/ToolsTests.swift) ]] || { print "FAIL: a diff with no expected result is flagged: $(flagged Package.swift Tests/KajoCompilerTests/ToolsTests.swift)"; fail=1 }
n=$((n + 1)); [[ $(flagged Tests/KajoCompilerTests/Fixtures/margins/expected.md) == Tests/* ]] || { print "FAIL: a fixture compared byte for byte is not flagged"; fail=1 }
print scripts/native-sends.txt | $root/scripts/check-tier.sh --full --dry-run --paths - > /dev/null; rc=$?
n=$((n + 1)); [[ $rc == 0 ]] || { print "FAIL: the flag changed the exit status: rc=$rc"; fail=1 }
# A number inside a script: the entry names the lines, and only a diff that
# changes such a line is flagged (a scratch repository; a list of paths has
# no lines, which is said).
er=$(mktemp -d ${TMPDIR:-/tmp}/kajo-expected-XXXXXX)
(cd $er && git init -q r && cd r && git config user.email t@t && git config user.name t && mkdir -p scripts && cp $root/scripts/native-check.sh $root/scripts/golden.sh scripts/ && git add scripts && git commit -qm base)
expected_in() { KAJO_CHECK_REPO=$er/r $root/scripts/check-tier.sh --dry-run HEAD | sed -n 's/^EXPECTED RESULTS CHANGED: //p' | tr '\n' ' ' }
print '# a comment, no number' >> $er/r/scripts/native-check.sh
n=$((n + 1)); [[ -z $(expected_in) ]] || { print "FAIL: a comment in native-check.sh is flagged: $(expected_in)"; fail=1 }
sed -i '' 's/KAJO_SIZE_CEILING_KERNEL:-[0-9]*/KAJO_SIZE_CEILING_KERNEL:-9999999/' $er/r/scripts/native-check.sh
n=$((n + 1)); [[ $(expected_in) == "scripts/native-check.sh " ]] || { print "FAIL: a moved size ceiling is not flagged: '$(expected_in)'"; fail=1 }
sed -i '' 's/fib:24682992/fib:24682993/' $er/r/scripts/golden.sh; git -C $er/r commit -qam moved
got=$(KAJO_CHECK_REPO=$er/r $root/scripts/check-tier.sh --dry-run HEAD~1 | sed -n 's/^EXPECTED RESULTS CHANGED: //p' | tr '\n' ' ')
n=$((n + 1)); [[ $got == "scripts/golden.sh scripts/native-check.sh " ]] || { print "FAIL: a committed checksum and ceiling are not both flagged: '$got'"; fail=1 }
n=$((n + 1)); [[ $(print scripts/golden.sh | $root/scripts/check-tier.sh --dry-run --paths -) == *"expected results not judged (a list of paths has no lines): scripts/golden.sh"* ]] \
  || { print "FAIL: a list of paths does not say it cannot judge scripts/golden.sh"; fail=1 }
# In gates.log, over a run whose one gate is stood in for (it fails over no
# rows, so the run's status is the gate's).
# Only when the dry run names that one gate: with --only broken this would
# start the tier's own gates.
rc=-
[[ $(print scripts/native-sends.txt | $root/scripts/check-tier.sh --only matrix-mac --dry-run --paths - | grep -c '^  [a-z0-9-]*: ') == 1 ]] \
  && { print scripts/native-sends.txt | GL_MAC_SHELL=true GL_SHELL_MATRIX=true KAJO_CHECK_OUT=$er/out gtimeout 60 $root/scripts/check-tier.sh --only matrix-mac --paths - > $er/run.txt 2>&1; rc=$? }
n=$((n + 1)); [[ $rc == 1 && $(grep -c ' EXPECTED RESULTS CHANGED: scripts/native-sends.txt$' $er/out/gates.log) == 1 && -s $er/out/env.txt ]] \
  || { print "FAIL: gates.log lacks the expected results' line: rc=$rc $(cat $er/out/gates.log 2>/dev/null | tr '\n' '/')"; fail=1 }
rm -rf $er
# No entry is stale: each names a file of the repository, and an entry for
# lines names lines the file has.
stale=$(zsh -c 'GL_ROOT=$1; source $1/scripts/gates-lib.sh; gl_expected_stale' es $root); rc=$?
n=$((n + 1)); [[ $rc == 0 && -z $stale ]] || { print "FAIL: scripts/expected-results.txt has stale entries: $stale (rc=$rc)"; fail=1 }
# AGENTS.md is loaded whole into every session and agent (process 2,
# docs/modules/process-2.md): at most 12 KB, and no "@", which would
# import a file at start. KAJO_AGENTS_MD names a stand-in for this test.
am=${KAJO_AGENTS_MD:-$root/AGENTS.md}
sz=$(wc -c < $am | tr -d ' '); n=$((n + 1))
[[ $sz -le 12288 ]] || { print "FAIL: AGENTS.md is $sz bytes, over 12288: a record goes to docs/decisions, a lesson to docs/lessons"; fail=1 }
n=$((n + 1))
if grep -q '@' $am; then print "FAIL: AGENTS.md holds an @ (an import loads a file at every start)"; fail=1; fi
# The count of warnings and errors reads past the terminal's codes, which the
# toolchain writes into a file too (scripts/plain-log.sh): the warning line is
# one as Swift 6.4.4 wrote it.
cw=$(mktemp -d ${TMPDIR:-/tmp}/kajo-clean-XXXXXX)
print -r -- $'/r/Sources/KajoVM/X.swift:541:8: \e[1;33mwarning: \e[1;39mstruct \'X\' has storage involving unsafe types [\e]8;;https://docs.swift.org/x\e\\#StrictMemorySafety\e]8;;\e\\]\e[0;0m' > $cw/coloured
print -r -- '/r/Sources/KajoVM/X.swift:541:8: warning: struct X has storage involving unsafe types' > $cw/plain
print -r -- $'/r/Sources/KajoVM/X.swift:5:8: \e[1;31merror: \e[1;39mcannot find y in scope\e[0;0m' > $cw/error
print -r -- $'\e[1;31merror: \e[1;39mfatalError\e[0;0m' > $cw/bare
print -r -- $'[1 / 2] Compiling X\n  \e[0;36m|\e[0;0m \x60- \e[1;33mwarning: \e[1;39ma note under its line\nBuild complete!' > $cw/none
for want in "coloured 1 0 1" "plain 1 0 1" "error 0 1 1" "bare 0 1 1" "none 0 0 0"; do
  w=(${=want})
  zsh -c 'GL_ROOT=$1; source $1/scripts/gates-lib.sh; gl_check_clean $2' cw $root $cw/$w[1]; rc=$?
  n=$((n + 1)); [[ $rc == $w[4] && $(tail -1 $cw/$w[1]) == "gate check: warnings=$w[2] errors=$w[3]" ]] \
    || { print "FAIL: a build log with $w[1]: rc=$rc $(tail -1 $cw/$w[1]), want warnings=$w[2] errors=$w[3] rc=$w[4]"; fail=1 }
done
rm -rf $cw
# No script greps a log it has not read through plain-log.sh for "warning:" or
# "error:": a grep line with either, or "(warning|error):", followed by a file
# that is not a .plain one. Three lines show the errors of a failed build and
# count nothing.
raw_greps() { grep -nE "grep .*(warning|error)[)]?:[^\"']*[\"'] +[\"\$~/.A-Za-z]" "$@" | grep -vE "[\"'] +[\"]?[^ ]*\.plain([ \")]|$)" }
raw=$(cd $root/scripts && raw_greps *.sh | grep -vE '^(check-tier-test\.sh:|(mac-shell|app-roundtrip|device)\.sh:[0-9]+:.*\|\| \{ grep -E "error:" )'); n=$((n + 1))
[[ -z $raw ]] || { print "FAIL: a log searched past scripts/plain-log.sh: $raw"; fail=1 }
print -rl -- 'w=$(grep -E "^/.*: warning:" $log | wc -l)' 'w=$(grep -E "^/.*: warning:" "$log" | wc -l)' "grep -E '^/.*: (warning|error):' \$log" 'e=$(grep -cE "(^|: )error:" $log)' \
  'e=$(grep -cE "(^|: )error:" $log.plain)' 'x | grep -E "error:" | sort' > $cw.lines
n=$((n + 1)); [[ $(raw_greps $cw.lines | cut -d: -f1 | tr '\n' ' ') == "1 2 3 4 " ]] \
  || { print "FAIL: the search for raw greps finds lines $(raw_greps $cw.lines | cut -d: -f1 | tr '\n' ' ')of its samples, not 1 to 4"; fail=1 }
rm -f $cw.lines
# A log that cannot be read is not 0 warnings: apps-check.sh with builds that
# are stood in for, and no plain-log.sh beside it.
mkdir -p $cw/scripts $cw/bin && cp $root/scripts/apps-check.sh $cw/scripts
print -l '#!/bin/sh' 'echo "Build complete"' > $cw/bin/gtimeout; chmod +x $cw/bin/gtimeout
got=$(PATH=$cw/bin:$PATH DD=$cw/dd KAJO_APPS_ENGINE_CHECK=0 zsh $cw/scripts/apps-check.sh 2>&1); rc=$?
n=$((n + 1)); [[ $rc != 0 && $got == *"macos: FAILED the log cannot be read"* && $got != *"warnings=0"* ]] \
  || { print "FAIL: apps-check.sh counts a log it could not read: rc=$rc $got"; fail=1 }
rm -rf $cw
print "check-tier-test: $n checks, $([[ $fail == 0 ]] && print ok || print FAILED)"
exit $fail
