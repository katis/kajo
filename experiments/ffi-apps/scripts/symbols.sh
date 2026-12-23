#!/bin/zsh
# symbols.sh <tag> <binary>: bytes and new-check's two counts, with KajoVM's as the control.
b=$2
print "$1: binary_bytes=$(stat -f %z $b) ffi=$(nm $b 2>/dev/null | grep -c -E ' _(ffi_call|ffi_prep_cif|kajo_ffi_[a-z]+)$') KajoForeign=$(nm $b 2>/dev/null | grep -c '[0-9]KajoForeign') KajoVM=$(nm $b 2>/dev/null | grep -c '[0-9]KajoVM') $(vtool -show-build $b 2>/dev/null | awk '/platform/ {print "platform=" $2; exit}')"
