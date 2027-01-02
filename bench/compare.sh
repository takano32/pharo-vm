#!/bin/bash
# The same work on the VM before and after the change, in turns:  compare.sh <dir with the VMs> <out dir>
set -eu
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); B=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d)
lscpu > "$OUT/lscpu.txt"; bash "$B/../image/fetch.sh" "$W/image"
for r in $(seq "${ROUNDS:-10}"); do
  for v in $(shuf -e before change); do
    d=$VMS/$v/lib; rm -rf "$W/run"; cp -r "$W/image" "$W/run"
    ( cd "$W/run"; env HOME="$W" LD_LIBRARY_PATH="$d" SQUEAK_PLUGINS="$d" timeout 900 "$d/pharo" --headless Pharo.image --no-default-preferences st --quit "$B/bench.st" 20 20 ) > "$OUT/$v-$r.txt" 2>&1 < /dev/null || echo "ended with $?" >> "$OUT/$v-$r.txt"
  done
done
python3 "$B/table.py" "$OUT" | tee "$OUT/table.txt"
