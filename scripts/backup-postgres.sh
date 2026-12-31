#!/usr/bin/env bash
set -euo pipefail

mode="${1:-}"
output_dir="${BACKUP_DIR:-backups}"
timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$output_dir"
output_file="$output_dir/microshop-postgres-$timestamp.sql"

case "$mode" in
  compose)
    SECRET_GID="${SECRET_GID:-$(id -g)}" docker compose exec -T postgres \
      sh -c 'PGPASSWORD="$(cat /run/secrets/postgres_admin_password)" pg_dumpall -U postgres' \
      > "$output_file"
    ;;
  kubernetes)
    context="${2:?Kubernetes context is required}"
    namespace="${3:-microshop}"
    kubectl --context "$context" --namespace "$namespace" exec -i statefulset/postgres -- \
      sh -c 'PGPASSWORD="$(cat /run/secrets/postgres_admin_password)" pg_dumpall -U postgres' \
      > "$output_file"
    ;;
  *)
    echo "Usage: $0 compose | kubernetes <context> [namespace]" >&2
    exit 2
    ;;
esac

chmod 600 "$output_file"
echo "Backup written to $output_file"
