#!/bin/bash
# The pieces of `just linux` that run inside the swift:6.4.2 container
# (docs/modules/linux.md): bash, no python, no zsh. The repository is at
# /src (read-only), the build directory at /build. Each piece prints one
# line `linux-piece <name> rc=<n> s=<seconds> <what it found>`.
#   linux-inside.sh build|golden|kernel-test <count>|vm-tests|vm-tests-load|tsan|tsan-load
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
  export NO_COLOR=1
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
  fail=0 n=0 failed=""
  for pair in $kasm; do
    name=${pair%%:*} want=${pair#*:}; n=$((n + 1))
    line=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 1)
    got=$(echo "$line" | tr ' ' '\n' | sed -n 's/^checksum=//p'); ms=$(echo "$line" | tr ' ' '\n' | sed -n 's/^ms=//p')
    if [ "$got" = "$want" ]; then printf '%-9s ok   %s  %8s ms\n' $name $got $ms
    else printf '%-9s FAIL got %s want %s\n' $name "$got" $want; fail=1; failed="$failed $name"; fi
  done
  mkdir -p $B/golden-img
  for pair in $st; do
    name=${pair%%:*} want=${pair#*:}; n=$((n + 1))
    $kajo build-image -o $B/golden-img/$name.img kernel Tests/KajoVMTests/Fixtures/smalltalk/$name > /dev/null || { printf 'st-%-6s FAIL build\n' $name; fail=1; failed="$failed st-$name"; continue; }
    line=$($kajo run $B/golden-img/$name.img --workers 1)
    got=$(echo "$line" | tr ' ' '\n' | sed -n 's/^checksum=//p'); ms=$(echo "$line" | tr ' ' '\n' | sed -n 's/^ms=//p')
    if [ "$got" = "$want" ]; then printf 'st-%-6s ok   %s  %8s ms\n' $name $got $ms
    else printf 'st-%-6s FAIL got %s want %s\n' $name "$got" $want; fail=1; failed="$failed st-$name"; fi
  done
  end $fail "kernels=$n${failed:+ FAILED:$failed}"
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
vm-tests|vm-tests-load|tsan|tsan-load)
  # KajoVMTests at the tiers' size (KAJO_TEST_SIZE as the caller left it).
  # Native test modules are cached under /build (the repository is
  # read-only here). The rows of Tests/KajoVMTests/LinuxRows.swift are
  # skipped with "not on Linux"; their count is printed.
  export KAJO_NATIVE_CACHE=$B/native-test-cache
  scratch=$B/debug san=""
  if [ $piece = tsan ] || [ $piece = tsan-load ]; then
    scratch=$B/tsan san=--sanitize=thread
    swift build --build-tests $san --scratch-path $scratch > $B/build-tsan.log 2>&1 || end 1 "sanitizer build failed ($B/build-tsan.log)"
  fi
  loops=""
  if [ $piece = vm-tests-load ] || [ $piece = tsan-load ]; then
    for i in $(seq 1 12); do timeout 10800 yes > /dev/null & loops="$loops $!"; done
  fi
  # The Mac's shards (scripts/test-bundles.sh): the VM tests but the random
  # programs, the random programs but the resumed ones, the resumed ones;
  # side by side, each a process with a pool of its own.
  names="vm random resume" pids=""
  swift test --skip-build --ignore-lock $san --scratch-path $scratch --filter KajoVMTests --skip randomPrograms > $B/$piece.vm.log 2>&1 & pids="$pids $!"
  swift test --skip-build --ignore-lock $san --scratch-path $scratch --filter randomPrograms --skip randomProgramsResume > $B/$piece.random.log 2>&1 & pids="$pids $!"
  swift test --skip-build --ignore-lock $san --scratch-path $scratch --filter randomProgramsResume > $B/$piece.resume.log 2>&1 & pids="$pids $!"
  rc=0
  for p in $pids; do wait $p || rc=1; done
  [ -n "$loops" ] && kill $loops 2> /dev/null
  cat $B/$piece.vm.log $B/$piece.random.log $B/$piece.resume.log > $B/$piece.log
  n=0 runs=0
  for x in $names; do
    r=$(grep -E 'Test run with [0-9]+ tests' $B/$piece.$x.log | tail -1)
    k=$(echo "$r" | sed -n 's/.*Test run with \([0-9]*\) tests.*/\1/p')
    [ -n "$k" ] && n=$((n + k))
    case "$r" in *passed*) runs=$((runs + 1)) ;; esac
  done
  [ $runs -eq 3 ] || { [ $rc -eq 0 ] && rc=1; }
  rows=$(grep -c 'skipped: "not on Linux' $B/$piece.log)
  findings=$(grep -c 'skipped: "a Linux finding' $B/$piece.log)
  failed=$(grep -E '^✘ Test .* (failed|recorded)' $B/$piece.log | grep -v '^✘ Test run with' | sed -E 's/^✘ Test ([^ (]*).*/\1/' | sort -u | wc -l)
  tsanr=$(grep -c 'WARNING: ThreadSanitizer' $B/$piece.log)
  rowline=$(grep -o 'kajo-linux-rows rows=[0-9]* findings=[0-9]*' $B/$piece.log | head -1)
  what="tests=$n shards_passed=$runs/3 rows_skipped=$rows findings_skipped=$findings failed_tests=$failed tsan_reports=$tsanr ${rowline:-no-rows-line} (logs $B/$piece.*.log)"
  [ "$tsanr" -gt 0 ] && rc=1
  end $rc "$what"
  ;;
*)
  end 2 "unknown piece"
  ;;
esac
