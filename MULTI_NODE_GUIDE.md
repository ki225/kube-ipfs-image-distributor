# Multi-Node IPFS Distribution Test Guide
# 多節點 IPFS 分散式測試指南

## [TARGET] 為什麼需要多節點？

### 單節點的限制
- [ERROR] 無法測試跨節點的映像分發
- [ERROR] 無法驗證 P2P 網絡效果
- [ERROR] 無法測試節點間的層共享
- [ERROR] 無法測試分散式容錯

### 多節點的優勢
- [OK] 真實的分散式環境
- [OK] P2P 網絡映像傳輸
- [OK] 跨節點層去重和共享
- [OK] 就近下載優化
- [OK] 分散式容錯驗證

## [START] 快速設置多節點集群

### 方法 1: 使用自動化腳本（推薦）

```bash
# 賦予執行權限
chmod +x setup-multi-node-cluster.sh

# 運行設置腳本
./setup-multi-node-cluster.sh
```

這將：
1. 檢查先決條件（kind, kubectl, docker）
2. 創建 1 個 control-plane + 3 個 worker 節點
3. 配置網絡和端口映射
4. 可選：自動部署 IPFS 基礎設施

### 方法 2: 手動創建

```bash
# 創建多節點集群
kind create cluster --config kind-multi-node-config.yaml

# 驗證節點
kubectl get nodes

# 等待節點就緒
kubectl wait --for=condition=Ready nodes --all --timeout=300s

# 部署 IPFS
./src/k8s/deploy-all.sh
```

## [STATS] 集群拓撲

```
┌─────────────────────────────────────────────────────────────┐
│                    Kubernetes Cluster                        │
│                                                              │
│  ┌──────────────────┐  ┌──────────────────┐               │
│  │  Control Plane   │  │    Worker 1      │               │
│  │  (Master Node)   │  │                  │               │
│  │                  │  │  ┌────────────┐  │               │
│  │  ┌────────────┐  │  │  │  IPFS Pod  │  │               │
│  │  │  IPFS Pod  │◄─┼──┼─►│            │  │               │
│  │  └────────────┘  │  │  └────────────┘  │               │
│  │  ┌────────────┐  │  │  ┌────────────┐  │               │
│  │  │ App Pod    │  │  │  │ App Pod    │  │               │
│  │  └────────────┘  │  │  └────────────┘  │               │
│  └──────────────────┘  └──────────────────┘               │
│           ▲                      ▲                          │
│           │      IPFS Swarm      │                          │
│           ▼                      ▼                          │
│  ┌──────────────────┐  ┌──────────────────┐               │
│  │    Worker 2      │  │    Worker 3      │               │
│  │                  │  │                  │               │
│  │  ┌────────────┐  │  │  ┌────────────┐  │               │
│  │  │  IPFS Pod  │◄─┼──┼─►│  IPFS Pod  │  │               │
│  │  └────────────┘  │  │  └────────────┘  │               │
│  │  ┌────────────┐  │  │  ┌────────────┐  │               │
│  │  │ App Pod    │  │  │  │ App Pod    │  │               │
│  │  └────────────┘  │  │  └────────────┘  │               │
│  └──────────────────┘  └──────────────────┘               │
└─────────────────────────────────────────────────────────────┘
```

## [TEST] 多節點測試場景

### 場景 1: 基礎跨節點測試

```bash
# 1. 構建並上傳映像到 IPFS
./src/builder.sh test-nginx:v1.0 ./test-dockerfiles/Dockerfile.nginx

# 2. 載入到所有節點
kind load docker-image test-nginx:v1.0 --name ipfs-multi-cluster

# 3. 在不同節點創建 Pod
kubectl run pod-worker1 --image=test-nginx:v1.0 \
  --overrides='{"spec":{"nodeName":"ipfs-multi-cluster-worker"}}'

kubectl run pod-worker2 --image=test-nginx:v1.0 \
  --overrides='{"spec":{"nodeName":"ipfs-multi-cluster-worker2"}}'

# 4. 檢查 Pod 分佈
kubectl get pods -o wide
```

### 場景 2: 多副本並行拉取測試

```bash
# 1. 構建映像
./src/builder.sh test-app:v1.0 ./test-dockerfiles/Dockerfile.python

# 2. 創建多副本 Deployment
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: test-multi-pull
spec:
  replicas: 4
  selector:
    matchLabels:
      app: test-multi
  template:
    metadata:
      labels:
        app: test-multi
    spec:
      containers:
      - name: app
        image: test-app:v1.0
        imagePullPolicy: IfNotPresent
EOF

# 3. 觀察 Pod 啟動順序和速度
kubectl get pods -l app=test-multi -o wide -w
```

### 場景 3: 層共享效果測試

```bash
# 1. 構建多個共享基礎層的映像
./src/builder.sh base-app:v1.0 ./test-dockerfiles/Dockerfile.alpine-base
./src/builder.sh shared-app:v1.0 ./test-dockerfiles/Dockerfile.shared-base

# 2. 檢查 registry 中的層去重
cat ./configs/registry.json | jq '{
  images: (.images | length),
  layers: (.layers | length),
  dedup_ratio: ((1 - (.layers | length) / ((.images | length) * 5)) * 100)
}'

# 3. 在不同節點部署使用相同基礎層的 Pod
kubectl run app1 --image=base-app:v1.0 \
  --overrides='{"spec":{"nodeName":"ipfs-multi-cluster-worker"}}'

kubectl run app2 --image=shared-app:v1.0 \
  --overrides='{"spec":{"nodeName":"ipfs-multi-cluster-worker2"}}'

# 4. 驗證 IPFS 層共享
kubectl exec -it ipfs-0 -n ipfs-system -- ipfs refs local | wc -l
```

### 場景 4: IPFS Swarm 網絡測試

```bash
# 1. 檢查所有 IPFS 節點
kubectl get pods -n ipfs-system -o wide

# 2. 查看 IPFS 節點間的連接
kubectl exec -it ipfs-0 -n ipfs-system -- ipfs swarm peers

# 3. 測試 IPFS 內容路由
CID=$(cat ./configs/registry.json | jq -r '.images["test-nginx:v1.0"]')
kubectl exec -it ipfs-0 -n ipfs-system -- ipfs dht findprovs $CID

# 4. 檢查層的分發狀態
kubectl exec -it ipfs-1 -n ipfs-system -- ipfs pin ls --type=recursive
```

### 場景 5: 節點故障容錯測試

```bash
# 1. 部署應用到多個節點
kubectl create deployment test-app --image=test-nginx:v1.0 --replicas=3

# 2. 模擬節點故障（暫停一個 worker 節點）
docker pause ipfs-multi-cluster-worker

# 3. 觀察 Pod 重新調度
kubectl get pods -o wide -w

# 4. 恢復節點
docker unpause ipfs-multi-cluster-worker

# 5. 驗證 IPFS 網絡恢復
kubectl exec -it ipfs-0 -n ipfs-system -- ipfs swarm peers
```

## [UP] 性能比較

### 單節點 vs 多節點

| 指標 | 單節點 | 多節點 (4節點) |
|------|--------|---------------|
| 映像分發速度 | 基準 | 2-3x 更快（並行） |
| 層去重效果 | 本地去重 | 全局去重 |
| 容錯能力 | 無 | 高（P2P 備份） |
| 真實性 | 低 | 高（生產環境相似） |
| 資源使用 | 低 | 中等 |

## [INFO] 驗證多節點效果

### 1. 檢查節點分佈

```bash
# 查看所有節點
kubectl get nodes -o wide

# 查看 Pod 分佈
kubectl get pods -A -o wide | grep -E "NAME|ipfs|test"

# 查看資源使用
kubectl top nodes
```

### 2. 驗證 IPFS 網絡

```bash
# 檢查 IPFS 對等連接
for i in 0 1 2; do
  echo "=== IPFS-$i peers ==="
  kubectl exec -it ipfs-$i -n ipfs-system -- ipfs swarm peers | wc -l
done

# 檢查 IPFS ID
kubectl exec -it ipfs-0 -n ipfs-system -- ipfs id
```

### 3. 測試跨節點層共享

```bash
# 在 Worker 1 上傳層
kubectl exec -it ipfs-0 -n ipfs-system -- ipfs add /tmp/test-file

# 在 Worker 2 上驗證可訪問性
CID="<上一步的CID>"
kubectl exec -it ipfs-1 -n ipfs-system -- ipfs cat $CID
```

## [TIP] 最佳實踐

1. **IPFS Pod 分佈**：確保每個節點都有一個 IPFS Pod
   ```bash
   kubectl get pods -n ipfs-system -o wide
   ```

2. **DaemonSet 部署**：使用 DaemonSet 確保 IPFS 覆蓋所有節點
   ```yaml
   apiVersion: apps/v1
   kind: DaemonSet
   metadata:
     name: ipfs
   spec:
     selector:
       matchLabels:
         app: ipfs
     template:
       # ... IPFS Pod spec
   ```

3. **節點親和性**：測試時指定 Pod 運行位置
   ```bash
   kubectl run test --image=myapp \
     --overrides='{"spec":{"nodeSelector":{"worker-id":"1"}}}'
   ```

4. **監控指標**：觀察 IPFS 網絡和 Pod 狀態
   ```bash
   watch -n 2 'kubectl get pods -A -o wide'
   ```

## [BUILD] 故障排除

### 問題 1: 節點無法互相通信

```bash
# 檢查網絡策略
kubectl get networkpolicies -A

# 測試節點間連接
kubectl run test-net --image=busybox --rm -it -- ping <node-ip>
```

### 問題 2: IPFS 節點未連接

```bash
# 檢查 IPFS 服務
kubectl get svc -n ipfs-system

# 重啟 IPFS Pods
kubectl rollout restart statefulset/ipfs -n ipfs-system
```

### 問題 3: 映像載入失敗

```bash
# 確保映像載入到所有節點
kind load docker-image myapp:v1.0 --name ipfs-multi-cluster

# 驗證
docker exec ipfs-multi-cluster-worker crictl images | grep myapp
```

## 🎓 學習資源

- [Kind Multi-Node Clusters](https://kind.sigs.k8s.io/docs/user/quick-start/#creating-a-cluster)
- [IPFS Cluster Documentation](https://cluster.ipfs.io/)
- [Kubernetes DaemonSet](https://kubernetes.io/docs/concepts/workloads/controllers/daemonset/)

## [NOTE] 總結

多節點設置讓您能夠：
- [OK] 測試真正的分散式映像分發
- [OK] 驗證 P2P 網絡效果
- [OK] 評估跨節點層共享效率
- [OK] 測試容錯和恢復能力

單節點適合：功能驗證、快速測試
多節點適合：性能測試、生產模擬
