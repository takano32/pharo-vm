#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit: as it is ("up") and with
# fix.patch ("fix", and "second": see second.py).
# Runs inside the docker image.
#   build.sh generate <work dir> <out dir>                     generate the C with fix.patch: <out dir>/generated-fix.tar.gz
#   build.sh build <work dir> <out dir> <up's C> <fix's C> <second's cogitaarch64.c>     build all three
# Only Cogit's C comes from fix's archive: the change touches nothing else, and the generator does not choose the
# same C types twice for the interpreter.  Every VM goes to <out dir>/<name>/: run <name>/pharo.
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WHAT=$1; WORK=$2; OUT=$3; mkdir -p "$WORK" "$OUT" "$WORK/home"; export HOME=$WORK/home
OPTS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl"
gcc --version | head -1; cmake --version | head -1
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/repo"
source_of() {   # a clone of its own (the image's git is too old for a quiet worktree)
  local d=$WORK/src/$1
  git clone -q "$WORK/repo" "$d"; git -C "$d" remote set-url origin https://github.com/pharo-project/pharo-vm.git
  git -C "$d" checkout -q $BASE
  [ ! -e "$HERE/$1.patch" ] || git -C "$d" apply "$HERE/$1.patch"
}
make_it() {   # <name> <more options>
  local v=$1; shift
  { mkdir -p "$WORK/b-$v" && cd "$WORK/b-$v" && cmake $OPTS "$@" "$WORK/src/$v" && make -j"$(nproc)" && make install package; } > "$OUT/build-$v.log" 2>&1 || { grep -nE "rror|\*\*\*" "$OUT/build-$v.log" | head -20; tail -n 40 "$OUT/build-$v.log"; exit 1; }
  cd "$WORK"; mkdir -p "$OUT/$v"; unzip -q -o "$(ls "$WORK/b-$v"/build/packages/PharoVM-*-bin.zip | head -1)" -d "$OUT/$v"
}
if [ $WHAT = generate ]; then
  source_of fix; make_it fix
  f=$(find "$WORK/b-fix" -path '*generated/64/vm/src/cointerp.c' | head -1)
  mkdir -p "$WORK/g" && cp -r "${f%/64/vm/src/*}" "$WORK/g/" && tar -C "$WORK/g" -czf "$OUT/generated-fix.tar.gz" generated
  exit 0
fi
mkdir -p "$WORK/g-up" "$WORK/g-fix" "$WORK/p"; tar -C "$WORK/g-up" -xzf "$4"; tar -C "$WORK/g-fix" -xzf "$4"; tar -C "$WORK/p" -xzf "$5"
cp "$WORK"/p/generated/64/vm/src/cogit*.c "$WORK/g-fix/generated/64/vm/src/"; cp "$WORK"/p/generated/64/vm/include/cogit.h "$WORK/g-fix/generated/64/vm/include/"
diff -rq "$WORK/g-up" "$WORK/g-fix" || true
# "second" is fix with a trial: a send is linked when it is executed for the second time, not the first (LP_LINK_FIRST=1
# in the environment links at the first, as the other VMs do).
cp -r "$WORK/g-fix" "$WORK/g-second"; cp "$6" "$WORK/g-second/generated/64/vm/src/cogitaarch64.c"
for v in up fix second; do
  source_of $v
  make_it $v -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g-$v"
  nm "$OUT/$v/lib/libPharoVMCore.so" | grep -E 'sync_cache|flushModifiedCode|noteCodeModified'
done
