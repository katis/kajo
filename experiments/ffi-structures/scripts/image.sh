#!/bin/zsh
# Piece 4: what the twenty layouts add to an image, a place at a time.
#   image.sh <kajo> <kernel dir> <kinds.txt> <build dir>
set -eu
E=${0:A:h:h} kajo=$1 kernel=$2 kinds=$3 out=$4
export KAJO_LOWER_LIB=${0:A:h:h:h:h}/.build/lower/release/libkajo_lower.dylib
mkdir -p $out
python3 -I $E/image/classes.py $kinds $out/src
print "structures: $(wc -l < $kinds | tr -d ' ')"
size() { $kajo build-image ${=3:-} -o $out/$1.img $kernel $out/src/$2 > $out/$1.log 2>&1 || { tail -3 $out/$1.log; return 1 }; stat -f %z $out/$1.img }
base=$(size release-plain plain --release)
print "release image, the classes alone: $base bytes"
# The try's own extension method is in `kinds` alone: weighed without it.
mv $out/src/kinds/UndefinedObject.extension.st $out/run.st
for f in kinds offsets symbols typed; do n=$(size release-$f $f --release); print "release $f: $n bytes, $(( n - base )) more"; done
none=$(size release-none none --release); one=$(size release-one one --release)
print "release one method for all: empty $none, with the kinds $one bytes, $(( one - none )) more (its source text among them)"
dev=$(size dev-plain plain)
n=$(size dev-typed typed)
print "development image: plain $dev, typed $n bytes, $(( n - dev )) more"
cp $out/run.st $out/src/kinds/UndefinedObject.extension.st
size release-run kinds --release > /dev/null
$kajo run $out/release-run.img --workers 1 --jit off 2>&1 | grep -oE "^stat keeps.*|image=[a-z]*|kajo:.*"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)/usr/lib
for f in plain kinds; do
  size release-$f $f "--release --test-classes $out/$f-tests.txt" > /dev/null
  $kajo foreign-table -L $sdk --target arm64-apple-ios18.0 --test-classes $out/$f-tests.txt -o $out/$f-table.o $out/release-$f.img > $out/$f-table.txt 2>&1 || true
  print "foreign-table of release-$f: $(grep -c '^C function\|error:' $out/$f-table.txt) lines, $(grep "^C function" $out/$f-table.txt | shasum | cut -c1-12)"
done
