#!/bin/zsh
# One build of the trials' Sample, counted as scripts/new-check.sh counts.
#   build.sh <project dir> <derived data> <log dir> <tag> <scheme> <config> <xcodebuild args...>
set -uo pipefail
proj=$1 dd=$2 logs=$3 tag=$4 scheme=$5 config=$6; shift 6
mkdir -p $logs; log=$logs/build-$tag.log t0=$(date +%s)
gtimeout 3000 xcodebuild -project $proj/Sample.xcodeproj -scheme $scheme -configuration $config -derivedDataPath $dd "$@" clean build > $log 2>&1
rc=$?
errors=$(grep -cE "(^|: )error:" $log)
warnings=$(grep -E "^/.*: warning:" $log | sort -u | wc -l | tr -d ' ')
print "$tag: exit=$rc errors=$errors warnings=$warnings other_warning_lines=$(grep -E 'warning:' $log | grep -vcE '^/.*: warning:') seconds=$(( $(date +%s) - t0 ))"
grep -E "(^|: )(warning|error):" $log | sort -u | head -8
exit $rc
