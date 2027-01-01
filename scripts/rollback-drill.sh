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

health
started="$(date +%s)"
kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout restart deployment/gateway
kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout status deployment/gateway --timeout=5m
health
echo "forward_rollout_seconds=$(( $(date +%s) - started ))"

started="$(date +%s)"
kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout undo deployment/gateway
kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout status deployment/gateway --timeout=5m
health
echo "rollback_seconds=$(( $(date +%s) - started ))"
kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout history deployment/gateway
echo "ROLLBACK_DRILL_OK"
