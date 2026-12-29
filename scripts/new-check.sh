#!/bin/zsh
# Module 11a's gate for the generated app project (`just new-check`): `kajo
# new` writes the Sample app into a scratch directory with this working
# tree's checkout as its Kajo (since module 11b: `scripts/dist.sh checkout`
# exports the tree and builds its Prebuilt/, the frameworks and kajo a
# project links and runs; KAJO_CHECKOUT names an existing checkout instead,
# such as the one the Kajo app copied from the dmg, and KAJO_NEW the kajo
# that runs `kajo new`), xcodegen makes the project, and xcodebuild builds both
# targets in both configurations from clean (the iOS target for a generic
# device without signing, as `just apps` does; its Release configuration
# once more for a generic iOS Simulator; since 30c2298 no iOS Debug row is
# built). Each build reads the exit
# status and the error count first, then the compiler warnings (0 or fail).
# Then the built products: a Release binary links no development protocol,
# no compiler and no shell modes (symbols and strings), its Info.plist names
# neither the Bonjour service nor the local network, and its image is a
# release image that refuses to serve and holds no class of the type
# checker and no signature's text (Types 2); a Debug product has all of
# them; both
# link the prebuilt VM (no KajoVM is compiled for the app, and the Debug
# product holds the prebuilt framework's symbols). The
# image build phase is timed first and incremental (nothing changed, then
# one source touched). The scratch project and its DerivedData are removed.
# Since the native-by-default follow-up the plain Release builds carry the
# image's native module (the project's default) and each Release product is
# built again with KAJO_NATIVE=NO, the module's negative control. Since the
# Release module's part 4 the module is the lowering's: each Release binary
# names its platform (vtool), the phase writes no C and the script names no
# clang, the checkout's kajo exports the lowering's two entries, and a copy
# of the checkout (as the Kajo app copies it) still lowers. Since the Mac
# apps under the hot JIT, part B (docs/modules/mac-apps-jit-part-b.md), the
# Mac Debug product is one executable (no debug dylib) that holds the
# compiler (KajoAOT and KajoAppJit symbols and the lowering's eight
# entries) and is launched with no kajo-jit=: a loop evaluated over the
# protocol is lowered and entered, with no fallback (the app's default since
# part B's rule read YES); every Release row and
# the iOS Debug rows (a device and a generic simulator, built again) hold
# none of it.
# Calling C, part 5, part 2 (docs/modules/ffi-apps.md): the Sample's Mac
# Debug build (KAJO_FOREIGN is NO as written) is launched and asked over the
# protocol to call C, and says why it does not; a second project, over a
# checkout and in a directory whose paths have a space, with KAJO_FOREIGN
# set to YES as a developer sets it, calls getpid and zlib's crc32 in its
# Mac Debug build; its Mac Release build calls the same from the app's own
# classes, through the table its build made, and not what a test class
# binds; a function that does not exist fails that build by name; and
# (part 4) its iOS builds, for a device and the simulator, hold the same.
# No product of the first project holds any of it.
#
#   scripts/new-check.sh [outdir]      (DD overrides the DerivedData root)
#   KAJO_CHECKOUT=<dir> scripts/new-check.sh [outdir]
#   APP_PROJECT=<dir> KAJO_CHECKOUT=<dir> scripts/new-check.sh [outdir]   (a project made elsewhere, checked as is)
set -uo pipefail
root=${0:A:h:h}
out=${1:-${TMPDIR:-/tmp}/kajo-new-check}
DD=${DD:-${TMPDIR:-/tmp}/kajo-new-check-dd}
mkdir -p $out
work=$(mktemp -d)
trap 'rm -rf $work $DD' EXIT
fail=0
if [[ -n ${KAJO_CHECKOUT:-} ]]; then
  ck=$KAJO_CHECKOUT
  print "new-check: the checkout $ck"
else
  ck=$work/kajo-checkout
  t0=$(date +%s)
  $root/scripts/dist.sh checkout $ck > $out/checkout.log 2>&1 || { tail -20 $out/checkout.log $ck.work/dist.log; print "new-check: the checkout did not build"; exit 1; }
  print "new-check: the working tree's checkout with its Prebuilt/ in $(( $(date +%s) - t0 )) s"
  cp $ck.work/dist.log $out/checkout-dist.log
  cp $ck/Prebuilt/FLAGS.txt $out/prebuilt-flags.txt
fi
if [[ -n ${KAJO_NEW:-} ]]; then
  kajo=$KAJO_NEW
else
  swift build --package-path $root --product kajo > $out/kajo-build.log 2>&1 || { print "new-check: kajo did not build"; exit 1; }
  kajo=$(swift build --package-path $root --product kajo --show-bin-path)/kajo
fi
if [[ -n ${APP_PROJECT:-} ]]; then
  # A project made elsewhere (the Kajo app's New App): a copy of it, so the
  # original keeps its own build state; its pin is an absolute path.
  [[ -d $APP_PROJECT/Sample.xcodeproj ]] || { print "new-check: no Sample.xcodeproj in $APP_PROJECT"; exit 1; }
  ditto $APP_PROJECT $work/Sample && rm -rf $work/Sample/.build
  print "new-check: the project $APP_PROJECT, pinned to $(sed -n 's/^    path: //p' $work/Sample/project.yml | head -1)"
else
  (cd $work && $kajo new Sample --bundle-id dev.katajamaki.kajo.sample --team BDN6M642M2 --kajo $ck) > $out/new.log 2>&1 \
    || { cat $out/new.log; print "new-check: kajo new failed"; exit 1; }
fi
proj=$work/Sample
xcode=$proj/Sample.xcodeproj
[[ -f $proj/Sample.xcodeproj/project.pbxproj ]] || { cat $out/new.log; print "new-check: no Xcode project (is xcodegen on PATH?)"; exit 1; }

build() {
  local scheme=$1 config=$2 tag=$3; shift 3
  local log=$out/build-$tag.log t0=$(date +%s)
  gtimeout 3600 xcodebuild -project $xcode -scheme $scheme -configuration $config -derivedDataPath $DD "$@" build > $log 2>&1
  local rc=$? secs=$(( $(date +%s) - t0 ))
  # Not read is not 0.
  $root/scripts/plain-log.sh $log > $log.plain || { print "$tag: FAILED the log cannot be read ($log)"; fail=1; return 1 }
  local errors=$(grep -cE "(^|: )error:" $log.plain)
  local warnings=$(grep -E "^/.*: warning:" $log.plain | sort -u | wc -l | tr -d ' ')
  print "$tag: exit=$rc errors=$errors warnings=$warnings seconds=$secs"
  grep -E "^/.*: (warning|error):" $log.plain | sort -u | head -20
  [[ $rc == 0 && $errors == 0 && $warnings == 0 ]] || fail=1
}

# The development objects and the shell and compiler modules, by mangled
# module name in the symbol table.
# KajoVM last, the positive control (the review fixes, part 2, item 12):
# every product links the VM, so a count of 0 there means the symbol table
# is gone (a stripped binary) and every 0 before it means nothing.
symbols() { for m in KajoDev KajoAppDevelopment KajoCompiler KajoShellCore KajoAOT KajoAppJit KajoVM; do print -n "$m=$(nm $1 2>/dev/null | grep -c "[0-9]$m") "; done }
strs() {
  for s in _kajo-dev._tcp kajo-pairing-token; do print -n "$s=$(strings -a $1 | grep -c -- $s) "; done
  print -n "DNSServiceRegister=$(nm -u $1 2>/dev/null | grep -c _DNSServiceRegister) "
  # The Release module's part 2 (docs/modules/cranelift-release.md): no app
  # holds anything of the lowering (lower/, a tool's library).
  print -n "lowering=$(strings -a $1 | grep -c -i -e kajo_lower -e cranelift) "
  # Part B: the lowering's exported entries (nine in a Mac Debug app,
  # which links the library whole; it uses eight).
  print -n "lower_entries=$(nm -gU $1 2>/dev/null | grep -c ' _kajo_lower_') "
}
plistkeys() { plutil -p $1 | grep -cE "NSBonjourServices|NSLocalNetworkUsageDescription" }
# Calling C, part 1 (docs/modules/ffi-call.md): no product holds libffi's
# or KajoForeign's symbols, but (part 5) the builds of a
# project whose KAJO_FOREIGN is YES; `table` counts the section of the
# functions a Release app calls, which is its Release build's alone.
foreign() { print -n "ffi=$(nm $1 2>/dev/null | grep -c -E ' _(ffi_call|ffi_prep_cif|kajo_ffi_[a-z]+)$') KajoForeign=$(nm $1 2>/dev/null | grep -c '[0-9]KajoForeign') " }
table() { otool -l $1 2>/dev/null | grep -c "sectname __kajo_ffi" }
# Types 2 (docs/modules/types-2.md): the type checker's classes and the
# kernel's signatures without a method (the type table's text) in an
# image's bytes: none in a Release image, both in a Debug one.
types() {
  print -n "checker_classes=$(LC_ALL=C grep -c -a -E 'TypeChecker|MethodTypeCheck' $1) "
  print -n "signature_text=$(LC_ALL=C grep -c -a -F 'bitXor: anInteger <Integer> ^<Integer>' $1) "
}
# The loop's place (docs/modules/loop-pin-hot-default.md, step 1): where
# `interpret` starts in the binary and its offset in a 64-byte line, or
# none when the symbol is not kept. Printed, asserted nowhere: nothing pins
# the loop (steps 1 and 2).
loop_of() {
  local a=$(nm $1 2>/dev/null | grep ' _\$s6KajoVM9interpretyy' | awk '{print $1}' | head -1)
  [[ -n $a ]] && print -n "interpret=0x$a mod64=$(( 16#$a % 64 ))" || print -n "interpret=none"
}
refuses() {
  local sock=$work/check-$$.sock
  gtimeout 20 $kajo run $1 --protocol $sock > $work/refuse.out 2>&1
  grep -q "elease image" $work/refuse.out && print 1 || print 0
}

check() {
  local tag=$1 bin=$2 plist=$3 img=$4 want=$5
  local sy=$(symbols $bin) st=$(strs $bin) pk=$(plistkeys $plist) rf=$(refuses $img) ty=$(types $img) fo=$(foreign $bin)
  local bytes=$(stat -f %z $bin) imgbytes=$(stat -f %z $img)
  print "$tag: binary_bytes=$bytes image_bytes=$imgbytes ${sy}${st}${ty}${fo}table=$(table $bin) plist_keys=$pk image_refuses_to_serve=$rf $(loop_of $bin)"
  [[ $(table $bin) == $([[ $want == release-foreign ]] && print 1 || print 0) ]] \
    || { print "$tag: FAILED the table of C functions is a Release build's with KAJO_FOREIGN on, and no other's"; fail=1; }
  if [[ $want == *-foreign ]]; then
    [[ $fo != "ffi=0 "* && $fo != *" KajoForeign=0 " ]] || { print "$tag: FAILED the foreign check (KAJO_FOREIGN is YES and the app lacks libffi or KajoForeign)"; fail=1; }
  else
    [[ $fo == "ffi=0 KajoForeign=0 " ]] || { print "$tag: FAILED the foreign check (an app holds libffi or KajoForeign)"; fail=1; }
  fi
  if [[ $want == release* ]]; then
    [[ $sy == *"KajoDev=0 KajoAppDevelopment=0 KajoCompiler=0 KajoShellCore=0 KajoAOT=0 KajoAppJit=0 "* && $sy != *"KajoVM=0 "* && $st == "_kajo-dev._tcp=0 kajo-pairing-token=0 DNSServiceRegister=0 lowering=0 lower_entries=0 " && $ty == "checker_classes=0 signature_text=0 " && $pk == 0 && $rf == 1 ]] \
      || { print "$tag: FAILED the release checks"; fail=1; }
  else
    [[ $sy != *"KajoDev=0 "* && $sy != *"KajoAppDevelopment=0 "* && $sy == *"KajoCompiler=0 KajoShellCore=0 "* && $st != *"DNSServiceRegister=0 "* && $ty != *"checker_classes=0 "* && $ty != *"signature_text=0 "* && $pk == 2 && $rf == 0 ]] \
      || { print "$tag: FAILED the debug checks"; fail=1; }
    # Part B: the compiler in a Mac Debug product, none in an iOS one.
    if [[ $want == (debug-compiler|debug-foreign) ]]; then
      [[ $sy != *"KajoAOT=0 "* && $sy != *"KajoAppJit=0 "* && $st == *" lower_entries=9 "* && $st != *" lowering=0 "* ]] \
        || { print "$tag: FAILED the compiler checks (the Mac Debug product holds the compiler)"; fail=1; }
    else
      [[ $sy == *"KajoAOT=0 KajoAppJit=0 "* && $st == *" lowering=0 lower_entries=0 "* ]] \
        || { print "$tag: FAILED the compiler checks (an iOS Debug product holds none of it)"; fail=1; }
    fi
  fi
}

rm -rf $DD
build Sample-macOS Debug macos-debug
mac=$DD/Build/Products/Debug/Sample.app/Contents
# Part B: the Mac Debug build is one executable (the project turns the
# debug dylib off there), where the lowering's entries are looked up.
check macos-debug $mac/MacOS/Sample $mac/Info.plist $mac/Resources/kajo/app.img debug-compiler
print "macos-debug: debug_dylib=$([[ -e $mac/MacOS/Sample.debug.dylib ]] && print 1 || print 0) app_bytes=$(du -sk $DD/Build/Products/Debug/Sample.app | cut -f1)KiB"
[[ ! -e $mac/MacOS/Sample.debug.dylib ]] || { print "macos-debug: FAILED a debug dylib was made"; fail=1; }
# Module 11b: the Debug build's VM is the prebuilt Release one: no KajoVM
# (nor any other Kajo module) is compiled for the app, and the Debug
# product holds the prebuilt framework's code (by a symbol only KajoVM has).
compiled=$(grep -cE -- "-module-name (KajoVM|KajoApp|KajoAppDevelopment|KajoDev|KajoAOT|KajoAppJit) " $out/build-macos-debug.log)
vmsyms=$(nm $mac/MacOS/Sample 2>/dev/null | grep -c "6KajoVM")
print "macos-debug: kajo_modules_compiled=$compiled prebuilt_vm_symbols=$vmsyms"
[[ $compiled == 0 && $vmsyms -gt 1000 ]] || { print "macos-debug: FAILED the Debug VM is not the prebuilt one"; fail=1; }
# Part B: the Debug app under its default (the hot JIT, step 4's rule)
# compiles. It is launched with no kajo-jit= and with a
# frames window (it quits at the window's end and its line carries the
# compile thread's counters); a loop is evaluated over the protocol on
# loopback (the token from the Sample's own Application Support file into a
# targets file of mode 0600 in the scratch directory, never printed), so a
# method is lowered and entered; the line must say engine=jit-hot with no
# fallback and jit_lowered and jit_entered above 0.
jitlaunch() {  # <out> <args...>
  local o=$1; shift
  ( gtimeout 90 $mac/MacOS/Sample "$@" > $o 2>&1 & )
  local i=0
  while (( i < 300 )) && ! grep -q '^serving=tcp' $o 2>/dev/null; do sleep 0.2; i=$((i + 1)); done
  local port=$(sed -n 's/^serving=tcp port=\([0-9]*\).*/\1/p' $o | head -1)
  local tokf="$HOME/Library/Application Support/dev.katajamaki.kajo.sample/kajo-pairing-token"
  if [[ -n $port && -s $tokf ]]; then
    (umask 077; printf 'app\ttcp://127.0.0.1:%s\t%s\n' $port "$(cat $tokf)" > $work/targets-jit)
    KAJO_TARGETS=$work/targets-jit gtimeout 60 $kajo eval --target app '| s | s := 0. 1 to: 300000 do: [:i | s := s + i printString byteSize]. s' > $o.eval 2>&1
    rm -f $work/targets-jit
  fi
  i=0
  while (( i < 400 )) && ! grep -q '^mode=app run=frames' $o 2>/dev/null; do sleep 0.2; i=$((i + 1)); done
  pkill -f "^$mac/MacOS/Sample" 2>/dev/null
}
jitlaunch $out/launch-debug-hot.txt kajo-frames=12
fl=$(grep -m1 '^mode=app run=frames' $out/launch-debug-hot.txt)
lowered=$(print -r -- $fl | grep -oE ' jit_lowered=[0-9]+' | cut -d= -f2); entered=$(print -r -- $fl | grep -oE ' jit_entered=[0-9]+' | cut -d= -f2)
print "macos-debug: launch (the default) $(grep -m1 '^mode=app run=engine' $out/launch-debug-hot.txt) eval=$(grep -c '1688895' $out/launch-debug-hot.txt.eval 2>/dev/null) jit_lowered=${lowered:--} jit_entered=${entered:--}"
[[ $fl == *" engine=jit-hot "* && $(grep -c 'fallback=' $out/launch-debug-hot.txt) == 0 && ${lowered:-0} -gt 0 && ${entered:-0} -gt 0 ]] \
  || { print "macos-debug: FAILED the Debug app under its default (the hot JIT) did not compile what it ran"; fail=1; }
# Calling C, part 5, part 2: launch the Mac Debug app $1, define two classes
# of bindings and compile them over its protocol, and print what it answers:
# whether it calls C, the C library's getpid (`pid`, when it is the app's
# own) and crc32 of a library named by its class. Every wait is bounded and
# the app is ended by its path.
callsc() {  # <binary> <out>
  local bin=$1 o=$2 i=0 port app tokf="$HOME/Library/Application Support/dev.katajamaki.kajo.sample/kajo-pairing-token"
  ( gtimeout 120 $bin > $o 2>&1 & )
  while (( i < 300 )) && ! grep -q '^serving=tcp' $o 2>/dev/null; do sleep 0.2; i=$((i + 1)); done
  port=$(sed -n 's/^serving=tcp port=\([0-9]*\).*/\1/p' $o | head -1)
  [[ -n $port && -s $tokf ]] || { pkill -f "^$bin" 2>/dev/null; print "not serving"; return; }
  app=$(pgrep -f "^$bin" | head -1)
  (umask 077; printf 'app\ttcp://127.0.0.1:%s\t%s\n' $port "$(cat $tokf)" > $work/targets-c)
  k() { KAJO_TARGETS=$work/targets-c gtimeout 60 $kajo "$@" >> $o.requests 2>&1 || print "FAILED: $1 $4" >> $o.requests; }
  ask() { KAJO_TARGETS=$work/targets-c gtimeout 60 $kajo eval --target app "[$1] on: Error do: [:e | e class name , ': ' , e messageText]" 2>&1 | tee -a $o.requests | sed -n 's/.*"value":"\(.*\)","class".*/\1/p' }
  : > $o.requests
  local c
  for c in OverC OverZ; do k request --target app class.define "{\"name\": \"$c\", \"superclass\": \"Object\"}"; done
  k compile --target app OverC --side class --source $'library\n\t<library: \'\'>'
  k compile --target app OverC --side class --source $'getpid ^<Int32>\n\t<cfunction: \'getpid\'>'
  k compile --target app OverZ --side class --source $'library\n\t<library: \'z\' macOS: \'libz.dylib\' linux: \'libz.so.1\'>'
  k compile --target app OverZ --side class --source $'crc32: crc <UInt64> bytes: buf <ByteArray> length: n <UInt32> ^<UInt64>\n\t<cfunction: \'crc32\'>\n\t<length: #n of: #buf>'
  local why=$(ask 'Foreign whyNot') pid=$(ask 'OverC getpid') crc=$(ask "OverZ crc32: 0 bytes: 'abc' length: 3")
  [[ -n $app && $pid == $app ]] && pid=pid
  print -r -- "whyNot=[$why] getpid=[$pid] crc32=[$crc]"
  rm -f $work/targets-c
  pkill -f "^$bin" 2>/dev/null
}
offwords="this app was built with KAJO_FOREIGN off; to let it call C set KAJO_FOREIGN: YES in project.yml, run xcodegen generate and build Debug again"
said=$(callsc $mac/MacOS/Sample $out/launch-foreign-no.txt)
print -r -- "macos-debug: foreign $said"
[[ $said == "whyNot=['$offwords'] getpid=['ForeignError: $offwords'] crc32=['ForeignError: $offwords']" ]] \
  || { print "macos-debug: FAILED a Debug app built with KAJO_FOREIGN=NO does not say so, or called C"; fail=1; }
# Incremental: nothing changed, then one source touched (the image is built
# again, nothing else).
build Sample-macOS Debug macos-debug-again
touch $proj/src/SampleApp.class.st
build Sample-macOS Debug macos-debug-touched
# The native-by-default follow-up (docs/modules/native-by-default.md): a
# project from `kajo new` has KAJO_NATIVE = YES, so the plain Release
# builds are the native ones. Each Release binary has the descriptor's
# section and no generator (KajoAOT) or development symbol; the Mac app is
# launched and must bind every method its module generated with 0 declined.
# The same products built with KAJO_NATIVE=NO on the xcodebuild line (the
# project is not generated again) are the off rows: no section, nothing
# under .build/kajo/native/<platform>/, their size beside the on one; each
# side is the other's control. The cache: an unchanged second build
# compiles nothing; a truncated library is rebuilt, never linked; a stale
# library (another layout hash, as after a Kajo update) is linked, refused
# at launch with its reason, and the app runs interpreted; a changed image
# builds a new library and the earlier ones go (one library per platform).
section() { otool -l $1 2>/dev/null | grep -c "sectname __kajo_native" }
platform() { print "platform=$(vtool -show-build $1 2>/dev/null | awk '/platform/ {print $2; exit}')" }
launch() { # <binary> <out>: run the app until it prints its native line (bounded)
  ( gtimeout 30 $1 > $2 2>&1 & ); local i=0
  while (( i < 280 )) && ! grep -q '^native=' $2 2>/dev/null; do sleep 0.1; i=$((i + 1)); done
  sleep 0.5; pkill -f "^$1" 2>/dev/null; sleep 0.3
  grep -m1 '^native=' $2 || print "native=none"
}
generated() { grep -c 'native module: generating' $out/build-$1.log }
keys() { # the cached libraries' key directories
  local n=0 d
  for d in $proj/.build/kajo/native/*(N/); do [[ ${#${d:t}} == 24 ]] && n=$((n + 1)); done
  print $n
}
# off <platform dir>: whether .build/kajo/native/<platform>/ holds no file
nofiles() { [[ -z $(find $proj/.build/kajo/native/$1 -type f -o -type l 2>/dev/null) ]] && print 1 || print 0 }
bound() { # <tag> <native line>: bound at least generated, bound plus unbound the image's methods, 0 declined
  local nl=$2 n b u g dcl
  n=$(print -- $nl | sed -n 's/.* methods=\([0-9]*\).*/\1/p'); b=$(print -- $nl | sed -n 's/.* bound=\([0-9]*\).*/\1/p')
  u=$(print -- $nl | sed -n 's/.* unbound=\([0-9]*\).*/\1/p'); g=$(print -- $nl | sed -n 's/.* generated=\([0-9]*\).*/\1/p')
  dcl=$(print -- $nl | sed -n 's/.* declined=\([0-9]*\).*/\1/p')
  [[ $nl == native=bound* && -n $n && -n $g && $b -ge $g && $(( b + u )) == $n && $dcl == 0 ]] \
    || { print "$1: FAILED the bind (bound $b of $n, generated $g, declined $dcl)"; fail=1; }
}
macbin=$DD/Build/Products/Release/Sample.app/Contents/MacOS/Sample
build Sample-macOS Release macos-release
mac=$DD/Build/Products/Release/Sample.app/Contents
check macos-release $mac/MacOS/Sample $mac/Info.plist $mac/Resources/kajo/app.img release
onbytes=$(stat -f %z $macbin)
nl=$(launch $macbin $out/launch-native.txt)
print "macos-release: native_section=$(section $macbin) $(platform $macbin) app_bytes=$(du -sk $DD/Build/Products/Release/Sample.app | cut -f1)KiB generated_in_build=$(generated macos-release) $nl"
[[ $(section $macbin) == 1 && $(platform $macbin) == platform=MACOS ]] || { print "macos-release: FAILED a plain Release binary has no module section or is not for macOS"; fail=1; }
bound macos-release $nl
# The Release module's part 4: the phase lowers with the checkout's kajo,
# which has the lowering linked in; no C compiler runs and no C file is
# written (the script names neither), and a checkout copied as the Kajo app
# copies it to Application Support still lowers.
cfiles=$(find $proj/.build/kajo -name '*.c' | wc -l | tr -d ' ')
inscript=$(grep -c -e clang -e '\.c\b' $proj/scripts/build-native.sh)
entries=$(nm -gU $ck/Prebuilt/bin/kajo 2>/dev/null | grep -cE ' _kajo_lower_(abi|object|foreign_table)$')
# The native tier's part 2a: the memory front's six entries (kajo --compile).
mentries=$(nm -gU $ck/Prebuilt/bin/kajo 2>/dev/null | grep -cE ' _kajo_lower_(memory_abi|memory|memory_release|region_new|region_free|region_stats)$')
rm -rf $work/support && mkdir -p $work/support && ditto $ck $work/support/copied
copied=$(env -u KAJO_LOWER_LIB $work/support/copied/Prebuilt/bin/kajo aot $proj/.build/kajo/app-release.img -o $work/support/lowered 2>&1 | grep -o 'lowering=[a-z]*')
print "macos-release: c_files=$cfiles clang_or_c_in_script=$inscript kajo_lowering_entries=$entries kajo_memory_entries=$mentries copied_checkout_${copied:-lowering=none} checkout_kajo_$(loop_of $ck/Prebuilt/bin/kajo)"
[[ $cfiles == 0 && $inscript == 0 && $entries == 3 && $mentries == 6 && $copied == lowering=linked ]] \
  || { print "macos-release: FAILED the phase is not the lowering's alone, or the checkout's kajo does not have it linked in"; fail=1; }
# The allow-jit entitlement (decision 98's answer; scripts/kajo.entitlements,
# which scripts/dist.sh signs both copies of kajo with): the checkout's
# kajo signed ad hoc with the hardened runtime and that file compiles the
# fib kernel into memory before the start; the same copy signed without
# it is refused its code region and runs interpreted (the control).
hard() {  # name, the entitlements' arguments...
  local name=$1 k=$work/hardened/$1/kajo K=$ck/Tests/KajoVMTests/Fixtures/kernels; shift
  mkdir -p ${k:h} && cp $ck/Prebuilt/bin/kajo $k
  gtimeout 120 codesign --force --sign - --options runtime "$@" $k > $out/hardened-sign-$name.txt 2>&1 || { print -n "sign-failed"; return; }
  gtimeout 300 env -u KAJO_LOWER_LIB $k run $K/prelude.kasm $K/lib.kasm $K/fib.kasm --workers 1 --compile all 2> $out/hardened-$name.txt \
    | grep -o 'compileRefused=[^ ]* compileMethods=[0-9]*' | head -1
}
withjit=$(hard with --entitlements $root/scripts/kajo.entitlements)
nojit=$(hard without)
entkeys=$(plutil -convert json -o - $root/scripts/kajo.entitlements 2> /dev/null)
print "macos-release: hardened_with_allow_jit=[${withjit:-none}] hardened_without=[${nojit:-none}] entitlements=$entkeys"
[[ $withjit == "compileRefused=- compileMethods="<1-> && $nojit == "compileRefused=refused compileMethods=0" && $entkeys == '{"com.apple.security.cs.allow-jit":true}' ]] \
  || { print "macos-release: FAILED a hardened kajo with scripts/kajo.entitlements does not compile into memory, or one without it does, or the file holds another key"; fail=1; }
build Sample-macOS Release macos-release-again
again=$(generated macos-release-again)
print "macos-release-again: generated_in_build=$again"
[[ $again == 0 ]] || { print "macos-release-again: FAILED an unchanged build compiled the module again"; fail=1; }
nlib=$(readlink $proj/.build/kajo/native/macosx/libkajo_native.a)
# No library (a project with the module off): the rows below fail, and
# their files stay in the scratch directory.
[[ -n $nlib ]] || { nlib=$work/no-library/libkajo_native.a; mkdir -p ${nlib:h}; }
ndir=${nlib:h}
# A truncated library: its stamp no longer matches, so it is built again.
head -c 1000 $nlib > $nlib.cut && mv $nlib.cut $nlib
build Sample-macOS Release macos-release-truncated
nl=$(launch $macbin $out/launch-truncated.txt)
print "macos-release-truncated: generated_in_build=$(generated macos-release-truncated) $nl"
[[ $(generated macos-release-truncated) == 1 && $nl == native=bound* ]] \
  || { print "macos-release-truncated: FAILED a truncated library was not rebuilt"; fail=1; }
# A stale library: the same module with another layout hash, stamped as
# whole, as a library left by an earlier Kajo would be. Since the Release
# module's part 4 (docs/modules/cranelift-release-part-4.md) the lowering
# writes no C: the lowest bit of the descriptor's first layout-hash word
# (16 bytes after the module's magic, KAJONATV, which the archive holds
# once) is flipped in the library itself.
python3 -I - $nlib <<'EOF'
import sys
p = sys.argv[1]
d = bytearray(open(p, "rb").read())
n = d.count(b"KAJONATV")
if n != 1: sys.exit(f"new-check: the magic occurs {n} times in {p}")
d[d.index(b"KAJONATV") + 16] ^= 1
open(p, "wb").write(d)
EOF
[[ $? == 0 ]] && shasum -a 256 $nlib | cut -d' ' -f1 > $ndir/stamp
build Sample-macOS Release macos-release-stale
nl=$(launch $macbin $out/launch-stale.txt)
print "macos-release-stale: $nl"
[[ $nl == *"native=refused"*"layout hash"* ]] || { print "macos-release-stale: FAILED a stale module was not refused with its reason"; fail=1; }
# A changed image (the app's class comment edited): a new key, a new
# library linked and bound, and the earlier one (the stale) removed.
before=$(keys)
sed -i '' '1s/^"/"Changed by new-check. /' $proj/src/SampleApp.class.st
build Sample-macOS Release macos-release-changed
nl=$(launch $macbin $out/launch-changed.txt)
after=$(keys)
print "macos-release-changed: generated_in_build=$(generated macos-release-changed) keys_before=$before keys_after=$after old_key_left=$([[ -d $ndir ]] && print 1 || print 0) $(grep -m1 'libraries of earlier builds removed' $out/build-macos-release-changed.log) $nl"
[[ $(generated macos-release-changed) == 1 && $before == 1 && $after == 1 && ! -d $ndir ]] \
  || { print "macos-release-changed: FAILED a changed image left more than one library"; fail=1; }
bound macos-release-changed $nl
build Sample-macOS Release macos-release-off KAJO_NATIVE=NO
check macos-release-off $mac/MacOS/Sample $mac/Info.plist $mac/Resources/kajo/app.img release
print "macos-release-off: native_section=$(section $macbin) binary_bytes=$(stat -f %z $macbin) on_bytes=$onbytes no_files=$(nofiles macosx) app_bytes=$(du -sk $DD/Build/Products/Release/Sample.app | cut -f1)KiB"
[[ $(section $macbin) == 0 && $(nofiles macosx) == 1 ]] || { print "macos-release-off: FAILED a KAJO_NATIVE=NO build has the section or a library"; fail=1; }
# Part B: the iOS target's Debug configuration, for a device and for a
# generic simulator (back since 30c2298 removed them; a few seconds each):
# the development half and no compiler.
build Sample-iOS Debug ios-debug -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO
iosd=$DD/Build/Products/Debug-iphoneos/Sample.app
check ios-debug $iosd/Sample.debug.dylib $iosd/Info.plist $iosd/kajo/app.img debug
build Sample-iOS Debug ios-simulator-debug -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
simd=$DD/Build/Products/Debug-iphonesimulator/Sample.app
check ios-simulator-debug $simd/Sample.debug.dylib $simd/Info.plist $simd/kajo/app.img debug
for b in $iosd/Sample $simd/Sample; do
  [[ $(nm $b 2>/dev/null | grep -cE '[0-9]Kajo(AOT|AppJit)') == 0 && $(nm -gU $b 2>/dev/null | grep -c ' _kajo_lower_') == 0 ]] \
    || { print "ios debug: FAILED the stub ${b:h:t}/Sample holds the compiler"; fail=1; }
done
build Sample-iOS Release ios-release -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO
ios=$DD/Build/Products/Release-iphoneos/Sample.app
check ios-release $ios/Sample $ios/Info.plist $ios/kajo/app.img release
ionbytes=$(stat -f %z $ios/Sample)
print "ios-release: native_section=$(section $ios/Sample) $(platform $ios/Sample) app_bytes=$(du -sk $ios | cut -f1)KiB generated_in_build=$(generated ios-release)"
[[ $(section $ios/Sample) == 1 && $(platform $ios/Sample) == platform=IOS ]] || { print "ios-release: FAILED no module section, or not for an iOS device"; fail=1; }
build Sample-iOS Release ios-release-off -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO KAJO_NATIVE=NO
check ios-release-off $ios/Sample $ios/Info.plist $ios/kajo/app.img release
print "ios-release-off: native_section=$(section $ios/Sample) binary_bytes=$(stat -f %z $ios/Sample) on_bytes=$ionbytes no_files=$(nofiles iphoneos) app_bytes=$(du -sk $ios | cut -f1)KiB"
[[ $(section $ios/Sample) == 0 && $(nofiles iphoneos) == 1 ]] || { print "ios-release-off: FAILED a KAJO_NATIVE=NO build has the section or a library"; fail=1; }
build Sample-iOS Release ios-simulator-release -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
sim=$DD/Build/Products/Release-iphonesimulator/Sample.app
check ios-simulator-release $sim/Sample $sim/Info.plist $sim/kajo/app.img release
snbytes=$(stat -f %z $sim/Sample)
print "ios-simulator-release: native_section=$(section $sim/Sample) $(platform $sim/Sample) binary_bytes=$snbytes generated_in_build=$(generated ios-simulator-release)"
[[ $(section $sim/Sample) == 1 && $(platform $sim/Sample) == platform=IOSSIMULATOR ]] || { print "ios-simulator-release: FAILED no module section, or not for the simulator"; fail=1; }
build Sample-iOS Release ios-simulator-release-off -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO KAJO_NATIVE=NO
print "ios-simulator-release-off: native_section=$(section $sim/Sample) binary_bytes=$(stat -f %z $sim/Sample) on_bytes=$snbytes no_files=$(nofiles iphonesimulator)"
[[ $(section $sim/Sample) == 0 && $(nofiles iphonesimulator) == 1 ]] || { print "ios-simulator-release-off: FAILED a KAJO_NATIVE=NO build has the section or a library"; fail=1; }
# Calling C, part 5, part 2: the second project. Its checkout and itself
# lie under paths with a space (the Kajo app keeps its checkout under
# Application Support); the setting is changed in project.yml and the Xcode
# project made again, as a developer does it. The same bundle identifier as
# the Sample's, whose token file it uses.
t0=$(date +%s)
mkdir -p "$work/a checkout" "$work/a project" && cp -Rc $ck "$work/a checkout/Kajo"
(cd "$work/a project" && $kajo new Sample --bundle-id dev.katajamaki.kajo.sample --team BDN6M642M2 --kajo "$work/a checkout/Kajo") > $out/new-foreign.log 2>&1 \
  || { cat $out/new-foreign.log; print "new-check: kajo new failed for the second project"; fail=1; }
fproj="$work/a project/Sample"
sed -i '' 's/^    KAJO_FOREIGN: NO$/    KAJO_FOREIGN: YES/' $fproj/project.yml
(cd $fproj && xcodegen generate --quiet) >> $out/new-foreign.log 2>&1
print "foreign: setting=$(grep -c '^    KAJO_FOREIGN: YES$' $fproj/project.yml) project=$fproj"
firstdd=$DD xcode=$fproj/Sample.xcodeproj DD="$work/a project/dd"
fapp=$DD/Build/Products/Debug/Sample.app/Contents
build Sample-macOS Debug foreign-macos-debug
check foreign-macos-debug $fapp/MacOS/Sample $fapp/Info.plist $fapp/Resources/kajo/app.img debug-foreign
fbytes=$(stat -f %z $fapp/MacOS/Sample)
nm $fapp/MacOS/Sample | grep -E ' _(ffi_call|ffi_prep_cif|kajo_ffi_[a-z_]+)$' > $out/foreign-yes-nm.txt
otool -L $fapp/MacOS/Sample > $out/foreign-yes-otool.txt
said=$(callsc $fapp/MacOS/Sample $out/launch-foreign-yes.txt)
print -r -- "foreign-macos-debug: foreign $said"
[[ $said == "whyNot=[nil] getpid=[pid] crc32=[891568578]" ]] || { print "foreign-macos-debug: FAILED a Debug app built with KAJO_FOREIGN=YES does not call C"; fail=1; }
# The same project with the setting off on the xcodebuild line: linked
# again without it, and what it weighs.
build Sample-macOS Debug foreign-macos-debug-off KAJO_FOREIGN=NO
check foreign-macos-debug-off $fapp/MacOS/Sample $fapp/Info.plist $fapp/Resources/kajo/app.img debug-compiler
nm $fapp/MacOS/Sample | grep -E ' _(ffi_call|ffi_prep_cif|kajo_ffi_[a-z_]+)$' > $out/foreign-no-nm.txt
otool -L $fapp/MacOS/Sample > $out/foreign-no-otool.txt
print "foreign: yes_bytes=$fbytes no_bytes=$(stat -f %z $fapp/MacOS/Sample) more=$(( fbytes - $(stat -f %z $fapp/MacOS/Sample) )) same_libraries=$(cmp -s $out/foreign-yes-otool.txt $out/foreign-no-otool.txt && print 1 || print 0)"
# Calling C from apps, part 3: the Release build. The app's own classes bind
# a function of the process and one of a named library, and a class in
# src/Tests/ one that does not exist, which the table leaves out: the link
# holds. A Release app serves nothing, so the app says what each answered.
$root/scripts/foreign-probe.sh $fproj
# What a launched Release app's probe said, getpid as `pid` when it is the
# app's own. Bounded; the app is ended by its path.
probe() {  # <binary> <out>
  local app i=0
  ( gtimeout 60 $1 > $2 2>&1 & )
  while (( i < 280 )) && ! grep -q '^transcript: c-probe' $2 2>/dev/null; do sleep 0.1; i=$((i + 1)); done
  app=$(pgrep -f "^$1" | head -1)
  pkill -f "^$1" 2>/dev/null
  sed -n 's/^transcript: c-probe //p' $2 | sed "s/getpid=\[${app:-none}\]/getpid=[pid]/"
}
missing="the function 'kajo_no_such_function' is not in this app's table"
offrelease=${offwords/build Debug again/build Release again}
fapp=$DD/Build/Products/Release/Sample.app/Contents
build Sample-macOS Release foreign-macos-release
check foreign-macos-release $fapp/MacOS/Sample $fapp/Info.plist $fapp/Resources/kajo/app.img release-foreign
fbytes=$(stat -f %z $fapp/MacOS/Sample)
nm -m $fapp/MacOS/Sample > $out/foreign-release-yes-nm.txt
otool -l $fapp/MacOS/Sample > $out/foreign-release-yes-otool.txt
otool -l $fproj/.build/kajo/foreign/kajo_foreign.o > $out/foreign-table-otool.txt
grep -E '^ *(C function |.*functions=)' $out/build-foreign-macos-release.log
said=$(probe $fapp/MacOS/Sample $out/launch-foreign-release-yes.txt)
print -r -- "foreign-macos-release: foreign $said"
[[ $said == "whyNot=[nil] getpid=[pid] crc32=[891568578] test=[ForeignError: $missing]" ]] \
  || { print "foreign-macos-release: FAILED a Release app built with KAJO_FOREIGN=YES does not call the functions of its table and no other"; fail=1; }
build Sample-macOS Release foreign-macos-release-again
print "foreign-macos-release-again: linked=$(grep -c '^Ld ' $out/build-foreign-macos-release-again.log)"
# A function that does not exist, bound outside the test classes: the build
# fails and names it and its method. The next build, without it, links.
cp $fproj/src/CProbeZ.class.st $work/CProbeZ.st
cat >> $fproj/src/CProbeZ.class.st <<'EOF'

{ #category : #calls }
CProbeZ class >> gone ^<Int32> [
	<cfunction: 'kajo_gone_function'>
]
EOF
gtimeout 3600 xcodebuild -project $xcode -scheme Sample-macOS -configuration Release -derivedDataPath $DD build > $out/build-foreign-missing.log 2>&1
rc=$?
print "foreign-missing: exit=$rc $(grep -A1 '"_kajo_gone_function"' $out/build-foreign-missing.log | tr -s ' \n' ' ')"
[[ $rc != 0 ]] && grep -A1 '"_kajo_gone_function", referenced from:' $out/build-foreign-missing.log | grep -q 'CProbeZ class>>gone' \
  || { print "foreign-missing: FAILED a function that does not exist did not fail the build by its name and its method's"; fail=1; }
cp $work/CProbeZ.st $fproj/src/CProbeZ.class.st
# The same project with the setting off on the line: no engine, no table.
build Sample-macOS Release foreign-macos-release-off KAJO_FOREIGN=NO
check foreign-macos-release-off $fapp/MacOS/Sample $fapp/Info.plist $fapp/Resources/kajo/app.img release
nm -m $fapp/MacOS/Sample > $out/foreign-release-no-nm.txt
otool -l $fapp/MacOS/Sample > $out/foreign-release-no-otool.txt
said=$(probe $fapp/MacOS/Sample $out/launch-foreign-release-no.txt)
print -r -- "foreign-macos-release-off: foreign $said"
[[ $said == "whyNot=['$offrelease'] getpid=[ForeignError: $offrelease] crc32=[ForeignError: $offrelease] test=[ForeignError: $offrelease]" ]] \
  || { print "foreign-macos-release-off: FAILED a Release app built with KAJO_FOREIGN=NO does not say so, or called C"; fail=1; }
print "foreign: release_yes_bytes=$fbytes release_no_bytes=$(stat -f %z $fapp/MacOS/Sample) more=$(( fbytes - $(stat -f %z $fapp/MacOS/Sample) ))"
# Part 4: the same project's iOS products, for a device and for the
# simulator. Nothing is launched here (scripts/foreign-device.sh does, on a
# device), so the Release link's own word is read: zlib's function is bound
# from zlib. The first project's iOS rows are the setting off; Release is
# built again here with it off on the line, for what it weighs.
destof() { [[ $1 == iphoneos ]] && print generic/platform=iOS || print 'generic/platform=iOS Simulator' }
for sdk in iphoneos iphonesimulator; do
  tag=foreign-ios; [[ $sdk == iphonesimulator ]] && tag=foreign-ios-simulator
  build Sample-iOS Debug $tag-debug -destination "$(destof $sdk)" CODE_SIGNING_ALLOWED=NO
  fapp=$DD/Build/Products/Debug-$sdk/Sample.app
  check $tag-debug $fapp/Sample.debug.dylib $fapp/Info.plist $fapp/kajo/app.img debug-ios-foreign
  fapp=$DD/Build/Products/Release-$sdk/Sample.app
  build Sample-iOS Release $tag-release -destination "$(destof $sdk)" CODE_SIGNING_ALLOWED=NO
  check $tag-release $fapp/Sample $fapp/Info.plist $fapp/kajo/app.img release-foreign
  fbytes=$(stat -f %z $fapp/Sample)
  nm -m $fapp/Sample > $out/$tag-release-yes-nm.txt
  otool -l $fapp/Sample > $out/$tag-release-yes-otool.txt
  otool -l $fproj/.build/kajo/foreign/$sdk/kajo_foreign.o > $out/$tag-table-otool.txt
  bound=$(grep -cE '_crc32 \(from libz\)|_getpid \(from libSystem\)' $out/$tag-release-yes-nm.txt)
  build Sample-iOS Release $tag-release-off -destination "$(destof $sdk)" CODE_SIGNING_ALLOWED=NO KAJO_FOREIGN=NO
  check $tag-release-off $fapp/Sample $fapp/Info.plist $fapp/kajo/app.img release
  nm -m $fapp/Sample > $out/$tag-release-no-nm.txt
  otool -l $fapp/Sample > $out/$tag-release-no-otool.txt
  print "$tag-release: $(platform $fapp/Sample) bound_by_the_link=$bound yes_bytes=$fbytes no_bytes=$(stat -f %z $fapp/Sample) more=$(( fbytes - $(stat -f %z $fapp/Sample) ))"
  [[ $bound == 2 ]] || { print "$tag-release: FAILED the link did not bind getpid and zlib's crc32"; fail=1; }
done
DD=$firstdd xcode=$proj/Sample.xcodeproj
print "foreign: seconds=$(( $(date +%s) - t0 ))"
# The image build phase alone: first (no kajo built for the project yet),
# again with nothing changed, and with one source touched.
phase() {
  local t0=$(perl -MTime::HiRes=time -e 'printf "%.3f", time')
  $proj/scripts/build-images.sh $work/res $1 > $out/phase.log 2>&1 || { print -n FAILED; return; }
  perl -MTime::HiRes=time -e "printf \"%.2f\", time - $t0"
}
rm -rf $proj/.build
line="image-phase: first_debug_s=$(phase Debug) again_debug_s=$(phase Debug) first_release_s=$(phase Release)"
line+=" again_release_s=$(phase Release) $(touch $proj/src/SampleApp.class.st)touched_debug_s=$(phase Debug)"
print $line
[[ $line != *FAILED* ]] || fail=1
[[ $fail == 0 ]] && print "new-check: ok" || print "new-check: FAILED"
exit $fail
