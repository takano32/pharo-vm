#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit: as it is ("up"), the same
# with its C generated anew ("again": the generator does not choose the same types twice), and with fix.patch ("fix").  Runs inside the docker image.
#   build.sh <work dir> <out dir> <up's C> [<dir>]     without the last one the C of the other two is generated, on x86_64 only,
#                                                          and kept in <out dir>/generated-<name>.tar.gz; <dir> has those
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
mkdir -p "$WORK/g-up"; tar -C "$WORK/g-up" -xzf "$3"
make_it up -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g-up"
for v in again fix; do
  mkdir -p "$WORK/g-$v"
  if [ -n "${4:-}" ]; then
    tar -C "$WORK/g-$v" -xzf "$4/generated-$v.tar.gz"
    make_it $v -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g-$v"
  else
    make_it $v
    f=$(find "$WORK/b-$v" -path '*generated/64/vm/src/cointerp.c' | head -1)
    cp -r "${f%/64/vm/src/*}" "$WORK/g-$v/"; tar -C "$WORK/g-$v" -czf "$OUT/generated-$v.tar.gz" generated
  fi
done
for v in again fix; do for f in cointerp.c cogitX64SysV.c cogitaarch64.c; do echo "$v $f: $(diff "$WORK/g-up/generated/64/vm/src/$f" "$WORK/g-$v/generated/64/vm/src/$f" | grep -c '^[<>]') lines differ from up"; done; done
