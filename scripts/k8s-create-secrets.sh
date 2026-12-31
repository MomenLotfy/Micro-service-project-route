#!/usr/bin/env bash
# Create or update the Microshop namespace and Kubernetes Secret from local
# generated files. Secret values are passed to kubectl through files and are
# never printed. An explicit context is required so this cannot accidentally
# target the operator's current cluster.
set -euo pipefail

CONTEXT=""
NAMESPACE="microshop"
SECRETS_DIR=".secrets"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --context)
      CONTEXT="${2:?--context requires a value}"
      shift 2
      ;;
    --namespace)
      NAMESPACE="${2:?--namespace requires a value}"
      shift 2
      ;;
    --secrets-dir)
      SECRETS_DIR="${2:?--secrets-dir requires a value}"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

if [ -z "$CONTEXT" ]; then
  echo "Refusing to run without an explicit --context" >&2
  exit 2
fi
if [ "$CONTEXT" = "kind-uniops-argo" ]; then
  echo "Refusing to modify the UniOps cluster context" >&2
  exit 2
fi
if ! kubectl config get-contexts "$CONTEXT" >/dev/null 2>&1; then
  echo "Kubernetes context does not exist: $CONTEXT" >&2
  exit 2
fi

required=(
  postgres_admin_password
  user_db_password
  product_db_password
  order_db_password
  notification_db_password
  redis_password
  jwt_secret
  internal_token
  admin_password
)
for key in "${required[@]}"; do
  if [ ! -r "$SECRETS_DIR/$key" ]; then
    echo "Missing readable secret file: $SECRETS_DIR/$key" >&2
    exit 1
  fi
done

kubectl --context "$CONTEXT" create namespace "$NAMESPACE" \
  --dry-run=client -o yaml | \
  kubectl --context "$CONTEXT" apply -f - >/dev/null

kubectl --context "$CONTEXT" label namespace "$NAMESPACE" \
  pod-security.kubernetes.io/enforce=restricted \
  pod-security.kubernetes.io/enforce-version=latest \
  pod-security.kubernetes.io/audit=restricted \
  pod-security.kubernetes.io/audit-version=latest \
  pod-security.kubernetes.io/warn=restricted \
  pod-security.kubernetes.io/warn-version=latest \
  --overwrite >/dev/null

args=()
for key in "${required[@]}"; do
  args+=(--from-file="$key=$SECRETS_DIR/$key")
done

kubectl --context "$CONTEXT" --namespace "$NAMESPACE" \
  create secret generic microshop-secrets "${args[@]}" \
  --dry-run=client -o yaml | \
  kubectl --context "$CONTEXT" --namespace "$NAMESPACE" apply -f - >/dev/null

echo "Namespace $NAMESPACE is restricted and Secret microshop-secrets is applied in context $CONTEXT"
