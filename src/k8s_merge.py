import json
import os
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from mrlib import s3_client
from mr_skills import BUCKET, OUT_FILES, write_results


def main():
    env = os.environ.get
    n = int(env("PARTS"))
    src = env("PARTS_PREFIX", "results/k8s/parallel/parts")
    out = env("OUT", "results/k8s/parallel")
    s3 = s3_client()
    acc, vac, nodes = Counter(), 0, Counter()
    for i in range(n):
        meta = json.loads(s3.get_object(Bucket=BUCKET, Key=f"{src}/part-{i:03d}.json")["Body"].read())
        body = s3.get_object(Bucket=BUCKET, Key=f"{src}/part-{i:03d}.tsv")["Body"].read().decode("utf-8")
        for line in body.splitlines():
            k, v = line.rsplit("\t", 1)
            acc[k] += int(v)
        vac += meta["variant_vacancies"]
        nodes[meta["node"]] += 1
        print(f"часть {i}: [{meta['start']}, {meta['end']}) вакансий {meta['variant_vacancies']}, "
              f"ключей {meta['keys']}, {meta['pod']} на {meta['node']}, {meta['seconds']} с")
    rows_by_k = {}
    for key, v in acc.items():
        k, *names = key.split("|")
        rows_by_k.setdefault(int(k), []).append((*names, v))
    texts = write_results(rows_by_k, 3)
    for k, text in texts.items():
        s3.put_object(Bucket=BUCKET, Key=f"{out}/{OUT_FILES[k]}", Body=text.encode(), ContentType="text/csv")
    print(f"частей {n}, по узлам {dict(nodes)}; вакансий C/C++ {vac}; разных навыков {len(rows_by_k[1])}, "
          f"пар {len(rows_by_k[2])}, троек {len(rows_by_k[3])} -> s3://{BUCKET}/{out}/")
    print("TOP-10 пар:")
    for i, line in enumerate(texts[2].splitlines()[1:11], 1):
        a, b, c = line.split(",")
        print(f"TOP {i:2d}. {a} + {b}: {c}")


if __name__ == "__main__":
    main()
