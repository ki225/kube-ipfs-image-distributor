#!/bin/bash
# deploy-controller.sh - 部署 IPFS Image Controller

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

CHECK="[OK]"
CROSS="[ERROR]"
WARN="[WARN]"
INFO="[INFO]"
ROCKET=">>>"

print_status() {
    local status=$1
    local message=$2
    case $status in
        "success")
            echo -e "${GREEN}${CHECK} ${message}${NC}"
            ;;
        "error")
            echo -e "${RED}${CROSS} ${message}${NC}"
            ;;
        "warn")
            echo -e "${YELLOW}${WARN} ${message}${NC}"
            ;;
        "info")
            echo -e "${BLUE}${INFO} ${message}${NC}"
            ;;
    esac
}

echo -e "${BLUE}${ROCKET} Deploying IPFS Image Controller${NC}"
echo "=========================================="
echo ""

# 檢查 registry.json 是否存在
REGISTRY_FILE="../../configs/registry.json"
if [ ! -f "$REGISTRY_FILE" ]; then
    print_status "error" "Registry file not found: $REGISTRY_FILE"
    print_status "info" "Please run builder.sh first to create the registry"
    exit 1
fi

print_status "success" "Registry file found"

# 檢查 registry 內容
IMAGE_COUNT=$(jq '.images | length' "$REGISTRY_FILE")
LAYER_COUNT=$(jq '.layers | length' "$REGISTRY_FILE")
print_status "info" "Registry contains $IMAGE_COUNT images and $LAYER_COUNT layers"

if [ "$IMAGE_COUNT" -eq 0 ]; then
    print_status "warn" "No images in registry. Controller will start but won't have any images to manage."
fi

echo ""

# 1. 創建 ConfigMap (使用實際的 registry.json)
print_status "info" "Step 1: Creating registry ConfigMap from file..."
kubectl create configmap ipfs-registry \
    --from-file=registry.json="$REGISTRY_FILE" \
    -n ipfs-system \
    --dry-run=client -o yaml | kubectl apply -f -

print_status "success" "Registry ConfigMap created/updated"
echo ""

# 2. 部署 Controller
print_status "info" "Step 2: Deploying IPFS Controller..."
kubectl apply -f ipfs-controller.yaml

print_status "info" "Waiting for controller to be ready..."
kubectl wait --for=condition=available deployment/ipfs-controller -n ipfs-system --timeout=120s || {
    print_status "warn" "Controller may still be starting. Check logs with:"
    echo "    kubectl logs -n ipfs-system -l app=ipfs-controller -f"
}

print_status "success" "IPFS Controller deployed"
echo ""

# 顯示狀態
echo -e "${BLUE}${INFO} Deployment Status${NC}"
echo "===================="
echo ""

print_status "info" "Controller Pod:"
kubectl get pods -n ipfs-system -l app=ipfs-controller

echo ""
print_status "info" "Controller Logs (last 20 lines):"
kubectl logs -n ipfs-system -l app=ipfs-controller --tail=20 || {
    print_status "warn" "Pod may still be initializing"
}

echo ""
echo -e "${BLUE}${INFO} Useful Commands${NC}"
echo "===================="
echo ""
echo "# Watch controller logs"
echo "kubectl logs -n ipfs-system -l app=ipfs-controller -f"
echo ""
echo "# Check controller status"
echo "kubectl get pods -n ipfs-system -l app=ipfs-controller"
echo ""
echo "# Restart controller"
echo "kubectl rollout restart deployment/ipfs-controller -n ipfs-system"
echo ""
echo "# Update registry"
echo "kubectl create configmap ipfs-registry --from-file=registry.json=$REGISTRY_FILE -n ipfs-system --dry-run=client -o yaml | kubectl apply -f -"
echo "kubectl rollout restart deployment/ipfs-controller -n ipfs-system"
echo ""

print_status "success" "Controller deployment complete!"
