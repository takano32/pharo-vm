#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit; then only its library again, once per
# variant, from generated C that trial.patch has changed.  Every trial is switched by a macro, so nothing of it is left
# at run time: without macros the patched C is the C of the project.
#   build.sh <work dir> <out dir> <generated.tar.gz of the project's VM>
# Every VM goes to <out dir>/<name>/: run <name>/lib/pharo.
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WORK=$1; OUT=$2; mkdir -p "$WORK" "$OUT" "$WORK/home" "$WORK/g"; export HOME=$WORK/home
OPTS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl -DGENERATE_SOURCES=FALSE"
gcc --version | head -1; cmake --version | head -1
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/src"; git -C "$WORK/src" checkout -q $BASE
tar -C "$WORK/g" -xzf "$3"; C=$WORK/g/generated/64/vm/src/gcc3x-cointerp.c
mkdir -p "$WORK/b"; cd "$WORK/b"
{ cmake $OPTS -DGENERATED_SOURCE_DIR="$WORK/g" "$WORK/src" && make -j"$(nproc)" && make install package; } > "$OUT/build.log" 2>&1 || { tail -n 40 "$OUT/build.log"; exit 1; }
mkdir -p "$OUT/up"; unzip -q -o "$(ls build/packages/PharoVM-*-bin.zip | head -1)" -d "$OUT/up"
(cd "$(dirname "$C")" && git apply "$HERE/trial.patch"); cp "$C" "$WORK/trial.c"
while read -r name flags; do
  [ -n "$name" ] || continue
  { for f in $flags; do echo "#define ${f/=/ }"; done; cat "$WORK/trial.c"; } > "$C"
  make PharoVMCore >> "$OUT/build.log" 2>&1 || { tail -n 40 "$OUT/build.log"; exit 1; }
  cp -r "$OUT/up" "$OUT/$name"; cp "$(find "$WORK/b/build/vm" -name libPharoVMCore.so | head -1)" "$OUT/$name/lib/"
  for f in scavengeReferentsOfFromOldSpace processWeakSurvivor markAndTrace interpret; do echo "$name $f $(nm -S "$OUT/$name/lib/libPharoVMCore.so" | grep -E " [tT] $f$" | head -1)"; done
done <<< "$VARIANTS"
