#!/bin/bash
# Piece 1 on this machine (the Mac, or inside the Linux container): the trial
# seam over the repository's libffi, with SwiftPM left out.
#   seam.sh <repository> <build dir> [rounds of random bytes, under ASan]
set -eu
root=$1 out=$2 rounds=${3:-}
E=$root/experiments/ffi-structures/seam F=$root/Sources/CFFI
mkdir -p $out
C="-O1 -g -Wall -Wextra -I$F/made -I$F/libffi/include -I$F/libffi/src/aarch64 -I$E/include"
S=""
[ -n "$rounds" ] && { C="$C -fsanitize=address"; S="-sanitize=address"; }
cd $out
for f in $E/trial_seam.c $E/functions.c $E/direct.c; do clang $C -c $f -o $(basename $f .c).o; done
# libffi's own files, with its warnings left to it.
for f in prep_cif types closures tramp aarch64/ffi; do clang $C -w -c $F/libffi/src/$f.c -o ffi_$(basename $f).o; done
clang $C -c $F/libffi/src/aarch64/sysv.S -o ffi_sysv.o
swiftc -O $S -swift-version 6 -I $E/include $E/Layout.swift $E/SeamTrial.swift $E/main.swift *.o -o seam
./seam $rounds
