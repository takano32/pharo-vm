#!/bin/bash
# Build the Pharo VM (pharo-project/pharo-vm, x86_64 Linux) three times from one commit of the project's branch:
#   up      as it is
#   place   with place.patch: methods are put where their loops and machine-code primitives fall well in a cache line
#   p64     with place64.patch: the same with the weights for processors that fetch by 64-byte lines only
# and each once more from the same generated C with the start of the JIT's code zone movable by the environment
# variable LP_ZONE_SHIFT (zoneshift.py), which is a measuring aid.
# The packages go to $OUT/vm/<name>/ and $OUT/shift/<name>/.   build.sh <work dir> <out dir>
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; OUT=$2; mkdir -p "$WORK" "$OUT"
ARGS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl"
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/repo"
for v in up place p64; do git -C "$WORK/repo" worktree add -q -f --detach "$WORK/src/$v" $BASE; done
git -C "$WORK/src/place" apply --index "$HERE/place.patch"
git -C "$WORK/src/p64" apply --index "$HERE/place64.patch"
build() {
  local v=$1 b=$WORK/b-$1 g=$WORK/g-$1 s=$WORK/s-$1 f
  export HOME=$WORK/home-$v; mkdir -p "$HOME/.config/pharo"     # the image that generates the C wants identifiers of its own
  printf "{\n\t#secretUUID : '%s',\n\t#computerUUID : '%s'\n}\n" "$(cat /proc/sys/kernel/random/uuid)" "$(cat /proc/sys/kernel/random/uuid)" > "$HOME/.config/pharo/org.pharo.global-identifiers.ston"
  cmake -S "$WORK/src/$v" -B "$b" -G 'Unix Makefiles' $ARGS
  cmake --build "$b" --target vmmaker
  cmake --build "$b" -j4 --target install
  cmake --build "$b" -j4 --target package
  mkdir -p "$OUT/vm/$v" "$OUT/shift/$v"; cp "$b"/build/packages/*-bin.zip "$OUT/vm/$v/"
  f=$(find "$b" -path '*generated/64/vm/src/cogitX64SysV.c' | head -1); mkdir -p "$g"; cp -r "${f%/64/vm/src/*}" "$g/"
  f=$g/generated/64/vm/src/cogitX64SysV.c; cp "$f" "$WORK/orig-$v.c"; python3 "$HERE/zoneshift.py" "$WORK/orig-$v.c" "$f"; grep -c LP_ZONE_SHIFT "$f"
  cmake -S "$WORK/src/$v" -B "$s" -G 'Unix Makefiles' $ARGS -DGENERATE_SOURCES=OFF -DGENERATE_VMMAKER=OFF -DGENERATED_SOURCE_DIR="$g"
  cmake --build "$s" -j4 --target install
  cmake --build "$s" -j4 --target package
  cp "$s"/build/packages/*-bin.zip "$OUT/shift/$v/"
}
for v in up place p64; do ( build $v > "$OUT/build-$v.log" 2>&1; echo "$v: $?" ) & done
wait
ls -l "$OUT"/vm/* "$OUT"/shift/*
