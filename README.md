# Calling the primitives that may call back

Measurements only; nothing here is meant to be merged.

- `vm/prim.patch` is the change. `vm/build.sh` builds the VM (pharo-project/pharo-vm, Linux) the way the project's
  Jenkinsfile does, with and without it, each with its machine code at four places; `vm/inline.patch` is the project's
  pull request 1291. `vm/image.sh` makes the image that holds the VM's own tests, and the simulators they need.
- `prim.py` runs on one machine and times the VMs; its first lines say what each part does. It uses the helpers of
  `survey.py` (from the branch measure/cpu-survey).
- The workflow also runs the VM's own tests (VMMakerTests, Slang-Tests) as the project has them, with the change, and
  with only the new tests, which have to fail; and the image's tests with both VMs.
