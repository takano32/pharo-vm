#!/bin/bash
# Build the Pharo VM the way the project's Jenkinsfile does on Linux (its docker image, its CMake options, the
# third-party libraries it downloads, `make install package`), from one commit: as it is ("up") and with the patches
# ("skip", "once", "both").  Runs inside the docker image.
#   build.sh generate <work dir> <out dir> <skip|once|both>     the C that the generator makes with the patch
#   build.sh build <work dir> <out dir> <up's generated.tar.gz> <dir with the others' archives>
# The patches change methods of the garbage collector only, and so does the generated C: cointerp.h and
# gcc3x-cointerp.c come from the variant, everything else from "up".
# <variant>-at<n>: the code of that C file begins n bytes later.  <variant>-inline: with pull request 1291.
# Every VM goes to <out dir>/<name>/: run <name>/lib/pharo.
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a
HERE=$(cd "$(dirname "$0")" && pwd); WHAT=$1; WORK=$2; OUT=$3; mkdir -p "$WORK" "$OUT" "$WORK/home"; export HOME=$WORK/home
OPTS="-DFLAVOUR=CoInterpreter -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl"
gcc --version | head -1; cmake --version | head -1
git clone -q https://github.com/pharo-project/pharo-vm.git "$WORK/src"; git -C "$WORK/src" checkout -q $BASE
quietly() { "$@" >> "$OUT/build.log" 2>&1 || { grep -nE "rror:|\*\*\*" "$OUT/build.log" | head; tail -n 40 "$OUT/build.log"; exit 1; }; }
if [ $WHAT = generate ]; then
  for p in skip once; do case $4 in $p|both) git -C "$WORK/src" apply "$HERE/$p.patch";; esac; done
  mkdir -p "$WORK/b"; cd "$WORK/b"; quietly cmake $OPTS "$WORK/src"; quietly make generate-sources
  f=$(find "$WORK/b" -path '*generated/64/vm/src/cointerp.c' | head -1); d=${f%/64/vm/src/*}
  tar -C "${d%/generated}" -czf "$OUT/generated-$4.tar.gz" generated; exit 0
fi
mkdir -p "$WORK/given"; for v in skip once both; do mkdir "$WORK/given/$v"; tar -C "$WORK/given/$v" -xzf "$5/generated-$v.tar.gz"; done
for kind in plain inline; do
  g=$WORK/g-$kind b=$WORK/b-$kind; mkdir -p "$g" "$b"; tar -C "$g" -xzf "$4"; C=$g/generated/64/vm/src/gcc3x-cointerp.c; H=$g/generated/64/vm/include/cointerp.h
  cp "$C" "$WORK/up.c"; cp "$H" "$WORK/up.h"; [ $kind = plain ] || git -C "$WORK/src" apply "$HERE/inline.patch"
  cd "$b"; quietly cmake $OPTS -DGENERATE_SOURCES=FALSE -DGENERATED_SOURCE_DIR="$g" "$WORK/src"; quietly make -j"$(nproc)"; quietly make install package
  rm -rf "$WORK/package"; mkdir "$WORK/package"; unzip -q -o "$(ls build/packages/PharoVM-*-bin.zip | head -1)" -d "$WORK/package"
  for v in up skip once both; do
    for n in $([ $kind = plain ] && echo 0 16 32 48 || echo 0 32); do
      c=$WORK/up.c h=$WORK/up.h; [ $v = up ] || { c=$WORK/given/$v/generated/64/vm/src/gcc3x-cointerp.c; h=$WORK/given/$v/generated/64/vm/include/cointerp.h; }
      { printf '%s\n' "__asm__(\".text\\n\\t.skip $n\\n\");"; cat "$c"; } > "$C"; cmp -s "$h" "$H" || cp "$h" "$H"
      quietly make PharoVMCore
      name=$v-at$n; [ $kind = plain ] || name=$v-inline-at$n
      cp -r "$WORK/package" "$OUT/$name"; cp "$(find "$b/build/vm" -name libPharoVMCore.so | head -1)" "$OUT/$name/lib/"
      for f in scavengeReferentsOfFromOldSpace markLoopFrom markAndTrace interpret; do echo "$name $f $(nm -S "$OUT/$name/lib/libPharoVMCore.so" | grep -E " [tT] $f$" | head -1)"; done
    done
  done
done
