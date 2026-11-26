#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/05_parallel.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"
pf_start
quiet kubectl -n hw5 delete job pairs-parts pairs-merge --wait
quiet s3k8s s3 rm s3://hh-lake/results/k8s/parallel --recursive

note "Indexed Job: файл делится на 8 частей по байтам, 4 части считаются одновременно"
run "cat k8s/parallel/pairs-parts.yaml"
watch_start hw5 logs/05_parallel_watch.log
run "kubectl apply -f k8s/parallel/pairs-parts.yaml"
run "kubectl -n hw5 wait --for=condition=complete job/pairs-parts --timeout=300s"
watch_stop hw5
run "python3 src/concurrency.py logs/05_parallel_watch.log pairs-parts"
run "kubectl -n hw5 get job pairs-parts -o wide"
run "kubectl -n hw5 get pods -l app=pairs-parts -o custom-columns='POD:.metadata.name,INDEX:.metadata.annotations.batch\.kubernetes\.io/job-completion-index,NODE:.spec.nodeName,STATUS:.status.containerStatuses[0].state.terminated.reason'"
run "times hw5 app=pairs-parts"
run "podlogs hw5 app=pairs-parts pairs-parts"
run "s3k8s s3 ls s3://hh-lake/results/k8s/parallel/parts/"

note "Слияние частей: Job pairs-merge (после завершения pairs-parts)"
render k8s/parallel/merge.tmpl.yaml k8s/parallel/pairs-merge.yaml NAME=pairs-merge NS=hw5 PARTS=8 PREFIX=results/k8s/parallel
run "kubectl apply -f k8s/parallel/pairs-merge.yaml"
run "kubectl -n hw5 wait --for=condition=complete job/pairs-merge --timeout=180s"
run "podlogs hw5 job-name=pairs-merge pairs-merge"
run "fetch s3k8s results/k8s/parallel parallel"
run "python3 src/compare.py ../hw3/results/mapreduce results/parallel"
