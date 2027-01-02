#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit: as it is (up), with one.patch (one) and with all.patch (all).
# Runs inside the docker image.
#   build.sh <work dir> <out dir> [<dir with the archives generated-<name>.tar.gz>]
# Without the last argument it generates the C and leaves those archives in <out dir>. The VMs go to <out dir>/<name>/.
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; OUT=$2; mkdir -p "$WORK" "$OUT" "$WORK/home"; export HOME=$WORK/home
OPTS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl"
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/repo"
for v in up one all; do
  d=$WORK/src/$v; git clone -q "$WORK/repo" "$d"; git -C "$d" remote set-url origin https://github.com/pharo-project/pharo-vm.git
  git -C "$d" checkout -q $BASE; [ $v = up ] || git -C "$d" apply "$HERE/$v.patch"
  more=
  if [ -n "${3:-}" ]; then mkdir -p "$WORK/g-$v"; tar -C "$WORK/g-$v" -xzf "$3/generated-$v.tar.gz"; more="-DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR=$WORK/g-$v"; fi
  { mkdir -p "$WORK/b-$v" && cd "$WORK/b-$v" && cmake $OPTS $more "$d" && make -j"$(nproc)" && make install package; } > "$OUT/build-$v.log" 2>&1 || { grep -nE "rror|\*\*\*" "$OUT/build-$v.log" | head -20; tail -n 40 "$OUT/build-$v.log"; exit 1; }
  cd "$WORK"; mkdir -p "$OUT/$v"; unzip -q -o "$(ls "$WORK/b-$v"/build/packages/PharoVM-*-bin.zip | head -1)" -d "$OUT/$v"
  if [ -z "${3:-}" ]; then
    f=$(find "$WORK/b-$v" -path '*generated/64/vm/src/cointerp.c' | head -1)
    mkdir -p "$WORK/g/$v" && cp -r "${f%/64/vm/src/*}" "$WORK/g/$v/" && tar -C "$WORK/g/$v" -czf "$OUT/generated-$v.tar.gz" generated
  fi
done
