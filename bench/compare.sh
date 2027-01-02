#!/bin/bash
# One runner: the VM as the project has it (up), the same with its C generated anew (again) and the VM with the change (fix).
#   compare.sh <dir with up/, again/ and fix/> <out dir>
# The jobs in turns, ROUNDS times: the nine small tasks of nine-bench.st (more repetitions), recompiling two packages,
# saving and opening browsers.  pctime.c keeps the CPU time at each sample; the program prints the clock at each phase.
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
arms=(up again fix)
for r in $(seq "${ROUNDS:-16}"); do
  for k in 0 1 2; do
    a=${arms[$(( (r + k) % 3 ))]}
    for job in nine compiler save browser; do run $a "$OUT/$job:$a-$r" $job; done
  done
done
rm -rf "$OUT/maps"; cd "$OUT"; tar -czf samples.tar.gz *.samples; rm -f *.samples; for f in *:*; do mv "$f" "${f/:/@}"; done
