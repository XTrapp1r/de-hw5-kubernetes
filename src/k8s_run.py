import csv
import os
import signal
import subprocess
import sys
import time
from pathlib import Path

CG = Path("/sys/fs/cgroup")
MIB = 1024 * 1024


def cg(name):
    return (CG / name).read_text().strip()


def mem():
    st = dict(line.split() for line in cg("memory.stat").splitlines())
    return int(cg("memory.current")), int(st["anon"]), int(st["file"])


def mib(x):
    return f"{x / MIB:.1f} MiB"


def arg(name, default):
    a = sys.argv[1:]
    return a[a.index(name) + 1] if name in a else default


def main():
    env = os.environ.get
    lim = cg("memory.max")
    print(f"pod {env('POD_NAME', '?')} узел {env('NODE_NAME', '?')}: requests cpu={env('CPU_REQ', '?')}m "
          f"memory={env('MEM_REQ', '?')}Mi, limits cpu={env('CPU_LIM', '?')}m memory={env('MEM_LIM', '?')}Mi; "
          f"cgroup memory.max={lim if lim == 'max' else mib(int(lim))}, memory.oom.group={cg('memory.oom.group')}, "
          f"cpu.max={cg('cpu.max')}")
    t0 = time.perf_counter()
    p = subprocess.Popen([sys.executable, "src/mr_skills.py", *sys.argv[1:]])

    def stop(sig, _):
        print(f"получен сигнал {signal.Signals(sig).name}, останавливаю расчёт", flush=True)
        p.kill()
        sys.exit(128 + sig)

    signal.signal(signal.SIGTERM, stop)
    top = [0, 0, 0]
    last = -1.0
    while p.poll() is None:
        cur = mem()
        top = [max(a, b) for a, b in zip(top, cur)]
        dt = time.perf_counter() - t0
        if dt - last >= 0.1:
            print(f"[mem {dt:5.1f}s] current={mib(cur[0])} anon={mib(cur[1])} file={mib(cur[2])}")
            last = dt
        time.sleep(0.02)
    ev = dict(line.split() for line in cg("memory.events").splitlines())
    print(f"MEM peak={mib(int(cg('memory.peak')))} (memory.peak), max sampled current={mib(top[0])}, "
          f"anon={mib(top[1])}, file={mib(top[2])}; events oom={ev['oom']} oom_kill={ev['oom_kill']} "
          f"max={ev['max']} high={ev['high']}; exit {p.returncode}, {time.perf_counter() - t0:.2f} s")
    pairs = Path(arg("--out", "results/mapreduce")) / "pairs_k2.csv"
    if p.returncode == 0 and pairs.exists():
        rows = list(csv.reader(pairs.open(encoding="utf-8")))[1:11]
        print("TOP-10 пар:")
        for i, (a, b, n) in enumerate(rows, 1):
            print(f"TOP {i:2d}. {a} + {b}: {n}")
    sys.exit(p.returncode)


if __name__ == "__main__":
    main()
