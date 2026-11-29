#!/bin/bash
# The pieces of `just linux` that run inside the swift:6.4.2 container
# (docs/modules/linux.md): bash, no python, no zsh. The repository is at
# /src (read-only), the build directory at /build. Each piece prints one
# line `linux-piece <name> rc=<n> s=<seconds> <what it found>`.
#   linux-inside.sh build|golden|kernel-test|vm-tests|vm-tests-load|tsan ...
set -u
cd /src
B=/build
piece=$1; shift
start=$(date +%s)
kajo=$B/rel/out/Products/Release-linux-aarch64/kajo
[ -x "$kajo" ] || kajo=$(swift build -c release --product kajo --scratch-path $B/rel --show-bin-path 2>/dev/null)/kajo
end() { echo "linux-piece $piece rc=$1 s=$(( $(date +%s) - start )) $2"; exit $1; }

case $piece in
build)
  # kajo and the VM tests, release, warnings counted by file.
  swift build -c release --product kajo --scratch-path $B/rel > $B/build-kajo.log 2>&1 || end 1 "kajo build failed ($B/build-kajo.log)"
  swift build --build-tests --scratch-path $B/debug > $B/build-tests.log 2>&1 || end 1 "test build failed ($B/build-tests.log)"
  w=$(grep -h ': warning:' $B/build-kajo.log $B/build-tests.log | sort -u | wc -l)
  wvm=$(grep -h '^/src/Sources/KajoVM/.*: warning:' $B/build-kajo.log | sort -u | wc -l)
  end 0 "warnings=$w kajovm_warnings=$wvm (incremental builds show only what they compiled)"
  ;;
golden)
  # The pairs are read from scripts/golden.sh, the Mac's gate, so both
  # check the same checksums.
  k=Tests/KajoVMTests/Fixtures/kernels
  kasm=$(sed -n 's/^for pair in \(arith:.*\); do$/\1/p' scripts/golden.sh)
  st=$(sed -n 's/^for pair in \(sends:[^;]*\); do$/\1/p' scripts/golden.sh | tail -1)
  [ -n "$kasm" ] && [ -n "$st" ] || end 1 "cannot read the pairs from scripts/golden.sh"
  fail=0 n=0
  for pair in $kasm; do
    name=${pair%%:*} want=${pair#*:}; n=$((n + 1))
    line=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 1)
    got=$(echo "$line" | tr ' ' '\n' | sed -n 's/^checksum=//p'); ms=$(echo "$line" | tr ' ' '\n' | sed -n 's/^ms=//p')
    if [ "$got" = "$want" ]; then printf '%-9s ok   %s  %8s ms\n' $name $got $ms
    else printf '%-9s FAIL got %s want %s\n' $name "$got" $want; fail=1; fi
  done
  mkdir -p $B/golden-img
  for pair in $st; do
    name=${pair%%:*} want=${pair#*:}; n=$((n + 1))
    $kajo build-image -o $B/golden-img/$name.img kernel Tests/KajoVMTests/Fixtures/smalltalk/$name > /dev/null || { printf 'st-%-6s FAIL build\n' $name; fail=1; continue; }
    line=$($kajo run $B/golden-img/$name.img --workers 1)
    got=$(echo "$line" | tr ' ' '\n' | sed -n 's/^checksum=//p'); ms=$(echo "$line" | tr ' ' '\n' | sed -n 's/^ms=//p')
    if [ "$got" = "$want" ]; then printf 'st-%-6s ok   %s  %8s ms\n' $name $got $ms
    else printf 'st-%-6s FAIL got %s want %s\n' $name "$got" $want; fail=1; fi
  done
  end $fail "kernels=$n"
  ;;
kernel-test)
  # The kernel image and its SUnit tests at verify=all; the count must
  # equal the one given (the Mac's), with 0 failures and verifies above 0.
  want=${1:?the test count on the Mac}
  $kajo build-image -o $B/kernel.img > $B/build-image.log 2>&1 || end 1 "build-image failed"
  $kajo test $B/kernel.img --verify-level all > $B/kernel-test.ndjson 2> $B/kernel-test.err
  rc=$?
  sum=$(grep '^kajo test: [0-9]* tests' $B/kernel-test.err)
  ver=$(grep -o 'verify=[a-z]* verifies=[0-9]*' $B/kernel-test.err)
  tests=$(echo "$sum" | sed -n 's/^kajo test: \([0-9]*\) tests, \([0-9]*\) passed, \([0-9]*\) failed, \([0-9]*\) errored.*/\1 \2 \3 \4/p')
  set -- $tests
  img=$(sha256sum $B/kernel.img | cut -c1-16)
  if [ $rc -eq 0 ] && [ "${1:-}" = "$want" ] && [ "${2:-}" = "$want" ] && [ "${3:-1}" = 0 ] && [ "${4:-1}" = 0 ] \
     && echo "$ver" | grep -q 'verify=all' && [ "${ver##*verifies=}" -gt 0 ]; then
    end 0 "tests=$1 passed=$2 $ver image=$img"
  fi
  end 1 "FAILED rc=$rc '$sum' '$ver' want=$want image=$img"
  ;;
*)
  end 2 "unknown piece"
  ;;
esac
