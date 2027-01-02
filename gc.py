"""One runner: the VM as the project has it against the variants of its garbage collector (vm/build.sh), with the helpers of survey.py.

  gc      gc.st, every VM once a round, in random order          ab      the same with nine.st (and bundle.st, GC_BUNDLE=1)
  start   how long `eval 1` takes, launch to exit
  counts  the parts of gc.st alone under `perf stat`, with 2 and with 8 repetitions: the difference is 6 repetitions
          (only on runners whose counters can be read)
GC_PARTS picks the parts, GC_ONLY the VMs, GC_ROUNDS and GC_MINUTES how long gc and ab go on."""
import os, random, re, subprocess, sys, time
import survey as S
from survey import sh, OUT, W, VMS, SEED
ROUNDS = int(os.environ.get("GC_ROUNDS", "8")); MINUTES = float(os.environ.get("GC_MINUTES", "40"))
NAMES = sorted(d for d in os.listdir(VMS) if os.path.exists(f"{VMS}/{d}/lib/pharo") and re.search(os.environ.get("GC_ONLY", "."), d))
def command(name, args):
    d = f"{VMS}/{name}/lib"
    return f"env HOME={os.environ['HOME']} LD_LIBRARY_PATH={d} SQUEAK_PLUGINS={d} {d}/pharo --headless {W}/image/Pharo.image --no-default-preferences {args}"
# the VMs that were not picked are there too: survey.py only looks at ours
S.vm = lambda name, args, opts="", env="": command(name, args) if name in NAMES else "true"
def note(*a): print(*a, f"{time.time()-S.T:.0f}s", flush=True)
def shuffled(): return random.sample(NAMES, len(NAMES))
def rounds(prefix, scripts):
    began = time.time()
    for r in range(ROUNDS):
        for n in shuffled(): open(f"{OUT}/t/{prefix}-{n}-{r}.txt", "w").write("".join(sh(command(n, f"st --quit {W}/bench/{s}"), 900, 0) for s in scripts))
        note(prefix, r)
        if (time.time() - began) * (r + 2) / (r + 1) > MINUTES * 60: break
def gc(): rounds("gc", ["gc.st all 8 400"])
def ab(): rounds("ab", ["nine.st 30 100"] + (["bundle.st"] if os.environ.get("GC_BUNDLE") else []))
def start():
    with open(f"{OUT}/start.tsv", "a") as f:
        for r in range(30):
            for n in [n for n in shuffled() if n.endswith("-at0")]:
                t0 = time.perf_counter(); o = sh(command(n, "eval 1"), 120, 0); f.write(f"15\t{n}\t{r}\t{time.perf_counter()-t0:.4f}\t{o.strip()[:20]}\n")
    note("start")
def counts():
    perf = PROBE[0]
    if not PROBE[1]: return note("counts: no counters")
    with open(f"{OUT}/counts.tsv", "a") as f:
        for part in ("light", "survivors", "old-to-old", "old-to-young", "full", "full-grown", "full-graph", "after-compile"):
            for n in NAMES:
                for reps in (6, 14):
                    o = sh(f"{perf} stat -x '|' -o /tmp/c.tsv -e cycles:u,instructions:u -- " + command(n, f"st --quit {W}/bench/gc.st {part} {reps} 100") + " > /dev/null; cat /tmp/c.tsv", 300, 0)
                    f.write("\t".join([part, n, str(reps)] + [l.split("|")[0] for l in o.splitlines() if ":u" in l]) + "\n"); f.flush()
    note("counts")
if __name__ == "__main__":
    random.seed(SEED); PROBE = S.probe(); S.fetch(); os.makedirs(f"{OUT}/t", exist_ok=True)
    for n in NAMES:
        if not sh(command(n, "eval '6 * 7'"), show=200).strip().endswith("42"): sys.exit(f"{n} does not start: nothing to measure")
    for part in os.environ.get("GC_PARTS", "gc,counts,ab").split(","):
        try: {"gc": gc, "ab": ab, "start": start, "counts": counts, "none": lambda: None}[part]()
        except Exception as e: note(part, "failed:", repr(e))
    note("done")
