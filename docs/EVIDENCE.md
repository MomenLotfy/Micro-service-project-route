# Microshop Acceptance Evidence

This file maps the task requirements to the implementation and recorded
verification. Workflow run identifiers are included so the evidence can be
reopened in GitHub Actions. Screenshots should be captured from the linked
pages and from a healthy local stack; do not include secret values, tokens, or
password files in screenshots.

## 1. Recorded verification summary

| Area | Evidence | Result |
| --- | --- | --- |
| Docker Compose | Local verification and GitHub Actions Compose integration job | Gateway and all four internal services healthy; admin login accepted; only gateway published; integration tests passed |
| Kubernetes local | kind cluster with Calico, ingress-nginx, metrics-server | Five stateless services at two replicas; PostgreSQL/Redis ready; Ingress health OK; admin login accepted; Helm integration test passed; NetworkPolicy block verified; HPA metrics available |
| CI on `main` | GitHub Actions run `53022589518` | Secret scan, hadolint, Helm/kubeconform/kube-linter, Compose integration, Trivy, and GHCR publish succeeded |
| CodeQL on `main` | GitHub Actions run `53022589505` | JavaScript analysis succeeded |
| Private registry | Six GHCR packages changed to Private; anonymous token checks | HTTP 401 for gateway, user, product, order, notification, and test-runner packages |
| Kubernetes deploy from registry | GitHub Actions run `53045677449` | Private images pulled by digest with `imagePullSecret`; Ingress health OK; admin login accepted; Helm test passed; NetworkPolicy `BLOCKED_AS_EXPECTED`; `MICROSHOP_KIND_DEPLOY_OK` |
| Vulnerable-image gate | GitHub Actions run `53021338752` | Expected failure: Trivy found fixable HIGH/CRITICAL vulnerabilities and exited non-zero |

## 2. Requirement matrix

### Part A — Docker

| Requirement | Implementation | Verification |
| --- | --- | --- |
| Dockerfiles for all five services | `services/*/Dockerfile`; gateway includes frontend | Hadolint and image builds pass in CI |
| Compose runs full system | `docker-compose.yml` | Compose integration job passes |
| Only gateway externally reachable | Gateway binds `127.0.0.1:8080`; internal networks for app/data/cache | `scripts/verify-compose.sh` asserts published ports |
| Healthchecks and restart policy | Image and Compose healthchecks; `restart: unless-stopped` | Stack reaches healthy state in local and CI runs |
| Container hardening | Non-root, digest-pinned Alpine, read-only root, dropped capabilities, resource limits | Dockerfile/Compose inspection and Trivy/hadolint gates |

### Part B — Kubernetes

| Requirement | Implementation | Verification |
| --- | --- | --- |
| Manifests for all components | Helm chart with Deployments, StatefulSets, Services, Ingress, HPA, PDB, NetworkPolicies | `scripts/verify-helm.sh`, kubeconform, kube-linter |
| Gateway through Ingress | Ingress routes only to gateway | Local and CI Ingress health checks pass |
| Probes | Startup/readiness HTTP health; liveness TCP | Rollouts complete; dependency-aware readiness verified |
| Resource requests/limits | Set for application and data workloads | Offline chart assertions and kube-linter |
| More than one stateless replica | Two replicas by default | Local and CI pod listings show two replicas per service |
| NetworkPolicies | Default deny plus explicit required flows | Unauthorized PostgreSQL access returns `BLOCKED_AS_EXPECTED` under Calico |
| Pod security | Restricted namespace, non-root, no privilege escalation, dropped capabilities, seccomp, no token automount | Chart assertions and successful restricted deployment |

### Part C — Secrets

| Requirement | Implementation | Verification |
| --- | --- | --- |
| No secrets in Git/images/plaintext manifests | Generated files, Docker secret mounts, existing Kubernetes Secret, secret-file entrypoint | Gitleaks and rendered-chart checks pass |
| Database, Redis, JWT, internal-token, admin secrets | Nine independently generated values | Compose and Kubernetes admin login succeed with generated password |
| Secret generation script | `scripts/generate-secrets.sh` | Generates nine files without printing values |
| Production approach documented | External Secrets, Sealed Secrets, or Vault in `docs/DOCUMENTATION.md` | Documentation review |

### Part D — Private registry

| Requirement | Implementation | Verification |
| --- | --- | --- |
| Private registry | Private GHCR packages | Anonymous token requests return HTTP 401 |
| Authenticated Docker pull | GHCR login in deployment workflow; workstation login documented | Deployment workflow resolves and pulls private digests |
| Kubernetes pull secret | `ghcr-pull` `imagePullSecret` | CI kind deployment pulls all private images |
| SHA tags | Full Git SHA tag on every publish; `latest` only as an additional main pointer | Publish jobs and deployment by digest succeed |

### Part E — GitHub Actions CI/CD

| Requirement | Implementation | Verification |
| --- | --- | --- |
| Run on push and pull request | CI triggers for `main`, `feat/**`, and PRs to `main` | Branch, PR, and main runs recorded |
| Run `scripts/test.sh` against running stack | Compose integration job and internal test runner | Integration tests pass |
| Build five images | Five service images plus test runner | Matrix build/scan jobs pass |
| Scan and fail on fixable HIGH/CRITICAL | Trivy gate with exit code 1 | Current images pass; vulnerable proof image fails |
| Push only after scan passes | Publish job depends on all gates | PR publish is skipped; main publish succeeds after gates |
| Deploy to Kubernetes | Manual deploy workflow | Run `53045677449` succeeds |
| GitHub Secrets, nothing hardcoded | `GITHUB_TOKEN` for GHCR; ephemeral generated app secrets in deploy | Workflow inspection and successful runs |

### Part F — Security tooling

| Requirement | Tool |
| --- | --- |
| Secret scanning | Gitleaks |
| Image/dependency vulnerability scanning | Trivy |
| Dockerfile linting | Hadolint |
| Static analysis | CodeQL |
| Kubernetes manifest validation | kubeconform and kube-linter |
| Automated dependency updates | Dependabot |

### Bonus items

| Bonus | Status |
| --- | --- |
| Cosign signing and SBOM | Implemented for published digests; SPDX SBOM artifacts and attestations produced |
| Helm chart | Implemented and verified |
| Horizontal Pod Autoscaler | Implemented for five stateless services; metrics verified |
| TLS on Ingress and registry | Local CA certificate issued for `microshop.local`; HTTPS health verified with CA validation, HTTP returns 308, and GHCR is HTTPS. Production still requires a publicly trusted certificate |
| Prometheus/Grafana monitoring | Lightweight Prometheus, Grafana, blackbox exporter, and kube-state-metrics operated locally; all four Prometheus targets were up, gateway probe_success was 1, five alert rules loaded, and the Microshop Overview dashboard was provisioned |
| SRE load and resilience drills | k6 completed 664 requests with 0% failures, p95 996 ms, and gateway HPA scaling from 2 to 4 replicas; pod deletion and rolling restart caused no failed health checks; forward rollout and rollback each completed in 81 seconds |
| FinOps resource governance | ResourceQuota and LimitRange applied to application and monitoring namespaces; cost-allocation labels added; memory requests right-sized from measured use; image, CI, registry-retention, and unit-economics model documented |
| NetOps verification and observability | Flow matrix and incident triage documented; blackbox probes cover all five service health endpoints; CoreDNS metrics and network alerts added; Microshop Network Grafana dashboard provisioned; allowed and unauthorized network flows verified with `NETOPS_VERIFY_OK` |

## 3. Screenshot and log checklist

Capture these without secret values:

1. `docker compose ps` showing healthy containers and only gateway published.
2. `GET /api/health` showing `status: ok` and every service `up`.
3. GitHub Actions CI run `53047973432` showing all jobs successful.
4. GitHub Actions deploy run `53045677449` showing
   `MICROSHOP_KIND_DEPLOY_OK`.
5. GHCR package pages showing Private visibility and SHA tags.
6. Trivy results for a current image and the expected failure in run
   `53021338752`.
7. Kubernetes pods, HPA, PDB, Ingress, and NetworkPolicies from a local or CI
   deployment.
8. CodeQL and Dependabot pages showing the configured security tooling.

`scripts/collect-evidence.sh` can collect the corresponding terminal evidence
in text form. Review it before sharing.

## 4. Honest limitations

- PostgreSQL and Redis are single-replica in the supplied topology.
- Local Ingress TLS uses a local CA; production requires a publicly trusted certificate and automated renewal.
- Local monitoring has seven-day Prometheus retention and no Alertmanager notification receiver; production needs external alert routing and long-term storage.
- Compose omits `no-new-privileges` for the documented Snap Docker/AppArmor
  compatibility reason; Kubernetes disables privilege escalation directly.
- The original upstream commit contained development credential placeholders.
  Current files remove them and Gitleaks reports no leaks, but literal
  secret-free history would require a separate history-rewrite decision.
