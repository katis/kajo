#!/bin/zsh
# Piece 3's rows, nothing else running: `kajo` twice as two arms (K1, K2),
# interpreted and under the hot JIT, and `structcost` twice (T1, T2), the
# order rotated round by round; every row printed.
#   cost-run.sh <build dir> <out file> <rounds>
set -u
E=${0:A:h:h} root=${0:A:h:h:h:h} b=$1 out=$2 rounds=$3
export KAJO_LOWER_LIB=$root/.build/lower/release/libkajo_lower.dylib
rm -rf $b/smalltalk && cp -R $E/cost/smalltalk $b/smalltalk
sed -i '' "s#@LIB@#$b/libcost.dylib#" $b/smalltalk/CostC.class.st
(cd $b/tree && $b/kajo build-image kernel $b/smalltalk -o $b/cost.img) > /dev/null || exit 1
cp $b/kajo $b/K1; cp $b/kajo $b/K2; cp $b/structcost $b/T1; cp $b/structcost $b/T2
state() { print "# $1 $(date '+%F %T') load=$(sysctl -n vm.loadavg) $(pmset -g therm 2>&1 | grep -c 'No thermal warning') no-thermal-warning; beside: $(ps -Ao pcpu,comm -r | awk 'NR>1 && $1>=10 {n=split($2,a,"/"); printf "%s:%s ", a[n], $1}')" }
state start > $out
arms=(K1:off K2:off K1:hot K2:hot T1 T2)
for r in $(seq 1 $rounds); do
  state "round $r" >> $out
  for j in $(seq 0 5); do
    a=${arms[$(( (j + r - 1) % 6 + 1 ))]}
    case $a in
      K*) gtimeout 120 $b/${a%:*} run $b/cost.img --workers 1 --jit ${a#*:} 2>&1 < /dev/null \
            | sed -n "s/^cost cost\([A-Za-z0-9]*\):[with:]* us=\([0-9]*\) n=\([0-9]*\) sum=\(.*\)/launch=$r arm=$a row=\1 us=\2 n=\3 sum=\4/p; s/.* \(engine=[a-z-]*\).*/# $a \1/p" >> $out ;;
      T*) gtimeout 300 $b/$a $b/cost.img 1000000 3 < /dev/null | sed "s/^/launch=$r side=$a /" >> $out ;;
    esac
  done
done
state end >> $out
