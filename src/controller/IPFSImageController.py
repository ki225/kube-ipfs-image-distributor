#!/usr/bin/env python3
"""
IPFS Image Controller - 監控 Pod 映像需求並觸發快取預載
"""
import json
import time
import os
import requests
from registry_client import RegistryClient
from kubernetes import client, config, watch

class IPFSImageController:
    def __init__(self, registry_api='http://image-builder.image-p2p.svc.cluster.local:8080/api/v1',
                 ipfs_api='http://localhost:5001'):
        self.registry_api = registry_api.rstrip('/')
        self.ipfs_api = ipfs_api
        self.registry = RegistryClient(self.registry_api)
        # 支援多個 IPFS endpoints 以實現高可用性
        self.ipfs_endpoints = [
            ipfs_api,
            'http://ipfs-bootstrap-1:5001',
            'http://ipfs-bootstrap-2:5001',
            'http://ipfs-gateway:8080'
        ]
        self.v1 = None
        
        # 載入 Kubernetes 配置
        try:
            config.load_incluster_config()
        except:
            config.load_kube_config()
        
        self.v1 = client.CoreV1Api()
        
    def load_registry(self):
        """檢查共享 registry API"""
        try:
            payload = self.registry.ping()
            print(f"✅ Registry API reachable: {len(payload.get('items', []))} images")
        except Exception as e:
            print(f"⚠️  Failed to reach registry API: {e}")
    
    def resolve_image(self, image_name):
        """解析映像到 CID"""
        return self.registry.resolve_image(image_name)
    
    def fetch_manifest(self, cid):
        """從 IPFS 獲取 manifest (支援多節點 failover)"""
        last_error = None
        
        for endpoint in self.ipfs_endpoints:
            try:
                url = f"{endpoint}/api/v0/cat?arg={cid}"
                resp = requests.get(url, timeout=10)
                resp.raise_for_status()
                return resp.json()
            except Exception as e:
                last_error = e
                print(f"   ⚠️  Endpoint {endpoint} failed: {e}")
                continue
        
        print(f"❌ All IPFS endpoints failed for CID {cid}: {last_error}")
        return None
    
    def prefetch_layers(self, node_name, layer_cids):
        """在指定節點上預取 layers (支援多節點容錯)"""
        print(f"🚀 Prefetching {len(layer_cids)} layers to node: {node_name}")
        
        for i, cid in enumerate(layer_cids, 1):
            success = False
            for endpoint in self.ipfs_endpoints:
                try:
                    # 觸發 IPFS pin (確保 layer 被快取)
                    url = f"{endpoint}/api/v0/pin/add?arg={cid}"
                    resp = requests.post(url, timeout=30)
                    resp.raise_for_status()
                    print(f"  ✓ [{i}/{len(layer_cids)}] Pinned: {cid[:12]}... via {endpoint}")
                    success = True
                    break
                except Exception as e:
                    print(f"  ⚠️  Endpoint {endpoint} failed for {cid[:12]}: {e}")
                    continue
            
            if not success:
                print(f"  ✗ [{i}/{len(layer_cids)}] All endpoints failed for {cid[:12]}")
    
    def handle_pod_event(self, event_type, pod):
        """處理 Pod 事件"""
        pod_name = pod.metadata.name
        namespace = pod.metadata.namespace
        node_name = pod.spec.node_name
        
        if event_type not in ['ADDED', 'MODIFIED']:
            return
        
        # 只處理 Pending 狀態的 Pod
        if pod.status.phase != 'Pending':
            return
        
        print(f"\n📦 New Pod detected: {namespace}/{pod_name}")
        print(f"   Node: {node_name or 'not assigned'}")
        
        # 提取所有容器映像
        images = set()
        for container in (pod.spec.containers or []):
            images.add(container.image)
        for container in (pod.spec.init_containers or []):
            images.add(container.image)
        
        if not images:
            return
        
        print(f"   Images: {', '.join(images)}")
        
        # 對每個映像進行預取
        for image in images:
            self.prefetch_image(image, node_name)
    
    def prefetch_image(self, image_name, node_name):
        """預取映像到指定節點"""
        print(f"🔍 Resolving image: {image_name}")
        
        # 解析映像
        manifest_cid = self.resolve_image(image_name)
        if not manifest_cid:
            print(f"   ⚠️  Image not found in registry")
            return
        
        print(f"   Manifest CID: {manifest_cid[:12]}...")
        
        # 獲取 manifest
        manifest = self.fetch_manifest(manifest_cid)
        if not manifest:
            return
        
        layer_cids = [
            layer.get('Hash', layer) if isinstance(layer, dict) else layer
            for layer in manifest.get('layers', [])
        ]
        print(f"   Layers: {len(layer_cids)}")
        
        # 預取 layers
        if node_name:
            self.prefetch_layers(node_name, layer_cids)
        else:
            print("   ⚠️  Node not assigned yet, skipping prefetch")
    
    def watch_pods(self):
        """監控所有 Pod 事件"""
        print("👀 Watching for Pod events...")
        
        w = watch.Watch()
        
        while True:
            try:
                for event in w.stream(self.v1.list_pod_for_all_namespaces, timeout_seconds=0):
                    event_type = event['type']
                    pod = event['object']
                    
                    try:
                        self.handle_pod_event(event_type, pod)
                    except Exception as e:
                        print(f"❌ Error handling pod event: {e}")
                        
            except Exception as e:
                print(f"❌ Watch error: {e}")
                print("🔄 Reconnecting in 5 seconds...")
                time.sleep(5)
    
    def run(self):
        """運行 controller"""
        print("🚀 IPFS Image Controller Starting...")
        print(f"   Registry API: {self.registry_api}")
        print(f"   IPFS API: {self.ipfs_api}")
        
        # 載入註冊表
        self.load_registry()
        
        # 定期重新載入註冊表
        import threading
        def reload_registry():
            while True:
                time.sleep(60)  # 每分鐘重新載入
                self.load_registry()
        
        threading.Thread(target=reload_registry, daemon=True).start()
        
        # 開始監控
        self.watch_pods()

def main():
    registry_api = os.getenv('REGISTRY_API', 'http://image-builder.image-p2p.svc.cluster.local:8080/api/v1')
    ipfs_api = os.getenv('IPFS_API', 'http://localhost:5001')
    
    controller = IPFSImageController(registry_api, ipfs_api)
    controller.run()

if __name__ == '__main__':
    main()
