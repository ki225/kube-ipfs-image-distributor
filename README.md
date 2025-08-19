# kube-ipfs-image-distributor

## 📌 專案背景

在 Kubernetes 環境中，容器映像 (container image) 通常透過集中式 Registry（如 Docker Hub、ECR、GCR）進行分發。
然而這種模式存在以下問題：

* **集中瓶頸**：所有節點都必須從同一 Registry 拉取映像，流量大時效能下降。
* **缺乏跨節點快取**：即使同一個 image 在不同 node 上被重複下載，彼此之間無法共享。
* **啟動延遲**：當多個 Pod 同時啟動時，registry 壓力過大，導致 Pod 啟動延遲。

為了解決這些問題，本專案利用 **IPFS (InterPlanetary File System)** 提供去中心化的映像快取與分發，確保：

* **分散式下載**：多節點可互相交換映像層（layers）。
* **一致性驗證**：CID（內容可尋址 ID）保證映像層完整性。
* **整合 Kubernetes**：由 kubelet/containerd 觸發映像需求，自動透過 IPFS 獲取。



## 🚀 專案用途

* 在 **Kubernetes 叢集**中，透過 IPFS 加速容器映像的分發。
* 避免單一 registry 壓力，提升多節點啟動效率。
* 作為概念驗證 (PoC)，展示 **分散式快取 + 順序控制 (manifest.json)** 的可行性。



## 🔄 流程圖

```mermaid
flowchart TB
    subgraph Build["Build Phase (build.sh)"]
        D1["Dockerfile 指令 → Layers"] --> D2["docker save"]
        D2 --> D3["ipfs add (每個 layer, config)"]
        D3 --> D4["生成 manifest.json\n 記錄 layers 順序 + CID"]
    end

    subgraph IPFS["去中心化儲存 (IPFS Network)"]
        I1["Layer 1 CID"]
        I2["Layer 2 CID"]
        I3["Layer 3 CID"]
        I4["manifest.json CID"]
    end

    subgraph Download["Download Phase (download.sh / K8s Node)"]
        K1["取得 manifest.json (CID)"]
        K1 --> K2["讀取順序: [L1, L2, L3]"]
        K2 --> K3["依序 ipfs get L1 → L2 → L3"]
        K3 --> K4["docker load → 還原完整 Image"]
    end

    D3 --> I1 & I2 & I3
    D4 --> I4
    I1 & I2 & I3 & I4 --> K1
```

---

## 🏗 架構圖

```mermaid
flowchart TB
    subgraph K8s["Kubernetes Control Plane + Node"]
        U[使用者\nkubectl apply -f deployment.yaml] --> API[kube-apiserver]
        API --> SCHED[kube-scheduler]
        SCHED --> KUBELET[Kubelet Node]
        KUBELET --> RUNTIME[Container Runtime\ncontainerd / Docker]
    end

    subgraph IPFS["IPFS Network  P2P Storage"]
        PEER1[IPFS Peer Node-1]
        PEER2[IPFS Peer Node-2]
        PEER3[IPFS Peer Node-3]
    end

    RUNTIME -->|需要 image layers| PULLER[download.sh / Puller Pod]
    PULLER -->|查詢 manifest.json CID| PEER1
    PULLER -->|bitswap/快取| PEER2
    PULLER -->|bitswap/快取| PEER3
    PULLER -->|docker load / ctr import| RUNTIME
```

---

## ⚙️ 使用方法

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

