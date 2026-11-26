ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
source "$ROOT/infra/env.sh"
LOGFILE="${LOGFILE:-/dev/null}"
mkdir -p "$ROOT/work" "$ROOT/logs/jobs" "$ROOT/results"
kubectl config use-context kind-hw5 >/dev/null 2>&1 || true

run() {
  printf '\n$ %s\n' "$*" | tee -a "$LOGFILE"
  ( eval "$*" ) 2>&1 | tee -a "$LOGFILE"
  local rc=${PIPESTATUS[0]}
  [ "$rc" -ne 0 ] && printf '[exit code %s]\n' "$rc" | tee -a "$LOGFILE"
  return 0
}
note() { printf '\n# ===== %s =====\n' "$*" | tee -a "$LOGFILE"; }
quiet() { "$@" >/dev/null 2>&1 || true; }

render() { local t=$1 o=$2; shift 2; env "$@" envsubst < "$t" > "$o"; }
mem_limit() { awk '/memory:/ {print $2; exit}' "$ROOT/k8s/memory/pairs-tuned.yaml"; }

stamp() { perl -MPOSIX=strftime -MTime::HiRes=time -ne '$|=1; $t=time; printf "%s.%03d %s", strftime("%H:%M:%S", localtime $t), ($t-int $t)*1000, $_'; }
COLS='POD:.metadata.name,PRIO:.spec.priority,NODE:.spec.nodeName,NOMINATED:.status.nominatedNodeName,PHASE:.status.phase,REASON:.status.containerStatuses[0].state.terminated.reason,DISRUPTION:.status.conditions[?(@.type=="DisruptionTarget")].reason,DELETING:.metadata.deletionTimestamp'
watch_start() { (kubectl -n "$1" get pods -w -o custom-columns="$COLS" | stamp > "$2") & sleep 1; }
watch_stop() { pkill -f "kubectl -n $1 get pods -w" 2>/dev/null; sleep 1; }

pf_start() {
  pf_stop
  (kubectl -n s3 port-forward svc/rustfs 9500:9000 >/dev/null 2>&1 &)
  for _ in $(seq 1 30); do curl -sf -o /dev/null localhost:9500/health && return 0; sleep 1; done
  echo "port-forward не поднялся"
}
pf_stop() { pkill -f "port-forward svc/rustfs 9500:9000" 2>/dev/null; sleep 1; }

rfs_admin_k8s() { curl -s --aws-sigv4 "aws:amz:us-east-1:s3" -u "$AWS_ACCESS_KEY_ID:$AWS_SECRET_ACCESS_KEY" "$K8S_S3/rustfs/admin/v3/$1"; }

podlogs() {
  local ns=$1 sel=$2 out="$ROOT/logs/jobs/$3.log"
  : > "$out"
  for p in $(kubectl -n "$ns" get pods -l "$sel" -o name --sort-by=.metadata.creationTimestamp); do
    printf '### %s\n' "${p#pod/}" >> "$out"
    kubectl -n "$ns" logs "$p" >> "$out" 2>&1
  done
  cat "$out"
}

fetch() {
  local via=$1 prefix=$2 dir="$ROOT/results/$3"
  rm -rf "$dir"; mkdir -p "$dir"
  for f in skills_k1 pairs_k2 triples_k3; do $via s3 cp "s3://hh-lake/$prefix/$f.csv" "$dir/" --only-show-errors; done
  ls -l "$dir"
}

times() { kubectl -n "$1" get pods ${2:+-l "$2"} -o json | python3 src/podtimes.py; }

wait_done() {
  for _ in $(seq 1 "${3:-180}"); do
    case "$(kubectl -n "$1" get job "$2" -o jsonpath='{.status.conditions[?(@.status=="True")].type}' 2>/dev/null)" in
      *Complete*|*Failed*) return 0 ;;
    esac
    sleep 1
  done
  return 1
}

wait_pods() {
  for _ in $(seq 1 90); do
    [ "$(kubectl -n "$1" get pods -l "$2" --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)" -ge "$3" ] && return 0
    sleep 1
  done
  return 1
}

rfs_wait() {
  for _ in $(seq 1 60); do
    rfs_admin_k8s info | python3 -c 'import sys, json; sys.exit(json.load(sys.stdin)["info"]["backend"]["onlineDisks"] != 4)' 2>/dev/null && return 0
    sleep 2
  done
  return 1
}
