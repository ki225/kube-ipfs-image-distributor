#!/bin/bash
# From Builder - Execution Guide

cat << 'EOF'

================================================================
     >>> Complete Workflow Starting from Builder
================================================================

You have two options:

═══════════════════════════════════════════════════════════════
Option 1: Automated Scripts (Recommended)
═══════════════════════════════════════════════════════════════

# Complete end-to-end test (with validation)
chmod +x end-to-end-test.sh
./end-to-end-test.sh

or

# Quick workflow (using fixed myapp:v1.0)
chmod +x start-from-builder.sh
./start-from-builder.sh

═══════════════════════════════════════════════════════════════
Option 2: Manual Steps (For learning)
═══════════════════════════════════════════════════════════════

# [1] Set environment variables
export IPFS_API="http://localhost:5001"
export REGISTRY_FILE="./configs/registry.json"

# [2] Build and upload to IPFS
./src/builder.sh myapp:v1.0 ./Dockerfile

# [3] Pull from IPFS to local Docker
./src/puller.sh myapp:v1.0

# [4] Load to Kubernetes cluster
# For kind:
kind load docker-image myapp:v1.0 --name ipfs-cluster

# For minikube:
# minikube image load myapp:v1.0

# [5] Update Controller registry (optional)
kubectl create configmap ipfs-registry \
  --from-file=registry.json=./configs/registry.json \
  -n ipfs-system --dry-run=client -o yaml | kubectl apply -f -
kubectl rollout restart deployment/ipfs-controller -n ipfs-system

# [6] Deploy application
kubectl delete pod myapp-test --ignore-not-found=true
kubectl apply -f myapp-deployment.yaml

# [7] Monitor
kubectl get pods -w

═══════════════════════════════════════════════════════════════
[INFO] 驗證每個步驟
═══════════════════════════════════════════════════════════════


═══════════════════════════════════════════════════════════════
Verification Commands
═══════════════════════════════════════════════════════════════

# Check build and upload results
cat ./configs/registry.json | jq '.images["myapp:v1.0"]'

# Check local Docker image
docker images | grep myapp

# Check kind cluster image
docker exec -it ipfs-cluster-control-plane crictl images | grep myapp

# Check Pod status
kubectl get pod myapp-test -o wide

# View logs
kubectl logs myapp-test

═══════════════════════════════════════════════════════════════
Workflow Diagram
═══════════════════════════════════════════════════════════════

builder.sh
    |
    |- [1] docker build
    |- [2] Extract layers
    |- [3] Upload to IPFS
    |- [4] Update registry.json
    v
registry.json (updated)

puller.sh
    |
    |- [1] Read registry.json
    |- [2] Download from IPFS
    |- [3] Reconstruct Docker tar
    v
/tmp/ipfs-images/myapp_v1.0.tar

kind load docker-image
    |
    v
ipfs-cluster (containerd)

kubectl apply
    |
    v
Pod Running [OK]

═══════════════════════════════════════════════════════════════
Important Notes
═══════════════════════════════════════════════════════════════

[INFO] Make sure IPFS daemon is running on localhost:5001
[INFO] For kind cluster, must use 'kind load docker-image'
[INFO] For minikube, use 'minikube image load'
[WARN] Controller auto-preload only works AFTER image is in cluster
[WARN] ImagePullBackOff? Run: ./fix-image-pull.sh myapp:v1.0

═══════════════════════════════════════════════════════════════

EOF

═══════════════════════════════════════════════════════════════
[STATS] 完整流程圖
═══════════════════════════════════════════════════════════════

   Dockerfile
       │
       ↓
 [1. builder.sh]  ──┐
       │           │
       ├─ Build    │
       ├─ Upload   │
       └─ Register │
                   │
    IPFS Network   │
       │           │
       ↓           │
 [2. puller.sh]    │
       │           │
       ├─ Download │
       ├─ Assemble │
       └─ Load     │
                   │
  Local Docker     │
       │           │
       ↓           │
 [3. kind load]    │
       │           │
  K8s Cluster ←────┘
       │
       ↓
   Your Pod

═══════════════════════════════════════════════════════════════
[TARGET] 推薦執行方式
═══════════════════════════════════════════════════════════════

# 第一次運行（完整測試）
chmod +x end-to-end-test.sh
./end-to-end-test.sh

# 之後更新 image（快速流程）
chmod +x start-from-builder.sh
./start-from-builder.sh

═══════════════════════════════════════════════════════════════
[NOTE] 核心文件說明
═══════════════════════════════════════════════════════════════

[OK] 必要文件:
  • src/builder.sh           - 構建並上傳到 IPFS
  • src/puller.sh            - 從 IPFS 拉取
  • configs/registry.json    - Image 註冊表
  • Dockerfile               - 您的應用定義
  • myapp-deployment.yaml    - K8s 部署配置

[TOOL] 自動化腳本:
  • end-to-end-test.sh       - 完整測試流程
  • start-from-builder.sh    - 快速部署流程
  • fix-image-pull.sh        - 修復 ImagePullBackOff

[ERROR] 可選文件（可以刪除）:
  • src/IPFSImageController.py  - 自動預載（已部署）
  • src/k8s/ipfs-snapshotter.yaml - 進階功能（複雜）
  • src/test/                - 測試腳本
  • src/go-plugins/          - Go 插件（未使用）
  • src/policy_manager.py    - 策略管理（未實現）

═══════════════════════════════════════════════════════════════

EOF
