#!/usr/bin/env bash
set -e
cd "$(dirname "$0")"
infra/stand.sh status | grep -q "запущен, pid" || infra/stand.sh up
for s in 01_cluster 02_image 03_memory 04_s3 05_parallel 06_cpu 07_preempt 08_quota; do
  echo "== $s"
  bash "scripts/$s.sh" > /dev/null
done
bash scripts/09_summary.sh
echo "Готово: logs/, results/"
