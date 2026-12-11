#!/bin/zsh
# The headless VM on Linux (docs/modules/linux.md, part 6): `just linux`.
# Drives the swift:6.4.2 image in the mini's Docker; what runs inside is
# bash (scripts/linux-inside.sh). One container per piece, each named
# kajo-linux-gate-<pid>-<piece>, run with --rm --network none, the
# repository mounted read-only at /src and .build/linux at /build, bounded
# by gtimeout; every one is removed on exit, and a container of the gate
# still present at the end fails the gate. Docker not reachable, or the
# image missing (the gate never pulls), is a failed gate with that line.
#
#   scripts/linux.sh [piece ...]      default: the pieces of KAJO_LINUX_PIECES
#                                     or build golden kernel-test stop vm-tests
# Pieces: build, golden, kernel-test, stop, vm-tests, vm-tests-load, tsan,
# tsan-load.
# The caller's KAJO_TEST_SIZE and KAJO_LINUX_DROP_LOOPS (the loaded pieces'
# failure path by hand) are passed into each container when set, and only
# those (docs/modules/linux-small-faults.md).
# The end line: `linux: ok|FAILED <piece>=<s>s:<rc> ...`.
set -uo pipefail
root=${0:A:h:h}
cd $root
image=swift:6.4.2
build=$root/.build/linux
out=${KAJO_LINUX_OUT:-$build/out}
pieces=(${@:-${=${KAJO_LINUX_PIECES:-build golden kernel-test stop vm-tests}}})
tag=kajo-linux-gate-$$
started=()
mkdir -p $build $out

finish() {
  local n
  for n in $started; do docker rm -f $n > /dev/null 2>&1; done
  left=$(docker ps -a --filter name=$tag --format '{{.Names}}' 2>/dev/null | wc -l | tr -d ' ')
}
trap finish EXIT
trap 'finish; print "linux: FAILED interrupted"; exit 1' INT TERM

if ! ver=$(gtimeout 30 docker version --format '{{.Server.Version}}' 2>&1); then
  print "linux: FAILED docker not reachable: ${ver//$'\n'/ }"
  exit 1
fi
if ! gtimeout 30 docker image inspect $image --format '{{.Id}}' > $out/image.txt 2>&1; then
  print "linux: FAILED the image $image is not on this machine (the gate never pulls it)"
  exit 1
fi
print "linux: docker $ver, image $image $(cut -c1-19 $out/image.txt), pieces: $pieces"

# The Release module's part 2 (docs/modules/cranelift-release.md): the
# lowering's library for the container, which holds no Rust and has no
# network. It is cross-built here as a static library (that needs no
# linker for Linux) into the build directory; scripts/linux-inside.sh makes
# the shared library of it with the container's own linker. KAJO_LOWER_BUILD
# names the build script (scripts/check-tier-test.sh gives a stand-in).
if ${=KAJO_LOWER_BUILD:-$root/scripts/lower-build.sh} linux > $out/lower-build.txt 2>&1; then
  mkdir -p $build/lower
  a=$root/.build/lower/aarch64-unknown-linux-gnu/release/libkajo_lower.a
  [[ ! -f $a ]] || cmp -s $a $build/lower/libkajo_lower.a || cp $a $build/lower/libkajo_lower.a
else
  print "linux: FAILED the lowering's library was not built for Linux ($out/lower-build.txt): $(tail -1 $out/lower-build.txt)"
  exit 1
fi

# The Mac's count of the kernel's SUnit tests, for kernel-test.
macTests() {
  swift build -c release --product kajo > $out/mac-build.txt 2>&1 || return 1
  local k=$(swift build -c release --product kajo --show-bin-path)/kajo
  $k test --list 2>&1 | sed -n 's/^kajo test: \([0-9]*\) tests listed$/\1/p'
}

typeset -A bound=(build 3600 golden 1200 kernel-test 1200 stop 600 vm-tests 3600 vm-tests-load 5400 tsan 10800 tsan-load 10800)
envs=()
[[ -n ${KAJO_TEST_SIZE:-} ]] && envs+=(-e KAJO_TEST_SIZE=$KAJO_TEST_SIZE)
[[ -n ${KAJO_LINUX_DROP_LOOPS:-} ]] && envs+=(-e KAJO_LINUX_DROP_LOOPS=$KAJO_LINUX_DROP_LOOPS)
# Serving under the JIT (docs/modules/jit-serving.md): KAJO_LINUX_JIT=hot, by
# hand only, runs the golden piece's lowered kernels and the stop piece's
# serving kajo under --jit hot as well (no gate sets it).
[[ -n ${KAJO_LINUX_JIT:-} ]] && envs+=(-e KAJO_LINUX_JIT=$KAJO_LINUX_JIT)
ends=() fail=0
for p in $pieces; do
  (( ${+bound[$p]} )) || { print "linux: FAILED unknown piece $p"; exit 1 }
  arg=
  if [[ $p == kernel-test ]]; then
    arg=$(macTests) || arg=
    [[ -n $arg ]] || { print "linux: kernel-test: the Mac's count could not be read ($out/mac-build.txt)"; ends+=("$p=0s:1"); fail=1; continue }
  fi
  name=$tag-$p
  started+=($name)
  t0=$SECONDS
  gtimeout -k 30 ${bound[$p]} docker run --rm --network none --name $name "${(@)envs}" \
    -v $root:/src:ro -v $build:/build -w /src $image \
    bash scripts/linux-inside.sh $p $arg > $out/$p.txt 2>&1
  rc=$?
  docker rm -f $name > /dev/null 2>&1
  line=$(grep '^linux-piece ' $out/$p.txt | tail -1)
  [[ -n $line ]] || line="linux-piece $p rc=$rc (no end line; $out/$p.txt)"
  print -r -- "$line"
  (( rc == 0 )) || fail=1
  ends+=("$p=$(( SECONDS - t0 ))s:$rc")
done
finish
if (( left )); then print "linux: FAILED $left container(s) of the gate left alive"; fail=1; fi
print "linux: $( (( fail )) && print FAILED || print ok ) $ends"
exit $fail
