#!/bin/zsh
# The native engine's gates (docs/modules/aot.md, Gates), each run in the
# repository root with the release kajo and the clang first on PATH
# (Xcode's for iOS) as the linker's driver:
#
#   scripts/native-check.sh golden       the golden kernels under the native
#                                        engine: the published checksums,
#                                        send counts equal to the
#                                        interpreter's, and native sends
#                                        equal to the fixture's
#   scripts/native-check.sh kernel-test  the kernel tests with the kernel image
#                                        bound, every method bound, none
#                                        declined; the tools' tests with the
#                                        development image bound
#   scripts/native-check.sh late         the native tier's core, part 2: the
#                                        golden kernels in three units bound
#                                        late (published one group at a time
#                                        while the program runs) end with the
#                                        checksum and the send count of the
#                                        same units bound at start, at 1 and
#                                        8 workers; and the kernel's and the
#                                        tools' tests pass bound late. Part 3
#                                        (docs/modules/native-tier-core.md):
#                                        st-replace, a program that recompiles
#                                        a ring of methods while others run it,
#                                        bound late in units of four
#                                        generations: its checksum the
#                                        interpreter's, units retired and their
#                                        ranges reused while it ran, the native
#                                        verifier silent; and the units the
#                                        kernel's and the tools' tests retired,
#                                        with the text bytes of their objects.
#                                        Run in the weekly run (one
#                                        configuration, lowered)
#   scripts/native-check.sh cc           the kernel image's object for macOS
#                                        arm64 and iOS arm64: linked, the
#                                        descriptor exported, the section kept
#                                        under -dead_strip, every heap store a
#                                        stlr followed by the post-store
#                                        check's ldar, the text under its
#                                        ceiling
#
# The module is the lowering's (kajo aot; lower/, built here by
# scripts/lower-build.sh), one object linked into a dylib by the compiler
# driver; nothing is compiled. Since the Release module's part 5
# (docs/modules/cranelift-release-part-5.md) it is the only producer: the
# other one, its configurations `product` and `full`, the oracle that
# compared the two producers' native sends and the -Wall -Wextra -Werror
# compile of its output are gone, and the gates keep their names. Each mode
# runs in three configurations (NATIVE_CONFIGS chooses):
#   lowered-subset  kajo aot's defaults, the product's configuration
#   lowered         --full: every method, the cold send helper off; golden
#                   also at 8 workers against the interpreter
#   lowered-plain   --full with none of part 3's code shapes
#   memory          the native tier's part 2a (docs/modules/native-tier-compile.md):
#                   no object file; `kajo run|test --compile all` compiles
#                   every method into memory before the start (kajo aot
#                   --full's options); golden at 1 and 8 workers, its native
#                   sends the fixture's `lowered` line; kernel-test both
#                   images; nothing in late and cc. In the weekly run or in
#                   the default list as decided by the rule of part 2a
#                   (~/kajo-scratch/native-tier-compile/part2a/rule/rule.txt).
#   jit             the native tier's part 2c (docs/modules/native-tier-compile.md,
#                   "Part 2c: the compile thread"): no object file; `kajo
#                   run|test --jit all` starts interpreted and a thread of the
#                   VM compiles every method into memory and publishes it
#                   while the program runs. golden: the twelve kernels at 1
#                   and 8 workers, checksums and sends as interpreted, no
#                   publication took a stop, the native verifier silent,
#                   groups published (and while workers ran, over the
#                   kernels); native sends depend on when code was published,
#                   so no fixture. kernel-test: the kernel's and the tools'
#                   tests under --jit all and --jit product. Nothing in late
#                   and cc. Where it runs is decided by part 2c's rule
#                   (~/kajo-scratch/native-tier-compile/part2c/rule/rule.txt).
#                   Part 3a: each kernel also under --jit hot (checksums and
#                   sends as interpreted, native code entered where the
#                   kernel sends), the tests under --jit hot too; still the
#                   weekly run's (part3a/rule/gate-rule.txt).
# `golden` compares each kernel's native sends at 1 worker with the fixture
# scripts/native-sends.txt (a line per configuration and kernel, the
# counts both producers agreed on at 2f8d8dc); a kernel with no line fails.
# KAJO_NATIVE_SENDS names another fixture for a run by hand. A change of
# the lowering that changes a count changes the fixture in the same commit
# and says why.
#
# Work goes to a temporary directory, removed at the end. Exit 1 on any
# failure.
set -uo pipefail
cd "$(dirname "$0")/.."
what=${1:?golden|kernel-test|late|cc}
swift build -c release --product kajo >/dev/null || exit 2
kajo=$(swift build -c release --product kajo --show-bin-path)/kajo
scripts/lower-build.sh || exit 2
export KAJO_LOWER_LIB=$PWD/.build/lower/release/libkajo_lower.dylib
tmp=$(mktemp -d); tmp0=$tmp
trap 'rm -rf $tmp0' EXIT
k=Tests/KajoVMTests/Fixtures/kernels
fail=0

# The configuration being checked: its kajo aot options.
aotflags=() every=0 memory=0 jit=0
# module <dir> <inputs...>: lower into <dir> and link <dir>/m.dylib; set
# `nativearg` to what binds it. Part 2a's configuration `memory` makes no
# file: the run compiles into memory itself (`--compile all`).
nativearg=()
module() {
  local d=$1; shift
  if (( memory )); then mkdir -p $d; print "excluded=0" > $d.gen.txt; nativearg=(--compile all); return 0; fi
  nativearg=(--native $d/m.dylib)
  $kajo aot $aotflags "$@" -o $d > $d.gen.txt || return 1
  clang -shared -o $d/m.dylib $d/kajo_native.o
}
field() { print -- "$1" | tr ' ' '\n' | sed -n "s/^$2=//p" | head -1 }
# The native tier's core, part 2: units <dir> <inputs...>: lower into three
# units, every return counting the ones that cross units, and link
# <dir>/u0.dylib to u2.dylib; `unitargs` the --native arguments in order.
# Part 3: `unitopts` adds kajo aot options (--generations, --unit-class);
# every object made is linked, in its index order.
unitopts=()
units() {
  local d=$1; shift
  $kajo aot $aotflags --units 3 --count-unit-returns $unitopts "$@" -o $d > $d.gen.txt || return 1
  unitargs=()
  local i=0 o
  while true; do
    o=$d/kajo_native.$i.o; (( i == 0 )) && o=$d/kajo_native.o
    [[ -f $o ]] || break
    clang -shared -o $d/u$i.dylib $o || return 1
    unitargs+=(--native $d/u$i.dylib)
    i=$(( i + 1 ))
  done
}
# Part 3: text_bytes <dir> <unit list>: the __text bytes of those units'
# objects (what retiring them would free, once code memory is freed).
text_bytes() {
  local d=$1 list=$2 sum=0 u o
  [[ $list == - || -z $list ]] && { print 0; return }
  for u in ${(s:,:)list}; do
    o=$d/kajo_native.$u.o; (( u == 0 )) && o=$d/kajo_native.o
    sum=$(( sum + $(size -m $o 2>/dev/null | awk '/Section __text/ { s += $NF } END { print s + 0 }') ))
  done
  print $sum
}
# late_check <name> <want> <run args...>: bound at start and bound late at 1
# and 8 workers; the checksum (the published one at 1 worker, the run bound at
# start's at 8, as golden compares 8 workers), the sends equal, every request
# published, no publication took a stop, the native verifier silent. The
# returns that crossed units are summed over the kernels in `crossings` (a
# kernel whose methods return within one unit has none).
crossings=0
late_check() {
  local name=$1 want=$2; shift 2
  local ok=1 msg= line=
  for w in 1 8; do
    local a=$($kajo run "$@" --workers $w $unitargs)
    local b=$($kajo run "$@" --workers $w $unitargs --bind-late)
    local w1=$want
    (( w == 8 )) && w1=$(field $a checksum)
    if [[ -z $w1 || $(field $a checksum) != $w1 || $(field $b checksum) != $w1 || $(field $a sends) != $(field $b sends) ]]; then
      ok=0 msg="$msg at $w workers checksum $(field $b checksum) against $(field $a checksum), sends $(field $b sends) against $(field $a sends);"
    fi
    if [[ $(field $b nativeGroupsPublished) != $(field $b nativeRequests) || $(field $b nativeRequests) == 0 \
          || $(field $b nativePublicationStops) != 0 || $(field $b nativeVerifierFailures) != 0 ]]; then
      ok=0 msg="$msg at $w workers published $(field $b nativeGroupsPublished) of $(field $b nativeRequests), stops $(field $b nativePublicationStops), verifier $(field $b nativeVerifierFailures);"
    fi
    crossings=$(( crossings + $(field $a nativeCrossUnitReturns) + $(field $b nativeCrossUnitReturns) ))
    line="$line ${w}w: late ms $(field $b ms) published $(field $b nativeGroupsPublished) while running $(field $b nativePublishedWhileRunning) crossings $(field $b nativeCrossUnitReturns)"
  done
  if (( ok )); then printf '%-10s ok   %s  sends as bound at start;%s\n' $name $want "$line"
  else printf '%-10s FAIL%s\n' $name "$msg"; fail=1; fi
}
fixture=${KAJO_NATIVE_SENDS:-$PWD/scripts/native-sends.txt}
# fixture_check <config> <kernel> <native sends>: fx=1 and fxline empty when
# the fixture's line agrees; fx=0 and fxline the failure otherwise.
fixture_check() {
  local want=$(awk -v c=$1 -v k=$2 '$1 == c && $2 == k { print $3 }' $fixture 2>/dev/null)
  fx=1 fxline=
  if [[ -z $want ]]; then fx=0 fxline="FAIL the fixture: no line for $1 $2 in $fixture"
  elif [[ $want != $3 ]]; then fx=0 fxline="FAIL the fixture: native sends $3, the fixture's $1 $2 has $want"; fi
}
# Every method bound: in the full configuration all of them; in the
# product's, every generated one (and the methods of equal content, which
# share its group), the rest being the subset's complement (excluded= of
# the generation, named in excluded.txt): never more unbound than that.
# boundok <run line> <generation output>
boundok() {
  local b=$(field "$1" nativeBound) n=$(field "$1" nativeMethods) g=$(field "$1" nativeGenerated) x=$(field "$(cat $2)" excluded)
  if (( every )); then [[ -n $b && $b == $n ]]; else [[ -n $b && $b -ge $g && $(( n - b )) -le ${x:-0} ]]; fi
}

# Part 3 (docs/modules/cranelift-release-part-3.md): `cc` prints each configuration's text bytes for the kernel
# image and for the Sample app's release image (kajo new into the
# temporary directory, a stand-in checkout naming this tree's kernel).
# Since the size part (docs/modules/cranelift-release-size.md) `cc` fails
# when `lowered-subset`'s text passes a ceiling written below (the measured
# text and 2 percent) on either image; KAJO_SIZE_CEILING_KERNEL and
# KAJO_SIZE_CEILING_SAMPLE set another for a run by hand. `lowered-subset`
# has the cold functions' send helper on, `lowered` and `lowered-plain`
# off (`--full`).
text() { size -m $1 2>/dev/null | sed -n 's/.*Section (__TEXT, __text): \([0-9]*\).*/\1/p' }
sample_image() {
  [[ -f $tmp/../sample.img ]] && return 0
  local w=$tmp/../sample; rm -rf $w; mkdir -p $w/ck/Prebuilt/bin
  touch $w/ck/Prebuilt/Package.swift; ln -s $kajo $w/ck/Prebuilt/bin/kajo; ln -s $PWD/kernel $w/ck/kernel
  (cd $w && $kajo new Sample --bundle-id dev.katajamaki.kajo.sample --kajo $w/ck > new.log 2>&1) \
    && $kajo build-image -o $tmp/../sample.img --release kernel $w/Sample/src > /dev/null
}
# Part 2c: jit_run <name> <want> <run args...>: interpreted and under
# --jit all at 1 and 8 workers (the checksum the published one at 1 worker,
# the interpreted run's at 8); `jitwhile` sums the groups published while
# workers ran.
jitwhile=0
jit_run() {
  local name=$1 want=$2; shift 2
  local ok=1 msg= line=
  for w in 1 8; do
    local a=$($kajo run "$@" --workers $w)
    local b=$($kajo run "$@" --workers $w --jit all 2>&1)
    local w1=$want
    (( w == 8 )) && w1=$(field $a checksum)
    if [[ -z $w1 || $(field $a checksum) != $w1 || $(field $b checksum) != $w1 || $(field $a sends) != $(field $b sends) ]]; then
      ok=0 msg="$msg at $w workers checksum $(field $b checksum) against $(field $a checksum), sends $(field $b sends) against $(field $a sends);"
    fi
    if [[ $(field $b nativeGroupsPublished) == 0 || -z $(field $b nativeGroupsPublished) || $(field $b nativePublicationStops) != 0 \
          || $(field $b nativeVerifierFailures) != 0 || $(field $b jitStopped) != - ]]; then
      ok=0 msg="$msg at $w workers published $(field $b nativeGroupsPublished), stops $(field $b nativePublicationStops), verifier $(field $b nativeVerifierFailures), stopped $(field $b jitStopped);"
    fi
    jitwhile=$(( jitwhile + $(field $b nativePublishedWhileRunning) ))
    line="$line ${w}w: ms $(field $a ms) interpreted, $(field $b ms) jit, published $(field $b nativeGroupsPublished) ($(field $b nativePublishedWhileRunning) while running) in $(field $b jitBatches) batches, native sends $(field $b nativeSends)"
    # Part 3a: --jit hot, right, with native code entered where the kernel
    # sends (the workers asked for what they spent their time in; arith and
    # floats make only each worker's first send, their loops native). Entered,
    # not native sends: a hot loop entered at a poll or a send whose callees
    # are not hot enough to be asked for makes none (ivars, storeheavy,
    # st-ivars in part 3a's first run).
    local c=$($kajo run "$@" --workers $w --jit hot 2>&1)
    if [[ $(field $c checksum) != $w1 || $(field $a sends) != $(field $c sends) || $(field $c nativeVerifierFailures) != 0 \
          || $(field $c jitStopped) != - || ( $(field $a sends) -gt $(( 2 * w )) && $(field $c nativeEntries) == 0 ) ]]; then
      ok=0 msg="$msg at $w workers --jit hot checksum $(field $c checksum), sends $(field $c sends), native entries $(field $c nativeEntries), native sends $(field $c nativeSends), verifier $(field $c nativeVerifierFailures), stopped $(field $c jitStopped);"
    fi
    line="$line, hot $(field $c ms) ms, $(field $c jitTickRequests)+$(field $c jitCallRequests) asked, $(field $c nativeGroupsPublished) published, native entries $(field $c nativeEntries), native sends $(field $c nativeSends), entered at a send $(field $c jitEntered)"
  done
  if (( ok )); then printf '%-10s ok   %s  sends as interpreted;%s\n' $name $want "$line"
  else printf '%-10s FAIL%s\n' $name "$msg"; fail=1; fi
}
jit_golden() {
  for pair in arith:372800000 fib:24682992 sends:1066666666666668 alloc:41950911 ivars:36383626 walk:9016009025388544 storeheavy:512000 closures:210210000 floats:7499750000; do
    name=${pair%%:*} want=${pair#*:}
    jit_run $name $want $k/prelude.kasm $k/lib.kasm $k/$name.kasm
  done
  for pair in sends:1066666666666668 ivars:36383626 closures:210210000; do
    name=${pair%%:*} want=${pair#*:}
    $kajo build-image -o $tmp/$name.img kernel Tests/KajoVMTests/Fixtures/smalltalk/$name >/dev/null || { print "st-$name FAIL build"; fail=1; continue; }
    jit_run st-$name $want $tmp/$name.img
  done
  if (( jitwhile > 0 )); then print "jit ok: $jitwhile groups published while workers ran over the twelve kernels"
  else print "jit FAIL: no group was published while workers ran"; fail=1; fi
}
jit_kernel_test() {
  $kajo build-image -o $tmp/kernel.img >/dev/null || exit 2
  $kajo build-image -o $tmp/dev.img --with tools >/dev/null || exit 2
  for img in kernel dev; do
    for m in all product hot; do
      $kajo test $tmp/$img.img --jit $m > $tmp/$img-$m.ndjson 2> $tmp/$img-$m.err; rc=$?
      grep -E '^kajo test: [0-9]' $tmp/$img-$m.err
      ev=$(grep '^native:' $tmp/$img-$m.err)
      vf=$(print -r -- "$ev" | sed -n 's/.*"nativeVerifierFailures":"\([0-9]*\)".*/\1/p')
      pub=$(print -r -- "$ev" | sed -n 's/.*"nativeGroupsPublished":"\([0-9]*\)".*/\1/p')
      st=$(print -r -- "$ev" | sed -n 's/.*"jitStopped":"\([^"]*\)".*/\1/p')
      bt=$(print -r -- "$ev" | sed -n 's/.*"jitBatches":"\([0-9]*\)".*/\1/p')
      ret=$(print -r -- "$ev" | sed -n 's/.*"nativeUnitsRetired":"\([0-9]*\)".*/\1/p')
      if (( rc == 0 )) && [[ $vf == 0 && -n $pub && $pub -gt 0 && $st == - ]]; then
        print "$img $m ok: every test passed under --jit $m, $pub groups published in $bt batches, units retired $ret, the native verifier silent"
      else print "$img $m FAIL: rc $rc, published $pub, verifier $vf, stopped $st"; fail=1; fi
    done
  done
}
for config in ${=NATIVE_CONFIGS:-lowered-subset lowered lowered-plain}; do
case $config in
lowered-subset) aotflags=() every=0 memory=0 jit=0 ;;
lowered) aotflags=(--full) every=1 memory=0 jit=0 ;;
lowered-plain) aotflags=(--full --no-float-path --no-hot-special --no-fuse-compare --no-split-store-check) every=1 memory=0 jit=0 ;;
memory) aotflags=() every=1 memory=1 jit=0 ;;
jit) aotflags=() every=0 memory=0 jit=1 ;;
*) print "native-check: NATIVE_CONFIGS takes lowered-subset, lowered, lowered-plain, memory and jit"; exit 2 ;;
esac
fxconfig=$config
if (( jit )); then
  print "configuration jit: kajo run|test --jit, compiled into memory by the compile thread while the program runs"
  tmp=$tmp0/c; rm -rf $tmp; mkdir -p $tmp
  case $what in
  golden) jit_golden ;;
  kernel-test) jit_kernel_test ;;
  *) print "configuration jit: nothing in $what" ;;
  esac
  continue
fi
if [[ $config == memory ]]; then
  fxconfig=lowered
  print "configuration memory: kajo run|test --compile all, every method compiled into memory before the start, read against the fixture's lowered lines"
  if [[ $what == late || $what == cc ]]; then print "configuration memory: nothing in $what"; continue; fi
else
  print "configuration $config: kajo aot ${aotflags[*]:-(defaults)}, the linker only"
fi
tmp=$tmp0/c; rm -rf $tmp; mkdir -p $tmp
case $what in
golden)
  for pair in arith:372800000 fib:24682992 sends:1066666666666668 alloc:41950911 ivars:36383626 walk:9016009025388544 storeheavy:512000 closures:210210000 floats:7499750000; do
    name=${pair%%:*} want=${pair#*:}
    module $tmp/$name $k/prelude.kasm $k/lib.kasm $k/$name.kasm || { print "$name FAIL generate or compile"; fail=1; continue; }
    a=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 1)
    b=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 1 $nativearg)
    oracle=1 note=
    if [[ $config == lowered || $config == memory ]]; then
      a8=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 8)
      b8=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 8 $nativearg)
      [[ -n $(field $a8 checksum) && $(field $a8 checksum) == $(field $b8 checksum) && $(field $a8 sends) == $(field $b8 sends) ]] || oracle=0
      note="  8 workers as interpreted"
      (( memory )) && note="$note  compiled $(field $b compileMethods) methods in $(field $b compileLowerMs) ms, $(field $b compileCodeBytes) code bytes"
    fi
    fixture_check $fxconfig $name "$(field $b nativeSends)"
    if [[ $(field $b checksum) == $want && $(field $a sends) == $(field $b sends) && $(field $b nativeSends) != 0 && $oracle == 1 && $fx == 1 ]] && boundok "$b" $tmp/$name.gen.txt; then
      printf '%-10s ok   %s  sends %s  interpreter %8s ms  native %8s ms  native sends %s as the fixture%s\n' $name $want $(field $b sends) $(field $a ms) $(field $b ms) $(field $b nativeSends) "$note"
    elif [[ $fx == 0 ]]; then
      printf '%-10s %s\n' $name "$fxline"; fail=1
    elif [[ $oracle == 0 ]]; then
      printf '%-10s FAIL at 8 workers: checksum %s against %s, sends %s against %s\n' $name "$(field ${b8:-x} checksum)" "$(field ${a8:-x} checksum)" "$(field ${b8:-x} sends)" "$(field ${a8:-x} sends)"; fail=1
    else
      printf '%-10s FAIL checksum %s want %s, sends %s against %s, bound %s of %s\n' $name "$(field $b checksum)" $want "$(field $b sends)" "$(field $a sends)" "$(field $b nativeBound)" "$(field $b nativeMethods)"; fail=1
    fi
  done
  for pair in sends:1066666666666668 ivars:36383626 closures:210210000; do
    name=${pair%%:*} want=${pair#*:}
    $kajo build-image -o $tmp/$name.img kernel Tests/KajoVMTests/Fixtures/smalltalk/$name >/dev/null || { print "st-$name FAIL build"; fail=1; continue; }
    module $tmp/st-$name $tmp/$name.img || { print "st-$name FAIL generate or compile"; fail=1; continue; }
    a=$($kajo run $tmp/$name.img --workers 1)
    b=$($kajo run $tmp/$name.img --workers 1 $nativearg)
    oracle=1 note=
    if (( memory )); then
      a8=$($kajo run $tmp/$name.img --workers 8)
      b8=$($kajo run $tmp/$name.img --workers 8 $nativearg)
      [[ -n $(field $a8 checksum) && $(field $a8 checksum) == $(field $b8 checksum) && $(field $a8 sends) == $(field $b8 sends) ]] || oracle=0
      note="  8 workers as interpreted  compiled $(field $b compileMethods) methods in $(field $b compileLowerMs) ms"
    fi
    fixture_check $fxconfig st-$name "$(field $b nativeSends)"
    if [[ $(field $b checksum) == $want && $(field $a sends) == $(field $b sends) && $fx == 1 && $oracle == 1 ]] && boundok "$b" $tmp/st-$name.gen.txt; then
      printf 'st-%-7s ok   %s  sends %s  interpreter %8s ms  native %8s ms  native sends %s as the fixture%s\n' $name $want $(field $b sends) $(field $a ms) $(field $b ms) $(field $b nativeSends) "$note"
    elif [[ $fx == 0 ]]; then
      printf 'st-%-7s %s\n' $name "$fxline"; fail=1
    else
      printf 'st-%-7s FAIL checksum %s want %s, sends %s against %s\n' $name "$(field $b checksum)" $want "$(field $b sends)" "$(field $a sends)"; fail=1
    fi
  done ;;
kernel-test)
  $kajo build-image -o $tmp/kernel.img >/dev/null || exit 2
  $kajo build-image -o $tmp/dev.img --with tools >/dev/null || exit 2
  for img in kernel dev; do
    module $tmp/$img $tmp/$img.img || { print "$img FAIL generate or compile"; fail=1; continue; }
    $kajo test $tmp/$img.img $nativearg > $tmp/$img.ndjson 2> $tmp/$img.err; rc=$?
    grep -E '^kajo test:|^native:' $tmp/$img.err
    n=$(sed -n 's/.*"nativeMethods":"\([0-9]*\)".*/\1/p' $tmp/$img.err); bound=$(sed -n 's/.*"nativeBound":"\([0-9]*\)".*/\1/p' $tmp/$img.err)
    declined=$(sed -n 's/.*"nativeDeclined":"\([0-9]*\)".*/\1/p' $tmp/$img.err)
    gen=$(sed -n 's/.*"nativeGenerated":"\([0-9]*\)".*/\1/p' $tmp/$img.err); x=$(field "$(cat $tmp/$img.gen.txt)" excluded)
    if (( every )); then okb=$(( n == bound )); else okb=$(( bound >= gen && n - bound <= ${x:-0} )); fi
    if (( rc == 0 && okb )) && [[ -n $n && $declined == 0 ]]; then
      print "$img ok: every test passed, $bound of $n methods bound ($gen generated, ${x:-0} left to the interpreter by the subset), $declined declined"
    else print "$img FAIL: rc $rc, bound $bound of $n, generated $gen, excluded ${x:-0}, declined $declined"; fail=1; fi
  done ;;
late)
  for pair in arith:372800000 fib:24682992 sends:1066666666666668 alloc:41950911 ivars:36383626 walk:9016009025388544 storeheavy:512000 closures:210210000 floats:7499750000; do
    name=${pair%%:*} want=${pair#*:}
    units $tmp/$name $k/prelude.kasm $k/lib.kasm $k/$name.kasm || { print "$name FAIL generate or link"; fail=1; continue; }
    late_check $name $want $k/prelude.kasm $k/lib.kasm $k/$name.kasm
  done
  for pair in sends:1066666666666668 ivars:36383626 closures:210210000; do
    name=${pair%%:*} want=${pair#*:}
    $kajo build-image -o $tmp/$name.img kernel Tests/KajoVMTests/Fixtures/smalltalk/$name >/dev/null || { print "st-$name FAIL build"; fail=1; continue; }
    units $tmp/st-$name $tmp/$name.img || { print "st-$name FAIL generate or link"; fail=1; continue; }
    late_check st-$name $want $tmp/$name.img
  done
  if (( crossings > 0 )); then print "crossings ok: $crossings returns crossed units over the twelve kernels"
  else print "crossings FAIL: no return crossed units in any kernel"; fail=1; fi
  # Part 3: st-replace, bound late in units of four generations, against
  # the interpreter, at 1 and 8 workers.
  $kajo build-image -o $tmp/replace.img kernel Tests/KajoVMTests/Fixtures/smalltalk/replace >/dev/null || { print "st-replace FAIL build"; fail=1; }
  unitopts=(--generations 4 --unit-class ReplaceRing)
  if units $tmp/st-replace $tmp/replace.img; then
    for w in 1 8; do
      a=$($kajo run $tmp/replace.img --workers $w)
      b=$($kajo run $tmp/replace.img --workers $w $unitargs --bind-late)
      if [[ -n $(field $a checksum) && $(field $a checksum) == $(field $b checksum) && $(field $b nativeUnitsRetired) -gt 0 \
            && $(field $b nativeRangesReused) -gt 0 && $(field $b nativeVerifierFailures) == 0 && $(field $b nativePublicationStops) == 0 ]]; then
        print "st-replace ok ${w}w: checksum $(field $b checksum) as interpreted, units $(( ${#unitargs} / 2 )), unbound by death $(field $b nativeUnboundDeath), retired $(field $b nativeUnitsRetired) ($(field $b nativeRetiredWhileInNative) with a worker in native code), ranges reused $(field $b nativeRangesReused), requests at run time $(field $b nativeRequestsAtRunTime), epoch waits $(field $b nativeCodeEpochWaits) (longest $(field $b nativeCodeEpochWaitMaxMs) ms), leaves at a native poll $(field $b nativeEpochLeaves), ms $(field $b ms) against $(field $a ms) interpreted"
      else
        print "st-replace FAIL ${w}w: checksum $(field $b checksum) against $(field $a checksum), retired $(field $b nativeUnitsRetired), reused $(field $b nativeRangesReused), verifier $(field $b nativeVerifierFailures), stops $(field $b nativePublicationStops)"; fail=1
      fi
    done
  else print "st-replace FAIL generate or link"; fail=1; fi
  unitopts=()
  $kajo build-image -o $tmp/kernel.img >/dev/null || exit 2
  $kajo build-image -o $tmp/dev.img --with tools >/dev/null || exit 2
  for img in kernel dev; do
    units $tmp/u-$img $tmp/$img.img || { print "$img FAIL generate or link"; fail=1; continue; }
    $kajo test $tmp/$img.img $unitargs --bind-late > $tmp/$img.ndjson 2> $tmp/$img.err; rc=$?
    grep -E '^kajo test:' $tmp/$img.err
    nf() { sed -n "s/.*\"$1\":\"\([0-9]*\)\".*/\1/p" $tmp/$img.err }
    nl() { sed -n "s/.*\"$1\":\"\([0-9,-]*\)\".*/\1/p" $tmp/$img.err }
    if (( rc == 0 )) && [[ -n $(nf nativeRequests) && $(nf nativeGroupsPublished) -ge $(nf nativeRequests) && $(nf nativePublicationStops) == 0 && $(nf nativeVerifierFailures) == 0 ]]; then
      print "$img ok: every test passed bound late, $(nf nativeGroupsPublished) published of $(nf nativeRequests) requests at the bind and $(nf nativeRequestsAtRunTime) at run time, $(nf nativePublishedWhileRunning) while running, $(nf nativeCrossUnitReturns) returns crossed units, no publication took a stop; unbound by a forward $(nf nativeUnboundForward), by death $(nf nativeUnboundDeath), units retired $(nf nativeUnitsRetired) ($(nl nativeRetiredUnitList)), their text $(text_bytes $tmp/u-$img $(nl nativeRetiredUnitList)) bytes"
    else print "$img FAIL: rc $rc, published $(nf nativeGroupsPublished) of $(nf nativeRequests), stops $(nf nativePublicationStops), verifier $(nf nativeVerifierFailures)"; fail=1; fi
  done ;;
cc)
  $kajo build-image -o $tmp/kernel.img >/dev/null || exit 2
  # The lowering: an object a target's linker takes, the descriptor exported.
  # Part 3, step 0 (docs/modules/cranelift-release-part-3.md): review F1,
  # the object holds the section an app finds its module by
  # (__DATA_CONST,__kajo_native) and an executable linked with
  # -dead_strip that names nothing of the module keeps the section and
  # the code; review F6, every atomic store of the inline store is a
  # `stlr` followed at once by the `ldar` of the post-store check.
  for target in mac ios; do
    triple=aarch64-apple-darwin cc=(clang); [[ $target == ios ]] && triple=arm64-apple-ios18.0 cc=(xcrun --sdk iphoneos clang -target arm64-apple-ios18.0)
    if $kajo aot $aotflags --store-table --target $triple $tmp/kernel.img -o $tmp/$target > $tmp/$target.gen.txt 2> $tmp/$target.err \
       && $cc -shared -o $tmp/$target/m.dylib $tmp/$target/kajo_native.o 2>> $tmp/$target.err \
       && nm -gU $tmp/$target/m.dylib | grep -q ' _kajo_native_module$' && [[ $(field "$(cat $tmp/$target.gen.txt)" declined) == 0 ]]; then
      print "$target ok: 1 object for $triple, linked, the descriptor exported, $(field "$(cat $tmp/$target.gen.txt)" methods) methods, $(wc -c < $tmp/$target/kajo_native.o | tr -d ' ') object bytes"
    else print "$target FAIL: no linked module for $triple"; head -5 $tmp/$target.err; fail=1; fi
    o=$tmp/$target/kajo_native.o
    sections=$(otool -l $o | grep -c 'sectname __kajo_native')
    print 'int main(void) { return 0; }' > $tmp/$target/main.c
    $cc -O2 -dead_strip -o $tmp/$target/app $tmp/$target/main.c $o 2>> $tmp/$target.err
    kept=$(otool -l $tmp/$target/app 2>/dev/null | grep -c 'sectname __kajo_native')
    text_o=$(size -m $o | sed -n 's/.*Section (__TEXT, __text): \([0-9]*\).*/\1/p'); text_a=$(size -m $tmp/$target/app 2>/dev/null | sed -n 's/.*Section __text: \([0-9]*\).*/\1/p')
    if [[ $sections == 1 && $kept == 1 && -n $text_a ]] && (( text_a * 100 >= text_o * 99 )); then
      print "$target ok: the section __kajo_native in the object and in an executable linked with -dead_strip, text $text_a of the object's $text_o bytes kept"
    else print "$target FAIL: section in the object $sections, in the dead-stripped executable $kept, text ${text_a:-none} of $text_o"; fail=1; fi
    # The ldar comes within six instructions of the stlr in the order they
    # run (an unconditional branch followed; a register move between the
    # two in two places of the kernel image).
    otool -tV $o | awk '{ op[NR] = $2; arg[NR] = $3; at[$1] = NR }
      END { for (i = 1; i <= NR; i++) if (op[i] == "stlr") { stores++; j = i + 1
              for (k = 0; k < 6 && j <= NR; k++) {
                if (op[j] == "ldar") { pairs++; break }
                if (op[j] == "b") { x = sprintf("%16s", substr(arg[j], 3)); gsub(/ /, "0", x); j = at[x]; if (!j) break; continue }
                j++ } }
            print stores + 0, pairs + 0 }' | read stores pairs
    if (( stores > 0 && pairs == stores )); then print "$target ok: $stores atomic stores, each a stlr followed by the ldar of the post-store check"
    else print "$target FAIL: $stores stlr, $pairs followed by an ldar"; fail=1; fi
    # Part 5 (docs/modules/cranelift-release-part-5.md): the store table.
    # Every store instruction of the object has a row naming its purpose or
    # has sp as its base, and every heap store is a stlr
    # (scripts/store-check.awk).
    sc=$(otool -tV $o | awk -f scripts/store-check.awk $o.stores - 2>&1)
    sl=$(print -r -- "$sc" | tail -1)
    if [[ -s $o.stores && $sl == stores=* && $(field "$sl" stores) -gt 0 && $(field "$sl" norow) == 0 && $(field "$sl" plainheap) == 0 && $(field "$sl" heap) == $stores ]] \
       && ! print -r -- "$sc" | grep -q '^FAIL'; then
      print "$target ok: the store table, $sl, every heap store a stlr, none without a row"
    else print "$target FAIL: the store table: $sl"; print -r -- "$sc" | grep '^FAIL' | head -5; fail=1; fi
  done
  if sample_image && $kajo aot $aotflags $tmp/../sample.img -o $tmp/sample > /dev/null 2>&1; then
    tk=$(text $tmp/mac/kajo_native.o) ts=$(text $tmp/sample/kajo_native.o)
    print "size $config: kernel image $tk text bytes, Sample image $ts"
    # The size part (docs/modules/cranelift-release-size.md, open question
    # 2): the lowering's product module may not grow past a ceiling, the
    # text measured on 2026-12-08 (3 460 428 and 3 460 600 bytes) and 2
    # percent. A change that makes it larger moves the ceiling in the
    # same commit and says why. Calling C, part 1 (docs/modules/ffi-call.md):
    # the kernel gained kernel/Foreign and the compilers' binding rule
    # (Compiler>>foreignForm:) and their tests, and the module's text grew
    # to 3 591 608 and 3 591 556 bytes (2.9 percent; check-2/native-cc.txt):
    # the ceilings are those and 2 percent. Calling C, part 2
    # (docs/modules/ffi-buffers.md): the compilers' length rule, the exits'
    # runExit: and terminateUnwinding, ExternalAddress's memory and the new
    # tests' classes took the product module from 1241 to 1270 methods and
    # its text to 3 684 508 and 3 684 124 bytes (2.6 percent; the tier's
    # check/native-cc.txt): the ceilings are those and 2 percent. Calling
    # C, part 4c (docs/modules/ffi-views-errno.md): ByteSpan's methods, the
    # resolver's fourth argument, Foreign errno, ForeignTest's span and
    # errno tests and their bindings took the product module from 1276 to
    # 1296 methods and its text from 3 695 724 and 3 696 152 bytes (the
    # follow-up's tier) to 3 757 612 and 3 757 972 (1.7 percent;
    # ~/kajo-scratch/ffi/part4c/part5/native-cc.txt, the list in aot/):
    # the ceilings are those and 2 percent. Task groups, part 3
    # (docs/modules/task-groups-kernel.md): TaskGroup, Promise and what
    # they are made of, and their 69 tests, took the text from 3 774 140
    # and 3 774 724 bytes (the night of 2026-12-26) to 4 145 032 and
    # 4 145 248 (9.8 percent, 3.2 of them without the tests;
    # ~/kajo-scratch/task-groups/part3/native-cc.txt): the ceilings are
    # those and 2 percent. What a remote call needed of task groups
    # (the same doc's last section): whenOver:, promiseOf:, the wait's
    # count and 15 tests took the text from 4 160 456 and 4 160 688 to
    # 4 336 664 and 4 336 228 (4.2 percent;
    # ~/kajo-scratch/remote-messages/part2/check-cc/native-cc.txt): the
    # ceilings are those and 2 percent.
    # Structures for calling C (docs/modules/ffi-structures.md): CStruct,
    # the layouts and their tests took the text to 4 424 580 and 4 424 584
    # (2.0 percent; ~/kajo-scratch/ffi/structures-build/check-cc/native-cc.txt):
    # the ceilings are those and 2 percent.
    # Eventual sends (docs/modules/remote-calls-kernel.md, decision 168):
    # the classes of kernel/Remote, what Promise and TaskGroup gained, and
    # 103 tests with their probes took the text from 4 491 184 (the
    # arrow's module) to 5 026 368 and 5 026 288 (11.9 percent; before
    # the review's four rounds it was 4 909 748, 9.3 percent, 5.7 of
    # them without the tests;
    # ~/kajo-scratch/remote-calls-kernel/verify/cc1/native-cc.txt): the
    # ceilings are those and 2 percent.
    if [[ $config == lowered-subset ]]; then
      ck=${KAJO_SIZE_CEILING_KERNEL:-5126895} cs=${KAJO_SIZE_CEILING_SAMPLE:-5126813}
      if (( tk <= ck && ts <= cs )); then print "size $config ok: under the ceilings $ck and $cs"
      else print "size $config FAIL: $tk of the kernel image's ceiling $ck, $ts of the Sample image's $cs"; fail=1; fi
    fi
  else print "size $config: FAIL no Sample image or module"; fail=1; fi
  ;;
*) print "native-check: golden, kernel-test, late or cc"; exit 2 ;;
esac
done
exit $fail
