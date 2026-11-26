#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/04_s3.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"

note "RustFS в кластере: StatefulSet из 4 подов, у каждого свой PVC (как 4 диска ДЗ-2)"
run "cat k8s/s3/rustfs.yaml"
run "kubectl apply -f k8s/s3/rustfs.yaml"
run "kubectl -n s3 rollout status sts/rustfs --timeout=300s"
run "kubectl -n s3 get sts,pods,svc,pvc -o wide"
run "kubectl get pv -o custom-columns='PV:.metadata.name,CLAIM:.spec.claimRef.name,SIZE:.spec.capacity.storage,NODE:.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0],PATH:.spec.hostPath.path'"
run "kubectl -n s3 logs rustfs-0 | grep -oE '\"message\":\"Disk [^,]* is online\"' | sort -u"
pf_start
rfs_wait
run "rfs_admin_k8s info | python3 src/rfs_info.py"

note "Перенос данных из RustFS ДЗ-2 (хост) в RustFS кластера: Job s3-migrate"
quiet kubectl -n hw5 delete job s3-migrate --wait
run "cat k8s/s3/migrate-job.yaml"
run "kubectl apply -f k8s/s3/migrate-job.yaml"
run "kubectl -n hw5 wait --for=condition=complete job/s3-migrate --timeout=300s"
run "podlogs hw5 job-name=s3-migrate s3-migrate"
run "s3k8s s3 ls s3://hh-lake --recursive --human-readable --summarize"
run "for k in raw/hh/all_vacancies.csv ref/skills.csv; do echo \"\$k host: \$(s3host s3api head-object --bucket hh-lake --key \$k --query '[ContentLength,ETag]' --output text)  k8s: \$(s3k8s s3api head-object --bucket hh-lake --key \$k --query '[ContentLength,ETag]' --output text)\"; done"
run "rfs_admin_k8s info | python3 src/rfs_info.py"

note "Части объекта all_vacancies.csv на томах подов (EC 2+2: 2 части данных + 2 чётности)"
run "docker exec hw5-worker sh -c 'ls -l /var/local-path-provisioner/*/hh-lake/raw/hh/all_vacancies.csv/*/part.1' | awk '{print \$5, \$9}'"
