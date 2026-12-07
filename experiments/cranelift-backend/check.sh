#!/bin/zsh
# Experiment (DESIGN.md), the rule's clause 1: every kernel under Cranelift's
# module (K) against the interpreter (I) and clang's module (C): the checksum,
# the send count, the bound methods. Usage: check.sh <kajo> <mods-dir> [workers] [extra kajo run args]
set -u
kajo=$1 mods=$2 workers=${3:-1}; shift 3 2>/dev/null || shift $#
k=${0:A:h}/../../Tests/KajoVMTests/Fixtures/kernels
field() { print -r -- "$1" | tr ' ' '\n' | grep "^$2=" | head -1 | cut -d= -f2 }
fail=0
for pair in arith:372800000 fib:24682992 sends:1066666666666668 alloc:41950911 ivars:36383626 walk:9016009025388544 storeheavy:512000 closures:210210000 floats:7499750000; do
  name=${pair%%:*} want=${pair#*:}
  src=($k/prelude.kasm $k/lib.kasm $k/$name.kasm)
  i=$(gtimeout 300 $kajo run $src --workers $workers "$@" 2>&1)
  c=$(gtimeout 300 $kajo run $src --workers $workers --native $mods/$name/c.dylib "$@" 2>&1)
  x=$(gtimeout 300 $kajo run $src --workers $workers --native $mods/$name/k.dylib "$@" 2>&1)
  ok=ok
  [[ $(field "$x" checksum) == $(field "$i" checksum) && $(field "$x" sends) == $(field "$i" sends) && $(field "$x" errors) == 0 ]] || ok=FAIL
  [[ $workers != 1 || $(field "$x" checksum) == $want ]] || ok=FAIL
  [[ $(field "$x" nativeBound) == $(field "$c" nativeBound) && $(field "$x" nativeDeclined) == 0 && $(field "$x" nativeSends) != 0 ]] || ok=FAIL
  [[ $ok == ok ]] || fail=1
  printf '%-10s %-4s w=%s checksum I %s C %s K %s  sends I %s K %s  bound C %s K %s  nativeSends C %s K %s  toInterp C %s K %s  ms I %s C %s K %s  verify %s\n' \
    $name $ok $workers "$(field "$i" checksum)" "$(field "$c" checksum)" "$(field "$x" checksum)" "$(field "$i" sends)" "$(field "$x" sends)" \
    "$(field "$c" nativeBound)" "$(field "$x" nativeBound)" "$(field "$c" nativeSends)" "$(field "$x" nativeSends)" \
    "$(field "$c" toInterpreterUnbound)" "$(field "$x" toInterpreterUnbound)" "$(field "$i" ms)" "$(field "$c" ms)" "$(field "$x" ms)" "$(field "$x" verify)/$(field "$x" verifies)"
  [[ $ok == ok ]] || print -r -- "$x" | cut -c1-400
done
exit $fail
