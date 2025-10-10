#!/bin/bash
# fix-image-pull.sh - 修復 ImagePullBackOff 問題

set -e

echo "Fixing ImagePullBackOff issue"
echo "================================"
echo ""

# 檢測集群類型
if kubectl config current-context | grep -q "kind"; then
    CLUSTER_TYPE="kind"
    CLUSTER_NAME="ipfs-cluster"
elif kubectl config current-context | grep -q "minikube"; then
    CLUSTER_TYPE="minikube"
else
    CLUSTER_TYPE="unknown"
fi

echo "Detected cluster type: $CLUSTER_TYPE"
echo ""

# 步驟 1: 從 IPFS 拉取 image 到本地
echo "Step 1/3: Pulling image from IPFS..."
export REGISTRY_FILE="./configs/registry.json"
export IPFS_API="http://localhost:5001"

if [ ! -f "./src/puller.sh" ]; then
    echo "[ERROR] puller.sh not found"
    exit 1
fi

./src/puller.sh myapp:v1.0

# 驗證 image
if ! docker images | grep -q "myapp.*v1.0"; then
    echo "[ERROR] Image pull failed"
    exit 1
fi

echo "[OK] Image pulled to local Docker"
echo ""

# 步驟 2: 載入到 Kubernetes 集群
echo "Step 2/3: Loading image to Kubernetes cluster..."

case $CLUSTER_TYPE in
    kind)
        echo "Using kind to load image..."
        kind load docker-image myapp:v1.0 --name $CLUSTER_NAME
        ;;
    minikube)
        echo "Using minikube to load image..."
        minikube image load myapp:v1.0
        ;;
    *)
        echo "[WARN] Unknown cluster type, skipping load step"
        echo "   For kind: kind load docker-image myapp:v1.0"
        echo "   For minikube: minikube image load myapp:v1.0"
        ;;
esac

echo "[OK] Image loaded to cluster"
echo ""

# 步驟 3: 重新部署 Pod
echo "Step 3/3: Redeploying application..."

# 刪除舊 Pod
kubectl delete pod myapp-test --ignore-not-found=true

# 等待刪除完成
echo "Waiting for pod deletion..."
sleep 3

# 重新部署
kubectl apply -f myapp-deployment.yaml

echo ""
echo "[OK] Fix complete!"
echo ""
echo "Monitoring pod status:"
echo "  kubectl get pods -w"
echo ""
echo "View detailed status:"
echo "  kubectl describe pod myapp-test"
echo ""

# 等待 Pod 就緒
echo "Waiting for pod to be ready..."
if kubectl wait --for=condition=ready pod/myapp-test --timeout=60s 2>/dev/null; then
    echo ""
    echo "[OK] Application started successfully!"
    echo ""
    kubectl get pod myapp-test
    echo ""
    echo "View logs:"
    echo "  kubectl logs myapp-test"
else
    echo ""
    echo "[WARN] Pod startup needs more time or encountered issues"
    echo ""
    echo "Check status:"
    kubectl get pod myapp-test
    echo ""
    echo "View detailed information:"
    echo "  kubectl describe pod myapp-test"
    echo "  kubectl logs myapp-test"
fi
