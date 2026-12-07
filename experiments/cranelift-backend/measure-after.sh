#!/bin/zsh
# Experiment (RESULTS.md, "After the numbers"): arms C (clang), K (the lowering
# the rule read) and K2 (--hot-after-special), 1 worker, the order rotated.
# Usage: measure-after.sh <kajo> <mods-dir> <out-file> [runs]
set -u
kajo=$1 mods=$2 out=$3 runs=${4:-5}
k=${0:A:h}/../../Tests/KajoVMTests/Fixtures/kernels
kernels=(arith fib sends alloc ivars walk storeheavy closures floats)
arms=(C K K2)
: > $out
print "# $(date '+%Y-%m-%d %H:%M:%S') runs=$runs" >> $out
for r in {1..$runs}; do
  for name in $kernels; do
    src=($k/prelude.kasm $k/lib.kasm $k/$name.kasm)
    for j in {0..2}; do
      arm=$arms[$(( (j + r - 1) % 3 + 1 ))]
      case $arm in
        C) lib=c ;; K) lib=k ;; K2) lib=k2 ;;
      esac
      print "run=$r kernel=$name arm=$arm $($kajo run $src --workers 1 --native $mods/$name/$lib.dylib)" >> $out
    done
  done
done
print "# end $(date '+%Y-%m-%d %H:%M:%S')" >> $out
