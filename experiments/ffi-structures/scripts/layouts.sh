#!/bin/bash
# Piece 2 on this machine (the Mac, or inside the Linux container).
#   layouts.sh <repository> <build dir>
set -eu
E=$1/experiments/ffi-structures out=$2
mkdir -p $out
cd $out
clang -O1 -Wall -Wextra -c $E/layouts/facts.c -o facts.o
swiftc -O -swift-version 6 -I $E/layouts/include $E/seam/Layout.swift $E/layouts/main.swift facts.o -o layouts
./layouts
./layouts kinds > kinds.txt
./layouts asserts asserts.c
./layouts asserts-wrong asserts-wrong.c > /dev/null
check() {  # <name> <compiler and flags>...
  local name=$1; shift
  "$@" -fsyntax-only -I$E/layouts asserts.c 2> $name.err && echo "$name: every assert holds" || { echo "$name: FAILED"; head -5 $name.err; }
  "$@" -fsyntax-only -I$E/layouts asserts-wrong.c 2> $name-wrong.err && echo "$name: the wrong offset PASSED" \
    || echo "$name: with one offset moved: $(grep -c 'error:' $name-wrong.err) error, $(grep -o 'static assertion failed[^:]*: .*' $name-wrong.err | head -1)"
}
check here clang
if [ "$(uname)" = Darwin ]; then
  check ios xcrun --sdk iphoneos clang -target arm64-apple-ios18.0
  check ios-simulator xcrun --sdk iphonesimulator clang -target arm64-apple-ios18.0-simulator
  check macos-xcode xcrun --sdk macosx clang -target arm64-apple-macosx15.0
  xcrun --sdk iphoneos --show-sdk-version | sed 's/^/iphoneos SDK /'
fi
