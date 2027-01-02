"""One box: which processor it is, then the unchanged VM (twice) against the changed one: the loop of rule-bench.st launch after
launch, and the nine tasks of nine-bench.st.  The VMs come from build.sh: vm/{up,place} as they would ship, shift/{up,place,p64}
with the start of the code zone movable; aa and bb are shift/up, cc is shift/place, dd is shift/p64.
LINE_OUT, LINE_WORK and LINE_VMS say where the results go, where the files are and where the VMs are."""
import base64, glob, os, random, re, subprocess, time
OUT = os.environ.get("LINE_OUT", "/kaggle/working"); W = os.environ.get("LINE_WORK", "/tmp/jp"); IN = os.environ.get("LINE_VMS", "/kaggle/input"); os.makedirs(W, exist_ok=True); os.makedirs(OUT + "/t", exist_ok=True)
FILES = {}  # @FILES@
for name, data in FILES.items(): open(f"{W}/{name}", "wb").write(base64.b64decode(data))
T = time.time(); P = dict(x.split("=") for x in open(f"{W}/params.txt").read().split()); parts = P.get("parts", "probe,rule,nine,start,zone,loops").split(",")
def sh(cmd, limit=3600, show=1500):
    try: r = subprocess.run(["bash", "-c", cmd], cwd=W, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=limit)
    except subprocess.TimeoutExpired: print("timeout", cmd[:90], flush=True); return ""
    if show: print(f"[{r.returncode}] {time.time()-T:.0f}s {cmd[:90]}\n{r.stdout[-show:]}", flush=True)
    return r.stdout
sh(f"sed -n '1,/^$/p' /proc/cpuinfo > {OUT}/cpu.txt; grep -m1 'model name' /proc/cpuinfo; nproc; ldconfig -p | grep -q 'libpcre\\.so\\.3' || {{ curl -fsSL -o pcre.deb http://deb.debian.org/debian/pool/main/p/pcre3/libpcre3_8.39-15_amd64.deb && dpkg -i pcre.deb | tail -1; }}")
sh(f"gcc -O2 -o jitplace jitplace.c && ./jitplace probe | tee {OUT}/probe.txt; ./jitplace calib | tee {OUT}/calib.tsv", show=3000)
sh("mkdir -p image && cd image && curl -fsSL -o i.zip https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip && unzip -q -o i.zip && mv *.image Pharo.image && mv *.changes Pharo.changes")
found = {(k, v): sorted(glob.glob(f"{IN}/**/{k}/{v}/*-bin.zip", recursive=True)) for k in ("vm", "shift") for v in ("up", "place", "p64")}; print(found)
VM = {"aa": ("shift", "up"), "bb": ("shift", "up"), "cc": ("shift", "place"), "pa": ("vm", "up"), "pb": ("vm", "up"), "pc": ("vm", "place")}   # aa, bb, cc: the zone's start moves with LP_ZONE_SHIFT
if found["shift", "p64"]: VM["dd"] = ("shift", "p64")
more = [d for d in ("dd",) if d in VM]
for d, k in VM.items(): sh(f"mkdir -p v/{d} && unzip -q -o {found[k][0]} -d v/{d} && md5sum v/{d}/lib/libPharoVMCore.so && nm -D --defined-only v/{d}/lib/libPharoVMCore.so | grep -w -e interpret -e ceSend | head -3", show=300)
def run(d, args, opts="", limit=600, show=0, zone=None):
    env = f"LP_ZONE_SHIFT={str(1000000 + zone)[1:]} " if zone is not None else ""     # always as long
    return sh(f"{env}LD_LIBRARY_PATH={W}/v/{d}/lib SQUEAK_PLUGINS={W}/v/{d}/lib {W}/v/{d}/lib/pharo --headless {opts} {W}/image/Pharo.image --no-default-preferences {args}", limit, show)
random.seed(int(P.get("seed", 1)))
def rounds(name, n, vms, args):
    """n rounds; in a round every VM once, in random order, with the same fillers before and the same start of the zone (all eight equally often)."""
    for r in range(n):
        shift = random.randrange(60); zone = 8 * (r % 8)
        for d in random.sample(vms, len(vms)): open(f"{OUT}/t/{name}-{d}-{r}.txt", "w").write(f"shift {shift} zone {zone}\n" + run(d, args.replace("SHIFT", str(shift)), zone=zone))
    print(name, f"{time.time()-T:.0f}s", flush=True)
if "rule" in parts: rounds("rule", int(P.get("launches", 16)), ["aa", "cc"] + more, "st --quit rule-bench.st natural SHIFT 20 100")
if "nine" in parts: rounds("nine", int(P.get("rounds", 16)), ["aa", "bb", "cc"] + more, "st --quit shift.st nine-bench.st SHIFT 30 100")
if "start" in parts:
    with open(f"{OUT}/start.txt", "w") as f:
        for r in range(int(P.get("starts", 60))):
            for d in random.sample(["pa", "pb", "pc"], 3): t = time.perf_counter(); run(d, "eval 1"); f.write(f"{d} {time.perf_counter()-t:.4f}\n")
    print("start", f"{time.time()-T:.0f}s", flush=True)
if "list" in parts:   # what the zone holds after a start, twice each
    for r in range(2):
        for d in ("pa", "pb", "pc"): open(f"{OUT}/list-{d}-{r}.txt", "w").write(run(d, "st --quit list.st"))
if "startshift" in parts:   # the start once more with the VMs whose zone can be moved: in these, interpret() has the same place in a line before and after
    with open(f"{OUT}/start-shift.txt", "w") as f:
        for r in range(int(P.get("starts", 60))):
            for d in random.sample(["aa", "bb", "cc"], 3): t = time.perf_counter(); run(d, "eval 1"); f.write(f"{d} {time.perf_counter()-t:.4f}\n")
    print("startshift", f"{time.time()-T:.0f}s", flush=True)
PK = "Kernel-Tests,Collections-Sequenceable-Tests,Collections-Strings-Tests,Collections-Unordered-Tests"
if "zone" in parts:
    for p in ("none", PK):
        for r in range(3):
            for d in ("pa", "pc"): open(f"{OUT}/zone.txt", "a").write(f"{d} {p[:6]} " + " | ".join(l for l in run(d, f"st --quit zone.st {p}").splitlines() if l.startswith(("entries", "rounding"))) + "\n")
    sh(f"cat {OUT}/zone.txt", show=6000)
if "loops" in parts:   # one dump of the zone each, to count the gaps in what a start compiles
    for d in ("pa", "pc"): sh(f"LD_LIBRARY_PATH={W}/v/{d}/lib SQUEAK_PLUGINS={W}/v/{d}/lib python3 zonedump.py {OUT}/r-{d}-0 {W}/v/{d}/lib/pharo --headless {W}/image/Pharo.image --no-default-preferences -- {W}/loops-bench.st 24 8 100", 900, 200)
if "tests" in parts:
    for size in ("", "--codeSize=600k", "--codeSize=800k"):
        for r in range(int(P.get("testruns", 2))):
            for d in ("pa", "pc"):
                t = time.time(); o = run(d, "test --junit-xml-output Kernel-Tests Collections-Sequenceable-Tests Collections-Strings-Tests Collections-Unordered-Tests Collections-Support-Tests Compiler-Tests OpalCompiler-Tests", size, 1500)
                open(f"{OUT}/tests-{d}{size}-{r}.txt", "w").write(o[-200000:]); print(d, size, r, f"{time.time()-t:.0f}s", o.strip().splitlines()[-1][:200] if o.strip() else "no output", flush=True)
sh(f"./jitplace calib | tee -a {OUT}/calib.tsv")
