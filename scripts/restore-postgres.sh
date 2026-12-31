#!/usr/bin/env bash
set -euo pipefail

if [ "${CONFIRM_RESTORE:-}" != "yes" ]; then
  echo "Restore is destructive. Re-run with CONFIRM_RESTORE=yes after verifying the target." >&2
  exit 2
fi

mode="${1:-}"
backup_file="${2:?Backup file is required}"
test -r "$backup_file"

case "$mode" in
  compose)
    SECRET_GID="${SECRET_GID:-$(id -g)}" docker compose exec -T postgres \
      sh -c 'PGPASSWORD="$(cat /run/secrets/postgres_admin_password)" psql -U postgres -d postgres' \
      < "$backup_file"
    ;;
  kubernetes)
    context="${3:?Kubernetes context is required}"
    namespace="${4:-microshop}"
    kubectl --context "$context" --namespace "$namespace" exec -i statefulset/postgres -- \
      sh -c 'PGPASSWORD="$(cat /run/secrets/postgres_admin_password)" psql -U postgres -d postgres' \
      < "$backup_file"
    ;;
  *)
    echo "Usage: CONFIRM_RESTORE=yes $0 compose <backup.sql> | kubernetes <backup.sql> <context> [namespace]" >&2
    exit 2
    ;;
esac

echo "Restore completed from $backup_file"
echo "Verify /api/health, admin login, representative data, and integration tests."
