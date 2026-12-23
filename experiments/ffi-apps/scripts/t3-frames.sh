#!/bin/zsh
# Trial T3: the first frame's time with and without the engine, <n> launches
# an arm (3 by default), the arms' order turned each round, every launch
# printed.          t3-frames.sh <work dir> <Debug|Release> [n]
w=$1 c=$2 n=${3:-3}
one() { # <arm> <round>
  local app=$w/dd-mac-$1-$c/Build/Products/$c/Sample.app out=$w/frames-$c-$1-$2.txt i=0
  gtimeout 40 $app/Contents/MacOS/Sample kajo-launch-report kajo-foreign=on > $out 2>&1 < /dev/null & local pid=$!
  while (( i++ < 150 )) && ! grep -q 'run=launch' $out; do sleep 0.2; done
  sleep 1; kill $pid 2>/dev/null; wait $pid 2>/dev/null
  print "$c engine=$1 round=$2 $(grep -m1 -oE 'handed=[01]' $out) $(grep -m1 -oE 'first_frame_ms=.*' $out) $(grep -oE 'step=(engine-chosen|runtime-made|app-opened) ms=[0-9.]+' $out | sed 's/step=//;s/ ms=/=/' | tr '\n' ' ')"
}
print "load at start: $(sysctl -n vm.loadavg)"
one YES warmup; one NO warmup
for r in {1..$n}; do if (( r % 2 )); then one NO $r; one YES $r; else one YES $r; one NO $r; fi; done
print "load at end: $(sysctl -n vm.loadavg)"
