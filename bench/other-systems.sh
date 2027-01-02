#!/bin/sh
# On a system without MADV_HUGEPAGE (macOS, FreeBSD): memoryUnix.c compiles, and the preprocessor leaves the same text
# of it with and without the change.   other-systems.sh <include directory of the system: osx or unix>
set -eu
P=$(cd "$(dirname "$0")/../vm" && pwd); cd "$(mktemp -d)"
git init -q r; cd r; git fetch -q --depth 1 https://github.com/pharo-project/pharo-vm.git bba6d0ed7873651cb4e911626de82dc11e96e71a; git checkout -q FETCH_HEAD
cp -r "$P/../bench/stub" stub;   # headers of the generated C
 printf '#define SIZEOF_INT 4\n#define SIZEOF_LONG 8\n#define SIZEOF_LONG_LONG 8\n#define SIZEOF_VOID_P 8\n#define SQ_VI_BYTES_PER_WORD 8\n#define SQ_IMAGE64 1\n#define SQ_HOST64 1\n#define BytesPerWord 8\n' > stub/config.h
F="-Wall -Istub -Iinclude -Iinclude/pharovm -Iinclude/pharovm/$1 -Iinclude/pharovm/common -DLSB_FIRST=1 -DUNIX=1"
uname -a; cc --version | head -1
try() { cc $F -c -O2 src/unix/memoryUnix.c -o "$1.o"; cc $F -E -P src/unix/memoryUnix.c | grep -v "^[[:space:]]*\$" > "$1.i"; nm "$1.o" | grep -i madvise || echo "$1: no call of madvise"; }
try before; git apply "$P/huge.patch"; try after
if cmp before.i after.i; then echo "SAME after the preprocessor: $(wc -c < after.i) bytes"; else echo DIFFERENT; diff before.i after.i | head -20; fi
