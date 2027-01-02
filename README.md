# Microshop — DevOps Platform

Microshop is a five-service Node.js application with a browser frontend,
PostgreSQL, and Redis. This repository contains the complete DevOps
implementation around the application: hardened Docker images, Docker Compose,
Kubernetes with Helm, secrets management, a private container registry,
GitHub Actions CI/CD, DevSecOps controls, monitoring, SRE drills, FinOps
resource governance, and NetOps verification.

The application behaviour was not changed. The work focused on building,
securing, deploying, operating, and proving the platform around it.

## What was implemented, in order

| Step | Implementation | Why it was done | Evidence |
|---|---|---|---|
| 1. Docker images | Multi-stage, non-root, digest-pinned Dockerfiles for the gateway and four backend services, plus an internal test-runner image | Produce small, reproducible images without build tools or root execution | Hadolint, Trivy, and image-build jobs in CI |
| 2. Secrets | Generated secret files for PostgreSQL roles, Redis, JWT signing, internal service authentication, and the seeded admin | Keep credentials out of Git, images, Compose files, and Helm values | Gitleaks and rendered-chart checks |
| 3. Docker Compose | Full local stack with only the gateway published on `127.0.0.1:8080`; internal application, data, and cache networks; healthchecks; persistent volumes | Run the complete system locally without exposing databases or internal services | Compose verification and 21 integration tests |
| 4. Kubernetes and Helm | Two replicas of each stateless service, PostgreSQL and Redis StatefulSets, PVCs, gateway-only Ingress, HPA, PDB, probes, resource controls, restricted Pod Security, and default-deny NetworkPolicies | Provide a production-shaped, repeatable Kubernetes deployment | Helm validation, kubeconform, kube-linter, local kind deployment, and Helm integration test |
| 5. Private registry | Five application images and the test-runner published to private GHCR packages with full Git SHA tags; deployments resolve tags to digests | Make every deployed image traceable to an exact commit and prevent anonymous pulls | Six private packages; anonymous registry access returns HTTP 401 |
| 6. CI/CD | GitHub Actions validates secrets, Dockerfiles, Helm/Kubernetes manifests, Compose integration, and image vulnerabilities before publishing from `main`; a separate workflow deploys private images to an ephemeral kind cluster | Prevent broken or vulnerable images from being published or deployed | Successful CI, CodeQL, and Kubernetes deployment runs linked below |
| 7. DevSecOps | Gitleaks, Hadolint, Trivy, CodeQL, kubeconform, kube-linter, Dependabot, secret scanning, push protection, Cosign signatures, and SPDX SBOM attestations | Detect leaked secrets, vulnerable dependencies/images, unsafe Dockerfiles, code issues, and invalid Kubernetes configuration early | Security gates in CI and GitHub Security |
| 8. Documentation and recovery | Platform documentation, operations runbook, acceptance-evidence matrix, PostgreSQL backup/restore scripts, and evidence collection | Make the system operable and auditable by another engineer | `docs/DOCUMENTATION.md`, `docs/RUNBOOK.md`, `docs/EVIDENCE.md` |
| 9. TLS and monitoring | Local CA certificate for `microshop.local`, HTTPS Ingress with HTTP redirect, Prometheus, Grafana, blackbox exporter, kube-state-metrics, dashboards, and alerts | Encrypt local ingress traffic and make service health visible | HTTPS health check, Prometheus targets, Grafana dashboards |
| 10. SRE | SLO/error-budget model, k6 load test, HPA tuning, pod-deletion and rolling-restart drills, rollback drill, incident and postmortem templates | Prove how the platform behaves under load and failure instead of only proving that it starts | 664 k6 requests, 0% failures, gateway HPA 2 → 4, rollback in 81 seconds |
| 11. FinOps | ResourceQuota, LimitRange, cost-allocation labels, right-sized memory requests, cost model, and a read-only FinOps report | Prevent uncontrolled resource use and connect Kubernetes requests to cost | `docs/FINOPS.md` and `scripts/finops-report.sh` |
| 12. NetOps | Network flow matrix, automated allowed/blocked flow verification, blackbox probes for all five services, CoreDNS metrics, network alerts, and a Grafana network dashboard | Prove that required traffic works and unauthorized traffic is blocked | `NETOPS_VERIFY_OK`, five successful service probes, CoreDNS target UP |

## Architecture

```text
Browser
   |
   | HTTPS / HTTP through Ingress or Docker Compose
   v
Gateway :8080
   |-- user-service :3001 -------- users_db
   |-- product-service :3002 ----- products_db
   |-- order-service :3003 ------- orders_db
   `-- notification-service :3004  notifications_db
                |
                `-- Redis Streams: events

PostgreSQL :5432  one database and role per backend service
Redis :6379       cache, rate limiting, token revocation, event stream
```

| Component | Responsibility |
|---|---|
| Gateway | Single entry point, JWT verification, routing, frontend hosting, aggregated `/api/health`, Redis rate limiting and token-revocation checks |
| User service | Registration, login, logout, profile, admin user list, admin seeding |
| Product service | Product catalogue, admin CRUD, cache-aside reads, atomic stock reservation |
| Order service | Order placement/cancellation, stock saga, idempotency, per-user order cache |
| Notification service | Consumes Redis Stream domain events and creates in-app notifications |
| PostgreSQL | Four service-owned databases in one PostgreSQL instance |
| Redis | Cache, sessions/revocation data, rate limiting, idempotency support, and the `events` stream |

## Requirement coverage

### Docker

- Dockerfiles exist for all five application services.
- The gateway image includes the frontend.
- Images use multi-stage builds, a digest-pinned Node.js Alpine base, non-root
  execution, healthchecks, and minimal runtime content.
- Docker Compose runs the gateway, four backend services, PostgreSQL, Redis,
  and an internal test-runner profile.
- Only the gateway is published, bound to `127.0.0.1:8080` by default.
- PostgreSQL, Redis, and backend services remain on internal networks.
- Containers use healthchecks, restart policies, read-only root filesystems
  where supported, dropped capabilities, and resource limits.

### Kubernetes

- The Helm chart in `helm/microshop` deploys all application and data
  components.
- Stateless services run with two replicas by default.
- PostgreSQL and Redis run as StatefulSets with persistent volume claims.
- Ingress exposes only the gateway.
- Startup and readiness probes use dependency-aware HTTP health endpoints;
  liveness uses TCP so a dependency outage does not restart every pod.
- Resource requests/limits, Horizontal Pod Autoscalers, and
  PodDisruptionBudgets are configured.
- Pods run non-root with privilege escalation disabled, all Linux
  capabilities dropped, RuntimeDefault seccomp, and no automatic service
  account token mounting.
- NetworkPolicies start from default deny and allow only documented flows.

### Secrets

- No production secret values are stored in Git, images, Compose files, or
  Helm values.
- `scripts/generate-secrets.sh` creates independent local secret files for the
  four database roles, Redis, JWT signing, internal service authentication,
  and the seeded admin.
- Compose mounts secret files into only the containers that need them.
- Kubernetes references an existing Secret created outside Helm; the chart
  never renders secret values.
- The production approach documented in `docs/DOCUMENTATION.md` is External
  Secrets, Sealed Secrets, or Vault.

### Private registry

The following six images are published to private GHCR packages:

- `ghcr.io/momenlotfy/microshop-gateway`
- `ghcr.io/momenlotfy/microshop-user-service`
- `ghcr.io/momenlotfy/microshop-product-service`
- `ghcr.io/momenlotfy/microshop-order-service`
- `ghcr.io/momenlotfy/microshop-notification-service`
- `ghcr.io/momenlotfy/microshop-test-runner`

Every publish is tagged with the full Git SHA. `latest` is only an additional
pointer on `main`; Kubernetes deployment resolves the SHA tag to a digest and
deploys by digest. Published digests are Cosign-signed and accompanied by
SPDX SBOM attestations.

PostgreSQL and Redis intentionally use the official upstream images,
`postgres:16-alpine` and `redis:7-alpine`, pinned by digest. They are
infrastructure dependencies rather than application code built by this
project. Their Microshop-specific configuration is supplied through init and
entrypoint scripts, secret files, volumes, probes, resources, and
NetworkPolicies instead of baking configuration or credentials into custom
database images.

### CI/CD and security gates

GitHub Actions runs on pushes and pull requests. Pull requests never publish
or deploy. Publishing from `main` is allowed only after all gates pass:

1. Gitleaks secret scan.
2. Hadolint for every Dockerfile.
3. Helm lint/template validation, kubeconform, and kube-linter.
4. Docker Compose startup and integration tests through the internal
   test-runner.
5. Trivy image scans that fail on fixable HIGH or CRITICAL vulnerabilities.
6. CodeQL JavaScript analysis.
7. Private GHCR publishing with full Git SHA tags.
8. Cosign signing and SPDX SBOM generation/attestation.

The separate deployment workflow creates an ephemeral kind cluster with
Calico, ingress-nginx, and metrics-server; pulls the private images by digest
with an `imagePullSecret`; installs the Helm chart; verifies Ingress health
and admin login; runs the Helm integration test; and proves that unauthorized
NetworkPolicy traffic is blocked.

Dependabot, GitHub secret scanning, and push protection are enabled for the
repository.

## Bonus and extra work

### Supply-chain security

- Cosign keyless signing for published image digests.
- SPDX SBOM generation, attestation, and workflow artifacts.
- Digest-pinned base and infrastructure images.
- Deployment by digest rather than a mutable tag.

### TLS and monitoring

- Local CA and certificate for `microshop.local`, `localhost`, and
  `127.0.0.1`.
- HTTPS Ingress health verified; HTTP returns `308 Permanent Redirect`.
- Prometheus, Grafana, blackbox exporter, and kube-state-metrics run in a
  restricted `microshop-monitoring` namespace.
- Grafana dashboards: **Microshop Overview** and **Microshop Network**.
- Alerts cover service health, slow health probes, CoreDNS metrics, pod
  restarts, unavailable deployments, and HPA saturation.

The local certificate is issued by a local CA for demonstration. A production
deployment still needs a publicly trusted certificate, real DNS, automated
renewal, and expiry alerting, for example through cert-manager and Let's
Encrypt.

### SRE

- SLOs, error budget, incident template, and postmortem template.
- k6 health load test: 664 requests, 0% failures, p95 about 996 ms.
- Gateway HPA scaled from 2 to 4 replicas during the measured local run.
- Pod deletion and rolling restart drills completed with no failed health
  checks.
- Forward rollout and rollback each completed in 81 seconds.
- PostgreSQL restore drill restored all four databases in an isolated
  container in 21 seconds.

These are local laptop measurements, not production capacity or SLO-attainment
claims.

### FinOps

- ResourceQuota and LimitRange in the application and monitoring namespaces.
- Cost-allocation labels: `cost-center: microshop` and
  `environment: local`.
- Memory requests right-sized from measured use.
- Image, CI, registry-retention, and unit-economics cost model.
- Read-only report through `scripts/finops-report.sh`.

### NetOps

- Documented network model and service flow matrix in `docs/NETOPS.md`.
- `scripts/netops-verify.sh` checks ready endpoints, HTTPS Ingress health,
  DNS, allowed service flows, and blocked unauthorized flows.
- Blackbox probes cover all five application health endpoints.
- Prometheus scrapes CoreDNS metrics.
- Network alerts and the **Microshop Network** Grafana dashboard expose
  service-probe, CoreDNS, replica, monitoring-target, and HPA state.
- The verified local result ends with `NETOPS_VERIFY_OK`.

## Verification evidence

| Evidence | Result |
|---|---|
| Latest CI on `main` | [Run 53305687708](https://github.com/MomenLotfy/Micro-service-project-route/actions/runs/53305687708) — successful, including private image publishing and signing |
| Latest CodeQL on `main` | [Run 53305687657](https://github.com/MomenLotfy/Micro-service-project-route/actions/runs/53305687657) — successful |
| Kubernetes deployment from private registry | [Run 53081622366](https://github.com/MomenLotfy/Micro-service-project-route/actions/runs/53081622366) — `MICROSHOP_KIND_DEPLOY_OK` |
| Vulnerable-image security gate | [Run 53021338752](https://github.com/MomenLotfy/Micro-service-project-route/actions/runs/53021338752) — failed as intended because Trivy found fixable HIGH/CRITICAL vulnerabilities |
| Private GHCR packages | Six packages are Private; anonymous token access returns HTTP 401 |
| Docker Compose | Gateway and all internal services healthy; admin login accepted; only gateway published; integration tests passed |
| Kubernetes | Five stateless services at two replicas; PostgreSQL/Redis ready; Ingress health OK; admin login accepted; Helm test passed; NetworkPolicy block verified; HPA metrics available |
| Backup and restore | Four databases restored in an isolated PostgreSQL container in 21 seconds |
| SRE drills | k6 0% failures; HPA 2 → 4; pod deletion and rolling restart without failed health checks; rollback in 81 seconds |
| NetOps | Allowed flows connected; unauthorized probe blocked from gateway, user service, PostgreSQL, and Redis; `NETOPS_VERIFY_OK` |

The detailed requirement-to-evidence matrix is in
[`docs/EVIDENCE.md`](docs/EVIDENCE.md). Screenshots are collected in
[`docs/screenshots/`](docs/screenshots/) using the numbered checklist in that
folder. Screenshots must never contain secret values, tokens, or password
files.

## Run with Docker Compose

Generate local secrets, then start the stack:

```bash
./scripts/generate-secrets.sh
SECRET_GID="$(id -g)" docker compose up --build -d
```

Open <http://localhost:8080>. The default admin email is
`admin@shop.local`; the generated password is stored in
`.secrets/admin_password`.

Verify the stack and run the integration suite from the internal test-runner:

```bash
./scripts/verify-compose.sh
docker compose --profile test run --rm test-runner
```

Do not publish PostgreSQL or Redis ports to run the tests.

## Run with Kubernetes and Helm

Validate the chart without contacting a cluster:

```bash
./scripts/verify-helm.sh
```

Create the restricted namespace and Secret with an explicit Kubernetes
context, then install the chart as documented in
[`helm/microshop/README.md`](helm/microshop/README.md). The chart supports
Ingress TLS through an existing Kubernetes TLS Secret.

## Tests

- `tests/e2e.test.js`: 21 API/integration tests through the gateway, including
  service health, frontend serving, gateway-bypass and header-spoofing
  protection, registration/login, cache behaviour, cross-service ordering,
  stock reservation, idempotency, order isolation, cancellation, concurrent
  orders without overselling, Redis Stream notifications, logout revocation,
  and rate-limit headers.
- `tests/ui.test.js`: three headless-browser tests covering the customer and
  admin flows and error handling.

## API through the gateway

| Method | Path | Auth |
|---|---|---|
| POST | `/api/users/register`, `/api/users/login` | public |
| POST | `/api/users/logout` | user |
| GET/PATCH | `/api/users/me` | user |
| GET | `/api/users` | admin |
| GET | `/api/products`, `/api/products/:id` | public |
| POST/PATCH/DELETE | `/api/products[/:id]` | admin |
| POST | `/api/orders` | user |
| GET | `/api/orders`, `/api/orders/:id` | user or admin |
| POST | `/api/orders/:id/cancel` | user or admin |
| GET | `/api/notifications`, `/api/notifications/unread-count` | user |
| POST | `/api/notifications/:id/read`, `/api/notifications/read-all` | user |
| GET | `/api/health` | public |

## Documentation

- [Full platform documentation](docs/DOCUMENTATION.md)
- [Operations runbook](docs/RUNBOOK.md)
- [Acceptance evidence](docs/EVIDENCE.md)
- [Screenshots](docs/screenshots/)
- [TLS and monitoring](docs/MONITORING_AND_TLS.md)
- [SRE operating model](docs/SRE.md)
- [FinOps operating model](docs/FINOPS.md)
- [NetOps operating model](docs/NETOPS.md)
- [Incident template](docs/INCIDENT_TEMPLATE.md)
- [Postmortem template](docs/POSTMORTEM_TEMPLATE.md)

## Project layout

```text
services/                 Five application services and their Dockerfiles
frontend/                 Browser frontend served by the gateway
tests/                    Integration and browser tests; test-runner image
docker-compose.yml        Hardened local Compose stack
helm/microshop/           Kubernetes Helm chart
monitoring/               Prometheus, Grafana, blackbox, kube-state-metrics
load/                     k6 load test
infra/                    PostgreSQL and Redis initialization
scripts/                  Secrets, verification, backup, SRE, FinOps, NetOps
docs/                     Documentation, runbook, evidence, screenshots
.github/workflows/        CI, CodeQL, deployment, security-gate proof
```

## Honest limitations

- PostgreSQL and Redis are single-replica in the supplied topology; this is
  not a high-availability data tier.
- Local Kubernetes verification used kind with Calico, ingress-nginx, and
  metrics-server. The Helm chart itself is cluster-generic.
- Local Ingress TLS uses a local CA. Production requires a publicly trusted
  certificate and automated renewal.
- Local monitoring has limited retention and no Alertmanager notification
  receiver. Production needs external alert routing, long-term metric
  storage, logs, tracing, and database exporters.
- SRE and FinOps measurements were taken on a local laptop and are not
  production capacity, SLO, or unit-cost claims.
- NetOps is lightweight Calico-based verification and observability, not
  Cilium/Hubble flow visibility, service-mesh mTLS, WAF, or production egress
  control.
- The original upstream commit contained development credential placeholders.
  Current files remove them and secret scanning passes, but a literal
  secret-free Git history would require a separate history-rewrite decision.
