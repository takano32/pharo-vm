#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux x86_64 (its docker image, its CMake options,
# the third-party libraries it downloads, `make install package`), from one commit: as it is ("up") and with the patches.
# Runs inside the docker image.  None of the patches touches smalltalksrc/, so the C is generated once.
#   build.sh <work dir> <out dir> [<generated.tar.gz of the x86_64 build>]
# Every VM goes to <out dir>/<name>/, unpacked from the package: run <name>/pharo.
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; OUT=$2; GIVEN=${3:-}; mkdir -p "$WORK" "$OUT" "$WORK/home"; export HOME=$WORK/home
OPTS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl"
JOBS=$(nproc)
gcc --version | head -1; cmake --version | head -1
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/repo"
source_of() {   # a clone of its own (the image's git is too old for a quiet worktree)
  git clone -q "$WORK/repo" "$WORK/src/$1"; git -C "$WORK/src/$1" remote set-url origin https://github.com/pharo-project/pharo-vm.git
  git -C "$WORK/src/$1" checkout -q $BASE
}
keep() { local z; z=$(ls "$WORK/b-$1"/build/packages/PharoVM-*-bin.zip | head -1); mkdir -p "$OUT/$1"; unzip -q -o "$z" -d "$OUT/$1"; ls -l "$OUT/$1" "$OUT/$1/lib" | head -40; }
make_it() {   # <name> <more options>
  local v=$1; shift
  { mkdir -p "$WORK/b-$v" && cd "$WORK/b-$v" && cmake $OPTS "$@" "$WORK/src/$v" && make -j"$JOBS" && make install package; } > "$OUT/build-$v.log" 2>&1 || { tail -n 80 "$OUT/build-$v.log"; exit 1; }
  cd "$WORK"; keep "$v"
}
source_of up
if [ -z "$GIVEN" ]; then
  make_it up
  f=$(find "$WORK/b-up" -path '*generated/64/vm/src/cointerp.c' | head -1)
  mkdir -p "$WORK/g" && cp -r "${f%/64/vm/src/*}" "$WORK/g/" && tar -C "$WORK/g" -czf "$OUT/generated.tar.gz" generated
else
  mkdir -p "$WORK/g" && tar -C "$WORK/g" -xzf "$GIVEN"
  make_it up -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g"
fi
for v in huge first inline inline-huge; do
  source_of $v
  for p in ${v//-/ }; do git -C "$WORK/src/$v" apply "$HERE/$p.patch"; done
  make_it $v -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g"
done
grep -c MADV "$WORK"/src/*/src/unix/memoryUnix.c || true
