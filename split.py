#!/usr/bin/env python3
"""The same arrangement of machine code, launched again and again: does the time of the loop stay in one group?

    split.py <out dir> <launches> <image> <spec>…       spec = name:<VM dir>:<shift>:<zone shift or ->:<aslr|noaslr>

One launch writes <name>-<k>.txt (the times), .maps (start of the stack, then /proc/<pid>/maps) and .zone.xz (address, then the code zone).
shift.st and split-bench.st sit beside this file."""
import ctypes, lzma, os, random, struct, subprocess, sys, time
here = os.path.dirname(os.path.abspath(__file__)); out, n, image = sys.argv[1], int(sys.argv[2]), sys.argv[3]; os.makedirs(out, exist_ok=True)
libc = ctypes.CDLL(None, use_errno=True)
def quiet(): libc.personality(0x0040000)   # ADDR_NO_RANDOMIZE, kept over exec
def launch(spec, k):
    name, vm, shift, zone, aslr = spec.split(":"); base = f"{out}/{name}-{k:02}"; ready = f"/tmp/split-{random.randrange(10**8, 10**9)}"
    env = dict(os.environ, LD_LIBRARY_PATH=vm + "/lib", SQUEAK_PLUGINS=vm + "/lib")
    if zone != "-": env["LP_ZONE_SHIFT"] = zone
    with open(base + ".txt", "w") as f:
        p = subprocess.Popen([vm + "/lib/pharo", "--headless", image, "--no-default-preferences", "st", "--quit", "shift.st", "split-bench.st", shift, os.environ.get("REPS", "20"), "100", ready],
                             stdout=f, stderr=subprocess.STDOUT, env=env, cwd=here, preexec_fn=quiet if aslr == "noaslr" else None)
        end = time.time() + 300
        while p.poll() is None and not os.path.exists(ready) and time.time() < end: time.sleep(0.05)
        if os.path.exists(ready):
            maps = open(f"/proc/{p.pid}/maps").read(); start = open(f"/proc/{p.pid}/stat").read().rsplit(")", 1)[1].split()[25]
            open(base + ".maps", "w").write(start + "\n" + maps)
            for line in maps.splitlines():
                lo, hi = (int(x, 16) for x in line.split()[0].split("-"))
                if lo == 0x320000000:
                    with open(f"/proc/{p.pid}/mem", "rb", 0) as m: m.seek(lo); b = m.read(hi - lo)
                    lzma.open(base + ".zone.xz", "wb", preset=3).write(struct.pack("<Q", lo) + b.rstrip(b"\xcc\0")); break
            os.unlink(ready)
        try: p.wait(30)
        except subprocess.TimeoutExpired: p.kill()
    t = [min(map(int, l.split(":")[1].split())) for l in open(base + ".txt", errors="replace") if l.startswith("us compiled:")]
    print(name, k, t, flush=True)
if __name__ == "__main__":
    random.seed(5)
    for k in range(n):
        for s in random.sample(sys.argv[4:], len(sys.argv[4:])): launch(s, k)
