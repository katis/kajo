#!/bin/zsh
# Trial T4: the table of C functions written with no C compiler, linked for
# the Mac and for iOS under -dead_strip.
#   t4-links.sh <foreign_table> <outdir>
# clang here is the linker's driver (and makes main.o, which stands for the
# app's own object); the table's object is foreign_table's.
set -uo pipefail
ft=$1 out=$2; mkdir -p $out; cd $out
print 'int main(void) { return 0; }' > main.c
typeset -A triple sdk clangt
triple=(mac arm64-apple-macosx15.0 ios arm64-apple-ios18.0)
clangt=(mac arm64-apple-macos15.0 ios arm64-apple-ios18.0)
sdk=(mac macosx ios iphoneos)
print "ld: $(xcrun ld -v 2>&1 | head -1)"
link() { # <platform> <tag> <args...>: link, then the section, the binds, the libraries
  local p=$1 tag=$2; shift 2
  local exe=$p-$tag
  rm -f $exe
  xcrun --sdk ${sdk[$p]} clang -target ${clangt[$p]} -O2 -dead_strip "$@" main-$p.o -o $exe > $exe.log 2>&1
  local rc=$?
  print "$p $tag: rc=$rc section=$(otool -l $exe 2>/dev/null | grep -c 'sectname __kajo_ffi$') binds=[$(xcrun dyld_info -fixups $exe 2>/dev/null | awk '/__kajo_ffi/ {print $NF}' | tr '\n' ' ')] libraries=[$(otool -L $exe 2>/dev/null | tail -n +2 | awk '{print $1}' | tr '\n' ' ')]"
  [[ -s $exe.log ]] && sed 's/^/    /' $exe.log
  return 0
}
for p in mac ios; do
  t=${triple[$p]}
  xcrun --sdk ${sdk[$p]} clang -target ${clangt[$p]} -O2 -c main.c -o main-$p.o || exit 1
  $ft table-$p.o $t crc32 getpid
  $ft table-$p-unused.o $t --no-used crc32 getpid
  $ft table-$p-missing.o $t crc32 kajo_no_such_function_anywhere
  $ft table-$p-lib.o $t --link -lz crc32 getpid
  $ft table-$p-fw.o $t --link -framework,Security SecRandomCopyBytes
  $ft table-$p-both.o $t --names --link -lz --link -framework,Security crc32 getpid SecRandomCopyBytes
  $ft table-$p-badlib.o $t --link -lkajo-no-such-library getpid
  print "$p object: $(vtool -show-build table-$p.o | awk '/platform|minos/ {printf "%s=%s ", $1, $2}') undefined=[$(nm -u table-$p.o | tr '\n' ' ')]"
  link $p table table-$p.o -lz
  link $p control-no-used-mark table-$p-unused.o -lz
  link $p no-lz table-$p.o
  link $p missing table-$p-missing.o -lz
  print "$p request: $(otool -l table-$p-lib.o | grep -A4 LC_LINKER_OPTION | tr -s ' \n' ' ')"
  print "$p request: $(otool -l table-$p-fw.o | grep -A5 LC_LINKER_OPTION | tr -s ' \n' ' ')"
  link $p request-library table-$p-lib.o
  link $p request-framework table-$p-fw.o
  link $p request-both table-$p-both.o
  link $p request-missing-library table-$p-badlib.o
  # The product's shape: an archive, force-loaded (KAJO_NATIVE_LDFLAGS_YES).
  xcrun libtool -static -o libtable-$p.a table-$p-both.o 2>&1 | sed 's/^/    /'
  link $p archive-force-load -Wl,-force_load,libtable-$p.a
done
print "run mac-request-both: rc=$(./mac-request-both; print $?)"
# The edited object read back by three readers.
for t in "otool -l" "nm" "xcrun objdump --macho --all-headers"; do print "$t: rc=$(${=t} table-mac-both.o > /dev/null 2>&1; print $?)"; done
