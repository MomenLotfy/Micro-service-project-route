#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TLS_DIR="${TLS_DIR:-$ROOT/.secrets/tls}"
HOST="${TLS_HOST:-microshop.local}"
DAYS="${TLS_DAYS:-365}"

mkdir -p "$TLS_DIR"
chmod 700 "$TLS_DIR"

if [ -f "$TLS_DIR/ca.crt" ] && [ -f "$TLS_DIR/ca.key" ] && \
   [ -f "$TLS_DIR/tls.crt" ] && [ -f "$TLS_DIR/tls.key" ]; then
  echo "Local TLS material already exists in $TLS_DIR"
  exit 0
fi

openssl genrsa -out "$TLS_DIR/ca.key" 3072 >/dev/null 2>&1
openssl req -x509 -new -nodes \
  -key "$TLS_DIR/ca.key" \
  -sha256 \
  -days "$DAYS" \
  -subj "/CN=Microshop Local CA/O=Microshop" \
  -out "$TLS_DIR/ca.crt" >/dev/null 2>&1

openssl genrsa -out "$TLS_DIR/tls.key" 3072 >/dev/null 2>&1
openssl req -new \
  -key "$TLS_DIR/tls.key" \
  -subj "/CN=$HOST/O=Microshop" \
  -out "$TLS_DIR/tls.csr" >/dev/null 2>&1

cat > "$TLS_DIR/tls.ext" <<EOF_EXT
authorityKeyIdentifier=keyid,issuer
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:$HOST,DNS:localhost,IP:127.0.0.1
EOF_EXT

openssl x509 -req \
  -in "$TLS_DIR/tls.csr" \
  -CA "$TLS_DIR/ca.crt" \
  -CAkey "$TLS_DIR/ca.key" \
  -CAcreateserial \
  -sha256 \
  -days "$DAYS" \
  -extfile "$TLS_DIR/tls.ext" \
  -out "$TLS_DIR/tls.crt" >/dev/null 2>&1

rm -f "$TLS_DIR/tls.csr" "$TLS_DIR/tls.ext" "$TLS_DIR/ca.srl"
chmod 600 "$TLS_DIR/ca.key" "$TLS_DIR/tls.key"
chmod 644 "$TLS_DIR/ca.crt" "$TLS_DIR/tls.crt"

openssl verify -CAfile "$TLS_DIR/ca.crt" "$TLS_DIR/tls.crt" >/dev/null
openssl x509 -in "$TLS_DIR/tls.crt" -noout -checkhost "$HOST" >/dev/null

echo "Local CA and TLS certificate generated for $HOST in $TLS_DIR"
echo "Private keys are gitignored and must not be committed."
