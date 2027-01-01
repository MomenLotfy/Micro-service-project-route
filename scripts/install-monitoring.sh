#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONTEXT="${KUBE_CONTEXT:-kind-microshop}"
NAMESPACE="microshop-monitoring"

kubectl --context "$CONTEXT" apply -f "$ROOT/monitoring/base/namespace.yaml"

if ! kubectl --context "$CONTEXT" -n "$NAMESPACE" get secret microshop-grafana-admin >/dev/null 2>&1; then
  password="$(openssl rand -base64 32 | tr -d '\n')"
  kubectl --context "$CONTEXT" -n "$NAMESPACE" create secret generic microshop-grafana-admin \
    --from-literal=password="$password" >/dev/null
  unset password
  echo "Created Grafana admin Secret without printing its value."
fi

kubectl --context "$CONTEXT" apply -k "$ROOT/monitoring/base"

for deployment in prometheus blackbox-exporter kube-state-metrics grafana; do
  kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout status \
    "deployment/$deployment" --timeout=10m
done

kubectl --context "$CONTEXT" -n "$NAMESPACE" get pods,services,pvc
echo "MONITORING_INSTALL_OK"
echo "Grafana: kubectl --context $CONTEXT -n $NAMESPACE port-forward service/grafana 3000:http"
echo "Prometheus: kubectl --context $CONTEXT -n $NAMESPACE port-forward service/prometheus 9090:http"
