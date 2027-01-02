#!/bin/bash
# Run the scripts of st/ with the VMs, then the division loop in turns, then the image's Kernel tests.
#   check.sh <dir with up/, one/ and all/> <out dir>
set -u
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); H=$(cd "$(dirname "$0")/.." && pwd); W=$(mktemp -d); mkdir "$W/i"
curl -fsSL -o "$W/i.zip" https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip
unzip -q "$W/i.zip" -d "$W/i"; cd "$W/i"; for e in image changes; do mv ./*.$e Pharo.$e; done
run() { local d=$VMS/$1/lib; shift; LD_LIBRARY_PATH="$d" SQUEAK_PLUGINS="$d" timeout "${T:-120}" "$d/pharo" --headless Pharo.image --no-default-preferences "$@" 2>&1; }
for s in divide frameless method class edges; do for v in up one all; do
  T=90 run $v st --quit "$H/st/$s.st" > "$OUT/$s-$v.txt"; e=$?; echo "== $s $v: ended with $e"; head -12 "$OUT/$s-$v.txt" | cut -c1-200
done; done
for r in 1 2 3 4 5 6 7 8; do for v in $([ $((r % 2)) = 0 ] && echo up one all || echo all one up); do echo "$v $(run $v st --quit "$H/st/bench.st" | grep BENCH)"; done; done | tee "$OUT/bench.txt"
for v in up one all; do mkdir "$W/t-$v"; cp Pharo.* ./*.sources "$W/t-$v/"; cd "$W/t-$v"; T=1500 run $v test --junit-xml-output 'Kernel.*' 'Collections.*' > "$OUT/tests-$v.txt"; echo "$v ended with $?"; tail -n 2 "$OUT/tests-$v.txt" | cut -c1-300; tar -czf "$OUT/tests-$v-xml.tar.gz" ./*.xml; cd "$W/i"; done
