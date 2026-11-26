import sys

path, prefix = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else ""
lines = open(path, encoding="utf-8").read().splitlines()
cols = lines[0].split()[1:]
running, best, when = set(), 0, "-"
for ln in lines[1:]:
    t, *vals = ln.split()
    row = dict(zip(cols, vals))
    if not row["POD"].startswith(prefix):
        continue
    if row["PHASE"] == "Running" and row["REASON"] == "<none>":
        running.add(row["POD"])
    else:
        running.discard(row["POD"])
    if len(running) > best:
        best, when = len(running), t
print(f"максимум одновременно работавших подов {prefix + '*' if prefix else '(все)'}: {best} (впервые в {when}, по журналу наблюдения {path})")
