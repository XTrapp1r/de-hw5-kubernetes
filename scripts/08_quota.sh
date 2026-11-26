#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/08_quota.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"
pf_start
quiet kubectl -n team-a delete job --all --wait
quiet kubectl -n team-a delete pod --all --wait
quiet s3k8s s3 rm s3://hh-lake/results/k8s/quota --recursive

note "Квота пространства имён team-a"
run "cat k8s/quota/quota.yaml"
run "kubectl apply -f k8s/quota/quota.yaml"
run "kubectl -n team-a describe resourcequota team-a-quota"

note "Под без requests/limits"
run "kubectl apply -f k8s/quota/pod-no-limits.yaml"
note "Под с requests cpu=3 при квоте 2"
run "kubectl apply -f k8s/quota/pod-too-big.yaml"

note "Indexed Job quota-parts: 8 частей, parallelism 4, по 1 CPU, но квота requests.cpu=2"
run "grep -E 'completions|parallelism|cpu:|memory:' k8s/quota/parts.yaml"
watch_start team-a logs/08_quota_watch.log
run "kubectl apply -f k8s/quota/parts.yaml"
sleep 4
run "kubectl -n team-a get pods -o wide"
run "kubectl -n team-a describe resourcequota team-a-quota"
run "kubectl -n team-a describe job quota-parts | sed -n '/^Parallelism/,/^Pod Template/p; /^Events:/,\$p'"
run "kubectl -n team-a wait --for=condition=complete job/quota-parts --timeout=300s"
watch_stop team-a
run "python3 src/concurrency.py logs/08_quota_watch.log quota-parts"
run "kubectl -n team-a get events --field-selector reason=FailedCreate -o custom-columns='TIME:.lastTimestamp,COUNT:.count,MESSAGE:.message' | head -4"
run "kubectl -n team-a get events --field-selector reason=FailedCreate -o jsonpath='{range .items[*]}{.count}{\"\\n\"}{end}' | awk '{s+=\$1} END {print \"отказов создания пода (FailedCreate):\", s}'"
run "times team-a app=quota-parts"
run "podlogs team-a app=quota-parts quota-parts"

note "Слияние частей в team-a"
render k8s/parallel/merge.tmpl.yaml k8s/quota/quota-merge.yaml NAME=quota-merge NS=team-a PARTS=8 PREFIX=results/k8s/quota
run "kubectl apply -f k8s/quota/quota-merge.yaml"
run "kubectl -n team-a wait --for=condition=complete job/quota-merge --timeout=180s"
run "podlogs team-a job-name=quota-merge quota-merge"
run "kubectl -n team-a describe resourcequota team-a-quota"
run "fetch s3k8s results/k8s/quota quota"
run "python3 src/compare.py ../hw3/results/mapreduce results/quota"
