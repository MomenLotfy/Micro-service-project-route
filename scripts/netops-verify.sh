#!/usr/bin/env bash
set -euo pipefail

CONTEXT="${KUBE_CONTEXT:-kind-microshop}"
NAMESPACE="${NAMESPACE:-microshop}"
PROBE_IMAGE="${NETOPS_PROBE_IMAGE:-microshop/test-runner:local}"
PROBE_NAME="netops-probe-$$"
INGRESS_URL="${NETOPS_INGRESS_URL:-https://microshop.local:18443/api/health}"
INGRESS_RESOLVE="${NETOPS_INGRESS_RESOLVE:-microshop.local:18443:127.0.0.1}"

cleanup() {
  kubectl --context "$CONTEXT" -n "$NAMESPACE" delete pod "$PROBE_NAME" \
    --ignore-not-found --wait=false >/dev/null 2>&1 || true
  kubectl --context "$CONTEXT" -n "$NAMESPACE" delete networkpolicy "$PROBE_NAME" \
    --ignore-not-found >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "== Service endpoints =="
kubectl --context "$CONTEXT" -n "$NAMESPACE" get endpoints -o json | python3 -c '
import json
import sys

required = {
    "gateway",
    "user-service",
    "product-service",
    "order-service",
    "notification-service",
    "postgres",
    "redis",
}
items = {item["metadata"]["name"]: item for item in json.load(sys.stdin)["items"]}
for name in sorted(required):
    addresses = []
    for subset in items.get(name, {}).get("subsets", []):
        addresses.extend(subset.get("addresses", []))
    if not addresses:
        raise SystemExit(f"{name} has no ready endpoints")
    print(f"{name}: {len(addresses)} ready endpoint(s)")
'

echo
echo "== HTTPS Ingress health =="
curl --fail --silent --show-error --insecure \
  --resolve "$INGRESS_RESOLVE" "$INGRESS_URL" | python3 -c '
import json
import sys

payload = json.load(sys.stdin)
if payload.get("status") != "ok":
    raise SystemExit(f"Ingress health is not ok: {payload}")
down = [name for name, value in payload.get("services", {}).items() if value.get("status") != "up"]
if down:
    raise SystemExit(f"Services not up through Ingress: {down}")
print("Ingress health: status ok, all services up")
'

echo
echo "== Allowed flows and DNS =="
kubectl --context "$CONTEXT" -n "$NAMESPACE" exec deployment/gateway -- node -e '
const dns = require("node:dns").promises;
const net = require("node:net");
const targets = [
  ["user-service", 3001],
  ["product-service", 3002],
  ["order-service", 3003],
  ["notification-service", 3004],
  ["redis", 6379],
];
(async () => {
  for (const [host, port] of targets) {
    const { address } = await dns.lookup(host);
    await new Promise((resolve, reject) => {
      const socket = net.connect({ host, port });
      socket.setTimeout(3000);
      socket.once("connect", () => { socket.destroy(); resolve(); });
      socket.once("timeout", () => { socket.destroy(); reject(new Error(`timeout ${host}:${port}`)); });
      socket.once("error", reject);
    });
    console.log(`allowed gateway -> ${host}:${port} (${address})`);
  }
})().catch((error) => { console.error(error.message); process.exit(1); });
'

kubectl --context "$CONTEXT" -n "$NAMESPACE" exec deployment/user-service -- node -e '
const net = require("node:net");
const targets = [["postgres", 5432], ["redis", 6379]];
(async () => {
  for (const [host, port] of targets) {
    await new Promise((resolve, reject) => {
      const socket = net.connect({ host, port });
      socket.setTimeout(3000);
      socket.once("connect", () => { socket.destroy(); resolve(); });
      socket.once("timeout", () => { socket.destroy(); reject(new Error(`timeout ${host}:${port}`)); });
      socket.once("error", reject);
    });
    console.log(`allowed user-service -> ${host}:${port}`);
  }
})().catch((error) => { console.error(error.message); process.exit(1); });
'

echo
echo "== Unauthorized probe must be blocked =="
kubectl --context "$CONTEXT" -n "$NAMESPACE" apply -f - >/dev/null <<YAML
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: $PROBE_NAME
spec:
  podSelector:
    matchLabels:
      app.kubernetes.io/component: netops-probe
  policyTypes: [Egress]
  egress:
    - to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: kube-system
          podSelector:
            matchLabels:
              k8s-app: kube-dns
      ports:
        - protocol: UDP
          port: 53
        - protocol: TCP
          port: 53
YAML

kubectl --context "$CONTEXT" -n "$NAMESPACE" run "$PROBE_NAME" \
  --image="$PROBE_IMAGE" \
  --image-pull-policy=IfNotPresent \
  --restart=Never \
  --labels="app.kubernetes.io/name=microshop,app.kubernetes.io/component=netops-probe" \
  --overrides='{"spec":{"automountServiceAccountToken":false,"securityContext":{"runAsNonRoot":true,"runAsUser":1000,"runAsGroup":1000,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"netops-probe","image":"'"$PROBE_IMAGE"'","imagePullPolicy":"IfNotPresent","command":["sleep","300"],"resources":{"requests":{"cpu":"10m","memory":"32Mi"},"limits":{"cpu":"100m","memory":"128Mi"}},"securityContext":{"allowPrivilegeEscalation":false,"readOnlyRootFilesystem":true,"capabilities":{"drop":["ALL"]}}}]}}' \
  >/dev/null

kubectl --context "$CONTEXT" -n "$NAMESPACE" wait \
  --for=condition=Ready "pod/$PROBE_NAME" --timeout=120s >/dev/null

kubectl --context "$CONTEXT" -n "$NAMESPACE" exec "$PROBE_NAME" -- node -e '
const dns = require("node:dns").promises;
const net = require("node:net");
const targets = [
  ["gateway", 8080],
  ["user-service", 3001],
  ["postgres", 5432],
  ["redis", 6379],
];
(async () => {
  const { address } = await dns.lookup("gateway");
  console.log(`dns allowed for unauthorized probe: gateway -> ${address}`);
  for (const [host, port] of targets) {
    const connected = await new Promise((resolve) => {
      const socket = net.connect({ host, port });
      socket.setTimeout(2000);
      socket.once("connect", () => { socket.destroy(); resolve(true); });
      socket.once("timeout", () => { socket.destroy(); resolve(false); });
      socket.once("error", () => resolve(false));
    });
    if (connected) {
      throw new Error(`unauthorized flow unexpectedly allowed: ${host}:${port}`);
    }
    console.log(`blocked unauthorized probe -> ${host}:${port}`);
  }
})().catch((error) => { console.error(error.message); process.exit(1); });
'

echo
echo "NETOPS_VERIFY_OK"
