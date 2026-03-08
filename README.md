# kube-ipfs-image-distributor

This system is an image distribution middleware for Kubernetes that combines a metadata server with P2P layer distribution. It stores shared image metadata in PostgreSQL, keeps image content in IPFS, and lets cluster nodes import layers through the puller path so images can be distributed without relying only on a centralized container registry.
## Architecture

```mermaid
flowchart LR
    U[User / curl] -->|import or build| M
    subgraph M[IPFS Image Distribution Middleware]
        B[builder]
        C[controller]
        P[puller]
    end
    M <-->|metadata| R[(PostgreSQL)]
    M <-->|image data| I[IPFS]
    M -->|import images| D[containerd on node]
    K[Application Pods] -->|run images from| D
```

## Prerequisites
- Ubuntu
- kind: v0.31.0-alpha+c61ae328d3d8cd go1.24.6 linux/amd64
- kubectl
  - Client Version: v1.34.2
  - Kustomize Version: v5.7.1
  - Server Version: v1.34.0
- docker engine: 29.1.3
- image-puller runtime: containerd (`ctr` via `/run/containerd/containerd.sock`)

## How to run
1. install prerequisites
  `docker`, `kind`, and `kubectl` must already be available on the host.
2. start the full system
  ```sh
  chmod +x ./startup.sh
  ./startup.sh
  ```
3. if you rebuild images later, reload and restart only the affected workloads
  ```sh
  kind load docker-image myrepo/image-builder:latest --name image-p2p
  kind load docker-image myrepo/image-controller:latest --name image-p2p
  kind load docker-image myrepo/image-puller:latest --name image-p2p
  kubectl rollout restart deployment/image-builder -n image-p2p
  kubectl rollout restart deployment/image-controller -n image-p2p
  kubectl rollout restart daemonset/image-puller -n image-p2p
  ```

## How to use

### 1. Expose the builder API to your local machine
Keep this terminal open:

```sh
kubectl port-forward -n image-p2p svc/image-builder 18080:8080
```

Use a second terminal for the commands below.

### 2. Check system health
```sh
curl http://localhost:18080/api/v1/health | jq
```

### 3. Import an existing image from Docker Hub into the IPFS registry
This will create an async job. The image metadata is stored in PostgreSQL by `image-builder`; the image is not imported into every node automatically.

```sh
curl -X POST http://localhost:18080/api/v1/images/import \
  -H "Content-Type: application/json" \
  -d '{
    "source_image": "nginx:latest",
    "target_image": "nginx:latest",
    "source_type": "docker",
    "pull_policy": "IfNotPresent",
    "insecure": false
  }'
```

Example with job tracking:

```sh
JOB_ID=$(curl -s -X POST http://localhost:18080/api/v1/images/import \
  -H "Content-Type: application/json" \
  -d '{
    "source_image": "nginx:latest",
    "target_image": "nginx:latest",
    "source_type": "docker",
    "pull_policy": "IfNotPresent",
    "insecure": false
  }' | jq -r '.job_id')

curl "http://localhost:18080/api/v1/jobs/${JOB_ID}"
curl "http://localhost:18080/api/v1/jobs/${JOB_ID}/logs"
```

check for whether the image is registed to system (take nginx image we uploaded for example)

```sh
curl -s http://localhost:18080/api/v1/images | jq
curl -s http://localhost:18080/api/v1/images/nginx:latest | jq
```

### 4. Build a new image from a local Dockerfile and context
```sh
tar -czf context.tar.gz index.js package.json Dockerfile

JOB_ID=$(curl -s -X POST http://localhost:18080/api/v1/images/build \
  -F "target_image=myapp:v1.0" \
  -F "dockerfile=@Dockerfile" \
  -F "context=@context.tar.gz" | jq -r '.job_id')

curl "http://localhost:18080/api/v1/jobs/${JOB_ID}"
curl "http://localhost:18080/api/v1/jobs/${JOB_ID}/logs"
```

### 5. Inspect images registered in the system
```sh
curl http://localhost:18080/api/v1/images
curl http://localhost:18080/api/v1/images/nginx:latest
curl http://localhost:18080/api/v1/images/myapp:v1.0
```

### 6. Pull a registered image into a node's containerd manually
The current `image-puller` DaemonSet runs in `idle` mode by default. To actually import an image into the node runtime, execute `puller.sh` inside a puller Pod.

```sh
PULLER_POD=$(kubectl get pods -n image-p2p -l app=image-puller -o jsonpath='{.items[0].metadata.name}')

kubectl exec -n image-p2p "$PULLER_POD" -- /usr/local/bin/puller.sh nginx:latest
```

After the import succeeds, confirm the image exists in the node's containerd:

```sh
kubectl exec -n image-p2p "$PULLER_POD" -- ctr --address /run/containerd/containerd.sock --namespace k8s.io images ls | grep nginx
```

### 7. Key runtime notes
The puller imports images into containerd, not Docker. Registry metadata is shared through PostgreSQL and served to `controller` / `puller` via the `image-builder` API. The default runtime settings are:

```sh
CONTAINERD_ADDRESS=/run/containerd/containerd.sock
CONTAINERD_NAMESPACE=k8s.io
```

Useful status commands:

```sh
kubectl get pods -n image-p2p
kubectl logs -n image-p2p deployment/image-builder
kubectl logs -n image-p2p daemonset/image-puller
curl http://localhost:18080/api/v1/images
```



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
