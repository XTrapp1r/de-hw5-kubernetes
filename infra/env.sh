export AWS_ACCESS_KEY_ID="hwadmin"
export AWS_SECRET_ACCESS_KEY="hwadmin-secret-2026"
export AWS_DEFAULT_REGION="us-east-1"
export AWS_CONFIG_FILE=/dev/null
export AWS_SHARED_CREDENTIALS_FILE=/dev/null
export AWS_PAGER=""
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
HOST_S3=http://localhost:9000
K8S_S3=http://localhost:9500
s3host() { aws --endpoint-url "$HOST_S3" "$@"; }
s3k8s() { aws --endpoint-url "$K8S_S3" "$@"; }
