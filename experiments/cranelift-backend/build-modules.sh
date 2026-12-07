#!/bin/zsh
# Experiment (DESIGN.md): for each kernel, the method dump and the C module
# from the patched kajo, clang's dylib (arm C) and Cranelift's dylib (arm K),
# with each producer's time. Usage: build-modules.sh <kajo> <lower> <out-dir>
set -u
kajo=$1 lower=$2 out=$3
k=${0:A:h}/../../Tests/KajoVMTests/Fixtures/kernels
kernels=(arith fib sends alloc ivars walk storeheavy closures floats)
mkdir -p $out
for name in $kernels; do
  d=$out/$name; rm -rf $d; mkdir -p $d
  KAJO_AOT_DUMP=$d/dump.txt $kajo aot --full $k/prelude.kasm $k/lib.kasm $k/$name.kasm -o $d/c > $d/gen.txt || { print "$name FAIL generate"; continue }
  # clang, one thread, the module's files one after another: user + system CPU seconds
  cpu=0
  for f in $d/c/*.c; do
    line=$( { /usr/bin/time -p clang -O2 -c $f -o ${f:r}.o } 2>&1 ) || print "$name FAIL clang"
    u=$(print -r -- $line | awk '/^user/{print $2}'); s=$(print -r -- $line | awk '/^sys/{print $2}')
    cpu=$(( cpu + u + s ))
  done
  clang -dynamiclib -o $d/c.dylib $d/c/*.o
  $lower $d/dump.txt $d/k.o > $d/lower.txt || { print "$name FAIL lower"; continue }
  cc -dynamiclib -o $d/k.dylib $d/k.o
  print "$name clangCpuMs=$(( cpu * 1000 )) $(cat $d/lower.txt)"
done
