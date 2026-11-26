#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/03_memory.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"
HOST_EP=http://host.docker.internal:9000
job() { render k8s/memory/pairs-job.tmpl.yaml "k8s/memory/pairs-$1.yaml" RUN="$1" MEM="$2" BACKOFF="$3" COMPLETIONS="${4:-1}" PRIORITY="" ENDPOINT="$HOST_EP"; }
peak() { grep -hoE 'MEM peak=[0-9.]+' "logs/jobs/$1.log" | grep -oE '[0-9.]+'; }

note "Данные: RustFS ДЗ-2 на хосте, из пода доступен как $HOST_EP"
infra/stand.sh status | grep -q "запущен, pid" || infra/stand.sh up >/dev/null
run "s3host s3 ls s3://hh-lake/raw/hh/; s3host s3 ls s3://hh-lake/ref/"
quiet kubectl -n hw5 delete job -l app=pairs --wait
run "cat k8s/memory/pairs-job.tmpl.yaml"

note "1. Предел памяти 64Mi: остановка по памяти"
job oom 64Mi 1
run "grep -A7 'resources:' k8s/memory/pairs-oom.yaml"
run "kubectl apply -f k8s/memory/pairs-oom.yaml"
run "kubectl -n hw5 wait --for=condition=failed job/pairs-oom --timeout=180s"
run "kubectl -n hw5 get pods -l run=oom -o wide"
run "kubectl -n hw5 get pods -l run=oom -o custom-columns='POD:.metadata.name,REASON:.status.containerStatuses[0].state.terminated.reason,EXIT:.status.containerStatuses[0].state.terminated.exitCode,LIMIT:.spec.containers[0].resources.limits.memory'"
run "kubectl -n hw5 describe pod -l run=oom | grep -E '^Name:|^    State:|^      Reason:|^      Exit Code:|^    Limits:|^      memory:' "
run "podlogs hw5 run=oom pairs-oom"
run "docker exec hw5-worker2 dmesg | python3 src/dmesg_oom.py \$(kubectl -n hw5 get pods -l run=oom -o jsonpath='{.items[*].metadata.uid}')"
run "kubectl -n hw5 describe job pairs-oom | sed -n '/^Pods Statuses/p; /^Events:/,\$p'"
run "kubectl -n hw5 get job pairs-oom -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.reason}: {.message}{\"\\n\"}{end}'"

note "2. Замер пика: предел 1Gi, 5 запусков подряд (completions=5)"
job measure 1Gi 0 5
run "kubectl apply -f k8s/memory/pairs-measure.yaml"
run "kubectl -n hw5 wait --for=condition=complete job/pairs-measure --timeout=300s"
run "kubectl -n hw5 get job pairs-measure; kubectl -n hw5 get pods -l run=measure -o wide"
podlogs hw5 run=measure pairs-measure > /dev/null
run "grep -E '^### |^\[mem|^MEM|^время' logs/jobs/pairs-measure.log"
PEAK=$(peak pairs-measure | sort -n | tail -1)
LIMIT=$(python3 -c "import math; print(math.ceil($PEAK * 1.25 / 16) * 16)")
note "Подбор предела: пик $PEAK MiB -> предел = ceil(пик * 1.25 / 16 MiB) * 16 MiB = ${LIMIT}Mi"
run "peak pairs-measure | python3 -c 'import sys,statistics as s; v=[float(x) for x in sys.stdin]; print(f\"memory.peak по 5 запускам, MiB: {v}; max {max(v)}, среднее {s.mean(v):.1f}, ст.откл. {s.stdev(v):.1f}\")'"
run "echo \"пик $PEAK MiB, запас 25% -> $(python3 -c "print(round($PEAK*1.25,1))") MiB, округление вверх до 16 MiB -> ${LIMIT}Mi (requests.memory = limits.memory)\""

note "3. Задание с подобранным пределом ${LIMIT}Mi"
job tuned "${LIMIT}Mi" 0
run "grep -A7 'resources:' k8s/memory/pairs-tuned.yaml"
run "kubectl apply -f k8s/memory/pairs-tuned.yaml"
run "kubectl -n hw5 wait --for=condition=complete job/pairs-tuned --timeout=180s"
run "kubectl -n hw5 get job pairs-tuned; kubectl -n hw5 get pods -l run=tuned -o wide"
run "podlogs hw5 run=tuned pairs-tuned"
run "fetch s3host results/k8s/tuned tuned"
run "python3 src/compare.py ../hw3/results/mapreduce results/tuned"

note "4. Граница: пределы между 64Mi и подобранным"
for m in 80 96 112 128; do
  job "sweep-$m" "${m}Mi" 0
  quiet kubectl apply -f "k8s/memory/pairs-sweep-$m.yaml"
  wait_done hw5 "pairs-sweep-$m" 120
  podlogs hw5 "run=sweep-$m" "pairs-sweep-$m" > /dev/null
done
run "for r in oom sweep-80 sweep-96 sweep-112 sweep-128 tuned measure; do kubectl -n hw5 get pods -l run=\$r --no-headers -o custom-columns='POD:.metadata.name,LIMIT:.spec.containers[0].resources.limits.memory,RESULT:.status.containerStatuses[0].state.terminated.reason,EXIT:.status.containerStatuses[0].state.terminated.exitCode' | head -1; done"
run "grep -H '^MEM' logs/jobs/pairs-sweep-*.log logs/jobs/pairs-tuned.log"
