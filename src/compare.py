import csv
import hashlib
import sys
from pathlib import Path

FILES = ["skills_k1.csv", "pairs_k2.csv", "triples_k3.csv"]


def md5(p):
    return hashlib.md5(p.read_bytes()).hexdigest()


def main():
    ref, *runs = map(Path, sys.argv[1:])
    ok = True
    for run in runs:
        for f in FILES:
            a, b = ref / f, run / f
            same = b.exists() and a.read_bytes() == b.read_bytes()
            ok &= same
            rows = sum(1 for _ in b.open(encoding="utf-8")) - 1 if b.exists() else 0
            print(f"{str(b):42} строк {rows:5}  md5 {md5(b) if b.exists() else '-':32}  "
                  f"{'СОВПАДАЕТ' if same else 'ОТЛИЧАЕТСЯ'} с {a}")
    top = lambda d: list(csv.reader((d / "pairs_k2.csv").open(encoding="utf-8")))[1:11]
    print(f"\nТоп-10 пар: {ref} | {' | '.join(map(str, runs))}")
    for i, row in enumerate(top(ref)):
        others = [top(r)[i] for r in runs]
        mark = "=" if all(o == row for o in others) else "!="
        print(f"{i + 1:2}. {row[0]} + {row[1]}: {row[2]} | " + " | ".join(o[2] for o in others) + f"  {mark}")
    print("ИТОГ:", "все файлы побайтно совпадают с ДЗ-3" if ok else "ЕСТЬ РАСХОЖДЕНИЯ")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
