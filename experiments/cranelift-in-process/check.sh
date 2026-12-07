#!/bin/zsh
# Experiment (DESIGN.md), the rule's clause 1: every kernel with its methods
# compiled in the process (J) against the interpreter (I): the checksum, the
# send count, the bound methods. Usage: check.sh <kajo> [workers]
set -u
kajo=$1 workers=${2:-1}
k=${0:A:h}/../../Tests/KajoVMTests/Fixtures/kernels
field() { print -r -- "$1" | tr ' ' '\n' | grep "^$2=" | head -1 | cut -d= -f2 }
fail=0
for pair in arith:372800000 fib:24682992 sends:1066666666666668 alloc:41950911 ivars:36383626 walk:9016009025388544 storeheavy:512000 closures:210210000 floats:7499750000; do
  name=${pair%%:*} want=${pair#*:}
  src=($k/prelude.kasm $k/lib.kasm $k/$name.kasm)
  i=$(gtimeout 300 $kajo run $src --workers $workers 2>&1)
  j=$(gtimeout 300 $kajo run $src --workers $workers --native-jit 2>&1)
  ok=ok
  [[ $(field "$j" checksum) == $(field "$i" checksum) && $(field "$j" sends) == $(field "$i" sends) && $(field "$j" errors) == 0 ]] || ok=FAIL
  [[ $workers != 1 || $(field "$j" checksum) == $want ]] || ok=FAIL
  [[ $(field "$j" nativeBound) == $(field "$j" methods) && $(field "$j" nativeDeclined) == 0 && $(field "$j" nativeSends) != 0 ]] || ok=FAIL
  [[ $ok == ok ]] || fail=1
  printf '%-10s %-4s w=%s checksum I %s J %s  sends I %s J %s  methods %s bound %s  nativeSends %s  lowerMs %s  ms I %s J %s\n' \
    $name $ok $workers "$(field "$i" checksum)" "$(field "$j" checksum)" "$(field "$i" sends)" "$(field "$j" sends)" \
    "$(field "$j" methods)" "$(field "$j" nativeBound)" "$(field "$j" nativeSends)" "$(field "$j" lowerMs)" "$(field "$i" ms)" "$(field "$j" ms)"
  [[ $ok == ok ]] || print -r -- "$j" | cut -c1-500
done
exit $fail
