# JIT code placement, measured without the VM

`jitplace.c` copies the machine code that the Pharo VM's x86-64 JIT makes for two small loops
(`sum := sum + (i bitAnd: 255)` and `sum := sum + i`, both sending `SmallInteger>>+`) to addresses of its choosing
and times one pass through the loop. `blobs.h` holds that machine code, cut from a dump of the VM's code zone.

    gcc -O2 -o jitplace jitplace.c
    ./jitplace probe                                   # what this processor really is, and whether counters can be read
    ./jitplace calib                                   # the length of a clock cycle
    ./jitplace grid compiled 0 56 8 0 56 8             # loop at 0, 8 .. 56, callee at 0, 8 .. 56: ns and cycles a pass

`JITPLACE_JCC=1` uses copies of the same code padded so that no jump of the loop crosses or ends on a 32-byte
boundary (what assemblers do for Intel's JCC erratum); the other switches are listed at the head of `jitplace.c`.

The workflow runs `steps.txt` on several runners and uploads the tables.

## In the VM

`vm/build.sh` builds the VM before and after a change to where the JIT puts its methods (`vm/place.patch`), and
`vm/lines.py` times both on the runner: one loop launch after launch with the start of the code zone moved through
the eight places of a line, and nine small tasks. `vm/place64.patch` is the same change with the weights for
processors that fetch by 64-byte lines only, to see what choosing the weights by processor would add.
