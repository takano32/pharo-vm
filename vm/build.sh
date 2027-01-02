#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit: as it is ("up") and with a patch:
#   fix   the JIT flushes only the code that it rewrote
#   walk  installing a method asks a table whether the code zone has its selector, instead of walking the zone
#   both  the two together
# Runs inside the docker image.
#   build.sh generate <work dir> <out dir> <patch>      generate the C with a patch: <out dir>/generated-<patch>.tar.gz
#   build.sh build <work dir> <out dir> <dir of the archives of generated C>
# Of fix only Cogit's C is used: the change touches nothing else, and the generator does not choose the same C types
# twice for the interpreter.  Every VM goes to <out dir>/<name>/: run <name>/pharo.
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
  source_of "$4"; make_it "$4"
  f=$(find "$WORK/b-$4" -path '*generated/64/vm/src/cointerp.c' | head -1)
  mkdir -p "$WORK/g" && cp -r "${f%/64/vm/src/*}" "$WORK/g/" && tar -C "$WORK/g" -czf "$OUT/generated-$4.tar.gz" generated
  exit 0
fi
GIVEN=$4; mkdir -p "$WORK/g-up"; tar -C "$WORK/g-up" -xzf "$GIVEN/vms/generated.tar.gz"
for v in up fix walk both; do
  case $v in
  walk|both) mkdir "$WORK/g-$v"; tar -C "$WORK/g-$v" -xzf "$GIVEN/generated-$v.tar.gz";;   # these export a function of the interpreter
  fix)
    cp -r "$WORK/g-up" "$WORK/g-$v"; mkdir "$WORK/p-$v"; tar -C "$WORK/p-$v" -xzf "$GIVEN/generated-$v.tar.gz"
    cp "$WORK/p-$v"/generated/64/vm/src/cogit*.c "$WORK/g-$v/generated/64/vm/src/"; cp "$WORK/p-$v"/generated/64/vm/include/cogit.h "$WORK/g-$v/generated/64/vm/include/";;
  esac
  source_of $v; make_it $v -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g-$v"
done
