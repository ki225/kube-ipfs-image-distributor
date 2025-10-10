#!/bin/bash
# Quick Test Script - 快速測試所有 Dockerfile

set -e

echo "======================================"
echo ">>> Quick Test for All Dockerfiles"
echo "======================================"

# 確保 IPFS 正在運行
if ! curl -s http://localhost:5001/api/v0/version > /dev/null 2>&1; then
    echo "[ERROR] IPFS daemon is not running on localhost:5001"
    exit 1
fi

echo "[OK] IPFS daemon is running"

# 測試映像列表
declare -A TEST_IMAGES=(
    ["test-busybox"]="./test-dockerfiles/Dockerfile.busybox"
    ["test-nginx"]="./test-dockerfiles/Dockerfile.nginx"
    ["test-go"]="./test-dockerfiles/Dockerfile.golang"
    ["test-node"]="./test-dockerfiles/Dockerfile.node"
    ["test-python"]="./test-dockerfiles/Dockerfile.python"
)

# 計數器
TOTAL=0
SUCCESS=0
FAILED=0

echo ""
echo "======================================"
echo ">>> Building and Uploading Images"
echo "======================================"

for IMAGE_NAME in "${!TEST_IMAGES[@]}"; do
    DOCKERFILE="${TEST_IMAGES[$IMAGE_NAME]}"
    TOTAL=$((TOTAL + 1))
    
    echo ""
    echo "[${TOTAL}] Testing: ${IMAGE_NAME}:v1.0"
    echo "    Dockerfile: $DOCKERFILE"
    
    if [ ! -f "$DOCKERFILE" ]; then
        echo "    [ERROR] Dockerfile not found: $DOCKERFILE"
        FAILED=$((FAILED + 1))
        continue
    fi
    
    # 構建並上傳
    if ./src/builder.sh "${IMAGE_NAME}:v1.0" "$DOCKERFILE"; then
        echo "    [OK] Successfully built and uploaded"
        SUCCESS=$((SUCCESS + 1))
    else
        echo "    [ERROR] Failed to build/upload"
        FAILED=$((FAILED + 1))
    fi
done

echo ""
echo "======================================"
echo ">>> Registry Summary"
echo "======================================"

TOTAL_IMAGES=$(cat ./configs/registry.json | jq '.images | length')
TOTAL_LAYERS=$(cat ./configs/registry.json | jq '.layers | length')

echo "[INFO] Total images in registry: $TOTAL_IMAGES"
echo "[INFO] Total unique layers: $TOTAL_LAYERS"

if [ $TOTAL_IMAGES -gt 0 ]; then
    DEDUP_RATIO=$((TOTAL_LAYERS * 100 / TOTAL_IMAGES))
    echo "[INFO] Deduplication ratio: ${DEDUP_RATIO}%"
fi

echo ""
echo "======================================"
echo ">>> Test Results"
echo "======================================"
echo "[INFO] Total tests: $TOTAL"
echo "[OK]   Successful:  $SUCCESS"
if [ $FAILED -gt 0 ]; then
    echo "[ERROR] Failed:    $FAILED"
fi

echo ""
echo "======================================"
echo ">>> Image List"
echo "======================================"
cat ./configs/registry.json | jq -r '.images | keys[]'

echo ""
echo "======================================"
echo ">>> Next Steps"
echo "======================================"
echo ""
echo "Test pulling an image:"
echo "  ./src/puller.sh test-busybox:v1.0"
echo ""
echo "Deploy to Kubernetes:"
echo "  ./fix-image-pull.sh test-nginx:v1.0"
echo ""
echo "Run full E2E test:"
echo "  ./end-to-end-test.sh"
echo ""

if [ $SUCCESS -eq $TOTAL ]; then
    echo "[OK] All tests passed!"
    exit 0
else
    echo "[WARN] Some tests failed. Check logs above."
    exit 1
fi
