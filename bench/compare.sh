#!/bin/bash
# One runner: the same work with code zones of several sizes, in turns, ROUNDS times.
#   compare.sh <dir with the VMs> <out dir>
# An arm is <VM>-<size>: again = the VM as the project has it, fix = with the three repairs (vm/fix.patch), lazy = fix without
# the filling of the whole zone with stop instructions at the start (vm/lazy.patch).  "default" gives no --codeSize.
# ide = browsers, then saving, then recompiling in one session, so that the later ones find the zone full.
set -eu
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); B=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d)
lscpu > "$OUT/lscpu.txt"; cat /sys/kernel/mm/transparent_hugepage/enabled > "$OUT/thp.txt"
gcc -O2 -shared -fPIC -o "$W/pctime.so" "$B/pctime.c"; gcc -O2 -shared -fPIC -o "$W/memory.so" "$B/memory.c"
mkdir "$W/image"; curl -fsSL -o "$W/i.zip" https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip
unzip -q "$W/i.zip" -d "$W/image"; mv "$W"/image/*.image "$W/image/Pharo.image"; mv "$W"/image/*.changes "$W/image/Pharo.changes"
run() {   # <arm> <job> <round>
  local d=$VMS/${1%-*}/lib zone=${1##*-} log="$OUT/$2@$1-$3" r=$W/run
  [ $zone = default ] && zone= || zone=--codeSize=$zone
  if [ $2 = start ]; then python3 "$B/start.py" 20 "$W/memory.so" "$W/image" "$d/pharo" $zone > "$log.log"; return; fi
  case $2 in
    nine) set -- st --quit "$B/nine-bench.st" 40 20 ;;
    collect) set -- st --quit "$B/collect.st" ;;
    ide) set -- st --quit "$B/jobs-pharo.st" "$OUT/maps" browser save compiler ;;
    *) set -- st --quit "$B/jobs-pharo.st" "$OUT/maps" $2 ;;
  esac
  rm -rf "$r"; mkdir -p "$r" "$OUT/maps"; cp "$W/image/Pharo.image" "$W/image/Pharo.changes" "$r/"; ln -s "$W"/image/*.sources "$r/"
  ( cd "$r"; env LD_LIBRARY_PATH="$d" SQUEAK_PLUGINS="$d" PCTIME_OUT="$log.samples" MEMORY_OUT="$log.memory" LD_PRELOAD="$W/pctime.so:$W/memory.so" timeout 900 "$d/pharo" --headless $zone Pharo.image --no-default-preferences "$@" ) > "$log.log" 2>&1 < /dev/null || echo "ended with $?" | tee -a "$log.log"
}
python3 "$B/start.py" 3 "$W/memory.so" "$W/image" "$VMS/fix/lib/pharo"
for r in $(seq "${ROUNDS:-2}"); do
  for a in $(shuf -e fix-default fix-2m fix-4m fix-8m fix-16m); do
    for job in start browser save compiler ide tests collect nine; do run $a $job $r; done
  done
  for a in $(shuf -e lazy-default lazy-4m lazy-8m lazy-16m again-default again-4m again-8m); do
    for job in start ide; do run $a $job $r; done
  done
done
rm -rf "$OUT/maps"; cd "$OUT"; tar -czf samples.tar.gz *.samples; rm -f *.samples
