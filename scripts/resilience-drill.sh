#!/usr/bin/env bash
set -euo pipefail

CONTEXT="${KUBE_CONTEXT:-kind-microshop}"
NAMESPACE="${NAMESPACE:-microshop}"
CA_FILE="${CA_FILE:-.secrets/tls/ca.crt}"
HEALTH_URL="${HEALTH_URL:-https://microshop.local:18443/api/health}"
RESOLVE="${RESOLVE:-microshop.local:18443:127.0.0.1}"

health() {
  curl -fsS --max-time 3 --cacert "$CA_FILE" --resolve "$RESOLVE" "$HEALTH_URL" >/dev/null
}

measure_until_healthy() {
  local label="$1"
  local started failures=0
  started="$(date +%s)"
  while true; do
    if health; then
      break
    fi
    failures=$((failures + 1))
    if [ $(( $(date +%s) - started )) -ge 300 ]; then
      echo "$label did not recover within 300 seconds" >&2
      return 1
    fi
    sleep 2
  done
  echo "$label recovery_seconds=$(( $(date +%s) - started )) failed_health_checks=$failures"
}

health
pod="$(kubectl --context "$CONTEXT" -n "$NAMESPACE" get pods \
  -l app.kubernetes.io/component=gateway \
  -o jsonpath='{.items[0].metadata.name}')"
echo "Deleting one gateway pod: $pod"
kubectl --context "$CONTEXT" -n "$NAMESPACE" delete pod "$pod" --wait=false
measure_until_healthy "pod-deletion"
kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout status deployment/gateway --timeout=5m

echo "Starting gateway rolling restart"
kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout restart deployment/gateway
measure_until_healthy "rolling-restart"
kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout status deployment/gateway --timeout=5m
health
kubectl --context "$CONTEXT" -n "$NAMESPACE" get deployment/gateway hpa/gateway pdb/gateway
echo "RESILIENCE_DRILL_OK"
