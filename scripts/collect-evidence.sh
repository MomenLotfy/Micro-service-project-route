#!/usr/bin/env bash
set -euo pipefail

echo "== Git =="
git branch --show-current
git rev-parse HEAD
git status --short --branch

echo
echo "== Docker Compose =="
if docker compose ps >/tmp/microshop-evidence-compose.txt 2>/dev/null; then
  cat /tmp/microshop-evidence-compose.txt
  curl --fail --silent --show-error http://127.0.0.1:8080/api/health || true
  echo
else
  echo "Compose stack is not available from this host."
fi

echo
echo "== Kubernetes =="
if [ -n "${MICROSHOP_KUBE_CONTEXT:-}" ]; then
  kubectl --context "$MICROSHOP_KUBE_CONTEXT" --namespace "${MICROSHOP_NAMESPACE:-microshop}" \
    get pods,services,ingress,pvc,hpa,pdb,networkpolicies
else
  echo "Set MICROSHOP_KUBE_CONTEXT to collect Kubernetes evidence."
fi

echo
echo "== GitHub Actions =="
if command -v gh >/dev/null 2>&1; then
  gh run list --repo MomenLotfy/Micro-service-project-route --limit 10 || true
else
  echo "gh is not installed."
fi

echo
echo "== Anonymous GHCR access =="
for package in gateway user-service product-service order-service notification-service test-runner; do
  code="$(curl -sS -o /dev/null -w '%{http_code}' \
    "https://ghcr.io/token?service=ghcr.io&scope=repository:momenlotfy/microshop-$package:pull")"
  echo "microshop-$package anonymous_token_http=$code"
done

echo
echo "Review this output before sharing. Secret values are not printed."
