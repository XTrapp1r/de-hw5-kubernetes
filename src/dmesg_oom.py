import re
import sys

uids = [u.replace("-", "_") for u in sys.argv[1:]]
path = re.compile(r"/docker/[0-9a-f]+/kubelet\.slice/\S*?(pod[0-9a-f_]+)\.slice/cri-containerd-([0-9a-f]{12})[0-9a-f]*\.scope")
lines = sys.stdin.read().splitlines()
for j, line in enumerate(lines):
    if not ("Tasks in" in line and any(u in line for u in uids)):
        continue
    i = max(k for k in range(j) if "oom-kill:constraint" in lines[k])
    m = max(k for k in range(i) if "memory: usage" in lines[k])
    end = next((k for k in range(j + 1, len(lines)) if "invoked oom-killer" in lines[k]), len(lines))
    out = [lines[m]] + [ln for ln in lines[i + 1:end] if "Killed process" in ln or "Tasks in" in ln]
    seen = set()
    for o in out:
        key = re.sub(r"^\[[ \d.]+\] ", "", o)
        if key in seen:
            continue
        seen.add(key)
        print(path.sub(r"…/\1/cri-containerd-\2…", o))
