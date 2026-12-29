#!/bin/zsh
# Calling C from apps, part 4 (docs/modules/ffi-apps.md): a generated app
# whose KAJO_FOREIGN is YES, launched once in Debug and once in Release on
# one attached device through scripts/device.sh; what each launch's calls of
# C answered is read from its `c-probe` line (scripts/foreign-probe.sh).
# Afterwards the plain Sample (KAJO_FOREIGN: NO, Release) is installed again,
# whatever failed. The weekly run's foreign-<device> gate.
#
#   scripts/foreign-device.sh <udid> <outdir>
#
# KAJO_CHECKOUT names a checkout with its Prebuilt/ (scripts/dist.sh checkout)
# in place of one made from the working tree. Only the Sample's bundle
# identifier is used. A build that waits on a prompt is ended by device.sh's
# own bound, and no launch follows it. Exit status: 0 both launches answered as wanted and the
# plain Sample is back, 1 otherwise.
set -uo pipefail
root=${0:A:h:h}
export DEVICE=${1:?<udid> <outdir>}
out=${2:?<udid> <outdir>}
mkdir -p $out
out=${out:A}
work=$(mktemp -d)
trap 'rm -rf $work' EXIT
fail=0
print "foreign-device: $DEVICE, $(date '+%F %T')"
ck=${KAJO_CHECKOUT:-$work/kajo-checkout}
if [[ -z ${KAJO_CHECKOUT:-} ]]; then
  $root/scripts/dist.sh checkout $ck > $out/checkout.log 2>&1 || { tail -5 $out/checkout.log; print "foreign-device: FAILED the checkout did not build"; exit 1; }
fi
swift build --package-path $root --product kajo > $out/kajo-build.log 2>&1 || { print "foreign-device: FAILED kajo did not build"; exit 1; }
kajo=$(swift build --package-path $root --product kajo --show-bin-path)/kajo
project() {  # <dir>: a Sample for iOS
  mkdir -p $1 && (cd $1 && $kajo new Sample --platforms iOS --bundle-id dev.katajamaki.kajo.sample --team BDN6M642M2 --kajo $ck) > $out/new-${1:t}.log 2>&1 \
    || { cat $out/new-${1:t}.log; print "foreign-device: FAILED kajo new"; exit 1; }
}
project $work/plain
project $work/calls
proj=$work/calls/Sample
sed -i '' 's/^    KAJO_FOREIGN: NO$/    KAJO_FOREIGN: YES/' $proj/project.yml
$root/scripts/foreign-probe.sh $proj
(cd $proj && xcodegen generate --quiet) || { print "foreign-device: FAILED xcodegen"; exit 1; }
export SCHEME=Sample-iOS PRODUCT=Sample BUNDLE=dev.katajamaki.kajo.sample
missing="the function 'kajo_no_such_function' is not in this app's table"
nowhere="ForeignError: .*kajo_no_such_function.*"
for config in Debug Release; do
  export PROJECT=$proj/Sample.xcodeproj CONFIG=$config DD=$work/dd-$config
  $root/scripts/device.sh build > $out/build-$config.txt 2>&1
  rc=$?
  cat $out/build-$config.txt
  cp $DD-build.log $out/build-$config.log 2> /dev/null
  $root/scripts/plain-log.sh $DD-build.log > $DD-build.log.plain || { print "$config: FAILED the log cannot be read ($DD-build.log), build rc=$rc"; fail=1; break }
  print "$config: build rc=$rc warnings=$(grep -E '^/.*: warning:' $DD-build.log.plain | sort -u | wc -l | tr -d ' ')"
  (( rc == 0 )) || { print "$config: FAILED the build or the install"; fail=1; break }
  TIMEOUT=90 $root/scripts/device.sh run $out/launch-$config.txt kajo-frames=3
  said=$(tr -d '\r' < $out/launch-$config-console.log | sed -n 's/^transcript: c-probe //p' | tail -1)
  print -r -- "$config: ${said:-no c-probe line}"
  sed "s/^/$config: /" $out/launch-$config.txt
  # A Debug app looks a test class's function up by name and finds none.
  want="^whyNot=\\[nil\\] getpid=\\[[1-9][0-9]*\\] crc32=\\[891568578\\] test=\\[$([[ $config == Release ]] && print -r -- "ForeignError: $missing" || print -r -- $nowhere)\\]\$"
  print -r -- "$said" | grep -qE -- "$want" || { print "$config: FAILED the app does not call C as wanted"; fail=1 }
done
export PROJECT=$work/plain/Sample/Sample.xcodeproj CONFIG=Release DD=$work/dd-plain
$root/scripts/device.sh build > $out/plain.txt 2>&1 && print "the plain Sample is installed again: $(cat $out/plain.txt)" \
  || { cat $out/plain.txt; print "foreign-device: FAILED the plain Sample is not installed again"; fail=1 }
[[ $fail == 0 ]] && print "foreign-device: ok" || print "foreign-device: FAILED"
exit $fail
