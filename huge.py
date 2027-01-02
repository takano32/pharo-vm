"""One runner: the VM as the project has it against the VM that asks for huge pages (vm/build.sh), with the helpers of survey.py.

  ab      nine.st and bundle.st, every configuration once a round, in random order
  start   how long `eval 1` takes, launch to exit          rss   what the process holds after its start and after a full collection
  modes   ab, start and rss under each system setting for huge pages (needs sudo; HUGE_MODES=1)
  grow    grow.st: a heap that grows by 400 MB, is read and collected, and let go
  limits  under a cgroup's memory limit and under `ulimit -v`: from which limit on an image starts, and how much it can
          keep in 256 and 512 MB before the kernel kills it
  frag    the start while the free memory is cut into 4 KB pieces
  live    three VMs side by side for half an hour, looked at every minute
HUGE_PARTS picks the parts."""
import os, random, re, signal, subprocess, sys, time
import survey as S
from survey import sh, OUT, W, VMS, SUDO, SEED
PARTS = os.environ.get("HUGE_PARTS", "ab,start,rss").split(",")
ROUNDS = int(os.environ.get("SURVEY_ROUNDS", "8"))
# label: (VM, 1 if huge pages are switched off for the process).  The switch is prctl(PR_SET_THP_DISABLE), which a small
# launcher sets before it becomes the VM: hh and h0 are the same binary.  f1 asks only for the spaces made at the start.
# n0 and n1 are aa and hh with pharo-vm's pull request 1291 (GCC may inline the VM's own functions).
CONFIGS = {"aa": ("up", 0), "hh": ("huge", 0), "h0": ("huge", 1), "f1": ("first", 0), "n0": ("inline", 0), "n1": ("inline-huge", 0)}
# u0..u48, v0..v48: the VM without and with the change, its interpreter's code moved by 0, 16, 32 and 48 bytes.
CONFIGS.update({f"{l}{n}": (f"{v}-at{n}", 0) for l, v in (("u", "up"), ("v", "huge")) for n in (0, 16, 32, 48)})
IMAGES = {"15": "image", "14": "image14", "small": "small"}
IMAGE14 = "https://files.pharo.org/image/140/latest-64.zip"
def command(label, image, args):
    name, off = CONFIGS[label]; d = f"{VMS}/{name}/lib"
    return f"env HOME={os.environ['HOME']} LD_LIBRARY_PATH={d} SQUEAK_PLUGINS={d} /tmp/thp {off} {d}/pharo --headless {W}/{IMAGES[image]}/Pharo.image {'' if image == 'small' else '--no-default-preferences'} {args}"
S.vm = lambda name, args, opts="", env="": command(next(l for l in CONFIGS if CONFIGS[l][0] == name), "15", args)
FIRST = next(l for l in CONFIGS if os.path.exists(f"{VMS}/{CONFIGS[l][0]}/pharo"))
def note(*a): print(*a, f"{time.time()-S.T:.0f}s", flush=True)
def shuffled(labels): return random.sample(labels, len(labels))
def holds(pid):
    seen = {}
    try:
        for line in open(f"/proc/{pid}/smaps_rollup"):
            w = line.split()
            if w[0].rstrip(":") in ("Rss", "Anonymous", "AnonHugePages"): seen[w[0].rstrip(":")] = w[1]
    except (OSError, IndexError) as e: seen["error"] = type(e).__name__
    return "\t".join(f"{k}={seen[k]}" for k in sorted(seen))
def launch(label, image, args): return subprocess.Popen(["bash", "-c", "exec " + command(label, image, args)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")

def ab(prefix="ab", labels=("aa", "hh", "h0", "f1", "n0", "n1"), rounds=ROUNDS):
    for r in range(rounds):
        for l in shuffled(list(labels)):
            o = sh(command(l, "15", f"st --quit {W}/bench/nine.st 30 100"), 900, 0) + sh(command(l, "15", f"st --quit {W}/bench/bundle.st"), 900, 0)
            open(f"{OUT}/t/{prefix}-{l}-{r}.txt", "w").write(o)
        note(prefix, r)
def places():
    """Where the compiler put the interpreter moves its loops by several percent: every place against every place."""
    labels = [l for l in CONFIGS if CONFIGS[l][0].split("-at")[1:]]
    for r in range(ROUNDS):
        for l in shuffled(labels): open(f"{OUT}/t/places-{l}-{r}.txt", "w").write(sh(command(l, "15", f"st --quit {W}/bench/nine.st 30 100"), 900, 0))
        note("places", r)
def start(prefix="", labels=("aa", "hh", "h0", "n0", "n1"), rounds=40, images=tuple(IMAGES)):
    with open(f"{OUT}/start.tsv", "a") as f:
        for image in images:
            for r in range(rounds):
                for l in shuffled(list(labels)):
                    t0 = time.perf_counter(); o = launch(l, image, "eval 1").communicate(timeout=120)[0]
                    f.write(f"{prefix}\t{image}\t{l}\t{r}\t{time.perf_counter()-t0:.4f}\t{o.strip()[:20]}\n")
    note(prefix, "start")
def rss(prefix="", labels=("aa", "hh", "h0", "f1"), times=3, images=tuple(IMAGES)):
    with open(f"{OUT}/rss.tsv", "a") as f:
        for image in images:
            for state, e in (("start", "(Delay forSeconds: 4) wait. 1"), ("collected", "Smalltalk garbageCollect. (Delay forSeconds: 4) wait. 1")):
                for k in range(times):
                    for l in shuffled(list(labels)):
                        p = launch(l, image, f"eval '{e}'"); time.sleep(3)
                        f.write(f"{prefix}\t{image}\t{state}\t{l}\t{k}\t{holds(p.pid)}\n"); f.flush(); p.communicate(timeout=60)
    note(prefix, "rss")
def modes():
    was = re.search(r"\[(\w+)\]", open(S.THP).read())[1]
    for mode in ("never", "always", "madvise"):
        if f"[{mode}]" not in sh(f"echo {mode} | {SUDO}tee {S.THP} > /dev/null; cat {S.THP}", show=200): note("cannot set", mode); continue
        ab(mode, ("aa", "hh"), 5); start(mode, ("aa", "hh"), 20); rss(mode, ("aa", "hh"), 2)
    sh(f"echo {was} | {SUDO}tee {S.THP} > /dev/null; cat {S.THP}", show=200)
def grow():
    for r in range(8):
        for l in shuffled(["aa", "hh", "h0", "f1"]): open(f"{OUT}/t/grow-{l}-{r}.txt", "w").write(sh(command(l, "15", f"st --quit {W}/bench/grow.st 400") + " | grep -v held", 600, 0))
        note("grow", r)
def limits():
    def limited(megabytes, label, image, args, limit=60):
        c = f"{SUDO}systemd-run --scope -q --uid={os.getuid()} -p MemoryMax={megabytes}M -p MemorySwapMax=0 " + command(label, image, args)
        t0 = time.perf_counter()
        try: p = subprocess.run(["bash", "-c", c], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=limit)
        except subprocess.TimeoutExpired: return "timeout", limit, ""
        return p.returncode, time.perf_counter() - t0, p.stdout
    note("check", limited(300, "hh", "15", "eval '6 * 7'"))
    with open(f"{OUT}/limits.tsv", "a") as f:
        for image, sizes in (("15", range(30, 131, 5)), ("14", range(30, 131, 5)), ("small", range(6, 41, 2))):
            for m in sizes:
                for k in range(3):
                    for l in shuffled(["aa", "hh", "h0"]):
                        code, took, o = limited(m, l, image, "eval 'Smalltalk garbageCollect. 6 * 7'")
                        f.write(f"start\t{image}\t{m}\t{l}\t{k}\t{'ok' if o.strip().endswith('42') else 'no'}\t{code}\t{took:.3f}\n"); f.flush()
        note("limits: start")
        for m in (128, 256, 512):
            for k in range(5):
                for l in shuffled(["aa", "hh", "h0", "f1"]):
                    code, took, o = limited(m, l, "15", f"st --quit {W}/bench/grow.st 1000", 300); held = re.findall(r"held (\d+)", o)
                    f.write(f"keep\t15\t{m}\t{l}\t{k}\t{held[-1] if held else 0}\t{code}\t{took:.3f}\n"); f.flush()
        note("limits: keep")
        for k in range(3):
            for l in shuffled(["aa", "hh"]):
                code, took, o = limited(256, l, "15", f"st --quit {W}/bench/nine.st 10 100", 300)
                f.write(f"nine\t15\t256\t{l}\t{k}\t{len(re.findall('^us ', o, re.M))}\t{code}\t{took:.3f}\n"); f.flush()
        for image in ("15", "small"):
            for m in range(20, 701, 10):
                for l in ("aa", "hh"):
                    o = sh(f"ulimit -v {m * 1024}; " + command(l, image, "eval '6 * 7'") + " 2>&1", 60, 0)
                    last = (o.strip().splitlines() or [""])[-1]
                    f.write(f"ulimit\t{image}\t{m}\t{l}\t0\t{'ok' if last == '42' else 'no'}\t-\t{re.sub(r'[^ -~]', ' ', last)[:160]}\n"); f.flush()
    note("limits")
def frag():
    sh(f"gcc -O2 -o /tmp/frag {W}/bench/frag.c")
    with open(f"{OUT}/frag.tsv", "a") as f:
        for r in range(12):
            for l in shuffled(["aa", "hh", "h0"]):
                p = subprocess.Popen(["/tmp/frag", "85"], stdout=subprocess.PIPE, text=True); p.stdout.readline()
                free = open("/proc/buddyinfo").read().split("Normal")[-1].split()
                t0 = time.perf_counter(); launch(l, "15", "eval 1").communicate(timeout=300); took = time.perf_counter() - t0
                q = launch(l, "15", "eval '(Delay forSeconds: 3) wait. 1'"); time.sleep(2); h = holds(q.pid); q.communicate(timeout=60)
                f.write(f"{l}\t{r}\t{took:.4f}\tfree-2MB-or-more={sum(map(int, free[9:11]))}\t{h}\n"); f.flush(); p.kill(); p.wait()
            note("frag", r)
def live():
    seconds = int(os.environ.get("HUGE_LIVE", "1830")); running = {l: launch(l, "15", f"st --quit {W}/bench/live.st {seconds}") for l in ("aa", "hh", "f1")}
    with open(f"{OUT}/live.tsv", "a") as f:
        for minute in range(seconds // 60 + 1):
            for l, p in running.items(): f.write(f"{minute}\t{l}\t{holds(p.pid)}\n")
            f.flush(); time.sleep(60)
    for l, p in running.items():
        try: o = p.communicate(timeout=120)[0]
        except subprocess.TimeoutExpired: p.kill(); o = "did not end"
        print(l, p.returncode, o[-300:], flush=True)

if __name__ == "__main__":
    random.seed(SEED); S.probe()
    sh(f"gcc -O2 -o /tmp/thp {W}/bench/thp.c")
    S.fetch()
    sh(f"mkdir -p image14 && cd image14 && [ -e Pharo.image ] || {{ curl -fsSL -o i.zip {IMAGE14} && unzip -q -o i.zip && mv *.image Pharo.image && mv *.changes Pharo.changes; }}; ls -l | head")
    if not sh(command(FIRST, "15", "eval '6 * 7'")).strip().endswith("42"): sys.exit("the VM does not start: nothing to measure")
    sh(command(FIRST, "14", "eval \"SystemVersion current printString\"")); sh(command(FIRST, "15", "eval \"SystemVersion current printString\""))
    for part in PARTS:
        try: globals()[part]()
        except Exception as e: note(part, "failed:", repr(e))
    note("done")
