#!/bin/bash
# start-from-builder.sh - 從 builder 開始的最簡化流程

set -e

echo "================================================================"
echo "  >>> From Builder - Simplified Workflow"
echo "================================================================"
echo ""

# 設置環境變數
export IPFS_API="http://localhost:5001"
export REGISTRY_FILE="./configs/registry.json"
IMAGE_NAME="myapp:v1.0"

# 檢測集群類型
if kubectl config current-context | grep -q "kind"; then
    CLUSTER_TYPE="kind"
    CLUSTER_NAME=$(kubectl config current-context | sed 's/kind-//')
elif kubectl config current-context | grep -q "minikube"; then
    CLUSTER_TYPE="minikube"
else
    CLUSTER_TYPE="unknown"
fi

echo "[INFO] 配置信息:"
echo "   IPFS API: $IPFS_API"
echo "   Registry: $REGISTRY_FILE"
echo "   Image: $IMAGE_NAME"
echo "   集群類型: $CLUSTER_TYPE"
echo ""

# 步驟 1: 構建並上傳
echo "═══════════════════════════════════════════════════════════════"
echo "步驟 1/4: 構建並上傳 Image 到 IPFS"
echo "═══════════════════════════════════════════════════════════════"
./src/builder.sh "$IMAGE_NAME" ./Dockerfile
echo ""

# 步驟 2: 拉取到本地
echo "═══════════════════════════════════════════════════════════════"
echo "步驟 2/4: 從 IPFS 拉取到本地 Docker"
echo "═══════════════════════════════════════════════════════════════"
./src/puller.sh "$IMAGE_NAME"
echo ""

# 步驟 3: 載入到集群
echo "═══════════════════════════════════════════════════════════════"
echo "步驟 3/4: 載入到 Kubernetes 集群"
echo "═══════════════════════════════════════════════════════════════"
case $CLUSTER_TYPE in
    kind)
        echo "使用 kind 載入..."
        kind load docker-image "$IMAGE_NAME" --name "$CLUSTER_NAME"
        ;;
    minikube)
        echo "使用 minikube 載入..."
        minikube image load "$IMAGE_NAME"
        ;;
    *)
        echo "[WARN]  未知集群類型，請手動載入 image"
        echo "   kind: kind load docker-image $IMAGE_NAME"
        echo "   minikube: minikube image load $IMAGE_NAME"
        ;;
esac
echo ""

# 步驟 4: 更新 registry 並部署
echo "═══════════════════════════════════════════════════════════════"
echo "步驟 4/4: 更新並部署"
echo "═══════════════════════════════════════════════════════════════"

# 更新 Controller registry（如果存在）
if kubectl get deployment ipfs-controller -n ipfs-system &> /dev/null; then
    echo "Updating Controller registry..."
    kubectl create configmap ipfs-registry \
        --from-file=registry.json="$REGISTRY_FILE" \
        -n ipfs-system \
        --dry-run=client -o yaml | kubectl apply -f -
    kubectl rollout restart deployment/ipfs-controller -n ipfs-system
    echo "[OK] Controller updated"
fi

# 更新 myapp-deployment.yaml 中的 image
if [ -f "myapp-deployment.yaml" ]; then
    # 使用臨時文件更新 image
    sed "s|image:.*|image: $IMAGE_NAME|g" myapp-deployment.yaml > /tmp/myapp-deployment-updated.yaml
    
    echo "Deploying application..."
    kubectl delete pod myapp-test --ignore-not-found=true
    sleep 2
    kubectl apply -f /tmp/myapp-deployment-updated.yaml
    echo ""
    echo "[OK] Application deployed"
else
    echo "[WARN] myapp-deployment.yaml not found, skipping deployment"
fi

echo ""
echo "═══════════════════════════════════════════════════════════════"
echo "[OK] Complete!"
echo "═══════════════════════════════════════════════════════════════"
echo ""
echo "監控 Pod:"
echo "  kubectl get pods -w"
echo ""
echo "查看狀態:"
echo "  kubectl describe pod myapp-test"
echo ""
echo "查看日誌:"
echo "  kubectl logs myapp-test"
echo ""
echo "查看 registry:"
echo "  cat $REGISTRY_FILE | jq '.images'"
echo ""
