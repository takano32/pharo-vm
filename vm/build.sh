#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit: as it is ("again") and with fix.patch
# ("fix"), each with the code of the interpreter beginning 0, 16, 32 and 48 bytes later, because the speed of a loop in
# it depends on where it lies.  "moved" is fix with a table 32 bytes longer, which puts the variables of the interpreter
# at the same place in their cache lines as in "again" (in fix they are 32 bytes off).  Runs inside the docker image.
#   build.sh <work dir> <out dir> <dir with generated-again.tar.gz and generated-fix.tar.gz>
# Every VM goes to <out dir>/<name>-at<n>/.
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; OUT=$2; mkdir -p "$WORK" "$OUT" "$WORK/home"; export HOME=$WORK/home
OPTS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl"
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/repo"
make_it() {   # <name> <more options>
  local v=$1 d=$WORK/src/$1; shift
  git clone -q "$WORK/repo" "$d"; git -C "$d" remote set-url origin https://github.com/pharo-project/pharo-vm.git
  git -C "$d" checkout -q $BASE
  [ "${v%-at*}" != moved ] || git -C "$d" apply "$HERE/fix.patch"
  [ ! -e "$HERE/${v%-at*}.patch" ] || git -C "$d" apply "$HERE/${v%-at*}.patch"
  { mkdir -p "$WORK/b-$v" && cd "$WORK/b-$v" && cmake $OPTS "$@" "$d" && make -j"$(nproc)" && make install package; } > "$OUT/build-$v.log" 2>&1 || { grep -nE "rror|\*\*\*" "$OUT/build-$v.log" | head -20; tail -n 40 "$OUT/build-$v.log"; exit 1; }
  cd "$WORK"; mkdir -p "$OUT/$v"; unzip -q -o "$(ls "$WORK/b-$v"/build/packages/PharoVM-*-bin.zip | head -1)" -d "$OUT/$v"
}
for v in again fix moved; do for n in 0 16 32 48; do
  g=$WORK/g-$v-at$n; mkdir -p "$g"; tar -C "$g" -xzf "$3/generated-${v/moved/fix}.tar.gz"
  [ $v != moved ] || sed -i 's/^static unsigned char selectorsInZone\[65536\];/static unsigned char selectorsInZone[65536 + 32];/' "$g"/generated/64/vm/src/cogit*.c
  f=$g/generated/64/vm/src/gcc3x-cointerp.c
  { printf '%s\n' "__asm__(\".text\\n\\t.skip $n\\n\");"; cat "$f"; } > "$WORK/f.c"; mv "$WORK/f.c" "$f"; head -1 "$f"
  make_it $v-at$n -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$g"
  nm "$OUT/$v-at$n/lib/libPharoVMCore.so" | grep -E ' [tT] interpret$| b (stackPointer|framePointer|instructionPointer|selectorsInZone)$' | sed "s/^/$v-at$n /"
done; done
