#!/bin/zsh
# The trials' Sample: `kajo new` over the scratch checkout, the trial's
# three classes added to src/, and open's last line asking for the report.
#   make-project.sh <checkout> <directory for Sample>
set -uo pipefail
here=${0:A:h:h} ck=${1:A} dir=$2
mkdir -p $dir && cd $dir && rm -rf $dir/Sample
"$ck/Prebuilt/bin/kajo" new Sample --bundle-id dev.katajamaki.kajo.sample --team BDN6M642M2 --kajo "$ck" || exit 1
cp $here/sample/*.class.st Sample/src/
python3 -I - Sample/src/SampleApp.class.st <<'P'
import sys
p = sys.argv[1]; t = open(p).read(); a = "\tUIEventLoop start\n"
assert t.count(a) == 1
open(p, "w").write(t.replace(a, "\t[TrialC report] fork.\n" + a))
P
