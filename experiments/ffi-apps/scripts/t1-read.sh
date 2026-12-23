#!/bin/zsh
# Trial T1: each slice's symbols, the import KajoForeign's interface shows,
# and a client compiled and linked against the prebuilt frameworks, by the
# compiler that built them and by PATH's swiftly toolchain (which reads the
# textual interface).      t1-read.sh <checkout> <outdir>
set -uo pipefail
ck=$1 out=$2; mkdir -p $out; pb=$ck/Prebuilt
for s in $pb/CFFI.xcframework/*/CFFI.framework(N); do
  print "CFFI ${${s:h}:t}: _ffi_call=$(nm $s/CFFI 2>/dev/null | grep -c ' T _ffi_call$') _kajo_ffi_call=$(nm $s/CFFI 2>/dev/null | grep -c ' T _kajo_ffi_call$') bytes=$(stat -Lf %z $s/CFFI) headers=$(find -L $s -name '*.h' -o -name '*.modulemap' | wc -l | tr -d ' ') $(otool -l $s/CFFI | awk '/platform/ {print "platform=" $2; exit}')"
done
for s in $pb/KajoForeign.xcframework/*/KajoForeign.framework(N); do
  i=$(find -L $s -name '*.swiftinterface' ! -name '*private*' ! -name '*package*' | head -1)
  print "KajoForeign ${${s:h}:t}: bytes=$(stat -Lf %z $s/KajoForeign) undefined_kajo_ffi=$(nm -u $s/KajoForeign 2>/dev/null | grep -c _kajo_ffi_) interface_imports=[$(grep -E '^(@.* )?(public |internal )?import ' $i | tr '\n' ';')]"
done
cat > $out/client.swift <<'S'
import KajoForeign
import KajoVM
let engine = KajoForeign.engine
let config = ForeignConfig(engine: engine)
print("client: engine prepared a signature:", unsafe engine.prepare([7], 7) != nil, config.refusal ?? "no refusal")
S
F=(); for m in KajoVM KajoForeign CFFI; do F+=(-F $pb/$m.xcframework/macos-arm64); done
for who in "xcrun --sdk macosx swiftc" swiftc; do
  tag=${${who##* }}-$([[ $who == xcrun* ]] && print xcode || print path)
  ${=who} -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos15.0 -swift-version 6 $F -framework KajoForeign -framework CFFI -framework KajoVM \
    -module-cache-path $out/mc-$tag $out/client.swift -o $out/client-$tag > $out/client-$tag.log 2>&1
  print "client by $tag: rc=$? $([[ -x $out/client-$tag ]] && $out/client-$tag)"
  grep -E 'error|warning' $out/client-$tag.log | sort -u | head -4 | sed 's/^/    /'
done
