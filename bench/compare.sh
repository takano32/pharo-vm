#!/bin/bash
# One runner: the VM as the project has it (again) and the VM with the change (fix).
#   compare.sh <dir with the VMs> <out dir>
# First the two programs that show the error, then full collections (collect.st) and the nine small tasks, in turns.
set -eu
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); B=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d)
lscpu > "$OUT/lscpu.txt"
gcc -O2 -shared -fPIC -o "$W/pctime.so" "$B/pctime.c"
mkdir "$W/image"; curl -fsSL -o "$W/i.zip" https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip
unzip -q "$W/i.zip" -d "$W/image"; mv "$W"/image/*.image "$W/image/Pharo.image"; mv "$W"/image/*.changes "$W/image/Pharo.changes"
run() {   # <arm> <log without .log> <job>; ZONE: the size of the code zone, when not the default
  local d=$VMS/$1/lib log=$2 r=$W/run
  case $3 in
    stale-*) set -- st --quit "$B/$3.st" ;;
    collect) set -- st --quit "$B/collect.st" ;;
    nine) set -- st --quit "$B/nine-bench.st" 80 20 ;;
    *) set -- st --quit "$B/jobs-pharo.st" "$OUT/maps" $3 ;;
  esac
  rm -rf "$r"; mkdir -p "$r" "$OUT/maps"; cp "$W/image/Pharo.image" "$W/image/Pharo.changes" "$r/"; ln -s "$W"/image/*.sources "$r/"
  ( cd "$r"; env LD_LIBRARY_PATH="$d" SQUEAK_PLUGINS="$d" PCTIME_OUT="$log.samples" LD_PRELOAD="$W/pctime.so" timeout 900 "$d/pharo" --headless ${ZONE:+--codeSize=$ZONE} Pharo.image --no-default-preferences "$@" ) > "$log.log" 2>&1 < /dev/null || echo "ended with $?" | tee -a "$log.log"
}
mkdir "$W/p14"; (cd "$W/p14"; wget -q -O - https://get.pharo.org/64/140 | bash; mv *.image Pharo.image 2>/dev/null || true; mv *.changes Pharo.changes 2>/dev/null || true) > /dev/null 2>&1; ls "$W/p14"
for a in again fix; do
  run $a "$OUT/stale-ordinary:$a-1" stale-ordinary
  mv "$W/image" "$W/p15"; mv "$W/p14" "$W/image"; run $a "$OUT/stale-smoke-tests:$a-1" stale-smoke-tests; mv "$W/image" "$W/p14"; mv "$W/p15" "$W/image"
done
tail -n 20 "$OUT"/stale-*.log
for r in $(seq "${ROUNDS:-30}"); do
  for a in $(shuf -e again fix); do run $a "$OUT/collect:$a-$r" collect; [ $r -gt 8 ] || run $a "$OUT/nine:$a-$r" nine; done
done
rm -rf "$OUT/maps"; cd "$OUT"; tar -czf samples.tar.gz *.samples; rm -f *.samples; for f in *:*; do mv "$f" "${f/:/@}"; done
