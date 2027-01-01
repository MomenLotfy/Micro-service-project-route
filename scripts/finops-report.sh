#!/usr/bin/env bash
set -euo pipefail

CONTEXT="${CONTEXT:-kind-microshop}"

echo "== Namespace quotas =="
for namespace in microshop microshop-monitoring; do
  echo "-- $namespace --"
  kubectl --context "$CONTEXT" -n "$namespace" get resourcequota,limitrange
done

echo
echo "== Pod requests, limits, and current usage =="
for namespace in microshop microshop-monitoring; do
  echo "-- $namespace --"
  kubectl --context "$CONTEXT" -n "$namespace" top pods || true
  kubectl --context "$CONTEXT" -n "$namespace" get pods \
    -o custom-columns='POD:.metadata.name,CPU_REQ:.spec.containers[*].resources.requests.cpu,CPU_LIMIT:.spec.containers[*].resources.limits.cpu,MEM_REQ:.spec.containers[*].resources.requests.memory,MEM_LIMIT:.spec.containers[*].resources.limits.memory'
done

echo
echo "== HPA state =="
kubectl --context "$CONTEXT" -n microshop get hpa

echo
echo "== Local Microshop image sizes =="
docker images --format '{{.Repository}}:{{.Tag}} {{.Size}}' | \
  grep -E '^microshop/' || true

echo "FINOPS_REPORT_OK"
