# Flushing only the code that was rewritten

Measurements only; nothing here is meant to be merged.

- `vm/fix.patch` is the change to pharo-project/pharo-vm: the JIT remembers which instructions it rewrote and flushes
  the instruction cache for those, where it used to flush the whole code zone. `vm/build.sh` builds the VM with and
  without it, and with a second change that speeds up the same operations (`vm/walk.patch`, `vm/both.patch`). `vm/image.sh` makes the image that holds the VM's own tests.
- `bench/compare.sh` runs on one arm64 machine: what a flush costs there, how much each VM flushes, how long the same
  work takes. `bench/icache-hook.c` counts the flushes and looks for forgotten ones.
