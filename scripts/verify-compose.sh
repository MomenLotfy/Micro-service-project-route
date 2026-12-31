#!/usr/bin/env bash
# Verifies the local Compose stack without printing secret values or tokens.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GATEWAY_URL="${GATEWAY_URL:-http://127.0.0.1:${GATEWAY_PORT:-8080}}"
ADMIN_EMAIL="${ADMIN_EMAIL:-admin@shop.local}"

python3 - "$GATEWAY_URL" "$ADMIN_EMAIL" <<'PY'
import json
import pathlib
import sys
import urllib.request

gateway = sys.argv[1].rstrip("/")
admin_email = sys.argv[2]

with urllib.request.urlopen(f"{gateway}/api/health", timeout=10) as response:
    health = json.load(response)
if health.get("status") != "ok":
    raise SystemExit(f"Gateway health is not ok: {health}")
services = health.get("services", {})
for name in ["gateway", "users", "products", "orders", "notifications"]:
    if services.get(name, {}).get("status") != "up":
        raise SystemExit(f"Service {name} is not up: {services.get(name)}")
print("Health: gateway and all four internal services are up")

password = pathlib.Path(".secrets/admin_password").read_text().strip()
request = urllib.request.Request(
    f"{gateway}/api/users/login",
    data=json.dumps({"email": admin_email, "password": password}).encode(),
    headers={"content-type": "application/json"},
    method="POST",
)
with urllib.request.urlopen(request, timeout=10) as response:
    login = json.load(response)
if login.get("user", {}).get("role") != "admin" or not login.get("token"):
    raise SystemExit("Generated admin login did not return an admin session")
print("Admin login: generated password accepted")
PY

python3 - <<'PY'
import json
import subprocess

raw = subprocess.check_output(
    ["docker", "compose", "ps", "--format", "json"], text=True
).strip()
rows = []
if raw:
    try:
        parsed = json.loads(raw)
        rows = parsed if isinstance(parsed, list) else [parsed]
    except json.JSONDecodeError:
        rows = [json.loads(line) for line in raw.splitlines() if line.strip()]

published = []
for row in rows:
    for publisher in row.get("Publishers") or []:
        if publisher.get("PublishedPort"):
            published.append((row.get("Service"), publisher.get("PublishedPort")))

if len(published) != 1 or published[0][0] != "gateway":
    raise SystemExit(f"Unexpected published ports: {published}")
print(f"Exposure: only gateway is published on host port {published[0][1]}")
PY

docker compose ps
echo "COMPOSE_VERIFY_OK"
