#!/bin/sh
set -eu

REGISTRY_FILE=${REGISTRY_FILE:-/etc/image-registry/registry.json}
DOCKERFILE_PATH=${DOCKERFILE_PATH:-./Dockerfile}
BUILD_CONTEXT=${BUILD_CONTEXT:-/workspace}
BUILDER_MODE=${BUILDER_MODE:-idle}

mkdir -p "$(dirname "$REGISTRY_FILE")"
if [ ! -f "$REGISTRY_FILE" ]; then
  cat > "$REGISTRY_FILE" <<'EOF'
{"images": {}, "layers": {}}
EOF
fi

run_build() {
  if [ -z "${IMAGE_NAME:-}" ]; then
    echo "[ERROR] IMAGE_NAME is required when BUILDER_MODE=build" >&2
    exit 1
  fi

  cd "$BUILD_CONTEXT"
  exec /usr/local/bin/builder.sh "$IMAGE_NAME" "$DOCKERFILE_PATH"
}

case "$BUILDER_MODE" in
  build)
    run_build
    ;;
  idle)
    echo "[INFO] Builder container is ready."
    echo "[INFO] Set BUILDER_MODE=build and IMAGE_NAME to execute a build job."
    exec tail -f /dev/null
    ;;
  *)
    echo "[ERROR] Unsupported BUILDER_MODE: $BUILDER_MODE" >&2
    exit 1
    ;;
esac
