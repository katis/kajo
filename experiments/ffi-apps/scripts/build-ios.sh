#!/bin/zsh
# Trial T6: the Sample's iOS products with the engine, for a device
# (unsigned) and for a generic simulator. Debug's code is in the debug dylib.
#   build-ios.sh <project dir> <work dir>
here=${0:A:h} proj=$1 w=$2
for c in Debug Release; do for d in iphoneos iphonesimulator; do
  dest='generic/platform=iOS'; [[ $d == iphonesimulator ]] && dest+=' Simulator'
  $here/build.sh $proj $w/dd-ios-$c-$d $w/logs $d-$c-YES Sample-iOS $c -destination $dest CODE_SIGNING_ALLOWED=NO KAJO_FOREIGN=YES
  app=$w/dd-ios-$c-$d/Build/Products/$c-$d/Sample.app
  b=$app/Sample; [[ -e $app/Sample.debug.dylib ]] && b=$app/Sample.debug.dylib
  $here/symbols.sh "$d-$c-YES ${b:t}" $b
done; done
