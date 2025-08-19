#!/bin/bash
# Kubernetes node 先取得 manifest.json（CID）
# 依 manifest.json 的 順序 下載每個 layer
# 還原成 OCI tarball
# docker load 匯入 image

#!/usr/bin/env bash
set -e

MANIFEST_CID=$1

if [ -z "$MANIFEST_CID" ]; then
  echo "Usage: ./download.sh <manifest_cid>"
  exit 1
fi

echo "[INFO] Downloading manifest.json from IPFS..."
ipfs cat $MANIFEST_CID > manifest.json

IMAGE=$(jq -r '.image' manifest.json)
CONFIG_DIGEST=$(jq -r '.config.digest' manifest.json | cut -d: -f2)
CONFIG_CID=$(jq -r '.config.cid' manifest.json)

mkdir -p download/blobs/sha256

echo "[INFO] Downloading config..."
ipfs cat $CONFIG_CID > download/blobs/sha256/$CONFIG_DIGEST

echo "[INFO] Downloading layers in order..."
jq -c '.layers[]' manifest.json | while read layer; do
  DIGEST=$(echo $layer | jq -r '.digest' | cut -d: -f2)
  CID=$(echo $layer | jq -r '.cid')
  echo "[INFO] Layer $DIGEST ← CID $CID"
  ipfs cat $CID > download/blobs/sha256/$DIGEST
done

echo "[INFO] Reconstructing image tar..."
tar -C download -cf image_reconstructed.tar .

echo "[INFO] Importing image into Docker..."
docker load -i image_reconstructed.tar

echo "==========================="
echo "Image $IMAGE loaded successfully!"
echo "==========================="
