#!/bin/zsh
# Trials T2 and T3: the Sample's Mac products with the engine (KAJO_FOREIGN=YES)
# and without (NO, the project's default), each from clean, and what each holds.
#   build-mac.sh <project dir> <work dir>
here=${0:A:h} proj=$1 w=$2
for on in YES NO; do for c in Debug Release; do
  $here/build.sh $proj $w/dd-mac-$on-$c $w/logs mac-$c-$on Sample-macOS $c KAJO_FOREIGN=$on
  $here/symbols.sh mac-$c-$on $w/dd-mac-$on-$c/Build/Products/$c/Sample.app/Contents/MacOS/Sample
done; done
