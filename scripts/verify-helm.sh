#!/usr/bin/env bash
# Offline Helm validation. This does not contact a Kubernetes cluster.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHART="$ROOT/helm/microshop"
RENDERED="$(mktemp)"
trap 'rm -f "$RENDERED"' EXIT

cmp "$ROOT/infra/postgres/initdb/01-create-service-databases.sh" \
  "$CHART/files/postgres-init.sh"
cmp "$ROOT/infra/redis/entrypoint.sh" \
  "$CHART/files/redis-entrypoint.sh"

helm lint "$CHART"
helm template microshop "$CHART" --namespace microshop >"$RENDERED"

python3 - "$RENDERED" <<'PY'
import sys
from collections import Counter

try:
    import yaml
except ImportError:
    raise SystemExit("PyYAML is required for offline manifest assertions")

with open(sys.argv[1], encoding="utf-8") as handle:
    docs = [doc for doc in yaml.safe_load_all(handle) if doc]

kinds = Counter(doc["kind"] for doc in docs)
expected = {
    "Deployment": 5,
    "StatefulSet": 2,
    "Service": 7,
    "ServiceAccount": 8,
    "ConfigMap": 2,
    "Ingress": 1,
    "HorizontalPodAutoscaler": 5,
    "PodDisruptionBudget": 5,
    "NetworkPolicy": 9,
    "Job": 1,
}
for kind, count in expected.items():
    if kinds[kind] != count:
        raise SystemExit(f"expected {count} {kind} objects, found {kinds[kind]}")
if "Secret" in kinds:
    raise SystemExit("chart must not render a Secret object")

deployments = [doc for doc in docs if doc["kind"] == "Deployment"]
for deployment in deployments:
    name = deployment["metadata"]["name"]
    if deployment["spec"]["replicas"] < 2:
        raise SystemExit(f"{name} must have at least two replicas")

workloads = [
    doc for doc in docs
    if doc["kind"] in {"Deployment", "StatefulSet", "Job"}
]
for workload in workloads:
    pod = workload["spec"]["template"]["spec"]
    pod_security = pod["securityContext"]
    if pod_security.get("runAsNonRoot") is not True:
        raise SystemExit(f"{workload['metadata']['name']} is not non-root")
    if pod_security.get("seccompProfile", {}).get("type") != "RuntimeDefault":
        raise SystemExit(f"{workload['metadata']['name']} lacks RuntimeDefault seccomp")
    if pod.get("automountServiceAccountToken") is not False:
        raise SystemExit(f"{workload['metadata']['name']} mounts a service-account token")
    for container in pod["containers"]:
        security = container["securityContext"]
        if security.get("allowPrivilegeEscalation") is not False:
            raise SystemExit(f"{container['name']} allows privilege escalation")
        if security.get("readOnlyRootFilesystem") is not True:
            raise SystemExit(f"{container['name']} root filesystem is writable")
        if security.get("capabilities", {}).get("drop") != ["ALL"]:
            raise SystemExit(f"{container['name']} does not drop all capabilities")
        if "resources" not in container:
            raise SystemExit(f"{container['name']} has no resource requests/limits")

services = [doc for doc in docs if doc["kind"] == "Service"]
if any(service["spec"].get("type") != "ClusterIP" for service in services):
    raise SystemExit("all Services must be ClusterIP")

ingresses = [doc for doc in docs if doc["kind"] == "Ingress"]
backend = ingresses[0]["spec"]["rules"][0]["http"]["paths"][0]["backend"]
if backend["service"]["name"] != "gateway":
    raise SystemExit("Ingress must expose only the gateway")

policies = [doc for doc in docs if doc["kind"] == "NetworkPolicy"]
if not any(policy["metadata"]["name"] == "default-deny" for policy in policies):
    raise SystemExit("default-deny NetworkPolicy is missing")

print("Rendered objects:", dict(sorted(kinds.items())))
print("HELM_VERIFY_OK")
PY
