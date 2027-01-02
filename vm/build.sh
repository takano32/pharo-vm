#!/bin/bash
# Build the Pharo VM (pharo-project/pharo-vm, Linux) from one commit of the project's branch: once as it is ("up")
# and once for every patch vm/<name>.patch ("<name>").  The features that need downloaded libraries (SDL2, Cairo,
# FreeType, libgit2, libarchive) are left out: a headless image does not need them.
#   build.sh <work dir> <out dir> [the out dir of a build that generated the C]
# Without the third argument the C is generated here (x86_64: CMake downloads a VM and an image for that) and
# kept in <out dir>/generated.tar.gz; with it, nothing is generated (aarch64 has no VM to download for that step).
# A patch that touches smalltalksrc/ needs its C generated again: then its name must end in "-slang",
# and its C is kept in <out dir>/generated-<name>.tar.gz.
# The VMs go to <out dir>/<name>/ (run <name>/pharo with LD_LIBRARY_PATH=<name>).
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; OUT=$2; GIVEN=${3:-}; mkdir -p "$WORK" "$OUT"
OPTS="-DFLAVOUR=CoInterpreter -DBUILD_BUNDLE=OFF -DFEATURE_LIB_SDL2=OFF -DFEATURE_LIB_CAIRO=OFF -DFEATURE_LIB_FREETYPE2=OFF -DFEATURE_LIB_GIT2=OFF -DFEATURE_LIB_ARCHIVE=OFF -DICEBERG_DEFAULT_REMOTE=httpsUrl"
JOBS=$(nproc)
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/repo"
names=up
for p in "$HERE"/*.patch; do [ -e "$p" ] && names="$names $(basename "$p" .patch)"; done
for v in $names; do
  git -C "$WORK/repo" worktree add -q -f --detach "$WORK/src/$v" $BASE
  [ $v = up ] || git -C "$WORK/src/$v" apply --index "$HERE/$v.patch"
done
generate() {   # <name>: the project's own procedure, which also generates the C
  local v=$1 b=$WORK/b-$1
  export HOME=$WORK/home-$v; mkdir -p "$HOME/.config/pharo"     # the image that generates the C wants identifiers of its own
  printf "{\n\t#secretUUID : '%s',\n\t#computerUUID : '%s'\n}\n" "$(cat /proc/sys/kernel/random/uuid)" "$(cat /proc/sys/kernel/random/uuid)" > "$HOME/.config/pharo/org.pharo.global-identifiers.ston"
  cmake -S "$WORK/src/$v" -B "$b" -G 'Unix Makefiles' $OPTS
  make -C "$b" -j"$JOBS"
  local f; f=$(find "$b" -path '*generated/64/vm/src/cogitX64SysV.c' | head -1)
  mkdir -p "$WORK/g-$v"; cp -r "${f%/64/vm/src/*}" "$WORK/g-$v/"
}
compile() {    # <name> <directory holding generated/>
  local v=$1 b=$WORK/b-$1
  cmake -S "$WORK/src/$v" -B "$b" -G 'Unix Makefiles' $OPTS -DGENERATE_SOURCES=OFF -DGENERATE_VMMAKER=OFF -DGENERATED_SOURCE_DIR="$2"
  make -C "$b" -j"$JOBS"
}
keep() { mkdir -p "$OUT/$1"; cp -a "$WORK/b-$1/build/vm/." "$OUT/$1/"; }
given() {      # <name>: unpack the C that another machine generated for it
  mkdir -p "$WORK/g-$1"; tar -C "$WORK/g-$1" -xzf "$GIVEN/generated$2.tar.gz"
}
if [ -z "$GIVEN" ]; then
  generate up > "$OUT/build-up.log" 2>&1 || { tail -n 60 "$OUT/build-up.log"; exit 1; }
  tar -C "$WORK/g-up" -czf "$OUT/generated.tar.gz" generated
else
  given up ""
  compile up "$WORK/g-up" > "$OUT/build-up.log" 2>&1 || { tail -n 60 "$OUT/build-up.log"; exit 1; }
fi
keep up
for v in $names; do
  [ $v = up ] && continue
  case $v in
    *-slang) if [ -z "$GIVEN" ]; then
               generate $v > "$OUT/build-$v.log" 2>&1 || { tail -n 60 "$OUT/build-$v.log"; exit 1; }
               tar -C "$WORK/g-$v" -czf "$OUT/generated-$v.tar.gz" generated
             else
               given $v "-$v"
               compile $v "$WORK/g-$v" > "$OUT/build-$v.log" 2>&1 || { tail -n 60 "$OUT/build-$v.log"; exit 1; }
             fi ;;
    *)       compile $v "$WORK/g-up" > "$OUT/build-$v.log" 2>&1 || { tail -n 60 "$OUT/build-$v.log"; exit 1; } ;;
  esac
  keep $v
done
for v in $names; do ls -l "$OUT/$v/pharo" "$OUT/$v/libPharoVMCore.so"; done
