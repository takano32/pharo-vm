"""One runner: which processor it has and whether its counters can be read, and then, with the VMs of vm/build.sh:

  ab      the nine tasks, each configuration of CONFIGS once a round in random order (time only; every runner)
  prices  what a mispredicted return, a division, a store read back, a page-table walk and a cache miss cost here
  far     the JIT's code for one loop, run without the VM (jitplace, from the branch measure/jit-placement, in jp/):
          the loop and the method it calls moved apart 64 bytes at a time, and launch after launch with a heartbeat
  rss     how much memory the VM holds just after the start and after a full collection, with a full and a small image
  start   how long the start of an image takes
  modes   ab, rss and start once more under each system setting for transparent huge pages (needs sudo; SURVEY_MODES=1)
  guest   Linux inside Pharo (linux-pharo), a shell loop and a grep, under `perf stat` (the same runners; SURVEY_GUEST=1)
  counts  each task alone under `perf stat`, one group of events after another (runners whose counters can be read)
  record  each task alone under `perf record`: where the cycles and the mispredicted branches are (the same runners)

SURVEY_OUT, SURVEY_WORK and SURVEY_VMS say where the results go, where bench/ is and where the VMs are;
SURVEY_PARTS picks the parts (default: all that the runner can do), SURVEY_ROUNDS the rounds of `ab`."""
import collections, glob, os, platform, random, re, shutil, subprocess, sys, time

OUT = os.environ.get("SURVEY_OUT", "out"); W = os.environ.get("SURVEY_WORK", "."); VMS = os.environ.get("SURVEY_VMS", "vms")
PARTS = os.environ.get("SURVEY_PARTS", "probe,prices,far,ab,rss,start,counts,record,modes,guest").split(",")
ROUNDS = int(os.environ.get("SURVEY_ROUNDS", "8")); SEED = int(os.environ.get("SURVEY_SEED", "1"))
OUT, W, VMS = (os.path.abspath(p) for p in (OUT, W, VMS))
for d in ("", "/t", "/c", "/r"): os.makedirs(OUT + d, exist_ok=True)
T = time.time(); ARCH = platform.machine()
TASKS = ["interpreted", "compiled", "sends", "memory", "allocation", "integers", "collection", "compiler", "symbols"]
MORE = ["hash", "compare", "multiply", "copy", "divide", "print", "lookup"]
SUDO = "" if os.geteuid() == 0 else "sudo -n "
IMAGE_URL = "https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip"
SMALL_URL = "https://files.pharo.org/image/150/latest-minimal-64.zip"

def sh(cmd, limit=3600, show=1500, env=None):
    try: r = subprocess.run(["bash", "-c", cmd], cwd=W, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=limit, env=env)
    except subprocess.TimeoutExpired: print("timeout", cmd[:120], flush=True); return ""
    if show: print(f"[{r.returncode}] {time.time()-T:.0f}s {cmd[:150]}\n{r.stdout[-show:]}", flush=True)
    return r.stdout

def vm(name, args, opts="", env=""):
    d = f"{VMS}/{name}"
    return f"env {env} LD_LIBRARY_PATH={d} SQUEAK_PLUGINS={d} {d}/pharo --headless {opts} {W}/image/Pharo.image --no-default-preferences {args}"

# ---------------------------------------------------------------- probe
def find_perf():
    found = shutil.which("perf")
    if found and "WARNING: perf not found" not in sh(f"{found} --version", show=0): return found
    for p in sorted(glob.glob("/usr/lib/linux-tools*/**/perf", recursive=True) + glob.glob("/usr/lib/linux-*-tools-*/perf"), reverse=True):
        if os.access(p, os.X_OK): return p
    return None

def probe():
    sh(f"sed -n '1,/^$/p' /proc/cpuinfo > {OUT}/cpu.txt; grep -m1 -E 'model name|CPU part' /proc/cpuinfo; nproc; uname -a; lscpu > {OUT}/lscpu.txt 2>&1; lscpu -C >> {OUT}/lscpu.txt 2>&1")
    sh(f"for f in /sys/kernel/mm/transparent_hugepage/enabled /sys/kernel/mm/transparent_hugepage/defrag /sys/kernel/mm/transparent_hugepage/khugepaged/defrag /proc/sys/kernel/perf_event_paranoid /proc/sys/kernel/randomize_va_space; do echo \"$f: $(cat $f 2>&1)\"; done | tee {OUT}/settings.txt; grep -E 'MemTotal|MemFree|AnonHugePages|Hugepagesize' /proc/meminfo | tee -a {OUT}/settings.txt")
    sh(f"ls /sys/bus/event_source/devices > {OUT}/pmu-devices.txt 2>&1; for d in /sys/bus/event_source/devices/*/; do echo \"== $d\"; ls $d; cat $d/caps/* 2>/dev/null; ls $d/format $d/events 2>/dev/null | head -80; done > {OUT}/pmu-sysfs.txt 2>&1", show=0)
    perf = find_perf(); pmu = False
    if perf:
        o = sh(f"{perf} --version; {perf} stat -x '|' -e cycles:u,instructions:u,branches:u,branch-misses:u -- sleep 0.05 2>&1")
        pmu = bool(re.search(r"^\d{3,}\|+cycles", o, re.M))
        sh(f"{perf} list > {OUT}/perf-list.txt 2>&1; wc -l {OUT}/perf-list.txt", show=200)
    open(f"{OUT}/probe.txt", "w").write(f"arch {ARCH}\nperf {perf}\npmu {pmu}\n")
    print("probe:", ARCH, perf, "counters readable" if pmu else "no counters", flush=True)
    return perf, pmu

def fetch():
    sh("mkdir -p image && cd image && [ -e Pharo.image ] || { curl -fsSL -o i.zip " + IMAGE_URL + " && unzip -q -o i.zip && mv *.image Pharo.image && mv *.changes Pharo.changes; }; ls | head")
    sh("mkdir -p small && cd small && [ -e Pharo.image ] || { curl -fsSL -o i.zip " + SMALL_URL + " && unzip -q -o i.zip && mv *.image Pharo.image && mv *.changes Pharo.changes; }; ls -l | head")
    for d in sorted(glob.glob(f"{VMS}/*/pharo")): sh(f"md5sum {os.path.dirname(d)}/libPharoVMCore.so; " + vm(os.path.basename(os.path.dirname(d)), "eval '6 * 7'"), show=300)

# ---------------------------------------------------------------- prices
def prices():
    for k in range(2): sh(f"gcc -O2 -o /tmp/prices {W}/bench/prices.c && /tmp/prices | tee {OUT}/prices-{k}.tsv", 600, 3000 if k == 0 else 0)

# ---------------------------------------------------------------- far
def far():
    """Does a loop of the JIT get slower by a cycle when the method it calls lies at some distances (the two then
    meet in the processor's branch tables), or when a heartbeat interrupts it as in the VM?  The placement inside a
    64-byte line is the good one throughout (loop at 0, callee at 24)."""
    if ARCH != "x86_64" or not os.path.exists(f"{W}/jp/jitplace.c"): return
    os.makedirs(OUT + "/far", exist_ok=True)
    sh(f"cd {W}/jp && gcc -O2 -o jitplace jitplace.c && ./jitplace calib | tee {OUT}/far/calib.tsv")
    sh(f"cd {W}/jp && ./jitplace grid compiled 0 262144 64 24 24 8 100000 7 > {OUT}/far/loop-moved.tsv; ./jitplace grid compiled 0 0 8 24 262168 64 100000 7 > {OUT}/far/callee-moved.tsv; wc -l {OUT}/far/*.tsv", 900)
    for name, env in (("plain", ""), ("beat", "JITPLACE_BEAT_US=2000"), ("sled", "JITPLACE_BEAT_US=2000 JITPLACE_SLED=1")):
        sh(f"cd {W}/jp && for i in $(seq 64); do {env} ./jitplace grid compiled 0 0 8 24 24 8 200000 11 | tail -1; done > {OUT}/far/launches-{name}.tsv; wc -l {OUT}/far/launches-{name}.tsv", 900, 200)
    # Is the loop slower while the other logical processor of its core is busy? The loop stays on processor 0
    # (JITPLACE_CPU=0): 64 launches with nothing else running, with a busy loop on the sibling of processor 0, and
    # with one on a processor of another core.
    siblings = sh("cat /sys/devices/system/cpu/cpu0/topology/thread_siblings_list 2>/dev/null", show=0).strip().replace("-", ",").split(",")
    sibling = next((c for c in siblings if c not in ("", "0")), "")
    other = next((str(c) for c in range(1, os.cpu_count() or 1) if str(c) not in siblings), "")
    for name, busy in (("quiet", ""), ("sibling-busy", sibling), ("other-busy", other)):
        if name != "quiet" and not busy: continue
        # the busy loop is the background job itself (taskset becomes it) and keeps none of our pipes, so that it can be stopped
        spin = f"taskset -c {busy} sh -c 'while :; do :; done' > /dev/null 2>&1 < /dev/null & spin=$!; " if busy else ""
        sh(f"{spin}cd {W}/jp; for i in $(seq 64); do JITPLACE_CPU=0 ./jitplace grid compiled 0 0 8 24 24 8 200000 11 | tail -1; done > {OUT}/far/launches-{name}.tsv"
           + ("; kill $spin" if busy else "") + f"; wc -l {OUT}/far/launches-{name}.tsv", 900, 200)
    sh(f"cd {W}/jp && ./jitplace calib | tee -a {OUT}/far/calib.tsv", show=200)

# ---------------------------------------------------------------- ab
# label: (VM, environment, VM options).  aa is the project's VM; t0 is the trial VM with every trial switched off
# (the two differ only in where the compiler put things); th, tp, td and tf switch one trial on each (huge pages
# for the object memory, calls of primitives from fixed code, 32-bit division, prefetching in the collector),
# ta all four; tc is th with the code zone in a huge page as well;
# p0 and p1 are the VM that chooses where the JIT puts its methods, without and with huge pages.
# A trial is off when its variable is absent: the stand-in names keep the environment the same size.
OFF = "LP_HUGE_PAGES=0 LP_PRIM_CALLX=1 LP_DIV3X=1 LP_PREFETCX=8"
CONFIGS = {
    "aa": ("up", OFF, ""),
    "t0": ("trial-slang", OFF, ""),
    "th": ("trial-slang", OFF.replace("PAGES=0", "PAGES=1"), ""),
    "tc": ("trial-slang", OFF.replace("PAGES=0", "PAGES=3"), ""),
    "tp": ("trial-slang", OFF.replace("CALLX", "CALLS"), ""),
    "td": ("trial-slang", OFF.replace("DIV3X", "DIV32"), ""),
    "tf": ("trial-slang", OFF.replace("PREFETCX", "PREFETCH"), ""),
    "ta": ("trial-slang", "LP_HUGE_PAGES=1 LP_PRIM_CALLS=1 LP_DIV32=1 LP_PREFETCH=8", ""),
    "p0": ("place-huge-slang", OFF, ""),
    "p1": ("place-huge-slang", OFF.replace("PAGES=0", "PAGES=1"), ""),
}
def have(labels): return [l for l in labels if os.path.exists(f"{VMS}/{CONFIGS[l][0]}/pharo")]
def ab(prefix="ab", labels=tuple(CONFIGS), rounds=None):
    random.seed(SEED); labels = have(labels)
    for r in range(ROUNDS if rounds is None else rounds):
        for l in random.sample(labels, len(labels)):
            name, env, opts = CONFIGS[l]
            open(f"{OUT}/t/{prefix}-{l}-{r}.txt", "w").write(sh(vm(name, f"st --quit {W}/bench/nine.st 30 100", opts, env), 900, 0)
                                                           + sh(vm(name, f"st --quit {W}/bench/more.st 30 100", opts, env), 900, 0))
        print(prefix, "round", r, f"{time.time()-T:.0f}s", flush=True)

# ---------------------------------------------------------------- rss, start
IMAGES = {"full": ("image", ["--no-default-preferences"]), "small": ("small", [])}
def launch(label, image, expression):
    name, env, opts = CONFIGS[label]; d = f"{VMS}/{name}"; directory, more = IMAGES[image]
    e = dict(os.environ, LD_LIBRARY_PATH=d, SQUEAK_PLUGINS=d, **dict(x.split("=") for x in env.split()))
    return subprocess.Popen([f"{d}/pharo", "--headless"] + opts.split() + [f"{W}/{directory}/Pharo.image"] + more + ["eval", expression], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=e)
def rss(prefix="", labels=("t0", "th", "p1"), times=3):
    """What the process holds two seconds after its launch: having only started, and having made a full collection first."""
    with open(f"{OUT}/rss.tsv", "a") as f:
        for image in IMAGES:
            if not os.path.exists(f"{W}/{IMAGES[image][0]}/Pharo.image"): continue
            for state, expression in (("start", "(Delay forSeconds: 4) wait. 1"), ("collected", "Smalltalk garbageCollect. (Delay forSeconds: 4) wait. 1")):
                for k in range(times):
                    for l in have(labels):
                        p = launch(l, image, expression); time.sleep(float(os.environ.get("SURVEY_RSS_WAIT", "2.5"))); seen = {}
                        try:
                            for line in open(f"/proc/{p.pid}/smaps_rollup"):
                                w = line.split()
                                if len(w) >= 2 and w[0].rstrip(":") in ("Rss", "Anonymous", "AnonHugePages", "Pss"): seen[w[0].rstrip(":")] = w[1]
                        except OSError as err: seen["error"] = repr(err)
                        try: p.wait(timeout=60)
                        except subprocess.TimeoutExpired: p.kill()
                        f.write(f"{prefix}\t{image}\t{state}\t{l}\t{k}\t" + "\t".join(f"{key}={seen[key]}" for key in sorted(seen)) + "\n"); f.flush()
    print(prefix, "rss", f"{time.time()-T:.0f}s", flush=True)
def start(prefix="", labels=("aa", "t0", "th", "ta", "p1"), rounds=40):
    random.seed(SEED + 7); labels = have(labels)
    with open(f"{OUT}/start.tsv", "a") as f:
        for image in IMAGES:
            if not os.path.exists(f"{W}/{IMAGES[image][0]}/Pharo.image"): continue
            for r in range(rounds):
                for l in random.sample(labels, len(labels)):
                    t0 = time.perf_counter(); p = launch(l, image, "1"); o = p.communicate(timeout=120)[0]
                    f.write(f"{prefix}\t{image}\t{l}\t{r}\t{time.perf_counter()-t0:.4f}\t{o.decode(errors='replace').strip()[:20]}\n")
    print(prefix, "start", f"{time.time()-T:.0f}s", flush=True)

# ---------------------------------------------------------------- modes
THP = "/sys/kernel/mm/transparent_hugepage/enabled"
def modes():
    """The system's setting decides whether memory gets huge pages without being asked (always), when asked (madvise) or never."""
    was = re.search(r"\[(\w+)\]", open(THP).read())[1]
    for mode in ("never", "always", "madvise"):
        if f"[{mode}]" not in sh(f"echo {mode} | {SUDO}tee {THP} > /dev/null; cat {THP}", show=200): print("cannot set", mode, flush=True); continue
        ab(prefix=mode, labels=("aa", "t0", "th"), rounds=5); rss(prefix=mode, labels=("t0", "th"), times=2); start(prefix=mode, labels=("t0", "th"), rounds=20)
    sh(f"echo {was} | {SUDO}tee {THP} > /dev/null; cat {THP}", show=200)

# ---------------------------------------------------------------- counts
# (name for perf, raw spelling to fall back on).  Every group also counts cycles and instructions.
INTEL = [   # Golden Cove and later (Sapphire, Emerald and Granite Rapids); names as in perf's event lists
 ("TOPDOWN.SLOTS_P", "cpu/event=0xa4,umask=0x01/"), ("TOPDOWN.BACKEND_BOUND_SLOTS", "cpu/event=0xa4,umask=0x02/"),
 ("TOPDOWN.BAD_SPEC_SLOTS", "cpu/event=0xa4,umask=0x04/"), ("TOPDOWN.BR_MISPREDICT_SLOTS", "cpu/event=0xa4,umask=0x08/"),
 ("TOPDOWN.MEMORY_BOUND_SLOTS", "cpu/event=0xa4,umask=0x10/"), ("IDQ_BUBBLES.CORE", "cpu/event=0x9c,umask=0x01/"),
 ("UOPS_RETIRED.SLOTS", "cpu/event=0xc2,umask=0x02/"), ("UOPS_RETIRED.HEAVY", "cpu/event=0xc2,umask=0x01/"),
 ("UOPS_ISSUED.ANY", "cpu/event=0xae,umask=0x01/"), ("IDQ_BUBBLES.CYCLES_0_UOPS_DELIV.CORE", "cpu/event=0x9c,umask=0x01,cmask=6/"),
 ("INT_MISC.RECOVERY_CYCLES", "cpu/event=0xad,umask=0x01,cmask=1,edge=1/"), ("INT_MISC.CLEAR_RESTEER_CYCLES", "cpu/event=0xad,umask=0x80/"),
 ("INT_MISC.UNKNOWN_BRANCH_CYCLES", "cpu/event=0xad,umask=0x40,frontend=0x7/"), ("BACLEARS.ANY", "cpu/event=0x60,umask=0x01/"),
 ("DSB2MITE_SWITCHES.PENALTY_CYCLES", "cpu/event=0x61,umask=0x02/"), ("IDQ.DSB_UOPS", "cpu/event=0x79,umask=0x08/"),
 ("IDQ.MITE_UOPS", "cpu/event=0x79,umask=0x04/"), ("IDQ.MS_UOPS", "cpu/event=0x79,umask=0x20/"),
 ("LSD.UOPS", "cpu/event=0xa8,umask=0x01/"), ("ICACHE_DATA.STALLS", "cpu/event=0x80,umask=0x04/"),
 ("ICACHE_TAG.STALLS", "cpu/event=0x83,umask=0x04/"), ("ITLB_MISSES.WALK_COMPLETED", "cpu/event=0x11,umask=0x0e/"),
 ("ITLB_MISSES.WALK_ACTIVE", "cpu/event=0x11,umask=0x10,cmask=1/"), ("ITLB_MISSES.STLB_HIT", "cpu/event=0x11,umask=0x20/"),
 ("DTLB_LOAD_MISSES.WALK_COMPLETED", "cpu/event=0x12,umask=0x0e/"), ("DTLB_LOAD_MISSES.WALK_ACTIVE", "cpu/event=0x12,umask=0x10,cmask=1/"),
 ("DTLB_LOAD_MISSES.STLB_HIT", "cpu/event=0x12,umask=0x20/"), ("DTLB_STORE_MISSES.WALK_COMPLETED", "cpu/event=0x13,umask=0x0e/"),
 ("DTLB_STORE_MISSES.WALK_ACTIVE", "cpu/event=0x13,umask=0x10,cmask=1/"), ("DTLB_STORE_MISSES.STLB_HIT", "cpu/event=0x13,umask=0x20/"),
 ("BR_INST_RETIRED.ALL_BRANCHES", "cpu/event=0xc4,umask=0x00/"), ("BR_INST_RETIRED.COND_TAKEN", "cpu/event=0xc4,umask=0x01/"),
 ("BR_INST_RETIRED.COND_NTAKEN", "cpu/event=0xc4,umask=0x10/"), ("BR_INST_RETIRED.NEAR_CALL", "cpu/event=0xc4,umask=0x02/"),
 ("BR_INST_RETIRED.NEAR_RETURN", "cpu/event=0xc4,umask=0x08/"), ("BR_INST_RETIRED.INDIRECT", "cpu/event=0xc4,umask=0x80/"),
 ("BR_INST_RETIRED.NEAR_TAKEN", "cpu/event=0xc4,umask=0x20/"), ("BR_MISP_RETIRED.ALL_BRANCHES", "cpu/event=0xc5,umask=0x00/"),
 ("BR_MISP_RETIRED.COND_TAKEN", "cpu/event=0xc5,umask=0x01/"), ("BR_MISP_RETIRED.COND_NTAKEN", "cpu/event=0xc5,umask=0x10/"),
 ("BR_MISP_RETIRED.INDIRECT_CALL", "cpu/event=0xc5,umask=0x02/"), ("BR_MISP_RETIRED.RET", "cpu/event=0xc5,umask=0x08/"),
 ("BR_MISP_RETIRED.INDIRECT", "cpu/event=0xc5,umask=0x80/"), ("MACHINE_CLEARS.COUNT", "cpu/event=0xc3,umask=0x01,cmask=1,edge=1/"),
 ("MACHINE_CLEARS.MEMORY_ORDERING", "cpu/event=0xc3,umask=0x02/"), ("MACHINE_CLEARS.SMC", "cpu/event=0xc3,umask=0x04/"),
 ("MEM_INST_RETIRED.ALL_LOADS", "cpu/event=0xd0,umask=0x81/"), ("MEM_INST_RETIRED.ALL_STORES", "cpu/event=0xd0,umask=0x82/"),
 ("MEM_INST_RETIRED.STLB_MISS_LOADS", "cpu/event=0xd0,umask=0x11/"), ("MEM_INST_RETIRED.STLB_MISS_STORES", "cpu/event=0xd0,umask=0x12/"),
 ("MEM_INST_RETIRED.SPLIT_LOADS", "cpu/event=0xd0,umask=0x41/"), ("MEM_INST_RETIRED.SPLIT_STORES", "cpu/event=0xd0,umask=0x42/"),
 ("MEM_LOAD_RETIRED.L1_MISS", "cpu/event=0xd1,umask=0x08/"), ("MEM_LOAD_RETIRED.L2_MISS", "cpu/event=0xd1,umask=0x10/"),
 ("MEM_LOAD_RETIRED.L3_MISS", "cpu/event=0xd1,umask=0x20/"), ("MEM_LOAD_RETIRED.FB_HIT", "cpu/event=0xd1,umask=0x40/"),
 ("LD_BLOCKS.STORE_FORWARD", "cpu/event=0x03,umask=0x82/"), ("LD_BLOCKS.NO_SR", "cpu/event=0x03,umask=0x88/"),
 ("LD_BLOCKS.ADDRESS_ALIAS", "cpu/event=0x03,umask=0x04/"), ("L1D.REPLACEMENT", "cpu/event=0x51,umask=0x01/"),
 ("CYCLE_ACTIVITY.STALLS_TOTAL", "cpu/event=0xa3,umask=0x04,cmask=4/"), ("CYCLE_ACTIVITY.STALLS_L1D_MISS", "cpu/event=0xa3,umask=0x0c,cmask=12/"),
 ("CYCLE_ACTIVITY.STALLS_L2_MISS", "cpu/event=0xa3,umask=0x05,cmask=5/"), ("CYCLE_ACTIVITY.STALLS_L3_MISS", "cpu/event=0xa3,umask=0x06,cmask=6/"),
 ("EXE_ACTIVITY.BOUND_ON_LOADS", "cpu/event=0xa6,umask=0x21,cmask=5/"), ("EXE_ACTIVITY.BOUND_ON_STORES", "cpu/event=0xa6,umask=0x40,cmask=2/"),
 ("EXE_ACTIVITY.1_PORTS_UTIL", "cpu/event=0xa6,umask=0x02/"), ("EXE_ACTIVITY.2_PORTS_UTIL", "cpu/event=0xa6,umask=0x04/"),
 ("ARITH.DIV_ACTIVE", "cpu/event=0xb0,umask=0x09,cmask=1/"), ("ASSISTS.ANY", "cpu/event=0xc1,umask=0x1b/"),
 ("RESOURCE_STALLS.SB", "cpu/event=0xa2,umask=0x08/"), ("RESOURCE_STALLS.SCOREBOARD", "cpu/event=0xa2,umask=0x02/"),
 ("MEM_LOAD_RETIRED.L1_HIT", "cpu/event=0xd1,umask=0x01/"), ("MEM_LOAD_RETIRED.L2_HIT", "cpu/event=0xd1,umask=0x02/"),
 ("MEM_LOAD_RETIRED.L3_HIT", "cpu/event=0xd1,umask=0x04/"), ("L2_RQSTS.MISS", "cpu/event=0x24,umask=0x3f/"),
]
ARM = [     # Arm's common events; the Neoverse cores name them like this in perf
 ("stall_frontend", "r23"), ("stall_backend", "r24"), ("stall_slot", "r3f"), ("stall_slot_frontend", "r3e"), ("stall_slot_backend", "r3d"),
 ("op_retired", "r3a"), ("op_spec", "r3b"), ("br_retired", "r21"), ("br_mis_pred_retired", "r22"), ("br_pred", "r12"), ("br_mis_pred", "r10"),
 ("br_immed_spec", "r78"), ("br_return_spec", "r79"), ("br_indirect_spec", "r7a"),
 ("l1d_cache", "r04"), ("l1d_cache_refill", "r03"), ("l1i_cache", "r14"), ("l1i_cache_refill", "r01"), ("l2d_cache", "r16"), ("l2d_cache_refill", "r17"),
 ("l3d_cache", "r2b"), ("l3d_cache_refill", "r2a"), ("ll_cache_rd", "r36"), ("ll_cache_miss_rd", "r37"),
 ("l1d_tlb", "r25"), ("l1d_tlb_refill", "r05"), ("l1i_tlb", "r26"), ("l1i_tlb_refill", "r02"), ("l2d_tlb", "r2f"), ("l2d_tlb_refill", "r2d"),
 ("l2i_tlb", "r30"), ("l2i_tlb_refill", "r2e"), ("dtlb_walk", "r34"), ("itlb_walk", "r35"), ("mem_access", "r13"), ("mem_access_rd", "r66"), ("mem_access_wr", "r67"),
 ("exc_taken", "r09"), ("ld_spec", "r70"), ("st_spec", "r71"), ("dp_spec", "r73"), ("ase_spec", "r74"), ("unaligned_ld_spec", "r68"), ("unaligned_st_spec", "r69"),
]

def usable(perf, events):
    """Which spelling of every event this perf and this processor accept (its name, else the raw one), or none."""
    kept = []
    for name, raw in events:
        for spell in (name, raw):
            u = spell + "u" if spell.endswith("/") else spell + ":u"
            o = sh(f"{perf} stat -x '|' -e '{u}' -- true 2>&1", show=0)
            if re.search(r"^\d+\|", o, re.M): kept.append((name, u)); break
        else: print("not counted here:", name, flush=True)
    return kept

def counts(perf):
    vendor = "arm" if ARCH == "aarch64" else ("intel" if "GenuineIntel" in open("/proc/cpuinfo").read() else "amd")
    events = usable(perf, {"intel": INTEL, "arm": ARM}.get(vendor, []))
    open(f"{OUT}/c/events.txt", "w").write("".join(f"{n}\t{u}\n" for n, u in events))
    per = 6 if vendor == "intel" else 4                                # beside cycles and instructions
    groups = [events[i:i + per] for i in range(0, len(events), per)]
    print(len(events), "events in", len(groups), "groups", flush=True)
    # what perf itself makes of the top-down levels, where it knows the processor
    for t in ("compiled", "sends"):
        for m in ("--topdown", "-M TopdownL1", "-M TopdownL2"):
            open(f"{OUT}/c/builtin-{t}-{m.split()[-1].strip('-')}.txt", "w").write(sh(f"{perf} stat --all-user {m} -- " + vm("up", f"st --quit {W}/bench/task.st {t} 2000") + " 2>&1", 300, 0))
    for g, group in enumerate(groups):
        spec = ",".join(["cycles:u", "instructions:u"] + [u for _, u in group])
        for t in ["none"] + TASKS + (MORE if g < 2 or vendor == "arm" and g < 3 else []):
            sh(f"{perf} stat -x '|' -o {OUT}/c/g{g}-{t}.tsv -e '{spec}' -- " + vm("up", f"st --quit {W}/bench/task.st {t} 2500") + f" > {OUT}/c/g{g}-{t}.out 2>&1", 300, 0)
        print("counts group", g, f"{time.time()-T:.0f}s", flush=True)
    # what each trial is about, with the trial off and on: returns mispredicted, the divider, page walks, stalls on memory
    wanted = ("BR_MISP_RETIRED.RET", "BR_MISP_RETIRED.ALL_BRANCHES", "ARITH.DIV_ACTIVE", "DTLB_LOAD_MISSES.WALK_ACTIVE", "ITLB_MISSES.WALK_ACTIVE",
              "CYCLE_ACTIVITY.STALLS_L2_MISS", "br_mis_pred_retired", "stall_backend", "stall_frontend", "dtlb_walk")
    chosen = [u for n, u in events if n in wanted][:6]
    for label in ("t0", "th", "tp", "td", "tf"):
        name, env, opts = CONFIGS[label]
        if not os.path.exists(f"{VMS}/{name}/pharo"): continue
        for t in ["none", "allocation", "integers", "collection", "compiler", "symbols"] + MORE:
            sh(f"{perf} stat -x '|' -o {OUT}/c/trial-{label}-{t}.tsv -e '{','.join(['cycles:u', 'instructions:u'] + chosen)}' -- " + vm(name, f"st --quit {W}/bench/task.st {t} 2500", opts, env) + f" > {OUT}/c/trial-{label}-{t}.out 2>&1", 300, 0)
        print("trial counts", label, f"{time.time()-T:.0f}s", flush=True)
    # the counts that need no processor counter, once
    for t in ["none"] + TASKS:
        sh(f"{perf} stat -x '|' -o {OUT}/c/sw-{t}.tsv -e task-clock,page-faults,minor-faults,major-faults,context-switches,cpu-migrations,cycles:u,instructions:u,cycles:k,instructions:k -- " + vm("up", f"st --quit {W}/bench/task.st {t} 2500") + f" > {OUT}/c/sw-{t}.out 2>&1", 300, 0)

# ---------------------------------------------------------------- record
def symbols_of(path):
    table = []
    for line in sh(f"nm -n --defined-only {path}; nm -n -D --defined-only {path}", show=0).splitlines():
        p = line.split()
        if len(p) == 3 and p[1] in "tTwW": table.append((int(p[0], 16), p[2]))
    return sorted(set(table))

def record(perf):
    lib = f"{VMS}/up/libPharoVMCore.so"; table = symbols_of(lib); starts = [a for a, _ in table]
    sh(f"nm -n --defined-only {lib} | gzip > {OUT}/r/symbols.txt.gz", show=0)
    import bisect
    for what, event, period in (("cycles", "cycles:u", 100003), ("brmiss", "branch-misses:u", 2003)):
        for t in TASKS + MORE:
            data = f"/tmp/perf-{what}-{t}.data"; mapfile = f"{OUT}/r/{t}.map"
            sh(f"{perf} record -q -e {event} -c {period} -o {data} -- " + vm("up", f"st --quit {W}/bench/task.st {t} 2500 {mapfile}") + f" > {OUT}/r/{what}-{t}.out 2>&1", 300, 0)
            script = sh(f"{perf} script -i {data} -F ip,dso 2>&1", 600, 0)
            jit, bases, zone = [], {}, None
            if os.path.exists(mapfile):
                for line in open(mapfile, errors="replace"):
                    p = line.split(None, 2)
                    if len(p) < 3: continue                      # a name that holds a line end
                    if p[0] == "at" and p[1].startswith("16r"): jit.append((int(p[1][3:], 16), p[2].strip()))
                    elif p[0] == "map" and "-" in p[1]:
                        f = line.split()
                        lo, hi = (int(x, 16) for x in f[1].split("-"))
                        if f[2] == "rwxp": zone = (lo, hi)
                        if len(f) >= 7 and f[3] == "00000000": bases.setdefault(os.path.basename(f[6]), lo)
            jit.sort(); jstarts = [a for a, _ in jit]
            by_symbol, by_ip, total = collections.Counter(), collections.Counter(), 0
            for line in script.splitlines():
                p = line.split(None, 1)
                if not p or not re.fullmatch(r"[0-9a-f]+", p[0]): continue
                ip = int(p[0], 16); dso = os.path.basename(p[1].strip(" ()")) if len(p) > 1 else "?"; total += 1
                if zone and zone[0] <= ip < zone[1]:
                    i = bisect.bisect_right(jstarts, ip) - 1
                    name = "jit:" + (jit[i][1] if i >= 0 else "?"); by_ip[ip] += 1
                elif dso.startswith("libPharoVMCore") and dso in bases:
                    off = ip - bases[dso]; i = bisect.bisect_right(starts, off) - 1
                    name = "vm:" + (table[i][1] if i >= 0 else "?"); by_ip[("vm", off)] += 1
                else: name = "lib:" + dso
                by_symbol[name] += 1
            with open(f"{OUT}/r/{what}-{t}.top.tsv", "w") as f:
                f.write(f"# samples {total} event {event} period {period}\n")
                for name, n in by_symbol.most_common(80): f.write(f"{n}\t{100*n/max(total,1):.2f}\t{name}\n")
            with open(f"{OUT}/r/{what}-{t}.ips.tsv", "w") as f:
                for ip, n in by_ip.most_common(3000): f.write((f"vm+{ip[1]:x}" if isinstance(ip, tuple) else f"{ip:x}") + f"\t{n}\n")
            try: os.remove(data)
            except OSError: pass
            print("record", what, t, total, "samples", by_symbol.most_common(3), f"{time.time()-T:.0f}s", flush=True)
    sh(f"for z in {OUT}/r/*.zone; do xz -T0 -f $z; done; gzip -f {OUT}/r/*.map; cp {lib} {OUT}/r/ && xz -T0 -f {OUT}/r/libPharoVMCore.so; du -sh {OUT}/r", show=300)

# ---------------------------------------------------------------- guest
GUEST_EVENTS = ("TOPDOWN.SLOTS_P", "TOPDOWN.BACKEND_BOUND_SLOTS", "TOPDOWN.BAD_SPEC_SLOTS", "TOPDOWN.BR_MISPREDICT_SLOTS", "TOPDOWN.MEMORY_BOUND_SLOTS", "IDQ_BUBBLES.CORE",
    "UOPS_RETIRED.SLOTS", "IDQ_BUBBLES.CYCLES_0_UOPS_DELIV.CORE", "BR_MISP_RETIRED.ALL_BRANCHES", "BR_MISP_RETIRED.RET", "BR_MISP_RETIRED.INDIRECT", "BR_MISP_RETIRED.COND_TAKEN",
    "BR_MISP_RETIRED.COND_NTAKEN", "BR_INST_RETIRED.ALL_BRANCHES", "BR_INST_RETIRED.NEAR_CALL", "BR_INST_RETIRED.INDIRECT", "BR_INST_RETIRED.NEAR_TAKEN", "DTLB_LOAD_MISSES.WALK_ACTIVE",
    "DTLB_STORE_MISSES.WALK_ACTIVE", "ITLB_MISSES.WALK_ACTIVE", "CYCLE_ACTIVITY.STALLS_L1D_MISS", "CYCLE_ACTIVITY.STALLS_L2_MISS", "MEM_LOAD_RETIRED.L1_MISS", "MEM_LOAD_RETIRED.L2_MISS",
    "ARITH.DIV_ACTIVE", "IDQ.DSB_UOPS", "IDQ.MITE_UOPS", "DSB2MITE_SWITCHES.PENALTY_CYCLES", "INT_MISC.CLEAR_RESTEER_CYCLES", "ICACHE_DATA.STALLS", "MACHINE_CLEARS.COUNT",
    "LD_BLOCKS.STORE_FORWARD", "MEM_INST_RETIRED.ALL_LOADS", "MEM_INST_RETIRED.ALL_STORES", "ICACHE_TAG.STALLS", "BACLEARS.ANY",
    "stall_frontend", "stall_backend", "stall_slot", "stall_slot_frontend", "stall_slot_backend", "op_retired", "op_spec", "br_retired", "br_mis_pred_retired", "l1d_cache_refill",
    "l2d_cache_refill", "l1i_cache_refill", "l1d_tlb_refill", "l1i_tlb_refill", "dtlb_walk", "itlb_walk", "ll_cache_miss_rd", "mem_access", "br_indirect_spec", "br_immed_spec")
def guest_build():
    """Linux inside Pharo, built as the project's own workflow builds it: clang and libLLVM of its versions.lock, then build.sh."""
    d = f"{W}/lp"
    sh(f"[ -d {d} ] || git clone -q https://github.com/linux-pharo/linux-pharo.git {d}; cd {d} && git log --oneline -1 && cat versions.lock")
    sh(f"cd {d} && . ./versions.lock && . /etc/os-release && {SUDO}install -d /etc/apt/keyrings && curl -fsSL https://apt.llvm.org/llvm-snapshot.gpg.key | {SUDO}tee /etc/apt/keyrings/apt.llvm.org.asc > /dev/null"
       f" && echo \"deb [signed-by=/etc/apt/keyrings/apt.llvm.org.asc] https://apt.llvm.org/$VERSION_CODENAME/ llvm-toolchain-$VERSION_CODENAME-$CLANG_VERSION main\" | {SUDO}tee /etc/apt/sources.list.d/llvm.list > /dev/null"
       f" && {SUDO}apt-get update -qq; {SUDO}env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends clang-$CLANG_VERSION lld-$CLANG_VERSION llvm-$CLANG_VERSION libllvm$CLANG_VERSION make gcc flex bison bc unzip python3 2>&1 | tail -2", 1200)
    for step in ("fetch", "build", "boot"):
        sh(f"cd {d} && ./build.sh {step} > {OUT}/guest-{step}.log 2>&1; echo ended with $?; tail -3 {OUT}/guest-{step}.log", 2400)
    # a text of the size the project's own measurements grep through, made of the boot log
    sh(f"cd {d}/work && python3 -c \"t=open('boot.log','rb').read(); n=267008; open('bench.txt','wb').write((t*(n//len(t)+1))[:n])\" && {{ cat user/initramfs.list; echo \"file /bench {d}/work/bench.txt 0644 0 0\"; }} > bench.list"
       f" && user/gen_init_cpio bench.list > bench.cpio; ls -l bench.cpio; grep -c clocksource bench.txt")
    sh(f"mkdir -p {W}/guest-run && cp {d}/work/llvm2pharo/build/image/Pharo.image {d}/work/llvm2pharo/build/image/Pharo.changes {W}/guest-run/ && ln -sf {d}/work/llvm2pharo/build/image/*.sources {W}/guest-run/; ls -l {W}/guest-run")
    return os.path.exists(f"{d}/work/bench.cpio") and os.path.getsize(f"{d}/work/bench.cpio") > 100000 and os.path.exists(f"{W}/guest-run/Pharo.image")
def guest_command(task, seconds):
    d = f"{W}/lp"; w = f"{d}/work"
    code = sh(f"grep -o 'CODE_SIZE:-[0-9a-z]*' {d}/tools/boot/boot.sh | head -1 | cut -d- -f2", show=0).strip()
    # the library of the compiler that wrote the bitcode, looked for where the project's build.sh looks (an older one cannot read it)
    llvm = sh(f". {d}/versions.lock; for l in /usr/lib/llvm-$CLANG_VERSION/lib/libLLVM.so.$CLANG_VERSION.1 /usr/lib/llvm-$CLANG_VERSION/lib/libLLVM.so"
              " /usr/lib64/libLLVM.so.$CLANG_VERSION.1 /usr/lib/libLLVM.so.$CLANG_VERSION.1; do [ -e $l ] && echo $l && break; done", show=0).strip()
    env = (f"LLVM2PHARO_ROOT={w}/llvm2pharo LINUX_PHARO_SRC={d}/src LINUX_PHARO_BITCODE={w}/build/vmlinux.bc LINUX_PHARO_SECTIONS={w}/build/arch/pharo/kernel/vmlinux.sections"
           f" LINUX_PHARO_INITRD={w}/bench.cpio LLVM2PHARO_LIBLLVM={llvm} LP_TASK={task} LP_SECONDS={seconds}")
    return f"env {env} {w}/vm/pharo {'--codeSize=' + code if code else ''} --headless {W}/guest-run/Pharo.image --no-default-preferences st {w}/llvm2pharo/scripts/load.st {W}/bench/guest.st"
def guest(perf):
    if not guest_build(): print("guest: not built", flush=True); return
    print("guest command:", guest_command("loop", 4), flush=True)
    vendor = "arm" if ARCH == "aarch64" else "intel"
    events = [(n, u) for n, u in usable(perf, [e for e in (ARM if vendor == "arm" else INTEL) if e[0] in GUEST_EVENTS])]
    per = 6 if vendor == "intel" else 4; groups = [events[i:i + per] for i in range(0, len(events), per)]
    for task in ("loop", "grep"):
        # once without counters: how long until the task repeats
        p = subprocess.Popen(["bash", "-c", f"cd {W}/guest-run && " + guest_command(task, 4)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        t0 = time.time(); ready = None; lines = []
        for line in p.stdout:
            lines.append(line)
            if line.startswith("READY"): ready = time.time() - t0
        p.wait(); open(f"{OUT}/c/guest-{task}-plain.out", "w").write("".join(lines))
        print("guest", task, "ready after", ready, [l.strip() for l in lines if l.startswith(("STEP", "TRANSLATE", "ERROR", "NO "))][:12], flush=True)
        if ready is None: continue
        delay = int(1000 * (ready * 1.15 + 3)); window = 8000; seconds = int(ready * 0.3 + 3 + window / 1000 + 6)
        for g, group in enumerate(groups):
            spec = ",".join(["cycles:u", "instructions:u"] + [u for _, u in group])
            sh(f"cd {W}/guest-run && {perf} stat -x '|' -D {delay} --timeout {window} -o {OUT}/c/guest-{task}-g{g}.tsv -e '{spec}' -- " + guest_command(task, seconds) + f" > {OUT}/c/guest-{task}-g{g}.out 2>&1", 900, 0)
        print("guest counts", task, len(groups), "groups", f"{time.time()-T:.0f}s", flush=True)

if __name__ == "__main__":
    perf, pmu = probe() if "probe" in PARTS else (find_perf(), False)
    if os.environ.get("SURVEY_ONLY_WITH_COUNTERS") and not pmu: print("no counters here: nothing more to do"); sys.exit(0)
    fetch()
    for part, run in (("prices", prices), ("far", far), ("counts", lambda: counts(perf)), ("record", lambda: record(perf)), ("ab", ab), ("rss", rss), ("start", start), ("modes", modes), ("guest", lambda: guest(perf))):
        if part == "modes" and not os.environ.get("SURVEY_MODES"): continue
        if part == "guest" and not os.environ.get("SURVEY_GUEST"): continue
        if part in PARTS and (part not in ("counts", "record", "guest") or pmu):
            try: run()
            except Exception as e: print(part, "failed:", repr(e), flush=True)
    print("done", f"{time.time()-T:.0f}s", flush=True)
