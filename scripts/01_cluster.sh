#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/01_cluster.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"

note "Хост и инструменты"
run "sysctl -n machdep.cpu.brand_string; sw_vers -productVersion"
run "docker version --format 'Docker Engine {{.Server.Version}} ({{.Server.Os}}/{{.Server.Arch}})'"
run "docker info --format 'VM Docker Desktop: {{.NCPU}} CPU, {{.MemTotal}} байт памяти, ядро {{.KernelVersion}}, cgroup v{{.CgroupVersion}}'"
run "kind version; kubectl version --client | head -1"

note "Кластер kind: control-plane + 2 воркера"
run "cat k8s/kind.yaml"
[ "${FRESH:-1}" = 1 ] && quiet kind delete cluster --name hw5
kind get clusters 2>/dev/null | grep -qx hw5 || run "kind create cluster --config k8s/kind.yaml --wait 120s"
quiet kubectl wait --for=condition=Ready nodes --all --timeout=180s
quiet kubectl -n kube-system wait --for=condition=Ready pods --all --timeout=180s
run "kubectl cluster-info"
run "kubectl version"
run "kubectl get nodes -o wide"
run "kubectl get nodes -o custom-columns='NODE:.metadata.name,POOL:.metadata.labels.hw5/pool,CPU:.status.capacity.cpu,CPU_ALLOC:.status.allocatable.cpu,MEM:.status.capacity.memory,MEM_ALLOC:.status.allocatable.memory,TAINTS:.spec.taints[*].effect'"
run "docker exec hw5-worker2 cat /var/lib/kubelet/kubeadm-flags.env"
run "kubectl describe node hw5-worker2 | sed -n '/^Allocatable:/,/^  pods:/p; /^Allocated resources:/,/^  memory /p'"
run "kubectl get pods -A -o wide"
run "kubectl get storageclass"

note "Пространства имён, секреты, классы приоритета"
run "kubectl apply -f k8s/base/namespaces.yaml -f k8s/base/s3-creds.yaml -f k8s/sched/priorityclasses.yaml"
run "kubectl get ns hw5 s3 team-a; kubectl get priorityclass"
