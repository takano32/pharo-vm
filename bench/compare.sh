#!/bin/bash
# One arm64 runner: the VM as the project has it (up) against the VM that flushes only rewritten code (fix),
# the one that looks a selector up in a table instead of walking the code zone (walk), and the one that does both.
#   compare.sh <dir with up/ and fix/> <out dir>
# What a flush costs on this processor (icache-price.c); how many flushes and lines every job asks for (icache-hook.c, which
# replaces the VM's flush without rebuilding it); then the jobs of jobs-pharo.st in turns, ROUNDS times, without the
# hook. jobs-pharo.st prints the wall clock at the start of each phase; pctime.c keeps the CPU time between them.
set -eu
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); B=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d)
lscpu > "$OUT/lscpu.txt"; grep -m4 -E 'CPU (part|variant|revision|implementer)' /proc/cpuinfo | tee "$OUT/cpu.txt"
gcc -O2 -o "$W/price" "$B/icache-price.c"; for i in 1 2 3; do "$W/price"; done | tee "$OUT/price.txt"
gcc -O2 -shared -fPIC -o "$W/hook.so" "$B/icache-hook.c"; gcc -O2 -shared -fPIC -o "$W/pctime.so" "$B/pctime.c"
mkdir "$W/image"; curl -fsSL -o "$W/i.zip" https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip
unzip -q "$W/i.zip" -d "$W/image"; mv "$W"/image/*.image "$W/image/Pharo.image"; mv "$W"/image/*.changes "$W/image/Pharo.changes"
run() {   # <vm> <preload> <log> <arguments>
  local d=$VMS/$1/lib preload=$2 log=$3 r=$W/run; shift 3
  rm -rf "$r"; mkdir -p "$r" "$OUT/maps"; cp "$W/image/Pharo.image" "$W/image/Pharo.changes" "$r/"; ln -s "$W"/image/*.sources "$r/"
  ( cd "$r"; env LD_LIBRARY_PATH="$d" SQUEAK_PLUGINS="$d" LD_PRELOAD="$preload" timeout 900 "$d/pharo" --headless ${ZONE:+--codeSize=$ZONE} Pharo.image --no-default-preferences "$@" ) > "$log" 2>&1 || echo "ended with $?" | tee -a "$log"
}
for v in up fix walk both; do
  ICACHE_AT=$(nm "$VMS/$v/lib/libPharoVMCore.so" | awk '$3 == "__aarch64_sync_cache_range" {print $1}'); export ICACHE_AT
  for mode in all audit; do
    export ICACHE_MODE=$mode
    ICACHE_OUT=$OUT/$v-start-$mode.flushes run $v "$W/hook.so" "$OUT/$v-start-$mode.log" eval 1
    for job in browser save compiler; do
      ICACHE_OUT=$OUT/$v-$job-$mode.flushes run $v "$W/hook.so" "$OUT/$v-$job-$mode.log" st --quit "$B/jobs-pharo.st" "$OUT/maps" $job
    done
  done
done
unset ICACHE_MODE ICACHE_AT
grep -H icache-hook "$OUT"/*.log | cut -c1-200
for r in $(seq "${ROUNDS:-10}"); do
  for v in $([ $((r % 2)) = 0 ] && echo up fix walk both || echo both walk fix up); do
    for zone in default 8m; do   # the size of the JIT's code zone
      [ $zone = default ] && ZONE= || ZONE=$zone
      for job in start1 start2 start3 browser save compiler; do
        n=$OUT/time-$v-$zone-$job-$r
        case $job in start*) set -- eval 1;; *) set -- st --quit "$B/jobs-pharo.st" "$OUT/maps" $job;; esac
        PCTIME_OUT=$n.samples run $v "$W/pctime.so" "$n.log" "$@"
      done
    done
  done
done
rm -rf "$OUT/maps"; gzip -q "$OUT"/*.samples "$OUT"/*.flushes
