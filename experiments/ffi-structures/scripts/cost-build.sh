#!/bin/zsh
# Piece 3's builds, aligned: the start commit's `kajo` as it is, and
# `structcost`, whose KajoVM is that commit's with cost/StructCall.swift
# beside its files (none of them changed; the script says so).
#   cost-build.sh <commit> <build dir>
set -eu
E=${0:A:h:h} root=${0:A:h:h:h:h} commit=$1 out=$2
F=(-c release -Xswiftc -enable-testing -Xswiftc -Xllvm -Xswiftc -align-all-nofallthru-blocks=5 -Xswiftc -Xllvm -Xswiftc -align-loops=32)
rm -rf $out/tree && mkdir -p $out/tree
git -C $root archive $commit | tar -x -C $out/tree
cd $out/tree
swift build $F --product kajo --scratch-path $out/kajo-build > $out/kajo-build.log 2>&1
cp $out/kajo-build/release/kajo $out/kajo
cp $E/cost/StructCall.swift Sources/KajoVM/
diff -rq $root/Sources/KajoVM Sources/KajoVM || true
mkdir -p Sources/structcost Sources/StructureTrial/include Sources/CostFunctions
cp $E/cost/main.swift $E/seam/Layout.swift Sources/structcost/
cp $E/seam/*.c $E/seam/structures.h Sources/StructureTrial/
cp $E/seam/include/* Sources/StructureTrial/include/
cp -R $E/cost/functions/ Sources/CostFunctions/
python3 -I - <<'P'
t = open("Package.swift").read()
a = '        // Headless command line: boot an image'
assert t.count(a) == 1
t = t.replace(a, '''        .target(name: "StructureTrial", dependencies: ["CFFI"], publicHeadersPath: "include",
                cSettings: [.headerSearchPath("../CFFI/made"), .headerSearchPath("../CFFI/libffi/include"), .headerSearchPath("../CFFI/libffi/src/aarch64")]),
        .target(name: "CostFunctions", publicHeadersPath: "include"),
        .executableTarget(name: "structcost", dependencies: ["KajoVM", "StructureTrial", "CostFunctions"],
                          linkerSettings: [.unsafeFlags(["-Xlinker", "-export_dynamic"])]),
''' + a)
open("Package.swift", "w").write(t)
P
swift build $F --product structcost --scratch-path $out/cost-build > $out/cost-build.log 2>&1
cp $out/cost-build/release/structcost $out/structcost
# The functions for `kajo run`, found by the path the binding class names.
clang -O2 -dynamiclib $E/cost/functions/functions.c -o $out/libcost.dylib
rm -rf $out/smalltalk && cp -R $E/cost/smalltalk $out/smalltalk
sed -i '' "s#@LIB@#$out/libcost.dylib#" $out/smalltalk/CostC.class.st
$out/kajo build-image kernel $out/smalltalk -o $out/cost.img
for b in kajo structcost; do print "$b $(shasum -a 256 $out/$b | cut -c1-16)"; done
