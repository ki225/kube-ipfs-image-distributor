#!/bin/bash
# 完整部署腳本

set -e

echo ">>> Deploying IPFS Image Distributor"
echo "======================================"

cd /mnt/d/projects/kube-ipfs-image-distributor/src/k8s

# 1. 創建 namespace
echo ""
echo "[1/7] Creating namespace..."
kubectl apply -f namespace.yaml

# 2. 部署 ConfigMap
echo ""
echo "[2/7] Deploying ConfigMap..."
kubectl apply -f configmap.yaml

# 3. 部署 IPFS 節點
echo ""
echo "[3/7] Deploying IPFS nodes..."
kubectl apply -f ipfs-node.yaml

# 4. 部署 Services
echo ""
echo "[4/7] Deploying Services..."
kubectl apply -f ipfs-service.yaml

# 5. 等待 IPFS 節點就緒
echo ""
echo "[5/7] Waiting for IPFS nodes to start (may take 2-3 minutes)..."
kubectl wait --namespace=ipfs-system \
  --for=condition=ready pod \
  --selector=app=ipfs-node \
  --timeout=300s || echo "[WARN] Some nodes may still be starting"

# 6. 部署 IPFS Snapshotter
echo ""
echo "[6/7] Deploying IPFS Snapshotter..."
kubectl apply -f ipfs-snapshotter.yaml

echo ""
echo "[7/7] Waiting for Snapshotter to start..."
sleep 10

# 8. 顯示部署狀態
echo ""
echo "[OK] Deployment complete!"
echo ""
echo "Current status:"
kubectl get all -n ipfs-system

echo ""
echo "View logs:"
echo "  IPFS nodes: kubectl logs -n ipfs-system -l app=ipfs-node -f"
echo "  Snapshotter: kubectl logs -n ipfs-system -l app=ipfs-snapshotter -f"

echo ""
echo "Test commands:"
echo "  kubectl exec -n ipfs-system ipfs-node-0 -- ipfs id"
echo "  kubectl exec -n ipfs-system ipfs-node-0 -- ipfs swarm peers"

echo ""
echo "Cleanup command:"
echo "  kubectl delete namespace ipfs-system"