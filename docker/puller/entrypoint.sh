#!/bin/sh
set -eu

PULLER_MODE=${PULLER_MODE:-idle}
OUTPUT_DIR=${OUTPUT_DIR:-/var/lib/image-p2p}

mkdir -p "$OUTPUT_DIR"

run_pull() {
  if [ -z "${IMAGE_NAME:-}" ]; then
    echo "[ERROR] IMAGE_NAME is required when PULLER_MODE=pull" >&2
    exit 1
  fi

  exec /usr/local/bin/puller.sh "$IMAGE_NAME"
}

case "$PULLER_MODE" in
  pull)
    run_pull
    ;;
  idle)
    echo "[INFO] Puller daemon is ready on this node."
    echo "[INFO] Set PULLER_MODE=pull and IMAGE_NAME to execute an image pull."
    exec tail -f /dev/null
    ;;
  *)
    echo "[ERROR] Unsupported PULLER_MODE: $PULLER_MODE" >&2
    exit 1
    ;;
esac
