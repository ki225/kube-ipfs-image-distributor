#!/bin/bash
# 驗證部署狀態

echo "[INFO] 驗證部署狀態"
echo "================"

# 1. 檢查所有 Pod
echo ""
echo "[1] Pod 狀態:"
kubectl get pods -n ipfs-system

# 2. 檢查 Services
echo ""
echo "[2] Services:"
kubectl get svc -n ipfs-system

# 3. 測試 IPFS 節點
echo ""
echo "[3] 測試 IPFS 節點:"
for i in {0..2}; do
  echo "  ipfs-node-$i:"
  kubectl exec -n ipfs-system ipfs-node-$i -- ipfs id 2>/dev/null | jq -r '.ID' || echo "    未就緒"
done

# 4. 測試 IPFS API
echo ""
echo "[4] 測試 IPFS API:"
kubectl run test-ipfs --rm -it --restart=Never --image=curlimages/curl -- \
  curl -X POST http://ipfs-api.ipfs-system:5001/api/v0/version 2>/dev/null | jq . || echo "  API 未就緒"

# 5. 檢查 Snapshotter
echo ""
echo "[5] Snapshotter 狀態:"
kubectl get daemonset -n ipfs-system
kubectl get pods -n ipfs-system -l app=ipfs-snapshotter

# 6. 檢查 Snapshotter 日誌
echo ""
echo "[6] Snapshotter 日誌 (最後 10 行):"
SNAPSHOTTER_POD=$(kubectl get pods -n ipfs-system -l app=ipfs-snapshotter -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
if [ -n "$SNAPSHOTTER_POD" ]; then
  kubectl logs -n ipfs-system "$SNAPSHOTTER_POD" --tail=10
else
  echo "  Snapshotter Pod 未找到"
fi

echo ""
echo "[OK] 驗證完成"