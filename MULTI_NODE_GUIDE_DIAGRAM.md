# MULTI_NODE_GUIDE.md 說明圖表

## 檔案目的概覽

```mermaid
mindmap
  root((MULTI_NODE_GUIDE.md))
    目的
      解決單節點限制
      提供多節點測試指南
      展示分散式效果
    內容
      為什麼需要多節點
      如何設置集群
      測試場景範例
      故障排除
    受眾
      開發者
      測試人員
      架構師
```

---

## 單節點 vs 多節點比較

```mermaid
graph LR
    subgraph 單節點限制
        A1[❌ 無法測試跨節點分發]
        A2[❌ 無法驗證 P2P 效果]
        A3[❌ 無法測試層共享]
        A4[❌ 無法測試容錯]
    end
    
    subgraph 多節點優勢
        B1[✅ 真實分散式環境]
        B2[✅ P2P 網絡傳輸]
        B3[✅ 跨節點層去重]
        B4[✅ 分散式容錯]
    end
    
    A1 -.解決.-> B1
    A2 -.解決.-> B2
    A3 -.解決.-> B3
    A4 -.解決.-> B4
```

---

## 文件結構流程

```mermaid
flowchart TD
    Start([開始閱讀 MULTI_NODE_GUIDE.md]) --> Problem[為什麼需要多節點？]
    
    Problem --> Limitation[單節點限制說明]
    Problem --> Advantage[多節點優勢說明]
    
    Limitation --> Setup[如何設置多節點集群]
    Advantage --> Setup
    
    Setup --> Method1[方法 1: 自動化腳本]
    Setup --> Method2[方法 2: 手動創建]
    
    Method1 --> Topology[集群拓撲圖]
    Method2 --> Topology
    
    Topology --> Scenarios[5 種測試場景]
    
    Scenarios --> S1[場景 1: 基礎跨節點測試]
    Scenarios --> S2[場景 2: 多副本並行拉取]
    Scenarios --> S3[場景 3: 層共享效果]
    Scenarios --> S4[場景 4: IPFS Swarm 網絡]
    Scenarios --> S5[場景 5: 節點故障容錯]
    
    S1 --> Compare[性能比較]
    S2 --> Compare
    S3 --> Compare
    S4 --> Compare
    S5 --> Compare
    
    Compare --> Verify[驗證多節點效果]
    Verify --> BestPractice[最佳實踐]
    BestPractice --> Troubleshoot[故障排除]
    Troubleshoot --> End([完成測試])
```

---

## 多節點集群架構

```mermaid
graph TB
    subgraph K8s[Kubernetes 多節點集群]
        subgraph CP[Control Plane]
            CP_IPFS[IPFS Pod]
            CP_APP[App Pod]
        end
        
        subgraph W1[Worker 1]
            W1_IPFS[IPFS Pod]
            W1_APP[App Pod]
        end
        
        subgraph W2[Worker 2]
            W2_IPFS[IPFS Pod]
            W2_APP[App Pod]
        end
        
        subgraph W3[Worker 3]
            W3_IPFS[IPFS Pod]
            W3_APP[App Pod]
        end
    end
    
    CP_IPFS <-->|P2P Swarm| W1_IPFS
    CP_IPFS <-->|P2P Swarm| W2_IPFS
    CP_IPFS <-->|P2P Swarm| W3_IPFS
    W1_IPFS <-->|P2P Swarm| W2_IPFS
    W2_IPFS <-->|P2P Swarm| W3_IPFS
    W3_IPFS <-->|P2P Swarm| W1_IPFS
    
    CP_APP -.拉取映像.-> CP_IPFS
    W1_APP -.拉取映像.-> W1_IPFS
    W2_APP -.拉取映像.-> W2_IPFS
    W3_APP -.拉取映像.-> W3_IPFS
    
    style CP fill:#e1f5ff
    style W1 fill:#fff4e1
    style W2 fill:#fff4e1
    style W3 fill:#fff4e1
```

---

## 測試場景詳解

```mermaid
flowchart LR
    subgraph 場景1[場景 1: 基礎跨節點]
        S1_1[構建映像] --> S1_2[載入到所有節點]
        S1_2 --> S1_3[在不同節點創建 Pod]
        S1_3 --> S1_4[檢查 Pod 分佈]
    end
    
    subgraph 場景2[場景 2: 多副本並行]
        S2_1[構建映像] --> S2_2[創建 4 副本 Deployment]
        S2_2 --> S2_3[觀察並行啟動速度]
    end
    
    subgraph 場景3[場景 3: 層共享]
        S3_1[構建共享基礎層映像] --> S3_2[檢查層去重比例]
        S3_2 --> S3_3[跨節點部署]
        S3_3 --> S3_4[驗證 IPFS 層共享]
    end
    
    subgraph 場景4[場景 4: Swarm 網絡]
        S4_1[查看 IPFS 節點] --> S4_2[檢查對等連接]
        S4_2 --> S4_3[測試內容路由]
        S4_3 --> S4_4[檢查層分發狀態]
    end
    
    subgraph 場景5[場景 5: 故障容錯]
        S5_1[部署多副本應用] --> S5_2[模擬節點故障]
        S5_2 --> S5_3[觀察 Pod 重新調度]
        S5_3 --> S5_4[恢復節點]
        S5_4 --> S5_5[驗證網絡恢復]
    end
    
    場景1 --> Result[驗證分散式效果]
    場景2 --> Result
    場景3 --> Result
    場景4 --> Result
    場景5 --> Result
```

---

## 層共享機制（場景 3）

```mermaid
sequenceDiagram
    participant Builder as Builder<br/>(src/builder.sh)
    participant Registry as Registry<br/>(registry.json)
    participant IPFS_W1 as IPFS Worker 1
    participant IPFS_W2 as IPFS Worker 2
    participant Pod_W1 as App Pod<br/>(Worker 1)
    participant Pod_W2 as App Pod<br/>(Worker 2)
    
    Note over Builder,Registry: 構建階段
    Builder->>Builder: 構建 base-app:v1.0<br/>(Alpine 基礎層)
    Builder->>IPFS_W1: 上傳層 A (Alpine)
    Builder->>Registry: 記錄層 A 的 CID
    
    Builder->>Builder: 構建 shared-app:v1.0<br/>(使用相同 Alpine)
    Builder->>Registry: 檢查層 A 已存在
    Note over Builder: 跳過上傳，重用 CID
    Builder->>Registry: 記錄 shared-app 映像
    
    Note over Pod_W1,IPFS_W2: 部署階段
    Pod_W1->>IPFS_W1: 請求 base-app:v1.0
    IPFS_W1->>Registry: 查詢映像 CID
    IPFS_W1->>IPFS_W1: 下載層 A
    IPFS_W1-->>Pod_W1: 提供映像
    
    Pod_W2->>IPFS_W2: 請求 shared-app:v1.0
    IPFS_W2->>Registry: 查詢映像 CID
    IPFS_W2->>IPFS_W1: 從 Worker 1 獲取層 A<br/>(P2P 層共享)
    Note over IPFS_W2: 不需要重新下載！
    IPFS_W2-->>Pod_W2: 提供映像
```

---

## 故障容錯流程（場景 5）

```mermaid
stateDiagram-v2
    [*] --> Normal: 部署 3 副本應用
    
    Normal --> NodeFault: 暫停 Worker 1
    state NodeFault {
        [*] --> Detecting: K8s 檢測節點故障
        Detecting --> Evicting: 驅逐 Worker 1 上的 Pod
        Evicting --> Rescheduling: 重新調度到其他節點
    }
    
    NodeFault --> Degraded: 應用運行在 Worker 2,3
    
    Degraded --> Recovery: 恢復 Worker 1
    state Recovery {
        [*] --> NodeReady: Worker 1 重新就緒
        NodeReady --> IPFSReconnect: IPFS 重新連接 Swarm
        IPFSReconnect --> DataSync: 數據同步
    }
    
    Recovery --> Normal: 集群完全恢復
    Normal --> [*]
    
    note right of NodeFault
        Pod 會自動遷移到
        健康節點
    end note
    
    note right of Recovery
        IPFS P2P 網絡
        自動恢復連接
    end note
```

---

## 設置方法對比

```mermaid
graph TD
    Start{選擇設置方法}
    
    Start -->|推薦| Auto[方法 1: 自動化腳本]
    Start -->|手動控制| Manual[方法 2: 手動創建]
    
    Auto --> A1[執行 setup-multi-node-cluster.sh]
    A1 --> A2[自動檢查先決條件]
    A2 --> A3[創建 4 節點集群]
    A3 --> A4[配置網絡和端口]
    A4 --> A5[可選：自動部署 IPFS]
    A5 --> Done[集群就緒]
    
    Manual --> M1[執行 kind create cluster]
    M1 --> M2[手動驗證節點]
    M2 --> M3[等待節點就緒]
    M3 --> M4[手動部署 IPFS]
    M4 --> Done
    
    style Auto fill:#90EE90
    style Manual fill:#FFD700
    style Done fill:#87CEEB
```

---

## 驗證檢查清單

```mermaid
flowchart TD
    Start([開始驗證]) --> Check1{1. 檢查節點分佈}
    
    Check1 --> C1_1[kubectl get nodes]
    C1_1 --> C1_2[kubectl get pods -A -o wide]
    C1_2 --> Check2{2. 驗證 IPFS 網絡}
    
    Check2 --> C2_1[檢查 IPFS 對等連接]
    C2_1 --> C2_2[檢查 IPFS ID]
    C2_2 --> Check3{3. 測試層共享}
    
    Check3 --> C3_1[在 Worker 1 上傳測試文件]
    C3_1 --> C3_2[在 Worker 2 驗證可訪問性]
    C3_2 --> AllGood{所有檢查通過？}
    
    AllGood -->|是| Success([✅ 多節點集群運作正常])
    AllGood -->|否| Troubleshoot[參考故障排除章節]
    Troubleshoot --> Fix[修復問題]
    Fix --> Check1
    
    style Success fill:#90EE90
    style Troubleshoot fill:#FFB6C1
```

---

## 性能提升說明

```mermaid
graph LR
    subgraph Single[單節點性能]
        S1[映像分發: 基準速度]
        S2[層去重: 僅本地]
        S3[容錯: 無]
        S4[真實性: 低]
    end
    
    subgraph Multi[多節點性能 - 4節點]
        M1[映像分發: 2-3x 更快<br/>並行 P2P]
        M2[層去重: 全局去重<br/>跨節點共享]
        M3[容錯: 高<br/>P2P 備份]
        M4[真實性: 高<br/>類似生產環境]
    end
    
    S1 -.提升.-> M1
    S2 -.提升.-> M2
    S3 -.提升.-> M3
    S4 -.提升.-> M4
    
    M1 --> Benefit[分散式優勢]
    M2 --> Benefit
    M3 --> Benefit
    M4 --> Benefit
    
    style Single fill:#FFE4E1
    style Multi fill:#E1FFE4
    style Benefit fill:#E1E4FF
```

---

## 文件使用者旅程

```mermaid
journey
    title 使用者閱讀 MULTI_NODE_GUIDE.md 的旅程
    section 理解問題
      閱讀單節點限制: 3: 開發者
      了解多節點優勢: 5: 開發者
    section 設置環境
      選擇設置方法: 4: 開發者
      執行自動化腳本: 5: 開發者
      驗證集群狀態: 4: 開發者
    section 執行測試
      場景 1 - 基礎測試: 5: 開發者
      場景 2 - 並行拉取: 5: 開發者
      場景 3 - 層共享: 5: 開發者
      場景 4 - Swarm 網絡: 4: 開發者
      場景 5 - 故障容錯: 5: 開發者
    section 驗證結果
      檢查節點分佈: 4: 開發者
      驗證 IPFS 網絡: 4: 開發者
      測試層共享: 5: 開發者
    section 最佳化
      應用最佳實踐: 5: 開發者
      處理故障問題: 3: 開發者
```

---

## 總結：這個文件的作用

```mermaid
mindmap
  root((MULTI_NODE_GUIDE.md<br/>核心價值))
    教育目的
      解釋為何需要多節點
      單節點局限性
      多節點優勢
    實作指南
      2種設置方法
      詳細步驟說明
      命令範例
    測試指導
      5個完整場景
      實際命令
      預期結果
    問題解決
      常見問題
      解決方案
      驗證方法
    最佳實踐
      DaemonSet 部署
      節點親和性
      監控建議
```

---

## 關鍵要點

### 這個文件告訴你：

1. **為什麼** - 單節點無法真正測試分散式系統
2. **什麼** - 4 節點集群（1 control-plane + 3 workers）
3. **如何** - 自動化腳本 vs 手動步驟
4. **測試** - 5 種完整的測試場景
5. **驗證** - 如何確認多節點正常運作
6. **優化** - 最佳實踐和故障排除

### 適用對象：

- 🎯 開發者：想測試 IPFS 映像分發系統
- 🧪 測試人員：需要驗證分散式功能
- 🏗️ 架構師：評估生產環境部署

### 核心概念：

```
單節點 = 功能驗證 ✅
多節點 = 真實測試 + 性能評估 + 容錯驗證 🚀
```
