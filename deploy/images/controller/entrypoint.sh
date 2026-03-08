#!/bin/sh
set -eu

REGISTRY_DIR=$(dirname "${REGISTRY_PATH:-/etc/image-registry/registry.json}")
mkdir -p "$REGISTRY_DIR"

if [ ! -f "${REGISTRY_PATH:-/etc/image-registry/registry.json}" ]; then
  cat > "${REGISTRY_PATH:-/etc/image-registry/registry.json}" <<'EOF'
{"images": {}, "layers": {}}
EOF
fi

exec python3 /app/IPFSImageController.py
