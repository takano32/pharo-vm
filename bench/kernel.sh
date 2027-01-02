#!/bin/bash
# Translate the Linux kernel of github.com/linux-pharo to Pharo methods (7,480 of them, installed one at a time) and boot it,
# with the changed VM walking as before and answering from the table, in turns.
#   kernel.sh <dir with fix/> <out dir>      needs clang 21, lld 21, llvm 21 and libllvm21
set -eu
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); W=$(mktemp -d); cd "$W"
git clone -q https://github.com/linux-pharo/linux-pharo.git; cd linux-pharo; git checkout -q origin/measure-install
sed -i 's/^LLVM2PHARO_REF=.*/LLVM2PHARO_REF=1fcfe8dcec5e51b7baa7d5f0e8b1d9365eea0b4b/' versions.lock
./build.sh fetch > "$OUT/fetch.log" 2>&1; ./build.sh build; ./build.sh boot > "$OUT/boot.log" 2>&1 || tail -5 "$OUT/boot.log"
export LLVM2PHARO_LIBLLVM=$(ls /usr/lib/llvm-21/lib/libLLVM.so.21.1 | head -1) LLVM2PHARO_ROOT=$PWD/work/llvm2pharo LINUX_PHARO_SRC=$PWD/src
export LINUX_PHARO_BITCODE=$PWD/work/build/vmlinux.bc LINUX_PHARO_SECTIONS=$PWD/work/build/arch/pharo/kernel/vmlinux.sections LINUX_PHARO_INITRD=$PWD/work/user/initramfs.cpio
run() { # <walk or nothing>
  LD_LIBRARY_PATH=$VMS/fix/lib SQUEAK_PLUGINS=$VMS/fix/lib LP_UNLINK=$1 timeout 900 "$VMS/fix/lib/pharo" --codeSize=16m --headless \
    work/llvm2pharo/build/image/Pharo.image --no-default-preferences st "$LLVM2PHARO_ROOT/scripts/load.st" "$PWD/tools/boot/measure-install.st" < /dev/null
}
LP_UNLINK_COUNT=$OUT/count.txt run walk | grep -E "^(MEASURED|METHODS|ERROR|NO)" | tee "$OUT/counted-run.txt"; cat "$OUT/count.txt"
for r in 1 2 3 4; do for a in $([ $((r % 2)) = 1 ] && echo walk table || echo table walk); do
  run $([ $a = walk ] && echo walk || echo no) | sed -n "s/^MEASURED\|^METHODS\|^ERROR/& $a $r/p" | tee -a "$OUT/measured.txt"
done; done
