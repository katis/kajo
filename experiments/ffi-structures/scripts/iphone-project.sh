#!/bin/zsh
# Piece 1 on the iPhone, the project: a Sample as `kajo new` writes it
# (KAJO_FOREIGN: NO) that carries the trial seam and libffi's own sources and
# prints the trial's lines before it opens; and a plain Sample to put back.
#   iphone-project.sh <kajo> <checkout with its Prebuilt/> <build dir>
set -euo pipefail
E=${0:A:h:h} root=${0:A:h:h:h:h} kajo=$1 checkout=$2 out=$3
team=$(sed -n 's/^TEAM=${TEAM:-\(.*\)}$/\1/p' $root/scripts/device.sh)
for d in trial plain; do
  rm -rf $out/$d && mkdir -p $out/$d
  (cd $out/$d && $kajo new Sample --platforms iOS --bundle-id dev.katajamaki.kajo.sample --team $team --kajo $checkout) > $out/new-$d.log 2>&1
done
p=$out/trial/Sample
mkdir -p $p/Trial
cp $E/seam/trial_seam.c $E/seam/functions.c $E/seam/direct.c $E/seam/structures.h $E/seam/Layout.swift $E/seam/SeamTrial.swift $p/Trial/
cp -R $E/seam/include $p/Trial/include
F=$root/Sources/CFFI
python3 -I - $p $F <<'P'
import sys
p, F = sys.argv[1:]
def edit(path, a, b):
    t = open(path).read(); assert t.count(a) == 1, (path, a); open(path, "w").write(t.replace(a, b))
files = "".join(f"\n      - path: {F}/libffi/src/{f}\n        compilerFlags: -w" for f in ["prep_cif.c", "types.c", "closures.c", "tramp.c", "aarch64/ffi.c", "aarch64/sysv.S"])
edit(p + "/project.yml", "    sources: [Sources]\n", f"    sources:\n      - Sources\n      - path: Trial\n        excludes: [include]{files}\n")
edit(p + "/project.yml", "        PRODUCT_MODULE_NAME: Sample\n", f"""        PRODUCT_MODULE_NAME: Sample
        USE_HEADERMAP: NO
        HEADER_SEARCH_PATHS: $(PROJECT_DIR)/Trial/include {F}/made {F}/libffi/include {F}/libffi/src/aarch64
        SWIFT_INCLUDE_PATHS: $(PROJECT_DIR)/Trial/include
""")
edit(p + "/Sources/App.swift", "    static func main() {\n", """    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        for l in structureTrialLines() { print("mode=app run=structures \\(l)") }
""")
edit(p + "/Sources/App.swift", "import KajoApp\n", "import Darwin\nimport KajoApp\n")
P
(cd $p && xcodegen generate --quiet)
print "projects: $p, $out/plain/Sample"
