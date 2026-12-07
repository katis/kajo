#!/bin/zsh
# Experiment (DESIGN.md), the rule's clause 2: 1 worker, RUNS runs with the
# arms' order rotated each run. Arms: I interpreted, C clang's module, K
# Cranelift's module, C2 clang's module again (the base against itself).
# Every run line is kept. Usage: measure.sh <kajo> <mods-dir> <out-file> [runs]
set -u
kajo=$1 mods=$2 out=$3 runs=${4:-5}
k=${0:A:h}/../../Tests/KajoVMTests/Fixtures/kernels
kernels=(arith fib sends alloc ivars walk storeheavy closures floats)
arms=(I C K C2)
: > $out
print "# $(date '+%Y-%m-%d %H:%M:%S') kajo=$kajo runs=$runs thermal=$(pmset -g therm 2>/dev/null | grep -i 'CPU_Speed_Limit' | tr -d ' \t')" >> $out
for r in {1..$runs}; do
  for name in $kernels; do
    src=($k/prelude.kasm $k/lib.kasm $k/$name.kasm)
    for j in {0..3}; do
      arm=$arms[$(( (j + r - 1) % 4 + 1 ))]
      case $arm in
        I) line=$($kajo run $src --workers 1) ;;
        C|C2) line=$($kajo run $src --workers 1 --native $mods/$name/c.dylib) ;;
        K) line=$($kajo run $src --workers 1 --native $mods/$name/k.dylib) ;;
      esac
      print "run=$r kernel=$name arm=$arm $line" >> $out
    done
  done
done
print "# end $(date '+%Y-%m-%d %H:%M:%S') thermal=$(pmset -g therm 2>/dev/null | grep -i 'CPU_Speed_Limit' | tr -d ' \t')" >> $out
