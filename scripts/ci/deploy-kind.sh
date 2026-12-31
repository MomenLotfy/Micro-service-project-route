#!/usr/bin/env bash
set -euo pipefail

: "${IMAGE_SHA:?IMAGE_SHA is required}"
: "${GHCR_USERNAME:?GHCR_USERNAME is required}"
: "${GHCR_TOKEN:?GHCR_TOKEN is required}"

IMAGE_PREFIX="${IMAGE_PREFIX:-ghcr.io/momenlotfy/microshop}"
CLUSTER_NAME="${CLUSTER_NAME:-microshop-ci}"
CONTEXT="kind-${CLUSTER_NAME}"
NAMESPACE="${NAMESPACE:-microshop}"

resolve_digest() {
  local image="$1"
  docker buildx imagetools inspect "$image" --format '{{json .Manifest.Digest}}' | tr -d '"'
}

echo "Logging in to GHCR"
printf '%s' "$GHCR_TOKEN" | docker login ghcr.io --username "$GHCR_USERNAME" --password-stdin >/dev/null

declare -A DIGESTS
for service in gateway user-service product-service order-service notification-service test-runner; do
  image="${IMAGE_PREFIX}-${service}:${IMAGE_SHA}"
  echo "Resolving digest for $image"
  DIGESTS["$service"]="$(resolve_digest "$image")"
  test -n "${DIGESTS[$service]}"
done

cat >/tmp/microshop-ci-kind.yaml <<'EOF'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
  - role: control-plane
    image: kindest/node:v1.32.2
    labels:
      ingress-ready: "true"
    extraPortMappings:
      - containerPort: 80
        hostPort: 18080
        listenAddress: "127.0.0.1"
        protocol: TCP
      - containerPort: 443
        hostPort: 18443
        listenAddress: "127.0.0.1"
        protocol: TCP
networking:
  disableDefaultCNI: true
  podSubnet: "192.168.0.0/16"
EOF

echo "Creating kind cluster $CLUSTER_NAME"
kind create cluster --name "$CLUSTER_NAME" --config /tmp/microshop-ci-kind.yaml --wait 5m || true
kubectl --context "$CONTEXT" cluster-info

echo "Installing Calico"
kubectl --context "$CONTEXT" apply -f https://raw.githubusercontent.com/projectcalico/calico/v3.30.0/manifests/calico.yaml
kubectl --context "$CONTEXT" -n kube-system rollout status daemonset/calico-node --timeout=10m
kubectl --context "$CONTEXT" -n kube-system rollout status deployment/calico-kube-controllers --timeout=10m
kubectl --context "$CONTEXT" wait --for=condition=Ready node --all --timeout=5m

echo "Installing ingress-nginx"
kubectl --context "$CONTEXT" apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.12.1/deploy/static/provider/kind/deploy.yaml
kubectl --context "$CONTEXT" -n ingress-nginx rollout status deployment/ingress-nginx-controller --timeout=10m

echo "Installing metrics-server"
kubectl --context "$CONTEXT" apply -f https://github.com/kubernetes-sigs/metrics-server/releases/download/v0.8.0/components.yaml
kubectl --context "$CONTEXT" -n kube-system patch deployment metrics-server --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' || true
kubectl --context "$CONTEXT" -n kube-system rollout status deployment/metrics-server --timeout=10m

echo "Generating ephemeral application secrets"
./scripts/generate-secrets.sh --output /tmp/microshop-ci-secrets
./scripts/k8s-create-secrets.sh --context "$CONTEXT" --namespace "$NAMESPACE" --secrets-dir /tmp/microshop-ci-secrets

echo "Creating GHCR imagePullSecret"
kubectl --context "$CONTEXT" -n "$NAMESPACE" create secret docker-registry ghcr-pull \
  --docker-server=ghcr.io \
  --docker-username="$GHCR_USERNAME" \
  --docker-password="$GHCR_TOKEN" \
  --dry-run=client -o yaml | kubectl --context "$CONTEXT" apply -f -

echo "Installing Microshop by image digest"
helm upgrade --install microshop ./helm/microshop \
  --kube-context "$CONTEXT" \
  --namespace "$NAMESPACE" \
  --set global.imagePullSecrets[0].name=ghcr-pull \
  --set images.gateway.repository="${IMAGE_PREFIX}-gateway" \
  --set images.gateway.digest="${DIGESTS[gateway]}" \
  --set images.userService.repository="${IMAGE_PREFIX}-user-service" \
  --set images.userService.digest="${DIGESTS[user-service]}" \
  --set images.productService.repository="${IMAGE_PREFIX}-product-service" \
  --set images.productService.digest="${DIGESTS[product-service]}" \
  --set images.orderService.repository="${IMAGE_PREFIX}-order-service" \
  --set images.orderService.digest="${DIGESTS[order-service]}" \
  --set images.notificationService.repository="${IMAGE_PREFIX}-notification-service" \
  --set images.notificationService.digest="${DIGESTS[notification-service]}" \
  --set images.testRunner.repository="${IMAGE_PREFIX}-test-runner" \
  --set images.testRunner.digest="${DIGESTS[test-runner]}" \
  --wait --timeout 15m

kubectl --context "$CONTEXT" -n "$NAMESPACE" get pods,services,ingress,pvc,hpa,pdb,networkpolicies -o wide

echo "Checking Ingress health"
for attempt in $(seq 1 24); do
  if curl --fail --silent --show-error \
    --header 'Host: microshop.local' \
    http://127.0.0.1:18080/api/health >/tmp/microshop-ci-health.json; then
    break
  fi
  if [ "$attempt" = 24 ]; then
    echo "Ingress health did not become ready" >&2
    exit 1
  fi
  echo "Ingress not ready yet; retrying in 5 seconds"
  sleep 5
done
cat /tmp/microshop-ci-health.json
python3 - <<'PY'
import json
with open('/tmp/microshop-ci-health.json', encoding='utf-8') as fh:
    health = json.load(fh)
assert health.get('status') == 'ok', health
services = health.get('services', {})
for name in ('gateway', 'users', 'products', 'orders', 'notifications'):
    assert services.get(name, {}).get('status') == 'up', (name, services)
print('Ingress health: all services up')
PY

echo "Checking generated admin login"
python3 - <<'PY'
import json
import urllib.request
from pathlib import Path
password = Path('/tmp/microshop-ci-secrets/admin_password').read_text(encoding='utf-8').strip()
payload = json.dumps({'email': 'admin@shop.local', 'password': password}).encode()
request = urllib.request.Request(
    'http://127.0.0.1:18080/api/users/login',
    data=payload,
    headers={'Content-Type': 'application/json', 'Host': 'microshop.local'},
    method='POST',
)
with urllib.request.urlopen(request, timeout=10) as response:
    body = json.load(response)
assert body.get('user', {}).get('role') == 'admin', body
assert body.get('token'), body
print('Kubernetes admin login: generated password accepted')
PY

echo "Running Helm integration test"
helm test microshop --kube-context "$CONTEXT" --namespace "$NAMESPACE" --timeout 6m

echo "Running NetworkPolicy negative test"
kubectl --context "$CONTEXT" -n "$NAMESPACE" apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: network-policy-check
  labels:
    app.kubernetes.io/name: microshop
    app.kubernetes.io/component: network-policy-check
spec:
  automountServiceAccountToken: false
  restartPolicy: Never
  imagePullSecrets:
    - name: ghcr-pull
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    runAsGroup: 1000
    fsGroup: 1000
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: check
      image: ${IMAGE_PREFIX}-test-runner@${DIGESTS[test-runner]}
      imagePullPolicy: IfNotPresent
      command: ["node", "-e", "fetch('http://postgres:5432',{signal:AbortSignal.timeout(3000)}).then(()=>{console.log('UNEXPECTED_REACHABLE');process.exit(2)}).catch(()=>console.log('BLOCKED_AS_EXPECTED'))"]
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        runAsNonRoot: true
        runAsUser: 1000
        runAsGroup: 1000
        capabilities:
          drop: ["ALL"]
      resources:
        requests:
          cpu: 50m
          memory: 64Mi
        limits:
          cpu: 500m
          memory: 256Mi
EOF
kubectl --context "$CONTEXT" -n "$NAMESPACE" wait --for=jsonpath='{.status.phase}'=Succeeded pod/network-policy-check --timeout=3m
result="$(kubectl --context "$CONTEXT" -n "$NAMESPACE" logs pod/network-policy-check)"
echo "$result"
test "$result" = "BLOCKED_AS_EXPECTED"
kubectl --context "$CONTEXT" -n "$NAMESPACE" delete pod network-policy-check --wait=true

echo "Checking HPA metrics"
for attempt in $(seq 1 24); do
  if kubectl --context "$CONTEXT" -n "$NAMESPACE" top pods >/tmp/microshop-ci-top-pods.txt 2>/dev/null; then
    break
  fi
  if [ "$attempt" = 24 ]; then
    echo "Pod metrics did not become available" >&2
    exit 1
  fi
  echo "Metrics not ready yet; retrying in 5 seconds"
  sleep 5
done
kubectl --context "$CONTEXT" -n "$NAMESPACE" get hpa
cat /tmp/microshop-ci-top-pods.txt
kubectl --context "$CONTEXT" top nodes

echo "MICROSHOP_KIND_DEPLOY_OK"
