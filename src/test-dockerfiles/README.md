# Test Dockerfiles Collection

這個目錄包含各種測試用的 Dockerfile，用於測試 IPFS 映像分發系統的不同場景。

## [PACKAGES] 可用的測試映像

### 1. **Nginx** (`Dockerfile.nginx`) - Alpine 基礎
- **大小**: ~25 MB
- **用途**: 輕量級 Web 伺服器測試
- **測試重點**: Alpine 基礎映像、靜態文件服務

```bash
./src/builder.sh test-nginx:v1.0 ./test-dockerfiles/Dockerfile.nginx
kubectl run test-nginx --image=test-nginx:v1.0 --port=80
```

### 2. **Python Flask** (`Dockerfile.python`) - Slim 基礎
- **大小**: ~150 MB
- **用途**: Python 應用測試
- **測試重點**: Python 依賴、Flask 框架

```bash
./src/builder.sh test-python:v1.0 ./test-dockerfiles/Dockerfile.python
kubectl run test-python --image=test-python:v1.0 --port=8080
```

### 3. **Node.js Express** (`Dockerfile.node`) - Alpine 基礎
- **大小**: ~180 MB
- **用途**: Node.js 應用測試
- **測試重點**: npm 依賴、Express 框架

```bash
./src/builder.sh test-node:v1.0 ./test-dockerfiles/Dockerfile.node
kubectl run test-node --image=test-node:v1.0 --port=3000
```

### 4. **Go Web Server** (`Dockerfile.golang`) - Multi-stage Build
- **大小**: ~15 MB (multi-stage 後)
- **用途**: Go 應用測試
- **測試重點**: Multi-stage build、靜態編譯、最小化映像

```bash
./src/builder.sh test-go:v1.0 ./test-dockerfiles/Dockerfile.golang
kubectl run test-go --image=test-go:v1.0 --port=8080
```

### 5. **Redis** (`Dockerfile.redis`) - Alpine 基礎
- **大小**: ~30 MB
- **用途**: 有狀態服務測試
- **測試重點**: 自定義配置、持久化存儲

```bash
./src/builder.sh test-redis:v1.0 ./test-dockerfiles/Dockerfile.redis
kubectl run test-redis --image=test-redis:v1.0 --port=6379
```

### 6. **BusyBox** (`Dockerfile.busybox`) - 最小化
- **大小**: ~1-2 MB
- **用途**: 極簡測試、快速驗證
- **測試重點**: 最小化映像、快速分發

```bash
./src/builder.sh test-busybox:v1.0 ./test-dockerfiles/Dockerfile.busybox
kubectl run test-busybox --image=test-busybox:v1.0 --port=8080
```

## [TEST] 測試場景

### 場景 1: 層去重測試
構建多個使用相同基礎映像的應用，驗證層去重功能：

```bash
# 構建多個 Alpine 基礎的映像
./src/builder.sh test-nginx:v1.0 ./test-dockerfiles/Dockerfile.nginx
./src/builder.sh test-node:v1.0 ./test-dockerfiles/Dockerfile.node
./src/builder.sh test-redis:v1.0 ./test-dockerfiles/Dockerfile.redis

# 檢查 registry 中的層數量
cat ./configs/registry.json | jq '.layers | length'
```

### 場景 2: 映像大小測試
測試不同大小映像的分發效率：

```bash
# 最小 (~1 MB)
./src/builder.sh test-busybox:v1.0 ./test-dockerfiles/Dockerfile.busybox

# 小型 (~15 MB)
./src/builder.sh test-go:v1.0 ./test-dockerfiles/Dockerfile.golang

# 中型 (~150 MB)
./src/builder.sh test-python:v1.0 ./test-dockerfiles/Dockerfile.python
```

### 場景 3: Multi-stage Build 測試
驗證 multi-stage build 的層處理：

```bash
./src/builder.sh test-go:v1.0 ./test-dockerfiles/Dockerfile.golang
# 檢查最終映像只包含最終 stage 的層
```

### 場景 4: 完整端到端測試
使用自動化腳本測試：

```bash
# 使用 Node.js 映像做完整測試
IMAGE_NAME=test-node:v1.0
DOCKERFILE=./test-dockerfiles/Dockerfile.node

# 運行端到端測試
./end-to-end-test.sh
# 在提示時輸入: test-node:v1.0 和 ./test-dockerfiles/Dockerfile.node
```

### 場景 5: 壓力測試
同時部署多個不同的映像：

```bash
# 構建所有測試映像
for df in ./test-dockerfiles/Dockerfile.*; do
    name=$(basename $df | cut -d. -f2)
    ./src/builder.sh test-${name}:v1.0 $df
done

# 同時部署
kubectl run test-nginx --image=test-nginx:v1.0 &
kubectl run test-python --image=test-python:v1.0 &
kubectl run test-node --image=test-node:v1.0 &
wait
```

## [STATS] 驗證命令

### 檢查映像是否成功上傳到 IPFS
```bash
cat ./configs/registry.json | jq '.images'
```

### 測試 HTTP 端點（如果映像是 Web 服務）
```bash
# Port-forward 到本地
kubectl port-forward pod/test-nginx 8080:80

# 測試
curl http://localhost:8080
```

### 查看 Pod 日誌
```bash
kubectl logs test-nginx
kubectl logs test-python
kubectl logs test-node
```

### 檢查層去重效果
```bash
# 計算總層數 vs 映像數
TOTAL_LAYERS=$(cat ./configs/registry.json | jq '.layers | length')
TOTAL_IMAGES=$(cat ./configs/registry.json | jq '.images | length')
echo "Images: $TOTAL_IMAGES, Unique Layers: $TOTAL_LAYERS"
echo "Deduplication ratio: $((TOTAL_LAYERS * 100 / TOTAL_IMAGES))%"
```

## [TARGET] 推薦測試順序

1. **Start with BusyBox** - 最快速的驗證
2. **Try Nginx** - 驗證 Alpine 基礎映像
3. **Test Go** - 驗證 multi-stage build
4. **Test Node/Python** - 驗證較大的映像和依賴管理
5. **Test Redis** - 驗證有狀態服務

## [TOOL] 清理

刪除所有測試 Pod：
```bash
kubectl delete pod test-nginx test-python test-node test-go test-redis test-busybox --ignore-not-found=true
```

清理本地 Docker 映像：
```bash
docker rmi test-nginx:v1.0 test-python:v1.0 test-node:v1.0 test-go:v1.0 test-redis:v1.0 test-busybox:v1.0
```
