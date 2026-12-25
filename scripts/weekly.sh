#!/bin/zsh
# The weekly run on the Mac mini (docs/modules/gate-tiers.md): every gate
# of the core tier with its load loops, then the measurement matrix on the
# Mac and on every attached device, into ~/kajo-weekly/<YYYY-MM-DD>/ with a
# gates.log and a summary.md that ends with a `weekly done` line. Run by
# the LaunchAgent scripts/launchd/dev.katajamaki.kajo.weekly.plist on
# Mondays at 02:00, or by hand (`just weekly`).
#
# It refuses to start (exit 0, one line in ~/kajo-weekly/weekly.log) when
# anything of Kajo runs: a kajo, swift-build, swift-test, xcodebuild,
# KajoShell, Kajo, Sample or yes process of this user outside its own process
# group (by exact executable name, so nothing else of the owner's matches).
# Under the swiftly toolchain `swift build` and `swift test` run as
# swift-package and the tests in swiftpm-testing-helper (ps truncates it to
# swiftpm-testing-), so those names count too (gate speed: found when a
# weekly started beside a running suite; scripts/check-tier-test.sh).
# It runs on the tree as checked out: it does not pull, switch or clean,
# and says in the log when the tree is dirty or not on master.
#
# KAJO_WEEKLY_QUICK=1: fuzzers at 60 s, one matrix run, the Mac only, into
# <date>-quick/ (the plumbing end to end). KAJO_WEEKLY_DEVICES=0|1 turns
# the device rows off or on whatever the mode. KAJO_WEEKLY_ONLY="<gate>..."
# runs only the named steps (gate names as in scripts/gates-lib.sh,
# matrix-mac, devices for every attached device, matrix-iphone or
# foreign-ipad for one). KAJO_WEEKLY_ROOT moves ~/kajo-weekly.
#
# Gate speed (docs/modules/gate-speed.md, change 6): the weekly is the
# full set again, every gate of the core tier (the device rows as
# `devices`) plus plain swift-test and check-tier-test. The fuzzers are the
# one fuzz gate (a line per target in gates.log and summary.md). The A/B's
# base is the commit of the last weekly run that finished (quick runs not
# counted, read from weekly.log); with none, or when it is this commit, the
# A/B is skipped with a line saying so in gates.log and summary.md.
# `scripts/weekly.sh --gates` prints the steps and exits (the superset check
# in scripts/check-tier-test.sh).
#
# The weekly margins (docs/modules/weekly-margins.md): summary.md has a
# `## Margins` section after the gates table, scripts/margins.py over this
# run's directory with the last finished weekly run's directory as
# --previous (gl_weekly_previous_dir; quick runs not counted). It marks thin
# margins and fails nothing: failed= does not depend on it.
#
# Check time (docs/modules/check-time.md): the weekly run is where every
# test runs at its full size. It exports KAJO_TEST_SIZE=full for every gate
# (the tiers leave it unset: their sizes), and summary.md says the size each
# test gate's suite printed (`kajo-test-size` lines). It runs the by-hand
# broken variants that need no source change (`broken-variants`,
# scripts/broken-variants.sh) and lists them in a section of their own.
#
# The native tier's core, part 3 (docs/modules/native-tier-core.md): the
# late check, `native-late` (scripts/native-check.sh late in the
# configuration lowered), runs here and in no tier but the one a change of
# scripts/native-check.sh owes it to. So does the native tier's part 2a
# configuration memory, `native-memory` (code compiled into memory before
# the start: the kernels and both images' tests), and since part 2b's step
# 0b the lowering's unit tests, `lower-test` (scripts/lower-build.sh test),
# owed by a change under lower/ or to scripts/lower-build.sh. Since part 2c
# the configuration jit too, `native-jit` (the compile thread).
set -uo pipefail
root=${0:A:h:h}
gates=(check-tier-test clean-build swift-test swift-test-load tsan tsan-load ios-check arc-check seeded golden native-golden native-kernel-test native-cc
       native-late native-memory native-jit lower-test test-release model-check soak fuzz apps kernel-test jit-default linux new-check ab broken-variants)
if [[ ${1:-} == --gates ]]; then print -r -- "$gates matrix-mac devices"; exit 0; fi
# The devices of a `devicectl list devices` text, one "label udid" line each:
# a physical device listed as connected or as available and paired (the
# weekly run of 2026-12-14 read both phones as "available (paired)", a
# device with no CoreDevice tunnel up at that moment, and measured none;
# inlined sends, part 1b, step 0, item 3). `--devices <file>` prints them
# for a list given (scripts/check-tier-test.sh).
weekly_devices() {
  local line udid label
  while read -r line; do
    udid=$(print -r -- "$line" | grep -oE '[0-9A-F]{8}-[0-9A-F]{16}')
    [[ -n $udid && $line != *simulated* ]] || continue
    [[ $line == *" connected "* || $line == *"available (paired)"* ]] || continue
    label=device-$udid
    [[ $line == *iPhone* ]] && label=iphone
    [[ $line == *iPad* ]] && label=ipad
    print -r -- "$label $udid"
  done < $1
}
if [[ ${1:-} == --devices ]]; then weekly_devices $2; exit 0; fi
WROOT=${KAJO_WEEKLY_ROOT:-$HOME/kajo-weekly}
QUICK=${KAJO_WEEKLY_QUICK:-0}
ONLY=${KAJO_WEEKLY_ONLY:-}
DEVICES=${KAJO_WEEKLY_DEVICES:-$(( QUICK ? 0 : 1 ))}
mkdir -p $WROOT
wlog() { print -r -- "$(date '+%F %T') $*" | tee -a $WROOT/weekly.log }

# Anything of Kajo running, by exact executable name, outside our group.
GL_ROOT=$root
source $root/scripts/gates-lib.sh
busy=$(gl_busy)
if [[ -n $busy ]]; then
  wlog "weekly refused: Kajo is running: $busy"
  exit 0
fi

day=$(date +%F)
(( QUICK )) && day=$day-quick
out=$WROOT/$day
mkdir -p $out
cd $root
branch=$(git branch --show-current)
dirty=$(git status --porcelain | wc -l | tr -d ' ')
note=
[[ $branch == master ]] || note="$note not on master ($branch);"
[[ $dirty == 0 ]] || note="$note the tree is dirty ($dirty paths, run as it is);"
wlog "weekly start $out commit $(git rev-parse --short HEAD) quick=$QUICK devices=$DEVICES${note:+ NOTE:$note}"

export KAJO_TEST_SIZE=full
GL_OUT=$out
GL_FUZZ_SECS=$(( QUICK ? 60 : 600 ))
GL_RUNS=$(( QUICK ? 1 : 3 ))
gl_init
trap 'gl_cleanup; exit 130' INT TERM
trap 'gl_cleanup' EXIT
[[ -n $note ]] && gl_log "NOTE:$note"
gl_xcode_start
gl_log "xcode=$GL_XCODE_START"
t0=$(date +%s)
wants() { [[ -z $ONLY || " $ONLY " == *" $1 "* ]] }

GL_AB_BASE=$(gl_weekly_ab_base $WROOT/weekly.log HEAD)
[[ -n $GL_AB_BASE ]] && gl_log "ab base $GL_AB_BASE: the last finished weekly run's commit ($WROOT/weekly.log)"
for g in $gates; do
  wants $g || continue
  if [[ $g == ab && -z $GL_AB_BASE ]]; then
    gl_skip ab "no base: no weekly run before this one finished at another commit (weekly.log)"
    continue
  fi
  gl_gate $g
done
wants matrix-mac && gl_gate matrix-mac

# Every attached device (`devicectl list devices`: connected, or available
# and paired; KAJO_WEEKLY_DEVICE_LIST names a list to read in its place, a
# stand-in for the tests). A run that was to measure devices and measured
# none fails the step `devices` and says so in the summary's first lines.
devices=()
nodevice=
device_wanted() { [[ -z $ONLY || " $ONLY " == *" devices "* || " $ONLY " == *" $1 "* ]] }
if (( DEVICES )) && [[ -z $ONLY || " $ONLY " == *" devices "* || " $ONLY " == *" matrix-"* || " $ONLY " == *" foreign-"* ]]; then
  if [[ -n ${KAJO_WEEKLY_DEVICE_LIST:-} ]]; then
    cp $KAJO_WEEKLY_DEVICE_LIST $out/devices.txt
  else
    gtimeout 60 xcrun devicectl list devices > $out/devices.txt 2>&1
  fi
  for line in "${(@f)$(weekly_devices $out/devices.txt)}"; do
    [[ -n $line ]] || continue
    GL_UDID[${line%% *}]=${line#* }
    devices+=(${line%% *})
  done
  gl_log "devices: ${devices:-none attached}"
  measured=0
  # The matrices first, then a generated app that calls C on each device.
  for g in matrix-$^devices foreign-$^devices; do device_wanted $g && { gl_gate $g; measured=$((measured + 1)) }; done
  if (( measured == 0 )); then
    nodevice="NO DEVICE MEASURED: the run was to measure devices and none was listed connected or available and paired ($out/devices.txt)."
    gl_log "devices: FAILED $nodevice"
    GL_FAILED+=(devices)
  fi
fi

# summary.md: one line per gate from gates.log, then each matrix's bar.
{
  print "# Kajo weekly $day"
  print
  print "Commit $GL_COMMIT on $branch, $GL_SWIFT; started $(date -r $t0 '+%F %T'), $(sysctl -n hw.model)."
  [[ -n $note ]] && print "\nNOTE:$note"
  [[ -n $nodevice ]] && print "\n$nodevice"
  print "\n## Gates\n"
  gl_gates_table $GL_LOG $GL_COMMIT
  print "\n## Test sizes\n"
  print "KAJO_TEST_SIZE=$KAJO_TEST_SIZE for every gate. The size each suite printed:\n"
  for f in $out/*.txt(N); do
    sz=$(grep -ho 'kajo-test-size size=[a-z]* sized=[0-9]*' $f 2>/dev/null | sort | uniq -c | sed 's/^ *//' | tr '\n' ';')
    [[ -n $sz ]] && print -r -- "- ${f:t:r}: ${sz%;}"
  done
  if [[ -f $out/broken-variants.txt ]]; then
    print "\n## By-hand broken variants (scripts/broken-variants.sh)\n"
    grep -E '^broken-variants?: ' $out/broken-variants.txt | sed 's/^/    /'
  fi
  print "\n## Margins\n"
  prev=$(gl_weekly_previous_dir $WROOT/weekly.log $out)
  if [[ -n $prev ]]; then
    print "Previous: $prev (the last finished weekly run, weekly.log).\n"
    $root/scripts/margins.py $out --previous $prev
  else
    print "Previous: none (no weekly run finished before this one in weekly.log).\n"
    $root/scripts/margins.py $out
  fi
  for m in matrix-mac ${devices/#/matrix-}; do
    [[ -d $out/$m ]] || continue
    print "\n## $m (every raw row of $m/*.txt; full tables in $m/report.md)\n"
    $root/scripts/shell-report.py --bar $out/$m
  done
  print "\nfailed: ${GL_FAILED:-none}"
  print "\nweekly done $(date '+%F %T') ($(( ($(date +%s) - t0) / 60 )) min)"
} > $out/summary.md 2>&1
gl_log "weekly done failed=${#GL_FAILED}$(gl_xcode_change)"
wlog "weekly done $out failed=${#GL_FAILED}${GL_FAILED:+ (${GL_FAILED})}"
