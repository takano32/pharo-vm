# Huge pages for the heap of the Pharo VM

Measurements only; nothing here is meant to be merged.

- `vm/build.sh` builds the VM (pharo-project/pharo-vm, Linux) the way the project's Jenkinsfile does, once as it is and
  once per variant: `huge` is the change, `first` asks only for the spaces made at the start, `inline` is the project's
  pull request 1291, `inline-huge` both.
- `huge.py` runs on one machine and times and weighs them; its first lines say what each part does. It uses the
  helpers of `survey.py` (from the branch measure/cpu-survey).
- `bench/thp.c` starts a program with huge pages switched off for its process, so that one binary can be measured
  with and without them.
- `bench/other-systems.sh` shows that nothing changes where MADV_HUGEPAGE does not exist (macOS, FreeBSD).
  `bench/stub/` holds three headers of the VM's generated C, which that compilation wants.
