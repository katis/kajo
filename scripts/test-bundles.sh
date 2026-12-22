#!/bin/zsh
# Check time (docs/modules/check-time.md, part 2): `swift test` as shards
# side by side instead of the two bundles one after the other. It builds
# once, then runs each shard in a `swift test --skip-build` of its own (the
# build directory's lock ignored: no shard builds), each into a file of its
# own, and prints the outputs one after the other when all have ended, so a
# gate's output reads as before (scripts/margins.py, the counts of tests).
# Exit status: the build's when it fails, else non-zero when any shard's is.
#
#   scripts/test-bundles.sh <out-prefix> [swift build/test options...]
#
# The shards cover every test once: the VM tests but the random programs;
# the random programs but the resumed ones; the resumed random programs
# (randomProgramsResume...); the compiler tests but the tools', the
# protocol's and the calling-C suites; the calling-C suites (ForeignCSuites,
# serialized: they share the tests' C globals; a shard of their own since
# the resume list's follow-up, docs/modules/resume-list.md, because under
# the sanitizer they were the compiler shard's length and their tests
# waited for threads of a pool they shared with 300 others); then, alone,
# the tools' and the protocol's (ToolsTests, PhoneTransportTests,
# ProjectDirectoryTests, DebuggerProtocolTests, DevelopmentAnswersTests). A process's tests share one pool
# of as many threads as cores (Swift Testing), and in a plain build the VM
# bundle waited on that pool, not on the cores (part 1: 655 s quiet, 705 to 725 s
# under twelve busy loops); each shard has a pool of its own.
#
# e.g. scripts/test-bundles.sh .build/check/x/bundles/tsan-load --sanitize=thread --scratch-path .build/tsan-check
# KAJO_SWIFT names the swift it runs (scripts/check-tier-test.sh gives a
# stand-in).
set -uo pipefail
root=${0:A:h:h}
(( $# >= 1 )) || { print "test-bundles: <out-prefix> [options...]"; exit 2 }
prefix=${1:a}; shift
mkdir -p ${prefix:h}
cd $root
# name and the selection, as swift test arguments. The first five run side
# by side; the tests that ask a target for a stopped Process's frames then
# run alone (the second phase): with the VM tests beside them, the remote
# target's frames reply in the reconnect test ran past the tools' 30 s request
# timeout under the loaded sanitizer, 2 runs of 2, and the protocol tests'
# frames waits read up to 49 s of 60 (docs/modules/check-time.md, part 3,
# item 6).
tools='ToolsTests|PhoneTransportTests|ProjectDirectoryTests|DebuggerProtocolTests|DevelopmentAnswersTests'
shards=("vm:--filter KajoVMTests --skip randomPrograms" "random:--filter randomPrograms --skip randomProgramsResume"
        "resume:--filter randomProgramsResume" "compiler:--filter KajoCompilerTests --skip $tools|ForeignCSuites"
        "foreignc:--filter ForeignCSuites")
later=("tools:--filter $tools")
t0=$(date +%s)
# The Release module's part 2 (docs/modules/cranelift-release.md): the
# lowering's library, which the lowering's tests and the random programs
# under it load. Not under a stand-in swift (scripts/check-tier-test.sh).
[[ -n ${KAJO_SWIFT:-} ]] || ${0:A:h}/lower-build.sh || exit 1
${=KAJO_SWIFT:-swift} build --build-tests "$@"
rc=$?
print "test-bundles: build rc=$rc $(( $(date +%s) - t0 ))s"
(( rc == 0 )) || exit $rc
names=() rcs=()
# phase <shard>...: the shards side by side, their statuses into rcs. A TERM
# to this script (a gate's gtimeout) goes to every shard running.
phase() {
  local s p pids=()
  for s in "$@"; do
    names+=(${s%%:*})
    ${=KAJO_SWIFT:-swift} test --skip-build --ignore-lock "${(@)opts}" ${=s#*:} > $prefix.${s%%:*}.txt 2>&1 &
    pids+=($!)
  done
  trap 'kill -TERM $pids 2>/dev/null' INT TERM
  for p in $pids; do wait $p; rcs+=($?); done
  trap - INT TERM
  print "test-bundles: phase of ${#pids} ended $(( $(date +%s) - t0 ))s"
}
opts=("$@")
phase $shards
phase $later
fail=0
for i in {1..${#names}}; do
  print "test-bundles: shard ${names[$i]} rc=${rcs[$i]}"
  cat $prefix.${names[$i]}.txt
  (( rcs[$i] )) && fail=1
done
print "test-bundles: done rc=$fail $(( $(date +%s) - t0 ))s"
exit $fail
