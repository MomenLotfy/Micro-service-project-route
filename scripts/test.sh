#!/usr/bin/env bash
# Runs the API/integration suite (and the browser suite if Playwright is installed)
# against an already-running stack.
#
# Preferred: run through the internal Compose test-runner profile so Postgres
# and Redis stay unpublished. Explicit GATEWAY_URL, REDIS_URL,
# DATABASE_BASE_URL, ADMIN_EMAIL, and ADMIN_PASSWORD values always win.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/tests"

export GATEWAY_URL="${GATEWAY_URL:-http://localhost:8080}"
export ADMIN_EMAIL="${ADMIN_EMAIL:-admin@shop.local}"

if [ -z "${REDIS_URL:-}" ] && [ -n "${REDIS_PASSWORD_FILE:-}" ] && [ -r "$REDIS_PASSWORD_FILE" ]; then
  export REDIS_URL="redis://:$(cat "$REDIS_PASSWORD_FILE")@${REDIS_HOST:-localhost}:${REDIS_PORT:-6379}"
fi
if [ -z "${DATABASE_BASE_URL:-}" ] && [ -n "${POSTGRES_ADMIN_PASSWORD_FILE:-}" ] && [ -r "$POSTGRES_ADMIN_PASSWORD_FILE" ]; then
  export DATABASE_BASE_URL="postgres://postgres:$(cat "$POSTGRES_ADMIN_PASSWORD_FILE")@${POSTGRES_HOST:-localhost}:${POSTGRES_PORT:-5432}"
fi
if [ -z "${ADMIN_PASSWORD:-}" ] && [ -n "${ADMIN_PASSWORD_FILE:-}" ] && [ -r "$ADMIN_PASSWORD_FILE" ]; then
  export ADMIN_PASSWORD="$(cat "$ADMIN_PASSWORD_FILE")"
fi

if [ -z "${REDIS_URL:-}" ] && [ -r "$ROOT/.secrets/redis_password" ]; then
  export REDIS_URL="redis://:$(cat "$ROOT/.secrets/redis_password")@localhost:6379"
fi
if [ -z "${DATABASE_BASE_URL:-}" ] && [ -r "$ROOT/.secrets/postgres_admin_password" ]; then
  export DATABASE_BASE_URL="postgres://postgres:$(cat "$ROOT/.secrets/postgres_admin_password")@localhost:5432"
fi
if [ -z "${ADMIN_PASSWORD:-}" ] && [ -r "$ROOT/.secrets/admin_password" ]; then
  export ADMIN_PASSWORD="$(cat "$ROOT/.secrets/admin_password")"
fi

: "${REDIS_URL:?Set REDIS_URL or generate local secrets first}"
: "${DATABASE_BASE_URL:?Set DATABASE_BASE_URL or generate local secrets first}"
: "${ADMIN_PASSWORD:?Set ADMIN_PASSWORD or generate local secrets first}"

[ -d node_modules ] || npm ci --no-audit --no-fund

echo "API + integration tests against $GATEWAY_URL"
node --test --test-concurrency=1 e2e.test.js

if node -e "require.resolve('playwright')" 2>/dev/null; then
  echo "Browser (frontend) tests"
  node --test --test-concurrency=1 ui.test.js
else
  echo "Skipping browser tests (Playwright is not installed)"
fi
