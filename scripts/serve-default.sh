#!/bin/zsh
# Serving under the JIT, step 2 (docs/modules/jit-serving.md): the gate
# jit-default's check of a serving kajo's default. A serving `kajo run
# <image> --protocol <socket>` with no engine named must serve under the hot
# JIT: its start line reads exactly `kajo: engine=jit-hot` (no fallback),
# session.open's answer carries "engine":"jit-hot", code run through the
# protocol is compiled and entered, and after SIGTERM it exits 0 with an end
# line `kajo: end engine=jit-hot` whose jitLowered and jitEntered are above
# 0. A default that silently fell back fails here.
#
#   scripts/serve-default.sh <image> [kajo]   (kajo: swift build's debug one)
#
# The target's output lies in a directory of its own, removed at the end:
# its token line is never printed or kept. Exit 1 on any failure, with a
# line `serve-default FAILED <why>`; `serve-default ok ...` otherwise.
set -uo pipefail
root=${0:A:h:h}
img=${1:?serve-default.sh <image> [kajo]}
kajo=${2:-$(cd $root && swift build --show-bin-path)/kajo}
work=$(mktemp -d ${TMPDIR:-/tmp}/kajo-serve-default-XXXXXX)
sock=$work/s.sock
pid=
finish() {
  [[ -n $pid ]] && kill -KILL $pid 2>/dev/null
  # Every line of the target but its token line.
  [[ -f $work/out ]] && grep -v '^kajo: token ' $work/out | sed 's/^/target: /'
  [[ -f $work/err ]] && sed 's/^/target stderr: /' $work/err | head -40
  rm -rf $work
}
trap finish EXIT
failed() { print -r -- "serve-default FAILED $*"; exit 1 }
t0=$(date +%s)
$kajo run $img --protocol $sock > $work/out 2> $work/err &
pid=$!
for i in {1..1200}; do grep -q '^kajo: token ' $work/out 2>/dev/null && break; kill -0 $pid 2>/dev/null || break; sleep 0.1; done
grep -q '^kajo: token ' $work/out || failed "no token line in 120 s"
engine=$(grep '^kajo: engine=' $work/out)
[[ $engine == "kajo: engine=jit-hot" ]] || failed "the start line is '$engine', not 'kajo: engine=jit-hot'"
token=$(sed -n 's/^kajo: token //p' $work/out)
# session.open's answer, read off the socket (the token in this shell only).
open='{"v":1,"id":1,"kind":"session.open","args":{"token":"'$token'","client":"agent:serve-default"}}'
reply=$({ print -r -- $open; sleep 3 } | gtimeout 30 nc -U $sock 2>/dev/null | grep '"id":1' | head -1)
[[ $reply == *'"engine":"jit-hot"'* ]] || failed "session.open's answer does not carry \"engine\":\"jit-hot\": ${reply:0:300}"
# Code through the protocol: kernel tests and a send-heavy doit, compiled
# at the default thresholds and entered.
for f in 'IntegerTest*' 'StringTest*' 'OrderedCollectionTest*'; do
  KAJO_TOKEN=$token gtimeout 600 $kajo test --target $sock --filter "$f" > $work/test.out 2>&1 || failed "test.run $f: $(tail -2 $work/test.out)"
done
KAJO_TOKEN=$token gtimeout 600 $kajo eval --target $sock '(1 to: 20) inject: 0 into: [:a :k | a + ((Smalltalk methodListsOf: #(#Object)) first byteSize)]' > /dev/null 2>&1 \
  || failed "the evaluate did not answer"
kill -TERM $pid
for i in {1..600}; do kill -0 $pid 2>/dev/null || break; sleep 0.1; done
kill -0 $pid 2>/dev/null && failed "alive 60 s after SIGTERM"
wait $pid; rc=$?
pid=
[[ $rc == 0 ]] || failed "exit status $rc"
end=$(grep '^kajo: end ' $work/out | tail -1)
field() { print -r -- $end | tr ' ' '\n' | sed -n "s/^$1=//p" }
[[ $(field engine) == jit-hot && $(field jitLowered) -gt 0 && $(field jitEntered) -gt 0 && $(field jitStopped) == - ]] \
  || failed "the end line '$end'"
print -r -- "serve-default ok $engine session=jit-hot $end s=$(( $(date +%s) - t0 ))"
