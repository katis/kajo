#!/bin/zsh
# Trial T2: one launch of a Mac Release app, its report on the console.
#   t2-release.sh <Sample.app> <out>
gtimeout 30 $1/Contents/MacOS/Sample kajo-foreign=on > $2 2>&1 < /dev/null & pid=$!
i=0; while (( i++ < 100 )) && ! grep -q 'by path' $2; do sleep 0.2; done
kill $pid 2>/dev/null; grep -E 'run=(foreign|engine)|^transcript: trial' $2
