#!/bin/zsh
# Experiment (DESIGN.md), the rule's clause 2: 1 worker, RUNS runs, the arms'
# order rotated each run. K: the object file's code through a dylib (the
# first experiment's module); J: the same lowering compiled in the process;
# K2: K again. Usage: measure.sh <kajo> <mods-dir> <out-file> [runs]
set -u
kajo=$1 mods=$2 out=$3 runs=${4:-5}
k=${0:A:h}/../../Tests/KajoVMTests/Fixtures/kernels
kernels=(arith fib sends alloc ivars walk storeheavy closures floats)
arms=(K J K2)
: > $out
print "# $(date '+%Y-%m-%d %H:%M:%S') kajo=$kajo runs=$runs load=$(sysctl -n vm.loadavg)" >> $out
for r in {1..$runs}; do
  for name in $kernels; do
    src=($k/prelude.kasm $k/lib.kasm $k/$name.kasm)
    for j in {0..2}; do
      arm=$arms[$(( (j + r - 1) % 3 + 1 ))]
      case $arm in
        K|K2) line=$($kajo run $src --workers 1 --native $mods/$name/k.dylib 2>/dev/null) ;;
        J) line=$($kajo run $src --workers 1 --native-jit 2>/dev/null) ;;
      esac
      print "run=$r kernel=$name arm=$arm $line" >> $out
    done
  done
done
print "# end $(date '+%Y-%m-%d %H:%M:%S') load=$(sysctl -n vm.loadavg)" >> $out
