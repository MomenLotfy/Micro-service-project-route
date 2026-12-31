# Microshop DevOps Platform Documentation

## 1. Purpose and scope

Microshop is a small e-commerce system made of five Node.js services, a static
frontend, PostgreSQL, and Redis. This repository packages and operates that
application in two supported ways:

1. **Docker Compose** for a single-host local stack.
2. **Kubernetes through a Helm chart** for replicated, policy-controlled
   deployment.

The delivery platform also includes generated file-based secrets, a private
GitHub Container Registry (GHCR), GitHub Actions quality and security gates,
Cosign image signing, SBOM attestations, and a manual Kubernetes deployment
workflow.

The application business logic was intentionally left unchanged. The work in
this repository is focused on packaging, runtime isolation, secrets handling,
deployment, verification, and supply-chain security.

## 2. Application architecture

| Component | Port | Responsibility | Persistent data |
| --- | ---: | --- | --- |
| Gateway | 8080 | Serves the frontend, verifies JWTs, applies Redis-backed rate limiting and token revocation, routes API requests, and aggregates health | None |
| User service | 3001 | Registration, login, logout, profile, admin user listing, JWT issuing, admin seeding | `users_db` |
| Product service | 3002 | Product catalogue, admin product operations, atomic stock reservation, Redis cache-aside | `products_db` |
| Order service | 3003 | Order creation/cancellation, product reservation/release saga, idempotency | `orders_db` |
| Notification service | 3004 | Consumes Redis Stream events and stores notifications | `notifications_db` |
| PostgreSQL | 5432 | One database instance with a separate database and role per data-owning service | Docker volume or Kubernetes PVC |
| Redis | 6379 | Cache, token revocation, rate limiting, and the `events` stream | Docker volume or Kubernetes PVC |

Redis Stream event types used by the application are `user.registered`,
`order.created`, `order.cancelled`, and `product.created`.

### Request and dependency flow

```text
Browser
  |
  | HTTP
  v
Gateway ----> User service --------> PostgreSQL users_db
  |  \------> Product service -----> PostgreSQL products_db
  |  \------> Order service -------> PostgreSQL orders_db
  |                    \-----------> Product service
  \---------> Notification service -> PostgreSQL notifications_db

Gateway and all four internal services ----> Redis
User/Product/Order services --------------> Redis Stream events
Notification service ---------------------> Redis Stream consumer
```

Only the gateway is an external entry point. Internal services, PostgreSQL,
and Redis are not published by Compose and are ClusterIP-only in Kubernetes.

### Health model

Each service exposes a dependency-aware `/health` endpoint. The gateway also
exposes `/api/health`, which aggregates the gateway and the four internal
services.

That distinction is used deliberately in Kubernetes:

- **Readiness** uses HTTP health, so a pod whose database or Redis dependency
  is unavailable stops receiving traffic.
- **Liveness** uses TCP, so a shared dependency outage does not restart every
  application pod at once.
- **Startup probes** give slow dependency initialization time without hiding
  a permanently broken process.

## 3. Repository layout

| Path | Purpose |
| --- | --- |
| `services/*/Dockerfile` | Hardened image definition for each application service |
| `tests/Dockerfile` | Internal integration-test runner image |
| `docker/entrypoint.js` | Loads secret files and constructs database/Redis URLs without printing secret values |
| `docker/healthcheck.js` | Container health check used by the application images |
| `docker-compose.yml` | Hardened single-host stack |
| `helm/microshop/` | Kubernetes Helm chart |
| `scripts/generate-secrets.sh` | Generates strong local secret files |
| `scripts/verify-compose.sh` | Verifies Compose health, admin login, and gateway-only exposure |
| `scripts/verify-helm.sh` | Offline Helm rendering and security-invariant checks |
| `scripts/k8s-create-secrets.sh` | Creates the restricted namespace and Kubernetes Secret from local files |
| `scripts/ci/deploy-kind.sh` | Deploys private GHCR images to an ephemeral kind cluster and verifies the result |
| `scripts/backup-postgres.sh` | Creates a PostgreSQL logical backup from Compose or Kubernetes |
| `scripts/restore-postgres.sh` | Restores a PostgreSQL logical backup after explicit confirmation |
| `scripts/collect-evidence.sh` | Collects non-secret operational evidence |
| `.github/workflows/ci.yml` | Test, scan, publish, sign, and attest pipeline |
| `.github/workflows/codeql.yml` | JavaScript static analysis |
| `.github/workflows/deploy.yml` | Manual Kubernetes deployment |
| `.github/workflows/security-scan-failure-proof.yml` | Manual proof that a vulnerable image fails the Trivy gate |
| `monitoring/prometheus-rules.yaml` | Optional Prometheus alert rules for an existing Prometheus Operator installation |

## 4. Docker design

### 4.1 Images

Each application service has a multi-stage Dockerfile built from the repository
root. The gateway image also contains the frontend.

Image controls include:

- Node.js 22 Alpine pinned by digest.
- `npm ci --omit=dev --ignore-scripts` from the committed lockfile.
- Alpine package upgrades during the image build so fixable operating-system
  vulnerabilities are patched before the Trivy gate.
- npm, Corepack, and Yarn removed from the runtime image.
- Non-root `node` user.
- OCI source and revision labels.
- Docker health checks.
- A shared entrypoint that reads secrets from files and fails closed when a
  required secret source is missing or ambiguous.

The test runner is a separate image. It is not part of the production request
path; it exists so integration tests can reach PostgreSQL and Redis from an
internal network without publishing their ports on the host.

### 4.2 Compose networks and exposure

Compose uses four networks:

| Network | Members | Purpose |
| --- | --- | --- |
| `edge` | Gateway | Allows Docker to publish the gateway on the host |
| `app` | Gateway, internal services, test runner | Internal service-to-service traffic |
| `data` | Internal services, PostgreSQL, test runner | Database traffic |
| `cache` | Gateway, internal services, Redis, test runner | Redis traffic |

The `app`, `data`, and `cache` networks are internal. Only the gateway has a
host port mapping, bound to `127.0.0.1:8080` by default.

### 4.3 Compose hardening and reliability

Application and data containers use combinations of:

- Non-root users.
- Read-only root filesystems with explicit writable volumes or tmpfs where
  required.
- `cap_drop: [ALL]`.
- `restart: unless-stopped`.
- Health checks and dependency conditions.
- CPU, memory, and PID limits.
- Log rotation.
- Graceful stop periods.
- Persistent named volumes for PostgreSQL and Redis.

PostgreSQL creates one role and database per service. A service receives only
its own database password. Redis requires authentication, uses AOF
persistence, has a memory ceiling with `noeviction`, and disables dangerous
commands such as `FLUSHALL`, `FLUSHDB`, `CONFIG`, `DEBUG`, and `SHUTDOWN`.

One host-specific compatibility decision is documented here for honesty:
Compose does not set `no-new-privileges` because, on the development laptop's
Snap-packaged Docker/AppArmor combination, that option prevented every tested
container from executing its entrypoint. The other Compose controls remain in
place, and Kubernetes sets `allowPrivilegeEscalation: false` directly. This
should be retested on a conventional Docker Engine installation and enabled
where the host supports it.

### 4.4 Run with Docker Compose

Generate secrets once:

```bash
./scripts/generate-secrets.sh
```

Start the stack:

```bash
SECRET_GID="$(id -g)" docker compose up --build -d --wait
```

Verify health, generated-admin login, and gateway-only exposure:

```bash
./scripts/verify-compose.sh
```

Run integration tests from the internal test-runner profile:

```bash
SECRET_GID="$(id -g)" docker compose --profile test run --rm test-runner ./scripts/test.sh
```

Open the application at `http://127.0.0.1:8080`. The admin email is
`admin@shop.local`; the generated password is stored in
`.secrets/admin_password` and must not be committed or pasted into tickets or
screenshots.

Stop containers while preserving data volumes:

```bash
docker compose down
```

Deleting volumes is a separate destructive operation and is not part of the
normal stop procedure.

## 5. Kubernetes and Helm design

### 5.1 Workloads

The Helm chart renders:

- Five Deployments with two replicas each by default.
- PostgreSQL and Redis StatefulSets with persistent volume claims.
- ClusterIP Services for every component; PostgreSQL and Redis use headless
  Services for StatefulSet identity.
- One Ingress, routing only to the gateway.
- Five HorizontalPodAutoscalers.
- Five PodDisruptionBudgets.
- Nine NetworkPolicies.
- Eight ServiceAccounts with token automounting disabled.
- ConfigMaps for PostgreSQL initialization and the Redis entrypoint.
- A Helm integration-test Job.

The chart does not render secret values. It references an existing Kubernetes
Secret, `microshop-secrets` by default.

### 5.2 Pod and container security

The namespace is labelled for Pod Security Standards `restricted` enforcement,
audit, and warning. Workloads use:

- Non-root users and explicit UID/GID/fsGroup values.
- `allowPrivilegeEscalation: false`.
- Read-only root filesystems.
- All Linux capabilities dropped.
- RuntimeDefault seccomp.
- No automounted service-account tokens.
- Resource requests and limits.
- Secret volumes with mode `0440`, with each workload receiving only the keys
  it needs.

### 5.3 Availability and scaling

Stateless services default to two replicas, rolling updates with
`maxUnavailable: 0`, topology spreading, preferred pod anti-affinity, and a
PodDisruptionBudget with `minAvailable: 1`.

Each stateless service has an HPA from two to five replicas targeting 70%
average CPU utilization. Scale-up is rate-limited and stabilized to avoid a
startup CPU spike immediately creating unnecessary replicas. HPA requires a
working metrics API, normally provided by metrics-server or a cloud provider.

PostgreSQL and Redis are single-replica StatefulSets in this local/task
topology. That is appropriate for the stated scope, but it is not a
high-availability data tier. Production use should replace them with managed
services or properly operated clustered PostgreSQL/Redis with tested failover,
backups, and restore procedures.

### 5.4 NetworkPolicies

The chart starts with default-deny ingress and egress for all pods, then adds
only required flows:

- Ingress controller and test runner to the gateway.
- Gateway to the four internal services and Redis.
- Order service to product service.
- Internal services to PostgreSQL and Redis.
- Test runner to gateway, product service, PostgreSQL, and Redis.
- DNS egress where required.
- No egress allowance for PostgreSQL or Redis.

NetworkPolicies only protect the workload when the cluster CNI enforces them.
The verified local and CI deployments used Calico. A cluster using a CNI that
does not enforce NetworkPolicy would render the same objects without providing
the same isolation.

### 5.5 Ingress and TLS

Ingress is enabled by default for host `microshop.local` and routes only to the
gateway Service. TLS is supported by the chart but disabled by default because
a certificate and DNS name are environment-specific:

```bash
helm upgrade --install microshop ./helm/microshop \
  --namespace microshop \
  --set ingress.tls.enabled=true \
  --set ingress.tls.secretName=microshop-tls
```

The `microshop-tls` Secret must already exist in the namespace, normally
created by cert-manager or the platform team. Enabling TLS in the chart does
not by itself prove that a real certificate was issued; that must be verified
in the target environment.

### 5.6 Validate the chart offline

```bash
./scripts/verify-helm.sh
```

The script lints and renders the chart, checks that the PostgreSQL/Redis helper
scripts in the chart match the Compose copies, and asserts security invariants
such as non-root execution, dropped capabilities, resource limits, ClusterIP
Services, gateway-only Ingress, and the absence of a rendered Secret object.

### 5.7 Deploy to an existing cluster

Generate local secret files if they do not already exist:

```bash
./scripts/generate-secrets.sh
```

Create the restricted namespace and Secret in an explicitly named context:

```bash
./scripts/k8s-create-secrets.sh \
  --context <your-context> \
  --namespace microshop
```

Install the chart:

```bash
helm upgrade --install microshop ./helm/microshop \
  --kube-context <your-context> \
  --namespace microshop \
  --wait --timeout 15m
```

Run the integration test:

```bash
helm test microshop --kube-context <your-context> --namespace microshop
```

For a cluster without a reachable Ingress address, port-forward the gateway:

```bash
kubectl --context <your-context> --namespace microshop \
  port-forward service/gateway 8080:http
```

Then open `http://127.0.0.1:8080` and check
`http://127.0.0.1:8080/api/health`.

The chart defaults use local image names for development. Registry deployments
override each repository and digest and provide `global.imagePullSecrets`, as
shown in `helm/microshop/README.md` and automated by
`scripts/ci/deploy-kind.sh`.

### 5.8 Verified Kubernetes environments

The chart was verified in two kind-based environments:

1. A local kind cluster with Calico, ingress-nginx, and metrics-server.
2. An ephemeral kind cluster created by GitHub Actions, pulling private GHCR
   images by digest with an `imagePullSecret`.

Minikube is not required by the chart. A local Minikube attempt failed during
guest provisioning because the development laptop uses Snap-packaged Docker on
Ubuntu and Minikube hit an AppArmor/shared-library error. That failure was in
the local virtualization path, not in the Helm chart. The chart remains usable
on Minikube or another Kubernetes cluster when the cluster provides a
NetworkPolicy-enforcing CNI, an Ingress controller, storage, and metrics.

## 6. Secrets management

### 6.1 Secret inventory

The generator creates nine independent values:

- PostgreSQL admin password.
- User, product, order, and notification database passwords.
- Redis password.
- JWT signing secret.
- Internal service token.
- Application admin password.

Values are generated with OpenSSL random bytes and are never printed by the
generator. The default output directory is `.secrets`, which is gitignored.

### 6.2 How secrets reach workloads

Compose mounts individual files under `/run/secrets`. Kubernetes mounts
selected keys from the existing Secret under `/run/secrets`. The shared
entrypoint reads the files, constructs `DATABASE_URL` and `REDIS_URL`, loads
JWT/internal/admin values where required, removes the `_FILE` variables, and
starts the application in the same process so signal handling is preserved.

Secret values are not placed in:

- Git-tracked files.
- Docker image layers.
- Plaintext Helm values.
- Rendered Kubernetes manifests.
- Workflow YAML.

GitHub Actions uses the automatically provided `GITHUB_TOKEN` for GHCR and
package operations. No registry password is hardcoded.

### 6.3 Local file permissions

The local secret directory is group-readable (`750`) and files are `640` so
non-root Compose containers can read mounted files through the host user's
group. This is a local-development tradeoff. The directory must still be
treated as sensitive, excluded from Git, and protected by host account and disk
security.

### 6.4 Production secret handling

For production, do not copy `.secrets` files manually between machines. Use a
secret manager and a Kubernetes integration such as External Secrets Operator,
Sealed Secrets, or HashiCorp Vault. The chart already accepts an existing
Secret, so the platform can create `microshop-secrets` without changing the
application manifests.

Rotation notes:

- Rotate JWT and internal-token values with a planned session/token impact
  window.
- Rotate each database role independently and restart only its consumer.
- Changing `ADMIN_PASSWORD` does not update an already-seeded admin because
  seeding uses `ON CONFLICT DO NOTHING`; update the stored admin credential
  through an explicit administrative procedure.
- Revoke registry credentials separately from application secrets.
- Never enable PostgreSQL statement-duration logging that can record
  credential-bearing role-management statements.

## 7. Private registry and image identity

Images are published to private GHCR packages:

```text
ghcr.io/momenlotfy/microshop-gateway
ghcr.io/momenlotfy/microshop-user-service
ghcr.io/momenlotfy/microshop-product-service
ghcr.io/momenlotfy/microshop-order-service
ghcr.io/momenlotfy/microshop-notification-service
ghcr.io/momenlotfy/microshop-test-runner
```

Every publish includes the full Git commit SHA as an immutable tag. Pushes to
`main` also update `latest`, but deployment uses the SHA tag to resolve a
digest and then deploys by digest. `latest` is a convenience pointer, not the
deployment identity.

After the first publish from the public fork, the packages initially appeared
public/inherited and anonymous manifest access succeeded. They were manually
changed to Private in GitHub package settings, after which anonymous token
requests returned HTTP 401 for all six packages. This is an operational step
that must be checked whenever a new package name is introduced; do not assume
that a new package inherits the desired visibility.

Authenticated access is proved in two ways:

- GitHub Actions logs in to GHCR before resolving and pulling image digests.
- Kubernetes pulls the private images using the `ghcr-pull`
  `imagePullSecret`.

For a workstation pull, use a credential with package-read permission and log
in without putting the token in shell history:

```bash
docker login ghcr.io
docker pull ghcr.io/momenlotfy/microshop-gateway:<full-git-sha>
```

### Signing and SBOM

Published image digests are signed with keyless Cosign using the GitHub Actions
OIDC identity. The pipeline also generates an SPDX JSON SBOM for each image,
attests it, pushes the attestation to the registry, and uploads the SBOM as a
workflow artifact. BuildKit provenance and SBOM generation are enabled during
the image build.

## 8. CI/CD and security tooling

### 8.1 CI triggers and publish rules

The CI workflow runs on pushes to `main` and `feat/**`, pull requests to
`main`, and manual dispatch.

- Pull requests build, test, and scan, but never publish or deploy.
- Feature-branch pushes build, test, and scan, but do not publish.
- Pushes to `main` publish after every gate passes.
- Manual dispatch can publish after every gate passes, which allows a controlled
  registry proof from a reviewed branch.

### 8.2 Gates

| Gate | Tool | Failure behavior |
| --- | --- | --- |
| Secret scanning | Gitleaks | Fails the workflow on detected leaks |
| Dockerfile lint | Hadolint | Fails at warning threshold |
| Helm rendering/security invariants | Helm plus `scripts/verify-helm.sh` | Fails on invalid or insecure rendered output |
| Kubernetes schema validation | kubeconform, strict mode | Fails on schema errors |
| Kubernetes policy lint | kube-linter | Fails on lint errors |
| Compose integration | Docker Compose plus `scripts/test.sh` | Fails if health, admin login, exposure, or tests fail |
| Image vulnerabilities | Trivy | Fails on fixable HIGH or CRITICAL findings |
| Static analysis | CodeQL | Reports JavaScript findings through GitHub code scanning |
| Dependency updates | Dependabot | Opens weekly update pull requests |

Trivy and Gitleaks results are uploaded as SARIF where supported. Publish jobs
depend on the secret scan, Dockerfile lint, Helm validation, Compose
integration, and image-scan jobs, so a failed gate prevents publication.

### 8.3 Deployment workflow

Deployment is manual. The operator supplies the full Git SHA whose images were
published. The workflow:

1. Logs in to GHCR with `GITHUB_TOKEN`.
2. Resolves every SHA tag to a digest.
3. Creates an ephemeral kind cluster.
4. Installs Calico, ingress-nginx, and metrics-server.
5. Generates ephemeral application secrets.
6. Creates the restricted namespace, application Secret, and GHCR
   `imagePullSecret`.
7. Installs the Helm chart by image digest.
8. Verifies Ingress health and generated-admin login.
9. Runs the Helm integration test.
10. Verifies that an unauthorized pod cannot reach PostgreSQL.
11. Checks HPA and pod/node metrics.
12. Deletes the ephemeral cluster.

The workflow uses the `production` GitHub Environment, allowing repository
administrators to add required reviewers or other environment protection rules.

### 8.4 Vulnerable-image proof

`security-scan-failure-proof.yml` is a manual workflow that scans an old,
known-vulnerable Node.js image with the same HIGH/CRITICAL fixable-vulnerability
gate. It is expected to fail. A green result from that workflow would mean the
proof image or scanner configuration needs investigation.

## 9. SRE considerations

### 9.1 Service-level indicators

Useful indicators for this system are:

- Gateway `/api/health` success rate and latency.
- Per-service readiness and restart count.
- HTTP 5xx rate by route and service.
- PostgreSQL connection saturation, query latency, storage growth, and backup
  age.
- Redis memory use, eviction/rejection behavior, stream length, and consumer
  lag.
- HPA current/desired replicas and metrics availability.
- Ingress controller request rate, latency, and upstream errors.

The optional `monitoring/prometheus-rules.yaml` contains starter alerts for
gateway availability, pod restarts, HPA saturation, and persistent-volume
capacity. It requires Prometheus Operator and a blackbox exporter target for
the gateway health endpoint. Monitoring was not installed into the local kind
cluster because the laptop was resource-constrained; the rules are therefore an
optional production starting point, not a claim that Grafana dashboards were
operated during the task.

### 9.2 Reliability controls already present

- Multiple replicas and PodDisruptionBudgets for stateless services.
- Readiness, liveness, and startup probes with distinct purposes.
- HPA with controlled scale-up.
- Resource requests/limits.
- NetworkPolicies and restricted Pod Security.
- Persistent volumes for PostgreSQL and Redis.
- Health-gated Compose startup.
- Integration tests in Compose and Kubernetes.
- Immutable image tags and digest-based deployment.
- Signed images and SBOM attestations.

### 9.3 Backup and restore

Logical PostgreSQL backup and restore scripts are provided for Compose and
Kubernetes. See `docs/RUNBOOK.md` for commands and safety checks. A backup is
not considered verified until it has been restored into a disposable target and
the application health and representative data have been checked.

Redis AOF/RDB persistence protects against ordinary container restart, but it
is not a substitute for a managed Redis backup policy where notification or
session data must survive volume loss.

### 9.4 Known limitations

- PostgreSQL and Redis are single-replica in the supplied topology.
- The local Compose secret store is group-readable for non-root container
  access.
- Compose `no-new-privileges` is omitted for the documented Snap
  Docker/AppArmor compatibility reason.
- TLS is chart-supported but requires an environment-provided certificate.
- Prometheus/Grafana are optional and were not operated as part of the local
  proof.
- The original upstream commit contained development credential placeholders.
  Current files remove them and Gitleaks reports no leaks, but literal
  secret-free history would require a separate history-rewrite decision.

## 10. FinOps and resource efficiency

### 10.1 Runtime sizing

Default Kubernetes requests and limits are intentionally small:

| Workload | CPU request | Memory request | CPU limit | Memory limit |
| --- | ---: | ---: | ---: | ---: |
| Each stateless service replica | 100m | 64Mi | 500m | 256Mi |
| PostgreSQL | 100m | 128Mi | 500m | 512Mi |
| Redis | 50m | 64Mi | 500m | 384Mi |

At two replicas per stateless service, application requests total 1 CPU and
640Mi memory before PostgreSQL, Redis, Ingress, metrics, and system pods.
Observed local pod memory use was far below the limits during verification,
which supports keeping requests modest and letting HPA add replicas only under
sustained CPU pressure.

### 10.2 Cost controls

- Alpine images and removal of package managers reduce image size and attack
  surface.
- GitHub Actions cache is used for image builds.
- Publish jobs run only after cheaper validation gates pass.
- Pull requests do not publish images or deploy clusters.
- The deployment proof cluster is ephemeral and deleted automatically.
- SHA tags provide traceability; old package versions should be pruned under a
  documented retention policy that preserves rollback and audit requirements.
- HPA maximums prevent unbounded replica growth.
- Resource limits prevent one service from consuming the whole node.

For a cloud deployment, the main cost drivers would be the Kubernetes control
plane/nodes, load balancer, persistent volumes, registry storage/egress,
managed PostgreSQL/Redis, log retention, and metrics retention. Compose is
cheaper for a single host because it has no control-plane or load-balancer
cost, but it also provides no multi-node scheduling or self-healing across
hosts.

## 11. Docker Compose versus Kubernetes

| Concern | Docker Compose | Kubernetes with Helm |
| --- | --- | --- |
| Primary use | Local development and single-host operation | Replicated deployment and platform operations |
| Entry point | Gateway published on `127.0.0.1:8080` | Ingress routes only to gateway |
| Internal exposure | Internal Docker networks; no internal host ports | ClusterIP Services plus NetworkPolicies |
| Scaling | One container per service by default | Two replicas by default, HPA to five |
| Self-healing | Container restart policy | Replica reconciliation, probes, PDBs |
| Configuration | Compose file and `.env.example` non-secret settings | Helm values and templates |
| Secrets | Generated files mounted under `/run/secrets` | Existing Kubernetes Secret mounted under `/run/secrets` |
| Data | Named Docker volumes | PersistentVolumeClaims |
| Network isolation | Separate edge/app/data/cache networks | Default-deny NetworkPolicies with explicit flows |
| Security context | Non-root, read-only root, dropped capabilities | Restricted Pod Security, non-root, read-only root, dropped capabilities, seccomp |
| Deployment identity | Locally built images or pulled SHA tags | Private registry images deployed by digest |
| Operational cost | Low; one host | Higher; cluster, Ingress, storage, metrics, platform operations |
| Failure domain | The host | Pods can be rescheduled, but supplied PostgreSQL/Redis remain single-replica |
| Best fit | Fast local verification and small single-host deployments | Production-style rollout, scaling, policy, and availability controls |

## 12. Acceptance evidence

`docs/EVIDENCE.md` maps each task requirement to the implementation and the
recorded verification result, including workflow run identifiers for CI,
deployment, and the expected security-scan failure.

## 13. Operational references

- `README.md` for the shortest local start path.
- `helm/microshop/README.md` for chart-specific values and registry deployment.
- `docs/RUNBOOK.md` for incident, backup, restore, rotation, and rollback
  procedures.
- `docs/EVIDENCE.md` for acceptance proof and screenshot/log collection.
