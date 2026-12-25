#!/bin/zsh
# Piece 1 on the iPhone, the run: the trial Sample built, installed and
# launched once, then the plain Sample installed again whatever failed.
#   iphone.sh <build dir of iphone-project.sh> <out dir>
set -uo pipefail
root=${0:A:h:h:h:h} b=$1 out=$2
mkdir -p $out
export SCHEME=Sample-iOS PRODUCT=Sample BUNDLE=dev.katajamaki.kajo.sample CONFIG=Release
export PROJECT=$b/trial/Sample/Sample.xcodeproj DD=$b/dd-trial
if $root/scripts/device.sh build > $out/build.txt 2>&1 < /dev/null; then
  TIMEOUT=90 $root/scripts/device.sh run $out/launch.txt kajo-frames=3 < /dev/null
  print "launch rc=$?"
fi
cat $out/build.txt
export PROJECT=$b/plain/Sample/Sample.xcodeproj DD=$b/dd-plain
$root/scripts/device.sh build > $out/plain.txt 2>&1 < /dev/null; print "the plain Sample: rc=$? $(cat $out/plain.txt)"
