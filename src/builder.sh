#!/bin/bash
# builder.sh - 建構、掃描、去重並上傳至 IPFS

set -e

IMAGE_NAME=${1:-"myapp:latest"}
DOCKERFILE=${2:-"./Dockerfile"}
IPFS_API=${IPFS_API:-"http://localhost:5001"}
REGISTRY_FILE=${REGISTRY_FILE:-"./configs/registry.json"}

# 上傳檔案到 IPFS (含重試機制)
upload_to_ipfs() {
    local file=$1
    local max_retries=3
    local retry_delay=2
    
    for i in $(seq 1 $max_retries); do
        CID=$(curl -s -F "file=@$file" "$IPFS_API/api/v0/add?quiet=true" 2>/dev/null | jq -r '.Hash // empty')
        
        if [ -n "$CID" ] && [ "$CID" != "null" ]; then
            echo "$CID"
            return 0
        fi
        
        if [ $i -lt $max_retries ]; then
            echo "[WARN] Upload failed, retrying ($i/$max_retries)..." >&2
            sleep $retry_delay
        fi
    done
    
    echo "[ERROR] Upload failed after $max_retries attempts" >&2
    return 1
}

if [ ! -f "$REGISTRY_FILE" ]; then
    echo "[INFO] Creating new registry file: $REGISTRY_FILE"
    echo '{"images": {}, "layers": {}}' > "$REGISTRY_FILE"
fi

echo "[INFO] Building image: $IMAGE_NAME"
docker build -t $IMAGE_NAME -f $DOCKERFILE .

echo "[INFO] Saving image to tar"
docker save $IMAGE_NAME -o /tmp/image.tar

echo "[INFO] Extracting and scanning layers"
mkdir -p /tmp/layers
tar -xf /tmp/image.tar -C /tmp/layers

# Layer 掃描與去重
declare -A LAYER_MAP
MANIFEST_FILE="/tmp/layers/manifest.json"

if [ ! -f "$MANIFEST_FILE" ]; then
    echo "[ERROR] Manifest not found"
    exit 1
fi

echo "[INFO] Deduplicating and uploading layers to IPFS"
LAYERS=$(jq -r '.[0].Layers[]' $MANIFEST_FILE)
LAYER_CIDS=()

for LAYER in $LAYERS; do
    LAYER_PATH="/tmp/layers/$LAYER"
    LAYER_SHA=$(sha256sum $LAYER_PATH | awk '{print $1}')
    
    # 檢查是否已存在
    EXISTING_CID=$(jq -r --arg sha "$LAYER_SHA" '.layers[$sha] // empty' $REGISTRY_FILE 2>/dev/null)
    
    if [ -n "$EXISTING_CID" ]; then
        echo "[OK] Layer $LAYER_SHA already exists: $EXISTING_CID"
        LAYER_CIDS+=("$EXISTING_CID")
    else
        echo "[INFO] Uploading layer: $LAYER_SHA"
        CID=$(upload_to_ipfs "$LAYER_PATH")
        
        if [ -z "$CID" ]; then
            echo "[ERROR] Failed to upload layer: $LAYER_SHA"
            exit 1
        fi

        LAYER_CIDS+=("$CID")
        
        # 更新註冊表
        jq --arg sha "$LAYER_SHA" --arg cid "$CID" \
           '.layers[$sha] = $cid' $REGISTRY_FILE > /tmp/registry.tmp
        mv /tmp/registry.tmp $REGISTRY_FILE
    fi
done

# 建立映像 manifest
# === 產生 image manifest ===
echo "[INFO] Building manifest..."
CONFIG_FILE=$(jq -r '.[0].Config' $MANIFEST_FILE)
CONFIG_PATH="/tmp/layers/$CONFIG_FILE"

CONFIG_CID=$(upload_to_ipfs "$CONFIG_PATH")

if [ -z "$CONFIG_CID" ]; then
    echo "[ERROR] Failed to upload config"
    exit 1
fi

# 準備 layer 陣列
LAYER_JSON=$(printf '%s\n' "${LAYER_CIDS[@]}" | jq -R '{Hash: .}' | jq -s '.')

# 組出完整 manifest JSON
jq -n \
  --arg config "$CONFIG_CID" \
  --argjson layers "$LAYER_JSON" \
  '{schemaVersion: 2, config: $config, layers: $layers}' > /tmp/image-manifest.json

# 上傳 manifest
MANIFEST_CID=$(upload_to_ipfs "/tmp/image-manifest.json")

if [ -z "$MANIFEST_CID" ]; then
    echo "[ERROR] Failed to upload manifest"
    exit 1
fi


echo "[INFO] Updating image registry"
TMP_REGISTRY="/tmp/registry.tmp"

jq --arg name "$IMAGE_NAME" --arg cid "$MANIFEST_CID" \
   'if .images == null then .images = {} else . end | .images[$name] = $cid' \
   "$REGISTRY_FILE" > "$TMP_REGISTRY" || {
   echo "[ERROR] Failed to update images registry"; exit 1;
}

mv "$TMP_REGISTRY" "$REGISTRY_FILE"

# 發布到 IPNS (可選)
echo "[INFO] Publishing to IPNS"
IPNS_KEY=$(curl -X POST "$IPFS_API/api/v0/key/gen?arg=docker-registry&type=rsa" 2>/dev/null | jq -r .Id || \
           curl -X POST "$IPFS_API/api/v0/key/list" | jq -r '.Keys[] | select(.Name=="docker-registry") | .Id')

curl -X POST "$IPFS_API/api/v0/name/publish?arg=$MANIFEST_CID&key=docker-registry"

echo "[OK] Build complete!"
echo "   Image: $IMAGE_NAME"
echo "   Manifest CID: $MANIFEST_CID"
echo "   IPNS: /ipns/$IPNS_KEY"

# 清理
rm -rf /tmp/layers /tmp/image.tar /tmp/image-manifest.json