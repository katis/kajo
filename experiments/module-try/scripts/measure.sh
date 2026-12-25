#!/bin/zsh
# The measurements of experiments/module-try, by rule.txt:
#   scripts/measure.sh <aligned kajo> <outdir> [launches] [rounds]
# TryNameCost's control and its report, each interpreted and under the hot
# JIT, interleaved with the order rotated; then TryMakingCost with its
# images. Raw lines in <outdir>/names.txt and <outdir>/makings.txt.
set -uo pipefail
root=${0:A:h:h:h:h}
kajo=${1:?<kajo> <outdir>}
out=${2:?<kajo> <outdir>}
launches=${3:-5}
rounds=${4:-100000000}
export KAJO_LOWER_LIB=$root/.build/lower/release/libkajo_lower.dylib
mkdir -p $out/src $out/saves
cp -R $root/experiments/module-try/modules/ $out/src/
swiftc -O - -o $out/thermal <<'S' || exit 1
import Foundation
print(["nominal", "fair", "serious", "critical"][ProcessInfo.processInfo.thermalState.rawValue])
S
(cd $root && $kajo build-image -o $out/measure.img --with tools --with experiments/module-try/ModuleTry --with experiments/module-try/measure) || exit 1
field() { print -r -- "$1" | tr ' ' '\n' | sed -n "s/^$2=//p" | tail -1 }
a=$(nm $kajo | grep ' _\$s6KajoVM9interpretyy' | awk '{print $1}' | head -1)
print "# $(date '+%F %T') head $(git -C $root rev-parse --short HEAD) interpret mod64=$(( 16#${a:-0} % 64 )) load $(sysctl -n vm.loadavg)" | tee $out/names.txt > $out/makings.txt
rows=(controlReport:off report:off controlReport:hot report:hot)
for l in $(seq 1 $launches); do
  for k in 0 1 2 3; do
    row=${rows[$(( (k + l - 1) % 4 + 1 ))]}
    what=${row%%:*}; jit=${row##*:}
    print "$what $rounds" > $out/src/measure.txt
    before=$($out/thermal)
    text=$(gtimeout 600 $kajo run $out/measure.img --sources $out/src --slice-ms 0 --jit $jit < /dev/null 2>&1) || print "FAILED launch=$l row=$row: $text" >> $out/names.txt
    after=$($out/thermal)
    line=$(print -r -- "$text" | grep '^checksum=')
    print -r -- "$text" | tr '\r' '\n' | grep -E '^[0-9]+ [0-9]+$' | while read x y; do
      print "launch=$l row=$what jit=$jit first=$x second=$y ratio=$(( 1.0 * y / x )) thermal=$before/$after engine=$(field "$line" engine) jitLowered=$(field "$line" jitLowered) toNativeAtPoll=$(field "$line" toNativeAtPoll)" >> $out/names.txt
    done
  done
done
print "# $(date '+%F %T') end load $(sysctl -n vm.loadavg)" >> $out/names.txt
print "making 10" > $out/src/measure.txt
for jit in off hot; do
  for l in $(seq 1 $launches); do
    rm -f $out/saves/making-*(N)
    before=$($out/thermal)
    text=$(gtimeout 600 $kajo run $out/measure.img --sources $out/src --saves $out/saves --jit $jit < /dev/null 2>&1) || print "FAILED launch=$l: $text" >> $out/makings.txt
    after=$($out/thermal)
    line=$(print -r -- "$text" | grep '^checksum=')
    last=$(stat -f %z $out/saves/making-0)
    print "launch=$l jit=$jit making=0 image=$last added=$(( last - $(stat -f %z $out/saves/making-before) ))" >> $out/makings.txt
    print -r -- "$text" | grep '^making ' | while read _ i _ us; do
      size=$(stat -f %z $out/saves/making-$i)
      print "launch=$l jit=$jit making=$i us=$us image=$size added=$(( size - last )) thermal=$before/$after engine=$(field "$line" engine)" >> $out/makings.txt
      last=$size
    done
  done
done
rm -rf $out/saves
print "count 10" > $out/src/measure.txt
gtimeout 600 $kajo run $out/measure.img --sources $out/src --jit off < /dev/null 2>&1 | grep '^making ' >> $out/makings.txt
print "# $(date '+%F %T') end load $(sysctl -n vm.loadavg)" >> $out/makings.txt
