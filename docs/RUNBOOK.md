# Microshop Operations Runbook

## 1. First checks during an incident

1. Check gateway health:

   ```bash
   curl --fail http://127.0.0.1:8080/api/health
   ```

   For Kubernetes Ingress, use the configured host and Ingress address. For a
   local kind cluster mapped to port 18080:

   ```bash
   curl --fail --header 'Host: microshop.local' \
     http://127.0.0.1:18080/api/health
   ```

2. Identify which service is not `up` in the aggregated health response.
3. Check the failing service's readiness, restarts, events, and recent logs.
4. Check PostgreSQL and Redis before restarting application pods. Restarting
   every application pod during a shared dependency outage usually makes the
   incident worse.
5. Record the deployed image SHA/digest before changing anything.

Never paste secret files, tokens, database URLs, or full environment dumps into
incident tickets or screenshots.

## 2. Docker Compose operations

Start or update:

```bash
SECRET_GID="$(id -g)" docker compose up --build -d --wait
./scripts/verify-compose.sh
```

Inspect status and logs:

```bash
docker compose ps
docker compose logs --tail=200 gateway
docker compose logs --tail=200 user-service product-service order-service notification-service
docker compose logs --tail=200 postgres redis
```

Run integration tests:

```bash
SECRET_GID="$(id -g)" docker compose --profile test run --rm test-runner ./scripts/test.sh
```

Stop while preserving volumes:

```bash
docker compose down
```

Do not use `docker compose down -v` during an incident unless data deletion has
been explicitly approved and a verified backup exists.

## 3. Kubernetes operations

Always name the context explicitly:

```bash
kubectl --context <context> --namespace microshop get pods,services,ingress,pvc,hpa,pdb
kubectl --context <context> --namespace microshop get events --sort-by=.lastTimestamp
helm status microshop --kube-context <context> --namespace microshop
```

Inspect a workload:

```bash
kubectl --context <context> --namespace microshop describe deployment/gateway
kubectl --context <context> --namespace microshop logs deployment/gateway --tail=200
kubectl --context <context> --namespace microshop top pods
kubectl --context <context> --namespace microshop get hpa
```

Run the chart integration test:

```bash
helm test microshop --kube-context <context> --namespace microshop
```

Check that only the gateway is externally routed:

```bash
kubectl --context <context> --namespace microshop get services
kubectl --context <context> --namespace microshop get ingress
kubectl --context <context> --namespace microshop get networkpolicies
```

All application/data Services should be ClusterIP. The Ingress backend should
be the gateway Service only.

## 4. PostgreSQL backup

Create a timestamped logical backup from Compose:

```bash
./scripts/backup-postgres.sh compose
```

Create one from Kubernetes:

```bash
./scripts/backup-postgres.sh kubernetes <context> microshop
```

Backups are written under `backups/` by default and are gitignored. Store
production backups in encrypted object storage with retention and access
controls. Record the backup timestamp, source environment, image SHA, and
restore-test result.

## 5. PostgreSQL restore

Restore is destructive to the target database state. Restore into a disposable
environment first whenever possible.

Compose restore requires explicit confirmation:

```bash
CONFIRM_RESTORE=yes ./scripts/restore-postgres.sh compose backups/<file>.sql
```

Kubernetes restore requires explicit confirmation and an explicit context:

```bash
CONFIRM_RESTORE=yes ./scripts/restore-postgres.sh \
  kubernetes backups/<file>.sql <context> microshop
```

After restore:

1. Restart or roll the application workloads if connections were interrupted.
2. Check `/api/health`.
3. Log in as admin.
4. Verify representative users, products, orders, and notifications.
5. Run integration tests against a non-production target.

## 6. Rollback

### Kubernetes application rollback

Prefer redeploying the previous known-good image SHA through the manual deploy
workflow or Helm values. Digest-based deployment makes the target unambiguous.

Helm release rollback is also available:

```bash
helm history microshop --kube-context <context> --namespace microshop
helm rollback microshop <revision> \
  --kube-context <context> --namespace microshop --wait
```

Do not roll back database schema or data implicitly with an application
rollback. Assess migration compatibility separately.

### Compose rollback

Check out or pull the previous known-good image SHA, then recreate the stack
without deleting volumes:

```bash
docker compose down
SECRET_GID="$(id -g)" docker compose up -d --wait
./scripts/verify-compose.sh
```

## 7. Secret rotation

1. Generate replacement values in the secret manager, not in Git.
2. Update the Compose secret files or Kubernetes Secret.
3. Restart only the workloads that consume the changed value.
4. Verify health and admin login.
5. Revoke the old value where the provider supports revocation.

Special cases:

- JWT rotation invalidates existing tokens.
- Internal-token rotation must be coordinated across gateway and services.
- Database passwords are per-service and can be rotated independently.
- Changing the admin password file does not update an already-seeded admin.
- Registry credential rotation is separate from application secret rotation.

## 8. Registry and supply-chain checks

Verify anonymous access is rejected for a private package:

```bash
curl -sS -o /dev/null -w '%{http_code}\n' \
  'https://ghcr.io/token?service=ghcr.io&scope=repository:momenlotfy/microshop-gateway:pull'
```

The expected result for a private package is `401`.

Verify a published image signature with Cosign using the GitHub Actions OIDC
issuer and the repository workflow identity expected by your policy. Verify the
SBOM attestation before promotion to a higher environment.

When a new GHCR package name is introduced, check its visibility immediately
after the first publish. New packages from a public repository may not have the
visibility the operator expects.

## 9. Common failure patterns

### Ingress returns 503 immediately after Helm succeeds

Gateway pods can be Ready before ingress-nginx has propagated endpoints. The
deployment script retries Ingress health for up to two minutes. If 503 persists,
check gateway endpoints, Ingress controller logs, NetworkPolicy labels for the
controller namespace/pods, and whether the CNI enforces policy as expected.

### Application pods cannot resolve PostgreSQL or Redis

Check data pod readiness and Service endpoints. Headless Services do not publish
unready endpoints by default, so DNS can fail while PostgreSQL or Redis is
still initializing. Application startup retries handle short delays; persistent
failure requires checking PVC binding, image pulls, and data-pod logs.

### HPA shows unknown CPU

Check metrics-server or the cloud metrics API, then `kubectl top pods`. HPA
objects can exist before metrics are available. The deployment script retries
pod metrics collection for up to two minutes.

### Compose secret permission denied

Confirm the stack was started with the host group ID:

```bash
SECRET_GID="$(id -g)" docker compose up -d --wait
```

Starting a later Compose command without `SECRET_GID` can recreate data
containers with the default group and break secret-file access.

### Admin login fails after password-file change

The admin user is seeded once. Changing `.secrets/admin_password` does not
change the stored password hash. Use the original generated password or perform
an explicit admin credential reset procedure.

## 10. Evidence collection

Collect non-secret evidence with:

```bash
./scripts/collect-evidence.sh
```

The script prints Git state, Compose status/health when available, Kubernetes
status when `MICROSHOP_KUBE_CONTEXT` is set, recent GitHub workflow runs when
`gh` is authenticated, and anonymous GHCR access status. Review output before
sharing it; operational metadata can still be sensitive even when secret values
are excluded.
