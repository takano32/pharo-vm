Tests and measurements of a change to the Pharo VM and image: methods and blocks with up to 31 arguments. Nothing here is meant to be merged.

- `vm/change.patch`: the change to the VM, on top of pharo-project/pharo-vm at `bba6d0ed7`.
- `image/src`: the files of the image that the change touches, and `image/load.st`, which loads them into a released Pharo 15 image.
- `bench/`: the same work on the VM before and after the change.
