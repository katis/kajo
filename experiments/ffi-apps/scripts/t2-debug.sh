#!/bin/zsh
# Trial T2: one launch of the Mac Debug app, two bindings compiled into it
# over the protocol and called.   t2-debug.sh <Sample.app> <kajo> <out> [kajo-foreign=on|none]
# The token goes from the app's own file into a targets file of mode 0600
# in a directory removed at the end; it is printed nowhere.
set -uo pipefail
app=$1 kajo=$2 out=$3; shift 3
t=$(mktemp -d) && chmod 700 $t; trap 'kill $pid 2>/dev/null; rm -rf $t' EXIT
gtimeout 120 $app/Contents/MacOS/Sample "$@" > $out.console 2>&1 < /dev/null & pid=$!
i=0; while (( i++ < 150 )) && ! grep -q '^serving=tcp' $out.console; do sleep 0.2; done
port=$(sed -n 's/^serving=tcp port=\([0-9]*\).*/\1/p' $out.console | head -1)
[[ -n $port ]] || { print "no serving line"; exit 1; }
(umask 077; printf 'app\ttcp://127.0.0.1:%s\t%s\n' $port "$(cat "$HOME/Library/Application Support/dev.katajamaki.kajo.sample/kajo-pairing-token")" > $t/targets)
export KAJO_TARGETS=$t/targets
k() { gtimeout 60 $kajo "$@" 2>&1 | tr -s ' \n' ' ' | cut -c1-260; print; }
{
  print "launch: $* $(grep -m1 'run=foreign' $out.console)"
  print -n "Foreign whyNot -> "; k eval --target app 'Foreign whyNot'
  for c in OverC OverZ; do print -n "define $c -> "; k request --target app class.define "{\"name\": \"$c\", \"superclass\": \"Object\"}"; done
  print -n "compile -> "; k compile --target app OverC --side class --source $'library\n\t<library: \'\'>'
  print -n "compile -> "; k compile --target app OverC --side class --source $'getpid ^<Int32>\n\t<cfunction: \'getpid\'>'
  print -n "compile -> "; k compile --target app OverZ --side class --source $'library\n\t<library: \'z\' macOS: \'libz.dylib\' linux: \'libz.so.1\'>'
  print -n "compile -> "; k compile --target app OverZ --side class --source $'crc32: crc <UInt64> bytes: buf <ByteArray> length: n <UInt32> ^<UInt64>\n\t<cfunction: \'crc32\'>\n\t<length: #n of: #buf>'
  one() { print -n "$1 -> "; k eval --target app "[$1] on: Error do: [:e | e class name , ': ' , e messageText]"; }
  one "OverC getpid"; one "OverZ crc32: 0 bytes: 'abc' length: 3"
  grep '^transcript: trial' $out.console
} > $out 2>&1
grep -E 'whyNot|OverC getpid|OverZ crc32|launch:' $out
