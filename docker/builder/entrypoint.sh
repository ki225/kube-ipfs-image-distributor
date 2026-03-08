#!/bin/sh
set -eu

JOBS_ROOT=${JOBS_ROOT:-/var/lib/image-builder/jobs}
BUILDER_HOST=${BUILDER_HOST:-0.0.0.0}
BUILDER_PORT=${BUILDER_PORT:-8080}

mkdir -p "$JOBS_ROOT"

exec uvicorn builder_api:app --host "$BUILDER_HOST" --port "$BUILDER_PORT"
