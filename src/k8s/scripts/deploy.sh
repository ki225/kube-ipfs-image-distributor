#!/bin/bash

set -e

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Status markers
CHECK="[OK]"
CROSS="[ERROR]"
WARN="[WARN]"
INFO="[INFO]"
ROCKET=">>>"

echo -e "${BLUE}${ROCKET} IPFS Image Distributor - Kubernetes Deployment${NC}"
echo "=================================================="
echo ""

# Function to print status
print_status() {
    local status=$1
    local message=$2
    case $status in
        "success")
            echo -e "${GREEN}${CHECK} ${message}${NC}"
            ;;
        "error")
            echo -e "${RED}${CROSS} ${message}${NC}"
            ;;
        "warn")
            echo -e "${YELLOW}${WARN} ${message}${NC}"
            ;;
        "info")
            echo -e "${BLUE}${INFO} ${message}${NC}"
            ;;
    esac
}

# Check if kubectl is installed
if ! command -v kubectl &> /dev/null; then
    print_status "error" "kubectl not found. Please install kubectl first."
    exit 1
fi

print_status "success" "kubectl found"

# Check cluster connectivity
if ! kubectl cluster-info &> /dev/null; then
    print_status "error" "Cannot connect to Kubernetes cluster"
    exit 1
fi

print_status "success" "Connected to Kubernetes cluster"
echo ""

# Step 1: Create namespace
print_status "info" "Step 1: Creating namespace..."
kubectl apply -f namespace.yaml
kubectl wait --for=jsonpath='{.status.phase}'=Active namespace/ipfs-system --timeout=30s
print_status "success" "Namespace created"
echo ""

# Step 2: Create ConfigMap
print_status "info" "Step 2: Creating ConfigMap..."
kubectl apply -f configmap.yaml
print_status "success" "ConfigMap created"
echo ""

# Step 3: Deploy IPFS nodes
print_status "info" "Step 3: Deploying IPFS StatefulSet..."
kubectl apply -f ipfs-node.yaml

print_status "info" "Waiting for IPFS nodes to be ready (this may take a few minutes)..."
kubectl wait --for=condition=ready pod -l app=ipfs-node -n ipfs-system --timeout=300s || {
    print_status "warn" "Some IPFS pods may still be starting. Check with: kubectl get pods -n ipfs-system"
}
print_status "success" "IPFS nodes deployed"
echo ""

# Step 4: Create IPFS services
print_status "info" "Step 4: Creating IPFS services..."
kubectl apply -f ipfs-service.yaml
print_status "success" "IPFS services created"
echo ""

# Step 5: Deploy IPFS snapshotter DaemonSet
print_status "info" "Step 5: Deploying IPFS Snapshotter DaemonSet..."
kubectl apply -f ipfs-snapshotter.yaml

print_status "info" "Waiting for snapshotter pods to be ready..."
kubectl wait --for=condition=ready pod -l app=ipfs-snapshotter -n ipfs-system --timeout=120s || {
    print_status "warn" "Some snapshotter pods may still be starting. Check with: kubectl get pods -n ipfs-system"
}
print_status "success" "IPFS Snapshotter deployed"
echo ""

# Display deployment status
echo -e "${BLUE}${ROCKET} Deployment Summary${NC}"
echo "===================="
echo ""

print_status "info" "Namespaces:"
kubectl get namespace ipfs-system

echo ""
print_status "info" "ConfigMaps:"
kubectl get configmap -n ipfs-system

echo ""
print_status "info" "StatefulSets:"
kubectl get statefulset -n ipfs-system

echo ""
print_status "info" "DaemonSets:"
kubectl get daemonset -n ipfs-system

echo ""
print_status "info" "Services:"
kubectl get service -n ipfs-system

echo ""
print_status "info" "Pods:"
kubectl get pods -n ipfs-system -o wide

echo ""
print_status "success" "Deployment completed!"
echo ""

# Display access information
echo -e "${BLUE}${INFO} Access Information${NC}"
echo "===================="
echo ""

# Get NodePort for gateway
GATEWAY_NODEPORT=$(kubectl get service ipfs-gateway -n ipfs-system -o jsonpath='{.spec.ports[0].nodePort}')
SWARM_NODEPORT=$(kubectl get service ipfs-swarm -n ipfs-system -o jsonpath='{.spec.ports[0].nodePort}')

echo "IPFS API (ClusterIP):"
echo "   http://ipfs-api.ipfs-system.svc.cluster.local:5001"
echo ""
echo "IPFS Gateway (NodePort):"
echo "   http://<any-node-ip>:${GATEWAY_NODEPORT}"
echo ""
echo "IPFS Swarm (NodePort):"
echo "   Port: ${SWARM_NODEPORT}"
echo ""

# Display useful commands
echo -e "${BLUE}${INFO} Useful Commands${NC}"
echo "===================="
echo ""
echo "# Check pod logs"
echo "kubectl logs -f -n ipfs-system -l app=ipfs-node"
echo "kubectl logs -f -n ipfs-system -l app=ipfs-snapshotter"
echo ""
echo "# Check IPFS node status"
echo "kubectl exec -it ipfs-node-0 -n ipfs-system -- ipfs id"
echo "kubectl exec -it ipfs-node-0 -n ipfs-system -- ipfs swarm peers"
echo ""
echo "# Check snapshotter status"
echo "kubectl exec -it -n ipfs-system <snapshotter-pod-name> -- ls -la /run/containerd/"
echo ""
echo "# Test snapshotter with grpcurl"
echo "kubectl exec -it -n ipfs-system <snapshotter-pod-name> -- grpcurl -unix /run/containerd/ipfs-snapshotter.sock list"
echo ""
echo "# Scale IPFS nodes"
echo "kubectl scale statefulset ipfs-node -n ipfs-system --replicas=5"
echo ""
echo "# Delete deployment"
echo "kubectl delete namespace ipfs-system"
echo ""

print_status "success" "All done! Your IPFS image distribution system is ready!"
