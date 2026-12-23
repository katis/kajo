#!/bin/zsh
# Trial T5: one link per binding of a list `kajo bindings <image>` wrote (a
# scratch command, patches/t5-bindings.diff), for the Mac and for iOS, then
# the whole list and the whole list without the ones that failed.
#   t5-link-each.sh <foreign_table> <bindings.txt> <outdir>
# The library's request is -l<the pragma's first name>, none when empty.
set -uo pipefail
ft=$1 list=${2:A} out=$3; mkdir -p $out; cd $out
print 'int main(void) { return 0; }' > main.c
typeset -A triple clangt sdk; triple=(mac arm64-apple-macosx15.0 ios arm64-apple-ios18.0)
clangt=(mac arm64-apple-macos15.0 ios arm64-apple-ios18.0); sdk=(mac macosx ios iphoneos)
try() { # <platform> <object args...>: 1 when it links
  local p=$1; shift
  $ft one.o ${triple[$p]} "$@" > /dev/null || return 1
  xcrun --sdk ${sdk[$p]} clang -target ${clangt[$p]} -dead_strip main-$p.o one.o -o one > one.log 2>&1
}
typeset -A ok; bad=() all=() good=() req=() goodreq=()
for p in mac ios; do xcrun --sdk ${sdk[$p]} clang -target ${clangt[$p]} -c main.c -o main-$p.o; done
while IFS=$'\t' read -r method fn types lib; do
  base=$(print -r -- $lib | sed -E 's/^\["([^"]*)".*/\1/')
  a=(); [[ -n $base ]] && a=(--link -l$base)
  for p in mac ios; do try $p $a $fn && ok[$p]=links || ok[$p]="CANNOT ($(grep -m1 -oE '"_[A-Za-z0-9_]+", referenced|library .* not found' one.log))"; done
  print -r -- "$method|$fn|${base:-(the process)}|mac: ${ok[mac]}|ios: ${ok[ios]}"
  all+=($fn); req+=($a)
  if [[ ${ok[mac]} == links ]]; then good+=($fn); goodreq+=($a); else bad+=($fn); fi
done < $list
names=(${(u)all})
print "bindings=${#all} functions=${#names} cannot_link=${#bad} (${bad})"
for p in mac ios; do
  try $p $req ${(u)all}; print "$p whole list: rc=$? $(grep -c 'referenced from' one.log) undefined"
  try $p $goodreq ${(u)good}; print "$p without the ones that cannot link: rc=$? $(xcrun dyld_info -fixups one | grep -c __kajo_ffi) binds"
done
