"""stepcensus on every task: the forms processors are slow with, counted in the instructions the VM really executes.
CENSUS_OUT, CENSUS_VMS (the VMs of vm/build.sh), CENSUS_TASKS (names with commas), CENSUS_N (instructions a task),
CENSUS_VM (which VM, default up) and CENSUS_ENV (settings for it)."""
import os, subprocess, time
HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.abspath(os.environ.get("CENSUS_OUT", "out")); VMS = os.path.abspath(os.environ.get("CENSUS_VMS", "vms"))
N = os.environ.get("CENSUS_N", "20000000"); NAME = os.environ.get("CENSUS_VM", "up"); ENV = os.environ.get("CENSUS_ENV", "")
TASKS = os.environ.get("CENSUS_TASKS", "interpreted,compiled,sends,memory,allocation,integers,collection,compiler,symbols,hash,compare,multiply,copy,divide,print,lookup").split(",")
IMAGE = "https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip"
os.makedirs(OUT, exist_ok=True); T = time.time()
def sh(cmd, limit=3600, show=2500):
    try: r = subprocess.run(["bash", "-c", cmd], cwd=HERE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", timeout=limit)
    except subprocess.TimeoutExpired: print("timeout", cmd[:120], flush=True); return ""
    print(f"[{r.returncode}] {time.time()-T:.0f}s {cmd[:140]}\n{r.stdout[-show:]}", flush=True); return r.stdout
sh(f"sed -n '1,/^$/p' /proc/cpuinfo > {OUT}/cpu.txt; grep -m1 'model name' /proc/cpuinfo; cat /proc/sys/kernel/yama/ptrace_scope")
sh("gcc -O2 -o stepcensus stepcensus.c -lcapstone && ls -l stepcensus")
sh(f"mkdir -p image && cd image && [ -e Pharo.image ] || {{ curl -fsSL -o i.zip {IMAGE} && unzip -q -o i.zip && mv *.image Pharo.image && mv *.changes Pharo.changes; }}; ls")
D = f"{VMS}/{NAME}"
sh(f"{{ nm -n --defined-only {D}/libPharoVMCore.so; nm -n -D --defined-only {D}/libPharoVMCore.so; }} | xz -T0 > {OUT}/symbols.txt.xz; ls -l {OUT}/symbols.txt.xz")
for t in TASKS:
    t0 = time.time()
    sh(f"./stepcensus -n {N} -t 1500 -o {OUT}/census-{t}.tsv -- env {ENV} LD_LIBRARY_PATH={D} SQUEAK_PLUGINS={D} {D}/pharo --headless {HERE}/image/Pharo.image --no-default-preferences st --quit {HERE}/census.st {t} 1500 {OUT}/{t}.map 2>&1 | tail -4; head -3 {OUT}/census-{t}.tsv", 1800)
    print(t, f"{time.time()-t0:.0f}s", flush=True)
sh(f"gzip -f {OUT}/*.map; xz -T0 -f {OUT}/census-*.tsv; ls -la {OUT}")
