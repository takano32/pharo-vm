"""One runner: which processor it has and whether its counters can be read, and then, with the VMs of vm/build.sh:

  ab      the nine tasks, each configuration of CONFIGS once a round in random order (time only; every runner)
  counts  each task alone under `perf stat`, one group of events after another (runners whose counters can be read)
  record  each task alone under `perf record`: where the cycles and the mispredicted branches are (the same runners)

SURVEY_OUT, SURVEY_WORK and SURVEY_VMS say where the results go, where bench/ is and where the VMs are;
SURVEY_PARTS picks the parts (default: all that the runner can do), SURVEY_ROUNDS the rounds of `ab`."""
import collections, glob, os, platform, random, re, shutil, subprocess, sys, time

OUT = os.environ.get("SURVEY_OUT", "out"); W = os.environ.get("SURVEY_WORK", "."); VMS = os.environ.get("SURVEY_VMS", "vms")
PARTS = os.environ.get("SURVEY_PARTS", "probe,ab,counts,record").split(",")
ROUNDS = int(os.environ.get("SURVEY_ROUNDS", "8")); SEED = int(os.environ.get("SURVEY_SEED", "1"))
OUT, W, VMS = (os.path.abspath(p) for p in (OUT, W, VMS))
for d in ("", "/t", "/c", "/r"): os.makedirs(OUT + d, exist_ok=True)
T = time.time(); ARCH = platform.machine()
TASKS = ["interpreted", "compiled", "sends", "memory", "allocation", "integers", "collection", "compiler", "symbols"]
IMAGE_URL = "https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip"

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
    for d in sorted(glob.glob(f"{VMS}/*/pharo")): sh(f"md5sum {os.path.dirname(d)}/libPharoVMCore.so; " + vm(os.path.basename(os.path.dirname(d)), "eval '6 * 7'"), show=300)

# ---------------------------------------------------------------- ab
# label: (VM, environment, VM options).  aa and h0 run the same way and differ only in the binary; h0 against h1 is
# one binary with and without huge pages for the object memory; c1 against c3 adds them for a code zone of 4 MB.
CONFIGS = {
    "aa": ("up", "LP_HUGE_PAGES=0", ""),
    "h0": ("huge-pages", "LP_HUGE_PAGES=0", ""),
    "h1": ("huge-pages", "LP_HUGE_PAGES=1", ""),
    "c1": ("huge-pages", "LP_HUGE_PAGES=1", "--codeSize=4m"),
    "c3": ("huge-pages", "LP_HUGE_PAGES=3", "--codeSize=4m"),
}
def ab():
    random.seed(SEED); labels = [l for l in CONFIGS if os.path.exists(f"{VMS}/{CONFIGS[l][0]}/pharo")]
    for r in range(ROUNDS):
        for l in random.sample(labels, len(labels)):
            name, env, opts = CONFIGS[l]
            open(f"{OUT}/t/ab-{l}-{r}.txt", "w").write(sh(vm(name, f"st --quit {W}/bench/nine.st 30 100", opts, env), 900, 0))
        print("ab round", r, f"{time.time()-T:.0f}s", flush=True)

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
        for t in ["none"] + TASKS:
            sh(f"{perf} stat -x '|' -o {OUT}/c/g{g}-{t}.tsv -e '{spec}' -- " + vm("up", f"st --quit {W}/bench/task.st {t} 2500") + f" > {OUT}/c/g{g}-{t}.out 2>&1", 300, 0)
        print("counts group", g, f"{time.time()-T:.0f}s", flush=True)
    # the page walks with and without huge pages (the configurations of the timed part)
    walks = [u for n, u in events if "WALK" in n or n in ("dtlb_walk", "itlb_walk", "l1d_tlb_refill", "l2d_tlb_refill")][:6]
    for label in ("h0", "h1", "c1", "c3"):
        name, env, opts = CONFIGS[label]
        if not os.path.exists(f"{VMS}/{name}/pharo"): continue
        for t in ["none"] + TASKS:
            sh(f"{perf} stat -x '|' -o {OUT}/c/walks-{label}-{t}.tsv -e '{','.join(['cycles:u', 'instructions:u'] + walks)}' -- " + vm(name, f"st --quit {W}/bench/task.st {t} 2500", opts, env) + f" > {OUT}/c/walks-{label}-{t}.out 2>&1", 300, 0)
        print("walks", label, f"{time.time()-T:.0f}s", flush=True)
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
        for t in TASKS:
            data = f"/tmp/perf-{what}-{t}.data"; mapfile = f"{OUT}/r/{t}.map"
            sh(f"{perf} record -q -e {event} -c {period} -o {data} -- " + vm("up", f"st --quit {W}/bench/task.st {t} 2500 {mapfile}") + f" > {OUT}/r/{what}-{t}.out 2>&1", 300, 0)
            script = sh(f"{perf} script -i {data} -F ip,dso 2>&1", 600, 0)
            jit, bases, zone = [], {}, None
            if os.path.exists(mapfile):
                for line in open(mapfile, errors="replace"):
                    p = line.split(None, 2)
                    if p[0] == "at" and len(p) == 3: jit.append((int(p[1].replace("16r", ""), 16), p[2].strip()))
                    elif p[0] == "map":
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

if __name__ == "__main__":
    perf, pmu = probe() if "probe" in PARTS else (find_perf(), False)
    if os.environ.get("SURVEY_ONLY_WITH_COUNTERS") and not pmu: print("no counters here: nothing more to do"); sys.exit(0)
    fetch()
    for part, run in (("counts", lambda: counts(perf)), ("record", lambda: record(perf)), ("ab", ab)):
        if part in PARTS and (part == "ab" or pmu):
            try: run()
            except Exception as e: print(part, "failed:", repr(e), flush=True)
    print("done", f"{time.time()-T:.0f}s", flush=True)
