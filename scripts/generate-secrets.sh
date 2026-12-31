#!/usr/bin/env bash
# Generate local Microshop secrets as individual files.
# Values are never printed. The default output directory is gitignored.
set -euo pipefail

output_dir=".secrets"
force=0

usage() {
  cat <<'EOF'
Usage: scripts/generate-secrets.sh [--output DIR] [--force]

Generates strong random secret files for local Docker/Kubernetes use.
Existing files are preserved unless --force is supplied.
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --output)
      [ "$#" -ge 2 ] || { echo "--output requires a directory" >&2; exit 2; }
      output_dir="$2"
      shift 2
      ;;
    --force)
      force=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

command -v openssl >/dev/null 2>&1 || {
  echo "openssl is required to generate secrets" >&2
  exit 1
}

# name:random-bytes. Hex encoding keeps generated values URL-safe.
secrets=(
  "postgres_admin_password:32"
  "user_db_password:32"
  "product_db_password:32"
  "order_db_password:32"
  "notification_db_password:32"
  "redis_password:32"
  "jwt_secret:48"
  "internal_token:48"
  "admin_password:32"
)

mkdir -p "$output_dir"
chmod 750 "$output_dir"

existing=()
for item in "${secrets[@]}"; do
  name="${item%%:*}"
  [ -e "$output_dir/$name" ] && existing+=("$name")
done

if [ "${#existing[@]}" -gt 0 ] && [ "$force" -ne 1 ]; then
  echo "Refusing to overwrite existing secret files in $output_dir:" >&2
  printf '  %s
' "${existing[@]}" >&2
  echo "Use --force only when you intend to rotate every generated secret." >&2
  exit 1
fi

umask 027
tmp_dir="$(mktemp -d "$output_dir/.tmp.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT

for item in "${secrets[@]}"; do
  name="${item%%:*}"
  bytes="${item##*:}"
  openssl rand -hex "$bytes" > "$tmp_dir/$name"
  chmod 640 "$tmp_dir/$name"
done

for item in "${secrets[@]}"; do
  name="${item%%:*}"
  mv "$tmp_dir/$name" "$output_dir/$name"
  chmod 640 "$output_dir/$name"
done

chmod 750 "$output_dir"
echo "Generated ${#secrets[@]} secret files in $output_dir (values not printed)."
echo "Keep this directory out of Git and back it up through your secret manager."
