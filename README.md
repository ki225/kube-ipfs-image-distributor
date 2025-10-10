# kube-ipfs-image-distributor

## 專案背景

在 Kubernetes 環境中，容器映像 (container image) 通常透過集中式 Registry（如 Docker Hub、ECR、GCR）進行分發。
然而這種模式存在以下問題：

* **集中瓶頸**：所有節點都必須從同一 Registry 拉取映像，流量大時效能下降。
* **缺乏跨節點快取**：即使同一個 image 在不同 node 上被重複下載，彼此之間無法共享。
* **啟動延遲**：當多個 Pod 同時啟動時，registry 壓力過大，導致 Pod 啟動延遲。

| 特性         | 集中式 Registry (e.g. Docker Hub, ECR) | 分散式 IPFS (本專案方式)                      |
| ---------- | ----------------------------------- | ------------------------------------- |
| **下載模式**   | 所有節點都連到同一 registry 拉取               | 節點之間可 P2P 傳遞 layers                   |
| **快取機制**   | 僅限本機快取                              | 多節點共享快取，自動分發                          |
| **效能瓶頸**   | registry 容量 / 頻寬受限，流量大時延遲高          | 第一次下載慢，但之後靠 P2P 加速                    |
| **一致性驗證**  | 透過 registry metadata                | IPFS CID 天然保證內容完整性                    |
| **高可用性**   | 需要設置鏡像站或多區部署                        | 任一節點都能成為種子，天然高可用                      |
| **K8s 整合** | 原生支援 `imagePullPolicy`              | 需透過 manifest.json + Puller/CRI plugin |
| **安全性**    | 依賴 registry ACL / IAM               | 內容可驗證，但需額外做權限控管                       |


為了解決這些問題，本專案利用 **IPFS (InterPlanetary File System)** 提供去中心化的映像快取與分發，確保：

* **分散式下載**：多節點可互相交換映像層（layers）。
* **一致性驗證**：CID（內容可尋址 ID）保證映像層完整性。
* **整合 Kubernetes**：由 kubelet/containerd 觸發映像需求，自動透過 IPFS 獲取。



## 專案簡介
一個基於 IPFS 的 Kubernetes 容器映像去中心化分發系統，提供高效、可靠且經濟的映像快取與分發解決方案。特色:


- **去中心化儲存**: 基於 IPFS 網路，無單點故障風險
- **智能去重**: 自動識別相同 layers，避免重複儲存和傳輸
- **分層快取**: 熱門 base layers 優先快取，提升拉取速度
- **無縫整合**: 與 Kubernetes 和 containerd 深度整合
- **容錯機制**: 多重 fallback 策略確保高可用性
- **成本優化**: 大幅減少帶寬使用和儲存成本

## 架構概覽

### 當前實作 (MVP - 功能完整版本)

本專案實作了**核心的 IPFS 映像分發功能**，使用腳本驅動的方式：
- ✅ 智能去重上傳（builder.sh）
- ✅ IPFS 分散式儲存（IPFS StatefulSet）
- ✅ 映像拉取重建（puller.sh）
- ✅ Kubernetes Controller（預載優化）

```
┌─────────────────┐    ┌──────────────────┐    ┌─────────────────┐
│   開發者本機      │───▶│   IPFS Network   │◀──▶│ Kubernetes Node │
│                 │    │                  │    │                 │
│ ┌─────────────┐ │    │ ┌──────────────┐ │    │ ┌─────────────┐ │
│ │ builder.sh  │ │    │ │ DHT + P2P    │ │    │ │ puller.sh + │ │
│ │ 智能去重上傳  │ │    │ │   Storage    │ │    │ │ Docker Load │ │
│ └─────────────┘ │    │ └──────────────┘ │    │ └─────────────┘ │
└─────────────────┘    └──────────────────┘    └─────────────────┘
```
---

## 使用流程簡介

### 完整工作流程

```mermaid
sequenceDiagram
    participant Dev as 開發者
    participant Builder as builder.sh
    participant Registry as registry.json
    participant IPFS as IPFS Network
    participant K8s as Kubernetes
    participant Puller as puller.sh
    participant Docker as Docker Runtime

    Note over Dev,Docker: 階段 1: 建立並上傳映像
    Dev->>Builder: ./builder.sh myapp:v1.0 ./Dockerfile
    Builder->>Builder: docker build 建立映像
    Builder->>Builder: docker save 儲存為 tar
    Builder->>Builder: 解析 manifest.json
    
    loop 每個 Layer
        Builder->>Registry: 檢查 Layer SHA256 是否存在
        alt Layer 已存在
            Registry-->>Builder: 返回現有 CID
            Note over Builder: 跳過上傳（去重）
        else Layer 不存在
            Builder->>IPFS: 上傳 Layer
            IPFS-->>Builder: 返回新 CID
            Builder->>Registry: 記錄 SHA256 → CID 映射
        end
    end
    
    Builder->>IPFS: 上傳 Config
    Builder->>IPFS: 上傳 Image Manifest
    IPFS-->>Builder: 返回 Manifest CID
    Builder->>Registry: 記錄 myapp:v1.0 → CID
    Builder-->>Dev: ✅ 上傳完成

    Note over Dev,Docker: 階段 2: 在 K8s 節點拉取映像
    Dev->>K8s: kubectl apply -f deployment.yaml
    K8s->>Puller: ./puller.sh myapp:v1.0
    Puller->>Registry: 查詢 myapp:v1.0 的 CID
    Registry-->>Puller: 返回 Manifest CID
    Puller->>IPFS: 下載 Manifest
    IPFS-->>Puller: 返回 Layer 列表 + Config
    
    loop 每個 Layer
        Puller->>Puller: 檢查本地是否已有此 Layer
        alt 本地已存在
            Note over Puller: 跳過下載（快取命中）
        else 本地不存在
            Puller->>IPFS: 下載 Layer (P2P)
            IPFS-->>Puller: 返回 Layer 資料
        end
    end
    
    Puller->>Puller: 重建 Docker tar 格式
    Puller->>Docker: docker load
    Docker-->>Puller: ✅ 映像載入成功
    Puller-->>K8s: 映像就緒
    K8s->>Docker: 啟動容器
```

### 三步驟快速開始

```mermaid
graph LR
    A[步驟 1<br/>建立映像] -->|builder.sh| B[步驟 2<br/>上傳 IPFS]
    B -->|自動去重| C[步驟 3<br/>拉取部署]
    C -->|puller.sh| D[容器運行]
    
    style A fill:#e3f2fd
    style B fill:#fff3e0
    style C fill:#e8f5e9
    style D fill:#f3e5f5
```

---

## [FLOW] 流程圖

```mermaid
flowchart TB
    subgraph Build["Build Phase - 智能去重"]
        B1["docker save image"] --> B2["解析 manifest.json"]
        B2 --> B3["檢查每個 layer SHA256"]
        B3 --> B4{Layer 已存在於<br/>IPFS Registry?}
        B4 -->|存在| B5["記錄現有 CID"]
        B4 -->|不存在| B6["ipfs add layer"]
        B6 --> B7["更新 Layer Registry"]
        B5 --> B8["生成 Image Manifest"]
        B7 --> B8
        B8 --> B9["ipfs add manifest → Image CID"]
    end

    subgraph Registry["去中心化 Registry (IPNS)"]
        R1["Layer Registry<br/>SHA256 → CID 映射"]
        R2["Image Registry<br/>image:tag → CID 映射"]
        R3["Popular Layers<br/>熱門 layer 快取策略"]
    end

    subgraph IPFS["IPFS Network - 分層儲存"]
        I1["Base Layers<br/>(ubuntu, alpine)"]
        I2["Common Layers<br/>(apt, npm packages)"]
        I3["App Layers<br/>(application code)"]
        I4["Image Manifests"]
    end

    subgraph Download["Download Phase - 智能快取"]
        D1["解析 image:tag"] --> D2["查詢 Image Registry → CID"]
        D2 --> D3["ipfs get manifest"]
        D3 --> D4["檢查本地快取"]
        D4 --> D5{Layer 存在?}
        D5 -->|存在| D6["跳過下載"]
        D5 -->|不存在| D7["ipfs get layer<br/>(並行下載)"]
        D6 --> D8["組裝完整 image"]
        D7 --> D8
        D8 --> D9["docker load"]
    end

    B7 --> R1
    B9 --> R2
    R1 & R2 --> D2
    I1 & I2 & I3 & I4 --> D3
```

---

## [ARCH] 當前架構圖

```mermaid
flowchart TB
    subgraph Developer["開發者環境"]
        DEV[開發者]
        BUILD_SCRIPT[builder.sh<br/>智能去重上傳]
        DEV -->|1. 執行建立腳本| BUILD_SCRIPT
    end

    subgraph Control["Kubernetes Control Plane"]
        API[kube-apiserver]
        SCHED[kube-scheduler] 
        CONTROLLER[IPFS Image Controller<br/>監控 & 預載優化]
        API --> SCHED
        API --> CONTROLLER
    end

    subgraph Node1["Worker Node 1"]
        KUBELET1[kubelet]
        DOCKER1[Docker Runtime]
        PULLER1[puller.sh<br/>映像拉取腳本]
        IPFS1[IPFS Daemon]
        CACHE1[Local Layer Cache]
        
        KUBELET1 --> PULLER1
        PULLER1 --> IPFS1
        PULLER1 --> DOCKER1
        IPFS1 --> CACHE1
    end

    subgraph Node2["Worker Node 2"]
        KUBELET2[kubelet]
        DOCKER2[Docker Runtime]
        PULLER2[puller.sh<br/>映像拉取腳本]
        IPFS2[IPFS Daemon]
        CACHE2[Local Layer Cache]
        
        KUBELET2 --> PULLER2
        PULLER2 --> IPFS2
        PULLER2 --> DOCKER2
        IPFS2 --> CACHE2
    end

    subgraph IPFS_NET["IPFS Network Cluster"]
        IPFS_BOOT[IPFS Bootstrap Nodes<br/>StatefulSet]
        DHT[Distributed Hash Table<br/>內容發現 & 路由]
        STORAGE[分散式儲存<br/>Layers + Manifests]
        
        IPFS_BOOT --> DHT
        DHT --> STORAGE
    end

    subgraph Registry["Registry (去中心化)"]
        REG_FILE[registry.json<br/>映像/層索引]
        LAYER_MAP[Layer Registry<br/>SHA256 → CID]
        IMAGE_MAP[Image Registry<br/>image:tag → CID]
        
        REG_FILE --> LAYER_MAP
        REG_FILE --> IMAGE_MAP
    end

    %% Data Flow - Build Phase
    BUILD_SCRIPT -->|2. 檢查去重| REG_FILE
    BUILD_SCRIPT -->|3. 上傳 Layers| IPFS_BOOT
    BUILD_SCRIPT -->|4. 更新索引| REG_FILE
    
    %% Data Flow - K8s Integration
    CONTROLLER -->|監控映像需求| SCHED
    CONTROLLER -->|觸發預載| PULLER1
    CONTROLLER -->|觸發預載| PULLER2
    SCHED -->|調度 Pod| KUBELET1
    SCHED -->|調度 Pod| KUBELET2
    
    %% Data Flow - Pull Phase
    PULLER1 -->|查詢映像 CID| REG_FILE
    PULLER2 -->|查詢映像 CID| REG_FILE
    
    %% IPFS Network
    IPFS1 <-->|P2P 同步| IPFS2
    IPFS1 <-->|連接| IPFS_BOOT
    IPFS2 <-->|連接| IPFS_BOOT
    IPFS_BOOT --> STORAGE
    
    IPFS1 -->|拉取內容| STORAGE
    IPFS2 -->|拉取內容| STORAGE

    %% Styling
    classDef devStyle fill:#e3f2fd,stroke:#1976d2,stroke-width:2px
    classDef ipfsStyle fill:#fff3e0,stroke:#f57c00,stroke-width:2px
    classDef k8sStyle fill:#f3e5f5,stroke:#7b1fa2,stroke-width:2px
    classDef registryStyle fill:#e8f5e9,stroke:#388e3c,stroke-width:2px
    
    class DEV,BUILD_SCRIPT devStyle
    class IPFS1,IPFS2,IPFS_BOOT,DHT,STORAGE ipfsStyle
    class KUBELET1,KUBELET2,PULLER1,PULLER2,DOCKER1,DOCKER2,CONTROLLER k8sStyle
    class REG_FILE,LAYER_MAP,IMAGE_MAP registryStyle
```

### 架構說明

#### 核心組件

1. **開發者環境**
   - `builder.sh`: 智能去重上傳腳本，自動檢查並跳過已存在的 layers
   
2. **IPFS Network**
   - Bootstrap Nodes: 3 個 StatefulSet Pods，提供穩定的 IPFS 網絡入口
   - DHT: 分散式雜湊表，用於內容發現和路由
   - Storage: 去中心化儲存所有 layers 和 manifests

3. **Registry (去中心化)**
   - `registry.json`: 本地索引文件
   - Layer Registry: SHA256 → CID 映射，實現層去重
   - Image Registry: image:tag → CID 映射

4. **Kubernetes 整合**
   - IPFS Image Controller: 監控 Pod 映像需求，觸發預載
   - `puller.sh`: 在每個 Worker Node 上運行，從 IPFS 拉取並重建映像

#### 資料流

**上傳階段 (Build Phase)**:
```
開發者 → builder.sh → 檢查 registry.json (去重) → 
上傳到 IPFS → 更新 registry.json
```

**下載階段 (Pull Phase)**:
```
Kubernetes 調度 → puller.sh → 查詢 registry.json → 
從 IPFS 拉取 (P2P) → 重建映像 → docker load
```

---

## 舊架構圖（包含未實作功能）

<details>
<summary>點擊展開：展示完整的目標架構（包含 CI/CD、監控、CRI Plugin 等規劃中功能）</summary>

```mermaid
flowchart TB
    subgraph DevOps["DevOps Pipeline"]
        CI["CI/CD Pipeline"] --> BUILD["Image Builder"]
        BUILD --> SCAN["Layer Dedup Scanner"]
        SCAN --> PUSH["IPFS Publisher"]
    end

    subgraph Control["Control Plane"]
        API["kube-apiserver"]
        SCHED["kube-scheduler"] 
        CONTROLLER["IPFS Image Controller<br/>(Custom Controller)"]
        API --> SCHED
        API --> CONTROLLER
    end

    subgraph Node1["Worker Node 1"]
        KUBELET1["kubelet"]
        RUNTIME1["containerd + IPFS Plugin"]
        IPFS1["IPFS Daemon"]
        CACHE1["Local Layer Cache<br/>(SSD/Memory)"]
        
        KUBELET1 --> RUNTIME1
        RUNTIME1 --> IPFS1
        IPFS1 --> CACHE1
    end

    subgraph Node2["Worker Node 2"]
        KUBELET2["kubelet"]
        RUNTIME2["containerd + IPFS Plugin"]
        IPFS2["IPFS Daemon"]
        CACHE2["Local Layer Cache<br/>(SSD/Memory)"]
        
        KUBELET2 --> RUNTIME2
        RUNTIME2 --> IPFS2
        IPFS2 --> CACHE2
    end

    subgraph IPFS_NET["IPFS Network Cluster"]
        BOOTSTRAP["Bootstrap Nodes<br/>(高可用)"]
        GATEWAY["IPFS Gateways<br/>(Fallback HTTP)"]
        DHT["Distributed Hash Table<br/>(Layer Discovery)"]
    end

    subgraph Registry["Decentralized Registry"]
        IPNS["IPNS Records<br/>(Mutable Pointers)"]
        META["Metadata Service<br/>(Layer → CID)"]
        POLICY["Cache Policy<br/>(熱門 Layer 管理)"]
    end

    %% Data Flow
    PUSH --> IPNS
    PUSH --> DHT
    CONTROLLER -->|監控 Image 需求| POLICY
    SCHED -->|Pod 調度| KUBELET1
    SCHED -->|Pod 調度| KUBELET2
    
    RUNTIME1 -->|查詢 layer| META
    RUNTIME2 -->|查詢 layer| META
    
    IPFS1 <-->|P2P sync| IPFS2
    IPFS1 <-->|Bootstrap| BOOTSTRAP
    IPFS2 <-->|Bootstrap| BOOTSTRAP
    
    IPFS1 -->|Fallback| GATEWAY
    IPFS2 -->|Fallback| GATEWAY

    %% Styling
    classDef ipfsNode fill:#e1f5fe
    classDef k8sNode fill:#f3e5f5
    classDef registry fill:#fff3e0
    
    class IPFS1,IPFS2,BOOTSTRAP,GATEWAY,DHT ipfsNode
    class KUBELET1,KUBELET2,RUNTIME1,RUNTIME2 k8sNode
    class IPNS,META,POLICY registry
```

**注意**: 此架構圖展示的是完整的生產級系統，包含以下**規劃中**的功能：
- CI/CD Pipeline 自動化
- Containerd CRI Plugin 深度整合
- Prometheus + Grafana 監控
- Redis 快取協調
- Nginx 負載均衡

當前 MVP 版本專注於核心的 IPFS 分發功能，使用腳本驅動的方式實現。

</details>

---

## 第三方架構圖參考

![alt text](image.png)---

## 簡化架構對比

### 實際實作（當前）

```mermaid
graph TB
    DEV[開發者] -->|builder.sh| IPFS[IPFS Network<br/>3 Nodes]
    IPFS -->|registry.json| REG[Registry Index]
    K8S[Kubernetes] -->|puller.sh| IPFS
    IPFS -->|docker load| NODES[Worker Nodes]
    
    style DEV fill:#e3f2fd
    style IPFS fill:#fff3e0
    style REG fill:#e8f5e9
    style K8S fill:#f3e5f5
    style NODES fill:#fce4ec
```

**核心特色**：
- ✅ 腳本驅動，易於理解和維護
- ✅ 智能去重，節省儲存空間
- ✅ P2P 分發，提升下載速度
- ✅ 無需修改 containerd

---

## [USAGE] 使用方法

### 環境準備
確認是否安裝好
```
./quickstart.sh
```
### 編譯 go 插件
```
make build-containerd
```

### 在根目錄建立 Dockerfile


### 上傳到 IPFS
```
export IPFS_API="http://localhost:5001"
export REGISTRY_FILE="./configs/registry.json"

./src/builder.sh myapp:v1.0 ./Dockerfile
```


### 1. 建立並上傳映像

```bash
./build.sh myapp latest
```

* `build.sh` 會：

  * 使用 Dockerfile 建立映像
  * 拆解成 layers + config
  * 上傳至 IPFS，得到各自 CID
  * 生成 `manifest.json` 並上傳 IPFS → 回傳 manifest CID

輸出範例：

```
[INFO] Layer sha256:abcd... → CID Qm123...
[INFO] Config → CID Qm456...
[INFO] Manifest uploaded → CID Qm789...
```

---

### 2. 在 Kubernetes Node 拉取映像

```bash
./download.sh Qm789...
```

* `download.sh` 會：

  * 從 IPFS 取得 `manifest.json`
  * 依照順序下載各 layer
  * 使用 `docker load` 匯入本地 runtime

確認映像：

```bash
docker images | grep myapp
```

---

### 3. 在 Kubernetes 部署

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: myapp
spec:
  containers:
    - name: myapp
      image: myapp:latest
```

```bash
kubectl apply -f pod.yaml
```

Kubelet 會自動要求 runtime 使用已下載的映像，若未預先下載，可由 Puller Pod 自動觸發 `download.sh` 流程。

