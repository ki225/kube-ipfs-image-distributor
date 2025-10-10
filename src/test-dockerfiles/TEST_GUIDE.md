# IPFS Image Upload/Download Test Guide
# IPFS 映像上傳/下載測試指南

## 📋 測試映像概覽

本目錄包含 8 個專門設計用於測試 IPFS 映像分發系統的 Dockerfile：

### 1. **Dockerfile.alpine-base** - 基礎測試
- **大小**: ~5 MB
- **測試目的**: 最基本的上傳/下載功能
- **測試重點**: 
  - 基礎映像層處理
  - 簡單文件系統
  - 快速驗證

### 2. **Dockerfile.ubuntu-tools** - 中型映像
- **大小**: ~100 MB
- **測試目的**: 中等大小映像的分層下載
- **測試重點**:
  - 多個依賴層
  - apt 套件管理
  - 層的順序處理

### 3. **Dockerfile.multi-layer** - 多層測試
- **大小**: ~30 MB
- **層數**: 6+ 層
- **測試目的**: 複雜多層映像的處理
- **測試重點**:
  - 多層並行下載
  - 層的完整性驗證
  - 大文件 + 多小文件混合

### 4. **Dockerfile.shared-base** - 共享層測試
- **大小**: ~40 MB
- **測試目的**: 層去重效果驗證
- **測試重點**:
  - 與 nginx 共享 Alpine 基礎層
  - 去重機制驗證
  - 存儲效率測試

### 5. **Dockerfile.large-file** - 大文件測試
- **大小**: ~200 MB
- **測試目的**: 大文件層的 IPFS 處理
- **測試重點**:
  - IPFS 分塊機制
  - 大文件完整性
  - 下載速度測試

### 6. **Dockerfile.version-test-v1** - 版本測試 v1
- **大小**: ~15 MB
- **測試目的**: 版本管理測試（基準版本）
- **測試重點**:
  - 版本標記
  - 基礎層建立

### 7. **Dockerfile.version-test-v2** - 版本測試 v2
- **大小**: ~20 MB
- **測試目的**: 版本升級時的層共享
- **測試重點**:
  - 與 v1 的層共享
  - 增量更新效率
  - 版本間去重

### 8. **Dockerfile.compression-test** - 壓縮測試
- **大小**: ~25 MB
- **測試目的**: 可壓縮 vs 不可壓縮內容
- **測試重點**:
  - IPFS 壓縮效果
  - 文本 vs 二進制文件
  - 傳輸效率分析

## [START] 快速開始

### 選項 1: 運行完整測試套件（推薦）

```bash
# 賦予執行權限
chmod +x ./test-dockerfiles/test-suite.sh

# 運行完整測試（約 10-15 分鐘）
./test-dockerfiles/test-suite.sh
```

這將：
- [OK] 檢查先決條件（IPFS、Docker、Kubernetes）
- [OK] 依序測試所有 8 個映像
- [OK] 驗證上傳、下載、registry、Docker、Kubernetes
- [OK] 生成完整的統計報告

### 選項 2: 單獨測試特定映像

```bash
# 測試 1: 最小映像（最快）
./src/builder.sh test-alpine:v1.0 ./test-dockerfiles/Dockerfile.alpine-base
./src/puller.sh test-alpine:v1.0

# 測試 2: 多層映像
./src/builder.sh test-multilayer:v1.0 ./test-dockerfiles/Dockerfile.multi-layer
./src/puller.sh test-multilayer:v1.0

# 測試 3: 大文件測試
./src/builder.sh test-large:v1.0 ./test-dockerfiles/Dockerfile.large-file
./src/puller.sh test-large:v1.0
```

### 選項 3: 層去重測試

```bash
# 首先構建共享基礎層的映像
./src/builder.sh test-nginx:v1.0 ./test-dockerfiles/Dockerfile.nginx
./src/builder.sh test-shared:v1.0 ./test-dockerfiles/Dockerfile.shared-base

# 檢查去重效果
cat ./configs/registry.json | jq '{
  images: (.images | length),
  layers: (.layers | length),
  dedup_ratio: ((.layers | length) * 100 / (.images | length))
}'
```

### 選項 4: 版本升級測試

```bash
# 測試版本間的層共享
./src/builder.sh test-app:v1.0 ./test-dockerfiles/Dockerfile.version-test-v1
./src/builder.sh test-app:v2.0 ./test-dockerfiles/Dockerfile.version-test-v2

# 比較兩個版本的層
echo "v1.0 manifest:"
cat ./configs/registry.json | jq '.images["test-app:v1.0"]'
echo "v2.0 manifest:"
cat ./configs/registry.json | jq '.images["test-app:v2.0"]'

# 查看共享的層
cat ./configs/registry.json | jq '.layers | keys'
```

## [TEST] 測試場景

### 場景 1: 基礎功能驗證（5 分鐘）

```bash
# 使用最小映像快速驗證
IMAGE=test-alpine:v1.0
DOCKERFILE=./test-dockerfiles/Dockerfile.alpine-base

echo "[1/4] Building and uploading..."
./src/builder.sh $IMAGE $DOCKERFILE

echo "[2/4] Checking registry..."
cat ./configs/registry.json | jq ".images[\"$IMAGE\"]"

echo "[3/4] Pulling from IPFS..."
./src/puller.sh $IMAGE

echo "[4/4] Verifying Docker image..."
docker images | grep test-alpine
docker run --rm $IMAGE cat /test.txt
```

### 場景 2: 層去重效果測試（10 分鐘）

```bash
# 構建多個共享基礎層的映像
./src/builder.sh test-alpine:v1.0 ./test-dockerfiles/Dockerfile.alpine-base
./src/builder.sh test-shared:v1.0 ./test-dockerfiles/Dockerfile.shared-base
./src/builder.sh test-multilayer:v1.0 ./test-dockerfiles/Dockerfile.multi-layer

# 統計分析
echo "=== Deduplication Analysis ==="
IMAGES=$(cat ./configs/registry.json | jq '.images | length')
LAYERS=$(cat ./configs/registry.json | jq '.layers | length')
echo "Total images: $IMAGES"
echo "Unique layers: $LAYERS"
echo "Average layers per image: $((LAYERS * 100 / IMAGES))%"
echo "Storage saving: $((100 - (LAYERS * 100 / IMAGES)))%"
```

### 場景 3: 大文件下載測試（15 分鐘）

```bash
# 測試大文件的 IPFS 處理
IMAGE=test-large:v1.0
DOCKERFILE=./test-dockerfiles/Dockerfile.large-file

echo "Building large image..."
time ./src/builder.sh $IMAGE $DOCKERFILE

echo "Pulling large image..."
time ./src/puller.sh $IMAGE

echo "Verifying file integrity..."
docker run --rm $IMAGE /verify.sh
```

### 場景 4: 完整端到端測試（20 分鐘）

```bash
# 運行完整的構建、上傳、下載、部署流程
IMAGE=test-ubuntu:v1.0
DOCKERFILE=./test-dockerfiles/Dockerfile.ubuntu-tools

# 使用 end-to-end-test.sh
./end-to-end-test.sh
# 輸入: test-ubuntu:v1.0
# 輸入: ./test-dockerfiles/Dockerfile.ubuntu-tools
```

### 場景 5: 壓縮效率分析

```bash
# 測試可壓縮 vs 不可壓縮內容
./src/builder.sh test-compression:v1.0 ./test-dockerfiles/Dockerfile.compression-test
./src/puller.sh test-compression:v1.0

# 運行容器查看分析
docker run --rm test-compression:v1.0
```

## [STATS] 驗證檢查清單

### [OK] 上傳驗證
- [ ] Docker 映像成功構建
- [ ] 所有層成功上傳到 IPFS
- [ ] Registry 更新包含新映像
- [ ] 每層都有有效的 CID
- [ ] Manifest 格式正確

```bash
# 驗證腳本
IMAGE_NAME="test-alpine:v1.0"
echo "Checking upload..."
cat ./configs/registry.json | jq ".images[\"$IMAGE_NAME\"]" && echo "[OK] Image in registry" || echo "[ERROR] Image not found"
```

### [OK] 下載驗證
- [ ] 從 IPFS 成功下載 manifest
- [ ] 所有層成功下載
- [ ] 下載的文件完整性正確
- [ ] Docker tar 文件格式正確
- [ ] Docker load 成功

```bash
# 驗證腳本
IMAGE_NAME="test-alpine:v1.0"
echo "Checking pull..."
docker images | grep test-alpine && echo "[OK] Image loaded" || echo "[ERROR] Image not found"
docker run --rm $IMAGE_NAME echo "Test" && echo "[OK] Container runs" || echo "[ERROR] Container failed"
```

### [OK] Kubernetes 部署驗證
- [ ] 映像成功載入到 kind/minikube
- [ ] Pod 成功創建
- [ ] Pod 狀態為 Running
- [ ] 容器日誌正常

```bash
# 驗證腳本
IMAGE_NAME="test-alpine:v1.0"
kubectl run test-pod --image=$IMAGE_NAME --restart=Never
sleep 5
kubectl get pod test-pod -o wide
kubectl logs test-pod
kubectl delete pod test-pod
```

### [OK] 層去重驗證
- [ ] 共享基礎層只存儲一次
- [ ] Registry 中的層數 < 映像數 × 平均層數
- [ ] 相同 SHA256 的層有相同 CID

```bash
# 驗證腳本
echo "Checking deduplication..."
cat ./configs/registry.json | jq '{
  total_images: (.images | length),
  unique_layers: (.layers | length),
  sample_layers: (.layers | keys[:5])
}'
```

## [BUG] 故障排除

### 問題 1: IPFS 上傳失敗
```bash
# 檢查 IPFS daemon
curl http://localhost:5001/api/v0/version

# 檢查日誌
ipfs log tail
```

### 問題 2: Docker load 失敗
```bash
# 檢查 tar 文件結構
SANITIZED=$(echo "test-alpine:v1.0" | tr ':' '_')
tar -tf /tmp/ipfs-images/${SANITIZED}.tar

# 手動驗證 manifest
tar -xf /tmp/ipfs-images/${SANITIZED}.tar -C /tmp/test-extract
cat /tmp/test-extract/manifest.json | jq .
```

### 問題 3: Kubernetes ImagePullBackOff
```bash
# 確保映像已載入到 cluster
kind load docker-image test-alpine:v1.0 --name ipfs-cluster

# 或使用自動修復
./fix-image-pull.sh test-alpine:v1.0
```

## [UP] 性能基準

預期測試時間（參考）：

| 測試類型 | 映像大小 | 構建時間 | 上傳時間 | 下載時間 | 總時間 |
|---------|---------|---------|---------|---------|--------|
| Alpine Base | 5 MB | 30s | 10s | 5s | 45s |
| Multi-Layer | 30 MB | 60s | 30s | 20s | 110s |
| Ubuntu Tools | 100 MB | 120s | 60s | 40s | 220s |
| Large File | 200 MB | 180s | 120s | 80s | 380s |

## [TARGET] 成功標準

測試成功的標準：

1. **上傳成功率**: 100%
2. **下載成功率**: 100%
3. **層去重率**: > 30%（有共享基礎層時）
4. **檔案完整性**: 100%（MD5/SHA256 驗證通過）
5. **Pod 啟動成功率**: 100%

## [NOTE] 報告模板

```
=== IPFS Image Distribution Test Report ===
Date: $(date)
Tester: [Your Name]

Tests Executed: [X]
Tests Passed: [Y]
Tests Failed: [Z]

Registry Statistics:
- Total Images: [N]
- Unique Layers: [M]
- Deduplication Ratio: [R]%

Performance Metrics:
- Average Upload Speed: [X] MB/s
- Average Download Speed: [Y] MB/s
- Average Build Time: [Z] seconds

Issues Found: [List any issues]

Recommendations: [Your recommendations]
```

## 🔗 相關資源

- [Builder Script](../src/builder.sh)
- [Puller Script](../src/puller.sh)
- [E2E Test Script](../end-to-end-test.sh)
- [Fix Script](../fix-image-pull.sh)
- [Main README](../README.md)
