#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit: as it is ("up") and with
# fix.patch ("fix").  Runs inside the docker image.
#   build.sh <work dir> <out dir> <up's C> [<fix's C>]     without the last one the C is generated, on x86_64 only,
#                                                          and kept in <out dir>/generated-fix.tar.gz
# Every VM goes to <out dir>/<name>/: run <name>/pharo.
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; OUT=$2; mkdir -p "$WORK" "$OUT" "$WORK/home"; export HOME=$WORK/home
OPTS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl"
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/repo"
make_it() {   # <name> <more options>
  local v=$1 d=$WORK/src/$1; shift
  git clone -q "$WORK/repo" "$d"; git -C "$d" remote set-url origin https://github.com/pharo-project/pharo-vm.git
  git -C "$d" checkout -q $BASE
  [ ! -e "$HERE/$v.patch" ] || git -C "$d" apply "$HERE/$v.patch"
  { mkdir -p "$WORK/b-$v" && cd "$WORK/b-$v" && cmake $OPTS "$@" "$d" && make -j"$(nproc)" && make install package; } > "$OUT/build-$v.log" 2>&1 || { grep -nE "rror|\*\*\*" "$OUT/build-$v.log" | head -20; tail -n 40 "$OUT/build-$v.log"; exit 1; }
  cd "$WORK"; mkdir -p "$OUT/$v"; unzip -q -o "$(ls "$WORK/b-$v"/build/packages/PharoVM-*-bin.zip | head -1)" -d "$OUT/$v"
}
mkdir -p "$WORK/g-up" "$WORK/g-fix"; tar -C "$WORK/g-up" -xzf "$3"
if [ -n "${4:-}" ]; then
  tar -C "$WORK/g-fix" -xzf "$4"
  make_it fix -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g-fix"
else
  make_it fix
  f=$(find "$WORK/b-fix" -path '*generated/64/vm/src/cointerp.c' | head -1)
  cp -r "${f%/64/vm/src/*}" "$WORK/g-fix/"; tar -C "$WORK/g-fix" -czf "$OUT/generated-fix.tar.gz" generated
fi
grep -n "lpCountUnlink\|lpUnlinkWalks" "$WORK"/g-fix/generated/64/vm/src/cogitX64SysV.c | head
make_it up -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g-up"
