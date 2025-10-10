# 架構圖與實際實作對比分析

## ✅ 符合的部分

### 1. **Build Phase - 智能去重** ✅ 完全符合

#### 流程圖描述：
```
docker save → 解析 manifest.json → 檢查 layer SHA256 → 
已存在? → 記錄現有 CID / 上傳到 IPFS → 更新 Layer Registry → 
生成 Image Manifest → ipfs add manifest
```

#### 實際實作 (`src/builder.sh`)：
```bash
# ✅ 1. docker save
docker save $IMAGE_NAME -o /tmp/image.tar

# ✅ 2. 解析 manifest.json
tar -xf /tmp/image.tar -C /tmp/layers
LAYERS=$(jq -r '.[0].Layers[]' $MANIFEST_FILE)

# ✅ 3. 檢查每個 layer SHA256
for LAYER in $LAYERS; do
    LAYER_SHA=$(sha256sum $LAYER_PATH | awk '{print $1}')
    
    # ✅ 4. 檢查是否已存在於 registry
    EXISTING_CID=$(jq -r --arg sha "$LAYER_SHA" '.layers[$sha] // empty' $REGISTRY_FILE)
    
    if [ -n "$EXISTING_CID" ]; then
        # ✅ 5a. 記錄現有 CID
        echo "[OK] Layer already exists: $EXISTING_CID"
        LAYER_CIDS+=("$EXISTING_CID")
    else
        # ✅ 5b. 上傳到 IPFS
        CID=$(upload_to_ipfs "$LAYER_PATH")
        
        # ✅ 6. 更新 Layer Registry
        jq --arg sha "$LAYER_SHA" --arg cid "$CID" \
           '.layers[$sha] = $cid' $REGISTRY_FILE > /tmp/registry.tmp
    fi
done

# ✅ 7. 生成 Image Manifest
jq -n --arg config "$CONFIG_CID" --argjson layers "$LAYER_JSON" \
  '{schemaVersion: 2, config: $config, layers: $layers}' > /tmp/image-manifest.json

# ✅ 8. 上傳 manifest 到 IPFS
MANIFEST_CID=$(upload_to_ipfs "/tmp/image-manifest.json")
```

**結論：✅ 完全符合流程圖**

---

### 2. **Download Phase - 智能快取** ✅ 完全符合

#### 流程圖描述：
```
解析 image:tag → 查詢 Image Registry → CID → 
ipfs get manifest → 檢查本地快取 → 
Layer 存在? → 跳過下載 / ipfs get layer (並行) → 
組裝完整 image → docker load
```

#### 實際實作 (`src/puller.sh`)：
```bash
# ✅ 1. 查詢 Image Registry → CID
MANIFEST_CID=$(jq -r --arg img "$IMAGE_NAME" '.images[$img] // empty' "$REGISTRY_FILE")

# ✅ 2. ipfs get manifest
download_from_ipfs "$MANIFEST_CID" "$MANIFEST_PATH"

# ✅ 3. 檢查本地快取 & 下載 layers
while read -r layer; do
    CID=$(echo "$layer" | jq -r '.Hash // .')
    LAYER_FILE="$LAYERS_DIR/$NAME"
    
    # ✅ 4. 檢查 layer 是否存在
    if [ -f "$LAYER_FILE" ] && [ -s "$LAYER_FILE" ]; then
        echo "[OK] Layer already exists"  # ✅ 跳過下載
    else
        download_from_ipfs "$CID" "$LAYER_FILE"  # ✅ ipfs get layer
    fi
done < <(jq -c '.layers[]' "$MANIFEST_PATH")

# ✅ 5. 組裝完整 image (重建 Docker format)
# ... 建立 repositories, manifest.json ...

# ✅ 6. docker load
docker load -i "$FINAL_TAR"
```

**結論：✅ 完全符合流程圖**

---

### 3. **Registry 結構** ✅ 符合

#### 流程圖描述：
- Layer Registry: SHA256 → CID 映射
- Image Registry: image:tag → CID 映射
- Popular Layers: 熱門 layer 快取策略

#### 實際實作 (`configs/registry.json`)：
```json
{
  "images": {
    "myapp:v1.0": "QmXxx..."          // ✅ image:tag → CID
  },
  "layers": {
    "sha256:abcd...": "QmYyyy..."     // ✅ SHA256 → CID
  }
}
```

**結論：✅ 核心結構符合（Popular Layers 策略在 Controller 中）**

---

## ⚠️ 部分符合的部分

### 4. **IPFS Network - 分層儲存** ⚠️ 概念符合，實作簡化

#### 流程圖描述：
```
- Base Layers (ubuntu, alpine)
- Common Layers (apt, npm packages)
- App Layers (application code)
- Image Manifests
```

#### 實際實作：
```yaml
# src/k8s/core/ipfs-node.yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: ipfs-node
spec:
  replicas: 3  # ✅ 多節點 IPFS
  template:
    spec:
      containers:
      - name: ipfs
        image: ipfs/kubo:latest
        # ✅ IPFS 自動分層儲存所有上傳內容
```

**說明：**
- ✅ IPFS 自動處理內容的分層儲存
- ✅ CID 確保內容可尋址
- ⚠️ 沒有顯式區分 "Base Layers" vs "App Layers"
- ⚠️ 所有 layer 一視同仁存儲在 IPFS 中

**結論：⚠️ 概念正確，但實作上不需要顯式分類（IPFS 自動處理）**

---

### 5. **Kubernetes Integration** ⚠️ 部分實作

#### 流程圖描述：
```
Control Plane:
- kube-apiserver
- kube-scheduler
- IPFS Image Controller (Custom Controller)

Worker Nodes:
- kubelet
- containerd + IPFS Plugin
- IPFS Daemon
- Local Layer Cache
```

#### 實際實作：

##### ✅ 已實作：
1. **IPFS Image Controller** - `src/IPFSImageController.py`
   ```python
   class IPFSImageController:
       def watch_pods(self):
           """監控 Pod 映像需求並觸發快取預載"""
   ```

2. **IPFS Daemon** - `src/k8s/core/ipfs-node.yaml`
   ```yaml
   kind: StatefulSet
   name: ipfs-node
   replicas: 3
   ```

3. **部署腳本** - `src/k8s/scripts/deploy-all.sh`
   ```bash
   kubectl apply -f namespace.yaml
   kubectl apply -f ipfs-node.yaml
   kubectl apply -f ipfs-controller.yaml
   ```

##### ❌ 未完全實作：
1. **containerd + IPFS Plugin**
   - ⚠️ 有 Go 代碼 (`src/go-plugins/`) 但已被標記為「未使用」
   - ⚠️ 在清理指南中建議刪除
   - ✅ 目前使用 **腳本方式**（`puller.sh`）而非 CRI plugin

2. **IPFS Snapshotter**
   - ⚠️ 有 YAML 定義 (`src/k8s/core/ipfs-snapshotter.yaml`)
   - ⚠️ 但 Go 實作在被刪除的目錄中

**結論：⚠️ 核心功能已實作，但使用腳本而非 CRI Plugin**

---

## ❌ 不符合或缺失的部分

### 6. **DevOps Pipeline** ❌ 未實作

#### 流程圖描述：
```
CI/CD Pipeline → Image Builder → Layer Dedup Scanner → IPFS Publisher
```

#### 實際狀況：
- ❌ 沒有 CI/CD Pipeline 整合
- ✅ 有手動腳本 `src/builder.sh`（可集成到 CI/CD）
- ❌ 沒有自動化的「Layer Dedup Scanner」（去重邏輯在 builder.sh 中）
- ❌ 沒有「IPFS Publisher」服務（直接在 builder.sh 中上傳）

**結論：❌ 概念存在，但沒有獨立服務化**

---

### 7. **Monitoring 監控組件** ❌ 未實作

#### 流程圖描述：
```
- Redis Cache
- Prometheus
- Grafana
- Nginx LB
```

#### 實際狀況：
```bash
$ ls src/k8s/core/
configmap.yaml
ipfs-controller.yaml
ipfs-node.yaml
ipfs-service.yaml
ipfs-snapshotter.yaml
namespace.yaml
```

- ❌ 沒有 Redis
- ❌ 沒有 Prometheus
- ❌ 沒有 Grafana
- ❌ 沒有 Nginx

**結論：❌ 監控組件完全缺失**

---

### 8. **IPFS Network Cluster 細節** ⚠️ 部分符合

#### 流程圖描述：
```
- Bootstrap Nodes (高可用)
- IPFS Gateways (Fallback HTTP)
- DHT (Distributed Hash Table - Layer Discovery)
```

#### 實際實作：
```yaml
# ipfs-node.yaml
kind: StatefulSet
name: ipfs-node
replicas: 3  # ✅ 多個 IPFS 節點

# ipfs-service.yaml
kind: Service
name: ipfs-api
type: ClusterIP
ports:
- port: 5001  # ✅ API endpoint
```

##### ✅ 符合：
- ✅ 多個 IPFS 節點（StatefulSet replicas: 3）
- ✅ IPFS 內建 DHT 功能
- ✅ P2P 同步

##### ⚠️ 部分符合：
- ⚠️ 沒有明確的「Bootstrap Nodes」角色區分
- ⚠️ 沒有專門的「Gateway」節點（雖然每個節點都能當 gateway）
- ⚠️ 沒有 HTTP Fallback 機制

**結論：⚠️ 基本功能符合，但缺少高可用性配置**

---

### 9. **Registry 服務化** ❌ 未實作

#### 流程圖描述：
```
Registry Services:
- Registry Service (registry-service)
- Image Builder (image-builder)
- Layer Registry (JSON in IPFS)
- Image Registry (JSON in IPFS)
```

#### 實際實作：
- ❌ 沒有 `registry-service` 服務
- ❌ 沒有 `image-builder` 服務
- ✅ 有 `registry.json` 文件
- ✅ 功能透過腳本實現

**結論：❌ 沒有服務化，只有腳本**

---

## 📊 總體評估

### 符合度評分

| 組件 | 流程圖描述 | 實際實作 | 符合度 | 說明 |
|-----|----------|---------|-------|-----|
| **Build Phase** | 智能去重 | builder.sh | ✅ 100% | 完全符合 |
| **Download Phase** | 智能快取 | puller.sh | ✅ 100% | 完全符合 |
| **Registry 結構** | SHA256/CID 映射 | registry.json | ✅ 95% | 核心功能符合 |
| **IPFS Network** | 分層儲存 | ipfs-node.yaml | ⚠️ 80% | 概念符合，實作簡化 |
| **K8s Integration** | Controller + Plugin | Controller.py + 腳本 | ⚠️ 70% | 有 Controller，但用腳本代替 Plugin |
| **IPFS Cluster** | Bootstrap + Gateway | StatefulSet | ⚠️ 65% | 基本功能有，但缺高可用配置 |
| **DevOps Pipeline** | CI/CD 整合 | 無 | ❌ 30% | 只有手動腳本 |
| **Registry 服務** | 獨立服務 | 腳本 | ❌ 40% | 功能有，但未服務化 |
| **Monitoring** | Prometheus/Grafana | 無 | ❌ 0% | 完全缺失 |

### 總體符合度：**65-70%**

---

## 🎯 建議修正

### 選項 A：修改架構圖以反映實際實作（推薦）

移除或標記為「未實作」的組件：
- ❌ Monitoring (Redis, Prometheus, Grafana, Nginx)
- ❌ Containerd IPFS Plugin（改為「腳本驅動」）
- ❌ IPFS Snapshotter
- ❌ DevOps Pipeline（標記為「手動/可選」）
- ❌ Registry Service（標記為「文件驅動」）

保留核心組件：
- ✅ builder.sh + puller.sh
- ✅ IPFS Nodes (StatefulSet)
- ✅ IPFS Controller
- ✅ registry.json

---

### 選項 B：補全架構以符合圖示（工作量大）

需要實作：
1. **Monitoring Stack**
   - 部署 Prometheus + Grafana
   - 添加指標收集
   
2. **CRI Plugin**
   - 完成 Go plugin 開發
   - 整合到 containerd
   
3. **服務化 Registry**
   - 建立 registry-service Pod
   - 建立 image-builder Pod
   
4. **CI/CD 整合**
   - 編寫 GitHub Actions / GitLab CI
   - 自動觸發 builder.sh

估計工作量：2-4 週

---

## 🔍 核心差異總結

### 架構圖展示的是「理想的生產級系統」
- 完整的微服務架構
- CRI Plugin 深度整合
- 完整的監控體系
- 自動化 CI/CD

### 實際實作的是「MVP (最小可行產品)」
- 腳本驅動的核心功能
- 手動操作流程
- 基本的 IPFS 整合
- 功能完整但缺少生產級特性

---

## ✅ 推薦：更新架構圖

建議創建兩個版本的架構圖：

### 1. **Current Architecture（當前架構）** - 反映實際實作
```
開發者 → builder.sh → IPFS Nodes → registry.json
                          ↓
Kubernetes → Controller → puller.sh → Docker Runtime
```

### 2. **Target Architecture（目標架構）** - 保留當前複雜圖
```
完整的微服務 + 監控 + CI/CD 整合
（標記為 "Future Roadmap"）
```

這樣可以：
- ✅ 誠實展示當前狀態
- ✅ 保留未來發展願景
- ✅ 避免誤導使用者
- ✅ 清楚說明演進路徑

---

## 📝 建議的 README 修改

在架構圖前加入說明：

```markdown
## 架構說明

### 當前實作 (v1.0 - MVP)
本專案目前實作了**核心的 IPFS 映像分發功能**，使用腳本驅動的方式：
- ✅ 智能去重（builder.sh）
- ✅ IPFS 儲存（IPFS StatefulSet）
- ✅ 映像拉取（puller.sh）
- ✅ K8s Controller（預載優化）

### 規劃中功能 (v2.0 - Production Ready)
未來版本將補全：
- 🔄 CRI Plugin（深度整合 containerd）
- 🔄 監控體系（Prometheus + Grafana）
- 🔄 CI/CD 自動化
- 🔄 服務化 Registry

**下方架構圖展示的是目標架構**，包含規劃中的功能。
```

這樣可以清楚告知使用者當前狀態和未來方向！
