#!/bin/bash
# 設置多節點 Kind 集群用於 IPFS 測試

set -e

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
RED='\033[0;31m'
NC='\033[0m'

print_header() {
    echo -e "\n${BLUE}══════════════════════════════════════════${NC}"
    echo -e "${BLUE}>>> $1${NC}"
    echo -e "${BLUE}══════════════════════════════════════════${NC}\n"
}

print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[OK]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

# ============================================================================
# 步驟 1: 檢查先決條件
# ============================================================================
print_header "步驟 1: 檢查先決條件"

if ! command -v kind &> /dev/null; then
    print_error "kind 未安裝"
    echo "請安裝 kind: https://kind.sigs.k8s.io/docs/user/quick-start/#installation"
    exit 1
fi
print_success "kind 已安裝"

if ! command -v kubectl &> /dev/null; then
    print_error "kubectl 未安裝"
    exit 1
fi
print_success "kubectl 已安裝"

if ! command -v docker &> /dev/null; then
    print_error "docker 未安裝"
    exit 1
fi
print_success "docker 已安裝"

# ============================================================================
# 步驟 2: 檢查現有集群
# ============================================================================
print_header "步驟 2: 檢查現有集群"

if kind get clusters | grep -q "ipfs-multi-cluster"; then
    print_warning "ipfs-multi-cluster 已存在"
    read -p "是否刪除現有集群並重新創建? (y/n) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        print_info "刪除現有集群..."
        kind delete cluster --name ipfs-multi-cluster
        print_success "集群已刪除"
    else
        print_info "使用現有集群"
        kubectl config use-context kind-ipfs-multi-cluster
        kubectl get nodes
        exit 0
    fi
fi

if kind get clusters | grep -q "ipfs-cluster"; then
    print_warning "發現單節點集群 ipfs-cluster"
    read -p "是否保留單節點集群? (y=保留, n=刪除) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        print_info "刪除單節點集群..."
        kind delete cluster --name ipfs-cluster
        print_success "單節點集群已刪除"
    fi
fi

# ============================================================================
# 步驟 3: 創建多節點集群
# ============================================================================
print_header "步驟 3: 創建多節點集群 (1 control-plane + 3 workers)"

print_info "這可能需要 2-5 分鐘..."
if kind create cluster --config kind-multi-node-config.yaml; then
    print_success "集群創建成功"
else
    print_error "集群創建失敗"
    exit 1
fi

# ============================================================================
# 步驟 4: 驗證節點
# ============================================================================
print_header "步驟 4: 驗證節點狀態"

print_info "等待所有節點就緒..."
kubectl wait --for=condition=Ready nodes --all --timeout=300s

echo ""
print_success "所有節點已就緒！"
echo ""

kubectl get nodes -o wide

# 顯示節點標籤
echo ""
print_info "節點標籤："
kubectl get nodes --show-labels | grep -E "NAME|node-type"

# ============================================================================
# 步驟 5: 部署 IPFS 基礎設施
# ============================================================================
print_header "步驟 5: 部署 IPFS 基礎設施"

read -p "是否立即部署 IPFS 基礎設施? (y/n) " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    print_info "部署 IPFS..."
    
    # 創建 namespace
    kubectl create namespace ipfs-system --dry-run=client -o yaml | kubectl apply -f -
    
    # 部署 IPFS (確保每個節點都有一個 IPFS Pod)
    if [ -f "./src/k8s/deploy-all.sh" ]; then
        ./src/k8s/deploy-all.sh
    else
        print_warning "deploy-all.sh 未找到，請手動部署 IPFS"
    fi
    
    print_info "等待 IPFS Pods 就緒..."
    kubectl wait --for=condition=Ready pods -l app=ipfs -n ipfs-system --timeout=300s
    
    echo ""
    print_success "IPFS 部署完成！"
    kubectl get pods -n ipfs-system -o wide
else
    print_info "跳過 IPFS 部署"
    print_info "稍後可手動運行: ./src/k8s/deploy-all.sh"
fi

# ============================================================================
# 步驟 6: 測試建議
# ============================================================================
print_header "步驟 6: 多節點測試指南"

cat << 'EOF'
現在您有一個 4 節點的 Kubernetes 集群！

[STATS] 集群狀態:
  - 1 個 Control Plane 節點
  - 3 個 Worker 節點
  - 總計 4 個節點

[TEST] 建議的測試場景:

1. 基礎功能測試（所有節點）:
   kubectl get nodes
   kubectl get pods -n ipfs-system -o wide

2. 跨節點映像分發測試:
   # 在不同節點上部署 Pod，測試 IPFS 層共享
   ./end-to-end-test.sh test-nginx:v1.0 ./test-dockerfiles/Dockerfile.nginx
   
3. 多 Pod 同時拉取測試:
   # 創建多個 Pod 副本，測試並行下載
   kubectl create deployment test-app --image=test-nginx:v1.0 --replicas=4
   kubectl get pods -o wide

4. 節點親和性測試:
   # 指定 Pod 運行在特定節點
   kubectl run test-worker1 --image=test-nginx:v1.0 \
     --overrides='{"spec":{"nodeSelector":{"worker-id":"1"}}}'

5. 層去重效果驗證:
   # 在不同節點運行使用相同基礎層的映像
   ./test-dockerfiles/test-suite.sh

6. IPFS Swarm 連接驗證:
   # 檢查 IPFS 節點間的連接
   kubectl exec -it ipfs-0 -n ipfs-system -- ipfs swarm peers

[NOTE] 有用的命令:

  查看所有節點:
    kubectl get nodes -o wide

  查看 Pod 分佈:
    kubectl get pods -A -o wide

  強制 Pod 在特定節點:
    kubectl run test --image=myimage --overrides='{"spec":{"nodeName":"ipfs-multi-cluster-worker"}}'

  查看 IPFS 網絡:
    kubectl exec -it ipfs-0 -n ipfs-system -- ipfs swarm peers

  載入映像到所有節點:
    kind load docker-image test-nginx:v1.0 --name ipfs-multi-cluster

[TARGET] 多節點優勢:
  + 真正的 P2P 分發
  + 跨節點層共享
  + 就近下載測試
  + 分散式容錯驗證

EOF

print_success "多節點集群設置完成！"
