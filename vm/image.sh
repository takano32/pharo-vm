#!/bin/bash
# The image that generates the VM's C, with the VM's own tests in it, and the libraries those tests simulate
# processors with (the project's own unicorn, and the LLVM it distributes).
#   image.sh image <out dir> [<patch> [<path to include>]]     VMMaker.image from pharo-vm, as it is or with the patch
#   image.sh libraries <out dir>
set -eu
BASE=bba6d0ed7873651cb4e911626de82dc11e96e71a; WHAT=$1; mkdir -p "$2"; OUT=$(cd "$2" && pwd)
if [ $WHAT = image ]; then
  git clone -q https://github.com/pharo-project/pharo-vm.git src; git -C src checkout -q $BASE
  [ -z "${3:-}" ] || git -C src apply --include="${4:-*}" "$PWD/$3"; git -C src diff --stat
  cmake -S src -B b -DPHARO_DEPENDENCIES_PREFER_DOWNLOAD_BINARIES=TRUE -DICEBERG_DEFAULT_REMOTE=httpsUrl > "$OUT/vmmaker.log" 2>&1 || { tail -40 "$OUT/vmmaker.log"; exit 1; }
  cmake --build b --target vmmaker >> "$OUT/vmmaker.log" 2>&1 || { tail -40 "$OUT/vmmaker.log"; exit 1; }
  cp -r b/build/vmmaker/vm "$OUT/vm"; cp b/build/vmmaker/image/VMMaker.* b/build/vmmaker/image/*.sources "$OUT/"
  "$OUT/vm/pharo" --headless "$OUT/VMMaker.image" st --quit src/scripts/checkTonelOrder.st src/smalltalksrc 2>&1 | tail -3
else
  git clone -q --depth 1 -b pharo-vm-unicorn2 https://github.com/pharo-project/unicorn unicorn
  cmake -S unicorn -B u -DCMAKE_BUILD_TYPE=Release -DUNICORN_ARCH="x86;arm;aarch64;riscv" -DUNICORN_BUILD_TESTS=OFF > /dev/null
  cmake --build u -j "$(nproc)" --target unicorn > "$OUT/unicorn.log" 2>&1 || { tail -30 "$OUT/unicorn.log"; exit 1; }
  cp -L "$(ls u/libunicorn.so* | head -1)" "$OUT/libunicorn.so"
  if curl -fsSL -o llvm.zip "https://files.pharo.org/vm/pharo-spur64/Linux-$(uname -m)/third-party/libllvm-full.zip"; then
    unzip -q -o llvm.zip -d l; cp -L "$(find l -name 'libLLVM*.so*' | head -1)" "$OUT/libLLVM.so"
  else sudo apt-get install -y -qq llvm-18 > /dev/null; cp -L /usr/lib/llvm-18/lib/libLLVM.so "$OUT/libLLVM.so" 2>/dev/null || cp -L "$(find /usr/lib -name 'libLLVM*.so*' | head -1)" "$OUT/libLLVM.so"; fi
fi
ls -l "$OUT"
