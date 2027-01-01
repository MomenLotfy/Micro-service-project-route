# FinOps Operating Model

FinOps for Microshop is based on measured requests and usage, explicit
namespace budgets, and unit economics with stated assumptions. Local laptop
measurements are useful for right-sizing and guardrails; they are not a cloud
bill or a production capacity claim.

## Cost allocation

Kubernetes resources carry these allocation labels where the chart or
monitoring manifests own the object:

- `app.kubernetes.io/name=microshop`
- `app.kubernetes.io/component=<service>`
- `cost-center=microshop`
- `environment=local` for the local monitoring stack

In production, set `environment` to the real environment and add owner,
team, and service-tier labels through the platform's admission or GitOps
policy. Do not put customer, tenant, or secret identifiers in labels.

## Namespace budgets

The application namespace has a ResourceQuota sized for the HPA maximum plus
PostgreSQL, Redis, the integration-test pod, and rolling-update surge:

| Resource | Application quota | Monitoring quota |
| --- | ---: | ---: |
| Pods | 32 | 8 |
| CPU requests | 3 | 500m |
| Memory requests | 2 GiB | 1 GiB |
| CPU limits | 10 | 3 |
| Memory limits | 5 GiB | 3 GiB |
| PVCs | 4 | 4 |
| Requested storage | 2 GiB | 2 GiB |

LimitRange defaults prevent a new container from entering either namespace
without requests and limits. Quotas are guardrails, not targets: raising one
requires a load or reliability reason and a cost estimate.

## Measured baseline and right-sizing

Idle measurements on the local kind cluster on 1 January 2027 were roughly:

| Workload | CPU used | Memory used | CPU request | Memory request |
| --- | ---: | ---: | ---: | ---: |
| Each application replica | 2–16m | 24–30 MiB | 100m | 48 MiB |
| PostgreSQL | 31m | 66 MiB | 100m | 128 MiB |
| Redis | 43m | 5 MiB | 50m | 64 MiB |
| Prometheus | 7m | 45 MiB | 100m | 192 MiB |
| Grafana | 22m | 88 MiB | 50m | 96 MiB |
| Blackbox exporter | 3m | 19 MiB | 25m | 32 MiB |
| kube-state-metrics | 4m | 14 MiB | 25m | 48 MiB |

Application CPU requests stay at 100m even though idle use is low. During the
bounded k6 health test, gateway CPU reached 228% of request and the HPA
scaled the gateway from two to four replicas. Lowering CPU requests only to
improve idle utilization would make HPA scaling noisier and could starve
pods under contention.

Memory requests were reduced where measured use and startup headroom allowed:
application pods from 64 MiB to 48 MiB, Prometheus from 256 MiB to 192 MiB,
Grafana from 128 MiB to 96 MiB, and kube-state-metrics from 64 MiB to 48 MiB.
Limits remain higher than requests to absorb bursts. Revisit these values
with at least seven days of production metrics, including p95 and p99 memory,
OOM events, throttling, and peak traffic.

Baseline requested capacity at two replicas per application service is:

- Application: 1.00 CPU and 480 MiB memory.
- PostgreSQL and Redis: 0.15 CPU and 192 MiB memory.
- Monitoring: 0.20 CPU and 368 MiB memory.
- Total: **1.35 CPU and about 1.02 GiB memory**, before ingress, system
  pods, node overhead, storage, network, and control-plane costs.

At the HPA maximum of five replicas for all five services, application
requests rise to 2.50 CPU and 1.17 GiB memory. That is the capacity the
namespace quota and node pool must be able to schedule, or the HPA maximum
must be reduced.

## Image and CI cost signals

Local uncompressed image sizes were about 247–248 MB for each application
image and 242 MB for the test runner. The images share base layers, so the
sum overstates unique registry and node storage. Keep images multi-stage,
avoid build tools and package caches in runtime layers, and review size
changes in pull requests when an image grows materially.

Recent GitHub Actions wall-clock durations were:

| Run | Workflow | Duration |
| --- | --- | ---: |
| `53047973432` | CI with publish | 2m 17s |
| `53047973295` | CodeQL | 51s |
| `53045677449` | Kubernetes deploy proof | 7m 47s |

Wall-clock time is not billed runner minutes: parallel jobs, runner size,
cache hits, and included minutes determine cost. Track job-level billed
minutes monthly, keep dependency and layer caches healthy, cancel superseded
pull-request runs, and reserve the full kind deploy proof for manual or
release validation rather than every commit.

## Registry retention

GHCR packages remain private and images are tagged by full Git SHA. Retention
must never delete a digest that is deployed, referenced by a release, or
needed for rollback.

Recommended policy:

1. Keep the currently deployed digest and the previous known-good digest for
   every service indefinitely while they are rollback candidates.
2. Keep release-tagged images according to the product support policy.
3. Review untagged manifests and SHA images older than 90 days monthly.
4. Delete only after checking deployment history, signatures, SBOM
   attestations, and rollback requirements.
5. Require a second approver for bulk deletion. Do not automate deletion
   solely by age.

## Unit economics

Use allocated monthly platform cost, not only node cost:

```text
allocated monthly cost =
  compute + storage + network + registry + observability + support
  + an explicit share of shared platform cost

cost per 1,000 business requests =
  allocated monthly cost / monthly business requests * 1,000
```

The local k6 health test sustained about 5.48 health requests per second.
If that rate ran for a 30-day month it would be about 14.2 million health
requests. The sensitivity is:

| Allocated monthly cost | Cost per 1,000 health requests |
| ---: | ---: |
| $10 | $0.0007 |
| $30 | $0.0021 |
| $100 | $0.0070 |

These numbers describe only the synthetic health endpoint on a laptop. They
must not be presented as checkout or order cost. Production unit economics
should use completed orders or another business transaction, include database
and queue work, and separate fixed baseline cost from variable scale-out cost.

## Review cadence

- Weekly: idle replicas, HPA maximum events, CPU throttling, memory p95,
  PVC growth, and failed or retried CI jobs.
- Monthly: namespace quota use, image growth, registry storage, billed CI
  minutes, observability retention, and cost per business transaction.
- Before raising HPA maximums or quotas: load-test evidence, expected peak,
  node-pool cost, database connection impact, and rollback plan.
- Before lowering requests: seven days of metrics, peak and startup behavior,
  OOM/throttling history, and a canary or staged rollout.

Run the read-only local report with:

```bash
./scripts/finops-report.sh
```

Production should add OpenCost or Kubecost only when the cluster is large
enough to justify its own resource and maintenance cost. Until then, labels,
quotas, requests, and cloud billing exports provide the allocation signals.
