#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RENDERED="$(mktemp)"
trap 'rm -f "$RENDERED"' EXIT

kubectl kustomize "$ROOT/monitoring/base" >"$RENDERED"

python3 - "$RENDERED" <<'PY'
import json
import sys
from collections import Counter

import yaml

with open(sys.argv[1], encoding="utf-8") as handle:
    docs = [doc for doc in yaml.safe_load_all(handle) if doc]

kinds = Counter(doc["kind"] for doc in docs)
expected = {
    "Namespace": 1,
    "ServiceAccount": 4,
    "ClusterRole": 1,
    "ClusterRoleBinding": 1,
    "ConfigMap": 3,
    "PersistentVolumeClaim": 2,
    "Deployment": 4,
    "Service": 4,
    "NetworkPolicy": 11,
}
for kind, count in expected.items():
    if kinds[kind] != count:
        raise SystemExit(f"expected {count} {kind} objects, found {kinds[kind]}")
if "Secret" in kinds:
    raise SystemExit("monitoring manifests must not contain a Secret")

for deployment in [doc for doc in docs if doc["kind"] == "Deployment"]:
    pod = deployment["spec"]["template"]["spec"]
    if pod["securityContext"].get("runAsNonRoot") is not True:
        raise SystemExit(f"{deployment['metadata']['name']} is not non-root")
    for container in pod["containers"]:
        if "@sha256:" not in container["image"]:
            raise SystemExit(f"{container['name']} image is not digest-pinned")
        security = container["securityContext"]
        if security.get("allowPrivilegeEscalation") is not False:
            raise SystemExit(f"{container['name']} allows privilege escalation")
        if security.get("readOnlyRootFilesystem") is not True:
            raise SystemExit(f"{container['name']} root filesystem is writable")
        if security.get("capabilities", {}).get("drop") != ["ALL"]:
            raise SystemExit(f"{container['name']} does not drop all capabilities")
        if "resources" not in container:
            raise SystemExit(f"{container['name']} has no resource requests/limits")

grafana_config = next(
    doc for doc in docs
    if doc["kind"] == "ConfigMap" and doc["metadata"]["name"] == "grafana-provisioning"
)
dashboard = json.loads(grafana_config["data"]["microshop-overview.json"])
network_dashboard = json.loads(grafana_config["data"]["microshop-network.json"])
if dashboard["uid"] != "microshop-overview" or len(dashboard["panels"]) != 8:
    raise SystemExit("Grafana overview dashboard provisioning is incomplete")
if network_dashboard["uid"] != "microshop-network" or len(network_dashboard["panels"]) != 8:
    raise SystemExit("Grafana network dashboard provisioning is incomplete")

print("Rendered monitoring objects:", dict(sorted(kinds.items())))
print("MONITORING_VERIFY_OK")
PY
