#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/09_summary.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"

note "Все прогоны против результатов ДЗ-3"
run "python3 src/compare.py ../hw3/results/mapreduce results/tuned results/parallel results/wait results/urgent results/low-parts results/quota"
run "kubectl get nodes; kubectl -n s3 get pods -o wide"
run "kubectl get jobs -A"
