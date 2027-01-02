# Where the Pharo VM loses time to how processors are built

Measurements only; nothing here is meant to be merged.

- `vm/build.sh` builds the VM (pharo-project/pharo-vm, Linux) as the project has it and once for every `vm/*.patch`.
  `trial-slang.patch` holds four trials, each switched on by an environment variable so that one binary can be
  timed with and without it: huge pages for the object memory and the code zone (`LP_HUGE_PAGES`), calls of
  plugin primitives that keep the processor's return-address stack right (`LP_PRIM_CALLS`), a 32-bit divide when
  both numbers fit (`LP_DIV32`), and prefetching in the garbage collector's scans (`LP_PREFETCH`).
  `place-huge-slang.patch` is another change (where the JIT puts its methods) with the huge pages on top.
- `bench/nine.st` times nine small tasks (an interpreted loop, a JIT-compiled loop, sends, memory access,
  allocation, large integers, a full garbage collection, the compiler, symbol lookup) and `bench/more.st` seven
  that each lean on one thing; `bench/task.st` runs one of them alone, so that `perf` can watch it.
  `bench/guest.st` does the same for Linux running inside Pharo (linux-pharo). `bench/prices.c` measures what a
  mispredicted return, a division, a store read back, a page-table walk and a cache miss cost on the machine.
- `survey.py` runs on one machine: it finds out which processor it has and whether its counters can be read,
  times the tasks with every configuration in turn, and, where the counters can be read, runs every task under
  `perf stat` (top-down slots, branches, caches, TLBs) and `perf record`.
- `census/stepcensus.c` steps a task one instruction at a time and counts the forms processors are slow with
  (returns the return-address stack does not expect, divisions that would fit in 32 bits, loads of what was just
  stored, page walks with 4 KB and with 2 MB pages, ...). It needs no counter and gives the same numbers on
  every x86-64 machine.

The workflow builds the VMs once per architecture and runs `survey.py` on many runners, because the runners have
different processors and only some of them let their counters be read.
