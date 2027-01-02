"""Read <dir>/<VM>-<round>.txt: for every task, the median over the rounds of the shortest time, and of the quotient after / before of a round."""
import glob, re, statistics, sys
times = {}
for path in glob.glob(sys.argv[1] + "/*-*.txt"):
    vm, turn = re.search(r"/(before|change)-(\d+)\.txt$", path).groups()
    for line in open(path):
        if line.startswith("us "):
            task, numbers = line[3:].split(":")
            times[task, vm, int(turn)] = min(map(int, numbers.split()))
for task in dict.fromkeys(t for t, _, _ in times):
    rounds = sorted(r for t, v, r in times if t == task and v == "before" and (task, "change", r) in times)
    a, b = ([times[task, v, r] for r in rounds] for v in ("before", "change"))
    q = sorted(y / x for x, y in zip(a, b))
    print(f"{task:18} before {statistics.median(a):9.0f} us  change {statistics.median(b):9.0f} us  {statistics.median(q):.3f} (rounds {q[0]:.3f} to {q[-1]:.3f}), shortest {min(b) / min(a):.3f}")
