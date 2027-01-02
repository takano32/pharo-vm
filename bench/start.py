"""Starts of an image that evaluates 1 and quits:  start.py <count> <memory.so> <dir with the image> <VM> [<option of the VM>]
Prints one line per start: CPU ms, wall ms, the largest resident set in KB, and what memory.c wrote."""
import os, subprocess, sys, tempfile, time
count, memory, image, vm = int(sys.argv[1]), sys.argv[2], sys.argv[3], sys.argv[4]
lib = os.path.dirname(vm); note = tempfile.mktemp()
env = dict(os.environ, LD_LIBRARY_PATH=lib, SQUEAK_PLUGINS=lib, LD_PRELOAD=memory, MEMORY_OUT=note)
for i in range(count):
    t = time.monotonic()
    p = subprocess.Popen([vm, "--headless", *sys.argv[5:], "Pharo.image", "--no-default-preferences", "eval", "1"], cwd=image, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    _, status, r = os.wait4(p.pid, 0)
    wall = time.monotonic() - t
    m = " ".join(open(note).read().replace(" kB", "").split()) if os.path.exists(note) else "no-memory"
    print("start", status, "cpu %.1f wall %.1f maxrss %d" % ((r.ru_utime + r.ru_stime) * 1000, wall * 1000, r.ru_maxrss), m, flush=True)
