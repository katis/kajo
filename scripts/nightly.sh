#!/bin/zsh
# The nightly run on the Mac mini (docs/modules/process-2.md, step C): the
# slow gates that `just check`'s fast gate leaves out, on the tree as checked
# out, into ~/kajo-nightly/<YYYY-MM-DD>/ with a gates.log, one file a gate,
# margins.md, env.txt and a summary.md whose first line is `GREEN <commit>`
# or `RED <commit>: <failed gates>`. Run by the LaunchAgent
# scripts/launchd/dev.katajamaki.kajo.nightly.plist at 02:00 on Tuesday to
# Sunday, or by hand (`just nightly`). Monday's night is the weekly run's.
#
# It does not start (exit 0, one line in ~/kajo-nightly/nightly.log) when
# - a process of Kajo runs outside its own process group (gl_busy, the
#   weekly's rule and list);
# - a weekly run is in progress (a `weekly start` with no `weekly done`; one
#   older than 18 hours was killed and stops no night: a NOTE says so);
# - it is Monday and the weekly run's `weekly done` line is not there yet;
# - HEAD is the last finished night's commit ("nothing new since <commit>").
# It does not pull, switch or clean. A night over a dirty tree or off master
# runs, says so in its NOTE and in its first line, and is not counted: the
# next night runs the commit again.
#
# The A/B's base and the commits listed are those since the last green
# night; before there is one, since origin/master~1. The tests run at the
# tiers' sizes (the weekly run has the full ones).
#
#   scripts/nightly.sh                   the run
#   scripts/nightly.sh --gates           its gates, in order
#   scripts/nightly.sh --summary <dir>   the summary of a run's directory
#
# KAJO_NIGHTLY_ROOT moves ~/kajo-nightly. KAJO_NIGHTLY_ONLY="<gate>..." runs
# only the named gates (never GREEN: PARTIAL, and not counted).
# KAJO_NIGHTLY_NOW="<date> <time>" (the clock the rules above read),
# GL_BUSY_PS and KAJO_WEEKLY_ROOT are the stand-ins of
# scripts/check-tier-test.sh.
set -uo pipefail
root=${0:A:h:h}
gates=(tsan-load test-release soak seeded model-check fuzz native-golden native-kernel-test native-cc native-jit linux apps new-check ab matrix-mac)
if [[ ${1:-} == --gates ]]; then print -r -- "$gates"; exit 0; fi
GL_ROOT=$root
source $root/scripts/gates-lib.sh
cd $root

# summary <dir>: read from the directory's files alone. gates.log names the
# gates wanted, the last green night and, for a run that is not counted, why;
# a wanted gate with no end line did not run, which is a failure.
summary() {
  local out=$1 log=$1/gates.log c wanted green mark g rc failed=() range prev files marked
  c=$(awk '$4 == "nightly" && $5 == "gates:" { print $3; exit }' $log)
  wanted=(${=$(sed -n 's/^.* nightly gates: *//p' $log | head -1)})
  green=$(sed -n 's/^.* nightly last green //p' $log | head -1)
  mark=$(sed -n 's/^.* nightly not counted: //p' $log | head -1)
  for g in $wanted; do
    rc=$(awk -v g=$g '$4 == "end" && $5 == g { r = $6 } END { print r }' $log)
    case $rc in rc=0|rc=skip) ;; '') failed+=("$g(not run)") ;; *) failed+=($g) ;; esac
  done
  if (( ${#failed} )); then print -r -- "RED $c: $failed${mark:+ ($mark)}"
  elif [[ $mark == only* ]]; then print -r -- "PARTIAL $c: $mark"
  else print -r -- "GREEN $c${mark:+ ($mark, not counted)}"; fi
  sed -n 's/^.* NOTE: */\nNOTE: /p' $log
  if [[ $green == none* ]]; then print "\n## Commits\n"; else print "\n## Commits since the last green night, $green\n"; fi
  if [[ $green == none* ]]; then range="origin/master~1..$c"; else range="$green..$c"; fi
  [[ $green == none* ]] && print "No green night before this one: the commits since origin/master~1.\n"
  git log --oneline $range 2>&1
  print "\n## Expected results changed\n"
  prev=0
  for g in $(git rev-list --reverse $range 2>/dev/null); do
    files=($(git diff-tree --no-commit-id --name-only --no-renames -r $g | gl_expected $root "$g~1 $g" | sed -n 's/^changed //p'))
    (( ${#files} )) && { print -r -- "- $(git log -1 --format='%h %s' $g): $files"; prev=1 }
  done
  (( prev )) || print "None."
  print "\n## Gates\n"
  gl_gates_table $log $c
  sed -n 's/^.* nightly took //p' $log | sed 's/^/\nTotal: /'
  if [[ -f $out/ab/table.md ]]; then
    print "\n## A/B ($(sed -n 's/^.* \(ab base .*\)$/\1/p' $log | head -1))\n"
    cat $out/ab/table.md
  fi
  print "\n## Thin and past margins (margins.md has every row)\n"
  marked=$(awk '/^\|/ { if (!inside) { inside = 1; head = $0; getline; sep = $0; said = 0; next }
                        if ($0 ~ /\| *(THIN|PAST) *\|[ ]*$/) { if (!said) { print (any ? "\n" : "") head "\n" sep; said = 1; any = 1 } print } next }
                { inside = 0 }' $out/margins.md 2>/dev/null)
  print -r -- "${marked:-None.}"
  [[ -d $out/matrix-mac ]] && print "\nThe Mac matrix's bar, every column: the end of matrix-mac.txt."
  return 0
}
if [[ ${1:-} == --summary ]]; then
  [[ -f ${2:-}/gates.log ]] || { print "nightly: --summary <dir with a gates.log>"; exit 2 }
  summary ${2:a}
  exit 0
fi
[[ -z ${1:-} ]] || { print "nightly: --gates, --summary <dir> or nothing"; exit 2 }

NROOT=${KAJO_NIGHTLY_ROOT:-$HOME/kajo-nightly}
WLOG=${KAJO_WEEKLY_ROOT:-$HOME/kajo-weekly}/weekly.log
ONLY=${KAJO_NIGHTLY_ONLY:-}
mkdir -p $NROOT
NLOG=$NROOT/nightly.log
nlog() { print -r -- "$(date '+%F %T') $*" | tee -a $NLOG }
if [[ -n ${KAJO_NIGHTLY_NOW:-} ]]; then now=$(date -j -f '%F %T' "$KAJO_NIGHTLY_NOW" +%s) || exit 2; else now=$(date +%s); fi
day=$(date -r $now +%F)
note=

busy=$(gl_busy)
[[ -z $busy ]] || { nlog "nightly refused: Kajo is running: $busy"; exit 0 }
open=$(gl_weekly_open $WLOG)
if [[ -n $open ]]; then
  age=$(( now - $(date -j -f '%F %T' "${open#* since }" +%s) ))
  (( age < 64800 )) && { nlog "nightly refused: a weekly run is in progress ($open, $WLOG)"; exit 0 }
  note="$note the weekly run $open never finished;"
fi
if [[ $(date -r $now +%u) == 1 ]] && ! grep -qE "^$day [0-9:]+ weekly done [^ ]*/$day " $WLOG 2>/dev/null; then
  nlog "nightly refused: Monday, and today's weekly run is not done ($WLOG)"; exit 0
fi
head=$(git rev-parse --short HEAD)
last="${$(gl_last_run $NLOG nightly counted=1)%% *}"
if [[ -n $last && $(git rev-parse -q --verify "$last^{commit}" 2>/dev/null) == $(git rev-parse HEAD) ]]; then
  nlog "nightly: nothing new since $last"; exit 0
fi

# A second run of a day gets a directory of its own (gates.log appends).
out=$NROOT/$day i=2
while [[ -e $out ]]; do out=$NROOT/$day-$i; i=$((i + 1)); done
mkdir -p $out
branch=$(git branch --show-current)
dirty=$(git status --porcelain | wc -l | tr -d ' ')
mark=
[[ $dirty == 0 ]] || { mark="a dirty tree"; note="$note the tree is dirty ($dirty paths, run as it is);" }
[[ $branch == master ]] || { mark="not on master"; note="$note not on master (${branch:-no branch});" }
[[ -z $ONLY ]] || mark="only $ONLY"
prev=$(gl_last_run $NLOG nightly counted=1)
green="${$(gl_last_run $NLOG nightly counted=1 "" GREEN)%% *}"
nlog "nightly start $out commit $head counted=$([[ -z $mark ]] && print 1 || print 0)${note:+ NOTE:$note}"

GL_OUT=$out
GL_LINUX_PIECES="build golden kernel-test stop vm-tests vm-tests-load"
gl_init
trap 'gl_cleanup; nlog "nightly stopped $out"; exit 130' INT TERM
trap 'gl_cleanup' EXIT
gl_env_file
wants() { [[ -z $ONLY || " $ONLY " == *" $1 "* ]] }
wanted=(); for g in $gates; do wants $g && wanted+=($g); done
gl_log "nightly gates: $wanted"
gl_log "nightly last green ${green:-none}"
[[ -z $mark ]] || gl_log "nightly not counted: $mark"
[[ -z $note ]] || gl_log "NOTE:$note"
if [[ -n $green ]]; then
  GL_AB_BASE=$(gl_base_commit $green HEAD)
  gl_log "ab base ${GL_AB_BASE:--}: the last green night's commit"
else
  GL_AB_BASE=$(git rev-parse --short origin/master~1)
  gl_log "ab base $GL_AB_BASE: no green night before, origin/master~1"
fi
gl_xcode_start
gl_log "xcode=$GL_XCODE_START"
t0=$(date +%s)
for g in $wanted; do
  if [[ $g == ab && -z $GL_AB_BASE ]]; then gl_skip ab "no base: the last green night's commit is this one or is gone"; continue; fi
  gl_gate $g
done
# The A/B's two builds and images (360 MB a night); its raw lines, logs and
# table stay.
rm -rf $out/ab/{base,head}-build $out/ab/img-{base,head}
gl_log "nightly took $(( $(date +%s) - t0 ))s$(gl_xcode_change)"
if [[ -n $prev && -d ${prev#* } ]]; then $root/scripts/margins.py $out --previous ${prev#* }; else $root/scripts/margins.py $out; fi > $out/margins.md 2>&1
summary $out > $out/summary.md 2>&1
first=$(head -1 $out/summary.md)
nlog "nightly done $out ${first%% *} failed=${#GL_FAILED}${GL_FAILED:+ (${GL_FAILED})}"
