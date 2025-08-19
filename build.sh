#!/bin/bash
# IPFS Image Distr# 上傳 layers 到 IPFS
echo "[INFO] Uploading layers to IPFS..."
LAYER_DIR="oci_image/blobs/sha256"
MANIFEST_FILE="manifest.json"

# Get actual layers from the manifest file
LAYER_FILES=($(jq -r '.[0].Layers[]' oci_image/manifest.json | sed 's|blobs/sha256/||'))

LAYER_ENTRIES=()
for layer in "${LAYER_FILES[@]}"; do
  CID=$(ipfs add -q "$LAYER_DIR/$layer")
  echo "[INFO] Layer $layer → CID $CID"
  LAYER_ENTRIES+=("{\"digest\":\"sha256:$layer\",\"cid\":\"$CID\"}")
done

# 上傳 config.json
CONFIG_HASH=$(jq -r '.[0].Config' oci_image/manifest.json | sed 's|blobs/sha256/||')
CID_CONFIG=$(ipfs add -q "$LAYER_DIR/$CONFIG_HASH")像
# 本腳本是一個便捷包裝器，用於建置映像並上傳至 IPFS
# 從 Dockerfile 建立 image
# 拆成 layer（OCI 格式）
# 每個 layer 上傳到 IPFS，得到 CID
# 產生 manifest.json，記錄 layer 順序 + CID + config

set -e

IMAGE_NAME=$1
TAG=${2:-latest}

if [ -z "$IMAGE_NAME" ]; then
  echo "Usage: ./build.sh <image_name> [tag]"
  exit 1
fi

FULL_IMAGE="${IMAGE_NAME}:${TAG}"

echo "[INFO] Building Docker image: $FULL_IMAGE"
docker build -t $FULL_IMAGE .

# 匯出成 OCI image (包含 layers 與 config)
echo "[INFO] Exporting image to OCI layout..."
rm -rf oci_image
mkdir -p oci_image
docker save $FULL_IMAGE -o image.tar
tar -xf image.tar -C oci_image

# 上傳 layers 到 IPFS
echo "[INFO] Uploading layers to IPFS..."
LAYER_DIR="oci_image/blobs/sha256"
MANIFEST_FILE="manifest.json"

LAYER_ENTRIES=()
for layer in $(ls $LAYER_DIR); do
  CID=$(ipfs add -q -r $LAYER_DIR/$layer)
  echo "[INFO] Layer $layer → CID $CID"
  LAYER_ENTRIES+=("{\"digest\":\"sha256:$layer\",\"cid\":\"$CID\"}")
done

# 上傳 config.json
CONFIG_HASH=$(jq -r '.[0].Config' oci_image/manifest.json | sed 's|blobs/sha256/||')
CID_CONFIG=$(ipfs add -q -r $LAYER_DIR/$CONFIG_HASH)
echo "[INFO] Config → CID $CID_CONFIG"

# 建立 manifest.json (PoC: 簡化版，實際 OCI manifest 更複雜)
cat > $MANIFEST_FILE <<EOF
{
  "image": "$FULL_IMAGE",
  "layers": [
    $(IFS=,; echo "${LAYER_ENTRIES[*]}")
  ],
  "config": {
    "digest": "sha256:$CONFIG_HASH",
    "cid": "$CID_CONFIG"
  }
}
EOF

CID_MANIFEST=$(ipfs add -q $MANIFEST_FILE)
echo "[INFO] Manifest uploaded → CID $CID_MANIFEST"

echo "==========================="
echo "Image Manifest CID: $CID_MANIFEST"
echo "==========================="
