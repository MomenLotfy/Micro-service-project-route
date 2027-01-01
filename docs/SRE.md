# SRE Operating Model

## Service level indicators

| SLI | Measurement | Source |
| --- | --- | --- |
| Gateway availability | Successful health probes divided by all health probes | Blackbox exporter |
| Gateway latency | Health-probe duration and load-test request duration | Blackbox exporter and k6 |
| Error rate | Failed load-test requests divided by all requests | k6 |
| Replica availability | Available replicas compared with desired replicas | kube-state-metrics |
| Recovery time | Time from a drill action until health succeeds and rollout completes | Resilience and rollback drills |
| Data recovery | Time to restore the four application databases into an isolated target | Restore drill |

The health endpoint is dependency-aware: it reports the gateway and the
user, product, order, and notification services, including database and
Redis checks. It is a useful synthetic availability signal, but production
SLOs should also use real user request success and latency from ingress or
application metrics.

## Service level objectives

These are starting objectives for a production deployment, not claims about
the local laptop environment:

| Objective | Target | Window |
| --- | ---: | --- |
| Gateway availability | 99.9% | 30 days |
| Successful API requests | 99.9% | 30 days |
| Health-check p95 latency | Below 1 second | 30 days |
| API p95 latency | Below 500 ms | 30 days |
| Critical alert acknowledgement | Below 15 minutes | Per incident |
| Database restore drill | At least monthly | Calendar month |

A 99.9% monthly availability objective allows about 43 minutes of downtime
in a 30-day month. That is the error budget. When more than half of the
budget is consumed in the first half of the window, freeze risky changes,
prioritize reliability work, and require a rollback plan for every release.
When the budget is exhausted, only reliability and security fixes should
ship until the next window or an explicit risk acceptance is recorded.

## Load testing

Run the bounded local load test:

```bash
./scripts/run-load-test.sh
```

The test ramps to 15 virtual users, checks the dependency-aware health
endpoint, and fails if the error rate reaches 1%, p95 latency reaches one
second, or p99 latency reaches two seconds. It is intentionally small for a
resource-constrained laptop. Production capacity testing should use
representative read/write journeys, production-like data volume, a separate
environment, and explicit stop conditions.

Watch HPA replicas, CPU, memory, database connections, Redis latency, and
error rate during the test. A load test that only proves the health endpoint
does not prove checkout or order-write capacity.

## Resilience drills

Run one gateway pod deletion and one rolling restart while continuously
checking HTTPS health:

```bash
./scripts/resilience-drill.sh
```

The drill records recovery time and failed health checks. PodDisruptionBudget
keeps at least one gateway replica available during voluntary disruptions,
and readiness probes prevent traffic from reaching pods whose dependencies
are unavailable.

## Rollback drill

```bash
./scripts/rollback-drill.sh
```

The local drill performs a gateway rollout and then rolls it back with
`kubectl rollout undo`, measuring both directions and verifying health. In
production, prefer rolling back the Helm release or redeploying the previous
immutable image digest. Database migrations must be backward-compatible or
have a separately tested restore path; an application rollback does not undo
data changes.

## Backup, RPO, and RTO

The current backup is a logical PostgreSQL dump of the four application
databases. The restore drill verified all four databases and their public
tables in an isolated container.

- **RPO:** Determined by backup frequency. A daily backup has an RPO of up
  to 24 hours. Production should use managed backups plus point-in-time
  recovery if the business cannot tolerate that loss.
- **RTO:** Measured by the restore drill plus application startup,
  verification, DNS, and traffic restoration. A database-only restore time
  is not the full service RTO.
- **Redis:** Treat Redis as cache/queue state that must be reconstructable
  or explicitly backed up according to the data it holds. Do not assume AOF
  alone is a disaster-recovery strategy.

## Incident response

1. Confirm impact from the synthetic probe, dashboard, and real user reports.
2. Declare severity and assign an incident commander.
3. Stop risky deploys and preserve logs, metrics, and recent change history.
4. Mitigate first: rollback, scale, fail over, or disable the failing path.
5. Communicate status at a fixed cadence.
6. Verify recovery with health, synthetic checks, and user journeys.
7. Write a blameless postmortem with timeline, root cause, detection gaps,
   and owned corrective actions.

Use `docs/INCIDENT_TEMPLATE.md` during an incident and
`docs/POSTMORTEM_TEMPLATE.md` after recovery.

## Production gaps

The local proof does not include multi-node failure, zone failure, managed
database failover, Alertmanager routing, log aggregation, tracing, real user
metrics, or production traffic. Those require a production-like environment
and should not be claimed from the kind cluster results.


## Measured local drill results

Measured on the local kind cluster on 1 January 2027. These are laptop
results, not production capacity claims.

- The first bounded k6 run completed 704 health requests with 0% failed
  requests, 100% successful checks, p95 latency of 848 ms, and p99 latency
  of 1.46 s. Gateway CPU reached 228% of its request, but the previous
  120-second HPA scale-up stabilization window prevented scaling during the
  two-minute test.
- HPA scale-up stabilization was changed to zero while retaining a policy of
  at most one additional pod per minute. The repeated k6 run completed 664
  requests with 0% failures, 100% successful checks, p95 latency of 996 ms,
  and p99 latency of 1.36 s. The gateway HPA scaled from two to four
  replicas during the test.
- Deleting one gateway pod caused no failed HTTPS health checks; the first
  successful check was recorded after one second.
- A gateway rolling restart also caused no failed HTTPS health checks; the
  first successful check was recorded after one second.
- A gateway forward rollout completed in 81 seconds and the subsequent
  `kubectl rollout undo` rollback completed in 81 seconds. HTTPS health was
  verified after both directions.
- The isolated PostgreSQL restore drill restored all four application
  databases in 21 seconds. This is database restore time, not full service
  RTO.
