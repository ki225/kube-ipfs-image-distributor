#!/bin/bash
# Simplest Usage Guide - 3 Steps

cat << 'EOF'

================================================================
     >>> IPFS Image Distributor - Simplified Version
================================================================

Current status:
[OK] IPFS infrastructure deployed (ipfs-system namespace)
[OK] Registry has 2 images
[OK] Controller deployed (ipfs-controller)

═══════════════════════════════════════════════════════════════
現在只需 1 步：部署您的應用！
═══════════════════════════════════════════════════════════════

命令：
  kubectl apply -f myapp-deployment.yaml

監控：
  kubectl get pods -w

查看日誌：
  kubectl logs myapp-test

═══════════════════════════════════════════════════════════════
Core Workflow (Future Use)
═══════════════════════════════════════════════════════════════

[1] Build new Image:
    ./src/builder.sh myapp:v2.0 ./Dockerfile

[2] Deploy to Kubernetes:
    kubectl apply -f myapp-deployment.yaml
    # Controller will auto-preload layers!

[3] (Optional) Manual pull for local testing:
    ./src/puller.sh myapp:v2.0
    docker run myapp:v2.0

═══════════════════════════════════════════════════════════════
Unnecessary Components (Can be deleted)
═══════════════════════════════════════════════════════════════

[X] Snapshotter (Too complex):
   - src/k8s/ipfs-snapshotter.yaml
   - src/go-plugins/

[X] Test scripts:
   - src/test/
   - src/k8s/validate-all.sh

[X] Unused Python modules:
   - src/policy_manager.py

═══════════════════════════════════════════════════════════════
System Architecture (Simplified)
═══════════════════════════════════════════════════════════════

   [builder.sh] ──┐
                  │
                  ├──> [IPFS Nodes] <──> [registry.json]
                  │         ↓
   [puller.sh] ───┤         ↓
                  │    [Controller] ──> Auto-monitor and preload
                  │         ↓
                  └──> [Your App Pod]

Required:
• builder.sh - Upload image
• IPFS nodes - Storage and distribution
• Controller - Auto-preload (deployed [OK])
• Your App - Use image

═══════════════════════════════════════════════════════════════
立即執行
═══════════════════════════════════════════════════════════════

# 部署應用
kubectl apply -f myapp-deployment.yaml

# 在另一個終端監控 Controller（可選）
kubectl logs -n ipfs-system -l app=ipfs-controller -f

# 查看應用狀態
kubectl get pods
kubectl describe pod myapp-test
kubectl logs myapp-test

═══════════════════════════════════════════════════════════════

EOF
