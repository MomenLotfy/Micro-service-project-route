# Microshop NetOps

This document describes how the Microshop network is operated, observed, and
verified in Kubernetes. It builds on the existing Calico-enforced
NetworkPolicies, gateway-only Ingress, local TLS proof, and Prometheus/Grafana
monitoring. It does not change application behaviour.

## Network model

Only the gateway is reachable from outside the cluster, through Ingress.
Application services, PostgreSQL, and Redis use ClusterIP or headless Services
and are not published directly. Every application and monitoring namespace
starts from default-deny ingress and egress, then allows only the flows below.

| Source | Destination | Port | Purpose |
| --- | --- | ---: | --- |
| Ingress controller | gateway | 8080 | External HTTP/HTTPS traffic after TLS termination |
| gateway | user-service | 3001 | User API |
| gateway | product-service | 3002 | Product API |
| gateway | order-service | 3003 | Order API |
| gateway | notification-service | 3004 | Notification API |
| gateway | Redis | 6379 | Cache/session data |
| user-service | PostgreSQL, Redis | 5432, 6379 | User data and cache |
| product-service | PostgreSQL, Redis | 5432, 6379 | Product data and cache |
| order-service | product-service | 3002 | Product lookup during ordering |
| order-service | PostgreSQL, Redis | 5432, 6379 | Order data and cache |
| notification-service | PostgreSQL, Redis | 5432, 6379 | Notification data and queue/cache |
| test-runner | gateway, product-service, PostgreSQL, Redis | 8080, 3002, 5432, 6379 | Integration tests only |
| Application pods | CoreDNS | 53 UDP/TCP | Service discovery |
| Blackbox exporter | Each application service health endpoint | 8080, 3001-3004 | Synthetic network and health probes |
| Prometheus | Blackbox exporter, kube-state-metrics, Grafana | 9115, 8080, 3000 | Metrics collection |
| Prometheus | CoreDNS metrics | 9153 | DNS observability |
| Grafana | Prometheus | 9090 | Dashboard queries |

PostgreSQL and Redis have no egress policy allowance. Monitoring components
are ClusterIP-only and are reached locally through `kubectl port-forward`.

## Verification

Run the network verification against the local kind cluster:

```bash
./scripts/netops-verify.sh
```

The script uses the explicit `kind-microshop` context by default and checks:

1. Required Services have ready endpoints.
2. HTTPS Ingress health returns `status: ok` with every service up.
3. DNS resolution works from an application pod.
4. Allowed gateway-to-service, gateway-to-Redis, and service-to-data flows
   connect successfully.
5. A temporary unauthorized probe pod can resolve DNS but cannot connect to
   the gateway, user-service, PostgreSQL, or Redis.
6. The temporary probe pod and its DNS-only NetworkPolicy are removed.

A successful run ends with:

```text
NETOPS_VERIFY_OK
```

The probe image defaults to the locally loaded `microshop/test-runner:local`.
Set `NETOPS_PROBE_IMAGE` when verifying another cluster where that image is
available through the cluster registry. The script never prints Secret values.

## Observability

Prometheus probes every application service health endpoint every 15 seconds
through the blackbox exporter. It also scrapes CoreDNS metrics. Alerts cover:

- Any service health probe failing for two minutes.
- Any service health probe taking more than two seconds for five minutes.
- CoreDNS metrics becoming unavailable.
- Pod restarts, unavailable deployment replicas, and HPAs at maximum.

Grafana provisions two dashboards:

- `Microshop Overview` for gateway health, replicas, restarts, and HPA state.
- `Microshop Network` for per-service probe success and duration, CoreDNS
  metrics availability, available replicas, monitoring targets, and HPA state.

Access remains local-only through port-forwarding:

```bash
kubectl --context kind-microshop -n microshop-monitoring \
  port-forward service/prometheus 9090:http
kubectl --context kind-microshop -n microshop-monitoring \
  port-forward service/grafana 3000:http
```

## Incident triage

When health checks fail, separate the network layers before restarting pods:

1. Check Ingress and gateway endpoints.
2. Check whether every Service still has ready endpoints.
3. Resolve the failing Service name from an application pod.
4. Test the allowed source-to-destination flow and port.
5. Compare the flow with the matrix above and inspect the matching
   NetworkPolicy.
6. Check Prometheus probe duration and CoreDNS metrics for latency or DNS
   symptoms.
7. Only then inspect application logs and dependency health.

Useful read-only commands:

```bash
kubectl --context kind-microshop -n microshop get svc,endpoints,ingress
kubectl --context kind-microshop -n microshop get networkpolicy
kubectl --context kind-microshop -n microshop-monitoring get pods,svc
./scripts/netops-verify.sh
```

## Production gaps

The local proof intentionally stays lightweight. A production NetOps design
should add a publicly trusted certificate issuer, WAF and rate limiting at the
edge, egress controls for external dependencies, flow logs, Alertmanager
routing, and long-term metrics retention. Cilium/Hubble or a service mesh with
mTLS should be adopted only when traffic volume, tenancy, or compliance needs
justify replacing the current Calico-based design.
