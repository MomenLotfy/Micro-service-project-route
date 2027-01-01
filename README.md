# Microshop: 5 microservices + frontend + Postgres + Redis

```
 Browser (frontend/)
    │  HTTP  /  and  /api/*
    ▼
 ┌──────────────┐  JWT auth · Redis rate-limit · token revocation · serves the SPA
 │   gateway    │──────────────────────────────────────────────────────────────┐
 └──┬────┬────┬─┘                                                              │
    │    │    │    (x-internal-token + x-user-* headers)                       │
    ▼    ▼    ▼                       ▼                                         │
 user-svc  product-svc ◄── HTTP ── order-svc        notification-svc           │
 :3001     :3002     (reserve/release) :3003          :3004                     │
    │         │                         │                ▲                      │
    │         │                         │   Redis Stream │ "events"             │
    └─────────┴──── publish events ─────┴───────────────┘                      │
    │         │                         │                │                      │
 users_db  products_db              orders_db      notifications_db   (Postgres, one DB per service)
    └─────────────── Redis: cache · sessions/revocation · rate limit · event stream ──┘
```

| Service | Responsibility | Data | Cache / Redis use |
|---|---|---|---|
| **gateway** | Single entry point, JWT verification, routing, frontend hosting, aggregated `/api/health` | none | rate limiting, revoked-token check |
| **user-service** | Register / login / logout / profile / admin user list | `users_db` | profile cache, token blacklist, login brute-force counter |
| **product-service** | Catalogue + admin CRUD + atomic stock reservation | `products_db` | cache-aside for list & items, invalidated on every write |
| **order-service** | Place / list / cancel orders (saga: reserve stock → persist → compensate on failure), idempotency keys | `orders_db` | per-user order cache, idempotency keys |
| **notification-service** | Consumes domain events and creates in-app notifications | `notifications_db` | Redis Streams consumer group, unread-count cache |

Events on the `events` stream: `user.registered`, `order.created`, `order.cancelled`, `product.created`.

## Run with Docker (recommended)

```bash
./scripts/generate-secrets.sh
SECRET_GID="$(id -g)" docker compose up --build -d
```
Open **http://localhost:8080**. The admin email is `admin@shop.local` by default; the generated password is stored in `.secrets/admin_password`.

The generated secret directory is group-readable (`750`/`640`) so the
non-root Postgres and Redis users can read their mounted secret files through
the supplementary `SECRET_GID` group. Keep that group limited to your own
account.

Only the gateway is exposed, bound to `127.0.0.1:8080` by default. Postgres,
Redis, and the internal services stay on internal Docker networks.

Verify the running stack and run the integration suite from the internal
test-runner profile:

```bash
./scripts/verify-compose.sh
docker compose --profile test run --rm test-runner
```

Do not publish Postgres or Redis ports to run the tests.

## Run with Kubernetes (Helm)

The Helm chart in `helm/microshop` deploys two replicas of each stateless
service, Postgres and Redis StatefulSets with persistent volumes, a
gateway-only Ingress, autoscaling, disruption budgets, and default-deny
NetworkPolicies. Secrets are created outside Helm from generated files and
mounted only into the pods that need them.

Validate the chart without contacting a cluster:

    ./scripts/verify-helm.sh

Create the restricted namespace and Secret with an explicit context, then
install the chart as documented in `helm/microshop/README.md`.

## Run without Docker

Needs Node 20+, PostgreSQL 14+ binaries and `redis-server` on the PATH (run as a non-root user):

```bash
./scripts/run-local.sh           # starts Postgres(5433), Redis(6380), all services, gateway(8080)
./scripts/run-local.sh --test    # same, then runs the API/integration suite
```

## Tests

* `tests/e2e.test.js`: 21 API/integration tests through the gateway, checking Postgres and Redis directly:
  health of every service's DB + cache, frontend serving, security (gateway bypass, header spoofing,
  path traversal to internal routes, roles), registration/login/bcrypt storage, cache HIT/MISS and
  invalidation, cross-service ordering, no partial reservation on insufficient stock, idempotency,
  order isolation between users, cancel → stock release, **no overselling under 12 concurrent orders**,
  async notifications via Redis Streams (all events acked), logout revocation, rate-limit headers.
* `tests/ui.test.js`: 3 headless-browser tests of the real frontend: register → shop → cart → order →
  stock updates → notifications badge → cancel → logout, plus the admin flow and error handling.

## API (through the gateway)

| Method | Path | Auth |
|---|---|---|
| POST | `/api/users/register`, `/api/users/login` | public |
| POST | `/api/users/logout` · GET/PATCH `/api/users/me` | user |
| GET | `/api/users` | admin |
| GET | `/api/products`, `/api/products/:id` | public |
| POST/PATCH/DELETE | `/api/products[/:id]` | admin |
| POST | `/api/orders` (optional `Idempotency-Key` header) | user |
| GET | `/api/orders`, `/api/orders/:id` · POST `/api/orders/:id/cancel` | user (own) / admin |
| GET | `/api/notifications`, `/api/notifications/unread-count` | user |
| POST | `/api/notifications/:id/read`, `/api/notifications/read-all` | user |
| GET | `/api/health` | public |


## Documentation and evidence

- [Full platform documentation](docs/DOCUMENTATION.md)
- [Operations runbook](docs/RUNBOOK.md)
- [Acceptance evidence](docs/EVIDENCE.md)
- [TLS and monitoring](docs/MONITORING_AND_TLS.md)
- [SRE operating model](docs/SRE.md)
- [FinOps operating model](docs/FINOPS.md)
- [NetOps operating model](docs/NETOPS.md)

## Project layout

```
docker-compose.yml   infra/ (Postgres/Redis)   .secrets/ (generated; ignored)
frontend/            index.html · app.js · styles.css (vanilla JS, no build step)
services/<name>/     package.json · Dockerfile · src/index.js · src/lib/ (copied from shared/)
shared/lib/          log · db · redis (cache + events) · http (app, auth, errors)
scripts/             generate-secrets.sh · run-local.sh · test.sh · sync-shared.sh
tests/               e2e.test.js · ui.test.js
```

Each service ships its own copy of `shared/lib` so it can be built and deployed independently.
Edit `shared/lib/*` then run `./scripts/sync-shared.sh`.
