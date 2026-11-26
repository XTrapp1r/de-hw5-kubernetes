#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/06_cpu.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"
CL_EP=http://rustfs.s3.svc.cluster.local:9000
pf_start
quiet kubectl -n hw5 delete job --all --wait
render k8s/sched/parts.tmpl.yaml k8s/sched/bg-cpu.yaml NAME=bg-cpu NS=hw5 PARTS=3 PARALLELISM=3 HOLD=40 PRIORITY=""
render k8s/memory/pairs-job.tmpl.yaml k8s/sched/pairs-wait.yaml RUN=wait MEM="$(mem_limit)" BACKOFF=0 COMPLETIONS=1 PRIORITY="" ENDPOINT=$CL_EP

note "Узел batch (hw5-worker2): allocatable 4 CPU, из них 100m занято kindnet"
run "kubectl describe node hw5-worker2 | sed -n '/^Allocated resources:/,/^  memory /p'"
watch_start hw5 logs/06_cpu_watch.log

note "Фоновая задача bg-cpu: 3 части по 1 CPU, каждая считается ~40 с"
run "grep -E 'parallelism|completions|HOLD|cpu:|memory:|priorityClassName' -A1 k8s/sched/bg-cpu.yaml | grep -v '^--'"
run "kubectl apply -f k8s/sched/bg-cpu.yaml"
run "wait_pods hw5 app=bg-cpu 3 && kubectl -n hw5 get pods -l app=bg-cpu -o wide"
run "kubectl describe node hw5-worker2 | sed -n '/^Non-terminated Pods:/,/^Events:/p' | grep -vE 'ephemeral|hugepages'"

note "Расчёт пар pairs-wait: requests cpu=2, свободно 0.9 CPU -> Pending"
run "grep -A7 'resources:' k8s/sched/pairs-wait.yaml"
run "kubectl apply -f k8s/sched/pairs-wait.yaml"
sleep 6
run "kubectl -n hw5 get pods -o wide"
run "kubectl -n hw5 describe pod -l run=wait | sed -n '/^Conditions:/,/^Volumes:/p; /^QoS/p; /^Events:/,\$p'"
run "kubectl -n hw5 get events --field-selector reason=FailedScheduling -o custom-columns='TIME:.lastTimestamp,COUNT:.count,POD:.involvedObject.name,MESSAGE:.message'"
run "kubectl -n hw5 wait --for=condition=complete job/bg-cpu --timeout=180s"
run "kubectl -n hw5 wait --for=condition=complete job/pairs-wait --timeout=180s"
watch_stop hw5
run "python3 src/concurrency.py logs/06_cpu_watch.log "
run "kubectl -n hw5 get events --sort-by=.lastTimestamp --field-selector involvedObject.kind=Pod -o custom-columns='TIME:.lastTimestamp,REASON:.reason,POD:.involvedObject.name,MESSAGE:.message' | grep -E 'pairs-wait|REASON'"
run "times hw5"
run "cat logs/06_cpu_watch.log"
run "podlogs hw5 run=wait pairs-wait"
run "fetch s3k8s results/k8s/wait wait"
run "python3 src/compare.py ../hw3/results/mapreduce results/wait"
