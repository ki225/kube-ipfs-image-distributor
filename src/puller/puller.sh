#!/bin/bash
# puller.sh - 從 IPFS 拉取容器映像

set -e

IMAGE_NAME=${1}
IPFS_API=${IPFS_API:-"http://localhost:5001"}
OUTPUT_DIR=${OUTPUT_DIR:-"/tmp/ipfs-images"}
CONTAINERD_ADDRESS=${CONTAINERD_ADDRESS:-"/run/containerd/containerd.sock"}
CONTAINERD_NAMESPACE=${CONTAINERD_NAMESPACE:-"k8s.io"}
REGISTRY_API=${REGISTRY_API:-"http://image-builder.image-p2p.svc.cluster.local:8080/api/v1"}

# IPFS 下載函數 (含重試機制)
download_from_ipfs() {
    local cid=$1
    local output=$2
    local max_retries=3
    local retry_delay=2
    
    for i in $(seq 1 $max_retries); do
        if curl -s -X POST -F "arg=$cid" "$IPFS_API/api/v0/cat" -o "$output" 2>/dev/null; then
            if [ -s "$output" ]; then
                return 0
            fi
        fi
        
        if [ $i -lt $max_retries ]; then
            echo "   [WARN] Download failed, retrying ($i/$max_retries)..."
            sleep $retry_delay
        fi
    done
    
    echo "   [ERROR] Download failed after $max_retries attempts"
    return 1
}

if [ -z "$IMAGE_NAME" ]; then
    echo "Usage: puller.sh <image:tag>"
    exit 1
fi

echo "[INFO] Pulling image: $IMAGE_NAME"

# 1. 從 registry API 取得 manifest CID
echo "[INFO] Resolving image from registry..."
MANIFEST_CID=$(curl -fsS --get --data-urlencode "image=${IMAGE_NAME}" "${REGISTRY_API}/images/resolve" | jq -r '.manifest_cid // empty')

if [ -z "$MANIFEST_CID" ]; then
    echo "[ERROR] Image not found in registry: $IMAGE_NAME"
    exit 1
fi
echo "   Manifest CID: $MANIFEST_CID"

# 2. 下載 manifest
echo "[INFO] Fetching manifest..."
IMAGE_DIR="$OUTPUT_DIR/$IMAGE_NAME"
mkdir -p "$IMAGE_DIR"
MANIFEST_PATH="$IMAGE_DIR/manifest.json"

if ! download_from_ipfs "$MANIFEST_CID" "$MANIFEST_PATH"; then
    echo "[ERROR] Failed to fetch manifest"
    exit 1
fi

if [ ! -s "$MANIFEST_PATH" ]; then
    echo "[ERROR] Failed to fetch manifest"
    exit 1
fi

LAYER_COUNT=$(jq '.layers | length' "$MANIFEST_PATH")
echo "   Layers: $LAYER_COUNT"

# 3. 下載所有 layer
LAYERS_DIR="$IMAGE_DIR/layers"
mkdir -p "$LAYERS_DIR"

echo "[INFO] Downloading layers..."
i=0
while read -r layer; do
    CID=$(echo "$layer" | jq -r '.Hash // .')
    NAME="layer-${i}.tar"
    LAYER_FILE="$LAYERS_DIR/$NAME"
    echo "   [INFO] Downloading layer: ${NAME}..."
    if [ -f "$LAYER_FILE" ] && [ -s "$LAYER_FILE" ]; then
        echo "   [OK] Layer already exists: ${NAME}"
    else
        if ! download_from_ipfs "$CID" "$LAYER_FILE"; then
            echo "[ERROR] Failed to download layer: $CID"
            exit 1
        fi
    fi
    i=$((i+1))
done < <(jq -c '.layers[]' "$MANIFEST_PATH")


# 4. 下載 config
echo "[INFO] Fetching config..."
CONFIG_CID=$(jq -r '.config' "$MANIFEST_PATH")
CONFIG_FILE="$IMAGE_DIR/config.json"

if ! download_from_ipfs "$CONFIG_CID" "$CONFIG_FILE"; then
    echo "[ERROR] Failed to download config"
    exit 1
fi

# 5. 準備 Docker build 結構
echo "[INFO] Building Docker image..."
BUILD_DIR="$IMAGE_DIR/build"
mkdir -p "$BUILD_DIR"

# 複製 config
cp "$CONFIG_FILE" "$BUILD_DIR/config.json"

# 生成 Docker 用 manifest.json（先生成，再複製層）
cd "$BUILD_DIR"

# 從 IPFS manifest 讀取層的順序和數量
LAYER_COUNT=$(jq '.layers | length' "$MANIFEST_PATH")
echo "[INFO] Expected layer count: $LAYER_COUNT"

# 按順序複製層文件，並重命名為簡單的序號格式
LAYER_LIST=()
for i in $(seq 0 $((LAYER_COUNT - 1))); do
    SRC_LAYER="$LAYERS_DIR/layer-${i}.tar"
    DST_LAYER="$BUILD_DIR/layer-${i}.tar"
    
    if [ ! -f "$SRC_LAYER" ]; then
        echo "[ERROR] Missing layer: $SRC_LAYER"
        exit 1
    fi
    
    cp "$SRC_LAYER" "$DST_LAYER"
    LAYER_LIST+=("\"layer-${i}.tar\"")
done

# 生成層的 JSON 數組
LAYER_JSON="[ $(IFS=,; echo "${LAYER_LIST[*]}") ]"

echo "[INFO] Creating manifest with $LAYER_COUNT layers"

# 使用 Docker Image Manifest V2 Schema 1 格式
cat > manifest.json <<EOF
[
  {
    "Config": "config.json",
    "RepoTags": ["$IMAGE_NAME"],
    "Layers": $LAYER_JSON,
    "Parent": ""
  }
]
EOF

# 驗證生成的 manifest
if ! jq empty manifest.json 2>/dev/null; then
    echo "[ERROR] Generated manifest.json is invalid JSON"
    cat manifest.json
    exit 1
fi

echo "[INFO] Manifest content:"
cat manifest.json | jq '.'

# 生成 repositories
IMAGE_REPO="${IMAGE_NAME%:*}"
IMAGE_TAG="${IMAGE_NAME##*:}"
cat > "$BUILD_DIR/repositories" <<EOF
{"$IMAGE_REPO":{"$IMAGE_TAG":"$IMAGE_TAG"}}
EOF

# 6. 建立 tar
SANITIZED_IMAGE_NAME=$(echo "$IMAGE_NAME" | tr ':' '_')
TAR_FILE="$OUTPUT_DIR/${SANITIZED_IMAGE_NAME}.tar"

echo "[INFO] Creating image tar at $TAR_FILE ..."
(
  cd "$BUILD_DIR"
  # 只打包我們需要的文件：manifest.json, repositories, config.json, 和編號的層文件
  LAYER_FILES=$(ls -1 layer-*.tar 2>/dev/null || true)
  tar -cf "$TAR_FILE" manifest.json repositories config.json $LAYER_FILES
)


# 驗證 tar 實際存在
if [ ! -f "$TAR_FILE" ]; then
    echo "[ERROR] Failed to create tar file!"
    ls -al "$OUTPUT_DIR"
    exit 1
fi

echo "[INFO] Verifying tar structure..."
tar -tf "$TAR_FILE" | grep -E 'manifest.json|repositories|config.json' || {
    echo "[ERROR] Missing required files in tar!"
    exit 1
}

echo "[INFO] Tar file size:"
du -h "$TAR_FILE"

# 7. 匯入 containerd
echo "[INFO] Loading into containerd..."
if [ ! -S "$CONTAINERD_ADDRESS" ]; then
    echo "[ERROR] containerd socket not found: $CONTAINERD_ADDRESS"
    exit 1
fi

ctr --address "$CONTAINERD_ADDRESS" --namespace "$CONTAINERD_NAMESPACE" images import "$TAR_FILE"

if [ $? -eq 0 ]; then
    echo "[OK] Image pulled successfully: $IMAGE_NAME"
else
    echo "[ERROR] containerd import failed. Check manifest.json format."
    exit 1
fi

echo "[OK] Done! Image is available in containerd namespace: $CONTAINERD_NAMESPACE"
