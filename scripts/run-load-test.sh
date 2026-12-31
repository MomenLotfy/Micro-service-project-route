#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BASE_URL="${BASE_URL:-https://127.0.0.1:18443}"
HOST_HEADER="${HOST_HEADER:-microshop.local}"
SUMMARY="${K6_SUMMARY:-/tmp/microshop-k6-summary.json}"
K6_IMAGE="grafana/k6:1.3.0@sha256:3ddc8b1a33a2c3d8edc6e99b6a762ae36cba08788463458f5e6a7703e14eb77d"

mkdir -p "$(dirname "$SUMMARY")"

docker run --rm --network host \
  --user "$(id -u):$(id -g)" \
  --read-only \
  --cap-drop ALL \
  -e BASE_URL="$BASE_URL" \
  -e HOST_HEADER="$HOST_HEADER" \
  -v "$ROOT/load:/scripts:ro" \
  -v "$(dirname "$SUMMARY"):/summary" \
  "$K6_IMAGE" run \
  --summary-export "/summary/$(basename "$SUMMARY")" \
  /scripts/k6-health.js

echo "K6 summary: $SUMMARY"
echo "LOAD_TEST_OK"
