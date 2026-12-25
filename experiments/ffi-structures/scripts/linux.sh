#!/bin/zsh
# Pieces 1 and 2 in the Linux container, as scripts/linux.sh runs one: no
# network, the repository read-only, one build directory, removed after.
#   linux.sh <build dir>
set -u
root=${0:A:h:h:h:h} out=$1 name=kajo-linux-structures-$$
mkdir -p $out
trap 'docker rm -f $name > /dev/null 2>&1' EXIT INT TERM
gtimeout -k 30 900 docker run --rm --network none --name $name -v $root:/src:ro -v $out:/build -w /build swift:6.4.4 bash -c '
  E=/src/experiments/ffi-structures/scripts
  echo "== layouts"; $E/layouts.sh /src /build/layouts; echo "layouts rc=$?"
  echo "== seam"; $E/seam.sh /src /build/seam; echo "seam rc=$?"
  echo "== seam, address sanitizer"; $E/seam.sh /src /build/asan 1000000 | tail -2; echo "asan rc=$?"' < /dev/null
