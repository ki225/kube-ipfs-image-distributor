#!/usr/bin/env bash

set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-image-p2p}"
NAMESPACE="${NAMESPACE:-image-p2p}"
CONTEXT_NAME="kind-${CLUSTER_NAME}"
IMAGES=(
  "myrepo/image-builder:latest"
  "myrepo/image-controller:latest"
  "myrepo/image-puller:latest"
)

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "[ERROR] Missing required command: $1" >&2
    exit 1
  fi
}

wait_for_rollout() {
  local resource="$1"
  kubectl rollout status "$resource" -n "$NAMESPACE" --timeout=180s
}

require_cmd docker
require_cmd kind
require_cmd kubectl

echo "[INFO] Building images..."
./docker/build-images.sh

if kind get clusters 2>/dev/null | grep -Fxq "$CLUSTER_NAME"; then
  echo "[INFO] Reusing kind cluster: $CLUSTER_NAME"
else
  echo "[INFO] Creating kind cluster: $CLUSTER_NAME"
  kind create cluster --name "$CLUSTER_NAME"
fi

echo "[INFO] Switching kubectl context to $CONTEXT_NAME"
kubectl config use-context "$CONTEXT_NAME" >/dev/null

echo "[INFO] Loading images into kind..."
for image in "${IMAGES[@]}"; do
  kind load docker-image "$image" --name "$CLUSTER_NAME"
done

echo "[INFO] Applying Kubernetes manifest..."
kubectl apply -f deploy/k8s.yaml

echo "[INFO] Waiting for workloads..."
wait_for_rollout deployment/postgres
wait_for_rollout deployment/image-builder
wait_for_rollout deployment/image-controller
wait_for_rollout daemonset/image-puller
wait_for_rollout daemonset/ipfs

echo "[INFO] Pods:"
kubectl get pods -n "$NAMESPACE"

echo "[INFO] Services:"
kubectl get svc -n "$NAMESPACE"

cat <<EOF

[OK] System is ready.

Next:
  kubectl port-forward -n ${NAMESPACE} svc/image-builder 18080:8080
  curl http://localhost:18080/api/v1/health | jq
EOF
