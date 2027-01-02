#!/bin/bash
# The tests of the image side:  test.sh <dir with the VMs> <out dir>
#   new = the released image with the changed methods loaded, old = the released image as it is
set -u
VMS=$(realpath "$1"); mkdir -p "$2"; OUT=$(realpath "$2"); I=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d)
bash "$I/fetch.sh" "$W/old"
run() {   # <name of the log> <VM> <dir with the image> <script> <arguments...>
  local log=$OUT/$1.txt d=$VMS/$2/lib dir=$3; shift 3
  ( cd "$dir"; env HOME="$W" LD_LIBRARY_PATH="$d" SQUEAK_PLUGINS="$d" timeout 1500 "$d/pharo" --headless Pharo.image --no-default-preferences st ${SAVE:-} --quit "$@" ) > "$log" 2>&1 < /dev/null; echo "ended with $?" >> "$log"
  echo "== $(basename "$log" .txt)"; grep -v '^ ' "$log" | cut -c1-200 | head -n ${LINES_OUT:-30}
}
cp -r "$W/old" "$W/new"; SAVE=--save run load change "$W/new" "$I/load.st" "$I/src"
run many-new-change change "$W/new" "$I/tests.st" OCManyArgumentsTest
run many-new-before before "$W/new" "$I/tests.st" OCManyArgumentsTest
run hermes change "$W/new" "$I/hermes.st"
cp -r "$W/new" "$W/saved"; SAVE=--save run save change "$W/saved" "$I/save.st"
run resume-change change "$W/saved" "$I/resume.st"
LINES_OUT=12 run resume-before before "$W/saved" "$I/resume.st"
P=OpalCompiler-Tests,Kernel-Tests,Kernel-CodeModel-Tests,Kernel-Extended-Tests,AST-Core-Tests,Debugger-Model-Tests
run packages-old-before before "$W/old" "$I/tests.st" $P
run packages-old-change change "$W/old" "$I/tests.st" $P
run packages-new-change change "$W/new" "$I/tests.st" $P
rm -rf "$W"
