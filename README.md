# Where the Pharo VM loses time to how processors are built

Measurements only; nothing here is meant to be merged.

- `vm/build.sh` builds the VM (pharo-project/pharo-vm, Linux) as the project has it and once for every `vm/*.patch`.
- `bench/nine.st` times nine small tasks (an interpreted loop, a JIT-compiled loop, sends, memory access,
  allocation, large integers, a full garbage collection, the compiler, symbol lookup); `bench/task.st` runs one
  of them alone, so that `perf` can watch it.
- `survey.py` runs on one machine: it finds out which processor it has and whether its counters can be read,
  times the nine tasks with every configuration in turn, and, where the counters can be read, runs every task
  under `perf stat` (top-down slots, branches, caches, TLBs) and `perf record`.

The workflow builds the VMs once per architecture and runs `survey.py` on many runners, because the runners have
different processors and only some of them let their counters be read.
