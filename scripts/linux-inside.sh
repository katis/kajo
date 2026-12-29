#!/bin/bash
# The pieces of `just linux` that run inside the swift:6.4.4 container
# (docs/modules/linux.md): bash, no python, no zsh. The repository is at
# /src (read-only), the build directory at /build. Each piece prints one
# line `linux-piece <name> rc=<n> s=<seconds> <what it found>`.
#   linux-inside.sh build|golden|kernel-test <count>|stop|vm-tests|vm-tests-load|tsan|tsan-load
set -u
cd /src
B=/build
piece=$1; shift
start=$(date +%s)
kajo=$B/rel/out/Products/Release-linux-aarch64/kajo
[ -x "$kajo" ] || kajo=$(swift build -c release --product kajo --scratch-path $B/rel --show-bin-path 2>/dev/null)/kajo
end() { echo "linux-piece $piece rc=$1 s=$(( $(date +%s) - start )) $2"; exit $1; }

# The Release module's part 2 (docs/modules/cranelift-release.md): the
# lowering's library, cross-built on the Mac as a static library
# (scripts/linux.sh puts it in /build/lower), made a shared library here
# with the container's linker. `kajo aot` and the tests find it by
# KAJO_LOWER_LIB.
L=$B/lower
if [ -f $L/libkajo_lower.a ]; then
  if [ ! -f $L/libkajo_lower.so ] || [ $L/libkajo_lower.a -nt $L/libkajo_lower.so ]; then
    clang -shared -o $L/libkajo_lower.so -Wl,--whole-archive $L/libkajo_lower.a -Wl,--no-whole-archive \
      -lgcc_s -lutil -lrt -lpthread -lm -ldl > $L/link.log 2>&1 || end 1 "the lowering's library did not link ($L/link.log)"
  fi
  export KAJO_LOWER_LIB=$L/libkajo_lower.so
fi

case $piece in
build)
  # kajo and the VM tests, release, warnings counted by file.
  export NO_COLOR=1
  swift build -c release --product kajo --scratch-path $B/rel > $B/build-kajo.log 2>&1 || end 1 "kajo build failed ($B/build-kajo.log)"
  swift build --build-tests --scratch-path $B/debug > $B/build-tests.log 2>&1 || end 1 "test build failed ($B/build-tests.log)"
  for l in kajo tests; do /src/scripts/plain-log.sh $B/build-$l.log > $B/build-$l.log.plain || end 1 "the log cannot be read ($B/build-$l.log)"; done
  w=$(grep -h ': warning:' $B/build-kajo.log.plain $B/build-tests.log.plain | sort -u | wc -l)
  wvm=$(grep '^/src/Sources/KajoVM/.*: warning:' $B/build-kajo.log.plain | sort -u | wc -l)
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
  # The Release module's part 2: the nine kasm kernels and one Smalltalk
  # kernel under the lowering's module (an object for this machine, made
  # a shared library by the linker), each the published checksum and the
  # interpreter's send count.
  lowered=0 memory=0
  if [ -n "${KAJO_LOWER_LIB:-}" ]; then
    f() { echo "$1" | tr ' ' '\n' | sed -n "s/^$2=//p" | head -1; }
    for pair in $kasm sends-st; do
      name=${pair%%:*} want=${pair#*:}; n=$((n + 1)); lowered=$((lowered + 1))
      d=$B/golden-lowered/$name; rm -rf $d; mkdir -p $d
      if [ "$name" = sends-st ]; then
        src=$B/golden-img/sends.img; want=$(echo "$st" | tr ' ' '\n' | sed -n 's/^sends://p')
      else src="$k/prelude.kasm $k/lib.kasm $k/$name.kasm"; fi
      i=$($kajo run $src --workers 1)
      if $kajo aot --full $src -o $d > $d.gen.txt 2>&1 && clang -shared -o $d/m.so $d/kajo_native.o > $d.link.txt 2>&1; then
        j=$($kajo run $src --workers 1 --native $d/m.so 2>&1)
      else j="checksum=none $(tail -1 $d.gen.txt)"; fi
      # Part 5 (docs/modules/cranelift-release-part-5.md): the native sends
      # are the fixture's `lowered` count, the Mac's (scripts/native-sends.txt).
      fk=$name; [ "$name" = sends-st ] && fk=st-sends
      fxs=$(awk -v k=$fk '$1 == "lowered" && $2 == k { print $3 }' scripts/native-sends.txt)
      if [ "$(f "$j" checksum)" = "$want" ] && [ "$(f "$j" sends)" = "$(f "$i" sends)" ] && [ "$(f "$j" nativeBound)" = "$(f "$j" nativeMethods)" ] && [ -n "$(f "$j" nativeBound)" ] \
         && [ -n "$fxs" ] && [ "$(f "$j" nativeSends)" = "$fxs" ]; then
        printf 'lowered %-9s ok   %s  %8s ms (interpreted %s) native sends %s as the fixture\n' $name "$(f "$j" checksum)" "$(f "$j" ms)" "$(f "$i" ms)" "$(f "$j" nativeSends)"
      else printf 'lowered %-9s FAIL got %s want %s, sends %s against %s, native sends %s the fixture %s: %s\n' $name "$(f "$j" checksum)" $want "$(f "$j" sends)" "$(f "$i" sends)" "$(f "$j" nativeSends)" "${fxs:-none}" "$(echo "$j" | cut -c1-200)"; fail=1; failed="$failed lowered-$name"; fi
      # The native tier, compiling in the process, part 2a
      # (docs/modules/native-tier-compile.md): the same kernel compiled
      # into memory before the start (stock read-write-execute memory
      # here), every method, against the same checksum, sends and fixture.
      memory=$((memory + 1))
      m=$($kajo run $src --workers 1 --compile all 2>&1)
      if [ "$(f "$m" checksum)" = "$want" ] && [ "$(f "$m" sends)" = "$(f "$i" sends)" ] && [ "$(f "$m" nativeBound)" = "$(f "$m" nativeMethods)" ] && [ -n "$(f "$m" nativeBound)" ] \
         && [ "$(f "$m" compileRefused)" = "-" ] && [ -n "$fxs" ] && [ "$(f "$m" nativeSends)" = "$fxs" ]; then
        printf 'memory  %-9s ok   %s  %8s ms native sends %s as the fixture, compiled %s methods in %s ms\n' $name "$(f "$m" checksum)" "$(f "$m" ms)" "$(f "$m" nativeSends)" "$(f "$m" compileMethods)" "$(f "$m" compileLowerMs)"
      else printf 'memory  %-9s FAIL got %s want %s, sends %s against %s, native sends %s the fixture %s, refused %s: %s\n' $name "$(f "$m" checksum)" $want "$(f "$m" sends)" "$(f "$i" sends)" "$(f "$m" nativeSends)" "${fxs:-none}" "$(f "$m" compileRefused)" "$(echo "$m" | cut -c1-200)"; fail=1; failed="$failed memory-$name"; fi
      # Serving under the JIT, by hand only (KAJO_LINUX_JIT=hot): the same
      # kernel under the compile thread, against the same checksum and
      # sends, with groups published (its native sends are the compile
      # thread's, not the fixture's).
      if [ -n "${KAJO_LINUX_JIT:-}" ]; then
        jt=$((${jt:-0} + 1))
        h=$($kajo run $src --workers 1 --jit $KAJO_LINUX_JIT 2>&1)
        if [ "$(f "$h" checksum)" = "$want" ] && [ "$(f "$h" sends)" = "$(f "$i" sends)" ] && [ "$(f "$h" jitStopped)" = "-" ]; then
          printf 'jit     %-9s ok   %s  %8s ms groups %s lowered %s entered %s toNativeAtPoll %s engine %s\n' $name "$(f "$h" checksum)" "$(f "$h" ms)" "$(f "$h" nativeGroupsPublished)" "$(f "$h" jitLowered)" "$(f "$h" jitEntered)" "$(f "$h" toNativeAtPoll)" "$(f "$h" engine)"
        else printf 'jit     %-9s FAIL got %s want %s, sends %s against %s, stopped %s: %s\n' $name "$(f "$h" checksum)" $want "$(f "$h" sends)" "$(f "$i" sends)" "$(f "$h" jitStopped)" "$(echo "$h" | cut -c1-300)"; fail=1; failed="$failed jit-$name"; fi
      fi
    done
  fi
  end $fail "kernels=$n lowered=$lowered memory=$memory${jt:+ jit=$jt}${failed:+ FAILED:$failed}"
  ;;
kernel-test)
  # The kernel image and its SUnit tests at verify=all; the count must
  # equal the one given (the Mac's), with 0 failures and verifies above 0.
  # Since docs/modules/loop-pin-hot-default.md (step 3) no engine is named
  # on purpose: Linux's default is the interpreter, and the summary must
  # say engine=interpreter with no fallback (the Mac's is the hot JIT).
  want=${1:?the test count on the Mac}
  $kajo build-image -o $B/kernel.img > $B/build-image.log 2>&1 || end 1 "build-image failed"
  $kajo test $B/kernel.img --verify-level all > $B/kernel-test.ndjson 2> $B/kernel-test.err
  rc=$?
  sum=$(grep '^kajo test: [0-9]* tests' $B/kernel-test.err)
  ver=$(grep -o 'verify=[a-z]* verifies=[0-9]*' $B/kernel-test.err)
  engine=$(grep -o '^kajo test: engine=[a-z-]*\( fallback=[a-z-]*\)\{0,1\} verify=' $B/kernel-test.err | sed 's/^kajo test: //; s/ verify=$//')
  tests=$(echo "$sum" | sed -n 's/^kajo test: \([0-9]*\) tests, \([0-9]*\) passed, \([0-9]*\) failed, \([0-9]*\) errored.*/\1 \2 \3 \4/p')
  set -- $tests
  img=$(sha256sum $B/kernel.img | cut -c1-16)
  if [ $rc -eq 0 ] && [ "${1:-}" = "$want" ] && [ "${2:-}" = "$want" ] && [ "${3:-1}" = 0 ] && [ "${4:-1}" = 0 ] \
     && echo "$ver" | grep -q 'verify=all' && [ "${ver##*verifies=}" -gt 0 ] && [ "$engine" = "engine=interpreter" ]; then
    end 0 "tests=$1 passed=$2 $ver $engine image=$img"
  fi
  end 1 "FAILED rc=$rc '$sum' '$ver' '$engine' want=$want image=$img"
  ;;
stop)
  # Small faults the Linux module found (docs/modules/linux-small-faults.md):
  # a serving `kajo run --protocol` ends in order on SIGTERM and on SIGINT,
  # on a Unix socket and on tcp:0. Each case: start the target on an image
  # of its own, read its address and token lines, evaluate once, send the
  # signal, wait at most $bound s for its exit, which must be status 0 (only
  # the exit(0) after target.close() gives it) with the socket file gone.
  # The token is read into a variable only: its line is never printed or
  # written, and nothing the target prints is echoed but through grep -v.
  # A target is killed by its pid in every path.
  bound=30
  $kajo build-image -o $B/stop.img > $B/stop-image.log 2>&1 || end 1 "build-image failed ($B/stop-image.log)"
  fail=0 ok=0 cases="" maxms=0
  for proto in unix tcp; do for sig in TERM INT; do
    arg=$proto sock=""
    [ $proto = unix ] && { sock=/tmp/kajo-stop.sock; arg=$sock; rm -f $sock; }
    [ $proto = tcp ] && arg=tcp:0
    jarg=""; [ -n "${KAJO_LINUX_JIT:-}" ] && jarg="--jit $KAJO_LINUX_JIT"
    coproc T { exec $kajo run $B/stop.img --protocol "$arg" $jarg 2> $B/stop-$proto-$sig.err; }
    pid=$T_PID tgt="" tok="" eng=""
    while read -r -t 120 line <&${T[0]}; do
      case "$line" in
        "kajo: engine="*) eng=${line#kajo: } ;;
        "kajo: token "*) tok=${line#kajo: token }; break ;;
        "kajo: development protocol on tcp port "*) p=${line#kajo: development protocol on tcp port }; tgt="tcp://127.0.0.1:${p%%:*}" ;;
        "kajo: development protocol on "*) tgt=${line#kajo: development protocol on } ;;
      esac
    done
    what=""
    if [ -z "$tok" ] || [ -z "$tgt" ]; then
      what="no-address-or-token"
    else
      v=$(KAJO_TOKEN=$tok timeout 120 $kajo eval --target "$tgt" '3 + 4' 2>&1 | grep -v '^kajo: token')
      case "$v" in *'"value":"7"'*) ;; *) what="evaluate-answered:$(echo "$v" | head -1 | cut -c1-60)" ;; esac
    fi
    tok=""
    t0=$(date +%s%N)
    kill -$sig $pid 2> /dev/null
    gone=no
    # Bounded by the clock, not by a count of polls (each poll's own cost
    # made 600 polls of 50 ms take 36 s).
    while [ $(( ($(date +%s%N) - t0) / 1000000 )) -lt $((bound * 1000)) ]; do
      kill -0 $pid 2> /dev/null || { gone=yes; break; }
      sleep 0.05
    done
    ms=$(( ($(date +%s%N) - t0) / 1000000 ))
    if [ $gone = yes ]; then wait $pid; rc=$?; else kill -KILL $pid 2> /dev/null; wait $pid 2> /dev/null; rc=alive; fi
    left=-
    [ -n "$sock" ] && { [ -e $sock ] && left=yes || left=no; }
    [ $ms -gt $maxms ] && maxms=$ms
    if [ "$rc" = 0 ] && [ "$left" != yes ] && [ -z "$what" ]; then ok=$((ok + 1)); else fail=1; fi
    echo "stop $proto SIG$sig rc=$rc ms=$ms socket_left=$left ${eng} ${what}"
    cases="$cases $proto-$sig:$rc"
  done; done
  end $fail "cases=$ok/4 bound=${bound}s max_ms=$maxms${cases}"
  ;;
vm-tests|vm-tests-load|tsan|tsan-load)
  # KajoVMTests at the tiers' size: KAJO_TEST_SIZE is the caller's, passed
  # into the container by scripts/linux.sh when the caller set it, and
  # printed in the end line (test_size=); no VM test reads it today
  # (docs/modules/linux-small-faults.md).
  # The rows of Tests/KajoVMTests/LinuxRows.swift are skipped with "not
  # on Linux"; their count is printed.
  scratch=$B/debug san=""
  if [ $piece = tsan ] || [ $piece = tsan-load ]; then
    scratch=$B/tsan san=--sanitize=thread
    swift build --build-tests $san --scratch-path $scratch > $B/build-tsan.log 2>&1 || end 1 "sanitizer build failed ($B/build-tsan.log)"
  fi
  # The loaded pieces' twelve busy loops (each a `timeout` over a `yes`).
  # Their count alive is taken just before they are killed and printed in
  # the end line (loops_alive=); fewer than twelve fails the piece: the
  # run was not the loaded run its name says. KAJO_LINUX_DROP_LOOPS=<n>
  # kills n of them once the shards have started: that failure path by
  # hand (docs/modules/linux-small-faults.md, part 4).
  loops="" nloops=0
  if [ $piece = vm-tests-load ] || [ $piece = tsan-load ]; then
    nloops=12
    for i in $(seq 1 $nloops); do timeout 10800 yes > /dev/null & loops="$loops $!"; done
  fi
  # A loop is alive while its process exists and is no zombie.
  loopsAlive() {
    local n=0 l st
    for l in $loops; do
      st=$(sed -n 's/^State:[[:space:]]*\([A-Z]\).*/\1/p' /proc/$l/status 2> /dev/null)
      [ -n "$st" ] && [ "$st" != Z ] && n=$((n + 1))
    done
    echo $n
  }
  # The Mac's shards (scripts/test-bundles.sh): the VM tests but the random
  # programs, the random programs but the resumed ones, the resumed ones;
  # side by side, each a process with a pool of its own.
  names="vm random resume" pids=""
  swift test --skip-build --ignore-lock $san --scratch-path $scratch --filter KajoVMTests --skip randomPrograms > $B/$piece.vm.log 2>&1 & pids="$pids $!"
  swift test --skip-build --ignore-lock $san --scratch-path $scratch --filter randomPrograms --skip randomProgramsResume > $B/$piece.random.log 2>&1 & pids="$pids $!"
  swift test --skip-build --ignore-lock $san --scratch-path $scratch --filter randomProgramsResume > $B/$piece.resume.log 2>&1 & pids="$pids $!"
  drop=${KAJO_LINUX_DROP_LOOPS:-0}
  if [ -n "$loops" ] && [ "$drop" -gt 0 ]; then
    sleep 5
    for l in $(echo $loops | tr ' ' '\n' | head -$drop); do kill $l 2> /dev/null; done
  fi
  rc=0
  for p in $pids; do wait $p || rc=1; done
  alive=-
  if [ -n "$loops" ]; then
    alive=$(loopsAlive)
    kill $loops 2> /dev/null
  fi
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
  what="tests=$n shards_passed=$runs/3 rows_skipped=$rows findings_skipped=$findings failed_tests=$failed tsan_reports=$tsanr ${rowline:-no-rows-line} test_size=${KAJO_TEST_SIZE:-unset}"
  if [ -n "$loops" ]; then
    what="$what loops_alive=$alive/$nloops"
    [ "$alive" -lt $nloops ] && { rc=1; what="$what LOST_LOOPS"; }
  fi
  what="$what (logs $B/$piece.*.log)"
  [ "$tsanr" -gt 0 ] && rc=1
  end $rc "$what"
  ;;
*)
  end 2 "unknown piece"
  ;;
esac
