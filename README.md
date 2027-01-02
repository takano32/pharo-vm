# The garbage collector of the Pharo VM and the reads that miss the cache

Measurements only; nothing here is meant to be merged.

- `vm/build.sh` builds the VM (pharo-project/pharo-vm, Linux) the way the project's Jenkinsfile does, and then its
  library once per trial, from generated C changed by `vm/trial.patch`.  The macros: `SKIP_OLD` (a scavenge does not read
  the headers of old referents), `PF_SCAV`, `PF_MARK`, `PF_COMP` (prefetch the headers of referents `AHEAD` slots on),
  `ONCE` (large objects are not scanned a second time), `QUEUE` (referents wait in a ring of `RING` entries between the
  prefetch and the mark).
- `gc.py` runs on one machine and times them with `bench/gc.st`; its first lines say what each part does.  It uses the
  helpers of `survey.py` (from the branch measure/cpu-survey).
