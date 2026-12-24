#!/bin/zsh
# The seeded build and its tests (docs/modules/seeded-scheduler.md, part
# 7; `just seeded`, a gate of the core tier and of the weekly run): builds
# the package with -DKAJO_SEEDED in a scratch path of its own (release,
# -enable-testing), runs the seeded suites (the toys, the smallest VM, the
# random programs under seeds, the variants), then builds the default
# release `kajo` and checks that it holds no symbol of the seeded
# scheduler. Exit status 1 when a build fails, a test fails, the suites
# ran no test, or the default binary names the scheduler.
#   scripts/seeded.sh          KAJO_SEEDED_SCRATCH moves the seeded build
#                              (.build/seeded), KAJO_SEEDED_DEFAULT the
#                              default one (.build/seeded-default-check)
set -uo pipefail
root=${0:A:h:h}
cd $root
scratch=${KAJO_SEEDED_SCRATCH:-.build/seeded}
dscratch=${KAJO_SEEDED_DEFAULT:-.build/seeded-default-check}
F=(-c release -Xswiftc -enable-testing -Xswiftc -DKAJO_SEEDED --scratch-path $scratch)
t0=$(date +%s)
print "seeded: swift $(swift --version 2>&1 | head -1)"
swift build $F --build-tests || { print "seeded: FAIL: the seeded build"; exit 1 }
t1=$(date +%s)
print "seeded: build $(( t1 - t0 ))s"
log=$scratch/seeded-tests.txt
# Under `script` so the output is not held in blocks. `script` refuses a
# standard input that is a socket, as a background shell's is: it gets
# /dev/null (docs/modules/soak-wrong-answer.md, item 4).
script -q $log swift test $F --skip-build --filter 'Seeded(Toy|VM|Variant|Word)Tests' < /dev/null > /dev/null
rc=$?
t2=$(date +%s)
grep -E '^seeded |Test run with|✘' $log
print "seeded: tests $(( t2 - t1 ))s rc=$rc"
passed=$(grep -cE 'Test run with [0-9]+ tests? in [0-9]+ suites? passed' $log)
[[ $rc == 0 && $passed == 1 ]] || { print "seeded: FAIL: the seeded suites (rc=$rc, passed lines $passed)"; exit 1 }
grep -q 'Test run with 0 tests' $log && { print "seeded: FAIL: no seeded test ran"; exit 1 }
# The default build holds no symbol of the scheduler.
swift build -c release --product kajo --scratch-path $dscratch > $dscratch.log 2>&1 || { print "seeded: FAIL: the default build"; exit 1 }
bin=$dscratch/release/kajo
n=$(nm -a $bin | grep -cE '[Ss]eeded(Thread|Scheduler|MutexState|CondState|HeapWord|HeapByte|VMWord|Point|Strategy|Options|Outcome)|6Seeded|seeded(ThreadMain|Refuses|Caller|Now|Key)')
t3=$(date +%s)
print "seeded: default kajo $(nm -a $bin | wc -l | tr -d ' ') symbols, $n of the seeded scheduler ($(( t3 - t2 ))s)"
[[ $n == 0 ]] || { print "seeded: FAIL: the default kajo names the seeded scheduler"; exit 1 }
print "seeded: ok in $(( t3 - t0 ))s"
