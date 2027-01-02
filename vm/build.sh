#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit: as it is ("up") and with the patches.
# Runs inside the docker image.
#   build.sh generate <work dir> <out dir>                      generate the C with prim.patch: <out dir>/generated-prim.tar.gz
#   build.sh build <work dir> <out dir> <up's C> <prim's C>     build VARIANTS from the two archives of generated C
# A variant is <patches>-at<n>: "up", "prim", "inline", "prim-inline", "mega" or "prim-mega" (the project's pull
# request 1288, one word in the C of the ARMv8 JIT), with the interpreter's code moved by n bytes
# and the first method of the JIT n bytes after a multiple of 64.
# Only Cogit's C comes from prim's archive: the change touches nothing else, and the generator does not choose the
# same C types twice for the interpreter.
# Every VM goes to <out dir>/<name>/, unpacked from the package: run <name>/pharo.
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WHAT=$1; WORK=$2; OUT=$3; mkdir -p "$WORK" "$OUT" "$WORK/home"; export HOME=$WORK/home
OPTS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl"
JOBS=$(nproc)
gcc --version | head -1; cmake --version | head -1
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/repo"
source_of() {   # <name> <patch>...: a clone of its own (the image's git is too old for a quiet worktree)
  local d=$WORK/src/$1 p; shift
  git clone -q "$WORK/repo" "$d"; git -C "$d" remote set-url origin https://github.com/pharo-project/pharo-vm.git
  git -C "$d" checkout -q $BASE
  for p in "$@"; do case $p in up|mega) continue;; esac; git -C "$d" apply "$HERE/$p.patch"; done
}
keep() { local z; z=$(ls "$WORK/b-$1"/build/packages/PharoVM-*-bin.zip | head -1); mkdir -p "$OUT/$1"; unzip -q -o "$z" -d "$OUT/$1"; }
make_it() {   # <name> <more options>
  local v=$1; shift
  { mkdir -p "$WORK/b-$v" && cd "$WORK/b-$v" && cmake $OPTS "$@" "$WORK/src/$v" && make -j"$JOBS" && make install package; } > "$OUT/build-$v.log" 2>&1 || { grep -nE "rror|\*\*\*" "$OUT/build-$v.log" | head -20; tail -n 40 "$OUT/build-$v.log"; exit 1; }
  cd "$WORK"; keep "$v"
}
if [ $WHAT = generate ]; then
  source_of prim prim; make_it prim
  f=$(find "$WORK/b-prim" -path '*generated/64/vm/src/cointerp.c' | head -1)
  mkdir -p "$WORK/g" && cp -r "${f%/64/vm/src/*}" "$WORK/g/" && tar -C "$WORK/g" -czf "$OUT/generated-prim.tar.gz" generated
  exit 0
fi
mkdir -p "$WORK/g-up" "$WORK/g-prim" "$WORK/p"; tar -C "$WORK/g-up" -xzf "$4"; tar -C "$WORK/g-prim" -xzf "$4"; tar -C "$WORK/p" -xzf "$5"
cp "$WORK"/p/generated/64/vm/src/cogit*.c "$WORK/g-prim/generated/64/vm/src/"; cp "$WORK"/p/generated/64/vm/include/cogit.h "$WORK/g-prim/generated/64/vm/include/"
diff -rq "$WORK/g-up" "$WORK/g-prim" || true
for v in $VARIANTS; do
  base=${v%-at*}; n=${v#*-at}; case $base in *prim*) g=g-prim;; *) g=g-up;; esac
  # the generated C is used as it is: of prim.patch only the C of the JIT counts
  source_of $v ${base//-/ }
  mkdir -p "$WORK/g-$v"; cp -r "$WORK/$g/generated" "$WORK/g-$v/"; s=$WORK/g-$v/generated/64/vm/src
  { printf '%s\n' "__asm__(\".text\\n\\t.skip $n\\n\");"; cat "$WORK/$g/generated/64/vm/src/gcc3x-cointerp.c"; } > "$s/gcc3x-cointerp.c"
  sed -i "s/^\tcomputeEntryOffsets();\$/\tmethodZoneBase = ((methodZoneBase + 63) \& ~((sqInt)63)) + $n;\n\tcomputeEntryOffsets();/" "$s"/cogitX64SysV.c "$s"/cogitaarch64.c
  case $base in *mega*)
    sed -i '/^concretizeXorCwR(AbstractInstruction \* self_in_concretizeXorCwR)$/,/^}/s/->operands)\[1\], ConcreteIPReg);/->operands)[1], (self_in_concretizeXorCwR->operands)[1]);/' "$s/cogitaarch64.c"
    diff "$WORK/$g/generated/64/vm/src/cogitaarch64.c" "$s/cogitaarch64.c" || true;;
  esac
  grep -c "methodZoneBase + 63" "$s"/cogitX64SysV.c "$s"/cogitaarch64.c; head -1 "$s/gcc3x-cointerp.c"
  make_it $v -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$WORK/g-$v"
  nm "$OUT/$v/lib/libPharoVMCore.so" | grep -E ' [tT] interpret$' | sed "s/^/$v /"
  rm -rf "$WORK/b-$v" "$WORK/src/$v"
done
