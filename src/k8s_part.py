import json
import os
import signal
import socket
import sys
import time
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mrlib import iter_split_lines, s3_client
from mr_skills import BUCKET, DATA_KEY, SKILLS_KEY, SkillsJob


def count_part(s3, job, start, end, size):
    stats, counters, acc = Counter(), Counter(), Counter()
    for line in iter_split_lines(s3, BUCKET, DATA_KEY, start, end, size, stream=True, stats=stats):
        for k, v in job.map(line, counters):
            acc[k] += v
    return acc, counters, stats


def stop(sig, _):
    print(f"часть {os.environ.get('JOB_COMPLETION_INDEX')}: получен сигнал {signal.Signals(sig).name}, выхожу", flush=True)
    sys.exit(128 + sig)


def main():
    signal.signal(signal.SIGTERM, stop)
    env = os.environ.get
    i, n = int(env("JOB_COMPLETION_INDEX")), int(env("PARTS"))
    prefix = env("OUT", "results/k8s/parallel/parts")
    hold = float(env("HOLD_SECONDS", "0"))
    t0 = time.perf_counter()
    s3 = s3_client()
    size = s3.head_object(Bucket=BUCKET, Key=DATA_KEY)["ContentLength"]
    text = s3.get_object(Bucket=BUCKET, Key=SKILLS_KEY)["Body"].read().decode("utf-8")
    skills = [tuple(line.split(";", 1)) for line in text.splitlines()[1:] if line]
    job = SkillsJob({"skills": skills, "kmax": 3, "lazy_parse": True})
    start, end = i * size // n, (i + 1) * size // n
    host = f"{env('POD_NAME', socket.gethostname())} узел {env('NODE_NAME', '?')}"
    print(f"часть {i}/{n}: байты [{start}, {end}) из {size}, {host}, приоритет {env('PRIORITY', '-')}")
    acc, counters, stats = count_part(s3, job, start, end, size)
    rounds = 1
    while time.perf_counter() - t0 < hold:
        again = count_part(s3, job, start, end, size)[0]
        assert again == acc
        rounds += 1
        if rounds % 5 == 0:
            print(f"  часть {i}: повтор {rounds}, {time.perf_counter() - t0:.1f} с")
    body = "".join(f"{k}\t{v}\n" for k, v in sorted(acc.items())).encode()
    s3.put_object(Bucket=BUCKET, Key=f"{prefix}/part-{i:03d}.tsv", Body=body)
    meta = {"index": i, "parts": n, "start": start, "end": end, "bytes_read": stats["bytes_read"],
            "get_requests": stats["get_requests"], "records": counters["records"],
            "variant_vacancies": counters["variant_vacancies"], "keys": len(acc), "rounds": rounds,
            "pod": env("POD_NAME"), "node": env("NODE_NAME"), "seconds": round(time.perf_counter() - t0, 3),
            "mem_peak_mib": round(int(Path("/sys/fs/cgroup/memory.peak").read_text()) / 2**20, 1)}
    s3.put_object(Bucket=BUCKET, Key=f"{prefix}/part-{i:03d}.json", Body=json.dumps(meta).encode())
    print(f"часть {i}: строк {meta['records']}, вакансий C/C++ {meta['variant_vacancies']}, ключей {meta['keys']}, "
          f"прочитано {meta['bytes_read']} байт за {meta['get_requests']} GET, проходов {rounds}, "
          f"{meta['seconds']} с, пик памяти {meta['mem_peak_mib']} MiB -> s3://{BUCKET}/{prefix}/part-{i:03d}.tsv")


if __name__ == "__main__":
    main()
