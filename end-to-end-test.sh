#!/bin/bash
# end-to-end-test.sh - 完整的端到端測試流程

set -e

# 顏色定義
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

print_step() {
    echo -e "\n${BLUE}═══════════════════════════════════════════════════${NC}"
    echo -e "${CYAN}>>> $1${NC}"
    echo -e "${BLUE}═══════════════════════════════════════════════════${NC}\n"
}

print_success() {
    echo -e "${GREEN}[OK] $1${NC}"
}

print_error() {
    echo -e "${RED}[ERROR] $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}[WARN] $1${NC}"
}

print_info() {
    echo -e "${CYAN}[INFO] $1${NC}"
}

# 檢查命令是否存在
check_command() {
    if ! command -v $1 &> /dev/null; then
        print_error "$1 未安裝"
        return 1
    fi
    print_success "$1 已安裝"
    return 0
}

echo -e "${CYAN}"
cat << 'EOF'
================================================================
                                                              
     >>> IPFS Image Distributor - End-to-End Test                  
                                                              
     Complete workflow from build to deployment                                   
                                                              
================================================================
EOF
echo -e "${NC}"

# 顯示用法
if [ "$1" == "-h" ] || [ "$1" == "--help" ]; then
    echo -e "${YELLOW}用法:${NC}"
    echo -e "  $0 [IMAGE_NAME] [DOCKERFILE_PATH]"
    echo ""
    echo -e "${YELLOW}參數:${NC}"
    echo -e "  IMAGE_NAME       - Image 名稱（如: test-nginx:v1.0）"
    echo -e "  DOCKERFILE_PATH  - Dockerfile 路徑（如: ./test-dockerfiles/Dockerfile.nginx）"
    echo ""
    echo -e "${YELLOW}範例:${NC}"
    echo -e "  $0"
    echo -e "  $0 myapp:v2.0"
    echo -e "  $0 test-nginx:v1.0 ./test-dockerfiles/Dockerfile.nginx"
    echo -e "  $0 test-python:v1.0 ./test-dockerfiles/Dockerfile.python"
    echo ""
    exit 0
fi

echo ""

# ============================================================================
# 步驟 0: 環境檢查
# ============================================================================
print_step "步驟 0: 環境檢查"

MISSING_DEPS=0
check_command "docker" || MISSING_DEPS=1
check_command "kubectl" || MISSING_DEPS=1
check_command "ipfs" || MISSING_DEPS=1
check_command "jq" || MISSING_DEPS=1
check_command "kind" || print_warning "kind 未安裝（如果使用 kind 集群則需要）"

if [ $MISSING_DEPS -eq 1 ]; then
    print_error "缺少必要的依賴，請安裝後再執行"
    exit 1
fi

# 檢查 IPFS daemon
if ! pgrep -x ipfs > /dev/null; then
    print_warning "IPFS daemon 未運行"
    read -p "是否啟動 IPFS daemon? (y/n) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        print_info "啟動 IPFS daemon..."
        ipfs daemon > /tmp/ipfs-daemon.log 2>&1 &
        sleep 5
        if pgrep -x ipfs > /dev/null; then
            print_success "IPFS daemon 已啟動"
        else
            print_error "IPFS daemon 啟動失敗"
            exit 1
        fi
    else
        print_error "需要 IPFS daemon 運行"
        exit 1
    fi
else
    print_success "IPFS daemon 正在運行"
fi

# 檢查 Kubernetes 連接
if ! kubectl cluster-info &> /dev/null; then
    print_error "無法連接到 Kubernetes 集群"
    exit 1
fi
print_success "Kubernetes 集群連接正常"

# 檢測集群類型
CLUSTER_TYPE="unknown"
CLUSTER_NAME=""
if kubectl config current-context | grep -q "kind"; then
    CLUSTER_TYPE="kind"
    CLUSTER_NAME=$(kubectl config current-context | sed 's/kind-//')
    print_info "檢測到 kind 集群: $CLUSTER_NAME"
elif kubectl config current-context | grep -q "minikube"; then
    CLUSTER_TYPE="minikube"
    print_info "檢測到 minikube 集群"
else
    print_info "檢測到其他類型集群"
fi

# ============================================================================
# 步驟 1: 設置環境變數
# ============================================================================
print_step "步驟 1: 設置環境變數"

export IPFS_API="http://localhost:5001"
export REGISTRY_FILE="./configs/registry.json"

# 檢查命令行參數
if [ -n "$1" ]; then
    export IMAGE_NAME="$1"
    print_info "使用指定的 image 名稱: $IMAGE_NAME"
else
    export IMAGE_NAME="myapp:test-$(date +%s)"
    print_info "使用自動生成的 image 名稱: $IMAGE_NAME"
fi

if [ -n "$2" ]; then
    export DOCKERFILE_PATH="$2"
    print_info "使用指定的 Dockerfile: $DOCKERFILE_PATH"
    
    # 驗證 Dockerfile 是否存在
    if [ ! -f "$DOCKERFILE_PATH" ]; then
        print_error "Dockerfile 不存在: $DOCKERFILE_PATH"
        exit 1
    fi
else
    export DOCKERFILE_PATH="./Dockerfile"
    print_info "使用預設 Dockerfile: $DOCKERFILE_PATH"
    
    # 檢查預設 Dockerfile 是否存在
    if [ ! -f "$DOCKERFILE_PATH" ]; then
        print_error "預設 Dockerfile 不存在: $DOCKERFILE_PATH"
        print_info "用法: $0 [IMAGE_NAME] [DOCKERFILE_PATH]"
        print_info "範例: $0 test-nginx:v1.0 ./test-dockerfiles/Dockerfile.nginx"
        exit 1
    fi
fi

print_info "IPFS_API: $IPFS_API"
print_info "REGISTRY_FILE: $REGISTRY_FILE"
print_info "IMAGE_NAME: $IMAGE_NAME"
print_info "DOCKERFILE: $DOCKERFILE_PATH"

# 確保 configs 目錄存在
mkdir -p ./configs
if [ ! -f "$REGISTRY_FILE" ]; then
    echo '{"images": {}, "layers": {}}' > "$REGISTRY_FILE"
    print_success "創建新的 registry 文件"
fi

# ============================================================================
# 步驟 2: 構建並上傳 Image 到 IPFS
# ============================================================================
print_step "步驟 2: 構建並上傳 Image 到 IPFS"

print_info "使用 builder.sh 構建 image..."
print_info "命令: ./src/builder.sh $IMAGE_NAME $DOCKERFILE_PATH"

if ./src/builder.sh "$IMAGE_NAME" "$DOCKERFILE_PATH"; then
    print_success "Image 構建並上傳成功"
else
    print_error "Image 構建失敗"
    exit 1
fi

# 驗證 registry
print_info "驗證 registry..."
if MANIFEST_CID=$(jq -r --arg img "$IMAGE_NAME" '.images[$img] // empty' "$REGISTRY_FILE"); then
    if [ -n "$MANIFEST_CID" ]; then
        print_success "Image 已註冊: $IMAGE_NAME"
        print_info "Manifest CID: $MANIFEST_CID"
    else
        print_error "Image 未在 registry 中找到"
        exit 1
    fi
else
    print_error "無法讀取 registry"
    exit 1
fi

# ============================================================================
# 步驟 3: 從 IPFS 拉取 Image
# ============================================================================
print_step "步驟 3: 從 IPFS 拉取 Image 到本地 Docker"

print_info "使用 puller.sh 拉取 image..."
if ./src/puller.sh "$IMAGE_NAME"; then
    print_success "Image 拉取成功"
else
    print_error "Image 拉取失敗"
    exit 1
fi

# 驗證 image 存在於 Docker
print_info "驗證 image..."
if docker images | grep -q "${IMAGE_NAME%:*}.*${IMAGE_NAME##*:}"; then
    print_success "Image 存在於本地 Docker"
    docker images | grep "${IMAGE_NAME%:*}"
else
    print_error "Image 未在 Docker 中找到"
    exit 1
fi

# ============================================================================
# 步驟 4: 載入 Image 到 Kubernetes 集群
# ============================================================================
print_step "步驟 4: 載入 Image 到 Kubernetes 集群"

case $CLUSTER_TYPE in
    kind)
        print_info "使用 kind 載入 image..."
        if kind load docker-image "$IMAGE_NAME" --name "$CLUSTER_NAME"; then
            print_success "Image 已載入到 kind 集群"
        else
            print_error "載入失敗"
            exit 1
        fi
        ;;
    minikube)
        print_info "使用 minikube 載入 image..."
        if minikube image load "$IMAGE_NAME"; then
            print_success "Image 已載入到 minikube"
        else
            print_error "載入失敗"
            exit 1
        fi
        ;;
    *)
        print_warning "未知集群類型，跳過載入步驟"
        print_info "如果 Pod 啟動失敗，請手動載入 image"
        ;;
esac

# ============================================================================
# 步驟 5: 更新 Controller 的 Registry ConfigMap
# ============================================================================
print_step "步驟 5: 更新 Controller 的 Registry ConfigMap"

if kubectl get deployment ipfs-controller -n ipfs-system &> /dev/null; then
    print_info "更新 registry ConfigMap..."
    if kubectl create configmap ipfs-registry \
        --from-file=registry.json="$REGISTRY_FILE" \
        -n ipfs-system \
        --dry-run=client -o yaml | kubectl apply -f -; then
        print_success "Registry ConfigMap 已更新"
        
        print_info "重啟 Controller..."
        kubectl rollout restart deployment/ipfs-controller -n ipfs-system
        sleep 3
        print_success "Controller 已重啟"
    else
        print_warning "無法更新 ConfigMap（Controller 可能未部署）"
    fi
else
    print_warning "Controller 未部署，跳過更新"
fi

# ============================================================================
# 步驟 6: 部署測試 Pod
# ============================================================================
print_step "步驟 6: 部署測試 Pod"

# 創建測試 Pod YAML
TEST_POD_NAME="ipfs-test-$(date +%s)"
TEST_POD_YAML="/tmp/${TEST_POD_NAME}.yaml"

cat > "$TEST_POD_YAML" <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: $TEST_POD_NAME
  namespace: default
  labels:
    app: ipfs-test
    test-run: "$(date +%s)"
spec:
  containers:
  - name: test-container
    image: $IMAGE_NAME
    imagePullPolicy: IfNotPresent
    command: ["/bin/sh", "-c", "echo 'Hello from IPFS Image!' && sleep 3600"]
    resources:
      requests:
        cpu: 50m
        memory: 64Mi
      limits:
        cpu: 200m
        memory: 128Mi
  restartPolicy: Always
EOF

print_info "創建測試 Pod: $TEST_POD_NAME"
if kubectl apply -f "$TEST_POD_YAML"; then
    print_success "Pod 部署命令已執行"
else
    print_error "Pod 部署失敗"
    exit 1
fi

# ============================================================================
# 步驟 7: 監控 Pod 啟動
# ============================================================================
print_step "步驟 7: 監控 Pod 啟動"

print_info "等待 Pod 就緒（最多 60 秒）..."
if kubectl wait --for=condition=ready pod/$TEST_POD_NAME --timeout=60s 2>/dev/null; then
    print_success "Pod started successfully!"
    echo ""
    kubectl get pod $TEST_POD_NAME
    echo ""
    
    print_info "查看 Pod 日誌:"
    kubectl logs $TEST_POD_NAME
    
else
    print_warning "Pod 啟動超時或失敗"
    echo ""
    print_info "Pod 狀態:"
    kubectl get pod $TEST_POD_NAME
    echo ""
    print_info "詳細信息:"
    kubectl describe pod $TEST_POD_NAME | tail -30
    echo ""
    print_info "如果是 ImagePullBackOff，確保已執行步驟 4（載入 image 到集群）"
fi

# ============================================================================
# 步驟 8: 總結
# ============================================================================
print_step "步驟 8: 測試總結"

echo -e "${CYAN}測試完成！以下是重要信息：${NC}\n"

echo -e "${GREEN}✓ Image 信息:${NC}"
echo -e "  名稱: $IMAGE_NAME"
echo -e "  Manifest CID: $MANIFEST_CID"
echo ""

echo -e "${GREEN}✓ Registry:${NC}"
echo -e "  文件: $REGISTRY_FILE"
echo -e "  Images: $(jq '.images | length' $REGISTRY_FILE)"
echo -e "  Layers: $(jq '.layers | length' $REGISTRY_FILE)"
echo ""

echo -e "${GREEN}✓ 測試 Pod:${NC}"
echo -e "  名稱: $TEST_POD_NAME"
kubectl get pod $TEST_POD_NAME 2>/dev/null || echo -e "  ${RED}Pod 不存在或已刪除${NC}"
echo ""

echo -e "${CYAN}有用的命令:${NC}"
echo -e "  查看 Pod 日誌:    kubectl logs $TEST_POD_NAME"
echo -e "  查看 Pod 狀態:    kubectl describe pod $TEST_POD_NAME"
echo -e "  刪除測試 Pod:     kubectl delete pod $TEST_POD_NAME"
echo -e "  查看所有測試 Pod: kubectl get pods -l app=ipfs-test"
echo -e "  查看 registry:    cat $REGISTRY_FILE | jq '.'"
echo ""

echo -e "${GREEN}================================================================${NC}"
echo -e "${GREEN}          End-to-End Test Complete!                            ${NC}"
echo -e "${GREEN}================================================================${NC}"
