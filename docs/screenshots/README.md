# Microshop Submission Screenshots

Capture the screenshots below in order and save them in this folder with the
exact file names shown. Do not include secret values, tokens, password files,
or private keys in any screenshot.

## Required screenshots

| # | File name | Capture | What must be visible |
|---|---|---|---|
| 01 | `01-ci-main-success.png` | [Latest CI run 53305687708](https://github.com/MomenLotfy/Micro-service-project-route/actions/runs/53305687708) | Successful workflow, `main`, and the successful validation, scan, integration, and publish jobs |
| 02 | `02-codeql-main-success.png` | [Latest CodeQL run 53305687657](https://github.com/MomenLotfy/Micro-service-project-route/actions/runs/53305687657) | Successful CodeQL workflow on `main` |
| 03 | `03-kubernetes-deploy-success.png` | [Deployment run 53081622366](https://github.com/MomenLotfy/Micro-service-project-route/actions/runs/53081622366) | Successful deployment and `MICROSHOP_KIND_DEPLOY_OK` in the log |
| 04 | `04-trivy-vulnerable-image-failure.png` | [Security-gate proof run 53021338752](https://github.com/MomenLotfy/Micro-service-project-route/actions/runs/53021338752) | Expected failure caused by fixable HIGH/CRITICAL vulnerabilities |
| 05 | `05-ghcr-private-packages.png` | [GitHub Packages](https://github.com/MomenLotfy?tab=packages) | All six `microshop-*` packages marked **Private** |
| 06 | `06-ghcr-gateway-sha-tag.png` | Open `microshop-gateway` from GitHub Packages | Private visibility and a full Git SHA image tag |
| 07 | `07-github-security.png` | [Repository Security](https://github.com/MomenLotfy/Micro-service-project-route/security), Code scanning, and Dependabot | Secret scanning, push protection, CodeQL, and Dependabot configuration/results |
| 08 | `08-kubernetes-resources-health.png` | Local terminal commands below | Deployments, StatefulSets, pods, Services, Ingress, HPA, PDB, and HTTPS health with every service `up` |
| 09 | `09-prometheus-grafana-overview.png` | Prometheus targets and Grafana **Microshop Overview** | Targets UP and the overview dashboard with live panels |
| 10 | `10-sre-drills.png` | k6, resilience, and rollback outputs, or the measured results in `docs/SRE.md` | 0% k6 failures, HPA scale-up, resilience result, and rollback result |
| 11 | `11-finops-report.png` | `./scripts/finops-report.sh` and the namespace quotas | ResourceQuota, LimitRange, requests, and cost-governance output |
| 12 | `12-netops-verify.png` | `./scripts/netops-verify.sh` | Allowed flows, blocked unauthorized flows, and final `NETOPS_VERIFY_OK` |
| 13 | `13-grafana-network-prometheus.png` | Grafana **Microshop Network** and Prometheus targets | Five service probes UP, CoreDNS UP, and network dashboard panels |
| 14 | `14-prometheus-targets.png` | Prometheus **Targets** page | All active targets UP, including the five service probes and CoreDNS |

## Local capture commands

Kubernetes resources and HTTPS health:

```bash
kubectl --context kind-microshop -n microshop \
  get deploy,statefulset,pods,svc,ingress,hpa,pdb

curl -sk --resolve microshop.local:18443:127.0.0.1 \
  https://microshop.local:18443/api/health
```

Prometheus:

```bash
kubectl --context kind-microshop -n microshop-monitoring \
  port-forward service/prometheus 9090:http
```

Open <http://localhost:9090/targets>.

Grafana:

```bash
kubectl --context kind-microshop -n microshop-monitoring \
  port-forward service/grafana 3000:http
```

Open:

- <http://localhost:3000/d/microshop-overview/microshop-overview>
- <http://localhost:3000/d/microshop-network/microshop-network>

FinOps and NetOps:

```bash
./scripts/finops-report.sh
./scripts/netops-verify.sh
```

## Final submission package

Submit all of the following:

1. The repository link:
   <https://github.com/MomenLotfy/Micro-service-project-route>
2. This screenshots folder with all 13 numbered screenshots.
3. The implementation report PDF, if the submission channel accepts an
   attachment.
4. A short note pointing the reviewer to the main `README.md`,
   `docs/EVIDENCE.md`, and `docs/DOCUMENTATION.md`.

Before submitting, revoke any temporary registry token that is no longer
needed and check every screenshot for secrets.

## Screenshot gallery

### CI on main

![CI on main](01-ci-main-success.png)

### CodeQL on main

![CodeQL on main](02-codeql-main-success.png)

### Kubernetes deployment

![Kubernetes deployment](03-kubernetes-deploy-success.png)

### Trivy security gate

![Trivy security gate](04-trivy-vulnerable-image-failure.png)

### Private GHCR packages

![Private GHCR packages](05-ghcr-private-packages.png)

### Gateway SHA tag

![Gateway SHA tag](06-ghcr-gateway-sha-tag.png)

### GitHub Security

![GitHub Security](07-github-security.png)

### Kubernetes resources and health

![Kubernetes resources and health](08-kubernetes-resources-health.png)

### Grafana Overview

![Grafana Overview](09-prometheus-grafana-overview.png)

### SRE drill results

![SRE drill results](10-sre-drills.png)

### FinOps report

![FinOps report](11-finops-report.png)

### NetOps verification

![NetOps verification](12-netops-verify.png)

### Grafana Network dashboard

![Grafana Network dashboard](13-grafana-network-prometheus.png)

### Prometheus targets

![Prometheus targets](14-prometheus-targets.png)
