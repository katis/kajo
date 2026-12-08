#!/bin/zsh
# AOT 1's gates (docs/modules/aot.md, Gates), each run in the repository
# root with the release kajo and the clang first on PATH (Xcode's for iOS):
#
#   scripts/native-check.sh golden       the golden kernels under the native
#                                        engine: the published checksums, and
#                                        send counts equal to the interpreter's
#   scripts/native-check.sh kernel-test  the kernel tests with the kernel image
#                                        bound, every method bound, none
#                                        declined; the tools' tests with the
#                                        development image bound
#   scripts/native-check.sh cc           the kernel image's generated C at -O2
#                                        for macOS arm64 and iOS arm64 with
#                                        -Wall -Wextra -Werror
#
# Since AOT 2 (docs/modules/aot-product.md) each mode runs twice: in the
# product's configuration (`kajo aot`'s defaults, C at the product's flag)
# and in AOT 1's full one (`kajo aot --full`, -O2). NATIVE_CONFIGS=product
# or NATIVE_CONFIGS=full runs one.
#
# Since the Release module's part 2 (docs/modules/cranelift-release.md) each
# mode also runs for the second producer, the lowering (`kajo aot --producer
# cranelift`, lower/, built here by scripts/lower-build.sh): `lowered` with
# every method and `lowered-subset` with the product's subset. Its object is
# linked by the compiler driver; no C is compiled. `golden` holds the oracle
# the C producer is until part 5: for every kernel the lowering's module
# makes the native sends the C producer's makes in the same configuration,
# and at 8 workers its checksum and send count are the interpreter's. `cc`
# for the lowering is an object for macOS arm64 and one for iOS arm64 that
# the linker takes, exporting the descriptor, with Cranelift's verifier on
# (the lowering's default).
#
# Since the Release module's part 5 (docs/modules/cranelift-release-part-5.md)
# `golden` also compares each kernel's native sends at 1 worker with the
# fixture scripts/native-sends.txt (a line per configuration and kernel,
# the counts both producers agreed on at 2f8d8dc); a kernel with no line
# fails. KAJO_NATIVE_SENDS names another fixture for a run by hand. A
# change of the lowering that changes a count changes the fixture in the
# same commit and says why.
#
# Work goes to a temporary directory, removed at the end. Exit 1 on any
# failure.
set -uo pipefail
cd "$(dirname "$0")/.."
what=${1:?golden|kernel-test|cc}
swift build -c release --product kajo >/dev/null || exit 2
kajo=$(swift build -c release --product kajo --show-bin-path)/kajo
scripts/lower-build.sh || exit 2
export KAJO_LOWER_LIB=$PWD/.build/lower/release/libkajo_lower.dylib
tmp=$(mktemp -d); tmp0=$tmp
trap 'rm -rf $tmp0' EXIT
k=Tests/KajoVMTests/Fixtures/kernels
fail=0

# The configuration being checked: its generator options and C flag.
PRODUCT_CFLAGS=-O2
aotflags=() cflags=-O2 producer=c every=0
typeset -A nsends
# module <dir> <inputs...>: generate into <dir> and compile <dir>/m.dylib.
module() {
  local d=$1; shift
  $kajo aot $aotflags "$@" -o $d > $d.gen.txt || return 1
  if [[ $producer == cranelift ]]; then clang -shared -o $d/m.dylib $d/kajo_native.o; return; fi
  (cd $d && ls kajo_native_*.c | xargs -P 8 -I{} clang $cflags -fPIC -c {} -o {}.o && clang -shared -o m.dylib *.o) || return 1
}
field() { print -- "$1" | tr ' ' '\n' | sed -n "s/^$2=//p" | head -1 }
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

# Part 3 (docs/modules/cranelift-release-part-3.md): `lowered-plain` is the
# lowering with every method and none of step 2's code shapes (the float
# path, the hot function after a special send, the fused comparison, the
# split post-store check), its native sends the full configuration's like
# the others; `cc` prints each configuration's text bytes for the kernel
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
for config in ${=NATIVE_CONFIGS:-product full lowered-subset lowered lowered-plain}; do
case $config in
product) aotflags=(--producer c) cflags=$PRODUCT_CFLAGS producer=c every=0 against= ;;
full) aotflags=(--producer c --full) cflags=-O2 producer=c every=1 against= ;;
lowered-subset) aotflags=(--producer cranelift) cflags=- producer=cranelift every=0 against=product ;;
lowered) aotflags=(--producer cranelift --full) cflags=- producer=cranelift every=1 against=full ;;
lowered-plain) aotflags=(--producer cranelift --full --no-float-path --no-hot-special --no-fuse-compare --no-split-store-check) cflags=- producer=cranelift every=1 against=full ;;
*) print "native-check: NATIVE_CONFIGS takes product, full, lowered-subset, lowered and lowered-plain"; exit 2 ;;
esac
if [[ $producer == cranelift ]]; then print "configuration $config: kajo aot ${aotflags[*]}, the linker only"
else print "configuration $config: kajo aot ${aotflags[*]:-(defaults)}, clang $cflags"; fi
tmp=$tmp0/c; rm -rf $tmp; mkdir -p $tmp
case $what in
golden)
  for pair in arith:372800000 fib:24682992 sends:1066666666666668 alloc:41950911 ivars:36383626 walk:9016009025388544 storeheavy:512000 closures:210210000 floats:7499750000; do
    name=${pair%%:*} want=${pair#*:}
    module $tmp/$name $k/prelude.kasm $k/lib.kasm $k/$name.kasm || { print "$name FAIL generate or compile"; fail=1; continue; }
    a=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 1)
    b=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 1 --native $tmp/$name/m.dylib)
    nsends[${config}/${name}]=$(field $b nativeSends)
    oracle=1 note=
    if [[ -n $against && -n ${nsends[${against}/${name}]:-} ]]; then
      [[ ${nsends[${against}/${name}]} == ${nsends[${config}/${name}]} ]] || oracle=0
      note="  native sends as $against's"
    fi
    if [[ $config == lowered ]]; then
      a8=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 8)
      b8=$($kajo run $k/prelude.kasm $k/lib.kasm $k/$name.kasm --workers 8 --native $tmp/$name/m.dylib)
      [[ -n $(field $a8 checksum) && $(field $a8 checksum) == $(field $b8 checksum) && $(field $a8 sends) == $(field $b8 sends) ]] || oracle=0
      note="$note  8 workers as interpreted"
    fi
    fixture_check $config $name "$(field $b nativeSends)"
    if [[ $(field $b checksum) == $want && $(field $a sends) == $(field $b sends) && $(field $b nativeSends) != 0 && $oracle == 1 && $fx == 1 ]] && boundok "$b" $tmp/$name.gen.txt; then
      printf '%-10s ok   %s  sends %s  interpreter %8s ms  native %8s ms  native sends %s as the fixture%s\n' $name $want $(field $b sends) $(field $a ms) $(field $b ms) $(field $b nativeSends) "$note"
    elif [[ $fx == 0 ]]; then
      printf '%-10s %s\n' $name "$fxline"; fail=1
    elif [[ $oracle == 0 ]]; then
      printf '%-10s FAIL the oracle: native sends %s against %s of %s; 8 workers checksum %s against %s\n' $name "${nsends[${config}/${name}]}" "${nsends[${against}/${name}]:-}" "$against" "$(field ${b8:-x} checksum)" "$(field ${a8:-x} checksum)"; fail=1
    else
      printf '%-10s FAIL checksum %s want %s, sends %s against %s, bound %s of %s\n' $name "$(field $b checksum)" $want "$(field $b sends)" "$(field $a sends)" "$(field $b nativeBound)" "$(field $b nativeMethods)"; fail=1
    fi
  done
  for pair in sends:1066666666666668 ivars:36383626 closures:210210000; do
    name=${pair%%:*} want=${pair#*:}
    $kajo build-image -o $tmp/$name.img kernel Tests/KajoVMTests/Fixtures/smalltalk/$name >/dev/null || { print "st-$name FAIL build"; fail=1; continue; }
    module $tmp/st-$name $tmp/$name.img || { print "st-$name FAIL generate or compile"; fail=1; continue; }
    a=$($kajo run $tmp/$name.img --workers 1)
    b=$($kajo run $tmp/$name.img --workers 1 --native $tmp/st-$name/m.dylib)
    nsends[${config}/st-${name}]=$(field $b nativeSends)
    oracle=1 note=
    if [[ -n $against && -n ${nsends[${against}/st-${name}]:-} ]]; then
      [[ ${nsends[${against}/st-${name}]} == ${nsends[${config}/st-${name}]} ]] || oracle=0
      note="  native sends as $against's"
    fi
    fixture_check $config st-$name "$(field $b nativeSends)"
    if [[ $(field $b checksum) == $want && $(field $a sends) == $(field $b sends) && $oracle == 1 && $fx == 1 ]] && boundok "$b" $tmp/st-$name.gen.txt; then
      printf 'st-%-7s ok   %s  sends %s  interpreter %8s ms  native %8s ms  native sends %s as the fixture%s\n' $name $want $(field $b sends) $(field $a ms) $(field $b ms) $(field $b nativeSends) "$note"
    elif [[ $fx == 0 ]]; then
      printf 'st-%-7s %s\n' $name "$fxline"; fail=1
    elif [[ $oracle == 0 ]]; then
      printf 'st-%-7s FAIL the oracle: native sends %s against %s of %s\n' $name "${nsends[${config}/st-${name}]}" "${nsends[${against}/st-${name}]:-}" "$against"; fail=1
    else
      printf 'st-%-7s FAIL checksum %s want %s, sends %s against %s\n' $name "$(field $b checksum)" $want "$(field $b sends)" "$(field $a sends)"; fail=1
    fi
  done ;;
kernel-test)
  $kajo build-image -o $tmp/kernel.img >/dev/null || exit 2
  $kajo build-image -o $tmp/dev.img --with tools >/dev/null || exit 2
  for img in kernel dev; do
    module $tmp/$img $tmp/$img.img || { print "$img FAIL generate or compile"; fail=1; continue; }
    $kajo test $tmp/$img.img --native $tmp/$img/m.dylib > $tmp/$img.ndjson 2> $tmp/$img.err; rc=$?
    grep -E '^kajo test:|^native:' $tmp/$img.err
    n=$(sed -n 's/.*"nativeMethods":"\([0-9]*\)".*/\1/p' $tmp/$img.err); bound=$(sed -n 's/.*"nativeBound":"\([0-9]*\)".*/\1/p' $tmp/$img.err)
    declined=$(sed -n 's/.*"nativeDeclined":"\([0-9]*\)".*/\1/p' $tmp/$img.err)
    gen=$(sed -n 's/.*"nativeGenerated":"\([0-9]*\)".*/\1/p' $tmp/$img.err); x=$(field "$(cat $tmp/$img.gen.txt)" excluded)
    if (( every )); then okb=$(( n == bound )); else okb=$(( bound >= gen && n - bound <= ${x:-0} )); fi
    if (( rc == 0 && okb )) && [[ -n $n && $declined == 0 ]]; then
      print "$img ok: every test passed, $bound of $n methods bound ($gen generated, ${x:-0} left to the interpreter by the subset), $declined declined"
    else print "$img FAIL: rc $rc, bound $bound of $n, generated $gen, excluded ${x:-0}, declined $declined"; fail=1; fi
  done ;;
cc)
  $kajo build-image -o $tmp/kernel.img >/dev/null || exit 2
  if [[ $producer == cranelift ]]; then
    # The lowering: an object a target's linker takes, the descriptor exported.
    # Part 3, step 0 (docs/modules/cranelift-release-part-3.md): review F1,
    # the object holds the section an app finds its module by
    # (__DATA_CONST,__kajo_native) and an executable linked with
    # -dead_strip that names nothing of the module keeps the section and
    # the code; review F6, every atomic store of the inline store is a
    # `stlr` followed at once by the `ldar` of the post-store check.
    for target in mac ios; do
      triple=aarch64-apple-darwin cc=(clang); [[ $target == ios ]] && triple=arm64-apple-ios18.0 cc=(xcrun --sdk iphoneos clang -target arm64-apple-ios18.0)
      if $kajo aot $aotflags --target $triple $tmp/kernel.img -o $tmp/$target > $tmp/$target.gen.txt 2> $tmp/$target.err \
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
    done
    if sample_image && $kajo aot $aotflags $tmp/../sample.img -o $tmp/sample > /dev/null 2>&1; then
      tk=$(text $tmp/mac/kajo_native.o) ts=$(text $tmp/sample/kajo_native.o)
      print "size $config: kernel image $tk text bytes, Sample image $ts"
      # The size part (docs/modules/cranelift-release-size.md, open question
      # 2): the lowering's product module may not grow past a ceiling, the
      # text measured on 2026-12-08 (3 460 428 and 3 460 600 bytes) and 2
      # percent. A change that makes it larger moves the ceiling in the
      # same commit and says why.
      if [[ $config == lowered-subset ]]; then
        ck=${KAJO_SIZE_CEILING_KERNEL:-3529637} cs=${KAJO_SIZE_CEILING_SAMPLE:-3529812}
        if (( tk <= ck && ts <= cs )); then print "size $config ok: under the ceilings $ck and $cs"
        else print "size $config FAIL: $tk of the kernel image's ceiling $ck, $ts of the Sample image's $cs"; fail=1; fi
      fi
    else print "size $config: FAIL no Sample image or module"; fail=1; fi
    continue
  fi
  $kajo aot $aotflags $tmp/kernel.img -o $tmp/c || exit 2
  for target in mac ios; do
    cc=(clang); [[ $target == ios ]] && cc=(xcrun --sdk iphoneos clang -target arm64-apple-ios18.0)
    (cd $tmp/c && ls kajo_native_*.c | xargs -P 8 -I{} $cc $cflags -Wall -Wextra -Werror -c {} -o {}.$target.o 2>> ../$target.warnings) || true
    w=$(grep -c 'warning:\|error:' $tmp/$target.warnings 2>/dev/null)
    objs=$(ls $tmp/c/*.$target.o 2>/dev/null | wc -l | tr -d ' '); files=$(ls $tmp/c/kajo_native_*.c | wc -l | tr -d ' ')
    if [[ ${w:-0} == 0 && $objs == $files ]]; then print "$target ok: $files files, 0 warnings, $(cat $tmp/c/*.$target.o | wc -c | tr -d ' ') object bytes, $(t=0; for f in $tmp/c/*.$target.o; do t=$(( t + $(text $f) )); done; print $t) text bytes"
    else print "$target FAIL: $objs of $files compiled, ${w:-0} warnings or errors"; head -20 $tmp/$target.warnings; fail=1; fi
  done
  if sample_image && $kajo aot $aotflags $tmp/../sample.img -o $tmp/sample > /dev/null 2>&1 \
     && (cd $tmp/sample && ls kajo_native_*.c | xargs -P 8 -I{} clang $cflags -fPIC -c {} -o {}.o); then
    t=0; for f in $tmp/sample/*.o; do t=$(( t + $(text $f) )); done
    print "size $config: kernel image $(t=0; for f in $tmp/c/*.mac.o; do t=$(( t + $(text $f) )); done; print $t) text bytes, Sample image $t"
  else print "size $config: FAIL no Sample image or module"; fail=1; fi ;;
*) print "native-check: golden, kernel-test or cc"; exit 2 ;;
esac
done
exit $fail
