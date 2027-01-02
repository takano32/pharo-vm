"""One runner: the VM as the project has it against the VM that calls the primitives that may call back (vm/prim.patch),
each built with its machine code at four places (vm/build.sh), with the helpers of survey.py.

  ab      nine.st, more.st and bundle.st, every VM once a round, in random order
  start   how long `eval 1` takes, launch to exit
  calls   calls.st, every VM twelve times, in random order
  profile profile.st once with every VM: which primitive the VM's own profiler names
PRIM_SET picks the VMs: plain (up, prim), inline (the same two with pharo-vm's
pull request 1291) or mega (with 1288)."""
import os, random, subprocess, sys, time
import survey as S
from survey import sh, OUT, W, VMS, SEED
ROUNDS = int(os.environ.get("SURVEY_ROUNDS", "8")); MINUTES = float(os.environ.get("PRIM_MINUTES", "75"))
BASES = {"plain": ("up", "prim"), "inline": ("inline", "prim-inline"), "mega": ("mega", "prim-mega")}[os.environ.get("PRIM_SET", "plain")]
# u0..u48: without the change, v0..v48: with it
LABELS = {f"{l}{n}": f"{v}-at{n}" for l, v in zip("uv", BASES) for n in (0, 16, 32, 48)}
IMAGES = {"15": "image", "small": "small"}
def command(label, image, args):
    d = f"{VMS}/{LABELS[label]}/lib"
    return f"env HOME={os.environ['HOME']} LD_LIBRARY_PATH={d} SQUEAK_PLUGINS={d} {d}/pharo --headless {W}/{IMAGES[image]}/Pharo.image {'' if image == 'small' else '--no-default-preferences'} {args}"
# the VMs of the other set are there too: survey.py only looks at ours
S.vm = lambda name, args, opts="", env="": next((command(l, "15", args) for l in LABELS if LABELS[l] == name), "true")
def note(*a): print(*a, f"{time.time()-S.T:.0f}s", flush=True)
def shuffled(): return random.sample(list(LABELS), len(LABELS))
def profile():
    for l in LABELS: open(f"{OUT}/profile-{l}.txt", "w").write(sh(command(l, "15", f"st --quit {W}/bench/profile.st"), 120, 200))
def start(rounds=30):
    with open(f"{OUT}/start.tsv", "a") as f:
        for image in IMAGES:
            for r in range(rounds):
                for l in shuffled():
                    t0 = time.perf_counter()
                    o = subprocess.run(["bash", "-c", "exec " + command(l, image, "eval 1")], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=120).stdout
                    f.write(f"{image}\t{l}\t{r}\t{time.perf_counter()-t0:.4f}\t{o.strip()[:20]}\n")
    note("start")
def calls():
    for r in range(12):
        for l in shuffled(): open(f"{OUT}/t/calls-{l}-{r}.txt", "w").write(sh(command(l, "15", f"st --quit {W}/bench/calls.st"), 300, 0))
    note("calls")
def ab():
    began = time.time()
    for r in range(ROUNDS):
        for l in shuffled():
            o = "".join(sh(command(l, "15", f"st --quit {W}/bench/{b}"), 900, 0) for b in ("nine.st 30 100", "more.st 30 100", "bundle.st"))
            open(f"{OUT}/t/ab-{l}-{r}.txt", "w").write(o)
        note("ab", r)
        if (time.time() - began) * (r + 2) / (r + 1) > MINUTES * 60: break
if __name__ == "__main__":
    random.seed(SEED); S.probe(); S.fetch()
    for l in LABELS:
        if not sh(command(l, "15", "eval '6 * 7'"), show=200).strip().endswith("42"): sys.exit(f"{l} does not start: nothing to measure")
    for part in os.environ.get("PRIM_PARTS", "profile,start,calls,ab").split(","):
        try: {"profile": profile, "start": start, "calls": calls, "ab": ab, "none": lambda: None}[part]()
        except Exception as e: note(part, "failed:", repr(e))
    note("done")
