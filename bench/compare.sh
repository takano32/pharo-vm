#!/bin/bash
# One runner: the VM as the project has it (up), and the VM with the change, walking as before (walk, LP_UNLINK=walk)
# and answering from the table (table).
#   compare.sh <dir with up/ and fix/> <out dir>
# First what the jobs ask for, counted by the VM itself (LP_UNLINK_COUNT; see lpUnlink.h in vm/fix.patch), walking all the
# same, so that an answer of the table that the walk contradicts is counted too ("wrong").  Then the jobs in turns, ROUNDS
# times: saving, opening browsers, recompiling two packages, the tests of two packages, loading a project, and the nine
# small tasks of nine-bench.st; the first three also with a code zone of 8 MB.  pctime.c keeps the CPU time at each sample; the program prints the clock at each phase.
set -eu
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); B=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d)
lscpu > "$OUT/lscpu.txt"
gcc -O2 -shared -fPIC -o "$W/pctime.so" "$B/pctime.c"
mkdir "$W/image"; curl -fsSL -o "$W/i.zip" https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip
unzip -q "$W/i.zip" -d "$W/image"; mv "$W"/image/*.image "$W/image/Pharo.image"; mv "$W"/image/*.changes "$W/image/Pharo.changes"
git clone -q https://github.com/linux-pharo/llvm2pharo.git "$W/l2p"; git -C "$W/l2p" checkout -q e2c2148
run() {   # <arm> <log without .log> <job>; ZONE: the size of the code zone, when not the default
  local d=$VMS/fix/lib log=$2 r=$W/run walk=; [ $1 != up ] || d=$VMS/up/lib; [ $1 != walk ] || walk=walk
  case $3 in
    load) set -- st --quit "$B/load-package.st" "$W/l2p/src" ;;
    nine) set -- st --quit "$B/nine-bench.st" 40 20 ;;
    tests-*) set -- st --quit "$B/jobs-pharo.st" "$OUT/maps" tests "only:${3#tests-}" ;;
    *) set -- st --quit "$B/jobs-pharo.st" "$OUT/maps" $3 ;;
  esac
  rm -rf "$r"; mkdir -p "$r" "$OUT/maps"; cp "$W/image/Pharo.image" "$W/image/Pharo.changes" "$r/"; ln -s "$W"/image/*.sources "$r/"
  ( cd "$r"; env LD_LIBRARY_PATH="$d" SQUEAK_PLUGINS="$d" LP_UNLINK=$walk PCTIME_OUT="$log.samples" LD_PRELOAD="$W/pctime.so" timeout 900 "$d/pharo" --headless ${ZONE:+--codeSize=$ZONE} Pharo.image --no-default-preferences "$@" ) > "$log.log" 2>&1 < /dev/null || echo "ended with $?" | tee -a "$log.log"
}
JOBS="browser save compiler tests-AST-Core-Tests tests-OpalCompiler-Tests load"
for job in $JOBS tests-Kernel-Tests; do
  for z in "" 8m; do
    ZONE=$z LP_UNLINK_COUNT=$W/count run walk "$OUT/count-$job-$z" $job; echo "$job zone=${z:-default} $(cat "$W/count")" | tee -a "$OUT/counts.txt"; rm -f "$W/count"
  done
done
arms=(up walk table)
for r in $(seq "${ROUNDS:-8}"); do
  for k in 0 1 2; do
    a=${arms[$(( (r + k) % 3 ))]}
    for job in $JOBS nine; do run $a "$OUT/$job:$a-$r" $job; done
    for job in browser save compiler; do ZONE=8m run $a "$OUT/$job-8m:$a-$r" $job; done
  done
done
rm -rf "$OUT/maps" "$OUT"/count-*.samples; cd "$OUT"; tar -czf samples.tar.gz *.samples; rm -f *.samples; for f in *:*; do mv "$f" "${f/:/@}"; done
