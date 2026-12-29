#!/bin/zsh
# Module 9a's app gate: both shells built from clean by xcodebuild (Release;
# the iOS shell for a generic device without signing, so the check does not
# need an account), exit status, error count and compiler warning count read
# from the logs (AGENTS.md: a gate reads the exit status and the error count
# first). DD overrides the DerivedData root.
set -uo pipefail
root=${0:A:h:h}
DD=${DD:-${TMPDIR:-/tmp}/kajo-apps-check}
fail=0
check() {
  local name=$1; shift
  local log=$DD-$name.log
  gtimeout 3600 xcodebuild "$@" -configuration Release -derivedDataPath $DD-$name clean build > $log 2>&1
  local rc=$?
  # Not read is not 0.
  $root/scripts/plain-log.sh $log > $log.plain || { print "$name: FAILED the log cannot be read ($log)"; fail=1; return 1 }
  local errors=$(grep -cE "(^|: )error:" $log.plain)
  local warnings=$(grep -E "^/.*: warning:" $log.plain | sort -u | wc -l | tr -d ' ')
  print "$name: exit=$rc errors=$errors warnings=$warnings log=$log"
  grep -E "^/.*: (warning|error):" $log.plain | sort -u | head -20
  [[ $rc == 0 && $errors == 0 && $warnings == 0 ]] || fail=1
}
check macos -project $root/apps/KajoShell-macOS/KajoShell-macOS.xcodeproj -scheme Kajo
check ios -project $root/apps/KajoShell-iOS/KajoShell-iOS.xcodeproj -scheme KajoShell -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO
# The Mac apps under the hot JIT (docs/modules/mac-apps-jit.md): the Mac
# shell carries the compiler (KajoAOT and KajoAppJit, the lowering linked
# in with its nine entries) and the iOS shell nothing of it, read on the
# binaries as new-check reads an app's (symbols by module name, the
# lowering's strings); KajoVM is the positive control.
compiler() {
  local b=$1
  print -n "KajoAOT=$(nm $b 2>/dev/null | grep -c '[0-9]KajoAOT') KajoAppJit=$(nm $b 2>/dev/null | grep -c '[0-9]KajoAppJit') "
  # The lowering's entry names as strings (KajoAOT looks them up by name);
  # not `kajo_lower` or `cranelift` alone, which the app generator's
  # templates in KajoShellCore hold as text (a generated project's script).
  print -n "lowering=$(strings -a $b | grep -c -E 'kajo_lower_(abi|object|memory|region)') lower_entries=$(nm -gU $b 2>/dev/null | grep -c ' _kajo_lower_') "
  print -n "KajoVM=$(nm $b 2>/dev/null | grep -c '[0-9]KajoVM')"
}
# Calling C, part 1 (docs/modules/ffi-call.md): no shell calls C, so
# neither holds libffi's or KajoForeign's symbols.
foreign() { print -n "ffi=$(nm $1 2>/dev/null | grep -c -E ' _(ffi_call|ffi_prep_cif|kajo_ffi_[a-z]+)$') KajoForeign=$(nm $1 2>/dev/null | grep -c '[0-9]KajoForeign')" }
mac=$DD-macos/Build/Products/Release/Kajo.app/Contents/MacOS/Kajo
ios=$DD-ios/Build/Products/Release-iphoneos/KajoShell.app/KajoShell
cm=$(compiler $mac) ci=$(compiler $ios)
print "compiler macos: $cm"
print "compiler ios: $ci"
fm=$(foreign $mac) fi_=$(foreign $ios)
print "foreign macos: $fm"
print "foreign ios: $fi_"
[[ $fm == "ffi=0 KajoForeign=0" && $fi_ == "ffi=0 KajoForeign=0" ]] || { print "foreign: FAILED a shell holds libffi or KajoForeign"; fail=1; }
[[ $cm != *"KajoAOT=0 "* && $cm != *"KajoAppJit=0 "* && $cm == *" lower_entries=9 "* && $cm != *"KajoVM=0" ]] \
  || { print "compiler macos: FAILED the Mac shell does not carry the compiler"; fail=1; }
[[ $ci == "KajoAOT=0 KajoAppJit=0 lowering=0 lower_entries=0 KajoVM="* && $ci != *"KajoVM=0" ]] \
  || { print "compiler ios: FAILED the iOS shell carries something of the compiler (or no symbol table)"; fail=1; }
# The Kajo app's engine (docs/modules/mac-apps-jit.md, "The gates"): the
# built Mac shell launched as mode=dev (the product's own DevMode) with no
# jit= (the developer UI's default is the hot JIT on the Mac since the
# rule's fourth reading, docs/modules/typing-idle.md), the tools opened and
# the app ended (quit=1); its line must say the hot JIT, in the host's
# words and in the image's (session_engine, what session.open answers),
# with no fallback. A default that silently runs interpreted fails the
# gate, as jit-default fails for kajo. Then once with jit=off, which must
# say the interpreter in both words with no fallback.
# KAJO_APPS_ENGINE_CHECK=0 leaves it out (by hand, for its timing).
if [[ ${KAJO_APPS_ENGINE_CHECK:-1} == 1 ]]; then
  t0=$SECONDS
  line=$(gtimeout 300 $DD-macos/Build/Products/Release/Kajo.app/Contents/MacOS/Kajo mode=dev quit=1 outdir=$DD-engine 2> $DD-engine.err \
    | grep -E '^mode=dev run=' | tail -1)
  eng=$(print -r -- $line | grep -oE ' engine=[^ ]+( fallback=[^ ]+)?| session_engine=[^ ]+' | tr -d '\n')
  print "engine default:$eng s=$(( SECONDS - t0 ))"
  [[ $line == *" session_engine=jit-hot "* && $line == *" engine=jit-hot "* && $line != *"fallback="* ]] \
    || { print "engine default: FAILED the Mac shell's default does not run the hot JIT"; fail=1; }
  t0=$SECONDS
  oline=$(gtimeout 300 $DD-macos/Build/Products/Release/Kajo.app/Contents/MacOS/Kajo mode=dev jit=off quit=1 outdir=$DD-engine-off 2> $DD-engine-off.err \
    | grep -E '^mode=dev run=' | tail -1)
  eng=$(print -r -- $oline | grep -oE ' engine=[^ ]+( fallback=[^ ]+)?| session_engine=[^ ]+' | tr -d '\n')
  print "engine jit=off:$eng s=$(( SECONDS - t0 ))"
  [[ $oline == *" session_engine=interpreter "* && $oline == *" engine=interpreter"* && $oline != *"fallback="* ]] \
    || { print "engine jit=off: FAILED the Mac shell's jit=off does not run the interpreter"; fail=1; }
  # The hot JIT's set-up, step 0a (docs/modules/jit-setup.md): the tests
  # mode under jit=hot must pass every test and compile and enter code.
  t0=$SECONDS
  tline=$(gtimeout 600 $DD-macos/Build/Products/Release/Kajo.app/Contents/MacOS/Kajo mode=tests jit=hot outdir=$DD-hottests 2> $DD-hottests.err \
    | grep -E '^mode=tests run=' | tail -1)
  print "tests jit=hot:$(print -r -- $tline | grep -oE ' (total|failed|errored|engine|fallback|jit_lowered|jit_entered)=[^ ]+' | tr -d '\n') s=$(( SECONDS - t0 ))"
  print -r -- $tline > $DD-hottests.line
  ( source $root/scripts/gates-lib.sh > /dev/null 2>&1; gl_check_hottests $DD-hottests.line ) \
    || { print "tests jit=hot: FAILED the Mac shell's tests did not compile and enter code under the hot JIT"; fail=1; }
fi
exit $fail
