import collections, json, os, re

def read(path):
    with open(path) as f:
        return f.read().strip()

procs = []
for pid in filter(str.isdigit, os.listdir("/proc")):
    if int(pid) == os.getpid():
        continue
    try:
        status = dict(l.split(":", 1) for l in read(f"/proc/{pid}/status").splitlines() if ":" in l)
        args = read(f"/proc/{pid}/cmdline").replace("\0", " ").strip()
        cwd = os.readlink(f"/proc/{pid}/cwd")
    except OSError:
        continue
    checkout = re.match(r"/data/workspace/(?:worktrees/[^/]+/)?([^/]+)", cwd)
    procs.append({
        "pid": pid,
        "name": status["Name"].strip(),
        "args": (args or status["Name"].strip())[:80],
        "threads": int(status["Threads"]),
        "mb": int(status.get("VmRSS", "0").split()[0]) // 1024,
        "place": checkout.group(1) if checkout else "everything else",
    })

places = collections.defaultdict(collections.Counter)
for p in procs:
    places[p["place"]][p["name"]] += p["threads"]

print(json.dumps({
    "used": read("/sys/fs/cgroup/pids.current"),
    "limit": read("/sys/fs/cgroup/pids.max"),
    "places": [
        {"name": n, "threads": sum(c.values()), "top": " · ".join(f"{k} {v}" for k, v in c.most_common(4))}
        for n, c in sorted(places.items(), key=lambda i: -sum(i[1].values()))
    ],
    "procs": sorted(procs, key=lambda p: -p["threads"])[:40],
}))
