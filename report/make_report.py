import os
import re
import shutil
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOGS, GEN = Path(os.environ.get("HW5_LOGS", ROOT / "logs")), Path(__file__).with_name("gen")
GEN.mkdir(exist_ok=True)
for f in GEN.glob("*.tex"):
    f.unlink()
NUM = {}


def short(ln):
    ln = ln.replace(str(ROOT) + "/", "").replace(str(ROOT), ".")
    return re.sub(r"\s+$", "", ln)


def blocks(log):
    text = (LOGS / log).read_text(encoding="utf-8")
    return [b.strip("\n") for b in re.split(r"\n(?=\$ |# ===== )", "\n" + text) if b.startswith("$ ")]


def block(log, needle, nth=0, keep=None, drop=None, cmd=True):
    found = [b for b in blocks(log) if needle in b.splitlines()[0]]
    lines = [short(ln) for ln in found[nth].splitlines()]
    head, body = lines[:1], lines[1:]
    if keep:
        body = [ln for ln in body if re.search(keep, ln)]
    if drop:
        body = [ln for ln in body if not re.search(drop, ln)]
    return (head if cmd else []) + body


def text(path, keep=None):
    lines = (ROOT / path).read_text(encoding="utf-8").splitlines()
    return [ln for ln in lines if not keep or re.search(keep, ln)]


def verb(name, *parts):
    body = "\n".join(ln for p in parts for ln in p).replace("\t", "    ")
    (GEN / f"{name}.tex").write_text("\\begin{Verbatim}\n" + body + "\n\\end{Verbatim}\n", encoding="utf-8")


def first(rx, s, group=1):
    m = re.search(rx, s)
    if not m:
        raise SystemExit(f"не найдено: {rx}")
    return m.group(group)


def dedupe_watch(path, keep=None):
    lines = (LOGS.parent / path).read_text(encoding="utf-8").splitlines()
    cols = lines[0].split()[1:-1]
    seen, rows = {}, [["время"] + cols]
    for ln in lines[1:]:
        parts = ln.split()[:-1]
        if keep and not re.search(keep, parts[1]):
            continue
        state = tuple(parts[2:])
        if seen.get(parts[1]) == state or (parts[3] == "<none>" and parts[1] not in seen):
            seen[parts[1]] = state
            continue
        seen[parts[1]] = state
        rows.append([parts[0]] + parts[1:])
    w = [max(len(r[i]) for r in rows) for i in range(len(rows[0]))]
    return ["  ".join(c.ljust(w[i]) for i, c in enumerate(r)).rstrip() for r in rows]


def cmp_lines(b):
    return [re.sub(r"\s+с \.\./hw3/results/mapreduce/\S+", "", ln) for ln in b if not re.match(r"\s*$", ln)]


c = "01_cluster.log"
host = "\n".join(block(c, "docker info"))
NUM["VmCpu"] = first(r"(\d+) CPU", host)
NUM["VmMem"] = f"{int(first(r'(\d+) байт', host)) / 2**30:.2f}".replace(".", ",")
NUM["KindVer"] = first(r"kind (v[\d.]+)", "\n".join(block(c, "kind version")))
NUM["KubeVer"] = first(r"Server Version: (v[\d.]+)", "\n".join(block(c, "$ kubectl version")))
verb("nodes", block(c, "custom-columns='NODE"), block(c, "kubeadm-flags"),
     block(c, "describe node hw5-worker2", keep=r"Allocatable|Allocated|Resource|^\s+cpu|^\s+memory|^\s+pods"))

i = "02_image.log"
verb("dockerfile", ["$ cat Dockerfile"], text("Dockerfile"))
verb("image", block(i, "md5 -r"), block(i, "diff -s"), block(i, "docker images hw5/skills"),
     block(i, "docker image inspect"), block(i, "import sys, boto3"), block(i, "crictl images"))

m = "03_memory.log"
oom_logs = block(m, "podlogs hw5 run=oom")
oom_max = sorted(max(float(x) for x in re.findall(r"current=([\d.]+) MiB", part)) for part in "\n".join(oom_logs).split("### ")[1:])
NUM["OomLastMiB"] = f"{oom_max[0]:.0f}" if round(oom_max[0]) == round(oom_max[-1]) else f"{oom_max[0]:.0f}--{oom_max[-1]:.0f}"
dm = block(m, "dmesg_oom.py")
second = next(k for k, ln in enumerate(dm[2:], 2) if "memory: usage" in ln)
dm = [dm[0]] + [re.sub(r"total-vm:\d+kB, (anon-rss:\d+kB).*", r"\1", ln) for ln in dm[1:second]]
verb("oom", block(m, "grep -A7 'resources:' k8s/memory/pairs-oom.yaml"),
     block(m, "custom-columns='POD:.metadata.name,REASON"),
     oom_logs[: next(k for k, ln in enumerate(oom_logs[2:], 2) if ln.startswith("### "))],
     dm, block(m, "describe job pairs-oom", keep=r"Pods Statuses|Warning|Normal"))
measure = (LOGS / "jobs/pairs-measure.log").read_text(encoding="utf-8").splitlines()
first_pod = measure[: next(k for k, ln in enumerate(measure[1:], 1) if ln.startswith("### "))]
verb("measure", ["$ cat logs/jobs/pairs-measure.log   # первый под целиком, у остальных строка MEM"],
     [ln for ln in first_pod if re.match(r"### |pod |время|MEM", ln) or re.match(r"\[mem +(0\.\d|1\.0)s\]", ln)],
     [ln for ln in measure[len(first_pod):] if re.match(r"### |MEM", ln)],
     block(m, "statistics as s"), block(m, "echo \"пик"))
stats = " ".join(block(m, "statistics as s"))
NUM["PeakMiB"] = first(r"max ([\d.]+)", stats).replace(".", "{,}")
NUM["PeakMean"] = first(r"среднее ([\d.]+)", stats).replace(".", ",")
NUM["PeakStd"] = first(r"ст\.откл\. ([\d.]+)", stats).replace(".", ",")
NUM["LimitMi"] = first(r"-> (\d+)Mi", " ".join(block(m, "echo \"пик")))
anon = [float(x) for x in re.findall(r"anon=([\d.]+) MiB, file", "\n".join(measure))]
NUM["AnonMiB"] = f"{max(anon):.1f}".replace(".", ",")
tuned = block(m, "podlogs hw5 run=tuned")
verb("tuned", block(m, "grep -A7 'resources:' k8s/memory/pairs-tuned.yaml"),
     [tuned[0]] + [ln for ln in tuned[1:] if re.match(r"pod |MEM", ln)], cmp_lines(block(m, "compare.py", keep=r"СОВПАДАЕТ|ОТЛИЧ|ИТОГ")))
verb("sweep", block(m, "for r in oom sweep-80"), block(m, "grep -H '^MEM'"))

s = "04_s3.log"
sts = block(s, "get sts,pods,svc,pvc", keep=r"pod/|persistentvolumeclaim/")
sts = [sts[0]] + [ln for ln in sts[1:] if ln.startswith("pod/")] + \
      ["  ".join(ln.split()[:5]) for ln in sts[1:] if ln.startswith("persistentvolumeclaim/")]
info = block(s, "rfs_admin_k8s info", 0)
verb("rustfs", sts, [info[0], info[1]] + [re.sub(r"^\s+\S+\s+(online)\s+(\S+)\s+(\S+).*", r"  \2  \3", ln) for ln in info[3:]])
shards = block(s, "part.1")
NUM["ShardBytes"] = shards[1].split()[0]
verb("migrate", block(s, "podlogs hw5 job-name=s3-migrate", keep=r"источник|создан|all_vacancies|skills\.csv|перенесено"),
     block(s, "for k in raw/hh"),
     [shards[0]] + [re.sub(r"/var/local-path-provisioner/pvc-[0-9a-f-]+_s3_(data-rustfs-\d)/hh-lake/raw/hh/all_vacancies\.csv/[0-9a-f-]+/", r"…/\1/hh-lake/…/all_vacancies.csv/…/", ln) for ln in shards[1:]])

p = "05_parallel.log"
verb("parts", block(p, "times hw5 app=pairs-parts"), block(p, "concurrency.py"),
     block(p, "podlogs hw5 job-name=pairs-merge", keep=r"частей|TOP"), cmp_lines(block(p, "compare.py", keep=r"ИТОГ")))
NUM["ParMax"] = first(r"работавших подов \S+: (\d+)", "\n".join(block(p, "concurrency.py")))

u = "06_cpu.log"
cpu_times = block(u, "times hw5")
NUM["WaitSec"] = next(ln.split()[5] for ln in cpu_times if ln.startswith("pairs-wait"))
verb("cpu", block(u, "Non-terminated Pods", keep=r"Namespace  |bg-cpu|kindnet|Resource  |^\s+cpu  "),
     block(u, "kubectl -n hw5 get pods -o wide", 0), block(u, "describe pod -l run=wait", keep=r"PodScheduled|FailedScheduling"),
     cpu_times, dedupe_watch("logs/06_cpu_watch.log", keep=r"pairs-wait"),
     block(u, "compare.py", keep=r"ИТОГ"))

e = "07_preempt.log"
ev = block(e, "get events --sort-by=.lastTimestamp", keep=r"low-parts|pairs-urgent")
verb("preempt", block(e, "kubectl -n hw5 get pods -o wide", 0), block(e, "kubectl -n hw5 get pods -o wide", 1),
     ["$ kubectl -n hw5 get events --sort-by=.lastTimestamp ...   # события low-parts и pairs-urgent"] +
     [re.sub(r"^\S+\s+", "", ln) for ln in ev[1:] if re.search(r"Preempted|FailedScheduling|Scheduled.*urgent", ln)],
     dedupe_watch("logs/07_preempt_watch.log"), block(e, "succeeded={.status.succeeded}"), block(e, "times hw5"),
     block(e, "podlogs hw5 job-name=low-merge", keep=r"частей"), cmp_lines(block(e, "compare.py", keep=r"ИТОГ")))
def watch_rows(path):
    rows = []
    for ln in (LOGS.parent / path).read_text(encoding="utf-8").splitlines()[1:]:
        t, pod, *rest = ln.split()
        h, mi, sec = t.split(":")
        rows.append((int(h) * 3600 + int(mi) * 60 + float(sec), pod, rest))
    return rows


w = watch_rows("logs/07_preempt_watch.log")
t_urg = next(t for t, pod, _ in w if pod.startswith("pairs-urgent"))
t_run = next(t for t, pod, r in w if pod.startswith("pairs-urgent") and "Running" in r)
victims = {pod for _, pod, r in w if "PreemptionByScheduler" in r}
t_pre = min(t for t, pod, r in w if pod in victims and "PreemptionByScheduler" in r)
t_dead = max(min(t for t, p, r in w if p == pod and "Failed" in r) for pod in victims)
before = {pod for t, pod, _ in w if t < t_urg}
t_new = min(t for t, pod, _ in w if pod.startswith("low-parts") and pod not in before)
NUM["Victims"] = len(victims)
NUM["UrgentStart"] = f"{t_run - t_urg:.1f}".replace(".", ",")
NUM["VictimStop"] = f"{t_dead - t_pre:.2f}".replace(".", ",")
NUM["ReplaceDelay"] = f"{t_new - t_dead:.1f}".replace(".", ",")

q = "08_quota.log"
verb("quota", block(q, "cat k8s/quota/quota.yaml", keep=r"hard|requests|limits|pods"),
     block(q, "pod-no-limits.yaml"), block(q, "pod-too-big.yaml"),
     block(q, "kubectl -n team-a get pods -o wide", 0), block(q, "describe resourcequota", 1),
     block(q, "reason=FailedCreate -o custom-columns", drop=r"^TIME")[:3], block(q, "awk '{s+="),
     block(q, "times team-a"), block(q, "concurrency.py"), block(q, "compare.py", keep=r"ИТОГ"))
NUM["QuotaFails"] = first(r"FailedCreate\): (\d+)", "\n".join(block(q, "awk '{s+=")))
NUM["QuotaMax"] = first(r"работавших подов \S+: (\d+)", "\n".join(block(q, "concurrency.py")))

summ = cmp_lines(block("09_summary.log", "compare.py"))
verb("summary", [summ[0]] + [ln for ln in summ[1:] if "pairs_k2" in ln or re.match(r"Топ|\s*\d+\.|ИТОГ", ln)])

with open(GEN / "numbers.tex", "w", encoding="utf-8") as f:
    for k, v in NUM.items():
        f.write(f"\\newcommand{{\\{k}}}{{{v}}}\n")
print(NUM)

if shutil.which("tectonic"):
    subprocess.run(["tectonic", "-X", "compile", "main.tex"], cwd=Path(__file__).parent, check=True)
    shutil.copy(Path(__file__).with_name("main.pdf"), Path(__file__).with_name("Aprelkov_HW5_report.pdf"))
    print("report/Aprelkov_HW5_report.pdf")
