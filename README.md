# The garbage collector of the Pharo VM and the reads that miss the cache

Measurements only; nothing here is meant to be merged.

- `vm/skip.patch`: a scavenge does not read the headers of old referents.  `vm/once.patch`: a large object whose
  marking was suspended is not scanned a second time.
  The commit 305d3a1 (run 53262919861) has the trials
  they were chosen from.
- `vm/build.sh` builds the VMs (pharo-project/pharo-vm, Linux) the way the project's Jenkinsfile does; `vm/image.sh`
  makes the image with the VM's own tests.
- `gc.py` runs on one machine and times the VMs with `bench/gc.st`, `bench/nine.st` and `bench/bundle.st`; its first
  lines say what each part does.  It uses the helpers of `survey.py` (from the branch measure/cpu-survey).
- `bench/stress.st` changes objects with become: between many collections and compares them with a model.
