import json
import sys

info = json.load(sys.stdin)["info"]
b = info["backend"]
n, p = b["totalDrivesPerSet"][0], b["standardSCParity"]
print(f"mode={info['mode']} backend={b['backendType']} sets={b['totalSets']} drives/set={b['totalDrivesPerSet']} "
      f"parity STANDARD={p} -> EC {n - p}+{p}; online={b['onlineDisks']} offline={b['offlineDisks']}")
print(f"buckets={info['buckets']['count']} objects={info['objects']['count']} usage={info['usage']['size']} bytes")
for srv in sorted(info["servers"], key=lambda s: s["endpoint"]):
    for d in srv["drives"]:
        print(f"  {srv['endpoint']:46} {srv['state']:7} {d['endpoint']:58} {d['state']:4} used {(d.get('usedspace') or 0) / 2**20:6.1f} MiB")
