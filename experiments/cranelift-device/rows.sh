#!/bin/zsh
# Experiment (docs/modules/cranelift-release.md, part 1): the device rows.
# One kernel a launch through the scratch tree's scripts/device.sh, 1 worker,
# RUNS runs with the arms' order rotated each run. Arms: I interpreted, P the
# product's module (native=1), C clang's full module (native=full), K
# Cranelift's (native=cranelift), C2 C again.
# Usage: rows.sh <tree> <udid> <derived data> <out-file> [runs]
set -u
tree=$1 udid=$2 dd=$3 out=$4 runs=${5:-3}
kernels=(kasm:arith kasm:fib kasm:sends kasm:alloc kasm:ivars kasm:walk kasm:storeheavy kasm:closures kasm:floats st:sends st:ivars st:closures)
arms=(I P C K C2)
print "# $(date '+%Y-%m-%d %H:%M:%S') device=$udid runs=$runs" >> $out
for r in {1..$runs}; do
  for kk in $kernels; do
    kind=${kk%%:*} name=${kk#*:}
    for j in {0..4}; do
      arm=$arms[$(( (j + r - 1) % 5 + 1 ))]
      case $arm in
        I) extra=() ;; P) extra=(native=1) ;; C|C2) extra=(native=full) ;; K) extra=(native=cranelift) ;;
      esac
      tmp=$out.launch
      : > $tmp
      DEVICE=$udid DD=$dd TIMEOUT=180 $tree/scripts/device.sh run $tmp mode=golden kind=$kind kernel=$name workers=1 $extra > /dev/null 2>&1
      loaded=$(awk '/^== /{l=""} {l=l $0 "\n"} END{printf "%s", l}' ${tmp%.*}-console.log 2>/dev/null | grep -o '^native=[a-z]*' | head -1)
      grep -E 'kernel=|FAILED' $tmp | sed "s/^/arm=$arm r=$r bind=${loaded:-none} /" >> $out
    done
  done
done
print "# end $(date '+%Y-%m-%d %H:%M:%S')" >> $out
