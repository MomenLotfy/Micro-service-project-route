# TLS and Monitoring

## Local Ingress TLS

Generate a local certificate authority and a certificate for
`microshop.local`. Generated private keys stay under the gitignored
`.secrets/tls` directory and must never be committed.

```bash
./scripts/generate-local-tls.sh
kubectl --context kind-microshop -n microshop create secret tls microshop-tls \
  --cert=.secrets/tls/tls.crt \
  --key=.secrets/tls/tls.key \
  --dry-run=client -o yaml | kubectl --context kind-microshop apply -f -
helm --kube-context kind-microshop upgrade microshop helm/microshop \
  --namespace microshop \
  --reuse-values \
  --set ingress.tls.enabled=true \
  --set ingress.tls.secretName=microshop-tls \
  --set-string ingress.annotations.'nginx\.ingress\.kubernetes\.io/force-ssl-redirect'='true'
curl --cacert .secrets/tls/ca.crt \
  --resolve microshop.local:18443:127.0.0.1 \
  https://microshop.local:18443/api/health
```

The local CA proves the Ingress TLS path, certificate mounting, hostname
validation, and HTTP-to-HTTPS redirect. It is not a publicly trusted
certificate. Production should use cert-manager with an ACME issuer such as
Let's Encrypt, DNS validation where possible, automatic renewal, expiry
alerts, and a real DNS name. The GHCR registry already uses HTTPS; registry
TLS is provided by GitHub and is separate from Ingress TLS.

## Lightweight monitoring stack

The optional stack runs in the restricted `microshop-monitoring` namespace:

- Prometheus with seven-day local retention and native alert rules.
- Blackbox exporter probing the gateway health endpoint every 15 seconds.
- kube-state-metrics for deployments, pods, HPAs, PVCs, and restarts.
- Grafana with a provisioned Prometheus datasource and the
  `Microshop Overview` dashboard.
- Default-deny NetworkPolicies with explicit DNS and component flows.
- Digest-pinned, non-root, read-only containers with resource limits.
- ClusterIP-only services. Access is through `kubectl port-forward`, not a
  public Ingress.

Install and verify:

```bash
./scripts/verify-monitoring.sh
KUBE_CONTEXT=kind-microshop ./scripts/install-monitoring.sh
kubectl --context kind-microshop -n microshop-monitoring \
  port-forward service/grafana 3000:http
kubectl --context kind-microshop -n microshop-monitoring \
  port-forward service/prometheus 9090:http
```

The Grafana admin password is generated into the
`microshop-grafana-admin` Kubernetes Secret during installation and is not
printed or stored in Git. Retrieve it only through an authorized Kubernetes
session when needed.

## Alerts

Prometheus evaluates alerts for:

- Gateway health probe failure or slow health responses.
- Repeated container restarts.
- Deployments with unavailable replicas.
- HPAs remaining at maximum replicas.

Alertmanager and an external notification receiver are intentionally not
installed in the resource-constrained local proof. In production, route
critical alerts to the on-call system, warning alerts to the team channel,
and add inhibition, grouping, silences, and escalation policies.

## Production gaps

This local stack does not replace a managed observability platform. Before
production, add log aggregation, distributed tracing, node and container
resource metrics, Postgres and Redis exporters, SLO burn-rate alerts,
long-term metrics storage, dashboard backup, and multi-cluster federation if
required.
