#!/bin/bash
# One runner: the VM as the project has it (again) and the VM with the change (fix), each with the interpreter at four
# places (vm/build.sh), do the nine small tasks of nine-bench.st in turns, ROUNDS times.
#   compare.sh <dir with the VMs> <out dir>
set -eu
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); B=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d)
lscpu > "$OUT/lscpu.txt"
gcc -O2 -shared -fPIC -o "$W/pctime.so" "$B/pctime.c"
mkdir "$W/image"; curl -fsSL -o "$W/i.zip" https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip
unzip -q "$W/i.zip" -d "$W/image"; mv "$W"/image/*.image "$W/image/Pharo.image"; mv "$W"/image/*.changes "$W/image/Pharo.changes"
run() {   # <arm> <log without .log> <job>; ZONE: the size of the code zone, when not the default
  local d=$VMS/$1/lib log=$2 r=$W/run
  case $3 in
    nine) set -- st --quit "$B/nine-bench.st" 80 20 ;;
    *) set -- st --quit "$B/jobs-pharo.st" "$OUT/maps" $3 ;;
  esac
  rm -rf "$r"; mkdir -p "$r" "$OUT/maps"; cp "$W/image/Pharo.image" "$W/image/Pharo.changes" "$r/"; ln -s "$W"/image/*.sources "$r/"
  ( cd "$r"; env LD_LIBRARY_PATH="$d" SQUEAK_PLUGINS="$d" PCTIME_OUT="$log.samples" LD_PRELOAD="$W/pctime.so" timeout 900 "$d/pharo" --headless ${ZONE:+--codeSize=$ZONE} Pharo.image --no-default-preferences "$@" ) > "$log.log" 2>&1 < /dev/null || echo "ended with $?" | tee -a "$log.log"
}
for r in $(seq "${ROUNDS:-12}"); do
  for n in $(shuf -e 0 16 32 48); do
    for a in $([ $((r % 2)) = 0 ] && echo again fix || echo fix again); do run $a-at$n "$OUT/nine:$a-at$n-$r" nine; done
  done
done
rm -rf "$OUT/maps"; cd "$OUT"; tar -czf samples.tar.gz *.samples; rm -f *.samples; for f in *:*; do mv "$f" "${f/:/@}"; done
