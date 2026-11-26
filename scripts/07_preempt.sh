#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/07_preempt.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"
CL_EP=http://rustfs.s3.svc.cluster.local:9000
pf_start
quiet kubectl -n hw5 delete job --all --wait
quiet s3k8s s3 rm s3://hh-lake/results/k8s/low-parts --recursive
render k8s/sched/parts.tmpl.yaml k8s/sched/low-parts.yaml NAME=low-parts NS=hw5 PARTS=3 PARALLELISM=3 HOLD=45 PRIORITY=batch-low
render k8s/memory/pairs-job.tmpl.yaml k8s/sched/pairs-urgent.yaml RUN=urgent MEM="$(mem_limit)" BACKOFF=0 COMPLETIONS=1 PRIORITY=batch-high ENDPOINT=$CL_EP

note "Классы приоритета"
run "cat k8s/sched/priorityclasses.yaml"
run "kubectl apply -f k8s/sched/priorityclasses.yaml"
run "kubectl get priorityclass"
watch_start hw5 logs/07_preempt_watch.log

note "Низкий приоритет: low-parts, 3 части по 1 CPU, podFailurePolicy Ignore для DisruptionTarget"
run "sed -n '/^spec:/,/^  template:/p' k8s/sched/low-parts.yaml; grep -E 'priorityClassName|cpu:' k8s/sched/low-parts.yaml"
run "kubectl apply -f k8s/sched/low-parts.yaml"
run "wait_pods hw5 app=low-parts 3"
run "kubectl -n hw5 get pods -o wide"

note "Высокий приоритет: pairs-urgent, requests cpu=2 -> вытеснение"
run "grep -E 'priorityClassName' k8s/sched/pairs-urgent.yaml; grep -A7 'resources:' k8s/sched/pairs-urgent.yaml"
run "kubectl apply -f k8s/sched/pairs-urgent.yaml"
sleep 4
run "kubectl -n hw5 get pods -o wide"
run "kubectl -n hw5 wait --for=condition=complete job/pairs-urgent --timeout=180s"
run "kubectl -n hw5 get pods -o wide"
run "kubectl -n hw5 get events --sort-by=.lastTimestamp -o custom-columns='TIME:.lastTimestamp,REASON:.reason,OBJECT:.involvedObject.name,MESSAGE:.message' | grep -E 'REASON|Preempt|FailedScheduling|Killing|SuccessfulCreate|Scheduled'"
run "kubectl -n hw5 wait --for=condition=complete job/low-parts --timeout=300s"
watch_stop hw5
run "python3 src/concurrency.py logs/07_preempt_watch.log "
run "kubectl -n hw5 get job low-parts -o jsonpath='succeeded={.status.succeeded} failed={.status.failed} completedIndexes={.status.completedIndexes}{\"\\n\"}'"
run "times hw5"
run "cat logs/07_preempt_watch.log"
run "podlogs hw5 run=urgent pairs-urgent"
run "podlogs hw5 app=low-parts low-parts"
run "fetch s3k8s results/k8s/urgent urgent"

note "Итог вытесненной задачи: слияние частей low-parts"
render k8s/parallel/merge.tmpl.yaml k8s/sched/low-merge.yaml NAME=low-merge NS=hw5 PARTS=3 PREFIX=results/k8s/low-parts
run "kubectl apply -f k8s/sched/low-merge.yaml"
run "kubectl -n hw5 wait --for=condition=complete job/low-merge --timeout=180s"
run "podlogs hw5 job-name=low-merge low-merge"
run "fetch s3k8s results/k8s/low-parts low-parts"
run "python3 src/compare.py ../hw3/results/mapreduce results/urgent results/low-parts"
